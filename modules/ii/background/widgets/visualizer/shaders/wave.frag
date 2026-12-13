#version 440

// Smooth quadratic-bezier audio wave ported from Ryoku's visualizer_wave.frag,
// adapted to VisualizerEngine's shared spectrum uniform layout.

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

const float PI = 3.14159265359;
const int WAVE_POINTS = 64;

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

float rawSample(int i) {
    int idx = iclamp(i, 0, WAVE_POINTS - 1);
    float t = float(idx) / float(WAVE_POINTS - 1);
    float x = abs(t - 0.5) * 2.0;
    float edge = min(1.0, sin(t * PI) * 2.0);
    edge = edge * edge * (3.0 - 2.0 * edge);
    return spectrum(x) * edge;
}

float pointHeight(int i, float maxLength) {
    float s = 0.25 * rawSample(i - 1) + 0.5 * rawSample(i) + 0.25 * rawSample(i + 1);
    return s * maxLength;
}

void main() {
    vec2 p = qt_TexCoord0 * resolution;
    float x = p.x;
    float alongSize = max(resolution.x, 1.0);
    float acrossSize = max(resolution.y, 1.0);
    float maxLength = acrossSize * 0.85;

    int last = WAVE_POINTS - 1;
    float stepX = alongSize / float(last);
    int k = iclamp(int(floor(x / stepX + 0.5)), 0, last);
    float hk = pointHeight(k, maxLength);
    float y;
    float slope;
    if (k == 0) {
        float m0 = (hk + pointHeight(1, maxLength)) * 0.5;
        slope = (m0 - hk) / (0.5 * stepX);
        y = hk + slope * x;
    } else if (k == last) {
        float m = (pointHeight(last - 1, maxLength) + hk) * 0.5;
        float x0 = (float(last) - 0.5) * stepX;
        slope = (hk - m) / (0.5 * stepX);
        y = m + slope * (x - x0);
    } else {
        float a = (pointHeight(k - 1, maxLength) + hk) * 0.5;
        float b = (hk + pointHeight(k + 1, maxLength)) * 0.5;
        float u = clamp((x - (float(k) - 0.5) * stepX) / stepX, 0.0, 1.0);
        y = (1.0 - u) * (1.0 - u) * a + 2.0 * u * (1.0 - u) * hk + u * u * b;
        slope = (2.0 * (1.0 - u) * (hk - a) + 2.0 * u * (b - hk)) / stepX;
    }

    float t = acrossSize - p.y;
    float d = (t - y) / sqrt(1.0 + slope * slope);
    float coverage = clamp(0.5 - d, 0.0, 1.0);
    if (coverage <= 0.0) discard;

    float level = clamp(t / max(maxLength, 1.0), 0.0, 1.0);
    vec3 rgb = mix(color1.rgb, color2.rgb, level);
    rgb = mix(rgb, color3.rgb, level * bass * 0.35);
    fragColor = vec4(rgb, 1.0) * (0.78 + 0.22 * level) * coverage * fade * qt_Opacity;
}
