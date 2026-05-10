# Hardware BOM — Handheld SLS Ghost Hunter

Target: handheld device dengan layar built-in dan battery, mirip SLS komersial
(GhostStop / SpiritShack).

## Daftar Komponen

### Compute
| Item | Spec | Catatan |
|---|---|---|
| **Raspberry Pi 5** | 4GB / 8GB | 8GB recommended untuk headroom NiTE2 |
| MicroSD | 64GB Class A2 | Sandisk Extreme atau Samsung Evo Plus |
| Active Cooler Pi 5 | Official | Wajib — NiTE2 bikin CPU hangat |
| Heatsink Kinect chip | Optional | Kalau pakai cover plastik tertutup |

### Sensor
| Item | Spec | Catatan |
|---|---|---|
| **Kinect Xbox 360 (v1)** | Model 1414 atau 1473 | Sudah punya |
| Kinect → PC adapter | OEM atau third-party | Split USB + 12V dari power supply |

### Display
| Item | Spec | Catatan |
|---|---|---|
| **7" Touchscreen DSI** | 800×480 atau 1024×600 | Official Pi 7" Touch Display 2 (1280×720) ideal |
| Kabel DSI ribbon | 22-pin (Pi 5) | Pi 5 pakai konektor lebih kecil |

Alternatif: 5" HDMI display (lebih murah, lebih kecil). Resolusi 800×480 cukup.

### Power
| Item | Spec | Catatan |
|---|---|---|
| **3S Li-ion pack** | 18650 ×3, ~3000mAh tiap cell | Total ~11.1V nominal, 9000mAh |
| BMS 3S | 12V output, 10A | Built-in proteksi over-discharge |
| **Buck converter 12V→5V 5A** | Mini-360 atau LM2596 | Untuk Pi (5V 5A max draw) |
| **Boost/buck 12V regulated** | Output stable 12V 2A | Untuk Kinect (input 9–14V dari battery) |
| Charge controller 3S | TP4056 ×3 atau 3S balance charger | Atau pakai charger eksternal |
| Power switch | SPDT rocker | Master kill switch |
| XT60 atau DC jack | Untuk charging input | |

### USB & Konektor
| Item | Spec | Catatan |
|---|---|---|
| **Powered USB hub** ×1 | USB 2.0, 4-port, externally powered | Pi USB tidak cukup arus untuk Kinect |
| Pigtail USB-A female → JST | Custom | Untuk Kinect data line |

### Casing
| Item | Spec | Catatan |
|---|---|---|
| 3D-printed shell | PETG atau ABS | PLA bisa melengkung kalau panas |
| Cooling vent + fan 30mm 5V | Opsional | Membantu Pi 5 di casing tertutup |
| M2.5 + M3 hardware kit | Mix | Untuk mounting Pi, screen, board |
| Pegangan grip | Foam atau TPU print | Ergonomi |

## Estimasi Biaya (USD, 2026)

| Komponen | Harga |
|---|---|
| Pi 5 8GB + cooler + SD | $90 |
| Kinect v1 + adapter | $30 (sudah punya) |
| 7" DSI touch | $80 |
| Battery pack 3S + BMS | $30 |
| Buck/boost converters | $10 |
| USB hub + cables | $15 |
| Casing + hardware | $25 |
| **Total perkiraan** | **~$280** (tanpa Kinect) |

## Power Budget

Konsumsi peak saat full operation:

| Komponen | Voltage | Current peak | Watt |
|---|---|---|---|
| Pi 5 (full load NiTE2) | 5V | 3A | 15W |
| Kinect v1 | 12V | 1.5A | 18W |
| 7" Display | 5V | 0.5A | 2.5W |
| USB hub overhead | 5V | 0.2A | 1W |
| **Total system** | | | **~37W peak** |
| **Idle** | | | ~18W |

### Battery life

3S 9000mAh = ~99Wh nominal (~80% usable = 79Wh).

- **Peak load**: 79 / 37 = **~2 jam**
- **Average** (Kinect intermittent): **~3 jam**

Kalau butuh lebih lama: pakai 4×18650 paralel per cell (3S2P) = 6 jam, atau strap powerbank USB-C PD 100W tambahan.

### Critical: Kinect 12V supply

Kinect v1 **tidak bisa** dipower dari USB Pi langsung. Harus 12V dari source terpisah.
Adapter Xbox 360-to-PC menyatukan USB data + 12V power dari adaptor wall.
Untuk portable: ganti adaptor wall dengan **boost regulator dari battery 3S**.

⚠️ Tegangan 3S Li-ion: 9.0V (cutoff) — 12.6V (full charge). Kalau di-drop ke 12V:
- Pakai **buck-boost** (SEPIC), bukan plain buck — saat battery di bawah 12V, plain buck gagal
- Atau pakai 4S battery (14.4–16.8V) + buck saja → simpler tapi lebih besar

Recommended: buck-boost module seperti **XL6019** atau **LM2577 + LM2596 combo board**.

## Wiring Diagram (text)

```
                    ┌──────────────────┐
                    │  3S Li-ion Pack  │
                    │   11.1V nominal  │
                    └────────┬─────────┘
                             │
                    ┌────────┴──────────┐
                    │  3S BMS Protection │
                    └────────┬──────────┘
                             │
                  ┌──────────┼──────────────────┐
                  │          │                  │
              [Master SW]    │                  │
                  │          │                  │
         ┌────────▼─┐  ┌─────▼──────┐    ┌──────▼──────┐
         │ Buck 5V  │  │ Buck-boost │    │  XT60 charge │
         │   5A     │  │   12V 2A   │    │     port     │
         └─────┬────┘  └─────┬──────┘    └──────────────┘
               │             │
       ┌───────┼─────┐       │
       │       │     │       │
  [Pi 5V]  [Display] [Hub5V] │
       │             │       │
   USB-A             │       │
       │      ┌──────┘       │
       │      │              │
       └──[USB Hub]───[Kinect USB data]
                              │
              [Kinect 12V jack]◄┘
```

## Mounting Strategy

```
┌─────────────────────────────────────┐
│  ┌─────┐                  ┌─────┐   │
│  │ KIN │                  │ FAN │   │  ← Kinect di depan
│  │ ECT │                  └─────┘   │     (ujung "moncong" device)
│  └─────┘                            │
│                                     │
│  ┌─────────────────────────────┐    │
│  │      7" Touch Display       │    │  ← Layar mengarah ke user
│  └─────────────────────────────┘    │
│                                     │
│  ┌────┐ ┌─────────┐  ┌──────────┐   │
│  │ Pi │ │ Battery │  │ Bucks +  │   │  ← Bottom compartment
│  │  5 │ │  Pack   │  │   BMS    │   │
│  └────┘ └─────────┘  └──────────┘   │
│       ╔═══════════════════╗         │
│       ║   Grip / Handle   ║         │  ← Ergonomi handheld
│       ╚═══════════════════╝         │
└─────────────────────────────────────┘
```

## Build Tips

1. **Test elektronik tanpa casing dulu** — bench setup, verify semua jalan
2. **Voltage check tiap rail** sebelum colok Pi/Kinect (multimeter wajib)
3. **Heat soak test** 30 menit di casing tertutup → cek thermal throttle
4. **Strain relief** semua cable — handheld banyak movement, kabel mudah lepas
5. **Centering Kinect** — tilt motor Kinect bisa dikendalikan via libfreenect, jangan glue ke posisi fixed kalau mau adjust angle dari software
