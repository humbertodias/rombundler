PORT_PRESET := macos
PORT_VARIANT_ALIASES := static:x86_64 x86_64:x86_64 arm64:arm64 amd64:x86_64 aarch64:arm64

ifeq ($(NATIVE),1)
# Keep Homebrew's PortAudio include path from shadowing OpenAL's bundled fmt.
PORT_CMAKE_ARGS += -DALSOFT_BACKEND_PORTAUDIO=OFF
endif

include port.mk
include ../shared/mk/port.mk ../shared/mk/frontend.mk
