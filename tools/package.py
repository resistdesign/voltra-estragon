#!/usr/bin/env python3
"""Curated, reproducible npm and ZIP packaging. Never writes to the registry."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent.parent
NAME = "@resistdesign/voltra-estragon"
REPO = "resistdesign/voltra-estragon"
TAG = re.compile(r"v0\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)-beta\.(?:0|[1-9][0-9]*)\Z")
SOURCE = re.compile(r"voltra_estragon/[A-Za-z0-9_][A-Za-z0-9_.-]*\.(?:gd|gogo|uid)\Z")


def run(*args, cwd=ROOT):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encode(obj):
    return (json.dumps(obj, indent=2, sort_keys=True) + "\n").encode()


def identity(mode, tag):
    head = run("git", "rev-parse", "HEAD")
    if run("git", "status", "--porcelain"):
        raise ValueError("Package from a clean committed checkout.")
    if mode == "release":
        if os.environ.get("GITHUB_REPOSITORY") != REPO or os.environ.get("GITHUB_EVENT_NAME") != "release":
            raise ValueError("Canonical GitHub release event required")
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        release = event["release"]
        tag = release["tag_name"]
        if event.get("action") != "published" or release["draft"] or not release["prerelease"] or not release["published_at"]:
            raise ValueError("Only published, non-draft beta releases are authorized.")
        if os.environ.get("GITHUB_REF") != "refs/tags/" + tag or os.environ.get("GITHUB_SHA") != head:
            raise ValueError("Event source/ref mismatch")
    if tag:
        if not TAG.fullmatch(tag):
            raise ValueError("Expected v0.<minor>.<patch>-beta.<iteration>")
        if run("git", "rev-parse", "refs/tags/" + tag + "^{commit}") != head:
            raise ValueError("Check out the exact tag before packaging.")
        if mode == "release":
            subprocess.run(["git", "merge-base", "--is-ancestor", head, "refs/remotes/origin/main"], cwd=ROOT, check=True)
    return (tag[1:] if tag else "0.0.0-dev"), head, tag


def archive_members(tarball):
    with tarfile.open(tarball, "r:gz") as archive:
        entries = archive.getmembers()
        if any(not entry.isfile() or not entry.name.startswith("package/") for entry in entries):
            raise ValueError("Unexpected npm archive member")
        result = {entry.name.removeprefix("package/"): archive.extractfile(entry).read() for entry in entries}
        if len(result) != len(entries):
            raise ValueError("Duplicate npm archive path")
        return result


def build(output, mode, tag):
    version, head, tag = identity(mode, tag)
    output.mkdir(parents=True, exist_ok=False)
    sources = run("git", "ls-files", "--", "voltra_estragon").splitlines()
    if not sources or any(not SOURCE.fullmatch(file) for file in sources):
        raise ValueError("Unexpected tracked toolkit source file")
    payload = {}
    for file in sources:
        source = ROOT / file
        if source.is_symlink() or not source.is_file():
            raise ValueError("Unsafe source " + file)
        payload[file] = source.read_bytes()
    for file in ("README.md", "LICENSE"):
        payload["voltra_estragon/" + file] = (ROOT / file).read_bytes()
    install_manifest = {
        "package": NAME, "version": version, "source": head,
        "files": {file.split("/", 1)[1]: sha(data) for file, data in sorted(payload.items())}
    }
    payload["voltra_estragon/.voltra-install.json"] = encode(install_manifest)
    package = json.loads((ROOT / "package.json").read_text())
    if package["name"] != NAME or package["version"] != "0.0.0-dev" or package.get("scripts"):
        raise ValueError("Unexpected source package contract")
    package["version"] = version
    expected = dict(payload)
    expected["package.json"] = encode(package)
    for file in ("README.md", "LICENSE", "bin/install.cjs"):
        expected[file] = (ROOT / file).read_bytes()
    with tempfile.TemporaryDirectory() as temp:
        stage = Path(temp) / "package"
        stage.mkdir()
        for file, data in expected.items():
            target = stage / file
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        (stage / "bin/install.cjs").chmod(0o755)
        # Use npm only for the standard registry package format, never dependency management.
        first = json.loads(run("npm", "pack", "--ignore-scripts", "--json", cwd=stage))[0]
        source_tar = stage / first["filename"]
        tarball = output / ("resistdesign-voltra-estragon-" + version + ".tgz")
        shutil.move(source_tar, tarball)
        second = json.loads(run("npm", "pack", "--ignore-scripts", "--json", cwd=stage))[0]
        if tarball.read_bytes() != (stage / second["filename"]).read_bytes():
            raise ValueError("Non-reproducible npm package")
        if archive_members(tarball) != expected:
            raise ValueError("Packed npm payload differs from curated source")
    zip_path = output / ("voltra-estragon-" + version + ".zip")
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_STORED) as archive:
        for file, data in sorted(payload.items()):
            entry = zipfile.ZipInfo(file, date_time=(1980, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, data)
    with zipfile.ZipFile(zip_path) as archive:
        if len(archive.namelist()) != len(payload) or {file: archive.read(file) for file in archive.namelist()} != payload:
            raise ValueError("ZIP and npm toolkit payload differ")
    for artifact in (tarball, zip_path):
        artifact.with_suffix(artifact.suffix + ".sha256").write_text(sha(artifact.read_bytes()) + "  " + artifact.name + "\n")
    report = {
        "package": NAME, "version": version, "tag": tag, "head": head, "mode": mode,
        "tarball": tarball.name, "zip": zip_path.name,
        "tarball_sha256": sha(tarball.read_bytes()), "zip_sha256": sha(zip_path.read_bytes()),
        "files": {file: sha(data) for file, data in sorted(payload.items())},
    }
    (output / "package-manifest.json").write_bytes(encode(report))
    print(json.dumps(report, indent=2))
    print("VOLTRA_PACK_OK")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--mode", choices=["preview", "release"], default="preview")
    parser.add_argument("--tag", help="Optional exact local tag for a non-publishing preview")
    args = parser.parse_args()
    build(args.output.resolve(), args.mode, args.tag)
