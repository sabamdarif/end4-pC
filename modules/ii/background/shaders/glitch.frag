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

void main() {
    vec2 uv = qt_TexCoord0;
    float glitchStrength = sin(progress * 3.14159265) * 0.08;
    float blockY = floor(uv.y * 24.0) / 24.0;
    float displace = (rand(vec2(blockY, time)) - 0.5) * glitchStrength;
    vec2 uvGlitched = vec2(uv.x + displace, uv.y);
    float rShift = glitchStrength * 0.5;
    float r = mix(texture(source1, uvGlitched + vec2(rShift, 0.0)).r, texture(source2, uvGlitched + vec2(rShift, 0.0)).r, progress);
    float g = mix(texture(source1, uvGlitched).g, texture(source2, uvGlitched).g, progress);
    float b = mix(texture(source1, uvGlitched - vec2(rShift, 0.0)).b, texture(source2, uvGlitched - vec2(rShift, 0.0)).b, progress);
    float noise = rand(uv * time) * glitchStrength * 2.0;
    fragColor = vec4(r + noise, g + noise, b + noise, 1.0) * qt_Opacity;
}
