#!/bin/sh
# tbuild.sh <project> [extra typst args] — Typst build of a project's emitted XML.
export MSYS_NO_PATHCONV=1
S="C:/Users/samue/AppData/Local/Temp/claude/c4c3601ad8d8913c/e2c23fcb-fddd-48f9-b923-d40bf7a0cbd0/scratchpad"; R="C:/Users/samue/bible-compose/.claude/worktrees/typst-migration-plan-844bbb"
n=$1; shift
D=$S/projects/$n/.biblecompose/build/current
mkdir -p $S/typst-out
time "$S/typst-cli/bin/typst.exe" compile --root "C:/" --font-path "$R/tests/fonts" --font-path "$S/projects/$n/assets/fonts" --font-path "C:/Users/samue/AppData/Local/biblecompose/sile/71c559fc6d0bd569/fonts" --input doc="${D#C:}/document.xml" --input opts="${D#C:}/options.json" "$@" "$R/spike/typst/biblecompose.typ" "${OUT:-$S/typst-out/$n.pdf}"
