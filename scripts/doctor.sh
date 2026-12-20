#!/usr/bin/env bash
# Preflight checks for the xylem build and staging workspace.
# Hard requirements (docker, python3, ssh, zip) -> FAIL + non-zero exit.
# Toolchain image, xylem-toolchain repo, and unit reachability -> WARN.
# ADB is optional and reported as informational.
set -uo pipefail

LEAF_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE_DIR="${LEAF_WORKSPACE_DIR:-${WORKSPACE_DIR:-$(cd "$LEAF_ROOT/.." && pwd)}}"
TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE:-ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local}"
SSH_KEY="${LEAF_XYLEM_SSH_KEY:-${GG_SSH_KEY:-}}"
fail=0

pass() { printf "PASS  %s\n" "$1"; }
info() { printf "INFO  %s\n" "$1"; }
warn() { printf "WARN  %s\n" "$1"; }
die()  { printf "FAIL  %s\n" "$1"; fail=1; }

# Hard requirements: docker, python3, ssh, zip.
if command -v docker >/dev/null 2>&1; then
    pass "docker found"
    if docker image inspect "$TOOLCHAIN_IMAGE" >/dev/null 2>&1; then
        pass "toolchain image present: $TOOLCHAIN_IMAGE"
    else
        warn "toolchain image missing: $TOOLCHAIN_IMAGE (pull or build xylem-toolchain)"
    fi
else
    die "docker not found (needed for cross-compile)"
fi

if command -v python3 >/dev/null 2>&1; then
    pass "python3 found ($(python3 --version 2>&1 | head -1))"
else
    die "python3 not found"
fi

has_ssh=0
if command -v ssh >/dev/null 2>&1; then
    has_ssh=1
    pass "ssh found"
else
    die "ssh not found (needed for xylem-stage)"
fi

if command -v zip >/dev/null 2>&1; then
    pass "zip found"
else
    die "zip not found (needed for xylem-zip)"
fi

# Toolchain repo (warning only).
if [ -d "$WORKSPACE_DIR/xylem-toolchain/.git" ]; then
    pass "xylem-toolchain repo present: $WORKSPACE_DIR/xylem-toolchain"
else
    warn "xylem-toolchain repo missing (run: make bootstrap)"
fi

# Probe board units from xylem/boards/* with a short timeout (warning only).
if [ "$has_ssh" -eq 1 ] && [ -d "$LEAF_ROOT/xylem/boards" ]; then
    for board_file in "$LEAF_ROOT"/xylem/boards/*; do
        [ -f "$board_file" ] || continue
        board="$(basename "$board_file")"
        host="$(sed -n 's/^LAB_HOST=//p' "$board_file" | head -1)"
        [ -n "$host" ] || continue
        ssh_args=(
            -o UserKnownHostsFile=/dev/null
            -o StrictHostKeyChecking=no
            -o LogLevel=ERROR
            -o BatchMode=yes
            -o ConnectTimeout=2
        )
        if [ -n "$SSH_KEY" ]; then
            ssh_args+=(-i "$SSH_KEY" -o IdentitiesOnly=yes)
        fi
        if ssh "${ssh_args[@]}" "root@$host" true >/dev/null 2>&1; then
            pass "unit reachable over SSH: $board ($host)"
        else
            warn "unit not reachable over SSH: $board ($host)"
        fi
    done
fi

# ADB is optional on xylem.
if command -v adb >/dev/null 2>&1; then
    info "adb present (optional): $(adb version 2>/dev/null | head -1)"
else
    info "adb not found (optional)"
fi

exit $fail
