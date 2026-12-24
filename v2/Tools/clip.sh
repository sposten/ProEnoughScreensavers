#!/bin/bash
# Tools/clip.sh EventHorizon4   lists places where the station's solar panels cross other parts or the turning ring
cd "$(dirname "$0")/.."; mkdir -p build/clip
swiftc -suppress-warnings -swift-version 5 -O -wmo -parse-as-library -target arm64-apple-macos13.0 -o build/clip/$1 Engine/{Gfx,Renderer,Stage,Kit}.swift Savers/$1/Scene.swift Tools/clip.swift && build/clip/$1
