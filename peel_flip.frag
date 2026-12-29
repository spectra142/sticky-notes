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
    float foldS = sMin + pp * L;

    bool inside = x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0;
    vec2 sp = p * sheetPx;
    float grain = noise(sp * 0.85) * 0.55 + noise(sp * 0.16) * 0.45;

    // The folded-over flap: the peeled part reflected across the fold line.
    // It lies over the stack and keeps going out past the far edge.
    float sOrig = 2.0 * foldS - s;
    bool flapRange = s >= foldS - 1e-4 && sOrig >= sMin - 1e-4 && sOrig <= foldS + 1e-4;
    vec2 pOrig = vec2(sOrig * dirX - t * dirY, sOrig * dirY + t * dirX);
    bool flapInside = pOrig.x >= 0.0 && pOrig.x <= 1.0 && pOrig.y >= 0.0 && pOrig.y <= 1.0;

    if (flapRange && flapInside) {
        vec2 spOrig = pOrig * sheetPx;
        float g = noise(spOrig * 0.85) * 0.55 + noise(spOrig * 0.16) * 0.45;
        vec3 col = backColor.rgb * (0.976 + 0.044 * g);
        col *= 1.0 + 0.012 * sin(spOrig.y * 0.7 + g * 5.0);

        float span = max(foldS - sMin, 1e-4);
        float uFlap = clamp((s - foldS) / span, 0.0, 1.0);
        col *= 0.95 + 0.08 * uFlap;

        // crease highlight near the fold and a soft highlight at the free edge
        float foldDist = (s - foldS) / max(L, 1e-4);
        float rim = exp(-pow(foldDist / 0.028, 2.0));
        col = mix(col, vec3(1.0), rim * 0.22);
        float freeEdge = exp(-pow((1.0 - uFlap) / 0.02, 2.0));
        col = mix(col, vec3(1.0), freeEdge * 0.12);

        if (useInk > 0.5) {
            vec4 ink = texture(inkTex, pOrig);
            col = col * (1.0 - ink.a * 0.10) + ink.rgb * 0.10;
        }

        float cover = roundMask(pOrig, sheetPx, radius);
        fragColor = vec4(col * cover, cover) * qt_Opacity;
        return;
    }

    // Revealed sheet below the fold: only its moving shadow is drawn here.
    if (inside && s < foldS) {
        float dist = foldS - s;
        float strength = 0.42 + 0.58 * pp;
        float a = shadowColor.a * strength * (0.62 * exp(-dist * 8.0) + 0.28 * exp(-dist * 34.0));
        float cover = roundMask(p, sheetPx, radius);
        a *= cover;
        fragColor = vec4(shadowColor.rgb * a, a) * qt_Opacity;
        return;
    }

    // Unpeeled front.
    if (inside) {
        vec3 col = paperColor.rgb * (0.976 + 0.044 * grain);
        col *= 1.0 + 0.012 * sin(sp.y * 0.7 + grain * 5.0);

        float edge = min(min(x, 1.0 - x), min(y, 1.0 - y));
        col *= 0.965 + 0.035 * smoothstep(0.0, 0.035, edge);

        float glue = 1.0 - smoothstep(glueH - 0.004, glueH + 0.004, y);
        col = mix(col, glueColor.rgb * (0.975 + 0.025 * grain), glue * 0.72);
        float glueLine = exp(-pow((y - glueH) / 0.0035, 2.0));
        col *= 1.0 - 0.26 * glueLine;
        col *= 1.0 + 0.05 * glue * smoothstep(0.0, glueH, y);

        if (useInk > 0.5) {
            vec4 ink = texture(inkTex, p);
            col = col * (1.0 - ink.a) + ink.rgb;
        }

        float dFold = s - foldS;
        if (dFold > 0.0) {
            col *= 1.0 - exp(-dFold * 32.0) * (0.10 + 0.16 * pp);
        }

        float cover = roundMask(p, sheetPx, radius);
        fragColor = vec4(col * cover, cover) * qt_Opacity;
        return;
    }

    discard;
}
