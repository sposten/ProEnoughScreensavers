#!/bin/bash
# Tools/rv.sh "Saver times" "Saver times" ...   renders several savers at once and prints only errors and slow frames
cd "$(dirname "$0")/.."
for A in "$@"; do set -- $A; (Tools/review.sh "$1" "$2" 2>&1 | grep -E "error:|NaN [1-9]|draw [1-9][0-9]\.|No such" | cut -c1-260 | sed "s/^/$1: /" | sort -u | head -12) & done; wait
