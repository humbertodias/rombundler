PORT_LOCAL_DOCKER_PLATFORM := linux/amd64

CI_ARTIFACT := dreamcast-sh4

PORT_ALLOWED_CORES := DUMMY FCEUMM
PORT_PUSH_CORES := fceumm

PORT_MAKE_PLATFORM := unix
PORT_CORE_MAKE_FLAGS := PATH="$$KOS_BASE/utils/build_wrappers:$$KOS_BASE/utils/gnu_wrappers:$$PATH" CC=kos-cc AR=kos-ar STATIC_LINKING=1 fpic= TARGET=fceumm_libretro_dreamcast.a PLATFORM_DEFINES="-Dflashrom_read=fceumm_flashrom_read -Dflashrom_write=fceumm_flashrom_write"
