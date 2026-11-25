// 裂地岩片：受光的层理古石。UV.y = 岩片内的相对高度（0 根部，1 尖端）。
// heat：根部裂隙里的地热余光；erode：从尖端往下崩碎；ground_y：地面以下不画。
shader_type spatial;
render_mode shading_model_pbr, cull_disabled;

uniform float heat = 0.0;
uniform float erode = 0.0;
uniform float ground_y = -1000.0;

varying vec3 opos;

float h31(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

void vertex() {
    opos = VERTEX;
}

void fragment() {
    float grain = h31(floor(opos * 16.0));
    float warp = h31(floor(opos * 4.0) + 17.0);
    // 斜向层理：每层一个色阶，层与层之间一道暗缝
    float bedc = opos.y * 5.5 + opos.x * 1.3 - opos.z * 0.8 + (warp - 0.5) * 1.4;
    float bed = floor(bedc);
    float seam = 1.0 - step(0.14, fract(bedc));
    float tone = h31(vec3(bed, 3.0, floor(UV.x * 31.0)));
    vec3 c = mix(vec3(0.42, 0.36, 0.33), vec3(0.63, 0.55, 0.50), tone);
    c *= 0.90 + 0.20 * grain;
    c = mix(c, vec3(0.24, 0.20, 0.19), seam * 0.85);
    float h = UV.y;
    // 新断口：尖端带一点发白的石粉
    c = mix(c, vec3(0.74, 0.66, 0.60), smoothstep(0.75, 1.0, h) * 0.35 * grain);
    ALBEDO = c * c;
    float low = 1.0 - smoothstep(0.05, 0.75, h);
    // 只有少数几道层缝里有余烬，不是每一道都亮
    float lit = step(0.62, h31(vec3(bed, 9.0, 1.0)));
    EMISSION = vec3(1.0, 0.20, 0.025) * seam * lit * heat * low * 1.7
        + vec3(1.0, 0.16, 0.012) * heat * 0.22 * (1.0 - smoothstep(0.0, 0.25, h));
    ROUGHNESS = 0.90;
    METALLIC = 0.0;
    SPECULAR = 0.30;
    float t = erode * 1.6 - (1.0 - h) * 0.6;
    ALPHA = step(t, h31(floor(opos * 9.0) + 5.0)) * step(ground_y, VERTEX.y);
    ALPHA_SCISSOR_THRESHOLD = 0.5;
}
