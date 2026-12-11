#!/usr/bin/env bash
# Modding M12: the exported game end to end, with a code mod installed; then the Workshop in the
# same build (community mods installed from a locally served registry).
#   1. export the "Android" preset (excludes tools/ and mods/) as a .pck
#   2. the Zombies package of the community registry (a code mod): ZOMBIES_PCK=<file>, or with
#      ZOMBIES_FROM_REGISTRY=1 downloaded from Hm589158/CoMI-Mod-Registry and checked against the
#      SHA-256 its index lists (CI does this). Neither: that part is skipped, and says so.
#   2b. the five platform reference mods of sdk/examples, exported as .zip by the SDK's CLI
#   3. run the exported pack (--main-pack) with tools/exported_pack_check.gd from outside it,
#      player mods in a temporary folder
# Usage: tools/exported_build_test.sh [godot binary]
set -euo pipefail
GODOT=${1:-godot}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/e2e"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"
rm -f "$OUT/classic.pck"
"$GODOT" --headless --path "$ROOT" --export-pack "Android" "$OUT/classic.pck" > "$TMP/export.log" 2>&1 || { tail -30 "$TMP/export.log"; exit 1; }
test -s "$OUT/classic.pck" || { tail -30 "$TMP/export.log"; echo "no classic.pck"; exit 1; }
ZPCK=${ZOMBIES_PCK:-}
if [ -z "$ZPCK" ] && [ "${ZOMBIES_FROM_REGISTRY:-0}" = 1 ]; then
  ZPCK="$TMP/comi_zombies.pck"
  python3 - "$ZPCK" <<'PY'
import hashlib, json, sys, urllib.request
idx = json.load(urllib.request.urlopen("https://raw.githubusercontent.com/Hm589158/CoMI-Mod-Registry/main/index.json", timeout=60))
v = next(m for m in idx["mods"] if m["id"] == "comi_zombies")["versions"][0]
data = urllib.request.urlopen(v["url"], timeout=120).read()
assert len(data) == v["size"] and hashlib.sha256(data).hexdigest() == v["sha256"], "the package does not match the registry"
open(sys.argv[1], "wb").write(data)
print("Zombies %s from the registry (%d bytes, SHA-256 checked)" % (v["version"], len(data)))
PY
fi
ZARG=()
if [ -n "$ZPCK" ]; then ZARG=("--zombies-pck=$ZPCK"); fi
# the platform's reference mods (sdk/examples), packaged by the SDK's own CLI
mkdir -p "$TMP/ref"
for id in wave_kit shadow_army nemesis tower_defense iron_frontier; do
  "$GODOT" --headless --path "$ROOT/sdk" --script tools/mod_cli.gd -- export "examples/$id" zip "$TMP/ref/$id.zip" > "$TMP/ref_$id.log" 2>&1 || { cat "$TMP/ref_$id.log"; exit 1; }
done
ZARG+=("--reference-mods=$TMP/ref")
# outside the project folder, so nothing but the pack is res://
cd "$TMP"
cp "$ROOT/tools/exported_pack_check.gd" "$TMP/check.gd"
"$GODOT" --headless --main-pack "$OUT/classic.pck" --script "$TMP/check.gd" -- \
  "--mods-dir=$TMP/mods" "--mod-data-dir=$TMP/data" "${ZARG[@]}" 2>&1 | grep -v "^Unicode parsing" | tee "$TMP/run.log" | grep -E "PASS|FAIL|SKIP|SCRIPT ERROR|EXPORTED BUILD TEST"
grep -q "EXPORTED BUILD TEST: PASS" "$TMP/run.log"
# the Workshop in the same exported build: the demo registry served locally, install / update /
# dependency / script trust / rollback / blocklist (tools/exported_workshop_check.gd)
cp "$ROOT/tools/exported_workshop_check.gd" "$TMP/workshop_check.gd"
"$GODOT" --headless --main-pack "$OUT/classic.pck" --script "$TMP/workshop_check.gd" -- \
  "--mods-dir=$TMP/wmods" "--mod-data-dir=$TMP/wdata" "--workshop-dir=$TMP/ws" "--registry=$ROOT/workshop/registry" 2>&1 | grep -v "^Unicode parsing" | tee "$TMP/wrun.log" | grep -E "PASS|FAIL|SCRIPT ERROR|EXPORTED WORKSHOP TEST"
grep -q "EXPORTED WORKSHOP TEST: PASS" "$TMP/wrun.log"
