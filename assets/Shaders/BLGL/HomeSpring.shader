shader_type spatial;
render_mode shading_model_pbr, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
uniform sampler2D scene_color : hint_screen_texture, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform sampler2D mirror_color : hint_default_transparent, filter_linear, repeat_disable;
uniform float mirror_weight = 0.0;
uniform vec4 mirror_eye = vec4(0.0);
uniform vec3 mirror_right = vec3(0.0);
uniform vec3 mirror_up = vec3(0.0);
uniform vec3 mirror_forward = vec3(0.0);
// Island-local XZ, age in seconds, strength. Empty slots have zero strength.
uniform vec4 foot_wave1 = vec4(0.0);
uniform vec4 foot_wave2 = vec4(0.0);
uniform vec4 foot_wave3 = vec4(0.0);
uniform vec4 foot_wave4 = vec4(0.0);
// Linear Zone horizon and replacement weight while the sky probe is unavailable.
uniform vec4 zone_fallback = vec4(0.0);
// W=1 for voxel streams, whose vertex colours encode palette IDs and lack flow UVs.
uniform vec4 stream_frame = vec4(0.0);
// 水帘高度（米）。UV.y 直接存离唇口的垂直距离，流速与泡沫带不随落差变形。
uniform float fall_height = 9.8;
varying float cascade;
varying vec2 flow_uv;
varying float foam_bank;
varying float fall_foam;

vec2 phases(vec2 p, float t) {
    return vec2(dot(p,vec2(.86,1.25))-t*1.1, dot(p,vec2(-1.65,.92))+t*1.45);
}
void vertex() {
    flow_uv=UV;
    foam_bank=0.0;
    fall_foam=0.0;
    cascade=COLOR.r;
    if (stream_frame.w>1.5) {
        foam_bank=COLOR.g;
        VERTEX.y+=dot(sin(phases(VERTEX.xz,TIME)),vec2(.020,.008));
    } else if (stream_frame.w>0.5) {
        vec3 p=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz-stream_frame.xyz;
        cascade=1.0-step(0.5,abs(NORMAL.y));
        float id=floor(COLOR.r*255.0+0.5);
        foam_bank=step(26.5,id);
        flow_uv=cascade>0.5 ? vec2(abs(NORMAL.x)>0.5 ? p.z : p.x,p.y) : p.xz;
    } else {
        vec2 waves=sin(phases(UV,TIME));
        VERTEX.y+=dot(waves,vec2(.028,.012))*(1.0-cascade)*smoothstep(-16.0,-13.0,UV.y);
        // 水帘顶点带：R=帘体，G=泡沫。体素流（R 存调色板号）不进这个分支。
        fall_foam=cascade>0.5 ? step(0.5,COLOR.g) : 0.0;
    }
}
float depth_at(vec2 uv, mat4 inv_proj, sampler2D depth_map) {
    vec4 q=inv_proj*vec4(uv*2.0-1.0,texture(depth_map,uv).r,1.0);
    return abs(q.z)/max(abs(q.w),.00001);
}

// Two soft crests travel outwards. XY bends the normal/refraction and Z
// scatters a little light at the crest so it also reads away from the glint.
vec3 foot_ripple(vec2 p, vec4 wave) {
    if (wave.w<=0.0) { return vec3(0.0); }
    vec2 delta=p-wave.xy;
    float r=length(delta);
    float width=.065+.05*wave.z;
    float q=(r-.105-1.12*wave.z)/width;
    float trail=q+2.6;
    float lead=exp(-q*q);
    float echo=.46*exp(-trail*trail);
    float fade=wave.w*(1.0-smoothstep(.08,1.4,wave.z));
    return vec3(delta/max(r,.025)*(q*lead+trail*echo)*.44,lead+echo)*fade;
}
void fragment() {
    vec2 c=cos(phases(flow_uv,TIME));
    vec2 slope=c.x*.028*vec2(.86,1.25)+c.y*.012*vec2(-1.65,.92);
    vec2 wind=vec2(sin(flow_uv.y*4.0+flow_uv.x+TIME),cos(flow_uv.x*3.4-flow_uv.y+TIME*.8));
    slope+=.048*wind;
    vec3 ripple=vec3(0.0);
    if (cascade<.5) {
        ripple=foot_ripple(flow_uv,foot_wave1)+foot_ripple(flow_uv,foot_wave2)
            +foot_ripple(flow_uv,foot_wave3)+foot_ripple(flow_uv,foot_wave4);
        slope+=ripple.xy;
    }
    vec3 pool_normal=normalize(vec3(-slope.x,1.0,-slope.y));
    float strands=.5+.5*sin(flow_uv.x*9.0+sin(flow_uv.y*1.3+TIME*4.5));
    // 河道水渠的 UV 是米制，家园水帘是归一化 UV：先统一换算成"0.25 米一格"的列号。
    bool stream = stream_frame.w>0.5;
    float cellX = stream ? flow_uv.x*4.0 : flow_uv.x*13.0;
    if (stream) {
        // 顺流方向的行进条纹：沿 z 推进、横跨 x 起伏，水面才像在流，而不是一块花斑。
        float adv=flow_uv.y*1.15+TIME*1.7;
        strands=.5+.5*sin(flow_uv.x*2.6+sin(flow_uv.x*1.1+adv*.25)*.7+adv);
    }
    // 落差：家园水帘来自 uniform，水渠落水来自顶点色 B（单位 1/12 米）。取两者较大值，
    // 顶点色没写进来时也还能按默认落差算，不会把 alpha 乘成 0。
    float dropH = max(COLOR.b*12.0, max(fall_height,0.5));
    // 水帘：UV.y 是从唇口量起的垂直米数。
    // 纹理按体素格子量化——横向 13 列（0.25 米一格），纵向 0.25 米一格往下滚，
    // 这样水幕是一格一格落下的水，而不是一整块透出崖壁的玻璃。
    float fallT=clamp(flow_uv.y/dropH,0.0,1.0);
    float isFall=step(0.5,cascade);
    float flow=flow_uv.y*.9+TIME*2.6;
    float laneA=sin(cellX*2.1+sin(cellX*.48+flow*.25)*1.2+flow*1.9);
    float laneB=sin(cellX*4.7-flow*3.1);
    // 只有归一化 UV（0~1）的水帘才需要横向收边；米制 UV 求这个会把 alpha 乘成 0。
    float fallEdges=1.0;
    if (flow_uv.x>=0.0 && flow_uv.x<=1.0)
        fallEdges=smoothstep(0.0,0.035,flow_uv.x)*(1.0-smoothstep(0.965,1.0,flow_uv.x));
    float col=floor(cellX);
    float colRand=fract(sin(col*78.233+1.7)*43758.5453);
    float scroll=flow_uv.y*4.0-TIME*3.2;
    float row=floor(scroll);
    float band=fract(scroll);
    float cellRand=fract(sin(col*37.71+row*19.19)*43758.5453);
    // 每列水量不同：粗水股 + 行内明暗，再叠两层慢条纹，形成连续下落的竖向水线。
    float streak=.60+.28*colRand+.12*cellRand;
    streak*=.80+.20*smoothstep(0.0,.25,band)*(1.0-.30*smoothstep(.62,1.0,band));
    float sheetNoise=clamp(streak+.10*laneA+.05*laneB,0.0,1.0);
    vec3 sheet=vec3(.12*(strands-.5),.06,-1.0);
    if (stream_frame.w>0.5) { sheet=NORMAL+vec3(.10*wind.x,.06,.10*wind.y); }
    else if (cascade>0.5) { sheet=normalize(NORMAL+vec3(.16*laneB,.05,0.0)); }
    NORMAL=normalize(mix(pool_normal,sheet,cascade));
    vec3 view_pos=(VIEW_MATRIX*vec4(VERTEX,1.0)).xyz;
    float surface_depth=abs(view_pos.z);
    vec2 uv=SCREEN_UV;
    vec2 bend=clamp(uv+.027*slope,vec2(.001),vec2(.999));
    if(depth_at(bend,INV_PROJECTION_MATRIX,scene_depth)<surface_depth) {bend=uv;}
    float thickness=clamp(depth_at(bend,INV_PROJECTION_MATRIX,scene_depth)-surface_depth,0.0,6.0);
    vec3 transmit=exp(-vec3(.85,.32,.24)*thickness);
    vec3 view_dir=normalize(CAMERA_POSITION_WORLD-VERTEX);
    float facing=clamp(dot(pool_normal,view_dir),0.0,1.0);
    // Water IOR 1.33. Transmission yields energy at grazing angles; the
    // engine applies the angular response to indirect specular exactly once.
    float fres=.02+.98*pow(1.0-facing,5.0);
    float local_weight=0.0;
    vec3 local_light=vec3(0.0);
    if (cascade<.5 && mirror_weight>.001 && (stream_frame.w<1.5 || abs(VERTEX.y-mirror_eye.w)<.20)) {
        vec3 on_plane=vec3(VERTEX.x,mirror_eye.w,VERTEX.z)-mirror_eye.xyz;
        float z=dot(mirror_forward,on_plane);
        vec2 capture=vec2(dot(mirror_right,on_plane),dot(mirror_up,on_plane))/max(z,.03)+.5;
        vec3 delta=reflect(-view_dir,pool_normal)-reflect(-view_dir,vec3(0.0,1.0,0.0));
        delta.y=-delta.y;
        capture+=clamp(vec2(dot(mirror_right,delta),dot(mirror_up,delta))*.095,vec2(-.018),vec2(.018));
        vec2 edge=min(capture,1.0-capture);
        float border=smoothstep(.006,.10,min(edge.x,edge.y))*smoothstep(.03,.5,z);
        // A camera rotation preserves planar projection. Translation changes the
        // reflected ray, especially in water close to the player.
        vec3 present=vec3(VERTEX.x,mirror_eye.w,VERTEX.z)-CAMERA_POSITION_WORLD;
        float alignment=dot(present,on_plane)/max(length(present)*length(on_plane),.0001);
        vec4 sample_color=texture(mirror_color,clamp(capture,vec2(.001),vec2(.999)));
        float coverage=clamp(sample_color.a,0.0,1.0);
        local_weight=mirror_weight*border*smoothstep(.967,.997,alignment)*coverage;
        local_light=sample_color.rgb/max(coverage,.001);
    }
    // Transparent capture pixels inherit the live Zone sky. While the probe
    // is unavailable, their fallback comes from the same Zone horizon.
    float fallback_weight=(1.0-local_weight)*zone_fallback.a;
    float weight=local_weight+fallback_weight;
    RADIANCE=vec4((local_light*local_weight+zone_fallback.rgb*fallback_weight)/max(weight,.001),weight);
    float crest=min(ripple.z,1.0);
    vec3 scatter=vec3(.025,.135,.119)*(1.0-transmit)*(1.0-fres)+vec3(.12,.24,.22)*crest;
    vec3 poolColor=mix(vec3(.11,.38,.40),vec3(.40,.67,.66),strands);
    // 水帘比潭面亮一档：只透一层薄水，靠竖向水股和上下口泡沫读出体积。
    vec3 fallLight=stream ? vec3(.44,.70,.72) : vec3(.70,.89,.89);
    vec3 fallColor=mix(vec3(.14,.38,.43),fallLight,sheetNoise*(stream ? .78 : 1.0));
    ALBEDO=mix(mix(scatter,poolColor,cascade),fallColor,isFall);
    // 唇口薄白边（按米算，不受落差影响）+ 落底含气发白 + 独立泡沫面片。
    float lipFoam=(1.0-smoothstep(0.0,.52,flow_uv.y))*isFall;
    float aerated=smoothstep(.42,.90,fallT)*isFall;
    float baseFoam=smoothstep(.72,.99,fallT)*(.45+.55*colRand)*isFall;
    float foam=clamp(foam_bank*smoothstep(.28,.78,strands+.14*wind.x)+lipFoam+baseFoam+fall_foam,0.0,1.0);
    ALBEDO=mix(ALBEDO,vec3(.72,.86,.85),foam*.82);
    // 落底化雾：每列按自己的相位错开淡出高度，底边不会被切成一条水平直线。
    // 只有落差够大才化雾——半米高的台坎整片淡掉就成了缺口。
    float dieNoise=.55*colRand+.45*cellRand;
    float fadeIn=dropH>2.5 ? 1.0-1.4/dropH : 2.0;
    float die=smoothstep(fadeIn+.08*dieNoise,min(fadeIn+.22+.05*dieNoise,1.0),fallT)*isFall;
    ALBEDO=mix(ALBEDO,vec3(.80,.91,.91),die*.50);
    // Opaque scene colour already includes Zone fog; the Forward mirror fogs
    // its own shore geometry. Fogging this composite would haze both twice.
    // 落水拿不到 IBL / 反射时会被直射光判成全黑，看着像瀑布消失了：
    // 水渠落水（顶点色带落差）自带一层强自发光；家园水帘有天空光，只补一点底。
    // 自发光只补回 IBL 缺失的底子，别把水帘推成纯白：出岛落差高、UV 拉到十几米，
    // 之前给流态 .95 的亮度，远景整片糊成白墙。
    vec3 fallGlow=fallColor*((COLOR.b>0.01) ? (stream ? .46 : .60) : .38)+vec3(.03,.05,.055);
    EMISSION=texture(scene_color,bend).rgb*transmit*(1.0-fres)*(1.0-cascade)*(1.0-.65*foam)
        +isFall*(fallGlow+foam*.10);
    // PBR supplies the moving sun, moon and local fire highlights in their
    // actual light colours. Small differences in facet roughness break up the path.
    ROUGHNESS=mix(.12+.045*wind.x+.035*crest,.29,cascade); METALLIC=0.0; SPECULAR=mix(.25,.48,cascade);
    // 水帘横向收边、末端化雾；潭面保持原来的透明度曲线。
    // 帘体要接近不透明：和潭面同一水体，透出去就会把崖壁的暗槽读成一排石头。
    float fallAlpha=(.88+.12*sheetNoise)*fallEdges*(1.0-die);
    fallAlpha=max(fallAlpha,.96*fall_foam*fallEdges*(1.0-die));
    ALPHA=mix(mix(1.0,.55+.19*strands,cascade),fallAlpha,isFall);
}
