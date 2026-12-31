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

# Generate the flat apt repository metadata (Packages, Release) and sign it,
# so the Pages site can be used as: deb [signed-by=...] <url> ./
if ! command -v dpkg-scanpackages >/dev/null 2>&1; then
  echo "error: dpkg-scanpackages is required (install dpkg-dev)" >&2
  exit 1
fi
(cd "$DIST_DIR" && dpkg-scanpackages . /dev/null > Packages)
gzip -9 -k -f "$DIST_DIR/Packages"

release_hashes() {
  local algo="$1" file="$2"
  local sum size
  sum="$(sha256sum "$file" | awk '{print $1}')"
  case "$algo" in
    MD5Sum) sum="$(md5sum "$file" | awk '{print $1}')" ;;
    SHA1)   sum="$(sha1sum "$file" | awk '{print $1}')" ;;
    SHA256) sum="$(sha256sum "$file" | awk '{print $1}')" ;;
  esac
  size="$(stat -c '%s' "$file")"
  printf ' %s %s %s\n' "$sum" "$size" "$(basename "$file")"
}

{
  cat <<RELEASE
Origin: MPavleski
Label: Wazuh Agent armhf
Suite: stable
Codename: trixie
Version: ${WAZUH_VERSION}-${PKG_REVISION}
Architectures: armhf
Components: main
Description: Unofficial Wazuh Agent ${WAZUH_VERSION} armhf build for Debian 13 (trixie)
Date: $(date -Ru)
MD5Sum:
RELEASE
  (cd "$DIST_DIR" && release_hashes MD5Sum Packages && release_hashes MD5Sum Packages.gz)
  printf 'SHA1:\n'
  (cd "$DIST_DIR" && release_hashes SHA1 Packages && release_hashes SHA1 Packages.gz)
  printf 'SHA256:\n'
  (cd "$DIST_DIR" && release_hashes SHA256 Packages && release_hashes SHA256 Packages.gz)
} > "$DIST_DIR/Release"

gpg --batch --yes --pinentry-mode loopback \
  --passphrase "$GPG_PASSPHRASE" --local-user "$fpr" \
  --clearsign --output "$DIST_DIR/InRelease" "$DIST_DIR/Release"
gpg --batch --yes --pinentry-mode loopback \
  --passphrase "$GPG_PASSPHRASE" --local-user "$fpr" \
  --armor --detach-sign --output "$DIST_DIR/Release.gpg" "$DIST_DIR/Release"

# Verify what we just produced with a clean keyring.
CHECKHOME="$(mktemp -d)"
chmod 700 "$CHECKHOME"
gpg --homedir "$CHECKHOME" --batch --quiet --import "$DIST_DIR/wazuh-agent-armhf.asc"
gpg --homedir "$CHECKHOME" --batch --verify "$DIST_DIR/SHA256SUMS.sig" "$DIST_DIR/SHA256SUMS"
for deb in "${debs[@]}"; do
  gpg --homedir "$CHECKHOME" --batch --verify "${deb}.sig" "$deb"
done
gpg --homedir "$CHECKHOME" --batch --verify "$DIST_DIR/InRelease"
gpg --homedir "$CHECKHOME" --batch --verify "$DIST_DIR/Release.gpg" "$DIST_DIR/Release"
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
(commit ${WAZUH_COMMIT}). This site is a flat apt repository (signed
<code>Release</code> / <code>InRelease</code>) and also serves direct .deb
downloads. The same files are also attached to the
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
<li><a href="Packages">Packages</a></li>
<li><a href="Release">Release</a></li>
<li><a href="InRelease">InRelease</a></li>
</ul>
<h2>Install via apt</h2>
<pre>curl -fsSL https://mpavleski.github.io/wazuh-agent-armhf/wazuh-agent-armhf.asc | sudo gpg --dearmor --yes -o /usr/share/keyrings/wazuh-agent-armhf.gpg
sudo chmod 644 /usr/share/keyrings/wazuh-agent-armhf.gpg
echo 'deb [arch=armhf signed-by=/usr/share/keyrings/wazuh-agent-armhf.gpg] https://mpavleski.github.io/wazuh-agent-armhf/ ./' | sudo tee /etc/apt/sources.list.d/wazuh-agent-armhf.list
sudo apt-get update
sudo apt-get install wazuh-agent</pre>
<h2>Direct .deb download</h2>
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
