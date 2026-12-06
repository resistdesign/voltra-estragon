#!/usr/bin/env python3
"""Attach exact ZIP/checksum assets to the published tag; never overwrite."""
import hashlib
import json
from pathlib import Path
import os
import subprocess
import sys
import tempfile

out = Path(sys.argv[1]).resolve()
report = json.loads((out / "package-manifest.json").read_text())
event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
release = event["release"]
repo = "resistdesign/voltra-estragon"
if (os.environ.get("GITHUB_REPOSITORY") != repo or os.environ.get("GITHUB_EVENT_NAME") != "release" or
    event.get("action") != "published" or release["draft"] or not release["prerelease"] or
    report["mode"] != "release" or report["tag"] != release["tag_name"] or report["head"] != os.environ["GITHUB_SHA"]):
    raise SystemExit("Release identity mismatch")
tag = report["tag"]
zip_file = out / report["zip"]
if hashlib.sha256(zip_file.read_bytes()).hexdigest() != report["zip_sha256"]:
    raise SystemExit("ZIP digest mismatch")
checksum = zip_file.with_suffix(".zip.sha256")
if checksum.read_text() != report["zip_sha256"] + "  " + zip_file.name + "\n":
    raise SystemExit("Checksum mismatch")
existing = json.loads(subprocess.check_output(["gh", "release", "view", tag, "--repo", repo, "--json", "assets,isDraft,isPrerelease"], text=True))
if existing["isDraft"] or not existing["isPrerelease"]:
    raise SystemExit("Release is not a published beta")
names = {asset["name"] for asset in existing["assets"]}
missing = []
with tempfile.TemporaryDirectory() as temp:
    for file in (zip_file, checksum):
        if file.name in names:
            subprocess.run(["gh", "release", "download", tag, "--repo", repo, "--pattern", file.name, "--dir", temp], check=True)
            if (Path(temp) / file.name).read_bytes() != file.read_bytes():
                raise SystemExit("Existing release asset differs: " + file.name)
        else:
            missing.append(str(file))
if missing:
    subprocess.run(["gh", "release", "upload", tag, "--repo", repo, *missing], check=True)
print("VOLTRA_RELEASE_ZIP_OK")
