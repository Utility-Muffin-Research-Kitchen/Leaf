# Leaf workspace - central command surface.
#
# This Makefile is a DISPATCHER over each sibling repo's own build/package/stage
# targets. It does not reimplement product builds. See README.md for setup.

SHELL := /bin/bash

include stage/common.mk

.DEFAULT_GOAL := help
.PHONY: help bootstrap doctor status status-internal policy-tests pakrat-local-feed-test shader-bundle-release-policy-test shader-coverage-policy-test shader-global-scope-policy-test input-roster-policy-test log-safety-policy-test test-retroarch-metadata-contract xylem-session-test xylem-stage xylem-zip xylem-update-json xylem-source-archives

help:
	@echo "Leaf workspace commands (WORKSPACE_DIR=$(WORKSPACE_DIR)):"
	@echo "  make bootstrap                            clone public repos; privately clone internal docs when accessible"
	@echo "  make doctor                               preflight: docker / python3 / ssh / zip / toolchain / units"
	@echo "  make status                               git status across public siblings"
	@echo "  make status-internal                      git status including private maintainer repos"
	@echo "  make policy-tests                         run host-side policy, metadata, and syntax checks (no Docker/siblings)"
	@echo "  make pakrat-local-feed-test               test multi-app and exact-artifact local feeds"
	@echo "  make shader-bundle-release-policy-test    test shader bundle integrity release gates (needs retroarch-builds)"
	@echo "  make shader-coverage-policy-test          test assembled shader coverage gates"
	@echo "  make shader-global-scope-policy-test      test the assembled Fugazi resolver floor"
	@echo "  make input-roster-policy-test             test the paired-controller input gates"
	@echo "  make log-safety-policy-test               test the emulator log-safety gates"
	@echo "  make test-retroarch-metadata-contract     test RetroArch metadata and defaults contract"
	@echo "  make xylem-session-test                   test the xylem session, ports runner, and zip gates (Docker)"
	@echo "  make xylem-stage [XYLEM_PLATFORM=rgdsplus] [XYLEM_HOST=10.61.0.1]"
	@echo "                                            build the xylem launcher payload and copy it to a unit's card"
	@echo "  make xylem-zip TOOLCHAIN_IMAGE=sha256:... [LEAF_RELEASE_VERSION=...]"
	@echo "                                            the same payload, with games, as a zip for a unit's LEAF drive"
	@echo "    Add --portmaster to XYLEM_STAGE_FLAGS to stage a prebuilt PortMaster.pak (xylem-zip refuses it)"
	@echo "  make xylem-update-json LEAF_RELEASE_VERSION=X.Y.Z"
	@echo "                                            write and check leaf-xylem-update.json and leaf-update.json for all boards"
	@echo "  make xylem-source-archives [LEAF_RELEASE_VERSION=...]"
	@echo "                                            collect the corresponding-source archives for leaf-sources"

bootstrap:
	@LEAF_WORKSPACE_DIR="$(WORKSPACE_DIR)" scripts/bootstrap.sh $(REQUIRED_REPOS) --optional $(OPTIONAL_PRIVATE_REPOS) $(OPTIONAL_EXAMPLE_REPOS)

doctor:
	@LEAF_WORKSPACE_DIR="$(WORKSPACE_DIR)" TOOLCHAIN_IMAGE="$(TOOLCHAIN_IMAGE)" scripts/doctor.sh

status:
	@for r in $(REQUIRED_REPOS); do \
		d="$(WORKSPACE_DIR)/$$r"; \
		if [ -d "$$d/.git" ]; then \
			b="$$(git -C "$$d" rev-parse --abbrev-ref HEAD 2>/dev/null)"; \
			s="$$(git -C "$$d" status --short 2>/dev/null)"; \
			if [ -n "$$s" ]; then state="dirty"; else state="clean"; fi; \
			printf "%-30s %-20s %s\n" "$$r" "$$b" "$$state"; \
		else \
			printf "%-30s %s\n" "$$r" "(missing - run: make bootstrap)"; \
		fi; \
	done

status-internal:
	@for r in $(REQUIRED_REPOS) $(OPTIONAL_PRIVATE_REPOS); do \
		d="$(WORKSPACE_DIR)/$$r"; \
		if [ -d "$$d/.git" ]; then \
			b="$$(git -C "$$d" rev-parse --abbrev-ref HEAD 2>/dev/null)"; \
			s="$$(git -C "$$d" status --short 2>/dev/null)"; \
			if [ -n "$$s" ]; then state="dirty"; else state="clean"; fi; \
			printf "%-30s %-20s %s\n" "$$r" "$$b" "$$state"; \
		else \
			printf "%-30s %s\n" "$$r" "(missing - run: make bootstrap)"; \
		fi; \
	done

policy-tests:
	python3 scripts/check-public-release-path.py
	python3 scripts/pakrat-local-feed-test.py
	python3 scripts/validate-mlp1-retroarch-build-test.py
	python3 scripts/validate-mlp1-core-payload-test.py
	python3 scripts/validate-shader-coverage-test.py
	python3 scripts/validate-shader-global-scope-test.py
	python3 scripts/validate-input-roster-policy-test.py
	python3 scripts/validate-logsafe-wrappers-test.py
	python3 -m unittest scripts/tests/test_retroarch_metadata_contract.py
	python3 xylem/test/platform-defaults-test.py
	python3 xylem/test/update-json-test.py
	bash scripts/app-package-policy-smoke.sh
	bash -n scripts/app-package-policy.sh scripts/app-package-policy-smoke.sh scripts/bootstrap.sh scripts/doctor.sh
	sh -n xylem/env.sh xylem/leaf-xylem-session xylem/make-source-archives.sh xylem/make-xylem-zip.sh xylem/make-zoneinfo.sh xylem/stage-xylem.sh xylem/zoneinfo-list.sh xylem/overlay/emulators/ports/launch.sh xylem/test/fake-jawakad xylem/test/run.sh xylem/test/suite.sh

pakrat-local-feed-test:
	python3 scripts/pakrat-local-feed-test.py

shader-bundle-release-policy-test:
	python3 scripts/validate-shader-bundle-release-test.py

shader-coverage-policy-test:
	python3 scripts/validate-shader-coverage-test.py

shader-global-scope-policy-test:
	python3 scripts/validate-shader-global-scope-test.py

input-roster-policy-test:
	python3 scripts/validate-input-roster-policy-test.py

log-safety-policy-test:
	python3 scripts/validate-logsafe-wrappers-test.py

test-retroarch-metadata-contract:
	python3 -m unittest scripts/tests/test_retroarch_metadata_contract.py

XYLEM_TEST_IMAGES ?= busybox:1.36.1

xylem-session-test:
	@python3 xylem/test/platform-defaults-test.py
	@python3 xylem/test/update-json-test.py
	@JAWAKA_DIR="$(JAWAKA_DIR)" XYLEM_TEST_IMAGES="$(XYLEM_TEST_IMAGES)" sh xylem/test/run.sh

# The board: mlp1 or rgdsplus (xylem/boards), with its USB unit address.
XYLEM_PLATFORM ?= mlp1
XYLEM_HOST ?= $(shell sed -n 's/^LAB_HOST=//p' "xylem/boards/$(XYLEM_PLATFORM)" 2>/dev/null)

# Uses sibling Jawaka and Catastrophe checkouts on main (JAWAKA_DIR,
# CATASTROPHE_DIR); xylem/stage-xylem.sh says what it stages.
xylem-stage:
	@JAWAKA_DIR="$(JAWAKA_DIR)" CATASTROPHE_DIR="$(CATASTROPHE_DIR)" \
		TOOLCHAIN_IMAGE="$(TOOLCHAIN_IMAGE)" \
		LEAF_WORKSPACE_DIR="$(WORKSPACE_DIR)" PORTMASTER_XYLEM_DIR="$(PORTMASTER_XYLEM_DIR)" \
		DSPERATE_PAK_DIR="$(DSPERATE_PAK_DIR)" YABADABADOO_PAK_DIR="$(YABADABADOO_PAK_DIR)" \
		LEAF_RECORDER_DIR="$(LEAF_RECORDER_DIR)" \
		sh xylem/stage-xylem.sh \
		--platform "$(XYLEM_PLATFORM)" $(XYLEM_STAGE_FLAGS) "$(XYLEM_HOST)"

# The same tree as one zip for a unit's LEAF drive, with RetroArch, every core,
# the bundled apps and the standalone emulators (xylem/make-xylem-zip.sh):
# build/release/xylem/Leaf-VERSION-xylem-BOARD.zip.
# TOOLCHAIN_IMAGE must be the image ID (sha256:...) of an xylem-toolchain image.
XYLEM_ZIP_FLAGS ?= --games --bundled --cores all --emulators all
xylem-zip:
	@JAWAKA_DIR="$(JAWAKA_DIR)" CATASTROPHE_DIR="$(CATASTROPHE_DIR)" \
		TOOLCHAIN_IMAGE="$(TOOLCHAIN_IMAGE)" \
		LEAF_WORKSPACE_DIR="$(WORKSPACE_DIR)" LEAF_RELEASE_VERSION="$(LEAF_RELEASE_VERSION)" \
		PORTMASTER_XYLEM_DIR="$(PORTMASTER_XYLEM_DIR)" \
		DSPERATE_PAK_DIR="$(DSPERATE_PAK_DIR)" YABADABADOO_PAK_DIR="$(YABADABADOO_PAK_DIR)" \
		LEAF_RECORDER_DIR="$(LEAF_RECORDER_DIR)" \
		sh xylem/make-xylem-zip.sh --platform "$(XYLEM_PLATFORM)" $(XYLEM_ZIP_FLAGS)

xylem-update-json:
	@test -n "$(LEAF_RELEASE_VERSION)" || { echo "usage: make xylem-update-json LEAF_RELEASE_VERSION=X.Y.Z" >&2; exit 1; }
	@python3 -I xylem/update-json.py build/release/xylem "$(LEAF_RELEASE_VERSION)" --require mlp1 --require rgdsplus

xylem-source-archives:
	@JAWAKA_DIR="$(JAWAKA_DIR)" CATASTROPHE_DIR="$(CATASTROPHE_DIR)" \
		TOOLCHAIN_IMAGE="$(TOOLCHAIN_IMAGE)" \
		LEAF_WORKSPACE_DIR="$(WORKSPACE_DIR)" LEAF_RELEASE_VERSION="$(LEAF_RELEASE_VERSION)" \
		PORTMASTER_XYLEM_DIR="$(PORTMASTER_XYLEM_DIR)" \
		DSPERATE_PAK_DIR="$(DSPERATE_PAK_DIR)" YABADABADOO_PAK_DIR="$(YABADABADOO_PAK_DIR)" \
		YABASANSHIRO_STANDALONE_DIR="$(YABASANSHIRO_STANDALONE_DIR)" \
		CORES_SPRUCE_DIR="$(CORES_SPRUCE_DIR)" LEAF_RECORDER_DIR="$(LEAF_RECORDER_DIR)" \
		sh xylem/make-source-archives.sh --list-to build/release/xylem $(XYLEM_SOURCE_ARCHIVES_FLAGS)
