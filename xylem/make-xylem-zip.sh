#!/bin/sh
# make-xylem-zip.sh: package Leaf for xylem as one zip for a unit's LEAF drive.
# At the next boot the OS installer (/etc/init.d/leaf) unpacks it.
#
#   xylem/make-xylem-zip.sh [--platform mlp1|rgdsplus] [stage-xylem options]
#
# The zip holds the tree `make xylem-stage` puts on the card, built and
# assembled by stage-xylem.sh --assemble-only with the options given (the
# Makefile's xylem-zip passes --games --bundled --cores all --emulators all;
# it refuses --portmaster because PortMaster reaches units through Pak Rat),
# plus:
#
#   .system/leaf/platforms/PLATFORM/launcher/xylem-release
#
# The OS installer reads xylem-release first: version= (shown on screen),
# build= (seconds since 1970, UTC; a higher build replaces an older install),
# platform= (target board), and min_xylem_version= (oldest xylem this Leaf
# runs on; an older OS leaves the zip untouched). It lives in launcher/, which
# make xylem-stage replaces, so a card staged over SSH afterwards accepts any
# zip.
#
# min_xylem_version comes from xylem/min-xylem-version, one line of dot-joined
# numbers matching xylem's VERSION_ID. LEAF_MIN_XYLEM_VERSION overrides it for
# one build; an empty file omits min_xylem_version so any xylem accepts it.
#
# Out: build/release/xylem/Leaf-VERSION-xylem-PLATFORM.zip, SHA256SUMS, and
# (for release versions without '+') leaf-xylem-update.json and
# leaf-update.json.
# VERSION is LEAF_RELEASE_VERSION, else the newest vX.Y.Z tag this commit
# contains with the date and short commit appended:
# 0.14.0+xylem.20261210.gabc1234. It must start with X.Y.Z because the
# installer writes it into release.json for Pak Rat and min_leaf_version
# checks. With no release tag in history, pass LEAF_RELEASE_VERSION.
#
#   xylem/make-xylem-zip.sh --print-version   prints the version and stops
#
# Before zipping, the assembled payload is audited for Pak Rat ownership,
# staged path cores, shader coverage and core payload integrity (with
# --cores all), global shader scope compatibility (with --bundled), and board
# build flags. With --games it must hold the game recorder that
# config/leaf-recorder.lock pins, with its licence files. The finished zip must use plain deflate with no zip64 (under
# 65,535 entries and 4 GiB, for BusyBox unzip), and contain no user data roots,
# Nintendo DS BIOS files, Python bytecode, or symlinks.
#
# TOOLCHAIN_IMAGE must be a full image ID (sha256:...) of an xylem-toolchain
# image (UMRK_TARGET_OS=xylem).
set -eu

leaf=$(cd "$(dirname "$0")/.." && pwd)
workspace=${LEAF_WORKSPACE_DIR:-$(cd "$leaf/.." && pwd)}
JAWAKA_DIR=${JAWAKA_DIR:-$workspace/Jawaka}
CORES_SPRUCE_DIR=${CORES_SPRUCE_DIR:-$workspace/Cores-spruce}
PLATFORM=mlp1
print_version=0
games=0
bundled=0
cores=
emulators=
prev=
for a in "$@"; do
	case $prev in
	--platform) PLATFORM=$a; prev=; continue ;;
	--emulators) emulators=$a; prev=; continue ;;
	--cores) cores=$a; prev=; continue ;;
	--pak) prev=; continue ;;
	esac
	case $a in
	--platform|--emulators|--cores|--pak)
		prev=$a
		[ "$a" != --cores ] || games=1
		;;
	--games) games=1 ;;
	--bundled) bundled=1 ;;
	--print-version) print_version=1 ;;
	--portmaster)
		echo "make-xylem-zip: --portmaster is for SSH staging: PortMaster reaches units through Pak Rat (org.umrk.portmaster-xylem)" >&2
		exit 2
		;;
	esac
done
[ "$emulators" != all ] || emulators="mupen64plus flycast dsperate fun-drastic yabasanshiro yabadabadoo"
case $PLATFORM in
""|*[!a-z0-9]*) echo "make-xylem-zip: bad platform '$PLATFORM'" >&2; exit 2 ;;
esac

die() { echo "make-xylem-zip: $*" >&2; exit 1; }
say() { echo "make-xylem-zip: $*"; }

if [ -n "${LEAF_RELEASE_VERSION:-}" ]; then
	version=$LEAF_RELEASE_VERSION
else
	tag=$(git -C "$leaf" describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' HEAD 2> /dev/null) ||
		die "no Leaf release tag (vX.Y.Z) in this commit's history: pass LEAF_RELEASE_VERSION=X.Y.Z..."
	base=$(echo "$tag" | sed -n 's/^v\([0-9]\{1,4\}\.[0-9]\{1,4\}\.[0-9]\{1,4\}\).*$/\1/p')
	[ -n "$base" ] || die "can't read X.Y.Z from the release tag $tag: pass LEAF_RELEASE_VERSION"
	sha=$(git -C "$leaf" rev-parse --short HEAD)
	version=$base+xylem.$(date -u +%Y%m%d).g$sha
fi
case $version in
""|.*|*[!A-Za-z0-9._+-]*) die "LEAF_RELEASE_VERSION '$version' isn't safe in a file name" ;;
esac
# What release.json's readers parse: X.Y.Z, then nothing, or anything that
# starts with neither a digit nor a dot (-beta.1, +xylem...).
echo "$version" | grep -Eq '^v?[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}([^0-9.].*)?$' ||
	die "version '$version' doesn't start with X.Y.Z: Pak Rat and the paks' min_leaf_version checks would refuse it (pass LEAF_RELEASE_VERSION=X.Y.Z...)"
if [ "$print_version" = 1 ]; then
	echo "$version"
	exit 0
fi

min_xylem=${LEAF_MIN_XYLEM_VERSION:-$(cat "$leaf/xylem/min-xylem-version")} ||
	die "no xylem/min-xylem-version (the oldest xylem this Leaf runs on)"
[ -z "$min_xylem" ] || echo "$min_xylem" | grep -Eqx '[0-9]+(\.[0-9]+)*' ||
	die "min_xylem_version '$min_xylem' (xylem/min-xylem-version, or LEAF_MIN_XYLEM_VERSION) isn't numbers joined by dots"

TOOLCHAIN_IMAGE=${TOOLCHAIN_IMAGE:-}
case $TOOLCHAIN_IMAGE in
sha256:????????????????????????????????????????????????????????????????) ;;
*) die "TOOLCHAIN_IMAGE must be the toolchain's image ID (sha256:...), not '${TOOLCHAIN_IMAGE}'" ;;
esac
target_os=$(docker image inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$TOOLCHAIN_IMAGE" 2> /dev/null) ||
	die "no toolchain image $TOOLCHAIN_IMAGE in this Docker: pull xylem-toolchain and pass its image ID"
echo "$target_os" | grep -qx 'UMRK_TARGET_OS=xylem' ||
	die "$TOOLCHAIN_IMAGE isn't an xylem-toolchain image (no UMRK_TARGET_OS=xylem)"
command -v zip > /dev/null || die "zip not found"

out=$leaf/build/release/xylem
pkg=$leaf/build/stage/$PLATFORM-xylem/package
platform_dir=$pkg/.system/leaf/platforms/$PLATFORM
zip=$out/Leaf-$version-xylem-$PLATFORM.zip
release=.system/leaf/platforms/$PLATFORM/launcher/xylem-release

TOOLCHAIN_IMAGE=$TOOLCHAIN_IMAGE sh "$leaf/xylem/stage-xylem.sh" --assemble-only "$@"
[ -f "$platform_dir/launcher/leaf-xylem-session" ] ||
	die "stage-xylem.sh left no payload in $pkg"

{
	echo "# Leaf for xylem: what the OS's installer reads (xylem/make-xylem-zip.sh)"
	echo "version=$version"
	echo "build=$(date +%s)"
	echo "platform=$PLATFORM"
	[ -z "$min_xylem" ] || echo "min_xylem_version=$min_xylem"
	echo "toolchain=$TOOLCHAIN_IMAGE"
} > "$pkg/$release"

audit_payload() {
	pakrat_names=$(bash -c '. "$1" && leaf_pakrat_owned_package_names' sh "$leaf/scripts/app-package-policy.sh") ||
		die "cannot read Pak Rat package names from scripts/app-package-policy.sh"
	(
		old_ifs=$IFS
		IFS='
'
		# shellcheck disable=SC2086
		set -- $pakrat_names
		IFS=$old_ifs
		python3 "$leaf/scripts/audit-pakrat-owned-apps.py" --platform "$PLATFORM" "$pkg" "$@"
	) || die "Pak Rat ownership audit refused $pkg"

	python3 - "$platform_dir" "$games" "$emulators" << 'EOF' || die "packaged path-core check refused $pkg"
import json, sys
from pathlib import Path, PurePosixPath

platform_dir = Path(sys.argv[1])
games_asked = sys.argv[2] == "1"
requested_emulators = set(sys.argv[3].split())
known_emulators = {
    "mupen64plus",
    "flycast",
    "dsperate",
    "fun-drastic",
    "yabasanshiro",
    "yabadabadoo",
}
cores_path = platform_dir / "defaults" / "cores.json"
if not cores_path.is_file():
    print(f"error: missing {cores_path}", file=sys.stderr)
    sys.exit(1)
doc = json.loads(cores_path.read_text(encoding="utf-8"))
entries = doc if isinstance(doc, list) else doc.get("cores", [])
if not isinstance(entries, list):
    print(f"error: {cores_path}: cores must be a list", file=sys.stderr)
    sys.exit(1)
missing = []
for row in entries:
    if not isinstance(row, dict):
        continue
    if row.get("type") != "path" or row.get("status") != "packaged":
        continue
    rel = row.get("path")
    if not isinstance(rel, str) or not rel:
        continue
    posix = PurePosixPath(rel)
    if posix.is_absolute() or ".." in posix.parts:
        missing.append(f"{row.get('id') or rel} (unsafe path: {rel})")
        continue
    if len(posix.parts) >= 2 and posix.parts[0] == "emulators":
        emu = posix.parts[1]
        if emu == "ports":
            required = True
        elif emu == "ppsspp":
            required = games_asked
        elif emu in known_emulators:
            required = emu in requested_emulators
        else:
            required = games_asked or bool(requested_emulators)
    else:
        required = True
    if not required:
        continue
    target = platform_dir.joinpath(*posix.parts)
    if not target.is_file():
        missing.append(f"{row.get('id') or rel} ({rel})")
if missing:
    print(
        "error: packaged path cores are missing staged files: "
        + ", ".join(missing),
        file=sys.stderr,
    )
    sys.exit(1)
EOF

	if [ "$cores" = all ]; then
		python3 "$leaf/scripts/validate-shader-coverage.py" \
			--platform-dir "$platform_dir" \
			--exclusions "$leaf/config/mlp1-shader-coverage-exclusions.json" \
			--report-root "$leaf/build" ||
			die "shader coverage check refused $pkg"
		cores_report=${CORES_BUILD_REPORT:-$CORES_SPRUCE_DIR/output/mlp1/build-report.json}
		python3 "$leaf/scripts/validate-mlp1-core-payload.py" \
			--platform-dir "$platform_dir" \
			--report "$cores_report" ||
			die "core payload check refused $pkg"
	fi

	if [ "$bundled" = 1 ]; then
		menu_bin="$platform_dir/launcher/bin/jawaka-menu"
		fugazi_pak="$pkg/Apps/$PLATFORM/Fugazi.pak"
		jawaka_src="$JAWAKA_DIR/cmd/jawaka-menu/main.c"
		if [ -f "$jawaka_src" ]; then
			python3 "$leaf/scripts/validate-shader-global-scope.py" \
				--menu-binary "$menu_bin" \
				--fugazi-pak "$fugazi_pak" \
				--jawaka-source "$jawaka_src" ||
				die "global shader scope check refused $pkg"
		else
			python3 "$leaf/scripts/validate-shader-global-scope.py" \
				--menu-binary "$menu_bin" \
				--fugazi-pak "$fugazi_pak" ||
				die "global shader scope check refused $pkg"
		fi
	fi

	python3 "$leaf/scripts/audit-build-flags.py" --platform "$PLATFORM" "$pkg" ||
		die "build flags audit refused $pkg"
}

audit_payload

mkdir -p "$out"
# Remove existing manifests so a failure never leaves stale metadata behind.
rm -f "$zip" "$out/leaf-xylem-update.json" "$out/leaf-update.json"
say "zipping $pkg"
# Put xylem-release first so the installer finds it at the start of the zip.
# Strip extra attributes (-X) and skip macOS metadata files.
(
	cd "$pkg"
	zip -q -X "$zip" "$release"
	zip -q -X -r "$zip" . -x "$release" -x '*.DS_Store' -x '._*' -x '*/._*'
)

recorder_sha=$(sed -n 's/^RECORDER_SHA256=//p' "$leaf/config/leaf-recorder.lock")
[ -n "$recorder_sha" ] || { rm -f "$zip"; die "no RECORDER_SHA256 in config/leaf-recorder.lock"; }
python3 - "$zip" "$release" "$PLATFORM" "$games" "$emulators" "$recorder_sha" << 'EOF' || { rm -f "$zip"; die "refusing $zip"; }
import hashlib, json, re, stat, sys, zipfile

path, release, platform, games_flag, emulators_arg, recorder_sha = sys.argv[1:7]
platform_prefix = f".system/leaf/platforms/{platform}/"
bad = []
with zipfile.ZipFile(path) as z:
    infos = z.infolist()
    names = {i.filename for i in infos}
    if infos[0].filename != release:
        bad.append(f"{release} isn't the first entry")
    if len(infos) >= 65535:
        bad.append(f"{len(infos)} entries: zip64, which BusyBox unzip can't read")
    total = 0
    for i in infos:
        n = i.filename
        total += i.file_size
        if i.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
            bad.append(f"{n}: compression {i.compress_type}")
        extra, ids = i.extra, []
        while len(extra) >= 4:
            ids.append(int.from_bytes(extra[:2], "little"))
            extra = extra[4 + int.from_bytes(extra[2:4], "little"):]
        if (i.file_size >= 0xFFFFFFFF or i.compress_size >= 0xFFFFFFFF or
                i.header_offset >= 0xFFFFFFFF or 1 in ids):
            bad.append(f"{n}: needs zip64")
        if stat.S_ISLNK(i.external_attr >> 16):
            bad.append(f"{n}: a link (the card is exFAT)")
        if n.startswith("/") or ".." in n.split("/"):
            bad.append(f"{n}: outside the card")
        if re.match(r"(\.userdata|\.umrk)(/|$)", n) or re.search(r"platforms/[^/]+/(state|userdata)(/|$)", n):
            bad.append(f"{n}: user data, which a zip never carries")
        if re.search(r"(^|/)(nds_bios_arm7\.bin|nds_bios_arm9\.bin|nds_firmware\.bin)$", n):
            bad.append(f"{n}: Nintendo DS BIOS or firmware")
        if re.search(r"(^|/)__pycache__(/|$)|\.py[co]$", n):
            bad.append(f"{n}: Python bytecode")
        if "drastic" in n.lower():
            allowed_fun_drastic = (
                n.startswith(f"{platform_prefix}emulators/fun-drastic/")
                or n == f"{platform_prefix}licenses/cores/fun_drastic.txt"
            )
            if not allowed_fun_drastic:
                bad.append(f"{n}: unexpected drastic entry (only Fun DraStic is allowed)")
        if (n.startswith(f"{platform_prefix}emulators/yabadabadoo/runtime/")
                or n == f"{platform_prefix}emulators/yabadabadoo/runtime"):
            bad.append(f"{n}: yabadabadoo must not bundle a runtime directory")

    cores_md_entry = f"{platform_prefix}licenses/CORES.md"
    if cores_md_entry not in names:
        bad.append(f"missing {cores_md_entry}")
    if not any(n.startswith(f"{platform_prefix}licenses/cores/") and not n.endswith("/") for n in names):
        bad.append(f"missing {platform_prefix}licenses/cores/ entries")

    for emu in emulators_arg.split():
        if emu == "dsperate":
            required = (
                "emulators/dsperate/launch.sh",
                "emulators/dsperate/ra-account-v1",
                "emulators/dsperate/bin/dsperate",
                "emulators/dsperate/bin/dsperate-notice",
            )
        elif emu == "yabadabadoo":
            required = (
                "cores/yabadabadoo_libretro.so",
                "info/yabadabadoo_libretro.info",
                "emulators/yabadabadoo/retroarch.sh",
                "emulators/yabadabadoo/bin/retroarch",
                "emulators/yabadabadoo/defaults/pulse-client.conf",
            )
        else:
            required = (f"emulators/{emu}/launch.sh",)
        for rel_file in required:
            full = f"{platform_prefix}{rel_file}"
            if full not in names:
                bad.append(f"missing {full}")

    if games_flag == "1":
        for full in ("Apps/shared/RetroArch.pak/launch.sh", "Apps/shared/RetroArch.pak/pak.json"):
            if full not in names:
                bad.append(f"missing {full}")
        recorder = f"{platform_prefix}bin/leaf-recorder"
        if recorder not in names:
            bad.append(f"missing {recorder}")
        elif hashlib.sha256(z.read(recorder)).hexdigest() != recorder_sha:
            bad.append(f"{recorder}: not the one config/leaf-recorder.lock pins")
        for name in ("LICENSE", "README.md", "FFmpeg-LGPL-2.1.txt",
                     "FFmpeg-configuration.txt", "versions.env"):
            full = f"{platform_prefix}licenses/leaf-recorder/{name}"
            if full not in names:
                bad.append(f"missing {full}")

    cores_json_entry = f"{platform_prefix}defaults/cores.json"
    if (games_flag == "1" or emulators_arg) and cores_md_entry in names and cores_json_entry in names:
        cores_doc = json.loads(z.read(cores_json_entry).decode("utf-8"))
        md_text = z.read(cores_md_entry).decode("utf-8")
        listed = set()
        for line in md_text.splitlines():
            match = re.match(r"^\|\s*([a-z0-9_]+)(?:\s+\([^)]*\))?\s*\|", line)
            if match:
                listed.add(match.group(1))
        for row in cores_doc.get("cores", []):
            if (isinstance(row, dict) and row.get("status") == "packaged"
                    and row.get("id") and row["id"] not in listed):
                bad.append(f"packaged core {row['id']} is not named in {cores_md_entry}")

    with open(path, "rb") as f:
        f.seek(0, 2)
        f.seek(max(0, f.tell() - 4096))
        if b"PK\x06\x06" in f.read():
            bad.append("a zip64 end record")
for b in bad[:20]:
    print("  " + b, file=sys.stderr)
if bad:
    sys.exit(1)
print(f"make-xylem-zip: {len(infos)} entries, {total // 1048576} MiB unpacked")
EOF

(cd "$out" && if command -v sha256sum > /dev/null; then sha256sum "${zip##*/}"; else shasum -a 256 "${zip##*/}"; fi) > "$out/SHA256SUMS.tmp"
grep -v " ${zip##*/}\$" "$out/SHA256SUMS" 2> /dev/null >> "$out/SHA256SUMS.tmp" || true
mv "$out/SHA256SUMS.tmp" "$out/SHA256SUMS"
# Update manifests for the in-app updater over every board zip of this version.
# Dev builds (with '+') are not releases and get no update manifests.
case $version in
*+*) ;;
*) python3 -I "$leaf/xylem/update-json.py" "$out" "$version" ;;
esac
say "wrote $zip ($(($(wc -c < "$zip") / 1048576)) MiB)"
say "copy it to the LEAF drive and restart the unit"
