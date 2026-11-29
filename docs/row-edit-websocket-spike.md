# WebSocket payloads for a native row edit

## Question

How much application data does LiveView return for one list edit, and
how much of it comes from the LiveLift snapshot?

## Method

On 2026-11-27, the same list component ran with LiveLift enabled and
with the server-only switch enabled. Both modes used deployed demo assets
from `3448cd4`, LiveView 1.2.15, Chromium 158.0.8127.18, Playwright
1.65.0, Elixir 1.20.2, OTP 29.0.3, and Node 26.5.0 on an Apple M4.

The probe enters one synthetic ASCII label at a time. It pairs the
outbound `edit` event and inbound `phx_reply` by their Phoenix
reference. Each repetition discards five warmups and measures 25
edits per list size. The test logs counts and byte totals.
[Playwright WebSocket events](https://playwright.dev/docs/api/class-websocket#web-socket-event-frame-received).

```sh
npm ci --prefix bench
(cd examples/demo && mix deps.get && mix assets.setup)
for server_only in 0 1; do
  LIVE_LIFT_DEMO_SERVER_ONLY="$server_only" LIVE_LIFT_TEST_DEPLOY=1 LIVE_LIFT_BENCH=1 \
    npm run e2e --prefix bench -- --project=chromium --repeat-each=2 \
    bench/e2e/row_edit_frames.spec.mjs
done
```

## Result

Both repetitions in each mode passed and produced the same medians.
Bytes are UTF-8 application payloads as exposed by the browser. The
measurements exclude WebSocket framing, compression effects, and TLS.

| Rows | Mode | Request median | Reply min / median / max |
| ---: | --- | ---: | ---: |
| 100 | LiveView | 164 | 155 / 155 / 155 |
| 100 | LiveLift | 152 | 11,205 / 11,209 / 11,209 |
| 1,000 | LiveView | 165 | 157 / 157 / 157 |
| 1,000 | LiveLift | 153 | 110,211 / 110,215 / 110,215 |

The reply to the 1,000-row LiveLift edit included 34,867 bytes of
projected state in the acknowledgment and another 74,937 bytes of
the same state as an HTML-escaped attribute inside the LiveView diff.
Together those fields accounted for 109,804 bytes, or 99.6% of the
median response. At 100 rows the corresponding lengths were 3,365
and 7,435 bytes.

The probe also records the full acknowledgment object and the rest of
the LiveView diff. For 1,000 rows their separate JSON representations
measured 34,904 and 75,221 bytes at the median. The enclosing
`phx_reply` has additional keys and separators.

## Decision and limits

The two snapshot copies account for most of the payload in this fixture.
This is a single connected edit with one outstanding event. Repeat
the measurement with the pilot's actions and list size. Latency is
measured separately in the
[connected edit profile](state-validation-profile-spike.md).

## Negotiated compression

On the same machine and toolchain, the probe added Chromium's NetLog
frame header lengths to the decoded counts. It used a fresh connection
for each list size. Two repetitions measured 25 replies per setting,
after five warmup edits on each connection. The second repetition ran
the compressed configuration first.

The parser identifies the LiveView upgrade by its request path, checks
the negotiated extension and each measured frame's compression bit,
and pairs replies with complete text frames in receive order. Every
uncompressed frame matched its decoded length. The table gives the
medians of the two runs. It counts WebSocket frame payloads, before
adding transport headers or TLS.

| Rows | Mode | Default payload | With `permessage-deflate` |
| ---: | --- | ---: | ---: |
| 100 | LiveView | 155 B | 11 B |
| 100 | LiveLift | 11,209 B | 175 B |
| 1,000 | LiveView | 157 B | 11 B |
| 1,000 | LiveLift | 110,215 B | 11,197–11,198 B |

Compression reduced the repeated 1,000-row LiveLift response by about
90% in this fixture. The decoded response remained 110,215 bytes in
both runs. The measured payload sizes depend on the negotiated
configuration, message content, and prior messages on the connection.
[CPU and latency samples](#compression-cpu-and-latency) are measured
separately.

In a clean extraction, run the method above with a new trace path for
each run and mode. To measure compression, add `compress: true` to the
demo endpoint's existing `websocket:` options for the `/live` socket.
Keep the session options in that list. The default endpoint setting
produces the uncompressed measurement.
[Phoenix socket options](https://phoenix.hexdocs.pm/1.8.16/Phoenix.Endpoint.html#socket/3-websocket-configuration).

```sh
capture=$(mktemp -d)
for server_only in 0 1; do
  LIVE_LIFT_CHROMIUM_NETLOG="$capture/$server_only.json" \
    LIVE_LIFT_DEMO_SERVER_ONLY="$server_only" \
    LIVE_LIFT_TEST_DEPLOY=1 LIVE_LIFT_BENCH=1 \
    npm run e2e --prefix bench -- --project=chromium bench/e2e/row_edit_frames.spec.mjs \
    > "$capture/$server_only.log"
  python3 bench/websocket_netlog.py "$capture/$server_only.json" "$capture/$server_only.log"
done
```

The script prints only aggregated fixture results. Keep raw browser
traces local.
[Chromium frame header instrumentation](https://chromium.googlesource.com/chromium/src/net/+/69bfe38d7f3d84e3d3539977e2123dce5c9220e1/websockets/websocket_basic_stream.cc).

## Compression CPU and latency

On 2026-11-27, two clean extractions of `7ce2b01` ran the existing
connected edit profile with deployed assets on the same machine. The
compressed extraction changed only the demo socket's `compress` option.
The first pair ran the default build first. The second pair reversed
the order. Chromium ran at each of two CPU settings in fresh browser
processes. Both builds used the loopback connection without simulated
delay or bandwidth limits. Separate frame captures of these same
builds confirmed whether the extension was negotiated.

Each profile run covered lists of 100 and 1,000 rows. At each size it
performed ten warmup edits, 100 timed edits, and 100 more edits for the
profiler. The acknowledgment timer ends when the component's rendered
acknowledgment sequence advances. CPU is the change in `ps -o time=`
for the demo's BEAM process over the entire 420-edit profile run,
including navigation and initialization. It measures total server CPU
in the fixture, including compression when enabled. The browser CPU
slowdown leaves the server scheduler unthrottled.

| Pair | Compression | Browser CPU | Local edit at 1,000 rows, median / p95 | Acknowledgment at 1,000 rows, median / p95 | BEAM CPU for run |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | Default | 1× | 2.9 / 13.0 ms | 20.6 / 34.9 ms | 1.73 s |
| 1 | Deflate | 1× | 2.9 / 5.2 ms | 20.5 / 36.8 ms | 1.80 s |
| 2 | Deflate | 1× | 2.9 / 11.9 ms | 20.5 / 35.1 ms | 2.02 s |
| 2 | Default | 1× | 2.9 / 12.9 ms | 20.6 / 36.2 ms | 1.72 s |
| 1 | Default | 4× | 12.0 / 15.2 ms | 87.1 / 119.8 ms | 1.47 s |
| 1 | Deflate | 4× | 12.0 / 18.6 ms | 87.2 / 117.5 ms | 1.79 s |
| 2 | Deflate | 4× | 12.0 / 24.1 ms | 93.5 / 164.4 ms | 1.80 s |
| 2 | Default | 4× | 12.3 / 25.4 ms | 87.5 / 131.4 ms | 1.52 s |

All eight profiles preserved focus and input identity. The server used
18–22% more CPU in the paired 4× runs with compression enabled. The
acknowledgment results showed no consistent latency improvement over
loopback. The [paced link run](#bandwidth-limited-edits) measures the
download-limited case separately.

For each extraction, deploy the assets before starting Phoenix. Use an
unused local port and configure Playwright to reuse that server. This
keeps asset compilation and server startup outside the CPU interval.

```sh
(cd examples/demo && mix assets.deploy)
sed 's/4031/4072/g; s/reuseExistingServer: false/reuseExistingServer: true/' \
  bench/playwright.config.mjs > bench/playwright.cpu.config.mjs
(cd examples/demo && exec env PORT=4072 mix phx.server) > /tmp/live-lift-cpu-server.log 2>&1 &
server_pid=$!
# Wait until the server responds at http://127.0.0.1:4072/ before sampling.
for rate in 1 4; do
  ps -p "$server_pid" -o time=
  LIVE_LIFT_TEST_DEPLOY=1 LIVE_LIFT_BENCH=1 npm run e2e --prefix bench -- \
    --config playwright.cpu.config.mjs --project=chromium \
    bench/e2e/row_edit_profile.spec.mjs --grep "${rate}x CPU"
  ps -p "$server_pid" -o time=
done
kill -TERM "$server_pid"
```

## Bandwidth-limited edits

On 2026-11-27, the same two `7ce2b01` extractions used independent
Phoenix and Chromium processes for each run. A loopback TCP forwarder
paced downstream bytes at 500,000 B/s per connection. The upstream
direction ran at its normal loopback rate. The forwarder sleeps before
sending each chunk of up to 8,192 bytes. Both variants ran with Chromium
at 1× CPU. The first pair ran the default build first and the second
pair ran the compressed build first.

For calibration, both builds returned a 1,012,218-byte HTTP response.
It took about 17 ms directly and 2.20 s through the forwarder, an
effective application rate of about 461 kB/s for that response.
Separate Chromium frame captures through the same forwarder verified
the extension and the 1,000-row median reply payloads of 110,215 bytes
uncompressed and 11,198 bytes compressed.

All four profile runs passed and preserved focus and input identity.
The table gives median / p95 milliseconds for the same 100 timed edits
per row count in each run. The runs were paired in default, compressed,
compressed, default order.

| Run | Mode | Rows | Local edit | Acknowledgment |
| ---: | --- | ---: | ---: | ---: |
| 1 | Default | 100 | 0.8 / 1.0 | 29.3 / 30.2 |
| 2 | Deflate | 100 | 0.3 / 0.4 | 2.8 / 3.9 |
| 3 | Deflate | 100 | 0.3 / 0.4 | 2.8 / 3.8 |
| 4 | Default | 100 | 0.7 / 1.0 | 29.2 / 30.5 |
| 1 | Default | 1,000 | 5.6 / 6.3 | 282.3 / 285.3 |
| 2 | Deflate | 1,000 | 2.9 / 3.1 | 43.4 / 58.6 |
| 3 | Deflate | 1,000 | 2.9 / 3.4 | 43.3 / 60.0 |
| 4 | Default | 1,000 | 5.7 / 6.4 | 281.6 / 283.7 |

On this paced link, compression reduced the median acknowledgment delay
for 1,000 rows from roughly 282 ms to 43 ms. This includes transfer,
server work and browser reconciliation. It does not isolate the cost of
compression or predict a production network. The local edit timer also
changed, so these runs cannot attribute all observed latency to transfer.
The unpaced CPU measurements above show the server cost. Concurrent
clients, upstream limits and real network variability remain unmeasured.

Each profile uses ten warmups and 100 timed edits at each list size.
The timers start after the page mounts. Profiling and frame capture
run separately from the timed samples.

Start the demo on port 4072 as shown in the preceding section. Start
the forwarder before running Playwright and stop both processes after
the measurement. The Playwright config uses the forwarded port and
reuses the running server.

```sh
python3 bench/loopback_rate_limit.py --listen-port 4073 --target-port 4072 \
  --download-bps 500000
```

```sh
sed 's/4031/4073/g; s/reuseExistingServer: false/reuseExistingServer: true/' \
  bench/playwright.config.mjs > bench/playwright.paced.config.mjs
LIVE_LIFT_TEST_DEPLOY=1 LIVE_LIFT_BENCH=1 npm run e2e --prefix bench -- \
  --config playwright.paced.config.mjs --project=chromium \
  bench/e2e/row_edit_profile.spec.mjs --grep '1x CPU'
```
