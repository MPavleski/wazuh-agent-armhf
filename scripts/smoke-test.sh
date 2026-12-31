#!/usr/bin/env bash
# Install the built package in a clean Debian 13 armhf container and verify
# the installed Wazuh agent files and architecture.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "$REPO_ROOT/versions.env"

DIST_DIR="${1:-$REPO_ROOT/dist}"
DEB="$DIST_DIR/wazuh-agent_${WAZUH_VERSION}-${PKG_REVISION}_armhf.deb"
if [[ ! -f "$DEB" ]]; then
  echo "error: $DEB not found" >&2
  exit 1
fi

docker run --rm --platform linux/arm/v7 \
  -v "$DIST_DIR:/dist:ro" \
  debian:trixie bash -euxo pipefail -c '
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y --no-install-recommends file /dist/wazuh-agent_*_armhf.deb
    dpkg -s wazuh-agent | grep -E "^(Status|Version|Architecture|Depends):"
    test -x /var/ossec/bin/wazuh-agentd
    file /var/ossec/bin/wazuh-agentd | grep -q "ELF 32-bit.*ARM"
    test -f /var/ossec/etc/ossec.conf
    test -f /var/ossec/etc/client.keys
    test -f /usr/lib/systemd/system/wazuh-agent.service
    /var/ossec/bin/wazuh-control info -v
  '
echo "==> Smoke test passed"
