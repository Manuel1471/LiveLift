defmodule LiveLift.KeysetPage do
  @moduledoc """
  A bounded server-side window for a LiveView or LiveLift component.

  `fetch/4` requests one look-ahead row and builds a forward cursor from the
  last *visible* row. Only pass `page.items` into the client state. This helper
  does not depend on Ecto, count the data set, or perform an offset scan.

  Supply a stable, strictly ordered query (for example `inserted_at, id`)
  and use the same fields, including the unique tie-breaker, in its exclusive
  cursor predicate and cursor callback. Apply authorization, filters, order and
  limit at the source, not after a full fetch. A cursor is a position, never
  proof of authorization. The application validates URL tokens and scopes them
  to the current query. Read-only browsing is not point-in-time isolation.

      page = LiveLift.KeysetPage.fetch(nil, 25, &Catalog.after_id/2, & &1.id)
      # Catalog.after_id(cursor, 26) returns up to 26 ordered records.
      # page.next_cursor == nil means no further page was observed.
  """

  @enforce_keys [:items, :next_cursor]
  defstruct [:items, :next_cursor]

  @type t(item, cursor) :: %__MODULE__{items: [item], next_cursor: cursor | nil}

  @doc """
  Returns up to `size` rows (1..100) plus the next cursor, if any.

  `fetch_rows.(cursor, size + 1)` returns ordered rows strictly after the
  cursor (`nil` means the first page). The helper reads at most `size + 1`
  elements of a lazy source. It cannot undo work a callback performed eagerly.
  `cursor_for.(row)` must return a non-nil position that advances the query.
  Source errors are not converted to an empty page.
  """
  @spec fetch(
          cursor | nil,
          pos_integer(),
          (cursor | nil, pos_integer() -> Enumerable.t()),
          (item -> cursor)
        ) ::
          t(item, cursor)
        when item: term(), cursor: term()
  def fetch(cursor, size, fetch_rows, cursor_for)
      when is_integer(size) and size in 1..100 and is_function(fetch_rows, 2) and
             is_function(cursor_for, 1) do
    rows = cursor |> fetch_rows.(size + 1) |> Enum.take(size + 1)
    {items, extra} = Enum.split(rows, size)

    next =
      case extra do
        [] ->
          nil

        [_] ->
          value = cursor_for.(List.last(items))

          if is_nil(value) or value == cursor,
            do: raise(ArgumentError, "the cursor must be non-nil and advance beyond this page")

          value
      end

    %__MODULE__{items: items, next_cursor: next}
  end

  def fetch(_, _, _, _),
    do: raise(ArgumentError, "expected a page size in 1..100, a query/2 and a cursor/1")
end
