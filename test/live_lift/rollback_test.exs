defmodule LiveLift.RollbackTest do
  use ExUnit.Case, async: false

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

  setup do
    previous = Application.fetch_env(:live_lift, :disabled_components)
    Application.put_env(:live_lift, :disabled_components, [])

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:live_lift, :disabled_components, value)
        :error -> Application.delete_env(:live_lift, :disabled_components)
      end
    end)

    %{socket: %Phoenix.LiveView.Socket{assigns: %{id: "counter", count: 0, __changed__: %{}}}}
  end

  test "a rollback applies only the next in-flight action once until the browser reloads", %{
    socket: socket
  } do
    event = fn seq, state -> Counter.handle_event("inc", %{"_live_lift_seq" => seq}, state) end
    assert {:reply, %{ack_seq: 1}, active} = event.(1, socket)
    assert active.assigns.count == 1

    Application.put_env(:live_lift, :disabled_components, [Counter])
    assert {:reply, %{disabled: true}, ^active} = event.(1, active)
    assert {:reply, %{disabled: true}, ^active} = event.(3, active)
    assert {:reply, %{disabled: true}, accepted} = event.(2, active)
    assert accepted.assigns.count == 2
    assert accepted.assigns.__live_lift_ack_seq == 2
    assert {:reply, %{disabled: true}, ^accepted} = event.(2, accepted)
  end

  test "server-only mounts keep ordinary LiveView form semantics", %{socket: socket} do
    Application.put_env(:live_lift, :disabled_components, [Counter])

    assert {:noreply, updated} =
             Counter.handle_event("inc", %{"choices" => ["one", "two"]}, socket)

    assert updated.assigns.count == 1
    refute Map.has_key?(updated.assigns, :__live_lift_ack_seq)
  end
end
