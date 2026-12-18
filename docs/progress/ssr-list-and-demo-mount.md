# Keyed SSR and native demo mount measurements (2026-12-17)

Two different entry points, two different questions. Only the first is a
before/after comparison. Neither is an Internet capacity estimate.

## Rendering keyed lists in compatibility islands

LiveLift.Template now builds nested markup as iodata. For a keyed repetition,
it flattens each row into one growing binary rather than keeping all rows'
intermediate trees alive. Output at the public boundary remains a safe binary.
Duplicate detection still uses the rendered string identity, even for rows
whose conditional hides them. Native Phoenix LiveComponents do not use this
renderer for their initial HTML.

Reproduce from the project root (use a **trusted** baseline; its Elixir source
is compiled in the benchmark VM):

```sh
ERL_FLAGS='+S 2:2' mix run bench/ssr_profile.exs e3d04cf80465be899c5e622275259b8625ce5020
```

Apple M4, 16 GiB RAM, arm64 macOS, Elixir 1.20.2 / OTP 29, two schedulers.
One local run with other development work on the host; not a controlled lab.
The same VM alternates baseline/candidate order, with 30 warm-ups, then 250
fresh-process samples per variant per size. The timer includes final conversion
to HTML bytes; excludes task creation and fixture copying. The escaped fixtures
are byte-for-byte identical between variants; the tool also emits the digest.
p95 is the nearest-rank percentile, and memory is median process bytes sampled
after rendering, **not peak memory, ref-counted binary memory, or OS RSS**.

| Rows | HTML bytes | p50 ms before → after | p95 ms before → after | Process bytes before → after |
|---:|---:|---:|---:|---:|
| 10 | 1,981 | 0.018 → 0.014 | 0.020 → 0.016 | 29,760 → 29,664 |
| 100 | 19,804 | 0.190 → 0.135 | 0.243 → 0.161 | 67,944 → 68,328 |
| 1,000 | 200,707 | 2.421 → 1.459 | 3.440 → 2.390 | 603,752 → 285,448 |
| 10,000 | 2,036,710 | 37.272 → 26.117 | 46.127 → 32.058 | 6,667,056 → 4,732,400 |

The 100-row heap observation increased by 384 bytes; this is not a universal
memory reduction. An earlier fast implementation retained all rows' iodata; it
was rejected because process bytes at 1,000 rows rose to 1,947,864.

## Native demo routes: current cost, not an improvement claim

```sh
cd examples/demo
MIX_ENV=test ERL_FLAGS='+S 2:2' mix run ../../bench/demo_mount_profile.exs
```

Fifteen warm-ups then 100 disconnected GETs per route through the actual
Phoenix endpoint, with a response marker and status check. Values are
uncompressed response body bytes; exclude HTTP transport, websocket, browser
rendering and database cost. The test adapter's response message is drained.

| Actual route | Body bytes | p50 ms | p95 ms |
|---|---:|---:|---:|
| /native-list?rows=1 | 3,911 | 0.068 | 0.085 |
| /native-list?rows=100 | 61,082 | 0.365 | 0.462 |
| /native-list?rows=1000 | 587,590 | 3.117 | 3.659 |
| /many-islands?count=100 | 262,956 | 2.301 | 2.476 |

Synthetic fan-in on the 100-row endpoint, 160 requests per setting: one worker
achieved 2,743 mounts/s (worker p95 0.390 ms); eight achieved 4,139 mounts/s
(worker p95 1.958 ms). Higher concurrency raised tail latency. Do not extrapolate
these local numbers to connected production users. For a mobile or multi-tenant
service, the ~588 KB uncompressed initial page with 1,000 rows is a reason to
evaluate pagination or smaller islands with actual users' devices, representative
state, connected sessions, network conditions and rollback criteria.
