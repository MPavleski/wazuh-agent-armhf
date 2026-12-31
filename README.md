# Wazuh Agent 5.0.0 for 32-bit ARM (armhf)

Unofficial **armhf (armv7l, 32-bit ARM hard-float)** build of the Wazuh Agent
**5.0.0** for **Debian 13 (trixie)** and **Raspberry Pi OS / Raspbian 13**.

Wazuh 5.0.0 upstream publishes amd64 and aarch64 packages, but no 32-bit ARM
package. This repository builds the agent from the official Wazuh source at
tag `v5.0.0` (commit `d474bba8f861e9f290fb032625ef4ad96898525a`), natively inside
a Debian 13 armhf container, using the upstream Debian packaging adapted for
armhf.

## Download and install

Get the package from the
[GitHub Releases](https://github.com/MPavleski/wazuh-agent-armhf/releases) page
(or the workflow artifact):

```bash
sudo apt-get update
sudo apt-get install ./wazuh-agent_5.0.0-1_armhf.deb
```

The package installs under `/var/ossec` and targets Debian 13 / Raspbian 13
(trixie) **armhf / armv7l** (32-bit hard-float userland), e.g. Raspberry Pi 2
or newer, including Pi Zero 2 W, running 32-bit Raspberry Pi OS 13. It uses
ARMv7 instructions (matching Debian armhf and the upstream arm32 `libbpf`
artifact) and does not run on ARMv6 Raspberry Pi 1 / Pi Zero (1st gen).

### Verify the download

Each release includes a detached GPG signature (`.sig`), `SHA256SUMS` and the
public key `archpackages.asc`. Packages are signed with the same key as the
`ArchPackages/archrepo` packages (fingerprint
`8BEEFC34F967EA526EA10BF06BDAEBADA35C0BDB`):

```bash
gpg --import archpackages.asc
gpg --verify SHA256SUMS.sig SHA256SUMS
sha256sum -c SHA256SUMS
gpg --verify wazuh-agent_5.0.0-1_armhf.deb.sig wazuh-agent_5.0.0-1_armhf.deb
```

A 5.0 agent requires a **Wazuh 5.0 manager** (HTTPS on port 1517):

1. Edit `/var/ossec/etc/ossec.conf` and set the manager endpoint in
   `<agent><manager><endpoint>` (replace `MANAGER_IP`).
2. Mint an enrollment token on the manager and write it on the agent **before**
   the first start:

   ```bash
   sudo sh -c "echo '<token>' > /var/ossec/etc/enrollment_token"
   sudo chown root:root /var/ossec/etc/enrollment_token
   sudo chmod 600 /var/ossec/etc/enrollment_token
   ```
3. Start and enable the service:

   ```bash
   sudo systemctl enable --now wazuh-agent
   ```

Check the installed version and architecture:

```bash
dpkg -s wazuh-agent | grep -E '^(Version|Architecture):'
```

## Build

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

## How it is built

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
  Actions under QEMU arm emulation. Pushing a `v*` tag signs the packages and
  publishes a GitHub release with the `.deb`, `.sig` files, `SHA256SUMS` and
  `archpackages.asc`.
- **Signing:** local `./build.sh` runs produce unsigned packages. Signing runs
  only in GitHub Actions (the `sign` job, using environment `signing`) and
  requires repository/environment secrets `GPG_PRIVATE_KEY`, `GPG_PASSPHRASE`
  and `GPG_KEY_ID` (same values as the `ArchPackages/archrepo` `signing`
  environment). It refuses to sign if the imported key's fingerprint is not
  `8BEEFC34F967EA526EA10BF06BDAEBADA35C0BDB`.

## Notes

- This is an unofficial community build, not endorsed by Wazuh, Inc. Wazuh is
  licensed under GPLv2; see the upstream project for source, license and
  documentation.
- The package installs the agent to `/var/ossec` and includes the upstream
  systemd unit `wazuh-agent.service`.
- If you previously ran a 4.x package, back up `/var/ossec/etc` before
  upgrading; the upstream maintainer scripts include 4.x-to-5.0 migration
  handling.
- `wazuh-agent` conflicts with `wazuh-manager`, matching upstream packaging.
