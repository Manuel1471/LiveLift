# Run from examples/demo: MIX_ENV=test ERL_FLAGS='+S 2:2' mix run ../../bench/demo_mount_profile.exs
# Exercises disconnected GETs through the real Endpoint. No server port or network is required.
defmodule LiveLift.DemoMountProfile do
  def run do
    routes = [
      {"/native-list?rows=1", "row-1"},
      {"/native-list?rows=100", "row-100"},
      {"/native-list?rows=1000", "row-1000"},
      {"/many-islands?count=100", "island-100"}
    ]

    values = Enum.map(routes, fn {path, marker} -> sample(path, marker) end)

    IO.puts(
      Jason.encode!(
        %{
          samples_per_route: 100,
          warmups: 15,
          interface: "Plug GET; disconnected HTML only",
          otp: to_string(:erlang.system_info(:otp_release)),
          elixir: System.version(),
          schedulers: :erlang.system_info(:schedulers_online),
          routes: values,
          concurrency_samples: Enum.map([1, 8], &concurrent_mounts/1)
        },
        pretty: true
      )
    )
  end

  defp sample(path, marker) do
    Task.async(fn ->
      Enum.each(1..15, fn _ -> get(path, marker) end)
      :erlang.garbage_collect()
      {:memory, start_memory} = Process.info(self(), :memory)

      {timings, sizes} =
        Enum.map(1..100, fn _ ->
          t0 = System.monotonic_time(:nanosecond)
          body = get(path, marker)
          {(System.monotonic_time(:nanosecond) - t0) / 1_000, byte_size(body)}
        end)
        |> Enum.unzip()

      elapsed = Enum.sort(timings)

      summary = %{
        p50_us: Enum.at(elapsed, 49),
        p95_us: Enum.at(elapsed, 94),
        body_bytes: %{min: Enum.min(sizes), max: Enum.max(sizes)}
      }

      :erlang.garbage_collect()
      {:memory, end_memory} = Process.info(self(), :memory)
      {:message_queue_len, 0} = Process.info(self(), :message_queue_len)

      Map.merge(summary, %{
        path: path,
        # Heap sampling after GC in the caller only, not a leak detector or peak RSS.
        process_bytes_after_gc: %{warm: start_memory, after_100: end_memory}
      })
    end)
    |> Task.await(120_000)
  end

  # Bounded, local-only synthetic fan-in. Per-request time starts in each worker;
  # total elapsed includes task scheduling and therefore determines throughput.
  defp concurrent_mounts(workers) do
    t0 = System.monotonic_time(:microsecond)

    durations =
      1..160
      |> Task.async_stream(
        fn _ ->
          start = System.monotonic_time(:microsecond)
          get("/native-list?rows=100", "row-100")
          System.monotonic_time(:microsecond) - start
        end, max_concurrency: workers, ordered: false, timeout: 30_000)
      |> Enum.map(fn {:ok, time} -> time end)

    elapsed = System.monotonic_time(:microsecond) - t0
    sorted = Enum.sort(durations)

    %{
      path: "/native-list?rows=100",
      requests: 160,
      workers: workers,
      elapsed_us: elapsed,
      mounts_per_second: 160_000_000 / elapsed,
      worker_p50_us: Enum.at(sorted, 79),
      worker_p95_us: Enum.at(sorted, 151)
    }
  end

  defp get(path, marker) do
    conn = LiveLiftDemoWeb.Endpoint.call(Plug.Test.conn(:get, path), [])

    unless conn.status == 200 and :binary.match(conn.resp_body, marker) != :nomatch,
      do: raise("unexpected response from #{path}: #{conn.status}")

    # Plug.Test sends each complete response to the caller. Consume its message
    # here, as the test adapter is not a real HTTP transport.
    receive do
      {ref, {200, _headers, _body}} when is_reference(ref) -> :ok
    after
      0 -> :ok
    end

    receive do
      {:plug_conn, :sent} -> :ok
    after
      0 -> :ok
    end

    conn.resp_body
  end
end

LiveLift.DemoMountProfile.run()
