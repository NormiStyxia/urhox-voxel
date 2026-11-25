// 岩尘粒子：无贴图。粗颗粒的团块轮廓 + 分级衰减，上亮下暗；颜色与透明度来自粒子。
shader_type spatial;
render_mode shading_model_particle_unlit, blend_mix, depth_draw_never, cull_disabled;

varying float seed;

float h21(vec2 p) {
    p = fract(p * vec2(0.1031, 0.1030));
    p += dot(p, p.yx + 33.33);
    return fract((p.x + p.y) * p.x);
}

void vertex() {
    seed = INSTANCE_CUSTOM.x;
}

void fragment() {
    vec2 g = floor(UV * 14.0);
    vec2 p = (g + 0.5) / 14.0 * 2.0 - 1.0;
    float n = h21(g + floor(seed * 97.0) * vec2(3.0, 7.0));
    float lump = h21(floor(g * 0.5) + floor(seed * 53.0) * vec2(5.0, 2.0));
    float r = length(p * vec2(1.0, 1.15)) + (lump - 0.5) * 0.55 + (n - 0.5) * 0.18;
    float body = 1.0 - smoothstep(0.35, 0.95, r);
    float a = floor(body * 4.0 + 0.5) / 4.0;
    float lit = 0.84 + 0.24 * clamp(-p.y * 0.8 + (lump - 0.5) * 0.6, -0.5, 0.7);
    ALBEDO = COLOR.rgb * lit;
    ALPHA = COLOR.a * a;
}
