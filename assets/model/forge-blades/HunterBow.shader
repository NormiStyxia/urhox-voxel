shader_type spatial;
render_mode shading_model_pbr, cull_back;
// Night readability (driven by WeaponRig from DayNight): at 1 a weak share of
// the albedo is self-lit and a cool rim traces the silhouette, so the weapon
// stays visible in the dark without glowing; existing glow is damped to match.
uniform float night_fill = 0.0;
// Binary RGB selects wood, bone, or cord. The remaining channel is leather.
// Alpha is a continuous growth coordinate across the swept cross-section.
uniform vec4 wood_color : source_color = vec4(0.300,0.190,0.140,1.0);
uniform vec4 bone_color : source_color = vec4(0.835,0.714,0.604,1.0);
uniform vec4 leather_color : source_color = vec4(0.200,0.130,0.110,1.0);
uniform vec4 string_color : source_color = vec4(0.600,0.522,0.471,1.0);
uniform float bend = 0.0;
varying vec3 rest;
void vertex() {
    rest = VERTEX;
    float k = clamp(abs(rest.y)*2.0,0.0,1.0);
    VERTEX.z -= bend*k*k;
    NORMAL = normalize(vec3(NORMAL.x, NORMAL.y + 4.0*bend*k*sign(rest.y)*NORMAL.z, NORMAL.z));
}
// Smooth value noise in growth-coordinate / axial space follows the curved limb.
float grain_hash(vec2 cell) {
    return fract(sin(dot(cell,vec2(127.1,311.7)))*43758.5453);
}
float fibre_noise(vec2 p) {
    vec2 i=floor(p);
    vec2 f=fract(p);
    vec2 u=f*f*(3.0-2.0*f);
    return mix(mix(grain_hash(i),grain_hash(i+vec2(1.0,0.0)),u.x),
               mix(grain_hash(i+vec2(0.0,1.0)),grain_hash(i+vec2(1.0)),u.x),u.y);
}
void fragment() {
    vec3 c = clamp(COLOR.rgb,0.0,1.0);
    vec3 w = c*(c*(c*0.305306011+0.682171111)+0.012522878);
    float leather = clamp(1.0-w.r-w.g-w.b,0.0,1.0);
    float cord = w.b*step(0.75,UV.x);
    float grain = COLOR.a;
    float height = UV.y;
    vec2 fibrespace=vec2(grain*40.5,height*2.4);
    float runout=0.68*fibre_noise(fibrespace)+0.32*fibre_noise(fibrespace*2.7);
    float drift=sin(22.0*rest.y+2.2*sin(9.0*height));
    float rings=sin(grain*122.0+3.1*runout);
    float fibres=sin(285.0*grain+0.6*drift+2.0*runout);
    float streak=0.5+0.5*sin(grain*31.0+1.8*runout+0.9*drift);
    vec3 heart=wood_color.rgb*vec3(0.62,0.58,0.56);
    vec3 sap=wood_color.rgb*vec3(1.28,1.18,1.06);
    vec3 wood=mix(heart,sap,smoothstep(0.25,0.85,streak))*(0.90+0.16*runout+0.05*rings+0.03*fibres);
    // Perturb the normal across the local lamination direction and preserve unit length.
    vec3 axis=normalize(MODEL_NORMAL_MATRIX*vec3(0.26,0.0,1.0));
    vec3 tangent=axis-dot(axis,NORMAL)*NORMAL;
    NORMAL=normalize(NORMAL+0.006*w.r*tangent*cos(285.0*grain+0.6*drift+2.0*runout));
    float striae = sin(28.0*grain+1.3*sin(57.0*rest.y));
    float pores = sin(grain*110.0+rest.y*38.0)*sin(rest.x*371.0-rest.z*120.0);
    vec3 bone = bone_color.rgb*(0.96+0.09*striae+0.04*pores);
    float hide = sin(1510.0*rest.x+127.0*rest.y)*sin(1190.0*rest.z-711.0*rest.y);
    float crease = sin(220.0*rest.y+6.283185*grain);
    float lace_a = abs(fract(rest.y*34.0+grain*2.0)-0.5);
    float lace_b = abs(fract(rest.y*34.0-grain*2.0)-0.5);
    float lace = 1.0-smoothstep(0.05,0.11,min(lace_a,lace_b));
    vec3 strap = leather_color.rgb*(0.92+0.07*hide+0.12*crease);
    strap = mix(strap*0.55, leather_color.rgb*vec3(1.55,1.40,1.25), lace);
    float ply = sin(2250.0*rest.y+6.283185*grain);
    vec3 flax = string_color.rgb*(0.93+0.13*ply);
    vec3 v = CAMERA_POSITION_WORLD-VERTEX;
    float ndv = clamp(dot(normalize(NORMAL),v/max(length(v),0.00001)),0.0,1.0);
    float fres = pow(1.0-ndv,3.0);
    // Dark silhouette edge (painted-outline read of the concept art) instead of a bright fresnel wash.
    float ink = smoothstep(0.55,0.95,1.0-ndv);
    ALBEDO = (wood*w.r+bone*w.g+strap*leather+flax*cord)*(1.0-0.5*ink*(1.0-cord));
    ROUGHNESS = (0.48+0.06*streak)*w.r+(0.60+0.03*striae)*w.g+(0.81+0.035*hide)*leather+(0.87+0.02*ply)*cord;
    // All four partitions are dielectrics, including the pale ferrules.
    METALLIC = 0.0;
    SPECULAR = 0.21*w.r+0.32*w.g+0.14*leather+0.09*cord;
    EMISSION = vec3(0.0);
    {
        vec3 nf_n = normalize(NORMAL);
        vec3 nf_v = normalize(CAMERA_POSITION_WORLD - VERTEX);
        float nf_rim = pow(1.0 - clamp(dot(nf_n, nf_v), 0.0, 1.0), 3.0);
        vec3 nf_base = max(ALBEDO, vec3(0.04));
        EMISSION = EMISSION * (1.0 - 0.45 * night_fill)
                 + night_fill * (nf_base * 0.16 + mix(nf_base, vec3(0.55, 0.65, 0.85), 0.5) * nf_rim * 0.22);
    }
}
