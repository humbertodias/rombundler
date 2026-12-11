CORE ?=
CORE_RESULT_FILE ?=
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
CORE_PACKAGED := $(CORE_PACKAGED_$(CORE_SLUG))
CORE_OUT := cores/$(PORT)$(if $(or $(PORT_CORE_PACKAGE_VAR),$(CORE_PACKAGED)),/$(CORE_SLUG)/cores)
DEFAULT_COMMAND := $(or $(CORE_PORT_COMMAND_$(CORE_SLUG)),$(CATALOG_COMMAND),make -f Makefile.libretro)

CORE_COMMAND := $(or $(CORE_BUILD_COMMAND_$(CORE_SLUG)),$(DEFAULT_COMMAND))
CORE_METHOD := $(firstword $(CORE_COMMAND))
ifeq ($(strip $(CORE_BUILD_COMMAND_$(CORE_SLUG))),)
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
endif

export CORE_RESULT_FILE

LIBRETRO_TARGETS ?= build
CI_CORE_TARGET ?= build

.PHONY: $(LIBRETRO_TARGETS) ci-build validate-core upload-path
ci-build: $(CI_CORE_TARGET)

validate-core:
	@test -n $(call quote,$(CORE_REPO)) || { printf 'Unknown core: %s (see cores.env)\n' $(call quote,$(CORE)) >&2; exit 1; }
	@test '$(CORE_METHOD)' != port-recipe && test -z '$(filter $(CORE_KEY),$(PORT_EXCLUDED_CORES))' && \
	  { test -z '$(PORT_ALLOWED_CORES)' || test -n '$(filter $(CORE_KEY),$(PORT_ALLOWED_CORES))'; } || \
	  { echo '$(CORE_KEY) has no libretro recipe for $(PORT)' >&2; exit 1; }
	@test -z '$(CORE_RESTRICT_METHOD)' || test -n '$(filter $(CORE_SLUG),$(PORT_CORE_RECIPES))' || test '$(CORE_METHOD)' = '$(CORE_RESTRICT_METHOD)' || \
	  { echo '$(CORE_KEY) needs a $(PORT) build recipe' >&2; exit 1; }

upload-path: validate-core
	@$(if $(filter cores/$(PORT),$(CORE_OUT)),printf '%s\n' '$(CORE_OUT)/*.a' '$(CORE_OUT)/*.bc',printf '%s\n' '$(patsubst %/cores,%,$(CORE_OUT))/')

# Target-specific post-build rules run while the current build directory is still available.
$(LIBRETRO_TARGETS): validate-core
	+@$(MAKE) --no-print-directory -f "$(LIBRETRO_MAKEFILE)" prepare-image
	@set -euo pipefail; cd "$(ROOT)"; \
	mkdir -p "cores/build/$(PORT)" "$(CORE_OUT)"; \
	work=$$(mktemp -d "cores/build/$(PORT)/$(CORE_KEY).XXXXXX"); \
	trap 'rm -rf "$$work"' EXIT; \
	git clone --depth 1 $(if $(CORE_BRANCH),--branch $(call quote,$(CORE_BRANCH))) $(call quote,$(CORE_REPO)) "$$work"; \
	if [[ "$(CORE_METHOD)" = make ]]; then \
	  read -ra words <<< $(call quote,$(DEFAULT_COMMAND)); mf_dir=.; mf_file=Makefile.libretro; prev=; \
	  for word in "$${words[@]}"; do \
	    case "$$prev" in -C) mf_dir="$$word";; -f) mf_file="$$word";; esac; prev="$$word"; \
	  done; \
	  test -f "$$work/$$mf_dir/$$mf_file" || { printf 'No %s/%s in the core repository\n' "$$mf_dir" "$$mf_file" >&2; exit 1; }; \
	fi; \
	$(DOCKER_RUN) -w "/src/$$work" $(CORE_DOCKER_ENV) -e CORE_BUILD_CMD=$(call quote,$(strip $(CORE_COMMAND))) "$(IMAGE)" \
	  bash -lc 'set -euo pipefail; eval "$$CORE_BUILD_CMD"'; \
	if [[ -n "$(CORE_PACKAGED)" ]]; then \
	  $(or $(CORE_PUBLISH_$(CORE_SLUG)),:); \
	else \
	  result=; bitcode=; archive_source=; bitcode_source=; \
	  while IFS= read -r -d '' file; do \
	    base=$$(basename "$$file"); \
	    if [[ "$$base" = *.bc && "$$(head -c 7 "$$file")" = '!<arch>' ]]; then base=$${base%.bc}.a; fi; \
	    dest="$(CORE_OUT)/$$base"; \
	    temp=$$(mktemp "$$dest.XXXXXX"); cp "$$file" "$$temp" && mv -f "$$temp" "$$dest"; \
	    case "$$dest" in \
	      *.a) result="$$dest"; archive_source="$$file";; \
	      *.bc) bitcode="$$dest"; bitcode_source="$$file";; \
	    esac; \
	    printf 'built: %s\n' "$$dest"; \
	  done < <(find "$$work" -type f \( -name '*_libretro*.a' -o -name '*_libretro*.bc' \) -print0); \
	  result=$${result:-$$bitcode}; \
	  source=$${archive_source:-$$bitcode_source}; \
	fi; \
	test -n "$$result" || { echo 'No libretro archive was built' >&2; exit 1; }; \
	$(or $(CORE_POST_BUILD),:); \
	if [[ -n "$$CORE_RESULT_FILE" ]]; then printf '%s/%s\n' "$(ROOT)" "$$result" > "$$CORE_RESULT_FILE"; fi
