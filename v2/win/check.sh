#!/bin/bash
# win/check.sh <Saver> <w> <h> <t1,t2,...>   renders the same frames with the PC engine (OpenGL, on this Mac) and the Mac
# engine (Metal) into build/win/check/<Saver>/{pc,mac}. Needs `QUICK=1 ./build.sh <Saver>` or a full build first.
set -euo pipefail
cd "$(dirname "$0")/.."; N=$1; O=build/win/check/$N; mkdir -p $O/pc $O/mac; D=~/.dotnet
python3 win/Tools/msl2glsl.py win/gen/$N Engine/common.metal $(grep -q 'usesStage = true' Savers/$N/Scene.swift && echo Engine/stage.metal) Savers/$N/scene.metal
RES=(); for f in win/gen/$N/*.{vert,frag}; do RES+=("/resource:$f,$(basename $f)"); done
R=$(ls -d $D/packs/Microsoft.NETCore.App.Ref/*/ref/net* | tail -1); REFS=(); for f in $R/*.dll; do REFS+=("/r:$f"); done
$D/dotnet "$(ls -d $D/sdk/*/Roslyn/bincore | tail -1)/csc.dll" /nologo /noconfig /nostdlib+ /optimize+ /target:exe /out:$O/Shot.dll "${REFS[@]}" "${RES[@]}" win/Engine/{GL,Gfx,Stage,Renderer}.cs win/Savers/$N.cs win/Tools/Shot.cs
V=$(ls $D/shared/Microsoft.NETCore.App | tail -1); echo "{\"runtimeOptions\":{\"framework\":{\"name\":\"Microsoft.NETCore.App\",\"version\":\"$V\"}}}" > $O/Shot.runtimeconfig.json
$D/dotnet $O/Shot.dll $O/pc $2 $3 $4 | sed 's/^/pc  /'
build/$N-shot build/$N.saver/Contents/Resources $O/mac $2 $3 $4 | sed 's/^/mac /'
