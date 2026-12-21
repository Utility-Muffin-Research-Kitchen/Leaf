#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LEAF_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORKSPACE_ROOT="$(cd "$LEAF_ROOT/.." && pwd)"

# shellcheck source=scripts/app-package-policy.sh
. "$SCRIPT_DIR/app-package-policy.sh"

assert_policy() {
    local app="$1"
    local expected_package="$2"
    local expected_distribution="$3"
    local board="${4:-mlp1}"

    leaf_app_policy "$app" "$WORKSPACE_ROOT" "$board"
    [ "$package_name" = "$expected_package" ] || {
        echo "unexpected package for $app ($board): $package_name" >&2
        exit 1
    }
    [ "$distribution" = "$expected_distribution" ] || {
        echo "unexpected distribution for $app ($board): $distribution" >&2
        exit 1
    }
}

assert_policy Leaf-Itchio-Pak Itch-io.pak pakrat
assert_policy Leaf-Syncthing-Pak Syncthing.pak pakrat
assert_policy Leaf-RAOfflineProxy-Pak RAOfflineProxy.pak pakrat
assert_policy DiscoBoy DiscoBoy.pak pakrat
assert_policy VideoFromHell VideoFromHell.pak pakrat
assert_policy Nimbus Nimbus.pak pakrat
assert_policy PortMaster-xylem PortMaster.pak pakrat
assert_policy PortMaster-xylem PortMaster.pak pakrat rgdsplus
assert_policy ScummVM-pak ScummVM.pak pakrat
assert_policy Thing-File Thing-File.pak release
assert_policy CentralScrutinizer CentralScrutinizer.pak release
assert_policy Fugazi Fugazi.pak release
assert_policy joes-calibrage "Joe's Calibrage.pak" release
assert_policy retroarch-builds RetroArch.pak release

for repo in Thing-File CentralScrutinizer Fugazi joes-calibrage; do
    leaf_app_policy "$repo" "$WORKSPACE_ROOT" rgdsplus
    [ "$package_platform" = "rgdsplus" ] || {
        echo "unexpected rgdsplus package_platform for $repo: $package_platform" >&2
        exit 1
    }
    [ "$destination_platform" = "rgdsplus" ] || {
        echo "unexpected rgdsplus destination_platform for $repo: $destination_platform" >&2
        exit 1
    }
    [ "$package_dir" = "$WORKSPACE_ROOT/$repo/build/rgdsplus/package/$package_name" ] || {
        echo "unexpected rgdsplus package_dir for $repo: $package_dir" >&2
        exit 1
    }
done
# One package for every board, in Apps/shared
leaf_app_policy retroarch-builds "$WORKSPACE_ROOT" rgdsplus
[ "$package_platform" = "rgdsplus" ] && [ "$destination_platform" = "shared" ] &&
    [ "$package_dir" = "$WORKSPACE_ROOT/retroarch-builds/build/package/RetroArch.pak" ] || {
    echo "unexpected rgdsplus policy for retroarch-builds: $package_platform $destination_platform $package_dir" >&2
    exit 1
}

for removed in ssh-server PortMaster-mlp1; do
    if leaf_app_policy "$removed" "$WORKSPACE_ROOT" mlp1 2>/dev/null; then
        echo "$removed unexpectedly accepted by leaf_app_policy" >&2
        exit 1
    fi
done

# Tie leaf_pakrat_owned_repos to the policy table so drift cannot narrow the
# BUNDLED_APPS and bootstrap checks.
pakrat_repos=()
while IFS= read -r repo; do
    [ -n "$repo" ] && pakrat_repos+=("$repo")
done < <(leaf_pakrat_owned_repos)

[ "${#pakrat_repos[@]}" -gt 0 ] || {
    echo "leaf_pakrat_owned_repos is empty" >&2
    exit 1
}

pakrat_repo_packages=()
for repo in "${pakrat_repos[@]}"; do
    leaf_app_policy "$repo" "$WORKSPACE_ROOT" mlp1 || {
        echo "leaf_pakrat_owned_repos lists an unknown repo: $repo" >&2
        exit 1
    }
    [ "$distribution" = "pakrat" ] || {
        echo "leaf_pakrat_owned_repos lists a non-Pak Rat repo: $repo" >&2
        exit 1
    }
    pakrat_repo_packages+=("$package_name")
done

# The two lists must agree in both directions: repo names drive BUNDLED_APPS
# and bootstrap audits, while package names drive the zip ownership audit.
pakrat_package_names=()
while IFS= read -r package; do
    [ -n "$package" ] && pakrat_package_names+=("$package")
done < <(leaf_pakrat_owned_package_names)

for package in "${pakrat_package_names[@]}"; do
    case " ${pakrat_repo_packages[*]} " in
        *" $package "*) ;;
        *)
            echo "Pak Rat package $package has no repo in leaf_pakrat_owned_repos" >&2
            exit 1
            ;;
    esac
done

for package in "${pakrat_repo_packages[@]}"; do
    case " ${pakrat_package_names[*]} " in
        *" $package "*) ;;
        *)
            echo "$package is owned by a repo in leaf_pakrat_owned_repos but is" \
                 "missing from leaf_pakrat_owned_package_names" >&2
            exit 1
            ;;
    esac
done

pakrat_repo_patterns=()
for repo in "${pakrat_repos[@]}"; do
    pakrat_repo_patterns+=("$(printf '%s' "$repo" | sed 's/[][^$.*+?(){}|\\]/\\&/g')")
done
PAKRAT_REPO_RE="$(IFS='|'; printf '%s' "${pakrat_repo_patterns[*]}")"

audit_bundled_apps_definitions() {
    local grep_bin="$1"
    shift
    local file definitions status

    command -v "$grep_bin" >/dev/null 2>&1 || {
        echo "BUNDLED_APPS audit command not found: $grep_bin" >&2
        return 1
    }
    for file in "$@"; do
        [ -f "$file" ] && [ -r "$file" ] || {
            echo "BUNDLED_APPS audit input is missing or unreadable: $file" >&2
            return 1
        }
        if definitions="$("$grep_bin" -E '^BUNDLED_APPS=' "$file")"; then
            :
        else
            status=$?
            if [ "$status" -eq 1 ]; then
                echo "no BUNDLED_APPS definition found in $file" >&2
            else
                echo "failed to read BUNDLED_APPS definitions from $file (grep status $status)" >&2
            fi
            return 1
        fi
        if printf '%s\n' "$definitions" | \
            "$grep_bin" -qiE "$PAKRAT_REPO_RE"; then
            echo "Pak Rat-owned optional app leaked into BUNDLED_APPS in $file" >&2
            return 1
        else
            status=$?
            if [ "$status" -ne 1 ]; then
                echo "failed to inspect BUNDLED_APPS definitions from $file (grep status $status)" >&2
                return 1
            fi
        fi
    done
}

fixture="$(mktemp -d "${TMPDIR:-/tmp}/leaf-pakrat-policy.XXXXXX")"
trap 'rm -rf "$fixture"' EXIT HUP INT TERM

stage_fixture="$fixture/bundled-apps"
mkdir -p "$stage_fixture"
printf 'BUNDLED_APPS="CentralScrutinizer Thing-File"\n' >"$stage_fixture/clean.sh"
printf '# no default app list here\n' >"$stage_fixture/missing-definition.sh"
printf 'BUNDLED_APPS="Thing-File VideoFromHell"\n' >"$stage_fixture/forbidden.sh"
printf 'BUNDLED_APPS="Thing-File"\n' >"$stage_fixture/unreadable.sh"
printf '#!/bin/sh\nexit 2\n' >"$stage_fixture/grep-read-error"
chmod 700 "$stage_fixture/grep-read-error"
chmod 000 "$stage_fixture/unreadable.sh"

audit_bundled_apps_definitions grep "$stage_fixture/clean.sh" || {
    echo "BUNDLED_APPS fixture rejected clean definition" >&2
    exit 1
}
if audit_bundled_apps_definitions "$stage_fixture/missing-grep" \
    "$stage_fixture/clean.sh" >/dev/null 2>&1; then
    echo "BUNDLED_APPS fixture accepted a missing grep command" >&2
    exit 1
fi
if audit_bundled_apps_definitions "$stage_fixture/grep-read-error" \
    "$stage_fixture/clean.sh" >/dev/null 2>&1; then
    echo "BUNDLED_APPS fixture accepted grep status 2" >&2
    exit 1
fi
if audit_bundled_apps_definitions grep \
    "$stage_fixture/clean.sh" "$stage_fixture/missing-definition.sh" >/dev/null 2>&1; then
    echo "BUNDLED_APPS fixture accepted a missing definition" >&2
    exit 1
fi
if audit_bundled_apps_definitions grep \
    "$stage_fixture/clean.sh" "$stage_fixture/missing.sh" >/dev/null 2>&1; then
    echo "BUNDLED_APPS fixture accepted a missing input file" >&2
    exit 1
fi
if [ ! -r "$stage_fixture/unreadable.sh" ]; then
    if audit_bundled_apps_definitions grep \
        "$stage_fixture/clean.sh" "$stage_fixture/unreadable.sh" >/dev/null 2>&1; then
        echo "BUNDLED_APPS fixture accepted an unreadable input file" >&2
        exit 1
    fi
fi
chmod 600 "$stage_fixture/unreadable.sh"
if audit_bundled_apps_definitions grep \
    "$stage_fixture/clean.sh" "$stage_fixture/forbidden.sh" >/dev/null 2>&1; then
    echo "BUNDLED_APPS fixture accepted a forbidden app" >&2
    exit 1
fi

audit_bundled_apps_definitions grep "$LEAF_ROOT/xylem/stage-xylem.sh"

# Bootstrap must neither require nor probe Pak Rat-owned repos.
audit_bootstrap_repos() {
    local file="$1" repo

    [ -f "$file" ] && [ -r "$file" ] || {
        echo "bootstrap repo audit input is missing or unreadable: $file" >&2
        return 1
    }
    for repo in "${pakrat_repos[@]}"; do
        if grep -q -- "$repo" "$file"; then
            echo "$repo leaked into bootstrap repos in $file" >&2
            return 1
        fi
    done
}

bootstrap_fixture="$fixture/bootstrap"
mkdir -p "$bootstrap_fixture"
printf 'REQUIRED_REPOS := Catastrophe Jawaka Thing-File\nOPTIONAL_PRIVATE_REPOS := umrk-workspace\n' \
    >"$bootstrap_fixture/clean.mk"

audit_bootstrap_repos "$bootstrap_fixture/clean.mk" || {
    echo "bootstrap fixture rejected a clean repo list" >&2
    exit 1
}
if audit_bootstrap_repos "$bootstrap_fixture/missing.mk" >/dev/null 2>&1; then
    echo "bootstrap fixture accepted a missing input file" >&2
    exit 1
fi

for repo in "${pakrat_repos[@]}"; do
    printf 'REQUIRED_REPOS := Catastrophe Jawaka %s\nOPTIONAL_PRIVATE_REPOS := umrk-workspace\n' \
        "$repo" >"$bootstrap_fixture/required.mk"
    if audit_bootstrap_repos "$bootstrap_fixture/required.mk" >/dev/null 2>&1; then
        echo "bootstrap fixture accepted required $repo" >&2
        exit 1
    fi

    printf 'REQUIRED_REPOS := Catastrophe Jawaka\nOPTIONAL_PRIVATE_REPOS := umrk-workspace %s\n' \
        "$repo" >"$bootstrap_fixture/optional.mk"
    if audit_bootstrap_repos "$bootstrap_fixture/optional.mk" >/dev/null 2>&1; then
        echo "bootstrap fixture accepted optional $repo" >&2
        exit 1
    fi
done

audit_bootstrap_repos "$LEAF_ROOT/stage/common.mk"

release_forbidden_packages=()
while IFS= read -r package; do
    [ -n "$package" ] && release_forbidden_packages+=("$package")
done < <(leaf_pakrat_owned_package_names)

for board in mlp1 rgdsplus; do
    board_fx="$fixture/xylem-$board"
    mkdir -p "$board_fx/.system/leaf/platforms/$board" "$board_fx/Apps/$board"
    printf '{"managed_apps": []}\n' >"$board_fx/.system/leaf/platforms/$board/manifest.json"

    python3 "$SCRIPT_DIR/audit-pakrat-owned-apps.py" \
        --platform "$board" "$board_fx" "${release_forbidden_packages[@]}" >/dev/null

    for package in "${release_forbidden_packages[@]}"; do
        printf '{"managed_apps": ["%s/%s"]}\n' "$board" "$package" \
            >"$board_fx/.system/leaf/platforms/$board/manifest.json"
        if python3 "$SCRIPT_DIR/audit-pakrat-owned-apps.py" \
            --platform "$board" "$board_fx" "${release_forbidden_packages[@]}" >/dev/null 2>&1; then
            echo "ownership audit accepted manifest-owned $package ($board)" >&2
            exit 1
        fi
        printf '{"managed_apps": []}\n' >"$board_fx/.system/leaf/platforms/$board/manifest.json"

        mkdir -p "$board_fx/Apps/$board/$package"
        if python3 "$SCRIPT_DIR/audit-pakrat-owned-apps.py" \
            --platform "$board" "$board_fx" "${release_forbidden_packages[@]}" >/dev/null 2>&1; then
            echo "ownership audit accepted staged $package ($board)" >&2
            exit 1
        fi
        rmdir "$board_fx/Apps/$board/$package"
    done
done

echo "app-package-policy-smoke: PASS"
