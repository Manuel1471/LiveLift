# Tell people whether a change is confirmed

For a mounted LiveLift root, read `element.dataset.liveLiftStatus`, or listen for the bubbling
`live-lift:status` event. Its entire `detail` is one of the strings below. No application
state, event parameters, form values or network messages are exposed by this API.

| Value | Meaning |
| --- | --- |
| `loading` | The local view chunk is loading. Native LiveComponent events still belong to LiveView. |
| `online` | The hook is ready and there are no outstanding **LiveLift optimistic actions**. This does not confirm unrelated native requests, debounced but unsent input, or a durable database write. |
| `pending` | At least one optimistic action is awaiting an authoritative acknowledgment. |
| `offline` | The hook saw a disconnect. An optimistic island stays offline until it gets a fresh snapshot, not merely a socket connection. |
| `server-only` | The local enhancement for a native LiveComponent failed to load or initialize. When connected, normal LiveView controls remain available. |
| `unavailable` | A client-only view could not initialize. There is no implied server replacement. |
| `blocked` | A reconciliation conflict makes the current sequence unsafe to continue. Verify the last action against server state before reloading. |

An intentionally server-rendered component with **no hook** has no status attribute.
Destroying a hook removes its attribute. Events are coalesced within a microtask and only
report changes; do not use them as an action receipt, audit stream, or online detector.
For newly registered listeners, read the current attribute as well.

## Example: a localized status outside an editable island

Place a pre-existing `<p id="payment-status" role="status" aria-live="polite"></p>` alongside
the island, not inside the subtree reconciled by the hook. This opt-in example reports
exceptional transitions; it does not steal focus, disable inputs or announce every keystroke.

```js
const output = document.querySelector("#payment-status");
const messages = {
  offline: "Connection interrupted. Changes may not be confirmed.",
  blocked: "Check the latest server record before trying again.",
  "server-only": "Local previews are unavailable. Connected controls still work.",
  unavailable: "This view could not load. Save any unsent text before reloading."
};
function update(phase) { output.textContent = messages[phase] ?? ""; }
document.addEventListener("live-lift:status", ({target, detail}) => {
  if (target.id === "payment-editor") update(detail);
});
update(document.querySelector("#payment-editor")?.dataset.liveLiftStatus);
```

For a persistent message separate from connection status, listen for `live-lift:interrupted`
on the same root. Its detail is `instance-changed` (unconfirmed operations or deliberately
discarded offline edits), `offline-expired` (queued edits timed out), or `replay-conflict`
(reconciliation failed). When several causes coincide, the more actionable one is reported:
conflict, instance change, then expiry. An interruption does **not** prove the server failed
to apply an action. Do not automatically resubmit, especially payments or other side effects.
Use business-level idempotency and authoritative record lookup for those operations.

This interface does not add storage or change configured offline replay policy. Use the
existing opt-in form draft support for eligible non-sensitive text fields when needed.
