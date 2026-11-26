// Sampling the painted forewing and swallowtail on a fixed grid preserves
// the silhouette during each flap. Each cell receives a single enamel colour.
shader_type spatial;
render_mode shading_model_unlit, cull_disabled;
uniform sampler2D wing_tex : source_color, filter_nearest, repeat_disable;

void fragment() {
    vec2 grid = vec2(18.0, 24.0);
    vec2 cell = floor(clamp(UV, vec2(0.0), vec2(0.9999)) * grid);
    vec4 wing = textureLod(wing_tex, (cell + 0.5) / grid, 0.0);
    float pale = step(0.39, wing.g / max(0.01, wing.r));
    vec3 pigment = mix(vec3(0.37, 0.012, 0.055), vec3(0.98, 0.067, 0.13), step(0.40, wing.r));
    ALBEDO = mix(pigment, vec3(1.25, 1.06, 0.81), pale);
    if (wing.a < 0.5) discard;
}
