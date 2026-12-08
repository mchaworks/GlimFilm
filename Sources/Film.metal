#include <metal_stdlib>
using namespace metal;

// Urutan field HARUS sama persis dengan struct FilmParams di Renderer.swift
struct FilmParams {
    float exposure, contrast, saturation, warmth;
    float tint, fade, grain, vignette;
    float halation, chroma, mono, time;
    float curve, soft, leak, dust, digi, flash, crop, orient, seed;
    float vibrance, highlights, shadows, blacks, bloom, grainSize, grainColor;
    float2 outSize, inSize;
    float4 shadowTone, lightTone;
    float4 hueSat0, hueSat1;      // saturasi per warna: red, yellow, green, cyan | blue, magenta
    float4 hueShift0, hueShift1;  // geser hue per warna (fraksi lingkaran, 1.0 = 360 derajat)
};

static float hash12(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// ---------- color space ----------
static float3 toLinear(float3 c) {
    c = max(c, float3(0.0));
    return select(c / 12.92, pow((c + 0.055) / 1.055, float3(2.4)), c > 0.04045);
}
static float3 toGamma(float3 c) {
    c = max(c, float3(0.0));
    return select(c * 12.92, 1.055 * pow(c, float3(1.0 / 2.4)) - 0.055, c > 0.0031308);
}
// aproksimasi murah buat loop blur (cukup akurat buat glow)
static float3 toLinearFast(float3 c) {
    return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

// ---------- HSV + HSL mixer ----------
static float3 rgb2hsv(float3 c) {
    float4 K = float4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    float4 p = mix(float4(c.bg, K.wz), float4(c.gb, K.xy), step(c.b, c.g));
    float4 q = mix(float4(p.xyw, c.r), float4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-10;
    return float3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}
static float3 hsv2rgb(float3 c) {
    float4 K = float4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, float3(0.0), float3(1.0)), c.y);
}
// bobot segitiga: 6 band warna, pusat tiap 1/6 lingkaran hue
static float bandW(float h, float center) {
    float d = abs(h - center);
    d = min(d, 1.0 - d);
    return max(0.0, 1.0 - d * 6.0);
}

// highlight roll-off: highlight ditekan pelan-pelan, bukan dipotong
static float3 shoulder(float3 x) {
    float3 t = max(x - 0.6, float3(0.0));
    return min(x, float3(0.6)) + 0.4 * (1.0 - exp(-t / 0.4));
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

    // chromatic aberration: R & B geser berlawanan, makin kuat ke tepi
    float2 ca = (uv - 0.5) * P.chroma * 0.02 * r2;
    float3 raw = float3(inTex.sample(s, uv + ca).r, inTex.sample(s, uv).g, inTex.sample(s, uv - ca).b);

    // preview live (orient == 0): pipeline sama, tapi sampel blur/glow dikurangi biar ringan
    bool pv = P.orient < 0.5;

    // =====================================================
    // TAHAP 1 - LINEAR RGB: optik (softness, halation, bloom), exposure, white balance
    // =====================================================
    float3 col = toLinear(raw);

    // rotasi acak per pixel: glow halus, bukan 16 titik hantu
    float jr = hash12(float2(gid) * 0.37 + P.seed * 13.0) * 6.2831853;
    float3 blur = float3(0.0), glow = float3(0.0);
    int N = pv ? 6 : 16;
    for (int i = 0; i < N; i++) {
        float a = float(i) * 2.39996;
        float rad = sqrt((float(i) + 0.5) / float(N));
        float2 dir = float2(cos(a), sin(a)) * rad * px;
        float2 dirJ = float2(cos(a + jr), sin(a + jr)) * rad * px;
        blur += toLinearFast(inTex.sample(s, uv + dir * 0.004).rgb);
        // halation: mask highlight (dari luminance gamma) lalu blur
        float3 g = inTex.sample(s, uv + dirJ * 0.035).rgb;
        glow += toLinearFast(g) * smoothstep(0.68, 1.0, dot(g, W));
    }
    blur /= float(N); glow /= float(N);

    // bloom: glow lebar, threshold lebih rendah, netral
    float3 bl = float3(0.0);
    if (P.bloom > 0.0) {
        int NB = pv ? 5 : 12;
        for (int i = 0; i < NB; i++) {
            float a = float(i) * 2.39996 + 1.0 + jr;
            float rad = sqrt((float(i) + 0.5) / float(NB));
            float2 dir = float2(cos(a), sin(a)) * rad * px;
            float3 g = inTex.sample(s, uv + dir * 0.09).rgb;
            bl += toLinearFast(g) * smoothstep(0.55, 1.0, dot(g, W));
        }
        bl /= float(NB);
    }

    col = mix(col, blur, saturate(P.soft * (0.4 + r2 * 2.5)));          // lens softness
    col += (col - blur) * P.digi * 0.9;                                  // sharpen digicam
    col += glow * mix(float3(1.0, 0.28, 0.1), float3(0.8, 0.85, 1.0), P.digi) * P.halation * 1.5;
    col += bl * float3(1.0, 0.95, 0.88) * P.bloom * 0.8 * (1.0 - min(col, float3(1.0)));  // screen-ish

    col *= exp2(P.exposure);
    // white balance di linear. tint + = magenta, - = hijau (konvensi Lightroom)
    col *= float3(1.0 + P.warmth * 0.15, 1.0 - P.tint * 0.20, 1.0 - P.warmth * 0.15);

    // =====================================================
    // TAHAP 2 - GAMMA: tone curve + color science
    // =====================================================
    col = toGamma(col);

    // flash: tengah terang, belakang jatuh gelap
    col *= 1.0 + P.flash * (0.28 - smoothstep(0.02, 0.55, r2) * 0.75);

    // highlights: negatif = kompresi (roll-off), positif = terangkan
    float l0 = dot(col, W);
    if (P.highlights < 0.0) col = mix(col, shoulder(col), saturate(-P.highlights * 2.0));
    else col *= 1.0 + P.highlights * 0.3 * smoothstep(0.5, 1.0, l0);

    col = saturate((col - 0.5) * P.contrast + 0.5);
    col = mix(col, col * col * (3.0 - 2.0 * col), P.curve);

    // blacks: + = black point naik (matte), - = hitam lebih dalam
    float bp = P.blacks * 0.12;
    if (bp >= 0.0) col = col * (1.0 - bp) + bp;
    else col = (col + bp) / (1.0 + bp);
    col = saturate(col);

    // shadows: angkat/turunkan area gelap tanpa nyentuh hitam & terang
    float l1 = dot(col, W);
    col += P.shadows * 0.35 * smoothstep(0.0, 0.12, l1) * (1.0 - smoothstep(0.15, 0.6, l1));
    col = saturate(col);

    // HSL mixer + vibrance
    float3 hsv = rgb2hsv(col);
    float4 wA = float4(bandW(hsv.x, 0.0), bandW(hsv.x, 1.0 / 6.0), bandW(hsv.x, 2.0 / 6.0), bandW(hsv.x, 3.0 / 6.0));
    float2 wB = float2(bandW(hsv.x, 4.0 / 6.0), bandW(hsv.x, 5.0 / 6.0));
    float ds = dot(wA, P.hueSat0) + dot(wB, P.hueSat1.xy);
    float dh = dot(wA, P.hueShift0) + dot(wB, P.hueShift1.xy);
    hsv.x = fract(hsv.x + dh + 1.0);
    hsv.y = saturate(hsv.y * (1.0 + ds));
    hsv.y = saturate(hsv.y * (1.0 + P.vibrance * (1.0 - hsv.y)));   // vibrance: warna pucat dibantu lebih banyak
    col = hsv2rgb(hsv);

    float l = dot(col, W);
    col = mix(float3(l), col, P.saturation);
    col = mix(col, float3(l), P.mono);
    col += P.shadowTone.rgb * (1.0 - smoothstep(0.0, 0.6, l)) + P.lightTone.rgb * smoothstep(0.4, 1.0, l);

    float f = P.fade * 0.3;
    col = col * (1.0 - f) + f * float3(0.55, 0.5, 0.45);

    // vignette radial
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

    // =====================================================
    // TAHAP 3 - GRAIN: ukuran campur (halus + kasar), variasi antar-channel,
    // intensitas ikut luminance (kuat di midtone/shadow, lemah di highlight)
    // =====================================================
    // di preview resolusi layar jauh lebih kecil dari foto: kurangi jumlah sel biar butirnya setara
    float gbase = pv ? min(1100.0, P.outSize.x * 0.8) : 1100.0;
    float2 gres = float2(gbase, gbase * asp) / max(P.grainSize, 0.2);
    float2 gp1 = floor(q * gres);
    float2 gp2 = floor(q * gres * 0.5);
    float t = fract(P.time * 7.13) * 100.0;
    float nm = mix(hash12(gp1 + t), hash12(gp2 + t * 1.7 + 17.0), 0.35) - 0.5;
    float3 nc = float3(hash12(gp1 + t + 31.0), hash12(gp1 + t + 67.0), hash12(gp1 + t + 101.0)) - 0.5;
    float3 n = mix(float3(nm), nc, P.grainColor) * 1.15;
    float lg = dot(saturate(col), W);
    float ga = P.grain * 0.16 * (1.0 - smoothstep(0.5, 1.0, lg) * 0.7) * (0.55 + 0.45 * smoothstep(0.0, 0.2, lg));
    col += n * ga;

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
