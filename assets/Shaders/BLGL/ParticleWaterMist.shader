// 程序化水雾粒子：无贴图。柔和的圆团 + 缓慢翻滚的明暗，用于瀑布落点的白雾。
shader_type spatial;
render_mode shading_model_particle_unlit, blend_mix, depth_draw_never, cull_disabled;

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float n = sin(p.x * 5.0 + TIME * 1.1) * sin(p.y * 4.0 - TIME * 1.6);
    float r = length(p) + n * 0.16;
    float a = clamp(1.0 - smoothstep(0.15, 1.0, r), 0.0, 1.0);
    a = a * a * (0.85 + 0.15 * n);
    ALBEDO = COLOR.rgb * (0.92 + 0.10 * n);
    ALPHA = COLOR.a * a;
}
