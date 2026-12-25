#!/bin/bash
# Tools/ms.sh <out.png> <times> [w h cols]   renders Tools/DevSheet with MS / MW from the environment (KEEP=1: no rebuild)
set -euo pipefail; cd "$(dirname "$0")/.."; R=build/dev; mkdir -p $R/res; [ -n "${KEEP:-}" ] || { cp Engine/common.metal Engine/world.metal Tools/DevSheet/scene.metal $R/res/; }; for f in Models5/*.mdl; do [ -e "$R/res/$(basename $f)" ] || ln -sf "$PWD/$f" $R/res/; done
[ -n "${KEEP:-}" ] && [ -x $R/dev ] || swiftc -suppress-warnings -swift-version 5 -O -wmo -parse-as-library -target arm64-apple-macos13.0 -o $R/dev Engine/{Gfx,Renderer,Stage,World,Motion,Cast}.swift Tools/DevSheet/Scene.swift Tools/shot.swift 2>&1 | grep -E "^[^ ].*error:" | cut -c1-300 | sort -u | head -20 || true
[ -x build/sheet ] || swiftc -O -o build/sheet Tools/sheet.swift 2>/dev/null
O=$(mktemp -d $R/out.XXXXXX); $R/dev $R/res $O ${3:-1200} ${4:-750} "$2" | tail -${TAIL:-2}; build/sheet "$1" ${5:-1} $((${CW:-${3:-1200}})) $((${CH:-${4:-750}})) $O/*.png; rm -r "$O"
