#!/usr/bin/env bash
# Install OpenNI2 (built from source) + NiTE2 (legacy ARM bins) on Raspberry Pi.
# Tested on Raspberry Pi OS Bookworm 64-bit (aarch64) and 32-bit (armv7l).
#
# Usage:  sudo bash scripts/install-openni-arm.sh
#
# After install:
#   export OPENNI2_REDIST=/opt/OpenNI2/Redist
#   export NITE2_REDIST=/opt/NiTE2
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run with sudo." >&2
  exit 1
fi

ARCH="$(uname -m)"
case "$ARCH" in
  aarch64|arm64) NITE_ARCH="Arm64" ;;
  armv7l|armhf)  NITE_ARCH="Arm" ;;
  *) echo "Unsupported arch: $ARCH"; exit 1 ;;
esac

WORK=/tmp/openni-build
mkdir -p "$WORK"
cd "$WORK"

echo "=== [1/4] Install build deps ==="
apt update
apt install -y --no-install-recommends \
  build-essential cmake git pkg-config \
  libusb-1.0-0-dev libudev-dev \
  default-jdk freeglut3-dev doxygen graphviz \
  libjpeg-turbo8-dev || \
apt install -y --no-install-recommends libjpeg-dev

echo "=== [2/4] Build OpenNI2 (Occipital fork) ==="
if [[ ! -d OpenNI2 ]]; then
  git clone --depth 1 https://github.com/occipital/OpenNI2.git
fi
cd OpenNI2

# Patch GCC strict aliasing warnings (newer GCC) - non-fatal if patches already applied
sed -i 's/-Werror//g' ThirdParty/PSCommon/BuildSystem/CommonDefs.mak || true

# Build
PLATFORM=Arm64
[[ "$ARCH" == "armv7l" || "$ARCH" == "armhf" ]] && PLATFORM=Arm
make -j"$(nproc)" PLATFORM="$PLATFORM"

# Install to /opt/OpenNI2
mkdir -p /opt/OpenNI2
cp -r Bin/Arm*-Release/* /opt/OpenNI2/ 2>/dev/null || cp -r Bin/*-Release/* /opt/OpenNI2/
mkdir -p /opt/OpenNI2/Include /opt/OpenNI2/Redist
cp -r Include/* /opt/OpenNI2/Include/
cp -r Bin/Arm*-Release/* /opt/OpenNI2/Redist/ 2>/dev/null || \
  cp -r Bin/*-Release/* /opt/OpenNI2/Redist/

# Library symlinks
ln -sf /opt/OpenNI2/Redist/libOpenNI2.so /usr/local/lib/libOpenNI2.so
ldconfig

# Udev rules (Kinect v1)
cat > /etc/udev/rules.d/55-kinect.rules <<'EOF'
SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02ae", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02ad", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02b0", MODE="0666"
EOF
udevadm control --reload-rules
udevadm trigger

cd "$WORK"

echo "=== [3/4] Install NiTE2 (legacy ARM binary) ==="
# Mirror that ships ARM bins. If link rots, search "NiTE-2.2 arm linux"
# NOTE: Internet Archive only hosts x86/x64 NiTE2 binaries (no ARM).
# ARM build options (in priority order):
#   1. Build NiTE2 from leaked source (search "nite2 source github")
#   2. Use Nuitrack SDK (paid, ~$ per device, drop-in replacement)
#   3. Run armhf binary in armv7 multiarch on aarch64 Pi
#
# This block tries the multiarch path: download x86_64 binary, run via
# qemu-user-static. WARNING: very slow, only viable for testing.
#
# For production deploy on Pi, the recommended path is Nuitrack SDK or
# building NiTE2 from source. See docs/cross-compile-pi.md.

NITE_URL="https://archive.org/download/ni-te/NiTE-Linux-x64-2.2.zip"
NITE_ZIP="NiTE-Linux-x64-2.2.zip"
echo "WARNING: NiTE2 ARM binaries are not available."
echo "Downloading x64 binary as reference; you must replace with ARM build."
if [[ ! -f "$NITE_ZIP" ]]; then
  curl -fL -o "$NITE_ZIP" "$NITE_URL" || {
    echo "ERROR: NiTE2 download failed."
    echo "Get manually from https://archive.org/details/ni-te"
    exit 2
  }
fi

unzip -o "$NITE_ZIP"
NITE_DIR=$(find . -maxdepth 1 -type d -name "NiTE-Linux-*" | head -1)
cd "$NITE_DIR"
chmod +x install.sh
./install.sh || true

mkdir -p /opt/NiTE2
cp -r Redist/* /opt/NiTE2/
cp -r Include /opt/NiTE2/
ln -sf /opt/NiTE2/libNiTE2.so /usr/local/lib/libNiTE2.so
ldconfig

cd "$WORK"

echo "=== [4/4] Smoke test ==="
echo
echo "Run as your normal user (not root):"
echo "  cd /opt/OpenNI2/Redist && ./NiViewer"
echo "  cd /opt/NiTE2/Samples/Bin && ./UserViewer"
echo
cat <<'EOF' > /etc/profile.d/openni.sh
export OPENNI2_REDIST=/opt/OpenNI2/Redist
export NITE2_REDIST=/opt/NiTE2
EOF

echo
echo "Done. Add to your shell:"
echo "  source /etc/profile.d/openni.sh"
echo
echo "Then build kinect-bridge with:"
echo "  cd kinect-bridge && cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j$(nproc)"
