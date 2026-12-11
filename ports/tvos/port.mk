PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
CI_ROWS := tvos-arm64|ubuntu-24.04||180|linux/amd64 tvos-simulator-arm64|ubuntu-24.04|simulator|180|linux/amd64

PORT_ALLOWED_CORES := DUMMY FCEUMM
PORT_PUSH_CORES := fceumm

PORT_MAKE_PLATFORM := tvos-arm64
TVOS_CORE_SDK = $(if $(filter simulator,$(VARIANT)),$$APPLETVSIMULATOR_SDK,$$APPLETVOS_SDK)
TVOS_CORE_TARGET = arm64-apple-tvos15.0$(if $(filter simulator,$(VARIANT)),-simulator)
CORE_TARGET_SUFFIX = tvos_arm64$(if $(filter simulator,$(VARIANT)),_simulator)
CORE_MAKE_COMPILERS = CC="clang --target=$(TVOS_CORE_TARGET) -isysroot $(TVOS_CORE_SDK)" AR=llvm-ar
PORT_CORE_MAKE_FLAGS = STATIC_LINKING=1 IOSSDK="$(TVOS_CORE_SDK)"
