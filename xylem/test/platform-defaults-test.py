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
              {"id": "NDS", "default_core": "dsperate",
               "alternate_cores": ["dsperate_tate", "fun_drastic"]},
              {"id": "PORTS", "default_core": "ports", "rom_root": "Roms/PORTS"}]})
    write(root / "defaults/cores.json",
          {"version": 2, "platform": platform, "cores": [
              {"id": "snes9x", "platforms": ["mlp1"], "path": None},
              {"id": "dsperate", "platforms": ["mlp1"], "path": "emulators/dsperate/launch.sh"},
              {"id": "dsperate_tate", "platforms": ["mlp1"], "path": "emulators/dsperate/launch.sh"},
              {"id": "fun_drastic", "platforms": ["mlp1"], "path": "emulators/fun-drastic/launch.sh"},
              {"id": "ppsspp", "platforms": ["mlp1"], "path": "emulators/ppsspp/launch.sh"},
              {"id": "ports", "platforms": ["mlp1"], "path": "emulators/ports/launch.sh"}]})
    write(root / "manifest.json",
          {"platform": platform, "managed_apps": [
              "mlp1/SSHServer.pak",
              "mlp1/Thing-File.pak",
              "mlp1/CentralScrutinizer.pak",
              "mlp1/Fugazi.pak",
              "mlp1/Joe's Calibrage.pak",
              "shared/RetroArch.pak"]})


def run(root, platform, *extra):
    return subprocess.run(
        [sys.executable, str(SCRIPT), *extra, platform, str(root)],
        capture_output=True,
        text=True,
    )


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
    assert by_system["NDS"]["default_core"] == "dsperate"
    assert by_system["NDS"]["alternate_cores"] == ["fun_drastic"]
    assert by_system["PORTS"]["rom_root"] == "Roms/PORTS"
    assert by_system["PORTS"]["default_core"] == "ports"
    by_core = {c["id"]: c for c in cores["cores"]}
    assert "dsperate_tate" not in by_core
    assert "dsperate" in by_core and "fun_drastic" in by_core
    assert all(c["platforms"] == ["rgdsplus"] for c in by_core.values())
    assert by_core["ppsspp"]["path"] == "emulators/ppsspp/launch.sh"
    assert by_core["ports"]["path"] == "emulators/ports/launch.sh"
    assert manifest["managed_apps"] == [
        "rgdsplus/Thing-File.pak",
        "rgdsplus/CentralScrutinizer.pak",
        "rgdsplus/Fugazi.pak",
        "rgdsplus/Joe's Calibrage.pak",
        "shared/RetroArch.pak",
    ]
    for path in root.rglob("*.json"):
        text = path.read_text()
        assert "mlp1" not in text, path
        assert "dsperate_tate" not in text, path

    # On mlp1, systems.json and cores.json stay untouched while manifest.json
    # drops SSHServer.pak and keeps the 4 bundled paks + shared/RetroArch.pak.
    mlp1 = Path(tmp) / "mlp1"
    fixture(mlp1)
    systems_before = (mlp1 / "defaults/systems.json").read_bytes()
    cores_before = (mlp1 / "defaults/cores.json").read_bytes()
    done_mlp1 = run(mlp1, "mlp1")
    assert done_mlp1.returncode == 0, done_mlp1.stderr
    assert (mlp1 / "defaults/systems.json").read_bytes() == systems_before
    assert (mlp1 / "defaults/cores.json").read_bytes() == cores_before
    mlp1_manifest = json.loads((mlp1 / "manifest.json").read_text())
    assert mlp1_manifest["platform"] == "mlp1"
    assert mlp1_manifest["managed_apps"] == [
        "mlp1/Thing-File.pak",
        "mlp1/CentralScrutinizer.pak",
        "mlp1/Fugazi.pak",
        "mlp1/Joe's Calibrage.pak",
        "shared/RetroArch.pak",
    ]
    # Re-running on mlp1 is idempotent.
    done_mlp1_again = run(mlp1, "mlp1")
    assert done_mlp1_again.returncode == 0, done_mlp1_again.stderr
    assert json.loads((mlp1 / "manifest.json").read_text()) == mlp1_manifest

    # --no-bundled keeps only shared/RetroArch.pak when no platform pak is staged.
    for platform in ("mlp1", "rgdsplus"):
        unbundled = Path(tmp) / f"unbundled-{platform}"
        fixture(unbundled)
        done_unbundled = run(unbundled, platform, "--no-bundled")
        assert done_unbundled.returncode == 0, done_unbundled.stderr
        unbundled_manifest = json.loads((unbundled / "manifest.json").read_text())
        assert unbundled_manifest["platform"] == platform
        assert unbundled_manifest["managed_apps"] == ["shared/RetroArch.pak"]

    # --no-bundled inside a staged package root preserves a managed --pak staged
    # under Apps/<platform>/ without needing --apps-dir.
    pkg = Path(tmp) / "pkg"
    pkg_platform = pkg / ".system/leaf/platforms/rgdsplus"
    fixture(pkg_platform)
    (pkg / "Apps/rgdsplus/Thing-File.pak").mkdir(parents=True)
    done_pkg = run(pkg_platform, "rgdsplus", "--no-bundled")
    assert done_pkg.returncode == 0, done_pkg.stderr
    assert json.loads((pkg_platform / "manifest.json").read_text())["managed_apps"] == [
        "rgdsplus/Thing-File.pak",
        "shared/RetroArch.pak",
    ]

    # --no-bundled --apps-dir preserves staged managed paks and still drops SSHServer.pak.
    apps_dir_case = Path(tmp) / "apps-dir-case"
    apps_dir = Path(tmp) / "custom-apps"
    fixture(apps_dir_case)
    (apps_dir / "Fugazi.pak").mkdir(parents=True)
    (apps_dir / "SSHServer.pak").mkdir(parents=True)
    done_apps = run(apps_dir_case, "mlp1", "--no-bundled", "--apps-dir", str(apps_dir))
    assert done_apps.returncode == 0, done_apps.stderr
    assert json.loads((apps_dir_case / "manifest.json").read_text())["managed_apps"] == [
        "mlp1/Fugazi.pak",
        "shared/RetroArch.pak",
    ]

    # Removing a system's default_core must fail rather than leave it broken.
    bad_default = Path(tmp) / "bad-default"
    fixture(bad_default)
    bad_systems = json.loads((bad_default / "defaults/systems.json").read_text())
    for system in bad_systems["systems"]:
        if system["id"] == "NDS":
            system["default_core"] = "dsperate_tate"
            system["alternate_cores"] = ["dsperate", "fun_drastic"]
    write(bad_default / "defaults/systems.json", bad_systems)
    done_bad = run(bad_default, "rgdsplus")
    assert done_bad.returncode != 0
    assert "dsperate_tate" in done_bad.stderr, done_bad.stderr

    # Not the MLP1's: refused, whether it was done already or is something else
    assert run(root, "rgdsplus").returncode != 0
    other = Path(tmp) / "other"
    fixture(other, "tg5040")
    assert run(other, "rgdsplus").returncode != 0

print("platform-defaults: passed")
