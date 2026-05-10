# Raspberry Pi Deployment

Strategy: **all-x86_64 stack via box64 emulation**. The C++ sidecar is built
as an x86_64 Linux ELF, the Tauri app is native ARM aarch64. On the Pi, box64
+ binfmt_misc transparently routes x86_64 ELF execution through the emulator.
NiTE2 x86_64 binaries (from Internet Archive) work as-is.

## Architecture

```
Pi 4/5 (aarch64)
├── Tauri app (native aarch64)
│   └── spawns sidecar:
│       └── kinect-bridge (x86_64 ELF)
│           ├── kernel binfmt_misc → box64 emulator
│           ├── libOpenNI2.so (x86_64) — depth + RGB + IR
│           └── libNiTE2.so (x86_64) — skeletal tracking
```

## One-time Pi setup

Flash Pi OS 64-bit Bookworm to SD card. Boot Pi, complete first-run setup,
ensure SSH or local terminal access. Then:

```bash
curl -fsSL https://your-domain/install-pi-box64.sh | sudo bash
# Or copy the script over:
scp scripts/install-pi-box64.sh pi@<pi-ip>:~
ssh pi@<pi-ip>
sudo bash ~/install-pi-box64.sh
sudo reboot
```

This installs:
- box64 (built from source for Pi 4 or Pi 5 preset)
- OpenNI2 x86_64 + NiTE2 x86_64 in `/opt/x64/`
- udev rules for Kinect v1
- Kernel module blacklist (gspca_kinect)
- binfmt_misc registration

Verify after reboot:
```bash
lsusb | grep -i microsoft         # Kinect should appear
box64 --version                   # box64 installed
cd /opt/x64/NiTE2/Samples/Bin && box64 ./UserViewer   # smoke test
```

If `UserViewer` shows skeleton, the stack is good — proceed to deploy app.

## Build the app (from Windows dev machine)

Two builds required. Both run in Docker.

```powershell
# 1. Sidecar — x86_64 Linux ELF
bash scripts/build-sidecar-linux-x64.sh
# Output: src-tauri/binaries/kinect-bridge-aarch64-unknown-linux-gnu
#   (intentionally named for Tauri's host triple lookup; binfmt_misc handles it)

# 2. Tauri app — native aarch64 .deb
bash scripts/build-tauri-pi.sh
# Output: src-tauri/target/aarch64-unknown-linux-gnu/release/bundle/deb/*.deb
```

Note: PowerShell can't run bash directly. Use Git Bash or WSL, or wrap with
`docker compose run`. The scripts assume Docker Desktop with Linux containers.

## Deploy to Pi

```bash
scp src-tauri/target/aarch64-unknown-linux-gnu/release/bundle/deb/*.deb pi@<pi-ip>:~
ssh pi@<pi-ip>
sudo dpkg -i sls-ghost-hunter_*.deb
sudo apt --fix-broken install -y    # resolve any missing deps
```

Launch:
```bash
sls-ghost-hunter
```

## Kiosk autostart (handheld portable)

```bash
sudo bash scripts/setup-pi-kiosk.sh
sudo reboot
```

After reboot the app launches fullscreen via `cage` Wayland kiosk compositor.

## Performance expectations

| Component | Pi 4 | Pi 5 |
|---|---|---|
| Tauri webview (native ARM) | smooth 30fps | 60fps |
| Sidecar via box64 | 15-22 fps | 25-30 fps |
| NiTE2 calibration time | ~6-10s | ~4-6s |
| First-frame latency post-mode-switch | ~3-4s | ~2-3s |

box64 dynarec gives ~80% native performance for compute-heavy code (NiTE
inference). USB and JPEG encoding are I/O-bound, so emulation overhead is
mostly hidden there.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `box64: command not found` | Reinstall via `install-pi-box64.sh`, ensure `/usr/local/bin` in PATH |
| Sidecar exits with `cannot execute binary` | binfmt_misc not registered — `sudo update-binfmts --enable box64` |
| Kinect not detected | Plug 12V adapter (LED green), use powered USB hub, check `lsusb` |
| `LIBUSB_ERROR_BUSY` | Kernel `gspca_kinect` claimed device — `sudo rmmod gspca_kinect gspca_main` |
| WebView blank screen | `sudo apt install --reinstall libwebkit2gtk-4.1-0` |
| No skeleton tracking | NiTE2 data dir wrong — verify `/opt/x64/NiTE2/Redist/NiTE2/` exists |
| Touch not responsive | Calibrate: `sudo apt install xinput-calibrator && xinput_calibrator` |

## Known limitations

- box64 cannot run kernel-mode drivers — Kinect access is via libusb userspace, OK
- NiTE2 x86_64 references absolute paths in some configs — keep `/opt/x64/NiTE2/` layout
- Some OpenNI2 driver builds for x86_64 may require additional system libs
  (libudev0 compat shim) — install via `apt install libudev1-dev`
