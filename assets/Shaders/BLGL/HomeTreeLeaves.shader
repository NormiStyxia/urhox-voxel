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
// Nearby firelights warm leaves through the same PBR normals as lanterns.
uniform float leaf_cell = 0.1875;
// 神木岛原点（世界坐标，w=1 生效）：夜间叶冠的深度、暖光下染都以树干为中心计算。
uniform vec4 crown_frame = vec4(0.0);
// 主叶团椭球（世界中心 xyz、w=金叶团；半径 xyz），由 TreeIsland 在首个夜间更新时写入。
uniform vec4 lobe_center[20];
uniform vec4 lobe_radius[20];
uniform float lobe_count = 0.0;
// 叶簇法线混合比例（0=方块面法线，1=整团椭球法线）与透光强度。
uniform float cluster_normal = 0.7;
uniform float leaf_translucency = 0.9;
// 夜间月光光泽与冠顶高光的总强度（0 = 关闭）。
uniform float moon_sheen = 1.0;
// 月光色（线性 RGB × 强度），由 TreeIsland 按 DayNight 的月光写入；不依赖 MAIN_LIGHT_COLOR（实测在部分通道读不到）。
uniform vec3 moon_tint = vec3(0.0);
// 从表面指向月亮的世界空间方向。
uniform vec3 moon_dir = vec3(0.0, 1.0, 0.0);
// 神火燃烧程度（0 = 未燃，1 = 全冠起火）：叶色烧红/焦黑，团块状跳动的火光自发光。
uniform float crown_burn = 0.0;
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
    vec3 albedoColor = leafColor;
    vec3 backlight = vec3(0.0);
    vec3 crownEmission = vec3(0.0);
    if (palette_leaves>0.5 && crown_frame.w>0.5) {
        // 神木叶冠：叶子固有色昼夜不变（夜晚由光决定，不改材质）。
        // 1) 去西瓜纹：同族色与调色板各半，高度条带变成柔和颗粒；高饱和、高明度（望舒客栈白天的金绿树冠）。
        float g = step(31.5, voxel_palette_index(COLOR));
        //    叶色压深一档（队友反馈「颜色得深一点、饱和度高了」）：基色更沉，去掉额外提饱和/提亮。
        vec3 fam = mix(vec3(0.30, 0.50, 0.17), vec3(0.86, 0.60, 0.18), g);
        vec3 calm = mix(fam, leafColor, 0.5) * (1.0 + 0.08 * (crown_noise(VERTEX * 1.7) - 0.5));
        float l = dot(calm, vec3(0.2126, 0.7152, 0.0722));
        albedoColor = clamp(mix(vec3(l), calm, 1.02) * 0.88, 0.0, 1.0);

        // 2) 叶簇法线（DreamWorks 聚合法线）：最近叶团椭球的梯度方向，与方块面法线混合后直接写入 NORMAL，
        //    让月光、天光、灯笼都按「一整团树冠」受光，明暗来自真实光照而不是查色表。
        vec3 q = VERTEX - crown_frame.xyz;
        float best = 1e6;
        vec3 cn = n;
        for (int k = 0; k < 20; k++) {
            if (float(k) >= lobe_count) { break; }
            vec3 d = (q - lobe_center[k].xyz) / max(lobe_radius[k].xyz, vec3(0.5));
            float e = dot(d, d);
            if (e < best) {
                best = e;
                cn = d / max(lobe_radius[k].xyz, vec3(0.5));
            }
        }
        if (lobe_count > 0.5 && dot(cn, cn) > 1e-6) {
            NORMAL = normalize(mix(NORMAL, normalize(cn), cluster_normal));
        }
        vec3 bn = NORMAL;
        // 叶团深处少接环境光，团与团之间自然有前后。
        occlusion *= mix(0.72, 1.0, smoothstep(0.10, 0.80, best));
        vec3 leafLin = srgb_to_linear(albedoColor);
        backlight = leafLin * leaf_translucency;
        // crown_night is uniform and quantized to zero in daylight. All three
        // emission terms vanish then, including the eight-hash moon patch.
        if (crown_night > 0.0) {
            float under = clamp(0.55 - 0.45 * NORMAL.y, 0.0, 1.0);
            crownEmission += leafLin * vec3(0.040, 0.046, 0.040) * under * crown_night;
            // 4) 月光光泽（夜里、克制）：迎月的叶团叠一层「带冷调的叶色」，不替换本色，饱和度只被稀释约三成；
            //    冠顶再加一圈柔和的月光高光，按团块断续，读出树冠上沿接住月光（望舒客栈实拍的冠顶）。
            float leafY = dot(leafLin, vec3(0.2126, 0.7152, 0.0722));
            // 叶子本色几乎没有蓝通道，冷光乘上去仍是绿：月光感必须靠「叠加」一层冷调光泽，
            // 光泽色 = 叶色与其亮度灰各半再偏青，本色保留在下层，所以只是被月光罩住而不是被替换。
            vec3 moonLeaf = mix(leafLin, vec3(leafY), 0.5) * vec3(0.78, 1.0, 1.25) + vec3(0.004, 0.010, 0.020);
            float facing = max(dot(bn, moon_dir), 0.0);
            float crownTop = smoothstep(0.20, 0.95, bn.y);
            float patchy = 0.60 + 0.40 * crown_noise(VERTEX * 0.18 + 3.7);
            // 月光光泽：受光面与冠顶叠冷调叶色（克制：只占受光面原有亮度的三到四成）。
            crownEmission += moonLeaf * moon_tint * (0.55 * facing + 0.45 * crownTop) * patchy * 0.55 * moon_sheen * crown_night;
            // 冠顶月光高光：最上沿一圈柔和的冷白，团块断续，像望舒客栈树冠上沿接住的月光。
            crownEmission += vec3(0.50, 0.68, 0.85) * max(leafY, 0.10) * moon_tint
                * pow(crownTop, 3.0) * patchy * 0.55 * moon_sheen * crown_night;
            // 金叶夜里留一点极弱的琥珀底（原有设计），只作氛围，不承担照明。
            crownEmission += leafLin * vec3(.05,.03,.008) * g * crown_night;
        }
    }
    ALBEDO = srgb_to_linear(albedoColor * facing_tint) * daynight_tint;
    ROUGHNESS = mix(0.82,0.65,variation);
    METALLIC = 0.0;
    SPECULAR = 0.30;
    AO = occlusion;
    BACKLIGHT = backlight;
    if (crown_frame.w>0.5) {
        EMISSION = crownEmission;
    } else if (palette_leaves>0.5 && crown_night>0.0) {
        float gold=step(31.5,voxel_palette_index(COLOR));
        float vein=sin(VERTEX.x*.32+sin(VERTEX.z*.27)*2.3+VERTEX.y*.49);
        vein=pow(.5+.5*vein,5.0);
        float breath=.97+.03*sin(TIME*.55+VERTEX.z*.09);
        vec3 moon=vec3(.014,.033,.054)*(.65+.35*n.y);
        vec3 sap=srgb_to_linear(leafColor)*vec3(.34,.24,.065)*(.52+.60*vein)*breath;
        EMISSION=mix(moon,sap,gold)*crown_night*occlusion;
    }
    if (crown_burn > 0.0) {
        // 大团火光在叶冠上缓慢上爬，细火舌高频闪烁；焦黑斑块不再发光，读出烧穿的层次。
        float lobe = crown_noise(VERTEX * 0.22 + vec3(0.0, -TIME * 0.35, 0.0));
        float lick = crown_noise(VERTEX * 1.1 + vec3(TIME * 0.4, -TIME * 1.6, 0.0));
        float heat = smoothstep(0.40, 0.78, lobe * 0.65 + lick * 0.35);
        float ash = smoothstep(0.58, 0.82, crown_noise(VERTEX * 0.5 + 17.0));
        float flick = 0.75 + 0.25 * sin(TIME * 7.0 + VERTEX.x * 0.8 + VERTEX.z * 0.6);
        // 叶冠底面被下方火焰照亮，比顶面更红更亮。
        float under = 0.65 + 0.55 * clamp(-NORMAL.y, 0.0, 1.0);
        vec3 redLeaf = mix(vec3(0.34, 0.07, 0.02), vec3(0.07, 0.05, 0.04), ash * 0.7);
        ALBEDO = mix(ALBEDO, redLeaf, crown_burn * 0.6);
        BACKLIGHT = BACKLIGHT * (1.0 - 0.6 * crown_burn);
        ROUGHNESS = mix(ROUGHNESS, 0.95, crown_burn);
        vec3 glow = mix(vec3(1.0, 0.10, 0.015), vec3(1.0, 0.42, 0.05), lick);
        EMISSION = EMISSION * (1.0 - crown_burn)
            + glow * (0.10 + 1.3 * heat * flick) * under * (1.0 - ash * 0.8) * crown_burn;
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
