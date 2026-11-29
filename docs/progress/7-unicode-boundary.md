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
runtime now checks for isolated surrogates with a Unicode regular
expression before measuring UTF-8 bytes. It rejects malformed text
before mounting state or predicting and sending an event. A complete
emoji remains accepted. The check uses no browser API beyond the
documented baseline.

Elixir's `$` regex anchor accepted a key immediately before a final LF,
whereas the browser's identifier check rejected it. State and event
parameter validators now use `\z` for an exact end. Both accept ordinary
ASCII identifiers and reject the trailing LF. The native handler compiler
also rejects a trailing LF in an event parameter path with source-located
diagnostic E057, so it cannot emit an action that the runtime would reject.
The template compiler now uses the exact end for marked form names,
direct controls, event directives and debounce values; it reports E063
or E061 at the template location. Generated JavaScript identifiers and
map-pattern keys use the same boundary.

The negative Elixir tests failed before the anchor change and passed
after it. On 2026-11-29, `mix format --check-formatted`,
`mix compile --warnings-as-errors` and the full library suite passed
182 tests. The focused fallback parser suite passed 31 tests.
`npm test` passed 38 runtime tests, including the new mounting and
event cases. The shared hook measured 8,218 gzip bytes
with esbuild 0.25.4 under the maintainer-authorized 8,224-byte cap.
The compiler regression failed before the exact-end check and passed
after it. A separate JavaScript test disables `isWellFormed` temporarily
to verify that the runtime does not depend on that newer browser API.
The demo's development and deployed asset builds passed. With deployed
assets, the native pending-click convergence test passed in Chromium,
Firefox, and WebKit (three checks).
The direct Unicode boundary test passed six checks in those three browsers,
covering invalid state and nested event parameters without mutation.
The demo parser corpus reported 12 matching trees, 28 matching
rejections, zero differing rejections and zero differing trees.

## Limits

These tests cover the validation boundary, including nested event
parameters. They do not replace the independent security review or
the broader HEEx corpus. The browser's form controls may normalize
some malformed input before LiveLift receives it; the runtime check
still applies to generated action values and direct event parameters.
