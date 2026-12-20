#!/bin/sh
# stage-xylem.sh: build Leaf's launcher payload for xylem and copy
# it to the card of a unit over SSH, where the OS starts it. With --games, also
# what starting a game needs: RetroArch, cores, and a standalone emulator.
#
#   xylem/stage-xylem.sh [--platform mlp1|rgdsplus] [--games] [--bundled] [--portmaster]
#                        [--cores "LIST"|all] [--emulators "LIST"|all]
#                        [--pak DIR]...
#                        [--no-build] [--no-wait] [--assemble-only] [HOST]
#
# The platform is the board: mlp1 (the default), or rgdsplus for the RG DS Plus;
# xylem/boards has what differs. HOST defaults to Green Genes' unit of that board
# over the USB cable (10.61.0.1 for the MLP1, 10.60.0.1 for the RG DS Plus). The
# SSH key is LEAF_XYLEM_SSH_KEY, else GG_SSH_KEY, else ssh's own choice; there is
# no host-key pinning (xylem makes a new host key every boot, and the link is
# the cable).
#
# The payload, in Leaf's card layout under the card's games partition
# (/mnt/sdcard); no games. PLATFORM is the board's id:
#
#   .system/leaf/platforms/PLATFORM/launcher/leaf-xylem-session  the entry point
#   .system/leaf/platforms/PLATFORM/launcher/board   its board file
#   .system/leaf/platforms/PLATFORM/launcher/env.sh  the runtime path contract
#                                                 paks and hooks source
#                                                 (xylem/env.sh, the session's
#                                                 values, with the board's id)
#   .system/leaf/platforms/PLATFORM/launcher/bin/    jawakad and the others
#   .system/leaf/platforms/PLATFORM/launcher/res/    themes, icons, sounds,
#                                                 certs, fonts, Catastrophe's
#                                                 assets
#   .system/leaf/platforms/PLATFORM/launcher/zoneinfo/  the zone files of the
#                                                 Time Zone list, for an OS
#                                                 without tzdata (xylem/zoneinfo,
#                                                 xylem/make-zoneinfo.sh)
#   .system/leaf/platforms/PLATFORM/              defaults/ and manifest.json,
#                                                 compiled i18n, platform.d,
#                                                 then xylem/overlay over them
#                                                 (the Ports runner and the
#                                                 Leaf Gamepad's RetroArch
#                                                 autoconfig). The catalog
#                                                 (defaults/ and manifest.json) is
#                                                 Leaf's config/retroarch/mlp1:
#                                                 systems.json, cores.json,
#                                                 retroarch.cfg, arcade_names.txt
#                                                 and manifest.json.
#                                                 Every board runs platform-defaults.py,
#                                                 which drops SSHServer.pak from
#                                                 manifest.json, removes board-excluded
#                                                 cores and rewrites mlp1 ids to
#                                                 PLATFORM
#   .system/leaf/platforms/PLATFORM/licenses/     stage/licenses/
#   Themes/                                       the bundled user themes
#   Roms/ Images/ ... (empty)                     the public folders
#
# and with --games, under .system/leaf/platforms/PLATFORM/:
#
#   bin/retroarch, lib/retroarch                  retroarch-builds' MLP1 output,
#                                                 with its SDL beside it; also
#                                                 lib/ffmpeg if it links FFmpeg
#   cores/, info/                                 Cores-spruce's MLP1 output:
#                                                 CORES (--cores), by default
#                                                 snes9x and pcsx_rearmed
#   shaders/, assets/                             RetroArch's shaders and menu
#                                                 assets (retroarch-builds)
#   emulators/ppsspp                              PPSSPP-spruce's package built
#                                                 with MLP1_WAYLAND_WSI=ON
#
# and RetroArch's own menu as an app, Apps/shared/RetroArch.pak, which
# retroarch-builds packages (make package-platform PLATFORM=PLATFORM).
#
# and with --emulators, the emulators named (mupen64plus, flycast, dsperate,
# fun-drastic, yabasanshiro, yabadabadoo, or all of them): each standalone at
# .system/leaf/platforms/PLATFORM/emulators/NAME (MLP1_<NAME>_PACKAGE), and
# yabadabadoo (YABADABADOO_PACKAGE) merged into the platform folder. Their
# launch scripts draw as Wayland clients when the session says
# LEAF_DISPLAY_SERVER=wayland (umrk-workspace plans/xylem/standalone-emulators.md).
#
# plus each --pak DIR (a built .pak folder) at Apps/PLATFORM/. --portmaster,
# for lab staging, adds the prebuilt build/PLATFORM/package/PortMaster.pak
# from PORTMASTER_XYLEM_DIR (default XYLEM_PAKS_WORKSPACE/PortMaster-xylem);
# units get PortMaster from Pak Rat, so the zip refuses it, and sending
# refuses to replace a PortMaster.pak that Pak Rat installed.
# --bundled adds the paks a Leaf release bundles (stock's STAGE_APPS without
# ssh-server, which waits for the OS's own Dropbear): Central Scrutinizer, Thing-File, Fugazi and
# Joe's Calibrage, from their builds where scripts/app-package-policy.sh says
# (each repo's build/mlp1/package, under XYLEM_PAKS_WORKSPACE, by default the
# workspace). It builds none of them. The Catastrophe paks must be built against
# Catastrophe's main branch, whose raw button map for the Leaf Gamepad they
# need (without it SDL maps the pad by position, A and B swapped); the script
# refuses one built without it. A game's recording
# isn't staged: it encodes with Rockchip's MPP, which mainline doesn't have.
# The binaries in --games are built with the MLP1 (stock) toolchain, whose
# Cortex-A55 code every board here runs, and the script checks on the unit that
# the image's loader resolves each of them.
#
# No launcher/lib: the image has the libraries (SDL2_ttf, SDL2_image,
# libcurl over OpenSSL 3, SQLite with FTS5). The script checks the unit for
# them first and stops if one is missing.
#
# On the unit it stops if it's another board or a game runs, then stops Leaf (/etc/init.d/leaf stop,
# Green Genes' boot hook), replaces the launcher and the platform files it
# stages (never .userdata, .umrk, games or anything else on the card; cores and
# emulators it doesn't stage stay), then lets the hook start it again and
# waits for the launcher to come up (--no-wait: doesn't wait). On an image
# without the hook it says how to start the session by hand.
#
# Builds with the sibling checkouts (JAWAKA_DIR, CATASTROPHE_DIR; by default
# next to this repo, or under LEAF_WORKSPACE_DIR), in the xylem-toolchain image
# (TOOLCHAIN_IMAGE). The payload is assembled in build/stage/PLATFORM-xylem/package.
set -eu

build=1
wait=1
send=1
games=0
bundled=0
portmaster=0
emulators=
paks=
host=
PLATFORM=mlp1
while [ $# -gt 0 ]; do
	case $1 in
	--platform) PLATFORM=${2:?--platform needs a board}; shift ;;
	--games) games=1 ;;
	--bundled) bundled=1 ;;
	--portmaster) portmaster=1 ;;
	--cores) games=1; CORES=${2:?--cores needs a list}; shift ;;
	--emulators) emulators=${2:?--emulators needs a list}; shift ;;
	--pak) [ -f "${2:-}/pak.json" ] || { echo "stage-xylem: no pak.json in ${2:-}" >&2; exit 2; }
		paks="$paks$(cd "$2" && pwd)
"; shift ;;
	--no-build) build=0 ;;
	--no-wait) wait=0 ;;
	--assemble-only) send=0 ;;
	-h|--help) sed -n '2,/^set -eu/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'; exit 0 ;;
	-*) echo "stage-xylem: unknown option $1" >&2; exit 2 ;;
	*) host=$1 ;;
	esac
	shift
done
leaf=$(cd "$(dirname "$0")/.." && pwd)
board=$leaf/xylem/boards/$PLATFORM
case $PLATFORM in
""|*[!a-z0-9]*) board= ;;
esac
[ -f "$board" ] || { echo "stage-xylem: no board $PLATFORM (xylem/boards has $(ls "$leaf/xylem/boards" | tr '\n' ' '))" >&2; exit 2; }
# shellcheck disable=SC1090
. "$board"
host=${host:-${LEAF_XYLEM_HOST:-$LAB_HOST}}

workspace=${LEAF_WORKSPACE_DIR:-$(cd "$leaf/.." && pwd)}
JAWAKA_DIR=${JAWAKA_DIR:-$workspace/Jawaka}
CATASTROPHE_DIR=${CATASTROPHE_DIR:-$workspace/Catastrophe}
TOOLCHAIN_IMAGE=${TOOLCHAIN_IMAGE:-ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local}
CARD=/mnt/sdcard
# Jawaka's board build folder
JAWAKA_BUILD_DIR=${JAWAKA_XYLEM_BUILD_DIR:-$JAWAKA_DIR/build/$PLATFORM-xylem}

out=$leaf/build/stage/$PLATFORM-xylem
pkg=$out/package
platform_dir=$pkg/.system/leaf/platforms/$PLATFORM
launcher=$platform_dir/launcher
BINS="jawakad jawaka-launcher jawaka-menu jawaka-osd jawaka-platformctl jawaka-inhibitctl jawaka-retroarchctl jawaka-retroarch-runner jawaka-update-runner"
[ "$LED_RING" = 0 ] || BINS="$BINS jawaka-ledd"
# The program that draws on a second screen, only for a board that has one
[ "${SECOND_SCREEN:-0}" = 0 ] || BINS="$BINS jawaka-second-screen"
PUBLIC_DIRS="Roms Images Videos Apps BIOS Saves States Cheats Themes"
# --games
RETROARCH_BUILDS_DIR=${RETROARCH_BUILDS_DIR:-$workspace/retroarch-builds}
CORES_SPRUCE_DIR=${CORES_SPRUCE_DIR:-$workspace/Cores-spruce}
PPSSPP_SPRUCE_DIR=${PPSSPP_SPRUCE_DIR:-$workspace/PPSSPP-spruce}
PPSSPP_PACKAGE=${PPSSPP_PACKAGE:-$PPSSPP_SPRUCE_DIR/output/mlp1/ppsspp}
RA_OUT=$RETROARCH_BUILDS_DIR/output/mlp1
RA_APP=$RETROARCH_BUILDS_DIR/build/package/RetroArch.pak
CORES_OUT=$CORES_SPRUCE_DIR/output/mlp1
CORES=${CORES:-snes9x pcsx_rearmed}
# --bundled and --portmaster
PAKS_WORKSPACE=${XYLEM_PAKS_WORKSPACE:-$workspace}
PORTMASTER_XYLEM_DIR=${PORTMASTER_XYLEM_DIR:-$PAKS_WORKSPACE/PortMaster-xylem}
BUNDLED_APPS="CentralScrutinizer Thing-File Fugazi joes-calibrage"
BUNDLED_CATASTROPHE_APPS="CentralScrutinizer Fugazi joes-calibrage"
# --emulators: stage/common.mk's checkouts and each emulator's package dir
STANDALONE_EMULATORS="mupen64plus flycast dsperate fun-drastic yabasanshiro yabadabadoo"
MLP1_MUPEN64PLUS_PACKAGE=${MLP1_MUPEN64PLUS_PACKAGE:-${N64_STANDALONE_DIR:-$workspace/N64-standalone}/output/mlp1/mupen64plus}
MLP1_FLYCAST_PACKAGE=${MLP1_FLYCAST_PACKAGE:-${FLYCAST_STANDALONE_DIR:-$workspace/Flycast-standalone}/output/mlp1/flycast}
MLP1_DSPERATE_PACKAGE=${MLP1_DSPERATE_PACKAGE:-${DSPERATE_PAK_DIR:-$workspace/DSperate-pak}/output/xylem/dsperate}
MLP1_FUN_DRASTIC_PACKAGE=${MLP1_FUN_DRASTIC_PACKAGE:-${FUN_DRASTIC_STANDALONE_DIR:-$workspace/Fun-Drastic-standalone}/output/mlp1/fun-drastic}
MLP1_YABASANSHIRO_PACKAGE=${MLP1_YABASANSHIRO_PACKAGE:-${YABASANSHIRO_STANDALONE_DIR:-$workspace/Yabasanshiro-standalone}/output/mlp1/yabasanshiro}
YABADABADOO_PACKAGE=${YABADABADOO_PACKAGE:-${YABADABADOO_PAK_DIR:-$workspace/Yabadabadoo-pak}/output/xylem/yabadabadoo}
# What the image must have instead of launcher/lib
LIBS="libSDL2-2.0.so.0 libSDL2_ttf-2.0.so.0 libSDL2_image-2.0.so.0 libcurl.so.4 libssl.so.3 libcrypto.so.3 libsqlite3.so.0 libwayland-client.so.0"

say() { echo "stage-xylem: $*"; }
die() { echo "stage-xylem: $*" >&2; exit 1; }

validate_launch_policy() {
	python3 "$leaf/scripts/validate-input-roster-policy.py" "$1" > /dev/null ||
		die "$1 breaks the input roster policy (scripts/validate-input-roster-policy.py)"
	python3 "$leaf/scripts/validate-logsafe-wrappers.py" "$1" > /dev/null ||
		die "$1 has a wrapper that isn't log-safe (scripts/validate-logsafe-wrappers.py)"
}

[ "$emulators" != all ] || emulators=$STANDALONE_EMULATORS
if [ "$games" = 1 ] || [ -n "$emulators" ]; then
	LIBS="$LIBS libEGL.so.1 libGLESv2.so.2 libvulkan.so.1 libpulse.so.0 libasound.so.2 libfreetype.so.6 libwayland-egl.so.1 libwayland-cursor.so.0 libxkbcommon.so.0"
fi
if [ "$games" = 1 ]; then
	[ "$CORES" != all ] || CORES=$(cd "$CORES_OUT/cores" && ls ./*_libretro.so | sed -e 's#^\./##' -e 's/_libretro\.so$//')
fi
emulator_package() {
	case $1 in
	mupen64plus) echo "$MLP1_MUPEN64PLUS_PACKAGE" ;;
	flycast) echo "$MLP1_FLYCAST_PACKAGE" ;;
	dsperate) echo "$MLP1_DSPERATE_PACKAGE" ;;
	fun-drastic) echo "$MLP1_FUN_DRASTIC_PACKAGE" ;;
	yabasanshiro) echo "$MLP1_YABASANSHIRO_PACKAGE" ;;
	yabadabadoo) echo "$YABADABADOO_PACKAGE" ;;
	*) return 1 ;;
	esac
}
for e in $emulators; do
	d=$(emulator_package "$e") || die "no emulator $e (there are: $STANDALONE_EMULATORS)"
	case $e in
	dsperate)
		for req in launch.sh ra-account-v1 bin/dsperate bin/dsperate-notice; do
			[ -f "$d/$req" ] ||
				die "dsperate package at $d is missing $req: build it first, or name another with MLP1_DSPERATE_PACKAGE"
		done
		;;
	yabadabadoo)
		if [ -e "$d/runtime" ] || [ -e "$d/emulators/yabadabadoo/runtime" ]; then
			die "refusing yabadabadoo package at $d with a runtime folder: 32-bit libraries come from xylem"
		fi
		for req in \
			cores/yabadabadoo_libretro.so \
			info/yabadabadoo_libretro.info \
			emulators/yabadabadoo/retroarch.sh \
			emulators/yabadabadoo/bin/retroarch \
			emulators/yabadabadoo/defaults/pulse-client.conf; do
			[ -f "$d/$req" ] ||
				die "yabadabadoo package at $d is missing $req: build it first, or name another with YABADABADOO_PACKAGE"
		done
		;;
	*)
		if [ ! -f "$d/launch.sh" ]; then
			die "no $e package at $d: build it first (make package-mlp1 in its repo), or name another with MLP1_$(echo "$e" | tr 'a-z-' 'A-Z_')_PACKAGE"
		fi
		;;
	esac
done

for d in "$JAWAKA_DIR" "$CATASTROPHE_DIR"; do
	[ -d "$d" ] || die "no checkout at $d (set JAWAKA_DIR, CATASTROPHE_DIR)"
done
catalog=$leaf/config/retroarch/mlp1
for f in systems.json cores.json retroarch.cfg arcade_names.txt manifest.json; do
	[ -f "$catalog/$f" ] || die "missing $catalog/$f"
done
[ -f "$leaf/stage/licenses/CORES.md" ] || die "missing $leaf/stage/licenses/CORES.md"
[ -f "$JAWAKA_DIR/ports/$PLATFORM/Makefile" ] || die "$JAWAKA_DIR doesn't build for $PLATFORM: use Jawaka's main branch"

ssh_() {
	key=${LEAF_XYLEM_SSH_KEY:-${GG_SSH_KEY:-}}
	set -- -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no \
		-o LogLevel=ERROR -o BatchMode=yes -o ConnectTimeout=5 \
		-o ServerAliveInterval=5 -o ServerAliveCountMax=3 root@"$host" "$@"
	if [ -n "$key" ]; then
		ssh -i "$key" -o IdentitiesOnly=yes "$@"
	else
		ssh "$@"
	fi
}

# ── The unit first: reachable, the card mounted, the libraries there ────────
if [ "$send" = 1 ]; then
	say "checking $host"
	missing=$(ssh_ "mountpoint -q $CARD || echo card; for l in $LIBS; do [ -e /usr/lib/\$l ] || [ -e /lib/\$l ] || echo \$l; done; grep -q fts5 /usr/lib/libsqlite3.so.0 2>/dev/null || echo fts5") ||
		die "can't reach $host over SSH"
	unit=$(ssh_ 'XYLEM_BOARD=; GG_BOARD=; if [ -f /etc/xylem/board ]; then . /etc/xylem/board; echo "$XYLEM_BOARD"; elif [ -f /etc/gg/board ]; then . /etc/gg/board; echo "$GG_BOARD"; fi')
	[ -z "$unit" ] || [ "$unit" = "$PLATFORM" ] || die "$host is a $unit, not a $PLATFORM: see --platform"
	case $missing in
	"") ;;
	card*) die "$host has nothing mounted at $CARD (xylem's games partition)" ;;
	*) die "$host's image lacks $(echo $missing | tr '\n' ' '): flash a newer image" ;;
	esac
	# Never under someone's game: Leaf's stop would end it. Yabadabadoo's
	# 32-bit RetroArch runs via ld-linux-armhf.so.3 --argv0 retroarch, so
	# BusyBox pidof sees only ld-linux-armhf.so.3; inspect /proc/*/cmdline.
	running=$(ssh_ '
		pids=$(pidof retroarch PPSSPPSDL flycast dsperate drastic64 mupen64plus yabasanshiro 2>/dev/null || true)
		nl="
"
		for c in /proc/[0-9]*/cmdline; do
			[ -r "$c" ] || continue
			args=$(tr "\0" "\n" < "$c" 2>/dev/null) || continue
			a0=${args%%"$nl"*}
			case $a0 in
			*ld-linux-armhf.so.3)
				case "$nl$args$nl" in
				*"${nl}retroarch${nl}"*|*"/retroarch${nl}"*)
					p=${c#/proc/}; pids="$pids ${p%/cmdline}"
					;;
				esac
				;;
			esac
		done
		echo $pids
	')
	[ -z "$running" ] || die "a game runs on $host (pid $running): quit it first"
	# --portmaster is lab staging: a PortMaster.pak that Pak Rat installed
	# stays Pak Rat's, as scripts/adb-stage-app-package.sh keeps it
	if [ "$portmaster" = 1 ]; then
		owner=$(ssh_ "db=$CARD/.umrk/$PLATFORM/library.db; [ -f \$db ] || exit 0
			command -v sqlite3 > /dev/null || { echo '?'; exit 0; }
			sqlite3 \$db \"SELECT store_id FROM pakrat_installs WHERE install_path = '$PLATFORM/PortMaster.pak';\"") ||
			die "can't read Pak Rat's installs on $host"
		case $owner in
		"") ;;
		"?") die "$host has a library but no sqlite3 to tell whether Pak Rat owns Apps/$PLATFORM/PortMaster.pak" ;;
		*) die "refusing to overwrite Pak Rat-owned package $owner at Apps/$PLATFORM/PortMaster.pak; uninstall it in Pak Rat before using --portmaster" ;;
		esac
	fi
fi

# ── Bundled paks ────────────────────────────────────────────────────────────
if [ "$bundled" = 1 ]; then
	for app in $BUNDLED_APPS; do
		dir=$(bash -c '. "$1" && leaf_app_policy "$2" "$3" "$4" && printf "%s\n" "$package_dir"' \
			sh "$leaf/scripts/app-package-policy.sh" "$app" "$PAKS_WORKSPACE" "$PLATFORM") ||
			die "no package policy for $app"
		[ -f "$dir/pak.json" ] ||
			die "no build of $app at $dir (make -C $PAKS_WORKSPACE/$app package-platform PLATFORM=$PLATFORM, against Catastrophe main)"
		case " $BUNDLED_CATASTROPHE_APPS " in
		*" $app "*)
			grep -q -a 'Leaf Gamepad' "$dir"/bin/* 2> /dev/null ||
				die "$app at $dir was built without the Leaf Gamepad's raw map: build it against Catastrophe's main branch"
			;;
		esac
		paks="$paks$dir
"
	done
fi
if [ "$portmaster" = 1 ]; then
	dir=$PORTMASTER_XYLEM_DIR/build/$PLATFORM/package/PortMaster.pak
	[ -f "$dir/pak.json" ] && [ -f "$dir/launch-port.sh" ] ||
		die "no PortMaster.pak with pak.json and launch-port.sh at $dir: build it for $PLATFORM first"
	# Its settings app draws with Catastrophe, like the bundled paks
	grep -q -a 'Leaf Gamepad' "$dir/bin/portmaster-settings" 2> /dev/null ||
		die "PortMaster.pak at $dir was built without the Leaf Gamepad's raw map: build it against Catastrophe's main branch"
	validate_launch_policy "$dir"
	paks="$paks$dir
"
fi

# ── Build ───────────────────────────────────────────────────────────────────
if [ "$build" = 1 ]; then
	say "building Jawaka ($PLATFORM) in $JAWAKA_DIR"
	make -C "$JAWAKA_DIR" "$PLATFORM" \
		WORKSPACE_ROOT="$workspace" \
		CATASTROPHE_DIR="$CATASTROPHE_DIR" \
		MLP1_TOOLCHAIN_IMAGE="$TOOLCHAIN_IMAGE"
	make -C "$CATASTROPHE_DIR" assets
fi
for b in $BINS; do
	[ -f "$JAWAKA_BUILD_DIR/bin/$b" ] || die "missing $JAWAKA_BUILD_DIR/bin/$b (build without --no-build)"
done
for s in 1 2 3 4; do
	[ -f "$CATASTROPHE_DIR/res/assets/assets@${s}x.png" ] || die "missing Catastrophe's generated assets (make -C $CATASTROPHE_DIR assets)"
done

# ── Assemble ────────────────────────────────────────────────────────────────
say "assembling $pkg"
rm -rf "$pkg"
mkdir -p "$launcher/bin" "$launcher/res"
for b in $BINS; do
	cp -f "$JAWAKA_BUILD_DIR/bin/$b" "$launcher/bin/$b"
done
chmod 755 "$launcher/bin/"*
[ ! -f "$JAWAKA_BUILD_DIR/build-manifest.json" ] || cp -f "$JAWAKA_BUILD_DIR/build-manifest.json" "$launcher/"
for r in themes system_icons ui grid_wordmarks sounds; do
	[ ! -d "$JAWAKA_DIR/res/$r" ] || cp -Rf "$JAWAKA_DIR/res/$r" "$launcher/res/"
done
if [ -f "$JAWAKA_DIR/res/certs/cacert.pem" ]; then
	mkdir -p "$launcher/res/certs"
	cp -f "$JAWAKA_DIR/res/certs/cacert.pem" "$launcher/res/certs/"
fi
cp -Rf "$CATASTROPHE_DIR/res/fonts" "$launcher/res/"
cp -f "$CATASTROPHE_DIR/res/font.ttf" "$launcher/res/font.ttf"
cp -Rf "$CATASTROPHE_DIR/res/assets" "$launcher/res/assets"
# Leaf's shared defaults and manifest from config/retroarch/mlp1.
mkdir -p "$platform_dir/defaults"
for f in systems.json cores.json retroarch.cfg arcade_names.txt; do
	cp -f "$catalog/$f" "$platform_dir/defaults/$f"
done
cp -f "$catalog/manifest.json" "$platform_dir/manifest.json"
mkdir -p "$platform_dir/licenses"
cp -Rf "$leaf/stage/licenses/." "$platform_dir/licenses/"
# Compiled UI translations, as stage/mlp1.mk does: a table with no reviewed
# entries isn't shipped
mkdir -p "$platform_dir/i18n"
for po in "$JAWAKA_DIR"/i18n/*.po; do
	[ -f "$po" ] || continue
	code=$(basename "$po" .po)
	python3 "$JAWAKA_DIR/tools/i18n-compile.py" "$po" -o "$platform_dir/i18n/$code.jwi" > /dev/null
	[ "$(wc -c < "$platform_dir/i18n/$code.jwi")" -gt 25 ] || rm -f "$platform_dir/i18n/$code.jwi"
done
mkdir -p "$platform_dir/platform.d"
if [ -d "$JAWAKA_DIR/platform/$PLATFORM/platform.d" ]; then
	cp -Rf "$JAWAKA_DIR/platform/$PLATFORM/platform.d/." "$platform_dir/platform.d/"
fi
find "$platform_dir/platform.d" -type f -exec chmod 755 {} +
# What xylem needs on top of the stock defaults, or in place of them
cp -Rf "$leaf/xylem/overlay/." "$platform_dir/"
# RetroArch's menu assets: stock's staging copies them into RetroArch's own
# folder under .umrk, which this leaves alone, so its default points at the
# payload's
printf '\nassets_directory = "%s"\n' "$CARD/.system/leaf/platforms/$PLATFORM/assets" >> "$platform_dir/defaults/retroarch.cfg"

# ── Games ───────────────────────────────────────────────────────────────────
# stage/mlp1.mk's own sources, checks and layout (its targets build for stock
# and stage over ADB, so the copying is here)
if [ "$games" = 1 ]; then
	[ -f "$RA_OUT/bin/retroarch" ] || die "no RetroArch in $RA_OUT (make stage-retroarch builds it)"
	[ -f "$RA_APP/pak.json" ] && [ -f "$RA_APP/launch.sh" ] ||
		die "no RetroArch.pak at $RA_APP (make -C $RETROARCH_BUILDS_DIR package-platform PLATFORM=$PLATFORM)"
	# One from before xylem takes every card at /mnt/sdcard for an MLP1's
	grep -q '/etc/xylem/board' "$RA_APP/launch.sh" ||
		die "RetroArch.pak at $RA_APP is an old build that takes every board for an MLP1: package it again"
	mkdir -p "$pkg/Apps/shared"
	cp -Rf "$RA_APP" "$pkg/Apps/shared/"
	python3 "$leaf/scripts/validate-mlp1-retroarch-build.py" \
		--binary "$RA_OUT/bin/retroarch" --manifest "$RA_OUT/build-manifest.json" \
		--expected-patch-set "$(grep -v '^#' "$leaf/config/mlp1-retroarch-patch-set.txt" | grep -v '^$' | head -1)" \
		--retroarch-builds-dir "$RETROARCH_BUILDS_DIR" > /dev/null || die "refusing to stage an unverified RetroArch"
	mkdir -p "$platform_dir/bin" "$platform_dir/lib/retroarch" \
		"$platform_dir/cores" "$platform_dir/info" "$platform_dir/shaders" "$platform_dir/assets"
	cp -f "$RA_OUT/bin/retroarch" "$platform_dir/bin/retroarch"
	cp -f "$RA_OUT/build-manifest.json" "$platform_dir/bin/retroarch.build-manifest.json"
	cp -f "$RA_OUT/lib/retroarch/libSDL2-2.0.so.0" "$platform_dir/lib/retroarch/"
	# A RetroArch built with recording links FFmpeg and needs it to start; the
	# ffmpeg program, the recording preset and its script stay out (no MPP on
	# mainline). One built without it needs nothing here.
	if grep -q -a 'libavcodec\.so' "$RA_OUT/bin/retroarch"; then
		mkdir -p "$platform_dir/lib/ffmpeg"
		cp -f "$RA_OUT"/ffmpeg/flat/*.so.* "$platform_dir/lib/ffmpeg/"
	fi
	# The cores' hashes against Cores-spruce's build report, as for stock
	manifest=$(python3 "$CORES_SPRUCE_DIR/scripts/mlp1-core-report.py" manifest \
		--report "$CORES_OUT/build-report.json" --cores-dir "$CORES_OUT/cores") ||
		die "Cores-spruce's build report doesn't verify"
	for c in $CORES; do
		echo "$manifest" | grep -q "^$c	" || die "no core $c in $CORES_OUT's build report"
		cp -f "$CORES_OUT/cores/${c}_libretro.so" "$platform_dir/cores/"
		cp -f "$CORES_OUT/info/${c}_libretro.info" "$platform_dir/info/"
	done
	chmod 755 "$platform_dir/bin/retroarch" "$platform_dir/lib/"*/*.so* "$platform_dir/cores/"*.so
	python3 "$RETROARCH_BUILDS_DIR/scripts/mlp1_shader_bundle.py" validate --output "$RA_OUT/shaders" > /dev/null
	cp -Rf "$RA_OUT/shaders/." "$platform_dir/shaders/"
	python3 "$RETROARCH_BUILDS_DIR/scripts/mlp1_asset_bundle.py" validate --output "$RA_OUT/assets" > /dev/null
	cp -Rf "$RA_OUT/assets/." "$platform_dir/assets/"
	if [ -f "$PPSSPP_PACKAGE/manifest.json" ]; then
		grep -q '"vulkan-wayland"' "$PPSSPP_PACKAGE/manifest.json" ||
			die "$PPSSPP_PACKAGE is stock's PPSSPP: package it with MLP1_WAYLAND_WSI=ON (PPSSPP_PACKAGE)"
		mkdir -p "$platform_dir/emulators"
		cp -Rf "$PPSSPP_PACKAGE" "$platform_dir/emulators/ppsspp"
	else
		say "no PPSSPP package at $PPSSPP_PACKAGE: left out"
	fi
fi
if [ -n "$emulators" ]; then
	mkdir -p "$platform_dir/emulators"
	for e in $emulators; do
		d=$(emulator_package "$e")
		case $e in
		yabadabadoo)
			cp -Rf "$d/." "$platform_dir/"
			chmod 755 "$platform_dir/cores/yabadabadoo_libretro.so" \
				"$platform_dir/emulators/yabadabadoo/retroarch.sh" \
				"$platform_dir/emulators/yabadabadoo/bin/retroarch"
			;;
		*)
			# One that drives KMS itself on stock has to know the Wayland path
			! grep -q kmsdrm "$d/launch.sh" || grep -q LEAF_DISPLAY_SERVER "$d/launch.sh" ||
				say "warning: $e's launch.sh drives KMS and predates the Wayland path (LEAF_DISPLAY_SERVER): it won't draw on xylem"
			cp -Rf "$d" "$platform_dir/emulators/$e"
			;;
		esac
	done
fi
for d in $PUBLIC_DIRS; do mkdir -p "$pkg/$d"; done
[ ! -d "$JAWAKA_DIR/res/user_themes" ] || cp -Rf "$JAWAKA_DIR/res/user_themes/." "$pkg/Themes/"
echo "$paks" | while read -r d; do
	[ -n "$d" ] || continue
	mkdir -p "$pkg/Apps/$PLATFORM"
	cp -Rf "$d" "$pkg/Apps/$PLATFORM/"
done
if [ "$bundled" = 1 ]; then
	python3 "$leaf/xylem/platform-defaults.py" "$PLATFORM" "$platform_dir" ||
		die "could not make the MLP1's defaults $PLATFORM's"
else
	python3 "$leaf/xylem/platform-defaults.py" --no-bundled "$PLATFORM" "$platform_dir" ||
		die "could not make the MLP1's defaults $PLATFORM's"
fi
if [ "$games" = 1 ] || [ -n "$emulators" ]; then
	python3 - "$platform_dir/defaults/cores.json" "$platform_dir/licenses/CORES.md" << 'EOF' || die "staged CORES.md is missing packaged core license entries"
import json, re, sys
from pathlib import Path

cores_path, cores_md_path = Path(sys.argv[1]), Path(sys.argv[2])
cores_doc = json.loads(cores_path.read_text(encoding="utf-8"))
md_text = cores_md_path.read_text(encoding="utf-8")
listed = set()
for line in md_text.splitlines():
    match = re.match(r"^\|\s*([a-z0-9_]+)(?:\s+\([^)]*\))?\s*\|", line)
    if match:
        listed.add(match.group(1))
missing = [
    row["id"]
    for row in cores_doc.get("cores", [])
    if isinstance(row, dict)
    and row.get("status") == "packaged"
    and row.get("id")
    and row["id"] not in listed
]
if missing:
    for cid in missing:
        print(f"stage-xylem: packaged core {cid} is not named in CORES.md", file=sys.stderr)
    sys.exit(1)
EOF
fi
cp -f "$leaf/xylem/leaf-xylem-session" "$launcher/leaf-xylem-session"
cp -f "$board" "$launcher/board"
sed "s/@PLATFORM@/$PLATFORM/" "$leaf/xylem/env.sh" > "$launcher/env.sh"
chmod 755 "$launcher/leaf-xylem-session"
chmod 644 "$launcher/env.sh"
# The zone files TZDIR points at when the OS has no tzdata (the session and
# env.sh decide): every zone Jawaka's Time Zone list offers, or a zone would
# quietly read as UTC
[ -f "$leaf/xylem/zoneinfo/SOURCE" ] || die "no xylem/zoneinfo: run xylem/make-zoneinfo.sh"
rm -rf "$launcher/zoneinfo"
cp -R "$leaf/xylem/zoneinfo" "$launcher/zoneinfo"
if zones=$(sh "$leaf/xylem/zoneinfo-list.sh" "$JAWAKA_DIR/internal/settings/timezones.c" 2>/dev/null); then
	for z in $zones; do
		[ -f "$launcher/zoneinfo/$z" ] ||
			die "xylem/zoneinfo has no $z, which Jawaka's Time Zone list offers: run xylem/make-zoneinfo.sh"
	done
fi
validate_launch_policy "$platform_dir"
{
	echo "Leaf's launcher for xylem ($PLATFORM), staged $(date -u +%Y-%m-%dT%H:%MZ)"
	echo "leaf $(git -C "$leaf" rev-parse --short HEAD 2>/dev/null || echo unknown)"
	echo "jawaka $(git -C "$JAWAKA_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
	echo "catastrophe $(git -C "$CATASTROPHE_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
	if [ "$games" = 1 ]; then
		echo "retroarch-builds $(git -C "$RETROARCH_BUILDS_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
		echo "cores: $(echo $CORES)"
	fi
	[ -z "$emulators" ] || echo "emulators: $(echo $emulators)"
} > "$launcher/README.txt"
size=$(du -sk "$pkg" | cut -f1)
files=$(find "$pkg" -type f | wc -l | tr -d ' ')
say "payload: $files files, $((size / 1024)) MiB"
[ "$send" = 1 ] || exit 0

# ── Send ────────────────────────────────────────────────────────────────────
# Leaf stopped first: its binaries and this session run from the card, and
# a file replaced under a running one would keep the card from closing at
# power-off. The hook holds it stopped until `leaf start`.
hook=$(ssh_ '[ -x /etc/init.d/leaf ] && echo yes || echo no')
rel=.system/leaf/platforms/$PLATFORM
if [ "$hook" = yes ]; then
	say "stopping Leaf on $host"
	ssh_ /etc/init.d/leaf stop
else
	ssh_ "[ ! -f $CARD/$rel/launcher/leaf-xylem-session ] || sh $CARD/$rel/launcher/leaf-xylem-session stop" || true
fi
# Replaced: the launcher, what this stages into the platform folder, and the
# paks it stages. The rest of the card (saves, the library, user themes) stays
# as it is, and so do cores, emulators and libraries this doesn't stage.
stale="$rel/launcher"
for f in "$platform_dir"/*; do
	case ${f##*/} in
	cores|info) ;; # replaced file by file
	emulators|lib) for g in "$f"/*; do stale="$stale $rel/${f##*/}/${g##*/}"; done ;;
	*) stale="$stale $rel/${f##*/}" ;;
	esac
done
# A pak's folder name can hold spaces and quotes (Joe's Calibrage.pak), and
# the list goes through the unit's shell, so each one is quoted for it
for f in "$pkg/Apps/$PLATFORM"/*.pak; do
	[ ! -d "$f" ] || stale="$stale '$(printf '%s' "Apps/$PLATFORM/${f##*/}" | sed "s/'/'\\\\''/g")'"
done
[ ! -d "$pkg/Apps/shared/RetroArch.pak" ] || stale="$stale Apps/shared/RetroArch.pak"
say "copying to $host:$CARD"
t0=$(date +%s)
# Owned by root, as everything on the card is (exFAT keeps no owners), and
# without macOS's ._ files
COPYFILE_DISABLE=1 tar -C "$pkg" --uid 0 --gid 0 -cf - . |
	ssh_ "cd $CARD && rm -rf $stale && tar -xof - && sync"
say "copied in $(($(date +%s) - t0)) s"
# Dispatch ELF binaries by EI_CLASS (byte 5): 1 = 32-bit armhf, 2 = 64-bit aarch64.
elf_check_fn='check_elf() {
	_f="$1"; _lp="$2"
	[ -f "$_f" ] || return 0
	_hdr=$(dd if="$_f" bs=5 count=1 2>/dev/null | od -An -tx1 | tr -d " \t\n")
	case "$_hdr" in
	7[fF]454[cC]4601)
		if [ ! -x /lib/ld-linux-armhf.so.3 ]; then
			echo "$_f: /lib/ld-linux-armhf.so.3 not found"
			return 0
		fi
		/lib/ld-linux-armhf.so.3 --library-path /usr/lib32 --list "./$_f" 2>&1 | grep "not found" | sed "s#^[[:space:]]*#$_f: #"
		;;
	7[fF]454[cC]4602)
		if [ -n "$_lp" ] && [ -d "$_lp" ]; then
			LD_LIBRARY_PATH="$_lp" /lib/ld-linux-aarch64.so.1 --list "./$_f" 2>&1 | grep "not found" | sed "s#^[[:space:]]*#$_f: #"
		else
			/lib/ld-linux-aarch64.so.1 --list "./$_f" 2>&1 | grep "not found" | sed "s#^[[:space:]]*#$_f: #"
		fi
		;;
	esac
}'
if [ "$games" = 1 ]; then
	# What the image's loader can't resolve, with the GPU driver this boot runs
	bad=$(ssh_ "$elf_check_fn"'
		cd "'"$CARD/$rel"'" && for f in bin/retroarch cores/*_libretro.so emulators/*/bin/PPSSPPSDL emulators/yabadabadoo/bin/retroarch; do
			check_elf "$f" ""
		done; true')
	if [ -n "$bad" ]; then
		say "these won't start on $host's image:"
		echo "$bad" | sed 's/^/  /'
	fi
fi
if [ -n "$emulators" ]; then
	# The same for the emulators, each with its own lib/ first for 64-bit standalones
	bad=$(ssh_ "$elf_check_fn"'
		cd "'"$CARD/$rel"'" && for e in '"$emulators"'; do
			for f in emulators/$e/bin/* emulators/$e/lib/*.so*; do
				check_elf "$f" "emulators/$e/lib"
			done
			if [ "$e" = yabadabadoo ]; then
				check_elf cores/yabadabadoo_libretro.so ""
			fi
		done; true')
	if [ -n "$bad" ]; then
		say "these emulator files won't load on $host's image:"
		echo "$bad" | sed 's/^/  /'
	fi
fi
if [ "$hook" != yes ]; then
	say "this image has no Leaf boot hook; start the session by hand:"
	say "  setsid sh $CARD/$rel/launcher/leaf-xylem-session </dev/null >/dev/null 2>&1 &"
	exit 0
fi
ssh_ /etc/init.d/leaf start > /dev/null
[ "$wait" = 1 ] || { say "Leaf starts within a few seconds"; exit 0; }
say "waiting for the launcher"
i=0
while [ $i -lt 60 ]; do
	if ssh_ '/etc/init.d/leaf status' 2> /dev/null | grep -q 'launcher up'; then
		say "the launcher is up"
		exit 0
	fi
	sleep 1
	i=$((i + 1))
done
die "no launcher after 60 s: see /etc/init.d/leaf status and $CARD/.userdata/$PLATFORM/logs on $host"
