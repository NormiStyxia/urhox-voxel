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
// 主叶团椭球（世界中心 xyz、w=金叶团；半径 xyz），由 TreeIsland 在首个夜间更新时写入。
uniform vec4 lobe_center[20];
uniform vec4 lobe_radius[20];
uniform float lobe_count = 0.0;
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
        // 夜间叶冠（参考 DreamWorks 聚合法线 + 半球色带）：
        // 1) 叶簇法线：取最近叶团椭球的梯度方向，整团共用一个明暗过渡，远看能数清几团树冠；
        // 2) 半球色带：簇法线朝下=低亮灰绿，中=叶色偏冷暗调，朝上=带天光的蓝绿，作为环境光；
        // 3) 去西瓜纹：体素调色板按高度分的深浅条带在夜里收拢到同一族色，只留轻微颗粒；
        // 4) 局部灯（点光）仍用方块面法线，灯边的叶块棱角照样接光；客栈周边叶底再染暖。
        vec3 q = VERTEX - crown_frame.xyz;
        float best = 1e6;
        float second = 1e6;
        vec3 cn = n;
        float lobeWarm = 0.0;
        for (int k = 0; k < 20; k++) {
            if (float(k) >= lobe_count) { break; }
            vec3 d = (q - lobe_center[k].xyz) / max(lobe_radius[k].xyz, vec3(0.5));
            float e = dot(d, d);
            if (e < best) {
                second = best;
                best = e;
                cn = d / max(lobe_radius[k].xyz, vec3(0.5));
                lobeWarm = lobe_center[k].w;
            } else if (e < second) {
                second = e;
            }
        }
        cn = (lobe_count > 0.5 && dot(cn, cn) > 1e-6) ? normalize(cn) : n;
        // 簇法线为主、面法线少量，保留一点块面感但不出六面硬阶。
        vec3 bn = normalize(mix(n, cn, 0.82));
        float t = clamp(0.5 + 0.5 * bn.y, 0.0, 1.0);

        // 去条带：同一族（金叶 / 绿叶）收拢到族色，保留 25% 原调色板颗粒。
        float goldTone = step(31.5, voxel_palette_index(COLOR));
        vec3 family = mix(vec3(0.36, 0.58, 0.18), vec3(0.95, 0.68, 0.18), goldTone);
        float grain = crown_noise(VERTEX * 1.7) - 0.5;
        vec3 unified = mix(family, leafColor, 0.35) * (1.0 + 0.10 * grain);
        float luma = dot(unified, vec3(0.2126, 0.7152, 0.0722));

        // 三点半球色带：不降饱和，而是把叶子本色「乘上环境色」（原神式）：
        // 底=压暗的深青绿，中=叶色 × 月夜蓝，顶=叶色 × 带天光的青白；金叶顶部保留暖金，只轻微偏冷。
        vec3 lo = unified * vec3(0.10, 0.15, 0.22);
        vec3 mid = unified * mix(vec3(0.38, 0.56, 0.84), vec3(0.52, 0.52, 0.66), goldTone);
        vec3 hi = unified * mix(vec3(0.80, 0.98, 1.15), vec3(1.00, 0.95, 0.90), goldTone) + vec3(0.015, 0.035, 0.070);
        vec3 ramp = t < 0.5 ? mix(lo, mid, t * 2.0) : mix(mid, hi, t * 2.0 - 1.0);
        // 叶团交界的暗缝：两个叶团几乎同样近的地方是团与团之间的凹处，压暗，远看一团一团分开。
        float seam = 1.0 - smoothstep(0.0, 0.35, second - best);
        float clump = 0.6 * crown_noise(VERTEX * 0.125) + 0.4 * crown_noise(VERTEX * 0.33 + 7.1);
        ramp *= mix(1.0, 0.55, seam) * (0.88 + 0.24 * clump);
        night_emission += srgb_to_linear(ramp) * 0.24;

        // 暖光：树干周边、叶冠下层的朝下面，灯笼映在叶底；金叶团额外一点琥珀余晖。
        float radial = length(q.xz);
        float under = smoothstep(0.35, -0.85, bn.y);
        float near_inn = exp(-max(radial - 6.0, 0.0) / 10.0);
        float low = exp(-max(q.y - 29.5, 0.0) / 5.0);
        float warm = clamp(under * near_inn * low * (0.6 + 0.4 * clump) * 1.5, 0.0, 1.0);
        night_emission += srgb_to_linear(unified) * vec3(1.0, 0.50, 0.18) * (0.30 * warm + 0.035 * lobeWarm * under);

        // 反照率改为统一后的族色，并压低：环境/月光的面法线贡献变小，层次交给色带与局部灯。
        vec3 tone = unified / max(leafColor, vec3(0.02));
        // 夜里反照率乘「环境色」：绿叶偏月夜青蓝、金叶偏灰琥珀；饱和度保留，色相被夜色带走。
        // 灯边（warm）恢复本色，冷暖对比由此而来。
        // 参考望舒客栈夜景：树冠上沿接住月光（偏奶白蓝），下半团沉进蓝灰暗部。
        // 用叶簇法线 t 驱动反照率的上下明暗，金叶在月下偏淡奶黄而不是橙。
        vec3 envTint = mix(vec3(0.45, 0.60, 0.92), vec3(0.62, 0.64, 0.82), goldTone);
        float lift = mix(0.38, 1.0, smoothstep(0.25, 0.95, t));
        night_albedo = mix(vec3(1.0), tone * mix(envTint * 0.70 * lift, vec3(0.95), warm), crown_night);
        occlusion *= mix(1.0, mix(0.85, 1.0, t), crown_night);
        night_emission *= crown_night;
    }
    vec3 dayLeaf = leafColor;
    if (palette_leaves>0.5 && crown_frame.w>0.5) {
        // 白天神木叶冠：高饱和、高明度（参考原神望舒客栈白天的金绿树冠）；夜里由 night_albedo 接管。
        // 白天也收一半条带：同族色与调色板各半，横向深浅条（西瓜纹）变成柔和颗粒。
        float g = step(31.5, voxel_palette_index(COLOR));
        vec3 fam = mix(vec3(0.42, 0.64, 0.20), vec3(0.96, 0.72, 0.22), g);
        vec3 calm = mix(fam, leafColor, 0.5) * (1.0 + 0.08 * (crown_noise(VERTEX * 1.7) - 0.5));
        float l = dot(calm, vec3(0.2126, 0.7152, 0.0722));
        dayLeaf = clamp(mix(vec3(l), calm, 1.22) * 1.06, 0.0, 1.0);
        dayLeaf = mix(dayLeaf, leafColor, crown_night);
    }
    ALBEDO = srgb_to_linear(dayLeaf * facing_tint) * daynight_tint * night_albedo;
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
