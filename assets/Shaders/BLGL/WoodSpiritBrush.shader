shader_type spatial;
render_mode shading_model_unlit, blend_mix, cull_disabled, depth_draw_never;
uniform float phase = 0.0;
uniform float lane = 0.0;

void fragment() {
    // The geometry is the swept contact zone. Only the travelling crest and its
    // afterglow animate; the entire reachable floor stays marked from frame one.
    vec2 p = vec2((UV.x-0.5)*2.0, UV.y);
    float depth = mix(length(vec2(p.x*0.60,p.y)), p.y, lane);
    float t = clamp(phase,0.0,1.0);
    float front = 0.05+0.98*t*(2.0-t);
    float crest = 1.0-smoothstep(0.012,0.048,abs(depth-front));
    float tail = smoothstep(-0.16,-0.035,depth-front)*(1.0-smoothstep(-0.035,0.0,depth-front));
    float hold = smoothstep(0.74,0.98,t);
    vec3 fill = mix(vec3(0.59,0.065,0.045),vec3(0.83,0.20,0.075),t*0.53+tail*0.35);
    ALBEDO = mix(fill,vec3(1.0,0.78,0.37),crest*0.94);
    ALPHA = 0.37+0.12*hold+0.13*tail+0.31*crest;
}
