#!/usr/bin/env bash
# Clone any missing sibling repos into Leaf's parent workspace.
# Usage: LEAF_WORKSPACE_DIR=/path scripts/bootstrap.sh <repo> [<repo> ...] [--optional <repo> ...]
set -euo pipefail

LEAF_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE_DIR="${LEAF_WORKSPACE_DIR:-${WORKSPACE_DIR:-$(cd "$LEAF_ROOT/.." && pwd)}}"

# repo name -> clone URL
url_for() {
    case "$1" in
        umrk-workspace)              echo "https://github.com/Utility-Muffin-Research-Kitchen/umrk-workspace.git" ;;
        Catastrophe)                 echo "https://github.com/Helaas/Catastrophe.git" ;;
        Jawaka)                      echo "https://github.com/Helaas/Jawaka.git" ;;
        Thing-File)                  echo "https://github.com/Utility-Muffin-Research-Kitchen/Thing-File.git" ;;
        ssh-server)                  echo "https://github.com/Helaas/ssh-server.git" ;;
        CentralScrutinizer)          echo "https://github.com/Utility-Muffin-Research-Kitchen/CentralScrutinizer.git" ;;
        Fugazi)                      echo "https://github.com/Utility-Muffin-Research-Kitchen/Fugazi.git" ;;
        joes-calibrage)              echo "https://github.com/Utility-Muffin-Research-Kitchen/joes-calibrage.git" ;;
        PPSSPP-spruce)               echo "https://github.com/Utility-Muffin-Research-Kitchen/PPSSPP-spruce.git" ;;
        steward-fu-nds)              echo "https://github.com/Helaas/nds.git" ;;
        N64-standalone)              echo "https://github.com/Utility-Muffin-Research-Kitchen/leaf-n64-standalone.git" ;;
        Flycast-standalone)          echo "https://github.com/Utility-Muffin-Research-Kitchen/Flycast-standalone.git" ;;
        Yabasanshiro-standalone)     echo "https://github.com/Utility-Muffin-Research-Kitchen/Yabasanshiro-standalone.git" ;;
        Fun-Drastic-standalone)      echo "https://github.com/Utility-Muffin-Research-Kitchen/Fun-Drastic-standalone.git" ;;
        Fun-Drastic-src)             echo "https://github.com/Utility-Muffin-Research-Kitchen/Fun-Drastic-src.git" ;;
        retroarch-builds)            echo "https://github.com/Utility-Muffin-Research-Kitchen/retroarch-builds.git" ;;
        Cores-spruce)                echo "https://github.com/Utility-Muffin-Research-Kitchen/Cores-spruce.git" ;;
        mlp1-toolchain)              echo "https://github.com/Utility-Muffin-Research-Kitchen/mlp1-toolchain.git" ;;
        miniloong-launcher-switcher) echo "https://github.com/Helaas/miniloong-launcher-switcher.git" ;;
        miniloong-adb-keeper)        echo "https://github.com/Helaas/miniloong-adb-keeper.git" ;;
        leaf-contracts)              echo "https://github.com/Utility-Muffin-Research-Kitchen/leaf-contracts.git" ;;
        ScummVM-pak)                 echo "https://github.com/Utility-Muffin-Research-Kitchen/ScummVM-pak.git" ;;
        *) echo "" ;;
    esac
}

# Repos whose main is the xylem line (Leaf 1.x): the 0.14.x lane clones
# their release/0.14 branch instead of the default branch.
branch_for() {
    case "$1" in
        Catastrophe|Jawaka) echo "release/0.14" ;;
        *) echo "" ;;
    esac
}

# Repos whose main now builds for xylem only, at the commits v0.14.1-beta.2
# was built from. A 0.14.x fix in one of them needs a branch from its commit
# here, and that branch's commit put in its place.
commit_for() {
    case "$1" in
        CentralScrutinizer)      echo "a4dab60d2b81fbb40247097c47645b3a573a14ea" ;;
        Cores-spruce)            echo "db67dec4da992d9416b7c735d971955fdd145970" ;;
        Flycast-standalone)      echo "21153b2e97cdd9e09563bfa023863424f8f2be50" ;;
        Fugazi)                  echo "5ee9de7c1cf928baaf3627b98332396d42150d82" ;;
        Fun-Drastic-src)         echo "75148764fd171f0f0e013fa3a13bedd9b9fb0991" ;;
        Fun-Drastic-standalone)  echo "d7c6e6f087119fe9fa7a4155c0bd5ab85daba5d0" ;;
        N64-standalone)          echo "047d09a6f507f3dcb0aaeb4e2f42870c25949498" ;;
        PPSSPP-spruce)           echo "12b224acc7be4e11bddc860e44bdb15d1ec99564" ;;
        Thing-File)              echo "60c887d220666c402850f4892f2dbf3daeed384d" ;;
        Yabasanshiro-standalone) echo "02c1b8ca6267bcc5fbb8852d8a5e087f5795ee1a" ;;
        joes-calibrage)          echo "3d3b1d257eb34c0aecfaab733cf363cbd91e74b1" ;;
        retroarch-builds)        echo "1a725930f1f1b7603134fa0e815caed05d49fe9a" ;;
        *) echo "" ;;
    esac
}

required_repos=()
optional_repos=()
mode="required"

for arg in "$@"; do
    case "$arg" in
        --optional)
            mode="optional"
            ;;
        --required)
            mode="required"
            ;;
        *)
            if [ "$mode" = "optional" ]; then
                optional_repos+=("$arg")
            else
                required_repos+=("$arg")
            fi
            ;;
    esac
done

clone_repo() {
    local repo="$1"
    local optional="$2"
    local dest url branch commit current

    dest="$WORKSPACE_DIR/$repo"
    if [ -d "$dest/.git" ]; then
        branch="$(branch_for "$repo")"
        if [ -n "$branch" ]; then
            current="$(git -C "$dest" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
            if [ "$current" != "$branch" ]; then
                echo "warn    $repo (present, on ${current:-detached HEAD}; release/0.14 expects $branch)" >&2
                return 0
            fi
        fi
        commit="$(commit_for "$repo")"
        if [ -n "$commit" ]; then
            current="$(git -C "$dest" rev-parse --verify --quiet HEAD 2>/dev/null || true)"
            if [ "$current" != "$commit" ]; then
                echo "warn    $repo (present, at ${current:0:7}; release/0.14 builds from ${commit:0:7})" >&2
                return 0
            fi
        fi
        echo "ok      $repo (present)"
        return 0
    fi
    if [ -e "$dest" ]; then
        echo "warn    $repo ($dest exists but is not a git repo; leaving untouched)" >&2
        return 0
    fi
    url="$(url_for "$repo")"
    if [ -z "$url" ]; then
        if [ "$optional" = "1" ]; then
            return 0
        fi
        echo "error   $repo (no known remote)" >&2
        return 1
    fi
    if [ "$optional" = "1" ]; then
        if ! GIT_TERMINAL_PROMPT=0 git ls-remote "$url" HEAD >/dev/null 2>&1; then
            return 0
        fi
    fi
    branch="$(branch_for "$repo")"
    commit="$(commit_for "$repo")"
    if [ -n "$branch" ]; then
        echo "clone   $repo <- $url ($branch)"
        git clone --branch "$branch" "$url" "$dest"
    elif [ -n "$commit" ]; then
        echo "clone   $repo <- $url (${commit:0:7})"
        git clone --no-checkout "$url" "$dest"
        git -C "$dest" -c advice.detachedHead=false checkout --quiet --detach "$commit"
    else
        echo "clone   $repo <- $url"
        git clone "$url" "$dest"
    fi
}

for repo in "${required_repos[@]}"; do
    clone_repo "$repo" 0
done

for repo in "${optional_repos[@]}"; do
    clone_repo "$repo" 1
done
