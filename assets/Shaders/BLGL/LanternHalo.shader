// 灯笼光晕：每盏暖灯一张面向相机的柔和光斑（空气中被照亮的雾气），手机无体积雾时的主力氛围层。
// COLOR.rgb = 灯色，COLOR.a = 尺寸系数；UV 为卡片四角。深度测试保留，被木构挡住的部分自然消失。
shader_type spatial;
render_mode shading_model_unlit, blend_add, cull_disabled, depth_draw_never, world_vertex_coords;
uniform float halo_strength = 0.0;
uniform float halo_size = 2.6;
varying vec3 halo_color;
varying float halo_fade;
void vertex() {
    vec3 center = VERTEX;
    vec3 ray = CAMERA_POSITION_WORLD - center;
    float dist = max(length(ray), 0.001);
    ray /= dist;
    vec3 side = cross(vec3(0.0, 1.0, 0.0), ray);
    side = length(side) > 0.001 ? normalize(side) : vec3(1.0, 0.0, 0.0);
    vec3 up = cross(ray, side);
    float size = halo_size * (0.6 + 0.8 * COLOR.a);
    // 往相机方向推一点，避免光斑中心被灯罩体素自身的深度吃掉。
    VERTEX = center + ray * min(0.6, size * 0.3) + (side * (UV.x - 0.5) + up * (UV.y - 0.5)) * size * 2.0;
    halo_color = COLOR.rgb;
    // 灯芯太近时整盏淡出，片元再按实际位置拦住伸到镜头前的光晕。
    halo_fade = smoothstep(1.5, 5.0, dist) * (1.0 - smoothstep(90.0, 120.0, dist));
}
void fragment() {
    vec2 q = (UV - vec2(0.5)) * 2.0;
    float r2 = dot(q, q);
    // 两层衰减：近芯较亮、外圈很宽很淡，像暖雾里的灯晕，而不是发光圆片。
    float inner = exp(-r2 * 9.0);
    float outer = exp(-r2 * 2.6);
    float k = (inner * 0.55 + outer * 0.45) * (1.0 - smoothstep(0.85, 1.0, r2));
    float near_fade = smoothstep(1.5, 4.0, length(VERTEX - CAMERA_POSITION_WORLD));
    ALBEDO = halo_color * k * halo_strength * halo_fade * near_fade;
    ALPHA = 1.0;
}
