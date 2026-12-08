#include <metal_stdlib>
using namespace metal;

struct FilmParams {
    float exposure, contrast, saturation, warmth;
    float tint, fade, grain, vignette;
    float halation, chroma, mono, time;
    float curve, soft, leak, dust, digi, flash, crop, orient, seed;
    float2 outSize, inSize;
    float4 shadowTone, lightTone;
};

static float hash12(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

kernel void film(texture2d<float, access::sample> inTex [[texture(0)]],
                 texture2d<float, access::write> outTex [[texture(1)]],
                 constant FilmParams& P [[buffer(0)]],
                 uint2 gid [[thread_position_in_grid]])
{
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    const float3 W = float3(0.299, 0.587, 0.114);

    float2 o = float2(gid) + 0.5;
    float sc = max(P.outSize.x / P.inSize.x, P.outSize.y / P.inSize.y) / P.crop;
    float2 uv = ((o - P.outSize * 0.5) / sc + P.inSize * 0.5) / P.inSize;

    // q = koordinat sesuai yang dilihat (foto mentah masih miring)
    float2 q = o / P.outSize;
    float2 dim = P.outSize;
    if (P.orient > 0.5) {
        q = P.orient < 1.5 ? float2(1.0 - q.y, q.x) : q.yx;
        dim = dim.yx;
    }
    float asp = dim.y / dim.x;
    float2 c = (q - 0.5) * float2(1.0, asp);
    float r2 = dot(c, c);
    float2 px = float2(min(P.inSize.x, P.inSize.y)) / P.inSize * P.crop;

    float2 ca = (uv - 0.5) * P.chroma * 0.02 * r2;
    float3 col = float3(inTex.sample(s, uv + ca).r, inTex.sample(s, uv).g, inTex.sample(s, uv - ca).b);

    // preview polos: langsung tulis, hemat GPU
    if (P.orient < 0.5) {
        outTex.write(float4(inTex.sample(s, uv).rgb, 1.0), gid);
        return;
    }

    // blur sekitar: lensa lembut, halation, sharpen digicam
    float3 blur = float3(0.0), glow = float3(0.0);
    for (int i = 0; i < 16; i++) {
        float a = float(i) * 2.39996;
        float rad = sqrt((float(i) + 0.5) / 16.0);
        float2 dir = float2(cos(a), sin(a)) * rad * px;
        blur += inTex.sample(s, uv + dir * 0.004).rgb;
        float3 g = inTex.sample(s, uv + dir * 0.035).rgb;
        glow += g * smoothstep(0.68, 1.0, dot(g, W));
    }
    blur /= 16.0; glow /= 16.0;
    col = mix(col, blur, saturate(P.soft * (0.4 + r2 * 2.5)));
    col += (col - blur) * P.digi * 0.9;
    col += glow * mix(float3(1.0, 0.28, 0.1), float3(0.8, 0.85, 1.0), P.digi) * P.halation * 1.5;

    // flash: tengah terang, belakang jatuh gelap
    col *= 1.0 + P.flash * (0.28 - smoothstep(0.02, 0.55, r2) * 0.75);

    col *= exp2(P.exposure);
    col *= float3(1.0 + P.warmth * 0.15, 1.0 + P.tint * 0.10, 1.0 - P.warmth * 0.15);
    col = saturate((col - 0.5) * P.contrast + 0.5);
    col = mix(col, col * col * (3.0 - 2.0 * col), P.curve);

    float l = dot(col, W);
    col = mix(float3(l), col, P.saturation);
    col = mix(col, float3(l), P.mono);
    col += P.shadowTone.rgb * (1.0 - smoothstep(0.0, 0.6, l)) + P.lightTone.rgb * smoothstep(0.4, 1.0, l);

    float f = P.fade * 0.3;
    col = col * (1.0 - f) + f * float3(0.55, 0.5, 0.45);
    col *= 1.0 - P.vignette * smoothstep(0.1, 0.65, r2);

    // light leak (screen), posisi acak per jepretan
    if (P.leak > 0.0) {
        float side = step(0.5, fract(P.seed * 3.7));
        float x = abs(q.x - side);
        float y = q.y - fract(P.seed * 1.3);
        float k = exp(-x * x * 14.0 - y * y * 5.0) * P.leak;
        float3 lk = mix(float3(1.0, 0.25, 0.05), float3(1.0, 0.7, 0.25), exp(-x * 6.0)) * k;
        col = 1.0 - (1.0 - saturate(col)) * (1.0 - lk);
    }

    float2 gp = floor(q * float2(1100.0, 1100.0 * asp));
    float n = hash12(gp + fract(P.time * 7.13) * 100.0) - 0.5;
    col += n * P.grain * 0.16 * (1.0 - abs(l * 2.0 - 1.0) * 0.6);

    // debu & goresan
    if (P.dust > 0.0) {
        float2 cell = floor(q * float2(60.0, 60.0 * asp));
        float h = hash12(cell + P.seed * 91.0);
        float d = length(fract(q * float2(60.0, 60.0 * asp)) - 0.5);
        if (h > 0.996) col = mix(col, float3(0.92), P.dust * (1.0 - smoothstep(0.05, 0.3, d)));
        float line = 1.0 - smoothstep(0.0, 0.0015, abs(q.x - fract(P.seed * 5.1)));
        col += line * P.dust * 0.18;
    }

    outTex.write(float4(saturate(col), 1.0), gid);
}
