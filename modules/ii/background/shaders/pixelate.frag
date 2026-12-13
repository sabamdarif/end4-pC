#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float aspectX;
    float aspectY;
    vec2 aspectRatio;
    vec2 origin;
} ubuf;

layout(binding = 1) uniform sampler2D fromImage;
layout(binding = 2) uniform sampler2D toImage;

void main() {
    vec2 uv = qt_TexCoord0;
    float pixelIntensity = 1.0 - abs(2.0 * ubuf.progress - 1.0);
    vec2 sampleUV = uv;
    if (pixelIntensity > 0.001) {
        float blockSize = 0.05 * pixelIntensity;
        sampleUV = floor(uv / blockSize) * blockSize + blockSize * 0.5;
    }
    vec4 color1 = texture(fromImage, sampleUV);
    vec4 color2 = texture(toImage, sampleUV);
    float blend = smoothstep(0.4, 0.6, ubuf.progress);
    fragColor = mix(color1, color2, blend) * ubuf.qt_Opacity;
}
