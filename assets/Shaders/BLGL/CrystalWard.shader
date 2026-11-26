// One constant UV per voxel: palette slot (lattice, vermilion, gold) and
// distance from the hex centre. All empty cells are holes in the mesh.
shader_type spatial;
render_mode shading_model_unlit, cull_disabled;
uniform vec2 impact = vec2(0.0, 0.0);

void fragment() {
    float r = UV.y;
    float edge = step(0.5, UV.x);
    float beat = floor(TIME * 5.0);
    float scan = mod(floor(r * 8.0) - beat, 7.0);
    vec3 crimson = vec3(0.51, 0.016, 0.048);
    vec3 gold = vec3(1.36, 0.55, 0.13);
    vec3 ivory = vec3(1.55, 1.25, 0.85);
    vec3 ink = mix(crimson, gold, step(1.5, UV.x));
    float spark = 1.0 - step(1.0, scan);
    float hit = impact.y * (1.0 - step(0.42, impact.x));
    float wave = impact.y * (1.0 - step(0.25, abs(r - impact.x * 1.70)));
    float facet = 0.66 + 0.34 * step(0.18, dot(normalize(NORMAL), vec3(0.31, 0.80, 0.51)));
    ALBEDO = mix(ink * (0.78 + 0.35 * spark), ivory, max(hit, wave)) * facet;
    if (edge < 0.5 && scan < 2.0 && impact.y < 0.01) discard;
}
