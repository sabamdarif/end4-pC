#version 440

// Polar audio wave around the current track's cover art, ported from
// Ryoku's visualizer_ring_wave.frag and adapted to VisualizerEngine.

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
    vec4 b0; vec4 b1; vec4 b2; vec4 b3; vec4 b4; vec4 b5; vec4 b6;
    vec4 b7; vec4 b8; vec4 b9; vec4 b10; vec4 b11; vec4 b12;
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5; vec4 p6;
    vec4 p7; vec4 p8; vec4 p9; vec4 p10; vec4 p11; vec4 p12;
};

layout(binding = 1) uniform sampler2D cover;

const float TAU = 6.28318530718;
const int RING_POINTS = 64;

int imin(int a, int b) { return a < b ? a : b; }
int imax(int a, int b) { return a > b ? a : b; }
int iclamp(int v, int lo, int hi) { return imin(imax(v, lo), hi); }

float getVec4Component(vec4 v, int idx) {
    if (idx == 0) return v.x;
    if (idx == 1) return v.y;
    if (idx == 2) return v.z;
    return v.w;
}

float bandAt(int i) {
    int last = imax(int(bandCount) - 1, 0);
    i = iclamp(i, 0, last);
    int k = i / 4;
    int comp = i - k * 4;
    vec4 blk = b12;
    if (k == 0) blk = b0;
    else if (k == 1) blk = b1;
    else if (k == 2) blk = b2;
    else if (k == 3) blk = b3;
    else if (k == 4) blk = b4;
    else if (k == 5) blk = b5;
    else if (k == 6) blk = b6;
    else if (k == 7) blk = b7;
    else if (k == 8) blk = b8;
    else if (k == 9) blk = b9;
    else if (k == 10) blk = b10;
    else if (k == 11) blk = b11;
    return getVec4Component(blk, comp);
}

float spectrum(float x) {
    float f = clamp(x, 0.0, 1.0) * max(bandCount - 1.0, 0.0);
    int i = int(floor(f));
    float t = f - float(i);
    float v0 = bandAt(i - 1);
    float v1 = bandAt(i);
    float v2 = bandAt(i + 1);
    float v3 = bandAt(i + 2);
    float v = v1 + 0.5 * t * (v2 - v0 + t * (2.0 * v0 - 5.0 * v1 + 4.0 * v2 - v3
        + t * (3.0 * (v1 - v2) + v3 - v0)));
    return clamp(v, 0.0, 1.0);
}

int wrapIndex(int i) {
    if (i < 0) return i + RING_POINTS;
    if (i >= RING_POINTS) return i - RING_POINTS;
    return i;
}

float rawRingSample(int i) {
    int idx = wrapIndex(i);
    float halfN = float(RING_POINTS) * 0.5;
    float norm = abs(float(idx) - halfN) / halfN;
    return spectrum(norm);
}

float pointHeight(int i, float minLength, float maxLength) {
    float s = 0.14 * rawRingSample(i - 1) + 0.72 * rawRingSample(i) + 0.14 * rawRingSample(i + 1);
    return max(minLength, s * maxLength);
}

void main() {
    vec2 dir = qt_TexCoord0 * resolution - resolution * 0.5;
    float dist = length(dir);
    float minDim = max(min(resolution.x, resolution.y), 1.0);

    vec2 p = (qt_TexCoord0 - 0.5) * 2.0;
    float r = length(p);
    float px = 2.0 / max(resolution.x, 1.0);

    float innerR = 0.50 * (1.0 + 0.06 * bass);
    float ringRadius = minDim * 0.5 * innerR;
    float minLength = 3.0;
    float maxLength = minDim * 0.21;

    float waveCoverage = 0.0;
    if (dist >= 0.5) {
        float stepA = TAU / float(RING_POINTS);
        float angle = atan(dir.x, -dir.y);
        if (angle < 0.0) angle += TAU;

        float f = angle / stepA;
        int k = int(floor(f));
        float u = f - float(k);
        float h0 = pointHeight(k, minLength, maxLength);
        float h1 = pointHeight(k + 1, minLength, maxLength);
        float h = mix(h0, h1, u);
        float slope = (h1 - h0) / (stepA * dist);

        float outer = (dist - ringRadius - h) / sqrt(1.0 + slope * slope);
        float d = max(outer, ringRadius - dist);
        waveCoverage = clamp(0.5 - d, 0.0, 1.0);
    }

    float level = clamp((dist - ringRadius) / max(maxLength, 1.0), 0.0, 1.0);
    vec3 waveRgb = mix(color1.rgb, color2.rgb, level);
    waveRgb = mix(waveRgb, color3.rgb, level * bass * 0.3);
    waveRgb = mix(waveRgb, vec3(1.0), level * 0.2);
    float waveAlpha = (0.72 + 0.28 * level) * waveCoverage;

    // Cover disc inside the ring, with a gradient fallback when no art is available
    float coverR = innerR - 0.07;
    float disc = 1.0 - smoothstep(coverR - px, coverR + px, r);
    vec3 fallback = mix(color3.rgb, color1.rgb, 0.35 + 0.35 * p.y);
    vec3 coverColor = mix(fallback, texture(cover, p / (coverR * 2.0) + 0.5).rgb, hasCover);
    float rimR = coverR + 0.03;
    float rim = 1.0 - smoothstep(0.0, px * 1.5, abs(r - rimR) - px * 0.5);

    vec4 col = vec4(coverColor, 1.0) * disc;
    col += vec4(color1.rgb, 1.0) * rim * 0.55 * (1.0 - col.a);
    col = vec4(waveRgb, 1.0) * waveAlpha + col * (1.0 - waveAlpha);
    col.rgb += color2.rgb * exp(-abs(r - rimR) / 0.04) * 0.35 * bass;
    fragColor = col * fade * qt_Opacity;
}
