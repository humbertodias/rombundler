# Loaded from a port makefile. The same metadata is used by the CLI and CI.
ROOT := $(CURDIR)
PORT_DIR := ports/$(PORT)
include versions.env

DOCKER ?= docker
PYTHON ?= python3
PORT_GENERATOR ?= Ninja
PORT_ALLOWED_CORES ?= DUMMY
PORT_SKIP_UNSUPPORTED_ALL ?= 1
IMAGE ?= $(or $($(PORT_IMAGE_VAR)),rombundler-$(PORT))
DOCKER_ARCH = $(if $(PORT_LOCAL_DOCKER_PLATFORM),--platform $(PORT_LOCAL_DOCKER_PLATFORM))
DOCKER_RUN = $(DOCKER) run --rm $(DOCKER_ARCH) -u "$$(id -u):$$(id -g)" -v "$(ROOT):/src" -e HOME=/tmp
LIBRETRO_MAKEFILE := $(wildcard $(PORT_DIR)/makefile.libretro.$(PORT))

.PHONY: image prepare-image
image:
	$(DOCKER) build $(DOCKER_ARCH) $(PORT_DOCKER_BUILD_ARGS) -t "$(IMAGE)" -f "$(ROOT)/docker/Dockerfile.$(PORT)" "$(ROOT)/docker"

prepare-image: $(if $(filter 1,$(SKIP_DOCKER_BUILD)),,image)
