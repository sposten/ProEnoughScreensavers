#!/bin/bash
# KIT=a,b,c [COLS=7 VIEW=front FUR=12] Tools/kitsheet.sh out-prefix w h [t]   renders models; in the side view they must all look RIGHT
set -e; cd "$(dirname "$0")/.."; R=build/kitsheet-res; mkdir -p $R; cp Engine/*.metal Tools/KitSheet/scene.metal $R/; ln -sfn "$PWD"/Models/*.kit $R/
[ build/kitsheet -nt Engine/Kit.swift ] && [ build/kitsheet -nt Tools/KitSheet/Scene.swift ] && [ build/kitsheet -nt Engine/Stage.swift ] || swiftc -swift-version 5 -O -wmo -parse-as-library -target arm64-apple-macos13.0 -o build/kitsheet Engine/Gfx.swift Engine/Renderer.swift Engine/Stage.swift Engine/Kit.swift Tools/KitSheet/Scene.swift Tools/shot.swift
D=$(mktemp -d); build/kitsheet $R $D $2 $3 ${4:-0.6}; mv $D/*.png $1.png
