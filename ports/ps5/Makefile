PORT_PRESET := ps5
PORT_IMAGE_VAR := ROMBUNDLER_PS5_IMAGE
PORT_CORE_PACKAGE_VAR := ROMBUNDLER_PS5_CORE_PACKAGE
PORT_CORE_LABEL_FROM_ARCHIVE := 1
PORT_ROM_VAR := ROMBUNDLER_PS5_ROM
PORT_POST_BUILD := verify-package
PORT_ARTIFACT_PATH := dist/ROMBundler-PS5-*.zip

CI_ARTIFACT := ps5-x86_64
CI_DOCKER_PLATFORM := linux/arm64
CI_RUNNER := ubuntu-24.04-arm

include ../../mk/port.mk

ifeq ($(PORT_RULES),frontend)
BUNDLE_CORE ?= dummy
export BUNDLE_CORE

.PHONY: verify-package
verify-package:
	@set -eu; \
	for title in "$(ROOT)/dist/ROMBundler-PS5-$$BUNDLE_CORE-"*/rombundler-ps5-title.zip; do \
	  test -f "$$title" || { printf 'Missing PS5 title ZIP: %s\n' "$$title" >&2; exit 1; }; \
	  unzip -tq "$$title"; \
	  output="$${title%/*}.zip"; \
	  temp=$$(mktemp "$$output.XXXXXX"); trap 'rm -f "$$temp"' EXIT; \
	  cp -p "$$title" "$$temp"; mv -f "$$temp" "$$output"; \
	done
endif
