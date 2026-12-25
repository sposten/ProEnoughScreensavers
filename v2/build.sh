#!/bin/bash
# ./build.sh [Saver ...]    builds build/<Name>.saver (universal, macOS 13+), ad-hoc signed, plus build/<Name>-shot.
# QUICK=1 only builds the arm64 shot tool and resources.
set -euo pipefail
cd "$(dirname "$0")"
title() { [ -f Savers/$1/title.txt ] && { cat Savers/$1/title.txt; return; }; case $1 in FoldCity) echo "Fold City";; InkEmber) echo "Ink & Ember";; EventHorizon) echo "Event Horizon";; FoldCity2) echo "Fold City V2";; EventHorizon2) echo "Event Horizon V2";; TrenchRun) echo "Trench Run";; Redwood) echo "Redwood Cathedral";; IslandResort) echo "Island Resort";; NorthPole) echo "North Pole";; PopUpBook) echo "Pop-Up Book";; StarSpangled2) echo "Star Spangled V2";; SpookyJamboree2) echo "Spooky Jamboree V2";; LoveBurst2) echo "Love Burst V2";; NeonHorizon2) echo "Neon Horizon V2";; AbyssalGlow2) echo "Abyssal Glow V2";; *) echo "$1";; esac; }
ALL="$(ls Savers | tr '\n' ' ')"
for N in "${@:-$ALL}"; do for NAME in $N; do
  S=build/$NAME.saver; O=build/obj/$NAME; T="$(title $NAME)"
  rm -rf "$S"; mkdir -p "$S/Contents/MacOS" "$S/Contents/Resources" $O
  cp Engine/common.metal "$S/Contents/Resources/"; cp Savers/$NAME/scene.metal "$S/Contents/Resources/"
  ls Savers/$NAME/*.bin >/dev/null 2>&1 && cp Savers/$NAME/*.bin "$S/Contents/Resources/"
  XT="${T//&/&amp;}"
  sed -e "s/__NAME__/$NAME/g" -e "s/__TITLE__/${T//&/\\&}/g" Engine/SaverView.swift > $O/SaverView.swift
  sed -e "s/__NAME__/$NAME/g" -e "s/__TITLE__/${XT//&/\\&}/g" Engine/Info.plist > "$S/Contents/Info.plist"
  cp Engine/stage.metal "$S/Contents/Resources/" 2>/dev/null || true
  if grep -q "StoryScene" Savers/$NAME/Scene.swift; then cp Engine/kit.metal "$S/Contents/Resources/"; for K in $(grep -oE 'kit\.(model|points)\("[A-Za-z0-9]+"' Savers/$NAME/Scene.swift | sed 's/.*("//;s/"//' | sort -u); do cp Models/$K.kit Models/$K.far.kit "$S/Contents/Resources/"; done; fi
  SRC=(Engine/Gfx.swift Engine/Renderer.swift Engine/Stage.swift Engine/Kit.swift Savers/$NAME/Scene.swift)
  if grep -q "WorldScene" Savers/$NAME/Scene.swift; then SRC=(Engine/Gfx.swift Engine/Renderer.swift Engine/Stage.swift Engine/World.swift Engine/Motion.swift Engine/Cast.swift Savers/$NAME/Scene.swift); rm -f "$S/Contents/Resources/stage.metal"; cp Engine/world.metal "$S/Contents/Resources/"; for K in $(grep -oE 'w\.model\("[A-Za-z0-9]+"' Savers/$NAME/Scene.swift | sed 's/.*("//;s/"//' | sort -u); do cp Models5/$K.mdl "$S/Contents/Resources/"; done; fi
  swiftc -swift-version 5 -O -wmo -parse-as-library -target arm64-apple-macos13.0 -o build/$NAME-shot "${SRC[@]}" Tools/shot.swift
  [ -n "${QUICK:-}" ] && continue
  for A in arm64 x86_64; do
    swiftc -swift-version 5 -O -wmo -parse-as-library -target $A-apple-macos13.0 -module-name $NAME -Xlinker -bundle -o $O/$A "${SRC[@]}" $O/SaverView.swift -framework ScreenSaver -framework Metal -framework QuartzCore -framework AppKit
  done
  lipo -create $O/arm64 $O/x86_64 -output "$S/Contents/MacOS/$NAME"
  rm -rf $O/thumb; build/$NAME-shot "$S/Contents/Resources" $O/thumb 180 116 "$(cat Savers/$NAME/thumb.txt 2>/dev/null || echo 20)" >/dev/null
  cp $O/thumb/*.png "$S/Contents/Resources/thumbnail@2x.png"; sips -z 58 90 "$S/Contents/Resources/thumbnail@2x.png" --out "$S/Contents/Resources/thumbnail.png" >/dev/null
  codesign --force --sign - "$S"; echo "built $S ($(du -sh "$S" | cut -f1))"
done; done
