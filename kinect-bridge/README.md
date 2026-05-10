# kinect-bridge

C++ sidecar that bridges Kinect v1 (via OpenNI2 + NiTE2) to JSON frames on stdout.
Tauri spawns this and parses the stream.

## Dependencies

- **OpenNI 2.2 (Structure Sensor fork)** — https://structure.io/openni
  - Linux ARM: build from https://github.com/occipital/OpenNI2
- **NiTE 2.2** — legacy PrimeSense binaries; mirrors:
  - https://github.com/arnaud-ramey/nite2-driver (ARM bins included)
- **stb_image_write.h** — drop into `src/` (single header, MIT)
  - Or replace `jpeg_encoder.cpp` with libjpeg-turbo for ~3-5x faster encode

## Build (Windows)

```powershell
$env:OPENNI2_REDIST = "C:\Program Files\OpenNI2\Redist"
$env:NITE2_REDIST   = "C:\Program Files\PrimeSense\NiTE2\Redist"
cmake -S . -B build -G "Visual Studio 17 2022" -A x64
cmake --build build --config Release
# Output copied to ../src-tauri/binaries/kinect-bridge-x86_64-pc-windows-msvc.exe
```

Also copy these alongside the binary (NiTE2 needs them at runtime):
- `OpenNI2/Drivers/*` directory
- `NiTE2/` data directory
- `OpenNI.ini`, `NiTE.ini`

## Build (Raspberry Pi, native)

```bash
sudo apt install build-essential cmake libusb-1.0-0-dev
# build OpenNI2 from occipital fork, install NiTE2 ARM bins
export OPENNI2_REDIST=/opt/OpenNI2/Redist
export NITE2_REDIST=/opt/NiTE2
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j4
```

## Cross-compile (Windows -> Pi aarch64)

Use the dockerized aarch64 toolchain — see `docs/cross-compile.md`.

## Output protocol

One JSON object per line on stdout. See `src/main.cpp` for schema.
Errors and status logs go to stderr.
