#!/usr/bin/env bash
set -euo pipefail
elf=$1
config=$2
rom=$3
rom_name=$4
target=$5
project=$6
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/pkg/USRDIR"
bin="$PS3DEV/bin"
content_id=UP0000-RBND30001_00-0000000000000000
cp "$elf" "$work/rombundler.elf"
"$bin/sprxlinker" "$work/rombundler.elf"
"$bin/make_self_npdrm" "$work/rombundler.elf" "$work/pkg/USRDIR/EBOOT.BIN" "$content_id"
cp "$config" "$work/pkg/USRDIR/config.ini"
if [[ -n "$rom" ]]; then
  cp "$rom" "$work/pkg/USRDIR/$rom_name"
fi
if [[ -x "$bin/sfo" ]]; then
  "$bin/sfo" --title 'ROM Bundler' --appid RBND30001 -f "$project/sfo.xml" "$work/pkg/PARAM.SFO"
else
  python3 "$bin/sfo.py" --title 'ROM Bundler' --appid RBND30001 -f "$project/sfo.xml" "$work/pkg/PARAM.SFO"
fi
if [[ -x "$bin/pkg" ]]; then
  "$bin/pkg" --contentid "$content_id" "$work/pkg/" "$target"
else
  python3 "$bin/pkg.py" --contentid "$content_id" "$work/pkg/" "$target"
fi
test -s "$target"
