# LiveLift telemetry and browser errors

## Existing LiveLift wrapper

An opted-in LiveView or LiveComponent emits one server-side `[:live_lift, :component, :event]`
measurement for every event handled by the LiveLift wrapper. Its measurements
contain `duration` in native monotonic time units. Metadata contains
`component`, `event`, `marked?`, and `outcome` (`:ok`, `:duplicate`, `:gap`, or `:error`).
A literal handler name such as `"inc"` or `"reset"` is preserved. Names without
a literal `handle_event/3` clause (including dynamic names and unknown events)
are grouped as the atom `:other`, even on errors. This bounds the number of
event labels to the literal names in the component plus one. Neither event
parameters nor state values are recorded. LiveLift event-parameter validation
errors also omit request-provided field names; the standard `_target` field
can be identified. This does not redact exceptions raised by host code or
telemetry emitted by Phoenix.

```elixir
:telemetry.attach(
  "my-live-lift-events",
  [:live_lift, :component, :event],
  fn _name, %{duration: duration}, metadata, _config ->
    milliseconds = System.convert_time_unit(duration, :native, :microsecond) / 1_000
    MyApp.Metrics.observe(metadata.component, metadata.event, metadata.marked?,
      metadata.outcome, milliseconds)
  end,
  nil
)
```

Count events by component and event to find frequent interactions. Compare the
server duration with browser interaction measurements before choosing a handler
to migrate. The measurement covers the handler and LiveLift's authoritative
reply preparation; it does not include network latency, browser rendering, or
time spent in telemetry handlers. Telemetry handlers run synchronously, so keep
them short. The wrapper also records unmarked events on the same component,
which gives a local server baseline. This event does not instrument components
that have not opted into `use LiveLift`.

## Baseline before migration

Use Phoenix's native stop spans to count completed events and measure the
same server span before and after opt-in. Phoenix provides these spans on
existing LiveViews and LiveComponents. Select safe metadata instead of
forwarding the span's full metadata.

```elixir
:telemetry.attach_many(
  "my-phoenix-event-baseline",
  [
    [:phoenix, :live_component, :handle_event, :stop],
    [:phoenix, :live_view, :handle_event, :stop]
  ],
  fn
    [:phoenix, :live_component, :handle_event, :stop],
    %{duration: duration}, %{component: module, event: "inc"}, _ ->
      MyApp.Metrics.observe_native_event(module, "inc", duration)

    [:phoenix, :live_view, :handle_event, :stop],
    %{duration: duration}, %{socket: %{view: module}, event: "inc"}, _ ->
      MyApp.Metrics.observe_native_event(module, "inc", duration)

    _, _, _, _ ->
      :ok
  end,
  nil
)
```

The app's observer should increment a counter and record duration in
native time units, or convert it at the metrics boundary. Use an allowlist
of the events and modules you want to compare. Identify the deployment or
mode from app configuration. LiveLift's wrapper event overlaps Phoenix's
span, so use a separate metric for its duration and outcomes.

A local measurement of Phoenix's server span for the counter fixture
uses `LiveViewTest` to interleave 100 increments per variant after 20
warmups:

```sh
cd examples/demo
LIVE_LIFT_BENCH=1 mix test test/live_lift_demo_web/live/event_telemetry_test.exs --only telemetry_benchmark
```

## Browser comparison

Measure when the interaction changes the DOM and when the server
acknowledges it. The two times can differ with `@client true`. In the
server-only counter, the DOM update is the point where the server result
is observed.

```sh
cd bench
LIVE_LIFT_BENCH=1 npm run e2e -- --project=chromium --grep 'benchmark native component click latency'
```

The [browser probe](https://github.com/Manuel1471/LiveLift/blob/main/bench/e2e/support.mjs) starts the clock just before
dispatching the click in the page. It watches the counter's DOM and the
optimistic acknowledgment, and returns only elapsed times. For each CPU
profile, the benchmark discards five warmups per variant and interleaves
100 measurements per variant with alternating order. It runs in a fresh
Chromium process with 1x and 4x CPU settings and 75 ms of configured
LiveSocket latency simulation. Output includes min, median, p95, max and
interquartile range in milliseconds. This measures DOM availability and
acknowledgment on the fixture. It leaves browser timing collection out
of the application runtime.

Use the server event counts to choose a frequent, supported candidate.
Compare the server duration, DOM update and acknowledgment under the
same workload before deciding whether the local prediction is worthwhile.

## Client error reporting

When a lazy view fails to load or initialize, LiveLift shows a status
message and reports `LiveLift view failed to load` through the browser's
`reportError` API. An application can observe the standard window `error`
event with its existing error collector. Extract the application-controlled
message and choose which fields to forward. Browsers without `reportError`
receive the same diagnostic in the console.

The reported error omits the original exception and its cause. LiveLift keeps
ordinary LiveView events connected if the view chunk is unavailable. When
replay after reconnection fails, the hook restores the authoritative snapshot,
drops the conflicting queue and raises the fixed error
`LiveLift offline replay conflict; queued actions were dropped`.
LiveLift sends no client reports over the network. Applications choose whether
to collect them and where to send them.

The [browser test](https://github.com/Manuel1471/LiveLift/blob/main/bench/e2e/island_loading.spec.mjs)
captures the standard window event and checks its payload after an import
rejects with a private error message.

## Optional node metrics

For production counters without a custom telemetry handler, add
`LiveLift.Metrics` before your endpoint in the host application's supervision
tree. It is **not started by default**. No new port, remote integration,
dependency or periodically running poller is required.

```elixir
children = [
  LiveLift.Metrics,
  MyAppWeb.Endpoint
]
```

In a release console on the node, call `LiveLift.Metrics.snapshot()`. It returns
`{:ok, %{events: ..., duration: ...}}`; a stopped/not-yet-started collector yields
`{:error, :not_started}`, not a misleading zero. `events.marked.gap`, for
example, is the cumulative number of gaps seen by marked handlers. Duration
sums and inclusive bucket bounds in the snapshot are **nanoseconds**. Samples
update counters, sum and a single bucket in the same ETS operation. An entire
scrape is not a global freeze of concurrent events.

If you already have a **restricted internal** metrics route, append the binary
from `{:ok, text} = LiveLift.Metrics.prometheus()` to its response. Use the
existing network policy or authentication; do not add a public controller.
Serve `text/plain; version=0.0.4; charset=utf-8`. If collection is required
but disabled, make that visible to operators rather than reporting zeros.
If the telemetry application was restarted separately or the handler is
detached, both APIs return `{:error, :not_attached}` instead of stale data.
Restart the supervised collector to reattach; its counters start from zero.
This module does not install an HTTP route or send data.

The output has 42 fixed sample series per node, even when there are thousands
of components, event names or users. It exports:

- `live_lift_events_total{mode,outcome}`: `mode` is `marked` or `unmarked`;
  `outcome` is `ok`, `duplicate`, `gap` or `error`.
- `live_lift_event_duration_seconds{mode}`: histogram, with finite upper bounds
  at 1, 5, 10, 25, 50, 100, 250 and 1,000 ms. The exposition uses **seconds**.
- `live_lift_rollout_admissions_total{phase,mode,reason}`: 12 series covering
  static and connected admissions for managed rollouts. `client` pairs only
  with `canary`; `server` pairs with `control`, `unlisted`, `missing_cohort`,
  `invalid_policy` or `disabled`. An unmanaged mount emits no admission.
  Use `snapshot.rollout_admissions.connected.client.canary` (where `snapshot`
  is the unwrapped map) for a release-console check.

No event text, cohort token, user ID, component, payload, state or exception is retained.

Each collector restart resets the counts; scrape each node separately with
stable target labels, apply `rate` per series, then aggregate. Disabled
components, entirely local actions and network/browser delays are not
represented. If the rollout is turned off and this data disappears, that is
**not** evidence of recovery: check baseline Phoenix spans and the host SLO.

### Rollout alerts and first response

These are starter thresholds, not guarantees or a recommended SLO. Adapt to
your traffic and use your collector's target labels to select a single app and
environment (the examples use `job="my-app-canary"`). Compare canary and control
using the same host-side measurements where the control has no LiveLift events.

- **Errors:** start by investigating an error ratio above 1% over five minutes
  with at least 100 observed marked events. Require a sustained breach rather
  than paging after one event. For example:

  ```promql
  (
    sum(increase(live_lift_events_total{job="my-app-canary",mode="marked",outcome="error"}[5m]))
    / clamp_min(sum(increase(live_lift_events_total{job="my-app-canary",mode="marked"}[5m])), 1)
    > 0.01
  )
  and
  (sum(increase(live_lift_events_total{job="my-app-canary",mode="marked"}[5m])) >= 100)
  ```

- **Latency:** graph server-side p95 with
  `histogram_quantile(0.95, sum by (le) (rate(live_lift_event_duration_seconds_bucket{job="my-app-canary",mode="marked"}[5m])))`.
  Quantiles are bucket estimates, not exact measurements. Look at event counts
  and the share exceeding the largest finite bucket before interpreting p95.
  If the host is slow too, examine downstream work; if only the wrapper is
  slow, pause expansion and compare on the same compiled component.
- **Replay:** trend the rates of `gap` and `duplicate` separately. A duplicate
  after reconnect can be normal; repeated gaps alongside stuck UI or increased
  errors warrant checking reconnects, client/server asset versions and rollout
  cohorts. They are not automatically failed requests. For privacy, reproduce
  with synthetic data instead of logging event payloads.
- **Canary uptake:** compare connected admissions with reason `canary` against
  connected admissions for the same targeted hosts; inspect `missing_cohort`
  and `invalid_policy` separately before increasing the rollout percentage.
  Static and connected phases can describe the same visit. Reconnects and
  multiple components also create admissions: these are **not unique users**.
  Unlisted modules and deliberate controls can dominate a fleet-wide ratio.
- **No samples:** verify scrape health, the collector on each node, the selected
  job, whether components are enabled, and whether the interaction reaches
  the server. A healthy but idle collector exports all its series at zero.

### Measuring instrumentation overhead locally

From the source checkout run
`ERL_FLAGS="+S 4:4" MIX_ENV=test mix run bench/server_metrics.exs`.
It prints wall times for batches of 160,000 synthetic, same-label emissions
with one and eight writers, with and without collection; it also checks no
events are lost. It does not measure user latency, a real Phoenix handler,
the network, or production capacity.

The opt-in collector partitions internal counters into 16 fixed stripes to
avoid serializing every scheduler on the busiest label. Scrapes merge these
into the same 42 series; neither memory nor labels grow with request count.
This trades a small fixed allocation and some single-writer overhead for
lower contention with concurrent writers. Measure on your own workload.
