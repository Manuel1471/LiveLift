# Experimental production limits

## Verified

- **Native adoption.** Ordinary LiveComponents and routed LiveViews can opt in
  supported handlers. The migration diff, compiler diagnostics, audit task,
  and parity command were exercised in a generated Phoenix app. The
  [native guide](native-livecomponent.md) lists the bounded template, handler,
  timer, and form support.
- **Installation and assets.** The Mix and Igniter installers used the
  public Hex release in fresh Phoenix apps. Migration, parity, and asset build
  and deploy checks passed. Chromium, Firefox, and WebKit exercised the
  runtime shipped in Hex. The [release verification](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/6-public-registry.md)
  records the commands.
- **Browser behavior.** The suite exercises reordering, duplicates,
  reconnects, native form events, keyed focus, selected field drafts,
  and the development inspector in Chromium, Firefox, and WebKit. The
  [expiry spike](https://github.com/Manuel1471/LiveLift/blob/main/docs/offline-expiry-browser-spike.md)
  records the focused reconnect commands for deployed assets.
- **Operational controls.** Global and per-component `:live_lift` switches
  restore server-only rendering for new mounts. Active clients reload after
  their next synchronized marked event receives the disabled reply. The [security model](security.md) documents the trust
  boundary and internal XSS review.
- **Performance.** CI checks the shared hook against the current 10,000-byte budget.
  On 2026-12-11 (local `1.0.0` preparation on macOS arm64, Elixir 1.20.2 / OTP 29,
  Node v26.5.0) it measured 8,877 bytes gzip, leaving 1,123 bytes under the cap.
  In the same pass, `python3 bench/island_bundle.py` measured 66,766 gzip bytes
  eager and 56,167 gzip bytes split across 10 deferred chunks, and transitive
  `@helpers` tree-shaking reduced minimal native `Counter` helper output from
  18,996 to 2,303 bytes (-87.9%). The [expiry check](https://github.com/Manuel1471/LiveLift/blob/main/docs/offline-expiry-browser-spike.md)
  covers reconnect behavior. The
  [runtime size check](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/7-runtime-budget.md)
  records the toolchain, history, and reproduction command. The [native event measurements](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/6-event-telemetry.md)
  record server cost and browser latency for the measured fixture.
  The [snapshot measurement](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/unchanged-snapshot-optimization.md)
  covers browser CPU for duplicate revisions. The local-action demo checks
  that preview events produce no outbound LiveView messages after mount.

## Compatibility

CI is configured for Elixir 1.18 with OTP 27 and Elixir 1.20 with OTP 29,
using Node 22. Both stable lanes run against the repository lockfiles, which
pin Phoenix LiveView 1.2.18. The compatibility workflow covers 1.2.17 and
1.2.18 with both parser paths in the library tests and a fresh Phoenix app.
The app verifies both
asset builds and the client/server round trip in Chromium, Firefox, and
WebKit. A weekly advisory workflow checks LiveView `main`, records the
upstream commit, and runs both parser paths. Push and pull request runs
report advisories. The weekly and manual runs surface failures in Actions.

LiveLift requires LiveView `~> 1.2.17` (at least 1.2.17, below 1.3.0).
Use 1.2.18 or a newer audited 1.2.x patch for deployment. Versions through
1.2.16 are affected by a [published security advisory](https://cna.erlef.org/cves/CVE-2026-134907.html)
and are no longer CI targets. Hex listed [no advisories affecting 1.2.18](https://hex.pm/packages/phoenix_live_view/1.2.18/advisories)
on 2026-12-17. Audit your application's resolved lockfile with
`mix hex.audit` using Hex 2.5.1 or newer. This checks both retired packages
and security advisories. The published subset uses a bounded
fallback when the internal LiveView template parser
is unavailable. On the pinned public corpus, both paths produced identical
trees for all 158 templates that compiled in isolation. Both rejected the
remaining templates. See the
[compatibility evidence](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/7-liveview-compatibility.md).

The package declares Elixir `~> 1.15`; that requirement is not a claim
that every Elixir/OTP pairing it permits has a CI job. Node 22 is the CI
build/test version, not a Node process required by browsers in production.

### Upgrade and rollback in a rolling deployment

1. Keep a deployable copy of the **previous release and its digested
   assets**. In the adopter's app, update the pinned LiveLift dependency
   and lockfile together, run the app's own parity cases and tests, then
   run its production assets pipeline (normally `MIX_ENV=prod mix assets.deploy`).
   Deploy the BEAM release, static manifest, generated registry and its
   matching runtime as one version. Leave previous digests available to
   tabs still loading old bundles; do not overwrite a stable asset URL in place.
2. Start with one non-critical component and a small cohort. Compare errors,
   time to visible response, time to server confirmation and payload size to
   the same interaction with prediction disabled. Exercise reconnect, an open
   tab across the rollout, and a server-only save before widening the cohort.
   Decide rollback thresholds against the application's own baseline in advance.
3. If the opt-in misbehaves, set `:disabled_components` for that component
   or `config :live_lift, enabled: false` globally on **every** serving
   instance. Reload the app configuration or restart the instances as your
   deployment requires. Reload open pages to apply the switch immediately;
   do not wait for local-only actions to notice a server setting.
4. For a binary rollback, redeploy the prior release **with its original
   assets and lockfile** only if its dependencies are still safe. Otherwise
   keep LiveLift disabled on the patched release. On a fresh tab and one
   reloaded from before the rollback, verify the server renders the page, a real server action
   saves, and the browser requests only digests the deployment can serve.
   Keep the feature disabled until those checks and app metrics recover.

### Browser requirements

The shared hook uses `Object.hasOwn` and `Array.prototype.at`. Operations
that count or split graphemes also use `Intl.Segmenter`, including
`String.length/1` and changeset length validation. These are the first
desktop versions with each API available.

| Browser | `Object.hasOwn` | `Array.prototype.at` | `Intl.Segmenter` |
| --- | ---: | ---: | ---: |
| Chrome | 93 | 92 | 87 |
| Firefox | 92 | 90 | 125 |
| Safari | 15.4 | 15.4 | 14.1 |

Sources are the browser compatibility data for [Object](https://github.com/mdn/browser-compat-data/blob/main/javascript/builtins/Object.json),
[Array](https://github.com/mdn/browser-compat-data/blob/main/javascript/builtins/Array.json)
and [Intl.Segmenter](https://github.com/mdn/browser-compat-data/blob/main/javascript/builtins/Intl/Segmenter.json).
The Playwright suite verifies its pinned browser versions. The table
reports API availability. End-to-end support for the historical versions
depends on the rest of the app and its asset build.

Without `Object.hasOwn`, the hook can fail during mounting. Without
`Intl.Segmenter`, grapheme-dependent marked actions raise in the browser
and can leave the event unsubmitted. A regular counter can still predict
without `Intl.Segmenter`. Keep grapheme-dependent handlers on LiveView
when serving clients without it. For broader compatibility, use the
[server-only switches](native-livecomponent.md#server-only-mode)
before mounting LiveLift. The browser suite verifies that Phoenix
validates and saves the same Unicode text with both APIs removed and
LiveLift disabled for the demo.

## Acceptance for 1.0

| Requirement | Evidence to record |
| --- | --- |
| Public API frozen for a LiveView cycle | Record the baseline LiveLift commit, the public surface being frozen, and the LiveView releases covered. |
| Zero parity differences | Run the Elixir and generated JavaScript harness on the proposed release. Record the SHA and test outcomes. |
| Two applications in production | **Waived by maintainer on 2026-12-11** for local `1.0.0` preparation. Pilot reporting instructions below remain available for adopters. |
| Independent review | Record a security audit or a cross-review against the release candidate and resolve its findings. (External third-party audit not executed locally.) |
| Documentation for LiveView developers | Have developers install and reverse an opt-in using the published guide. Record unclear steps and their corrections. |

On 2026-12-11, `1.0.0` was prepared locally (`mix.exs`, `assets/package.json`,
`CHANGELOG.md`, and `docs/phoenix-integration.md` updated to `1.0.0`) after the
maintainer explicitly waived the two-production-pilot-applications requirement.
Local verification on macOS arm64 (Elixir 1.20.2 / OTP 29, Node v26.5.0) passed:
194 Mix tests with the default parser and 194 with `LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1`,
46/46 runtime tests in `assets`, 9 demo Mix tests and 57 demo parity cases across
10 modules, and 318 Playwright E2E tests (36 opt-in benchmarks skipped, 0 failed)
across Chromium, Firefox, and WebKit. External and human-only checks remain not
executed locally: manual screen-reader / assistive-technology session, external
third-party security audit, and the hosted scheduled LiveView `main` cron run.

The Phase 7 provenance check passed for the public `0.1.0-rc.2` Hex archive.
[Release verification](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/7-hex-release-policy.md#verified-public-release).
The [release policy](https://github.com/Manuel1471/LiveLift/blob/main/docs/release.md)
covers versioning, deprecations, and the public verification commands.

### Pilot evidence

1. **Choose one existing interaction.** Follow the
   [guide for an existing app](phoenix-integration.md#adopt-livelift-in-an-existing-phoenix-app).
   Record the LiveLift, LiveView, Elixir and OTP versions, the event mode,
   time spent integrating, and any step that needed extra help. Describe
   the interaction in a few words, such as “filter a list” or “edit a row.”
2. **Measure the server-only baseline and the opt-in.** Keep the browser,
   network profile and interaction comparable. Record the observation
   window and sample count per mode. For each, report median and p95
   time from input to visible DOM update in milliseconds. For an
   optimistic handler, also record time to server confirmation separately.
   Report completed server events per sampled interaction and errors with
   their denominator. Use the same Phoenix telemetry spans in both modes
   for a comparable measure of server work.
   [Telemetry and browser measurement](telemetry.md#baseline-before-migration).
   If the interaction sends large snapshots, compare application payload
   bytes per event in both modes.
   [WebSocket payload benchmark](https://github.com/Manuel1471/LiveLift/blob/main/docs/row-edit-websocket-spike.md).
3. **Exercise reconnect and rollback.** In staging, interrupt the connection
   during an edit and check the final visible state after reconnect.
   Disable the opt-in with the
   [server-only switch](native-livecomponent.md#server-only-mode) and verify
   an existing server action still saves. Record the expected and
   observed behavior. If the opted-in interaction runs in production,
   record the deployment scope and window, and whether rollback was
   needed there.
4. **Send a redacted summary.** Use the
   [pilot report form](https://github.com/Manuel1471/LiveLift/issues/new?template=liveview-pilot.yml)
   with aggregate timings and counts. Keep event parameters, state, user
   identifiers and private logs out of the report. Staging and production
   pilot reports remain welcome to build real-world evidence, though the
   maintainer waived the two-production-app gate for 1.0.0 on 2026-12-11.

The [roadmap](https://github.com/Manuel1471/LiveLift/blob/main/ROADMAP.md) tracks the gates in order.

## Accessibility

Use native buttons for `phx-click` and native form controls for changes and
submissions. These controls support keyboard activation. The demo labels its
inputs, exposes changing counts with `aria-live`, and retains the active input
when keyed rows move. App authors must still give controls accessible names,
test their own components with assistive technology, and avoid using color
alone to communicate state. Chromium, Firefox and WebKit integration tests
verify focus retention and run axe WCAG A/AA checks on the demo. No automated
screen-reader audit is claimed.

The deployed [keyboard tests](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/7-browser-operability.md#keyboard-interaction)
verify activation, editing, server saves, and tab order after reordering.
The counter exposes named live status regions for the count and result.

Run the real-browser suite with `cd bench && npm ci && npx playwright install
chromium firefox webkit && npm run e2e`. It checks client/server updates, editing and focus,
server/client DOM equivalence after a render, and the demo's axe results.
The suite also mounts 100 opted-in components on one page and verifies that
their events and state remain independent in all three browsers. Assistive
technology and production deployment are not yet covered.

## Source maps

`mix live_lift.compile` writes a registry source map in eager mode. Split
mode writes a map for each generated view module. Both embed the original
Elixir and HEEx sources. View entries and templates point to their `~H`
sigil or the start of their colocated `.html.heex` file.
Generated native actions point to their `handle_event/3` definition and to
the line of the action's outer expression when the compiler has that
location. A timer's initiating handler has a mapping. Nested expressions,
expanded helpers, and delayed callbacks have no individual segments.
The tests resolve eager and split mappings using Node's source-map API.

The demo's `assets.build` emits external bundle maps for development.
`assets.deploy` removes those maps and bundles left by the dev watcher
that embed inline maps before Phoenix builds the public manifest. The
compiler's private maps stay under `assets/js`. Custom bundlers control
which maps they consume and publish. See the
[deployment check](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/7-deployed-source-maps.md).

## Benchmarks

The November 27 review baseline passed all 11 opt-in benchmark checks.
The current measurements cover counter response and server confirmation,
1,000-row edits and reorders, startup with 100 components, and listener
cleanup after repeated navigation.
[Commands and measured limits](https://github.com/Manuel1471/LiveLift/blob/main/docs/progress/7-review-performance.md).

Run `mix run bench/benchmark.exs` from the repository root. It measures 100
server renders each for keyed lists of 10, 100 and 1,000 elements, plus 10,000
invocations of the same increment action in Elixir and generated JavaScript.
The code warms each path once and reports median and p95 microseconds. Results
from an Apple M4 Mac, Elixir 1.20.2 / OTP 29 / Node 26.5.0 on 2026-11-06:

| Operation | Median | p95 |
| --- | ---: | ---: |
| Initial server render, 10 rows | 8.54 µs | 10.83 µs |
| Initial server render, 100 rows | 89.63 µs | 128.25 µs |
| Initial server render, 1,000 rows | 902.71 µs | 1,025.54 µs |
| Increment action, Elixir | 0.041 µs | 0.042 µs |
| Increment action, JavaScript | 0.125 µs | 0.167 µs |

These are local compute measurements. They do not include DOM reconciliation,
network latency, memory, concurrent users, or LiveView diff transport; the
Elixir and JavaScript timers have different overhead. They cannot establish
that one architecture is faster in a real application. Use LiveLift for small,
pure interactions that benefit from immediate client response while LiveView
continues to own server workflows. Benchmark the complete app before making a
production performance claim.

The [performance and adoption check](https://github.com/Manuel1471/LiveLift/blob/main/docs/performance-and-adoption.md) measures the
bundle cost, a parent LiveView event, and keyed DOM work separately.
