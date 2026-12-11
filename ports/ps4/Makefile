PORT_PRESET := ps4
PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
PORT_IMAGE_VAR := ROMBUNDLER_PS4_IMAGE
PORT_CORE_PACKAGE_VAR := ROMBUNDLER_PS4_CORE_PACKAGE
PORT_ROM_VAR := ROMBUNDLER_PS4_ROM
PORT_POST_BUILD := verify-package

CI_ARTIFACT := ps4-x86_64

include ../../mk/port.mk

ifeq ($(PORT_RULES),frontend)
BUNDLE_CORE ?= dummy
export BUNDLE_CORE

.PHONY: verify-package
verify-package:
	@set -eu; \
	for pkg in "$(ROOT)/dist/ROMBundler-PS4-$$BUNDLE_CORE-"*/ROMBundler.pkg; do \
	  test -f "$$pkg" || { printf 'Missing PS4 package: %s\n' "$$pkg" >&2; exit 1; }; \
	  magic=$$(od -An -tx1 -N4 "$$pkg" | tr -d ' \n'); \
	  test "$$magic" = 7f434e54 || { printf 'Invalid PS4 package: %s\n' "$$pkg" >&2; exit 1; }; \
	done
endif
