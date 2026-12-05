//
//  LiquidGlass.metal
//  BP Player for iOS
//
//  液态玻璃材质。逐行翻译 Android 的 material.agsl（194 行 AGSL）。
//
//  AGSL 与 MSL 的差异处理：
//    - AGSL `uniform shader backdrop` + `backdrop.eval(p)` → SwiftUI::Layer.sample(uv)
//    - 坐标都是像素；sample() 要归一化 UV，所以每次采样做 p / size
//
//  算法主体（圆角 SDF、轮廓法线、rim 剖面、菲涅尔、磨砂 24 抽样）与原版一致。
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

struct GlassUniforms {
    float2 size;
    float  radius;
    float  edgeWidth;
    float  refraction;
    float  dispersion;
    float  softness;
    float  opacity;
    float  rimStrength;
    float  shine;
    float  pressure;
    float  frost;
    float  frostRadius;
    float  selected;
    float2 illumination;
    float4 tint;
    float4 accent;
};

// 圆角矩形有符号距离
static inline float roundDistance(float2 p, float2 halfSize, float r) {
    float2 q = abs(p) - halfSize + r;
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

// 轮廓法线
static inline float2 contourNormal(float2 p, float2 halfSize, float r) {
    float2 q = abs(p) - halfSize + r;
    float2 v = max(q, float2(0.0));
    float len = length(v);
    if (len > 0.0001) return (v / len) * sign(p);
    if (q.x > q.y) return float2(p.x < 0.0 ? -1.0 : 1.0, 0.0);
    return float2(0.0, p.y < 0.0 ? -1.0 : 1.0);
}

static inline half3 sampleScene(SwiftUI::Layer layer, float2 p, float2 size) {
    float2 uv = clamp(p / max(size, float2(1.0)), float2(0.0), float2(1.0));
    return layer.sample(uv).rgb;
}

// 磨砂去饱和：颜色向亮度收敛并带一点冷调（原版 desaturate）
static inline half3 desaturate(half3 c) {
    float luma = dot(float3(c), float3(0.2126, 0.7152, 0.0722));
    c = mix(c, half3(half(luma)), half(0.32));
    c = mix(c, half3(half(luma * 1.03), half(luma * 1.01), half(luma * 1.07)), half(0.40));
    return c;
}

// 透射软采样：四个对角 tap，方差与旧五点十字一致
static inline half3 transmission(SwiftUI::Layer layer, float2 p, float2 size, float spread) {
    if (spread <= 0.001) return sampleScene(layer, p, size);
    float d = spread * 0.5;
    half3 c = sampleScene(layer, p + float2(d, d), size);
    c += sampleScene(layer, p + float2(-d, d), size);
    c += sampleScene(layer, p + float2(d, -d), size);
    c += sampleScene(layer, p - float2(d, d), size);
    return c * 0.25;
}

// 磨砂：24 抽样黄金角螺旋 + 每像素旋转抖动
// 原版注释解释了固定环/少量抽样会产生同心鬼影，这里保留 24 抽样
static inline half3 frosted(SwiftUI::Layer layer, float2 p, float2 size, float spread) {
    float r = max(spread, 1.0);
    float jitter = 6.2831853 * fract(sin(dot(floor(p), float2(12.9898, 78.233))) * 43758.5453);
    half3 c = half3(0.0);
    float wsum = 0.0;

    for (int i = 0; i < 24; i++) {
        float fi = float(i) + 0.5;
        float rr = sqrt(fi / 24.0);
        float theta = fi * 2.39996323 + jitter;
        float2 o = float2(cos(theta), sin(theta)) * (rr * r);
        float w = 1.0 - rr * rr * 0.75;
        c += sampleScene(layer, p + o, size) * half(w);
        wsum += w;
    }
    return desaturate(c / half(max(wsum, 0.0001)));
}

// MARK: - 主函数（对应 AGSL half4 main(float2 p)）

[[ stitchable ]]
half4 liquidGlass(float2 p, SwiftUI::Layer layer, constant GlassUniforms &u) {
    float2 halfSize = u.size * 0.5;
    float2 local = p - halfSize;
    float r = clamp(u.radius, 0.0, min(halfSize.x, halfSize.y));
    float sd = roundDistance(local, halfSize, r);
    float coverage = 1.0 - smoothstep(-0.7, 0.7, sd);
    float density = 2.0;   // 2x 纹理

    half shadowAlpha = half(0.0);
    if (u.selected > 0.5 && sd > -0.5) {
        float shadowDistance = max(roundDistance(local - float2(0.0, 2.2 * density),
                                                 halfSize, r), 0.0);
        float tail = 1.0 - smoothstep(8.0 * density, 12.0 * density, shadowDistance);
        shadowAlpha = half(smoothstep(-0.5, 0.9, sd)
                           * exp(-shadowDistance / (2.4 * density)) * tail
                           * 0.10 * clamp(u.opacity, 0.0, 1.0));
    }
    if (coverage <= 0.0) return half4(half3(0.0), shadowAlpha);

    float2 n = contourNormal(local, halfSize, r);
    float depth = max(-sd, 0.0);
    float band = max(u.edgeWidth, 1.0);
    float t = clamp(depth / band, 0.0, 1.0);
    float rimProfile = (1.0 - t) * (1.0 - t);
    float push = u.refraction * band * 0.85 * rimProfile;
    float2 tinyMagnification = -local * 0.008 * (1.0 - rimProfile);

    half3 rgb;
    if (u.frost > 0.5) {
        // 磨砂：等向散射，不做折射/色散/放大
        rgb = frosted(layer, p, u.size, max(u.frostRadius, 1.0));
    } else {
        float2 lookup = p + n * push + tinyMagnification;
        float spread = u.softness * (0.30 + 0.70 * rimProfile);
        rgb = transmission(layer, lookup, u.size, spread);

        // 色散只在边缘带生效
        if (u.dispersion > 0.0 && rimProfile > 0.0001) {
            float split = u.dispersion * density * rimProfile;
            half rr = sampleScene(layer, lookup + n * split, u.size).r;
            half bb = sampleScene(layer, lookup - n * split, u.size).b;
            rgb = mix(rgb, half3(rr, rgb.g, bb), half(rimProfile * 0.65));
        }
    }

    // 边缘光照：面向光源的四次方 + 背向的六次方
    float facingBase = max(dot(n, u.illumination), 0.0);
    float facing2 = facingBase * facingBase;
    float facing = facing2 * facing2;
    float oppositeBase = max(dot(n, -u.illumination), 0.0);
    float opposite2 = oppositeBase * oppositeBase;
    float opposite = opposite2 * opposite2 * opposite2;
    float lip = 1.0 - smoothstep(0.0, density * 0.95, depth);
    float ridgeCoordinate = (depth - density * 1.65) / max(density * 0.72, 0.5);
    float innerLip = exp(-ridgeCoordinate * ridgeCoordinate);
    float fresnel = rimProfile * rimProfile;

    float tintAmount = clamp(u.tint.a * (0.60 + 0.45 * fresnel), 0.0, 0.35);
    if (u.frost > 0.5) rgb = mix(rgb, half3(0.88, 0.91, 0.96), half(0.17));
    rgb = mix(rgb, half3(u.tint.rgb), half(tintAmount));
    if (u.selected > 0.5) {
        rgb = mix(rgb, half3(u.accent.rgb), half(0.025 + u.pressure * 0.012));
    }

    // 磨砂降低镜面反射，避免"磨砂了但还是像抛光塑料"
    float matte = u.frost > 0.5 ? 0.30 : 1.0;
    float reflectance = u.rimStrength * lip * (0.13 + 0.48 * facing + 0.22 * opposite) * matte;
    reflectance += u.rimStrength * fresnel * facing * 0.055 * matte;
    rgb = mix(rgb, half3(1.0), half(clamp(reflectance, 0.0, 0.70)));
    rgb *= half(1.0 - innerLip * u.rimStrength * (0.055 + opposite * 0.11) * matte);

    // 左上角高光椭球
    if (u.shine > 0.0 && u.frost < 0.5) {
        float2 uv2 = local / max(halfSize, float2(1.0));
        float lobe = exp(-((uv2.x + 0.32) * (uv2.x + 0.32) * 1.8
                         + (uv2.y + 0.75) * (uv2.y + 0.75) * 7.0));
        rgb = mix(rgb, half3(1.0), half(u.shine * lobe * (0.025 + u.pressure * 0.045)));
    }
    float luminance = dot(float3(rgb), float3(0.2126, 0.7152, 0.0722));
    rgb += half3(0.012 * (1.0 - luminance));

    half a = half(coverage * clamp(u.opacity, 0.0, 1.0));
    half combinedAlpha = a + shadowAlpha * (half(1.0) - a);
    return half4(clamp(rgb, half3(0.0), half3(1.0)) * a, combinedAlpha);
}
