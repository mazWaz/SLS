# Windows Dev Setup

## 1. Toolchain

- **Rust** stable: https://rustup.rs
- **Node 20+** + pnpm: `npm i -g pnpm`
- **Visual Studio 2022** with "Desktop development with C++" workload
- **CMake** 3.16+ (bundled with VS or standalone)

## 2. Kinect v1 drivers

- Install **Kinect for Windows SDK 1.8** (for sanity check / Kinect Studio)
  - https://www.microsoft.com/download/details.aspx?id=40278
- Plug in Kinect v1 via the Xbox 360 -> PC adapter (12V + USB).
  Verify in Device Manager: "Kinect for Windows" appears.

## 3. OpenNI2 + NiTE2

OpenNI2 is the cross-platform driver layer; NiTE2 provides skeletal tracking.

### OpenNI2

Install from the Structure Sensor fork (still maintained):
- https://structure.io/openni  -> Windows installer
- Default path: `C:\Program Files\OpenNI2`
- Set env: `OPENNI2_REDIST = C:\Program Files\OpenNI2\Redist`

Test:
```powershell
cd "C:\Program Files\OpenNI2\Tools"
.\NiViewer.exe   # should show depth/color from Kinect
```

### NiTE2

Legacy PrimeSense binary (PrimeSense was acquired by Apple in 2014, official
distribution shut down). Use Internet Archive mirror:

- **Download**: https://archive.org/download/ni-te/NiTE-Windows-x64-2.2.zip
- **Index page**: https://archive.org/details/ni-te

Extract zip → run installer inside → installs to `C:\Program Files\PrimeSense\NiTE2`.

Set env: `NITE2_REDIST = C:\Program Files\PrimeSense\NiTE2\Redist`

Test:
```powershell
cd "$env:NITE2_REDIST\Samples\Bin"
.\UserViewer.exe   # should show stick figures
```

If UserViewer shows skeletons -> the SLS effect works. Done.

## 4. Build sidecar

```powershell
cd kinect-bridge
# Drop stb_image_write.h into src/  (https://github.com/nothings/stb)
cmake -S . -B build -G "Visual Studio 17 2022" -A x64
cmake --build build --config Release
```

Binary lands at `src-tauri/binaries/kinect-bridge-x86_64-pc-windows-msvc.exe`.

Also copy `OpenNI2/`, `NiTE2/`, `OpenNI.ini`, `NiTE.ini` next to the .exe
(or set them up via Tauri `resources` later).

## 5. Run Tauri

```powershell
pnpm install
pnpm tauri dev
```
