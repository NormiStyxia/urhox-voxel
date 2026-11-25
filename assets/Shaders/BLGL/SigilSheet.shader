// 法器法阵：和剑特效同一套语言——硬边、按像素格量化、几档色阶、最外一格深色描边，全部程序化，
// 不用贴图，所以放大到地面几米宽也不会糊。蓝色是主体，金色是刻度和点缀（法器的蓝金相间）。
// 四种用法（variant）：0 手印（完整图案）/ 1 地面范围圈（只留外圈、刻度、分段环）/
// 2 命中冲击（完整图案，寿命后段从内向外撕开）/ 3 选中目标（准星：外圈 + 四个金色角括 + 中心点）。
// 方块的 UV 0..1，圆心在 0.5。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.76, 0.30, 1.0); // 点缀色（默认金）
uniform float fade = 1.0;        // 1 完整 → 0 撕光
uniform float progress = 1.0;    // 0..1 图案按角度画出来的比例
uniform float spin = 0.0;        // 秒：分段环 / 符文带反向转
uniform float variant = 0.0;
uniform float cells = 56.0;      // 直径方向的像素格数
uniform float glow = 1.6;

const float TAU = 6.2831853;

float h21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float band(float r, float a, float b) { return step(a, r) * step(r, b); }

// 某个像素格中心的图案：0 空 / 1 蓝 / 2 浅蓝 / 3 金 / 4 白
float feature(vec2 q) {
    vec2 p = q - 0.5;
    float r = length(p);
    if (r > 0.5) return 0.0;
    float a = atan(p.y, p.x);
    float u = fract(a / TAU + 1.0);
    if (u > progress + 0.001) return 0.0;
    float id = 0.0;
    // 外圈两格
    if (band(r, 0.455, 0.49) > 0.5) id = 1.0;
    if (variant > 2.5) {
        // 准星：外圈断成四段，四个角括是金色
        float quad = fract(u * 4.0 + 0.125);
        if (id > 0.5 && abs(quad - 0.5) < 0.18) id = 0.0;
        if (band(r, 0.36, 0.43) > 0.5 && abs(quad - 0.5) > 0.36) id = 3.0;
        if (r < 0.06) id = 4.0;
        return id;
    }
    // 刻度：12 道金色短刻，每第三道长一截
    float tick = fract(u * 12.0);
    float major = mod(floor(u * 12.0), 3.0) < 0.5 ? 1.0 : 0.0;
    if (abs(tick - 0.5) < 0.09 && band(r, major > 0.5 ? 0.36 : 0.40, 0.445) > 0.5) id = 3.0;
    // 分段环：8 段，反向慢转
    float seg = fract((a + spin * 0.9) / TAU * 8.0 + 1.0);
    if (band(r, 0.30, 0.335) > 0.5 && seg < 0.78) id = 2.0;
    if (variant > 0.5 && variant < 1.5) return id;
    // 符文带：16 格，每格是一个 3×2 像素小块，按哈希点亮；正向转
    float ru = fract((a - spin * 0.6) / TAU + 1.0);
    float cell = floor(ru * 16.0);
    float fx = fract(ru * 16.0);
    float fy = (r - 0.205) / 0.07;
    if (fy >= 0.0 && fy < 1.0 && fx > 0.12 && fx < 0.88) {
        float bit = floor(fx * 3.0) + floor(fy * 2.0) * 3.0;
        if (h21(vec2(cell, bit + 1.7)) > 0.42) id = mod(cell, 4.0) < 0.5 ? 3.0 : 2.0;
    }
    // 八角星：两个方框交叠的描边
    float c1 = 0.17 / max(abs(cos(a)), abs(sin(a)));
    float a2 = a + 0.7853982;
    float c2 = 0.17 / max(abs(cos(a2)), abs(sin(a2)));
    float w = 1.2 / cells;
    if (abs(r - c1) < w || abs(r - c2) < w) id = 4.0;
    // 中心：白点 + 一圈金
    if (r < 0.045) id = 4.0;
    else if (band(r, 0.065, 0.085) > 0.5) id = 3.0;
    return id;
}

void fragment() {
    vec2 g = (floor(UV * cells) + 0.5) / cells;
    float id = feature(g);
    float outline = 0.0;
    if (id < 0.5) {
        // 一格深蓝描边：任一相邻格有图案
        float d = 1.0 / cells;
        float n = max(max(feature(g + vec2(d, 0.0)), feature(g - vec2(d, 0.0))),
                      max(feature(g + vec2(0.0, d)), feature(g - vec2(0.0, d))));
        if (n < 0.5) discard;
        outline = 1.0;
    }
    // 消失：和刀光一样从内向外撕开，按像素格的噪声成块退掉，最后只剩外圈
    float r = length(g - 0.5) * 2.0;
    float t = 1.0 - clamp(fade, 0.0, 1.0);
    float n = h21(floor(g * cells * 0.5) + vec2(variant * 3.1, 7.7));
    if (n * 0.45 + r * 0.75 < t * 1.25) discard;
    vec3 deep = vec3(0.02, 0.10, 0.50);
    vec3 blue = vec3(0.12, 0.40, 1.0);
    vec3 light = vec3(0.55, 0.82, 1.0);
    vec3 gold = mix(vec3(1.0, 0.74, 0.28), tint.rgb, 0.35);
    vec3 col = deep;
    if (outline < 0.5) {
        if (id < 1.5) col = blue;
        else if (id < 2.5) col = light;
        else if (id < 3.5) col = gold * (1.0 + (glow - 1.0) * 0.5);
        else col = vec3(1.0) * glow;
    }
    ALBEDO = col;
    ALPHA = 0.95;
}
