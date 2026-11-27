# ADR 0011 — Generate preformatted text normalization per view

## Status

Accepted on 2026-11-26 for the experimental 0.1 release line.

## Context

Phoenix emits HTML whose parser handles a leading line break and raw CRLF.
LiveLift renders directly into the DOM, where the same normalization must
be performed explicitly. The shared runtime was already near its 8 KiB
budget. The [browser spike](../preformatted-text-spike.md) records the
differences and the verification matrix.

## Decision

Keep one optional call in the shared renderer. Emit the normalization helper
in registries or standalone templates whose `pre` and `textarea` elements
have direct bindings. Apply it to the element before reconciliation so
dirty-value handling continues to compare the normal rendered defaults.

A formatter in the shared runtime would charge every app for this path.
The generated registry instead charges only builds containing the affected
templates. Literal line breaks continue to be handled by the compiler.

The renderer uses the same optional call for implicit table sections.
The table formatter operates on the detached table and its keyed-row
placeholders before reconciliation. A section is created only when a
direct row renders. This preserves the browser's empty-table shape and
keeps normal row reconciliation inside the existing section.
[Table spike and browser checks](../implicit-table-body-spike.md).

Inline SVG uses the same placement. A generated factory supplies the SVG
namespace at node creation, so reconciliation can keep the original SVG
nodes. Generated formatters adjust namespaced attributes and SVG text.
[SVG spike and browser checks](../svg-dom-spike.md).

A generated select formatter runs after the existing options reconcile.
It reads the final option order and applies the authored selection by
index. This preserves keyed option reuse and avoids cloning the options
to obtain the default selection.
[Select spike and browser checks](../select-option-parity-spike.md).
