#!/bin/sh
# make-zoneinfo.sh: the zone files Leaf's Time Zone setting needs, for an OS
# without its own (xylem beta 1's image has no tzdata, and glibc reads a TZ it
# can't find as UTC, so every zone showed UTC). stage-xylem.sh ships them as
# launcher/zoneinfo, and leaf-xylem-session and env.sh point TZDIR there only
# when the OS has no /usr/share/zoneinfo.
#
#   TOOLCHAIN_IMAGE=sha256:... xylem/make-zoneinfo.sh
#
# Writes xylem/zoneinfo/: one compiled zone file per zone in Jawaka's Time Zone
# list (internal/settings/timezones.c, in JAWAKA_DIR), taken from the tzdata
# package of the MLP1 toolchain image (Ubuntu's, compiled by its zic), and
# SOURCE, which names the tzdata release, the package and the image. Only the
# list's zones: the card is exFAT with 32 KiB clusters, and the whole tzdata
# tree would take some 20 MiB there. Run it again after the list or the image
# changes; stage-xylem.sh refuses a payload missing a zone of the list.
#
# TOOLCHAIN_IMAGE must be an image ID, as make-xylem-zip.sh's: a tag can name
# another image tomorrow.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
workspace=$(cd "$here/../.." && pwd)
JAWAKA_DIR=${JAWAKA_DIR:-$workspace/Jawaka}
TOOLCHAIN_IMAGE=${TOOLCHAIN_IMAGE:-}
out=$here/zoneinfo

die() { echo "make-zoneinfo: $*" >&2; exit 1; }

case $TOOLCHAIN_IMAGE in
sha256:????????????????????????????????????????????????????????????????) ;;
*) die "TOOLCHAIN_IMAGE must be the toolchain's image ID (sha256:...), not '$TOOLCHAIN_IMAGE'" ;;
esac
zones=$(sh "$here/zoneinfo-list.sh" "$JAWAKA_DIR/internal/settings/timezones.c") ||
	die "no Time Zone list in $JAWAKA_DIR (set JAWAKA_DIR to Jawaka's xylem checkout)"

rm -rf "$out.new"
mkdir -p "$out.new"
# shellcheck disable=SC2086
docker run --rm --network none --user "$(id -u):$(id -g)" -v "$out.new:/out" \
	--entrypoint sh "$TOOLCHAIN_IMAGE" -c '
	set -eu
	cd /usr/share/zoneinfo
	for z; do
		[ -f "$z" ] || { echo "make-zoneinfo: no $z in the image'"'"'s tzdata" >&2; exit 1; }
		case $z in */*) mkdir -p "/out/${z%/*}" ;; esac
		cp -L "$z" "/out/$z"
	done
	{
		echo "# The zones of Leaf'"'"'s Time Zone list, from the MLP1 toolchain image (xylem/make-zoneinfo.sh)"
		sed -n "1s/^# version /tzdata /p" tzdata.zi
		dpkg-query -W -f "package \${Package} \${Version}\n" tzdata
	} > /out/SOURCE
	' sh $zones || { rm -rf "$out.new"; die "copying the zone files failed"; }
echo "image $TOOLCHAIN_IMAGE" >> "$out.new/SOURCE"

rm -rf "$out"
mv "$out.new" "$out"
echo "make-zoneinfo: $(echo $zones | wc -w | tr -d ' ') zones in $out ($(sed -n 's/^tzdata //p' "$out/SOURCE"))"
