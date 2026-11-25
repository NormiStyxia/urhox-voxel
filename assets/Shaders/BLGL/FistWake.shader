// 岩甲巨兽横扫的拳风：沿右拳划过的弧拉出的一道琥珀色刃带。
// UV.x 横跨带宽（0 下沿，1 上沿），UV.y 是沿挥拳方向的弧长（米），COLOR.a 是这一段剩余的寿命（1 新，0 旧）。
// 不做整体淡出：旧的部分按格子一块块碎掉，先生成的先碎，方向和挥拳一致。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;

uniform float light = 1.0;

float h21(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
    float life = COLOR.a;
    vec2 q = vec2(floor(UV.x * 16.0), floor(UV.y * 9.0));
    float x = (q.x + 0.5) / 16.0;
    float n = h21(q);
    // 月牙截面：两头收尖，偏上沿最厚
    float prof = smoothstep(0.0, 0.30, x) * (1.0 - smoothstep(0.80, 1.0, x));
    // 顺着挥拳方向的拉丝：每一行明暗不同，有几行直接断开
    float row = h21(vec2(q.x, 7.0));
    float streak = 0.55 + 0.45 * row;
    float gap = step(0.16, h21(vec2(q.x, floor(UV.y * 2.5) + 3.0)));
    float body = prof * streak;
    float cut = 1.0 - life;
    float vis = step(cut * 1.08, body * 0.62 + n * 0.46) * gap;
    // 上沿一条亮芯，后面跟着一条细的副线
    float core = step(abs(x - 0.72), 0.075);
    float second = step(abs(x - 0.40), 0.035) * step(0.3, row);
    vec3 col = mix(vec3(0.90, 0.42, 0.08), vec3(1.0, 0.76, 0.22), body);
    col = mix(col, vec3(1.0, 0.95, 0.66), max(core, second * 0.7) * step(0.30, life));
    // 快碎掉的部分冷成暗橙
    col = mix(col, vec3(0.58, 0.22, 0.06), smoothstep(0.45, 1.0, cut));
    float lit = 0.72 + 0.28 * light;
    ALBEDO = col * col * lit;
    ALPHA = vis * mix(0.62, 0.96, max(body, core)) * smoothstep(0.0, 0.12, life) * COLOR.r;
}
