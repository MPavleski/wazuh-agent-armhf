#!/usr/bin/env bash
# Build the Wazuh agent .deb inside the Debian 13 armhf container.
# Mounts expected by build.sh:
#   /repo        this repository (read-only)
#   /work/wazuh  Wazuh source checkout (read-write)
#   /out         output directory for built .deb files
set -euo pipefail

: "${WAZUH_VERSION:?WAZUH_VERSION is required}"
: "${PKG_REVISION:?PKG_REVISION is required}"

SRC=/work/wazuh
OUT=/out
REPO=/repo
JOBS="${JOBS:-$(nproc)}"

if [[ "$(dpkg --print-architecture)" != "armhf" ]]; then
  echo "error: expected Debian armhf container, got $(dpkg --print-architecture)" >&2
  exit 1
fi
if [[ "$(uname -m)" != "armv7l" ]]; then
  echo "error: expected armv7l runtime, got $(uname -m)" >&2
  exit 1
fi
if [[ ! -f "$SRC/VERSION.json" || ! -f "$SRC/src/Makefile" ]]; then
  echo "error: $SRC does not look like a Wazuh source checkout" >&2
  exit 1
fi

source_version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SRC/VERSION.json" | head -n1)"
if [[ "$source_version" != "$WAZUH_VERSION" ]]; then
  echo "error: source VERSION.json is $source_version, expected $WAZUH_VERSION" >&2
  exit 1
fi

# Debian armhf GCC defaults to -march=armv7-a+fp. OpenSSL's configuration
# adds -march=armv7-a for armv7l, which resets the FPU unless one is named,
# failing with "'-mfloat-abi=hard': selected architecture lacks an FPU".
CFLAGS="${CFLAGS:-}"
CXXFLAGS="${CXXFLAGS:-}"
export CFLAGS="${CFLAGS:+${CFLAGS} }-O2 -mfpu=vfpv3-d16 -mfloat-abi=hard"
export CXXFLAGS="${CXXFLAGS:+${CXXFLAGS} }-O2 -mfpu=vfpv3-d16 -mfloat-abi=hard"

echo "==> Preparing Debian packaging for ${WAZUH_VERSION}-${PKG_REVISION} (${JOBS} jobs)"
rm -rf "$SRC/debian"
cp -a "$REPO/debian" "$SRC/debian"
cp -a "$REPO/packaging/gen_permissions.sh" "$SRC/gen_permissions.sh"
chmod +x "$SRC/gen_permissions.sh"

# Stamp the pinned upstream version and local packaging revision into the top changelog entry.
sed -i "1s/^wazuh-agent ([^)]*) [^;]*;/wazuh-agent (${WAZUH_VERSION}-${PKG_REVISION}) trixie;/" \
  "$SRC/debian/changelog"
head -n1 "$SRC/debian/changelog"

# Let the caller control parallelism (upstream rules hard-code JOBS="5").
sed -i "s:^export JOBS=.*:export JOBS=\"${JOBS}\":" "$SRC/debian/rules"

cd "$SRC"
# Pin indexer-template downloads to the release tag (see debian/rules):
# wazuh-indexer-plugins has no refs/heads/<version> branch, and its main
# templates differ from the release, so the unpinned fallback is wrong.
export GIT_REFS="refs/tags/v${WAZUH_VERSION}"

echo "==> Building binary package with dpkg-buildpackage"
dpkg-buildpackage -b -uc -us -nc

mkdir -p "$OUT"
rm -f "$OUT"/wazuh-agent*_armhf.deb
shopt -s nullglob
debs=(/work/wazuh-agent_"${WAZUH_VERSION}-${PKG_REVISION}"_armhf.deb \
      /work/wazuh-agent-dbg_"${WAZUH_VERSION}-${PKG_REVISION}"_armhf.deb)
found=0
for deb in "${debs[@]}"; do
  if [[ -f "$deb" ]]; then
    cp -a "$deb" "$OUT/"
    found=1
  fi
done
if [[ "$found" != 1 ]]; then
  echo "error: no wazuh-agent .deb was produced" >&2
  ls -la /work >&2 || true
  exit 1
fi

main_deb="$OUT/wazuh-agent_${WAZUH_VERSION}-${PKG_REVISION}_armhf.deb"
if [[ ! -f "$main_deb" ]]; then
  echo "error: expected package $main_deb was not produced" >&2
  exit 1
fi

echo "==> Verifying package metadata and architecture"
dpkg-deb -I "$main_deb" > /tmp/wazuh-agent.control
sed -n '1,40p' /tmp/wazuh-agent.control
dpkg-deb -c "$main_deb" > /tmp/wazuh-agent.contents
if ! grep -q '\./var/ossec/bin/wazuh-agentd$' /tmp/wazuh-agent.contents; then
  echo "error: wazuh-agentd is missing from the package" >&2
  exit 1
fi
if ! grep -q '\./usr/lib/systemd/system/wazuh-agent.service$' /tmp/wazuh-agent.contents; then
  echo "error: wazuh-agent.service is missing from the package" >&2
  exit 1
fi
rm -rf /tmp/wazuh-agent-pkg
dpkg-deb -x "$main_deb" /tmp/wazuh-agent-pkg
file /tmp/wazuh-agent-pkg/var/ossec/bin/wazuh-agentd
if ! file /tmp/wazuh-agent-pkg/var/ossec/bin/wazuh-agentd | grep -q 'ELF 32-bit.*ARM'; then
  echo "error: wazuh-agentd is not a 32-bit ARM executable" >&2
  exit 1
fi

if [[ -n "${HOST_UID:-}" && -n "${HOST_GID:-}" ]]; then
  chown "$HOST_UID:$HOST_GID" "$OUT"/*.deb
  chown -R "$HOST_UID:$HOST_GID" "$SRC"
fi
echo "==> Container build complete"
