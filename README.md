# Wazuh Agent 5.0.0 for 32-bit ARM (armhf)

Unofficial **armhf (armv7l, 32-bit ARM hard-float)** build of the Wazuh Agent
**5.0.0** for **Debian 13 (trixie)** and **Raspberry Pi OS / Raspbian 13**.

Wazuh 5.0.0 upstream publishes amd64 and aarch64 packages, but no 32-bit ARM
package. This repository builds the agent from the official Wazuh source at
tag `v5.0.0` (commit `d474bba8f861e9f290fb032625ef4ad96898525a`), natively
inside a Debian 13 armhf container, using the upstream Debian packaging
adapted for armhf.

Download page: <https://mpavleski.github.io/wazuh-agent-armhf/>

## Requirements

- Debian 13 (trixie) or Raspberry Pi OS / Raspbian 13, **armhf / armv7l**
  (32-bit hard-float userland), e.g. Raspberry Pi 2 or newer, including
  Pi Zero 2 W. It does **not** run on ARMv6 devices (Raspberry Pi 1 / Pi
  Zero 1st gen).
- A Wazuh 5.0 manager (the agent enrols over HTTPS, port 1517).

## Install

The package is published as a flat apt repository on the
[GitHub Pages site](https://mpavleski.github.io/wazuh-agent-armhf/) and as
direct `.deb` downloads attached to the
[GitHub Releases](https://github.com/MPavleski/wazuh-agent-armhf/releases)
page.

### Install via the apt repository (recommended)

The repository's `Release` file is signed with the dedicated Wazuh Agent
armhf signing key (fingerprint
`0676DF778507EEFC882DF4F4954E3F32A867986B`). Install the public key as a
trusted keyring first, then add the repository:

```bash
# 1. Download the public key and check its fingerprint before trusting it.
curl -fsSL -o /tmp/wazuh-agent-armhf.asc \
  https://mpavleski.github.io/wazuh-agent-armhf/wazuh-agent-armhf.asc
gpg --show-keys /tmp/wazuh-agent-armhf.asc
#    Expected fingerprint:
#    0676 DF77 8507 EEFC 882D  F4F4 954E 3F32 A867 986B

# 2. Install it as a local keyring and trust it with signed-by.
sudo gpg --dearmor --yes -o /usr/share/keyrings/wazuh-agent-armhf.gpg \
  /tmp/wazuh-agent-armhf.asc
sudo chmod 644 /usr/share/keyrings/wazuh-agent-armhf.gpg

# 3. Add the repository.
echo 'deb [arch=armhf signed-by=/usr/share/keyrings/wazuh-agent-armhf.gpg] https://mpavleski.github.io/wazuh-agent-armhf/ ./' \
  | sudo tee /etc/apt/sources.list.d/wazuh-agent-armhf.list

# 4. Install.
sudo apt-get update
sudo apt-get install wazuh-agent
```

`apt` verifies the signed `InRelease` on every update and refuses packages
whose hashes do not match `Packages`. Do not install if `apt-get update`
reports a signature or hash error for this repository.

### Direct .deb download (alternative)

```bash
cd /tmp
curl -LO https://mpavleski.github.io/wazuh-agent-armhf/wazuh-agent-armhf.asc
curl -LO https://mpavleski.github.io/wazuh-agent-armhf/SHA256SUMS
curl -LO https://mpavleski.github.io/wazuh-agent-armhf/SHA256SUMS.sig
curl -LO https://mpavleski.github.io/wazuh-agent-armhf/wazuh-agent_5.0.0-1_armhf.deb
curl -LO https://mpavleski.github.io/wazuh-agent-armhf/wazuh-agent_5.0.0-1_armhf.deb.sig
```

Verify before installing:

```bash
gpg --import wazuh-agent-armhf.asc
gpg --verify SHA256SUMS.sig SHA256SUMS
sha256sum -c SHA256SUMS
gpg --verify wazuh-agent_5.0.0-1_armhf.deb.sig wazuh-agent_5.0.0-1_armhf.deb
```

Then install:

```bash
sudo apt-get update
sudo apt-get install ./wazuh-agent_5.0.0-1_armhf.deb
```

This pulls in the package dependencies (`libc6`, `libelf1t64 | libelf1`,
`zlib1g`, `procps`) and installs the agent under `/var/ossec`.

### Configure and start

A 5.0 agent requires a **Wazuh 5.0 manager**:

1. Edit `/var/ossec/etc/ossec.conf` and set the manager endpoint in
   `<agent><manager><endpoint>` (replace `MANAGER_IP`).
2. Mint an enrollment token on the manager and write it on the agent
   **before** the first start:

   ```bash
   sudo sh -c "echo '<token>' > /var/ossec/etc/enrollment_token"
   sudo chown root:root /var/ossec/etc/enrollment_token
   sudo chmod 600 /var/ossec/etc/enrollment_token
   ```

3. Start and enable the service:

   ```bash
   sudo systemctl enable --now wazuh-agent
   sudo systemctl status wazuh-agent
   ```

Check the installed version and architecture:

```bash
dpkg -s wazuh-agent | grep -E '^(Version|Architecture):'
```

Logs are in `/var/ossec/logs/ossec.log`.

## Upgrade and removal

Back up `/var/ossec/etc` before upgrading from a 4.x agent — the upstream
maintainer scripts include 4.x-to-5.0 migration handling, but a backup is
cheap insurance. To upgrade, download the newer `.deb` as above and install
it the same way; `apt` will replace the previous package.

```bash
sudo apt-get remove wazuh-agent   # remove the package
sudo apt-get purge wazuh-agent    # also remove its configuration
```

## Build from source

Requirements on the build host:

- Docker (or compatible engine)
- `linux/arm/v7` binfmt/QEMU emulation if the host is x86_64. On Linux:

  ```bash
  docker run --privileged --rm tonistiigi/binfmt --install arm
  ```

Build the package:

```bash
./build.sh
```

The script:

1. Verifies `arm/v7` emulation and builds the Debian 13 armhf builder image
   from `docker/Dockerfile`.
2. Clones Wazuh `v5.0.0` into `work/wazuh` and verifies the pinned commit and
   `VERSION.json`.
3. Copies the Debian packaging from `debian/` into the source tree and runs
   `make deps` / `dpkg-buildpackage` inside the armhf container.
4. Writes verified `.deb` files and `SHA256SUMS` to `dist/`.

Useful options:

```bash
./build.sh -j 4                       # limit compile parallelism
./build.sh -s /path/to/wazuh-source   # use an existing v5.0.0 checkout
./build.sh -o /path/to/output         # choose output directory
./scripts/smoke-test.sh               # install package in a clean Debian 13 armhf container
```

Local `./build.sh` runs produce **unsigned** packages. Signing happens only
in GitHub Actions.

## How it is built and published

- **Base:** Debian 13 (trixie) `armhf` container, matching the target
  Raspbian 13 userland and glibc.
- **Source:** upstream `wazuh/wazuh` tag `v5.0.0`, pinned to commit
  `d474bba8f861e9f290fb032625ef4ad96898525a`.
- **Packaging:** based on the upstream `packages/debs/SPECS/wazuh-agent/debian`
  packaging, included in `debian/` with local adaptations for Debian 13 and
  armhf.
- **Dependencies:** Wazuh 5.0 has no published precompiled arm32 dependency
  pool, so the external libraries are built from source inside the container.
  The upstream `libbpf-bootstrap` arm32 artifact is used for the eBPF whodata
  module (preinstalled libraries are verified after packaging).
- **CI:** `.github/workflows/build.yml` runs the same `./build.sh` on GitHub
  Actions under QEMU arm emulation. Pushing a `v*` tag signs the packages,
  publishes a GitHub release, and deploys the signed files (`.deb`, `.sig`,
  `SHA256SUMS`, `wazuh-agent-armhf.asc`, apt `Packages`/`Release`/`InRelease`
  metadata, `index.html`) to GitHub Pages as a flat apt repository.
- **Signing:** the `sign` job (environment `signing`) requires environment
  secrets `GPG_PRIVATE_KEY`, `GPG_PASSPHRASE` and `GPG_KEY_ID` for this
  repository's dedicated key. It refuses to sign if the imported key's
  fingerprint is not `0676DF778507EEFC882DF4F4954E3F32A867986B`.

## Notes

- This is an unofficial community build, not endorsed by Wazuh, Inc. Wazuh is
  licensed under GPLv2; see the upstream project for source, license and
  documentation.
- The package installs the agent to `/var/ossec` and includes the upstream
  systemd unit `wazuh-agent.service`.
- `wazuh-agent` conflicts with `wazuh-manager`, matching upstream packaging.