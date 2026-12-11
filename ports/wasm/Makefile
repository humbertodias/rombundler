PORT_PRESET := wasm
PORT_ROM_VAR := ROMBUNDLER_WASM_ROM

PORT_CMAKE_ARGS := -DROMBUNDLER_WASM_DYNAMIC=$(if $(filter 1,$(LOADER)),ON,OFF)
SIDE_MODULE ?=
export SIDE_MODULE

include port.mk
include ../shared/mk/port.mk ../shared/mk/frontend.mk

.PHONY: loader side-module validate-side-module
ifneq ($(strip $(SIDE_MODULE)),)
validate: validate-side-module
endif

ifeq ($(LOADER),1)
override ROMBUNDLER_CORE_NAME := loader
validate: validate-loader

.PHONY: validate-loader
validate-loader:
	@test "$$CORE" = dummy && test -z "$$CORE_LIB$$ROM" || { echo 'The loader takes no core or ROM' >&2; exit 1; }
endif

loader:
	+@$(MAKE) --no-print-directory -f "$(FRONTEND_MAKEFILE)" build LOADER=1

validate-side-module:
	@set -eu; cd "$(INPUT_DIR)"; \
	test -f "$$SIDE_MODULE" || { printf 'File not found: %s\n' "$$SIDE_MODULE" >&2; exit 1; }

side-module: prepare-image
	@set -eu; cd "$(INPUT_DIR)"; \
	test -n "$$SIDE_MODULE" || { echo 'Set SIDE_MODULE to a core archive' >&2; exit 1; }; \
	file=$$(cd "$$(dirname "$$SIDE_MODULE")" && printf '%s/%s' "$$PWD" "$$(basename "$$SIDE_MODULE")"); \
	name=$$(basename "$$file"); name=$${name%.a}; name=$${name%.bc}; \
	mkdir -p "$(ROOT)/dist"; \
	mounted="/side/$$(basename "$$file")"; \
	$(DOCKER_RUN) -w /src -v "$$file:$$mounted:ro" "$(IMAGE)" emcc -sSIDE_MODULE=1 -O2 \
	  -o "/src/dist/$$name.wasm" -Wl,--whole-archive "$$mounted" -Wl,--no-whole-archive
