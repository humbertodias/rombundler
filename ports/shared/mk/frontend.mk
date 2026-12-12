CORE ?= dummy
CORE_LIB ?= $(ROMBUNDLER_CORE_LIBRARY)
ROM ?= $($(PORT_ROM_VAR))
VARIANT ?= $(PORT_DEFAULT_VARIANT)
INPUT_DIR ?= $(CURDIR)
VALID_VARIANT := $(filter $(VARIANT):%,$(PORT_VARIANT_ALIASES))
ifneq ($(strip $(VARIANT)),)
ifeq ($(strip $(VALID_VARIANT)),)
$(error Unsupported variant "$(VARIANT)" for $(PORT))
endif
endif
PORT_VARIANT := $(patsubst $(VARIANT):%,%,$(VALID_VARIANT))
BUILD_DIR := build/$(PORT)$(if $(PORT_VARIANT),-$(PORT_VARIANT))$(if $(filter 1,$(NATIVE)),-native)
VERSION ?= $(shell git -C "$(ROOT)" describe --tags --exact-match HEAD 2>/dev/null || git -C "$(ROOT)" describe --tags --always --dirty 2>/dev/null || echo devel)
VERSION_LABEL := $(patsubst v%,%,$(VERSION))

ifeq ($(NATIVE),1)
CMAKE_ROOT := $(ROOT)
CMAKE_RUN = cmake
CMAKE_PREPARE := validate
else
CMAKE_ROOT := /src
CMAKE_RUN = $(DOCKER_RUN) -w /src "$$@" "$(IMAGE)" cmake
CMAKE_PREPARE := prepare-image
endif

ifneq ($(PORT_PRESET),)
CMAKE_PRESET := $(PORT_PRESET)$(if $(PORT_VARIANT),-$(PORT_VARIANT))
CMAKE_CONFIGURE := --preset $(CMAKE_PRESET) $(if $(filter 1,$(NATIVE)),-B "$(CMAKE_ROOT)/$(BUILD_DIR)")
CMAKE_BUILD := --build $(if $(filter 1,$(NATIVE)),"$(CMAKE_ROOT)/$(BUILD_DIR)",--preset $(CMAKE_PRESET))
else
VARIANT_TOOLCHAIN := $(if $(PORT_VARIANT),$(wildcard cmake/$(PORT_VARIANT).toolchain.cmake))
CMAKE_TOOLCHAIN := $(if $(VARIANT_TOOLCHAIN),ports/$(PORT)/$(VARIANT_TOOLCHAIN),$(PORT_TOOLCHAIN))
CMAKE_CONFIGURE := -S "$(CMAKE_ROOT)" -B "$(CMAKE_ROOT)/$(BUILD_DIR)" -G "$(PORT_GENERATOR)" -DCMAKE_BUILD_TYPE=Release -DROMBUNDLER_PORT=$(PORT) $(if $(CMAKE_TOOLCHAIN),-DCMAKE_TOOLCHAIN_FILE="$(CMAKE_ROOT)/$(CMAKE_TOOLCHAIN)")
CMAKE_BUILD := --build "$(CMAKE_ROOT)/$(BUILD_DIR)"
endif

export CORE CORE_LIB ROM ROMBUNDLER_CORE_NAME PORT_ROM_VAR PORT_CORE_PACKAGE_VAR MAKE_FLAGS

# The build recipe also runs CMake, so suppress the whole recipe on make -n.
LIBRETRO_MAKE = $(MAKE) --no-print-directory -C "$(ROOT)" -f Makefile.libretro PORT="$(PORT)" $(if $(filter 1,$(PORT_BUNDLE_SHARED_CORE)),STATIC=0)
POST_BUILD = $(MAKE) --no-print-directory -f "$(FRONTEND_MAKEFILE)" $(PORT_POST_BUILD)

.PHONY: build shell sdk validate artifact-path
artifact-path:
	@printf '%s\n' '$(or $(PORT_ARTIFACT_PATH),dist/ROMBundler-*/*)'

validate:
	@set -eu; cd "$(INPUT_DIR)"; \
	if [ "$$CORE" != dummy ] && [ -n "$$CORE_LIB" ]; then echo 'Use CORE or CORE_LIB individually' >&2; exit 1; fi; \
	if [ "$$CORE" != dummy ] && [ -z "$(PORT_MAKE_PLATFORM)" ]; then echo 'No Libretro build configured for $(PORT). See BUILD.md for how to use external cores.' >&2; exit 1; fi; \
	if [ "$$CORE" != dummy ] && [ -n "$(PORT_CORE_SHARED_EXT)" ] && [ "$(PORT_BUNDLE_SHARED_CORE)" != 1 ]; then echo 'Run make libretro PORT=$(PORT) CORE='"$$CORE"' and set core in config.ini.' >&2; exit 1; fi; \
	if [ "$(NATIVE)" = 1 ] && [ "$$CORE" != dummy ]; then echo 'For NATIVE=1, build the core separately and pass its archive as CORE_LIB' >&2; exit 1; fi; \
	if [ -n "$$ROM" ] && [ -z "$$PORT_ROM_VAR" ]; then echo 'ROM is unavailable for $(PORT)' >&2; exit 1; fi; \
	for asset in "$$CORE_LIB" "$$ROM"; do \
	  if [ -n "$$asset" ] && [ ! -f "$$asset" ]; then printf 'File not found: %s\n' "$$asset" >&2; exit 1; fi; \
	done
	+@$(if $(and $(PORT_MAKE_PLATFORM),$(filter-out dummy,$(CORE))),$(LIBRETRO_MAKE) -s validate-core,:)

# Order validation before building the image, including under parallel Make.
prepare-image: validate
image: validate

build: $(CMAKE_PREPARE)
	@set -eu; \
	core="$$CORE_LIB"; rom="$$ROM"; package=; core_path=; rom_path=; \
	name="$${ROMBUNDLER_CORE_NAME:-dummy}"; \
	if [ "$$CORE" != dummy ]; then \
	  name=$$(printf '%s' "$$CORE" | tr '[:lower:]' '[:upper:]' | tr '-' '_'); \
	  if [ "$(PORT_CORE_LABEL_FROM_ARCHIVE)" = 1 ]; then name=; fi; \
	  result=$$(mktemp); trap 'rm -f "$$result"' EXIT; \
	  $(LIBRETRO_MAKE) build SKIP_DOCKER_BUILD=1 CORE_RESULT_FILE="$$result"; \
	  IFS= read -r core < "$$result"; \
	elif [ -n "$$core" ]; then name=; fi; \
	cd "$(INPUT_DIR)"; \
	absolute() { case "$$1" in /*) printf '%s' "$$1";; *) printf '%s/%s' "$$PWD" "$$1";; esac; }; \
	set --; \
	if [ -n "$$core" ]; then \
	  core=$$(absolute "$$core"); \
	  case "$$core" in *.bc) if [ "$$(head -c 7 "$$core")" = '!<arch>' ]; then cp "$$core" "$${core%.bc}.a"; core="$${core%.bc}.a"; fi;; esac; \
	  if [ -z "$$name" ]; then \
	    name=$$(basename "$$core"); name=$${name%.a}; name=$${name%.bc}; name=$${name%_libretro*}; \
	    name=$$(printf '%s' "$$name" | tr -c 'A-Za-z0-9._+-' '-' | sed -E 's/-+/-/g; s/^-+//; s/-+$$//'); name=$${name:-dummy}; \
	  fi; \
	  parent=$$(dirname "$$core"); package_root=$$(dirname "$$parent"); \
	  core_path="$$core"; \
	  if [ -n "$${PORT_CORE_PACKAGE_VAR}$(PORT_BUNDLE_SHARED_CORE)" ] && [ "$$(basename "$$parent")" = cores ] && [ -d "$$package_root/system" ]; then \
	    package="$$package_root"; \
	  fi; \
	  if [ "$(NATIVE)" != 1 ]; then \
	    if [ -n "$$package" ]; then \
	      package=/core-package; core_path="$$package/cores/$$(basename "$$core")"; set -- "$$@" -v "$$package_root:$$package:ro"; \
	    else \
	      core_path="/core/$$(basename "$$core")"; set -- "$$@" -v "$$core:$$core_path:ro"; \
	    fi; \
	  fi; \
	fi; \
	if [ -n "$$rom" ]; then \
	  rom=$$(absolute "$$rom"); rom_path="$$rom"; \
	  if [ "$(NATIVE)" != 1 ]; then \
	    rom_path="/rom/$$(basename "$$rom")"; set -- "$$@" -v "$$rom:$$rom_path:ro"; \
	  fi; \
	fi; \
	if [ "$(NATIVE)" = 1 ]; then cd "$(ROOT)"; fi; \
	fresh=; \
	for system in "$(ROOT)/$(BUILD_DIR)/CMakeFiles/"*/CMakeSystem.cmake; do \
	  [ -f "$$system" ] || continue; \
	  toolchain=$$(sed -n 's|^include("/src/\(.*\)")$$|\1|p' "$$system"); \
	  if [ -n "$$toolchain" ] && [ ! -f "$(ROOT)/$$toolchain" ]; then fresh=--fresh; break; fi; \
	done; \
	$(CMAKE_RUN) $$fresh $(CMAKE_CONFIGURE) \
	  "-DROMBUNDLER_VERSION=$(VERSION_LABEL)" "-DROMBUNDLER_CORE_NAME=$$name" \
	  "-DROMBUNDLER_CORE_LIBRARY=$$core_path" \
	  $(if $(PORT_ROM_VAR),"-D$(PORT_ROM_VAR)=$$rom_path") \
	  $(if $(PORT_CORE_PACKAGE_VAR),"-D$(PORT_CORE_PACKAGE_VAR)=$$package") \
	  $(PORT_CMAKE_ARGS) $(CMAKE_ARGS); \
	$(CMAKE_RUN) $(CMAKE_BUILD); \
	$(if $(PORT_POST_BUILD),cd "$(ROOT)/ports/$(PORT)"; $(POST_BUILD) BUNDLE_CORE="$$name",:)

shell sdk: prepare-image
	@printf '%s\n' 'cmake $(CMAKE_CONFIGURE) && cmake $(CMAKE_BUILD)'
	$(DOCKER) run --rm -it $(DOCKER_ARCH) -v "$(ROOT):/src" -w /src -e HOME=/tmp "$(IMAGE)" bash
