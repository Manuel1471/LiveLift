# Local diagnostic, not a throughput claim about Phoenix; no server or network.
# ERL_FLAGS="+S 4:4" MIX_ENV=test mix run bench/server_metrics.exs
defmodule LiveLift.Bench.ServerMetrics do
  @event [:live_lift, :component, :event]

  def run do
    for writers <- [1, 8] do
      baseline = sample(writers)
      {:ok, pid} = LiveLift.Metrics.start_link([])

      try do
        observed = sample(writers)
        {:ok, %{events: %{marked: %{ok: count}}}} = LiveLift.Metrics.snapshot()
        true = count == writers * 2_000 + 5 * 160_000

        IO.inspect(%{
          writers: writers,
          schedulers: :erlang.system_info(:schedulers_online),
          events_per_sample: 160_000,
          off_median_us: baseline,
          on_median_us: observed
        })
      after
        GenServer.stop(pid)
      end
    end
  end

  defp sample(writers) do
    batch(writers, 2_000)
    times = for _ <- 1..5, do: elem(:timer.tc(fn -> batch(writers, div(160_000, writers)) end), 0)
    times |> Enum.sort() |> Enum.at(2)
  end

  defp batch(writers, n) do
    1..writers
    |> Task.async_stream(fn _ -> emit(n) end, max_concurrency: writers, ordered: false)
    |> Enum.each(fn {:ok, :ok} -> :ok end)
  end

  defp emit(0), do: :ok

  defp emit(n) do
    :telemetry.execute(@event, %{duration: 1_000_000}, %{marked?: true, outcome: :ok})
    emit(n - 1)
  end
end

LiveLift.Bench.ServerMetrics.run()
