#!/bin/bash
# Tools/review.sh <Saver> <times> [outdir] [w h]   build quickly and render frames into a new subfolder of <outdir>
set -euo pipefail
cd "$(dirname "$0")/.."
D=$(mktemp -d "${3:-build/review}/$1.XXXXXX")
QUICK=1 ./build.sh "$1" 2>&1 | grep "error\|cp:" | cut -c1-300 | sort -u | head -14 || true
"build/$1-shot" "build/$1.saver/Contents/Resources" "$D" "${4:-1280}" "${5:-800}" "$2"
build/sheet "${3:-build/review}/$1.png" 3 ${COLS_W:-660} ${COLS_H:-412} "$D"/*.png
