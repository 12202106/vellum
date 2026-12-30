#if canImport(Metal) && canImport(UIKit)
import Foundation

enum MetalShaders {
    static let source: String = #"""
#include <metal_stdlib>
using namespace metal;

// Exact 96-byte layout matching Swift `BrushStampGPU` (6 x float4).
struct BrushStampGPU {
    float4 posRadiusAngle;  // (x, y, radiusPx, rotationRad)
    float4 color;           // (r, g, b, alpha) straight RGBA
    float4 params0;         // (hardness, roundness, grainStrength, tipShapeFloat)
    float4 params1;         // (grainSeed, wetMix, prevX, prevY)
    float4 params2;         // (grainScale, grainContrast, grainPatternFloat, grainMovingFloat)
    float4 params3;         // (edgeDarkening, flow, 0, 0)
};

struct CanvasUniforms {
    float2 canvasSize;
    float2 pad0;
};

struct StampVertexOut {
    float4 position [[position]];
    float2 localUV;          // [-1, 1] inside stamp quad
    float2 canvasUV;         // [0, 1] across canvas
    float2 prevCanvasUV;     // [0, 1] for smudge offset
    float4 color;            // straight RGBA
    float4 params0;          // (hardness, roundness, grainStrength, tipShape)
    float4 params1;          // (grainSeed, wetMix, radiusPx, rotationRad)
    float4 params2;          // (grainScale, grainContrast, grainPattern, grainMoving)
    float4 params3;          // (edgeDarkening, flow, 0, 0)
    float selectionEnabled;
};

struct CompositeUniforms {
    float opacity;
    int blendMode;
    int hasClipMask;
    int hasLayerMask;
};

struct DisplayUniforms {
    float2 viewportSize;
    float2 canvasSize;
    float2 panOffset;        // in viewport pixels relative to center
    float zoomScale;         // viewport pixels per canvas pixel
    float rotationRad;
    float timeSec;
    int showSelection;
    int guideEnabled;
    int guideType;
    float guideGridSize;
    int guideRadialSegments;
    float guideOpacity;
    float guideLineThickness;
    float4 guideColor;
    float4 bgColor;
    int bgVisible;
    int isPreviewTransform;
    float2 vp1;              // normalized [0,1] vanishing point 1
    float2 vp2;              // normalized [0,1] vanishing point 2
    float2 pad1;
    float4 backdropColor;
};

struct AdjustmentColorUniforms {
    float4 hsbInvert;        // (hueShift, saturation, brightness, invertFloat)
    float4 shadows;          // (r, g, b, 0)
    float4 midtones;         // (r, g, b, 0)
    float4 highlights;       // (r, g, b, 0)
    float4 curvesGradSplit;  // (hasCurves, gradientIntensity, splitX, 0)
};

struct AdjustmentFXUniforms {
    float4 motionBlur;       // (radius, angleRad, texelW, texelH)
    float4 sharpenNoise;     // (sharpenAmt, noiseIntensity, noiseScale, noiseMono)
    float4 chromaBloom;      // (chromaticShift, bloomThreshold, bloomIntensity, bloomRadius)
    float4 flags;            // (splitX, 0, 0, 0)
};

struct LiquifyUniforms {
    float4 canvasPrev;       // (canvasW, canvasH, prevX, prevY)
    float4 curParams;        // (curX, curY, radiusPx, modeFloat)
    float4 strengths;        // (pressure, distortion, 0, 0)
};

struct AdjustmentUniforms {
    float hueShift;          // [-0.5, 0.5] turns
    float saturation;        // [0, 2]
    float brightness;        // [-1, 1]
    int invert;
    float3 rgbBalance;       // [-0.5, 0.5]
    float blurRadius;
    float2 texelSize;
    float2 pad0;
};

struct TransformUniforms {
    float2 canvasSize;
    float2 translate;
    float2 scale;
    float rotationRad;
    float flipX;
    float flipY;
    float pad0;
    float2 pad1;
};

// MARK: - Procedural Noise Helpers

static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i + float2(0.0, 0.0));
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float fbm2(float2 p) {
    float v = 0.0;
    float amp = 0.55;
    for (int i = 0; i < 3; i++) {
        v += amp * valueNoise(p);
        p *= 2.07;
        amp *= 0.45;
    }
    return v;
}

// Evaluate procedural grain mask in [0, 1] for explicit patterns 1...6.
static float evaluateGrainPattern(
    float2 localUV,
    float2 canvasUV,
    int pattern,
    float scale,
    float contrast,
    float moving,
    float seed
) {
    float sc = max(0.25, scale);
    float2 coord = (moving > 0.5)
        ? (localUV * 3.5 * sc + float2(seed * 0.05, seed * 0.031))
        : (canvasUV * 180.0 * sc);

    float v = 1.0;
    if (pattern == 1) {
        // Paper Tooth
        float n = fbm2(coord * 1.45);
        float fine = hash21(floor(coord * 4.5));
        v = mix(n, fine, 0.30);
    } else if (pattern == 2) {
        // Canvas Weave
        float wx = sin(coord.x * 3.14159 * 1.6) * 0.5 + 0.5;
        float wy = sin(coord.y * 3.14159 * 1.6) * 0.5 + 0.5;
        float warp = valueNoise(coord * 0.5);
        v = mix(max(wx, wy * 0.85), min(wx, wy), 0.35) * 0.85 + warp * 0.15;
    } else if (pattern == 3) {
        // Fine Noise
        v = mix(valueNoise(coord * 3.2), hash21(floor(coord * 6.0)), 0.55);
    } else if (pattern == 4) {
        // Stipple dots
        float2 cell = floor(coord * 1.35);
        float2 f = fract(coord * 1.35) - 0.5;
        float jitterX = (hash21(cell + float2(1.7, 9.2)) - 0.5) * 0.45;
        float jitterY = (hash21(cell + float2(8.3, 2.8)) - 0.5) * 0.45;
        float r = mix(0.18, 0.40, hash21(cell + float2(4.1, 3.3)));
        float d = length(f - float2(jitterX, jitterY));
        v = 1.0 - smoothstep(r * 0.65, r, d);
    } else if (pattern == 5) {
        // Watercolor Fiber
        float f1 = fbm2(coord * float2(0.85, 2.1));
        float f2 = fbm2(coord * float2(2.2, 0.75) + float2(7.3, 1.9));
        v = smoothstep(0.22, 0.82, f1 * 0.55 + f2 * 0.45);
    } else if (pattern == 6) {
        // Crosshatch
        float l1 = abs(fract((coord.x + coord.y) * 0.55) - 0.5);
        float l2 = abs(fract((coord.x - coord.y) * 0.55 + 0.25) - 0.5);
        float wobble = (valueNoise(coord * 0.8) - 0.5) * 0.08;
        float h1 = 1.0 - smoothstep(0.06, 0.16, l1 + wobble);
        float h2 = 1.0 - smoothstep(0.08, 0.18, l2 - wobble);
        v = clamp(1.0 - max(h1, h2 * 0.85) * 0.82, 0.0, 1.0);
    }
    return clamp((v - 0.5) * max(0.2, contrast) + 0.5, 0.0, 1.0);
}

// Compute procedural brush tip alpha in [0, 1]
static float evaluateBrushTip(
    float2 localUV,
    float2 canvasUV,
    float4 params0,
    float4 params1,
    float4 params2,
    float4 params3
) {
    float hardness = clamp(params0.x, 0.0, 1.0);
    float roundness = clamp(params0.y, 0.15, 1.0);
    float grain = clamp(params0.z, 0.0, 1.0);
    int tip = int(round(params0.w));
    float seed = params1.x;
    float grainScale = max(0.25, params2.x);
    float grainContrast = max(0.2, params2.y);
    int grainPattern = int(round(params2.z));
    float grainMoving = params2.w;
    float edgeDarkening = clamp(params3.x, 0.0, 1.0);

    // Apply elliptical roundness scaling along Y axis
    float2 p = float2(localUV.x, localUV.y / max(0.15, roundness));
    float dist = length(p);

    // Base soft-to-hard radial mask
    float innerEdge = mix(0.05, 0.96, hardness);
    float baseAlpha = 1.0 - smoothstep(innerEdge, 1.0, dist);
    float tipAlpha = baseAlpha;

    if (tip == 0 || tip == 4) {
        // Round / Ink Taper
        tipAlpha = baseAlpha;
    } else if (tip == 1) {
        // Soft Airbrush: gaussian-like smooth falloff
        if (dist >= 1.0) return 0.0;
        float g = exp(-dist * dist * mix(4.2, 1.6, hardness));
        float edge = 1.0 - smoothstep(0.75, 1.0, dist);
        tipAlpha = clamp(g * edge, 0.0, 1.0);
    } else if (tip == 2) {
        // Calligraphy oval
        float2 cp = float2(localUV.x, localUV.y / max(0.18, roundness));
        float cd = length(cp);
        tipAlpha = 1.0 - smoothstep(0.84, 1.0, cd);
    } else if (tip == 3) {
        // Pencil grain (default auto paper tooth)
        if (grainPattern == 0) {
            float n = fbm2(canvasUV * 260.0 * grainScale + float2(seed * 0.03, seed * 0.017));
            float fine = hash21(floor(canvasUV * 900.0 * grainScale) + seed * 0.1);
            float tooth = mix(n, fine, 0.35);
            float mask = clamp((smoothstep(0.22, 0.82, tooth) - 0.5) * grainContrast + 0.5, 0.0, 1.0);
            tipAlpha = baseAlpha * mix(1.0, mask, grain);
        } else {
            tipAlpha = baseAlpha;
        }
    } else if (tip == 5) {
        // Flat Bristle (directional streaks)
        float streaks = valueNoise(float2(localUV.x * 2.5 + seed * 0.05, localUV.y * 22.0 / max(0.25, roundness)));
        float bristle = mix(1.0, smoothstep(0.18, 0.78, streaks), 0.35 + grain * 0.65);
        float rectDist = max(abs(localUV.x), abs(localUV.y / max(0.22, roundness)));
        float boxMask = 1.0 - smoothstep(0.78, 1.0, rectDist);
        tipAlpha = boxMask * bristle;
    } else if (tip == 6) {
        // Watercolor bloom (darker pigment ring near edge)
        float n = fbm2(localUV * 3.8 + float2(seed * 0.02, seed * 0.031));
        float wobbleDist = dist + (n - 0.5) * 0.24 * grain;
        float fillMask = 1.0 - smoothstep(0.62, 0.98, wobbleDist);
        float edgeRing = smoothstep(0.45, 0.86, wobbleDist) * (1.0 - smoothstep(0.86, 1.0, wobbleDist));
        tipAlpha = clamp(fillMask * (0.58 + edgeRing * 0.85), 0.0, 1.0);
    } else if (tip == 7) {
        // Splatter droplets
        float total = 0.0;
        for (int i = 0; i < 6; i++) {
            float fi = float(i);
            float h1 = hash21(float2(seed + fi * 13.7, fi * 7.1));
            float h2 = hash21(float2(fi * 19.3, seed + fi * 5.9));
            float h3 = hash21(float2(seed * 0.3 + fi, 3.7));
            float2 c = (float2(h1, h2) - 0.5) * 1.45;
            float r = mix(0.08, 0.28, h3);
            float dd = length(localUV - c);
            total = max(total, 1.0 - smoothstep(r * 0.55, r, dd));
        }
        tipAlpha = total;
    } else if (tip == 8) {
        // Halftone screen dots in canvas space
        float2 grid = fract(canvasUV * 160.0 * grainScale) - 0.5;
        float dotDist = length(grid);
        float dotRadius = mix(0.18, 0.42, clamp(1.0 - dist * 0.5, 0.0, 1.0));
        float dotMask = 1.0 - smoothstep(dotRadius - 0.08, dotRadius, dotDist);
        tipAlpha = baseAlpha * mix(1.0, dotMask, max(0.3, grain));
    } else if (tip == 9) {
        // Charcoal / Chalk rough tooth
        if (grainPattern == 0) {
            float n1 = fbm2(canvasUV * 190.0 * grainScale + float2(seed * 0.07, seed * 0.03));
            float n2 = fbm2(localUV * 5.5 + float2(seed * 0.11));
            float rough = clamp((smoothstep(0.28, 0.78, n1 * 0.65 + n2 * 0.35) - 0.5) * grainContrast + 0.5, 0.0, 1.0);
            tipAlpha = baseAlpha * mix(1.0, rough, max(0.35, grain));
        } else {
            tipAlpha = baseAlpha;
        }
    } else if (tip == 10) {
        // Chisel marker (rounded rotated rectangle)
        float2 q = abs(float2(localUV.x, localUV.y / max(0.22, roundness))) - float2(0.75, 0.62);
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.18;
        float mask = 1.0 - smoothstep(-0.08, 0.04, d);
        float fiber = mix(1.0, valueNoise(float2(localUV.x * 3.0, localUV.y * 30.0)), grain * 0.35);
        tipAlpha = mask * fiber;
    } else if (tip == 11) {
        // Starlight 4-point sparkle + soft bokeh core
        float ax = abs(localUV.x);
        float ay = abs(localUV.y);
        float spikeX = exp(-ay * 10.0) * (1.0 - smoothstep(0.0, 1.0, ax));
        float spikeY = exp(-ax * 10.0) * (1.0 - smoothstep(0.0, 1.0, ay));
        float core = exp(-dist * dist * 5.0);
        tipAlpha = clamp(max(core, max(spikeX, spikeY) * 0.9), 0.0, 1.0);
    }

    // Apply explicit procedural grain pattern when user selected one (1...6)
    if (grainPattern >= 1 && grain > 0.005) {
        float gMask = evaluateGrainPattern(localUV, canvasUV, grainPattern, grainScale, grainContrast, grainMoving, seed);
        tipAlpha *= mix(1.0, gMask, grain);
    }

    // Optional watercolor/marker pigment rim edge darkening boost
    if (edgeDarkening > 0.005 && dist > 0.35 && dist < 1.0) {
        float rim = smoothstep(0.42, 0.85, dist) * (1.0 - smoothstep(0.85, 1.0, dist));
        tipAlpha = clamp(tipAlpha * (1.0 - edgeDarkening * 0.32 + rim * edgeDarkening * 0.95), 0.0, 1.0);
    }

    return tipAlpha;
}

// MARK: - Brush Stamp Vertex & Fragment Shaders

vertex StampVertexOut brushStampVertex(
    uint vertexID [[vertex_id]],
    uint instanceID [[instance_id]],
    const device BrushStampGPU *stamps [[buffer(0)]],
    constant float2 &canvasSize [[buffer(1)]],
    constant float &selectionEnabled [[buffer(2)]]
) {
    // Two triangles forming quad in [-1, 1]
    constexpr float2 corners[6] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2(-1.0,  1.0),
        float2( 1.0, -1.0),
        float2( 1.0,  1.0)
    };

    BrushStampGPU st = stamps[instanceID];
    float2 centerPx = st.posRadiusAngle.xy;
    float radiusPx = max(0.75, st.posRadiusAngle.z);
    float rot = st.posRadiusAngle.w;

    float2 local = corners[vertexID];
    float c = cos(rot);
    float s = sin(rot);
    float2 rotated = float2(local.x * c - local.y * s, local.x * s + local.y * c);
    float2 posPx = centerPx + rotated * radiusPx;

    float2 uv = posPx / max(canvasSize, float2(1.0));
    float2 prevPosPx = st.params1.zw + rotated * radiusPx;
    float2 prevUV = prevPosPx / max(canvasSize, float2(1.0));

    // Convert canvas pixel coordinates (top-left origin) to Metal NDC (-1..1, y-up)
    float2 ndc = float2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);

    StampVertexOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.localUV = local;
    out.canvasUV = uv;
    out.prevCanvasUV = prevUV;
    out.color = st.color;
    out.params0 = st.params0;
    out.params1 = float4(st.params1.x, st.params1.y, radiusPx, rot);
    out.params2 = st.params2;
    out.params3 = st.params3;
    out.selectionEnabled = selectionEnabled;
    return out;
}

fragment float4 brushStampFragment(
    StampVertexOut in [[stage_in]],
    texture2d<float, access::sample> selectionTex [[texture(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float tipAlpha = evaluateBrushTip(in.localUV, in.canvasUV, in.params0, in.params1, in.params2, in.params3);
    if (tipAlpha <= 0.002) discard_fragment();

    float selMask = 1.0;
    if (in.selectionEnabled > 0.5) {
        selMask = selectionTex.sample(s, in.canvasUV).r;
        if (selMask <= 0.002) discard_fragment();
    }

    float a = clamp(in.color.a * tipAlpha * selMask, 0.0, 1.0);
    // Premultiplied alpha output
    return float4(in.color.rgb * a, a);
}

fragment float4 eraserStampFragment(
    StampVertexOut in [[stage_in]],
    texture2d<float, access::sample> selectionTex [[texture(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float tipAlpha = evaluateBrushTip(in.localUV, in.canvasUV, in.params0, in.params1, in.params2, in.params3);
    if (tipAlpha <= 0.002) discard_fragment();

    float selMask = 1.0;
    if (in.selectionEnabled > 0.5) {
        selMask = selectionTex.sample(s, in.canvasUV).r;
        if (selMask <= 0.002) discard_fragment();
    }

    float a = clamp(in.color.a * tipAlpha * selMask, 0.0, 1.0);
    // Used with dst = dst * (1 - src.a)
    return float4(0.0, 0.0, 0.0, a);
}

fragment float4 smudgeStampFragment(
    StampVertexOut in [[stage_in]],
    texture2d<float, access::sample> selectionTex [[texture(0)]],
    texture2d<float, access::sample> scratchLayerTex [[texture(1)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float tipAlpha = evaluateBrushTip(in.localUV, in.canvasUV, in.params0, in.params1, in.params2, in.params3);
    if (tipAlpha <= 0.002) discard_fragment();

    float selMask = 1.0;
    if (in.selectionEnabled > 0.5) {
        selMask = selectionTex.sample(s, in.canvasUV).r;
        if (selMask <= 0.002) discard_fragment();
    }

    // Pull color from the previous stamp position (smear effect)
    float2 deltaUV = in.canvasUV - in.prevCanvasUV;
    float2 sampleUV = clamp(in.canvasUV - deltaUV * 1.15, float2(0.0), float2(1.0));
    float4 pulled = scratchLayerTex.sample(s, sampleUV);

    float wetMix = clamp(in.params1.y, 0.05, 1.0);
    float strength = clamp(tipAlpha * in.color.a * wetMix * 0.72 * selMask, 0.0, 1.0);

    // Output premultiplied blend source
    return pulled * strength;
}

fragment float4 maskStampFragment(
    StampVertexOut in [[stage_in]],
    texture2d<float, access::sample> selectionTex [[texture(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float tipAlpha = evaluateBrushTip(in.localUV, in.canvasUV, in.params0, in.params1, in.params2, in.params3);
    if (tipAlpha <= 0.002) discard_fragment();

    float selMask = 1.0;
    if (in.selectionEnabled > 0.5) {
        selMask = selectionTex.sample(s, in.canvasUV).r;
        if (selMask <= 0.002) discard_fragment();
    }

    float lum = clamp(dot(in.color.rgb, float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
    float a = clamp(in.color.a * tipAlpha * selMask, 0.0, 1.0);
    // Mask texture is opaque grayscale RGB (black hides layer, white reveals layer).
    return float4(float3(lum) * a, a);
}

fragment float4 downscaleThumbnailFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> srcTex [[texture(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    return srcTex.sample(s, in.uv);
}

// MARK: - Fullscreen Quad Vertex Shader

struct FullscreenVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenVertexOut fullscreenVertex(uint vertexID [[vertex_id]]) {
    constexpr float2 positions[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    float2 p = positions[vertexID];
    FullscreenVertexOut out;
    out.position = float4(p, 0.0, 1.0);
    out.uv = float2((p.x + 1.0) * 0.5, 1.0 - (p.y + 1.0) * 0.5);
    return out;
}

// MARK: - Layer Compositor (14 Blend Modes + Clipping Mask)

static float3 rgbToHsb(float3 c) {
    float4 K = float4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    float4 p = mix(float4(c.bg, K.wz), float4(c.gb, K.xy), step(c.b, c.g));
    float4 q = mix(float4(p.xyw, c.r), float4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-5;
    return float3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

static float3 hsbToRgb(float3 c) {
    float4 K = float4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

static float blendOverlayCh(float s, float d) {
    return d < 0.5 ? (2.0 * s * d) : (1.0 - 2.0 * (1.0 - s) * (1.0 - d));
}

static float blendSoftLightCh(float s, float d) {
    if (s <= 0.5) {
        return d - (1.0 - 2.0 * s) * d * (1.0 - d);
    } else {
        float g = (d <= 0.25) ? (((16.0 * d - 12.0) * d + 4.0) * d) : sqrt(max(0.0, d));
        return d + (2.0 * s - 1.0) * (g - d);
    }
}

static float3 applyBlendMode(float3 s, float3 d, int mode) {
    switch (mode) {
        case 0: // Normal
            return s;
        case 1: // Multiply
            return s * d;
        case 2: // Screen
            return 1.0 - (1.0 - s) * (1.0 - d);
        case 3: // Overlay
            return float3(blendOverlayCh(s.r, d.r), blendOverlayCh(s.g, d.g), blendOverlayCh(s.b, d.b));
        case 4: // Darken
            return min(s, d);
        case 5: // Lighten
            return max(s, d);
        case 6: // Color Dodge
            return float3(
                s.r >= 0.999 ? 1.0 : min(1.0, d.r / max(1e-4, 1.0 - s.r)),
                s.g >= 0.999 ? 1.0 : min(1.0, d.g / max(1e-4, 1.0 - s.g)),
                s.b >= 0.999 ? 1.0 : min(1.0, d.b / max(1e-4, 1.0 - s.b))
            );
        case 7: // Color Burn
            return float3(
                s.r <= 0.001 ? 0.0 : 1.0 - min(1.0, (1.0 - d.r) / max(1e-4, s.r)),
                s.g <= 0.001 ? 0.0 : 1.0 - min(1.0, (1.0 - d.g) / max(1e-4, s.g)),
                s.b <= 0.001 ? 0.0 : 1.0 - min(1.0, (1.0 - d.b) / max(1e-4, s.b))
            );
        case 8: // Soft Light
            return float3(blendSoftLightCh(s.r, d.r), blendSoftLightCh(s.g, d.g), blendSoftLightCh(s.b, d.b));
        case 9: // Hard Light
            return float3(blendOverlayCh(d.r, s.r), blendOverlayCh(d.g, s.g), blendOverlayCh(d.b, s.b));
        case 10: // Difference
            return abs(d - s);
        case 11: // Exclusion
            return d + s - 2.0 * d * s;
        case 12: { // Hue
            float3 sh = rgbToHsb(s);
            float3 dh = rgbToHsb(d);
            return hsbToRgb(float3(sh.x, dh.y, dh.z));
        }
        case 13: { // Saturation
            float3 sh = rgbToHsb(s);
            float3 dh = rgbToHsb(d);
            return hsbToRgb(float3(dh.x, sh.y, dh.z));
        }
        case 14: // Linear Burn
            return max(float3(0.0), d + s - 1.0);
        case 15: // Linear Dodge (Add)
            return min(float3(1.0), d + s);
        case 16: { // Color
            float3 sh = rgbToHsb(s);
            float dLum = dot(d, float3(0.2126, 0.7152, 0.0722));
            return hsbToRgb(float3(sh.x, sh.y, clamp(dLum + 0.15, 0.0, 1.0)));
        }
        case 17: { // Luminosity
            float sLum = dot(s, float3(0.2126, 0.7152, 0.0722));
            float3 dh = rgbToHsb(d);
            return hsbToRgb(float3(dh.x, dh.y, clamp(sLum, 0.0, 1.0)));
        }
        case 18: // Subtract
            return max(float3(0.0), d - s);
        case 19: // Divide
            return float3(
                s.r <= 0.001 ? 1.0 : min(1.0, d.r / s.r),
                s.g <= 0.001 ? 1.0 : min(1.0, d.g / s.g),
                s.b <= 0.001 ? 1.0 : min(1.0, d.b / s.b)
            );
        default:
            return s;
    }
}

fragment float4 layerCompositeFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> baseTex [[texture(0)]],
    texture2d<float, access::sample> topTex [[texture(1)]],
    texture2d<float, access::sample> clipMaskTex [[texture(2)]],
    texture2d<float, access::sample> layerMaskTex [[texture(3)]],
    constant CompositeUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 dstP = baseTex.sample(s, in.uv);
    float4 topP = topTex.sample(s, in.uv);

    float clipA = 1.0;
    if (u.hasClipMask != 0) {
        clipA = clipMaskTex.sample(s, in.uv).a;
    }
    float maskA = 1.0;
    if (u.hasLayerMask != 0) {
        maskA = layerMaskTex.sample(s, in.uv).r;
    }

    float sa = clamp(topP.a * u.opacity * clipA * maskA, 0.0, 1.0);
    if (sa <= 1e-5) return dstP;

    float da = clamp(dstP.a, 0.0, 1.0);
    float3 srcRGB = topP.a > 1e-5 ? clamp(topP.rgb / topP.a, 0.0, 1.0) : float3(0.0);
    float3 dstRGB = da > 1e-5 ? clamp(dstP.rgb / da, 0.0, 1.0) : float3(0.0);

    float3 blended = applyBlendMode(srcRGB, dstRGB, u.blendMode);
    float outA = sa + da * (1.0 - sa);
    float3 outPreRGB = srcRGB * sa * (1.0 - da) + dstRGB * da * (1.0 - sa) + blended * sa * da;
    return float4(outPreRGB, outA);
}

// MARK: - Viewport Display Shader (Checkerboard, Guides, Marching Ants)

fragment float4 canvasDisplayFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> compositeTex [[texture(0)]],
    texture2d<float, access::sample> selectionTex [[texture(1)]],
    constant DisplayUniforms &u [[buffer(0)]]
) {
    // Map viewport pixel coordinate to canvas pixel coordinate via inverse pan/zoom/rotate
    float2 vpPx = in.uv * u.viewportSize;
    float2 rel = vpPx - u.viewportSize * 0.5 - u.panOffset;
    float cr = cos(-u.rotationRad);
    float sr = sin(-u.rotationRad);
    float2 unrot = float2(rel.x * cr - rel.y * sr, rel.x * sr + rel.y * cr);
    float2 canvasPx = (unrot / max(0.01, u.zoomScale)) + u.canvasSize * 0.5;
    float2 cUV = canvasPx / max(u.canvasSize, float2(1.0));

    // Adaptive studio backdrop (Light or Dark interface)
    float3 backdrop = u.backdropColor.rgb;

    // Subtle drop shadow around canvas edge
    float2 outside = max(float2(0.0), max(-canvasPx, canvasPx - u.canvasSize)) * u.zoomScale;
    float distOutside = length(outside);
    if (cUV.x < 0.0 || cUV.x > 1.0 || cUV.y < 0.0 || cUV.y > 1.0) {
        float shadow = exp(-distOutside * 0.055) * 0.52;
        return float4(backdrop * (1.0 - shadow), 1.0);
    }

    // Transparency checkerboard
    float checkerSize = max(8.0, 20.0 / max(0.4, sqrt(u.zoomScale)));
    float2 cell = floor(canvasPx / checkerSize);
    float parity = fmod(cell.x + cell.y, 2.0);
    float3 checker = parity < 0.5 ? float3(0.84) : float3(0.68);

    // Switch to crisp nearest-neighbor pixel preview when zoomed past 600%
    constexpr sampler linearSamp(filter::linear, address::clamp_to_edge);
    constexpr sampler nearestSamp(filter::nearest, address::clamp_to_edge);
    float4 comp = u.zoomScale > 6.0
        ? compositeTex.sample(nearestSamp, cUV)
        : compositeTex.sample(linearSamp, cUV);

    float3 canvasRGB = checker;
    if (u.bgVisible != 0) {
        canvasRGB = mix(checker, u.bgColor.rgb, u.bgColor.a);
    }
    canvasRGB = comp.rgb + canvasRGB * (1.0 - comp.a);

    // Pixel grid overlay at very high zoom (>10x)
    if (u.zoomScale > 10.0) {
        float2 f = abs(fract(canvasPx) - 0.5);
        float gridLine = step(0.46, max(f.x, f.y));
        canvasRGB = mix(canvasRGB, float3(0.5), gridLine * 0.22);
    }

    // Anti-aliased Drawing Guides & Symmetry / Perspective Axes
    if (u.guideEnabled != 0 && u.guideType != 0) {
        float linePx = max(1.0, (1.35 * max(0.5, u.guideLineThickness)) / max(0.05, u.zoomScale));
        float gAlpha = 0.0;
        float2 center = u.canvasSize * 0.5;

        if (u.guideType == 1) {
            // 2D Grid
            float gs = max(16.0, u.guideGridSize);
            float2 d = abs(fmod(canvasPx + gs * 0.5, gs) - gs * 0.5);
            gAlpha = 1.0 - smoothstep(0.0, linePx, min(d.x, d.y));
        } else if (u.guideType == 2) {
            // Isometric 30/150 deg + vertical
            float gs = max(16.0, u.guideGridSize);
            float dv = abs(fmod(canvasPx.x + gs * 0.5, gs) - gs * 0.5);
            float d1 = abs(fmod((canvasPx.x * 0.5 + canvasPx.y * 0.866025) + gs * 0.5, gs) - gs * 0.5);
            float d2 = abs(fmod((-canvasPx.x * 0.5 + canvasPx.y * 0.866025) + gs * 0.5, gs) - gs * 0.5);
            gAlpha = 1.0 - smoothstep(0.0, linePx, min(dv, min(d1, d2)));
        } else if (u.guideType == 3) {
            // Vertical center axis (Left <-> Right horizontal symmetry)
            float dx = abs(canvasPx.x - center.x);
            gAlpha = 1.0 - smoothstep(0.0, linePx * 1.4, dx);
        } else if (u.guideType == 4) {
            // Horizontal center axis (Top <-> Bottom vertical symmetry)
            float dy = abs(canvasPx.y - center.y);
            gAlpha = 1.0 - smoothstep(0.0, linePx * 1.4, dy);
        } else if (u.guideType == 5) {
            // Quadrant symmetry
            float d = min(abs(canvasPx.x - center.x), abs(canvasPx.y - center.y));
            gAlpha = 1.0 - smoothstep(0.0, linePx * 1.4, d);
        } else if (u.guideType == 6) {
            // Radial symmetry axes
            int segs = max(3, min(16, u.guideRadialSegments));
            float2 d = canvasPx - center;
            float r = length(d);
            float ang = atan2(d.y, d.x);
            float sector = (2.0 * 3.14159265) / float(segs);
            float modAng = abs(fmod(ang + 6.2831853 + sector * 0.5, sector) - sector * 0.5);
            float distToAxis = r * sin(modAng);
            gAlpha = 1.0 - smoothstep(0.0, linePx * 1.35, distToAxis);
        } else if (u.guideType == 7 || u.guideType == 8) {
            // 1-Point / 2-Point Perspective rays + horizon line + vanishing point markers
            float2 vpA = u.vp1 * u.canvasSize;
            float dHoriz = abs(canvasPx.y - vpA.y);
            float aHoriz = 1.0 - smoothstep(0.0, linePx * 1.3, dHoriz);

            float2 dA = canvasPx - vpA;
            float rA = length(dA);
            float angA = atan2(dA.y, dA.x);
            float sec = 3.14159265 / 10.0;
            float mA = abs(fmod(angA + 6.2831853 + sec * 0.5, sec) - sec * 0.5);
            float rayA = 1.0 - smoothstep(0.0, linePx, rA * sin(mA));
            float dotA = 1.0 - smoothstep(linePx * 3.0, linePx * 4.5, rA);
            gAlpha = max(aHoriz, max(rayA * 0.72, dotA));

            if (u.guideType == 8) {
                float2 vpB = float2(u.vp2.x * u.canvasSize.x, vpA.y);
                float2 dB = canvasPx - vpB;
                float rB = length(dB);
                float angB = atan2(dB.y, dB.x);
                float mB = abs(fmod(angB + 6.2831853 + sec * 0.5, sec) - sec * 0.5);
                float rayB = 1.0 - smoothstep(0.0, linePx, rB * sin(mB));
                float dotB = 1.0 - smoothstep(linePx * 3.0, linePx * 4.5, rB);
                gAlpha = max(gAlpha, max(rayB * 0.72, dotB));
            }
        }
        canvasRGB = mix(canvasRGB, u.guideColor.rgb, clamp(gAlpha * u.guideOpacity, 0.0, 0.92));
    }

    // Animated marching-ants selection border
    if (u.showSelection != 0) {
        float2 pxStep = float2(max(1.0, 1.5 / max(0.05, u.zoomScale))) / max(u.canvasSize, float2(1.0));
        float mC = selectionTex.sample(linearSamp, cUV).r;
        float mL = selectionTex.sample(linearSamp, cUV - float2(pxStep.x, 0.0)).r;
        float mR = selectionTex.sample(linearSamp, cUV + float2(pxStep.x, 0.0)).r;
        float mU = selectionTex.sample(linearSamp, cUV - float2(0.0, pxStep.y)).r;
        float mD = selectionTex.sample(linearSamp, cUV + float2(0.0, pxStep.y)).r;
        float edge = max(max(abs(mC - mL), abs(mC - mR)), max(abs(mC - mU), abs(mC - mD)));

        // Subtle animated diagonal stripe tint outside selection (Procreate mask feel)
        if (mC < 0.5) {
            float stripe = sin((vpPx.x + vpPx.y) * 0.35 + u.timeSec * 3.0) * 0.5 + 0.5;
            canvasRGB = mix(canvasRGB, float3(0.05, 0.08, 0.14), 0.16 + stripe * 0.06);
        }
        if (edge > 0.25) {
            float dash = step(0.5, fract((vpPx.x + vpPx.y) * 0.08 - u.timeSec * 1.4));
            float3 antColor = dash > 0.5 ? float3(1.0) : float3(0.05, 0.48, 1.0);
            canvasRGB = mix(canvasRGB, antColor, 0.92);
        }
    }

    return float4(canvasRGB, 1.0);
}

// MARK: - Adjustments Shaders (HSB, Balance, Invert, Separable Blur)

fragment float4 adjustmentHSBFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> srcTex [[texture(0)]],
    constant AdjustmentUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 p = srcTex.sample(s, in.uv);
    if (p.a <= 1e-5) return p;

    float3 rgb = clamp(p.rgb / p.a, 0.0, 1.0);
    float3 hsb = rgbToHsb(rgb);
    hsb.x = fract(hsb.x + u.hueShift + 1.0);
    hsb.y = clamp(hsb.y * u.saturation, 0.0, 1.0);
    hsb.z = clamp(hsb.z + u.brightness, 0.0, 1.0);
    rgb = hsbToRgb(hsb);

    rgb = clamp(rgb + u.rgbBalance, 0.0, 1.0);
    if (u.invert != 0) {
        rgb = 1.0 - rgb;
    }
    return float4(rgb * p.a, p.a);
}

fragment float4 adjustmentBlurHFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> srcTex [[texture(0)]],
    constant AdjustmentUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float r = max(0.0, u.blurRadius);
    if (r < 0.05) return srcTex.sample(s, in.uv);

    float4 sum = float4(0.0);
    float weightSum = 0.0;
    float sigma = max(0.5, r * 0.45);
    int taps = 8;
    for (int i = -taps; i <= taps; i++) {
        float offsetPx = (float(i) / float(taps)) * r;
        float w = exp(-(offsetPx * offsetPx) / (2.0 * sigma * sigma));
        sum += srcTex.sample(s, in.uv + float2(offsetPx * u.texelSize.x, 0.0)) * w;
        weightSum += w;
    }
    return sum / max(1e-5, weightSum);
}

fragment float4 adjustmentBlurVFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> srcTex [[texture(0)]],
    constant AdjustmentUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float r = max(0.0, u.blurRadius);
    if (r < 0.05) return srcTex.sample(s, in.uv);

    float4 sum = float4(0.0);
    float weightSum = 0.0;
    float sigma = max(0.5, r * 0.45);
    int taps = 8;
    for (int i = -taps; i <= taps; i++) {
        float offsetPx = (float(i) / float(taps)) * r;
        float w = exp(-(offsetPx * offsetPx) / (2.0 * sigma * sigma));
        sum += srcTex.sample(s, in.uv + float2(0.0, offsetPx * u.texelSize.y)) * w;
        weightSum += w;
    }
    return sum / max(1e-5, weightSum);
}

// MARK: - Live Layer Transform Shader

fragment float4 transformLayerFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> srcTex [[texture(0)]],
    constant TransformUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    float2 center = u.canvasSize * 0.5;
    float2 dstPx = in.uv * u.canvasSize;
    float2 p = dstPx - center - u.translate;

    float c = cos(-u.rotationRad);
    float si = sin(-u.rotationRad);
    float2 rot = float2(p.x * c - p.y * si, p.x * si + p.y * c);

    float2 scaled = float2(
        rot.x / max(0.02, u.scale.x),
        rot.y / max(0.02, u.scale.y)
    );
    scaled.x *= u.flipX;
    scaled.y *= u.flipY;

    float2 srcUV = (scaled + center) / max(u.canvasSize, float2(1.0));
    if (srcUV.x < 0.0 || srcUV.x > 1.0 || srcUV.y < 0.0 || srcUV.y > 1.0) {
        return float4(0.0);
    }
    return srcTex.sample(s, srcUV);
}

// MARK: - Advanced Adjustments (Color Balance, Curves LUT, Gradient Map, Split View)

fragment float4 adjustmentColorPipelineFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::sample> curvesLUT [[texture(1)]],
    texture2d<float, access::sample> gradientLUT [[texture(2)]],
    constant AdjustmentColorUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 p = srcTex.sample(s, in.uv);

    float splitX = u.curvesGradSplit.z;
    if (splitX < 0.995 && in.uv.x > splitX) {
        return p;
    }
    if (p.a <= 1e-5) return p;

    float3 rgb = clamp(p.rgb / p.a, 0.0, 1.0);

    // 1. HSB
    float3 hsb = rgbToHsb(rgb);
    hsb.x = fract(hsb.x + u.hsbInvert.x + 1.0);
    hsb.y = clamp(hsb.y * u.hsbInvert.y, 0.0, 1.0);
    hsb.z = clamp(hsb.z + u.hsbInvert.z, 0.0, 1.0);
    rgb = hsbToRgb(hsb);

    // 2. 3-Zone Color Balance (Shadows / Midtones / Highlights)
    float lum = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    float wS = clamp(1.0 - lum * 2.0, 0.0, 1.0);
    float wH = clamp((lum - 0.5) * 2.0, 0.0, 1.0);
    float wM = clamp(1.0 - abs(lum - 0.5) * 2.0, 0.0, 1.0);
    rgb = clamp(rgb + u.shadows.rgb * wS + u.midtones.rgb * wM + u.highlights.rgb * wH, 0.0, 1.0);

    // 3. Curves 256×1 LUT
    if (u.curvesGradSplit.x > 0.5) {
        float cr = curvesLUT.sample(s, float2(rgb.r, 0.5)).r;
        float cg = curvesLUT.sample(s, float2(rgb.g, 0.5)).g;
        float cb = curvesLUT.sample(s, float2(rgb.b, 0.5)).b;
        rgb = float3(cr, cg, cb);
    }

    // 4. Gradient Map 256×1 LUT
    float gmMix = clamp(u.curvesGradSplit.y, 0.0, 1.0);
    if (gmMix > 0.005) {
        float gmLum = dot(rgb, float3(0.2126, 0.7152, 0.0722));
        float3 mapped = gradientLUT.sample(s, float2(gmLum, 0.5)).rgb;
        rgb = mix(rgb, mapped, gmMix);
    }

    // 5. Invert
    if (u.hsbInvert.w > 0.5) {
        rgb = 1.0 - rgb;
    }

    return float4(clamp(rgb, 0.0, 1.0) * p.a, p.a);
}

// MARK: - FX Pipeline (Motion Blur, Sharpen, Noise, Chromatic Aberration, Bloom)

fragment float4 adjustmentFXFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> srcTex [[texture(0)]],
    constant AdjustmentFXUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 orig = srcTex.sample(s, in.uv);
    float splitX = u.flags.x;
    if (splitX < 0.995 && in.uv.x > splitX) {
        return orig;
    }

    float2 texel = u.motionBlur.zw;
    float4 color = orig;

    // 1. Chromatic Aberration (radial R/B shift)
    float chroma = u.chromaBloom.x;
    if (chroma > 0.05) {
        float2 dir = (in.uv - 0.5);
        float2 offset = dir * (chroma * texel * 18.0);
        float rC = srcTex.sample(s, clamp(in.uv + offset, float2(0.0), float2(1.0))).r;
        float bC = srcTex.sample(s, clamp(in.uv - offset, float2(0.0), float2(1.0))).b;
        color.r = rC;
        color.b = bC;
    }

    // 2. Motion Blur (17-tap directional kernel)
    float mbRad = u.motionBlur.x;
    if (mbRad > 0.25) {
        float ang = u.motionBlur.y;
        float2 dir = float2(cos(ang), sin(ang)) * texel;
        float4 sum = float4(0.0);
        for (int i = -8; i <= 8; i++) {
            float t = (float(i) / 8.0) * mbRad;
            sum += srcTex.sample(s, clamp(in.uv + dir * t, float2(0.0), float2(1.0)));
        }
        color = sum / 17.0;
    }

    // 3. Sharpen (unsharp mask)
    float sharp = u.sharpenNoise.x;
    if (sharp > 0.01 && color.a > 1e-4) {
        float4 nL = srcTex.sample(s, in.uv - float2(texel.x, 0.0));
        float4 nR = srcTex.sample(s, in.uv + float2(texel.x, 0.0));
        float4 nU = srcTex.sample(s, in.uv - float2(0.0, texel.y));
        float4 nD = srcTex.sample(s, in.uv + float2(0.0, texel.y));
        float4 blur4 = (nL + nR + nU + nD) * 0.25;
        color = clamp(color + (color - blur4) * (sharp * 2.4), float4(0.0), float4(1.0));
    }

    // 4. Bloom (bright threshold extract + 9-tap radial glow)
    float bloomInt = u.chromaBloom.z;
    if (bloomInt > 0.01) {
        float thr = u.chromaBloom.y;
        float br = max(2.0, u.chromaBloom.w);
        float3 glow = float3(0.0);
        float wSum = 0.0;
        for (int i = 0; i < 9; i++) {
            float a = float(i) * (6.2831853 / 9.0);
            float2 off = float2(cos(a), sin(a)) * texel * br;
            float4 sp = srcTex.sample(s, clamp(in.uv + off, float2(0.0), float2(1.0)));
            float lum = dot(sp.rgb, float3(0.2126, 0.7152, 0.0722));
            float excess = max(0.0, lum - thr) / max(0.05, 1.0 - thr);
            glow += sp.rgb * excess;
            wSum += 1.0;
        }
        color.rgb = clamp(color.rgb + (glow / wSum) * bloomInt * 1.8 * max(color.a, 0.2), 0.0, 1.0);
    }

    // 5. Film Noise
    float nInt = u.sharpenNoise.y;
    if (nInt > 0.01 && color.a > 1e-4) {
        float nScale = max(0.25, u.sharpenNoise.z);
        float2 np = in.uv * (520.0 / nScale);
        float nM = (hash21(floor(np)) - 0.5) * 2.0;
        if (u.sharpenNoise.w > 0.5) {
            color.rgb = clamp(color.rgb + float3(nM * nInt * 0.45 * color.a), 0.0, 1.0);
        } else {
            float nR = (hash21(floor(np) + float2(11.3, 4.7)) - 0.5) * 2.0;
            float nG = (hash21(floor(np) + float2(27.1, 19.9)) - 0.5) * 2.0;
            float nB = (hash21(floor(np) + float2(5.7, 41.3)) - 0.5) * 2.0;
            color.rgb = clamp(color.rgb + float3(nR, nG, nB) * (nInt * 0.45 * color.a), 0.0, 1.0);
        }
    }

    return color;
}

// MARK: - Interactive GPU Liquify Warp Shader (6 Modes)

fragment float4 liquifyWarpFragment(
    FullscreenVertexOut in [[stage_in]],
    texture2d<float, access::sample> curTex [[texture(0)]],
    texture2d<float, access::sample> origTex [[texture(1)]],
    constant LiquifyUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 canvasSize = max(u.canvasPrev.xy, float2(1.0));
    float2 prevPx = u.canvasPrev.zw;
    float2 curPx = u.curParams.xy;
    float radius = max(12.0, u.curParams.z);
    int mode = int(round(u.curParams.w));
    float pressure = clamp(u.strengths.x, 0.05, 1.0);
    float distortion = clamp(u.strengths.y, 0.0, 1.0);

    float2 posPx = in.uv * canvasSize;
    float2 delta = posPx - curPx;
    float dist = length(delta);

    if (dist >= radius) {
        return curTex.sample(s, in.uv);
    }

    // Smooth cubic brush falloff
    float t = 1.0 - (dist / radius);
    float falloff = t * t * (3.0 - 2.0 * t);

    if (mode == 5) {
        // Reconstruct: blend back toward clean pre-liquify original texture
        float4 c = curTex.sample(s, in.uv);
        float4 o = origTex.sample(s, in.uv);
        return mix(c, o, clamp(falloff * pressure * 0.45, 0.0, 1.0));
    }

    float2 srcPx = posPx;
    if (mode == 0) {
        // Push along drag vector
        float2 drag = curPx - prevPx;
        srcPx = posPx - drag * (falloff * (0.55 + pressure * 0.55));
    } else if (mode == 1 || mode == 2) {
        // Twirl R / Twirl L
        float sign = (mode == 1) ? 1.0 : -1.0;
        float ang = sign * falloff * (0.04 + pressure * 0.14 + distortion * 0.10);
        float ca = cos(ang);
        float sa = sin(ang);
        float2 r = float2(delta.x * ca - delta.y * sa, delta.x * sa + delta.y * ca);
        srcPx = curPx + r;
    } else if (mode == 3) {
        // Pinch inward (sample farther out)
        float pull = 1.0 + falloff * (0.08 + pressure * 0.24 + distortion * 0.12);
        srcPx = curPx + delta * pull;
    } else if (mode == 4) {
        // Expand outward (sample closer to center)
        float push = max(0.35, 1.0 - falloff * (0.08 + pressure * 0.24 + distortion * 0.12));
        srcPx = curPx + delta * push;
    }

    float2 srcUV = clamp(srcPx / canvasSize, float2(0.0), float2(1.0));
    return curTex.sample(s, srcUV);
}
"""#
}
#endif
