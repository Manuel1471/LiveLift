defmodule LiveLift.MetricsTest do
  use ExUnit.Case, async: false

  alias LiveLift.Metrics
  @event [:live_lift, :component, :event]

  defmodule Counter do
    use Phoenix.LiveComponent
    use LiveLift

    def render(assigns) do
      ~H"""
      <button phx-click="inc" phx-target={@myself}>{@count}</button>
      """
    end

    @client true
    def handle_event("inc", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
  end

  defp emit(marked, outcome, ns, extra \\ %{}) do
    :telemetry.execute(
      @event,
      %{duration: System.convert_time_unit(ns, :nanosecond, :native)},
      Map.merge(%{marked?: marked, outcome: outcome}, extra)
    )
  end

  test "disabled by default and never pretends that missing instrumentation means zero events" do
    refute Process.whereis(Metrics)
    assert {:error, :not_started} == Metrics.snapshot()
    assert {:error, :not_started} == Metrics.prometheus()
  end

  test "real wrapped handler reports to the collector" do
    start_supervised!(Metrics)
    socket = %Phoenix.LiveView.Socket{assigns: %{id: "my-counter", count: 0, __changed__: %{}}}
    assert {:reply, _, _} = Counter.handle_event("inc", %{}, socket)

    assert {:ok, %{events: %{marked: %{ok: 1}}, duration: %{marked: %{count: 1}}}} =
             Metrics.snapshot()
  end

  test "exposes finite series even for many distinct event names; ignores unsupported shapes" do
    start_supervised!(Metrics)

    for n <- 1..70 do
      emit(true, :gap, 1_000_000, %{event: "customer-#{n}", params: %{id: n}, component: Counter})
    end

    emit(false, :ok, 1_000_001)
    emit(false, :duplicate, 5_000_000)
    emit(false, :error, 1_000_000_001)
    emit(false, :unexpected, 1)
    emit("invalid", :ok, 1)
    :telemetry.execute(@event, %{duration: -1}, %{marked?: true, outcome: :ok})
    :telemetry.execute(@event, %{}, %{})

    assert {:ok, stats} = Metrics.snapshot()
    assert stats.events.marked == %{ok: 0, gap: 70, error: 0, duplicate: 0}
    assert stats.events.unmarked == %{ok: 1, gap: 0, error: 1, duplicate: 1}
    assert %{count: 3, sum_nanoseconds: 1_006_000_002, buckets: buckets} = stats.duration.unmarked
    assert [{1_000_000, 0}, {5_000_000, 2} | _] = buckets
    assert List.last(buckets) == {:infinity, 3}
    refute inspect(stats) =~ "customer"
    assert {:ok, text} = Metrics.prometheus()
    refute text =~ "customer"
    refute text =~ "Counter"
    samples = String.split(text, "\n", trim: true) |> Enum.reject(&String.starts_with?(&1, "#"))
    assert length(samples) == 42
    assert text =~ ~s(live_lift_events_total{mode="marked",outcome="gap"} 70\n)
    assert text =~ ~s(live_lift_event_duration_seconds_bucket{mode="marked",le="0.001"} 70\n)
    assert text =~ ~s(live_lift_event_duration_seconds_bucket{mode="unmarked",le="+Inf"} 3\n)
    assert text =~ ~s(live_lift_event_duration_seconds_sum{mode="unmarked"} 1.006000002\n)
  end

  test "concurrent writers preserve all outcomes and histogram counts without a collector queue" do
    start_supervised!(Metrics)

    1..16
    |> Task.async_stream(
      fn _ ->
        for _ <- 1..100 do
          emit(true, :ok, 10_000_000)
          emit(false, :error, 3_000_000)
        end
      end,
      ordered: false,
      max_concurrency: 8
    )
    |> Enum.each(fn {:ok, _} -> :ok end)

    assert {:ok, %{events: events, duration: h}} = Metrics.snapshot()
    assert events.marked.ok == 1_600
    assert events.unmarked.error == 1_600
    assert h.marked.count == 1_600
    assert List.last(h.unmarked.buckets) == {:infinity, 1_600}
    assert h.marked.sum_nanoseconds == 16_000_000_000
  end

  test "rollout admissions are phase-specific, allowlisted and never keyed by tokens or modules" do
    start_supervised!(Metrics)
    event = [:live_lift, :rollout, :admission]

    for {phase, mode, reason} <- [
          {:static, :client, :canary},
          {:connected, :client, :canary},
          {:connected, :server, :missing_cohort},
          {:connected, :server, :invalid_policy},
          {:connected, :server, :disabled},
          # Invalid, unmanaged or host-specific categories must never create a series.
          {:connected, :client, :disabled},
          {:connected, :server, :unmanaged},
          {:static, :server, "customer-secret"},
          {:private_phase, :server, :control}
        ] do
      :telemetry.execute(event, %{count: 1}, %{
        component: Counter,
        token: "customer-secret",
        phase: phase,
        mode: mode,
        reason: reason
      })
    end

    assert {:ok, %{rollout_admissions: a}} = Metrics.snapshot()
    assert a.static.client == %{canary: 1}
    assert a.connected.client == %{canary: 1}

    assert a.connected.server == %{
             control: 0,
             unlisted: 0,
             missing_cohort: 1,
             invalid_policy: 1,
             disabled: 1
           }

    assert {:ok, text} = Metrics.prometheus()

    assert text =~
             ~s(live_lift_rollout_admissions_total{phase="connected",mode="server",reason="missing_cohort"} 1\n)

    refute text =~ "customer-secret"
    refute text =~ "Counter"
    refute text =~ "unmanaged"
  end

  test "a lost telemetry attachment is reported instead of exporting stale data" do
    start_supervised!(Metrics)
    emit(true, :ok, 30)
    assert :ok = :telemetry.detach(monitor_id())
    assert {:error, :not_attached} = Metrics.snapshot()
    assert {:error, :not_attached} = Metrics.prometheus()
    :ok = stop_supervised(Metrics)
    start_supervised!(Metrics)
    emit(true, :ok, 30)
    assert {:ok, %{events: %{marked: %{ok: 1}}}} = Metrics.snapshot()
  end

  test "brutal stop removes this generation's handler and a fresh collector counts only once" do
    old = start_supervised!({Metrics, []}, restart: :temporary)
    emit(true, :ok, 10)
    before = monitor_id()
    ref = Process.monitor(old)
    Process.exit(old, :kill)
    assert_receive {:DOWN, ^ref, :process, ^old, :killed}
    eventually(fn -> not Enum.any?(:telemetry.list_handlers(@event), &(&1.id == before)) end)
    assert {:error, :not_started} = Metrics.snapshot()
    start_supervised!({Metrics, []}, id: :second_generation)
    assert monitor_id() != before
    assert {:ok, %{events: %{marked: %{ok: 0}}}} = Metrics.snapshot()
    emit(true, :ok, 12)
    assert {:ok, %{events: %{marked: %{ok: 1}}}} = Metrics.snapshot()
  end

  defp monitor_id do
    [handler] =
      :telemetry.list_handlers(@event)
      |> Enum.filter(&match?(%{id: {Metrics, _}}, &1))

    handler.id
  end

  defp eventually(f, attempts \\ 100)
  defp eventually(f, 0), do: assert(f.())

  defp eventually(f, attempts) do
    if !f.() do
      Process.sleep(5)
      eventually(f, attempts - 1)
    end
  end
end
