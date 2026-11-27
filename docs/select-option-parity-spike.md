# Select option parity spike

## Question

Does a client-rendered select retain Phoenix's selection when options
appear, disappear, or move? A form reads the active option's value,
while CSS and keyboard navigation also depend on the active index.

## Method and result

On 2026-11-27, the browser probe against `e3db541` compared the value
and index of three selects with the same Phoenix render. Each of
Chromium 158, Firefox 159, and WebKit 27.2 differed in two initial cases
and three updates. An inserted selected option fell back to the first
option. A keyed update could leave the index at `-1`.

The hook previously read the detached select's value after moving
children out of it. A detached render can also contain placeholders for
reused keyed options. The regression checks inserted and removed options,
duplicate values, a disabled option group, a list box, and an unmarked
multiple select. It compares the value, index, selected option indexes,
and rendered option attributes against the browser's Phoenix HTML.

```sh
npm ci --prefix bench
mix compile
node bench/preformatted_text_spike.mjs --verify
```

With LiveView 1.2.15, Elixir 1.20.2, and Node 26.5.0 on Apple M4,
all three browsers matched 32 initial renders and 88 updates. Six
select fixtures contributed 24 updates. The reordered keyed option
retained its DOM identity. Both parser suites passed 176 tests, the 35
Node tests passed, and the shared runtime measured 8,186 gzip bytes
with esbuild 0.25.4.

A clean extraction of `b253236` passed the same browser probe on
LiveView 1.2.0, and the local Hex package included the select formatter.
A second extraction with the default LiveView 1.2.15 lock passed 15
deployed-asset checks for native controls, validation, submission,
keyed focus, and server/browser DOM parity across the three browsers.
The form check verifies the selected value survives a textarea update
and returns to its initial value when the form resets.

## Decision and limits

Apply single-select defaults after reconciling the actual options.
Choose the last authored selection by index. In a dropdown without
an authored selection, choose the first enabled option. This keeps
keyed options reusable and avoids a second copy of the options. Multiple
selects keep their per-option selection. Their events use LiveView's
existing server path.
[HTML selection algorithm](https://html.spec.whatwg.org/multipage/form-elements.html#selectedness-setting-algorithm).
