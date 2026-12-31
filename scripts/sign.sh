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

echo "Key fingerprint: $fpr"
