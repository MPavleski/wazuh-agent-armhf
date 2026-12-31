#!/usr/bin/env bash
# Sign the built .deb files and SHA256SUMS with the dedicated Wazuh Agent armhf key.
# Runs during GitHub Actions execution; secrets are provided via environment:
#   GPG_PRIVATE_KEY, GPG_PASSPHRASE, GPG_KEY_ID
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "$REPO_ROOT/versions.env"

DIST_DIR="${1:-$REPO_ROOT/dist}"

: "${GPG_PRIVATE_KEY:?GPG_PRIVATE_KEY is required}"
: "${GPG_PASSPHRASE:?GPG_PASSPHRASE is required}"
: "${GPG_KEY_ID:?GPG_KEY_ID is required}"

if [[ ! -f "$DIST_DIR/SHA256SUMS" ]]; then
  echo "error: $DIST_DIR/SHA256SUMS not found" >&2
  exit 1
fi

GNUPGHOME="$(mktemp -d)"
export GNUPGHOME
chmod 700 "$GNUPGHOME"
trap 'rm -rf "$GNUPGHOME"' EXIT

printf '%s\n' "$GPG_PRIVATE_KEY" | gpg --batch --quiet --import

fpr="$(gpg --list-secret-keys --with-colons "$GPG_KEY_ID" \
  | awk -F: '/^fpr:/ {print $10; exit}')"
if [[ -z "$fpr" ]]; then
  echo "error: could not find the secret key for GPG_KEY_ID in GPG_PRIVATE_KEY" >&2
  exit 1
fi
if [[ "$fpr" != "$REPO_GPG_FINGERPRINT" ]]; then
  echo "error: secret key fingerprint $fpr does not match the Wazuh Agent armhf key $REPO_GPG_FINGERPRINT" >&2
  exit 1
fi

sign_file() {
  gpg --batch --yes --pinentry-mode loopback \
    --passphrase "$GPG_PASSPHRASE" \
    --local-user "$fpr" \
    --detach-sign --output "$1.sig" "$1"
}

(cd "$DIST_DIR" && sha256sum -c SHA256SUMS)

shopt -s nullglob
debs=("$DIST_DIR"/wazuh-agent*_armhf.deb)
if ((${#debs[@]} == 0)); then
  echo "error: no armhf .deb found in $DIST_DIR" >&2
  exit 1
fi
for deb in "${debs[@]}"; do
  echo "Signing $(basename "$deb")"
  sign_file "$deb"
done
sign_file "$DIST_DIR/SHA256SUMS"

gpg --batch --yes --pinentry-mode loopback \
  --passphrase "$GPG_PASSPHRASE" \
  --local-user "$fpr" \
  --armor --export "$fpr" > "$DIST_DIR/wazuh-agent-armhf.asc"

if ! grep -q '^-----BEGIN PGP PUBLIC KEY BLOCK-----$' "$DIST_DIR/wazuh-agent-armhf.asc" \
   || grep -q 'PRIVATE KEY' "$DIST_DIR/wazuh-agent-armhf.asc"; then
  echo "error: refusing to publish invalid public key file" >&2
  exit 1
fi

# Verify what we just produced with a clean keyring.
CHECKHOME="$(mktemp -d)"
chmod 700 "$CHECKHOME"
gpg --homedir "$CHECKHOME" --batch --quiet --import "$DIST_DIR/wazuh-agent-armhf.asc"
gpg --homedir "$CHECKHOME" --batch --verify "$DIST_DIR/SHA256SUMS.sig" "$DIST_DIR/SHA256SUMS"
for deb in "${debs[@]}"; do
  gpg --homedir "$CHECKHOME" --batch --verify "${deb}.sig" "$deb"
done
rm -rf "$CHECKHOME"

echo '==> Writing index page'
{
  cat <<HTML
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>Wazuh Agent ${WAZUH_VERSION}-${PKG_REVISION} for armhf</title></head>
<body>
<h1>Wazuh Agent ${WAZUH_VERSION}-${PKG_REVISION} for armhf (Debian 13)</h1>
<p>Unofficial armhf (armv7l) build of the Wazuh Agent ${WAZUH_VERSION} for
Debian 13 / Raspbian 13 (trixie), built from upstream Wazuh ${WAZUH_TAG}
(commit ${WAZUH_COMMIT}). This is a direct .deb download, not an apt
repository. The same files are also attached to the
<a href="https://github.com/MPavleski/wazuh-agent-armhf/releases">GitHub release</a>.</p>
<h2>Download</h2>
<ul>
HTML
  for deb in "${debs[@]}"; do
    printf '<li><a href="%s">%s</a></li>\n' "$(basename "$deb")" "$(basename "$deb")"
  done
  cat <<HTML
<li><a href="SHA256SUMS">SHA256SUMS</a></li>
<li><a href="SHA256SUMS.sig">SHA256SUMS.sig</a></li>
<li><a href="wazuh-agent-armhf.asc">wazuh-agent-armhf.asc</a> (public signing key)</li>
</ul>
<h2>Install</h2>
<pre>curl -LO https://mpavleski.github.io/wazuh-agent-armhf/wazuh-agent-armhf.asc
curl -LO https://mpavleski.github.io/wazuh-agent-armhf/SHA256SUMS
curl -LO https://mpavleski.github.io/wazuh-agent-armhf/SHA256SUMS.sig
gpg --import wazuh-agent-armhf.asc
gpg --verify SHA256SUMS.sig SHA256SUMS
sudo apt-get update
sudo apt-get install ./wazuh-agent_${WAZUH_VERSION}-${PKG_REVISION}_armhf.deb</pre>
<p>Key fingerprint: <code>${fpr}</code></p>
<p>See the <a href="https://github.com/MPavleski/wazuh-agent-armhf">repository README</a>
for verification, manager configuration and enrollment.</p>
</body>
</html>
HTML
} > "$DIST_DIR/index.html"

touch "$DIST_DIR/.nojekyll"
chmod -R a+rX "$DIST_DIR"

echo "Key fingerprint: $fpr"
