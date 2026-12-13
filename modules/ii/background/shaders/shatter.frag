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

vec2 hash2(vec2 p) {
    p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
    return fract(sin(p) * 43758.5453);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float cellCount = 10.0;
    vec2 gridUv = uv * cellCount;
    vec2 cellId = floor(gridUv);
    vec2 cellUv = fract(gridUv);
    vec2 rnd = hash2(cellId);
    float delay = rnd.x * 0.6;
    vec2 dir = normalize(rnd - 0.5);
    float localProgress = clamp((progress - delay) / (1.0 - delay), 0.0, 1.0);
    float shardScale = 1.0 - localProgress * 0.35;
    float shardRot = localProgress * (rnd.y - 0.5) * 3.0;
    vec2 centered = cellUv - 0.5;
    float s = sin(shardRot);
    float c = cos(shardRot);
    centered = mat2(c, -s, s, c) * centered * shardScale;
    centered += dir * localProgress * 0.6;
    vec2 distortedUv = (cellId + centered + 0.5) / cellCount;
    vec4 colorOld = texture(source1, distortedUv);
    vec4 colorNew = texture(source2, uv);
    float oldAlpha = 1.0 - smoothstep(0.0, 1.0, localProgress);
    vec4 result = mix(colorNew, colorOld, oldAlpha);
    fragColor = result * qt_Opacity;
}
