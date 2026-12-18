defmodule LiveLift.ProjectionSyncTest do
  use ExUnit.Case, async: true

  defmodule Panel do
    use Phoenix.LiveComponent
    use LiveLift

    def render(assigns), do: ~H"<output>{@count}</output>"

    @client true
    def handle_event("inc", _, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

    def handle_event("save", %{"count" => count}, socket),
      do: {:reply, %{saved: true}, assign(socket, :count, count)}

    def handle_event("note", _, socket),
      do: {:reply, %{noted: true}, assign(socket, :private_note, "not projected")}

    def handle_async(:refresh, {:ok, value}, socket),
      do: {:noreply, assign(socket, :count, value)}

    def handle_async(:refresh, {:exit, _}, socket), do: {:noreply, socket}
  end

  defmodule Page do
    use Phoenix.LiveView
    use LiveLift

    def render(assigns), do: ~H"<output>{@count}</output>"

    @client true
    def handle_event("inc", _, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

    def handle_async(:refresh, {:ok, value}, socket),
      do: {:noreply, assign(socket, :count, value)}

    def handle_async(:refresh, {:exit, _}, socket), do: {:noreply, socket}
  end

  test "an ordinary server reply keeps its payload and revises only projected changes" do
    socket = socket()
    assert {:reply, %{saved: true}, updated} = Panel.handle_event("save", %{"count" => 2}, socket)
    assert revision(updated) == 1
    assert {:reply, %{saved: true}, same} = Panel.handle_event("save", %{"count" => 2}, updated)
    assert revision(same) == 1
    assert {:reply, %{noted: true}, hidden} = Panel.handle_event("note", %{}, same)
    assert revision(hidden) == 1
    assert hidden.assigns.private_note == "not projected"

    assert {:reply, %{state: %{count: 3}, revision: 2, ack_seq: 1}, _} =
             Panel.handle_event("inc", %{"_live_lift_seq" => 1}, hidden)
  end

  test "component and root LiveView async results advance only for projected changes" do
    for module <- [Panel, Page] do
      assert {:noreply, updated} = module.handle_async(:refresh, {:ok, 2}, socket())
      assert revision(updated) == 1
      assert {:noreply, same} = module.handle_async(:refresh, {:ok, 2}, updated)
      assert revision(same) == 1
      assert {:noreply, ^same} = module.handle_async(:refresh, {:exit, :normal}, same)

      assert {:reply, %{state: %{count: 3}, revision: 2, ack_seq: 1}, _} =
               module.handle_event("inc", %{"_live_lift_seq" => 1}, same)
    end
  end

  defp socket, do: %Phoenix.LiveView.Socket{assigns: %{count: 0, id: "panel", __changed__: %{}}}
  defp revision(socket), do: Map.get(socket.assigns, :__live_lift_revision, 0)
end
