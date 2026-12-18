# Pass the pristine component.ex from your comparison commit.
[baseline_path] = System.argv()

baseline_path
|> File.read!()
|> String.replace("defmodule LiveLift.Component do", "defmodule LiveLift.BaselineComponent do",
  global: false
)
|> Code.compile_string(baseline_path)

for n <- [100, 1_000], scenario <- [:unrelated, :edit_last] do
  rows = for i <- 1..n, do: %{id: i, title: "Fila #{i}", count: i}
  socket = %Phoenix.LiveView.Socket{assigns: %{rows: rows, __changed__: %{}}}

  next =
    case scenario do
      :unrelated ->
        Phoenix.Component.assign(socket, :status, "ready")

      :edit_last ->
        Phoenix.Component.assign(socket, :rows, List.update_at(rows, -1, &%{&1 | count: 0}))
    end

  run = fn mod -> mod.sync_unmarked({:noreply, next}, socket, [:rows], []) end
  variants = [before: LiveLift.BaselineComponent, after: LiveLift.Component]
  expected = run.(LiveLift.BaselineComponent)
  ^expected = run.(LiveLift.Component)
  for _ <- 1..30, {_, mod} <- variants, do: run.(mod)

  samples =
    Enum.reduce(1..300, %{}, fn i, acc ->
      order = if rem(i, 2) == 0, do: variants, else: Enum.reverse(variants)

      Enum.reduce(order, acc, fn {name, mod}, acc ->
        {:reductions, r0} = Process.info(self(), :reductions)
        t0 = System.monotonic_time()
        run.(mod)
        ns = System.convert_time_unit(System.monotonic_time() - t0, :native, :nanosecond)
        {:reductions, r1} = Process.info(self(), :reductions)
        Map.update(acc, name, [{ns / 1_000, r1 - r0}], &[{ns / 1_000, r1 - r0} | &1])
      end)
    end)

  for {name, pairs} <- samples do
    us = Enum.sort(Enum.map(pairs, &elem(&1, 0)))
    reds = Enum.sort(Enum.map(pairs, &elem(&1, 1)))

    IO.inspect(%{
      rows: n,
      scenario: scenario,
      code: name,
      samples: 300,
      median_us: Enum.at(us, 149),
      p95_us: Enum.at(us, 284),
      median_reductions: Enum.at(reds, 149)
    })
  end
end
