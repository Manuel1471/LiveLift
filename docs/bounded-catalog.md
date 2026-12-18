# Bounded catalog windows

A client interaction should not require shipping all of a customer's data.
Use `LiveLift.KeysetPage.fetch/4` in the **parent LiveView**, not a marked
handler. The helper tells the source to read at most the requested visible
size plus one and hands back just the visible rows and an optional cursor.
A blank or exact last page does not produce a spurious Next button.

## Try the real example

Run the demo and visit `/paged-catalog`. The source represents 100,000
products without allocating them up front. Each page renders at most 25.
Pin a row, go to the next page, reload, and use your browser's Back button.
The URL bookmarks the server-owned window; pinning is a page-local preview.
The Next link is a normal link even before LiveView connects.

## Feed it from a database

```elixir
def visible_page(tenant_id, cursor) do
  # cursor is nil or an integer validated by the host before calling.
  LiveLift.KeysetPage.fetch(cursor, 25, fn after_id, limit ->
    query = from(p in Product, where: p.tenant_id == ^tenant_id,
      order_by: [asc: p.id], limit: ^limit, select: %{id: p.id, name: p.name})
    query = if is_nil(after_id), do: query, else: from(p in query, where: p.id > ^after_id)
    Repo.all(query)
  end, & &1.id)
end
```

The source, not the helper, must push authorization, ordering, filtering and
the limit into the query. Use a matching index such as `(tenant_id, id)`.
For non-unique sorts use a composite cursor, e.g. `{inserted_at, id}`, an
equivalent exclusive predicate, and a matching index. Restrict decoded
cursor types and scope them to the active tenant/sort/filter; reset the
cursor when the query changes. An ID or a signed token never authorizes a
row. Concurrent changes can move records between pages; use an application
snapshot if you need a consistent export. This is not a record cap on other
components, a total count, or a substitute for an efficient SQL query. Also
keep projected fields small: a page of 25 unbounded strings is not bounded
in bytes.

## Reproducible local capacity check (repository)

```sh
cd examples/demo
MIX_ENV=test ERL_FLAGS='+S 2:2' mix run ../../bench/catalog_capacity.exs
```

After 20 warmups, the gate checks page contents and measures 600 serial,
disconnected HTTP GETs through the real Phoenix endpoint using Plug.Test.
It mixes first, final and interior pages; they all must return exactly 25
correct rows. It emits one JSON record with p50, p95, p99 server render
microseconds, the maximum **uncompressed full HTML body** size, environment
and thresholds. Exit status is nonzero on regression. Defaults: p95 ≤5 ms,
body ≤16 KiB. Override budget and sample count for your CI worker:

```sh
LL_CAPACITY_SAMPLES=4000 LL_CAPACITY_MAX_P95_US=4000 LL_CAPACITY_MAX_BYTES=14000 \
  MIX_ENV=test ERL_FLAGS='+S 2:2' mix run ../../bench/catalog_capacity.exs
```

This repeated local check does not simulate thousands of sockets, database
round trips, user-facing latency, browser memory or production traffic.
Separately measure query plans, connected latency, WebSocket frame bytes,
reconnects and BEAM memory for your actual dataset before expanding a rollout.

For an optional **connected** browser check, run from `bench` after installing
its Playwright browsers:

```sh
LIVE_LIFT_CATALOG_SOAK=1 npm run e2e -- e2e/paged_catalog.spec.mjs
```

One tab pins a product and changes pages 80 times. Each transition must settle
with one ready island, 25 visible rows, no prior-page row or selection and no
uncaught page error. It prints local click-to-ready p50/p95 (sampled on
animation frames); it does not measure peak memory or establish a capacity
limit for simultaneous users.
