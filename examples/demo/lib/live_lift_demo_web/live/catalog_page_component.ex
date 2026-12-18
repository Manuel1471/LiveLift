defmodule LiveLiftDemoWeb.CatalogPageComponent do
  use Phoenix.LiveComponent
  use LiveLift

  def render(assigns) do
    ~H"""
    <section aria-label="Catalog results">
      <output aria-label="Pinned product" aria-live="polite">{@selected}</output>
      <ul>
        <li :for={item <- @items} id={item.key}>
          <span>{item.name}</span>
          <button type="button" phx-click="pin" phx-value-name={item.name} phx-target={@myself}>Pin</button>
        </li>
      </ul>
    </section>
    """
  end

  @client :local
  def handle_event("pin", params, socket),
    do: {:noreply, assign(socket, :selected, params["name"])}
end
