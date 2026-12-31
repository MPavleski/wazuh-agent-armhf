#!/usr/bin/env bash
# Build the Wazuh 5.0.0 armhf Debian package for Debian/Raspbian 13 (trixie).
# The build runs natively inside an armhf Debian 13 container, which requires
# Docker with arm/v7 binfmt (QEMU) emulation on x86_64 hosts.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=versions.env
source "$REPO_ROOT/versions.env"

OUT_DIR="$REPO_ROOT/dist"
WORK_DIR="$REPO_ROOT/work"
SOURCE_DIR=""
BUILDER_IMAGE="${BUILDER_IMAGE:-wazuh-agent-armhf-builder:trixie}"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"

usage() {
  cat <<EOF
Usage: $0 [OPTIONS]

Build Wazuh ${WAZUH_VERSION}-${PKG_REVISION} for armhf in a Debian 13 (trixie) container.

Options:
  -s, --source-dir DIR   Use an existing Wazuh ${WAZUH_VERSION} source checkout
                         instead of cloning ${WAZUH_TAG} into ${WORK_DIR}/wazuh.
  -o, --output-dir DIR   Directory for built .deb files (default: ${OUT_DIR}).
  -j, --jobs N           Parallel build jobs inside the container (default: ${JOBS}).
  -h, --help             Show this help.

Environment:
  BUILDER_IMAGE          Docker image tag (default: ${BUILDER_IMAGE})
  WORK_DIR               Working directory for source and cache (default: ${WORK_DIR})
EOF
}

while (($#)); do
  case "$1" in
    -s|--source-dir) SOURCE_DIR="${2:?missing value for $1}"; shift 2 ;;
    -o|--output-dir) OUT_DIR="${2:?missing value for $1}"; shift 2 ;;
    -j|--jobs)       JOBS="${2:?missing value for $1}"; shift 2 ;;
    -h|--help)       usage; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker is required" >&2
  exit 1
fi

echo "==> Checking Docker arm/v7 emulation"
if ! docker run --rm --platform linux/arm/v7 debian:trixie uname -m >/dev/null 2>&1; then
  cat >&2 <<'EOF'
error: Docker cannot run linux/arm/v7 containers.
On Linux x86_64, install binfmt/QEMU emulation, for example:
  docker run --privileged --rm tonistiigi/binfmt --install arm
EOF
  exit 1
fi

echo "==> Building armhf Debian 13 builder image"
docker build --platform linux/arm/v7 -t "$BUILDER_IMAGE" "$REPO_ROOT/docker"

if [[ -n "$SOURCE_DIR" ]]; then
  SOURCE_DIR="$(cd "$SOURCE_DIR" && pwd)"
  if [[ ! -f "$SOURCE_DIR/VERSION.json" || ! -f "$SOURCE_DIR/src/Makefile" ]]; then
    echo "error: $SOURCE_DIR does not look like a Wazuh source checkout" >&2
    exit 1
  fi
  source_version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SOURCE_DIR/VERSION.json" | head -n1)"
  if [[ "$source_version" != "$WAZUH_VERSION" ]]; then
    echo "error: $SOURCE_DIR is Wazuh $source_version, expected $WAZUH_VERSION" >&2
    exit 1
  fi
else
  mkdir -p "$WORK_DIR"
  SOURCE_DIR="$WORK_DIR/wazuh"
  if [[ -d "$SOURCE_DIR/.git" ]]; then
    current_commit="$(git -C "$SOURCE_DIR" rev-parse HEAD 2>/dev/null || true)"
    if [[ "$current_commit" != "$WAZUH_COMMIT" ]]; then
      echo "==> Replacing $SOURCE_DIR (commit $current_commit, expected $WAZUH_COMMIT)"
      rm -rf "$SOURCE_DIR"
    fi
  elif [[ -e "$SOURCE_DIR" ]]; then
    rm -rf "$SOURCE_DIR"
  fi
  if [[ ! -d "$SOURCE_DIR/.git" ]]; then
    echo "==> Cloning Wazuh $WAZUH_TAG from GitHub"
    git clone --branch "$WAZUH_TAG" --depth 1 https://github.com/wazuh/wazuh.git "$SOURCE_DIR"
  fi
  actual_commit="$(git -C "$SOURCE_DIR" rev-parse HEAD)"
  if [[ "$actual_commit" != "$WAZUH_COMMIT" ]]; then
    echo "error: $WAZUH_TAG is $actual_commit, expected $WAZUH_COMMIT" >&2
    exit 1
  fi
  source_version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SOURCE_DIR/VERSION.json" | head -n1)"
  if [[ "$source_version" != "$WAZUH_VERSION" ]]; then
    echo "error: source VERSION.json is $source_version, expected $WAZUH_VERSION" >&2
    exit 1
  fi
fi

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/wazuh-agent*_armhf.deb "$OUT_DIR"/SHA256SUMS

echo "==> Building Wazuh ${WAZUH_VERSION}-${PKG_REVISION} armhf package"
docker run --rm --platform linux/arm/v7 \
  -v "$REPO_ROOT:/repo:ro" \
  -v "$SOURCE_DIR:/work/wazuh" \
  -v "$OUT_DIR:/out" \
  -e WAZUH_VERSION="$WAZUH_VERSION" \
  -e PKG_REVISION="$PKG_REVISION" \
  -e JOBS="$JOBS" \
  -e HOST_UID="$(id -u)" \
  -e HOST_GID="$(id -g)" \
  "$BUILDER_IMAGE" \
  bash /repo/scripts/build-in-container.sh

echo "==> Writing checksums"
(
  cd "$OUT_DIR"
  files=()
  while IFS= read -r f; do
    files+=("$f")
  done < <(find . -maxdepth 1 -type f -name 'wazuh-agent*_armhf.deb' -printf '%f\n' | sort)
  if ((${#files[@]} == 0)); then
    echo "error: no .deb files in $OUT_DIR" >&2
    exit 1
  fi
  sha256sum "${files[@]}" > SHA256SUMS
  sha256sum -c SHA256SUMS
)

echo "==> Done"
ls -lh "$OUT_DIR"
