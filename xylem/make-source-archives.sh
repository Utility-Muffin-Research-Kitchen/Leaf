#!/bin/sh
# make-source-archives.sh: collect the corresponding-source archives for a Leaf
# xylem release: DSperate, Yabadabadoo with its 32-bit RetroArch, YabaSanshiro,
# Flycastrophe, and the game recorder with the FFmpeg release that is linked
# into it.
#
#   xylem/make-source-archives.sh [--out DIR] [--list-to DIR]
#
# The archives don't go in Leaf's own release, where people took them for
# something to install. They go in the leaf-sources repository, in a release
# with Leaf's tag. Leaf's release has SOURCES.txt, which links to them:
# --list-to puts a copy of it in the folder with the ZIPs.
#
# Reads DSPERATE_PAK_DIR, YABADABADOO_PAK_DIR, YABASANSHIRO_STANDALONE_DIR and
# CORES_SPRUCE_DIR (defaulting beside this repo or under LEAF_WORKSPACE_DIR, as
# stage-xylem.sh does). Each repository must have no tracked git changes so the
# archive matches a commit; untracked files are allowed.
#
# YabaSanshiro's package names its archive as the one from this script. Its
# dist-source target needs the package it built, and refuses when the source
# there isn't that program's.
#
# The recorder comes from LEAF_RECORDER_DIR at the commit config/leaf-recorder.lock
# pins, whatever is checked out there. Its FFmpeg is the release that commit's
# versions.env names: the copy the recorder's build left in build/src, or a
# download. In the archive it sits in build/src again, where that build looks.
#
# Out: build/release/sources (or DIR), holding:
#   Leaf-VERSION-source-dsperate.tar.gz
#   Leaf-VERSION-source-yabadabadoo.tar.gz
#   Leaf-VERSION-source-yabasanshiro.tar.gz
#   Leaf-VERSION-source-flycastrophe.tar.gz
#   Leaf-VERSION-source-leaf-recorder.tar.gz
#   Leaf-VERSION-SOURCES.txt
#   SHA256SUMS (lines for other files are kept; lines for these archives are
#               replaced)
# The SHA256SUMS beside the ZIPs is another file, and has no lines for these.
#
# VERSION comes from xylem/make-xylem-zip.sh --print-version.
set -eu

leaf=$(cd "$(dirname "$0")/.." && pwd)
out=$leaf/build/release/sources
list_to=
releases=https://github.com/Utility-Muffin-Research-Kitchen/leaf-sources/releases
while [ $# -gt 0 ]; do
	case $1 in
	--out)
		[ $# -ge 2 ] && [ -n "$2" ] || { echo "make-source-archives: --out needs a directory" >&2; exit 2; }
		out=$2
		shift
		;;
	--list-to)
		[ $# -ge 2 ] && [ -n "$2" ] || { echo "make-source-archives: --list-to needs a directory" >&2; exit 2; }
		list_to=$2
		shift
		;;
	-h|--help)
		sed -n '2,/^set -eu/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "make-source-archives: unknown argument $1" >&2
		exit 2
		;;
	esac
	shift
done

die() { echo "make-source-archives: $*" >&2; exit 1; }
say() { echo "make-source-archives: $*"; }

out=$(python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$out")
[ -z "$list_to" ] || list_to=$(python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$list_to")
workspace=${LEAF_WORKSPACE_DIR:-$(cd "$leaf/.." && pwd)}
DSPERATE_PAK_DIR=${DSPERATE_PAK_DIR:-$workspace/DSperate-pak}
YABADABADOO_PAK_DIR=${YABADABADOO_PAK_DIR:-$workspace/Yabadabadoo-pak}
YABASANSHIRO_STANDALONE_DIR=${YABASANSHIRO_STANDALONE_DIR:-$workspace/Yabasanshiro-standalone}
CORES_SPRUCE_DIR=${CORES_SPRUCE_DIR:-$workspace/Cores-spruce}
LEAF_RECORDER_DIR=${LEAF_RECORDER_DIR:-$workspace/leaf-recorder}

version=$(sh "$leaf/xylem/make-xylem-zip.sh" --print-version)
[ -n "$version" ] || die "could not determine release version"

hash_file() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1"
	else
		shasum -a 256 "$1"
	fi
}

check_repo_clean() {
	_repo=$1
	[ -d "$_repo" ] || die "no checkout at $_repo"
	git -C "$_repo" rev-parse HEAD >/dev/null 2>&1 ||
		die "$_repo is not a git checkout with a commit"
	# Tracked edits would make the archived source diverge from HEAD.
	_dirty=$(git -C "$_repo" status --porcelain --untracked-files=no)
	[ -z "$_dirty" ] ||
		die "$_repo has tracked git changes; commit or revert them first"
}

repo_label() {
	_repo=$1
	_url=$(git -C "$_repo" remote get-url origin 2>/dev/null || true)
	if [ -n "$_url" ]; then
		printf '%s\n' "$_url"
	else
		basename "$_repo"
	fi
}

check_repo_clean "$DSPERATE_PAK_DIR"
check_repo_clean "$YABADABADOO_PAK_DIR"
check_repo_clean "$YABASANSHIRO_STANDALONE_DIR"
check_repo_clean "$CORES_SPRUCE_DIR"

dsperate_commit=$(git -C "$DSPERATE_PAK_DIR" rev-parse HEAD)
yabadabadoo_commit=$(git -C "$YABADABADOO_PAK_DIR" rev-parse HEAD)
yabasanshiro_commit=$(git -C "$YABASANSHIRO_STANDALONE_DIR" rev-parse HEAD)
cores_spruce_commit=$(git -C "$CORES_SPRUCE_DIR" rev-parse HEAD)

dsperate_repo=$(repo_label "$DSPERATE_PAK_DIR")
yabadabadoo_repo=$(repo_label "$YABADABADOO_PAK_DIR")
yabasanshiro_repo=$(repo_label "$YABASANSHIRO_STANDALONE_DIR")
cores_spruce_repo=$(repo_label "$CORES_SPRUCE_DIR")

flycastrophe_upstream_url=
flycastrophe_upstream_commit=
if [ -f "$CORES_SPRUCE_DIR/config/mlp1-flycastrophe.lock.json" ]; then
	_flyc_info=$(python3 - "$CORES_SPRUCE_DIR/config/mlp1-flycastrophe.lock.json" << 'EOF' 2>/dev/null || true
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    core = json.load(fh).get("core", {})
url = core.get("source_url", "")
commit = core.get("source_commit", "")
if url and commit:
    print(url)
    print(commit)
EOF
)
	if [ -n "$_flyc_info" ]; then
		flycastrophe_upstream_url=$(printf '%s\n' "$_flyc_info" | sed -n '1p')
		flycastrophe_upstream_commit=$(printf '%s\n' "$_flyc_info" | sed -n '2p')
	fi
fi

[ -f "$leaf/config/leaf-recorder.lock" ] || die "missing $leaf/config/leaf-recorder.lock"
# shellcheck disable=SC1091
. "$leaf/config/leaf-recorder.lock"
git -C "$LEAF_RECORDER_DIR" cat-file -e "$RECORDER_COMMIT^{commit}" 2>/dev/null ||
	die "no commit $RECORDER_COMMIT in $LEAF_RECORDER_DIR: config/leaf-recorder.lock pins it, so run git fetch there"
recorder_repo=$(repo_label "$LEAF_RECORDER_DIR")
recorder_versions=$(git -C "$LEAF_RECORDER_DIR" show "$RECORDER_COMMIT:versions.env") ||
	die "no versions.env in $LEAF_RECORDER_DIR at $RECORDER_COMMIT"
recorder_value() { printf '%s\n' "$recorder_versions" | sed -n "s/^$1=//p"; }
ffmpeg_version=$(recorder_value FFMPEG_VERSION)
ffmpeg_url=$(recorder_value FFMPEG_URL)
ffmpeg_sha=$(recorder_value FFMPEG_SHA256)
[ -n "$ffmpeg_version" ] && [ -n "$ffmpeg_url" ] && [ -n "$ffmpeg_sha" ] ||
	die "the recorder's versions.env at $RECORDER_COMMIT doesn't say which FFmpeg it uses"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

dsperate_name=Leaf-$version-source-dsperate.tar.gz
yabadabadoo_name=Leaf-$version-source-yabadabadoo.tar.gz
yabasanshiro_name=Leaf-$version-source-yabasanshiro.tar.gz
flycastrophe_name=Leaf-$version-source-flycastrophe.tar.gz
recorder_name=Leaf-$version-source-leaf-recorder.tar.gz

say "building the game recorder's corresponding source"
is_ffmpeg() { [ -f "$1" ] && [ "$(hash_file "$1" | awk '{print $1}')" = "$ffmpeg_sha" ]; }
ffmpeg_tar=$LEAF_RECORDER_DIR/build/src/ffmpeg-$ffmpeg_version.tar.xz
if ! is_ffmpeg "$ffmpeg_tar"; then
	say "downloading $ffmpeg_url"
	ffmpeg_tar=$tmp/ffmpeg.tar.xz
	curl -fsSL "$ffmpeg_url" -o "$ffmpeg_tar" || die "can't download $ffmpeg_url"
	is_ffmpeg "$ffmpeg_tar" || die "$ffmpeg_url isn't the FFmpeg the recorder pins (wrong checksum)"
fi
recorder_top=leaf-recorder-$RECORDER_VERSION
git -C "$LEAF_RECORDER_DIR" archive --format=tar --prefix="$recorder_top/" "$RECORDER_COMMIT" > "$tmp/recorder.tar" ||
	die "can't archive $LEAF_RECORDER_DIR at $RECORDER_COMMIT"
python3 -I - "$tmp/recorder.tar" "$ffmpeg_tar" \
	"$recorder_top/build/src/ffmpeg-$ffmpeg_version.tar.xz" "$tmp/$recorder_name" << 'EOF' || die "can't write $recorder_name"
import gzip, os, shutil, sys, tarfile

tree, ffmpeg, name, out = sys.argv[1:5]
with tarfile.open(tree, "a") as tf, open(ffmpeg, "rb") as fh:
    info = tarfile.TarInfo(name)
    info.size = os.fstat(fh.fileno()).st_size
    info.mtime = tf.getmembers()[0].mtime
    tf.addfile(info, fh)
# No name or time in the gzip header: the same commit gives the same archive
with open(tree, "rb") as src, open(out, "wb") as raw, \
        gzip.GzipFile("", "wb", 9, raw, mtime=0) as gz:
    shutil.copyfileobj(src, gz)
EOF

say "building DSperate corresponding source"
make -C "$DSPERATE_PAK_DIR" dist-source
dsperate_src=$DSPERATE_PAK_DIR/build/dist/dsperate-corresponding-source.tar.gz
[ -f "$dsperate_src" ] || die "make -C $DSPERATE_PAK_DIR dist-source left no $dsperate_src"
cp -f "$dsperate_src" "$tmp/$dsperate_name"

say "building Yabadabadoo corresponding source"
make -C "$YABADABADOO_PAK_DIR" dist-source
yabadabadoo_src=$YABADABADOO_PAK_DIR/build/dist/yabadabadoo-pak-source.tar.gz
[ -f "$yabadabadoo_src" ] || die "make -C $YABADABADOO_PAK_DIR dist-source left no $yabadabadoo_src"
cp -f "$yabadabadoo_src" "$tmp/$yabadabadoo_name"

say "building YabaSanshiro corresponding source"
mkdir "$tmp/yabasanshiro"
OUTPUT_DIR=$tmp/yabasanshiro make -C "$YABASANSHIRO_STANDALONE_DIR" dist-source
set -- "$tmp/yabasanshiro"/*.tar.gz
[ $# -eq 1 ] && [ -f "$1" ] ||
	die "make -C $YABASANSHIRO_STANDALONE_DIR dist-source didn't leave one archive"
mv -f "$1" "$tmp/$yabasanshiro_name"

say "building Flycastrophe corresponding source"
flycastrophe_script=$CORES_SPRUCE_DIR/scripts/mlp1-flycastrophe-source.sh
[ -f "$flycastrophe_script" ] || die "missing $flycastrophe_script"
if [ -x "$flycastrophe_script" ]; then
	"$flycastrophe_script" "$tmp/$flycastrophe_name"
else
	bash "$flycastrophe_script" "$tmp/$flycastrophe_name"
fi
[ -f "$tmp/$flycastrophe_name" ] || die "$flycastrophe_script left no $tmp/$flycastrophe_name"

check_archive() {
	python3 - "$1" << 'EOF' || die "refusing $1"
import posixpath, sys, tarfile

path = sys.argv[1]
bad = []
try:
    with tarfile.open(path, "r:gz") as tf:
        members = tf.getmembers()
        if not members:
            bad.append("archive is empty")
        file_count = 0
        for m in members:
            name = m.name
            if not name:
                bad.append("empty member name")
                continue
            if name.startswith("/"):
                bad.append(f"{name}: absolute path")
            parts = [p for p in name.split("/") if p]
            if ".." in parts:
                bad.append(f"{name}: parent directory traversal")
            if ".git" in parts:
                bad.append(f"{name}: contains .git entry")
            if m.issym() or m.islnk():
                base = posixpath.dirname(name) if m.issym() else ""
                whole = posixpath.normpath(posixpath.join(base, m.linkname))
                if m.linkname.startswith("/") or whole.split("/")[0] != parts[0]:
                    bad.append(f"{name}: links outside its tree")
            if m.isfile():
                file_count += 1
        if members and file_count == 0:
            bad.append("archive has no regular files")
except (OSError, tarfile.TarError, EOFError) as exc:
    print(f"  cannot read gzip tar: {exc}", file=sys.stderr)
    sys.exit(1)

for item in bad[:20]:
    print("  " + item, file=sys.stderr)
if bad:
    sys.exit(1)
EOF
}

# Validate every archive before moving anything into the output directory.
for name in "$dsperate_name" "$yabadabadoo_name" "$yabasanshiro_name" "$flycastrophe_name" "$recorder_name"; do
	check_archive "$tmp/$name"
done

update_sha256sums() {
	_name=$1
	(cd "$out" && hash_file "$_name") > "$out/SHA256SUMS.tmp"
	if [ -f "$out/SHA256SUMS" ]; then
		awk -v suffix=" $_name" '
			length($0) >= length(suffix) && substr($0, length($0) - length(suffix) + 1) == suffix { next }
			{ print }
		' "$out/SHA256SUMS" >> "$out/SHA256SUMS.tmp"
	fi
	mv "$out/SHA256SUMS.tmp" "$out/SHA256SUMS"
}

mkdir -p "$out"
for name in "$dsperate_name" "$yabadabadoo_name" "$yabasanshiro_name" "$flycastrophe_name" "$recorder_name"; do
	mv -f "$tmp/$name" "$out/$name"
	update_sha256sums "$name"
done

dsperate_sha=$(hash_file "$out/$dsperate_name" | awk '{print $1}')
yabadabadoo_sha=$(hash_file "$out/$yabadabadoo_name" | awk '{print $1}')
yabasanshiro_sha=$(hash_file "$out/$yabasanshiro_name" | awk '{print $1}')
flycastrophe_sha=$(hash_file "$out/$flycastrophe_name" | awk '{print $1}')
recorder_sha=$(hash_file "$out/$recorder_name" | awk '{print $1}')

sources_file=$out/Leaf-$version-SOURCES.txt
{
	echo "Corresponding source archives for Leaf $version on xylem."
	echo ""
	echo "Download them from $releases/tag/v$version"
	echo ""
	echo "DSperate is licensed under GPL-3.0-or-later."
	echo "It was built from $dsperate_repo at commit $dsperate_commit."
	echo "Archive: $dsperate_name"
	echo "SHA-256: $dsperate_sha"
	echo "Download: $releases/download/v$version/$dsperate_name"
	echo ""
	echo "Yabadabadoo is licensed under GPL-2.0-or-later and its 32-bit RetroArch is licensed under GPL-3.0-or-later."
	echo "It was built from $yabadabadoo_repo at commit $yabadabadoo_commit."
	echo "Archive: $yabadabadoo_name"
	echo "SHA-256: $yabadabadoo_sha"
	echo "Download: $releases/download/v$version/$yabadabadoo_name"
	echo ""
	echo "YabaSanshiro is licensed under GPL-2.0."
	echo "It was built from $yabasanshiro_repo at commit $yabasanshiro_commit."
	echo "Archive: $yabasanshiro_name"
	echo "SHA-256: $yabasanshiro_sha"
	echo "Download: $releases/download/v$version/$yabasanshiro_name"
	echo ""
	echo "Flycastrophe is licensed under GPL-2.0-only."
	echo "It was built from $cores_spruce_repo at commit $cores_spruce_commit."
	if [ -n "$flycastrophe_upstream_url" ] && [ -n "$flycastrophe_upstream_commit" ]; then
		echo "The locked Flycastrophe source is $flycastrophe_upstream_url at commit $flycastrophe_upstream_commit."
	fi
	echo "Archive: $flycastrophe_name"
	echo "SHA-256: $flycastrophe_sha"
	echo "Download: $releases/download/v$version/$flycastrophe_name"
	echo ""
	echo "The game recorder (leaf-recorder) is licensed under MIT and contains libraries of FFmpeg $ffmpeg_version, unchanged, licensed under LGPL-2.1-or-later."
	echo "It was built from $recorder_repo at commit $RECORDER_COMMIT."
	echo "FFmpeg's source is $ffmpeg_url, in the archive as build/src/ffmpeg-$ffmpeg_version.tar.xz. licenses/README.md in the archive says how to build the recorder with another FFmpeg."
	echo "Archive: $recorder_name"
	echo "SHA-256: $recorder_sha"
	echo "Download: $releases/download/v$version/$recorder_name"
} > "$tmp/SOURCES.txt"
mv -f "$tmp/SOURCES.txt" "$sources_file"
if [ -n "$list_to" ]; then
	mkdir -p "$list_to"
	cp -f "$sources_file" "$list_to/"
fi

say "wrote $dsperate_name, $yabadabadoo_name, $yabasanshiro_name, $flycastrophe_name, $recorder_name and ${sources_file##*/} in $out"
[ -z "$list_to" ] || say "copied ${sources_file##*/} to $list_to"
