#!/bin/sh
set -eu
# LOG-SAFE-1. The session log lives on a FAT card and can go unwritable (a bad
# cluster chain, a full card, or the FAT32 4 GiB per-file ceiling). stdout and
# stderr here are inherited from the launcher and point at that file. Under
# set -e a failed echo would abort this script and the game would never start,
# so probe both once and fall back to /dev/null, then never let a log write
# decide whether a game launches.
leaf_log_probe() {
    # A real byte, not a zero-length write: a 0-byte write can succeed without
    # touching the device and would not detect EIO/EFBIG. The subshell ignores
    # SIGXFSZ: past a file-size rlimit the kernel raises it, and its default
    # action would kill this shell before the write could fail with EFBIG.
    ( trap '' XFSZ; printf '\n' ) 2>/dev/null
}
leaf_log_probe >/dev/null 2>&1 || true
if ! leaf_log_probe; then
    exec >/dev/null
fi
if ! leaf_log_probe >&2; then
    exec 2>/dev/null
fi

log() { ( trap '' XFSZ; printf '%s\n' "$*" ) 2>/dev/null || true; }

PLATFORM_ROOT="$(CDPATH='' cd "$(dirname "$0")/../.." && pwd)"
if [ -f "$PLATFORM_ROOT/launcher/env.sh" ]; then
    . "$PLATFORM_ROOT/launcher/env.sh"
fi

port_script="${1:-${JAWAKA_GAME_ROM_ABS:-}}"
if [ -z "$port_script" ]; then
    log "ports launcher: missing port script path"
    exit 64
fi
case "$port_script" in
    /*) ;;
    *) port_script="${SDCARD_PATH:-/mnt/sdcard}/$port_script" ;;
esac
if [ ! -f "$port_script" ]; then
    log "ports launcher: script not found: $port_script"
    exit 66
fi
case "$port_script" in
    */Roms/PORTS/*.sh|*/Roms/Ports/*.sh|*/Roms/ports/*.sh) ;;
    *) log "ports launcher: refusing non-PortMaster script: $port_script"; exit 65 ;;
esac

app_roots="${APPS_PATHS:-${APPS_PATH:-${SDCARD_PATH:-/mnt/sdcard}/Apps}}"
while [ -n "$app_roots" ]; do
    app_root="${app_roots%%:*}"
    if [ -n "$app_root" ]; then
        candidate="$app_root/${PLATFORM:-mlp1}/PortMaster.pak/launch-port.sh"
        if [ -f "$candidate" ]; then
            exec /bin/sh "$candidate" "$port_script"
        fi
    fi
    case "$app_roots" in
        *:*) app_roots="${app_roots#*:}" ;;
        *) break ;;
    esac
done

ports_dir="$(CDPATH='' cd "$(dirname "$port_script")" && pwd)"
if [ -x /usr/bin/pm-floor ]; then
    /usr/bin/pm-floor start "$ports_dir" || log "[ports] pm-floor start failed"
fi
if [ -f /usr/share/portmaster-floor/env ]; then
    . /usr/share/portmaster-floor/env
fi
if [ -z "${SDL_JOYSTICK_DEVICE:-}" ] &&
   [ -n "${JAWAKA_INPUT_VIRTUAL_EVENT:-}" ] &&
   [ -e "$JAWAKA_INPUT_VIRTUAL_EVENT" ]; then
    export SDL_JOYSTICK_DEVICE="$JAWAKA_INPUT_VIRTUAL_EVENT"
fi

remove_virtual_node() {
    event="${1%/dev}"
    rm -f "/dev/input/${event##*/}" || true
}

watch_virtual_input() {
    # Jawaka freezes /dev/input for the launch. Mirror only the new virtual
    # nodes gptokeyb makes, never devices hidden when the roster was frozen
    # and no other uinput device (Leaf's own gamepad, a remote pad).
    mirrored=
    watching=1
    trap 'for sysdev in $mirrored; do remove_virtual_node "$sysdev"; done' EXIT
    trap 'watching=0' HUP INT TERM
    while [ "$watching" = 1 ]; do
        live=
        for sysdev in $mirrored; do
            if [ -r "$sysdev" ]; then
                live="$live $sysdev"
            else
                remove_virtual_node "$sysdev"
            fi
        done
        mirrored="$live"
        for sysdev in /sys/devices/virtual/input/input*/event*/dev; do
            [ -r "$sysdev" ] || continue
            case " $* $mirrored " in
                *" $sysdev "*) continue ;;
            esac
            event="${sysdev%/dev}"
            IFS= read -r name <"${event%/*}/name" 2>/dev/null || continue
            case $name in
                "Fake Keyboard"|"Fake Keyboard Mouse"|"Fake Absolute Mouse") ;;
                *) continue ;;
            esac
            node="/dev/input/${event##*/}"
            [ ! -e "$node" ] || continue
            if IFS= read -r devnum <"$sysdev" &&
               mknod -m 600 "$node" c "${devnum%:*}" "${devnum#*:}"; then
                mirrored="$mirrored $sysdev"
            fi
        done
        sleep .2
    done
}

port_pid=
watcher_pid=
status=0
cleanup() {
    trap '' HUP INT TERM
    if [ -n "$watcher_pid" ]; then
        kill -TERM "$watcher_pid" 2>/dev/null || true
        wait "$watcher_pid" || true
    fi
    # The port's shell may have exited but left children in its group.
    if [ -n "$port_pid" ] &&
       { kill -TERM "-$port_pid" 2>/dev/null || kill -TERM "$port_pid" 2>/dev/null; }; then
        sleep 1
        kill -KILL "-$port_pid" 2>/dev/null || true
        wait "$port_pid" || true
    fi
}

terminate() {
    status=$1
    # If the signal arrived between starting a job and saving $!, let
    # startup record the PID so cleanup can still reach it.
    if [ -n "$port_pid" ]; then
        exit "$status"
    fi
}

trap cleanup EXIT
trap 'terminate 129' HUP
trap 'terminate 130' INT
trap 'terminate 143' TERM

cd "$ports_dir"
if [ -w /dev/input ]; then
    set -- /sys/devices/virtual/input/input*/event*/dev
    watch_virtual_input "$@" >/dev/null 2>&1 &
    watcher_pid=$!
fi
[ "$status" -eq 0 ] || exit "$status"

start_port() {
    # Probe and launch on the same descriptor, including at the FAT file-size
    # limit where opening the log succeeds but writing to it doesn't.
    leaf_log_probe >&3 || return 1
    [ "$status" -eq 0 ] || exit "$status"
    setsid /bin/bash "$port_script" >&3 2>&1 3>&- &
    port_pid=$!
}

port_log="${LOGS_PATH:-/tmp}/ports/$(basename "$port_script" .sh).log"
if mkdir -p "${port_log%/*}" 2>/dev/null && start_port 2>/dev/null 3>>"$port_log"; then
    log "[ports] port output: $port_log"
else
    log "[ports] port log unavailable; port output discarded"
    start_port 3>>/dev/null
fi

[ "$status" -eq 0 ] || exit "$status"
wait "$port_pid" || status=$?
exit "$status"
