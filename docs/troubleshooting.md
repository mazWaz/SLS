# Troubleshooting

## Kinect tidak terdeteksi

| Gejala | Solusi |
|---|---|
| Device Manager tidak lihat Kinect | Cek adapter 12V — LED Kinect harus hijau. Coba USB port lain. |
| `NiViewer` error "Could not find device" | Install **Kinect SDK 1.8** dulu (provides USB driver), baru OpenNI2. |
| OpenNI2 lihat device tapi NiTE crash | Check `NiTE.ini` di working directory + folder `NiTE2/` ada datafile. |
| Pi: `LIBUSB_ERROR_BUSY` | `sudo rmmod gspca_kinect; sudo rmmod gspca_main` — kernel module conflict |
| Pi: udev permission denied | Reload rules: `sudo udevadm control --reload-rules && sudo udevadm trigger`, replug Kinect |

## kinect-bridge

| Gejala | Solusi |
|---|---|
| `OpenNI init failed` saat run | `OPENNI2_REDIST` env tidak set, atau folder `OpenNI2/Drivers/` tidak ada di working dir |
| `NiTE init failed` | NiTE2 data files (`Data/`, `NiTE2/`) harus ada di working dir |
| Sidecar exit langsung tanpa output | Run manual dari terminal, lihat stderr — biasanya init error |
| FPS rendah (<10) di Windows | JPEG encode bottleneck — turunkan quality di `main.cpp:127` atau ganti turbojpeg |
| FPS rendah (<10) di Pi | Disable `rgb_jpeg_b64` (set throttle ke 4-5x), atau resolusi ke 320×240 |

## Tauri / Frontend

| Gejala | Solusi |
|---|---|
| "Failed to spawn sidecar" | Binary tidak ada di `src-tauri/binaries/` dengan nama target triple yang benar |
| Capability denied error | `src-tauri/capabilities/default.json` — pastikan `shell:allow-spawn` punya nama sidecar |
| Frame tidak update | DevTools (F12) — cek apakah event `kinect-frame` masuk. Kalau tidak: stdout sidecar bukan JSON valid |
| Recording crash / no codec | Pi WebKitGTK belum support VP9 — recorder.ts auto-fallback VP8, kalau masih gagal install gst plugins |

## Cross-compile to Pi

| Gejala | Solusi |
|---|---|
| `webkit2gtk-4.1 not found` | Pi Bookworm pakai 4.1, Bullseye pakai 4.0 — sesuaikan |
| NiTE2 link error di ARM | Cek arch — Pi 5 64-bit butuh `Arm64`, Pi 4 32-bit butuh `Arm` (armhf) |
| `.deb` install fail dependency | `sudo apt --fix-broken install` setelah dpkg -i |

## Build tools sanity

```powershell
# Quick env dump
rustc --version
node --version
pnpm --version
cmake --version
echo $env:OPENNI2_REDIST
echo $env:NITE2_REDIST
```

```bash
# Pi
cat /etc/os-release
uname -m
ls /opt/OpenNI2/Redist
ls /opt/NiTE2
lsusb | grep -i microsoft   # should show Kinect
```
