#!/bin/sh
# Handshake tests for leaf-xylem-session, run in a container by run.sh: the
# real session script against a fake jawakad that writes the power handoff
# with Jawaka's own power_request.h, a fake mount table, and stubbed sync,
# mount and busybox. The ports mode tests the runner and stages fixtures
# without a device. Nothing here touches a real mount or the power state.
set -u
SESSION="${SESSION:?}"
BASE="${TEST_BASE:?}"
rm -rf "$BASE"
mkdir -p "$BASE"
passed=0
failed=0
current=""

check() {
    desc="$1"
    shift
    if "$@"; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "FAIL [$current] $desc"
    fi
}
has() { grep -q -- "$2" "$1" 2>/dev/null; }
lacks() { ! grep -q -- "$2" "$1" 2>/dev/null; }
same() { [ "$1" = "$2" ] || { printf '  got:  %s\n  want: %s\n' "$1" "$2" | tr '\n' '|'; echo; return 1; }; }
power_events() { grep -E '^(sync|mount|busybox)' "$fx/events" | sed 's/ *$//' | tr '\n' ';'; }
# The screens started, and where each barrier attempt began, in order. A
# screen's stop is logged when the fake gets to it, so it is checked apart.
screen_events() { grep -E '^(screen |sync)' "$fx/events" | sed 's/^sync.*/sync/' | uniq | tr '\n' ';'; }
start_dir() { awk -v n="$1" '$1 == "start" && $2 == n { print $4 }' "$fx/events"; }
wait_for() {
    polls=0
    while ! grep -q -- "$2" "$1" 2>/dev/null; do
        [ "$polls" -lt $(($3 * 10)) ] || return 1
        sleep .1
        polls=$((polls + 1))
    done
}

ports_tests() {
    xylem="${SESSION%/*}"
    leaf_src="${xylem%/*}"
    fx="$BASE/runner"
    runner="$fx/platform/emulators/ports/launch.sh"
    ports_dir="$fx/card/Roms/Ports"
    port="$ports_dir/Example Port.sh"
    log_dir="$fx/logs"
    port_log="$log_dir/ports/Example Port.log"
    pak="$fx/second card/Apps/rgdsplus/PortMaster.pak"
    mkdir -p "${runner%/*}" "$fx/platform/launcher" "$ports_dir" "$pak"
    cp "$xylem/overlay/emulators/ports/launch.sh" "$runner"
    printf 'export PLATFORM=rgdsplus\n' >"$fx/platform/launcher/env.sh"
    cat >"$pak/launch-port.sh" <<'EOF'
#!/bin/sh
printf '%s|%s\n' "$PLATFORM" "$1" >"${PORT_TEST_DELEGATED:?}"
exit 23
EOF
    chmod 644 "$pak/launch-port.sh"
    : >"$port"
    current="ports-delegation"
    env -i PATH="$PATH" SDCARD_PATH="$fx/card" APPS_PATHS="$fx/card/Apps:$fx/second card/Apps" \
        JAWAKA_GAME_ROM_ABS="Roms/Ports/Example Port.sh" PORT_TEST_DELEGATED="$fx/delegated" \
        /bin/sh "$runner" >"$fx/session-log" 2>&1
    check "delegation preserves the pak's exit status" [ "$?" -eq 23 ]
    check "the non-executable second-card pak got the path and board" \
        same "$(cat "$fx/delegated")" "rgdsplus|$port"

    export PORT_TEST_FLOOR_CALLS="$fx/floor-calls" PORT_TEST_MARKER="$fx/port-ran"
    export SDCARD_PATH="$fx/card" LOGS_PATH="$log_dir"
    export JAWAKA_INPUT_VIRTUAL_EVENT="$fx/virtual-gamepad"
    : >"$JAWAKA_INPUT_VIRTUAL_EVENT"
    unset SDL_JOYSTICK_DEVICE
    cat >"$port" <<'EOF'
printf 'stdout|%s|%s|%s\n' "$PWD" "$PORT_TEST_FLOOR_ENV" "$SDL_JOYSTICK_DEVICE"
printf 'stderr message\n' >&2
printf '%s\n' "$SDL_JOYSTICK_DEVICE" >"$PORT_TEST_MARKER"
exit 42
EOF
    current="ports-fallback"
    timeout 10 /bin/sh "$runner" "$port" >"$fx/session-log" 2>&1
    check "fallback preserves the port's exit status" [ "$?" -eq 42 ]
    check "the floor starts with the port's directory" same "$(cat "$PORT_TEST_FLOOR_CALLS")" "start|$ports_dir"
    check "the port runs from its folder with the floor environment and virtual joystick" \
        same "$(grep '^stdout|' "$port_log")" "stdout|$ports_dir|ready|$JAWAKA_INPUT_VIRTUAL_EVENT"
    check "the port's stderr also goes into its own log" has "$port_log" '^stderr message$'
    check "port output stays out of the launcher session log" lacks "$fx/session-log" 'stdout|\|stderr message'

    current="ports-unwritable-logs"
    rm -f "$PORT_TEST_MARKER" "$port_log"
    ln -s /dev/full "$port_log"
    timeout 10 env SDL_JOYSTICK_DEVICE="/preset/roster" /bin/sh "$runner" "$port" >/dev/full 2>&1
    check "unwritable session and port logs don't change the exit status" [ "$?" -eq 42 ]
    check "the port still ran with the inherited roster" same "$(cat "$PORT_TEST_MARKER")" /preset/roster

    current="ports-termination"
    # run.sh binds an isolated sysfs tree and /dev/input for the watcher.
    sys_input=/sys/devices/virtual/input
    mkdir -p "$sys_input/input1/event78" "$fx/bin"
    printf '13:78\n' >"$sys_input/input1/event78/dev"
    printf 'Fake Keyboard\n' >"$sys_input/input1/name"
    cat >"$fx/bin/mknod" <<'EOF'
#!/bin/sh
printf '%s:%s\n' "$5" "$6" >"$3"
EOF
    chmod 755 "$fx/bin/mknod"
    export PORT_TEST_SIGNALS="$fx/signals"
    export PORT_TEST_PORT_PID="$fx/port.pid" PORT_TEST_CHILD_PID="$fx/child.pid"
    cat >"$port" <<'EOF'
printf '%s\n' "$$" >"$PORT_TEST_PORT_PID"
( trap '' TERM; exec sleep 60 ) &
printf '%s\n' "$!" >"$PORT_TEST_CHILD_PID"
trap 'echo TERM >>"$PORT_TEST_SIGNALS"; exit 0' TERM
echo READY >>"$PORT_TEST_SIGNALS"
wait
EOF
    PATH="$fx/bin:$PATH" /bin/sh "$runner" "$port" >"$fx/session-log" 2>&1 &
    wrapper=$!
    check "the port spawned a child" wait_for "$PORT_TEST_SIGNALS" '^READY$' 5
    mkdir -p "$sys_input/input3/event80"
    printf 'Leaf Gamepad\n' >"$sys_input/input3/name"
    printf '13:80\n' >"$sys_input/input3/event80/dev"
    mkdir -p "$sys_input/input2/event79"
    printf 'Fake Keyboard Mouse\n' >"$sys_input/input2/name"
    printf '13:79\n' >"$sys_input/input2/event79/dev"
    check "mirrors gptokeyb's virtual event node created during the game" wait_for /dev/input/event79 '^13:79$' 5
    check "does not expose virtual devices absent from the initial roster" [ ! -e /dev/input/event78 ]
    check "does not mirror a virtual device that isn't gptokeyb's" [ ! -e /dev/input/event80 ]
    kill -TERM "$wrapper" 2>/dev/null
    wait "$wrapper"
    check "the runner exits on TERM" [ "$?" -eq 143 ]
    check "the port's shell got TERM" has "$PORT_TEST_SIGNALS" '^TERM$'
    check "the watcher removes its mirrored node when stopped" [ ! -e /dev/input/event79 ]
    for pid_file in "$PORT_TEST_PORT_PID" "$PORT_TEST_CHILD_PID"; do
        check "the recorded process is gone (${pid_file##*/})" \
            sh -c '! kill -0 "$1" 2>/dev/null || grep -q ") Z " "/proc/$1/stat"' sh "$(cat "$pid_file")"
    done

    current="stage-portmaster"
    fx="$BASE/stage"
    leaf="$fx/leaf"
    export JAWAKA_DIR="$fx/jawaka" JAWAKA_XYLEM_BUILD_DIR="$fx/jawaka-build"
    export CATASTROPHE_DIR="$fx/catastrophe"
    export XYLEM_PAKS_WORKSPACE="$fx/paks"
    catalog="$leaf/config/retroarch/mlp1"
    mkdir -p "$leaf/scripts" "$leaf/stage" "$catalog" \
        "$JAWAKA_DIR" "$JAWAKA_XYLEM_BUILD_DIR/bin" "$CATASTROPHE_DIR/res/fonts" \
        "$CATASTROPHE_DIR/res/assets"
    cp -R "$xylem" "$leaf/"
    cp -R "$leaf_src/stage/licenses" "$leaf/stage/"
    check "Leaf pins a game recorder" \
        sh -c '. "$1" && [ ${#RECORDER_COMMIT} -eq 40 ] && [ ${#RECORDER_SHA256} -eq 64 ] && [ -n "$RECORDER_VERSION" ]' \
        sh "$leaf_src/config/leaf-recorder.lock"
    # A recorder package, and a lock that pins it
    export LEAF_RECORDER_DIR="$fx/leaf-recorder"
    write_recorder() { # BOARD PROGRAM [FILE LEFT OUT]
        python3 - "$LEAF_RECORDER_DIR/dist/leaf-recorder-0.1.0-$1.zip" "leaf-recorder-0.1.0-$1" "$2" "${3:-}" <<'EOF'
import os, sys, zipfile
out, top, program, left_out = sys.argv[1:5]
os.makedirs(os.path.dirname(out), exist_ok=True)
with zipfile.ZipFile(out, "w") as z:
    for name in ("leaf-recorder", "README.md", "LICENSE", "licenses/README.md",
                 "licenses/FFmpeg-LGPL-2.1.txt", "licenses/FFmpeg-configuration.txt",
                 "licenses/versions.env"):
        if name != left_out:
            z.writestr(f"{top}/{name}", program if name == "leaf-recorder" else name)
EOF
    }
    printf 'RECORDER_VERSION=0.1.0\nRECORDER_COMMIT=%s\nRECORDER_SHA256=%s\n' \
        0123456789abcdef0123456789abcdef01234567 \
        "$(printf 'ELF recorder' | sha256sum | cut -d' ' -f1)" >"$leaf/config/leaf-recorder.lock"
    write_recorder mlp1 'ELF recorder'
    write_recorder rgdsplus 'ELF recorder'
    cp "$leaf_src/scripts/app-package-policy.sh" "$leaf_src/scripts/validate-input-roster-policy.py" "$leaf_src/scripts/validate-logsafe-wrappers.py" "$leaf/scripts/"
    for p in mlp1 rgdsplus; do
        for spec in \
            "CentralScrutinizer:CentralScrutinizer.pak" \
            "Thing-File:Thing-File.pak" \
            "Fugazi:Fugazi.pak" \
            "joes-calibrage:Joe's Calibrage.pak"; do
            repo=${spec%%:*}
            pak_name=${spec#*:}
            bdir="$XYLEM_PAKS_WORKSPACE/$repo/build/$p/package/$pak_name"
            mkdir -p "$bdir/bin"
            printf '{"name":"%s","platform":"%s"}\n' "$repo" "$p" >"$bdir/pak.json"
            printf 'ELF ... Leaf Gamepad ...\n' >"$bdir/bin/app"
        done
    done
    for b in jawakad jawaka-launcher jawaka-menu jawaka-osd jawaka-platformctl jawaka-inhibitctl \
        jawaka-retroarchctl jawaka-retroarch-runner jawaka-ledd \
        jawaka-second-screen; do
        : >"$JAWAKA_XYLEM_BUILD_DIR/bin/$b"
    done
    : >"$JAWAKA_DIR/Makefile"
    for s in 1 2 3 4; do : >"$CATASTROPHE_DIR/res/assets/assets@${s}x.png"; done
    : >"$CATASTROPHE_DIR/res/font.ttf"
    : >"$catalog/retroarch.cfg"
    : >"$catalog/arcade_names.txt"
    printf '{"platform":"mlp1","systems":[{"id":"LEAF"}]}\n' >"$catalog/systems.json"
    printf '{"platform":"mlp1","cores":[]}\n' >"$catalog/cores.json"
    printf '{"platform":"mlp1","managed_apps":["mlp1/SSHServer.pak","mlp1/Thing-File.pak","mlp1/CentralScrutinizer.pak","mlp1/Fugazi.pak","mlp1/Joe'\''s Calibrage.pak","shared/RetroArch.pak"]}\n' >"$catalog/manifest.json"
    for p in mlp1 rgdsplus; do
        mkdir -p "$JAWAKA_DIR/ports/$p"
        : >"$JAWAKA_DIR/ports/$p/Makefile"
        pak="$XYLEM_PAKS_WORKSPACE/PortMaster-xylem/build/$p/package/PortMaster.pak"
        mkdir -p "$pak"
        printf '{"name":"PortMaster"}\n' >"$pak/pak.json"
        printf '#!/bin/sh\nexit 0\n' >"$pak/launch-port.sh"
        mkdir -p "$pak/bin"
        printf 'ELF ... Leaf Gamepad ...\n' >"$pak/bin/portmaster-settings"
        pkg="$leaf/build/stage/$p-xylem/package"
        staged="$pkg/.system/leaf/platforms/$p/emulators/ports/launch.sh"
        sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform "$p" >"$fx/$p-stage.log" 2>&1
        check "assembles without --games or --portmaster ($p)" [ "$?" -eq 0 ]
        staged_platform="$pkg/.system/leaf/platforms/$p"
        check "the catalog is Leaf's ($p)" has "$staged_platform/defaults/systems.json" LEAF
        check "RetroArch's defaults come from Leaf ($p)" [ -f "$staged_platform/defaults/retroarch.cfg" ]
        check "arcade names come from Leaf ($p)" [ -f "$staged_platform/defaults/arcade_names.txt" ]
        check "licenses come from Leaf ($p)" [ -f "$staged_platform/licenses/CORES.md" ]
        check "so does the manifest ($p)" [ -f "$staged_platform/manifest.json" ]
        check "the recorder is staged and can run ($p)" [ -x "$staged_platform/bin/leaf-recorder" ]
        check "with its licence files ($p)" \
            sh -c 'for f in LICENSE README.md FFmpeg-LGPL-2.1.txt FFmpeg-configuration.txt versions.env; do [ -s "$1/$f" ] || exit 1; done' \
            sh "$staged_platform/licenses/leaf-recorder"
        check "the payload says which recorder it has ($p)" has "$staged_platform/launcher/README.txt" '^leaf-recorder 0.1.0 0123456$'
        check "manifest drops unbundled platform paks and keeps shared RetroArch ($p)" \
            python3 -c 'import json, sys
p = sys.argv[1]
m = json.load(open(sys.argv[2]))
assert m["platform"] == p and m["managed_apps"] == ["shared/RetroArch.pak"], m' "$p" "$staged_platform/manifest.json"
        sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform "$p" --pak "$XYLEM_PAKS_WORKSPACE/Thing-File/build/$p/package/Thing-File.pak" >"$fx/$p-pak-thingfile.log" 2>&1
        check "assembles unbundled with explicit managed --pak ($p)" [ "$?" -eq 0 ]
        check "manifest keeps explicitly staged managed pak when unbundled ($p)" \
            python3 -c 'import json, sys
p = sys.argv[1]
m = json.load(open(sys.argv[2]))
assert m["platform"] == p and m["managed_apps"] == [f"{p}/Thing-File.pak", "shared/RetroArch.pak"], m' "$p" "$staged_platform/manifest.json"
        sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform "$p" --bundled >"$fx/$p-bundled.log" 2>&1
        check "assembles with --bundled ($p)" [ "$?" -eq 0 ]
        check "bundled paks carry the board's platform in pak.json ($p)" \
            python3 -c 'import json, sys
p = sys.argv[1]
apps = sys.argv[2]
for name in ("CentralScrutinizer.pak", "Thing-File.pak", "Fugazi.pak", "Joe\x27s Calibrage.pak"):
    d = json.load(open(f"{apps}/{name}/pak.json"))
    assert d["platform"] == p, (name, d)' "$p" "$pkg/Apps/$p"
        check "manifest with --bundled drops SSHServer.pak and keeps the board's 4 paks + shared RetroArch ($p)" \
            python3 -c 'import json, sys
p = sys.argv[1]
m = json.load(open(sys.argv[2]))
want = [f"{p}/Thing-File.pak", f"{p}/CentralScrutinizer.pak", f"{p}/Fugazi.pak", f"{p}/Joe\x27s Calibrage.pak", "shared/RetroArch.pak"]
assert m["platform"] == p and m["managed_apps"] == want, m' "$p" "$staged_platform/manifest.json"
        check "stages the executable xylem runner ($p)" [ -x "$staged" ]
        check "stages the runner cleanly ($p)" cmp -s "$staged" "$runner"
        check "PortMaster is opt-in ($p)" [ ! -e "$pkg/Apps/$p/PortMaster.pak" ]
        # The second screen's program goes only to a board with two screens
        second="$pkg/.system/leaf/platforms/$p/launcher/bin/jawaka-second-screen"
        case $p in
        rgdsplus) check "stages the second screen's program ($p)" [ -x "$second" ] ;;
        *) check "stages no second-screen program ($p)" [ ! -e "$second" ] ;;
        esac
        sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform "$p" --portmaster >"$fx/$p-pak.log" 2>&1
        check "assembles with --portmaster ($p)" [ "$?" -eq 0 ]
        check "stages PortMaster for the selected board ($p)" [ -f "$pkg/Apps/$p/PortMaster.pak/pak.json" ]
        check "stages PortMaster's entry point ($p)" cmp -s "$pkg/Apps/$p/PortMaster.pak/launch-port.sh" "$pak/launch-port.sh"
    done
    mv "$XYLEM_PAKS_WORKSPACE/Fugazi/build/rgdsplus/package/Fugazi.pak" "$fx/moved-fugazi-rgdsplus"
    sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform rgdsplus --bundled >"$fx/missing-rgdsplus-pak.log" 2>&1
    check "stops on --bundled when rgdsplus pak is absent (even with mlp1 built)" [ "$?" -ne 0 ]
    check "hints PLATFORM=rgdsplus when rgdsplus pak is missing" has "$fx/missing-rgdsplus-pak.log" 'PLATFORM=rgdsplus'
    mv "$fx/moved-fugazi-rgdsplus" "$XYLEM_PAKS_WORKSPACE/Fugazi/build/rgdsplus/package/Fugazi.pak"
    for f in retroarch.cfg manifest.json; do
        mv "$catalog/$f" "$fx/moved-aside"
        sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform mlp1 >"$fx/no-defaults-file.log" 2>&1
        check "stops without Leaf's $f" [ "$?" -ne 0 ]
        check "names the missing file ($f)" has "$fx/no-defaults-file.log" "$f"
        mv "$fx/moved-aside" "$catalog/$f"
    done
    zi="$leaf/build/stage/mlp1-xylem/package/.system/leaf/platforms/mlp1/launcher/zoneinfo"
    check "stages Leaf's zone files" cmp -s "$zi/Europe/Paris" "$leaf/xylem/zoneinfo/Europe/Paris"
    check "with where they came from" cmp -s "$zi/SOURCE" "$leaf/xylem/zoneinfo/SOURCE"
    check "every zone of today's list in the repo" same \
        "$(cd "$leaf/xylem/zoneinfo" && find . -type f ! -name SOURCE | wc -l | tr -d ' ')" 40
    # Jawaka's Time Zone list, as its rows read; then a zone the payload lacks
    mkdir -p "$JAWAKA_DIR/internal/settings"
    cat >"$JAWAKA_DIR/internal/settings/timezones.c" <<'EOF'
const jw_timezone_entry kJawakaTimeZones[] = {
    { "Baker Island",        "Etc/GMT+12",          "UTC-12"    },
    { "Central Europe",      "Europe/Paris",        "UTC+1"     },
};
EOF
    check "the list reader reads Jawaka's rows" same \
        "$(sh "$leaf/xylem/zoneinfo-list.sh" "$JAWAKA_DIR/internal/settings/timezones.c" | tr '\n' ' ')" "Etc/GMT+12 Europe/Paris "
    sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform mlp1 >"$fx/zones.log" 2>&1
    check "assembles when every listed zone is there" [ "$?" -eq 0 ]
    sed -i 's|"Europe/Paris"|"Asia/Tehran"|' "$JAWAKA_DIR/internal/settings/timezones.c"
    sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform mlp1 >"$fx/zones.log" 2>&1
    check "refuses a payload without a zone the list offers" [ "$?" -ne 0 ]
    check "names the zone" has "$fx/zones.log" 'no Asia/Tehran'
    rm -rf "$JAWAKA_DIR/internal"
    sh "$leaf/xylem/make-xylem-zip.sh" --platform rgdsplus --portmaster >"$fx/zip.log" 2>&1
    check "the zip refuses --portmaster" [ "$?" -eq 2 ]
    check "the zip says PortMaster comes from Pak Rat" has "$fx/zip.log" 'Pak Rat'
    # The zip's version: LEAF_RELEASE_VERSION, else the newest release tag the
    # commit contains, and only a version release.json's readers parse
    vrepo="$fx/version-repo"
    mkdir -p "$vrepo/xylem"
    cp "$leaf/xylem/make-xylem-zip.sh" "$vrepo/xylem/"
    vgit() { git -C "$vrepo" -c user.name=test -c user.email=test@example.invalid "$@"; }
    vgit init -q
    vgit commit -q --allow-empty -m one
    sh "$vrepo/xylem/make-xylem-zip.sh" --print-version >"$fx/version.log" 2>&1
    check "no release tag in the history: refused" [ "$?" -ne 0 ]
    check "says to pass LEAF_RELEASE_VERSION" has "$fx/version.log" 'pass LEAF_RELEASE_VERSION'
    vgit tag v0.13.0
    vgit commit -q --allow-empty -m two
    vgit tag v0.14.0
    vgit commit -q --allow-empty -m three
    check "the newest release tag, the date and the commit" same \
        "$(sh "$vrepo/xylem/make-xylem-zip.sh" --print-version 2>&1)" \
        "0.14.0+xylem.$(date -u +%Y%m%d).g$(vgit rev-parse --short HEAD)"
    check "LEAF_RELEASE_VERSION wins" same \
        "$(LEAF_RELEASE_VERSION=0.15.0-beta.1 sh "$vrepo/xylem/make-xylem-zip.sh" --print-version 2>&1)" 0.15.0-beta.1
    LEAF_RELEASE_VERSION=2026-12-07-g415e2be sh "$vrepo/xylem/make-xylem-zip.sh" --print-version >"$fx/version.log" 2>&1
    check "refuses a date-and-commit version" [ "$?" -ne 0 ]
    check "says why" has "$fx/version.log" "doesn't start with X.Y.Z"
    LEAF_RELEASE_VERSION=0.14.0.1 sh "$vrepo/xylem/make-xylem-zip.sh" --print-version >"$fx/version.log" 2>&1
    check "refuses what the gates would misread" [ "$?" -ne 0 ]
    # min_xylem_version: xylem/min-xylem-version, or LEAF_MIN_XYLEM_VERSION,
    # numbers joined by dots, checked before anything is built
    check "the oldest xylem this Leaf runs on is numbers joined by dots" \
        grep -Eqx '[0-9]+(\.[0-9]+)*' "$leaf/xylem/min-xylem-version"
    LEAF_RELEASE_VERSION=0.15.0 sh "$vrepo/xylem/make-xylem-zip.sh" >"$fx/min.log" 2>&1
    check "no xylem/min-xylem-version: refused" has "$fx/min.log" 'no xylem/min-xylem-version'
    printf '0.2b\n' >"$vrepo/xylem/min-xylem-version"
    LEAF_RELEASE_VERSION=0.15.0 sh "$vrepo/xylem/make-xylem-zip.sh" >"$fx/min.log" 2>&1
    check "refuses a min_xylem_version that isn't numbers" has "$fx/min.log" "isn't numbers joined by dots"
    LEAF_RELEASE_VERSION=0.15.0 LEAF_MIN_XYLEM_VERSION=0.2.1 TOOLCHAIN_IMAGE= \
        sh "$vrepo/xylem/make-xylem-zip.sh" >"$fx/min.log" 2>&1
    check "LEAF_MIN_XYLEM_VERSION wins, and the build goes on" has "$fx/min.log" 'TOOLCHAIN_IMAGE must be'
    printf 'ELF without the raw map\n' >"$pak/bin/portmaster-settings"
    sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform rgdsplus --portmaster >"$fx/raw-map.log" 2>&1
    check "rejects a PortMaster.pak built without the Leaf Gamepad's raw map" [ "$?" -ne 0 ]
    check "says why it rejects the pak" has "$fx/raw-map.log" "Leaf Gamepad's raw map"
    printf 'ELF ... Leaf Gamepad ...\n' >"$pak/bin/portmaster-settings"

    # Sending: a fake ssh runs the Pak Rat query here, against a library at
    # the card's path, and stops at the next step (the boot hook's query).
    mkdir -p "$fx/bin"
    cat >"$fx/bin/ssh" <<'EOF'
#!/bin/sh
while [ $# -gt 0 ]; do case $1 in root@*) shift; break ;; esac; shift; done
printf '%s\n' "$*" >>"${SSH_TEST_LOG:?}"
case $* in
*mountpoint*|*pidof*) exit 0 ;;
*XYLEM_BOARD*|*GG_BOARD*)
    if [ -n "${SSH_BOARD_ETC:-}" ]; then
        cmd=$(printf '%s' "$*" | sed "s|/etc/|$SSH_BOARD_ETC/|g")
        exec sh -c "$cmd"
    fi
    echo mlp1
    ;;
*library.db*) exec sh -c "$*" ;;
*) exit 97 ;;
esac
EOF
    cat >"$fx/bin/sqlite3" <<'EOF'
#!/bin/sh
exec python3 -c 'import sqlite3, sys
for row in sqlite3.connect(sys.argv[1]).execute(sys.argv[2]): print("\t".join(map(str, row)))' "$@"
EOF
    chmod 755 "$fx/bin/ssh" "$fx/bin/sqlite3"
    export SSH_TEST_LOG="$fx/ssh.log"
    library=/mnt/sdcard/.umrk/mlp1/library.db
    mkdir -p "${library%/*}"
    python3 -c 'import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
db.execute("CREATE TABLE pakrat_installs (store_id TEXT, install_path TEXT)")
db.execute("INSERT INTO pakrat_installs VALUES (?, ?)", ("org.umrk.portmaster-xylem", "mlp1/PortMaster.pak"))
db.commit()' "$library"
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform mlp1 --portmaster 10.0.0.1 >"$fx/owned.log" 2>&1
    check "refuses to replace a PortMaster.pak that Pak Rat owns" [ "$?" -ne 0 ]
    check "names Pak Rat's package" has "$fx/owned.log" 'Pak Rat-owned package org.umrk.portmaster-xylem'
    check "stops before touching the unit" lacks "$SSH_TEST_LOG" init.d/leaf
    python3 -c 'import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
db.execute("UPDATE pakrat_installs SET install_path = ?", ("mlp1/Other.pak",))
db.commit()' "$library"
    : >"$SSH_TEST_LOG"
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform mlp1 --portmaster 10.0.0.1 >"$fx/free.log" 2>&1
    check "goes on when Pak Rat owns no PortMaster.pak" has "$SSH_TEST_LOG" init.d/leaf
    check "doesn't call the pak Pak Rat's" lacks "$fx/free.log" 'Pak Rat-owned'
    rm -rf /mnt/sdcard/.umrk

    current="stage-board-names"
    export SSH_BOARD_ETC="$fx/etc"
    mkdir -p "$SSH_BOARD_ETC/xylem"
    printf 'XYLEM_BOARD=rgdsplus\n' >"$SSH_BOARD_ETC/xylem/board"
    : >"$SSH_TEST_LOG"
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform mlp1 10.0.0.1 >"$fx/board-xylem-mismatch.log" 2>&1
    check "/etc/xylem/board rejects a mismatched platform" [ "$?" -ne 0 ]
    check "/etc/xylem/board reports XYLEM_BOARD" has "$fx/board-xylem-mismatch.log" 'is a rgdsplus, not a mlp1'
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform rgdsplus 10.0.0.1 >"$fx/board-xylem-match.log" 2>&1
    check "/etc/xylem/board accepts the matching platform" has "$SSH_TEST_LOG" init.d/leaf

    rm -rf "$SSH_BOARD_ETC/xylem"
    mkdir -p "$SSH_BOARD_ETC/gg"
    printf 'GG_BOARD=rgdsplus\n' >"$SSH_BOARD_ETC/gg/board"
    : >"$SSH_TEST_LOG"
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform mlp1 10.0.0.1 >"$fx/board-gg-mismatch.log" 2>&1
    check "/etc/gg/board fallback rejects a mismatched platform" [ "$?" -ne 0 ]
    check "/etc/gg/board fallback reports GG_BOARD" has "$fx/board-gg-mismatch.log" 'is a rgdsplus, not a mlp1'
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform rgdsplus 10.0.0.1 >"$fx/board-gg-match.log" 2>&1
    check "/etc/gg/board fallback accepts the matching platform" has "$SSH_TEST_LOG" init.d/leaf

    mkdir -p "$SSH_BOARD_ETC/xylem"
    printf 'XYLEM_BOARD=mlp1\n' >"$SSH_BOARD_ETC/xylem/board"
    : >"$SSH_TEST_LOG"
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform rgdsplus 10.0.0.1 >"$fx/board-both-mismatch.log" 2>&1
    check "/etc/xylem/board wins over /etc/gg/board when both exist (reject)" [ "$?" -ne 0 ]
    check "/etc/xylem/board value wins" has "$fx/board-both-mismatch.log" 'is a mlp1, not a rgdsplus'
    PATH="$fx/bin:$PATH" sh "$leaf/xylem/stage-xylem.sh" --no-build --platform mlp1 10.0.0.1 >"$fx/board-both-match.log" 2>&1
    check "/etc/xylem/board wins over /etc/gg/board when both exist (accept)" has "$SSH_TEST_LOG" init.d/leaf
    unset SSH_BOARD_ETC
    current="stage-portmaster"

    printf '#!/bin/sh\nset -e\n' >"$pak/launch-port.sh"
    sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform rgdsplus --portmaster >"$fx/bad-pak.log" 2>&1
    check "rejects a pak with an unsafe launch log" [ "$?" -ne 0 ]
    check "the pak passes through the log-safety validator" has "$fx/bad-pak.log" LOGSAFE002
    printf '#!/bin/sh\nSDL_JOYSTICK_DEVICE=ignored\n' >"$pak/launch-port.sh"
    sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform rgdsplus --portmaster >"$fx/bad-pak.log" 2>&1
    check "rejects a pak that overwrites the roster" [ "$?" -ne 0 ]
    check "the pak passes through the roster validator" has "$fx/bad-pak.log" ROSTER001
    printf '#!/bin/sh\nset -e\n' >"$leaf/xylem/overlay/emulators/ports/launch.sh"
    sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --platform rgdsplus >"$fx/bad-overlay.log" 2>&1
    check "rejects an unsafe overlay without --games" [ "$?" -ne 0 ]
    check "the assembled runner passes through the log-safety validator" has "$fx/bad-overlay.log" LOGSAFE002
    cp "$xylem/overlay/emulators/ports/launch.sh" "$leaf/xylem/overlay/emulators/ports/launch.sh"

    current="zip-audits"
    for s in audit-pakrat-owned-apps.py audit-build-flags.py \
        validate-shader-coverage.py validate-mlp1-core-payload.py \
        validate-shader-global-scope.py validate-mlp1-retroarch-build.py; do
        cp "$leaf_src/scripts/$s" "$leaf/scripts/"
    done
    cp "$leaf_src/config/mlp1-retroarch-patch-set.txt" \
        "$leaf_src/config/mlp1-shader-coverage-exclusions.json" "$leaf/config/"
    cat >"$fx/bin/docker" <<'EOF'
#!/bin/sh
if [ "${1:-}" = image ] && [ "${2:-}" = inspect ]; then
    echo "UMRK_TARGET_OS=xylem"
    exit 0
fi
exit 1
EOF
    chmod 755 "$fx/bin/docker"
    if ! command -v zip >/dev/null 2>&1; then
        cat >"$fx/bin/zip" <<'EOF'
#!/usr/bin/env python3
import fnmatch, os, sys, zipfile

args = sys.argv[1:]
excludes = []
positional = []
i = 0
while i < len(args):
    a = args[i]
    if a in ("-q", "-X", "-r"):
        i += 1
    elif a == "-x":
        excludes.append(args[i + 1])
        i += 2
    else:
        positional.append(a)
        i += 1

archive, targets = positional[0], positional[1:]
mode = "a" if os.path.exists(archive) else "w"

def is_excluded(rel):
    base = os.path.basename(rel)
    return any(fnmatch.fnmatch(rel, pat) or fnmatch.fnmatch(base, pat) for pat in excludes)

with zipfile.ZipFile(archive, mode, compression=zipfile.ZIP_DEFLATED) as zf:
    existing = set(zf.namelist())
    for target in targets:
        if os.path.isfile(target):
            rel = os.path.relpath(target, ".").replace(os.sep, "/")
            if rel not in existing and not is_excluded(rel):
                zf.write(target, rel)
                existing.add(rel)
        elif os.path.isdir(target):
            for dirpath, dirnames, filenames in os.walk(target):
                dirnames.sort()
                filenames.sort()
                for name in filenames:
                    full = os.path.join(dirpath, name)
                    rel = os.path.relpath(full, ".").replace(os.sep, "/")
                    if rel not in existing and not is_excluded(rel):
                        zf.write(full, rel)
                        existing.add(rel)
EOF
        chmod 755 "$fx/bin/zip"
    fi

    z_ra="$fx/retroarch-builds"
    z_cores="$fx/cores-spruce"
    z_ppsspp="$fx/ppsspp"
    z_n64="$fx/mupen64plus"
    z_img="sha256:1111111111111111111111111111111111111111111111111111111111111111"
    mkdir -p "$z_ra/output/mlp1/bin" "$z_ra/output/mlp1/lib/retroarch" \
        "$z_ra/output/mlp1/shaders" "$z_ra/output/mlp1/assets/ozone" \
        "$z_ra/scripts" "$z_cores/output/mlp1/cores" "$z_cores/output/mlp1/info" \
        "$z_cores/scripts" "$z_ppsspp" "$z_n64" "$JAWAKA_DIR/cmd/jawaka-menu"
    printf 'ELF jawaka-menu enabled\n' >"$JAWAKA_XYLEM_BUILD_DIR/bin/jawaka-menu"
    printf '#define JW_FUGAZI_RESOLVER_ASSEMBLED true\n' >"$JAWAKA_DIR/cmd/jawaka-menu/main.c"
    cat >"$catalog/systems.json" <<'EOF'
{
  "version": 2,
  "platform": "mlp1",
  "systems": [
    {"id": "DC", "default_core": "flycastrophe", "alternate_cores": []},
    {"id": "PSP", "default_core": "ppsspp", "alternate_cores": []},
    {"id": "N64", "default_core": "mupen64plus_standalone", "alternate_cores": []},
    {"id": "PORTS", "default_core": "ports", "alternate_cores": []}
  ]
}
EOF
    cat >"$catalog/cores.json" <<'EOF'
{
  "version": 2,
  "platform": "mlp1",
  "cores": [
    {
      "id": "flycastrophe",
      "type": "retroarch",
      "file_name": "flycastrophe_libretro.so",
      "info_name": "flycastrophe_libretro.info",
      "config_folder": "Flycastrophe",
      "supports_menu": true,
      "platforms": ["mlp1"],
      "status": "packaged"
    },
    {
      "id": "ppsspp",
      "type": "path",
      "path": "emulators/ppsspp/launch.sh",
      "supports_menu": false,
      "platforms": ["mlp1"],
      "status": "packaged"
    },
    {
      "id": "mupen64plus_standalone",
      "type": "path",
      "path": "emulators/mupen64plus/launch.sh",
      "supports_menu": true,
      "platforms": ["mlp1"],
      "status": "packaged"
    },
    {
      "id": "ports",
      "type": "path",
      "path": "emulators/ports/launch.sh",
      "supports_menu": false,
      "platforms": ["mlp1"],
      "status": "packaged"
    }
  ]
}
EOF
    printf 'ELF retroarch\n' >"$z_ra/output/mlp1/bin/retroarch"
    printf 'ELF sdl2\n' >"$z_ra/output/mlp1/lib/retroarch/libSDL2-2.0.so.0"
    printf '#!/bin/sh\nexit 0\n' >"$z_ra/build-mlp1.sh"
    z_ra_app="$z_ra/build/package/RetroArch.pak"
    write_ra_app() {
        mkdir -p "$z_ra_app"
        printf '{"name":"RetroArch","platform":"shared"}\n' >"$z_ra_app/pak.json"
        printf '#!/bin/sh\ncat /etc/xylem/board\n' >"$z_ra_app/launch.sh"
        chmod 755 "$z_ra_app/launch.sh"
    }
    write_ra_app
    printf 'icon\n' >"$z_ra/output/mlp1/assets/ozone/icon.png"
    cat >"$z_ra/scripts/mlp1_shader_bundle.py" <<'EOF'
#!/usr/bin/env python3
import sys
sys.exit(0)
EOF
    cp "$z_ra/scripts/mlp1_shader_bundle.py" "$z_ra/scripts/mlp1_asset_bundle.py"
    chmod 755 "$z_ra/scripts/mlp1_shader_bundle.py" "$z_ra/scripts/mlp1_asset_bundle.py"
    write_ra_manifest() {
        python3 - "$leaf/config/mlp1-retroarch-patch-set.txt" "$z_ra" <<'EOF'
import hashlib, json, sys
from pathlib import Path

patch_file, ra_root = Path(sys.argv[1]), Path(sys.argv[2])
patch_set = next(
    line.strip() for line in patch_file.read_text(encoding="utf-8").splitlines()
    if line.strip() and not line.lstrip().startswith("#")
)
names = [p.strip() for p in patch_set.split(",") if p.strip()]
patches_dir = ra_root / "patches"
patches_dir.mkdir(parents=True, exist_ok=True)
applied = []
patches_sha = {}
for name in names:
    rel = f"mlp1/{name}.patch"
    p = patches_dir / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(f"--- a/{name}\n+++ b/{name}\n", encoding="utf-8")
    applied.append(rel)
    patches_sha[rel] = hashlib.sha256(p.read_bytes()).hexdigest()
sdl_rel = "mlp1/sdl2.patch"
sdl_patch = patches_dir / sdl_rel
sdl_patch.write_text("--- a/sdl2\n+++ b/sdl2\n", encoding="utf-8")
sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
doc = {
    "platform": "mlp1",
    "target_soc": "rk3566",
    "target_cpu": "cortex-a55",
    "build_profile": "release",
    "cflags": "-mcpu=cortex-a55 -mtune=cortex-a55",
    "retroarch_version": "v1.22.2",
    "retroarch_upstream_url": "https://example.invalid/RetroArch.git",
    "source_defaults": {
        "retroarch_version": "v1.22.2",
        "retroarch_upstream_url": "https://example.invalid/RetroArch.git",
    },
    "configure_flags": ["--enable-ssl"],
    "patch_controls": {"MLP1_PATCH_SET": patch_set},
    "patches_applied": applied,
    "patches_sha256": patches_sha,
    "build_inputs_sha256": {"build-mlp1.sh": sha(ra_root / "build-mlp1.sh")},
    "output_binary_sha256": sha(ra_root / "output/mlp1/bin/retroarch"),
    "runpath": "$ORIGIN/../lib/retroarch",
    "sdl2": {
        "patches_sha256": {sdl_rel: sha(sdl_patch)},
        "output_library_sha256": sha(ra_root / "output/mlp1/lib/retroarch/libSDL2-2.0.so.0"),
    },
}
(ra_root / "output/mlp1/build-manifest.json").write_text(json.dumps(doc), encoding="utf-8")
EOF
    }
    write_ra_manifest
    write_shader_manifest() {
        cat >"$z_ra/output/mlp1/shaders/manifest.json" <<'EOF'
{
  "presets": [
    {"path": "leaf-recommended/one.glslp", "qualification": "recommended", "intended_systems": ["DC"]},
    {"path": "leaf-recommended/two.glslp", "qualification": "recommended", "intended_systems": ["DC"]}
  ]
}
EOF
    }
    write_shader_manifest
    printf 'ELF flycastrophe\n' >"$z_cores/output/mlp1/cores/flycastrophe_libretro.so"
    printf 'display_name = "Flycastrophe"\n' >"$z_cores/output/mlp1/info/flycastrophe_libretro.info"
    write_cores_report() {
        python3 - "$z_cores/output/mlp1/cores/flycastrophe_libretro.so" \
            "$z_cores/output/mlp1/build-report.json" "${1:-complete}" <<'EOF'
import hashlib, json, sys
from pathlib import Path

core_path, report_path, lib_status = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
doc = {
    "version": 2,
    "platform": "mlp1",
    "status": "passed",
    "library_name_status": lib_status,
    "cores": [
        {
            "core": "flycastrophe",
            "core_file": "flycastrophe_libretro.so",
            "sha256": hashlib.sha256(core_path.read_bytes()).hexdigest(),
            "status": "built",
            "library_name": "Flycastrophe",
            "library_name_source": "container",
        }
    ],
}
report_path.write_text(json.dumps(doc), encoding="utf-8")
EOF
    }
    write_cores_report complete
    cat >"$z_cores/scripts/mlp1-core-report.py" <<'EOF'
#!/usr/bin/env python3
import json, sys
from pathlib import Path

report = Path(sys.argv[sys.argv.index("--report") + 1])
doc = json.loads(report.read_text(encoding="utf-8"))
for row in doc["cores"]:
    print(f"{row['core']}\t{row['core_file']}\t{row['sha256']}")
EOF
    chmod 755 "$z_cores/scripts/mlp1-core-report.py"
    printf '#!/bin/sh\nexit 0\n' >"$z_ppsspp/launch.sh"
    chmod 755 "$z_ppsspp/launch.sh"
    printf '{"platform":"mlp1","target_soc":"rk3566","target_cpu":"cortex-a55","build_profile":"release","cflags":"-mcpu=cortex-a55 -mtune=cortex-a55"}\n' >"$z_ppsspp/manifest.json"
    printf '#!/bin/sh\nexit 0\n' >"$z_n64/launch.sh"
    chmod 755 "$z_n64/launch.sh"
    printf '{"platform":"mlp1","target_soc":"rk3566","target_cpu":"cortex-a55","build_profile":"release","cflags":"-mcpu=cortex-a55 -mtune=cortex-a55"}\n' >"$z_n64/manifest.json"

    write_board_manifests() {
        board="$1"
        soc="rk3566"
        [ "$board" != rgdsplus ] || soc="rk3568"
        printf '{"platform":"%s","target_soc":"%s","target_cpu":"cortex-a55","build_profile":"release","cflags":"-mcpu=cortex-a55 -mtune=cortex-a55"}\n' \
            "$board" "$soc" >"$JAWAKA_XYLEM_BUILD_DIR/build-manifest.json"
        for spec in \
            "CentralScrutinizer:CentralScrutinizer.pak" \
            "Thing-File:Thing-File.pak" \
            "Fugazi:Fugazi.pak" \
            "joes-calibrage:Joe's Calibrage.pak"; do
            repo=${spec%%:*}
            pak_name=${spec#*:}
            bdir="$XYLEM_PAKS_WORKSPACE/$repo/build/$board/package/$pak_name"
            printf '{"name":"%s","platform":"%s","pak_version":"0.2.0"}\n' "$repo" "$board" >"$bdir/pak.json"
            printf '{"platform":"%s","target_soc":"%s","target_cpu":"cortex-a55","build_profile":"release","cflags":"-mcpu=cortex-a55 -mtune=cortex-a55"}\n' \
                "$board" "$soc" >"$bdir/build-manifest.json"
        done
    }

    run_zip_audit() {
        PATH="$fx/bin:$PATH" \
        TOOLCHAIN_IMAGE="$z_img" \
        LEAF_RELEASE_VERSION=1.0.0 \
        RETROARCH_BUILDS_DIR="$z_ra" \
        CORES_SPRUCE_DIR="$z_cores" \
        PPSSPP_PACKAGE="$z_ppsspp" \
        MLP1_MUPEN64PLUS_PACKAGE="$z_n64" \
            sh "$leaf/xylem/make-xylem-zip.sh" "$@"
    }

    for p in mlp1 rgdsplus; do
        write_board_manifests "$p"
        run_zip_audit --platform "$p" --no-build --games --bundled --cores all --emulators mupen64plus >"$fx/zip-good-$p.log" 2>&1
        check "good zip payload passes all audits ($p)" [ "$?" -eq 0 ]
        check "wrote zip for good payload ($p)" [ -f "$leaf/build/release/xylem/Leaf-1.0.0-xylem-$p.zip" ]
    done

    # Refusal 1: Pak Rat-owned app staged in Apps/.
    write_board_manifests mlp1
    mkdir -p "$fx/pakrat/DiscoBoy.pak"
    printf '{"name":"DiscoBoy"}\n' >"$fx/pakrat/DiscoBoy.pak/pak.json"
    rm -f "$leaf/build/release/xylem/Leaf-1.0.0-xylem-mlp1.zip"
    run_zip_audit --platform mlp1 --no-build --pak "$fx/pakrat/DiscoBoy.pak" >"$fx/zip-pakrat.log" 2>&1
    check "zip refuses Pak Rat-owned app in Apps/" [ "$?" -ne 0 ]
    check "names the Pak Rat-owned pak" has "$fx/zip-pakrat.log" 'DiscoBoy.pak'
    check "does not write zip when Pak Rat audit refuses" [ ! -e "$leaf/build/release/xylem/Leaf-1.0.0-xylem-mlp1.zip" ]

    # Refusal 2: packaged path core missing its file when requested.
    rm -f "$z_ppsspp/launch.sh" "$leaf/build/release/xylem/Leaf-1.0.0-xylem-mlp1.zip"
    run_zip_audit --platform mlp1 --no-build --games --cores flycastrophe >"$fx/zip-path-core.log" 2>&1
    check "zip refuses missing packaged path core" [ "$?" -ne 0 ]
    check "names the missing path core" has "$fx/zip-path-core.log" 'ppsspp'
    printf '#!/bin/sh\nexit 0\n' >"$z_ppsspp/launch.sh"
    chmod 755 "$z_ppsspp/launch.sh"

    # Refusal 3: shader coverage failure with --cores all.
    printf '{"presets":[{"path":"leaf-recommended/one.glslp","qualification":"recommended","intended_systems":["DC"]}]}\n' \
        >"$z_ra/output/mlp1/shaders/manifest.json"
    run_zip_audit --platform mlp1 --no-build --games --cores all >"$fx/zip-shader-cov.log" 2>&1
    check "zip refuses uncovered system with --cores all" [ "$?" -ne 0 ]
    check "names the uncovered system" has "$fx/zip-shader-cov.log" 'DC (1)'
    write_shader_manifest

    # Refusal 4: core payload verification failure with --cores all.
    write_cores_report pending
    run_zip_audit --platform mlp1 --no-build --games --cores all >"$fx/zip-core-payload.log" 2>&1
    check "zip refuses unverified core payload with --cores all" [ "$?" -ne 0 ]
    check "names the core payload failure" has "$fx/zip-core-payload.log" 'not verified'
    write_cores_report complete

    # Refusal 5: global shader scope refusal with --bundled.
    write_board_manifests rgdsplus
    printf '{"name":"Fugazi","platform":"rgdsplus","pak_version":"0.1.0"}\n' \
        >"$XYLEM_PAKS_WORKSPACE/Fugazi/build/rgdsplus/package/Fugazi.pak/pak.json"
    run_zip_audit --platform rgdsplus --no-build --bundled >"$fx/zip-global-scope.log" 2>&1
    check "zip refuses older Fugazi with enabled global shader scope" [ "$?" -ne 0 ]
    check "names the Fugazi floor" has "$fx/zip-global-scope.log" '0.2.0'
    write_board_manifests rgdsplus

    # Refusal 6: build flags error refuses; warning prints and passes.
    printf '{"platform":"rgdsplus","target_soc":"rk3568","target_cpu":"cortex-a53","build_profile":"release","cflags":"-mcpu=cortex-a55 -mtune=cortex-a55"}\n' \
        >"$JAWAKA_XYLEM_BUILD_DIR/build-manifest.json"
    run_zip_audit --platform rgdsplus --no-build --bundled >"$fx/zip-flags-err.log" 2>&1
    check "zip refuses build-flag errors" [ "$?" -ne 0 ]
    check "names the failing build-flag field" has "$fx/zip-flags-err.log" 'target_cpu'
    printf '{"platform":"rgdsplus","target_soc":"rk3568","target_cpu":"cortex-a55","cflags":"-mcpu=cortex-a55 -mtune=cortex-a55"}\n' \
        >"$JAWAKA_XYLEM_BUILD_DIR/build-manifest.json"
    run_zip_audit --platform rgdsplus --no-build --bundled >"$fx/zip-flags-warn.log" 2>&1
    check "zip allows build-flag warnings" [ "$?" -eq 0 ]
    check "prints build-flag warnings" has "$fx/zip-flags-warn.log" 'warning:.*missing build_profile'
    write_board_manifests mlp1

    # The game recorder: only the pinned one, whole, and never missing from a zip.
    write_board_manifests mlp1
    stage_plain() { sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build; }
    rec="$leaf/build/stage/mlp1-xylem/package/.system/leaf/platforms/mlp1/bin/leaf-recorder"
    write_recorder mlp1 'ELF another recorder'
    stage_plain >"$fx/rec-other.log" 2>&1
    check "stage-xylem refuses a recorder that isn't the pinned one" [ "$?" -ne 0 ]
    check "says what to build instead" has "$fx/rec-other.log" 'run make package at 0123456789'
    LEAF_RECORDER_PACKAGE="$LEAF_RECORDER_DIR/dist/leaf-recorder-0.1.0-mlp1.zip" stage_plain >"$fx/rec-named.log" 2>&1
    check "stages another recorder that is named" [ "$?" -eq 0 ]
    check "and says that it isn't the pinned one" has "$fx/rec-named.log" "isn't the one"
    LEAF_RECORDER_PACKAGE="$LEAF_RECORDER_DIR/dist/leaf-recorder-0.1.0-mlp1.zip" \
        run_zip_audit --platform mlp1 --no-build --games --cores all >"$fx/rec-zip-other.log" 2>&1
    check "zip refuses a recorder that isn't the pinned one" [ "$?" -ne 0 ]
    check "names that recorder" has "$fx/rec-zip-other.log" 'bin/leaf-recorder: not the one'
    write_recorder mlp1 'ELF recorder' licenses/FFmpeg-LGPL-2.1.txt
    stage_plain >"$fx/rec-licence.log" 2>&1
    check "stage-xylem refuses a recorder without FFmpeg's licence" [ "$?" -ne 0 ]
    check "names the missing licence" has "$fx/rec-licence.log" 'it lacks licenses/FFmpeg-LGPL-2.1.txt'
    mv "$LEAF_RECORDER_DIR" "$LEAF_RECORDER_DIR.away"
    stage_plain >"$fx/rec-none.log" 2>&1
    check "stages without a recorder when none is built" [ "$?" -eq 0 ]
    check "says that Leaf can't record then" has "$fx/rec-none.log" "can't record games"
    check "and leaves none from before in the payload" [ ! -e "$rec" ]
    run_zip_audit --platform mlp1 --no-build --games --cores all >"$fx/rec-zip-none.log" 2>&1
    check "zip with --games refuses a missing recorder" [ "$?" -ne 0 ]
    check "names the missing recorder" has "$fx/rec-zip-none.log" 'missing .*bin/leaf-recorder'
    check "writes no zip without it" [ ! -e "$leaf/build/release/xylem/Leaf-1.0.0-xylem-mlp1.zip" ]
    mv "$LEAF_RECORDER_DIR.away" "$LEAF_RECORDER_DIR"
    write_recorder mlp1 'ELF recorder'

    # stage-xylem.sh refuses --games without a xylem RetroArch.pak.
    stage_games() {
        RETROARCH_BUILDS_DIR="$z_ra" CORES_SPRUCE_DIR="$z_cores" PPSSPP_PACKAGE="$z_ppsspp" \
            sh "$leaf/xylem/stage-xylem.sh" --assemble-only --no-build --games --cores flycastrophe
    }
    rm -r "$z_ra_app"
    stage_games >"$fx/ra-app-missing.log" 2>&1
    check "stage-xylem refuses a missing RetroArch.pak" [ "$?" -ne 0 ]
    check "names the missing RetroArch.pak" has "$fx/ra-app-missing.log" 'no RetroArch.pak at'
    write_ra_app
    printf '#!/bin/sh\nexit 0\n' >"$z_ra_app/launch.sh"
    stage_games >"$fx/ra-app-old.log" 2>&1
    check "stage-xylem refuses a RetroArch.pak from before xylem" [ "$?" -ne 0 ]
    check "names the old RetroArch.pak" has "$fx/ra-app-old.log" 'is an old build'
    write_ra_app

    # RetroArch linked against libavcodec is refused by stage-xylem.sh.
    printf 'ELF retroarch libavcodec.so.60\n' >"$z_ra/output/mlp1/bin/retroarch"
    write_ra_manifest
    stage_games >"$fx/ra-ffmpeg.log" 2>&1
    check "stage-xylem refuses RetroArch linked against libavcodec" [ "$?" -ne 0 ]
    check "names libavcodec in refusal" has "$fx/ra-ffmpeg.log" 'libavcodec'

    current="source-archives"
    sfx="$BASE/source-archives"
    sleaf="$sfx/leaf"
    sout="$sfx/out"
    ds_repo="$sfx/DSperate-pak"
    yb_repo="$sfx/Yabadabadoo-pak"
    ys_repo="$sfx/Yabasanshiro-standalone"
    cs_repo="$sfx/Cores-spruce"
    rec_repo="$sfx/leaf-recorder"
    mkdir -p "$sleaf/xylem" "$sleaf/config" "$sout" "$ds_repo" "$yb_repo" "$ys_repo" "$cs_repo/scripts" "$rec_repo/build/src"
    cp "$xylem/make-xylem-zip.sh" "$xylem/make-source-archives.sh" "$sleaf/xylem/"
    cat >"$sfx/write-tar.py" <<'EOF'
import io, os, sys, tarfile

out, top, payload = sys.argv[1], sys.argv[2], sys.argv[3]
add_git = len(sys.argv) > 4 and sys.argv[4] == "1"
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
with tarfile.open(out, "w:gz") as tf:
    data = (payload + "\n").encode("utf-8")
    info = tarfile.TarInfo(f"{top}/README.txt")
    info.size = len(data)
    info.mtime = 0
    tf.addfile(info, io.BytesIO(data))
    if add_git:
        gdata = b"ref: refs/heads/main\n"
        ginfo = tarfile.TarInfo(f"{top}/.git/HEAD")
        ginfo.size = len(gdata)
        ginfo.mtime = 0
        tf.addfile(ginfo, io.BytesIO(gdata))
EOF
    printf 'dist-source:\n\tpython3 "$(FAKE_TAR_HELPER)" build/dist/dsperate-corresponding-source.tar.gz dsperate "$${FAKE_ARCHIVE_PAYLOAD:-v1}" "$${FAKE_GIT_DSPERATE:-0}"\n' >"$ds_repo/Makefile"
    printf 'tracked\n' >"$ds_repo/tracked.txt"
    printf 'dist-source:\n\tpython3 "$(FAKE_TAR_HELPER)" build/dist/yabadabadoo-pak-source.tar.gz yabadabadoo "$${FAKE_ARCHIVE_PAYLOAD:-v1}" "$${FAKE_GIT_YABADABADOO:-0}"\n' >"$yb_repo/Makefile"
    # YabaSanshiro's own target puts the archive, named for its version, in OUTPUT_DIR
    printf 'dist-source:\n\ttest -z "$${FAKE_NO_YABASANSHIRO:-}"\n\tpython3 "$(FAKE_TAR_HELPER)" "$${OUTPUT_DIR:-output}/yabasanshiro-standalone-9.9-mlp1-source.tar.gz" yabasanshiro "$${FAKE_ARCHIVE_PAYLOAD:-v1}"\n' >"$ys_repo/Makefile"
    cat >"$cs_repo/scripts/mlp1-flycastrophe-source.sh" <<'EOF'
#!/bin/sh
set -eu
python3 "${FAKE_TAR_HELPER:?}" "$1" flycastrophe "${FAKE_ARCHIVE_PAYLOAD:-v1}" "${FAKE_GIT_FLYCASTROPHE:-0}"
EOF
    chmod 755 "$cs_repo/scripts/mlp1-flycastrophe-source.sh"
    sgit() {
        _repo="$1"
        shift
        git -C "$_repo" -c user.name=test -c user.email=test@example.invalid "$@"
    }
    # The recorder: its FFmpeg is in build/src, as after a build
    printf 'ffmpeg release\n' >"$sfx/ffmpeg-9.8.7.tar.xz"
    cp "$sfx/ffmpeg-9.8.7.tar.xz" "$rec_repo/build/src/"
    ff_sha=$(sha256sum "$sfx/ffmpeg-9.8.7.tar.xz" | awk '{print $1}')
    printf 'VERSION=0.1.0\nFFMPEG_VERSION=9.8.7\nFFMPEG_URL=file://%s\nFFMPEG_SHA256=%s\n' \
        "$sfx/ffmpeg-9.8.7.tar.xz" "$ff_sha" >"$rec_repo/versions.env"
    printf 'build/\n' >"$rec_repo/.gitignore"
    printf 'pinned\n' >"$rec_repo/program.c"
    for _r in "$ds_repo" "$yb_repo" "$ys_repo" "$cs_repo" "$rec_repo"; do
        sgit "$_r" init -q
        sgit "$_r" remote add origin "https://example.invalid/${_r##*/}.git"
        sgit "$_r" add .
        sgit "$_r" commit -qm "fixture"
    done
    ds_commit=$(sgit "$ds_repo" rev-parse HEAD)
    yb_commit=$(sgit "$yb_repo" rev-parse HEAD)
    ys_commit=$(sgit "$ys_repo" rev-parse HEAD)
    cs_commit=$(sgit "$cs_repo" rev-parse HEAD)
    rec_commit=$(sgit "$rec_repo" rev-parse HEAD)
    export LEAF_RECORDER_DIR="$rec_repo" YABASANSHIRO_STANDALONE_DIR="$ys_repo"
    printf 'RECORDER_VERSION=0.1.0\nRECORDER_COMMIT=%s\nRECORDER_SHA256=%s\n' "$rec_commit" "$ff_sha" \
        >"$sleaf/config/leaf-recorder.lock"
    # The checkout has moved on since the pin, and has an edit
    printf 'newer\n' >"$rec_repo/program.c"
    sgit "$rec_repo" commit -qam "newer"
    printf 'edited\n' >"$rec_repo/program.c"
    # Untracked files in a checkout are allowed.
    printf 'scratch\n' >"$ds_repo/untracked.tmp"

    foreign_line="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  Leaf-0.15.0-xylem-mlp1.zip"
    printf '%s\n' "$foreign_line" >"$sout/SHA256SUMS"
    # The folder with the ZIPs, which only gets a copy of SOURCES.txt
    szips="$sfx/zips"
    mkdir -p "$szips"
    printf '%s\n' "$foreign_line" >"$szips/SHA256SUMS"
    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=run1 \
        LEAF_RELEASE_VERSION=0.15.0 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" --out "$sout" --list-to "$szips" >"$sfx/run1.log" 2>&1
    check "collects all five source archives" [ "$?" -eq 0 ]
    check "writes DSperate archive with release version" [ -f "$sout/Leaf-0.15.0-source-dsperate.tar.gz" ]
    check "writes Yabadabadoo archive with release version" [ -f "$sout/Leaf-0.15.0-source-yabadabadoo.tar.gz" ]
    check "writes YabaSanshiro archive with release version" [ -f "$sout/Leaf-0.15.0-source-yabasanshiro.tar.gz" ]
    check "leaves YabaSanshiro's checkout as it was" [ ! -e "$ys_repo/output" ]
    check "writes Flycastrophe archive with release version" [ -f "$sout/Leaf-0.15.0-source-flycastrophe.tar.gz" ]
    check "writes the recorder's archive with release version" [ -f "$sout/Leaf-0.15.0-source-leaf-recorder.tar.gz" ]
    mkdir -p "$sfx/rec-tree"
    tar -xzf "$sout/Leaf-0.15.0-source-leaf-recorder.tar.gz" -C "$sfx/rec-tree"
    check "the recorder's source is the pinned commit's" \
        same "$(cat "$sfx/rec-tree/leaf-recorder-0.1.0/program.c")" pinned
    check "FFmpeg's release is where the recorder's build looks" \
        cmp "$sfx/ffmpeg-9.8.7.tar.xz" "$sfx/rec-tree/leaf-recorder-0.1.0/build/src/ffmpeg-9.8.7.tar.xz"
    check "doesn't download an FFmpeg that is there" lacks "$sfx/run1.log" 'downloading'
    check "writes Leaf-VERSION-SOURCES.txt" [ -f "$sout/Leaf-0.15.0-SOURCES.txt" ]
    check "SOURCES.txt records DSperate license and commit" \
        sh -c 'grep -q "GPL-3.0-or-later" "$1" && grep -q "$2" "$1"' sh "$sout/Leaf-0.15.0-SOURCES.txt" "$ds_commit"
    check "SOURCES.txt records Yabadabadoo license and commit" \
        sh -c 'grep -q "GPL-2.0-or-later" "$1" && grep -q "$2" "$1"' sh "$sout/Leaf-0.15.0-SOURCES.txt" "$yb_commit"
    check "SOURCES.txt records YabaSanshiro license and commit" \
        sh -c 'grep -q "^YabaSanshiro is licensed under GPL-2.0\.$" "$1" && grep -q "$2" "$1"' sh "$sout/Leaf-0.15.0-SOURCES.txt" "$ys_commit"
    check "SOURCES.txt records Flycastrophe license and commit" \
        sh -c 'grep -q "GPL-2.0-only" "$1" && grep -q "$2" "$1"' sh "$sout/Leaf-0.15.0-SOURCES.txt" "$cs_commit"
    check "SOURCES.txt records the recorder's licences, commit and FFmpeg" \
        sh -c 'grep -q "MIT.*FFmpeg 9.8.7.*LGPL-2.1-or-later" "$1" && grep -q "$2" "$1" && grep -q "file://$3" "$1"' \
        sh "$sout/Leaf-0.15.0-SOURCES.txt" "$rec_commit" "$sfx/ffmpeg-9.8.7.tar.xz"
    s_releases=https://github.com/Utility-Muffin-Research-Kitchen/leaf-sources/releases
    check "SOURCES.txt links to the release in leaf-sources" \
        grep -qxF "Download them from $s_releases/tag/v0.15.0" "$sout/Leaf-0.15.0-SOURCES.txt"
    for _p in dsperate yabadabadoo yabasanshiro flycastrophe leaf-recorder; do
        check "SOURCES.txt links to the archive of $_p" \
            grep -qxF "Download: $s_releases/download/v0.15.0/Leaf-0.15.0-source-$_p.tar.gz" \
            "$sout/Leaf-0.15.0-SOURCES.txt"
    done
    check "puts the same SOURCES.txt with the ZIPs" \
        cmp "$sout/Leaf-0.15.0-SOURCES.txt" "$szips/Leaf-0.15.0-SOURCES.txt"
    check "puts nothing else with the ZIPs" \
        same "$(ls "$szips" | tr '\n' ' ')" "Leaf-0.15.0-SOURCES.txt SHA256SUMS "
    check "leaves the ZIPs' SHA256SUMS as it was" same "$(cat "$szips/SHA256SUMS")" "$foreign_line"
    check "SHA256SUMS keeps foreign lines" has "$sout/SHA256SUMS" "^$foreign_line\$"
    check "SHA256SUMS lists all five archives plus the foreign line" \
        same "$(wc -l <"$sout/SHA256SUMS" | tr -d ' ')" 6
    ds_sha1=$(sha256sum "$sout/Leaf-0.15.0-source-dsperate.tar.gz" | awk '{print $1}')
    check "SHA256SUMS records run 1 DSperate digest" has "$sout/SHA256SUMS" "^$ds_sha1  Leaf-0.15.0-source-dsperate\\.tar\\.gz\$"

    rec_sha1=$(sha256sum "$sout/Leaf-0.15.0-source-leaf-recorder.tar.gz" | awk '{print $1}')
    # A broken copy in build/src is passed over for a download
    printf 'broken\n' >"$rec_repo/build/src/ffmpeg-9.8.7.tar.xz"
    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=run2 \
        LEAF_RELEASE_VERSION=0.15.0 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" --out "$sout" >"$sfx/run2.log" 2>&1
    check "second run succeeds with untracked dist outputs present" [ "$?" -eq 0 ]
    check "downloads FFmpeg when build/src has no good copy" has "$sfx/run2.log" 'downloading file://'
    check "the same commit and FFmpeg give the same archive" has "$sout/SHA256SUMS" "^$rec_sha1  Leaf-0.15.0-source-leaf-recorder\\.tar\\.gz\$"
    ds_sha2=$(sha256sum "$sout/Leaf-0.15.0-source-dsperate.tar.gz" | awk '{print $1}')
    check "second run writes updated archive content" [ "$ds_sha1" != "$ds_sha2" ]
    check "second run keeps foreign SHA256SUMS line" has "$sout/SHA256SUMS" "^$foreign_line\$"
    check "second run replaces its own SHA256SUMS lines without duplicates" \
        same "$(wc -l <"$sout/SHA256SUMS" | tr -d ' ')" 6
    check "second run updates DSperate digest in SHA256SUMS" has "$sout/SHA256SUMS" "^$ds_sha2  Leaf-0.15.0-source-dsperate\\.tar\\.gz\$"
    check "second run drops the stale DSperate digest" lacks "$sout/SHA256SUMS" "$ds_sha1"

    # A beta, in the default folder and with no copy of the list
    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=beta \
        LEAF_RELEASE_VERSION=0.15.0-beta.2 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" >"$sfx/beta.log" 2>&1
    check "collects a beta's archives in build/release/sources" [ "$?" -eq 0 ]
    check "a beta's SOURCES.txt links to the beta's release" \
        grep -qxF "Download them from $s_releases/tag/v0.15.0-beta.2" \
        "$sleaf/build/release/sources/Leaf-0.15.0-beta.2-SOURCES.txt"
    check "a beta's archives are linked by its tag and name" \
        grep -qxF "Download: $s_releases/download/v0.15.0-beta.2/Leaf-0.15.0-beta.2-source-dsperate.tar.gz" \
        "$sleaf/build/release/sources/Leaf-0.15.0-beta.2-SOURCES.txt"
    check "makes no folder for the ZIPs by itself" [ ! -e "$sleaf/build/release/xylem" ]

    printf 'dirty\n' >>"$ds_repo/tracked.txt"
    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=run3 \
        LEAF_RELEASE_VERSION=0.15.0 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" --out "$sfx/out-dirty" >"$sfx/dirty.log" 2>&1
    check "refuses a repository with a tracked change" [ "$?" -ne 0 ]
    check "reports tracked changes in the dirty repo" has "$sfx/dirty.log" 'tracked git changes'
    check "writes no archive when a repo is dirty" [ ! -e "$sfx/out-dirty/Leaf-0.15.0-source-dsperate.tar.gz" ]
    sgit "$ds_repo" checkout -- tracked.txt

    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=run4 FAKE_GIT_FLYCASTROPHE=1 \
        LEAF_RELEASE_VERSION=0.15.0 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" --out "$sfx/out-git" >"$sfx/git.log" 2>&1
    check "refuses an archive containing a .git entry" [ "$?" -ne 0 ]
    check "explains the .git rejection" has "$sfx/git.log" '\.git'
    check "writes no archive when one contains .git" [ ! -e "$sfx/out-git/Leaf-0.15.0-source-flycastrophe.tar.gz" ]

    # As when its checkout has no package, or another build's source
    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=run4 FAKE_NO_YABASANSHIRO=1 \
        LEAF_RELEASE_VERSION=0.15.0 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" --out "$sfx/out-yabasanshiro" >"$sfx/yabasanshiro.log" 2>&1
    check "stops when YabaSanshiro's source can't be archived" [ "$?" -ne 0 ]
    check "writes no archive without YabaSanshiro's" [ ! -e "$sfx/out-yabasanshiro" ]

    printf 'another release\n' >"$sfx/ffmpeg-9.8.7.tar.xz"
    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=run5 \
        LEAF_RELEASE_VERSION=0.15.0 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" --out "$sfx/out-ffmpeg" >"$sfx/ffmpeg.log" 2>&1
    check "refuses an FFmpeg that isn't the pinned one" [ "$?" -ne 0 ]
    check "names the wrong checksum" has "$sfx/ffmpeg.log" 'wrong checksum'
    check "writes no archive with a wrong FFmpeg" [ ! -e "$sfx/out-ffmpeg" ]

    sed -i 's/^RECORDER_COMMIT=.*/RECORDER_COMMIT=0123456789abcdef0123456789abcdef01234567/' "$sleaf/config/leaf-recorder.lock"
    FAKE_TAR_HELPER="$sfx/write-tar.py" FAKE_ARCHIVE_PAYLOAD=run6 \
        LEAF_RELEASE_VERSION=0.15.0 \
        DSPERATE_PAK_DIR="$ds_repo" YABADABADOO_PAK_DIR="$yb_repo" CORES_SPRUCE_DIR="$cs_repo" \
        sh "$sleaf/xylem/make-source-archives.sh" --out "$sfx/out-pin" >"$sfx/pin.log" 2>&1
    check "refuses a recorder checkout without the pinned commit" [ "$?" -ne 0 ]
    check "names the missing commit" has "$sfx/pin.log" 'no commit 0123456'
}

if [ "${1:-}" = ports ]; then
    ports_tests
    echo "xylem ports and staging: $passed passed, $failed failed"
    [ "$failed" -eq 0 ]
    exit "$?"
fi

FAKE="${FAKE:?}"
export POWER_REQUEST="${POWER_REQUEST:?}"
busybox 2>&1 | head -n 1

# A fixture: the card layout, a fake mount table (root and a vfat /boot are
# persistent), a fake uptime, and stubs that log to $fx/events. The barrier
# runs under env -i, so the stubs carry the fixture path themselves.
#   setup NAME [PLATFORM]
setup() {
    current="$1"
    fx="$BASE/$1"
    l="$fx/root/.system/leaf/platforms/${2:-mlp1}/launcher"
    STATE="$fx/run/leaf-xylem"
    LOGF="$fx/root/.userdata/${2:-mlp1}/logs/leaf-xylem-session.log"
    mkdir -p "$fx/run" "$fx/tmp" "$fx/stub" "$l/bin" "$l/lib" "$l/res/themes" "$l/res/assets"
    : >"$l/res/font.ttf"
    cp "$FAKE" "$l/bin/jawakad"
    printf '#!/bin/sh\nexit 0\n' >"$l/bin/jawaka-launcher"
    cp "$l/bin/jawaka-launcher" "$l/bin/jawaka-menu"
    # Jawaka's full screens (jawaka-osd --screen NAME): say which, with what
    # environment, and stay until TERM (10 s at most).
    cat >"$l/bin/jawaka-osd" <<'EOF'
#!/bin/sh
fx="${FIXTURE:?}"
echo "screen $2" >>"$fx/events"
env | sort >"$fx/screen-env.$2"
trap 'echo "screen-stop $2" >>"$fx/events"; exit 0' TERM
n=0
while [ "$n" -lt 100 ]; do sleep .1; n=$((n + 1)); done
EOF
    chmod +x "$l/bin/jawakad" "$l/bin/jawaka-launcher" "$l/bin/jawaka-menu" "$l/bin/jawaka-osd"
    printf '100.00 50.00\n' >"$fx/uptime"
    cat >"$fx/mountinfo" <<'EOF'
18 1 179:2 / / rw,relatime - ext4 /dev/root rw
19 18 0:5 / /dev rw,relatime - devtmpfs devtmpfs rw
21 18 0:20 / /run rw,nosuid,nodev - tmpfs tmpfs rw
22 18 0:21 / /tmp rw - tmpfs tmpfs rw
30 18 179:1 / /boot rw,relatime - vfat /dev/mmcblk1p1 rw
EOF
    : >"$fx/events"
    cat >"$fx/stub/common" <<'EOF'
fx=@FX@
alive() { s="$(cat "/proc/$1/stat" 2>/dev/null)" || return 1; s="${s##*) }"; [ "${s%% *}" != Z ]; }
gone_check() {
    for p in $(cat "$fx/game.pid" "$fx/must-be-gone" 2>/dev/null); do
        ! alive "$p" || echo "ASSERT pid $p alive at $1" >>"$fx/events"
    done
}
EOF
    cat >"$fx/stub/sync" <<'EOF'
#!/bin/sh
. @FX@/stub/common
echo "sync $*" >>"$fx/events"
{
    echo "PATH=$PATH"
    echo "LD_LIBRARY_PATH=${LD_LIBRARY_PATH:-}"
    echo "FIXTURE=${FIXTURE:-}"
    echo "cwd=$(pwd)"
    echo "parent=$(tr '\0' ' ' <"/proc/$PPID/cmdline")"
} >"$fx/barrier-env"
gone_check sync
EOF
    cat >"$fx/stub/mount" <<'EOF'
#!/bin/sh
. @FX@/stub/common
echo "mount $*" >>"$fx/events"
for point; do :; done
if [ "$(cat "$fx/busy-once" 2>/dev/null)" = "$point" ]; then
    rm -f "$fx/busy-once"
    echo "mount: $point: busy" >&2
    exit 1
fi
awk -v p="$point" '$5 == p { $6 = "ro"; $NF = "ro" } { print }' "$fx/mountinfo" >"$fx/mountinfo.new" &&
    mv "$fx/mountinfo.new" "$fx/mountinfo"
EOF
    cat >"$fx/stub/busybox" <<'EOF'
#!/bin/sh
. @FX@/stub/common
case "$1" in poweroff|reboot) ;; *) exec /bin/busybox "$@" ;; esac
echo "busybox $*" >>"$fx/events"
awk '$3 !~ /^0:/ && ($6 ~ /(^|,)rw(,|$)/ || $NF ~ /(^|,)rw(,|$)/) { bad = 1 } END { exit bad }' \
    "$fx/mountinfo" || echo "ASSERT writable mount at power" >>"$fx/events"
gone_check power
EOF
    sed -i "s|@FX@|$fx|g" "$fx/stub/common" "$fx/stub/sync" "$fx/stub/mount" "$fx/stub/busybox"
    chmod +x "$fx/stub/sync" "$fx/stub/mount" "$fx/stub/busybox"
    POWER_PATH_OVERRIDE=""
    POWER_STOP_OVERRIDE=""
    PROC_OVERRIDE=""
}

session() {
    env FIXTURE="$fx" TMPDIR="$fx/tmp" \
        LEAF_XYLEM_ROOT="$fx/root" LEAF_XYLEM_RUN_DIR="$fx/run" \
        LEAF_XYLEM_KMSG="$fx/kmsg" LEAF_XYLEM_UPTIME="$fx/uptime" \
        LEAF_XYLEM_MOUNTINFO="$fx/mountinfo" LEAF_XYLEM_PROC="${PROC_OVERRIDE:-/proc}" \
        LEAF_XYLEM_POWER_PATH="${POWER_PATH_OVERRIDE:-$fx/stub:/usr/sbin:/usr/bin:/sbin:/bin}" \
        LEAF_XYLEM_POWER_STOP="$POWER_STOP_OVERRIDE" \
        LEAF_XYLEM_COMPOSITOR_WAIT_S=0 LEAF_XYLEM_RESTART_DELAY_S=0 \
        LEAF_XYLEM_BARRIER_RETRY_S=1 \
        timeout 60 /bin/sh "$SESSION" "$@"
}

closed() { printf 'sync;mount -o remount,ro /boot;mount -o remount,ro /;sync;busybox %s -f;' "$1"; }

# ── A power-off: the whole handshake ────────────────────────────────────────
setup poweroff
echo poweroff >"$fx/plan"
session start
rc=$?
dir="$(start_dir 1)"
check "the session ends once the kernel call returns (a stub here)" [ "$rc" -eq 1 ]
check "sync, every persistent mount read-only (later mounts first), sync, power" \
    same "$(power_events)" "$(closed poweroff)"
check "the stubs saw nothing writable at power" lacks "$fx/events" ASSERT
check "the request directory is the session's, in the run dir" \
    same "${dir%.*}" "$fx/run/umrk-power"
check "ready holds 1 and a newline" same "$(od -An -c "$dir/ready" | tr -d ' ')" '1\n'
check "the request directory is mode 0700" same "$(stat -c %a "$dir")" 700
check "jawakad published poweroff" same "$(cat "$dir/request")" poweroff
check "jawakad published complete" [ -f "$dir/complete" ]
check "the request is kept" [ -f "$dir/reason" ]
check "SDCARD_PATH is the card root" has "$fx/env.1" "^SDCARD_PATH=$fx/root\$"
check "both MLP1 slots" has "$fx/env.1" "^SDCARD_PATHS=$fx/root:/roms\$"
check "PATH-2 version" has "$fx/env.1" "^UMRK_ENV_VERSION=2\$"
check "the launcher path" has "$fx/env.1" "^UMRK_LAUNCHER_PATH=$l\$"
check "control state under the card root" has "$fx/env.1" "^UMRK_INTERNAL_DATA_PATH=$fx/root/.umrk/mlp1\$"
check "jawakad gets the request directory" has "$fx/env.1" "^UMRK_POWER_REQUEST_DIR=$dir\$"
check "Weston socket" has "$fx/env.1" '^WAYLAND_DISPLAY=wayland-1$'
check "no direct-DRM handoff" has "$fx/env.1" '^JAWAKA_DIRECT_DRM=0$'
check "standalone emulators draw as Wayland clients" has "$fx/env.1" '^LEAF_DISPLAY_SERVER=wayland$'
check "the session's clean-exit sentinel" has "$fx/env.1" "^UMRK_CLEAN_EXIT_SENTINEL=$STATE/clean-exit\$"
check "the bundle's libraries" has "$fx/env.1" "^LD_LIBRARY_PATH=$l/lib"
check "jawakad starts in the bundle" same "$(cat "$fx/cwd.1")" "$l"
check "the barrier runs on the rootfs PATH" has "$fx/barrier-env" "^PATH=$fx/stub:/usr/sbin:/usr/bin:/sbin:/bin\$"
check "the barrier drops the bundle's libraries" has "$fx/barrier-env" '^LD_LIBRARY_PATH=$'
check "the barrier runs from /" has "$fx/barrier-env" '^cwd=/$'
check "the barrier is a fresh exec of the script" has "$fx/barrier-env" "^parent=/bin/sh $SESSION power-barrier poweroff \$"
check "with the session's environment cleared" has "$fx/barrier-env" '^FIXTURE=$'
check "the session log on the root says why" has "$LOGF" 'power: poweroff requested (reason=power-button, status=0)'
check "the tmpfs power log" has "$STATE/power.log" 'jawakad completed its shutdown'
check "the kernel log" has "$fx/kmsg" 'filesystems closed; poweroff'
check "Turning off, from jawakad's exit through the kernel's call" \
    same "$(screen_events)" "screen turning-off;sync;"
check "the screen has the session's environment" has "$fx/screen-env.turning-off" '^WAYLAND_DISPLAY=wayland-1$'
check "its language source" has "$fx/screen-env.turning-off" "^UMRK_INTERNAL_DATA_PATH=$fx/root/.umrk/mlp1\$"
check "its screen size" has "$fx/screen-env.turning-off" '^CAT_WINDOW_WIDTH=960$'
check "the screen's start is in the power log" has "$STATE/power.log" 'screen: turning-off (pid [0-9]'

# ── A clean restart, then a reboot ──────────────────────────────────────────
setup reboot
printf 'unavailable\nreboot\n' >"$fx/plan"
session start
rc=$?
check "the session ends once the kernel call returns" [ "$rc" -eq 1 ]
check "two generations" same "$(cat "$fx/starts")" 2
check "the first generation had the capability" has "$fx/events" 'capability offered'
check "each generation gets its own directory" [ "$(start_dir 1)" != "$(start_dir 2)" ]
check "the old generation's directory is gone" [ ! -e "$(start_dir 1)" ]
check "the reboot closes storage" same "$(power_events)" "$(closed reboot)"
check "the stubs saw nothing writable at power" lacks "$fx/events" ASSERT
check "Restarting, for a reboot" same "$(screen_events)" "screen restarting;sync;"

# ── The crash guard ─────────────────────────────────────────────────────────
setup crash-guard
printf 'crash\ncrash\ncrash\npoweroff\n' >"$fx/plan"
session start
rc=$?
check "the guard stops the session with an error" [ "$rc" -eq 1 ]
check "three starts, no fourth" same "$(cat "$fx/starts")" 3
check "the guard says so" has "$LOGF" 'crash guard: 3 crashes in 120s; the session stops'
check "and in the kernel log" has "$fx/kmsg" 'crash guard tripped'
check "no power action" same "$(power_events)" ""
check "the session's pid file is gone" [ ! -e "$STATE/session.pid" ]
check "no screen without a power request" same "$(screen_events)" ""

setup crash-spread
printf 'crash+61\ncrash+61\ncrash+61\ncrash+61\npoweroff\n' >"$fx/plan"
session start
check "crashes 61 s apart never trip the guard" lacks "$LOGF" 'crash guard'
check "five starts" same "$(cat "$fx/starts")" 5
check "then the power-off" same "$(power_events)" "$(closed poweroff)"

setup crash-reset
printf 'crash\ncrash\nclean\ncrash\ncrash\npoweroff\n' >"$fx/plan"
session start
check "a clean exit clears the count" lacks "$LOGF" 'crash guard'
check "six starts" same "$(cat "$fx/starts")" 6
check "then the power-off" same "$(power_events)" "$(closed poweroff)"

# ── jawakad could not prove a game stopped ──────────────────────────────────
setup game-left
echo game-left >"$fx/plan"
session start
check "the barrier waits for the recorded game" lacks "$fx/events" ASSERT
check "the pause reads the record" has "$STATE/power.log" 'did not complete its shutdown: reason=game-child'
check "it goes on once the game is gone" has "$STATE/power.log" 'every recorded item is gone; continuing'
check "then the power-off" same "$(power_events)" "$(closed poweroff)"
check "the pause says an app didn't close, then Turning off replaces it" \
    same "$(screen_events)" "screen paused-app;screen turning-off;sync;"
check "the pause's screen is stopped" wait_for "$fx/events" '^screen-stop paused-app' 5
check "Turning off is not" lacks "$fx/events" '^screen-stop turning-off'

# ── jawakad died after its request: wait for the operator ───────────────────
setup request-crash
echo request-crash >"$fx/plan"
session start &
spid=$!
check "the pause names the override" wait_for "$STATE/power.log" 'no record to check' 10
sleep 1.5
check "no barrier without the override" same "$(power_events)" ""
: >"$STATE/power-override"
wait "$spid"
check "the override goes on" has "$STATE/power.log" 'override: continuing past an unverified stop'
check "then the reboot" same "$(power_events)" "$(closed reboot)"
check "the pause's screen, then Restarting" \
    same "$(screen_events)" "screen paused-app;screen restarting;sync;"
check "the pause's screen is stopped" wait_for "$fx/events" '^screen-stop paused-app' 5

# ── The root is busy once: log the writers, retry ───────────────────────────
setup busy-root
echo poweroff >"$fx/plan"
echo / >"$fx/busy-once"
p="$fx/proc/4242"
mkdir -p "$p/fdinfo" "$p/fd"
echo weston >"$p/comm"
printf 'pos:\t0\nflags:\t0100000\nmnt_id:\t18\n' >"$p/fdinfo/3"
ln -s /usr/share/weston/read-only.png "$p/fd/3"
printf 'pos:\t0\nflags:\t02100002\nmnt_id:\t18\n' >"$p/fdinfo/7"
ln -s /var/lib/gg/mesa-shader-cache/index "$p/fd/7"
printf 'pos:\t0\nflags:\t0100001\nmnt_id:\t21\n' >"$p/fdinfo/9"
ln -s /run/gg/weston.log "$p/fd/9"
cat >"$p/maps" <<'EOF'
ffff80000000-ffff80010000 r-xp 00000000 b3:02 1101 /usr/lib/libEGL.so.1.0.0
ffff90000000-ffff90001000 rw-s 00000000 b3:02 1234 /var/lib/gg/mesa-shader-cache/index
EOF
PROC_OVERRIDE="$fx/proc"
session start
check "the failure is named" has "$STATE/power.log" 'read-only remount failed: /$'
check "a write descriptor on the root is listed" \
    has "$STATE/power.log" 'writer: pid=4242 comm=weston fd /var/lib/gg/mesa-shader-cache/index'
check "a shared writable mapping on the root is listed" \
    has "$STATE/power.log" 'writer: pid=4242 comm=weston map /var/lib/gg/mesa-shader-cache/index'
check "a read-only descriptor is not" lacks "$STATE/power.log" 'read-only.png'
check "a tmpfs descriptor is not" lacks "$STATE/power.log" 'weston.log'
check "the retry closes storage" same "$(power_events)" \
    "sync;mount -o remount,ro /boot;mount -o remount,ro /;$(closed poweroff)"
check "a failed attempt shows the storage pause" \
    same "$(screen_events)" "screen turning-off;sync;screen paused-storage;sync;"
check "started from the barrier with the session's environment" \
    has "$fx/screen-env.paused-storage" '^WAYLAND_DISPLAY=wayland-1$'
check "while the barrier's own stays clear" has "$fx/barrier-env" '^FIXTURE=$'

# ── Processes stopped before the barrier ────────────────────────────────────
setup power-stop
echo poweroff >"$fx/plan"
printf '#!/bin/sh\nwhile :; do sleep 1; done\n' >"$fx/weston"
chmod +x "$fx/weston"
"$fx/weston" &
wpid=$!
echo "$wpid" >"$fx/must-be-gone"
POWER_STOP_OVERRIDE="weston"
session start
check "the listed process is stopped first" has "$STATE/power.log" "stopping weston: pids $wpid\$"
check "it was gone before the barrier" lacks "$fx/events" ASSERT
check "then the power-off" same "$(power_events)" "$(closed poweroff)"
kill "$wpid" 2>/dev/null
wait "$wpid" 2>/dev/null

# ── Screens: none in the payload; one left over ────────────────────────────
setup no-screen
echo poweroff >"$fx/plan"
rm -f "$l/bin/jawaka-osd"
session start
check "without jawaka-osd the power log says so" \
    has "$STATE/power.log" "no screen for turning-off: $l/bin/jawaka-osd is missing"
check "and the power-off goes on" same "$(power_events)" "$(closed poweroff)"

setup leftover-screen
printf 'clean\nstop\n' >"$fx/plan"
mkdir -p "$STATE"
FIXTURE="$fx" "$l/bin/jawaka-osd" --screen turning-off &
opid=$!
echo "$opid" >"$STATE/screen.pid"
echo turning-off >"$STATE/screen.name"
check "the left-over screen runs" wait_for "$fx/events" '^screen turning-off' 10
session start
check "a new session stops it" wait_for "$fx/events" '^screen-stop turning-off' 10
check "and forgets it" [ ! -e "$STATE/screen.name" ]
wait "$opid" 2>/dev/null

# ── stop and status ─────────────────────────────────────────────────────────
setup stop
echo wait-term >"$fx/plan"
session start &
spid=$!
check "jawakad runs" wait_for "$fx/events" '^start 1 wait-term' 10
polls=0
while [ ! -e "$fx/running" ] && [ "$polls" -lt 100 ]; do sleep .1; polls=$((polls + 1)); done
session status >"$fx/status.out"
check "status names the session" has "$fx/status.out" '^session: pid [0-9]'
check "status names jawakad" has "$fx/status.out" '^jawakad: pid [0-9]'
session stop >"$fx/stop.out"
check "stop succeeds" [ $? -eq 0 ]
wait "$spid"
rc=$?
check "the session ends cleanly" [ "$rc" -eq 0 ]
check "jawakad got TERM" has "$fx/events" '^term$'
check "no power action" same "$(power_events)" ""
check "the generation's directory is gone" [ ! -e "$(start_dir 1)" ]
check "the session says it stopped" has "$LOGF" 'session stopped'

# ── No barrier tools: no capability; stop ends the session ──────────────────
setup no-capability
printf 'unavailable\nstop\n' >"$fx/plan"
POWER_PATH_OVERRIDE="$fx/no-tools"
session start
rc=$?
check "the session ends cleanly" [ "$rc" -eq 0 ]
check "Jawaka sees no capability" has "$fx/events" 'capability refused'
check "the session log says why" has "$LOGF" 'power requests are refused'

# ── The card root from the session's own path ──────────────────────────────
# Staged at its fixed path, as the OS's boot hook starts it: no
# LEAF_XYLEM_ROOT, and the root and platform come from where it sits.
setup own-path
echo clean >"$fx/plan"
echo stop >>"$fx/plan"
cp "$SESSION" "$l/leaf-xylem-session"
env FIXTURE="$fx" TMPDIR="$fx/tmp" LEAF_XYLEM_RUN_DIR="$fx/run" \
    LEAF_XYLEM_KMSG="$fx/kmsg" LEAF_XYLEM_UPTIME="$fx/uptime" \
    LEAF_XYLEM_MOUNTINFO="$fx/mountinfo" LEAF_XYLEM_POWER_STOP="" \
    LEAF_XYLEM_POWER_PATH="$fx/stub:/usr/sbin:/usr/bin:/sbin:/bin" \
    LEAF_XYLEM_COMPOSITOR_WAIT_S=0 LEAF_XYLEM_RESTART_DELAY_S=0 \
    timeout 60 /bin/sh "$l/leaf-xylem-session" start
rc=$?
check "the session ends cleanly" [ "$rc" -eq 0 ]
check "the card root is the one the session sits on" has "$fx/env.1" "^SDCARD_PATH=$fx/root\$"
check "the platform is the one in its path" has "$fx/env.1" '^PLATFORM=mlp1$'
check "jawakad is the payload's" has "$LOGF" "starting jawakad: $l/bin/jawakad"
check "no ready file unless the OS names one" lacks "$fx/env.1" '^LEAF_XYLEM_READY_FILE='
check "the MLP1's screen, without a board file" has "$fx/env.1" '^CAT_WINDOW_WIDTH=960$'
check "both ways" has "$fx/env.1" '^CAT_WINDOW_HEIGHT=720$'

# The same from each board's own path, with its board file beside it
for p in mlp1 rgdsplus; do
    setup "own-path-$p" "$p"
    echo stop >"$fx/plan"
    cp "$SESSION" "$l/leaf-xylem-session"
    cp "${SESSION%/*}/boards/$p" "$l/board"
    env FIXTURE="$fx" TMPDIR="$fx/tmp" LEAF_XYLEM_RUN_DIR="$fx/run" \
        LEAF_XYLEM_KMSG="$fx/kmsg" LEAF_XYLEM_UPTIME="$fx/uptime" \
        LEAF_XYLEM_MOUNTINFO="$fx/mountinfo" LEAF_XYLEM_POWER_STOP="" \
        LEAF_XYLEM_POWER_PATH="$fx/stub:/usr/sbin:/usr/bin:/sbin:/bin" \
        LEAF_XYLEM_COMPOSITOR_WAIT_S=0 LEAF_XYLEM_RESTART_DELAY_S=0 \
        timeout 60 /bin/sh "$l/leaf-xylem-session" start
    rc=$?
    case $p in
    mlp1) want="960 720" ;;
    rgdsplus) want="1024 768" ;;
    esac
    check "the session ends cleanly" [ "$rc" -eq 0 ]
    check "the platform is $p" has "$fx/env.1" "^PLATFORM=$p\$"
    check "its payload" has "$fx/env.1" "^UMRK_PLATFORM_PATH=$fx/root/.system/leaf/platforms/$p\$"
    check "its control state" has "$fx/env.1" "^UMRK_INTERNAL_DATA_PATH=$fx/root/.umrk/$p\$"
    check "its user data, on both cards" has "$fx/env.1" "^USERDATA_PATHS=$fx/root/.userdata/$p:/roms/.userdata/$p\$"
    check "its RetroArch" has "$fx/env.1" "^UMRK_RETROARCH_BIN=$fx/root/.system/leaf/platforms/$p/bin/retroarch\$"
    check "its screen" same "$(sed -n 's/^CAT_WINDOW_\(WIDTH\|HEIGHT\)=//p' "$fx/env.1" | sort -r | tr '\n' ' ')" \
        "$(echo "$want" | tr ' ' '\n' | sort -r | tr '\n' ' ')"
    check "nothing of another board's in its environment" \
        same "$(sed -n "s/^\(.*=.*platforms\/\)/\1/p" "$fx/env.1" | grep -vc "platforms/$p")" 0
done
setup board-override rgdsplus
echo stop >"$fx/plan"
cp "$SESSION" "$l/leaf-xylem-session"
cp "${SESSION%/*}/boards/rgdsplus" "$l/board"
env FIXTURE="$fx" TMPDIR="$fx/tmp" LEAF_XYLEM_RUN_DIR="$fx/run" \
    LEAF_XYLEM_KMSG="$fx/kmsg" LEAF_XYLEM_UPTIME="$fx/uptime" \
    LEAF_XYLEM_MOUNTINFO="$fx/mountinfo" LEAF_XYLEM_POWER_STOP="" \
    LEAF_XYLEM_POWER_PATH="$fx/stub:/usr/sbin:/usr/bin:/sbin:/bin" \
    LEAF_XYLEM_COMPOSITOR_WAIT_S=0 LEAF_XYLEM_RESTART_DELAY_S=0 \
    CAT_WINDOW_WIDTH=800 timeout 60 /bin/sh "$l/leaf-xylem-session" start
check "an explicit size wins over the board's" has "$fx/env.1" '^CAT_WINDOW_WIDTH=800$'
check "and the rest is the board's" has "$fx/env.1" '^CAT_WINDOW_HEIGHT=768$'

setup own-path-ready
echo stop >"$fx/plan"
cp "$SESSION" "$l/leaf-xylem-session"
env FIXTURE="$fx" TMPDIR="$fx/tmp" LEAF_XYLEM_RUN_DIR="$fx/run" \
    LEAF_XYLEM_KMSG="$fx/kmsg" LEAF_XYLEM_UPTIME="$fx/uptime" \
    LEAF_XYLEM_MOUNTINFO="$fx/mountinfo" LEAF_XYLEM_POWER_STOP="" \
    LEAF_XYLEM_POWER_PATH="$fx/stub:/usr/sbin:/usr/bin:/sbin:/bin" \
    LEAF_XYLEM_COMPOSITOR_WAIT_S=0 LEAF_XYLEM_RESTART_DELAY_S=0 \
    LEAF_XYLEM_READY_FILE="$fx/run/ready" \
    timeout 60 /bin/sh "$l/leaf-xylem-session" start
check "the OS's ready file is passed on to jawakad" has "$fx/env.1" "^LEAF_XYLEM_READY_FILE=$fx/run/ready\$"

# ── XDG_RUNTIME_DIR from OS vs fallback selection ───────────────────────────
setup xdg-runtime
sed "s/@PLATFORM@/mlp1/" "${SESSION%/*}/env.sh" >"$l/env.sh"
echo stop >"$fx/plan"
(unset XDG_RUNTIME_DIR; LEAF_XYLEM_BOARD_FILE="$fx/no-board" session start)
check "XDG_RUNTIME_DIR falls back to /run/gg/xdg when board file and /run/xylem/xdg are absent" \
    has "$fx/env.1" '^XDG_RUNTIME_DIR=/run/gg/xdg$'
check "env.sh agrees: falls back to /run/gg/xdg when board file and /run/xylem/xdg are absent" same \
    "$(env -i PATH="$PATH" SDCARD_PATH="$fx/root" PLATFORM=mlp1 LEAF_XYLEM_BOARD_FILE="$fx/no-board" \
        /bin/sh -c '. "$1" && echo "$XDG_RUNTIME_DIR"' sh "$l/env.sh")" /run/gg/xdg
printf 'XYLEM_BOARD=mlp1\n' >"$fx/xylem-board"
echo stop >"$fx/plan"
(unset XDG_RUNTIME_DIR; LEAF_XYLEM_BOARD_FILE="$fx/xylem-board" session start)
check "XDG_RUNTIME_DIR selects /run/xylem/xdg when /etc/xylem/board exists before /run/xylem/xdg" \
    has "$fx/env.2" '^XDG_RUNTIME_DIR=/run/xylem/xdg$'
check "env.sh agrees: selects /run/xylem/xdg when /etc/xylem/board exists before /run/xylem/xdg" same \
    "$(env -i PATH="$PATH" SDCARD_PATH="$fx/root" PLATFORM=mlp1 LEAF_XYLEM_BOARD_FILE="$fx/xylem-board" \
        /bin/sh -c '. "$1" && echo "$XDG_RUNTIME_DIR"' sh "$l/env.sh")" /run/xylem/xdg
echo stop >"$fx/plan"
XDG_RUNTIME_DIR=/run/os/xdg LEAF_XYLEM_BOARD_FILE="$fx/xylem-board" session start
check "XDG_RUNTIME_DIR passed from OS wins when board file exists and /run/xylem/xdg is absent" \
    has "$fx/env.3" '^XDG_RUNTIME_DIR=/run/os/xdg$'
created_xylem_xdg=0
if [ ! -d /run/xylem/xdg ]; then
    mkdir -p /run/xylem/xdg
    created_xylem_xdg=1
fi
echo stop >"$fx/plan"
(unset XDG_RUNTIME_DIR; LEAF_XYLEM_BOARD_FILE="$fx/no-board" session start)
check "XDG_RUNTIME_DIR defaults to /run/xylem/xdg when it exists" \
    has "$fx/env.4" '^XDG_RUNTIME_DIR=/run/xylem/xdg$'
check "env.sh agrees: defaults to /run/xylem/xdg when it exists" same \
    "$(env -i PATH="$PATH" SDCARD_PATH="$fx/root" PLATFORM=mlp1 LEAF_XYLEM_BOARD_FILE="$fx/no-board" \
        /bin/sh -c '. "$1" && echo "$XDG_RUNTIME_DIR"' sh "$l/env.sh")" /run/xylem/xdg
echo stop >"$fx/plan"
XDG_RUNTIME_DIR=/run/os/xdg LEAF_XYLEM_BOARD_FILE="$fx/no-board" session start
check "XDG_RUNTIME_DIR passed from OS wins even when /run/xylem/xdg exists" \
    has "$fx/env.5" '^XDG_RUNTIME_DIR=/run/os/xdg$'
if [ "$created_xylem_xdg" = 1 ]; then
    rmdir /run/xylem/xdg /run/xylem 2>/dev/null || rm -rf /run/xylem
fi

# ── Zone files for an OS without tzdata ────────────────────────────────────
setup zoneinfo
mkdir -p "$l/zoneinfo/Europe" "$fx/os-zoneinfo"
: >"$l/zoneinfo/Europe/Paris"
export LEAF_XYLEM_OS_ZONEINFO="$fx/no-os-zoneinfo"
echo stop >"$fx/plan"
session start
check "no tzdata in the OS: TZDIR is Leaf's zone files" has "$fx/env.1" "^TZDIR=$l/zoneinfo\$"
export LEAF_XYLEM_OS_ZONEINFO="$fx/os-zoneinfo"
echo stop >"$fx/plan"
session start
check "the OS's tzdata wins" lacks "$fx/env.2" '^TZDIR='
export LEAF_XYLEM_OS_ZONEINFO="$fx/no-os-zoneinfo" TZDIR=/elsewhere
echo stop >"$fx/plan"
session start
unset TZDIR
check "a TZDIR already set wins" has "$fx/env.3" '^TZDIR=/elsewhere$'
sed "s/@PLATFORM@/mlp1/" "${SESSION%/*}/env.sh" >"$l/env.sh"
check "env.sh agrees: Leaf's zone files without the OS's" same \
    "$(env -i PATH="$PATH" SDCARD_PATH="$fx/root" PLATFORM=mlp1 LEAF_XYLEM_OS_ZONEINFO="$fx/no-os-zoneinfo" \
        /bin/sh -c '. "$1" && echo "${TZDIR:-none}"' sh "$l/env.sh")" "$l/zoneinfo"
check "env.sh agrees: the OS's tzdata wins" same \
    "$(env -i PATH="$PATH" SDCARD_PATH="$fx/root" PLATFORM=mlp1 LEAF_XYLEM_OS_ZONEINFO="$fx/os-zoneinfo" \
        /bin/sh -c '. "$1" && echo "${TZDIR:-none}"' sh "$l/env.sh")" none
rm -rf "$l/zoneinfo"
echo stop >"$fx/plan"
session start
check "no zone files in the payload: no TZDIR" lacks "$fx/env.4" '^TZDIR='
unset LEAF_XYLEM_OS_ZONEINFO

# ── launcher/env.sh agrees with the session ────────────────────────────────
# What paks source (xylem/env.sh, as stage-xylem.sh stages it), given only
# what a pak needs to find it, sets every variable it shares with jawakad's
# environment to the session's value.
for p in mlp1 rgdsplus; do
    setup "env-$p" "$p"
    echo stop >"$fx/plan"
    cp "$SESSION" "$l/leaf-xylem-session"
    cp "${SESSION%/*}/boards/$p" "$l/board"
    sed "s/@PLATFORM@/$p/" "${SESSION%/*}/env.sh" >"$l/env.sh"
    env FIXTURE="$fx" TMPDIR="$fx/tmp" LEAF_XYLEM_RUN_DIR="$fx/run" \
        LEAF_XYLEM_KMSG="$fx/kmsg" LEAF_XYLEM_UPTIME="$fx/uptime" \
        LEAF_XYLEM_MOUNTINFO="$fx/mountinfo" LEAF_XYLEM_POWER_STOP="" \
        LEAF_XYLEM_POWER_PATH="$fx/stub:/usr/sbin:/usr/bin:/sbin:/bin" \
        LEAF_XYLEM_COMPOSITOR_WAIT_S=0 LEAF_XYLEM_RESTART_DELAY_S=0 \
        timeout 60 /bin/sh "$l/leaf-xylem-session" start
    env -i PATH="$PATH" TMPDIR="$fx/tmp" SDCARD_PATH="$fx/root" PLATFORM="$p" \
        /bin/sh -c '. "$1" && env' sh "$l/env.sh" | sort >"$fx/env.sh.out"
    awk -v out="$fx/env-compare" '
        { k = $0; sub(/=.*/, "", k); v = substr($0, length(k) + 2) }
        k ~ /^(PATH|PWD|OLDPWD|SHLVL|_|TMPDIR)$/ { next }
        NR == FNR { s[k] = v; next }
        k in s { n++; if (s[k] != v) print "mismatch " k "=" v " (session " s[k] ")" > out }
        END { print "shared " n + 0 > out }
    ' "$fx/env.1" "$fx/env.sh.out"
    check "env.sh and the session agree ($p)" lacks "$fx/env-compare" '^mismatch'
    grep '^mismatch' "$fx/env-compare" | sed 's/^/  /'
    shared=$(sed -n 's/^shared //p' "$fx/env-compare")
    check "on the paths, slots, display and window ($p: $shared shared)" [ "${shared:-0}" -ge 50 ]
    check "env.sh publishes PATH-2 ($p)" has "$fx/env.sh.out" '^UMRK_ENV_VERSION=2$'
    check "the second slot is xylem's ($p)" has "$fx/env.sh.out" "^SDCARD_PATHS=$fx/root:/roms\$"
    check "the board's screen ($p)" has "$fx/env.sh.out" "^CAT_WINDOW_WIDTH=$(. "$l/board"; echo "$SCREEN_WIDTH")\$"
    check "Wayland for the standalone emulators ($p)" has "$fx/env.sh.out" '^LEAF_DISPLAY_SERVER=wayland$'
    # Sourced bare, as by hand: the card at /mnt/sdcard, the staged board's id
    env -i PATH="$PATH" /bin/sh -c '. "$1" && env' sh "$l/env.sh" | sort >"$fx/env.bare"
    check "bare, the platform is the staged board ($p)" has "$fx/env.bare" "^PLATFORM=$p\$"
    check "bare, the card is /mnt/sdcard ($p)" has "$fx/env.bare" '^SDCARD_PATH=/mnt/sdcard$'
    check "bare, the daemon socket is the session's ($p)" has "$fx/env.bare" '^UMRK_DAEMON_SOCKET=/tmp/jawaka-runtime/jawakad.sock$'
    check "an explicit value wins ($p)" same \
        "$(env -i PATH="$PATH" ROMS_PATH=/x /bin/sh -c '. "$1" && echo "$ROMS_PATH"' sh "$l/env.sh")" /x
done

# ── Leaf's shader presets in RetroArch's user folder ───────────────────────
# Both Leaf namespaces are copied whole once per release; user folders stay.
setup shaders
rel="$fx/root/.system/leaf/platforms/mlp1/shaders"
usr="$fx/root/.umrk/mlp1/retroarch/.config/retroarch/shaders"
mkdir -p "$rel/leaf-bundled/crt/shaders" "$rel/leaf-recommended"
echo '{"release":1}' >"$rel/manifest.json"
echo bundled >"$rel/leaf-bundled/crt/shaders/crt.glsl"
echo one >"$rel/leaf-recommended/crt-lite.glslp"
echo stop >"$fx/plan"
session start
rc=$?
check "the session ends cleanly" [ "$rc" -eq 0 ]
check "the recommended presets are in RetroArch's folder" \
    cmp -s "$rel/leaf-recommended/crt-lite.glslp" "$usr/leaf-recommended/crt-lite.glslp"
check "and the bundled shaders, folders and all" \
    cmp -s "$rel/leaf-bundled/crt/shaders/crt.glsl" "$usr/leaf-bundled/crt/shaders/crt.glsl"
check "a folder for the user's own" [ -d "$usr/custom" ]
check "the session log says so" has "$LOGF" "shaders: Leaf's presets copied to $usr"
check "jawakad still started" has "$fx/events" '^start 1 stop'
# The same release again: nothing copied
echo kept >"$usr/leaf-recommended/marker"
echo mine >"$usr/custom/mine.glslp"
mkdir -p "$usr/shaders_glsl"
echo stop >"$fx/plan"
session start
check "the same release isn't copied again" [ -f "$usr/leaf-recommended/marker" ]
# A new release: Leaf's namespaces replaced, the user's folders kept
echo '{"release":2}' >"$rel/manifest.json"
echo two >"$rel/leaf-recommended/crt-lite.glslp"
echo stop >"$fx/plan"
session start
check "a new release replaces Leaf's presets" same "$(cat "$usr/leaf-recommended/crt-lite.glslp")" two
check "old Leaf namespace files are replaced" [ ! -e "$usr/leaf-recommended/marker" ]
check "the user's presets stay" [ -f "$usr/custom/mine.glslp" ]
check "and the online updater's" [ -d "$usr/shaders_glsl" ]
check "nothing left beside them" same "$(ls "$usr" | tr '\n' ' ')" "custom leaf-bundled leaf-recommended shaders_glsl "
# A namespace removed by hand, and what a power cut leaves mid-copy
rm -rf "$usr/leaf-bundled"
mkdir -p "$usr/leaf-recommended.tmp.99" "$usr/leaf-bundled.previous.98"
echo stop >"$fx/plan"
session start
check "a missing namespace comes back" [ -f "$usr/leaf-bundled/crt/shaders/crt.glsl" ]
check "a cut copy's leftovers go" same "$(ls "$usr" | tr '\n' ' ')" "custom leaf-bundled leaf-recommended shaders_glsl "

# A release without Leaf's shaders: nothing to copy, and Leaf starts
setup shaders-none
echo stop >"$fx/plan"
session start
rc=$?
check "the session ends cleanly" [ "$rc" -eq 0 ]
check "no shader folder is made" [ ! -e "$fx/root/.umrk/mlp1/retroarch" ]
check "jawakad still started" has "$fx/events" '^start 1 stop'

# A copy that fails (the user folder's parent is a file): logged, Leaf starts
setup shaders-fail
rel="$fx/root/.system/leaf/platforms/mlp1/shaders"
mkdir -p "$rel/leaf-bundled" "$rel/leaf-recommended" "$fx/root/.umrk/mlp1"
echo '{}' >"$rel/manifest.json"
: >"$fx/root/.umrk/mlp1/retroarch"
echo stop >"$fx/plan"
session start
rc=$?
check "the session ends cleanly" [ "$rc" -eq 0 ]
check "the log says the copy failed" has "$LOGF" 'shaders: could not'
check "jawakad still started" has "$fx/events" '^start 1 stop'

# Anywhere else, the card is xylem's games partition
setup elsewhere
check "elsewhere, the card is /mnt/sdcard" \
    same "$(sed -n 's/^ROOT="\${LEAF_XYLEM_ROOT:-\${SELF_ROOT:-\/}}"$/ok/p' "$SESSION")$(grep -c 'SELF_ROOT=/mnt/sdcard' "$SESSION")" "ok1"

echo "leaf-xylem-session: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
