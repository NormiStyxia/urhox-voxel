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

// 三线性插值的值噪声：叶团明暗连续过渡，不出现硬边方块（棋盘格）。
float crown_noise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = mix(crown_hash(i), crown_hash(i + vec3(1,0,0)), f.x);
    float b = mix(crown_hash(i + vec3(0,1,0)), crown_hash(i + vec3(1,1,0)), f.x);
    float c = mix(crown_hash(i + vec3(0,0,1)), crown_hash(i + vec3(1,0,1)), f.x);
    float d = mix(crown_hash(i + vec3(0,1,1)), crown_hash(i + vec3(1,1,1)), f.x);
    return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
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
    vec3 night_albedo = vec3(1.0);
    if (palette_leaves>0.5 && crown_frame.w>0.5 && crown_night>0.0) {
        // 夜间叶冠的冷暖分区（原神式色相偏移）：远离客栈的叶冠是月下冷色剪影（降饱和、偏青、压暗），
        // 客栈周边与叶底被灯火染暖。层次 = 平滑大团块(8m)+小团块(3m) + 冠内深/外缘浅 + 顶亮/底暗。
        vec3 q = VERTEX - crown_frame.xyz;
        float radial = length(q.xz);
        float outer = smoothstep(4.0, 20.0, radial);
        float up = n.y*0.5 + 0.5;
        float clump = 0.65*crown_noise(VERTEX*0.125) + 0.35*crown_noise(VERTEX*0.33 + 7.1);
        float depth = clamp(0.45*outer + 0.35*up + 0.35*(clump-0.5) + 0.2, 0.0, 1.0);

        // 暖光范围：树干周边、叶冠下层，叶底更多；用平滑噪声断开，不成片。
        float under = smoothstep(0.35, -0.85, n.y);
        float near_inn = exp(-max(radial - 6.0, 0.0) / 10.0);
        float low = exp(-max(q.y - 29.5, 0.0) / 5.0);
        float warm = clamp((0.30 + 0.70*under) * near_inn * low * (0.55 + 0.45*clump) * 1.4, 0.0, 1.0);

        // 月下冷色：降饱和后偏青，明度随团块与深度起伏；暖区保留原色。
        float luma = dot(leafColor, vec3(0.2126, 0.7152, 0.0722));
        // 金叶高明度高饱和，月下更容易「整片亮黄」：冷区额外降饱和、压明度，让它和绿冠一起退进夜色。
        float goldTone = step(31.5, voxel_palette_index(COLOR));
        vec3 moon_leaf = mix(vec3(luma), leafColor, mix(0.55, 0.40, goldTone)) * vec3(0.80, 0.92, 1.10) * mix(1.0, 0.82, goldTone);
        vec3 tone = mix(moon_leaf / max(leafColor, vec3(0.02)), vec3(1.0), warm);
        night_albedo = mix(vec3(1.0), tone * (0.50 + 0.55*depth), crown_night);
        occlusion *= mix(1.0, mix(0.78, 1.0, up), crown_night);

        vec3 leaf_lin = srgb_to_linear(leafColor);
        // 冷色天光补光：只托住暗部不死黑，顶面与外缘略多（叶缘透光的感觉）。
        vec3 sky_fill = mix(vec3(0.020, 0.028, 0.040), vec3(0.036, 0.066, 0.100), up);
        night_emission += srgb_to_linear(moon_leaf) * sky_fill * (0.5 + 0.5*outer) * (0.45 + 1.10*clump);

        // 暖光下染：灯火色，越靠下越浓。
        night_emission += leaf_lin * vec3(1.0, 0.52, 0.20) * 0.34 * warm;

        // 金叶：只在暖区与叶底保留琥珀余晖，冷区只剩很弱的底色，随团块起伏。
        float gold = step(31.5, voxel_palette_index(COLOR));
        float breath = .97 + .03*sin(TIME*.55 + VERTEX.z*.09);
        night_emission += leaf_lin * vec3(.20,.11,.03) * gold * breath * (0.35 + 0.65*clump) * (0.15 + 0.85*max(warm, 0.35*(1.0-up)));
        night_emission *= crown_night;
    }
    ALBEDO = srgb_to_linear(leafColor * facing_tint) * daynight_tint * night_albedo;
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
