// Lightweight continuous breath ribbons, distinct from the cinematic breath.
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;
uniform float strength = 0.0;
uniform float flame = 0.0;
void fragment() {
    float across = abs(UV.y*2.0-1.0);
    float core = 1.0-smoothstep(0.12,0.72,across);
    float flow = 0.72+0.28*sin(UV.x*38.0-TIME*22.0+UV.y*7.0);
    float ends = smoothstep(0.0,0.045,UV.x)*(1.0-smoothstep(0.88,1.0,UV.x));
    if (flame > 0.5) {
        // Quantized stripes advect along the jet. The hot spine stays
        // continuous while the orange tongues break up toward the tip.
        vec2 px = floor(UV * vec2(84.0, 16.0));
        float t = floor(TIME * 26.0);
        float pulse = sin(px.x * 0.43 - t * 0.90 + px.y * 0.61);
        float tongue = 0.5 + 0.5 * sin(px.x * 0.19 - t * 0.48 + sin(px.y + t * 0.17));
        float dist = abs((px.y + 0.5) * 0.125 - 1.0);
        float plume = 1.0 - smoothstep(0.54 + 0.17 * tongue, 0.92 + 0.06 * pulse, dist);
        float hot = 1.0 - smoothstep(0.13, 0.46 + 0.10 * pulse, dist + UV.x * 0.12);
        vec3 fire = mix(vec3(0.62, 0.035, 0.018), vec3(1.10, 0.24, 0.035), tongue);
        ALBEDO = mix(fire, vec3(1.28, 0.95, 0.60), hot);
        ALPHA = strength * ends * plume * (0.46 + 0.36 * hot + 0.12 * tongue);
    } else {
        ALBEDO = mix(vec3(0.12,0.48,0.68),vec3(0.65,0.9,1.0),core);
        ALPHA = (0.12+core*0.34)*flow*ends*strength*(1.0-across*across);
    }
}
