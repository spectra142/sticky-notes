#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float sheetPx;
    float radius;
    float glueH;
    vec4 paperColor;
    vec4 glueColor;
    vec4 edgeColor;
};

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash(i);
    float b = hash(i + vec2(1.0, 0.0));
    float c = hash(i + vec2(0.0, 1.0));
    float d = hash(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float roundMask(vec2 uv, float sizePx, float r) {
    vec2 p = uv * sizePx;
    vec2 h = vec2(sizePx * 0.5);
    vec2 q = abs(p - h) - h + vec2(r);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    return clamp(0.5 - d, 0.0, 1.0);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = uv * sheetPx;

    float grain = noise(p * 0.85) * 0.55 + noise(p * 0.16) * 0.45;
    vec3 col = paperColor.rgb * (0.976 + 0.044 * grain);

    // faint paper fibres
    col *= 1.0 + 0.012 * sin(p.y * 0.7 + grain * 5.0);

    // soft edge darkening
    float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
    col *= 0.965 + 0.035 * smoothstep(0.0, 0.035, edge);

    // glued top strip
    float glue = 1.0 - smoothstep(glueH - 0.004, glueH + 0.004, uv.y);
    col = mix(col, glueColor.rgb * (0.975 + 0.025 * grain), glue * 0.72);
    float glueLine = exp(-pow((uv.y - glueH) / 0.0035, 2.0));
    col *= 1.0 - 0.26 * glueLine;
    col *= 1.0 + 0.05 * glue * smoothstep(0.0, glueH, uv.y);

    float cover = roundMask(uv, sheetPx, radius);
    fragColor = vec4(col * cover, cover) * qt_Opacity;
}
