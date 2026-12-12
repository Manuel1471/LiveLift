# Hydrating a conditional parent around keyed rows

## Question

Does the first client update preserve server-rendered keyed rows when a
native `:if` parent contains a `:for` and a local function component with
props and a default slot?

## Method

Render a composed HEEx fixture with an independent Phoenix.Component and
compile the same source with `Template.compile_liveview/4`. It contains a
conditional section, keyed rows, a local card with props and a slot, and
a marked `phx-click` with an element parameter. Start with two visible rows.
Mount the real hook on Phoenix's HTML, change only the
first row from a client action, then compare both visible rows with a fresh
Phoenix render. Check the second row's DOM identity and focused button in
Chromium, Firefox, and WebKit.

## Result

Before the correction, the initial DOM matched Phoenix. The first client
action retained both items in state, but removed the unchanged second row
from the DOM in all three browsers. Hydration had marked keyed descendants
without marking their conditional ancestor. The first update replaced that
ancestor; the second row's reuse marker could not find its old node inside
the newly created section.

The corrected hydration walks the actual sibling hierarchy, marks the
conditional ancestor and keyed descendants, and follows the browser's
implicit `tbody` for direct table rows. The new browser regression compares
the initial and updated values to independent Phoenix HTML and verifies
both row identities, focus, and the event parameter. It passes in all three
browsers. The preformatted-text corpus still reports zero differences for
32 initial, 88 updated, and 7 edited fixtures per browser. The shared
runtime measures 8,694 of the authorized 10,000 gzip bytes.

A review found a related lazy-load boundary: while the view module loads,
LiveView can update the state dataset without changing the ignored SSR
children. Hydrating those children with the new state lost both row
identities when the list order changed. The loader now retains the original
snapshot for hydration and renders the latest dataset state afterwards.
A persistent browser test delays the import, reorders two rows during
loading, and checks order, identity, labels and focus. It passes in all
three browsers; removing the snapshot selection made the test fail before
the fix.

## Decision and limits

Hydrate by parent and sibling order before the first client action. Keep
the server-rendered HTML and preserve the existing keyed-row identity
rule. For lazy loading, identify SSR nodes with the snapshot that produced
them, then apply the latest state. This spike proves the named composition
and regressions; it does not
claim that every arbitrary HEEx combination is supported. A browser DOM
test is necessary here because a synthetic DOM comparison alone did not
exercise the initial Phoenix parsing and hydration path.
