#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float time;
};

layout(binding = 1) uniform sampler2D source1;
layout(binding = 2) uniform sampler2D source2;

float rand(vec2 co) {
    return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453);
}

float noise(vec2 uv) {
    vec2 i = floor(uv);
    vec2 f = fract(uv);
    float a = rand(i);
    float b = rand(i + vec2(1.0, 0.0));
    float c = rand(i + vec2(0.0, 1.0));
    float d = rand(i + vec2(1.0, 1.0));
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(a, b, u.x) + (c - a) * u.y * (1.0 - u.x) + (d - b) * u.x * u.y;
}

void main() {
    vec2 uv = qt_TexCoord0;
    float n = noise(uv * 6.0) * 0.7 + noise(uv * 15.0) * 0.3;
    float reveal = step(n, progress);
    float dist = abs(n - progress);
    float edgeGlow = 1.0 - smoothstep(0.0, 0.05, dist);
    vec4 colorOld = texture(source1, uv);
    vec4 colorNew = texture(source2, uv);
    vec4 result = mix(colorOld, colorNew, reveal);
    result.rgb += vec3(1.0, 0.82, 0.45) * edgeGlow * 1.3;
    fragColor = result * qt_Opacity;
}
