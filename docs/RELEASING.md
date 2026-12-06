# Release policy

Like Estragon, PR/main CI tests the toolkit and package installation. A reviewed
published GitHub prerelease triggers two independent publication-only workflows:
`npm-release.yml` publishes the scoped npm package with OIDC provenance;
`addon-zip.yml` attaches a standalone ZIP and SHA-256 checksum to that release.
Neither workflow automatically creates a tag/release, nor runs a second Godot
test pipeline. Review the passing integration checks before publishing.

## One-time npm owner setup

Package: `@resistdesign/voltra-estragon`. Registry scope ownership and package
creation must be authorized by the npm account owner. If this package does not
yet exist, bootstrap a reviewed initial beta using an authenticated local npm
publish (or npm's new-package staged publishing mechanism where available),
then configure the package-specific Trusted Publisher. Do not publish the
same version twice. Local publishing is an owner-controlled registry operation;
CI does not contain an npm credential or bootstrap fallback.

In the package's npm Settings -> Trusted publishing, configure:

| Setting | Value |
|---|---|
| Provider | GitHub Actions |
| Organization/user | resistdesign |
| Repository | voltra-estragon |
| Workflow | npm-release.yml |
| Environment | npm-publish |
| Allowed actions | Allow npm publish |

Complete the first successful trusted publish within npm's configuration
validation window. Keep long-lived npm tokens out of GitHub. GitHub's
`npm-publish` environment can optionally require owner approval. The package
owner must configure trusted publishing; the workflow cannot configure it
on their behalf.

## Version and publication

Tags must be `v0.<minor>.<patch>-beta.<iteration>`, such as
`v0.1.0-beta.1`. Choose a new immutable version, on a passing reviewed main
commit. Publish the GitHub release as a prerelease. Source metadata remains
`0.0.0-dev`; the packer derives the shipped npm and install-manifest versions
from the actual release event, not a source version bump.

Both workflows check the canonical repository, published prerelease,
exact checked-out event tag/commit, clean source and main ancestry. The npm
publisher stops on npm publish success; it has no token fallback or later
registry smoke gate. The independent ZIP job checks existing asset bytes
before resuming; it never overwrites an asset.

## Preview and bootstrap

From a clean checkout, use Node 24, npm 11.21.2 (for npm's pack/publish
format only), Python 3 and Yarn for developer dependency management:

```bash
python3 tools/package.py /tmp/voltra-preview
# For a local, exact reviewed tag checkout:
python3 tools/package.py /tmp/voltra-tag-preview --tag v0.1.0-beta.1
```

Use a fresh output directory. Preview never publishes. Both archives contain
identical verified native toolkit payloads; the npm tarball additionally has
the installer and npm metadata. If a manual initial package publication is
necessary, the owner can publish the exact reviewed tag tarball with their
authenticated npm account and `--access public --tag beta --ignore-scripts`.
Configure OIDC and use a new version for the first automatic release.

CI verifies the installed npm and standalone ZIP payloads independently
using the real Estragon compiler and the loopback HTTP/GGX integration suite.
No claim of registry publication is made until npm actually accepts it.
