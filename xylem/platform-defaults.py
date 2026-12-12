#!/usr/bin/env python3
"""Adapt a payload's defaults and manifest for a xylem board.

The catalog (defaults/systems.json and cores.json) is the MLP1's, from Leaf's
config/retroarch/mlp1, and the manifest is the MLP1's, from
miniloong-launcher-switcher's device/mlp1. The other boards run the same
binaries from the same layout, so theirs are the same files under their own
platform id, which Jawaka checks before it reads them.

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
    if platform != SOURCE:
        systems["platform"] = platform
        save(root / "defaults/systems.json", systems)

        cores["platform"] = platform
        for core in cores["cores"]:
            core["platforms"] = [platform if p == SOURCE else p for p in core["platforms"]]
        save(root / "defaults/cores.json", cores)

    manifest = load(root / "manifest.json")
    manifest["platform"] = platform
    manifest["managed_apps"] = rewrite_managed_apps(
        manifest["managed_apps"], platform, bundled=args.bundled, apps_dir=apps_dir
    )
    save(root / "manifest.json", manifest)


if __name__ == "__main__":
    main()
