// WINTER: the mouse brush's dent, drawn over a pile's picture (SnowCap / SnowBank layer effect) while the
// cursor sweeps through it, so the pile isn't repainted for every cursor sample. Between seg.x and seg.z
// (the cursor's path since the last commit, px) and falling off over `radius` either side, each column's
// snow is lowered by `depth` of its height, as snow.js dent() will do when the dent is written into the
// heights (≤ 4 times a second, and when the cursor leaves). The snow's top in a column is found by looking
// down the column for the first solid pixel.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;       // px
    vec4 seg;        // x0, y0, x1, y1 (only x matters: the dent is a vertical slab)
    float radius;    // 0 = no dent
    float base;      // the surface line, px from the top
    float depth;     // 0..1 of the column's snow taken at the centre
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 c = texture(source, qt_TexCoord0);
    vec2 p = qt_TexCoord0 * size;
    float lo = min(seg.x, seg.z), hi = max(seg.x, seg.z);
    float d = p.x < lo ? lo - p.x : (p.x > hi ? p.x - hi : 0.0);
    float f = radius > 0.0 ? clamp(1.0 - d / radius, 0.0, 1.0) : 0.0;
    if (f <= 0.0 || p.y > base) { fragColor = c * qt_Opacity; return; }
    float top = base;
    for (int i = 0; i < 96; i++) {
        float y = float(i) + 0.5;
        if (y >= base) break;
        if (textureLod(source, vec2(qt_TexCoord0.x, y / size.y), 0.0).a > 0.4) { top = y; break; }
    }
    float keep = (base - top) * (1.0 - depth * f);
    float above = base - p.y;
    fragColor = c * (1.0 - smoothstep(keep - 0.5, keep + 0.5, above)) * qt_Opacity;
}
