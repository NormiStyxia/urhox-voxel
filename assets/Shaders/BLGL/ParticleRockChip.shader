// 石屑粒子：无贴图、不透明镂空。每片是一块不规则的多边形薄片，两个明暗面加一圈暗边。
shader_type spatial;
render_mode shading_model_particle_unlit, cull_disabled;

varying float seed;

float side(vec2 p, float s, float i) {
    float ang = s * 6.2831 + i * 1.2566 + sin(s * 40.0 + i * 2.3) * 0.35;
    float rad = 0.50 + 0.26 * fract(sin(s * 91.7 + i * 12.9898) * 43758.5453);
    return dot(p, vec2(cos(ang), sin(ang))) - rad;
}

void vertex() {
    seed = INSTANCE_CUSTOM.x;
}

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float d = max(max(side(p, seed, 0.0), side(p, seed, 1.0)),
        max(max(side(p, seed, 2.0), side(p, seed, 3.0)), side(p, seed, 4.0)));
    float a0 = seed * 6.2831 + 0.9;
    float facet = step(0.0, dot(p, vec2(cos(a0), sin(a0))) + 0.12);
    float rim = step(-0.14, d);
    // 粒子只给明度；石色在这里定，所有石屑同一个色相
    ALBEDO = COLOR.rgb * vec3(1.0, 0.86, 0.78) * mix(0.70, 1.08, facet) * mix(1.0, 0.76, rim);
    ALPHA = step(d, 0.0) * COLOR.a;
    ALPHA_SCISSOR_THRESHOLD = 0.5;
}
