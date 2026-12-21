#include <metal_stdlib>
using namespace metal;

/// Rockly Flow animated artwork mesh swirl shader (replacement for closed-source blur submodule).
[[ stitchable ]] float2 rocklyFlowSwirl(float2 position, float2 size, float time, float intensity) {
    float2 uv = position / max(size, float2(1.0));
    float2 centered = uv - float2(0.5);
    float dist = length(centered);
    float angle = intensity * sin(time * 0.35 + dist * 3.8) * exp(-dist * 1.4);
    float s = sin(angle);
    float c = cos(angle);
    float2 rotated = float2(
        centered.x * c - centered.y * s,
        centered.x * s + centered.y * c
    );
    return (rotated + float2(0.5)) * size;
}

/// Soft LiquidFlow shimmer sweep across active synced lyrics word.
[[ stitchable ]] half4 liquidFlowWordGlow(float2 position, half4 color, float progress, float width) {
    float edge = progress * max(width, 1.0);
    float d = position.x - edge;
    float alpha = 1.0 - smoothstep(-16.0, 20.0, d);
    half lit = half(mix(0.38, 1.0, alpha));
    float glow = exp(-pow(d / 22.0, 2.0)) * 0.22;
    return half4(color.rgb * (lit + half(glow)), color.a * half(mix(0.45, 1.0, alpha)));
}
