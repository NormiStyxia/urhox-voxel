// Silver ash, mother-of-pearl leaf, spun silk and a fine silver cord.
shader_type spatial;
render_mode shading_model_pbr, cull_back;
// Night readability (driven by WeaponRig from DayNight): at 1 a weak share of
// the albedo is self-lit and a cool rim traces the silhouette, so the weapon
// stays visible in the dark without glowing; existing glow is damped to match.
uniform float night_fill = 0.0;
uniform vec4 wood_color : source_color = vec4(0.50,0.55,0.64,1.0);
uniform vec3 paint_tint = vec3(1.0,1.0,1.0);
uniform vec4 leaf_color : source_color = vec4(0.91,0.93,0.99,1.0);
uniform vec4 grip_color : source_color = vec4(0.31,0.33,0.45,1.0);
uniform vec4 string_color : source_color = vec4(0.79,0.84,0.92,1.0);
uniform float bend = 0.0;
varying vec3 wood_pos;
void vertex() {
    wood_pos = VERTEX;
    float t = clamp(abs(VERTEX.y)*2.0,0.0,1.0);
    VERTEX.z -= bend*t*t;
}
void fragment() {
    vec3 c = clamp(COLOR.rgb,0.0,1.0);
    vec3 w = c*(c*(c*0.305306011+0.682171111)+0.012522878);
    float silk = clamp(1.0-w.r-w.g-w.b,0.0,1.0);
    vec3 n = normalize(NORMAL);
    vec3 v = normalize(CAMERA_POSITION_WORLD-VERTEX);
    vec3 reflected = reflect(-v,n);
    float rim = pow(1.0-clamp(dot(n,v),0.0,1.0),3.2);
    float glint = pow(clamp(dot(reflected,MAIN_LIGHT_DIRECTION),0.0,1.0),92.0);
    float sky = smoothstep(-0.34,0.67,reflected.y);
    float curve = wood_pos.x*320.0 + wood_pos.z*162.0 + 4.2*sin(wood_pos.y*32.0);
    float pores = pow(0.5+0.5*sin(curve*2.9+1.35*sin(curve*0.34+UV.y*25.0)),5.0);
    float latewood = 0.5+0.5*sin(curve+1.5*sin(UV.y*26.0));
    // Brushed silver pigment lies over the longitudinal grain, below the clear finish.
    // Twisted-branch read: deep blue-grey grooves between bright silver ridges.
    float groove = smoothstep(0.15,0.85,0.5+0.5*sin(curve*0.55+2.0*sin(UV.y*18.0)));
    vec3 ash = wood_color.rgb*paint_tint*mix(vec3(0.46,0.50,0.62),vec3(1.10,1.10,1.12),groove)*(0.88+0.16*latewood-0.10*pores);
    float vein = pow(0.5+0.5*sin(curve*1.12+UV.y*42.0),9.0);
    vec3 nacre = leaf_color.rgb*mix(vec3(0.58,0.62,0.78),vec3(1.0,0.99,0.96),sky);
    nacre *= 0.92+0.08*vein*smoothstep(0.0,0.35,UV.x);
    nacre *= 0.80;
    nacre += vec3(0.05,0.06,0.09)*rim + vec3(0.12)*glint;
    float warp = sin(wood_pos.y*3400.0+wood_pos.z*1190.0);
    float weft = sin(wood_pos.x*3210.0-wood_pos.y*1380.0);
    float overlap = smoothstep(0.02,0.31,COLOR.a)*(1.0-smoothstep(0.84,1.0,COLOR.a));
    vec3 cloth = grip_color.rgb*(0.57+0.46*overlap+0.06*warp*weft);
    vec3 silver = string_color.rgb*(0.65+0.32*sky+0.22*glint);
    float ink = smoothstep(0.55,0.95,1.0-clamp(dot(n,v),0.0,1.0));
    ALBEDO = (w.r*ash+w.g*nacre+silk*cloth+w.b*silver)*(1.0-0.55*ink*(1.0-w.b));
    METALLIC = 0.50*w.r+0.30*w.g+0.80*w.b;
    ROUGHNESS = 0.36*w.r+0.32*w.g+0.72*silk+0.29*w.b;
    SPECULAR = 0.50*w.r+0.62*w.g+0.32*silk+0.80*w.b;
    CLEARCOAT = 0.45*w.r;
    CLEARCOAT_ROUGHNESS = 0.16;
    EMISSION = rim*(0.022*w.r*wood_color.rgb+0.043*w.g*leaf_color.rgb+0.08*w.b*string_color.rgb);
    {
        vec3 nf_n = normalize(NORMAL);
        vec3 nf_v = normalize(CAMERA_POSITION_WORLD - VERTEX);
        float nf_rim = pow(1.0 - clamp(dot(nf_n, nf_v), 0.0, 1.0), 3.0);
        vec3 nf_base = max(ALBEDO, vec3(0.04));
        EMISSION = EMISSION * (1.0 - 0.45 * night_fill)
                 + night_fill * (nf_base * 0.16 + mix(nf_base, vec3(0.55, 0.65, 0.85), 0.5) * nf_rim * 0.22);
    }
}
