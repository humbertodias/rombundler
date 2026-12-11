#!/usr/bin/env bash
set -euo pipefail

elf=$1
config=$2
icon=$3
output=$4
rom=$5
rom_name=$6
core_package=$7
: "${OO_PS4_TOOLCHAIN:?Set OO_PS4_TOOLCHAIN to the OpenOrbis toolchain}"

title_id=RBND00001
content_id="IV0000-${title_id}_00-ROMBUNDLER000000"
version=01.00
tools_dir=${OO_PS4_TOOLCHAIN}/bin/linux
if [[ ! -x "${tools_dir}/create-fself" ]]; then
  tools_dir=${OO_PS4_TOOLCHAIN}/bin
fi
pkgtool="${tools_dir}/PkgTool.Core"
export DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1

mkdir -p "$(dirname "$output")"
work=$(mktemp -d "$(dirname "$elf")/ps4-package.XXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/title"
mkdir -p "$stage/sce_sys/about" "$stage/sce_module" "$stage/data"

cp "$elf" "$work/rombundler.elf"
python3 "$(dirname "$0")/patch-libc-init.py" "$work/rombundler.elf"
"${tools_dir}/create-fself" -in="$work/rombundler.elf" -out="$work/rombundler.oelf" \
  --eboot "$stage/eboot.bin" --paid 0x3800000000000011
test -s "$stage/eboot.bin"

cp "$config" "$stage/data/config.ini"
cp "$icon" "$stage/sce_sys/icon0.png"
if [[ -n "$rom" ]]; then
  cp "$rom" "$stage/data/$rom_name"
fi
if [[ -n "$core_package" ]]; then
  cp -aL "$core_package/system" "$stage/system"
  if [[ -f "$core_package/LICENSE" ]]; then
    cp "$core_package/LICENSE" "$stage/core.LICENSE"
  fi
fi

for sample in "$OO_PS4_TOOLCHAIN/samples/hello_world" "$OO_PS4_TOOLCHAIN/samples/input"; do
  if [[ -d "$sample/sce_module" ]]; then
    cp -a "$sample/sce_module/." "$stage/sce_module/"
  fi
  if [[ -f "$sample/sce_sys/about/right.sprx" ]]; then
    cp "$sample/sce_sys/about/right.sprx" "$stage/sce_sys/about/"
  fi
done
test -s "$stage/sce_module/libc.prx"
test -s "$stage/sce_module/libSceFios2.prx"

sfo="$stage/sce_sys/param.sfo"
"$pkgtool" sfo_new "$sfo"
sfo_entry() {
  "$pkgtool" sfo_setentry "$sfo" "$1" --type "$2" --maxsize "$3" --value "$4"
}
sfo_entry APP_TYPE Integer 4 1
sfo_entry APP_VER Utf8 8 "$version"
sfo_entry ATTRIBUTE Integer 4 0
sfo_entry CATEGORY Utf8 4 gd
sfo_entry CONTENT_ID Utf8 48 "$content_id"
sfo_entry DOWNLOAD_DATA_SIZE Integer 4 0
sfo_entry SYSTEM_VER Integer 4 0
sfo_entry TITLE Utf8 128 'ROM Bundler'
sfo_entry TITLE_ID Utf8 12 "$title_id"
sfo_entry VERSION Utf8 8 "$version"

python3 "$(dirname "$0")/write-gp4.py" "$stage" "$content_id" "$stage/pkg.gp4"
(cd "$stage" && "$pkgtool" pkg_build pkg.gp4 ..)
pkg="$work/$content_id.pkg"
test "$(od -An -tx1 -N4 "$pkg" | tr -d ' \n')" = 7f434e54
cp "$pkg" "$output"
