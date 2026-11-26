# Phase 7 — Version policy and release notes

The [release guide](../release.md) defines versioning, deprecation notices
and migration expectations. The published `0.1.0-rc.1` warns when an app
opts into the legacy macros and continues to run them.

On 2026-11-24, on macOS 26.5.2 (arm64), Elixir 1.20.2 and OTP 29,
`elixir scripts/release_notes.exs check` printed the existing
`0.1.0-rc.1` release section. In a temporary copy of `mix.exs` and
`CHANGELOG.md`, a bump to `0.1.0-rc.2` failed validation until
`elixir scripts/release_notes.exs prepare` moved the pending notes.
The command preserved the existing release text byte for byte and left
an empty Unreleased section. The check rejected empty or duplicate
release sections. Repeating preparation reported an error and left the
changelog intact.

The publishing job writes the checked release notes to the GitHub Actions
summary and only attempts a publication after that step succeeds.
Verification through a hosted release run remains pending.

## Prerelease rehearsal

On 2026-11-24, a temporary bump to `0.1.0-rc.2` exposed an outdated
version in the local asset manifest. The generated views asked esbuild
for a runtime binding derived from the new Mix version. Packing the
unchanged manifest produced a different binding and esbuild rejected it.

Release preparation now aligns the local asset manifest and writes the
changelog section. The check rejects a manifest that differs from Mix.
In the same prerelease rehearsal, esbuild bundled the generated views
with the synchronized package. The regression test verifies the
version and notes before and after preparation. The version bump and
the locally packed assets are confined to the rehearsal.

The fresh Phoenix consumer passed with Igniter on the prepared
`0.1.0-rc.2` source. Both asset aliases, strict TypeScript, and rejection
of mismatched runtime bytes and versions were exercised. The local rerun
preloaded the same Tailwind 4.3.3 and esbuild 0.25.4 binaries after the
tool download stalled. The release-tooling test passed with Node 22 and
26.

## Signed package workflow

A local probe compared `mix hex.build` with the bytes returned by Hex's
tar builder during `mix hex.publish --dry-run --yes`. The contents archive
matched, while a different metadata key order changed the outer SHA-256.
The workflow therefore uses the checksum emitted for the accepted staged
package, instead of signing a separately built archive.

The checksum extractor accepted a staged package receipt alongside a docs
receipt and rejected missing, malformed, and duplicate package checksums
using local fixtures. The workflow grants attestation permissions to the
existing main-only Hex job and uses a pinned GitHub action to attest the
selected digest. The maintainer checks the staged checksum before approving.

The initial `0.1.0-rc.1` release predates this workflow. The verification
command for later releases is in the
[release guide](../release.md#verify-a-signed-release).

On 2026-11-25, the Hex registry listed `0.1.0-rc.1` as its only public
release. The [hosted publish job for `c65ae03`](https://github.com/Manuel1471/LiveLift/actions/runs/45739320913/job/139643758679)
passed the version check and skipped release preparation, staging, and
attestation. This verifies the existing-version guard.

## Verified public release

On 2026-11-26, the [hosted release job](https://github.com/Manuel1471/LiveLift/actions/runs/45741730074/job/139651693600)
staged and attested `0.1.0-rc.2`. The [public Hex release](https://hex.pm/packages/live_lift/0.1.0-rc.2)
and [versioned HexDocs](https://live-lift.hexdocs.pm/0.1.0-rc.2/) were available.
The downloaded public tarball had this SHA-256:

```text
1f2f537899715a933da543ecc9e8903ceeb340bcc10321ddebf17c6c991bbfe0
```

The public GitHub API returned one attestation bundle for that digest.
GitHub CLI 2.106.0 verified the bundle against the tarball using
`--signer-workflow Manuel1471/LiveLift/.github/workflows/ci.yml`,
`--source-ref refs/heads/main`, and
`--source-digest e84ef1b2b335e8196856d65079d2b2930cfce418`.
The verified result included one timestamp and the SLSA provenance v1
predicate. The signed release predates the local literal newline fix.

A fresh Phoenix 1.8.16 consumer installed the exact public release using
Igniter. It passed migration, four handler parity cases, both asset builds,
and source-map checks. Chromium 158, Firefox 159, and WebKit 27.2 confirmed
initial HTML, the predicted update before acknowledgment, the authoritative
save, and both emergency switches.

```sh
LIVE_LIFT_REGISTRY_VERSION=0.1.0-rc.2 LIVE_LIFT_INTEGRATION_IGNITER=1 \
  LIVE_LIFT_CONSUMER_BROWSER_PORT=4047 sh test/integration/phoenix_consumer.sh
```
