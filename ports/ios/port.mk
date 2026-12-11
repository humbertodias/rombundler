PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
CI_ROWS := ios-arm64|ubuntu-24.04||180|linux/amd64 ios-simulator-arm64|ubuntu-24.04|simulator|180|linux/amd64

PORT_ALLOWED_CORES := DUMMY FCEUMM
PORT_PUSH_CORES := fceumm

PORT_MAKE_PLATFORM := ios-arm64
IOS_CORE_SDK = $(if $(filter simulator,$(VARIANT)),$$IPHONESIMULATOR_SDK,$$IPHONEOS_SDK)
IOS_CORE_TARGET = arm64-apple-ios17.0$(if $(filter simulator,$(VARIANT)),-simulator)
CORE_TARGET_SUFFIX = ios_arm64$(if $(filter simulator,$(VARIANT)),_simulator)
CORE_MAKE_COMPILERS = CC="clang --target=$(IOS_CORE_TARGET) -isysroot $(IOS_CORE_SDK)" AR=llvm-ar
PORT_CORE_MAKE_FLAGS = STATIC_LINKING=1 IOSSDK="$(IOS_CORE_SDK)"
