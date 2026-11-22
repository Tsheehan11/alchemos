// WINTER: falling snow from one window's top edge (SnowBurst.qml). Every flake's path is closed-form
// (seed, column, k, t), so nothing is simulated on the CPU: the item is only re-drawn as `t` advances.
// The item covers just the band the flakes are in; oy / ox place it in the burst's coordinates.
// Build: ~/.config/quickshell/tools/seasons/build_shaders.sh (qsb, from qt6-shadertools).
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;       // the item, px
    vec2 origin;     // the item's top-left in burst coordinates
    float t;         // seconds since the burst began
    float colW;      // column width, px
    float edgeY;     // the cap's base (the window's top edge), burst y
    float ground;    // where flakes vanish into the bank, burst y
    float amount;    // 0..1: how full the cap was (up to 5 flakes per column)
    float lift;      // px/s upward at the start (snow knocked up out of the bank), 0 = none
    float drift;     // px/s sideways, the whole burst (a shake's kick)
    float seed;
    float gravity;   // px/s²
    vec4 spanA;      // visible spans of the top edge, burst x: [x0, x1), [x2, x3)
    vec4 spanB;
    vec4 color;
};

float h1(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
bool inSpans(float x) {
    return (x >= spanA.x && x < spanA.y) || (x >= spanA.z && x < spanA.w)
        || (x >= spanB.x && x < spanB.y) || (x >= spanB.z && x < spanB.w);
}

void main() {
    vec2 p = origin + qt_TexCoord0 * size;
    float a = 0.0;
    float c0 = floor((p.x - drift * t) / colW);
    for (int dc = -3; dc <= 3; dc++) {
        float c = c0 + float(dc);
        float cx = (c + 0.5) * colW;
        if (!inSpans(cx)) continue;
        float n = floor(amount * 5.0 * (0.6 + 0.8 * h1(vec2(c, seed))) + 0.5);
        for (int k = 0; k < 5; k++) {
            if (float(k) >= n) break;
            vec2 s = vec2(c * 7.0 + float(k), seed);
            float te = max(0.0, t - 0.25 * h1(s + 0.11));
            float y = edgeY - 1.5 - float(k) * 2.0 + (40.0 * h1(s + 0.23) - lift * (0.4 + 0.6 * h1(s + 0.79))) * te + 0.5 * gravity * te * te;
            if (y > ground) continue;
            float x = cx + colW * 0.8 * (h1(s + 0.37) - 0.5) + drift * te + (h1(s + 0.41) - 0.5) * 12.0 * te
                    + sin(te * 3.0 + 6.2832 * h1(s + 0.53)) * 1.5 * min(te * 3.0, 1.0);
            float r = 0.9 + 1.1 * h1(s + 0.67);
            a = max(a, 1.0 - smoothstep(r - 0.6, r + 0.5, length(p - vec2(x, y))));
        }
    }
    fragColor = color * (a * qt_Opacity);
}
