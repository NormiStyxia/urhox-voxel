// HomeGhostVoxel.shader — 家具摆放预览（半透明幽灵体素）
//
// 体素网格的顶点色只携带调色板索引，不能直接套普通 Alpha 材质（会乘出一片黑）。
// 这里按调色板取回家具原色，再叠加可放置(绿)/不可放置(红)的色调、扫描线与边缘光。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_back, depth_draw_never, world_vertex_coords;

uniform sampler2D palette_tex : filter_nearest, repeat_disable;
#include "res://Shaders/BLGL/Voxel/VoxelPalette.shaderinc"

uniform vec4 tint_color = vec4(0.36, 0.84, 0.65, 1.0);
uniform float base_alpha = 0.62;

varying vec3 wpos;
varying vec3 wnormal;

vec3 srgb_to_linear(vec3 c) {
    return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

void vertex() {
    wpos = VERTEX;
    wnormal = NORMAL;
}

void fragment() {
    float idx = voxel_palette_index(COLOR);
    vec3 albedo = srgb_to_linear(texture(palette_tex, voxel_palette_uv(idx, VOXEL_PALETTE_ALBEDO)).rgb);
    vec3 n = normalize(wnormal);
    // 简单的顶光明暗，让块面可辨
    float shade = 0.62 + 0.38 * clamp(n.y * 0.5 + 0.5, 0.0, 1.0) - 0.12 * abs(n.x);
    vec3 view_dir = normalize(CAMERA_POSITION_WORLD - wpos);
    float rim = pow(1.0 - clamp(dot(n, view_dir), 0.0, 1.0), 2.0);
    float scan = 0.85 + 0.15 * sin((wpos.y - TIME * 0.6) * 18.0 * 6.2831853);
    float pulse = 0.9 + 0.1 * sin(TIME * 4.0);
    vec3 body = mix(albedo * shade, tint_color.rgb, 0.38) * scan;
    ALBEDO = (body + tint_color.rgb * rim * 0.9) * pulse;
    ALPHA = clamp(base_alpha + rim * 0.3, 0.0, 1.0);
}
