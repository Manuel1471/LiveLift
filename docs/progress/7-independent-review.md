# Phase 7 — Independent review handoff

The current review candidate is `191b842e5136977193f0b31eeb8e9b707ad59d26`.
The handoff includes a source archive from that commit, a local Hex
package built from the extracted archive, the commit ID, and SHA-256
checksums. The signed public `0.1.0-rc.2` archive comes from `e84ef1b`.
Both archives declare `0.1.0-rc.2`. Identify the review source by its commit
and archive digest. [Public provenance](7-hex-release-policy.md#verified-public-release).

## Current local candidate

Since `d77ddba`, this candidate adds event-parameter boundary regression
coverage, preserves literal entities in static attributes, validates
canonical float tags and the root state shape, and preserves Phoenix's
newline handling in dynamic attributes and adjacent text bindings. The
compiler also rejects incompatible HTML parse modes and HTML tags that
would make the parser leave SVG foreign content. [Event parameters](7-event-parameter-boundaries.md) ·
[Static attributes](../static-attribute-entity-spike.md) ·
[Float wire format](../float-wire-canonical-spike.md) ·
[Newline parity](../native-newline-parity-spike.md) ·
[HTML parse modes](../raw-text-html-spike.md).

On 2026-11-29, two clean extractions built byte-identical source and Hex
archives on macOS 26.5.2 arm64 with Elixir 1.20.2, OTP 29.0.3 and Hex 2.5.1.
Both manifests verified, and both source archives embedded the expected
Git commit.

| File | SHA-256 |
| --- | --- |
| `COMMIT` | `2e8c3ef07215c91c59b1e14b235569a1d80612809be5b8a7dbc0c11f6b7e240c` |
| `source.tar.gz` | `b0f3c7acfd4a338a6b01b7cca0d0093050f441476082750560cc29552a560b86` |
| `live_lift-review.tar` | `cc3f3504e6eef0e9119295082fc23079cba1445127199608f7d94c7c1aae7458` |

The builds were local and this candidate remains unpublished. The phase 7
gate remains open pending an independent review report.

## Previous local candidate after the Unicode boundary review

The previous review candidate was `d77ddba7f4b9ea639f982a350e516d31c59b5d64`.
It includes strict Unicode and identifier validation in the browser,
server, template compiler and generated action compiler. A code reviewer
found an unsupported `isWellFormed()` dependency and a missed event
parameter path; both were fixed before this candidate was built.
[Reproduction and tests](7-unicode-boundary.md).

On 2026-11-29, two clean extractions using the recipe below produced
identical archives on macOS ARM64:

| File | SHA-256 |
| --- | --- |
| `source.tar.gz` | `19730651e37c613afe0f28ea178dedf02e39ff2f0567cedc28ef47bbc83a3e0c` |
| `live_lift-review.tar` | `14526ae3400996f74be3104f8708d14221c16213970a5ffb9499aeb354e9009e` |

## Build and verify the handoff

Run this from a Git checkout that contains the review commit.

```sh
set -eu
handoff_dir=$(mktemp -d)
commit=191b842e5136977193f0b31eeb8e9b707ad59d26
for build in a b; do
  review_dir="$handoff_dir/$build"
  mkdir -p "$review_dir/source"
  git rev-parse --verify "$commit^{commit}" >"$review_dir/COMMIT"
  git archive --format=tar "$commit" >"$review_dir/source.tar"
  gzip -n "$review_dir/source.tar"
  tar -xzf "$review_dir/source.tar.gz" -C "$review_dir/source"
  (cd "$review_dir/source" && mix hex.build --output "$review_dir/live_lift-review.tar")
  (cd "$review_dir" && shasum -a 256 COMMIT source.tar.gz live_lift-review.tar >SHA256SUMS)
  (cd "$review_dir" && shasum -a 256 -c SHA256SUMS)
  test "$(gzip -dc "$review_dir/source.tar.gz" | git get-tar-commit-id)" = "$commit"
done
for file in COMMIT source.tar.gz live_lift-review.tar SHA256SUMS; do
  cmp "$handoff_dir/a/$file" "$handoff_dir/b/$file"
done
printf '%s\n' "$handoff_dir/a"
```

The handoff consists of `COMMIT`, `source.tar.gz`, `live_lift-review.tar`,
and `SHA256SUMS`. From the directory containing those files, check
their integrity and compare the commit embedded in the source archive
with the supplied commit and the Git revision above.
To reproduce an older baseline, set `commit` to the Git revision
recorded for that baseline.

```sh
shasum -a 256 -c SHA256SUMS
test "$(gzip -dc source.tar.gz | git get-tar-commit-id)" = \
  "$(cat COMMIT)"
```

For the test commands below, extract `source.tar.gz` into a fresh
directory. It includes the tests and browser fixtures. Use the Hex
archive to inspect the files a consumer installs.

## Review surface

| Boundary | Evidence and source |
| --- | --- |
| Snapshot serialization | `lib/live_lift/state.ex` and `lib/live_lift/component.ex`. Check state limits and the fields selected for the HTML snapshot. The app owns authorization and the choice of public fields. |
| HEEx to DOM | `lib/live_lift/template.ex`, `lib/live_lift/template/parser.ex`, `lib/live_lift/client/compiler.ex`, and `assets/js/live_lift/client_hook.js`. Follow literals and dynamic values to their DOM sinks, including the generated formatters for text, tables, SVG, and select options. The seeded corpora test the reported parser, diagnostic, and rendering cases. |
| Browser event to server | `lib/live_lift/component.ex` and `assets/js/live_lift/client_hook.js`. Check parameter shape and bounds, sequence handling, and the original handler's authority. |
| Reconnect, draft storage, and rollback | `assets/js/live_lift/client_hook.js`, `assets/js/live_lift/form_drafts.js`, and `docs/sync.md`. Review queue and draft bounds, instance changes and the emergency switch. |
| Observability and release provenance | `docs/telemetry.md` and `.github/workflows/ci.yml`. Review the server metadata, browser reports, scope of the publishing credential and the artifact hash attached to the staged release. |

`docs/security.md` describes the threat model. The phase 7 evidence in
`docs/progress/` lists the tested grammar, CSP scope and browser versions.
An independent report should identify the reviewed commit and scope and
record any findings, how they were resolved, and untested surfaces. The
review remains open until that report is available.

The code delta from `c0d07c4` includes the HEEx attribute grammar and
duplicate handling, native form target metadata, and the generated
preformatted text helper and textarea reconciliation. The API inventory
and behavior checks are recorded in the [1.0 baseline](1.0-api-baseline.md).
Since `a37dfbe`, the renderer restores empty HEEx class attributes,
implicit table sections, SVG namespaces, and select defaults. Those
changes affect initial DOM equivalence and keyed updates.
[Class parity](7-heex-fuzzing.md#empty-native-class-attributes) ·
[Table parity](../implicit-table-body-spike.md) ·
[SVG parity](../svg-dom-spike.md) ·
[Select parity](../select-option-parity-spike.md).

## Reproduce the baseline

Use Elixir 1.20 with OTP 29, Node, and the Phoenix 1.8.16 generator.
From the extracted source root:

```sh
mix archive.install hex phx_new 1.8.16
mix deps.get
mix hex.audit
npm ci --prefix bench
mix format --check-formatted
mix compile --warnings-as-errors
mix test
LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test
mix run bench/compare_template_parsers.exs demo examples/demo/lib
mix docs --warnings-as-errors
mix hex.publish --dry-run --yes
(cd assets && npm test)

(cd examples/demo && mix deps.get && mix hex.audit && mix test)
(cd examples/demo && mix live_lift.test --cases test/live_lift_cases.json && mix assets.setup)
(cd examples/demo && sh ../../test/integration/demo_source_maps.sh)

(cd bench && npx playwright install chromium firefox webkit)
node bench/preformatted_text_spike.mjs --verify
(cd bench && npm run e2e)
(cd bench && LIVE_LIFT_TEST_DEPLOY=1 npm run e2e -- e2e/island_loading.spec.mjs \
  e2e/devtools.spec.mjs e2e/local_actions.spec.mjs e2e/content_security_policy.spec.mjs \
  e2e/root_navigation.spec.mjs e2e/timer_lifecycle.spec.mjs e2e/native_list_retention.spec.mjs \
  e2e/keyboard_accessibility.spec.mjs)
(cd bench && LIVE_LIFT_TEST_DEPLOY=1 npm run e2e -- \
  --grep 'connection cut|offline clicks follow|offline action expiry|opt-in draft expires|phx-debounce delays|submit cancels|PubSub updates|checkbox, select and textarea')
(cd bench && LIVE_LIFT_TEST_DEPLOY=1 LIVE_LIFT_DEMO_DISCARD_OFFLINE=1 npm run e2e -- \
  e2e/live_lift.spec.mjs --grep 'offline clicks follow')

LIVE_LIFT_INTEGRATION_IGNITER=1 LIVE_LIFT_CONSUMER_BROWSER_PORT=4053 \
  sh test/integration/phoenix_consumer.sh
```

The consumer command starts a separate Phoenix app from the packed
library. It checks installer behavior, migration, build and deploy,
browser prediction and server confirmation. The local asset packaging
regression uses a local tarball. Hex remains the public publishing channel.

## Earlier baseline

On 2026-11-24, the clean source at `1745583` passed 155 tests with
each parser, 34 JavaScript runtime tests, nine demo tests and 56 demo
parity cases. Both Hex dependency audits, ExDoc, the package dry run and
the consumer checks passed. The toolchain was Elixir 1.20.2, OTP 29,
Node 26.5.0 and Playwright 1.65.0 on macOS 26.5.2 (Apple M4).

The full browser run recorded 254 passes, 30 opt-in skips and one
Firefox timeout in the CSP test's response interception. Commit
`cc4f26e` moves that header to Phoenix. The updated test passed 18
repetitions across the three browsers and two asset modes. The targeted
deployed-asset run at `cc4f26e` passed 24 checks, with 12 development
inspector cases skipped by design. A fresh extraction of `cc4f26e`
then passed the full browser suite with 255 passes, zero failures and
30 opt-in skips. The Firefox CSP test passed in that run.

The Hex archive rebuilt from `cc4f26e` matched the original review
artifact byte for byte. Its SHA-256 is
`df91bc65f82368d96304422dfd431211e1b584e81643b5809c5f3762ec49044e`.

## Results for `d5a1ffc`

On 2026-11-25, two clean extractions of `d5a1ffc` produced the same
local Hex archive byte for byte. The recipe above reproduced the same
manifest. These are the recorded SHA-256 values for the two archives:

| File | SHA-256 |
| --- | --- |
| `source.tar.gz` | `81a31ea659fc668d277d7905b70fc35fea6e9e05f2ab8d71914e4f8f01231c71` |
| `live_lift-review.tar` | `9a5408e1f144ff1b6f4bffe970becfa4e79e4ba6fb5424e9de7bbe407d26e12c` |

The extracted source passed 158 Mix tests with each parser, 34 JavaScript
runtime tests, nine demo tests, and 56 demo handler parity cases across
10 modules. Both Hex dependency audits, ExDoc with warnings as errors,
and the Hex package and docs dry run completed. The dry run reported
an expired local Hex authentication session. The toolchain was Elixir
1.20.2, OTP 29.0.3, Hex 2.5.1 and Node 26.5.0 on macOS 26.5.2 arm64.

The generated Phoenix 1.8.16 app installed the local Hex package with
Igniter. Migration, build and deploy, split source maps, and handler
parity passed. Chromium, Firefox, and WebKit verified a local prediction,
the authoritative save, and both emergency switches. The consumer run
preloaded Tailwind 4.3.3 and esbuild 0.25.4 in its scratch directory.
The demo's deployment regression verified source mapping through esbuild
and the removal of public maps. The shared runtime measured 8,189 gzip
bytes within the existing 8,192-byte budget.

The full Playwright 1.65.0 suite passed 255 checks with 30 opt-in
benchmark cases skipped and zero failures. With deployed assets,
Playwright passed 24 focused checks and skipped 12 development-only
inspector cases. A separate deployed run passed all nine checks for
connection cuts, debounce, and cancellation on submit. These two runs
used a separate local port while the full suite ran. All three runs
used Chromium 158.0.8127.18, Firefox 159.0, and WebKit 27.2.

## Results for `a9e8025`

On 2026-11-25, two extractions of `a9e8025` produced identical Hex
archives. The source archive reproduces byte for byte on the build host
and embeds the expected Git commit. The handoff manifest verified after
extracting the bundle.

| File | SHA-256 |
| --- | --- |
| `source.tar.gz` | `a55e99e21b3fb7d6df0ac129fd2fdece4e41571bf51c6562b20aee244f4b0efa` |
| `live_lift-review.tar` | `58c5cfef6a0a04d2e7e8595e4e3670c221a9fcf0b65d5e2875a4ad43683a3311` |

The previous source commit `3af69b3` produced the same Hex archive.
Its clean extraction passed 167 Mix tests per parser, 34 JavaScript
runtime tests, nine demo tests, and 57 demo parity cases. Hex audits
for the library and the demo passed. The packaged Phoenix consumer
passed migration, builds and source maps. Browser checks verified
prediction, save and emergency switches in Chromium, Firefox and WebKit.
The source-map deployment regression passed and the shared runtime
measured 8,192 gzip bytes.
The full browser run on `3af69b3` passed 279 tests with 33 opt-in skips
and no failures.

The production-assets selections passed 57 feature checks, 21
reconnect and PubSub checks, and three `:discard` checks across the three
browsers. Fifteen cases in the feature selection were opt-in benchmarks
or development inspector tests skipped in this mode.

A cold install exposed advisories in the standalone changeset fixtures
for Ecto 3.14.2 and LiveView 1.2.13. Commit `a9e8025` changes only three
fixture scripts and aligns them with patched Ecto 3.14.3, LiveView 1.2.15
and the demo's Bandit 1.15.0. Cold runs of the updated scripts showed no
dependency advisory output. The 1,440 Ecto and Node comparisons and nine
deployed changeset browser checks passed with the updated pins.
[Ecto advisory](https://github.com/elixir-ecto/ecto/security/advisories/GHSA-cxjx-vmm2-qr8r)
· [LiveView advisory](https://github.com/phoenixframework/phoenix_live_view/security/advisories/GHSA-v4p7-3pm2-wq6c).

## Results for `c0d07c4`

On 2026-11-25, a Git archive of `c0d07c4` embedded the expected commit.
Two clean extractions built identical Hex archives. The build host used
Elixir 1.20.2, OTP 29.0.3, Hex 2.5.1, and Node 26.5.0 on Apple M4.

| File | SHA-256 |
| --- | --- |
| `source.tar.gz` | `3cc41425c01b4e725674b4b013572ec38ad0b3bfc8c90b09e17087ac36e1a45b` |
| `live_lift-review.tar` | `d70280d30b9f83d68145bfc66d22f376a2b9e611d227131f0ab391b43be4e333` |

In an isolated extraction, a simulated bump to `0.1.0-rc.2` passed
`release_notes.exs prepare`, `release_notes.exs check`, and `mix hex.build`.
The preparation synchronized the changelog, the Hex installation guide,
and the local asset manifest. The source branch still declares `0.1.0-rc.1`.

The library passed strict compilation and 169 ExUnit checks per parser.
Node passed 34 runtime tests. Both lockfiles passed `mix hex.audit`.
The demo passed nine tests, 57 handler parity cases across 10 modules,
and both asset builds.
The shared runtime measured 8,192 gzip bytes. The clean package build
and ExDoc passed. The dry run completed but reported an expired local
authentication session. The [template comparison spike](../template-parser-corpus-spike.md)
records the new parser check and its results.

The full Playwright 1.65.0 run passed 285 tests with 33 opt-in cases
skipped. It used Chromium 158.0.8127.18, Firefox 159.0 and WebKit 27.2.
With digested assets, 27 focused checks passed for reconnect, form events,
draft expiry, debounce, PubSub, and missing browser APIs before or after
mount. Separate runs passed three server-only browser capability checks
and three checks for the `:discard` reconnect policy. The demo source-map
check traced a generated development action to its Elixir handler and
verified the absence of public source maps in production.

`test/integration/phoenix_consumer.sh` passed in three modes using the
Phoenix 1.8.16 generator. The default mode installed from the checkout.
Igniter and manual integration both used the unpacked local Hex package.
All three modes verified SSR, prediction before acknowledgment, server
save, and both emergency switches in Chromium, Firefox, and WebKit.

## Results for `a37dfbe`

On 2026-11-26, the source archive and a second extraction matched the
documented recipe. The two Hex tarballs were byte-identical. Extracting
the handoff bundle verified all three manifest entries and the commit
embedded in the source archive.

| File | SHA-256 |
| --- | --- |
| `source.tar.gz` | `a498313bec452ad669c76a7ac275bbacebc50479826cd3dad45350febe21b4eb` |
| `live_lift-review.tar` | `81315abdfe92af80f4909f3352b020bb2fc85a536efc6f92114ce94e46881c81` |

The extracted library passed 175 tests with each parser and 35 Node
runtime tests. The demo passed nine tests and 57 handler parity cases.
Both dependency audits and strict ExDoc passed. The deployed source-map
regression passed, and the shared runtime measured 8,191 gzip bytes.
Generated multiline parity and textarea editing passed in Chromium 158,
Firefox 159, and WebKit 27.2. The toolchain was Elixir 1.20.2, OTP 29.0.3,
Node 26.5.0, and Playwright 1.65.0 on Apple M4.

The fresh Phoenix consumer passed using the local archive via Igniter.
Its checks covered TypeScript, both asset modes, browser prediction and
server acknowledgment, and removing the counter opt-in while the other
registered view still passed parity. The browser checks passed in all three
engines.

The full Playwright run passed 294 checks in Chromium, Firefox, and
WebKit with zero failures. The 33 skipped cases require benchmark or
profiling opt-ins. A separate run with deployed assets passed 12 keyboard,
focus, and list-retention checks across the three browsers, with three
opt-in benchmark cases skipped. That run used port 4054 while the full
suite ran on port 4031.

The pinned public corpus also passed from the extracted source. Both
parsers produced matching trees for 158 templates and matching first
diagnostic codes for 2,649 rejections. The public audit uses source files
as fixtures. It does not execute or deploy the fixture applications.

## Results for `b01165c`

Two clean extractions on 2026-11-27 produced the same Hex archive.
The bundled manifest and the commit embedded in the source archive
verified after extraction.

| File | SHA-256 |
| --- | --- |
| `source.tar.gz` | `83a8c60f9750a8d8de4a635babc36fb54e0fed885aea2571be5e10c8e31bc187` |
| `live_lift-review.tar` | `1457b2602988e7f517746cd7acf5cf145d336d57fc2a94abb9010048ca918ad3` |

The extracted source passed 176 library tests with each parser, 35 Node
tests, nine demo tests, and 57 handler parity cases. Both Hex audits,
strict ExDoc, and deployment source-map checks passed. The shared runtime
measured 8,186 gzip bytes. Chromium, Firefox, and WebKit matched 32 initial
DOM cases and 88 updates per engine, including the text, table, SVG, and
select regressions. The toolchain was Elixir 1.20.2, OTP 29.0.3, Node
26.5.0, and Playwright 1.65.0 on Apple M4.

The full browser suite passed 294 checks, with no failures and 33 opt-in
benchmark or profiling cases skipped. The run took 5.1 minutes.
With deployed assets, Playwright passed 66 browser checks for loading,
CSP, local actions, navigation, timers, list retention, and keyboard
use. This run skipped 15 development-only or opt-in benchmark cases.
A second selection passed all 24 sync and form checks, and a third
passed all three checks for the `:discard` reconnect policy. These runs
used port 4054.

The pinned public corpus matched 158 compiled trees and 2,649 first
diagnostic codes. The upstream advisory run against LiveView
`62674c2226ada1770c8d5e10920014c9a9e4b091` passed 176 tests with
each parser and all four API spike checks.

A fresh Phoenix app installed the package built from the same source
with Igniter. It passed the documented migration and reversal, parity,
strict TypeScript, source-map checks, and both asset builds. Chromium,
Firefox, and WebKit verified prediction, server acknowledgment, and
the server-only switches.

## Release verification

The package and documentation dry run passed from the clean extraction.
Hex reported an expired local authentication session and continued without
credentials. The public `0.1.0-rc.2` archive separately passed
cryptographic provenance verification. See the
[public release evidence](7-hex-release-policy.md#verified-public-release).
