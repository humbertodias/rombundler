CORE ?=
CORE_RESULT_FILE ?=
CORE_JOBS ?= $$(nproc)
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
CORE_EXTENSIONS ?= $(or $(PORT_CORE_SHARED_EXT),a bc)
CORE_FIND_PATTERNS := $(foreach ext,$(CORE_EXTENSIONS),-name '*_libretro*.$(ext)' -o) -false
DEFAULT_COMMAND := $(or $(CORE_PORT_COMMAND_$(CORE_SLUG)),$(CATALOG_COMMAND),make -f Makefile.libretro)

CORE_COMMAND := $(or $(CORE_BUILD_COMMAND_$(CORE_SLUG)),$(DEFAULT_COMMAND))
CORE_METHOD := $(firstword $(CORE_COMMAND))
ifeq ($(strip $(CORE_BUILD_COMMAND_$(CORE_SLUG))),)
ifeq ($(CORE_METHOD),make)
CORE_COMMAND := $(CORE_MAKE_WRAPPER) $(CORE_COMMAND) \
  $(if $(findstring platform=,$(DEFAULT_COMMAND)),,platform=$(PORT_MAKE_PLATFORM)) \
  $(if $(findstring fpic=,$(DEFAULT_COMMAND)),,$(CORE_MAKE_PIC)) \
  $(CORE_MAKE_COMPILERS) $(if $(findstring TARGET=,$(DEFAULT_COMMAND)),,$(if $(CORE_TARGET_SUFFIX),TARGET=$(CORE_SLUG)_libretro_$(CORE_TARGET_SUFFIX).a)) \
  $(if $(findstring -j,$(DEFAULT_COMMAND)),,-j$(CORE_JOBS)) $(PORT_CORE_MAKE_FLAGS) $(MAKE_FLAGS)
else ifeq ($(CORE_METHOD),cmake)
CORE_COMMAND := $(CORE_CMAKE_WRAPPER) $(CORE_COMMAND) $(if $(findstring -j,$(DEFAULT_COMMAND)),,-j$(CORE_JOBS))
else ifeq ($(CORE_METHOD),cargo)
CORE_COMMAND := $(CORE_COMMAND) \
  $(if $(findstring --target,$(DEFAULT_COMMAND)),,$(if $(CORE_CARGO_TARGET),--target $(CORE_CARGO_TARGET))) \
  $(if $(findstring -Z build-std,$(DEFAULT_COMMAND)),,$(CORE_CARGO_BUILD_STD))
CORE_DOCKER_ENV += $(CORE_CARGO_ENV)
endif
endif

ifeq ($(CORE_BUILD_LOCAL),1)
# Keep the outer Make invocation out of the upstream build.
CORE_RUN = (cd "$$work"; unset MAKEFLAGS MFLAGS MAKEOVERRIDES; eval $(call quote,$(strip $(CORE_COMMAND))))
else
CORE_RUN = $(DOCKER_RUN) -w "/src/$$work" $(CORE_DOCKER_ENV) -e CORE_BUILD_CMD=$(call quote,$(strip $(CORE_COMMAND))) "$(IMAGE)" \
  bash -lc 'set -euo pipefail; eval "$$CORE_BUILD_CMD"'
endif

export CORE_RESULT_FILE

CI_CORE_TARGET ?= build
LIBRETRO_TARGETS := $(sort build $(CI_CORE_TARGET))

.PHONY: $(LIBRETRO_TARGETS) ci-build validate-core upload-path
ci-build: $(CI_CORE_TARGET)

validate-core:
	@test -n $(call quote,$(CORE_REPO)) || { printf 'Unknown core: %s (see cores.env)\n' $(call quote,$(CORE)) >&2; exit 1; }
	@test '$(CORE_METHOD)' != port-recipe && test -z '$(filter $(CORE_KEY),$(PORT_EXCLUDED_CORES))' && \
	  { test -z '$(PORT_ALLOWED_CORES)' || test -n '$(filter $(CORE_KEY),$(PORT_ALLOWED_CORES))'; } || \
	  { echo '$(CORE_KEY) has no libretro recipe for $(PORT)' >&2; exit 1; }
	@test -z '$(CORE_RESTRICT_METHOD)' || test -n '$(filter $(CORE_SLUG),$(PORT_CORE_RECIPES))' || test '$(CORE_METHOD)' = '$(CORE_RESTRICT_METHOD)' || \
	  { echo '$(CORE_KEY) needs a $(PORT) build recipe' >&2; exit 1; }
ifeq ($(CORE_NATIVE_STATIC),1)
	@test '$(CORE_METHOD)' = make || { echo 'STATIC=1 requires a Make-based core recipe with static build support' >&2; exit 1; }
endif

upload-path: validate-core
	@$(if $(filter cores/$(PORT),$(CORE_OUT)),printf '%s\n' $(foreach ext,$(CORE_EXTENSIONS),'$(CORE_OUT)/*.$(ext)'),printf '%s\n' '$(patsubst %/cores,%,$(CORE_OUT))/')

# Target-specific post-build rules run while the current build directory is still available.
$(LIBRETRO_TARGETS): validate-core
ifneq ($(CORE_BUILD_LOCAL),1)
	+@$(MAKE) --no-print-directory -f Makefile.libretro PORT="$(PORT)" prepare-image
endif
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
	$(CORE_RUN); \
	if [[ -n "$(CORE_PACKAGED)" ]]; then \
	  $(or $(CORE_PUBLISH_$(CORE_SLUG)),:); \
	else \
	  result=; bitcode=; archive_source=; bitcode_source=; \
	  while IFS= read -r -d '' file; do \
	    base=$$(basename "$$file"); \
	    if [[ "$(CORE_NATIVE_STATIC)" = 1 && "$$(head -c 8 "$$file")" != '!<arch>' ]]; then \
	      printf 'Expected a static archive from %s, got %s\n' '$(CORE_KEY)' "$$base" >&2; exit 1; \
	    fi; \
	    if [[ "$$base" = *.bc && "$$(head -c 7 "$$file")" = '!<arch>' ]]; then base=$${base%.bc}.a; fi; \
	    dest="$(CORE_OUT)/$$base"; \
	    temp=$$(mktemp "$$dest.XXXXXX"); cp "$$file" "$$temp" && mv -f "$$temp" "$$dest"; \
	    case "$$dest" in \
	      *.bc) bitcode="$$dest"; bitcode_source="$$file";; \
	      *) result="$$dest"; archive_source="$$file";; \
	    esac; \
	    printf 'built: %s\n' "$$dest"; \
	  done < <(find "$$work" -type f \( $(CORE_FIND_PATTERNS) \) -print0); \
	  result=$${result:-$$bitcode}; \
	  source=$${archive_source:-$$bitcode_source}; \
	fi; \
	test -n "$$result" || { echo 'No Libretro library was built' >&2; exit 1; }; \
	$(or $(CORE_POST_BUILD_$@),:); \
	if [[ -n "$$CORE_RESULT_FILE" ]]; then printf '%s/%s\n' "$(ROOT)" "$$result" > "$$CORE_RESULT_FILE"; fi
