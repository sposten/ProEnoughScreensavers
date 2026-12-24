#!/bin/bash
# Tools/kit_all.sh   re-bakes every kit model, eight Blenders at a time
cd "$(dirname "$0")/.."
python3 - <<'P' | xargs -P 8 -L 1 blender -b --factory-startup -P Tools/kit_bake.py -- 2>&1 | grep '^KIT\|FAILED\|Error\|line '
import re
s=open('Tools/kit_bake.py').read(); n=[]
for b in re.findall(r'add\("\w+", """(.*?)"""\)',s,re.S): n+=[l.split()[0] for l in b.strip().split('\n')]
n+=re.findall(r'"(g\w+)": \("',s)
for i in range(24): print(*n[i::24])
P
