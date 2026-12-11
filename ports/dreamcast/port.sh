PORT_TOOLCHAIN=cmake/toolchains/dreamcast-kos.cmake
PORT_ROM_VAR=ROMBUNDLER_DREAMCAST_ROM
PORT_LOCAL_DOCKER_PLATFORM=linux/amd64
PORT_MAKE_PLATFORM=unix
PORT_ALLOWED_CORES=(DUMMY FCEUMM)
PORT_PUSH_CORES=(fceumm)
PORT_CORE_MAKE_FLAGS='PATH="$KOS_BASE/utils/build_wrappers:$KOS_BASE/utils/gnu_wrappers:$PATH" CC=kos-cc AR=kos-ar STATIC_LINKING=1 fpic= TARGET=fceumm_libretro_dreamcast.a PLATFORM_DEFINES="-Dflashrom_read=fceumm_flashrom_read -Dflashrom_write=fceumm_flashrom_write"'

CI_ROWS=(
  'dreamcast-sh4|ubuntu-24.04||90|linux/amd64'
)
