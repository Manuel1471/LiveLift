defmodule LiveLift.SsrListBufferTest do
  use ExUnit.Case, async: true

  alias LiveLift.Template

  test "large nested lists retain ordering, Unicode and escaping with per-scope keys" do
    tree =
      Template.compile("""
      <section :for={group <- @groups} :key={group.id}>
        <span :for={item <- group.items} :key={item.id}>{item.label}</span>
      </section>
      """)

    groups =
      for group <- 1..4 do
        items = for id <- 1..251, do: %{id: id, label: "🍎 #{group}<#{id}>"}
        %{id: "group-#{group}", items: items}
      end

    assert {:safe, html} = Template.render_server(tree, %{groups: groups})
    assert is_binary(html)

    labels =
      Regex.scan(~r/<!--live-lift:text-->([^<]*)<!--live-lift:end-->/u, html,
        capture: :all_but_first
      )

    assert labels == for(group <- 1..4, id <- 1..251, do: ["🍎 #{group}&lt;#{id}&gt;"])
  end

  test "a late numeric/string collision cannot be hidden by a conditional" do
    tree =
      Template.compile(~s(<li :for={row <- @rows} :key={row.id} :if={row.visible}>{row.id}</li>))

    rows = Enum.map(1..1_000, &%{id: &1, visible: true})

    assert_raise ArgumentError, "duplicate client list key: 1000", fn ->
      Template.render_server(tree, %{rows: rows ++ [%{id: "1000", visible: false}]})
    end
  end
end
