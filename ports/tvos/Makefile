PORT_TOOLCHAIN := ports/tvos/cmake/osxcross-tvos.cmake
PORT_ROM_VAR := ROMBUNDLER_APPLE_ROM
PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
PORT_VARIANT_ALIASES := device: simulator:simulator

CI_ROWS := tvos-arm64|ubuntu-24.04||180|linux/amd64 tvos-simulator-arm64|ubuntu-24.04|simulator|180|linux/amd64

include ../shared/mk/port.mk ../shared/mk/frontend.mk
