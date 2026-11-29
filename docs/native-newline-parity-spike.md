# Native HEEx newline parity after a client update

## Question

Does a dynamic HEEx attribute or text binding keep the same DOM value after
LiveLift's first client render as it had in Phoenix's server HTML?

## Method

Compile a native button with `phx-value-note={@note}` and a text binding,
render its initial HTML with `Template.render_server/2`, then mount the real
hook. Set `@note`
to `"one\r\ntwo"`, `"one\rtwo"`, and `"one\ntwo"` while a marked action changes
only a separate count. Compare attributes, text nodes and the parameters
read by the first and second clicks in Chromium, Firefox and WebKit.

## Result

For CRLF and CR, all three browsers parsed the server HTML as `one\ntwo`.
After the first prediction, the hook wrote the original CRLF or CR into
`phx-value-note`, `title`, and normal text nodes. The second click then sent
a different parameter despite unchanged application state. The LF control
remained stable. The LinkeDOM differential runner reported equality on the
same fixtures, so that runner alone does not cover HTML parser newline
normalization.

The first correction exposed another boundary: adjacent bindings with
`left = "a\r"` and `right = "\nb"` form one CRLF in Phoenix's HTML source.
The browser parses that pair as one LF. Normalizing each binding separately
produced two LF characters. The second browser test renders independent
Phoenix.Component `~H` HTML to verify this case. The helper
`Template.render_server/2` inserts markers between bindings and cannot serve
as its oracle.

## Decision and limits

Normalize dynamic attribute and ordinary text DOM output to the browser's
HTML parsing form. Track CR across adjacent ordinary bindings so a split
CRLF becomes one LF, including inside a nested LiveLift component. Keep the
underlying Elixir/JavaScript state unchanged.
The `pre` and `textarea` formatter already handles leading line breaks and
CRLF spanning text boundaries; any runtime change must preserve those cases.
The real-browser regression compares server HTML, first and second predictions,
and event parameters across Chromium, Firefox, and WebKit. The first two cases
failed before their respective corrections and pass after them. The
third case covers a nested client component. All nine browser selections pass.
`pre`/`textarea` corpus reports zero differences across 32 initial, 88 updated,
and 7 edited fixtures per browser. The runtime measures 8,585/10,000 gzip
bytes using `python3 bench/runtime_budget.py` and the demo esbuild binary.
This spike does not change the supported HEEx language or prove parity for
arbitrary HEEx.
