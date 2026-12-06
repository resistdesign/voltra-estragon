#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
SOURCE="$(pwd)"
PACK="$(realpath "$1")"
TAG_PACK="$(realpath "$2")"
OUT="$3"
mkdir -p "$OUT"
OUT="$(realpath "$OUT")"
read_manifest() {
  node -p 'require(process.argv[1])[process.argv[2]]' "$1/package-manifest.json" "$2"
}
TARBALL="$PACK/$(read_manifest "$PACK" tarball)"
TAG_TARBALL="$TAG_PACK/$(read_manifest "$TAG_PACK" tarball)"
ZIP="$TAG_PACK/$(read_manifest "$TAG_PACK" zip)"
(
  cd "$PACK"
  sha256sum -c "$(basename "$TARBALL").sha256"
)
(
  cd "$TAG_PACK"
  sha256sum -c "$(basename "$TAG_TARBALL").sha256"
  sha256sum -c "$(basename "$ZIP").sha256"
)
prepare_project() {
  local project="$1"
  mkdir -p "$project/addons"
  cp "$SOURCE/project.godot" "$SOURCE/gogo.config.json" "$project/"
  cp -r "$SOURCE/addons/estragon" "$project/addons/"
  mkdir -p "$project/examples/profile"
  cp "$SOURCE/examples/profile/Profile.gogo" "$SOURCE/examples/profile/Profile.tscn" "$project/examples/profile/"
  mkdir -p "$project/tests"
  cp "$SOURCE/tests/"{build.gd,integration.gd,server.py,run.sh} "$project/tests/"
}
YARN_PROJECT="$OUT/yarn"
ZIP_PROJECT="$OUT/zip"
prepare_project "$YARN_PROJECT"
prepare_project "$ZIP_PROJECT"
(
  cd "$YARN_PROJECT"
  printf '{"name":"voltra-consumer","private":true}\n' > package.json
  yarn --version
  yarn add --offline --exact --ignore-scripts --non-interactive "file:$TARBALL"
  yarn voltra-estragon-install
  yarn voltra-estragon-install
  # Unmanaged and modified source must not be overwritten.
  printf 'user content\n' > voltra_estragon/user.txt
  if yarn voltra-estragon-install; then
    echo "Installer overwrote/accepted an unmanaged file" >&2
    exit 1
  fi
  test "$(cat voltra_estragon/user.txt)" = "user content"
  rm voltra_estragon/user.txt
  cp voltra_estragon/Service.gd "$OUT/service-original.gd"
  printf '\n# modified\n' >> voltra_estragon/Service.gd
  if yarn voltra-estragon-install; then
    echo "Installer accepted modified source" >&2
    exit 1
  fi
  grep -q '# modified' voltra_estragon/Service.gd
  cp "$OUT/service-original.gd" voltra_estragon/Service.gd
  # Upgrade from the development package to a tag-versioned payload.
  mkdir -p voltra_estragon/generated
  printf 'uid://bvoltratestfixture\n' > voltra_estragon/generated/Application.gd.uid
  printf 'uid://cvoltratestfixture\n' > voltra_estragon/Service.gd.uid
  yarn add --offline --exact --ignore-scripts --non-interactive "file:$TAG_TARBALL"
  if yarn voltra-estragon-install; then
    echo "Installer upgraded without explicit --update" >&2
    exit 1
  fi
  yarn voltra-estragon-install --update
  test "$(cat voltra_estragon/generated/Application.gd.uid)" = "uid://bvoltratestfixture"
  test "$(cat voltra_estragon/Service.gd.uid)" = "uid://cvoltratestfixture"
  test -d "$(find . -maxdepth 1 -type d -name '.voltra-backup-*' -print -quit)/voltra_estragon"
  test "$(node -p 'require("./voltra_estragon/.voltra-install.json").version')" = "0.0.0-beta.999999"
  # Fixture UID strings only verify byte preservation; remove before native import.
  rm voltra_estragon/generated/Application.gd.uid voltra_estragon/Service.gd.uid
  bash tests/run.sh
)
(
  cd "$ZIP_PROJECT"
  unzip -q "$ZIP" -d .
  test "$(node -p 'require("./voltra_estragon/.voltra-install.json").version')" = "0.0.0-beta.999999"
  bash tests/run.sh
)
python3 - "$YARN_PROJECT" "$ZIP_PROJECT" <<'PY'
import hashlib, json, pathlib, sys
for project in sys.argv[1:]:
    folder = pathlib.Path(project) / "voltra_estragon"
    manifest = json.loads((folder / ".voltra-install.json").read_text())
    for name, digest in manifest["files"].items():
        if hashlib.sha256((folder / name).read_bytes()).hexdigest() != digest:
            raise SystemExit("Native build modified installed source: " + name)
print("VOLTRA_PACKAGE_CONSUMERS_OK")
PY
