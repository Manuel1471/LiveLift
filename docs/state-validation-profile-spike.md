# Row editing and state validation spike

Which work dominates an edit in a native LiveLift list, and which part
can be removed without changing the synchronization protocol?

The native-edit profile dispatches an input change in a list of 100 or
1,000 rows. It waits for the acknowledgment before changing the same row
again. Its local duration covers synchronous input handling and optimistic
rendering. The acknowledgment duration also includes Phoenix's server work
and applying the response. After ten warmups there are 100 timed edits,
followed by a separate set of 100 edits with Chromium's CPU sampler at
500 µs. The sampler stays outside the timed batch.

In the baseline 1,000-row run, sampled functions included Phoenix's
`createFragmentFromTemplate`, `indexTree` and `getNodeKey`, as well as
LiveLift's `validateValue`. The complete projected state was 34,867 bytes
in UTF-8 at 1,000 rows and 3,365 bytes at 100 rows. This counts the JSON
state in the DOM, excluding the WebSocket envelope, compression and any
additional rendered diff.

BEAM validation formats diagnostic paths inside the tight loop and
creates indexed tuples for each list. In the browser, regular expressions
have already restricted the accepted map keys and float tags to ASCII,
but byte accounting still creates an encoded array for each. These
costs can be removed while preserving the validation and error contract.

The next hypothesis is that a large list repeats avoidable work in
Phoenix's response rendering and DOM preparation. Determine its cost and
measure actual frame bytes before considering a smaller reply.
The spike does not establish how much a partial reply would save or what a
real phone would see. It keeps the current snapshots, timer semantics,
revision handling, and recovery behavior intact.

See the [validation report](progress/state-validation-optimization.md)
for the paired comparisons and reproductions. The
[WebSocket payload spike](row-edit-websocket-spike.md) measures the
serialized reply and LiveView diff for the same edit in both modes.

## Review baseline follow-up

On 2026-11-27, the `b01165c` profile was repeated with named functions
in Chromium 158.0.8127.18 at 4× CPU slowdown. The 1,000-row profile recorded
3,307 self samples in Phoenix's `createFragmentFromTemplate`, 1,029 in
`getNodeKey`, 893 in `indexTree`, and 713 in LiveLift's `validateValue`.
Sampling covers multiple stages of an acknowledged edit. Use the local
and acknowledgment timers to assess the two user-visible durations.

LiveLift now validates map keys before reading their values, checks for
the float marker before enumerating keys, and reuses the synchronous
loop scope for each row within one render. The optimization retains the
UTF-8 byte counts and diagnostic paths. Each nested loop builds its own
scope. The synchronization and response format remain the same.

### Paired edit measurements

On macOS 26.5.2 and Apple M4 with Elixir 1.20.2, OTP 29.0.3, Node
26.5.0, and Chromium 158, two pairs alternated which revision ran first.
Each used deployed assets, 1,000 rows, 4× CPU slowdown, ten warmup
edits, and 100 timed edits followed by a separate profiling batch.

| Run | Local median / p95 (ms) | Acknowledgment median / p95 (ms) |
| --- | ---: | ---: |
| Baseline, first pair | 13.6 / 26.3 | 92.4 / 146.0 |
| Candidate, first pair | 12.0 / 13.5 | 87.6 / 159.1 |
| Candidate, second pair | 12.2 / 14.9 | 91.4 / 162.3 |
| Baseline, second pair | 12.2 / 16.5 | 89.6 / 162.9 |

Both candidate runs fit within a 16.7 ms frame at p95. Local improvement
was larger in the first pair. Acknowledgment timings showed no consistent
improvement. The projected snapshot remained 34,867 bytes, and the shared
hook measured 8,190 of 8,192 gzip bytes with esbuild 0.25.4.

In two isolated validations of 1,000 rows with mixed ASCII and Unicode
text, the unthrottled median moved from 0.794 to 0.769 ms. At 4× it moved
from 3.006 to 2.963 ms in one run and was 3.050 ms in the other for both
versions. The validator measures one part of the connected edit.

Both parser suites passed 176 tests, and 35 Node tests passed. The
browser parity probe matched all 32 initial renders and 88 updates in
Chromium, Firefox, and WebKit. Another 21 browser checks passed against
deployed assets, including keyed focus, server corrections, forms,
PubSub, and reconnect.

```sh
# Write the baseline hook from the Git checkout into a temporary file.
baseline=$(mktemp)
git show b01165c:assets/js/live_lift/client_hook.js > "$baseline"
node bench/browser_state_validation.mjs "$baseline"

# Run in the baseline and candidate, then repeat with the order reversed.
LIVE_LIFT_BENCH=1 LIVE_LIFT_TEST_DEPLOY=1 npm run e2e --prefix bench -- \
  --project=chromium bench/e2e/row_edit_profile.spec.mjs --grep '4x CPU'
```
