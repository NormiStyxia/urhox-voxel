shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// Engine screenread queue supplies this texture; it has no mip chain.
uniform sampler2D scene_color : hint_screen_texture;
uniform float blur_amount = 0.0;
uniform float flash_amount = 0.0;
uniform float dim_amount = 0.0;
uniform float screen_aspect = 1.777778;

void vertex() {
    // Documented backend-independent near-plane depth, including reverse Z.
    // The camera-child quad still supplies real geometry for frustum culling.
    Z_CLIP_SCALE = 0.0;
}

vec3 read_scene(vec2 uv) {
    return texture(scene_color, clamp(uv, vec2(0.001), vec2(0.999))).rgb;
}

void fragment() {
    vec2 uv = SCREEN_UV;
    vec2 radial = uv - vec2(0.5);
    float radius = length(radial * vec2(screen_aspect, 1.0));
    // The central aiming area is untouched by both blur and chromatic split.
    float edge = smoothstep(0.16, 0.66, radius);
    float strength = clamp(blur_amount, 0.0, 1.0) * edge;
    vec3 original = read_scene(uv);
    vec3 color = original;
    if (strength > 0.0001) {
        vec2 step_uv = radial * (0.035 * strength);
        // Seven real samples: symmetric radial streak, stable under camera motion.
        color = original * 0.28;
        color += read_scene(uv - step_uv) * 0.18;
        color += read_scene(uv + step_uv) * 0.18;
        color += read_scene(uv - step_uv * 2.0) * 0.12;
        color += read_scene(uv + step_uv * 2.0) * 0.12;
        color += read_scene(uv - step_uv * 3.0) * 0.06;
        color += read_scene(uv + step_uv * 3.0) * 0.06;
        vec2 split_uv = radial * (0.012 * strength * edge);
        // Offset only the edge's red/blue channels; preserve the blurred luminance.
        color.r += (read_scene(uv + split_uv).r - original.r) * 0.65;
        color.b += (read_scene(uv - split_uv).b - original.b) * 0.65;
        color = max(color, vec3(0.0));
    }
    float dim = clamp(dim_amount, 0.0, 1.0);
    color *= 1.0 - dim * (0.045 + 0.135 * edge);
    color *= mix(vec3(1.0), vec3(0.97, 0.99, 1.0), dim);
    // A short cool-white flash follows the camera cue, independent of blur.
    color = mix(color, vec3(0.78, 0.9, 1.0), clamp(flash_amount, 0.0, 1.0) * 0.65);
    ALBEDO = color;
    ALPHA = 1.0;
}
