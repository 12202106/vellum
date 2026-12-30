# Vellum

**Vellum** is a standalone, native **SwiftUI + UIKit + Metal** digital painting studio for **iOS & iPadOS** (min **iOS 16.0**, built with **iPhoneOS 26.5 SDK** for native Liquid Glass chrome), packaged as an unsigned `.ipa` ready for sideloading via AltStore, SideStore, Sideloadly, TrollStore, Feather, or ESign.

> **中文简介**：Vellum 是一款原生 SwiftUI + Metal 的 iOS/iPadOS 数字绘画工作室，支持 **深色/浅色双界面**、**Procreate 同款同心圆调色盘（含浮窗分离）**、**120Hz 零阻塞 GPU 画布（三层合成缓存 + 预测墨迹 + 二次贝塞尔平滑）**、**完整图层系统（非破坏性蒙版 / 折叠图层组 / 5 大类 20 种混合模式 / 独显 / 全画布滑动调不透明度 / 图层绘图辅助）**、全功能画笔工作室、10 项实时 GPU 调整与液化变形。

## Highlights

- **Adaptive Light & Dark Interface (iOS 16–26)**:
  - Seamless **Dark / Light / System** appearance switch in Gallery toolbar and Actions → Prefs, dynamically updating panels, glass chrome, and Metal canvas backdrop
- **GPU-Accelerated Metal Canvas (120Hz Zero-Stall Pipeline)**:
  - Non-blocking command submission with **3-layer stroke composite caching** (`belowActiveTex` / `aboveActiveTex` / `preStrokeTex`), **Quadratic Bézier midpoint curve smoothing**, and transient Apple Pencil **`predictedTouches` ink**
  - Fast 1-pass GPU `128×128` thumbnail downscaling & debounced persistence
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
- **Procreate-Grade Layers, Bespoke Color Studio & Tools**:
  - **20 GPU blend modes across 5 categories** (Darken / Lighten / Contrast / Difference / Color, including **Subtract** & **Divide**), **Non-Destructive Layer Masks** (paint/erase, invert, clear, apply, delete), **Collapsible Layer Groups** (multi-select Group, Combine Down, Flatten, Ungroup), **Solo Layer** (long-press visibility), **Full-Canvas Opacity Scrub**, **Per-Layer Drawing Assist**, Alpha Lock, Clipping Mask, Reference Layer & Layer Options sheet
  - **Bespoke Color Studio** (zero stock sliders): **Concentric Circular Color Disc** (`1×`/zoomed, double-tap snap), custom gradient pill sliders, **Interactive Harmony Wheel**, Value (HSB/RGB/Hex), Palettes (30-swatch cards), **Color History**, and **Detached Floating Color Companion** + **ColorDrop** scanline flood fill with Reference Layer & Selection support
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
