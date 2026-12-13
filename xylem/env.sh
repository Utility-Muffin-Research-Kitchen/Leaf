#!/bin/sh
# Leaf's runtime path contract on xylem (umrk-workspace docs/runtime-paths.md),
# staged by xylem/stage-xylem.sh as launcher/env.sh, where paks and hooks
# source it:
#
#   $SDCARD_PATH/.system/leaf/platforms/$PLATFORM/launcher/env.sh
#
# The same variables as stock's (miniloong-launcher-switcher's
# device/umrk-env.sh), with the values leaf-xylem-session gives jawakad, so a
# pak launched by hand gets what one launched from the launcher inherits:
# - every board has two card slots, the games partition at /mnt/sdcard and the
#   second slot at /roms (where xylem mounts it), not stock's /media/sdcard1;
# - the runtime directory is the session's for every board;
# - the display is Weston's (Wayland), never the direct-DRM handoff, and says
#   so (LEAF_DISPLAY_SERVER) to the standalone emulators' launch scripts;
# - the window is the board's screen (launcher/board).
# Existing environment values win; this only fills missing variables.
# stage-xylem.sh writes the board's id in place of @PLATFORM@.

umrk_env_default() {
    eval "_umrk_current=\${$1:-}"
    if [ -z "$_umrk_current" ]; then
        export "$1=$2"
    else
        # shellcheck disable=SC2163
        export "$1"
    fi
}

umrk_path2_valid() {
    awk \
        -v roots="${SDCARD_PATHS:-}" \
        -v userdata="${USERDATA_PATHS:-}" \
        -v shared="${SHARED_USERDATA_PATHS:-}" \
        -v saves="${SAVES_PATHS:-}" \
        -v states="${STATES_PATHS:-}" \
        -v root0="${SDCARD_PATH:-}" \
        -v userdata0="${USERDATA_PATH:-}" \
        -v shared0="${SHARED_USERDATA_PATH:-}" \
        -v saves0="${SAVES_PATH:-}" \
        -v states0="${STATES_PATH:-}" '
        function under(path, root) {
            return path == root || index(path, root "/") == 1
        }
        function valid_item(path) {
            return path ~ /^\// && (path == "/" || path !~ /\/$/) &&
                   path !~ /\/\// &&
                   path !~ /\/\.\.?\// && path !~ /\/\.\.?$/
        }
        BEGIN {
            count = split(roots, r, ":")
            if (count < 1 || split(userdata, u, ":") != count ||
                split(shared, h, ":") != count ||
                split(saves, s, ":") != count ||
                split(states, t, ":") != count ||
                r[1] != root0 || u[1] != userdata0 || h[1] != shared0 ||
                s[1] != saves0 || t[1] != states0) exit 1
            for (i = 1; i <= count; i++) {
                if (!valid_item(r[i]) || !valid_item(u[i]) ||
                    !valid_item(h[i]) || !valid_item(s[i]) ||
                    !valid_item(t[i]) || !under(u[i], r[i]) ||
                    !under(h[i], r[i]) || !under(s[i], r[i]) ||
                    !under(t[i], r[i])) exit 1
                for (j = 1; j < i; j++) {
                    if (r[i] == r[j] || u[i] == u[j] || h[i] == h[j] ||
                        s[i] == s[j] || t[i] == t[j]) exit 1
                }
            }
            exit 0
        }
    '
}

if [ -n "${JAWAKA_SDCARD_ROOT:-}" ] && [ -z "${SDCARD_PATH:-}" ]; then
    export SDCARD_PATH="$JAWAKA_SDCARD_ROOT"
fi
if [ -n "${JAWAKA_RUNTIME_DIR:-}" ] && [ -z "${UMRK_RUNTIME_PATH:-}" ]; then
    export UMRK_RUNTIME_PATH="$JAWAKA_RUNTIME_DIR"
fi
if [ -n "${JAWAKA_RETROARCH_BIN:-}" ] && [ -z "${UMRK_RETROARCH_BIN:-}" ]; then
    export UMRK_RETROARCH_BIN="$JAWAKA_RETROARCH_BIN"
fi
if [ -n "${JAWAKA_RETROARCH_CORES_DIR:-}" ] && [ -z "${CORES_PATH:-}" ]; then
    export CORES_PATH="$JAWAKA_RETROARCH_CORES_DIR"
fi

umrk_env_default PLATFORM "@PLATFORM@"
umrk_env_default DEVICE "$PLATFORM"
umrk_env_default SDCARD_PATH "/mnt/sdcard"
umrk_env_default SYSTEM_PATH "$SDCARD_PATH/.system/leaf/platforms/$PLATFORM"
umrk_env_default UMRK_PLATFORM_PATH "$SYSTEM_PATH"
umrk_env_default UMRK_LAUNCHER_PATH "$UMRK_PLATFORM_PATH/launcher"
umrk_env_default UMRK_BIN_PATH "$UMRK_LAUNCHER_PATH/bin"
umrk_env_default UMRK_ENV_FILE "$UMRK_LAUNCHER_PATH/env.sh"
# The zone files of the Time Zone list for an OS without tzdata, as the
# session sets them (leaf-xylem-session)
if [ -z "${TZDIR:-}" ] && [ ! -d "${LEAF_XYLEM_OS_ZONEINFO:-/usr/share/zoneinfo}" ] &&
    [ -d "$UMRK_LAUNCHER_PATH/zoneinfo" ]; then
    export TZDIR="$UMRK_LAUNCHER_PATH/zoneinfo"
fi

umrk_env_default USERDATA_PATH "$SDCARD_PATH/.userdata/$PLATFORM"
umrk_env_default SHARED_USERDATA_PATH "$SDCARD_PATH/.userdata/shared"
umrk_env_default LOGS_PATH "$USERDATA_PATH/logs"
umrk_env_default ROMS_PATH "$SDCARD_PATH/Roms"
umrk_env_default IMAGES_PATH "$SDCARD_PATH/Images"
umrk_env_default MUSIC_PATH "$SDCARD_PATH/Music"
umrk_env_default VIDEO_PATH "$SDCARD_PATH/Videos"
# Primary-owned gameplay captures, singular as on stock.
umrk_env_default RECORDINGS_PATH "$SDCARD_PATH/Recordings"
umrk_env_default APPS_PATH "$SDCARD_PATH/Apps"
umrk_env_default BIOS_PATH "$SDCARD_PATH/BIOS"
umrk_env_default SAVES_PATH "$SDCARD_PATH/Saves"
umrk_env_default STATES_PATH "$SDCARD_PATH/States"
umrk_env_default CHEATS_PATH "$SDCARD_PATH/Cheats"
umrk_env_default CORES_PATH "$UMRK_PLATFORM_PATH/cores"
umrk_env_default INFO_PATH "$UMRK_PLATFORM_PATH/info"
umrk_env_default UMRK_RETROARCH_SHADERS_DIR "$UMRK_PLATFORM_PATH/shaders"
umrk_env_default UMRK_RUNTIME_PATH "${TMPDIR:-/tmp}/jawaka-runtime"
umrk_env_default UMRK_DAEMON_SOCKET "$UMRK_RUNTIME_PATH/jawakad.sock"
umrk_env_default JAWAKA_SOCKET_PATH "$UMRK_DAEMON_SOCKET"

# Both slots in every list (PATH-2), configured whether or not the second
# card is in; Jawaka checks mountinfo before it uses one.
umrk_env_default UMRK_SECONDARY_SDCARD_PATH "/roms"
_umrk_s="$UMRK_SECONDARY_SDCARD_PATH"
umrk_env_default SDCARD_PATHS "$SDCARD_PATH:$_umrk_s"
umrk_env_default USERDATA_PATHS "$USERDATA_PATH:$_umrk_s/.userdata/$PLATFORM"
umrk_env_default SHARED_USERDATA_PATHS "$SHARED_USERDATA_PATH:$_umrk_s/.userdata/shared"
umrk_env_default ROMS_PATHS "$ROMS_PATH:$_umrk_s/Roms"
umrk_env_default IMAGES_PATHS "$IMAGES_PATH:$_umrk_s/Images"
umrk_env_default MUSIC_PATHS "$MUSIC_PATH:$_umrk_s/Music"
umrk_env_default VIDEO_PATHS "$VIDEO_PATH:$_umrk_s/Videos"
umrk_env_default APPS_PATHS "$APPS_PATH:$_umrk_s/Apps"
umrk_env_default BIOS_PATHS "$BIOS_PATH:$_umrk_s/BIOS"
umrk_env_default SAVES_PATHS "$SAVES_PATH:$_umrk_s/Saves"
umrk_env_default STATES_PATHS "$STATES_PATH:$_umrk_s/States"
umrk_env_default CHEATS_PATHS "$CHEATS_PATH:$_umrk_s/Cheats"

if umrk_path2_valid; then
    umrk_env_default UMRK_ENV_VERSION "2"
else
    export UMRK_ENV_VERSION="1"
fi

umrk_env_default UMRK_INTERNAL_DATA_PATH "$SDCARD_PATH/.umrk/$PLATFORM"
umrk_env_default UMRK_MARKER_PATH "$UMRK_PLATFORM_PATH/enabled"
umrk_env_default UMRK_ADB_MARKER_PATH "$UMRK_INTERNAL_DATA_PATH/adb-enabled"
umrk_env_default UMRK_RETROARCH_USER_SHADERS_DIR "$UMRK_INTERNAL_DATA_PATH/retroarch/.config/retroarch/shaders"
umrk_env_default UMRK_RETROARCH_BIN "$UMRK_PLATFORM_PATH/bin/retroarch"
umrk_env_default UMRK_RETROARCH_CONFIG_DIR "$UMRK_INTERNAL_DATA_PATH/retroarch/.config/retroarch/config"
umrk_env_default JAWAKA_SDCARD_ROOT "$SDCARD_PATH"
umrk_env_default JAWAKA_RUNTIME_DIR "$UMRK_RUNTIME_PATH"
umrk_env_default JAWAKA_RETROARCH_BIN "$UMRK_RETROARCH_BIN"
umrk_env_default JAWAKA_RETROARCH_CORES_DIR "$CORES_PATH"
# ALSA's default is PulseAudio's plugin on xylem.
umrk_env_default UMRK_AUDIO_OUTPUT "SPEAKER"
umrk_env_default UMRK_AUDIO_DEVICE "default"
umrk_env_default JAWAKA_AUDIO_OUTPUT "$UMRK_AUDIO_OUTPUT"
umrk_env_default JAWAKA_AUDIO_DEVICE "$UMRK_AUDIO_DEVICE"

# The display: xylem's compositor (xylem-weston) hands XDG_RUNTIME_DIR=/run/xylem/xdg
# and WAYLAND_DISPLAY=wayland-1 from /etc/init.d/leaf, with Beta 1's
# /etc/gg/modes/weston at /run/gg/xdg when unset.
_umrk_xdg=/run/gg/xdg
if [ -f "${LEAF_XYLEM_BOARD_FILE:-/etc/xylem/board}" ] || [ -d /run/xylem/xdg ]; then
    _umrk_xdg=/run/xylem/xdg
fi
umrk_env_default XDG_RUNTIME_DIR "$_umrk_xdg"
umrk_env_default WAYLAND_DISPLAY "wayland-1"
umrk_env_default SDL_VIDEODRIVER "wayland"
umrk_env_default JAWAKA_DIRECT_DRM "0"
# The standalone emulators' launch scripts take SDL's Wayland driver, unrotated,
# when they see it (umrk-workspace plans/xylem/standalone-emulators.md).
umrk_env_default LEAF_DISPLAY_SERVER "wayland"
# The board's screen; without the board file, the MLP1's.
# Read in a subshell, so its other facts stay out of the caller's shell.
_umrk_wh=$(
    SCREEN_WIDTH=960
    SCREEN_HEIGHT=720
    # shellcheck disable=SC1091
    [ ! -r "$UMRK_LAUNCHER_PATH/board" ] || . "$UMRK_LAUNCHER_PATH/board"
    echo "$SCREEN_WIDTH $SCREEN_HEIGHT"
)
umrk_env_default CAT_WINDOW_WIDTH "${_umrk_wh% *}"
umrk_env_default CAT_WINDOW_HEIGHT "${_umrk_wh#* }"

umrk_env_default CAT_THEMES_DIR "$UMRK_LAUNCHER_PATH/res/themes"
umrk_env_default CAT_FONTS_DIR "$UMRK_LAUNCHER_PATH/res"
umrk_env_default CAT_STATUS_ASSETS_DIR "$UMRK_LAUNCHER_PATH/res/assets"
umrk_env_default CAT_THEME_NAME "Jawaka-Tabs"
umrk_env_default CAT_FONT_PATH "fonts/SpaceGrotesk/SpaceGrotesk-Regular.ttf"
# Status-bar and hint chrome for direct launches; jawakad overrides these with
# the saved settings.
umrk_env_default CAT_STATUS_SHOW_WIFI "1"
umrk_env_default CAT_STATUS_SHOW_BLUETOOTH "1"
umrk_env_default CAT_STATUS_BT_STATE "0"
umrk_env_default CAT_STATUS_SHOW_BATTERY "1"
umrk_env_default CAT_STATUS_SHOW_BATTERY_LEVEL "0"
umrk_env_default CAT_STATUS_CLOCK "24"
umrk_env_default CAT_SHOW_HINTS "1"

unset _umrk_current _umrk_s _umrk_wh _umrk_xdg
unset -f umrk_path2_valid 2>/dev/null || true
