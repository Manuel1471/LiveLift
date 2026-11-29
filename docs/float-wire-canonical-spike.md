# Canonical float tags at the browser boundary

## Question

Do the browser validator and generated JavaScript use the same finite-float text as `Float.to_string/1` and `LiveLift.FloatWire.decode/1`?

## Method

Encode seeded IEEE-754 values with Elixir and compare their text and bits with generated JavaScript. Probe consecutive floating values around notation boundaries, including 2^53. For each canonical text, add a decimal zero and check that both decoders reject the alternate. Attempt to mount a float tag as the root state. The permanent corpus is in `test/live_lift/float_parity_test.exs` and uses 50,000 seeded bit patterns plus values near the boundaries.

## Result

The previous browser validator accepted noncanonical `1.00`, although Elixir rejected it. It also accepted a tagged scalar as root state, where the Elixir state API requires a map. The existing generated formatter selected fixed notation for some large values that Elixir emitted in scientific notation; one example was `-9.87826567893844e15` versus `-9878265678938440.0`. The relevant switch at the safe-integer boundary is explicit in the [OTP 27 Ryu formatter](https://github.com/erlang/otp/blob/OTP-27.3/erts/emulator/ryu/d2s.c#L2222-L2253) and [OTP 29 formatter](https://github.com/erlang/otp/blob/OTP-29.0.3/erts/emulator/ryu/to_chars.h#L72-L85).

## Decision and limits

Validate incoming tags by regenerating the canonical text from the parsed number and comparing the whole string. Make the generated formatter use the same notation rule, including the 2^53 switch. Keep root state a map. The seeded corpus verifies 68,433 canonical texts and 68,433 noncanonical variants on the local runtime; it is broad evidence, not a proof over every possible 64-bit pattern. Validate with browser tests and both supported OTP lines before claiming version-wide coverage.

## Candidate verification

On 2026-11-29, local macOS ARM64 with Elixir 1.20.2/OTP 29 and Node
26.5.0: `mix test` passed 184 tests; `cd assets && npm test` passed
39; the demo passed nine tests and its handler parity corpus. The
focused compiler and float cases passed in Chromium, Firefox and
WebKit. The complete `cd bench && npm run e2e` run passed 303 tests,
with 36 opt-in benchmark skips and no failures. A fresh Phoenix
consumer passed `sh test/integration/phoenix_consumer.sh`.

A separate read-only security review mounted 442,152 OTP 29 float texts
in Node, spanning all finite binary exponent fields and both signs. It
also checked 4,094 canonical texts and 4,094 noncanonical variants per
browser in Chromium, Firefox and WebKit, plus a tagged root float.
No difference appeared in that selected corpus. The review did not run
OTP 27. This is not an external security audit.

On Linux ARM64 Docker with Elixir 1.18.4/OTP 27.3.4.19 and Node
22.23.5, `mix test test/live_lift/float_parity_test.exs` passed 8/8
against LiveView 1.2.15. A separate fixed-seed corpus compared 54,784
finite bit patterns spanning every finite binary exponent field, both
signs, selected mantissas and boundary neighbors. Generated JavaScript
text and reconstructed bits matched `Float.to_string/1`; the hook accepted
the canonical tag, rejected every one-zero alternate, and rejected a
tagged root. The QA run used byte-identical copies of the current hook,
compiler and test in `/tmp/livelift-float-otp27.Z4XGnp`; it did not alter
the checkout. The corpus is a local verification, not a scheduled CI run.

The changed shared runtime measures 8,366 bytes gzip using
`python3 bench/runtime_budget.py "$PWD/examples/demo/_build/esbuild-darwin-arm64"`.
The maintainer raised the maximum to 10,000 bytes on 2026-11-29. The
8,366-byte candidate passes that local size gate, leaving 1,634 bytes.
The generated formatter is part of per-view code and has a separate
bundle cost. This local result does not substitute for hosted CI.

`python3 bench/island_bundle.py` measured 55,727 initial gzip bytes
for the split demo and 66,194 for the eager demo, with ten deferred
chunks. The immediately preceding `100abe3` candidate measured 55,626
and 66,255 bytes with the same command on the same machine. The split
entry grew 101 bytes while the eager entry shrank 61 bytes; these are
bundle measurements, not interaction latency measurements.
