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
    float peel;
    float pad;
    float dirX;
    float dirY;
    float useInk;
    vec4 paperColor;
    vec4 backColor;
    vec4 glueColor;
    vec4 edgeColor;
    vec4 shadowColor;
};

layout(binding = 1) uniform sampler2D inkTex;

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

// Sheet interval in s at a fixed tangent coordinate t.
// p = s * n + t * tan, with n = (dx, dy), tan = (-dy, dx).
vec2 sheetSInterval(float t, float dx, float dy) {
    float lo = -1e9;
    float hi = 1e9;
    const float EPS = 1e-4;

    if (abs(dx) > EPS) {
        float a = (0.0 + t * dy) / dx;
        float b = (1.0 + t * dy) / dx;
        lo = max(lo, min(a, b));
        hi = min(hi, max(a, b));
    } else {
        float x = -t * dy;
        if (x < -EPS || x > 1.0 + EPS) return vec2(1.0, -1.0);
    }

    if (abs(dy) > EPS) {
        float a = (0.0 - t * dx) / dy;
        float b = (1.0 - t * dx) / dy;
        lo = max(lo, min(a, b));
        hi = min(hi, max(a, b));
    } else {
        float y = t * dx;
        if (y < -EPS || y > 1.0 + EPS) return vec2(1.0, -1.0);
    }

    return vec2(lo, hi);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = uv * (1.0 + 2.0 * pad) - pad;
    float x = p.x;
    float y = p.y;

    float s = x * dirX + y * dirY;
    float t = -x * dirY + y * dirX;

    float s00 = 0.0;
    float s10 = dirX;
    float s01 = dirY;
    float s11 = dirX + dirY;
    float sMin = min(min(s00, s10), min(s01, s11));
    float sMax = max(max(s00, s10), max(s01, s11));
    float L = max(sMax - sMin, 1e-4);

    float pp = clamp(peel, 0.0, 1.0);
    float rollS0 = sMin + pp * 0.96 * L;
    float rollH = 0.25 * pow(pp, 0.85) * L;
    float rollS1 = rollS0 + rollH;

    bool inside = x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0;
    vec2 sp = p * sheetPx;
    float grain = noise(sp * 0.85) * 0.55 + noise(sp * 0.16) * 0.45;

    vec2 si = sheetSInterval(t, dirX, dirY);
    bool sheetAtT = si.x <= si.y + 1e-4;
    bool rollAtT = sheetAtT && (si.x <= rollS0 + 1e-4);

    // Revealed sheet below the roll: only the moving shadow is drawn here.
    if (inside && s < rollS0) {
        float dist = rollS0 - s;
        float strength = 0.42 + 0.58 * pp;
        float a = shadowColor.a * strength * (0.62 * exp(-dist * 8.0) + 0.28 * exp(-dist * 34.0));
        float cover = roundMask(p, sheetPx, radius);
        a *= cover;
        fragColor = vec4(shadowColor.rgb * a, a) * qt_Opacity;
        return;
    }

    // The rolled sheet: we see the back of the paper on the outside of the roll.
    if (rollAtT && s >= rollS0 && s <= rollS1) {
        float v = clamp((s - rollS0) / max(rollH, 1e-4), 0.0, 1.0);
        vec3 col = backColor.rgb * (0.976 + 0.044 * grain);
        col *= 1.0 + 0.012 * sin(sp.y * 0.7 + grain * 5.0);

        float shade = 0.72 + 0.36 * sin(v * 3.14159265);
        float spec = exp(-pow((v - 0.38) / 0.16, 2.0));
        col *= shade;
        col += vec3(0.16, 0.16, 0.15) * spec;

        // faint show-through of ink from the wound paper
        if (useInk > 0.5) {
            float sOrig = sMin + (1.0 - v) * (rollS0 - sMin);
            vec2 pOrig = vec2(sOrig * dirX - t * dirY, sOrig * dirY + t * dirX);
            if (pOrig.x >= 0.0 && pOrig.x <= 1.0 && pOrig.y >= 0.0 && pOrig.y <= 1.0) {
                vec4 ink = texture(inkTex, pOrig);
                col = col * (1.0 - ink.a * 0.10) + ink.rgb * 0.10;
            }
        }

        float edgeDark = exp(-pow(v / 0.07, 2.0)) + exp(-pow((1.0 - v) / 0.07, 2.0));
        col *= 1.0 - 0.38 * edgeDark;

        // soften the two ends of the roll along the chord
        float cover = clamp((rollS0 - si.x) * sheetPx / 1.5, 0.0, 1.0);
        cover *= clamp((si.y - si.x) * sheetPx / 1.5, 0.0, 1.0);
        fragColor = vec4(col * cover, cover) * qt_Opacity;
        return;
    }

    // Unpeeled front of the top sheet.
    if (inside) {
        vec3 col = paperColor.rgb * (0.976 + 0.044 * grain);
        col *= 1.0 + 0.012 * sin(sp.y * 0.7 + grain * 5.0);

        float edge = min(min(x, 1.0 - x), min(y, 1.0 - y));
        col *= 0.965 + 0.035 * smoothstep(0.0, 0.035, edge);

        // glued top strip
        float glue = 1.0 - smoothstep(glueH - 0.004, glueH + 0.004, y);
        col = mix(col, glueColor.rgb * (0.975 + 0.025 * grain), glue * 0.72);
        float glueLine = exp(-pow((y - glueH) / 0.0035, 2.0));
        col *= 1.0 - 0.26 * glueLine;
        col *= 1.0 + 0.05 * glue * smoothstep(0.0, glueH, y);

        if (useInk > 0.5) {
            vec4 ink = texture(inkTex, p);
            col = col * (1.0 - ink.a) + ink.rgb;
        }

        if (rollAtT) {
            float dTop = s - rollS1;
            if (dTop > 0.0) {
                col *= 1.0 - exp(-dTop * 32.0) * (0.10 + 0.16 * pp);
            }
        }

        float cover = roundMask(p, sheetPx, radius);
        fragColor = vec4(col * cover, cover) * qt_Opacity;
        return;
    }

    discard;
}
