#!/usr/bin/env bash
# Modding M12: the exported Classic build with Zombies installed as a mod, end to end; then the
# Workshop in the same build (community mods installed from a locally served registry).
#   1. export the Classic preset ("Android": excludes tools/ and mods/comi_zombies/) as a .pck
#   2. pack the built-in Zombies into the mod .pck players import (tools/export_mod.gd)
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
rm -f "$OUT/classic.pck" "$OUT/comi_zombies.pck"
"$GODOT" --headless --path "$ROOT" --export-pack "Android" "$OUT/classic.pck" > "$TMP/export.log" 2>&1 || { tail -30 "$TMP/export.log"; exit 1; }
test -s "$OUT/classic.pck" || { tail -30 "$TMP/export.log"; echo "no classic.pck"; exit 1; }
"$GODOT" --headless --path "$ROOT" --script tools/export_mod.gd -- comi_zombies "$OUT/comi_zombies.pck" 2>&1 | grep -v "^Unicode parsing" | tail -3
test -s "$OUT/comi_zombies.pck"
# outside the project folder, so nothing but the pack is res://
cd "$TMP"
cp "$ROOT/tools/exported_pack_check.gd" "$TMP/check.gd"
"$GODOT" --headless --main-pack "$OUT/classic.pck" --script "$TMP/check.gd" -- \
  "--mods-dir=$TMP/mods" "--mod-data-dir=$TMP/data" "--zombies-pck=$OUT/comi_zombies.pck" 2>&1 | grep -v "^Unicode parsing" | tee "$TMP/run.log" | grep -E "PASS|FAIL|SCRIPT ERROR|EXPORTED BUILD TEST"
grep -q "EXPORTED BUILD TEST: PASS" "$TMP/run.log"
# the Workshop in the same exported build: the demo registry served locally, install / update /
# dependency / script trust / rollback / blocklist (tools/exported_workshop_check.gd)
cp "$ROOT/tools/exported_workshop_check.gd" "$TMP/workshop_check.gd"
"$GODOT" --headless --main-pack "$OUT/classic.pck" --script "$TMP/workshop_check.gd" -- \
  "--mods-dir=$TMP/wmods" "--mod-data-dir=$TMP/wdata" "--workshop-dir=$TMP/ws" "--registry=$ROOT/workshop/registry" 2>&1 | grep -v "^Unicode parsing" | tee "$TMP/wrun.log" | grep -E "PASS|FAIL|SCRIPT ERROR|EXPORTED WORKSHOP TEST"
grep -q "EXPORTED WORKSHOP TEST: PASS" "$TMP/wrun.log"
