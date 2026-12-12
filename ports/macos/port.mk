PORT_DEFAULT_VARIANT := $(if $(filter 1,$(NATIVE)),,x86_64)
# The shared rules load versions.env after this file.
PORT_DOCKER_BUILD_ARGS = --build-arg "MACOSX_SDK=$(MACOSX_SDK)" --build-arg "MACOSX_SDK_SHA256=$(MACOSX_SDK_SHA256)" --build-arg "OSX_VERSION_MIN=$(OSXCROSS_OSX_VERSION_MIN)"
CI_ROWS := macos-x86_64|ubuntu-24.04|x86_64|180|linux/amd64 macos-arm64|ubuntu-24.04|arm64|180|linux/amd64

PORT_PUSH_CORES := fceumm
PORT_CORE_SHARED_EXT := dylib
PORT_BUNDLE_SHARED_CORE := 1

PORT_MAKE_PLATFORM := osx
MACOS_CORE_ARCH = $(if $(filter arm64 aarch64,$(VARIANT)),arm64,x86_64)
MACOS_CORE_COMPILER = $(if $(filter arm64,$(MACOS_CORE_ARCH)),oa64,o64)
PORT_CORE_CMAKE_ARGS = -DCMAKE_TOOLCHAIN_FILE=/src/ports/macos/cmake/osxcross-$(MACOS_CORE_ARCH).cmake
MACOS_CORE_NAME = $(if $(filter genesis,$(CORE_SLUG)),genesis_plus_gx,$(CORE_SLUG))
CORE_DOCKER_ENV := -e SDKROOT=/opt/osxcross/target/SDK/MacOSX.sdk
CORE_MAKE_COMPILERS = CC=$(MACOS_CORE_COMPILER)-clang CXX=$(MACOS_CORE_COMPILER)-clang++
PORT_CORE_MAKE_FLAGS = OSX_LT_MAVERICKS= $(if $(CORE_FORCE_STATIC),AR=llvm-ar,TARGET=$(MACOS_CORE_NAME)_libretro_$(MACOS_CORE_ARCH).dylib)
