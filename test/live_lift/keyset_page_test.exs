defmodule LiveLift.KeysetPageTest do
  use ExUnit.Case, async: true
  alias LiveLift.KeysetPage, as: Page

  test "empty and exact end do not advertise another page" do
    for rows <- [[], [1], [1, 2]] do
      assert %Page{items: ^rows, next_cursor: nil} =
               Page.fetch(nil, 2, fn nil, 3 -> rows end, fn _ -> flunk("no cursor needed") end)
    end
  end

  test "tuple cursor preserves a stable tie-breaker without gaps across pages" do
    rows = [{11, 1}, {11, 2}, {11, 3}, {12, 4}, {12, 5}]

    fetch = fn previous, limit ->
      rows |> Stream.drop_while(&(previous != nil and &1 <= previous)) |> Enum.take(limit)
    end

    assert %{items: [a, b], next_cursor: b} = Page.fetch(nil, 2, fetch, & &1)
    assert %{items: [c, d], next_cursor: d} = Page.fetch(b, 2, fetch, & &1)
    assert %{items: [e], next_cursor: nil} = Page.fetch(d, 2, fetch, & &1)
    assert [a, b, c, d, e] == rows
  end

  test "bounds consumption even for an infinite lazy source" do
    source = fn nil, 101 ->
      Stream.iterate(1, &(&1 + 1)) |> Stream.each(&send(self(), {:read, &1}))
    end

    assert %{items: items, next_cursor: 100} = Page.fetch(nil, 100, source, & &1)
    assert Enum.count(items) == 100
    assert_received {:read, 101}
    refute_received {:read, 102}
  end

  test "invalid sizes fail before querying, invalid cursors do not loop and source errors propagate" do
    for size <- [0, -1, 101, "25", 2.5] do
      assert_raise ArgumentError, fn -> Page.fetch(nil, size, fn _, _ -> flunk() end, & &1) end
    end

    for bad <- [nil, :previous] do
      assert_raise ArgumentError, fn ->
        Page.fetch(:previous, 1, fn _, _ -> [1, 2] end, fn _ -> bad end)
      end
    end

    assert_raise RuntimeError, "offline", fn ->
      Page.fetch(nil, 5, fn _, _ -> raise "offline" end, & &1)
    end
  end
end
