# Shared variables for Leaf staging. Included by the top-level Makefile.

# Leaf repo root (this file lives in stage/).
LEAF_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)

# Parent workspace root. Override with LEAF_WORKSPACE_DIR for unusual layouts.
WORKSPACE_DIR ?= $(if $(LEAF_WORKSPACE_DIR),$(abspath $(LEAF_WORKSPACE_DIR)),$(abspath $(LEAF_ROOT)/..))

# Sibling repo locations (override on the command line if checked out elsewhere).
CATASTROPHE_DIR              ?= $(WORKSPACE_DIR)/Catastrophe
JAWAKA_DIR                   ?= $(WORKSPACE_DIR)/Jawaka
CENTRAL_SCRUTINIZER_DIR      ?= $(WORKSPACE_DIR)/CentralScrutinizer
PPSSPP_SPRUCE_DIR            ?= $(WORKSPACE_DIR)/PPSSPP-spruce
DSPERATE_PAK_DIR             ?= $(WORKSPACE_DIR)/DSperate-pak
YABADABADOO_PAK_DIR          ?= $(WORKSPACE_DIR)/Yabadabadoo-pak
N64_STANDALONE_DIR           ?= $(WORKSPACE_DIR)/N64-standalone
FLYCAST_STANDALONE_DIR       ?= $(WORKSPACE_DIR)/Flycast-standalone
YABASANSHIRO_STANDALONE_DIR  ?= $(WORKSPACE_DIR)/Yabasanshiro-standalone
FUN_DRASTIC_STANDALONE_DIR   ?= $(WORKSPACE_DIR)/Fun-Drastic-standalone
FUN_DRASTIC_SRC_DIR          ?= $(WORKSPACE_DIR)/Fun-Drastic-src
RETROARCH_BUILDS_DIR         ?= $(WORKSPACE_DIR)/retroarch-builds
CORES_SPRUCE_DIR             ?= $(WORKSPACE_DIR)/Cores-spruce
LEAF_RECORDER_DIR            ?= $(WORKSPACE_DIR)/leaf-recorder

# Cross-compile toolchain image built from xylem-toolchain.
TOOLCHAIN_IMAGE ?= ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local

# Public sibling repos required for contributor build and staging workflows.
REQUIRED_REPOS := Catastrophe Jawaka Thing-File CentralScrutinizer Fugazi joes-calibrage \
                  PPSSPP-spruce DSperate-pak Yabadabadoo-pak N64-standalone Flycast-standalone \
                  Yabasanshiro-standalone Fun-Drastic-standalone Fun-Drastic-src \
                  retroarch-builds Cores-spruce leaf-recorder xylem-toolchain

# Private maintainer-only repos. Bootstrap probes these and silently skips them
# when credentials are unavailable.
OPTIONAL_PRIVATE_REPOS := umrk-workspace

# Example paks. Deliberately NOT required: each one builds from a clean clone
# with no sibling checkout, which is the property that makes it usable as a
# template by someone outside this workspace. Nothing in Leaf's build or
# staging depends on them.
OPTIONAL_EXAMPLE_REPOS := ScummVM-pak
