#!/bin/sh
# Run from anywhere. Exercises the published task entry point using only the
# payload of a locally built Hex archive. No network if root deps are present.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/live_lift_asset_drift.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/package" "$tmp/consumer/lib"
(cd "$root" && mix hex.build --output "$tmp/package.tar" >/dev/null)
python3 "$root/scripts/check_hex_package.py" "$tmp/package.tar"
tar -xOf "$tmp/package.tar" contents.tar.gz | tar -xz -C "$tmp/package"
cd "$tmp/consumer"
cat > mix.exs <<'MIX'
defmodule AssetGate.MixProject do
  use Mix.Project
  def project, do: [app: :asset_gate, version: "0.1.0", deps: [{:live_lift, path: "../package"}]]
end
MIX
cat > lib/counter.ex <<'EX'
defmodule AssetGate.Counter do
  use Phoenix.LiveComponent
  use LiveLift
  def render(assigns), do: ~H"<button phx-click='inc' phx-target={@myself}>{@count}</button>"
  @client true
  def handle_event("inc", _, socket), do: {:noreply, assign(socket, :count, socket.assigns.count + 1)}
end
EX
cp "$root/mix.lock" mix.lock
export MIX_ENV=prod
if [ -d "$root/deps" ]; then cp -R "$root/deps" deps; else mix deps.get --only prod; fi

for mode in eager split; do
  set -- --output "assets/$mode/registry.js"
  if [ "$mode" = split ]; then set -- "$@" --split; fi
  mix live_lift.compile "$@"
  mix live_lift.compile "$@" --check
done
chunk=assets/split/registry_views/AssetGate.Counter.js
test -s "$chunk"
cp "$chunk" before.js
cp "$chunk.map" before.map
# Evolve a real handler after a CI cache restore. Both its generated JS
# and embedded source should drift; checking must not repair either file.
sed 's/count + 1/count + 22/' lib/counter.ex > lib/counter.next
mv lib/counter.next lib/counter.ex
for mode in eager split; do
  set -- --output "assets/$mode/registry.js"
  if [ "$mode" = split ]; then set -- "$@" --split; fi
  if mix live_lift.compile "$@" --check > "$mode.log" 2>&1; then
    echo "unexpected success for $mode stale assets" >&2; exit 1
  fi
done
grep -Fq 'stale: assets/eager/registry.js' eager.log
grep -Fq "stale: $chunk" split.log
grep -Fq "stale: $chunk.map" split.log
cmp "$chunk" before.js
cmp "$chunk.map" before.map
mix live_lift.compile --split --output assets/split/registry.js
mix live_lift.compile --split --output assets/split/registry.js --check
printf '%s\n' 'Hex consumer detected real handler drift in eager and split modes without rewriting cached assets.'
