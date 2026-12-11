.DEFAULT_GOAL := help
PORT ?= linux
CORE ?= dummy
PYTHON ?= python3
PORT_DIRS := $(sort $(patsubst ports/%/cmake/platform.cmake,%,$(wildcard ports/*/cmake/platform.cmake)))
PORTS := $(foreach id,$(PORT_DIRS),$(if $(wildcard ports/$(id)/Makefile),$(id)))
BUILD_PORT = $(if $(filter $@,$(PORTS)),$@,$(PORT))
PORT_DIR = ports/$(BUILD_PORT)
CORE_DIR = ports/$(PORT)
export PLATFORM CORE CORE_INPUT EVENT_NAME
export REGISTRY_MAKE := $(MAKE)

.PHONY: help build clean image shell sdk loader side-module libretro upload-path metadata port-matrix ci-plan cd-plan cores-plan check-dropdowns $(PORTS)
help:
	@printf '%s\n' 'make <port> [CORE=<name>|CORE_LIB=<file>] [ROM=<file>] [VARIANT=<variant>]' \
	  'make libretro PORT=<port> CORE=<name>' 'make clean' 'Ports: $(PORTS)'

clean:
	@set -e; for dir in ./build-* ./dist; do \
	  [ -d "$$dir" ] || continue; \
	  $(RM) -r -- "$$dir"; \
	done

build image shell sdk loader side-module $(PORTS):
	@test -f "$(PORT_DIR)/Makefile" || { echo 'Unknown port: $(BUILD_PORT)' >&2; exit 1; }
	+@$(MAKE) --no-print-directory -C "$(PORT_DIR)" $(if $(filter $@,$(PORTS)),build,$@) INPUT_DIR="$(CURDIR)"

libretro upload-path:
	@test -f "$(CORE_DIR)/Makefile.libretro" || { echo 'No libretro makefile for $(PORT)' >&2; exit 1; }
	+@$(MAKE) --no-print-directory -C "$(CORE_DIR)" -f Makefile.libretro $(if $(filter libretro,$@),build,$@)

metadata:
	+@set -e; for p in $(PORTS); do \
	  $(MAKE) --no-print-directory -s -C "ports/$$p" metadata; \
	done

port-matrix ci-plan cd-plan cores-plan:
	@$(PYTHON) ports/shared/mk/registry.py $@

check-dropdowns:
	@$(PYTHON) -B ports/shared/mk/check_dropdowns.py
