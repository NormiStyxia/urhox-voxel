shader_type spatial;
render_mode shading_model_pbr, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
// 神木岛溪流：体素风格水体。所有图案都量化到 1/8 米像素格（半米体素 = 4×4 像素），
// 色阶分档，顺流推进；泡沫和落水末端都是块状像素抖动，不出现平滑渐变。
// 顶点色：R=落水面，G=泡沫量（水面：岸边/台阶），B=落水总长/16 米。
// UV：水面为岛内 XZ 米数；落水为（横向米数，离唇口的下落米数）。
uniform sampler2D scene_color : hint_screen_texture, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform sampler2D mirror_color : hint_default_transparent, filter_linear, repeat_disable;
uniform float mirror_weight = 0.0;
uniform vec4 mirror_eye = vec4(0.0);
uniform vec3 mirror_right = vec3(0.0);
uniform vec3 mirror_up = vec3(0.0);
uniform vec3 mirror_forward = vec3(0.0);
uniform vec4 foot_wave1 = vec4(0.0);
uniform vec4 foot_wave2 = vec4(0.0);
uniform vec4 foot_wave3 = vec4(0.0);
uniform vec4 foot_wave4 = vec4(0.0);
// 线性 Zone 雾色 × 环境强度（随昼夜），A=天空捕获缺失时的替代权重。
uniform vec4 zone_fallback = vec4(0.0);
varying float fall;
varying float foam_amt;
varying float drop_len;
varying vec2 flow_uv;

const float PX = 8.0;

void vertex() {
    flow_uv=UV;
    fall=COLOR.r;
    foam_amt=COLOR.g;
    drop_len=COLOR.b*16.0;
}

float wh2(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
float vnoise(vec2 p) {
    vec2 i=floor(p); vec2 f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(wh2(i),wh2(i+vec2(1,0)),f.x),mix(wh2(i+vec2(0,1)),wh2(i+vec2(1,1)),f.x),f.y);
}
float depth_at(vec2 uv, mat4 inv_proj, sampler2D depth_map) {
    vec4 q=inv_proj*vec4(uv*2.0-1.0,texture(depth_map,uv).r,1.0);
    return abs(q.z)/max(abs(q.w),.00001);
}
// 脚步涟漪：一圈像素化的亮环。
float foot_ring(vec2 p, vec4 wave) {
    if (wave.w<=0.0) { return 0.0; }
    float r=length(p-wave.xy);
    float q=abs(r-.12-1.1*wave.z);
    return step(q,.07)*wave.w*(1.0-smoothstep(.1,1.3,wave.z));
}

void fragment() {
    vec2 px=floor(flow_uv*PX);
    vec2 pc=(px+.5)/PX;
    float isFall=step(.5,fall);
    // 环境光跟随昼夜：夜里水跟着暗下去，不再自己发白光。
    vec3 amb=min(zone_fallback.rgb,vec3(1.2));
    vec3 view_dir=normalize(CAMERA_POSITION_WORLD-VERTEX);

    vec3 albedo; float alpha; float foam; vec3 emit;
    float local_weight=0.0; vec3 local_light=vec3(0.0);

    if (isFall<.5) {
        // ---- 水面：顺流（-Z）推进的两层拉长噪声，量化成四档色阶 ----
        float t=TIME;
        float n1=vnoise(vec2(pc.x*1.6,pc.y*.7+t*1.25));
        float n2=vnoise(vec2(pc.x*3.1+7.3,pc.y*1.8+t*2.3));
        float f=n1*.62+n2*.38;
        float band=floor(clamp(f,0.0,.999)*4.0)/3.0;
        albedo=mix(vec3(.035,.17,.21),vec3(.15,.45,.48),band);
        // 流线高光：稀疏的亮像素顺流滑过，读出流向和速度。
        float glint=step(.80,vnoise(vec2(pc.x*5.0,pc.y*1.2+t*3.0)))*step(.55,wh2(px));
        albedo=mix(albedo,vec3(.62,.86,.84),glint*.75);
        // 泡沫：每格的泡沫量 vs 像素噪声，块状白边沿岸、在台阶上下翻动。
        float fn=vnoise(vec2(pc.x*4.0,pc.y*4.0+t*2.2))*.7+wh2(px+floor(t*5.0))*.3;
        foam=step(1.0-foam_amt,fn*.92+.04);
        foam=max(foam,foot_ring(flow_uv,foot_wave1)+foot_ring(flow_uv,foot_wave2)
            +foot_ring(flow_uv,foot_wave3)+foot_ring(flow_uv,foot_wave4));
        foam=min(foam,1.0);
        albedo=mix(albedo,vec3(.86,.95,.94),foam);
        // 折射：偏移也按像素格量化，水底石块会一格一格地晃。
        vec2 wob=vec2(vnoise(pc*2.0+t*.8),vnoise(pc*2.0-t*.8+5.0))-.5;
        vec3 vp=(VIEW_MATRIX*vec4(VERTEX,1.0)).xyz;
        float sd=abs(vp.z);
        vec2 bend=clamp(SCREEN_UV+.018*wob,vec2(.001),vec2(.999));
        if (depth_at(bend,INV_PROJECTION_MATRIX,scene_depth)<sd) { bend=SCREEN_UV; }
        float thick=clamp(depth_at(bend,INV_PROJECTION_MATRIX,scene_depth)-sd,0.0,6.0);
        vec3 transmit=exp(-vec3(1.1,.42,.30)*thick);
        float facing=clamp(view_dir.y,0.0,1.0);
        float fres=.02+.98*pow(1.0-facing,5.0);
        emit=texture(scene_color,bend).rgb*transmit*(1.0-fres)*.55*(1.0-foam)
            +albedo*amb*.30+foam*amb*.25;
        NORMAL=normalize(vec3(.06*(n2-.5),1.0,.06*(n1-.5)));
        if (mirror_weight>.001 && abs(VERTEX.y-mirror_eye.w)<.20) {
            vec3 on_plane=vec3(VERTEX.x,mirror_eye.w,VERTEX.z)-mirror_eye.xyz;
            float z=dot(mirror_forward,on_plane);
            vec2 capture=vec2(dot(mirror_right,on_plane),dot(mirror_up,on_plane))/max(z,.03)+.5;
            capture+=wob*.01;
            vec2 edge=min(capture,1.0-capture);
            float border=smoothstep(.006,.10,min(edge.x,edge.y))*smoothstep(.03,.5,z);
            vec3 present=vec3(VERTEX.x,mirror_eye.w,VERTEX.z)-CAMERA_POSITION_WORLD;
            float alignment=dot(present,on_plane)/max(length(present)*length(on_plane),.0001);
            vec4 sc=texture(mirror_color,clamp(capture,vec2(.001),vec2(.999)));
            float coverage=clamp(sc.a,0.0,1.0);
            local_weight=mirror_weight*border*smoothstep(.967,.997,alignment)*coverage*(1.0-foam);
            local_light=sc.rgb/max(coverage,.001);
        }
        alpha=1.0;
        ROUGHNESS=mix(.10,.6,foam); SPECULAR=.3;
    } else {
        // ---- 落水：每列像素自己的流速，竖向色块往下滚 ----
        float speed=3.0+1.6*wh2(vec2(px.x,3.0));
        float roll=floor((flow_uv.y-TIME*speed)*PX/2.0);
        float h=wh2(vec2(px.x,roll));
        float tone=floor(h*3.0)/2.0;
        albedo=mix(vec3(.16,.44,.50),vec3(.52,.80,.82),tone);
        float lip=1.0-step(.25,flow_uv.y);
        bool step_fall=drop_len<1.6;
        float ft=clamp(flow_uv.y/max(drop_len,.5),0.0,1.0);
        // 下半段含气发白；台阶小落水整体是翻白的水。
        float aer=step_fall ? .55 : smoothstep(.35,.85,ft);
        float white=step(1.0-aer,wh2(vec2(px.x,roll+17.0))*.9+.05);
        foam=max(lip,white);
        albedo=mix(albedo,vec3(.86,.95,.94),foam);
        alpha=.94;
        // 末端块状碎散：像素格随下落逐个消失，形成一串掉落的水块。
        if (!step_fall) {
            float keep=1.0-smoothstep(.50,1.0,ft);
            float cell=wh2(vec2(px.x,floor((flow_uv.y-TIME*speed)*PX)));
            alpha*=step(1.0-keep,cell);
        }
        emit=albedo*amb*.55;
        NORMAL=normalize(NORMAL+vec3(0.0,.04*(tone-.5),0.0));
        ROUGHNESS=.35; SPECULAR=.4;
    }
    float fallback_weight=(1.0-local_weight)*zone_fallback.a;
    float weight=local_weight+fallback_weight;
    RADIANCE=vec4((local_light*local_weight+zone_fallback.rgb*fallback_weight)/max(weight,.001),weight);
    ALBEDO=albedo;
    EMISSION=emit;
    METALLIC=0.0;
    ALPHA=alpha;
}
