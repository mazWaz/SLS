# SLS Ghost Hunter

Structured Light Sensor (SLS) ghost hunter application using Kinect Xbox 360 (v1)
and Tauri 2. Develops on Windows, deploys to Raspberry Pi 4/5.

## Architecture

```
Tauri 2 (Rust + Svelte)
   |
   +-- spawns sidecar: kinect-bridge (C++)
         |
         +-- libfreenect (RGB + depth)
         +-- OpenNI2 + NiTE2 (skeletal tracking)
         |
         +-- emits JSON frames via stdout
                {t, users:[{id, joints:{name:[x,y,z,conf]}}], rgb_jpeg_b64}
```

## Layout

- `src/` - Svelte frontend (Vite)
- `src-tauri/` - Tauri Rust shell
- `kinect-bridge/` - C++ sidecar (Kinect + skeletal tracking)
- `binaries/` - compiled sidecar binaries per target triple

## Quick Start (Windows dev)

Prerequisites: Rust + Node 20+ + pnpm + VS 2022 + CMake + Kinect SDK 1.8 + OpenNI2 + NiTE2.
See `docs/setup-windows.md` for install steps.

One-shot setup (downloads stb, builds sidecar, copies runtime):
```powershell
.\scripts\setup-windows.ps1
pnpm tauri dev
```

## Targets

- Dev: `x86_64-pc-windows-msvc`
- Deploy: `aarch64-unknown-linux-gnu` (Pi 4/5 with 64-bit Pi OS)

## Docs

- `docs/setup-windows.md` — install Kinect SDK + OpenNI2 + NiTE2
- `docs/pi-deployment.md` — build + deploy untuk Raspberry Pi (box64 strategy)
- `docs/cross-compile-pi.md` — legacy notes
- `docs/hardware-bom.md` — komponen + wiring + power untuk handheld portable
- `docs/troubleshooting.md` — common errors + fixes
- `scripts/install-openni-arm.sh` — auto-install Kinect stack di Pi
- `scripts/setup-pi-kiosk.sh` — kiosk fullscreen autostart
- `scripts/setup-windows.ps1` — one-shot dev setup di Windows
