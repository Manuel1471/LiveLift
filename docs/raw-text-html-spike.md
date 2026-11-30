# Raw-text HTML inside an opted-in HEEx template

## Question

Can LiveLift compile children of HTML parser-special elements as ordinary
HEEx nodes and preserve Phoenix's browser DOM?

## Method

Compile `<tag><b>{@label}</b></tag>` with both LiveLift parsers and render
its initial HTML with `label = "value"`. In Chromium, Firefox, and WebKit,
compare the DOM parsed from that HTML with the DOM after `hook.render()`.
The probe used the original compiled BEAM code before the rejection change.
Check `noscript` with scripting both enabled and disabled. A second probe
uses Phoenix `~H`, LiveLift's compiler registry, and the real hook to compare
`template`, HTML `title`, and `listing` before and after a state update. Use
SVG `title` as a control. Compile the new source in memory to verify its
diagnostics before replacing the probe.

A security review also tested an HTML `div` nested under SVG `g`. The
browser's foreign-content rules leave SVG on that tag, so its descendant
`title` is HTML even though a simple tree walk would call it SVG.

## Result

Both LiveLift parsers previously produced a child `<b>` for all five tags.
With scripting enabled, all three browsers parsed that content as literal
text in the initial HTML: `textContent` was `<b>value</b>` and there was no
child `<b>`. The hook then created a child `<b>` and `textContent` became
`value`. `plaintext` also consumed its closing tag and following markup
through the end of the HTML input, so the initial DOM lost later siblings.
With scripting disabled, `noscript` parsed its child as markup; that does
not make its scripted behavior safe for the client subset. In the second
probe, the browser stored `<template>` children in `template.content`, while
the hook added them directly to the host element. HTML `title` interpreted
child markup and binding markers as text, while the hook created DOM nodes.
`listing` discarded a leading LF in the initial HTML but the hook retained
it. Chromium, Firefox, and WebKit reproduced these differences. The SVG
`title` control matched on mount and update.

The nested SVG case was also accepted by both parsers before the final
validation rule and produced a different initial hierarchy in Chromium.

The HTML Standard defines special parsing for these names, including raw
text and plaintext tokenizer states. See the
[parsing algorithm](https://html.spec.whatwg.org/multipage/parsing.html).

## Decision and limits

Reject HTML tags with incompatible parse modes at compilation with `E064`,
source location, and guidance to render such markup with LiveView outside
the LiveLift island or use a supported element. Allow static text in an
HTML `title`, but reject its dynamic or structural children. Preserve SVG
`title` and Phoenix's upper-initial component naming.

Reject the HTML start tags that leave SVG foreign content, including the
conditional `font` attributes named by the standard. Check this after
local component expansion so an app cannot hide the transition in a slot.
`pre` and `textarea` retain their supported, separately tested behavior.
The browser probe establishes this mismatch for the tested forms and three
engines tested. It does not establish parity for every HTML parsing mode or
arbitrary HEEx.

Recheck the compiler boundary with:

```sh
mix test test/live_lift/template_property_parity_test.exs
LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test test/live_lift/template_property_parity_test.exs
```

On 2026-11-29, the complete library suite passed 187 tests with each parser
configuration; the JavaScript suite passed 39, the demo passed 9 tests and
57 handler parity cases, and a fresh Phoenix consumer completed its installer,
asset, migration, and browser checks. The full Playwright run passed 312
checks across Chromium, Firefox, and WebKit, with 36 opt-in benchmarks
skipped. The runtime was unchanged by this compiler boundary.
