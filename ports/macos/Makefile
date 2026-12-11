PORT_PRESET := macos
PORT_ALLOWED_CORES :=
PORT_DEFAULT_VARIANT := $(if $(filter 1,$(NATIVE)),,x86_64)
PORT_VARIANT_ALIASES := static:x86_64 x86_64:x86_64 arm64:arm64 amd64:x86_64 aarch64:arm64
PORT_DOCKER_BUILD_ARGS := --build-arg "MACOSX_SDK=$(MACOSX_SDK)" --build-arg "MACOSX_SDK_SHA256=$(MACOSX_SDK_SHA256)" --build-arg "OSX_VERSION_MIN=$(OSXCROSS_OSX_VERSION_MIN)"

ifeq ($(NATIVE),1)
# Keep Homebrew's PortAudio include path from shadowing OpenAL's bundled fmt.
PORT_CMAKE_ARGS += -DALSOFT_BACKEND_PORTAUDIO=OFF
endif

CI_ROWS := macos-x86_64|ubuntu-24.04|x86_64|180|linux/amd64 macos-arm64|ubuntu-24.04|arm64|180|linux/amd64

include ../shared/mk/port.mk ../shared/mk/frontend.mk
