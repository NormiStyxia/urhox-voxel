// 家园叶冠：体素遮蔽、轻微棱面高光，以及相机到角色视线上的柔和消隐。
shader_type spatial;
render_mode shading_model_pbr, cull_back;

uniform vec3 daynight_tint = vec3(1.0);
// 主视角统一传入，反射和阴影 pass 不改用自己的相机位置。
uniform vec4 foliage_eye = vec4(0.0);
uniform vec4 foliage_target = vec4(0.0);
// Home trees provide baked RGBA. The sacred tree uses bank-indexed voxel vertices.
uniform sampler2D palette_tex : filter_nearest, repeat_disable;
#include "res://Shaders/BLGL/Voxel/VoxelPalette.shaderinc"
uniform float palette_leaves = 0.0;
uniform float crown_night = 0.0;
uniform float leaf_cell = 0.1875;
// 神木岛原点（世界坐标，w=1 生效）：夜间叶冠的深度、暖光下染都以树干为中心计算。
uniform vec4 crown_frame = vec4(0.0);
varying vec3 leaf_local;

vec3 srgb_to_linear(vec3 c) {
    return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

float crown_hash(vec3 p) {
    return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
    leaf_local = VERTEX;
}

void fragment() {
    vec3 n = normalize(NORMAL);
    // 只在每颗方粒边缘做极窄的光照过渡，远处自动衰减，轮廓仍是实体方块。
    vec3 cell = fract((leaf_local - n * 0.001) / leaf_cell);
    vec3 edge = 1.0 - smoothstep(vec3(0.025), vec3(0.12), min(cell, 1.0-cell));
    vec3 bevel = sign(cell-0.5) * edge * (1.0-abs(n));
    float pixel_width = max(length(dFdx(leaf_local)), length(dFdy(leaf_local)));
    float detail = 1.0-smoothstep(0.025, 0.09, pixel_width);
    NORMAL = normalize(n + bevel * 0.18 * detail);

    vec3 leafColor=COLOR.rgb;
    float occlusion=COLOR.a;
    if (palette_leaves>0.5) {
        leafColor=texture(palette_tex,voxel_palette_uv(voxel_palette_index(COLOR),VOXEL_PALETTE_ALBEDO)).rgb;
        occlusion=mix(0.79,1.0,n.y*0.5+0.5);
    }
    float variation = dot(leafColor, vec3(0.24,0.58,0.18));
    // 顶部微暖、内部偏冷；环境遮蔽由叶簇实际占据格预计算。
    vec3 facing_tint = mix(vec3(0.93,0.99,1.035), vec3(1.035,1.015,0.95), n.y*0.5+0.5);
    vec3 night_emission = vec3(0.0);
    if (palette_leaves>0.5 && crown_frame.w>0.5 && crown_night>0.0) {
        // 夜间层次不靠自发光：叶团按「离树干远近 + 冠内高度 + 3m 团块」分出明暗，
        // 月光从背后透过叶缘，客栈上方的叶底被灯笼染暖，其余交给真实点光与环境光。
        vec3 q = VERTEX - crown_frame.xyz;
        float radial = length(q.xz);
        float height = clamp((q.y - 30.0) / 20.0, 0.0, 1.0);
        float outer = smoothstep(6.0, 22.0, radial);
        float clump = crown_hash(floor(VERTEX / 3.0));
        float depth_ao = mix(0.42, 1.0, clamp(0.35*height + 0.45*outer + 0.25*clump + 0.25*max(n.y,0.0), 0.0, 1.0));
        occlusion *= mix(1.0, depth_ao, crown_night);

        vec3 leaf_lin = srgb_to_linear(leafColor);
        vec3 V = normalize(CAMERA_POSITION_WORLD - VERTEX);
        vec3 L = MAIN_LIGHT_DIRECTION;
        float lit_side = max(dot(n, L), 0.0);
        // 透叶：视线迎着月亮时叶缘发亮；轮廓：受月面掠射的外缘一圈银边。
        float transl = pow(max(dot(-V, L), 0.0), 3.0) * (0.35 + 0.65*outer);
        float rim = pow(1.0 - max(dot(n, V), 0.0), 3.0) * (0.25 + 0.75*lit_side) * (0.4 + 0.6*height);
        vec3 moon_c = MAIN_LIGHT_COLOR * vec3(0.78, 0.92, 1.12);
        night_emission += (leaf_lin * 1.6 + vec3(0.010, 0.022, 0.034)) * moon_c * (transl*0.55 + rim*0.40) * (0.6 + 0.4*clump);

        // 暖光下染：只在树干周边、叶冠底部的朝下面，越高越冷，团块之间断续。
        float under = smoothstep(0.25, -0.75, n.y);
        float near_inn = exp(-max(radial - 7.0, 0.0) / 11.0);
        float low = exp(-max(q.y - 29.5, 0.0) / 4.5);
        float warm = under * near_inn * low * (0.55 + 0.45*clump);
        night_emission += (leaf_lin * vec3(1.0, 0.58, 0.24) * 2.4 + vec3(0.070, 0.032, 0.010)) * warm;

        // 金叶留一点温润的琥珀底，不再整片自亮。
        float gold = step(31.5, voxel_palette_index(COLOR));
        float breath = .97 + .03*sin(TIME*.55 + VERTEX.z*.09);
        night_emission += leaf_lin * vec3(.34,.24,.065) * 0.30 * gold * breath * (0.5 + 0.5*warm);
        night_emission *= crown_night * occlusion;
    }
    ALBEDO = srgb_to_linear(leafColor * facing_tint) * daynight_tint;
    ROUGHNESS = mix(0.82,0.65,variation);
    METALLIC = 0.0;
    SPECULAR = 0.30;
    AO = occlusion;
    if (crown_frame.w>0.5) {
        EMISSION = night_emission;
    } else if (palette_leaves>0.5 && crown_night>0.0) {
        float gold=step(31.5,voxel_palette_index(COLOR));
        float vein=sin(VERTEX.x*.32+sin(VERTEX.z*.27)*2.3+VERTEX.y*.49);
        vein=pow(.5+.5*vein,5.0);
        float breath=.97+.03*sin(TIME*.55+VERTEX.z*.09);
        vec3 moon=vec3(.014,.033,.054)*(.65+.35*n.y);
        vec3 sap=srgb_to_linear(leafColor)*vec3(.34,.24,.065)*(.52+.60*vein)*breath;
        EMISSION=mix(moon,sap,gold)*crown_night*occlusion;
    }

    vec3 ray = foliage_target.xyz - foliage_eye.xyz;
    float length2 = max(dot(ray,ray),0.001);
    float along = clamp(dot(VERTEX-foliage_eye.xyz,ray)/length2,0.0,1.0);
    vec3 nearest = foliage_eye.xyz + ray*along;
    // 中央彻底让出视野，边缘渐虚；用空间哈希避免多层半透明叶面叠回不透明。
    float radius = mix(0.80,0.62,along);
    float corridor = smoothstep(radius,radius+0.60,length(VERTEX-nearest));
    float near_camera = smoothstep(0.85,2.05,length(VERTEX-foliage_eye.xyz));
    float visibility = min(corridor,near_camera);
    ALPHA = mix(1.0,visibility,foliage_eye.w);
    ALPHA_HASH_SCALE = 1.0;
}
