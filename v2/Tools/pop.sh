#!/bin/bash
# Tools/pop.sh <Saver> [length in s]   looks for things popping in or out over the whole loop, in four parts at once
cd "$(dirname "$0")/.."; N=$1; L=${2:-150}; SRC="Engine/Kit.swift"; grep -q WorldScene Savers/$N/Scene.swift && SRC="Engine/World.swift Engine/Motion.swift Engine/Cast.swift"; swiftc -swift-version 5 -O -wmo -parse-as-library -target arm64-apple-macos13.0 -o build/$N-pop Engine/Gfx.swift Engine/Renderer.swift Engine/Stage.swift $SRC Savers/$N/Scene.swift Tools/pop.swift 2>/dev/null || exit 1
D=$(mktemp -d); for k in 0 1 2 3; do build/$N-pop build/$N.saver/Contents/Resources $((L * k / 4)) $((L * (k + 1) / 4)) > $D/$k & done; wait; cat $D/?; rm -r $D
