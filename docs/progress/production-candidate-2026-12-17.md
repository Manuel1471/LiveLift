# LiveLift: production hardening, 17 December 2026

**Decision: suitable for a staged application pilot; not evidence of
capacity at a particular number of users.** No deployment or publication was
performed. The source is based on `e3d04cf`. The original checkout remained
unchanged; the local integration branch is `candidate/production-hardening`.

## What changed

- Server-only Phoenix replies and asynchronous completions now update the
  visible snapshot without consuming a client sequence. The demo verifies that
  saving still returns the application's count and the following optimistic
  action starts from the saved state.
- Browser form events are coalesced per actual control. Distinct instances of a
  field can send equal values after replacement; input dispatch does not have
  to find a control's index among all its siblings.
- The server-only switch accounts for a queued, sequenced action once, even
  when changing mode. Ordinary unsequenced server interactions remain native.
- Telemetry uses bounded labels for dynamic handler names. LiveLift's validation
  errors no longer echo arbitrary input names. Application logging is a
  separate deployment responsibility.
- Keyed SSR for compatibility islands uses less work on the measured large
  lists. Native Phoenix SSR remains native; see the separate measurements of
  the real demo rather than extrapolating from the compatibility renderer.
- Require the patched Phoenix LiveView 1.2.x line starting at 1.2.17. Both
  locks in this candidate use LiveView 1.2.18, Phoenix 1.8.19 and Plug 1.20.6.
  Hex reported no retired packages or advisories for either lock at verification
  time; this is not an independent security audit. The development DOM tooling
  locks css-what 8.1.0 and has its own npm audit gate.
- CI checks that the actual Hex archive includes the required runtime sources
  and matches the checkout; the smoke consumer uses the packaged dependency.
  The release guide includes a canary and rollback runbook.

## Local functional verification

macOS on Apple M4; Elixir 1.20.2 / OTP 29. Standard and fallback parsers:
**210 tests each, no failures** (seed 472013; old checkout: 201).
Phoenix demo: 9 tests and 57 Elixir/JavaScript parity cases in 10 modules.
Ecto fixture: 1,440 comparisons. The library and demo both compiled with
warnings-as-errors; documentation was built with warnings-as-errors. Five
archive checks passed; two local builds were byte-identical and the package
verifier compared all 75 members against the sources. No publication, upload,
signing, or version bump is implied. SHA-256 of the built package:
`e370ba0a4deee8fd75cf1b6a2bd5cb23c4195dc62d8c04129e145ce9a8bfc0fd`.
The shared runtime measured 9,030 gzip bytes under the 10,000-byte gate.

The packaged dependency was also installed in a freshly generated Phoenix
1.8.16 application locked to LiveView 1.2.18. Chromium 158, Firefox 159,
and WebKit 27.2 each exercised the application's first render, prediction,
acknowledgment, save, global and per-component switches and removal of the
opt-in. They also exercised the opposite case: a stale disabled reply after
navigating elsewhere must not reload the new LiveView.

An intermediate candidate passed ordinary demo checks but failed the packaged
hot rollback: disposing the old hook dropped its legitimate disabled reply.
The production hook was corrected rather than loosening the test. Real global
and component rollbacks then passed in the generated application.

Final routine browser run on LiveView 1.2.18: **333 passed, 0 failed** across
Chromium, Firefox and WebKit; 36 opt-in performance profiles were skipped by
design. This is the observed local functional matrix, not 369 passing tests.
51 JavaScript tests passed. The final bench dependency installation audited
26 packages with no advisories reported; its DOM harness and all 13 template
property/parity tests passed again after the npm lock change. A baseline
browser run initially missed an Ecto fixture and the project's development
build. Both were prepared, the affected tests passed, and the final matrix
above ran from beginning to end without test retries.

The new save fixture originally stayed visually empty in Chrome even after
the server saved the value. It first failed against the prior implementation
and passed after the change. The test now checks the displayed value, the
Phoenix reply and the following action.

## What the measurements do and do not show

- [Keyed list SSR and actual Phoenix mounts](ssr-list-and-demo-mount.md):
  at 1,000 compatibility rows, p95 3.440 → 2.390 ms. At 10,000, 46.127 →
  32.058 ms. The 100-row process-memory snapshot rose by 384 bytes; the
  measurements are not a blanket memory claim.
- On the integrated code, an unrelated server event with 100 visible rows
  took p95 33.083 → 18.292 µs; changing the last of 1,000 visible rows took
  539.375 → 307.250 µs (300 samples per variant, two BEAM schedulers). These
  measure the projection step alone, not full LiveView response latency. See
  `bench/server_projection.exs`.
- On a real Chrome 159 engine, the synthetic 1,000-field input-dispatch
  benchmark (100 input/change pairs; 40 samples per variant after warm-up)
  measured p95 3.50 → 0.50 ms. It does not include the full network or
  interaction time. See `bench/form_event_dispatch.mjs` for the harness.
- Eight independent Chrome browser contexts against the loopback Phoenix
  demo, 36 confirmed interactions: p50/p95 visible 0.60/4.50 ms, confirmation
  5.50/10.30 ms, with isolated saves on the final dependencies while the
  cross-browser functional suite was running. Cmd from `bench`:
  `LIVE_LIFT_SESSION_PROFILE=1 LIVE_LIFT_E2E_SYSTEM_CHROME=1 npm run e2e -- e2e/session_isolation.spec.mjs --project=chromium`.
  This is a small local sample, not a deployed SLO, a WAN measurement or a load
  test for a large installation.

## Before scaling a real deployment

Start with one low-risk component under the server-only switch, not persistence
or permissions. Test on staging with your network, actual mobile devices,
realistic state and connection churn. Compare client-visible and authoritative
latency, error rate, traffic and memory against the original server-only flow
at representative concurrency. Set app-specific budgets before a canary.
Verify both a new and an already-open tab when switching back. Do not widen
rollout without meeting the application's budgets and a successful rollback.
No customer pilot, device lab, independent audit, WAN load run or
multi-node soak was performed for this candidate.
