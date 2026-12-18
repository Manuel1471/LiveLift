defmodule ConsumerLiftWeb.ProductionControlsTest do
  use ConsumerLiftWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  alias ConsumerLiftWeb.CounterComponent
  alias LiveLift.{Metrics, Rollout}

  defmodule CanaryLive do
    use ConsumerLiftWeb, :live_view

    def mount(_params, session, socket) do
      {:ok, Phoenix.Component.assign(socket, :fixture_key, Map.get(session, "fixture_key"))}
    end

    def render(assigns) do
      ~H"""
      <.live_component module={CounterComponent} id="canary" count={3} saved="" live_lift_cohort={@fixture_key} />
      """
    end
  end

  test "a fresh adopter can run a measured canary and return to Phoenix", %{conn: conn} do
    original = Application.fetch_env(:live_lift, :rollout)
    original_enabled = Application.fetch_env(:live_lift, :enabled)

    on_exit(fn ->
      restore(:rollout, original)
      restore(:enabled, original_enabled)
    end)

    Application.put_env(:live_lift, :rollout, %{CounterComponent => 50})

    candidates = for n <- 1..128, do: "test-only-rollout-subject-#{n}"
    canary = Enum.find(candidates, &(Rollout.preview(CounterComponent, &1) == :canary))
    control = Enum.find(candidates, &(Rollout.preview(CounterComponent, &1) == :control))
    assert is_binary(canary) and is_binary(control)
    assert {:error, :not_started} = Metrics.snapshot()
    start_supervised!(Metrics)

    {:ok, pilot, html} = live_isolated(conn, CanaryLive, session: %{"fixture_key" => canary})
    assert html =~ ~s(phx-hook="LiveLift")
    refute html =~ canary
    pilot |> element("#inc") |> render_click()
    pilot |> element("#save") |> render_click()

    [state] =
      render(pilot)
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#canary")
      |> LazyHTML.attribute("data-live-lift-state")

    assert %{"count" => 4, "saved" => "Saved 4"} = Jason.decode!(state)

    {:ok, plain, html} = live_isolated(conn, CanaryLive, session: %{"fixture_key" => control})
    refute html =~ ~s(phx-hook="LiveLift")
    refute html =~ control
    plain |> element("#inc") |> render_click()
    plain |> element("#save") |> render_click()
    assert has_element?(plain, "#saved", "Saved 4")

    assert {:ok, %{events: %{marked: %{ok: successes}}}} = Metrics.snapshot()
    assert successes > 0
    assert {:ok, %{rollout_admissions: admissions}} = Metrics.snapshot()
    assert admissions.connected.client.canary >= 1
    assert admissions.connected.server.control >= 1
    assert {:ok, report} = Metrics.prometheus()
    assert report =~ "live_lift_events_total"
    refute report =~ canary
    refute report =~ control

    Application.put_env(:live_lift, :enabled, false)
    {:ok, rollback, html} = live_isolated(conn, CanaryLive, session: %{"fixture_key" => canary})
    refute html =~ ~s(phx-hook="LiveLift")
    rollback |> element("#inc") |> render_click()
    rollback |> element("#save") |> render_click()
    assert has_element?(rollback, "#saved", "Saved 4")
  end

  defp restore(key, {:ok, value}), do: Application.put_env(:live_lift, key, value)
  defp restore(key, :error), do: Application.delete_env(:live_lift, key)
end
