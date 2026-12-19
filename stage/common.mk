# Shared variables for Leaf staging. Included by the top-level Makefile and by
# per-device recipes (stage/<device>.mk).

# Leaf repo root (this file lives in stage/).
LEAF_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)

# Parent workspace root. Override with LEAF_WORKSPACE_DIR for unusual layouts.
WORKSPACE_DIR ?= $(if $(LEAF_WORKSPACE_DIR),$(abspath $(LEAF_WORKSPACE_DIR)),$(abspath $(LEAF_ROOT)/..))

# Compatibility alias for older recipes while Leaf is being split out.
ROOT := $(WORKSPACE_DIR)

# Target device. Selects which stage/<DEVICE>.mk recipe is used.
DEVICE ?= mlp1

# Sibling repo locations (override on the command line if checked out elsewhere).
CATASTROPHE_DIR        ?= $(WORKSPACE_DIR)/Catastrophe
JAWAKA_DIR             ?= $(WORKSPACE_DIR)/Jawaka
CENTRAL_SCRUTINIZER_DIR ?= $(WORKSPACE_DIR)/CentralScrutinizer
PPSSPP_SPRUCE_DIR     ?= $(WORKSPACE_DIR)/PPSSPP-spruce
DSPERATE_PAK_DIR       ?= $(WORKSPACE_DIR)/DSperate-pak
# Only the stock lane (stage/mlp1.mk, make-sd-release-zip.sh) still packages it
STEWARD_NDS_DIR        ?= $(WORKSPACE_DIR)/steward-fu-nds
YABADABADOO_PAK_DIR    ?= $(WORKSPACE_DIR)/Yabadabadoo-pak
N64_STANDALONE_DIR     ?= $(WORKSPACE_DIR)/N64-standalone
FLYCAST_STANDALONE_DIR ?= $(WORKSPACE_DIR)/Flycast-standalone
YABASANSHIRO_STANDALONE_DIR ?= $(WORKSPACE_DIR)/Yabasanshiro-standalone
FUN_DRASTIC_STANDALONE_DIR ?= $(WORKSPACE_DIR)/Fun-Drastic-standalone
FUN_DRASTIC_SRC_DIR        ?= $(WORKSPACE_DIR)/Fun-Drastic-src
RETROARCH_BUILDS_DIR   ?= $(WORKSPACE_DIR)/retroarch-builds
CORES_SPRUCE_DIR       ?= $(WORKSPACE_DIR)/Cores-spruce
TOOLCHAIN_DIR          ?= $(WORKSPACE_DIR)/mlp1-toolchain
LAUNCHER_SWITCHER_DIR  ?= $(WORKSPACE_DIR)/miniloong-launcher-switcher

# Cross-compile toolchain image (matches miniloong-launcher-switcher's default).
TOOLCHAIN_IMAGE ?= ghcr.io/utility-muffin-research-kitchen/mlp1-toolchain:local

# What xylem-stage and xylem-zip build with: the SDK made from xylem's own
# Buildroot. The image above only serves the stock LoongOS lane. A
# TOOLCHAIN_IMAGE given on the command line or in the environment wins.
XYLEM_TOOLCHAIN_IMAGE ?= $(if $(filter command environment,$(origin TOOLCHAIN_IMAGE)),$(TOOLCHAIN_IMAGE),ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local)

# Public sibling repos required for contributor build/stage workflows.
REQUIRED_REPOS := Catastrophe Jawaka Thing-File ssh-server CentralScrutinizer Fugazi joes-calibrage PPSSPP-spruce DSperate-pak Yabadabadoo-pak N64-standalone Flycast-standalone Yabasanshiro-standalone Fun-Drastic-standalone Fun-Drastic-src \
                  retroarch-builds Cores-spruce xylem-toolchain mlp1-toolchain miniloong-launcher-switcher \
                  miniloong-adb-keeper

# Private maintainer-only repos. Bootstrap probes these and silently skips them
# when credentials are unavailable.
OPTIONAL_PRIVATE_REPOS := umrk-workspace

# Example paks. Deliberately NOT required: each one builds from a clean clone
# with no sibling checkout, which is the property that makes it usable as a
# template by someone outside this workspace. Nothing in Leaf's build or
# staging depends on them.
OPTIONAL_EXAMPLE_REPOS := ScummVM-pak
