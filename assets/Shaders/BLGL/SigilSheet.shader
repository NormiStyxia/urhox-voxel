// 法器法阵：和剑气同一套做法——每一笔都有厚度，从笔画边缘到中心走一条色阶
// （深藏蓝描边 → 藏蓝 → 暗金 → 亮金芯），再叠一层沿圆周的条纹噪声，所以线条是“鎏金”的而不是平涂色块。
// 全部按像素格量化、硬边、程序化，不用贴图，放大到地面几米宽也不糊。
// 颜色取自角色外套的藏蓝和遗迹金饰的暗金。
// 出现：从圆心向外展开（reveal 0→1），展开的前沿亮一圈。
// 消失：先出现的先消失——从圆心向外按像素块撕开（fade 1→0），最后只剩外圈。
// variant：0 手印 / 1 地面范围圈（中间留空）/ 2 命中法阵 / 3 选中目标准星。方块 UV 0..1，圆心 0.5。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint = vec4(0.578, 0.262, 0.032, 1.0);
uniform float tint_mix = 0.0;    // 金色笔画向 tint 偏的比例（准星用它区分可碎 / 可回溯）
uniform float fade = 1.0;
uniform float reveal = 1.0;
uniform float spin = 0.0;        // 秒
uniform float variant = 0.0;
uniform float cells = 96.0;      // 直径方向的像素格数
uniform float glow = 1.25;

float h21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = h21(i);
    float b = h21(i + vec2(1.0, 0.0));
    float c = h21(i + vec2(0.0, 1.0));
    float d = h21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// 离笔画中心线 d、半宽 hw：中心 1 → 边缘 0
float stroke(float d, float hw) { return clamp(1.0 - d / hw, 0.0, 1.0); }

// 从圆心出发的一根指针
float hand(vec2 p, float ang, float len, float hw) {
    vec2 dir = vec2(cos(ang), sin(ang));
    float t = clamp(dot(p, dir), 0.0, len);
    return stroke(length(p - dir * t), hw);
}

// p：圆心为原点、半径为 1 的坐标。返回笔画强度 0..1（0 = 没有笔画）
float pattern(vec2 p, float r) {
    float a = atan(p.y, p.x);
    float u = fract(a / 6.2831853 + 1.0);
    float k = 0.0;
    if (variant > 2.5) {
        // 准星：外圈断成四段 + 四道向内的金色短刻 + 中心点
        float quad = abs(fract(u * 4.0 + 0.125) - 0.5);
        k = stroke(abs(r - 0.90), 0.075) * step(0.16, quad);
        if (quad > 0.40 && r > 0.56 && r < 0.80) k = max(k, 0.74);
        k = max(k, stroke(r, 0.13));
        return k;
    }
    // 外圈（粗）+ 内侧细圈
    k = stroke(abs(r - 0.92), 0.07);
    k = max(k, stroke(abs(r - 0.79), 0.036));
    // 符文带：深色底板上 14 个 3×3 的金色字形，慢慢转
    if (r > 0.615 && r < 0.745) {
        float ru = fract((a - spin * 0.22) / 6.2831853 + 1.0) * 14.0;
        float bx = floor(fract(ru) * 4.0);
        float by = floor((r - 0.615) / 0.13 * 3.0);
        float on = step(0.46, h21(vec2(floor(ru) * 3.0 + bx, by + 1.7))) * step(bx, 2.5);
        k = max(k, mix(0.16, 0.72, on));
    }
    if (variant > 0.5 && variant < 1.5) return k;
    // 分段环：六段，反向慢转
    float seg = fract((a + spin * 0.5) / 6.2831853 * 6.0 + 1.0);
    k = max(k, stroke(abs(r - 0.52), 0.045) * step(seg, 0.80));
    // 八角星：两个方框交叠
    float c1 = 0.40 / max(abs(cos(a)), abs(sin(a)));
    float a2 = a + 0.7853982;
    float c2 = 0.40 / max(abs(cos(a2)), abs(sin(a2)));
    k = max(k, stroke(min(abs(r - c1), abs(r - c2)), 0.036));
    // 时针 / 分针 + 轴心
    k = max(k, hand(p, spin * 1.3, 0.47, 0.042));
    k = max(k, hand(p, 1.0 - spin * 0.35, 0.30, 0.048));
    k = max(k, stroke(r, 0.12));
    return k;
}

void fragment() {
    vec2 g = (floor(UV * cells) + 0.5) / cells;
    vec2 p = (g - 0.5) * 2.0;
    float r = length(p);
    if (r > 1.0) discard;
    // 展开：只画到展开半径；撕开：从圆心向外成块退掉
    if (r > reveal * 1.03) discard;
    float t = 1.0 - clamp(fade, 0.0, 1.0);
    float block = h21(floor(g * cells * 0.5) + vec2(variant * 3.1, 7.7));
    if (block * 0.35 + r * 0.85 < t * 1.25) discard;
    float front = (1.0 - smoothstep(0.0, 0.12, reveal * 1.03 - r)) * step(reveal, 0.985);

    float k = pattern(p, r);
    float grain = vnoise(vec2(atan(p.y, p.x) * 5.0 + variant * 3.0, r * 15.0));
    // 线性空间的值：描边 sRGB(22,28,56) / 外套藏蓝 (52,64,120) / 金饰暗金 (200,140,50) / 亮金芯 (240,196,104)
    vec3 deep = vec3(0.008, 0.012, 0.040);
    vec3 navy = vec3(0.034, 0.051, 0.188);
    vec3 gold = mix(vec3(0.578, 0.262, 0.032), tint.rgb, tint_mix);
    vec3 core = mix(vec3(0.870, 0.552, 0.138), tint.rgb * 1.5 + 0.06, tint_mix) * glow;
    if (k < 0.001) {
        // 没有笔画：手印和命中法阵垫一层半透明的深藏蓝底，线条才压得住亮地面
        bool filled = variant < 0.5 || (variant > 1.5 && variant < 2.5);
        if (!filled || r > 0.92) discard;
        ALBEDO = mix(deep, navy * 0.6, step(0.56, grain)) + gold * front * 0.5;
        ALPHA = 0.62;
    } else {
        k = k + (grain - 0.5) * 0.24 + front * 0.5;
        vec3 col = deep;
        col = mix(col, navy, step(0.30, k));
        col = mix(col, gold, step(0.52, k));
        col = mix(col, core, step(0.84, k));
        ALBEDO = col;
        ALPHA = 0.96;
    }
}
