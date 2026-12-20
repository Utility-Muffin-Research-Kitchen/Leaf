#!/usr/bin/env python3
"""Unit tests for xylem/update-json.py."""

import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "update-json.py"
XYLEM_MANIFEST = "leaf-xylem-update.json"
STUB_MANIFEST = "leaf-update.json"


def format_release(
    version="1.0.0",
    build="1798000000",
    platform="mlp1",
    min_xylem="0.2.0",
    extra_lines=(),
):
    lines = ["# Leaf for xylem"]
    if version is not None:
        lines.append(f"version={version}")
    if build is not None:
        lines.append(f"build={build}")
    if platform is not None:
        lines.append(f"platform={platform}")
    if min_xylem is not None:
        lines.append(f"min_xylem_version={min_xylem}")
    lines.append("toolchain=sha256:" + "a" * 64)
    lines.extend(extra_lines)
    return ("\n".join(lines) + "\n").encode("utf-8")


def write_zip(
    out_dir,
    board="mlp1",
    version="1.0.0",
    build="1798000000",
    min_xylem="0.2.0",
    files=None,
    dirs=(),
    filename=None,
    release_path=None,
    release_bytes=None,
    release_first=True,
    include_release=True,
    extra_lines=(),
):
    zip_name = filename or f"Leaf-{version}-xylem-{board}.zip"
    zip_path = Path(out_dir) / zip_name
    rel_name = release_path or f".system/leaf/platforms/{board}/launcher/xylem-release"
    if release_bytes is None:
        release_bytes = format_release(
            version=version,
            build=build,
            platform=board,
            min_xylem=min_xylem,
            extra_lines=extra_lines,
        )
    if files is None:
        files = {
            f".system/leaf/platforms/{board}/launcher/leaf-xylem-session": b"#!/bin/sh\n",
        }

    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        if include_release and release_first:
            zf.writestr(rel_name, release_bytes)
        for directory in dirs:
            zf.writestr(directory if directory.endswith("/") else directory + "/", b"")
        for entry_name, payload in files.items():
            zf.writestr(entry_name, payload)
        if include_release and not release_first:
            zf.writestr(rel_name, release_bytes)

    return zip_path, release_bytes


class UpdateJsonTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        self.out = self.tmp / "out"
        self.out.mkdir()

    def tearDown(self):
        self._tmp.cleanup()

    def run_script(self, version, *extra, out_dir=None):
        target = self.out if out_dir is None else Path(out_dir)
        return subprocess.run(
            [sys.executable, "-I", str(SCRIPT), str(target), version, *extra],
            capture_output=True,
            text=True,
        )

    def read_json(self, name, out_dir=None):
        target = self.out if out_dir is None else Path(out_dir)
        return json.loads((target / name).read_text(encoding="utf-8"))

    def seed_stale_manifests(self, out_dir=None):
        target = self.out if out_dir is None else Path(out_dir)
        (target / XYLEM_MANIFEST).write_text('{"stale": true}\n', encoding="utf-8")
        (target / STUB_MANIFEST).write_text('{"stale": true}\n', encoding="utf-8")

    def assert_no_manifests(self, out_dir=None):
        target = self.out if out_dir is None else Path(out_dir)
        for name in (
            XYLEM_MANIFEST,
            XYLEM_MANIFEST + ".part",
            STUB_MANIFEST,
            STUB_MANIFEST + ".part",
        ):
            self.assertFalse((target / name).exists(), f"{name} should not exist")

    def assert_refused(self, version, *extra, expected_text=None, out_dir=None):
        target = self.out if out_dir is None else Path(out_dir)
        if target.is_dir():
            self.seed_stale_manifests(target)
        res = self.run_script(version, *extra, out_dir=target)
        self.assertNotEqual(res.returncode, 0, f"expected refusal, stdout={res.stdout!r}")
        if target.is_dir():
            self.assert_no_manifests(target)
        if expected_text is not None:
            self.assertIn(expected_text, res.stderr)
        return res

    def test_one_board(self):
        zip_path, _ = write_zip(self.out, board="mlp1", version="1.0.0", build="1798000000")
        res = self.run_script("1.0.0")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stderr, "")
        self.assertFalse((self.out / (XYLEM_MANIFEST + ".part")).exists())
        self.assertFalse((self.out / (STUB_MANIFEST + ".part")).exists())

        doc = self.read_json(XYLEM_MANIFEST)
        self.assertEqual(doc["schema"], 1)
        self.assertEqual(doc["product"], "leaf")
        self.assertEqual(doc["version"], "1.0.0")
        self.assertEqual(doc["release_id"], "1.0.0")
        self.assertEqual(list(doc["platforms"]), ["mlp1"])

        mlp1 = doc["platforms"]["mlp1"]
        self.assertIs(type(mlp1["build"]), int)
        self.assertEqual(mlp1["build"], 1798000000)
        self.assertEqual(mlp1["min_xylem_version"], "0.2.0")
        artifact = mlp1["artifact"]
        self.assertEqual(artifact["kind"], "xylem_leaf_zip")
        self.assertEqual(artifact["name"], "Leaf-1.0.0-xylem-mlp1.zip")
        self.assertEqual(artifact["size"], zip_path.stat().st_size)
        self.assertEqual(
            artifact["sha256"],
            hashlib.sha256(zip_path.read_bytes()).hexdigest(),
        )

        self.assertEqual(
            self.read_json(STUB_MANIFEST),
            {
                "schema": 1,
                "product": "leaf",
                "version": "1.0.0",
                "release_id": "1.0.0",
                "platforms": {"mlp1": {"min_installed_schema": 2}},
            },
        )

    def test_prerelease_version(self):
        write_zip(self.out, board="mlp1", version="1.0.0-beta.2", build="1798000005")
        res = self.run_script("1.0.0-beta.2")
        self.assertEqual(res.returncode, 0, res.stderr)

        doc = self.read_json(XYLEM_MANIFEST)
        self.assertEqual(doc["version"], "1.0.0-beta.2")
        self.assertEqual(doc["release_id"], "1.0.0-beta.2")
        self.assertEqual(
            doc["platforms"]["mlp1"]["artifact"]["name"],
            "Leaf-1.0.0-beta.2-xylem-mlp1.zip",
        )
        self.assertEqual(
            self.read_json(STUB_MANIFEST),
            {
                "schema": 1,
                "product": "leaf",
                "version": "1.0.0-beta.2",
                "release_id": "1.0.0-beta.2",
                "platforms": {"mlp1": {"min_installed_schema": 2}},
            },
        )

    def test_two_boards(self):
        mlp1_zip, _ = write_zip(
            self.out,
            board="mlp1",
            version="1.0.0",
            build="1798000001",
            min_xylem="0.2.0",
            files={"a.bin": b"mlp1-payload"},
        )
        first = self.run_script("1.0.0")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(list(self.read_json(XYLEM_MANIFEST)["platforms"]), ["mlp1"])

        rgds_zip, _ = write_zip(
            self.out,
            board="rgdsplus",
            version="1.0.0",
            build="1798000099",
            min_xylem="0.3.0",
            files={"b.bin": b"rgdsplus-payload-data"},
        )
        second = self.run_script("1.0.0")
        self.assertEqual(second.returncode, 0, second.stderr)

        doc = self.read_json(XYLEM_MANIFEST)
        self.assertEqual(sorted(doc["platforms"]), ["mlp1", "rgdsplus"])
        self.assertEqual(doc["platforms"]["mlp1"]["build"], 1798000001)
        self.assertEqual(doc["platforms"]["mlp1"]["min_xylem_version"], "0.2.0")
        self.assertEqual(doc["platforms"]["mlp1"]["artifact"]["size"], mlp1_zip.stat().st_size)
        self.assertEqual(
            doc["platforms"]["mlp1"]["artifact"]["sha256"],
            hashlib.sha256(mlp1_zip.read_bytes()).hexdigest(),
        )
        self.assertEqual(doc["platforms"]["rgdsplus"]["build"], 1798000099)
        self.assertEqual(doc["platforms"]["rgdsplus"]["min_xylem_version"], "0.3.0")
        self.assertEqual(
            doc["platforms"]["rgdsplus"]["artifact"]["name"],
            "Leaf-1.0.0-xylem-rgdsplus.zip",
        )
        self.assertEqual(
            doc["platforms"]["rgdsplus"]["artifact"]["size"],
            rgds_zip.stat().st_size,
        )
        self.assertEqual(
            doc["platforms"]["rgdsplus"]["artifact"]["sha256"],
            hashlib.sha256(rgds_zip.read_bytes()).hexdigest(),
        )

        # The 0.14 stub always names mlp1 alone, with no artifact.
        self.assertEqual(
            self.read_json(STUB_MANIFEST),
            {
                "schema": 1,
                "product": "leaf",
                "version": "1.0.0",
                "release_id": "1.0.0",
                "platforms": {"mlp1": {"min_installed_schema": 2}},
            },
        )

    def test_sizes_hash_and_installed_size_with_folders(self):
        dirs = (
            "Roms/",
            "Themes/",
            ".system/leaf/platforms/mlp1/launcher/",
        )
        files = {
            ".system/leaf/platforms/mlp1/launcher/leaf-xylem-session": b"x" * 17,
            "Themes/default/theme.json": b"y" * 1500,
            "Apps/mlp1/Fugazi.pak/bin/fugazi": b"z" * 4097,
        }
        zip_path, rel_bytes = write_zip(
            self.out,
            board="mlp1",
            version="1.0.0",
            build="1798000000",
            dirs=dirs,
            files=files,
        )
        res = self.run_script("1.0.0")
        self.assertEqual(res.returncode, 0, res.stderr)

        unpacked = len(rel_bytes) + 17 + 1500 + 4097
        entries = 1 + len(dirs) + len(files)
        self.assertNotEqual(unpacked % 1024, 0)
        expected_installed = ((unpacked + entries * 32768) // 1024 + 16384) * 1024
        files_only_installed = (
            (unpacked + (1 + len(files)) * 32768) // 1024 + 16384
        ) * 1024
        self.assertNotEqual(expected_installed, files_only_installed)

        artifact = self.read_json(XYLEM_MANIFEST)["platforms"]["mlp1"]["artifact"]
        self.assertEqual(artifact["size"], zip_path.stat().st_size)
        self.assertEqual(
            artifact["sha256"],
            hashlib.sha256(zip_path.read_bytes()).hexdigest(),
        )
        self.assertEqual(artifact["installed_size"], expected_installed)

    def test_no_min_xylem_version(self):
        write_zip(
            self.out,
            board="mlp1",
            version="1.0.0",
            build="1798000000",
            min_xylem=None,
        )
        res = self.run_script("1.0.0")
        self.assertEqual(res.returncode, 0, res.stderr)
        mlp1 = self.read_json(XYLEM_MANIFEST)["platforms"]["mlp1"]
        self.assertNotIn("min_xylem_version", mlp1)
        self.assertEqual(mlp1["build"], 1798000000)

    def test_stub_exact_content_without_mlp1_zip(self):
        write_zip(self.out, board="rgdsplus", version="1.2.3", build="1798000500")
        res = self.run_script("1.2.3")
        self.assertEqual(res.returncode, 0, res.stderr)

        xylem_doc = self.read_json(XYLEM_MANIFEST)
        self.assertEqual(list(xylem_doc["platforms"]), ["rgdsplus"])

        stub = self.read_json(STUB_MANIFEST)
        self.assertEqual(
            stub,
            {
                "schema": 1,
                "product": "leaf",
                "version": "1.2.3",
                "release_id": "1.2.3",
                "platforms": {"mlp1": {"min_installed_schema": 2}},
            },
        )
        self.assertNotIn("artifact", stub["platforms"]["mlp1"])

    def test_other_version_zip_left_out(self):
        write_zip(self.out, board="mlp1", version="1.0.0", build="1798000000")
        write_zip(self.out, board="rgdsplus", version="0.14.0", build="1797000000")
        write_zip(
            self.out,
            board="mlp1",
            version="0.14.0+xylem.20261210.gabc1234",
            build="1797500000",
        )

        res = self.run_script("1.0.0")
        self.assertEqual(res.returncode, 0, res.stderr)
        doc = self.read_json(XYLEM_MANIFEST)
        self.assertEqual(list(doc["platforms"]), ["mlp1"])
        self.assertIn("Leaf-0.14.0-xylem-rgdsplus.zip", res.stderr)
        self.assertIn("Leaf-0.14.0+xylem.20261210.gabc1234-xylem-mlp1.zip", res.stderr)

    def test_dot_files_ignored(self):
        write_zip(self.out, board="mlp1", version="1.0.0", build="1798000000")
        (self.out / "._Leaf-1.0.0-xylem-mlp1.zip").write_bytes(b"not a zip at all")
        (self.out / ".DS_Store").write_bytes(b"junk")

        res = self.run_script("1.0.0")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stderr, "")
        self.assertEqual(list(self.read_json(XYLEM_MANIFEST)["platforms"]), ["mlp1"])

    def test_require(self):
        write_zip(self.out, board="mlp1", version="1.0.0", build="1798000000")

        ok_one = self.run_script("1.0.0", "--require", "mlp1")
        self.assertEqual(ok_one.returncode, 0, ok_one.stderr)

        self.assert_refused(
            "1.0.0", "--require", "mlp1", "--require", "rgdsplus", expected_text="rgdsplus"
        )
        self.assert_refused("1.0.0", "--require", "nosuchboard", expected_text="nosuchboard")

        write_zip(self.out, board="rgdsplus", version="1.0.0", build="1798000001")
        ok_both = self.run_script("1.0.0", "--require", "mlp1", "--require", "rgdsplus")
        self.assertEqual(ok_both.returncode, 0, ok_both.stderr)
        self.assertEqual(
            sorted(self.read_json(XYLEM_MANIFEST)["platforms"]),
            ["mlp1", "rgdsplus"],
        )

    def test_refuse_lab_and_invalid_versions(self):
        write_zip(self.out, board="mlp1", version="1.0.0", build="1798000000")

        for lab in ("0.14.0+xylem.20261210.gabc1234", "1.0.0+1"):
            with self.subTest(version=lab):
                self.assert_refused(lab, expected_text="+")

        for bad in ("v1.0.0", "1.0", "1.0.0-", "1.0.0-beta..1", "01.0.0", "abc", ""):
            with self.subTest(version=bad):
                self.assert_refused(bad)

    def test_refuse_no_matching_zips(self):
        self.assert_refused("1.0.0")
        self.assert_refused("1.0.0", "--require", "mlp1", expected_text="mlp1")

        # Only another version's zip, a dot file, and an unknown board zip.
        write_zip(self.out, board="mlp1", version="0.9.0", build="1797000000")
        (self.out / "._Leaf-1.0.0-xylem-mlp1.zip").write_bytes(b"junk")
        write_zip(self.out, board="unknown", version="1.0.0", build="1798000000")
        res = self.assert_refused("1.0.0")
        self.assertIn("Leaf-0.9.0-xylem-mlp1.zip", res.stderr)

    def test_refuse_corrupt_and_bad_layout_zips(self):
        cases = [
            (
                "not a zip",
                lambda d: (d / "Leaf-1.0.0-xylem-mlp1.zip").write_bytes(b"not a zip"),
            ),
            (
                "empty zip",
                lambda d: zipfile.ZipFile(d / "Leaf-1.0.0-xylem-mlp1.zip", "w").close(),
            ),
            (
                "missing xylem-release",
                lambda d: write_zip(d, include_release=False),
            ),
            (
                "xylem-release not first",
                lambda d: write_zip(d, release_first=False),
            ),
            (
                "wrong board path for xylem-release",
                lambda d: write_zip(
                    d,
                    board="mlp1",
                    release_path=".system/leaf/platforms/rgdsplus/launcher/xylem-release",
                ),
            ),
        ]
        for label, setup in cases:
            with self.subTest(case=label):
                case_dir = self.tmp / f"layout-{label.replace(' ', '_')}"
                case_dir.mkdir()
                setup(case_dir)
                self.assert_refused("1.0.0", out_dir=case_dir)

    def test_refuse_bad_release_fields(self):
        cases = [
            (
                "wrong version",
                dict(
                    filename="Leaf-1.0.0-xylem-mlp1.zip",
                    release_bytes=format_release(version="0.9.0"),
                ),
            ),
            (
                "missing version",
                dict(release_bytes=format_release(version=None)),
            ),
            (
                "wrong platform",
                dict(release_bytes=format_release(platform="rgdsplus")),
            ),
            (
                "missing platform",
                dict(release_bytes=format_release(platform=None)),
            ),
            (
                "missing build",
                dict(release_bytes=format_release(build=None)),
            ),
            (
                "zero build",
                dict(release_bytes=format_release(build="0")),
            ),
            (
                "negative build",
                dict(release_bytes=format_release(build="-10")),
            ),
            (
                "non-numeric build",
                dict(release_bytes=format_release(build="abc")),
            ),
            (
                "leading-zero build",
                dict(release_bytes=format_release(build="0123")),
            ),
            (
                "min_xylem_version with v",
                dict(release_bytes=format_release(min_xylem="v0.2.0")),
            ),
            (
                "min_xylem_version with suffix",
                dict(release_bytes=format_release(min_xylem="0.2.0-beta")),
            ),
            (
                "min_xylem_version with empty segment",
                dict(release_bytes=format_release(min_xylem="0..2")),
            ),
            (
                "empty min_xylem_version",
                dict(release_bytes=format_release(min_xylem="")),
            ),
            (
                "line without equals",
                dict(extra_lines=("not_a_key_value_line",)),
            ),
            (
                "duplicate key",
                dict(extra_lines=("version=1.0.0",)),
            ),
            (
                "invalid utf-8",
                dict(release_bytes=b"version=1.0.0\n\xff\xfe\n"),
            ),
        ]
        for label, kwargs in cases:
            with self.subTest(case=label):
                case_dir = self.tmp / f"field-{label.replace(' ', '_')}"
                case_dir.mkdir()
                write_zip(case_dir, **kwargs)
                self.assert_refused("1.0.0", out_dir=case_dir)

    def test_refuse_missing_out_dir(self):
        missing = self.tmp / "does-not-exist"
        res = self.run_script("1.0.0", out_dir=missing)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("not a directory", res.stderr)


if __name__ == "__main__":
    unittest.main()
