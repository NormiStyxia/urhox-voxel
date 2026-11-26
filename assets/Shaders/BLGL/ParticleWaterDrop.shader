// 程序化水滴粒子：无贴图。小圆点 + 亮心，叠加混合，用于瀑布落底和唇口飞溅。
shader_type spatial;
render_mode shading_model_particle_unlit, blend_add, depth_draw_never, cull_disabled;

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float r = length(p);
    float core = clamp(1.0 - smoothstep(0.10, 0.85, r), 0.0, 1.0);
    core = core * core;
    ALBEDO = COLOR.rgb * core;
    ALPHA = COLOR.a * core;
}
