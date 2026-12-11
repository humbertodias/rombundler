PORT_LOCAL_DOCKER_PLATFORM := linux/amd64

CI_ARTIFACT := wasm-wasm32
CI_CORE_TARGET := side-module

PORT_ALLOWED_CORES :=
PORT_EXCLUDED_CORES := HAMOOPI
PORT_CORE_RECIPES := zeebx

PORT_MAKE_PLATFORM := emscripten

CORE_MAKE_PIC := fpic=-fPIC
CORE_MAKE_WRAPPER := emmake
CORE_CMAKE_WRAPPER := emcmake
CORE_CARGO_TARGET := wasm32-unknown-emscripten
CORE_CARGO_BUILD_STD := -Z build-std=std,panic_abort
CORE_DOCKER_ENV := -e 'EMCC_CFLAGS=$(EMCC_CFLAGS) -fPIC'
CORE_CARGO_ENV := -e RUSTC_BOOTSTRAP=1 -e 'CARGO_TARGET_WASM32_UNKNOWN_EMSCRIPTEN_RUSTFLAGS=-C link-self-contained=no -C panic=abort -C relocation-model=pic $(RUSTFLAGS)'

# Preserve the normalized archive name while linking from this build's work directory.
define link_side_module
link_dir=$$(mktemp -d "$$work/side-module.XXXXXX"); \
link_file="$$link_dir/$${result##*/}"; \
cp "$$source" "$$link_file"; \
$(MAKE) --no-print-directory -C "$(ROOT)/ports/$(PORT)" -f "$(FRONTEND_MAKEFILE)" side-module \
  SKIP_DOCKER_BUILD=1 CORE=dummy SIDE_MODULE="$(ROOT)/$$link_file"
endef

CORE_POST_BUILD_side-module = $(link_side_module)
