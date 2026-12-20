#!/bin/sh
# Runs the leaf-xylem-session handshake tests in containers. power-request is
# built from Jawaka's power_request.h (static, in gcc:14); suite.sh then runs
# in each of XYLEM_TEST_IMAGES. The default is busybox:1.36.1; an imported
# xylem rootfs image adds xylem's own BusyBox 1.37 (see README.md). The ports,
# staging, and zip-audit fixtures run in the gcc image, which also has Bash
# and Python.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
xylem="$(cd "$here/.." && pwd)"
leaf="$(cd "$xylem/.." && pwd)"
jawaka="${JAWAKA_DIR:-$xylem/../../Jawaka}"
images="${XYLEM_TEST_IMAGES:-busybox:1.36.1}"
gcc_image="${XYLEM_TEST_GCC_IMAGE:-gcc:14}"
if [ ! -f "$jawaka/internal/platform/power_request.h" ]; then
    echo "run.sh: no Jawaka checkout at $jawaka (set JAWAKA_DIR)" >&2
    exit 2
fi
jawaka="$(cd "$jawaka" && pwd)"
out="$leaf/build/xylem-test.$$"
mkdir -p "$leaf/build"
mkdir "$out"
trap 'rm -rf "$out"' EXIT

docker run --rm --network none -v "$jawaka:/jawaka:ro" -v "$here:/test:ro" -v "$out:/out" -e TMPDIR=/out \
    "$gcc_image" gcc -static -O2 -Wall -Werror -I/jawaka -o /out/power-request /test/power-request.c

status=0
for image in $images; do
    echo "== $image"
    docker run --rm --init --network none \
        -v "$xylem:/src/xylem:ro" -v "$out:/helper" \
        -e SESSION=/src/xylem/leaf-xylem-session \
        -e FAKE=/src/xylem/test/fake-jawakad \
        -e POWER_REQUEST=/helper/power-request \
        -e TEST_BASE=/helper/session \
        "$image" /bin/sh /src/xylem/test/suite.sh || status=1
done

# Bind fixtures over the runtime paths inside this container only.
mkdir -p "$out/floor" "$out/input" "$out/sys/devices/virtual/input"
cat >"$out/floor/pm-floor" <<'EOF'
#!/bin/sh
printf '%s|%s\n' "$1" "$2" >>"${PORT_TEST_FLOOR_CALLS:?}"
EOF
printf 'export PORT_TEST_FLOOR_ENV=ready\n' >"$out/floor/env"
chmod 755 "$out/floor/pm-floor"
echo "== $gcc_image (ports and staging)"
docker run --rm --init --network none \
    -v "$leaf:/src:ro" -v "$out:/helper" \
    -v "$out/floor:/usr/share/portmaster-floor:ro" \
    -v "$out/floor/pm-floor:/usr/bin/pm-floor:ro" \
    -v "$out/input:/dev/input" -v "$out/sys:/sys" \
    -e SESSION=/src/xylem/leaf-xylem-session -e TEST_BASE=/helper/ports \
    "$gcc_image" /bin/sh /src/xylem/test/suite.sh ports || status=1
exit "$status"
