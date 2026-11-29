// Forge RGB selects steel / gilt / stone; residual coverage selects leather.
shader_type spatial;
render_mode shading_model_pbr, cull_back;
// Night readability (driven by WeaponRig from DayNight): at 1 a weak share of
// the albedo is self-lit and a cool rim traces the silhouette, so the weapon
// stays visible in the dark without glowing; existing glow is damped to match.
uniform float night_fill = 0.0;
uniform vec4 primary_color : source_color = vec4(0.78,0.84,0.93,1.0);
uniform vec4 secondary_color : source_color = vec4(0.84,0.65,0.36,1.0);
uniform vec4 grip_color : source_color = vec4(0.12,0.17,0.31,1.0);
uniform float steel_roughness = 0.27;
uniform float gold_roughness = 0.39;
uniform float reflection_strength = 0.14;
uniform float blade_base = 0.4455;      // model-space y where the blade leaves the guard
varying vec3 local_position;
varying vec3 local_normal;
void vertex() {
    local_position = VERTEX;
    local_normal = NORMAL;
}
void fragment() {
    float steel = COLOR.r;
    float gilt = COLOR.g;
    float hide = clamp(1.0 - steel - gilt - COLOR.b,0.0,1.0);
    // Only the baked face tone is sRGB. The material IDs are numerical weights.
    float s = clamp(COLOR.a,0.0,1.0);
    float tone = s*(s*(s*0.305306011+0.682171111)+0.012522878);
    float recess = step(0.30,UV.x);
    vec3 alloy = primary_color.rgb * mix(vec3(1.0),vec3(0.43,0.54,0.70),recess);
    // Blade read: cool flats, bright bevels, dark fuller; darker toward the guard.
    float blade = step(blade_base, local_position.y);
    float bevel = smoothstep(0.35, 0.75, abs(local_normal.x));
    float fuller = 1.0 - smoothstep(0.0025, 0.0065, abs(local_position.x));
    float along = smoothstep(blade_base, blade_base + 0.9, local_position.y);
    vec3 flats = primary_color.rgb * vec3(0.36, 0.43, 0.56) * (0.82 + 0.18 * along);
    vec3 blade_tone = mix(flats, primary_color.rgb, bevel) * (1.0 - 0.38 * fuller);
    alloy = mix(alloy, blade_tone, blade * (1.0 - recess));
    float grain_phase = local_position.y*680.0 + local_position.x*255.0 - local_position.z*195.0;
    float fibres = sin(grain_phase)*0.60 + sin(2.7*grain_phase + local_position.z*145.0)*0.40;
    vec3 view_d = CAMERA_POSITION_WORLD - VERTEX;
    float ink = smoothstep(0.55,0.95,1.0-clamp(dot(normalize(NORMAL),view_d/max(length(view_d),0.0001)),0.0,1.0));
    ALBEDO = min((alloy*steel + secondary_color.rgb*gilt + grip_color.rgb*hide*(1.0+0.08*fibres))*tone*(1.0-0.55*ink), vec3(0.92));
    METALLIC = steel*(0.86-0.30*blade*(1.0-bevel)*(1.0-recess))+gilt*0.73;
    float surface_roughness = clamp(steel*(steel_roughness+0.16*(1.0-tone))+gilt*gold_roughness+hide*(0.75+0.055*fibres),0.12,0.9);
    // The .51 face-tone band belongs to the machined heel and the ferrule rebate.
    // Keep that contact surface matte as the polished rim turns into the light.
    float contact = (1.0 - smoothstep(0.53, 0.58, COLOR.a)) * (1.0 - hide);
    ROUGHNESS = mix(surface_roughness + 0.16*blade*(1.0-bevel)*steel, 0.58, contact);
    SPECULAR = 0.55*steel + 0.48*gilt + 0.24*hide;
    vec3 n = normalize(NORMAL);
    vec3 view_delta = CAMERA_POSITION_WORLD - VERTEX;
    vec3 v = view_delta/max(length(view_delta),0.0001);
    float ndv = clamp(dot(n,v),0.0,1.0);
    vec3 r = 2.0*dot(n,v)*n-v;
    float rl = clamp(dot(r,MAIN_LIGHT_DIRECTION),0.0,1.0);
    float sky = smoothstep(-0.12,0.01,r.y)*0.5+smoothstep(0.46,0.56,r.y)*0.5;
    float fres = pow(1.0-ndv,3.5);
    vec3 steel_return = alloy*(sky*0.38+fres*0.30) + vec3(0.82,0.92,1.0)*pow(rl,110.0);
    vec3 gilt_return = secondary_color.rgb*(sky*0.27+fres*0.15+0.72*pow(rl,66.0));
    EMISSION = reflection_strength*(1.0-0.72*contact)*(steel*steel_return + gilt*gilt_return)*tone;
    {
        vec3 nf_n = normalize(NORMAL);
        vec3 nf_v = normalize(CAMERA_POSITION_WORLD - VERTEX);
        float nf_rim = pow(1.0 - clamp(dot(nf_n, nf_v), 0.0, 1.0), 3.0);
        vec3 nf_base = max(ALBEDO, vec3(0.04));
        EMISSION = EMISSION * (1.0 - 0.45 * night_fill)
                 + night_fill * (nf_base * 0.16 + mix(nf_base, vec3(0.55, 0.65, 0.85), 0.5) * nf_rim * 0.22);
    }
}
