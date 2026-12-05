#!/usr/bin/env python3
"""Tests xylem/platform-defaults.py on a small copy of the MLP1's defaults."""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "platform-defaults.py"


def write(path, doc):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(doc), encoding="utf-8")


def fixture(root, platform="mlp1"):
    write(root / "defaults/systems.json",
          {"version": 2, "platform": platform, "systems": [
              {"id": "SFC", "name": "Super Nintendo"},
              {"id": "PORTS", "default_core": "ports", "rom_root": "Roms/PORTS"}]})
    write(root / "defaults/cores.json",
          {"version": 2, "platform": platform, "cores": [
              {"id": "snes9x", "platforms": ["mlp1"], "path": None},
              {"id": "ppsspp", "platforms": ["mlp1"], "path": "emulators/ppsspp/launch.sh"},
              {"id": "ports", "platforms": ["mlp1"], "path": "emulators/ports/launch.sh"}]})
    write(root / "manifest.json",
          {"platform": platform, "managed_apps": ["mlp1/SSHServer.pak", "shared/RetroArch.pak"]})


def run(root, platform):
    return subprocess.run([sys.executable, str(SCRIPT), platform, str(root)],
                          capture_output=True, text=True)


with tempfile.TemporaryDirectory(dir=SCRIPT.parent) as tmp:
    root = Path(tmp) / "rgdsplus"
    fixture(root)
    done = run(root, "rgdsplus")
    assert done.returncode == 0, done.stderr
    systems = json.loads((root / "defaults/systems.json").read_text())
    cores = json.loads((root / "defaults/cores.json").read_text())
    manifest = json.loads((root / "manifest.json").read_text())
    assert systems["platform"] == cores["platform"] == manifest["platform"] == "rgdsplus"
    by_system = {s["id"]: s for s in systems["systems"]}
    assert by_system["SFC"]["name"] == "Super Nintendo"
    assert by_system["PORTS"]["rom_root"] == "Roms/PORTS"
    assert by_system["PORTS"]["default_core"] == "ports"
    by_core = {c["id"]: c for c in cores["cores"]}
    assert all(c["platforms"] == ["rgdsplus"] for c in by_core.values())
    assert by_core["ppsspp"]["path"] == "emulators/ppsspp/launch.sh"
    assert by_core["ports"]["path"] == "emulators/ports/launch.sh"
    assert manifest["managed_apps"] == ["shared/RetroArch.pak"]
    for path in root.rglob("*.json"):
        assert "mlp1" not in path.read_text(), path

    # Not the MLP1's: refused, whether it was done already or is something else
    assert run(root, "rgdsplus").returncode != 0
    other = Path(tmp) / "other"
    fixture(other, "tg5040")
    assert run(other, "rgdsplus").returncode != 0

print("platform-defaults: passed")
