#!/usr/bin/env bash
# Builds docs/ for GitHub Pages (served from main, /docs): the VCS Emulator with this cartridge in it. Commits nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/build.py
rm -rf docs && mkdir docs
cp ../vcs-emulator/docs/{odin.js,vcs.wasm} build/load-the-truck.a26 docs/
touch docs/.nojekyll
python3 tools/page.py ../vcs-emulator/docs/index.html docs
echo "docs/ ready: $(du -sh docs | cut -f1)"
