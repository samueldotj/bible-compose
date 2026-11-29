#!/bin/sh
# cmp.sh <project> <from> <to> <out.png> [ppi]
export MSYS_NO_PATHCONV=1
S="C:/Users/samue/AppData/Local/Temp/claude/c4c3601ad8d8913c/e2c23fcb-fddd-48f9-b923-d40bf7a0cbd0/scratchpad"
"$S/typst-cli/bin/typst.exe" compile --root "C:/" --input a="${S#C:}/baseline/$1.pdf" --input b="${S#C:}/typst-out/$1.pdf" --input from=$2 --input to=$3 "$S/compare.typ" "$S/out/$4" --ppi ${5:-90}
