// 剑特效面片：一张扁平的卡通刀光，硬边、几档蓝白色阶、沿挥砍方向拉长的条纹。
// 顶点色不是颜色而是数据：r = 寿命进度 0..1，g = 形状（0 刀光带 / 0.25 破风锥壳 / 0.5 尖刺爆闪 / 1 梭形薄片），
// b = 随机种子，a = 亮度。g 略高于 0 / 0.25 的值（0.06 / 0.31）是同一形状的“条纹”版本：
// 沿 UV.x（米）每 stripe_len 换一档 stripe0 → stripe1 → stripe2 的颜色，描边和白芯照旧。
// 色阶由材质给（deep / mid / light），同一套形状可以出蓝色近战、紫色弓、蓝金法器。刀光带的 UV.x 是沿轨迹的米数，UV.y 是 0 内缘 .. 1 外缘。
// 锥壳的 UV.x 同样是沿路径的米数，UV.y 是绕轴一圈 0..1；它读真实法线算掠射角。
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;

uniform float glow = 1.9;
uniform float cells = 22.0;   // 横向像素格数：边缘按格子阶梯走，不做柔边
uniform vec3 deep_col = vec3(0.02, 0.10, 0.55);
uniform vec3 mid_col = vec3(0.08, 0.34, 1.0);
uniform vec3 light_col = vec3(0.45, 0.78, 1.0);
uniform vec3 core_col = vec3(1.0, 1.0, 1.0);
uniform vec3 stripe0 = vec3(0.08, 0.34, 1.0);
uniform vec3 stripe1 = vec3(0.45, 0.78, 1.0);
uniform vec3 stripe2 = vec3(1.0, 1.0, 1.0);
uniform float stripe_len = 0.45;

float h21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = h21(i);
    float b = h21(i + vec2(1.0, 0.0));
    float c = h21(i + vec2(0.0, 1.0));
    float d = h21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// 四档色阶：白芯 → 浅色 → 主色 → 深色描边。过渡留宽度——硬 step 在面片正对镜头、
// 带宽整个铺开时，色阶交界会读成一道折棱
vec3 ramp(float k, float power) {
    vec3 col = deep_col;
    col = mix(col, mid_col, smoothstep(0.18, 0.32, k));
    col = mix(col, light_col, smoothstep(0.46, 0.62, k));
    col = mix(col, core_col * (1.0 + (glow - 1.0) * power), smoothstep(0.74, 0.88, k));
    return col;
}

void fragment() {
    float age = COLOR.r;
    float shape = COLOR.g;
    float seed = COLOR.b;
    float power = COLOR.a;
    float keep = 0.0;
    float k = 0.0;
    if (shape < 0.125) {
        // 刀光带：出生时整片发白，前 40% 寿命保持完整；之后内侧被条纹撕开，往外缘退，最后只剩外缘一线
        float t = clamp((age - 0.4) / 0.6, 0.0, 1.0);
        float s = floor(UV.x * 36.0) / 36.0;
        float v = (floor(UV.y * cells) + 0.5) / cells;
        float streak = vnoise(vec2(s * 2.4 + seed * 17.0, v * 6.0)) * 0.7
                     + vnoise(vec2(s * 7.0 + seed * 5.0, v * 13.0 + 3.1)) * 0.3;
        keep = smoothstep(-0.03, 0.03, streak * 0.55 + v * 0.9 - (0.12 + t * 1.33));
        k = v + (streak - 0.5) * 0.28 - t * 0.45 + (1.0 - smoothstep(0.0, 0.14, age)) * 0.6;
        // 最外一格压成蓝色描边，白芯在浅色地面上才读得出来
        k = mix(k, 0.3, step(1.0 - 1.5 / cells, v));
    } else if (shape < 0.375) {
        // 破风锥壳：掠射角（轮廓）处最亮，正对视线的壳面镂空，所以侧看是一圈描边的锥形，
        // 顺着突进方向看是一圈圈套着的环。前 40% 寿命完整，之后条纹从壳面向轮廓收，最后只剩轮廓一线。
        float t = clamp((age - 0.4) / 0.6, 0.0, 1.0);
        vec3 view = normalize(CAMERA_POSITION_WORLD - VERTEX);
        float rim = 1.0 - abs(dot(normalize(NORMAL), view));
        rim = floor(rim * 9.0 + 0.5) / 9.0;
        float s = floor(UV.x * 24.0) / 24.0;
        float v = floor(UV.y * 16.0) / 16.0;
        float streak = vnoise(vec2(s * 2.6 + seed * 17.0, v * 9.0)) * 0.7
                     + vnoise(vec2(s * 8.0 + seed * 5.0, v * 17.0 + 3.1)) * 0.3;
        // 条纹版（贯穿箭）是一条细长的实心光束，不镂空：只在寿命后段撕开
        float solid = (shape > 0.29) ? 0.45 : 0.0;
        keep = smoothstep(-0.03, 0.03, rim + solid + streak * 0.35 + power * 0.15 - (0.34 + t * 1.15));
        k = rim * 0.8 + power * 0.3 + (streak - 0.5) * 0.25 - t * 0.45 + (1.0 - smoothstep(0.0, 0.14, age)) * 0.5;
        // 最外一阶压成蓝色描边，白芯在亮背景上才读得出来
        k = mix(k, 0.3, step(0.95, rim));
    } else if (shape < 0.75) {
        // 尖刺爆闪：长短交替的尖角，寿命后段从中心向外掏空
        float c = cells * 0.75;
        vec2 p = (floor((UV * 2.0 - 1.0) * c) + 0.5) / c;
        float r = length(p);
        float turn = atan(p.y, p.x) / 6.2831853 * 8.0 + seed;
        float w = abs(fract(turn) - 0.5) * 2.0;
        float len = mix(0.55, 1.0, h21(vec2(floor(turn), seed * 9.0 + 1.7)));
        float edge = mix(0.30, len, pow(w, 1.6 + age * 4.0));
        float hole = max(0.0, age * 1.7 - 0.6) * edge;
        keep = step(r, edge) * step(hole, r);
        k = 1.0 - r / max(edge, 0.001) * 0.85 - age * 0.25;
    } else {
        // 梭形薄片：头粗尾尖，寿命越大越细，从尾部先消失
        float u = (floor(UV.x * cells * 2.0) + 0.5) / (cells * 2.0);
        float w = abs(UV.y * 2.0 - 1.0);
        float body = pow(1.0 - abs(u * 2.0 - 1.0), 0.7) * (1.0 - age * age);
        keep = step(w, body) * step(age * 1.25 - 0.25, u);
        k = 1.0 - w / max(body, 0.001) * 0.9;
    }
    if (keep < 0.5) discard;
    vec3 col = ramp(k, power);
    bool striped = (shape > 0.04 && shape < 0.125) || (shape > 0.29 && shape < 0.375);
    if (striped) {
        // 条纹：主体按段换色，最外一阶描边和最亮的白芯保留
        float band = mod(floor(UV.x / stripe_len + seed * 3.0), 3.0);
        vec3 sc = band < 0.5 ? stripe0 : (band < 1.5 ? stripe1 : stripe2);
        float body = smoothstep(0.08, 0.18, k) * (1.0 - smoothstep(0.90, 0.97, k));
        col = mix(col, sc * (1.0 + (glow - 1.0) * power * step(1.5, band) * 0.5), body);
    }
    ALBEDO = col;
    ALPHA = 0.95;
}
