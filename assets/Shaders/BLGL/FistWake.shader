// 岩甲巨兽横扫的拳风：沿右拳划过的那段弧扬起的一层石尘带。
// 颜色全部来自顶点色（每帧按样本年龄衰减），这里只做粗颗粒和边缘软化，
// 让它像被拳带起来的土，而不是一块干净的半透明片。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;

uniform float light = 1.0;

float grain(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
    // 横向（UV.x）是带的宽度方向，纵向（UV.y）沿挥拳方向。
    // 中段实、两侧被颗粒咬碎，整体轮廓不规整。
    vec2 cell = floor(UV * vec2(22.0, 9.0));
    float g = grain(cell + floor(UV.y * 2.0));
    float body = 1.0 - abs(UV.x - 0.55) * 1.1;
    float mask = step(0.18, g * 0.75 + body * 0.55);
    vec3 c = COLOR.rgb * light;
    ALBEDO = c * c;
    ALPHA = COLOR.a * mix(0.55, 1.0, mask);
}
