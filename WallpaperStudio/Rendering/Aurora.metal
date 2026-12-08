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
    float4 interaction;
};

static half4 auroraColor(float2 uv, float2 canvas, float2 pixel, float phase, float intensity,
                         float3 violet, float3 teal) {
    float2 p = (uv - 0.5f) * float2(canvas.x / canvas.y, 1.0f);
    float wave = 0.18f * sin(2.7f * p.x + phase) + 0.09f * sin(4.2f * p.x - 2.0f * phase);
    float d = p.y - wave + 0.06f;
    float glow = exp2(-11.0f * d * d);
    float ribbon = exp2(-90.0f * d * d);
    float drift = 0.5f + 0.5f * sin(2.9f * p.x - phase + 1.6f * p.y);
    float3 sky = mix(float3(0.024f, 0.055f, 0.16f), float3(0.08f, 0.04f, 0.19f), uv.y);
    float3 light = mix(violet, teal, drift);
    float3 color = sky + light * (intensity * (0.67f * glow + 0.33f * ribbon));
    // Screen-space dither stays fixed while the light moves.
    color += (grain(pixel) - 0.5f) / 128.0f;
    return half4(half3(color), 1.0h);
}

// Phase is periodic over a full turn so the clock can wrap without a visible cut.
static half4 sceneColor(float2 uv, float2 canvas, float2 pixel, float phase, float intensity,
                        float3 first, float3 second, float style, float2 pointer) {
    uv += pointer * 0.035f;
    if (style < 0.5f) return auroraColor(uv, canvas, pixel, phase, intensity, first, second);

    float2 p = (uv - 0.5f) * float2(canvas.x / canvas.y, 1.0f);
    float3 color;
    if (style < 1.5f) {
        float sky = saturate(uv.y);
        color = mix(float3(0.045f, 0.052f, 0.12f), first * 0.84f, sky);
        for (int layer = 0; layer < 4; ++layer) {
            float z = float(layer) / 3.0f;
            float ridge = -0.12f + z * 0.40f + 0.075f * sin(p.x * (2.4f + z) + phase + z * 4.0f)
                        + 0.029f * cos(p.x * 5.1f - phase + z * 3.0f);
            float depth = p.y - ridge;
            float edge = max(1.5f / canvas.y, 0.0005f);
            float3 sand = mix(first, second, z) * (0.49f + 0.39f * exp2(-8.0f * max(depth, 0.0f)));
            color = mix(color, sand, smoothstep(-edge, edge, depth));
        }
    } else {
        float2 origin = float2(0.23f * cos(phase), 0.12f * sin(phase));
        float distance = length(p - origin);
        float wave = 0.5f + 0.5f * cos(36.0f * distance - 3.0f * phase + 1.6f * sin(p.y * 5.0f + phase));
        float crest = wave * wave * wave;
        float falloff = exp2(-1.8f * distance);
        color = first * (0.20f + 0.32f * falloff) + second * (0.65f * crest * falloff);
    }
    return half4(half3(float3(0.016f) + intensity * color + (grain(pixel) - 0.5f) / 128.0f), 1.0h);
}

fragment half4 auroraFragment(AuroraVertex in [[stage_in]], constant AuroraUniforms &settings [[buffer(0)]]) {
    float2 uv = settings.viewport.xy + settings.viewport.zw * in.position.xy / settings.frame.xy;
    return sceneColor(uv, settings.frame.xy / settings.viewport.zw, in.position.xy, settings.frame.z,
                       settings.frame.w, settings.firstColor.xyz, settings.secondColor.xyz,
                      settings.interaction.z, settings.interaction.xy);
}

// The library samples a fixed phase. Only live surfaces advance the scene clock.
kernel void auroraCover(texture2d<float, access::write> output [[texture(0)]],
                        constant float4 *palette [[buffer(0)]], uint2 pixel [[thread_position_in_grid]]) {
    uint2 size(output.get_width(), output.get_height());
    if (any(pixel >= size)) return;
    float2 position = float2(pixel) + 0.5f;
    half4 color = sceneColor(position / float2(size), float2(size), position, 0, palette[0].w,
                              palette[0].xyz, palette[1].xyz, palette[1].w, float2(0));
    output.write(float4(color), pixel);
}
