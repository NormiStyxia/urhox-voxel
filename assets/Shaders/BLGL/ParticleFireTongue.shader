// 程序化火舌粒子：竖长面片上的泪滴形火苗，底部白热、尖端撕裂，叠加发光。
shader_type spatial;
render_mode shading_model_particle_unlit, blend_add, depth_draw_never, cull_disabled;

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    // UV.y=0 在面片上端：t=0 底部，t=1 尖端
    float t = clamp(1.0 - UV.y, 0.0, 1.0);
    float sway = sin(t * 5.0 - TIME * 9.0 + p.x * 2.0) * 0.18 * t;
    float width = mix(0.85, 0.08, pow(t, 0.8));
    float x = abs(p.x + sway) / max(width, 0.02);
    float tear = sin(t * 14.0 - TIME * 13.0) * sin(p.x * 7.0 + TIME * 5.0) * 0.25 * t;
    float body = 1.0 - smoothstep(0.35, 1.0, x + tear);
    body *= smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.75, 1.0, t));
    float core = (1.0 - smoothstep(0.0, 0.45, x)) * (1.0 - smoothstep(0.1, 0.55, t));
    ALBEDO = COLOR.rgb * body + vec3(1.0, 0.85, 0.55) * core * 0.6;
    ALPHA = COLOR.a * body;
}
