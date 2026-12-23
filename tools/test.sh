#!/usr/bin/env bash
# Builds the cartridge, then plays it in the VCS Emulator beside the real game's rules. test.sh [picture folder]
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/build.py
odin build test -collection:vcs=../vcs-emulator -collection:ltt=../load-the-truck -o:speed -define:BLIT=$(awk '$1 == "noise" {print $2}' build/names.txt) -define:HELD=$(awk '$1 == "HELD_COLOR" {print $2}' build/names.txt) -out:build/play.bin
jobs=
for part in 1 2 3; do build/play.bin load $part "$@" & jobs="$jobs $!"; done
for seed in 1 2 3; do build/play.bin random 120 $seed & jobs="$jobs $!"; done
bad=0
for job in $jobs; do wait "$job" || bad=1; done
exit $bad
