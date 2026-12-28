# Vellum

**Vellum** is a standalone, native **SwiftUI + UIKit + Metal** digital painting studio for **iOS & iPadOS** (min **iOS 16.0**, built with **iPhoneOS 26.5 SDK** for native Liquid Glass chrome), packaged as an unsigned `.ipa` ready for sideloading via AltStore, SideStore, Sideloadly, TrollStore, Feather, or ESign.

> **中文简介**：Vellum 是一款原生 SwiftUI + Metal 的 iOS/iPadOS 数字绘画工作室，提供 120Hz GPU 画布、全功能画笔工作室（含实时 Metal 试画板）、10 项实时 GPU 调整与液化变形、18 种混合模式、自动魔棒选区、交互式变换与磁吸辅助线、原生文字工具、浮动参考窗口、一点/两点透视指引以及缩时回放。

## Highlights

- **GPU-Accelerated Metal Canvas (up to 120Hz ProMotion)**:
  - Premultiplied-alpha `BGRA8Unorm` layer textures with instanced procedural stamping
  - 240Hz coalesced touches + Apple Pencil force, tilt, azimuth & optional palm rejection
  - Independent last-used brush, size & opacity memory for **Paint**, **Smudge**, and **Eraser**
- **Brush Studio (10 Sections + Interactive Metal Drawing Pad)**:
  - 22 built-in brushes across 6 categories (**Sketching**, **Inking**, **Calligraphy**, **Painting**, **Airbrushing**, **Textures**)
  - Full-screen **Brush Studio**: Stroke Path, Stabilization (`StreamLine`, Motion Filtering, Pressure Smoothing), Taper, Shape (12 tips), Grain (7 patterns, Texturized/Moving, scale & contrast), Rendering (Flow, Wet Mix, Edge Darkening), Color Dynamics (HSB jitter, Secondary Color Mix, Pressure Shift), Dynamics (Speed→Size/Opacity), Apple Pencil (interactive 4-point monotone Pressure Curve + Tilt Threshold/Size/Opacity/Grain), and Properties
  - Live interactive **Metal Drawing Pad** + persistent custom/modified brushes + side-rail **Pinned Size/Opacity Memory Notches** & live proportional **Brush Size Ring**
- **Adjustments Studio (10 GPU Effects + Liquify)**:
  - **HSB**, **3-Zone Color Balance** (Shadows/Midtones/Highlights), **4-Channel Curves LUT**, **Gradient Map** (8 presets), **Gaussian Blur**, **Motion Blur**, **Sharpen**, **Noise** (Mono/RGB), **Chromatic Aberration**, **Bloom**, and **Split-View Before/After** comparison
  - Real-time GPU **Liquify** warp (`Push`, `Twirl R`, `Twirl L`, `Pinch`, `Expand`, `Reconstruct`)
- **Layers, Color, Selection & Studio Tools**:
  - **18 GPU blend modes** (`N`, `M`, `S`, `O`, `Da`, `Li`, `CD`, `CB`, `SL`, `HL`, `Di`, `Ex`, `Hu`, `Sa`, `LB`, `Ad`, `Co`, `Lu`), Alpha Lock, Clipping Mask, Reference Layer, **Select Layer Contents**, checkerboard thumbnails
  - **5-Tab Color System** (Disc, Classic, Interactive Circular **Harmony Wheel**, Value, Palettes) + **ColorDrop** scanline flood fill with Reference Layer & Selection support + long-press Color Circle to swap previous color
  - **Selection Engine**: Freehand, Rectangle, Ellipse & **Automatic Magic Wand** with Replace/Add/Remove, Tolerance, Feather, Copy to New Layer & Cut
  - **Transform Bounding Box**: 8 corner/edge handles, top rotation handle, golden center & 45° magnetic snapping guides, 2-finger direct layer pinch/rotate
  - **Native Text Tool**, draggable/resizable **Reference Companion Window** (Canvas overview / Photo eyedropper), **6-Slot Radial QuickMenu**, **1-Pt / 2-Pt Perspective & Symmetry Guides**, **Crop & Resize Canvas**, **Time-Lapse Replay** (`1×/2×/4×`), **Gallery Search & Sort**, bilingual UI (**简体中文 / English**)
  - Persistent `.vellum` project bundles (Files app sharing enabled) & PNG / Transparent PNG / JPEG / Photos export

## Gestures Cheat Sheet

| Gesture | Action |
| --- | --- |
| 2-finger pinch / pan / rotate | Zoom, pan & rotate canvas (or active layer in Transform mode) |
| Fast pinch-in | Snap canvas to fit screen & reset rotation |
| 2-finger tap | Undo |
| 3-finger tap | Redo |
| 3-finger horizontal scrub | Clear active layer |
| 3-finger swipe down | Copy & Paste menu |
| 4-finger tap | Toggle radial QuickMenu |
| Long press canvas | Live Eyedropper Loupe |
| Long press color circle | Swap current & previous color |
| Hold at end of stroke | **QuickShape** snap (Line, Circle, Ellipse, Triangle, Rectangle) |
| Drag color circle onto canvas | **ColorDrop** flood fill with adjustable threshold |

## Build & Test (Linux)

Run unit tests for `VellumCore`:

```bash
/data/home/.local/share/ipeddle/toolchains/swift-6.4.1/usr/bin/swift test --package-path /data/workspace/Vellum
```

Build and inspect the unsigned iOS `.ipa` using `ipeddle` + iPhoneOS 26.5 SDK:

```bash
PATH="/data/home/.local/bin:$PATH" /data/workspace/venv/bin/ipeddle --home /data/home/.local/share/ipeddle-26 build --clean /data/workspace/Vellum --inspect
```

The unsigned `.ipa` is written to `.build/Vellum.ipa`.

## Sideloading

Download the latest unsigned `.ipa` from [Releases](https://github.com/12202106/vellum/releases) and sign/install it with **AltStore**, **SideStore**, **Sideloadly**, **TrollStore**, **Feather**, or **ESign**.

- Requirements: **iOS / iPadOS 16.0+** (`arm64`, Metal-capable device)
- iOS 26 users automatically get native **Liquid Glass** chrome; iOS 16–18 uses translucent dark studio materials.

## License

Licensed under the **MIT + NO CLAUDE License (MITNC-1.0)** (`SPDX-License-Identifier: LicenseRef-MITNC-1.0`).  
See [LICENSE](LICENSE) for full terms.
