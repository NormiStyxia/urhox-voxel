// 程序化水雾粒子：无贴图。柔和的圆团 + 缓慢翻滚的明暗，用于瀑布落点的白雾。
shader_type spatial;
render_mode shading_model_particle_unlit, blend_mix, depth_draw_never, cull_disabled;

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    // 翻滚的轮廓：把亚像素噪声压到低幅，团块边缘才柔和，不会变成硬边白圆。
    float n = sin(p.x * 4.0 + TIME * 1.1) * sin(p.y * 3.4 - TIME * 1.6);
    float r = clamp(length(p) + n * 0.12, 0.0, 1.4);
    // 幂次衰减：中心亮、边缘一路平滑降到 0，没有 smoothstep 那种可见的圆边。
    float a = pow(clamp(1.0 - r, 0.0, 1.0), 2.6);
    a *= 0.88 + 0.12 * n;
    ALBEDO = COLOR.rgb * (0.94 + 0.08 * n);
    ALPHA = COLOR.a * a;
}
