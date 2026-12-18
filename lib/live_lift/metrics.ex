defmodule LiveLift.Metrics do
  @moduledoc """
  Optional, node-local metrics for the LiveLift server event wrapper.

  Add `LiveLift.Metrics` to the host's supervision tree. Nothing starts by
  default. One collector per node counts the four documented outcomes and
  captures duration histograms for marked and unmarked handlers. It also
  counts managed rollout admissions separately for static and connected mounts. It does not
  keep event names, component names, exceptions, URLs, or payloads. Counts
  start at zero on each collector restart. Disabled components and purely
  client-side actions do not emit this event.

  Read `snapshot/0` for structured values, or `prometheus/0` for Prometheus
  text format 0.0.4. The collector does not open a port or send data. A host
  that exposes the text is responsible for access controls.
  """

  use GenServer

  @event [:live_lift, :component, :event]
  @admission [:live_lift, :rollout, :admission]
  @phases [:static, :connected]
  @server_reasons [:control, :unlisted, :missing_cohort, :invalid_policy, :disabled]
  @admissions [client: [:canary], server: @server_reasons]
  @modes [:marked, :unmarked]
  @outcomes [:ok, :duplicate, :gap, :error]
  @bounds [
    1_000_000,
    5_000_000,
    10_000_000,
    25_000_000,
    50_000_000,
    100_000_000,
    250_000_000,
    1_000_000_000
  ]
  @bucket_count length(@bounds) + 1
  @empty List.duplicate(0, @bucket_count)
  @stripes 16

  @doc "Starts the optional collector. Add it once per node; no options are required."
  @spec start_link([]) :: GenServer.on_start()
  def start_link([]), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  @doc """
  Returns cumulative event counts and duration histograms by mode, or
  `{:error, :not_started}` when the collector is off. If a live collector loses its telemetry handler,
  returns `{:error, :not_attached}` rather than serving stale counters. Bucket upper bounds
  are inclusive, in nanoseconds; the final bound is `:infinity`. Updates
  within each source row are atomic. Other events may arrive during a read.
  """
  @spec snapshot() :: {:ok, map()} | {:error, :not_started | :not_attached}
  def snapshot do
    # A process can restart between whereis/1 and a read. Pin the old tid so a
    # scrape cannot accidentally combine samples from two collector lifetimes.
    table = :ets.whereis(__MODULE__)

    cond do
      table == :undefined ->
        {:error, :not_started}

      not attached?(table) ->
        {:error, :not_attached}

      true ->
        rows = aggregate_rows(:ets.tab2list(table))

        # Attachment is made only after all initial rows exist.
        events =
          Map.new(@modes, fn mode ->
            {mode, Map.new(@outcomes, &{&1, elem(Map.fetch!(rows, {mode, &1}), 1)})}
          end)

        duration =
          Map.new(@modes, fn mode ->
            {count, sum, bins} =
              Enum.reduce(@outcomes, {0, 0, @empty}, fn outcome, {count, sum, bins} ->
                [_, n, ns | values] = Tuple.to_list(Map.fetch!(rows, {mode, outcome}))
                {count + n, sum + ns, Enum.zip_with(bins, values, &+/2)}
              end)

            {mode,
             %{
               count: count,
               sum_nanoseconds: sum,
               buckets: Enum.zip(@bounds ++ [:infinity], Enum.scan(bins, &+/2))
             }}
          end)

        rollout =
          Map.new(@phases, fn phase ->
            modes =
              Map.new(@admissions, fn {mode, reasons} ->
                counts = Map.new(reasons, &{&1, elem(Map.fetch!(rows, {phase, mode, &1}), 1)})
                {mode, counts}
              end)

            {phase, modes}
          end)

        {:ok, %{events: events, duration: duration, rollout_admissions: rollout}}
    end
  rescue
    # ETS raises badarg when a concurrent supervisor shutdown deletes the table.
    ArgumentError -> {:error, :not_started}
  end

  # Keep the cheap writers on separate rows. Merge a fixed number of stripes
  # only on read; scheduler IDs never become metric labels.
  defp aggregate_rows(rows) do
    rows
    |> Enum.reduce(%{}, fn row, acc ->
      [{label, _stripe} | values] = Tuple.to_list(row)
      Map.update(acc, label, values, &Enum.zip_with(&1, values, fn a, b -> a + b end))
    end)
    |> Map.new(fn {label, values} -> {label, List.to_tuple([label | values])} end)
  end

  defp stripe, do: rem(:erlang.system_info(:scheduler_id), @stripes)

  # Called on scrape, not on the event path. Telemetry may have been
  # restarted independently of the collector's supervision tree.
  defp attached?(tid) do
    Enum.any?(:telemetry.list_handlers(@event), &(&1.id == {__MODULE__, tid}))
  rescue
    ArgumentError -> false
  end

  @doc "Returns Prometheus 0.0.4 exposition text in seconds, including zero series."
  @spec prometheus() :: {:ok, binary()} | {:error, :not_started | :not_attached}
  def prometheus do
    with {:ok, %{events: events, duration: duration, rollout_admissions: rollout}} <- snapshot() do
      counters =
        for mode <- @modes, outcome <- @outcomes do
          ~s(live_lift_events_total{mode="#{mode}",outcome="#{outcome}"} #{events[mode][outcome]}\n)
        end

      admissions =
        for phase <- @phases, {mode, reasons} <- @admissions, reason <- reasons do
          ~s(live_lift_rollout_admissions_total{phase="#{phase}",mode="#{mode}",reason="#{reason}"} #{rollout[phase][mode][reason]}\n)
        end

      histograms =
        for mode <- @modes do
          h = duration[mode]

          buckets =
            for {bound, value} <- h.buckets do
              le = if bound == :infinity, do: "+Inf", else: seconds(bound)
              ~s(live_lift_event_duration_seconds_bucket{mode="#{mode}",le="#{le}"} #{value}\n)
            end

          [
            buckets,
            ~s(live_lift_event_duration_seconds_sum{mode="#{mode}"} #{seconds(h.sum_nanoseconds)}\n),
            ~s(live_lift_event_duration_seconds_count{mode="#{mode}"} #{h.count}\n)
          ]
        end

      {:ok,
       IO.iodata_to_binary([
         "# HELP live_lift_events_total Events observed by the enabled LiveLift server wrapper.\n",
         "# TYPE live_lift_events_total counter\n",
         counters,
         "# HELP live_lift_event_duration_seconds Time spent in the enabled server wrapper.\n",
         "# TYPE live_lift_event_duration_seconds histogram\n",
         histograms,
         "# HELP live_lift_rollout_admissions_total Managed LiveLift rollout admissions by mount phase.\n",
         "# TYPE live_lift_rollout_admissions_total counter\n",
         admissions
       ])}
    end
  end

  defp seconds(ns) do
    fraction =
      rem(ns, 1_000_000_000)
      |> Integer.to_string()
      |> String.pad_leading(9, "0")
      |> String.trim_trailing("0")

    whole = Integer.to_string(div(ns, 1_000_000_000))
    if fraction == "", do: whole, else: whole <> "." <> fraction
  end

  @impl true
  def init([]) do
    Process.flag(:trap_exit, true)
    table = :ets.new(__MODULE__, [:named_table, :public, :set, write_concurrency: true])
    tid = :ets.whereis(table)
    rows = for m <- @modes, o <- @outcomes, do: List.to_tuple([{m, o}, 0, 0 | @empty])

    admission_rows =
      for phase <- @phases,
          {mode, reasons} <- @admissions,
          reason <- reasons,
          do: {{phase, mode, reason}, 0}

    striped_rows =
      for row <- rows ++ admission_rows, stripe <- 0..(@stripes - 1) do
        put_elem(row, 0, {elem(row, 0), stripe})
      end

    true = :ets.insert(table, striped_rows)
    # Telemetry handlers are VM-wide and not tied to the attaching process.
    # A dedicated monitor detaches even on :kill, without a race with a new
    # collector (IDs and table references belong to exactly one generation).
    owner = self()
    {watcher, ref} = spawn_monitor(fn -> watch(owner, tid) end)

    receive do
      {^watcher, :ready} ->
        Process.demonitor(ref, [:flush])
        {:ok, tid}

      {:DOWN, ^ref, :process, ^watcher, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def terminate(_reason, tid) do
    # Synchronous on orderly termination; the independent monitor covers :kill.
    detach({__MODULE__, tid})
  end

  defp watch(owner, tid) do
    ref = Process.monitor(owner)
    id = {__MODULE__, tid}
    :ok = :telemetry.attach_many(id, [@event, @admission], &__MODULE__.observe/4, tid)
    send(owner, {self(), :ready})

    receive do
      {:DOWN, ^ref, :process, ^owner, _} -> detach(id)
    end
  end

  defp detach(id) do
    :telemetry.detach(id)
  catch
    # During application shutdown the telemetry handler table can already be down.
    :exit, {:noproc, _} -> :ok
  end

  @doc false
  def observe(@event, %{duration: native}, %{marked?: marked, outcome: outcome}, tid)
      when is_integer(native) and native >= 0 and is_boolean(marked) and outcome in @outcomes do
    ns = System.convert_time_unit(native, :native, :nanosecond)
    key = {if(marked, do: :marked, else: :unmarked), outcome}

    # One fixed ETS row update per event: no mailbox, sample list or dynamic labels.
    :ets.update_counter(tid, {key, stripe()}, [{2, 1}, {3, ns}, {bucket_position(ns), 1}])
    :ok
  rescue
    # A handler retrieved just before shutdown can still be invoked after detach.
    ArgumentError -> :ok
  end

  def observe(@admission, %{count: 1}, %{phase: phase, mode: mode, reason: reason}, tid)
      when phase in @phases and
             ((mode == :client and reason == :canary) or
                (mode == :server and reason in @server_reasons)) do
    :ets.update_counter(tid, {{phase, mode, reason}, stripe()}, {2, 1})
    :ok
  rescue
    ArgumentError -> :ok
  end

  def observe(_, _, _, _), do: :ok

  for {bound, pos} <- Enum.with_index(@bounds, 4) do
    defp bucket_position(ns) when ns <= unquote(bound), do: unquote(pos)
  end

  defp bucket_position(_), do: 3 + @bucket_count
end
