# Both entry makefiles share a port's settings. Only the entry file selects rules.
ifndef PORT_LOADED
PORT_LOADED := 1
.DEFAULT_GOAL := build
ENTRY := $(notdir $(firstword $(MAKEFILE_LIST)))
override PORT := $(lastword $(subst ., ,$(ENTRY)))
ROOT := $(CURDIR)
PORT_DIR := ports/$(PORT)
FRONTEND_MAKEFILE := $(PORT_DIR)/makefile.$(PORT)
LIBRETRO_MAKEFILE := $(wildcard $(PORT_DIR)/makefile.libretro.$(PORT))

ifneq ($(filter makefile.libretro.%,$(ENTRY)),)
PORT_RULES := libretro
include $(FRONTEND_MAKEFILE)
else
PORT_RULES := frontend
ifneq ($(LIBRETRO_MAKEFILE),)
include $(LIBRETRO_MAKEFILE)
endif
endif
include versions.env

DOCKER ?= docker
PORT_GENERATOR ?= Ninja
PORT_ALLOWED_CORES ?= DUMMY
PORT_SKIP_UNSUPPORTED_ALL ?= 1
IMAGE ?= $(or $($(PORT_IMAGE_VAR)),rombundler-$(PORT))
DOCKER_ARCH = $(if $(PORT_LOCAL_DOCKER_PLATFORM),--platform $(PORT_LOCAL_DOCKER_PLATFORM))
DOCKER_RUN = $(DOCKER) run --rm $(DOCKER_ARCH) -u "$$(id -u):$$(id -g)" -v "$(ROOT):/src" -e HOME=/tmp
CI_RUNNER ?= ubuntu-24.04
CI_TIMEOUT ?= 90
CI_DOCKER_PLATFORM ?= linux/amd64
CI_ROWS ?= $(if $(CI_ARTIFACT),$(CI_ARTIFACT)|$(CI_RUNNER)||$(CI_TIMEOUT)|$(CI_DOCKER_PLATFORM))

.PHONY: image prepare-image metadata
image:
	$(DOCKER) build $(DOCKER_ARCH) $(PORT_DOCKER_BUILD_ARGS) -t "$(IMAGE)" -f "$(ROOT)/docker/Dockerfile.$(PORT)" "$(ROOT)/docker"

prepare-image: $(if $(filter 1,$(SKIP_DOCKER_BUILD)),,image)

metadata:
	@printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' '$(PORT)' '$(CI_ROWS)' '$(PORT_ALLOWED_CORES)' '$(PORT_EXCLUDED_CORES)' '$(PORT_PUSH_CORES)' '$(PORT_SKIP_UNSUPPORTED_ALL)' '$(if $(LIBRETRO_MAKEFILE),1,0)'

include mk/$(PORT_RULES).mk
endif
