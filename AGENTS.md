# Leaf Agent Instructions

Leaf is the deploy and orchestration repo for the UMRK launcher workspace on
xylem (supporting `mlp1` and `rgdsplus`).

When the private sibling docs repo is present, use it for cross-repo
architecture, ownership boundaries, runtime path conventions, and device
details:

```text
../umrk-workspace/AGENTS.md
../umrk-workspace/docs/runtime-paths.md
```

Keep product builds in their owning repos. Leaf may call those build/package
targets, assemble deploy payloads, and stage or zip files for a device, but it
must not reimplement Jawaka, Catastrophe, RetroArch, core, app, or toolchain
builds.

Default workspace layout is sibling-based:

```text
UMRK/
  Leaf/
  Catastrophe/
  Jawaka/
  Thing-File/
  CentralScrutinizer/
  Fugazi/
  joes-calibrage/
  PPSSPP-spruce/
  DSperate-pak/
  Yabadabadoo-pak/
  N64-standalone/
  Flycast-standalone/
  Yabasanshiro-standalone/
  Fun-Drastic-standalone/
  Fun-Drastic-src/
  retroarch-builds/
  Cores-spruce/
  xylem-toolchain/
  umrk-workspace/      # optional internal docs/plans, only with access
```

Use `LEAF_WORKSPACE_DIR` only for unusual local layouts.
