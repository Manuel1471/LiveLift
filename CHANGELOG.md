# Changelog

## Unreleased

- Roll out native components to a stable percentage of eligible sessions on
  the server. A policy applies on new mounts; emergency server-only switches
  take priority on mounted clients at the next synchronized interaction.
- Expose bounded server event counters and duration histograms in Prometheus
  text or as a map, without recording component names, user values or URLs.
  Static and connected rollout admissions are counted separately. The optional
  collector stays off unless the host explicitly starts it.
- Observe an island's synchronization status and interrupted edits without
  guessing whether a socket reconnect or visual update confirmed a save.
- Page an ordered catalog with a bounded server-side cursor window. Includes
  an executable Phoenix example with ordinary links and a local capacity gate.
- Check cached generated registries, declarations, source maps, reachable split
  chunks and the copied runtime without rewriting them: use
  `mix live_lift.compile --check` with the same generator options.

- **Compatibility change:** require Phoenix LiveView 1.2.17 or newer in the
  1.2.x line. Upgrade a host application's earlier lock before installing this
  candidate. The library and demo now lock 1.2.18 with Phoenix 1.8.19 and
  Plug 1.20.6.
- Refresh the browser projection when an ordinary Phoenix handler returns an
  application reply or an asynchronous LiveComponent update changes visible
  state. Preserve the original reply and do not acknowledge a new client action.
- Keep input/change deduplication scoped to the actual control. Reordered or
  independently mounted form fields no longer suppress one another's updates;
  typing in a large form no longer scans unrelated inputs to identify a control.
- Keep an in-flight optimistic action from running twice when switching a
  component back to server-only operation. Native, unsequenced events continue
  to run normally.
- Bound event labels in LiveLift telemetry to declared handler names and stop
  including arbitrary input names or values in LiveLift's parameter errors.
- Reduce repeated work in unchanged component snapshots and in the server
  renderer for compatibility islands with keyed lists. Native Phoenix HTML
  rendering is not replaced.
- Validate the exact contents of a locally built Hex package and install the
  packaged library in the generated Phoenix consumer test instead of relying
  on files that happen to exist in the checkout.

## 1.0.0

### Fixed

- Preserve original `socket.assigns` reads inside `update/3` callbacks and
  respect variable shadowing inside `fn` and `case` patterns when rewriting
  map-pattern event parameters.
- Reject literal `<` inside static `<textarea>` text and direct `<col>`
  children inside `<table>` with `E064` across both parsers.
- Preserve in-progress typing in `<input phx-debounce>` controls during
  unrelated renders while still applying actual value changes.
- Mangle JavaScript reserved words used as Elixir variable names in `@client`
  handlers.
- Reject reserved LiveView and LiveLift assign keys in `assign/3`, `update/3`,
  and `assign_new/3` (`E055`).
- Reject `<math>`, document-level tags, HTML `<image>`, void elements with
  children (`E064`), unsupported static `phx-*` directives (`E063`),
  user-authored `data-live-lift-*` attributes (`E061`), and local component
  `assigns` pattern matching (`E062`), and normalize mixed-case HTML tags and
  `<!doctype>` across both parsers.
- Recover cleanly to the authoritative snapshot if pending action replay throws
  during `applyAuthoritative`, guard `selectionStart`/`setSelectionRange` on
  unsupported input types, and clean up draft and class-command
  listeners/observers on unmount.
- Preserve keyed rows, focus, and local component content when the first
  client update crosses a conditional ancestor in server-rendered HEEx, or
  when LiveView changes state during lazy view loading.
- Reject HTML elements with special parsing that would produce different
  initial and client-rendered DOM, and dynamic HTML `title` contents, with a
  source-located `E064` diagnostic. SVG `title` remains supported.
- Preserve Phoenix's parsed newline values in native HEEx text and dynamic
  attributes after client updates, including CRLF split across bindings.
- Reject noncanonical float tags and tagged scalar root state in the
  browser, and match Elixir's float notation at the safe-integer boundary.
- Preserve literal URL parameters such as `&copy=plain` when a client
  render recreates a static HTML attribute.
- Reject malformed UTF-16 in browser state and event parameters before
  prediction, and require exact ASCII keys in validators and compilers.
- Match the browser's handling of a literal leading line break in `pre`
  and `textarea`.
- Preserve textarea edits and selection when a client render leaves its
  default value unchanged.
- Match Phoenix's initial render for dynamic line breaks in `pre` and
  `textarea`, including when an empty binding comes before the line break.
- Preserve Phoenix's empty `class` attribute when a native HEEx class
  binding evaluates to `nil`, `false`, or `true`.
- Match the browser-generated `tbody` when a native HEEx table contains
  direct rows, including when keyed rows move or a list becomes empty.
- Preserve inline SVG namespaces, attribute names, and keyed nodes during
  native HEEx updates.
- Keep the rendered option selected when a native `select` adds, removes,
  or reorders options.

### Performance

- Emit only transitively referenced JavaScript helpers per compiled module
  and registry (up to 87.9% smaller helper output on minimal modules).
- Scope keyed `:for` DOM reuse lookups to the loop's parent container
  instead of scanning the entire island.
- Reduce browser allocations when validating client state and rendering
  keyed loops.

## 0.1.0-rc.2

### Added

- Compile Phoenix's automatically colocated `.html.heex` files and point
  the audit diagnostics and generated source maps to the template file.
- Compile native `assign/2` with a literal map or keyword list and include
  newly assigned fields in the authoritative snapshot.
- Include inline local function components when auditing a native
  LiveView or LiveComponent.

### Fixed

- Preserve function component props ending in `?` or `!` in both HEEx
  parser paths.
- Apply form and event binding rules to HTML elements inside function
  components. Report unsupported props at the component call.
- Apply the same attribute-name rules with both HEEx parsers. Use
  `x-on:click` for Alpine event attributes in opted-in templates.
- Reject duplicate HTML attributes with different capitalization, including
  duplicates of a generated binding.
- Accept Phoenix's native form target metadata before client mount and
  when LiveLift is disabled.
- Report view loading failures through the browser's standard error
  event and omit exception details from loading and offline replay reports.
- Escape quotes in static template attributes emitted by the Elixir renderer,
  including compiled LiveView JS commands.
- Preserve bare HTML attributes such as `disabled`. Report unsupported
  spread attributes and align the fallback parser with Phoenix's attribute
  value and brace rules.
- Point to the source location when a document declaration appears inside
  a LiveLift template. Keep declarations in the Phoenix root layout.
- Map generated native actions to their Elixir handler definitions and
  outer expression lines when available.
- Preserve Phoenix's handling of server-side HEEx comments and report
  unclosed comments at their source location with both parser paths.
- Explain unsupported EEx body expressions with source coordinates and
  the corresponding HEEx bindings or directives.
- Match Elixir's optional event parameter reads, including missing
  values in nested bracket paths.
- Show a status message when reconnecting discards expired offline actions.
- Report `E063` for marked changes on multiple-select controls and on
  direct textareas or selects with unsupported field names.
- Apply form field and event constraints across local HEEx components
  and their default slots.
- Apply marked form restrictions to mixed-case control attributes and
  report input types written with HTML character references.

## 0.1.0-rc.1

First LiveLift release candidate for Hex. Supports Phoenix LiveView 1.2.x.
The integrated startup and asset installer target the standard Phoenix 1.8
layout.

- Opt in a routed LiveView or stateful LiveComponent with `use LiveLift`.
  Use `@client true` for optimistic events confirmed by LiveView or
  `@client :local` for transient display changes. Unmarked events use
  normal LiveView handling.
- Compile a defined subset of Elixir and HEEx, including keyed lists,
  bounded forms and local function components. Report unsupported
  forms with a diagnostic code and source location.
- Reconcile server snapshots with pending predictions and preserve keyed
  row identity. Support selected Phoenix JS commands, bounded timers, and
  opt-in draft recovery for text fields.
- Install with Mix or Igniter. Generate source maps and support optional
  split view chunks and TypeScript declarations. The browser runtime ships in Hex.
- Audit candidates, compare Elixir and JavaScript handler results, inspect
  state in development, and measure event traffic and latency.

See the [Phoenix guide](docs/phoenix-integration.md), the
[adoption practices](docs/best-practices.md), and the
[production limits](docs/production-readiness.md).
