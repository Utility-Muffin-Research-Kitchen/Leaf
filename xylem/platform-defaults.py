#!/usr/bin/env python3
"""Adapt a payload's defaults and manifest for a xylem board.

The defaults and manifest come from Leaf's config/retroarch/mlp1. The other
boards run the same binaries from the same layout, so theirs are the same
files under their own platform id, which Jawaka checks before it reads them.

On every xylem board, SSH is provided by the OS (xylem-ssh) rather than
SSHServer.pak, while the other bundled paks live under <platform>/ alongside
shared/RetroArch.pak. With --no-bundled, only shared entries and managed
<platform>/<Name>.pak entries present under Apps/<platform>/ are kept.

  platform-defaults.py [--bundled | --no-bundled] [--apps-dir DIR] PLATFORM PLATFORM_DIR
"""

import argparse
import json
import sys
from pathlib import Path

SOURCE = "mlp1"
EXCLUDED_MANAGED_APPS = {f"{SOURCE}/SSHServer.pak"}
# Cores left out per board. rgdsplus has two physical panels, so single-panel
# TATE rotation does not apply there.
EXCLUDED_CORES_BY_PLATFORM = {
    "rgdsplus": {"dsperate_tate"},
}


def load(path):
    doc = json.loads(path.read_text(encoding="utf-8"))
    if doc.get("platform") != SOURCE:
        sys.exit(f"platform-defaults: {path} is not {SOURCE}'s")
    return doc


def save(path, doc):
    path.write_text(json.dumps(doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def rewrite_managed_apps(managed_apps, platform, bundled=True, apps_dir=None):
    rewritten = []
    source_prefix = f"{SOURCE}/"
    for app in managed_apps:
        if app in EXCLUDED_MANAGED_APPS:
            continue
        if app.startswith(source_prefix):
            pak_name = app[len(source_prefix):]
            if not bundled and (apps_dir is None or not (apps_dir / pak_name).is_dir()):
                continue
            rewritten.append(f"{platform}/{pak_name}")
        elif app.startswith("shared/"):
            rewritten.append(app)
    return rewritten


def parse_args(argv):
    parser = argparse.ArgumentParser(
        usage="platform-defaults.py [--bundled | --no-bundled] [--apps-dir DIR] PLATFORM PLATFORM_DIR",
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument(
        "--bundled",
        action="store_true",
        default=True,
        help="Keep bundled platform managed apps (default)",
    )
    group.add_argument(
        "--no-bundled",
        action="store_false",
        dest="bundled",
        help="Keep only shared managed apps and platform paks present in Apps/<platform>/",
    )
    parser.add_argument(
        "--apps-dir",
        type=Path,
        default=None,
        help="Directory to check for staged <platform>/*.pak bundles when --no-bundled is set",
    )
    parser.add_argument("platform")
    parser.add_argument("root", type=Path)
    return parser.parse_args(argv)


def main():
    args = parse_args(sys.argv[1:])
    platform, root = args.platform, args.root
    apps_dir = args.apps_dir
    if not args.bundled and apps_dir is None:
        apps_dir = root.resolve().parent.parent.parent.parent / "Apps" / platform

    systems = load(root / "defaults/systems.json")
    cores = load(root / "defaults/cores.json")
    excluded_cores = EXCLUDED_CORES_BY_PLATFORM.get(platform, set())
    if excluded_cores:
        for system in systems.get("systems", []):
            default_core = system.get("default_core")
            if default_core in excluded_cores:
                sys.exit(
                    f"platform-defaults: cannot remove default_core {default_core!r} "
                    f"for system {system.get('id')!r} on {platform}"
                )
            if system.get("legacy_flat_core") in excluded_cores:
                del system["legacy_flat_core"]
            alternates = system.get("alternate_cores")
            if isinstance(alternates, list):
                system["alternate_cores"] = [
                    core_id for core_id in alternates if core_id not in excluded_cores
                ]
        cores["cores"] = [
            core for core in cores.get("cores", []) if core.get("id") not in excluded_cores
        ]

    if platform != SOURCE or excluded_cores:
        if platform != SOURCE:
            systems["platform"] = platform
            cores["platform"] = platform
            for core in cores["cores"]:
                core["platforms"] = [platform if p == SOURCE else p for p in core["platforms"]]
        save(root / "defaults/systems.json", systems)
        save(root / "defaults/cores.json", cores)

    manifest = load(root / "manifest.json")
    manifest["platform"] = platform
    manifest["managed_apps"] = rewrite_managed_apps(
        manifest["managed_apps"], platform, bundled=args.bundled, apps_dir=apps_dir
    )
    save(root / "manifest.json", manifest)


if __name__ == "__main__":
    main()
