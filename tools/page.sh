#!/usr/bin/env bash
# Puts the VCS Emulator's page in build/web with this cartridge already in it, to play locally.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/build.py
rm -rf build/web && mkdir -p build/web
cp ../vcs-emulator/docs/{index.html,odin.js,vcs.wasm} build/load-the-truck.a26 build/web/
python3 - <<'P'
path = "build/web/index.html"
page = open(path).read()
start = "  vcs = mem.exports;\n  describe();\n"
assert page.count(start) == 1, "the emulator's page has changed"
open(path, "w").write(page.replace(start, start + '''  fetch("load-the-truck.a26", { cache: "no-store" }).then((r) => r.arrayBuffer()).then((b) => insert(new Uint8Array(b), "Load the Truck"));\n'''))
P
