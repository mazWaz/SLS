#!/usr/bin/env bash
# One-time setup script for Raspberry Pi 4/5 (Pi OS Bookworm 64-bit).
# Installs box64 (x86_64 emulator) + OpenNI2 + NiTE2 x86_64 binaries.
# After this, the SLS Ghost Hunter sidecar (built as x86_64 ELF) will run
# transparently via box64 + binfmt_misc.
#
# Usage:  curl -fsSL <url-to-this-script> | sudo bash
#    OR:  sudo bash install-pi-box64.sh

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run with sudo." >&2
  exit 1
fi

# --- Sanity checks -----------------------------------------------------------
ARCH="$(uname -m)"
if [[ "$ARCH" != "aarch64" ]]; then
  echo "ERROR: this script targets 64-bit Pi OS (aarch64). Got: $ARCH"
  exit 1
fi

. /etc/os-release || true
echo "OS: ${PRETTY_NAME:-unknown}"
echo "Arch: $ARCH"

# --- 1. Install build deps and box64 -----------------------------------------
echo ""
echo "=== [1/5] Installing system dependencies ==="
apt-get update -qq
apt-get install -y --no-install-recommends \
  build-essential cmake git curl ca-certificates unzip \
  libusb-1.0-0-dev libudev-dev \
  binfmt-support

echo ""
echo "=== [2/5] Building box64 from source ==="
WORK=/tmp/box64-build
mkdir -p "$WORK" && cd "$WORK"
if [[ ! -d box64 ]]; then
  git clone --depth 1 https://github.com/ptitSeb/box64.git
fi
cd box64
rm -rf build && mkdir build && cd build
# RPI4ARM64 preset for Pi 4 64-bit; for Pi 5 use RPI5ARM64
PI_PRESET="RPI4ARM64"
if grep -q "Raspberry Pi 5" /proc/cpuinfo 2>/dev/null; then
  PI_PRESET="RPI5ARM64"
fi
echo "Using box64 preset: $PI_PRESET"
cmake .. -D${PI_PRESET}=1 -DCMAKE_BUILD_TYPE=RelWithDebInfo
make -j$(nproc)
make install
ldconfig
# Register binfmt_misc so kernel auto-routes x86_64 ELFs through box64
systemctl restart systemd-binfmt 2>/dev/null || true
update-binfmts --enable box64 2>/dev/null || true
echo "box64 installed: $(box64 --version 2>&1 | head -1)"

# --- 3. OpenNI2 x86_64 + NiTE2 x86_64 ---------------------------------------
echo ""
echo "=== [3/5] Installing OpenNI2 x86_64 + NiTE2 x86_64 ==="
mkdir -p /opt/x64
cd /opt/x64

# OpenNI2 — download prebuilt x64 from sourceforge mirror
if [[ ! -d OpenNI2 ]]; then
  curl -fL --retry 10 --retry-delay 3 --retry-all-errors \
    -o openni2.zip \
    "https://structure.io/openni" || true
  # Fallback: clone occipital fork and build (slower)
  if [[ ! -f openni2.zip ]] || [[ "$(stat -c%s openni2.zip 2>/dev/null || echo 0)" -lt 1000 ]]; then
    rm -f openni2.zip
    echo "Building OpenNI2 from occipital source (this takes a few minutes)..."
    git clone --depth 1 https://github.com/occipital/OpenNI2.git OpenNI2-src
    cd OpenNI2-src
    sed -i 's/-Werror//g' ThirdParty/PSCommon/BuildSystem/CommonDefs.mak || true
    # Build x64 binary so it matches NiTE2 ABI under box64
    # NOTE: this requires x86_64 toolchain. Use box64 to invoke gcc x86 if needed,
    # OR fetch prebuilt x64 binaries from a mirror.
    echo "WARNING: native ARM gcc cannot produce x86_64 binaries."
    echo "You must place pre-built OpenNI2 x86_64 (.so files) at /opt/x64/OpenNI2/Redist/"
    echo "Suggested source: https://github.com/occipital/OpenNI2 — build on x86_64 first."
    cd ..
  fi
fi

# NiTE2 x86_64 from Internet Archive
if [[ ! -d NiTE2 ]]; then
  echo "Downloading NiTE-Linux-x64-2.2 from Internet Archive..."
  curl -fL --retry 10 --retry-delay 3 --retry-all-errors \
    -o nite.zip "https://archive.org/download/ni-te/NiTE-Linux-x64-2.2.zip"
  unzip -q nite.zip
  mv "NiTE-Linux-x64-2.2" NiTE2
  rm nite.zip
fi

# --- 4. udev rules for Kinect ------------------------------------------------
echo ""
echo "=== [4/5] Installing Kinect v1 udev rules ==="
cat > /etc/udev/rules.d/55-kinect.rules <<'EOF'
SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02ae", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02ad", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02b0", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02bb", MODE="0666"
EOF
udevadm control --reload-rules
udevadm trigger

# Kernel module that auto-grabs the Kinect can prevent OpenNI access
echo "blacklist gspca_kinect" > /etc/modprobe.d/blacklist-kinect.conf
echo "blacklist gspca_main"   >> /etc/modprobe.d/blacklist-kinect.conf

# --- 5. Final notes ----------------------------------------------------------
echo ""
echo "=== [5/5] Summary ==="
cat <<'EOF'

Installation done. Next steps:

  1. Reboot the Pi (or unload kinect kernel modules):
       sudo reboot

  2. Plug in the Kinect v1 with its 12V adapter via a powered USB hub.
     Verify detection:
       lsusb | grep -i microsoft
       # Should show 045e:02ae and 045e:02ad

  3. Test box64 + NiTE2 with the sample binary:
       cd /opt/x64/NiTE2/Samples/Bin
       box64 ./UserViewer

  4. Install the SLS Ghost Hunter .deb (built separately):
       sudo dpkg -i sls-ghost-hunter_*.deb

  5. The Tauri app spawns its sidecar (an x86_64 ELF). The kernel routes
     execution through box64 automatically via binfmt_misc — no further
     setup needed once box64 is installed.

EOF

echo "Environment exports (add to ~/.bashrc):"
cat <<'EOF' > /etc/profile.d/openni-x64.sh
export OPENNI2_REDIST=/opt/x64/OpenNI2/Redist
export NITE2_REDIST=/opt/x64/NiTE2/Redist
export LD_LIBRARY_PATH=/opt/x64/OpenNI2/Redist:/opt/x64/NiTE2/Redist:${LD_LIBRARY_PATH:-}
EOF
echo "  source /etc/profile.d/openni-x64.sh"
