# Implicit table body parity spike

## Question

Does a LiveLift render preserve Phoenix's table structure when the template
places a row directly inside a table? The browser inserts a `tbody` when
parsing the server HTML, and LiveLift creates nodes directly with the DOM API.

## Method and result

On 2026-11-26, a probe based on `da7e0e0` compiled the same HEEx through
Phoenix and each LiveLift parser. Chromium 158 received the Phoenix HTML
and compared its table children with the client-rendered DOM. It found
a missing implicit `tbody` and the keyed case raised
`LiveLift node changed parent before reconciliation`.

The browser parity check now compares explicit and implicit sections,
conditional rows, and a keyed list through reorder, empty, and restored
states. It checks that a reordered edited cell retains its value, focus,
and selection. A preformatted cell exercises both generated formatters
in one view.

```sh
npm ci --prefix bench
mix compile
node bench/preformatted_text_spike.mjs --verify
```

On macOS 26.5.2 (Apple M4), Chromium 158.0.8127.18, Firefox 159.0, and
WebKit 27.2 each passed 22 initial comparisons and 52 updates, including
five table cases and 12 table updates. Each engine also preserved the
edited cell when its keyed row moved. The 176 library tests passed with
each parser, the 35 Node tests passed, and the shared runtime measured
8,191 gzip bytes using esbuild 0.25.4.

## Decision and limits

Attach the formatter to generated views with direct table rows. Wrap
rendered rows and their keyed placeholders before reconciliation. Explicit
row groups continue through ordinary DOM rendering. The shared hook keeps
one optional formatter call.
[Formatter placement](decisions/ADR-0011-generated-text-normalization.md).

The spike covers row grouping for well-formed tables. Use explicit
sections for multiple row groups. The cases do not cover the browser's
recovery from invalid table markup.
