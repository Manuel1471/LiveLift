# Preformatted text parity spike

For LiveLift maintainers investigating the 0.1 release line.

## Question

Does the browser renderer preserve the same initial contents and control
values as Phoenix HEEx for leading line breaks in `pre` and `textarea`?

## Method

From the repository root, run:

```sh
mix compile
node bench/preformatted_text_spike.mjs
```

The fixture compiles HEEx templates through Phoenix and through both
LiveLift parser paths. It requires the same LiveLift tree from both parsers.
Playwright parses Phoenix's initial HTML and compares it with a render by
the real browser hook. The probe compares `pre.textContent` and both
`textarea.defaultValue` and `textarea.value` in the three bundled engines.

## Result

On 2026-11-25, against compiler and runtime sources at `b1cb47d`, Chromium
158.0.8127.18, Firefox 159.0, and WebKit 27.2 each differed in six cases.
The other three cases matched in all three engines.

| Case | Initial Phoenix HTML parsed by the browser | LiveLift render |
| --- | --- | --- |
| Literal leading LF or CRLF in either element | One leading line break removed | Leading LF retained |
| Binding starts with LF and contains CRLF in `pre` | Leading LF removed and interior CRLF normalized | Both retained |
| Same binding in `textarea` | Leading LF removed and interior CRLF normalized | Leading LF retained. `defaultValue` preserves interior CRLF, while `value` normalizes it |
| `pre` starts with an HTML comment before LF | LF retained | LF retained |
| Binding starts with text and contains LF in either element | Same text and values | Same text and values |

HTML parsing ignores the first LF token in `pre` and `textarea` and
normalizes source newlines. The client's DOM construction does not run the
markup through that parser. [HTML parsing standard](https://html.spec.whatwg.org/multipage/parsing.html#parsing-main-inbody).

## Decision

Use the Phoenix HTML result as the oracle for literal and bound text.
An unconditional trim on DOM text would break the leading-comment case.
Measure the eventual fix against the shared runtime limit, currently
8,192 gzip bytes. The probe covers initial contents and a full client
render. A fix also needs state transitions and a textarea with user edits
to verify reconciliation.

## Literal line breaks

The compiler now omits one literal LF, CRLF, or CR from the client tree
when it immediately follows the opening tag. The Elixir renderer retains
that line break in the HTML it sends to the browser. A preceding HTML
comment keeps the line break intact. A second authored line break remains
visible.

On 2026-11-25, the expanded probe matched nine of eleven cases in each
engine. All literal cases passed, including a lone CR and two consecutive
line breaks. The two bindings with a leading LF and interior CRLF still
differ. The shared runtime remains at 8,192 gzip bytes. The library passed
173 tests with each parser on LiveView 1.2.15 and all 15 parser tests on
LiveView 1.2.0. The demo passed nine tests, 57 handler parity cases, and
both asset builds.

## Textarea edits and state transitions

The expanded probe renders four updates for each binding fixture and
checks a focused textarea edit during a render with the same template
state. It then applies a value change to confirm that actual changes
still propagate to the control. Before the fix, all six textarea cases
lost their edit and selection in each browser.

LiveLift now compares the current and incoming `defaultValue` before
reconciling the textarea. A render with the same default preserves its
live value, focus, and selection. The browser suite enforces that path
and the subsequent value change separately from multiline parity:

```sh
mix compile
node bench/preformatted_text_spike.mjs --verify
python3 bench/runtime_budget.py "$PWD/examples/demo/_build/esbuild-darwin-arm64"
```

On 2026-11-26, Chromium 158, Firefox 159, and WebKit 27.2 passed all
six edit checks and three subsequent value changes each. The expanded
multiline probe still found four differences at the first render and
14 across 24 updates per engine. An empty binding before a line break
is among the remaining cases. The runtime measured 8,181 gzip bytes
with the standard esbuild and gzip check.

## Dynamic line breaks

The generated registry attaches a formatter only to applicable `pre`
and `textarea` elements with direct bindings. It preserves the leading
newline rules across empty bindings, real HTML comments in `pre`, and
conditional children. CRLF that crosses a text boundary is treated as
one line break. The formatter works on detached DOM text nodes. Dynamic
values are never parsed as markup.

On 2026-11-26, the generated-code check `node bench/preformatted_text_spike.mjs
--verify` matched Phoenix in all 17 initial cases and 40 state transitions
per browser. Each engine also passed seven editing checks and four subsequent
value changes. The probe checks that a literal-only registry omits the helper.
Both parser suites passed 173 tests, 34 Node runtime tests passed, and 12
form checks passed with deployed assets. The extracted Hex package included
the formatter source. The shared runtime measured 8,191 gzip bytes.

These fixtures verify direct text bindings and native conditional children.
The broader HEEx corpus and the independent review remain separate criteria.
See [ADR 0011](decisions/ADR-0011-generated-text-normalization.md) for the
placement and budget trade-off.
