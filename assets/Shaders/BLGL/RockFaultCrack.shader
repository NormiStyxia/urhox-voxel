// 岩甲巨兽的地面预警：地表被撑开的裂缝，缝底透出地热。UV 直接是米：
// mode 0 裂地带的一段（x 横向、y 沿攻击方向）；mode 1 横扫扇面（以巨兽为原点的地面坐标）。
// reveal：裂纹推进到哪；heat：缝底余烬；danger：判定范围那圈细缝烧起来的程度；fade：整体淡出。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;

uniform float mode = 0.0;
uniform float offset = 0.0;
uniform float reveal = 0.0;
uniform float heat = 0.0;
uniform float danger = 0.0;
uniform float flash = 0.0;
uniform float fade = 1.0;
uniform vec3 extent = vec3(0.88, 0.55, 0.15);
uniform float radius = 2.53;
uniform vec2 facing = vec2(0.0, 1.0);
uniform float ambient = 1.0;
// 面片按地表起伏铺开后会比这一段大一圈，超出的部分裁掉（mode 0）
uniform vec2 bounds = vec2(100.0, 100.0);

const float TEXEL = 20.0;

float h11(float n) {
    return fract(sin(n * 12.9898 + 3.7) * 437.585);
}

float zig(float z) {
    float s = floor(z * 2.2);
    return mix(h11(s), h11(s + 1.0), fract(z * 2.2)) * 0.5 - 0.25;
}

// 从主缝岔出去的一条短裂纹，越往外越细
float branch(vec2 p, float s) {
    float z0 = (s + 0.2 + 0.6 * h11(s + 11.0)) / 2.2;
    float sgn = h11(s + 23.0) > 0.5 ? 1.0 : -1.0;
    float len = 0.30 + 0.42 * h11(s + 37.0);
    float slope = (h11(s + 41.0) - 0.35) * 1.5;
    float t = (p.x - zig(z0)) * sgn;
    float on = step(0.0, t) * step(t, len);
    float d = abs(p.y - (z0 + t * slope));
    return on * step(d, 0.060 * (1.0 - t / len) + 0.022);
}

void fragment() {
    vec2 m = (floor(UV * TEXEL) + 0.5) / TEXEL;
    float grain = h11(floor(UV.x * TEXEL) * 7.0 + floor(UV.y * TEXEL) * 13.0);
    // 预警搏动：判定描边和缝底余烬一起一伏，闪的时候连细缝本身都变粗一点
    float pulse = clamp(flash, 0.0, 1.0);
    float crack = 0.0;
    float core = 0.0;
    float lip = 0.0;
    float glow = 0.0;
    float edge = 0.0;
    float fresh = 0.0;
    float cold = 0.0;
    float fill = 0.0;
    if (mode < 0.5) {
        vec2 p = vec2(m.x, m.y + offset);
        float seg = floor(p.y * 2.2);
        float cx = zig(p.y);
        float w = 0.075 + 0.070 * h11(seg + 7.0);
        float dm = abs(p.x - cx);
        crack = step(dm, w);
        core = step(dm, w * 0.34);
        lip = step(abs(p.x - cx - 0.075), w);
        crack = max(crack, max(branch(p, seg - 1.0), max(branch(p, seg), branch(p, seg + 1.0))));
        // 主缝旁边断断续续的细缝
        float sideOn = step(0.45, h11(seg + 31.0));
        float sx = cx + (0.40 + 0.2 * h11(seg + 5.0)) * (h11(seg + 3.0) > 0.5 ? 1.0 : -1.0);
        crack = max(crack, sideOn * step(abs(p.x - sx), 0.035) * step(0.2, fract(p.y * 2.2)));
        glow = exp(-dm * 6.0);
        // 判定范围：将要被顶起来的那块地面，四周先裂一圈细缝
        vec2 a = abs(m);
        // 每段完整的八角内边线，前后两条线都退进判定区一格，留出段间空隙。
        float oct = max(max(a.x - extent.x, a.y - extent.y),
            (a.x + a.y - (extent.x + extent.y - extent.z)) * 0.7071);
        fill = step(oct, 0.0);
        edge = fill * step(-0.078, oct);
        float along = (m.y + 0.575) / 1.15;
        fresh = step(along + abs(m.x) * 0.22 + grain * 0.07, reveal);
        float inb = step(abs(UV.x), bounds.x) * step(abs(UV.y), bounds.y);
        fresh *= inb;
        fill *= inb;
    } else {
        vec2 q = vec2(m.x * facing.y - m.y * facing.x, m.x * facing.x + m.y * facing.y);
        float r = length(q);
        float ang = atan(q.x, q.y);
        float cell = floor(ang * 7.0);
        float inside = step(abs(ang), 1.0472) * step(r, radius + 0.1);
        float rimR = radius - 0.16 + (h11(cell + 3.0) - 0.5) * 0.16;
        float dr = abs(r - rimR);
        float w = 0.085 + 0.05 * h11(cell + 9.0);
        crack = step(dr, w);
        core = step(dr, w * 0.45);
        lip = step(abs(r - rimR + 0.075), w);
        // 拳头将要犁过的地面：从外沿往里的刮痕
        float mid = (cell + 0.5) / 7.0 + (h11(cell + 17.0) - 0.5) * 0.06;
        float reach = radius * (0.35 + 0.40 * h11(cell + 29.0));
        float scrape = step(abs(ang - mid) * r, 0.045) * step(reach, r) * step(r, rimR);
        crack = max(crack, scrape);
        cold = scrape * (1.0 - step(dr, w));
        glow = exp(-dr * 6.0);
        float gap = step(0.22, h11(floor(r * 3.0) + 2.0));
        edge = step(abs(abs(ang) - 1.0472) * r, 0.050 + 0.025 * pulse) * gap * step(0.5, r) * step(r, radius);
        crack *= inside;
        core *= inside;
        lip *= inside * (1.0 - crack);
        glow *= inside;
        fill = step(abs(ang), 1.0472) * step(r, radius) * step(0.35, r);
        fresh = step((1.0472 - ang) / 2.0944 + grain * 0.05, reveal);
    }
    lip *= 1.0 - crack;
    float flick = 0.78 + 0.22 * sin(TIME * 9.0 + m.y * 14.0 + m.x * 5.0);
    vec3 ember = mix(vec3(0.78, 0.22, 0.07), vec3(1.0, 0.56, 0.20), core) * flick * (1.0 + 0.45 * pulse);
    vec3 col = vec3(0.11, 0.09, 0.09);
    float a = crack * 0.94;
    col = mix(col, ember, core * clamp(heat, 0.0, 1.0));
    // 刮痕只是暗的划痕，不发光
    col = mix(col, ember * 0.6, (crack - core) * (1.0 - cold) * clamp(heat - 0.6, 0.0, 1.0) * 0.45);
    // 朝光一侧被掀起的石沿
    col = mix(col, vec3(0.66, 0.61, 0.55) * ambient, lip);
    a = max(a, lip * 0.40);
    // 四周的细缝：平时是暗缝，快破土时烧成余烬色；闪的时候更红更实
    vec3 edgeCol = mix(vec3(0.11, 0.09, 0.09), mix(vec3(0.80, 0.24, 0.08), vec3(1.0, 0.20, 0.05), pulse) * flick, danger);
    float ea = edge * (1.0 - crack) * (0.45 + 0.25 * danger + 0.55 * pulse);
    col = mix(col, edgeCol, clamp(ea / max(a + ea, 0.001), 0.0, 1.0));
    a = max(a, ea);
    // 缝里漏到地表的暖光：只贴着缝边
    float spill = glow * glow * clamp(heat, 0.0, 1.6) * 0.22 * (1.0 - crack) * (1.0 + 1.6 * pulse);
    col = mix(col, vec3(0.85, 0.28, 0.08) * flick, clamp(spill / max(a + spill, 0.001), 0.0, 1.0));
    a = max(a, spill);
    a *= fresh;
    // 判定范围内一层碎格子状的红：跟着预警一明一暗，范围从第一拍起就完整可见
    float speck = step(0.50 - 0.30 * pulse, grain);
    float fa = fill * (1.0 - crack * fresh) * speck * (0.10 * danger + 0.36 * pulse);
    col = mix(col, vec3(1.0, 0.17, 0.07), clamp(fa / max(a + fa, 0.001), 0.0, 1.0));
    a = max(a, fa);
    if (mode < 0.5) {
        // 红底标出整块危险地面，暗底上的亮边在裂纹抵达前也可见。
        float bed = fill * danger;
        float wash = bed * (0.32 + 0.15 * pulse + 0.07 * grain);
        col = mix(col, vec3(0.91,0.12,0.065), wash * (1.0 - fresh * crack));
        a = max(a,wash);
        float rim = edge * danger;
        col = mix(col,vec3(1.0,0.32 + 0.16*pulse,0.12),rim);
        a = max(a,rim);
    }
    ALBEDO = col * col;
    ALPHA = a * fade;
}
