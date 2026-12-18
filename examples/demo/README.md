# LiveLift browser demo

This Phoenix app uses LiveLift through a local path dependency. From this
directory, start it with:

```sh
mix setup
mix phx.server
```

## Compare event modes

Open <http://localhost:4000/local-actions>.

- **Reverse preview** runs an `@client :local` handler. The order changes
  in the browser and no LiveView event is sent.
- **Increase shared count** runs an `@client true` handler. The browser
  predicts the new count and LiveView confirms it.
- **Select a row** sends its ID to an unmarked server handler. The selected
  row updates without disturbing the local order. Reload the page to reset
  the preview.

The [home page](http://localhost:4000/) also uses native LiveComponents.
Try changing the score locally, triggering a separate server event, and
saving the selected score. The task list keeps its edits in the browser.

## Explore native components

| Route | What to try |
| --- | --- |
| [Counter](http://localhost:4000/native-counter) | Compare an optimistic counter with its [server-only view](http://localhost:4000/native-counter-server). |
| [List](http://localhost:4000/native-list) | Rename and reorder keyed rows. |
| [Form](http://localhost:4000/native-form) | Try draft recovery and submit through LiveView. |
| [Timer](http://localhost:4000/native-timer) | Compare a timed prediction with its server result. |

`mix setup` and `mix assets.build` regenerate the browser registry and
runtime in `assets/js`. Rebuild assets after editing a marked handler or
its HEEx. This demo uses in-memory state. Run `mix test` for the app's
server tests and `mix live_lift.test --cases test/live_lift_cases.json`
for Elixir and JavaScript parity.

### Exercise independent user sessions

From the repository root, after installing the dependencies for the demo and
`bench`, run:

```sh
cd bench
npm run e2e -- e2e/session_isolation.spec.mjs --project=chromium
```

The check runs independent browser sessions against a loopback Phoenix server.
Each session saves a different value. Resetting one must not affect the others.
Set `LIVE_LIFT_SESSION_PROFILE=1` to run eight sessions and print median and
p95 click-to-DOM and click-to-confirmation times. These are small local
measurements, not a production capacity claim. Use `LIVE_LIFT_E2E_PORT=4183`
(or another free port) when validating concurrent checkouts. Optionally set
`LIVE_LIFT_E2E_SYSTEM_CHROME=1` to use an installed Google Chrome; CI still
uses the browsers pinned with Playwright.
