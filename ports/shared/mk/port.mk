# Port defaults, Docker toolchain and CI metadata.
.DEFAULT_GOAL := build
override PORT := $(lastword $(notdir $(CURDIR)))
ROOT := $(abspath ../..)
FRONTEND_MAKEFILE := Makefile
LIBRETRO_MAKEFILE := $(wildcard Makefile.libretro)

include ../../versions.env

DOCKER ?= docker
NATIVE ?= 0
PORT_GENERATOR ?= Ninja
PORT_ALLOWED_CORES ?= DUMMY
IMAGE ?= $(or $($(PORT_IMAGE_VAR)),rombundler-$(PORT))
DOCKER_ARCH = $(if $(PORT_LOCAL_DOCKER_PLATFORM),--platform $(PORT_LOCAL_DOCKER_PLATFORM))
DOCKER_RUN = $(DOCKER) run --rm $(DOCKER_ARCH) -u "$$(id -u):$$(id -g)" -v "$(ROOT):/src" -e HOME=/tmp
CI_RUNNER ?= ubuntu-24.04
CI_TIMEOUT ?= 90
CI_DOCKER_PLATFORM ?= linux/amd64
CI_ROWS ?= $(if $(CI_ARTIFACT),$(CI_ARTIFACT)|$(CI_RUNNER)||$(CI_TIMEOUT)|$(CI_DOCKER_PLATFORM))

ifneq ($(strip $(PORT_CORE_RECIPES)),)
include $(addprefix ../shared/mk/recipes/,$(addsuffix .mk,$(PORT_CORE_RECIPES)))
endif

.PHONY: image prepare-image metadata
ifeq ($(NATIVE),1)
image prepare-image:
	@printf '%s\n' 'This target requires Docker. Use NATIVE=1 with a frontend build.' >&2; exit 1
else
image:
	$(DOCKER) build $(DOCKER_ARCH) $(PORT_DOCKER_BUILD_ARGS) -t "$(IMAGE)" -f "$(ROOT)/ports/$(PORT)/Dockerfile" "$(ROOT)/ports"

prepare-image: $(if $(filter 1,$(SKIP_DOCKER_BUILD)),,image)
endif

metadata:
	@printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' '$(PORT)' '$(CI_ROWS)' '$(PORT_ALLOWED_CORES)' '$(PORT_EXCLUDED_CORES)' '$(PORT_PUSH_CORES)' '$(if $(LIBRETRO_MAKEFILE),1,0)' '$(CORE_RESTRICT_METHOD)' '$(PORT_CORE_RECIPES)'
