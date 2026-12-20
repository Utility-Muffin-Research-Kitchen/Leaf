#!/usr/bin/env python3
"""leaf-xylem-update.json and leaf-update.json for a Leaf 1.x release on xylem.

  update-json.py OUT_DIR VERSION [--require BOARD ...]

Reads every Leaf-VERSION-xylem-BOARD.zip in OUT_DIR whose BOARD is a file name
in xylem/boards/, verifies its xylem-release entry, and writes two manifests:

  OUT_DIR/leaf-xylem-update.json  what Leaf 1.x's in-app updater reads
  OUT_DIR/leaf-update.json        a stub for Leaf 0.14 (min_installed_schema 2)
                                  so 0.14 devices never download a 1.x zip

Files starting with a dot are ignored. A zip of another version is left out and
named on stderr. When anything is refused, neither manifest is left in OUT_DIR,
not even from an earlier run.
"""

import argparse
import hashlib
import json
import os
import re
import sys
import zipfile

XYLEM_MANIFEST = "leaf-xylem-update.json"
STUB_MANIFEST = "leaf-update.json"
BOARDS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "boards")

# Semver with an optional pre-release, without a leading v or build metadata.
RELEASE_VERSION = re.compile(
    r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)"
    r"(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?"
)
POSITIVE_INT = re.compile(r"[1-9][0-9]*")
MIN_XYLEM_VERSION = re.compile(r"[0-9]+(?:\.[0-9]+)*")
ZIP_NAME = re.compile(r"^Leaf-(.+)-xylem-([^/]+)\.zip$")

# Matches leaf-install's install() space check: every entry takes whole 32 KiB
# clusters on exFAT, plus 16 MiB headroom.
CLUSTER_BYTES = 32768
HEADROOM_KIB = 16384


def remove_manifests(out_dir):
    if not out_dir or not os.path.isdir(out_dir):
        return
    for name in (
        XYLEM_MANIFEST,
        XYLEM_MANIFEST + ".part",
        STUB_MANIFEST,
        STUB_MANIFEST + ".part",
    ):
        try:
            os.unlink(os.path.join(out_dir, name))
        except FileNotFoundError:
            pass


def die(message, out_dir=None):
    remove_manifests(out_dir)
    sys.exit("update-json: " + message)


def load_boards(out_dir):
    try:
        entries = os.listdir(BOARDS_DIR)
    except OSError as e:
        die(f"cannot list boards in {BOARDS_DIR}: {e}", out_dir)
    boards = {
        name
        for name in entries
        if not name.startswith(".") and os.path.isfile(os.path.join(BOARDS_DIR, name))
    }
    if not boards:
        die(f"no board files in {BOARDS_DIR}", out_dir)
    return boards


def parse_release_file(raw, name, release_path, out_dir):
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as e:
        die(f"{name}: {release_path} is not UTF-8 ({e})", out_dir)
    fields = {}
    for line in text.splitlines():
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            die(f"{name}: bad line in {release_path}: {line!r}", out_dir)
        key, value = line.split("=", 1)
        if not key:
            die(f"{name}: empty key in {release_path}: {line!r}", out_dir)
        if key in fields:
            die(f"{name}: duplicate key {key!r} in {release_path}", out_dir)
        fields[key] = value
    return fields


def read_zip(path, board, version, out_dir):
    """Verify one board's zip and return its platform manifest entry."""
    name = os.path.basename(path)
    expected_release = f".system/leaf/platforms/{board}/launcher/xylem-release"

    digest = hashlib.sha256()
    try:
        with open(path, "rb") as f:
            for block in iter(lambda: f.read(1 << 20), b""):
                digest.update(block)
        size = os.path.getsize(path)
        with zipfile.ZipFile(path, "r") as zf:
            infos = zf.infolist()
            if not infos or infos[0].filename != expected_release:
                die(f"{name}: first entry is not {expected_release}", out_dir)
            raw = zf.read(infos[0])
    except (zipfile.BadZipFile, OSError, NotImplementedError, RuntimeError) as e:
        die(f"{name}: not a valid zip file ({e})", out_dir)

    fields = parse_release_file(raw, name, expected_release, out_dir)

    zip_version = fields.get("version")
    if zip_version != version:
        die(f"{name}: its version is {zip_version!r}, not {version!r}", out_dir)

    zip_platform = fields.get("platform")
    if zip_platform != board:
        die(f"{name}: its platform is {zip_platform!r}, not {board!r}", out_dir)

    build_raw = fields.get("build")
    if not build_raw or not POSITIVE_INT.fullmatch(build_raw):
        die(f"{name}: bad build {build_raw!r} (must be a whole number above 0)", out_dir)
    build = int(build_raw)

    platform_entry = {"build": build}
    if "min_xylem_version" in fields:
        min_xylem = fields["min_xylem_version"]
        if not MIN_XYLEM_VERSION.fullmatch(min_xylem):
            die(
                f"{name}: bad min_xylem_version {min_xylem!r} "
                f"(must be numbers joined by dots)",
                out_dir,
            )
        platform_entry["min_xylem_version"] = min_xylem

    unpacked = sum(info.file_size for info in infos)
    entries = len(infos)
    installed_size = ((unpacked + entries * CLUSTER_BYTES) // 1024 + HEADROOM_KIB) * 1024

    platform_entry["artifact"] = {
        "kind": "xylem_leaf_zip",
        "name": name,
        "size": size,
        "installed_size": installed_size,
        "sha256": digest.hexdigest(),
    }
    return platform_entry


def write_part(path, document):
    part = path + ".part"
    with open(part, "w", encoding="utf-8") as f:
        json.dump(document, f, indent=2, ensure_ascii=False)
        f.write("\n")
    return part


def parse_args(argv):
    parser = argparse.ArgumentParser(
        prog="update-json.py",
        usage="update-json.py OUT_DIR VERSION [--require BOARD ...]",
    )
    parser.add_argument("out_dir")
    parser.add_argument("version")
    parser.add_argument("--require", action="append", default=[], metavar="BOARD")
    return parser.parse_args(argv)


def main(out_dir, version, required):
    if not os.path.isdir(out_dir):
        die(f"{out_dir}: not a directory")

    if "+" in version:
        die(f"version '{version}' has '+': lab builds aren't releases", out_dir)
    if not RELEASE_VERSION.fullmatch(version):
        die(
            f"version '{version}' is not semver (e.g. 1.0.0 or 1.0.0-beta.2)",
            out_dir,
        )

    boards = load_boards(out_dir)
    platforms = {}
    for name in sorted(os.listdir(out_dir)):
        # A name that starts with a dot is a Mac's ._ file or temp file.
        if name.startswith(".") or not name.endswith(".zip"):
            continue
        match = ZIP_NAME.fullmatch(name)
        if not match:
            continue
        zip_version, board = match.group(1), match.group(2)
        if board not in boards:
            continue
        if zip_version != version:
            print(
                f"update-json: {name} is another version ({zip_version}); left out",
                file=sys.stderr,
            )
            continue
        platforms[board] = read_zip(os.path.join(out_dir, name), board, version, out_dir)

    missing = [b for b in dict.fromkeys(required) if b not in platforms]
    if not platforms:
        if missing:
            die(
                f"no Leaf-{version}-xylem-BOARD.zip in {out_dir} "
                f"(missing: {', '.join(missing)})",
                out_dir,
            )
        die(f"no Leaf-{version}-xylem-BOARD.zip in {out_dir}", out_dir)
    if missing:
        die(f"missing required board(s): {', '.join(missing)}", out_dir)

    xylem_doc = {
        "schema": 1,
        "product": "leaf",
        "version": version,
        "release_id": version,
        "platforms": platforms,
    }
    # Stub for Leaf 0.14: mlp1 is the only board 0.14 runs on, and schema 2
    # makes 0.14 skip this release without looking for an artifact.
    stub_doc = {
        "schema": 1,
        "product": "leaf",
        "version": version,
        "release_id": version,
        "platforms": {"mlp1": {"min_installed_schema": 2}},
    }

    xylem_path = os.path.join(out_dir, XYLEM_MANIFEST)
    stub_path = os.path.join(out_dir, STUB_MANIFEST)
    try:
        xylem_part = write_part(xylem_path, xylem_doc)
        stub_part = write_part(stub_path, stub_doc)
        os.replace(xylem_part, xylem_path)
        os.replace(stub_part, stub_path)
    except OSError as e:
        die(f"cannot write manifests: {e}", out_dir)

    found = ", ".join(platforms)
    print(f"update-json: {xylem_path}: {version}, for {found}")


if __name__ == "__main__":
    args = parse_args(sys.argv[1:])
    main(args.out_dir, args.version, args.require)
