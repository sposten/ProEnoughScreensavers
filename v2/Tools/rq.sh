#!/bin/bash
# Tools/rq.sh <Saver> <times> [times ...]   quick build once, then one contact sheet per list of times (build/review/<Saver>_1.png ...), two at a time
cd "$(dirname "$0")/.."; N=$1; shift; L=build/review/$N.log; mkdir -p build/review; QUICK=1 ./build.sh "$N" > $L 2>&1; if grep -q "error:" $L; then grep -E "^[^ ].*error:" $L | sed 's/^.*Scene.swift/S/' | cut -c1-200 | sort -u | head -20; exit 1; fi; if [ ! -x build/$N-shot ] || grep -q 'No such file' $L; then tail -3 $L; exit 1; fi
one() { D=$(mktemp -d build/review/$1.XXXXXX); "build/$1-shot" "build/$1.saver/Contents/Resources" "$D" 960 600 "$3" 2>&1 | awk '/^t=/{printf "%s %sms%s ", $1, $4, ($NF>0?" NaN!":"")} END{print ""}'; build/sheet "build/review/$1_$2.png" 3 660 412 "$D"/*.png; rm -r "$D"; }; export -f one
i=0; for T in "$@"; do i=$((i+1)); echo "$N $i $T"; done | xargs -P3 -L1 bash -c 'one $0 $1 $2'
