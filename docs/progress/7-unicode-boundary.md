# Phase 7 — Unicode and identifier boundary

## Question and method

Can the browser predict with a string that Elixir cannot accept, or can
Elixir validate a key that the browser rejects? Review the state and
event validators on both sides, then exercise isolated UTF-16 surrogates,
a complete emoji, an ASCII key, and an ASCII key followed by LF.

## Result

JavaScript's `TextEncoder` replaces an isolated UTF-16 surrogate while
measuring bytes. Without an explicit check, the original malformed
string remained in a client prediction or event parameter. The shared
runtime now checks `String.prototype.isWellFormed()` before measuring
UTF-8 bytes. It rejects malformed text before mounting state or
predicting and sending an event. A complete emoji remains accepted.
[Browser support for `isWellFormed()`](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/String/isWellFormed)
covers the current Chromium, Firefox, and WebKit versions in the test
matrix.

Elixir's `$` regex anchor accepted a key immediately before a final LF,
whereas the browser's identifier check rejected it. State and event
parameter validators now use `\z` for an exact end. Both accept ordinary
ASCII identifiers and reject the trailing LF.

The negative Elixir tests failed before the anchor change and passed
after it. On 2026-11-28, `mix compile --warnings-as-errors` and the two
focused suites passed with 46 tests; the complete library suite passed
178 tests. `npm test` passed 37 runtime tests, including the new
mounting and event cases. The shared hook measured 8,207 gzip bytes
with esbuild 0.25.4 under the maintainer-authorized 8,224-byte cap.
The demo's development and deployed asset builds passed. With deployed
assets, the native pending-click convergence test passed in Chromium,
Firefox, and WebKit (three checks).

## Limits

These tests cover the validation boundary, including nested event
parameters. They do not replace the independent security review or
the broader HEEx corpus. The browser's form controls may normalize
some malformed input before LiveLift receives it; the runtime check
still applies to generated action values and direct event parameters.
