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

void main() {
    vec2 uv = qt_TexCoord0;
    vec3 color = vec3(0.0);
    float half1 = clamp(progress * 2.0, 0.0, 1.0);
    float half2 = clamp(progress * 2.0 - 1.0, 0.0, 1.0);
    float distFromCenter = abs(uv.y - 0.5);

    if (progress < 0.5) {
        float band = mix(0.5, 0.004, half1);
        if (distFromCenter < band) {
            vec2 sampleUv = vec2(uv.x, 0.5 + (uv.y - 0.5) / max(band / 0.5, 0.001));
            color = texture(source1, sampleUv).rgb;
            float edgeGlow = smoothstep(band, band * 0.7, distFromCenter);
            color += vec3(0.8, 0.9, 1.0) * edgeGlow * half1;
        }
    } else {
        float band = mix(0.004, 0.5, half2);
        if (distFromCenter < band) {
            vec2 sampleUv = vec2(uv.x, 0.5 + (uv.y - 0.5) / max(band / 0.5, 0.001));
            color = texture(source2, sampleUv).rgb;
            float edgeGlow = smoothstep(band, band * 0.7, distFromCenter);
            color += vec3(0.8, 0.9, 1.0) * edgeGlow * (1.0 - half2);
        }
    }

    fragColor = vec4(color, 1.0) * qt_Opacity;
}
