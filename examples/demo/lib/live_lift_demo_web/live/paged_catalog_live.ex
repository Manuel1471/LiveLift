defmodule LiveLiftDemoWeb.PagedCatalogLive do
  use LiveLiftDemoWeb, :live_view

  @last_id 100_000
  @page_size 25

  @impl true
  def mount(_params, _session, socket), do: {:ok, socket}

  @impl true
  def handle_params(params, _, socket) do
    after_id = parse_cursor(params["after"])

    page =
      LiveLift.KeysetPage.fetch(
        after_id,
        @page_size,
        fn previous, limit ->
          first = (previous || 0) + 1
          last = min(@last_id, first + limit - 1)
          # A bounded arithmetic source, in place of WHERE id > $cursor ORDER BY id LIMIT $limit.
          if first <= last,
            do: Enum.map(first..last, &%{id: &1, key: "product-#{&1}", name: "Product #{&1}"}),
            else: []
        end,
        & &1.id
      )

    {:noreply, assign(socket, page: page, after_id: after_id || 0)}
  end

  defp parse_cursor(value) when is_binary(value) and byte_size(value) <= 6 do
    case Integer.parse(value) do
      {n, ""} when n in 1..@last_id -> n
      _ -> nil
    end
  end

  defp parse_cursor(_), do: nil

  @impl true
  def render(assigns) do
    ~H"""
    <main>
      <h1>Paged catalog</h1>
      <p :if={@page.items == []}>No more products.</p>
      <p>
        Browse 100,000 sample products, 25 at a time. Pinning a product is a preview on this page.
      </p>
      <.live_component
        module={LiveLiftDemoWeb.CatalogPageComponent}
        id={"catalog-#{@after_id}"}
        items={@page.items}
        selected="None"
      />
      <nav aria-label="Catalog pages">
        <.link :if={@after_id > 0} id="catalog-first" patch={~p"/paged-catalog"}>First page</.link>
        <.link
          :if={@page.next_cursor}
          id="catalog-next"
          patch={~p"/paged-catalog?#{[after: @page.next_cursor]}"}
        >Next page</.link>
      </nav>
    </main>
    """
  end
end
