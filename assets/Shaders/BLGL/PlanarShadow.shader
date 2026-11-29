// 室内吊灯下的角色投影：把角色网格从灯的位置投到地板平面上，画成一层半透明暗色。
// Web / 手机没有点光阴影（局部光阴影图集只在桌面开），这里用平面投影给出真实人形的影子。
// light_pos.xyz = 灯的世界坐标；floor_y.x = 地板高度，floor_y.y = 影子浓度；
// 同一 stencil 值只画一次，身体各部位重叠的地方不会叠黑。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never, world_vertex_coords, shadows_disabled;
stencil_mode read, write, compare_not_equal, 77;
uniform vec4 light_pos = vec4(0.0, 10.0, 0.0, 0.0);
uniform vec4 floor_y = vec4(0.0, 0.0, 0.0, 0.0);
varying float fade;
void vertex() {
    vec3 L = light_pos.xyz;
    float plane = floor_y.x + 0.015;
    // 顶点高于灯时（不会出现在室内角色上）钳住，避免投影翻到灯另一侧。
    float h = min(VERTEX.y, L.y - 0.05);
    float t = (L.y - plane) / max(L.y - h, 0.05);
    vec3 p = L + (vec3(VERTEX.x, h, VERTEX.z) - L) * t;
    // 影子越远越淡：脚下浓，被拉长到远处的头部淡。
    float reach = length(p.xz - VERTEX.xz);
    fade = 1.0 - smoothstep(0.4, 2.6, reach);
    VERTEX = vec3(p.x, plane, p.z);
}
void fragment() {
    ALBEDO = vec3(0.02, 0.012, 0.008);
    ALPHA = floor_y.y * (0.55 + 0.45 * fade);
}
