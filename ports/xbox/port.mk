PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
CI_ARTIFACT := xbox-i386

PORT_PUSH_CORES := fceumm

PORT_MAKE_PLATFORM := unix
CORE_TARGET_SUFFIX := xbox_i386
CORE_MAKE_COMPILERS := CC="$$NXDK_DIR/bin/nxdk-cc -isystem /src/ports/xbox/src/include" AR=llvm-ar
CORE_MAKE_PIC := fpic=
PORT_CORE_MAKE_FLAGS := STATIC_LINKING=1
