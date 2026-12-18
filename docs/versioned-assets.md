# Versioned browser assets

For Phoenix app developers using LiveLift 1.0.

LiveLift ships on Hex. The standard installer copies the matching runtime
and its TypeScript declaration from the Mix dependency. It also generates
a typed entry registry. The app's existing `mix assets.build` and
`mix assets.deploy` commands use these files automatically.

## Maintainer test for the local archive

Use this workflow when testing packaging and TypeScript resolution in the
LiveLift repository. The asset manifest is private and packing it creates
a local archive. Its sources must match the installed Hex version.

```sh
archive=$(cd /path/to/LiveLift/assets && npm pack --silent)
npm install --prefix assets --save-exact "/path/to/LiveLift/assets/$archive"
```

In both `assets.build` and `assets.deploy`, use this generator command before
esbuild.

```sh
mix live_lift.compile --npm-runtime --output assets/js/generated_views.js
```

Use the package in the existing LiveSocket entry point.

```typescript
import {createClientHook} from "live-lift-assets";
import {views} from "./generated_views.js";

const hooks = {...colocatedHooks, LiveLift: createClientHook(views)};
```

Keep the existing colocated hooks import. TypeScript can resolve the
declarations with NodeNext in an ESM directory, or with Bundler module resolution. The compiler
supports `--split` with either runtime. For the copied runtime, import
`createClientHook` from `./live_lift_runtime.js` as before.

A bundler message about a missing `__liveLiftRuntime_` export identifies a
runtime and registry built from different releases or different source
bytes. Use a local artifact that matches Hex, then regenerate and rebuild
the assets. For copied assets, rerun the generator and deploy the rebuilt
assets together.

## Catch stale generated assets before bundling

Use `--check` after restoring generated assets from a build cache or when a
project commits them. Run it from the consuming app, with **the same environment,
output path, generator options and dependency versions** used to create the files:

```sh
MIX_ENV=prod mix live_lift.compile --split --output assets/js/generated_views.js --check
```

A successful check exits 0. Missing, unreadable and stale outputs are listed by
path and return a nonzero status suitable for CI; no generated asset is written.
Run the same command without `--check` to regenerate, review or refresh the
cache, then run your normal bundler and tests. Checking immediately after
generating in the same step is not evidence that restored assets are current.

The check compares the bytes for the active registry, its type declaration,
source maps, every reachable split chunk, and the copied runtime and its types.
It compiles the consumer's Elixir code normally (so Mix may update `_build`);
it does not install dependencies, validate old digests retained for open tabs,
or inspect the deployed bundle. With `--npm-runtime`, the npm package is
**not** a generated output: validate its version binding with your real bundler.
Run the check before removing private source maps. Retained assets and maps
from older releases are not deleted; build releases in fresh output directories.
