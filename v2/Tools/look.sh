#!/bin/bash
# Tools/look.sh <out.png> <Saver> <times> [times ...]   builds, proves the shader compiles, then stacks one contact sheet per list of times
cd "$(dirname "$0")/.."; O=$1; N=$2; shift 2; rm -f "$O"; M=$(mktemp -d); cp Engine/world.metal Engine/common.metal "$M"; T=${1%%,*}
rm -f build/$N-shot; QUICK=1 ./build.sh $N > build/review/$N.log 2>&1; if [ ! -x build/$N-shot ]; then grep -E "error:|No such" build/review/$N.log | sed 's/^.*Scene.swift/S/' | cut -c1-220 | sort -u | head -12; exit 1; fi
build/$N-shot build/$N.saver/Contents/Resources $M 64 40 $T > $M/log 2>&1; if ! ls $M/*.png >/dev/null 2>&1; then grep "error" $M/log | cut -c1-300 | sort -u | head -8; tail -2 $M/log | cut -c1-300; rm -r "$M"; exit 1; fi; rm -r "$M"
i=0; for q in "$@"; do i=$((i+1)); echo "$N $i $q"; done | xargs -P3 -L1 bash -c 'D=$(mktemp -d build/review/$0.XXXXXX); build/$0-shot build/$0.saver/Contents/Resources $D 960 600 $2 2>&1 | awk "/^t=/{printf \"%s %sms%s \", \$1, \$4, (\$NF>0?\" NaN!\":\"\")} END{print \"\"}"; build/sheet build/review/$0_$1.png 3 660 412 $D/*.png; rm -r $D'
r=$(echo "$1" | awk -F, '{print int((NF+2)/3)}'); build/sheet $O 1 1320 $((275*r)) $(for i in $(seq $#); do echo build/review/${N}_$i.png; done)
