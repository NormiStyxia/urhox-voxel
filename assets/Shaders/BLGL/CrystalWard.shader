// Each upright hex carries a centre-to-perimeter distance and local height.
// Both sides are visible through the open spaces between neighbouring plates.
shader_type spatial;
render_mode shading_model_pbr, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 ruby : source_color = vec4(0.75, 0.055, 0.13, 0.09);
uniform vec2 impact = vec2(0.0, 0.0); // elapsed fraction, directional strength

void fragment() {
    vec3 v = normalize(CAMERA_POSITION_WORLD - VERTEX);
    float grazing = pow(1.0 - clamp(abs(dot(normalize(NORMAL), v)), 0.0, 1.0), 3.0);
    float r = UV.x;
    float bevel = smoothstep(0.865, 0.972, r);
    float edge = smoothstep(0.954, 0.989, r);
    float etch = 1.0 - smoothstep(0.008, 0.027, abs(r - 0.823));
    float current = pow(0.5 + 0.5 * cos(UV.y * 5.1 - TIME * 2.6), 5.0);
    vec3 gold = vec3(1.19, 0.45, 0.085);
    vec3 crimson = vec3(0.98, 0.023, 0.076);
    vec3 platinum = vec3(1.30, 1.14, 0.88);
    vec3 rim = mix(gold, platinum, edge * (0.20 + current * 0.38));
    float t = impact.x;
    float hit = impact.y * (1.0 - smoothstep(0.06, 0.48, t));
    float wave = (1.0 - smoothstep(0.050, 0.19, abs(r - t * 1.75)))
               * impact.y * (1.0 - smoothstep(0.66, 1.0, t));
    float edge_hit = impact.y * smoothstep(0.28, 0.53, t) * (1.0 - smoothstep(0.65, 1.0, t));

    ALBEDO = mix(ruby.rgb * 0.33, rim * 0.22, bevel);
    ROUGHNESS = 0.06;
    METALLIC = 0.05;
    SPECULAR = 0.10 + 0.55 * max(bevel, grazing);
    EMISSION = crimson * (0.07 + current * 0.10 + grazing * 0.23 + etch * 0.70 + bevel * 0.47)
             + rim * edge * 1.85 + platinum * (hit * 1.15 + wave * 2.2 + edge_hit * bevel * 2.65);
    ALPHA = clamp(ruby.a + current * 0.026 + grazing * 0.14 + etch * 0.27 + bevel * 0.33 + edge * 0.49
                  + hit * 0.46 + wave * 0.55 + edge_hit * bevel * 0.46, 0.0, 0.97);
}
