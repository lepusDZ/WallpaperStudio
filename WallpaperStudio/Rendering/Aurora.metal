#include <metal_stdlib>
using namespace metal;

struct AuroraVertex {
    float4 position [[position]];
};

vertex AuroraVertex auroraVertex(uint id [[vertex_id]]) {
    // One oversize triangle covers the target without a diagonal seam.
    constexpr float2 corners[] = {float2(-1, -1), float2(3, -1), float2(-1, 3)};
    return {float4(corners[id], 0, 1)};
}

static float grain(float2 pixel) {
    float3 p = fract(float3(pixel.xyx) * 0.1031f);
    p += dot(p, p.yzx + 33.33f);
    return fract((p.x + p.y) * p.z);
}

struct AuroraUniforms {
    float4 frame;
    float4 firstColor;
    float4 secondColor;
    float4 viewport;
};

fragment half4 auroraFragment(AuroraVertex in [[stage_in]], constant AuroraUniforms &settings [[buffer(0)]]) {
    float4 frame = settings.frame;
    float2 uv = settings.viewport.xy + settings.viewport.zw * in.position.xy / frame.xy;
    float2 canvas = frame.xy / settings.viewport.zw;
    float2 p = (uv - 0.5f) * float2(canvas.x / canvas.y, 1.0f);
    float phase = frame.z;
    float wave = 0.18f * sin(2.7f * p.x + phase) + 0.09f * sin(4.2f * p.x - 2.0f * phase);
    float d = p.y - wave + 0.06f;
    float glow = exp2(-11.0f * d * d);
    float ribbon = exp2(-90.0f * d * d);
    float drift = 0.5f + 0.5f * sin(2.9f * p.x - phase + 1.6f * p.y);
    float3 sky = mix(float3(0.024f, 0.055f, 0.16f), float3(0.08f, 0.04f, 0.19f), uv.y);
    float3 light = mix(settings.firstColor.xyz, settings.secondColor.xyz, drift);
    float3 color = sky + light * (frame.w * (0.67f * glow + 0.33f * ribbon));
    // Screen-space dither stays fixed while the light moves.
    color += (grain(in.position.xy) - 0.5f) / 128.0f;
    return half4(half3(color), 1.0h);
}
