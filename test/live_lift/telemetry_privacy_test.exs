defmodule LiveLift.TelemetryPrivacyTest do
  use ExUnit.Case, async: true

  defmodule Inbox do
    use Phoenix.LiveComponent
    use LiveLift

    def render(assigns) do
      ~H"""
      <button phx-click="inc" phx-target={@myself}>{@count}</button>
      """
    end

    @client true
    def handle_event("inc", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
    def handle_event("refresh", _params, socket), do: {:noreply, socket}
    def handle_event("select:" <> row, _params, socket), do: {:noreply, assign(socket, :row, row)}
  end

  @event [:live_lift, :component, :event]

  def capture(@event, measurements, %{component: Inbox} = metadata, owner) when owner == self(),
    do: send(owner, {:observation, measurements, metadata})

  def capture(_, _, _, _), do: :ok

  setup do
    id = {__MODULE__, make_ref()}
    :ok = :telemetry.attach(id, @event, &__MODULE__.capture/4, self())
    on_exit(fn -> :telemetry.detach(id) end)
    %{socket: %Phoenix.LiveView.Socket{assigns: %{id: "inbox", count: 1, __changed__: %{}}}}
  end

  test "static handlers retain their labels and dynamic handlers share a single label", %{
    socket: socket
  } do
    assert {:reply, _, _} = Inbox.handle_event("inc", %{}, socket)
    assert_receive {:observation, _, %{event: "inc", marked?: true, outcome: :ok}}
    assert {:noreply, _} = Inbox.handle_event("refresh", %{}, socket)
    assert_receive {:observation, _, %{event: "refresh", marked?: false, outcome: :ok}}

    for row <- ["draft_23", "draft_94"] do
      assert {:noreply, updated} = Inbox.handle_event("select:" <> row, %{}, socket)
      assert updated.assigns.row == row
      assert_receive {:observation, %{duration: duration}, metadata}
      assert is_integer(duration)
      assert metadata == %{component: Inbox, event: :other, marked?: false, outcome: :ok}
    end

    assert_raise FunctionClauseError, fn -> Inbox.handle_event("removed-button", %{}, socket) end
    assert_receive {:observation, _, %{event: :other, marked?: false, outcome: :error}}
  end

  test "native form paths charge UTF-8, each dot, and one leaf", %{socket: socket} do
    # 7 bytes for the key, three dots, four UTF-8 segments.
    path = ["a", "b", "c", String.duplicate("é", 32_761) <> "z"]
    params = %{"_target" => path}
    assert {:reply, %{state: %{count: 2}}, _} = Inbox.handle_event("inc", params, socket)

    assert_raise ArgumentError, "LiveLift event parameter size limit exceeded", fn ->
      Inbox.handle_event("inc", %{"_target" => List.update_at(path, 3, &(&1 <> "z"))}, socket)
    end

    fields = Map.new(1..63, &{"a#{&1}", "v"})
    with_target = Map.put(fields, "_target", ["a", "b"])
    assert {:reply, %{state: %{count: 2}}, _} = Inbox.handle_event("inc", with_target, socket)

    assert_raise ArgumentError, "LiveLift event parameter limit exceeded", fn ->
      Inbox.handle_event("inc", Map.put(with_target, "extra", "v"), socket)
    end

    assert_raise ArgumentError, "unsupported LiveLift event parameter: _target", fn ->
      Inbox.handle_event("inc", %{"_target" => [<<255>>]}, socket)
    end
  end

  test "LiveLift validation exceptions omit arbitrary form keys and values", %{socket: socket} do
    for {params, expected} <- [
          {%{"personal note" => "sample value"}, "unsafe LiveLift event parameter"},
          {%{"personal_note" => ["sample value"]}, "unsupported LiveLift event parameter"},
          {%{"_target" => []}, "unsupported LiveLift event parameter: _target"}
        ] do
      assert_raise ArgumentError, expected, fn -> Inbox.handle_event("inc", params, socket) end
      assert_receive {:observation, _, %{event: "inc", marked?: true, outcome: :error}}
    end
  end
end
