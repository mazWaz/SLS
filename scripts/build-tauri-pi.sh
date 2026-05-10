#!/usr/bin/env bash
# Cross-compile the Tauri app (Rust + WebView) for Raspberry Pi (aarch64).
# Outputs a .deb installer.
#
# Two strategies:
#   A) Native build inside ARM64 Docker (slow but reliable)
#   B) Use cross + qemu-user-static
#
# This script uses (A) which is more compatible with WebKitGTK.
#
# Usage (from project root): bash scripts/build-tauri-pi.sh

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Make sure the sidecar binary exists first (built by build-sidecar-linux-x64.sh)
SIDECAR="$ROOT/src-tauri/binaries/kinect-bridge-aarch64-unknown-linux-gnu"
if [[ ! -f "$SIDECAR" ]]; then
  echo "ERROR: sidecar not found at $SIDECAR"
  echo "Run scripts/build-sidecar-linux-x64.sh first."
  exit 1
fi

IMAGE="arm64v8/debian:bookworm"
docker pull --platform linux/arm64 "$IMAGE"

docker run --rm --platform linux/arm64 \
  -v "$ROOT":/work -w /work \
  "$IMAGE" bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive

    echo "=== Installing build deps (arm64) ==="
    apt-get update -qq
    apt-get install -y --no-install-recommends \
      build-essential pkg-config curl ca-certificates git \
      libwebkit2gtk-4.1-dev libssl-dev libgtk-3-dev \
      libayatana-appindicator3-dev librsvg2-dev \
      libusb-1.0-0-dev nodejs npm

    if ! command -v rustc >/dev/null 2>&1; then
      echo "=== Installing rustup ==="
      curl --proto "=https" --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain stable
      . "$HOME/.cargo/env"
    fi

    npm install -g @tauri-apps/cli >/dev/null 2>&1 || true

    cd /work
    npm install --no-audit --no-fund

    echo "=== Building Tauri (.deb) for aarch64 ==="
    npm run tauri -- build --bundles deb

    echo ""
    echo "=== Output ==="
    find src-tauri/target -name "*.deb" -ls
  '

echo ""
echo "Built .deb available at:"
find "$ROOT/src-tauri/target" -name "*.deb" 2>/dev/null
