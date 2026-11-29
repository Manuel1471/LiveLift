# Event parameter boundary checks

Date: 2026-11-29. Commit under test: `ef86bb8` plus the test changes in this delivery. Machine: local macOS development environment.

The server and browser hook independently accept a four-level map, 64 string leaves, and a parameter payload of exactly 65,536 bytes (including ASCII keys and UTF-8 values). Both reject the next map level, 65th leaf, and next two-byte UTF-8 character before applying the action. The server additionally accepts the maximum safe sequence integer and rejects the next integer. The client owns sequence generation, so an arbitrary sequence is not a client API input.

Commands and results:

```text
mix test test/live_lift/component_test.exs        40 passed
node --test assets/js/live_lift/client_hook.test.js 39 passed
mix test                                        183 passed
cd assets && npm test                           39 passed
mix format --check-formatted                    passed
```

These are boundary regressions for the published parameter contract. They do not establish the result for every possible JSON payload or replace the three-browser suite. No runtime code or wire protocol changed.
