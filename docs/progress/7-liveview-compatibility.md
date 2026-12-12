# Phase 7 — LiveView compatibility and dependency audit

The compatibility workflow now exercises the same fresh Phoenix consumer
on LiveView 1.2.0 and 1.2.15. The generator, library tests and browser
tests run under the pinned dependency for each job. The consumer applies
the documented migration and checks initial server HTML, immediate
prediction, the server acknowledgment, and an unmarked save using the
deployed assets.

## Local verification

On 2026-11-24, both consumer runs passed on macOS 26.5.2 (arm64), Elixir
1.20.2, OTP 29, Node 26.5.0, and Phoenix generator 1.8.16.

```sh
LIVE_LIFT_LIVE_VIEW_VERSION='== 1.2.0' LIVE_LIFT_CONSUMER_BROWSER_PORT=4047 \
  sh test/integration/phoenix_consumer.sh
LIVE_LIFT_LIVE_VIEW_VERSION='== 1.2.15' LIVE_LIFT_CONSUMER_BROWSER_PORT=4049 \
  sh test/integration/phoenix_consumer.sh
```

Each command passed four parity cases, both asset aliases and the browser
probe in Chromium 158.0.8127.18, Firefox 159.0 and WebKit 27.2.
The workflow config targets Elixir 1.18 and OTP 27 on GitHub-hosted Linux.

Hex reported advisories in the previous locks. Updating both locks to
LiveView 1.2.15, Phoenix 1.8.17 and Plug 1.20.4 resolved the advisories
reported by `mix hex.audit` at the time of verification. LiveView 1.2.0
remains a compatibility test fixture. See the
[Phoenix LiveView advisories](https://hex.pm/packages/phoenix_live_view/advisories).

With the updated locks, `mix test` passed 148 cases in the library and
9 in the demo. The demo passed 56 handler parity cases and 15 targeted
browser tests for event measurement, split asset loading and local
actions using deployed assets. The local Igniter and asset packaging
regression checks also passed.

### Both parsers on both pinned releases

On 2026-11-26, clean extractions of `b5617af` ran the full library suite
with both parser paths against each pinned release. Both paths passed 175
tests on 1.2.0 and 175 on 1.2.15. The run used Elixir 1.20.2 and OTP 29.0.3
on Apple M4. The compatibility workflow now runs both parser passes for
each pin on Elixir 1.18 and OTP 27.

The generated multiline registry matched Phoenix in all 17 initial
cases and 40 updates per browser on both pinned LiveView releases. The
textarea edit checks passed in Chromium 158, Firefox 159, and WebKit 27.2.
The compatibility workflow now repeats these browser checks on each pin.
The 1.2.0 consumer also passed adoption and reversal with the fallback
forced and with deployed assets in all three browsers.

From a disposable extraction, remove the copied lockfile and run with an
exact LiveView requirement. Repeat with `1.2.15`:

```sh
export LIVE_LIFT_LIVE_VIEW_VERSION='== 1.2.0'
mix deps.get
npm ci --prefix bench
mix test
LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test
mix compile
node bench/preformatted_text_spike.mjs --verify
```

### Linux verification after the class parity fix

On 2026-11-26, the clean source at `84ef091` passed 176 library tests
with each parser on LiveView 1.2.0 and 1.2.15. Each run also passed the
demo parser comparison, the LiveView API spike and 35 Node tests.
These runs used Linux ARM64, Elixir 1.18.4, OTP 27 and Node 22.23.5.
They repeat the library and parser steps above.

On macOS with deployed assets, Chromium, Firefox and WebKit passed nine
checks covering native class commands, server/browser DOM equivalence and
form updates. The demo passed nine Elixir tests and 57 handler parity
cases. [Class binding regression and browser comparison](7-heex-fuzzing.md#empty-native-class-attributes).

### Linux x86-64 compatibility

On 2026-11-26, a clean Git archive of `473c37f` passed 176 library tests
with each parser on LiveView 1.2.0 and 1.2.15. Both pins also passed the
format check, the demo parser comparison, the four LiveView API spike
checks and 35 Node tests.

The first emulated x86-64 attempt stopped while Mix loaded the MIME
dependency project. The successful runs used Docker's `linux/amd64`
platform, Elixir 1.18.4, OTP 27 (ERTS 15.2.7.14), Node 22.23.5 and
`ERL_FLAGS='+S 2:2 +JMsingle true'` in the container. These are local
emulated results. GitHub Actions provides the hosted compatibility run.

In a disposable extraction with the versions above, repeat the commands
below for `1.2.0` and `1.2.15`. Set the emulator flags before running Mix.

```sh
export ERL_FLAGS='+S 2:2 +JMsingle true'
export LIVE_LIFT_LIVE_VIEW_VERSION='== 1.2.15'
mix local.hex --force
npm ci --prefix bench
rm mix.lock
mix deps.get
mix format --check-formatted
mix test
LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test
mix run bench/compare_template_parsers.exs demo examples/demo/lib
mix run spikes/liveview_api.exs
npm test --prefix assets
```

A fresh Phoenix 1.8.16 app in the same environment installed the local
Hex package through Igniter on LiveView 1.2.15. It passed installer
idempotence, the documented migration and reversal, four handler parity
cases, both asset builds, split source maps, and strict TypeScript.
The x86-64 run covered the build and server checks. Browser results for
the compatibility workflow are recorded in [Local verification](#local-verification).

```sh
mix archive.install hex phx_new 1.8.16 --force
LIVE_LIFT_INTEGRATION_IGNITER=1 sh test/integration/phoenix_consumer.sh
```

## Weekly upstream check

The `LiveView main advisory` workflow runs Mondays at 14:37 UTC and can
also be started manually. CI reuses it for pushes and pull requests.
It records the resolved LiveView commit, runs both parser paths, and
executes the LiveView API spike. The fallback and API checks still run
if the first parser check fails after setup.

Failures on pushes and pull requests produce an annotation and a run
summary. Scheduled and manual failures also produce a failed workflow
status. GitHub sends scheduled-run notifications according to the
associated user's settings. The schedule takes effect on the default
branch. [GitHub workflow notifications](https://docs.github.com/en/actions/concepts/workflows-and-actions/notifications-for-workflow-runs).

From a disposable checkout, run the same steps with `main` selected.

```sh
export LIVE_LIFT_LIVE_VIEW_VERSION=main
mix deps.get
git -C deps/phoenix_live_view rev-parse HEAD
npm ci --prefix bench
mix test
LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test
mix run spikes/liveview_api.exs
```

On 2026-11-25, the upstream check resolved LiveView
`62674c2226ada1770c8d5e10920014c9a9e4b091`. All 168 tests passed per
parser configuration and the LiveView API spike passed. This local run
used Elixir 1.20.2, OTP 29.0.3 and Node 26.5.0 on macOS arm64.

The hosted [CI run for `c65ae03`](https://github.com/Manuel1471/LiveLift/actions/runs/45739320913)
also passed. Its [upstream job](https://github.com/Manuel1471/LiveLift/actions/runs/45739320913/job/139640162048)
recorded the upstream revision and passed both parser steps and the API spike.
Both pinned LiveView compatibility jobs passed their demo parser comparison
and fresh Phoenix consumer checks. The run was triggered by a push. The
scheduled workflow had zero runs when checked on 2026-11-25.

On 2026-11-29, a fresh `git archive` extraction of LiveLift
`40254234c1c5ebaec972868dda7d468eff06323f` repeated the commands
above on macOS ARM64 with Elixir 1.20.2, OTP 29 and Node 22.23.5.
LiveView `main` still resolved to
`62674c2226ada1770c8d5e10920014c9a9e4b091`; the temporary lockfile
and upstream checkout agreed. `mix deps.get`, fixture `npm ci`, the
LiveView parser suite (182 tests), the fallback parser suite (182 tests)
and API spike S1–S4 all passed. The exit code was zero. The local run
does not replace a hosted scheduled execution or prove a later upstream
revision compatible. No checkout lockfile was changed.

The same day, separate clean extractions of LiveLift
`0130fb96fe668cc9577deeeef8a08425f9882bae` reproduced the test
portion of the pinned compatibility matrix in Docker Linux ARM64 with
Elixir 1.18.4, OTP 27.3.4.19 and Node 22.23.5. Each extraction resolved
its exact LiveView pin without changing the checkout lockfile.

On 2026-11-29, another clean `git archive` extraction of LiveLift
`191b842e5136977193f0b31eeb8e9b707ad59d26` ran the same advisory
steps. LiveView `main` resolved to
`62674c2226ada1770c8d5e10920014c9a9e4b091`. Dependency and fixture
installation passed; 187 library tests passed with the LiveView parser and
187 with the forced fallback. API spike S1–S4 passed. The local toolchain
was Elixir 1.20.2, OTP 29, Node 26.5.0 and npm 11.17.0 on macOS ARM64;
the hosted workflow uses Node 22. The source checkout and its lockfile
were unchanged. This still does not substitute for the first scheduled
GitHub Actions run, which had no execution when checked that day.

| LiveView pin | Library tests, upstream parser | Library tests, fallback parser | Demo parser comparison | Hook Node tests |
| --- | ---: | ---: | --- | ---: |
| `== 1.2.0` | 182 passed | 182 passed | 12 matching trees, 28 matching rejections, 0 differences | 38 passed |
| `== 1.2.15` | 182 passed | 182 passed | 12 matching trees, 28 matching rejections, 0 differences | 38 passed |

The command sequence was `npm ci --prefix bench`, `mix deps.get`,
`mix test`, `LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test`,
`mix run bench/compare_template_parsers.exs demo examples/demo/lib`, and
`node --test assets/js/live_lift/client_hook.test.js`. Both lanes exited
zero. The browser and generated-consumer steps of the hosted matrix were
outside this local run; the [separate package-consumer check](7-package-consumer.md)
covered a current package in three browsers.
