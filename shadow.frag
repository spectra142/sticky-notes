#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    vec2 rectSize;
    float blur;
    float radius;
    vec4 color;
};

void main() {
    vec2 p = qt_TexCoord0 * itemSize;
    vec2 c = itemSize * 0.5;
    vec2 q = abs(p - c) - rectSize * 0.5 + vec2(radius);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    float a = 1.0 - smoothstep(-blur, blur, d);
    a = pow(clamp(a, 0.0, 1.0), 1.55);
    fragColor = vec4(color.rgb * a, a) * (color.a * qt_Opacity);
}
