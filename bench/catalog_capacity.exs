# From examples/demo: MIX_ENV=test ERL_FLAGS='+S 2:2' mix run ../../bench/catalog_capacity.exs
defmodule LiveLift.CatalogCapacity do
  @known_pages 4_000
  @page_size 25

  def run do
    samples = integer!("LL_CAPACITY_SAMPLES", 600, 100..10_000)
    max_bytes = integer!("LL_CAPACITY_MAX_BYTES", 16_384, 1..10_000_000)
    max_p95 = integer!("LL_CAPACITY_MAX_P95_US", 5_000, 1..10_000_000)
    for index <- 1..20, do: sample(index)

    results = Enum.map(1..samples, &sample/1)
    times = results |> Enum.map(&elem(&1, 0)) |> Enum.sort()
    bytes = results |> Enum.map(&elem(&1, 1)) |> Enum.max()
    p95 = percentile(times, 95)
    passed = bytes <= max_bytes and p95 <= max_p95

    report = %{
      schema: 1,
      passed: passed,
      samples: samples,
      page_size: @page_size,
      source_rows: 100_000,
      interface: "serial disconnected GET; Plug.Test, no network, database or JS",
      toolchain: %{
        elixir: System.version(),
        otp: to_string(:erlang.system_info(:otp_release)),
        schedulers: :erlang.system_info(:schedulers_online)
      },
      measured: %{
        ssr_p50_us: percentile(times, 50),
        ssr_p95_us: p95,
        ssr_p99_us: percentile(times, 99),
        body_max_bytes: bytes
      },
      limits: %{ssr_p95_us: max_p95, body_max_bytes: max_bytes}
    }

    IO.puts(Jason.encode!(report))
    unless passed, do: System.halt(1)
  end

  defp sample(i) do
    # Start, end and interior all participate; multiplier coprime with the number of pages.
    page =
      case rem(i, 10) do
        0 -> 0
        1 -> @known_pages - 1
        _ -> rem(i * 1543, @known_pages)
      end

    first = page * @page_size + 1
    path = if first == 1, do: "/paged-catalog", else: "/paged-catalog?after=#{first - 1}"
    t = System.monotonic_time(:microsecond)
    conn = LiveLiftDemoWeb.Endpoint.call(Plug.Test.conn(:get, path), [])
    us = System.monotonic_time(:microsecond) - t
    body = conn.resp_body

    ids =
      Regex.scan(~r/<li\s+id="product-(\d+)"/, body, capture: :all_but_first)
      |> Enum.map(fn [n] -> String.to_integer(n) end)

    unless conn.status == 200 and ids == Enum.to_list(first..(first + @page_size - 1)),
      do: raise("Unexpected catalog window through #{path}")

    # Plug's test adapter delivers a response copy and sent marker to the caller.
    receive do
      {ref, {200, _, _}} when is_reference(ref) -> :ok
    after
      0 -> raise "missing test response"
    end

    receive do
      {:plug_conn, :sent} -> :ok
    after
      0 -> raise "missing completion"
    end

    {us, byte_size(body)}
  end

  defp percentile(sorted, p), do: Enum.at(sorted, div(length(sorted) * p + 99, 100) - 1)

  defp integer!(name, default, range) do
    case System.get_env(name) do
      nil ->
        default

      str ->
        case Integer.parse(str) do
          {n, ""} when is_integer(n) ->
            if n in range, do: n, else: raise("#{name} out of range: #{inspect(range)}")

          _ ->
            raise("#{name} requires an integer")
        end
    end
  end
end

LiveLift.CatalogCapacity.run()
