CORE ?= dummy
CORE_LIB ?= $(ROMBUNDLER_CORE_LIBRARY)
ROM ?= $($(PORT_ROM_VAR))
VARIANT ?= $(PORT_DEFAULT_VARIANT)
SIDE_MODULE ?=
INPUT_DIR ?= $(CURDIR)
VALID_VARIANT := $(filter $(VARIANT):%,$(PORT_VARIANT_ALIASES))
ifneq ($(strip $(VARIANT)),)
ifeq ($(strip $(VALID_VARIANT)),)
$(error Unsupported variant "$(VARIANT)" for $(PORT))
endif
endif
PORT_VARIANT := $(patsubst $(VARIANT):%,%,$(VALID_VARIANT))
BUILD_TARGET := $(PORT)$(if $(PORT_VARIANT),-$(PORT_VARIANT))
VERSION ?= $(shell git -C "$(ROOT)" describe --tags --exact-match HEAD 2>/dev/null || git -C "$(ROOT)" describe --tags --always --dirty 2>/dev/null || echo devel)
VERSION_LABEL := $(patsubst v%,%,$(VERSION))

ifneq ($(PORT_PRESET),)
CMAKE_CONFIGURE := --preset $(PORT_PRESET)$(if $(PORT_VARIANT),-$(PORT_VARIANT))
CMAKE_BUILD := --build --preset $(PORT_PRESET)$(if $(PORT_VARIANT),-$(PORT_VARIANT))
else
VARIANT_TOOLCHAIN := $(if $(PORT_VARIANT),$(wildcard cmake/$(PORT_VARIANT).toolchain.cmake))
CMAKE_TOOLCHAIN := $(if $(VARIANT_TOOLCHAIN),ports/$(PORT)/$(VARIANT_TOOLCHAIN),$(PORT_TOOLCHAIN))
CMAKE_CONFIGURE := -S /src -B /src/build-$(BUILD_TARGET) -G "$(PORT_GENERATOR)" -DCMAKE_BUILD_TYPE=Release -DROMBUNDLER_PORT=$(PORT) $(if $(CMAKE_TOOLCHAIN),-DCMAKE_TOOLCHAIN_FILE="/src/$(CMAKE_TOOLCHAIN)")
CMAKE_BUILD := --build /src/build-$(BUILD_TARGET)
endif

export CORE CORE_LIB ROM SIDE_MODULE ROMBUNDLER_CORE_NAME PORT_ROM_VAR PORT_CORE_PACKAGE_VAR MAKE_FLAGS

# The build recipe also runs CMake, so suppress the whole recipe on make -n.
BUILD_CORE = $(MAKE) --no-print-directory -f "$(LIBRETRO_MAKEFILE)" build SKIP_DOCKER_BUILD=1
POST_BUILD = $(MAKE) --no-print-directory -f "$(FRONTEND_MAKEFILE)" $(PORT_POST_BUILD)

.PHONY: build shell sdk loader side-module validate artifact-path
artifact-path:
	@printf '%s\n' '$(or $(PORT_ARTIFACT_PATH),dist/ROMBundler-*/*)'

validate:
	@set -eu; cd "$(INPUT_DIR)"; \
	if [ "$$CORE" != dummy ] && [ -n "$$CORE_LIB" ]; then echo 'Use CORE or CORE_LIB individually' >&2; exit 1; fi; \
	if [ "$$CORE" != dummy ] && [ -z "$(LIBRETRO_MAKEFILE)" ]; then echo 'Core recipes are unavailable for $(PORT)' >&2; exit 1; fi; \
	if [ -n "$$ROM" ] && [ -z "$$PORT_ROM_VAR" ]; then echo 'ROM is unavailable for $(PORT)' >&2; exit 1; fi; \
	for asset in "$$CORE_LIB" "$$ROM" "$$SIDE_MODULE"; do \
	  if [ -n "$$asset" ] && [ ! -f "$$asset" ]; then printf 'File not found: %s\n' "$$asset" >&2; exit 1; fi; \
	done; \
	if [ "$(LOADER)" = 1 ]; then \
	  test "$(PORT_WASM)" = 1 || { echo 'The loader requires the WASM port' >&2; exit 1; }; \
	  test "$$CORE" = dummy && test -z "$$CORE_LIB$$ROM" || { echo 'The loader takes no core or ROM' >&2; exit 1; }; \
	fi
	+@$(if $(and $(LIBRETRO_MAKEFILE),$(filter-out dummy,$(CORE))),$(MAKE) --no-print-directory -s -f "$(LIBRETRO_MAKEFILE)" validate-core,:)

# Order validation before building the image, including under parallel Make.
prepare-image: validate
image: validate

build: prepare-image
	@set -eu; \
	core="$$CORE_LIB"; rom="$$ROM"; package=; core_path=; rom_path=; \
	name="$${ROMBUNDLER_CORE_NAME:-dummy}"; \
	if [ "$$CORE" != dummy ]; then \
	  name=$$(printf '%s' "$$CORE" | tr '[:lower:]' '[:upper:]' | tr '-' '_'); \
	  if [ "$(PORT_CORE_LABEL_FROM_ARCHIVE)" = 1 ]; then name=; fi; \
	  result=$$(mktemp); trap 'rm -f "$$result"' EXIT; \
	  $(BUILD_CORE) CORE_RESULT_FILE="$$result"; \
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
	  if [ -n "$$PORT_CORE_PACKAGE_VAR" ] && [ "$$(basename "$$parent")" = cores ] && [ -d "$$package_root/system" ]; then \
	    package=/core-package; core_path="$$package/cores/$$(basename "$$core")"; set -- "$$@" -v "$$package_root:$$package:ro"; \
	  else \
	    core_path="/core/$$(basename "$$core")"; set -- "$$@" -v "$$core:$$core_path:ro"; \
	  fi; \
	fi; \
	if [ -n "$$rom" ]; then \
	  rom=$$(absolute "$$rom"); \
	  rom_path="/rom/$$(basename "$$rom")"; set -- "$$@" -v "$$rom:$$rom_path:ro"; \
	fi; \
	if [ "$(LOADER)" = 1 ]; then name=loader; fi; \
	fresh=; \
	for system in "$(ROOT)/build-$(BUILD_TARGET)/CMakeFiles/"*/CMakeSystem.cmake; do \
	  [ -f "$$system" ] || continue; \
	  toolchain=$$(sed -n 's|^include("/src/\(.*\)")$$|\1|p' "$$system"); \
	  if [ -n "$$toolchain" ] && [ ! -f "$(ROOT)/$$toolchain" ]; then fresh=--fresh; break; fi; \
	done; \
	$(DOCKER_RUN) -w /src "$$@" "$(IMAGE)" cmake $$fresh $(CMAKE_CONFIGURE) \
	  "-DROMBUNDLER_VERSION=$(VERSION_LABEL)" "-DROMBUNDLER_CORE_NAME=$$name" \
	  "-DROMBUNDLER_CORE_LIBRARY=$$core_path" \
	  $(if $(PORT_ROM_VAR),"-D$(PORT_ROM_VAR)=$$rom_path") \
	  $(if $(PORT_CORE_PACKAGE_VAR),"-D$(PORT_CORE_PACKAGE_VAR)=$$package") \
	  $(if $(PORT_WASM),-DROMBUNDLER_WASM_DYNAMIC=$(if $(filter 1,$(LOADER)),ON,OFF)); \
	$(DOCKER_RUN) -w /src "$$@" "$(IMAGE)" cmake $(CMAKE_BUILD); \
	$(if $(PORT_POST_BUILD),cd "$(ROOT)/ports/$(PORT)"; $(POST_BUILD) BUNDLE_CORE="$$name",:)

shell sdk: prepare-image
	@printf '%s\n' 'cmake $(CMAKE_CONFIGURE) && cmake $(CMAKE_BUILD)'
	$(DOCKER) run --rm -it $(DOCKER_ARCH) -v "$(ROOT):/src" -w /src -e HOME=/tmp "$(IMAGE)" bash

loader:
	+@$(MAKE) --no-print-directory -f "$(FRONTEND_MAKEFILE)" build LOADER=1

side-module: prepare-image
	@set -eu; cd "$(INPUT_DIR)"; \
	test "$(PORT_WASM)" = 1 || { echo 'Side modules require the WASM port' >&2; exit 1; }; \
	test -n "$$SIDE_MODULE" || { echo 'Set SIDE_MODULE to a core archive' >&2; exit 1; }; \
	file=$$(cd "$$(dirname "$$SIDE_MODULE")" && printf '%s/%s' "$$PWD" "$$(basename "$$SIDE_MODULE")"); \
	name=$$(basename "$$file"); name=$${name%.a}; name=$${name%.bc}; \
	mkdir -p "$(ROOT)/dist"; \
	mounted="/side/$$(basename "$$file")"; \
	$(DOCKER_RUN) -w /src -v "$$file:$$mounted:ro" "$(IMAGE)" emcc -sSIDE_MODULE=1 -O2 \
	  -o "/src/dist/$$name.wasm" -Wl,--whole-archive "$$mounted" -Wl,--no-whole-archive
