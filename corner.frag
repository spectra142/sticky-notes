#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float d;
    float sheetPx;
    vec4 backColor;
    vec4 shadowColor;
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
    float e = hash(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, e, f.x), f.y);
}

void main() {
    vec2 p = qt_TexCoord0;
    float s = p.x + p.y - (2.0 - d);

    // The lifted corner: reveal the blank sheet beneath, with a soft shadow.
    if (s > 0.0) {
        float a = shadowColor.a * exp(-s * 15.0) * 0.85;
        fragColor = vec4(shadowColor.rgb * a, a) * qt_Opacity;
        return;
    }

    // The folded-back corner triangle.
    bool flap = p.x >= (1.0 - d) && p.y >= (1.0 - d);
    if (flap) {
        vec2 px = p * sheetPx;
        float grain = noise(px * 0.85) * 0.55 + noise(px * 0.16) * 0.45;
        vec3 col = backColor.rgb * (0.965 + 0.045 * grain);
        float t = clamp(-s / max(d, 0.001), 0.0, 1.0);
        col *= 0.93 + 0.10 * t;
        float rim = exp(-pow(s / 0.025, 2.0));
        col = mix(col, vec3(1.0), rim * 0.22);
        fragColor = vec4(col, 1.0) * qt_Opacity;
        return;
    }

    // Soft shadow cast by the lifted corner onto the sheet.
    float a = 0.0;
    if (p.x < (1.0 - d)) a = max(a, shadowColor.a * 0.40 * exp(-((1.0 - d) - p.x) * 26.0));
    if (p.y < (1.0 - d)) a = max(a, shadowColor.a * 0.40 * exp(-((1.0 - d) - p.y) * 26.0));
    if (a > 0.001) {
        fragColor = vec4(shadowColor.rgb * a, a) * qt_Opacity;
    } else {
        discard;
    }
}
