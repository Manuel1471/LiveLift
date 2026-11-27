# Phase 7 — Performance of the review baseline

Measured on 2026-11-27 from the clean source at `b01165c`, with deployed
demo assets on macOS 26.5.2, Apple M4, Elixir 1.20.2, OTP 29.0.3, Node
26.5.0, and Chromium 158.0.8127.18 via Playwright 1.65.0. All 11 opt-in
benchmark and profiling tests passed.

```sh
LIVE_LIFT_BENCH=1 LIVE_LIFT_TEST_DEPLOY=1 npm run e2e --prefix bench -- \
  --project=chromium --grep 'benchmark|profile native row editing'
```

## Response and confirmation

The counter uses 75 ms of LiveSocket latency simulation and alternates
server-only and optimistic interactions after five warmups, with 100
samples per mode at each CPU setting. Each cell gives median / p95 in
milliseconds.

| Chromium CPU slowdown | Server-only visible | Optimistic visible | Optimistic confirmed |
| --- | ---: | ---: | ---: |
| 1× | 155.0 / 156.2 | 0.6 / 0.8 | 155.8 / 156.9 |
| 4× | 152.5 / 153.5 | 0.6 / 1.0 | 152.8 / 153.8 |

The optimistic handler produces the visible change before acknowledgment
and still performs a server round trip. The data describe the configured
latency on this fixture.

The connected row-edit profile waits for each acknowledgment without
added network latency. It discards ten warmups and samples 100 edits
per row count and CPU setting. CPU sampling uses a separate batch.

| Rows | CPU slowdown | Local edit median / p95 (ms) | Confirmation median / p95 (ms) | Serialized snapshot bytes |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 1× | 0.4 / 0.4 | 2.3 / 3.7 | 3,365 |
| 100 | 4× | 1.5 / 2.1 | 13.9 / 16.8 | 3,365 |
| 1,000 | 1× | 2.9 / 9.1 | 20.7 / 36.1 | 34,867 |
| 1,000 | 4× | 12.7 / 22.6 | 94.7 / 169.6 | 34,867 |

A connected edit at 1,000 rows exceeded a 16.7 ms frame at p95 under
4× slowdown. Both runs preserved input identity and focus. The snapshot
column measures serialized state inside the hook and can differ from
bytes transferred over the socket.
[Follow-up optimization and paired edit timings](../state-validation-profile-spike.md#review-baseline-follow-up).

## Repeated 1,000-row comparison

The previous review baseline was `a37dfbe`. Four paired runs alternated
which revision ran first, using a fresh Chromium run for each revision
in each pair. Each run sampled 25 offline interactions per scenario, for
100 per scenario and revision across the four runs. The test definitions,
demo lockfile, and benchmark Node lockfile matched between the revisions.
Each cell is the range of the four run-level p95 values, in milliseconds.

| Action | Previous `a37dfbe` | Current `b01165c` |
| --- | ---: | ---: |
| Reverse | 10.3–11.3 | 10.0–11.5 |
| Sort | 10.0–10.4 | 9.8–11.9 |
| Edit one row | 4.7–5.2 | 4.7–5.6 |

All runs stayed under 16.7 ms at p95 with CPU unthrottled. The p95 ranges
overlap. The comparison does not establish a consistent change in either
direction. Each sampled native reversal created two elements, and each
edit preserved focus and the adjacent input.

Run the same command in clean extractions of each revision. Alternate
their order across four pairs:

```sh
LIVE_LIFT_BENCH=1 LIVE_LIFT_TEST_DEPLOY=1 npm run e2e --prefix bench -- \
  --project=chromium --grep 'benchmark 1,000 native LiveComponent row|benchmark editing a row'
```

## Startup and teardown

For 100 mounted components, five warmups and 25 interleaved samples per
mode measured 52.8 ms median and 63.7 ms p95 with LiveView alone. With
100 opted-in components, the run measured 65.0 ms median and 86.5 ms p95
through completion of hook mounting.

The memory check exercised 12 in-document visits to a 1,000-row list
after three warmups. All sampled weak references cleared after
collection. The 129 DOM nodes and 72 listeners matched the warmup
sample at all checkpoints. The largest heap increase was 277,892
bytes, within the 1 MiB limit. The shared hook measured 8,186 of 8,192
gzip bytes using esbuild 0.25.4.

`python3 bench/island_bundle.py` measured the initial JavaScript of both
demo builds with the same minifier. The current split entry measured
55,546 gzip bytes with ten deferred chunks. The previous split entry
measured 55,545 bytes with ten deferred chunks. The eager entries measured
66,180 and 66,020 bytes, respectively.

These measurements apply to the demo on the specified machine and
browser. CPU slowdown is an emulation. Production traffic, device
mix, and workload remain part of the
[pilot measurements](../production-readiness.md#pilot-evidence).
