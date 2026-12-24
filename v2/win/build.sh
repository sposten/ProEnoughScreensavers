#!/bin/bash
# win/build.sh [Saver ...]   builds the PC versions on this Mac: build/win/<Name>.scr and build/win/<Name>Setup.exe
# (C# compiled with Roslyn from ~/.dotnet against the .NET Framework 4.8 reference assemblies, shaders translated from Metal).
set -euo pipefail
cd "$(dirname "$0")/.."; O=build/win; mkdir -p $O; D=~/.dotnet; REF=$D/refs/net48; OLD=../classic/NeonHorizon/installer
CSC=($D/dotnet "$(ls -d $D/sdk/*/Roslyn/bincore | tail -1)/csc.dll" /nologo /noconfig /nostdlib+ /target:winexe /platform:x64 /optimize+ /deterministic /nowarn:0649)
REFS=(); for r in mscorlib System System.Core System.Drawing System.Windows.Forms; do REFS+=("/r:$REF/$r.dll"); done
swiftc -O -o $O/ico win/Tools/ico.swift
for N in ${@:-FoldCity2 EventHorizon2}; do
  ID=$(echo $N | tr A-Z a-z); eval "$(python3 - $ID <<'P'
import json,sys,shlex
e=[x for x in json.load(open('catalog.json')) if x['id']==sys.argv[1]][0]; print('T=%s; ABOUT=%s'%(shlex.quote(e['name']),shlex.quote(e['description'])))
P
)"
  F=${T// /}; G=$O/obj/$N; mkdir -p $G
  python3 win/Tools/msl2glsl.py win/gen/$N Engine/common.metal $(grep -q 'usesStage = true' Savers/$N/Scene.swift && echo Engine/stage.metal) Savers/$N/scene.metal
  RES=(); for f in win/gen/$N/*.{vert,frag}; do RES+=("/resource:$f,$(basename $f)"); done
  $O/ico previews/$ID.jpg $G/icon.ico
  cat > $G/Info.cs <<C
[assembly: System.Reflection.AssemblyTitle("$T Screensaver")]
[assembly: System.Reflection.AssemblyVersion("1.0.0.0")]
namespace Saver2 { static class Info { public const string Name = "$F", Title = "$T"; } }
C
  "${CSC[@]}" /win32icon:$G/icon.ico /out:$O/$F.scr "${REFS[@]}" "${RES[@]}" win/Engine/*.cs win/Savers/$N.cs $G/Info.cs
  python3 - "$OLD/Setup.cs" $G/Setup.cs "$F" "$T" "$ABOUT" $ID <<'P'
import sys,re,json
src,out,F,T,about,i=sys.argv[1:]; s=open(src,encoding='utf-8-sig').read()
s,n=re.subn(r'"Neon sports cars.*?HDR screens\.', lambda m: json.dumps(about+' With HDR10 glow on HDR screens.',ensure_ascii=False)[:-1], s); assert n==1
s=s.replace('https://www.navesink.net/neonhorizon/','https://www.navesink.net/screensavers/#'+i).replace('Neon Horizon',T).replace('NeonHorizon',F).replace('NEONHORIZON',F.upper()).replace('synth_setup.log',F+'_setup.log').replace('SynthSetup','SaverSetup')
assert not re.search('neon ?horizon|synth',s,re.I) or 'neon' in T.lower(); open(out,'w',encoding='utf-8').write(s)
P
  "${CSC[@]}" /win32icon:$G/icon.ico /win32manifest:$OLD/app.manifest /out:$O/${F}Setup.exe "${REFS[@]}" /resource:$O/$F.scr,$F.scr $G/Setup.cs
  ls -l $O/$F.scr $O/${F}Setup.exe | awk '{print $5, $NF}'
done
