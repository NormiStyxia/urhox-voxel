// 星陨龙息体素光柱：套在 Models/Box.mdl（-0.5..0.5）上。
//   * 轴向（Y）切成一节节光段，沿光束方向流动，段与段之间留暗缝
//   * 截面方向量化成像素格：中心白金高光、往外过渡到主色、最外一格深紫描边
//   * 视线掠射的侧面更透（菲涅尔反向），正面看像一根实心光柱，侧面看像能量体
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;

uniform vec4 core_color = vec4(1.0, 0.95, 0.8, 1.0);
uniform vec4 edge_color = vec4(0.6, 0.22, 1.0, 1.0);
uniform vec4 dark_color = vec4(0.12, 0.02, 0.25, 1.0);
uniform float intensity = 3.0;
uniform float fade = 1.0;
uniform float scroll = 0.0;
uniform float beam_len = 10.0;
uniform float seed = 0.0;
uniform float cells = 8.0;
uniform float flame = 0.0;

varying vec3 opos;

float h11(float n) { return fract(sin(n * 91.345 + seed * 7.1) * 47453.5453); }

void vertex() {
    opos = VERTEX;
}

void fragment() {
    vec3 a = abs(opos);
    float face = (a.x > a.z) ? opos.z : opos.x;
    // 截面像素格：0 = 中心，1 = 边
    if (flame > 0.5) {
        // World-length cells ride the jet. The broken outer tongues travel
        // independently of the narrow, nearly continuous white-hot spine.
        float along = floor((opos.y + 0.5) * beam_len * 9.0);
        float tick = floor(scroll * 28.0);
        float lateral = (floor((face + 0.5) * 16.0) + 0.5) / 8.0 - 1.0;
        float bend = 0.13 * sin(along * 0.23 - tick * 0.60);
        float d = abs(lateral - bend);
        float swirl = 0.5 + 0.5 * sin(along * 0.31 - tick * 0.67 + lateral * 4.6);
        float fringe = (0.48 + 0.46 * swirl) * (0.58 + 0.42 * smoothstep(0.0, 0.22, opos.y + 0.5));
        float spark = h11(floor(along / 3.0) - tick + floor(lateral * 4.0));
        vec3 hot = mix(core_color.rgb, vec3(1.20, 0.44, 0.05), smoothstep(0.06, 0.30, d));
        vec3 mantle = mix(vec3(0.51, 0.013, 0.005), vec3(1.04, 0.15, 0.012), swirl);
        ALBEDO = mix(hot, mantle, smoothstep(0.18, 0.65, d)) * (0.85 + 0.23 * spark);
        ALPHA = fade * (0.94 - 0.38 * d);
        if (d > fringe || (d > 0.43 && spark < 0.16) || abs(opos.y) > 0.497) discard;
    } else {
    float cl = floor((face + 0.5) * cells);
    float lat = abs((cl + 0.5) / cells - 0.5) * 2.0;
    float y = (opos.y + 0.5) * beam_len;
    float segLen = 0.4;
    float segF = y / segLen - scroll * 16.0;
    float seg = floor(segF);
    float gap = step(0.14, fract(segF));
    float segB = 0.75 + 0.25 * h11(seg);
    vec3 col;
    if (lat > 0.8) col = dark_color.rgb;
    else if (lat > 0.5) col = edge_color.rgb * intensity * 0.8;
    else if (lat > 0.22) col = mix(edge_color.rgb, core_color.rgb, 0.5) * intensity;
    else col = core_color.rgb * intensity * 1.3;
    col *= mix(0.45, 1.0, gap) * segB;
    float u = opos.y + 0.5;
    float ends = step(0.02, u) * step(u, 0.985);
    // 侧面掠射时边缘格更透
    float alpha = fade * ends * ((lat > 0.8) ? 0.75 : 0.95);
    float n = h11(seg * 13.0 + cl);
    if (n > fade * 1.1 || alpha < 0.02) discard;
    ALBEDO = col;
    ALPHA = alpha;
    }
}
