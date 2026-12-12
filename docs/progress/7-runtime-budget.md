# Phase 7 — Check the shared runtime size in CI

CI checks the authorized 10,000-byte budget after installing the demo's pinned
esbuild binary. The Python script minifies the shared `client_hook.js`
as ES2022 ESM, compresses its output at gzip level 9 with a fixed
timestamp, and exits with an error if it exceeds 10,000 bytes. The test
matrix must pass before the Hex publishing job runs.

This measurement uses the shared hook. App code, generated view chunks
and Phoenix bundles have separate measurements in
[`performance-and-adoption.md`](../performance-and-adoption.md).

```sh
cd examples/demo
mix deps.get
mix assets.setup
esbuild=$(mix run --no-start --no-compile -e 'IO.write(Esbuild.bin_path())')
python3 ../../bench/runtime_budget.py "$esbuild"
```

On 2026-11-24, baseline `917a458` measured 8,189 bytes with esbuild
0.25.4 on macOS 26.5.2 (Apple M4) and in a Debian Linux ARM64 container
with Python 3.11.2 and zlib 1.2.13. An oversized copy measured 11,895
bytes and failed the same command. Node 22.15.0's bundled compressor
produced 8,202 bytes for the same minified input. The gate uses the
Python gzip method from the earlier runtime measurements.

The check is configured in GitHub Actions. Hosted execution remains
pending.

On 2026-11-28, the maintainer authorized raising the cap from 8,192 to
8,224 bytes for strict Unicode validation. On 2026-11-29 the shared
hook measured 8,218 gzip bytes with esbuild 0.25.4 and the same command. The check
continues to fail if a later change exceeds the new cap. Earlier
measurements above remain tied to their original cap.

On 2026-11-29 the maintainer authorized a further cap of 8,288 bytes so
static HTML attributes can be decoded in attribute context. The old hook
changed a literal URL containing `&copy=plain` after the first client render.
The regression is in `bench/e2e/static_attribute_entities.spec.mjs` and the
reason is recorded in `docs/static-attribute-entity-spike.md`. The candidate
measures 8,261 gzip bytes with esbuild 0.25.4, Python 3.9 and zlib on macOS
ARM64, leaving 27 bytes under the new cap. The earlier 8,224-byte cap rejected
this correction. The build check still fails when the candidate exceeds the
authorized cap.

On 2026-11-29 the maintainer authorized a maximum of 10,000 gzip bytes
for the shared runtime. Canonical float-tag validation now measures 8,366
bytes with the same esbuild and Python gzip method, leaving 1,634 bytes
under the cap. The 8,288-byte cap and its 8,261-byte measurement above
remain historical. The CI script still exits nonzero above the authorized
10,000-byte maximum.

On 2026-12-11, `python3 bench/runtime_budget.py examples/demo/_build/esbuild-darwin-arm64`
measured 8,824 of 10,000 gzip bytes on macOS arm64 (Elixir 1.20.2 / OTP 29,
Node v26.5.0), leaving 1,176 bytes under the cap. In the same pass,
`python3 bench/island_bundle.py` measured 66,715 gzip bytes eager and 56,114
gzip bytes split across 10 deferred chunks.

Later on 2026-12-11 (for the local `1.0.0` release preparation, same macOS
arm64 toolchain: Elixir 1.20.2 / OTP 29, Node v26.5.0),
`python3 bench/runtime_budget.py examples/demo/_build/esbuild-darwin-arm64`
measured 8,877 of 10,000 gzip bytes (1,123 bytes under the cap), and
`python3 bench/island_bundle.py` measured 66,766 gzip bytes eager and 56,167
gzip bytes split across 10 deferred chunks. Per-module transitive `@helpers`
tree-shaking reduced helper output on a minimal native `Counter` module from
18,996 to 2,303 bytes (-87.9%).
