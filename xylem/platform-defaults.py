#!/usr/bin/env python3
"""Make a payload's defaults another board's.

The catalog (defaults/systems.json and cores.json) is the MLP1's, from Leaf's
config/retroarch/mlp1, and the manifest is the MLP1's, from
miniloong-launcher-switcher's device/mlp1. The other boards run the same
binaries from the same layout, so theirs are the same files under their own
platform id, which Jawaka checks before it reads them.

  platform-defaults.py PLATFORM PLATFORM_DIR
"""

import json
import sys
from pathlib import Path

SOURCE = "mlp1"


def load(path):
    doc = json.loads(path.read_text(encoding="utf-8"))
    if doc.get("platform") != SOURCE:
        sys.exit(f"platform-defaults: {path} is not {SOURCE}'s")
    return doc


def save(path, doc):
    path.write_text(json.dumps(doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    platform, root = sys.argv[1], Path(sys.argv[2])

    systems = load(root / "defaults/systems.json")
    systems["platform"] = platform
    save(root / "defaults/systems.json", systems)

    cores = load(root / "defaults/cores.json")
    cores["platform"] = platform
    for core in cores["cores"]:
        core["platforms"] = [platform if p == SOURCE else p for p in core["platforms"]]
    save(root / "defaults/cores.json", cores)

    # The paks a release carries: none of the MLP1's own is built for another board.
    manifest = load(root / "manifest.json")
    manifest["platform"] = platform
    manifest["managed_apps"] = [a for a in manifest["managed_apps"] if a.startswith("shared/")]
    save(root / "manifest.json", manifest)


if __name__ == "__main__":
    main()
