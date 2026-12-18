defmodule LiveLiftDemoWeb.PagedCatalogTest do
  use LiveLiftDemoWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  test "a connected visitor changes pages, ends the catalog, and restarts", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/paged-catalog")
    assert has_element?(view, "#product-25")
    refute has_element?(view, "#product-26")
    view |> element("#catalog-next") |> render_click()
    assert_patch(view, "/paged-catalog?after=25")
    assert has_element?(view, "#product-26")
    refute has_element?(view, "#product-25")
    render_patch(view, "/paged-catalog?after=99975")
    assert has_element?(view, "#product-100000")
    refute has_element?(view, "#catalog-next")
    view |> element("#catalog-first") |> render_click()
    assert has_element?(view, "#product-1")
  end

  test "last cursor is empty and invalid query starts from the first page", %{conn: conn} do
    {:ok, view, _} = live(conn, "/paged-catalog?after=100000")
    assert has_element?(view, "p", "No more products.")
    refute has_element?(view, "#catalog-next")
    render_patch(view, "/paged-catalog?after=none")
    assert has_element?(view, "#product-1")
  end
end
