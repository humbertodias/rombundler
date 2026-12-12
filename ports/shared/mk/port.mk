# Port defaults, Docker toolchain and CI metadata.
.DEFAULT_GOAL := build
PORT_CONFIG_ROOT ?= ../..
ifeq ($(PORT_CONFIG_ROOT),../..)
override PORT := $(lastword $(notdir $(CURDIR)))
endif
ROOT := $(abspath $(PORT_CONFIG_ROOT))
FRONTEND_MAKEFILE := Makefile

include $(PORT_CONFIG_ROOT)/versions.env

DOCKER ?= docker
NATIVE ?= 0
PORT_GENERATOR ?= Ninja
IMAGE ?= $(or $($(PORT_IMAGE_VAR)),rombundler-$(PORT))
DOCKER_ARCH = $(if $(PORT_LOCAL_DOCKER_PLATFORM),--platform $(PORT_LOCAL_DOCKER_PLATFORM))
DOCKER_RUN = $(DOCKER) run --rm $(DOCKER_ARCH) -u "$$(id -u):$$(id -g)" -v "$(ROOT):/src" -e HOME=/tmp
CI_RUNNER ?= ubuntu-24.04
CI_TIMEOUT ?= 90
CI_DOCKER_PLATFORM ?= linux/amd64
CI_ROWS ?= $(if $(CI_ARTIFACT),$(CI_ARTIFACT)|$(CI_RUNNER)||$(CI_TIMEOUT)|$(CI_DOCKER_PLATFORM))

CORE_TOOLCHAIN_CONFIG := $(strip $(if $(CORE_CMAKE_TOOLCHAIN),@cmake_config@) $(if $(CORE_CARGO_TARGET),@cargo_config@))

ifeq ($(PORT),psp)
# Genesis Plus GX passes an int buffer to an int32_t API on the PSP toolchain.
CORE_EXCLUDE := GENESIS GENESIS_PLUS_GX
endif
ifeq ($(PORT),ps5)
CORE_REQUIRED_METHOD := make
endif

.PHONY: image prepare-image metadata core-linkage
core-linkage:
	@printf '%s\n' '$(if $(filter 1,$(STATIC)),static,$(if $(PORT_CORE_SHARED_EXT),dynamic,static))'

ifeq ($(NATIVE),1)
image prepare-image:
	@printf '%s\n' 'This target requires Docker. Use NATIVE=1 with a frontend build.' >&2; exit 1
else
image:
	$(DOCKER) build $(DOCKER_ARCH) $(PORT_DOCKER_BUILD_ARGS) -t "$(IMAGE)" -f "$(ROOT)/ports/$(PORT)/Dockerfile" "$(ROOT)/ports"

prepare-image: $(if $(filter 1,$(SKIP_DOCKER_BUILD)),,image)
endif

metadata:
	@printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' '$(PORT)' '$(CI_ROWS)' '$(CORE_EXCLUDE)' '$(PORT_PUSH_CORES)' '$(PORT_MAKE_PLATFORM)' '$(CORE_REQUIRED_METHOD)' '$(PORT_CORE_SHARED_EXT)' '$(CORE_TOOLCHAIN_CONFIG)' '$(PORT_BUNDLE_SHARED_CORE)'
