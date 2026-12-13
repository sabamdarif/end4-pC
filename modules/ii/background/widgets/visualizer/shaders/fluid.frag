#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float bass;
    float fade;
    vec2 resolution;
    float bandCount;
    float hasCover;
    vec4 color1;
    vec4 color2;
    vec4 color3;
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
    vec4 b4;
    vec4 b5;
    vec4 b6;
    vec4 b7;
    vec4 b8;
    vec4 b9;
    vec4 b10;
    vec4 b11;
    vec4 b12;
    vec4 p0;
    vec4 p1;
    vec4 p2;
    vec4 p3;
    vec4 p4;
    vec4 p5;
    vec4 p6;
    vec4 p7;
    vec4 p8;
    vec4 p9;
    vec4 p10;
    vec4 p11;
    vec4 p12;
} ubuf;

vec4 bandBlocks[13];

void loadSpectrum() {
    bandBlocks[0] = ubuf.b0;
    bandBlocks[1] = ubuf.b1;
    bandBlocks[2] = ubuf.b2;
    bandBlocks[3] = ubuf.b3;
    bandBlocks[4] = ubuf.b4;
    bandBlocks[5] = ubuf.b5;
    bandBlocks[6] = ubuf.b6;
    bandBlocks[7] = ubuf.b7;
    bandBlocks[8] = ubuf.b8;
    bandBlocks[9] = ubuf.b9;
    bandBlocks[10] = ubuf.b10;
    bandBlocks[11] = ubuf.b11;
    bandBlocks[12] = ubuf.b12;
}

// Smoothly mirrored around x = 0.5 with zero center crease
float smoothMirrored(float x) {
    float d = x - 0.5;
    return clamp((sqrt(d * d + 0.0049) - 0.07) * 2.15, 0.0, 1.0);
}

int clampBand(int i) {
    return clamp(i, 0, max(int(ubuf.bandCount) - 1, 0));
}

float getVec4Component(vec4 v, int idx) {
    if (idx == 0) return v.x;
    if (idx == 1) return v.y;
    if (idx == 2) return v.z;
    return v.w;
}

float bandAt(int i) {
    int ci = clampBand(i);
    int k = ci / 4;
    int comp = ci - (k * 4);
    return getVec4Component(bandBlocks[k], comp);
}

// C2-continuous uniform cubic B-spline guarantees smooth curvature with zero sharp corners
float spectrum(float x) {
    float f = clamp(x, 0.0, 1.0) * max(ubuf.bandCount - 1.0, 0.0);
    int i = int(floor(f));
    float t = f - float(i);
    float t2 = t * t;
    float t3 = t2 * t;
    float omt = 1.0 - t;
    float v0 = bandAt(i - 1);
    float v1 = bandAt(i);
    float v2 = bandAt(i + 1);
    float v3 = bandAt(i + 2);
    float w0 = omt * omt * omt;
    float w1 = 3.0 * t3 - 6.0 * t2 + 4.0;
    float w2 = -3.0 * t3 + 3.0 * t2 + 3.0 * t + 1.0;
    float w3 = t3;
    return clamp((w0 * v0 + w1 * v1 + w2 * v2 + w3 * v3) / 6.0, 0.0, 1.0);
}

// Dense Gaussian convolution across overlapping bands for perfectly rounded lobes
float smoothWaveSpectrum(float x) {
    float sum = 0.0;
    float wsum = 0.0;
    for (int k = -5; k <= 5; k++) {
        float off = float(k) * 0.016;
        float w = exp(-0.5 * (float(k) * float(k)) / 4.5);
        sum += spectrum(x + off) * w;
        wsum += w;
    }
    return sum / wsum;
}

vec3 vivid(vec3 c, float amount) {
    float grey = dot(c, vec3(0.299, 0.587, 0.114));
    return clamp(mix(vec3(grey), c, amount), 0.0, 1.0);
}

// Smooth flowing water surface height rising from the bottom edge (pos.y = 0)
float waterHeight(float x, out float energyOut) {
    float tau = 6.28318530;

    float sx = smoothMirrored(clamp(x, 0.0, 1.0)) * 0.84;
    float primary = smoothWaveSpectrum(sx);
    float broad = smoothWaveSpectrum(sx * 0.55 + 0.05);
    float a = clamp((primary * 0.82 + broad * 0.18) * 1.35, 0.0, 1.0);
    energyOut = a;

    float resH = max(ubuf.resolution.y, 1.0);

    // Smooth travelling water waves at multiple wavelengths
    float w1 = sin(x * tau * 2.0 - ubuf.time * 2.3);
    float w2 = sin(x * tau * 3.5 + ubuf.time * 2.9 + 1.3);
    float w3 = sin(x * tau * 5.0 - ubuf.time * 3.6 + 2.7);

    float waveMotion = w1 * (0.028 + 0.044 * a + 0.026 * ubuf.bass)
                     + w2 * (0.016 + 0.026 * a + 0.016 * ubuf.bass)
                     + w3 * (0.008 + 0.014 * a);

    float baseH = 0.09;
    float reactive = a * (0.76 + 0.18 * ubuf.bass);

    float normY = baseH + reactive + waveMotion;
    float capped = 0.82 * (1.0 - exp(-max(normY, 0.02) / 0.82));
    return capped * resH;
}

void main() {
    loadSpectrum();

    vec2 res = max(ubuf.resolution, vec2(1.0));
    vec2 uv = qt_TexCoord0;
    float posY = (1.0 - uv.y) * res.y;

    float a = 0.0;
    float h = waterHeight(uv.x, a);

    float eps = 6.0 / res.x;
    float unusedA = 0.0;
    float hL = waterHeight(uv.x - eps, unusedA);
    float hR = waterHeight(uv.x + eps, unusedA);
    float dh_dx = (hR - hL) / (2.0 * eps * res.x);

    // Signed distance to the single smooth wave surface (negative inside, positive above)
    float d = (posY - h) / sqrt(1.0 + dh_dx * dh_dx);

    // Translucent, borderless water silhouette with smooth anti-aliased edge
    float bodyMask = 1.0 - smoothstep(-2.0, 2.0, d);
    float depthRatio = clamp(posY / max(h, 1.0), 0.0, 1.0);
    float bodyAlpha = bodyMask * mix(0.32, 0.52, smoothstep(0.15, 0.95, depthRatio));

    float softFeather = exp(-max(d, 0.0) / 4.5) * 0.08 * step(0.0, d);
    float totalAlpha = clamp(bodyAlpha + softFeather * (1.0 - bodyMask), 0.0, 0.58);

    float grad = 0.5 + 0.5 * sin(uv.x * 3.14159265 + ubuf.time * 0.45);
    vec3 col = mix(ubuf.color1.rgb, ubuf.color2.rgb, grad * 0.65);
    col = mix(col, ubuf.color3.rgb, clamp(a * 0.5, 0.0, 0.4));
    col = vivid(col, 1.35);

    float topFade = smoothstep(0.0, 0.14, uv.y);
    float finalAlpha = totalAlpha * topFade * ubuf.fade;

    fragColor = vec4(col * finalAlpha, finalAlpha) * ubuf.qt_Opacity;
}
