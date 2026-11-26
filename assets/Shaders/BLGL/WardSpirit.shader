// Painted wings use 0..1 UVs; the folded silk uses 2..3 across its width
// and the fraction of its world-space lifetime remaining along its length.
shader_type spatial;
render_mode shading_model_pbr, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D wing_tex : source_color, filter_linear, repeat_disable;

void fragment() {
    vec3 light;
    float opacity;
    if (UV.x < 1.5) {
        vec4 wing = texture(wing_tex, UV);
        float markings = smoothstep(0.20, 0.70, wing.g / max(wing.r, 0.01));
        vec3 ivory = vec3(1.23, 1.10, 0.94);
        float flutter = 1.0 + 0.09 * sin(16.0 * TIME - UV.x * 2.0);
        light = mix(wing.rgb * vec3(1.46, 0.70, 0.83), ivory, markings) * flutter;
        opacity = wing.a * 0.94;
    } else {
        float u = UV.x - 2.0;
        float life = clamp(UV.y, 0.0, 1.0);
        float silk = smoothstep(0.0, 0.16, u) * (1.0 - smoothstep(0.81, 1.0, u));
        float fold = 0.5 + 0.5 * cos((u - 0.40) * 6.28);
        float gilt = (1.0 - smoothstep(0.012, 0.10, abs(u - 0.29))) * life;
        light = mix(vec3(0.39, 0.006, 0.035), vec3(1.18, 0.044, 0.12), fold)
              * (0.58 + 0.54 * life) + vec3(0.68, 0.34, 0.065) * gilt;
        opacity = silk * smoothstep(0.0, 0.90, life) * 0.76;
    }
    ALBEDO = light * 0.08;
    EMISSION = light;
    ROUGHNESS = 1.0;
    SPECULAR = 0.0;
    ALPHA = opacity;
}
