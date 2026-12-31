<p align="center">
  <img src=".github/social-preview.png" alt="Leaf - custom firmware for xylem handhelds" width="760">
</p>

<p align="center">
  <a href="https://github.com/Utility-Muffin-Research-Kitchen/Leaf/releases"><img alt="release" src="https://img.shields.io/github/v/release/Utility-Muffin-Research-Kitchen/Leaf?color=7FB069&labelColor=0F160E&cacheSeconds=3600"></a>
  <a href="https://github.com/Utility-Muffin-Research-Kitchen/Leaf/releases"><img alt="downloads" src="https://img.shields.io/github/downloads/Utility-Muffin-Research-Kitchen/Leaf/total?color=7FB069&labelColor=0F160E&cacheSeconds=3600"></a>
  <a href="LICENSE"><img alt="license" src="https://img.shields.io/github/license/Utility-Muffin-Research-Kitchen/Leaf?color=7FB069&labelColor=0F160E&cacheSeconds=3600"></a>
  <img alt="last commit" src="https://img.shields.io/github/last-commit/Utility-Muffin-Research-Kitchen/Leaf?color=7FB069&labelColor=0F160E&cacheSeconds=3600">
</p>

<hr>

<p align="center">
  <b>Translated</b>
</p>

<p align="center">
  <a href="https://leaf.game/guide/translating/"><img alt="Español translation coverage" src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FUtility-Muffin-Research-Kitchen%2FJawaka%2Fmain%2Fi18n%2Fcoverage.json&query=%24.languages.es_MX.percent&suffix=%25&label=Espa%C3%B1ol&color=7FB069&labelColor=0F160E&cacheSeconds=300"></a>
  <a href="https://leaf.game/guide/translating/"><img alt="Français translation coverage" src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FUtility-Muffin-Research-Kitchen%2FJawaka%2Fmain%2Fi18n%2Fcoverage.json&query=%24.languages.fr_FR.percent&suffix=%25&label=Fran%C3%B7ais&color=7FB069&labelColor=0F160E&cacheSeconds=300"></a>
  <a href="https://leaf.game/guide/translating/"><img alt="Tiếng Việt translation coverage" src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FUtility-Muffin-Research-Kitchen%2FJawaka%2Fmain%2Fi18n%2Fcoverage.json&query=%24.languages.vi_VN.percent&suffix=%25&label=Ti%E1%BA%BFng%20Vi%E1%BB%87t&color=7FB069&labelColor=0F160E&cacheSeconds=300"></a>
  <a href="https://leaf.game/guide/translating/"><img alt="中文 translation coverage" src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FUtility-Muffin-Research-Kitchen%2FJawaka%2Fmain%2Fi18n%2Fcoverage.json&query=%24.languages.zh_CN.percent&suffix=%25&label=%E4%B8%AD%E6%96%87&color=7FB069&labelColor=0F160E&cacheSeconds=300"></a>
  <a href="https://leaf.game/guide/translating/"><img alt="日本語 translation coverage" src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FUtility-Muffin-Research-Kitchen%2FJawaka%2Fmain%2Fi18n%2Fcoverage.json&query=%24.languages.ja_JP.percent&suffix=%25&label=%E6%97%A5%E6%9C%AC%E8%AA%9E&color=7FB069&labelColor=0F160E&cacheSeconds=300"></a>
</p>

<p align="center">
  <sub>Translated by the Leaf community. <a href="https://leaf.game/guide/translating/">Help translate Leaf</a>.</sub>
</p>

Leaf is the developer command surface for the UMRK launcher workspace on xylem.
It owns workspace bootstrap, cross-repo status and preflight, payload assembly,
SSH staging, and release ZIP packaging for supported boards (`mlp1` and
`rgdsplus`). Product repos remain independent siblings and keep their own build
and package targets.

## Setup

Create a parent workspace, clone Leaf, bootstrap the public sibling repos, and
pull the `xylem-toolchain` Docker image:

```sh
mkdir -p ~/dev/UMRK
cd ~/dev/UMRK
git clone https://github.com/Utility-Muffin-Research-Kitchen/Leaf.git
cd Leaf

make bootstrap
docker pull ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:main
docker tag ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:main \
  ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local
make doctor
```

`make bootstrap` is idempotent. Existing sibling repos are left untouched, and
optional private repos are cloned only when credentials are available.

By default Leaf treats its parent directory as the workspace root:

```text
~/dev/UMRK/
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
  leaf-recorder/
  xylem-toolchain/
  umrk-workspace/      # optional internal docs/plans, only with access
```

For unusual checkout layouts, set `LEAF_WORKSPACE_DIR`:

```sh
LEAF_WORKSPACE_DIR=/Volumes/Storage/UMRK make status
```

## Preflight (`make doctor`)

`make doctor` checks the host prerequisites for building, staging, and zipping:

- Required: `docker`, `python3`, `ssh`, and `zip`.
- Warnings: missing `TOOLCHAIN_IMAGE`, missing `xylem-toolchain` checkout, or
  unreachable board hosts from `xylem/boards/*` (`LAB_HOST`).
- Informational: whether optional `adb` is present.

## Staging to a unit (`make xylem-stage`)

Leaf runs on xylem from the card's games partition (`/mnt/sdcard`). The OS boot
hook (`/etc/init.d/leaf`) starts Weston and launches `xylem/leaf-xylem-session`
at its fixed path on the card:

```text
/mnt/sdcard/.system/leaf/platforms/mlp1/launcher/leaf-xylem-session
```

On the Anbernic RG DS Plus the platform id is `rgdsplus` in that path and
everywhere else on the card (`.userdata/rgdsplus`, `.umrk/rgdsplus`,
`Apps/rgdsplus`). Board facts (screen size, LED ring, second screen, and USB
host address) live in `xylem/boards/`.

`make xylem-stage` builds Jawaka in `TOOLCHAIN_IMAGE` (default
`ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local`), assembles the
payload under `build/stage/<platform>-xylem/package`, and copies it to a unit
over SSH:

```sh
make xylem-stage
make xylem-stage XYLEM_PLATFORM=rgdsplus
```

`XYLEM_HOST` defaults to `10.61.0.1` on `mlp1` and `10.60.0.1` on `rgdsplus`.
Set `LEAF_XYLEM_SSH_KEY` (or `GG_SSH_KEY`) to select an SSH identity. Pass
`XYLEM_STAGE_FLAGS=--assemble-only` to assemble locally without copying over
SSH, or `--no-build` to reuse existing Jawaka and Catastrophe build outputs.

Before copying, `xylem/stage-xylem.sh`:

- checks the unit's board id, verifies `/mnt/sdcard` is mounted, and confirms
  required runtime libraries exist in the OS (the payload ships no
  `launcher/lib`);
- refuses to stage while a game is running on the unit;
- stops Leaf via `/etc/init.d/leaf stop`, replaces only the launcher and the
  staged platform/app files, leaves `.userdata`, `.umrk`, saves, ROMs, and
  unstaged cores or emulators untouched, then restarts Leaf and waits for the
  launcher to come up.

The game recorder comes along when it is built: run `make package` in
`leaf-recorder`, at the commit `config/leaf-recorder.lock` pins. Staging copies
the program to `bin/leaf-recorder` and its licence files to
`licenses/leaf-recorder/`, and refuses a build that isn't the pinned one. To try
a change to the recorder, name its package with `LEAF_RECORDER_PACKAGE`; a
release ZIP still takes only the pinned one.

Additional staging flags (`XYLEM_STAGE_FLAGS`):

- `--games`: stages verified RetroArch (refuses a RetroArch linked against
  `libavcodec`), cores and `.info` files from `Cores-spruce` (`--cores "LIST"`
  or `--cores all`; defaults to `snes9x pcsx_rearmed`), shaders and menu assets
  from `retroarch-builds`, and PPSSPP from `PPSSPP-spruce` (`PPSSPP_PACKAGE`).
- `--bundled`: stages the four bundled apps (`CentralScrutinizer`, `Thing-File`,
  `Fugazi`, `joes-calibrage`) built for the target board under
  `XYLEM_PAKS_WORKSPACE` (default workspace root). Catastrophe paks must be
  built against Catastrophe `main` so they carry the Leaf Gamepad raw map.
- `--emulators "LIST"|all`: stages standalone emulators (`mupen64plus`,
  `flycast`, `dsperate`, `fun-drastic`, `yabasanshiro`, `yabadabadoo`). Build
  each package in its owning repo first.
- `--pak DIR`: stages a built `.pak` directory into `Apps/<platform>/`.
- `--portmaster`: stages a prebuilt `PortMaster.pak` from
  `PORTMASTER_XYLEM_DIR` over SSH. Units normally install PortMaster through
  Pak Rat, so staging refuses to overwrite a Pak Rat-owned `PortMaster.pak`,
  and `xylem-zip` always refuses `--portmaster`.

Both boards run the same Cortex-A55 core and emulator binaries. After copying,
`stage-xylem.sh` checks staged ELFs against the unit's dynamic loader and
reports any unresolved libraries.

## Release ZIPs (`make xylem-zip`) and update manifests (`make xylem-update-json`)

`make xylem-zip` builds the full card archive for a unit's `LEAF` drive
(default `XYLEM_ZIP_FLAGS=--games --bundled --cores all --emulators all`):

```sh
toolchain=ghcr.io/utility-muffin-research-kitchen/xylem-toolchain@sha256:f9b553a3f140d283e55951b03fd6f7d849f8b1c9818e0ed3beab46c461d55bce
docker pull "$toolchain"
toolchain_image="$(docker image inspect --format '{{.Id}}' "$toolchain")"
make xylem-zip XYLEM_PLATFORM=mlp1 LEAF_RELEASE_VERSION=1.0.0 \
  TOOLCHAIN_IMAGE="$toolchain_image"
make xylem-zip XYLEM_PLATFORM=rgdsplus LEAF_RELEASE_VERSION=1.0.0 \
  TOOLCHAIN_IMAGE="$toolchain_image"
make xylem-update-json LEAF_RELEASE_VERSION=1.0.0
```

Outputs are written to `build/release/xylem/`:

- `Leaf-<version>-xylem-<platform>.zip`
- `SHA256SUMS`
- `leaf-xylem-update.json` (in-app updater manifest for xylem releases)
- `leaf-update.json` (compatibility stub for Leaf 0.14)

`TOOLCHAIN_IMAGE` must be a full `sha256:` image ID of an `xylem-toolchain`
image (`UMRK_TARGET_OS=xylem`). The digest above is the image a release is built
with; [xylem-toolchain's README](https://github.com/Utility-Muffin-Research-Kitchen/xylem-toolchain#published-image)
names the latest one. Don't take the ID from the `:local` or `:main` tag: on your
machine, a tag can still be an old image. `xylem/make-xylem-zip.sh` writes
`launcher/xylem-release` (including `min_xylem_version` from
`xylem/min-xylem-version`) as the first ZIP entry.

Before zipping, `xylem/make-xylem-zip.sh` runs release audits on the assembled
payload and refuses the build on error:

- Pak Rat ownership (`scripts/audit-pakrat-owned-apps.py`): rejects Pak
  Rat-owned apps in `Apps/` or `manifest.json`.
- Packaged path cores: verifies every `packaged` `type: "path"` core in
  `defaults/cores.json` has its staged file when its emulator or `--games` was
  requested.
- Shader coverage (`scripts/validate-shader-coverage.py`) and core payload
  integrity (`scripts/validate-mlp1-core-payload.py`) when `--cores all` is
  passed.
- Global shader scope (`scripts/validate-shader-global-scope.py`) when
  `--bundled` is passed.
- Board build flags (`scripts/audit-build-flags.py --platform <board>`): errors
  refuse the ZIP; warnings are printed.
- The game recorder, with `--games`: the pinned program and its licence files.

After zipping, it verifies plain deflate with no zip64 (for BusyBox `unzip`),
no symlinks, no user data roots, no Nintendo DS BIOS/firmware files, and no
Python bytecode.

`make xylem-source-archives LEAF_RELEASE_VERSION=1.0.0` writes the source
archives of a release to `build/release/sources/`: DSperate, Yabadabadoo,
YabaSanshiro, Flycastrophe, and the game recorder with the FFmpeg release inside
it. They have a `SHA256SUMS` of their own. Publish that folder in
[leaf-sources](https://github.com/Utility-Muffin-Research-Kitchen/leaf-sources),
in a release with the same tag as Leaf's, before you publish Leaf.
`Leaf-<version>-SOURCES.txt` names the commits and licences and links to each
archive. A copy of it goes to `build/release/xylem/`, because it belongs in
Leaf's own release too.

The first four come from the checkouts you built from. The recorder comes from
the commit `config/leaf-recorder.lock` pins, and its FFmpeg is downloaded when
the recorder's `build/src` doesn't have it.

If one archive can't be made, the command stops and writes none. YabaSanshiro's
package tells people to look for its archive in leaf-sources, so its archive
is only made when `Yabasanshiro-standalone` still has the package you built and
the source of that package. It's about 250 MB.

## Session (`xylem/leaf-xylem-session` and `xylem/env.sh`)

`xylem/leaf-xylem-session` supervises `jawakad` on the unit:

- Exports Leaf's runtime environment for the card and platform it runs from,
  including Wayland display settings, `/roms` as the second card slot, board
  screen size from `launcher/board`, and `TZDIR` fallback to bundled
  `launcher/zoneinfo` when the OS lacks `/usr/share/zoneinfo`.
- Syncs `leaf-bundled` and `leaf-recommended` shader namespaces into
  `.umrk/<platform>/retroarch/.config/retroarch/shaders` once per release while
  preserving user shader folders.
- Restarts `jawakad` after crashes; three crashes within 120 seconds stop the
  session.
- Passes `LEAF_XYLEM_READY_FILE` to `jawakad` so the boot hook knows when the
  launcher is ready.
- Serves Jawaka's power handoff (`UMRK_POWER_REQUEST_DIR`): stops `jawaka-ledd`,
  Weston, and PulseAudio, syncs, remounts persistent mounts read-only, and calls
  `busybox poweroff -f` or `busybox reboot -f`. If shutdown could not verify all
  writers stopped, it pauses until they exit or
  `touch /run/leaf-xylem/power-override` is created; if storage remount fails,
  it retries every 5 seconds or immediately on
  `touch /run/leaf-xylem/power-retry`.

`xylem/env.sh` is staged as `launcher/env.sh` so paks and hooks launched
directly get the same environment variables as those launched by `jawakad`.

On a unit, `/etc/init.d/leaf status|stop|start|off|on` controls the service.
Session logs live at `.userdata/<platform>/logs/leaf-xylem-session.log`;
power transition logs go to `/run/leaf-xylem/power.log` and the kernel log.

## Tests

Host policy, metadata, and shell syntax checks (no Docker or sibling repos
required; matches CI):

```sh
make policy-tests
```

Session handshake, ports runner, staging, and ZIP audit tests (requires Docker
and the `Jawaka` sibling checkout):

```sh
make xylem-session-test
```

To run the session tests against xylem's own BusyBox 1.37 rootfs too, import
the rootfs image and pass `XYLEM_TEST_IMAGES`:

```sh
make xylem-session-test XYLEM_TEST_IMAGES="busybox:1.36.1 leaf-xylem-rootfs:local"
```

Additional focused targets:

```sh
make pakrat-local-feed-test
make shader-bundle-release-policy-test   # requires retroarch-builds sibling
make shader-coverage-policy-test
make shader-global-scope-policy-test
make input-roster-policy-test
make log-safety-policy-test
make test-retroarch-metadata-contract
```

## RetroArch catalog and local Pak Rat feeds

Leaf owns the canonical RetroArch defaults and catalog tools in
`config/retroarch/mlp1/`, `scripts/system_folder_policy.json`,
`scripts/retroarch_generate_metadata.py`, `scripts/retroarch_catalog_audit.py`,
and `scripts/retroarch_validate_package.py`. `xylem/platform-defaults.py`
adapts these defaults for each board (`mlp1` and `rgdsplus`) at staging time.

To build a local Pak Rat feed under `build/pakrat-local/`:

```sh
python3 scripts/pakrat-local-feed.py \
  --app-dir ../Leaf-Itchio-Pak \
  --app-dir ../PortMaster-xylem
```

Use `--skip-build --artifact <app-id>=/path/to/<file>.zip` to test an exact
downloaded release ZIP without repackaging.

## Ownership and card layout

Leaf owns workspace orchestration, preflight, payload assembly, SSH staging,
and ZIP packaging. Sibling repos own their builds:

- `Jawaka`: launcher daemon and UI binaries
- `Catastrophe`: shared UI assets and fonts
- `retroarch-builds`: RetroArch binary, shaders, and menu assets
- `Cores-spruce`: libretro cores and `.info` files
- App and standalone emulator repos: `.pak` and emulator packages
- `xylem-toolchain`: cross-compile Docker image

Card layout under `/mnt/sdcard`:

```text
.system/leaf/platforms/<platform>/launcher/leaf-xylem-session
.system/leaf/platforms/<platform>/launcher/env.sh
.system/leaf/platforms/<platform>/launcher/board
.system/leaf/platforms/<platform>/launcher/bin/
.system/leaf/platforms/<platform>/bin/
.system/leaf/platforms/<platform>/cores/
.system/leaf/platforms/<platform>/info/
.system/leaf/platforms/<platform>/shaders/
.system/leaf/platforms/<platform>/assets/
.system/leaf/platforms/<platform>/emulators/
.umrk/<platform>/                 # launcher control state (library.db, ...)
.userdata/<platform>/logs/        # durable user/app data and logs
.userdata/shared/
Apps/<platform>/<Name>.pak/
Apps/shared/<Name>.pak/
Roms/ Images/ BIOS/ Saves/ States/ Cheats/ Themes/
```

Everything under `.system/leaf/platforms/<platform>` is release-managed.
Durable user data lives under `.umrk/`, `.userdata/`, and the root content
folders.
