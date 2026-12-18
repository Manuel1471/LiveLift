defmodule LiveLiftDemoWeb.RolloutTest do
  use LiveLiftDemoWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  alias LiveLiftDemoWeb.NativeCounterComponent

  defmodule Host do
    use Phoenix.LiveView

    def mount(_, session, socket),
      do: {:ok, Phoenix.Component.assign(socket, :cohort, session["cohort"])}

    def render(assigns) do
      ~H"""
      <.live_component
        module={NativeCounterComponent}
        id="count"
        count={0}
        label=""
        live_lift_cohort={@cohort}
      />
      """
    end
  end

  defmodule RootCounter do
    use Phoenix.LiveView
    use LiveLift

    def mount(_, session, socket),
      do: {:ok, Phoenix.Component.assign(socket, count: 0, live_lift_cohort: session["cohort"])}

    def render(assigns) do
      ~H"""
      <button phx-click="inc">{@count}</button>
      """
    end

    @client true
    def handle_event("inc", _, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
  end

  setup do
    prev = Application.fetch_env(:live_lift, :rollout)

    Application.put_env(:live_lift, :rollout, %{NativeCounterComponent => 100, RootCounter => 100})

    on_exit(fn ->
      case prev do
        :error -> Application.delete_env(:live_lift, :rollout)
        {:ok, p} -> Application.put_env(:live_lift, :rollout, p)
      end
    end)
  end

  test "session cohort drives both SSR and the actual connected LiveView/LiveComponent; controls still respond",
       %{conn: conn} do
    id = {__MODULE__, make_ref()}
    :ok = :telemetry.attach(id, [:live_lift, :rollout, :admission], &__MODULE__.observe/4, self())
    on_exit(fn -> :telemetry.detach(id) end)

    for {mod, button, output} <- [{Host, "Add one", "output"}, {RootCounter, "0", "button"}],
        cohort <- [nil, "server-minted-test-token"] do
      {:ok, view, html} = live_isolated(conn, mod, session: %{"cohort" => cohort})
      assert has_element?(view, ~s([phx-hook="LiveLift"])) == is_binary(cohort)
      refute html =~ "server-minted-test-token"
      decision = if cohort, do: :canary, else: :missing_cohort
      assert_receive {:admitted, :static, ^decision}
      assert_receive {:admitted, :connected, ^decision}

      if cohort do
        view |> element("button", button) |> render_click(%{"_live_lift_seq" => 1})
        assert has_element?(view, ~s([data-live-lift-ack-seq="1"]))
        assert render(view) =~ "count&quot;:1"
      else
        view |> element("button", button) |> render_click()
        assert has_element?(view, output, "1")
      end
    end
  end

  def observe(_, _, %{phase: phase, reason: reason}, pid),
    do: send(pid, {:admitted, phase, reason})
end
