#!/usr/bin/env bash
# Cross-compile kinect-bridge as x86_64 Linux ELF inside a Docker container.
# The resulting binary is intended to run on Raspberry Pi 4/5 via box64 emulation.
#
# Usage (from project root): bash scripts/build-sidecar-linux-x64.sh
# Or PowerShell:              docker compose -f scripts/sidecar-x64.compose.yml run --rm build
#
# Outputs:
#   src-tauri/binaries/kinect-bridge-aarch64-unknown-linux-gnu
#     (x86_64 ELF intentionally named for Tauri's aarch64 sidecar lookup.
#      box64 + binfmt_misc on Pi will route execution transparently.)

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
echo "Project root: $ROOT"

# Pull build image
IMAGE="debian:bookworm"
docker pull --platform linux/amd64 "$IMAGE"

# Build inside container
docker run --rm --platform linux/amd64 \
  -v "$ROOT":/work -w /work \
  "$IMAGE" bash -c '
    set -e
    apt-get update -qq
    apt-get install -y --no-install-recommends \
      build-essential cmake git curl ca-certificates \
      libusb-1.0-0-dev libudev-dev pkg-config

    # Download + extract OpenNI2 x64 Linux + NiTE2 x64 Linux for headers/libs.
    mkdir -p /opt/x64
    cd /opt/x64

    if [ ! -d OpenNI2 ]; then
      echo "Cloning OpenNI2 source for headers..."
      git clone --depth 1 https://github.com/occipital/OpenNI2.git
    fi

    if [ ! -d NiTE2 ]; then
      echo "Downloading NiTE-Linux-x64-2.2 from Internet Archive..."
      curl -fL --retry 10 --retry-delay 3 --retry-all-errors \
        -o nite.zip "https://archive.org/download/ni-te/NiTE-Linux-x64-2.2.zip"
      unzip -q nite.zip
      mv "NiTE-Linux-x64-2.2" NiTE2
      rm nite.zip
    fi

    # Build OpenNI2 from source so we have libOpenNI2.so for linking
    if [ ! -f /opt/x64/OpenNI2/Bin/x64-Release/libOpenNI2.so ]; then
      cd /opt/x64/OpenNI2
      sed -i "s/-Werror//g" ThirdParty/PSCommon/BuildSystem/CommonDefs.mak || true
      make -j$(nproc) PLATFORM=x64 || true
    fi

    # Now build kinect-bridge
    cd /work/kinect-bridge
    rm -rf build-linux-x64
    cmake -S . -B build-linux-x64 \
      -DCMAKE_BUILD_TYPE=Release \
      -DOPENNI2_ROOT=/opt/x64/OpenNI2 \
      -DOPENNI2_INCLUDE=/opt/x64/OpenNI2/Include \
      -DOPENNI2_LIB=/opt/x64/OpenNI2/Bin/x64-Release/libOpenNI2.so \
      -DNITE2_ROOT=/opt/x64/NiTE2 \
      -DNITE2_INCLUDE=/opt/x64/NiTE2/Include \
      -DNITE2_LIB=/opt/x64/NiTE2/Redist/libNiTE2.so

    cmake --build build-linux-x64 -j$(nproc)

    # Tauri expects the sidecar named with the host triple (aarch64 for Pi),
    # not the build triple (x86_64). On Pi, kernel binfmt_misc routes the
    # x86_64 ELF through box64 automatically.
    cp build-linux-x64/kinect-bridge-x86_64-unknown-linux-gnu \
       /work/src-tauri/binaries/kinect-bridge-aarch64-unknown-linux-gnu

    file /work/src-tauri/binaries/kinect-bridge-aarch64-unknown-linux-gnu
    echo ""
    echo "OK. Sidecar built as x86_64 ELF, named for aarch64 Tauri lookup."
  '

echo ""
echo "Output: src-tauri/binaries/kinect-bridge-aarch64-unknown-linux-gnu"
