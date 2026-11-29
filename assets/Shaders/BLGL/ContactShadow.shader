// 室内灯下的角色软影：地面上一张拉长的椭圆暗斑，背离灯的方向延伸。
// UV (0..1)：u 横向，v 从脚下(0)到影子末端(1)。COLOR.a = 本张影子的浓度。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;
uniform float shadow_strength = 0.0;
void fragment() {
    vec2 q = vec2((UV.x - 0.5) * 2.0, UV.y * 2.0 - 0.35);
    // 脚下最浓、向末端变淡变宽，像点光下拉长的人影。
    float r = length(vec2(q.x / mix(0.55, 1.0, clamp(UV.y, 0.0, 1.0)), q.y / 1.35));
    float k = 1.0 - smoothstep(0.35, 1.0, r);
    float tail = 1.0 - 0.55 * smoothstep(0.2, 1.0, UV.y);
    ALBEDO = vec3(0.02, 0.012, 0.01);
    ALPHA = clamp(k * tail * COLOR.a * shadow_strength, 0.0, 0.85);
}
