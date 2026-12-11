# The port supplies recipe settings and shares its frontend's toolchain image.
.DEFAULT_GOAL := build
LIBRETRO_FILE := ports/$(PORT)/makefile.libretro.$(PORT)
PORT_METADATA_ONLY := 1
include ports/$(PORT)/makefile.$(PORT)
include mk/port.mk

CORE ?=
CORE_RESULT_FILE ?=
PORT_HAMOOPI_GENERATOR ?= Ninja
SHELL := /bin/bash
quote = '$(subst ','"'"',$(1))'

# Keep the catalog's command verbatim, including any commas after the URL and branch.
CORE_KEY := $(shell printf '%s' $(call quote,$(CORE)) | tr '[:lower:]-' '[:upper:]_')
ifneq ($(strip $(filter-out metadata image,$(MAKECMDGOALS))$(if $(MAKECMDGOALS),,build)),)
CORE_RECORD := $(shell awk -v key=$(call quote,$(CORE_KEY)) 'index($$0,"=") && substr($$0,1,index($$0,"=")-1)==key { print substr($$0,index($$0,"=")+1); exit }' "$(ROOT)/cores.env")
endif
CORE_REPO := $(strip $(shell printf '%s\n' $(call quote,$(CORE_RECORD)) | cut -d, -f1))
CORE_BRANCH := $(strip $(shell printf '%s\n' $(call quote,$(CORE_RECORD)) | cut -d, -f2))
CATALOG_COMMAND := $(strip $(shell printf '%s\n' $(call quote,$(CORE_RECORD)) | cut -d, -f3-))
CORE_SLUG := $(shell printf '%s' $(call quote,$(CORE_KEY)) | tr '[:upper:]' '[:lower:]')
CORE_IS_HAMOOPI := $(if $(PORT_HAMOOPI_TOOLCHAIN),$(filter HAMOOPI,$(CORE_KEY)))
CORE_OUT := cores/$(PORT)$(if $(or $(PORT_CORE_PACKAGE_VAR),$(CORE_IS_HAMOOPI)),/$(CORE_SLUG)/cores)
DEFAULT_COMMAND := $(or $(CATALOG_COMMAND),make -f Makefile.libretro)

ifneq ($(and $(CORE_CARGO_TARGET),$(findstring frontends/switch/compilar.sh,$(DEFAULT_COMMAND))),)
ifneq ($(PORT),switch)
DEFAULT_COMMAND := cargo rustc --release -p zeebx-libretro --crate-type staticlib
endif
endif

CORE_METHOD := $(firstword $(DEFAULT_COMMAND))
CORE_COMMAND := $(DEFAULT_COMMAND)
ifeq ($(CORE_METHOD),make)
CORE_COMMAND := $(CORE_MAKE_WRAPPER) $(CORE_COMMAND) \
  $(if $(findstring platform=,$(DEFAULT_COMMAND)),,platform=$(PORT_MAKE_PLATFORM)) \
  $(if $(findstring fpic=,$(DEFAULT_COMMAND)),,$(CORE_MAKE_PIC)) \
  $(CORE_MAKE_COMPILERS) $(if $(findstring TARGET=,$(DEFAULT_COMMAND)),,$(if $(CORE_TARGET_SUFFIX),TARGET=$(CORE_SLUG)_libretro_$(CORE_TARGET_SUFFIX).a)) \
  $(if $(findstring -j,$(DEFAULT_COMMAND)),,-j$$(nproc)) $(PORT_CORE_MAKE_FLAGS) $(MAKE_FLAGS)
else ifeq ($(CORE_METHOD),cmake)
CORE_COMMAND := $(CORE_CMAKE_WRAPPER) $(CORE_COMMAND) $(if $(findstring -j,$(DEFAULT_COMMAND)),,-j$$(nproc))
else ifeq ($(CORE_METHOD),cargo)
CORE_COMMAND := $(CORE_COMMAND) \
  $(if $(findstring --target,$(DEFAULT_COMMAND)),,$(if $(CORE_CARGO_TARGET),--target $(CORE_CARGO_TARGET))) \
  $(if $(findstring -Z build-std,$(DEFAULT_COMMAND)),,$(CORE_CARGO_BUILD_STD))
CORE_DOCKER_ENV += $(CORE_CARGO_ENV)
endif
ifneq ($(CORE_IS_HAMOOPI),)
CORE_COMMAND := cmake -S . -B build-core -G $(PORT_HAMOOPI_GENERATOR) -DCMAKE_BUILD_TYPE=Release -DHAMOOPI_LIBRETRO=ON $(PORT_HAMOOPI_TOOLCHAIN) && \
  cmake --build build-core --target hamoopi_libretro --parallel "$$(nproc)" && \
  cmake --install build-core --component HAMOOPI_Libretro --prefix build-core/libretro
endif

export CORE_RESULT_FILE

.PHONY: build validate-core locate upload-path metadata
metadata:
	@printf 'libretro\t%s\t%s\t%s\t%s\t%s\n' '$(PORT)' '$(PORT_ALLOWED_CORES)' '$(PORT_EXCLUDED_CORES)' '$(PORT_PUSH_CORES)' '$(PORT_SKIP_UNSUPPORTED_ALL)'

validate-core:
	@test -n $(call quote,$(CORE_REPO)) || { printf 'Unknown core: %s (see cores.env)\n' $(call quote,$(CORE)) >&2; exit 1; }
	@test -z '$(filter $(CORE_KEY),$(PORT_EXCLUDED_CORES))' && \
	  { test -z '$(PORT_ALLOWED_CORES)' || test -n '$(filter $(CORE_KEY),$(PORT_ALLOWED_CORES))'; } || \
	  { echo '$(CORE_KEY) has no libretro recipe for $(PORT)' >&2; exit 1; }
	@test -z '$(CORE_RESTRICT_METHOD)' || test -n '$(CORE_IS_HAMOOPI)' || test '$(CORE_METHOD)' = '$(CORE_RESTRICT_METHOD)' || \
	  { echo '$(CORE_KEY) needs a $(PORT) build recipe' >&2; exit 1; }

locate: validate-core
	@printf '%s\n' '$(CORE_OUT)'

upload-path: validate-core
	@$(if $(filter cores/$(PORT),$(CORE_OUT)),printf '%s\n' '$(CORE_OUT)/*.a' '$(CORE_OUT)/*.bc',printf '%s\n' '$(patsubst %/cores,%,$(CORE_OUT))/')

build: validate-core
	+@$(MAKE) --no-print-directory -f "$(LIBRETRO_FILE)" prepare-image
	@set -euo pipefail; cd "$(ROOT)"; \
	mkdir -p "cores/build/$(PORT)" "$(CORE_OUT)"; \
	work=$$(mktemp -d "cores/build/$(PORT)/$(CORE_KEY).XXXXXX"); \
	trap 'rm -rf "$$work"' EXIT; \
	git clone --depth 1 $(if $(CORE_BRANCH),--branch $(call quote,$(CORE_BRANCH))) $(call quote,$(CORE_REPO)) "$$work"; \
	if [[ "$(CORE_METHOD)" = make && -z "$(CORE_IS_HAMOOPI)" ]]; then \
	  read -ra words <<< $(call quote,$(DEFAULT_COMMAND)); mf_dir=.; mf_file=Makefile.libretro; prev=; \
	  for word in "$${words[@]}"; do \
	    case "$$prev" in -C) mf_dir="$$word";; -f) mf_file="$$word";; esac; prev="$$word"; \
	  done; \
	  test -f "$$work/$$mf_dir/$$mf_file" || { printf 'No %s/%s in the core repository\n' "$$mf_dir" "$$mf_file" >&2; exit 1; }; \
	fi; \
	$(DOCKER_RUN) -w "/src/$$work" $(CORE_DOCKER_ENV) -e CORE_BUILD_CMD=$(call quote,$(strip $(CORE_COMMAND))) "$(IMAGE)" \
	  bash -lc 'set -euo pipefail; eval "$$CORE_BUILD_CMD"'; \
	if [[ -n "$(CORE_IS_HAMOOPI)" ]]; then \
	  package="$$work/build-core/libretro"; destination='$(patsubst %/cores,%,$(CORE_OUT))'; \
	  test -s "$$package/cores/hamoopi_libretro.a"; test -f "$$package/system/hamoopi/SETUP.lua"; \
	  rm -rf "$$destination"; mv "$$package" "$$destination"; \
	  result='$(CORE_OUT)/hamoopi_libretro.a'; \
	else \
	  result=; bitcode=; \
	  while IFS= read -r -d '' file; do \
	    base=$$(basename "$$file"); \
	    if [[ "$$base" = *.bc && "$$(head -c 7 "$$file")" = '!<arch>' ]]; then base=$${base%.bc}.a; fi; \
	    dest="$(CORE_OUT)/$$base"; \
	    temp=$$(mktemp "$$dest.XXXXXX"); cp "$$file" "$$temp" && mv -f "$$temp" "$$dest"; \
	    case "$$dest" in *.a) result="$$dest";; *.bc) bitcode="$$dest";; esac; \
	    printf 'built: %s\n' "$$dest"; \
	  done < <(find "$$work" -type f \( -name '*_libretro*.a' -o -name '*_libretro*.bc' \) -print0); \
	  result=$${result:-$$bitcode}; \
	fi; \
	test -n "$$result" || { echo 'No libretro archive was built' >&2; exit 1; }; \
	if [[ -n "$$CORE_RESULT_FILE" ]]; then printf '%s/%s\n' "$(ROOT)" "$$result" > "$$CORE_RESULT_FILE"; fi
