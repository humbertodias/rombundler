PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
CI_ARTIFACT := zeebo-arm

PORT_ALLOWED_CORES := DUMMY FCEUMM
PORT_PUSH_CORES := fceumm

PORT_MAKE_PLATFORM := unix
CORE_TARGET_SUFFIX := zeebo_arm
CORE_MAKE_COMPILERS := CC="arm-none-eabi-gcc -marm -march=armv6 -mtune=arm1136j-s \
  -mfloat-abi=soft -fno-short-enums -include /src/ports/zeebo/src/libretro_compat.h" AR=arm-none-eabi-ar
CORE_MAKE_PIC := fpic=
PORT_CORE_MAKE_FLAGS := STATIC_LINKING=1
