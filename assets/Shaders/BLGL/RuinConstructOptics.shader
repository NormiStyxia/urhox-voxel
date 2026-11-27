// Atlas for the rune stamps, procedural floor and discharge passes for the projector.
shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;
uniform sampler2D optics_tex : filter_nearest, repeat_disable;
uniform float stamp = 0.0;
uniform float exposure = 0.0;
uniform float runs = 1.0;
uniform float coverage = 1.0;
// Pass 0 is the authored atlas. The two projection passes use SwordSheet's
// stepped value noise. Their clock comes from the cast, so interruption freezes nothing.
uniform float pass_id = 0.0;
uniform float clock_s = 0.0;
uniform float tear = 0.0;
uniform float span_m = 1.0;
uniform float flash = 0.0;
float hash21(vec2 p) {
    p = fract(p * vec2(123.34,456.21));
    p += dot(p,p+45.32);
    return fract(p.x*p.y);
}
float vnoise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash21(i),hash21(i+vec2(1.0,0.0)),f.x),
               mix(hash21(i+vec2(0.0,1.0)),hash21(i+vec2(1.0)),f.x),f.y);
}
void fragment() {
    if (pass_id > 1.5) {
        // UV.x is physical distance along the floor. The two outer rails are geometry.
        float lat=abs(UV.y*2.0-1.0);
        float arrow=step(0.58,fract(floor(UV.x*48.0)/48.0*2.15 + lat*.54-clock_s*4.8));
        vec3 red=mix(vec3(.58,.009,.038),vec3(1.35,.035,.065),arrow);
        ALBEDO=mix(red,vec3(1.8,1.5,1.5),flash*(.55+.45*arrow));
        ALPHA=.53+.34*arrow+.12*flash;
    } else if (pass_id > .5) {
        float x=floor(UV.x*span_m*44.0)/44.0;
        float y=(floor(UV.y*32.0)+.5)/16.0-1.0;
        float scroll=x*2.8-clock_s*13.0;
        float grain=vnoise(vec2(scroll,y*4.0))*.68 + vnoise(vec2(scroll*2.7,y*11.0))*.32;
        float lat=abs(y+(grain-.5)*.17);
        if (lat > .84+.16*grain || (tear>0.0 && lat+(grain-.5)*.42 < tear*1.30)) discard;
        float band=lat+(grain-.5)*.34;
        vec3 col=vec3(1.0)*2.4;
        if (band>.27) col=vec3(.34,1.05,1.32);
        if (band>.51) col=vec3(.015,.42,1.35);
        if (band>.73) col=vec3(.013,.055,.17);
        ALBEDO=col;
        ALPHA=1.0-tear*.35;
    } else {
        vec2 p = vec2(fract(clamp(UV.x, 0.0, 0.99999) * runs), clamp(UV.y, 0.0, 0.99999));
        vec2 cell = floor(p * 64.0);
        vec2 atlas = (vec2(exposure, stamp) * 64.0 + cell + 0.5) / vec2(512.0,384.0);
        vec4 ink = textureLod(optics_tex, atlas, 0.0);
        float brush = fract((cell.x * 5.0 + cell.y * 11.0 + floor(cell.y / 3.0)) / 19.0);
        if (ink.a < 0.01 || brush >= coverage) discard;
        ALBEDO = ink.rgb;
        ALPHA = ink.a;
    }
}
