#!/usr/bin/env bash
# Leaf app package policy. Source this file, then call:
#   leaf_app_policy <repo> <workspace_root> [device]
#
# Outputs globals:
#   package_target
#   package_platform
#   package_dir
#   package_name
#   destination_platform
#   supported_devices
#   distribution      release | pakrat

leaf_known_platform() {
    case "${1:-}" in
        mlp1|rgdsplus|tg5040|tg5050|my355|mac|shared) return 0 ;;
        *) return 1 ;;
    esac
}

# Repo names of the optional apps Pak Rat owns. These must never appear in a
# bootstrap repo list or in STAGE_APPS: the release image must not carry them,
# and bootstrap must not require them.
#
# An optional app needs an entry in BOTH this list and
# leaf_pakrat_owned_package_names below -- they feed different audits. This one
# drives the STAGE_APPS and bootstrap checks, which match repo names; that one
# drives the release-ZIP and managed-app ownership audit, which matches package
# names. Neither is derivable from the other by string manipulation
# (PortMaster-mlp1 ships PortMaster.pak), so the policy smoke asserts the two
# lists agree in both directions rather than trusting this comment.
leaf_pakrat_owned_repos() {
    printf '%s\n' \
        "Leaf-Itchio-Pak" \
        "DiscoBoy" \
        "VideoFromHell" \
        "Nimbus" \
        "PortMaster-mlp1" \
        "Leaf-Syncthing-Pak" \
        "Leaf-RAOfflineProxy-Pak" \
        "DSperate-pak"
}


leaf_pakrat_owned_package_names() {
    printf '%s\n' \
        "Itch-io.pak" \
        "DiscoBoy.pak" \
        "VideoFromHell.pak" \
        "Nimbus.pak" \
        "PortMaster.pak" \
        "Syncthing.pak" \
        "RAOfflineProxy.pak" \
        "DSperate.pak"
}

leaf_app_policy() {
    local app="${1:-}"
    local workspace_dir="${2:-}"
    local device="${3:-}"

    package_target=
    package_platform=
    package_dir=
    package_name=
    destination_platform=
    supported_devices=
    distribution=

    local target_platform="mlp1"
    case "$device" in
        rgdsplus) target_platform="rgdsplus" ;;
    esac

    case "$app" in
        Leaf-Syncthing-Pak)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/Leaf-Syncthing-Pak/build/mlp1/package/Syncthing.pak"
            package_name="Syncthing.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        Leaf-RAOfflineProxy-Pak)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/Leaf-RAOfflineProxy-Pak/build/mlp1/package/RAOfflineProxy.pak"
            package_name="RAOfflineProxy.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        Leaf-Itchio-Pak)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/Leaf-Itchio-Pak/build/mlp1/package/Itch-io.pak"
            package_name="Itch-io.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        DiscoBoy)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/DiscoBoy/build/mlp1/package/DiscoBoy.pak"
            package_name="DiscoBoy.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        VideoFromHell)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/VideoFromHell/build/mlp1/package/VideoFromHell.pak"
            package_name="VideoFromHell.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        Nimbus)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/Nimbus/build/mlp1/package/Nimbus.pak"
            package_name="Nimbus.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        PortMaster-mlp1)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/PortMaster-mlp1/build/mlp1/package/PortMaster.pak"
            package_name="PortMaster.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        ScummVM-pak)
            package_target="package-mlp1"
            package_dir="$workspace_dir/ScummVM-pak/build/package/ScummVM.pak"
            package_name="ScummVM.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        DSperate-pak)
            package_target="package-mlp1"
            package_dir="$workspace_dir/DSperate-pak/build/package/DSperate.pak"
            package_name="DSperate.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="pakrat"
            ;;
        ssh-server)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/ssh-server/build/mlp1/package/SSHServer.pak"
            package_name="SSHServer.pak"
            destination_platform="mlp1"
            supported_devices="mlp1"
            distribution="release"
            ;;
        Thing-File)
            package_target="package-platform"
            package_platform="$target_platform"
            package_dir="$workspace_dir/Thing-File/build/$target_platform/package/Thing-File.pak"
            package_name="Thing-File.pak"
            destination_platform="$target_platform"
            supported_devices="mlp1 rgdsplus"
            distribution="release"
            ;;
        CentralScrutinizer)
            package_target="package-platform"
            package_platform="$target_platform"
            package_dir="$workspace_dir/CentralScrutinizer/build/$target_platform/package/CentralScrutinizer.pak"
            package_name="CentralScrutinizer.pak"
            destination_platform="$target_platform"
            supported_devices="mlp1 rgdsplus"
            distribution="release"
            ;;
        Fugazi)
            package_target="package-platform"
            package_platform="$target_platform"
            package_dir="$workspace_dir/Fugazi/build/$target_platform/package/Fugazi.pak"
            package_name="Fugazi.pak"
            destination_platform="$target_platform"
            supported_devices="mlp1 rgdsplus"
            distribution="release"
            ;;
        joes-calibrage)
            package_target="package-platform"
            package_platform="$target_platform"
            package_dir="$workspace_dir/joes-calibrage/build/$target_platform/package/Joe's Calibrage.pak"
            package_name="Joe's Calibrage.pak"
            destination_platform="$target_platform"
            supported_devices="mlp1 rgdsplus"
            distribution="release"
            ;;
        retroarch-builds)
            package_target="package-platform"
            package_platform="mlp1"
            package_dir="$workspace_dir/retroarch-builds/build/package/RetroArch.pak"
            package_name="RetroArch.pak"
            destination_platform="shared"
            supported_devices="mlp1"
            distribution="release"
            ;;
        *)
            return 1
            ;;
    esac

    leaf_known_platform "$destination_platform" || return 1
    if [ -n "$package_platform" ]; then
        leaf_known_platform "$package_platform" || return 1
    fi
    case "$distribution" in
        release|pakrat) ;;
        *) return 1 ;;
    esac

    if [ -n "$device" ]; then
        leaf_known_platform "$device" || return 2
        case " $supported_devices " in
            *" $device "*) ;;
            *) return 2 ;;
        esac
    fi

    return 0
}
