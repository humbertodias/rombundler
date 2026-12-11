.DEFAULT_GOAL := help
PORT ?= linux
CORE ?= dummy
PYTHON ?= python3
PORT_DIRS := $(sort $(patsubst ports/%/,%,$(dir $(wildcard ports/*/platform.cmake))))
PORTS := $(foreach id,$(PORT_DIRS),$(if $(wildcard ports/$(id)/makefile.$(id)),$(id)))
BUILD_PORT = $(if $(filter $@,$(PORTS)),$@,$(PORT))
PORT_FILE = ports/$(BUILD_PORT)/makefile.$(BUILD_PORT)
LIBRETRO_FILE = ports/$(PORT)/makefile.libretro.$(PORT)
export PLATFORM CORE CORE_INPUT EVENT_NAME
export REGISTRY_MAKE := $(MAKE)

.PHONY: help build image shell sdk loader side-module libretro upload-path metadata port-matrix ci-plan cd-plan cores-plan $(PORTS)
help:
	@printf '%s\n' 'make <port> [CORE=<name>|CORE_LIB=<file>] [ROM=<file>] [VARIANT=<variant>]' \
	  'make libretro PORT=<port> CORE=<name>' 'Ports: $(PORTS)'

build image shell sdk loader side-module $(PORTS):
	@test -f "$(PORT_FILE)" || { echo 'Unknown port: $(BUILD_PORT)' >&2; exit 1; }
	+@$(MAKE) --no-print-directory -f "$(PORT_FILE)" $(if $(filter $@,$(PORTS)),build,$@)

libretro upload-path:
	@test -f "$(LIBRETRO_FILE)" || { echo 'No libretro makefile for $(PORT)' >&2; exit 1; }
	+@$(MAKE) --no-print-directory -f "$(LIBRETRO_FILE)" $(if $(filter libretro,$@),build,$@)

metadata:
	+@set -e; for p in $(PORTS); do \
	  $(MAKE) --no-print-directory -s -f "ports/$$p/makefile.$$p" metadata; \
	done

port-matrix ci-plan cd-plan cores-plan:
	@$(PYTHON) mk/registry.py $@
