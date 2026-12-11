PORT_TOOLCHAIN=cmake/toolchains/openpandora.cmake
PORT_ROM_VAR=ROMBUNDLER_PANDORA_ROM
PORT_LOCAL_DOCKER_PLATFORM=linux/amd64
PORT_MAKE_PLATFORM=unix
PORT_ALLOWED_CORES=(DUMMY FCEUMM)
PORT_PUSH_CORES=(fceumm)
PORT_CORE_MAKE_FLAGS='PATH="$TOOLCHAIN/bin:$PATH" CC=arm-angstrom-linux-gnueabi-gcc AR=arm-angstrom-linux-gnueabi-ar STATIC_LINKING=1 fpic= TARGET=fceumm_libretro_pandora.a'

CI_ROWS=(
  'pandora-arm|ubuntu-24.04||90|linux/amd64'
)
