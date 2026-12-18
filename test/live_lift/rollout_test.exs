defmodule LiveLift.RolloutTest do
  use ExUnit.Case, async: false
  alias LiveLift.Rollout

  defmodule Example do
    use Phoenix.LiveComponent
    use LiveLift

    # Deliberately do not keep the incoming cohort in the socket or markup.
    def update(%{count: count}, socket), do: {:ok, assign(socket, :count, count)}
    def render(assigns), do: ~H"<output>{@count}</output>"

    @client true
    def handle_event("inc", _, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
  end

  defmodule Batched do
    use Phoenix.LiveComponent
    use LiveLift

    def update_many(entries),
      do: Enum.map(entries, fn {a, socket} -> assign(socket, :count, a.count) end)

    def render(assigns), do: ~H"<output>{@count}</output>"
    @client true
    def handle_event("inc", _, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
  end

  setup do
    previous =
      for k <- [:rollout, :enabled, :disabled_components],
          do: {k, Application.fetch_env(:live_lift, k)}

    Enum.each(previous, fn {k, _} -> Application.delete_env(:live_lift, k) end)

    on_exit(fn ->
      Enum.each(previous, fn
        {k, :error} -> Application.delete_env(:live_lift, k)
        {k, {:ok, v}} -> Application.put_env(:live_lift, k, v)
      end)
    end)
  end

  test "unconfigured preserves existing behavior; explicitly empty or malformed policies fail closed" do
    assert Rollout.preview(Example, nil) == :unmanaged
    set(%{})
    assert Rollout.preview(Example, "a") == :unlisted

    for invalid <- [nil, [], "100", 1] do
      set(invalid)
      assert Rollout.preview(Example, "a") == :invalid_policy
    end

    for invalid <- [-1, 101, 5.1, :all] do
      set(%{Example => invalid})
      assert Rollout.preview(Example, "a") == :invalid_policy
    end

    set(%{Example => 100})

    for invalid <- [nil, "", String.duplicate("x", 129), :client] do
      assert Rollout.preview(Example, invalid) == :missing_cohort
    end
  end

  test "fixed cross-language bucket vectors and expanding cohorts" do
    # SHA-256 v1 buckets: fixture=27, d=29, a=94.
    for percent <- 0..100 do
      set(%{Example => percent})

      for {key, bucket} <- [{"fixture", 27}, {"d", 29}, {"a", 94}] do
        assert Rollout.preview(Example, key) == if(bucket < percent, do: :canary, else: :control)
      end
    end
  end

  test "custom component update pins per mount; emergency rollback wins and accepts an in-flight action just once" do
    set(%{Example => 50})
    {:ok, active} = Example.update(%{count: 0, live_lift_cohort: "fixture"}, socket())
    refute Map.has_key?(active.assigns, :live_lift_cohort)
    assert LiveLift.Component.enabled?(Example, active.assigns)

    assert {:reply, %{ack_seq: 1}, s1} =
             Example.handle_event("inc", %{"_live_lift_seq" => 1}, active)

    set(%{Example => 0})
    {:ok, same} = Example.update(%{count: 1}, s1)
    assert LiveLift.Component.enabled?(Example, same.assigns)
    {:ok, fresh} = Example.update(%{count: 0, live_lift_cohort: "fixture"}, socket())
    refute LiveLift.Component.enabled?(Example, fresh.assigns)
    assert {:noreply, server} = Example.handle_event("inc", %{}, fresh)
    assert server.assigns.count == 1

    for {k, v} <- [enabled: false, disabled_components: [Example]] do
      Application.put_env(:live_lift, k, v)
      assert Rollout.preview(Example, "fixture") == :disabled
      refute LiveLift.Component.enabled?(Example, same.assigns)

      assert {:reply, %{disabled: true}, after_race} =
               Example.handle_event("inc", %{"_live_lift_seq" => 2}, same)

      assert after_race.assigns.count == 2

      assert {:reply, %{disabled: true}, ^after_race} =
               Example.handle_event("inc", %{"_live_lift_seq" => 2}, after_race)

      Application.delete_env(:live_lift, k)
    end
  end

  test "batched instances decide independently even when update_many filters parent assigns" do
    set(%{Batched => 100})

    [a, b] =
      Batched.update_many([
        {%{count: 0, live_lift_cohort: "opaque"}, socket()},
        {%{count: 0}, socket()}
      ])

    assert LiveLift.Component.enabled?(Batched, a.assigns)
    refute LiveLift.Component.enabled?(Batched, b.assigns)
  end

  test "admissions are bounded, optional, and counted once per mount, not per update/event" do
    id = {__MODULE__, make_ref()}
    :ok = :telemetry.attach(id, [:live_lift, :rollout, :admission], &__MODULE__.capture/4, self())
    on_exit(fn -> :telemetry.detach(id) end)
    {:ok, _} = Example.update(%{count: 0}, socket())
    refute_received {:admission, _, _}
    set(%{Example => 100})
    {:ok, s} = Example.update(%{count: 0, live_lift_cohort: "opaque-secret"}, socket())
    {:ok, _} = Example.update(%{count: 1}, s)
    assert_receive {:admission, %{count: 1}, metadata}
    assert metadata == %{mode: :client, component: Example, phase: :static, reason: :canary}
    refute_received {:admission, _, _}
  end

  def capture(_name, measurements, metadata, pid),
    do: send(pid, {:admission, measurements, metadata})

  defp set(policy), do: Application.put_env(:live_lift, :rollout, policy)
  defp socket, do: %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}}
end
