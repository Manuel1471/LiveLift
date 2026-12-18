# Compare checked-out SSR to a trusted revision in the same VM.
# ERL_FLAGS='+S 2:2' mix run bench/ssr_profile.exs <git-revision>
defmodule LiveLift.SsrProfile do
  alias LiveLift.Template

  def run([revision]) do
    {sha, 0} =
      System.cmd("git", ["rev-parse", "--verify", "--end-of-options", "#{revision}^{commit}"])

    sha = String.trim(sha)
    {source, 0} = System.cmd("git", ["show", "#{sha}:lib/live_lift/template.ex"])

    source
    |> String.replace("defmodule LiveLift.Template do", "defmodule LiveLift.SsrBaseline do",
      global: false
    )
    |> Code.compile_string("baseline_template.ex")

    tree =
      Template.compile(
        "<section><ul><li :for={item <- @items} :key={item.id}><strong>{item.label}</strong><em>{item.id}</em></li></ul></section>"
      )

    cases =
      for rows <- [10, 100, 1_000, 10_000] do
        state = %{items: for(id <- 1..rows, do: %{id: id, label: "Row <#{id}> & text"})}
        measure(tree, state, rows)
      end

    IO.puts(
      Jason.encode!(
        %{
          baseline: sha,
          elixir: System.version(),
          otp: to_string(:erlang.system_info(:otp_release)),
          schedulers: :erlang.system_info(:schedulers_online),
          architecture: to_string(:erlang.system_info(:system_architecture)),
          samples_per_variant: 250,
          warmups_per_variant: 30,
          cases: cases
        },
        pretty: true
      )
    )
  end

  def run(_), do: raise(ArgumentError, "pass one trusted baseline git revision")

  defp measure(tree, state, rows) do
    variants = [baseline: LiveLift.SsrBaseline, candidate: Template]
    baseline = render(LiveLift.SsrBaseline, tree, state)
    ^baseline = render(Template, tree, state)

    for _ <- 1..30, {_name, module} <- variants, do: render(module, tree, state)

    timings =
      Enum.reduce(1..250, %{baseline: [], candidate: []}, fn idx, measurements ->
        order = if rem(idx, 2) == 0, do: variants, else: Enum.reverse(variants)

        Enum.reduce(order, measurements, fn {name, module}, acc ->
          sample = sample_in_new_process(module, tree, state)
          Map.update!(acc, name, &[sample | &1])
        end)
      end)

    %{
      rows: rows,
      output_bytes: byte_size(baseline),
      output_sha256: Base.encode16(:crypto.hash(:sha256, baseline), case: :lower),
      variants:
        Map.new(timings, fn {name, samples} ->
          {name,
           %{
             elapsed_us: stats(Enum.map(samples, &elem(&1, 0))),
             reductions: stats(Enum.map(samples, &elem(&1, 1))),
             # Point-in-time BEAM process memory, excluding ref-counted binaries.
             # This is neither allocator peak nor operating-system RSS.
             process_bytes_after_render: stats(Enum.map(samples, &elem(&1, 2)))
           }}
        end)
    }
  end

  defp sample_in_new_process(module, tree, state) do
    Task.async(fn ->
      :erlang.garbage_collect()
      {:reductions, r0} = Process.info(self(), :reductions)
      t0 = System.monotonic_time(:nanosecond)
      output = render(module, tree, state)
      elapsed_us = (System.monotonic_time(:nanosecond) - t0) / 1_000
      {:reductions, r1} = Process.info(self(), :reductions)
      {:memory, bytes} = Process.info(self(), :memory)
      # Keep the output alive through the memory observation.
      true = byte_size(output) > 0
      {elapsed_us, r1 - r0, bytes}
    end)
    |> Task.await(15_000)
  end

  defp stats(samples) do
    sorted = Enum.sort(samples)
    count = length(sorted)
    %{p50: Enum.at(sorted, ceil(0.5 * count) - 1), p95: Enum.at(sorted, ceil(0.95 * count) - 1)}
  end

  defp render(module, tree, state),
    do: tree |> module.render_server(state) |> Phoenix.HTML.safe_to_string()
end

LiveLift.SsrProfile.run(System.argv())
