# Static HTML entities in attributes

## Question

Does decoding a compiled static attribute as HTML text preserve the value Phoenix rendered for a quoted attribute?

## Method

Compile a native template containing links to `/docs?page=1&copy=plain` and `/docs?page=1&amp;copy=plain`. Render its initial HTML with `LiveLift.Template.render_server/2`, then have the browser hook render the compiled tree. Compare the DOM `href` before and after the client render in Chromium, Firefox and WebKit. The focused browser test is `bench/e2e/static_attribute_entities.spec.mjs`; an Elixir/LinkeDOM comparison is in `test/live_lift/template_property_parity_test.exs`.

## Result

The original hook decoded attribute content through a `span`'s `innerHTML`. Chromium interpreted `&copy=plain` as text content and changed the link from `/docs?page=1&copy=plain` to `/docs?page=1©=plain`. Attribute parsing leaves that ambiguous semicolon-free sequence intact. A normal `&amp;` reference still decodes to `&`.

## Limits and decision

The finding concerns compile-time literal attributes when the hook creates DOM on the client. Dynamic values use a separate path. Decode static attributes in an HTML attribute context; keep text nodes in a text context. The browser regression must cover all three supported engines. This test does not establish parity for every HTML entity spelling.

## Verification

On 2026-11-29, the local macOS ARM64 candidate after `083ddb0` passed
`mix test` (184), `cd assets && npm test` (39), the focused browser test
in Chromium, Firefox and WebKit (3/3), and the demo's nine tests and handler
parity cases. `mix format --check-formatted`,
`mix compile --warnings-as-errors`, `mix assets.build` and
`mix assets.deploy` passed. The browser test loads the current source hook
as a module in a clean page and compares it against Elixir's server HTML;
it does not load the digested demo hook. A second security review compared
11 attribute values per browser (33 comparisons) and found no difference
or injection in the wrapper cases tested.

The complete `cd bench && npm run e2e` run passed 303 tests, skipped 36
opt-in benchmark cases, and failed none across Chromium, Firefox and
WebKit. `sh test/integration/phoenix_consumer.sh` passed in a fresh app,
including migration, handler parity, asset builds and opt-in reversal.
The full browser suite exercises the ordinary demo assets; the focused
attribute test exercises the current source hook directly.

The shared hook measures 8,261 gzip bytes after minification, within the
maintainer-authorized 8,288-byte budget. `python3 bench/island_bundle.py`
measured 55,626 initial gzip bytes for the split demo and 66,255 for its
eager build, with ten deferred chunks. These are local measurements of
this candidate; the previous published performance baseline used a
different code revision, so the figures are not a controlled speed
comparison. `npm run dom` sampled 50 list actions at each size, but does
not exercise attribute decoding and is not evidence of rendering speed
for this fix.
