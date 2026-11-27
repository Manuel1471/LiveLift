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
The comparison measures byte volume. Compression CPU cost and latency
require separate measurements.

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
