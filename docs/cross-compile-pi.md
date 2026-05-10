# Cross-compile to Raspberry Pi 4/5 (LEGACY — see pi-deployment.md)

> **Note**: This doc covered the original strategy (native ARM C++ sidecar
> with NiTE2 ARM binary). NiTE2 has no ARM binary, so we now use box64
> emulation instead. See `docs/pi-deployment.md` for the current approach.


Two binaries must be cross-compiled:

1. `kinect-bridge` (C++) -> `aarch64-unknown-linux-gnu`
2. Tauri app (Rust + bundled WebView) -> `aarch64-unknown-linux-gnu` (.deb)

## Approach: Docker arm64 builder

```bash
docker run --rm -it -v "$PWD":/work -w /work \
  --platform linux/arm64 \
  arm64v8/debian:bookworm bash
```

Inside container:
```bash
apt update
apt install -y build-essential cmake pkg-config curl git \
  libwebkit2gtk-4.1-dev libssl-dev libgtk-3-dev libayatana-appindicator3-dev \
  librsvg2-dev libusb-1.0-0-dev nodejs npm

# install Rust
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
source $HOME/.cargo/env
npm i -g pnpm @tauri-apps/cli

# build OpenNI2 + install NiTE2 ARM (see scripts/install-openni-arm.sh)
./scripts/install-openni-arm.sh

# build sidecar
cd kinect-bridge
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j4

# build Tauri .deb
cd ..
pnpm install
pnpm tauri build --target aarch64-unknown-linux-gnu --bundles deb
```

Output `.deb` in `src-tauri/target/aarch64-unknown-linux-gnu/release/bundle/deb/`.

## Alternative: GitHub Action `pguyot/arm-runner-action`

Runs build inside a real ARM emulated environment. Slower but no toolchain
configuration. See `.github/workflows/build-pi.yml` (TODO).

## Deploy to Pi

```bash
scp *.deb pi@raspberrypi.local:~
ssh pi@raspberrypi.local "sudo dpkg -i sls-ghost-hunter_0.1.0_arm64.deb"
```

## Kiosk autostart on Pi

`/etc/systemd/system/sls-kiosk.service`:
```ini
[Unit]
Description=SLS Ghost Hunter Kiosk
After=graphical.target

[Service]
User=pi
Environment=DISPLAY=:0
ExecStart=/usr/bin/cage -- /usr/bin/sls-ghost-hunter
Restart=always

[Install]
WantedBy=graphical.target
```

`sudo systemctl enable sls-kiosk`.
