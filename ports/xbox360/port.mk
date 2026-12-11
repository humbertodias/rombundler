PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
CI_ARTIFACT := xbox360-powerpc

PORT_ALLOWED_CORES := DUMMY FCEUMM
PORT_PUSH_CORES := fceumm

PORT_MAKE_PLATFORM := xenon
CORE_MAKE_COMPILERS := CC="xenon-gcc -m32 -maltivec -fno-pic -mpowerpc64 -mhard-float -isystem $$DEVKITXENON/usr/include" AR=xenon-ar
