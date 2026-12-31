# AGENTS.md

Build repository for an unofficial armhf (armv7l) Wazuh Agent 5.0.0 package
for Debian 13 / Raspbian 13 (trixie).

## Layout

- `versions.env`: pinned upstream version, tag, commit, packaging revision and
  the expected Wazuh Agent armhf signing-key fingerprint.
- `build.sh`: host entry point; checks arm/v7 Docker emulation, builds the
  builder image and runs the build in an armhf Debian 13 container.
- `docker/Dockerfile`: armhf Debian 13 build environment.
- `scripts/build-in-container.sh`: copies the packaging into the Wazuh source,
  runs `dpkg-buildpackage`, verifies the armhf `.deb`.
- `scripts/sign.sh`: signs `.deb` files and `SHA256SUMS` with the dedicated
  Wazuh Agent armhf signing key; used by GitHub Actions on non-PR runs.
- `debian/`: upstream `packages/debs/SPECS/wazuh-agent/debian` adapted for
  Debian 13/armhf (maintainer, Build-Depends, Raspbian mapped to Debian
  templates/SCA in `postinst`).
- `packaging/gen_permissions.sh`: copied from upstream (required by rules).
- `.github/workflows/build.yml`: build on `v*` tags, PRs and manual dispatch;
  sign on non-PR runs; publish a GitHub release and deploy the signed `dist/`
  (with the apt `Packages`/`Release`/`InRelease` metadata and `index.html`
  written by `scripts/sign.sh`) to GitHub Pages at
  https://mpavleski.github.io/wazuh-agent-armhf/ on `v*` tags (requires
  signing secrets; the `github-pages` environment must allow `v*` tags).

## Rules

- Keep `WAZUH_VERSION`, `WAZUH_TAG`, `WAZUH_COMMIT` and `PKG_REVISION` in sync
  with the top `debian/changelog` version (`<version>-<revision>`).
- Verify the upstream tag/commit before bumping; do not track a moving branch.
- Target architecture is Debian `armhf` / `armv7l` (glibc from Debian 13).
  Do not lower `-mfpu=vfpv3-d16` or remove it: OpenSSL's config passes
  `-march=armv7-a`, which otherwise drops Debian's default FPU and fails.
- Signing happens in GitHub Actions only (sign job, environment `signing`).
  Required secrets for this repository's dedicated key:
  `GPG_PRIVATE_KEY`, `GPG_PASSPHRASE`, `GPG_KEY_ID`. Never commit secrets.
  `scripts/sign.sh` refuses keys whose fingerprint is not
  `REPO_GPG_FINGERPRINT` (`0676DF778507EEFC882DF4F4954E3F32A867986B`).
- Release tags are `v<WAZUH_VERSION>-<PKG_REVISION>` (currently `v5.0.0-1`).
- `make deps` must be pinned to `GIT_REFS=refs/tags/v<WAZUH_VERSION>`: upstream
  `wazuh-indexer-plugins` has no `refs/heads/<version>` branch (404s), and its
  `main` templates differ from the release, so the unpinned fallback ships
  wrong indexer templates. The pin is set in `debian/rules` and
  `scripts/build-in-container.sh`.
