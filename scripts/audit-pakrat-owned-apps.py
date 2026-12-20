#!/usr/bin/env python3
"""Reject Pak Rat-owned optional apps from a Leaf xylem payload."""

from __future__ import annotations

import argparse
import json
import pathlib
import sys


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--platform",
        default="mlp1",
        help="target board platform id (default: mlp1)",
    )
    parser.add_argument(
        "payload_root",
        type=pathlib.Path,
        help="assembled xylem payload root holding .system/leaf/platforms/<platform> and Apps/",
    )
    parser.add_argument(
        "packages",
        nargs="+",
        metavar="PACKAGE.pak",
        help="Pak Rat-owned package names to reject",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> None:
    args = parse_args(argv)
    payload_root = args.payload_root
    owned = {name.casefold(): name for name in args.packages}

    manifest_path = (
        payload_root
        / ".system"
        / "leaf"
        / "platforms"
        / args.platform
        / "manifest.json"
    )
    if not manifest_path.is_file():
        raise SystemExit(f"error: missing platform manifest: {manifest_path}")
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise SystemExit(f"error: cannot read platform manifest {manifest_path}: {exc}") from exc
    if not isinstance(manifest, dict):
        raise SystemExit(f"error: platform manifest must be a JSON object: {manifest_path}")
    manifest_apps = manifest.get("managed_apps", [])
    if not isinstance(manifest_apps, list):
        raise SystemExit("error: platform manifest managed_apps must be a list")

    violations: list[str] = []
    for entry in manifest_apps:
        package = pathlib.PurePosixPath(str(entry)).name.casefold()
        if package in owned:
            violations.append(
                f"platform manifest claims Pak Rat-owned {owned[package]}: {entry}"
            )

    apps_root = payload_root / "Apps"
    if apps_root.is_dir():
        for path in sorted(apps_root.rglob("*")):
            package = path.name.casefold()
            if package in owned:
                violations.append(
                    f"payload stages Pak Rat-owned {owned[package]}: {path}"
                )

    if violations:
        raise SystemExit("error: " + "\nerror: ".join(violations))

    names = ", ".join(owned.values())
    print(f"Pak Rat ownership gate: optional apps absent from payload ({names})")


if __name__ == "__main__":
    main()
