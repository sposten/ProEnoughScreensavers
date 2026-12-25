#!/bin/bash
# Tools/bake.sh file:model[,model] ...   bakes models with several Blenders at once (4 at most) and prints one line for each
cd "$(dirname "$0")/.."; mkdir -p build/bake
one() { f=${1%%:*}; m=${1#*:}; [ "$m" = "$1" ] && m=""; L=build/bake/$f.${m//,/_}.log; /opt/homebrew/bin/blender -b -P Tools/bl/$f.py -- ${m//,/ } > $L 2>&1; grep -E "^MODEL" $L; grep -E "Error|Traceback|kit5.py\", line|bl/$f.py\", line" $L | tail -4; }; export -f one
printf '%s\n' "$@" | xargs -P4 -I{} bash -c 'one {}'
