#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>
using namespace metal;
float fall(float x) { return exp2(-1.442695 * x * x); }

// x = radial ray shift, y = diffuse loss, z = transmitted light, w = specular.
float4 band(float d, float edge, float gain, float lit, float glint) {
    float s = d - edge;
    if (s < -1.83 || s > 0.62 || gain <= 0.0) return float4(0.0);
    float lens = fall((s + 0.38) * 1.82);
    float lip = fall((s - 0.057) * 6.8);
    float outer = fall((s - 0.138) * 4.9);
    float rim = fall((s + 0.012) * 54.0);
    float thin = fall((s - 0.009) * 45.0);
    float focus = fall((s + 0.143) * 6.6);
    float shift = (0.168 * lens - 0.026 * outer - 0.068 * lip);
    float shade = (0.074 + 0.083 * lit) * lens + (0.075 - 0.034 * lit) * lip
        + (0.060 + 0.198 * (1.0 - lit)) * thin;
    float face = 0.024 * outer + (0.036 + 0.095 * lit) * focus;
    float shine = rim * (0.065 + 0.26 * lit * lit + 0.38 * glint) + 0.116 * glint * focus;
    return gain * float4(shift, shade, face, shine);
}


[[ stitchable ]] half4 waterLens(float2 xy, SwiftUI::Layer layer, float2 extentPx, float2 centerPx, float radiusPx, float4 crests) {
    float2 v = (xy - centerPx) / radiusPx;
    float r = length(v);
    if (r < 1.0 || r > 5.88 || v.y < -2.84) return layer.sample(xy);
    float2 n = v / r;
    float inc = dot(n, float2(0.62, -0.7846));
    float lit = 0.5 + 0.5 * inc;
    float glint = fall((inc - 1.0) * 19.0) + 0.25 * fall((inc + 1.0) * 13.0);
    float k = 0.5 * (crests.x + crests.z);
    float twist = 0.010 * sin(4.2*n.x + 2.3*n.y + k)
        + 0.005 * sin(6.0*n.y - 8.1*n.x - 1.45*k);
    float d = r + (r - 1.0) * (0.038 * n.y * n.y + twist);
    float4 m = band(d, crests.x, crests.y, lit, glint)
        + band(d, crests.z, crests.w, lit, glint);
    float mask = smoothstep(1.006, 1.17, r) * smoothstep(-2.84, -2.14, v.y);
    m *= mask;
    if (m.y <= 0.00001) return layer.sample(xy);
    float srcR = max(1.0, r + m.x);
    float2 uv = clamp(centerPx + radiusPx * n * srcR, float2(0.5), extentPx - 0.5);
    float4 pix = float4(layer.sample(uv));
    float3 sky = mix(float3(0.86,0.997,1.0), float3(1.0,0.972,0.78), lit*lit);
    float3 rgb = pix.rgb * (1.0 - m.y * float3(1.36,0.81,0.64))
        + pix.a * (m.z * float3(0.92,0.97,0.96) + m.w * sky);
    return half4(float4(clamp(rgb, float3(0.0), float3(pix.a)), pix.a));
}
