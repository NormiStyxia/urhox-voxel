-- 不规则空岛：同一岛域裁剪可见封闭网格、体素列和草密度。
-- Terrain 只作为 GrassField 高度采样源（viewMask=0，无物理组件）；真实地面
-- 由分块 CustomGeometry 顶/底/断缘组成，虚空没有可见面或碰撞列。
-- Height/HeightAt 无地面返回 VOID_Y；放置物体先 HasGround，安全点用 IsSafeGround。
-- 石阶/台缘沿用最新单体积方案：隐藏地形退到 -1，视觉 -1.2。

local Noise = require("ruins.Noise")
local Pal = require("ruins.RuinsPalette")
local P = Pal.P
local Checkpoint = require("ruins.BuildScheduler").Checkpoint

local M = {}

M.CELL = 0.5
M.HALF = 84.0           -- 地形范围 [-84, 84]
M.Y_BASE = -18.0
M.Y_TOP = 10.0
M.COURT_R = 20.75       -- 龙庭边缘
M.RING_Y = 6.0          -- 内环 / 外环台面高度
M.RAVINE_IN = 39.5
M.RAVINE_OUT = 48.5
M.RAVINE_Y = -14.0 -- 仅兼容旧配色参数，不是地面
function M.EntrancePosition()
    return Vector3(0, M.RING_Y + 0.1, -64)
end

M.WALL_R = 51.0         -- 外城墙
M.RIM_R = 70.0
M.STAIR_HALF = 3.5      -- 大阶梯半宽
M.STAIR_END = 32.75     -- 阶梯顶端（离中心距离）
-- 可见石阶独占的网格脚印。底端留半米平踏步，顶端留到 0.5m 地形顶点边界的平平台。
M.STAIR_START = M.COURT_R - 0.5
M.STAIR_JOIN = math.ceil(M.STAIR_END / M.CELL) * M.CELL + M.CELL
M.STAIR_WALL_HALF = M.STAIR_HALF + 0.75
M.SNOW_Y = 31.0

local floor, sqrt, max, min, abs = math.floor, math.sqrt, math.max, math.min, math.abs

local function Smooth(e0, e1, x)
    local t = (x - e0) / (e1 - e0)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    return t * t * (3 - 2 * t)
end
M.Smooth = Smooth


-- 集中的岛域/连接参数。预留方向不会自动生成桥或墙。
M.ISLAND = {
    mainRadius = 39.5, ringInner = 48.5, ringOuter = 70,
    bridgeHalfWidth = 4.5, bridgeMainZ = -39.25, bridgeRingZ = -49.0,
    safeMargin = 2.0, fallY = -5.0, hardFallY = -24.0,
    minGap = 5.5, -- .5m 碰撞格量化后仍留至少 5m 裂隙
    -- 宽角域轮廓，弧度从 +X 朝 +Z；负幅为凹口，正幅为岩肩。
    -- 南桥头 / 西塔保护在这些造型之后执行，避免侵蚀解谜路线。
    mainShoulders = {
        { angle = -2.18, width = .42, amount = -3.6 },
        { angle = -.72, width = .36, amount = -3.0 },
        { angle = -1.10, width = .27, amount = 2.1 },
        { angle = -2.62, width = .28, amount = 1.8 },
    },
    outerShoulders = {
        { angle = -2.15, width = .42, amount = -3.2 },
        { angle = -.25, width = .40, amount = 2.4 },
        { angle = 2.40, width = .38, amount = -2.4 },
    },
    connections = { { name = "east", angle = 0 }, { name = "northwest", angle = 2.35 } },
}
M.VOID_Y = -128.0 -- 数值兼容哨兵；不用于造几何/落点

---@param angle number
---@param lobes table[]
---@return number
local function Shoulders(angle, lobes)
    local delta = 0.0
    for _, lobe in ipairs(lobes) do
        local arc = abs((angle-lobe.angle+math.pi)%(2*math.pi)-math.pi)
        if arc < lobe.width then delta = delta + lobe.amount * (1-Smooth(0,lobe.width,arc)) end
    end
    return delta
end

---@return number mainEdge, number innerEdge, number outerEdge
function M.Edges(angle)
    local ca, sa = math.cos(angle), math.sin(angle)
    local fine = (Noise.Value2(ca * 11 + 10, sa * 11 + 10, 3) - .5) * .65
    local main = M.ISLAND.mainRadius + 1.7 * math.sin(3 * angle + .6) + .9 * math.sin(5 * angle - .7) + fine
        + Shoulders(angle,M.ISLAND.mainShoulders)
    local inner = M.ISLAND.ringInner - .8 + .7 * math.sin(3 * angle - .8) + .3 * math.sin(5 * angle) + fine * .5
    local outer = M.ISLAND.ringOuter + 2.7 * math.sin(3 * angle + .9) + 1.3 * math.sin(5 * angle - .4) + fine
        + Shoulders(angle,M.ISLAND.outerShoulders)
    -- 四座角楼的 3.7m 基础也保留，不能通过裁墙补救地形缺口。
    local corner=1-Smooth(.12,.24,abs(math.cos(2*angle)))
    inner=min(inner,inner*(1-corner)+47.0*corner)
    -- 南路桥头、北殿整块基础、西塔台凸肩：柔和收束到保护轮廓。
    local gateAngle=math.atan(M.ISLAND.bridgeHalfWidth / -M.ISLAND.bridgeMainZ)
    local south = 1 - Smooth(gateAngle, gateAngle+.12, math.abs(math.atan(ca, -sa)))
    main = main * (1 - south) - M.ISLAND.bridgeMainZ * south
    inner = inner * (1 - south) - M.ISLAND.bridgeRingZ * south
    outer = max(outer, 69 * south)
    local north = 1 - Smooth(.20, .35, math.abs(math.atan(ca, sa)))
    outer = max(outer, 70.5 * north)
    local tower = 1 - Smooth(.13, .34, math.abs(math.atan(math.sin(angle + 2.9764), math.cos(angle + 2.9764))))
    main = max(main, 40.5 * tower)
    return min(main,inner-M.ISLAND.minGap), inner, outer
end

-- 正数为岛内径向余量，负数为虚空。碰撞和网格按同一格中心取样。
---@return number
function M.EdgeDistance(x, z)
    local main, inner, outer = M.Edges(math.atan(z, x))
    local r = sqrt(x*x + z*z)
    return max(main-r, min(r-inner, outer-r))
end
---@return boolean
function M.HasGround(x, z, margin)
    if M.home and M.home.Contains(x,z) then return M.home.Ground(x,z,margin) end
    if M.tree and M.tree.Contains(x,z) then return M.tree.Ground(x,z,margin) end
    return M.EdgeDistance(x,z) >= (margin or 0)
end

-- 碰撞区域侧视（d = |z|，南北镜像，所有长度单位为米）：
--  龙庭 y=0  ______|.25__|.5___ ... |6.0________ 内环 y=6
--            d=20.25  20.75  21.25     32.25      33.5
--  隐藏地形 y=-1 ___________________________________________________
--  正面：扶墙 [-4.25,-3.5) | 净通道 [-3.5,3.5) | 扶墙 [3.5,4.25)
-- 检测目的：只有同一个可见体积承担踏面/立面/扶墙碰撞，不叠一份粗地形台阶。
-- 边界：底踏步先于圆形龙庭边缘，避免斜接出现 y=6 隐墙；末踏面 y=6 与平台齐平。
-- 每级 0.5m 深、0.25m 高（远低于 stepHeight 0.55m）；扶墙高 1m 仍挡人。
function M.InStair(x, z)
    local d = abs(z)
    return abs(x) < M.STAIR_HALF and d >= M.STAIR_START and d < M.STAIR_JOIN
end

function M.InStairFootprint(x, z)
    local d = abs(z)
    return abs(x) < M.STAIR_WALL_HALF and d >= M.STAIR_START and d < M.STAIR_JOIN
end

-- 阶梯台面高度（0.25m 一级、每级 0.5m 深，24 级；两端夹紧，不生成负台面/超高末级）
-- 坡度与旧 0.5×1m 相同，单次抬升减半：胶囊不再每级顶到步高上限造成顿挫。
M.STAIR_RISE, M.STAIR_TREAD = 0.25, 0.5
function M.StairY(z)
    return max(0, min(M.RING_Y, M.STAIR_RISE * floor((abs(z) - M.COURT_R) / M.STAIR_TREAD + 1)))
end

-- 未裁剪的顶面延拓；先判新台阶，防止龙庭圆弧覆盖底踏步。
local function SurfaceHeight(x,z)
    if M.InStair(x,z) then return M.StairY(z) end
    local r=sqrt(x*x+z*z)
    if r<M.COURT_R then return 0 end
    local h = M.RING_Y
    if r > M.ISLAND.ringInner + 3 and abs(x) > 4 then
        -- 起伏在区域边界渐入，不在 r=51.5 / |x|=4 处硬切出半米台坎。
        local fade = Smooth(M.ISLAND.ringInner + 3, M.ISLAND.ringInner + 6, r) * Smooth(4, 7, abs(x))
        h = h + Smooth(.55,.75,Noise.Fbm2(x*.08,z*.08,2,11)) * .6 * fade
    end
    return h
end
-- 外环起伏区：粗网格只到 RING_Y，上面由 0.25m 细盖层贴合可见起伏。
M.CAP = 0.25
---@return boolean
function M.InBumpy(x, z)
    return x*x + z*z > (M.ISLAND.ringInner + 3)^2 and abs(x) > 4
end
-- 细盖层顶面：0.25m 量化、略偏下取（误差 -0.15~+0.1），台坎 ≤ 0.25 远低于步高。
---@return number
function M.CapHeight(h)
    return M.RING_Y + max(0, floor((h - M.RING_Y) * 4 + .4)) * M.CAP
end
---@return number
function M.Height(x,z)
    if M.home and M.home.Contains(x,z) then return M.home.Ground(x,z) and M.home.Height(x,z) or M.VOID_Y end
    if M.tree and M.tree.Contains(x,z) then return M.tree.Ground(x,z) and M.tree.Height(x,z) or M.VOID_Y end
    if not M.HasGround(x,z) then return M.VOID_Y end
    return SurfaceHeight(x,z)
end
---@return number|nil
function M.GroundHeight(x,z)
    if M.home and M.home.Contains(x,z) then return M.home.Ground(x,z) and M.home.Height(x,z) or nil end
    if M.tree and M.tree.Contains(x,z) then return M.tree.Ground(x,z) and M.tree.Height(x,z) or nil end
    if M.HasGround(x,z) then return SurfaceHeight(x,z) end
    return nil
end

-- 断缘厚度以十余米尺度变化；所有边界共享同一函数，土唇不会在网格接缝处断开。
---@return number
function M.SoilDepth(x,z)
    return .18 + .28*(.5+.5*math.sin(x*.13+z*.09))
        + .12*Noise.Value2(x*.07,z*.07,92)
end

-- 岛底随离岸距离内收，偏心岩体向下垂落；碰撞列和可见壳体均取这里的底高。
---@return number
local function BottomAt(x,z,distance,height)
    local edge = max(0,distance)
    local r = sqrt(x*x+z*z)
    local depth = r < 44 and 16 or 12
    local lobes = 4*math.exp(-((x+19)^2+(z-9)^2)/150)
        + 6*math.exp(-((x-20)^2+(z+19)^2)/90)
        + 4*math.exp(-((x+52)^2+(z+25)^2)/100)
    local rim = 1.15 + 1.4*(.5+.5*math.sin(x*.12+z*.07))
        + .65*Noise.Value2(x*.07,z*.07,93)
    local t = min(1,edge/(r<44 and 12 or 8))
    -- 非零起始斜率让岩面从岸边就开始向内下切，不留下整圈平底亮腰带。
    local taper = t*(.65+.35*t)
    return min(height-1.0, M.RING_Y-rim
        - (depth + lobes + Noise.Value2(x*.12,z*.12,91)*2) * taper)
end

function M.BottomHeight(x,z)
    return BottomAt(x,z,M.EdgeDistance(x,z),SurfaceHeight(x,z))
end

-- 仅永久岛面可记录安全点：排除崖缘、台阶、墙顶和活动碎片。
---@return boolean
function M.IsSafeGround(x,y,z)
    if M.home and M.home.Contains(x,z) then return M.home.Safe(x,y,z) end
    if M.tree and M.tree.Contains(x,z) then return M.tree.Safe(x,y,z) end
    if not M.HasGround(x,z,M.ISLAND.safeMargin) or M.InStairFootprint(x,z) then return false end
    return abs(y-SurfaceHeight(x,z)) < .45
end

-- 碰撞层顶面高度（0.5m 量化，略偏向下取：宁可脚陷进草里一点，也不要悬空）
local function CollisionTop(x,z,h)
    -- 0.5m 粗网格的台阶前沿比石阶偏半格，叠上去会给胶囊两套立面/内部边。
    -- 脚印边界对齐粗网格；地基仍存在，破坏/回溯后不凭空生成上塔的隐藏坡道。
    local d = abs(z)
    if abs(x) < math.ceil(M.STAIR_WALL_HALF / M.CELL) * M.CELL
        and d >= floor(M.STAIR_START / M.CELL) * M.CELL and d < M.STAIR_JOIN then return -1.0 end
    local r2 = x * x + z * z
    if r2 < (M.COURT_R - 0.25) ^ 2 then return -1.0 end -- 龙庭地砖体积自带碰撞
    -- 0.5m 量化会把平缓起伏切成单格宽的半米台坎（窄于胶囊直径，反复踏上又滑落 = 卡脚）。
    if M.InBumpy(x, z) then return M.CapHeight(h) end
    return floor(h * 2.0 + 0.3) * 0.5
end

function M.CollideHeight(x, z, height)
    if M.home and M.home.Contains(x,z) then return M.Height(x,z) end
    if M.tree and M.tree.Contains(x,z) then return M.Height(x,z) end
    if not M.HasGround(x,z) then return M.VOID_Y end
    return CollisionTop(x,z,height or SurfaceHeight(x,z))
end

-- 显示层高度（藏在龙庭地砖 / 石阶下面）
function M.VisualHeight(x, z)
    -- 扶墙也负责遮住侧边三角面；结束压低在平台体积内，三角面升到 y=6 后才交回 Terrain。
    if abs(x) <= M.STAIR_WALL_HALF and abs(z) >= M.STAIR_START - M.CELL
        and abs(z) <= M.STAIR_JOIN - M.CELL then return -1.2 end
    local r2 = x * x + z * z
    -- 旧值 R-0.35 留出一圈 y=0 的 Terrain 与地砖同面；连三角面跨格范围一起藏在台缘下。
    if r2 < (M.COURT_R + 0.4) ^ 2 then return -1.2 end
    return SurfaceHeight(x, z)
end

-- 岩石配色（浮岩等体素岩块用）：倾斜 + 三维噪声扭曲的岩层，避免水平环带
local STRATA = { P.CLIFF_A, P.CLIFF_B, P.CLIFF_D, P.CLIFF_B, P.CLIFF_C, P.CLIFF_A }

local function StrataAt(y, x, z)
    local warp = Noise.Value3(x * 0.15, y * 0.15, z * 0.15, 31) * 3.0
    local s = y * 0.8 + x * 0.12 + z * 0.07 + warp
    local band = floor(s + Noise.Hash3(floor(x * 4), floor(y * 4), floor(z * 4)) * 0.9)
    return STRATA[(band % #STRATA) + 1]
end
M.StrataAt = StrataAt

-- 是否属于铺路
function M.IsPath(x, z)
    local r = sqrt(x * x + z * z)
    -- 南侧主路：出生点 → 城门 → 桥
    if abs(x) < 2.0 + Noise.Value2(z * 0.4, 1, 41) * 0.8 and z < -M.ISLAND.ringInner and z > -68 then return true end
    -- 内环铺石平台（柱廊一圈）
    if r >= M.COURT_R and r < 27.0 + (Noise.Value2(x * 0.3, z * 0.3, 42) - 0.5) * 1.5 then return true end
    -- 内环南北向直路（桥头 → 阶梯顶）
    if abs(x) < 3.0 and abs(z) >= M.STAIR_END - 0.5 and r < M.ISLAND.mainRadius then return true end
    -- 北殿前的石板地
    if abs(x) < 11 and z > 52 and z < 67 then return true end
    return false
end

-- ---------------------------------------------------------------- 碰撞层（隐藏体素）
local hiddenMat_ = nil
function M.HiddenMaterial()
    if hiddenMat_ ~= nil then return hiddenMat_ end
    local m = Material:new()
    if not m:SetSurfaceShader("Shaders/BLGL/HiddenVoxel.shader") then
        print("RuinsTerrain: HiddenVoxel.shader failed; collision voxels will be visible")
        return nil
    end
    hiddenMat_ = m
    return m
end

---@param world VoxelPhysicsWorld
local function BuildCollision(world)
    local c, N, x0 = M.CELL, math.floor(M.HALF*2/M.CELL), -M.HALF
    local H, C, B = {}, {}, {}
    for i=-1,N do
        Checkpoint()
        H[i],C[i],B[i] = {},{},{}
        for k=-1,N do
            local x,z=x0+(i+.5)*c,x0+(k+.5)*c
            local edge=M.EdgeDistance(x,z)
            local h=edge>=0 and SurfaceHeight(x,z) or M.VOID_Y
            H[i][k]=h
            C[i][k]=h~=M.VOID_Y and CollisionTop(x,z,h) or M.VOID_Y
            if C[i][k]~=M.VOID_Y and M.InBumpy(x,z) then C[i][k]=M.RING_Y end
            B[i][k]=h~=M.VOID_Y and math.floor(BottomAt(x,z,edge,h)/c)*c or M.VOID_Y
        end
    end
    M.heightMap=H
    local vols, hidden = {},M.HiddenMaterial()
    local CH=32 -- 16m：减少空洞块包围盒的浪费
    local allocated,solid=0,0
    for ci=0,N-1,CH do for ck=0,N-1,CH do
        Checkpoint()
        local i1,k1=min(N-1,ci+CH-1),min(N-1,ck+CH-1)
        local lo,hi=1e9,-1e9
        for i=ci,i1 do for k=ck,k1 do
            if C[i][k]~=M.VOID_Y then lo=min(lo,B[i][k]); hi=max(hi,C[i][k]) end
        end end
        if hi>lo then
            local ny=math.floor((hi-lo)/c+.5)
            local nx,nz=i1-ci+1,k1-ck+1
            local vol=world:CreateVolume(nx,ny,nz,c,Vector3(x0+ci*c,lo,x0+ck*c))
            local g=vol:GetGrid()
            for i=ci,i1 do for k=ck,k1 do
                if C[i][k]~=M.VOID_Y then
                    local top=math.floor((C[i][k]-lo)/c+.5)-1
                    local bottom=math.floor((B[i][k]-lo)/c+.5)
                    if top>=bottom then
                        g:FillBox(i-ci,bottom,k-ck,i-ci,top,k-ck,true)
                        solid=solid+top-bottom+1
                    end
                end
            end end
            g:PaintBox(0,0,0,nx-1,ny-1,nz-1,P.CLIFF_B)
            vol.destructible,vol.evictable=false,false
            if hidden then vol.material=hidden end
            world:FinalizeVolume(vol); vol:RebuildGeometry()
            vols[#vols+1]=vol; allocated=allocated+nx*ny*nz
        end
    end end
    -- 细盖层：每 16m 一块，0.25m 体素，只铺在外环起伏区的粗网格顶面上。
    local q=c/M.CAP
    for ci=0,N-1,CH do for ck=0,N-1,CH do
        Checkpoint()
        local i1,k1=min(N-1,ci+CH-1),min(N-1,ck+CH-1)
        local nx,nz=(i1-ci+1)*q,(k1-ck+1)*q
        local tops,top={},0
        for a=0,nx-1 do for b=0,nz-1 do
            local i,k=ci+a//q,ck+b//q
            local x,z=x0+ci*c+(a+.5)*M.CAP,x0+ck*c+(b+.5)*M.CAP
            if C[i][k]==M.RING_Y and M.InBumpy(x,z) then
                local layers=math.floor((M.CapHeight(M.Height(x,z))-M.RING_Y)/M.CAP+.5)
                if layers>0 then tops[a*nz+b]=layers;top=max(top,layers) end
            end
        end end
        if top>0 then
            local vol=world:CreateVolume(nx,top,nz,M.CAP,Vector3(x0+ci*c,M.RING_Y,x0+ck*c))
            local g=vol:GetGrid()
            for key,layers in pairs(tops) do
                local a,b=key//nz,key%nz
                g:FillBox(a,0,b,a,layers-1,b,true)
                solid=solid+layers
            end
            g:PaintBox(0,0,0,nx-1,top-1,nz-1,P.CLIFF_B)
            vol.destructible,vol.evictable=false,false
            if hidden then vol.material=hidden end
            world:FinalizeVolume(vol); vol:RebuildGeometry()
            vols[#vols+1]=vol; allocated=allocated+nx*top*nz
        end
    end end
    M.collisionStats={chunks=#vols,allocated=allocated,solid=solid}
    print(string.format("RuinsTerrain: %d island chunks, %d allocated / %d solid cells",#vols,allocated,solid))
    return vols
end

-- ---------------------------------------------------------------- 显示层（Terrain + 草）
-- Metre-scale fields shared by both islands; paths and shore exclusions are site-specific.
function M.DirtPatch(x,z,pathAt)
    local dirt = Smooth(0.68, 0.8, Noise.Fbm2(x * 0.09, z * 0.09, 3, 81))
    if pathAt and (pathAt(x-1.2,z) or pathAt(x+1.2,z) or pathAt(x,z-1.2) or pathAt(x,z+1.2)) then
        return max(dirt,0.55)
    end
    return dirt
end

function M.MeadowDensity(x,z,dirt)
    local patch = Smooth(0.25, 0.55, Noise.Fbm2(x * 0.2, z * 0.2, 2, 83))
    return (1 - dirt * 0.85) * (0.55 + 0.45 * patch)
end

-- 控制图：R 铺石路  G 泥土  B 强制岩面  A 草地密度（GrassField 读 A）
-- 像素 (px, py) ↔ 世界 x = -HALF + px * 0.5，z = +HALF - py * 0.5（第 0 行是 +Z 北侧，同 Terrain UV）
local function BuildSplat(VH, NV)
    local img = Image:new()
    img:SetSize(NV, NV, 4)
    local c = M.CELL
    local x0 = -M.HALF
    local GW = {}
    for i = 0, NV - 1 do GW[i] = {} end
    M.grassWeight = GW
    local function Hv(i, k)
        i = max(0, min(NV - 1, i))
        k = max(0, min(NV - 1, k))
        return VH[i][k]
    end
    for py = 0, NV - 1 do
        Checkpoint()
        local k = NV - 1 - py
        local z = x0 + k * c
        for i = 0, NV - 1 do
            local x = x0 + i * c
            local h = VH[i][k]
            local r = sqrt(x * x + z * z)
            local slope = max(abs(Hv(i + 1, k) - Hv(i - 1, k)), abs(Hv(i, k + 1) - Hv(i, k - 1))) / (2 * c)
            local path = M.IsPath(x, z) and 1.0 or 0.0
            local court = r < M.COURT_R + 0.2 or M.InStair(x, z)
            -- 泥土：路边、峡谷底、零星斑块
            local dirt = M.DirtPatch(x,z,path < 0.5 and M.IsPath or nil)
            if h < M.RAVINE_Y + 2.5 then dirt = max(dirt, 0.75) end
            local rock = Smooth(0.9, 1.4, slope)
            if h > M.SNOW_Y then rock = max(rock, 0.3) end
            local grass = 1.0
            if court or path > 0.5 then grass = 0 end
            grass = grass * (1 - Smooth(0.55, 0.85, slope))
            if h < M.RAVINE_Y + 2.5 then grass = grass * 0.35 end
            if h > M.SNOW_Y - 2 then grass = grass * Smooth(M.SNOW_Y, M.SNOW_Y - 2, h) end
            -- 稀疏处带一点随机空斑（草甸不是均匀地毯）
            grass = grass * M.MeadowDensity(x,z,dirt)
            -- 外城墙脚（墙基半宽 1.3m）外 0.7m 的滴水带：檐下雨水冲刷，只剩碎石泥土、草很稀。
            -- 建筑因此"坐"进地面；也少生成一圈贴墙的草叶。
            local wallFoot = 1 - Smooth(1.45, 2.3, abs(r - M.WALL_R))
            if wallFoot > 0 and path < 0.5 then
                dirt = max(dirt, wallFoot * 0.9)
                grass = grass * (1 - wallFoot * 0.85)
            end
            grass = max(0, min(1, grass))
            if not M.HasGround(x,z,1.25) then grass=0 end
            GW[i][k] = grass
            img:SetPixel(i, py, Color(path, dirt, rock, grass))
        end
    end
    local tex = Texture2D:new()
    tex:SetNumLevels(1)
    tex:SetData(img, true)
    tex:SetFilterMode(FILTER_BILINEAR)
    tex:SetAddressMode(COORD_U, ADDRESS_CLAMP)
    tex:SetAddressMode(COORD_V, ADDRESS_CLAMP)
    return tex
end

-- 同格中心裁剪顶/底，四邻空列才封侧缘。分块限制 Web 单网格顶点数。
---@param scene Scene
---@param mat Material
local function BuildIslandMesh(scene,mat,top)
    local c,N=M.CELL,math.floor(M.HALF*2/M.CELL)
    -- 48 格（24m）一块：岩壳不投影，128 块 → 约 36 块，主视角少约 70 个批次；
    -- 单块最多约 1.2 万顶点，仍低于 Web 单网格 65535 的上限（下方会打印最大块）。
    local CH=48
    local triangles,chunks=0,0
    local chunkTris,maxChunkTris=0,0
    local function Land(i,k)
        return M.heightMap[i] and M.heightMap[i][k]~=nil and M.heightMap[i][k]~=M.VOID_Y
    end
    -- Top heights already exist for the grass surface. Only vertices touching
    -- a solid cell can appear in the shell or contribute a shoreline normal.
    local bottom,shore={},{}
    for i=0,N do
        Checkpoint()
        bottom[i]={}
        for k=0,N do
            local count=(Land(i,k) and 1 or 0)+(Land(i-1,k) and 1 or 0)
                +(Land(i,k-1) and 1 or 0)+(Land(i-1,k-1) and 1 or 0)
            if count>0 then
                local x,z=-M.HALF+i*c,-M.HALF+k*c
                bottom[i][k]=min(top[i][k]-.75,M.BottomHeight(x,z))
                if count<4 then shore[i*(N+1)+k]={} end
            end
        end
    end
    local function V(i,k,h) return Vector3(-M.HALF+i*c,h,-M.HALF+k*c) end
    local function ShoreKey(v)
        local i,k=floor((v.x+M.HALF)/c+.5),floor((v.z+M.HALF)/c+.5)
        local entry=shore[i*(N+1)+k]
        if entry then return entry,v.y==bottom[i][k] and "base" or "lip" end
    end
    ---@param a Vector3
    ---@param b Vector3
    ---@param d Vector3
    local function Accumulate(a,b,d)
        if not ShoreKey(a) and not ShoreKey(b) and not ShoreKey(d) then return end
        local ab=b-a --[[@as Vector3]]
        local face=ab:CrossProduct(d-a):Normalized()
        local vertices={a,b,d}
        for j,v in ipairs(vertices) do
            local entry,level=ShoreKey(v)
            if entry then
                local vu=vertices[j%3+1]-v --[[@as Vector3]]
                local vw=vertices[(j+1)%3+1]-v --[[@as Vector3]]
                local u,w=vu:Normalized(),vw:Normalized()
                local angle=math.acos(max(-1,min(1,u.x*w.x+u.y*w.y+u.z*w.z)))
                entry[level]=(entry[level] or Vector3.ZERO)+face*angle
            end
        end
    end
    -- 第一遍仅累加岸点真实面法线，第二遍输出；不缓存整套顶点或重建碰撞。
    for pass=1,2 do
    if pass==2 then
        for _,entry in pairs(shore) do
            for level,normal in pairs(entry) do entry[level]=normal:Normalized() end
        end
    end
    for ci=0,N-1,CH do for ck=0,N-1,CH do
        Checkpoint()
        local geom
        ---@param a Vector3
        ---@param b Vector3
        ---@param d Vector3
        local function Tri(a,b,d,soil,rockFace)
            if pass==1 then
                if rockFace then Accumulate(a,b,d) end
                return
            end
            if not geom then
                local node=scene:CreateChild("IslandShell")
                geom=node:CreateComponent("CustomGeometry")
                geom:BeginGeometry(0,TRIANGLE_LIST)
                geom.castShadows=true
                chunks=chunks+1
            end
            local ab=b-a --[[@as Vector3]]
            local normal=ab:CrossProduct(d-a):Normalized()
            for _,v in ipairs({a,b,d}) do
                local vertexNormal=normal
                if rockFace then
                    local entry,level=ShoreKey(v)
                    if entry and entry[level] then vertexNormal=entry[level] end
                end
                geom:DefineVertex(v); geom:DefineNormal(vertexNormal)
                geom:DefineTexCoord(Vector2((v.x+M.HALF)/(M.HALF*2),(M.HALF-v.z)/(M.HALF*2)))
                geom:DefineColor(Color(soil or 0,0,0,1))
            end
            triangles=triangles+1
            chunkTris=chunkTris+1
        end
        local function Quad(a,b,d,e,soil,rockFace) Tri(a,b,d,soil,rockFace); Tri(a,d,e,soil,rockFace) end
        -- 平坦岛内每 4m 合并顶面；底面使用带全部边界点的扇形，避免 T 接缝。
        -- 崖缘/台阶保留 .5m，不把小洞跨接成面。
        local used={}
        local function Key(i,k) return i*(N+1)+k end
        for i=ci,min(N-1,ci+CH-1) do
            Checkpoint()
            for k=ck,min(N-1,ck+CH-1) do if Land(i,k) and not used[Key(i,k)] then
            local size=8
            local merge=i+size<=min(N,ci+CH) and k+size<=min(N,ck+CH)
            local h=top[i][k]
            local low,high=h,h
            if merge then
                for ii=i,i+size do
                    for kk=k,k+size do
                        if not Land(ii,kk) or not Land(ii-1,kk-1) or used[Key(ii,kk)]
                            or abs(top[ii][kk]-h)>1.0 then
                            merge=false
                            break
                        end
                        low=min(low,top[ii][kk]); high=max(high,top[ii][kk])
                    end
                    if not merge then break end
                end
            end
            if merge then
                -- 只有完全等高才压成四角面；近似等高也保留边界点，避免邻片微缝。
                if high==low then
                    Quad(V(i,k,h),V(i,k+size,h),V(i+size,k+size,h),V(i+size,k,h))
                else
                    local tr={}
                    for t=0,size-1 do tr[#tr+1]=V(i,k+t,top[i][k+t]) end
                    for t=0,size-1 do tr[#tr+1]=V(i+t,k+size,top[i+t][k+size]) end
                    for t=0,size-1 do tr[#tr+1]=V(i+size,k+size-t,top[i+size][k+size-t]) end
                    for t=0,size-1 do tr[#tr+1]=V(i+size-t,k,top[i+size-t][k]) end
                    local tm=V(i+size/2,k+size/2,top[i+size/2][k+size/2])
                    for n=1,#tr do Tri(tm,tr[n],tr[n%#tr+1]) end
                end
                local rim={}
                for t=0,size-1 do rim[#rim+1]=V(i,k+t,bottom[i][k+t]) end
                for t=0,size-1 do rim[#rim+1]=V(i+t,k+size,bottom[i+t][k+size]) end
                for t=0,size-1 do rim[#rim+1]=V(i+size,k+size-t,bottom[i+size][k+size-t]) end
                for t=0,size-1 do rim[#rim+1]=V(i+size-t,k,bottom[i+size-t][k]) end
                local mid=V(i+size/2,k+size/2,bottom[i+size/2][k+size/2])
                for n=1,#rim do Tri(mid,rim[n%#rim+1],rim[n],nil,true) end
                for ii=i,i+size-1 do for kk=k,k+size-1 do used[Key(ii,kk)]=true end end
            else
            local a,b,d,e=V(i,k,top[i][k]),V(i,k+1,top[i][k+1]),V(i+1,k+1,top[i+1][k+1]),V(i+1,k,top[i+1][k])
            local aa,bb,dd,ee=V(i,k,bottom[i][k]),V(i,k+1,bottom[i][k+1]),V(i+1,k+1,bottom[i+1][k+1]),V(i+1,k,bottom[i+1][k])
            local function Edge(v,w,vb,wb)
                local vs=v-Vector3(0,M.SoilDepth(v.x,v.z),0)
                local ws=w-Vector3(0,M.SoilDepth(w.x,w.z),0)
                Quad(w,v,vs,ws,1); Quad(ws,vs,vb,wb,nil,true)
            end
            -- 岸线外凸角切 45°：0.5m 方格的岸线远看是一圈锯齿，切掉两侧都临空的角，
            -- 45° 台阶变成直斜边，长台阶只在拐点处出现短斜边。碰撞仍按 0.5m 格（差一个 0.35m 角）。
            -- 循环顺序 a→b→d→e；边 j 从 L[j] 到 L[j+1]，nb[j] 为该边外侧格是否有地。
            ---@type Vector3[]
            local L={a,b,d,e}
            ---@type Vector3[]
            local LB={aa,bb,dd,ee}
            local nb={Land(i-1,k),Land(i,k+1),Land(i+1,k),Land(i,k-1)}
            local diag={Land(i-1,k-1),Land(i-1,k+1),Land(i+1,k+1),Land(i+1,k-1)}
            local cut=nil
            for j=1,4 do
                local p,n2,n3=(j+2)%4+1,j%4+1,(j+1)%4+1
                if not nb[p] and not nb[j] and nb[n2] and nb[n3] and not diag[j] then cut=j end
            end
            if cut then
                local j=cut
                local nx,op,pv=L[j%4+1],L[(j+1)%4+1],L[(j+2)%4+1]
                local nxb,opb,pvb=LB[j%4+1],LB[(j+1)%4+1],LB[(j+2)%4+1]
                Tri(nx,op,pv); Tri(pvb,opb,nxb,nil,true)
                Edge(pv,nx,pvb,nxb)
            else
            Quad(a,b,d,e); Quad(aa,ee,dd,bb,nil,true)
            if not nb[1] then Edge(a,b,aa,bb) end
            if not nb[2] then Edge(b,d,bb,dd) end
            if not nb[3] then Edge(d,e,dd,ee) end
            if not nb[4] then Edge(e,a,ee,aa) end
            end
            end
        end end end
        if geom then geom:Commit(); geom:SetMaterial(mat) end
        maxChunkTris=max(maxChunkTris,chunkTris); chunkTris=0
    end end
    end -- 两遍几何枚举结束；只有第二遍分配 CustomGeometry
    M.meshStats={triangles=triangles,chunks=chunks}
    print(string.format("RuinsTerrain: island shell %d triangles / %d chunks (largest %d vertices)",triangles,chunks,maxChunkTris*3))
end

---@param splat Texture2D
---@param half number
---@param voxelFrame Vector4?
---@return Material
function M.NewGroundMaterial(splat,half,voxelFrame)
    local mat = Material:new()
    if mat:SetSurfaceShader("Shaders/BLGL/RuinsGround.shader") then
        mat:SetSurfaceTexture("splat_map", splat)
        mat:SetShaderParameter("world_half", Variant(half))
        mat:SetShaderParameter("snow_y", Variant(M.SNOW_Y))
        mat:SetShaderParameter("deep_y", Variant(M.RAVINE_Y + 2.0))
        if voxelFrame then mat:SetShaderParameter("ground_frame", Variant(voxelFrame)) end
    else
        print("RuinsTerrain: RuinsGround.shader failed, using PBRNoTexture")
        mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
        mat:SetShaderParameter("MatDiffColor", Variant(Color(0.35, 0.5, 0.25)))
    end
    return mat
end

---@param scene Scene
local function BuildVisual(scene)
    local t0 = os.clock()
    local c = M.CELL
    local NV = (math.tointeger(M.HALF * 2 / c) or 336) + 1   -- 337 顶点
    local x0 = -M.HALF
    local VH = {}
    for i = 0, NV - 1 do
        Checkpoint()
        local row = {}
        local x = x0 + i * c
        for k = 0, NV - 1 do row[k] = M.VisualHeight(x, x0 + k * c) end
        VH[i] = row
    end
    -- 16 位高度图：R = 高位、G = 低位（Terrain 对 ≥2 通道的图按 R + G/256 读取）
    local range = M.Y_TOP - M.Y_BASE
    local unit = range / 255.0
    local img = Image:new()
    local sourceN=math.floor((NV-1)/2)+1 -- 草高度源 1m，控制图仍为 .5m
    img:SetSize(sourceN, sourceN, 3)
    for py = 0, sourceN - 1 do
        Checkpoint()
        local k = (sourceN - 1 - py)*2
        for i = 0, sourceN - 1 do
            local v = (VH[i*2][k] - M.Y_BASE) / unit
            if v < 0 then v = 0 elseif v > 255.99 then v = 255.99 end
            local hiB = floor(v)
            local loB = floor((v - hiB) * 256)
            img:SetPixelInt(i, py, hiB | (loB << 8))
        end
    end
    local node = scene:CreateChild("RuinsGround")
    node.position = Vector3(0, M.Y_BASE, 0)
    local t = node:CreateComponent("Terrain")
    t.patchSize = 8 -- 169 顶点 = 21 个 8m patch + 1，避免宽度被截断
    t.spacing = Vector3(c*2, unit, c*2)
    t.smoothing = false
    t.maxLodLevels = 3
    t.lodBias = 2.0
    t.castShadows = false
    t.heightMap = img
    t.viewMask = 0 -- 仅 GrassField 高度源；无 CollisionShape、无碰撞地板
    -- 同一张 1m 高度图给体素建筑的落地遮蔽查表（只建一次贴图）。
    require("ruins.GroundContact").SetRegion("a", img, -M.HALF, M.HALF, 1 / (c * 2), M.Y_BASE, unit)

    local splat = BuildSplat(VH, NV)
    M.splat = splat
    local mat = M.NewGroundMaterial(splat,M.HALF)
    t.material = mat
    BuildIslandMesh(scene,mat,VH)
    M.groundMaterial = mat
    M.terrain = t
    M.terrainNode = node
    -- 方向自检：Terrain:GetHeight 与解析高度应一致
    local probe = Vector3(-40, 0, 60)
    print(string.format("RuinsTerrain: visual %dx%d in %.2fs, probe terrain=%.2f expect=%.2f", NV, NV, os.clock() - t0,
        t:GetHeight(probe), M.VisualHeight(probe.x, probe.z)))
    return node
end

-- 草地：GrassField（GPU 草叶）+ 野花；不支持的设备退回卡片草簇
---@param scene Scene
-- GrassField 扩展在部分 Web 引擎才有，当前 SDK 的 .emmylua 未收录；局部声明实际使用接口。
---@class RuinsGrassField: Component
---@field supported boolean
---@field material Material
---@field windDirection Vector2
---@field windStrength number
---@field windSpeed number
---@field SetInteractor fun(self:RuinsGrassField, slot:integer, pos:Vector3, radius:number)
local function cloneGrassMaterial(original, recompileShaders)
    local material = original:Clone()
    if recompileShaders then
        -- The Android ESSL package and the runtime compiler use different varying names.
        -- Give both stages fresh cache keys on the cloned material so they compile as a pair.
        local cacheDefine = " RUINS_GRASS_GLES_LINK_FIX"
        material:SetVertexShaderDefines(material:GetVertexShaderDefines() .. cacheDefine)
        material:SetPixelShaderDefines(material:GetPixelShaderDefines() .. cacheDefine)
    end
    return material
end

local function nativeGrass(field,prepareMaps)
    local node = field.terrainNode
    local create=node.CreateComponent --[[@as fun(self:Node,name:string):RuinsGrassField|nil]]
    local grass = create(node,"GrassField")
    field.grass=grass
    if not grass or not grass.supported then return false end
    grass.enabled=false
    if prepareMaps then prepareMaps(field) end
    grass.densityMap = field.splat
    grass.densityChannel = 3
    grass.densityRange = Vector2(0.15, 0.75)
    grass.density = 110
    grass.bladeHeight = Vector2(0.22, 0.55)
    grass.bladeWidth = Vector2(0.008, 0.016)
    grass.clumpSize = 0.7
    grass.lean = 0.45
    grass.maxSlope = 42
    grass.viewDistance = 48
    grass.densityFalloffDistance = 16
    grass.castShadows = false
    grass.windDirection = Vector2(1, 0.35)
    grass.windStrength = 0.32
    grass.windSpeed = 3.5
    grass.gustSize = 14
    grass.flutter = 0.35
    grass.trampleRecoveryTime = 5
    local recompileShaders = GetPlatform() == "Android"
    local gm = cloneGrassMaterial(grass.material, recompileShaders)
    -- 线性色。草尖是阳光下的亮黄绿，根部保留深色给层次；原值（尖 .17/.30/.06）真机上偏橄榄、发闷。
    gm:SetShaderParameter("GrassRootColor", Variant(Vector4(0.024, 0.060, 0.012, 1.1)))
    gm:SetShaderParameter("GrassTipColor", Variant(Vector4(0.26, 0.44, 0.07, 0)))
    gm:SetShaderParameter("GrassDryColor", Variant(Vector4(0.44, 0.38, 0.10, 0.16)))
    grass.material = gm
    grass.enabled=true
    -- 野花：白 / 金 / 时之蓝
    local fl = create(node,"GrassField")
    if not fl then return true end
    if not fl.supported then node:RemoveComponent(fl);return true end
    field.flowers=fl
    fl.plantType = _G["GRASS_PLANT_FLOWER"]
    fl.densityMap = field.splat
    fl.densityChannel = 3
    fl.densityRange = Vector2(0.45, 0.95)
    fl.density = 2.5
    fl.bladeHeight = Vector2(0.38, 0.62)
    fl.bladeWidth = Vector2(0.003, 0.005)
    fl.flowerSize = 0.035
    fl.petalCount = 5
    fl.flowerCup = 0.3
    fl.viewDistance = 35
    fl.trampleRecoveryTime = 0
    fl.castShadows = false
    fl.windDirection = grass.windDirection
    fl.windStrength = grass.windStrength
    fl.windSpeed = grass.windSpeed
    local fm = cloneGrassMaterial(fl.material, recompileShaders)
    fm:SetShaderParameter("GrassFlowerColor", Variant(Vector4(0.85, 0.85, 0.80, 0)))
    fm:SetShaderParameter("GrassFlowerColor2", Variant(Vector4(0.25, 0.42, 0.95, 0.35)))
    fm:SetShaderParameter("GrassFlowerCenter", Variant(Vector4(0.95, 0.70, 0.20, 0.3)))
    fl.material = fm
    return true
end

function M.BuildGrass(scene,field,prepareMaps,checkpoint)
    local ok,native=pcall(nativeGrass,field,prepareMaps)
    if ok and native then return end
    if not ok then print("RuinsTerrain: GrassField setup failed: "..tostring(native)) end
    if field.flowers then field.terrainNode:RemoveComponent(field.flowers) end
    if field.grass then field.terrainNode:RemoveComponent(field.grass) end
    field.grass,field.flowers=nil,nil
    local sharedMaterial=M.tufts and M.tufts.material -- atmosphere updates this scene's fallback material
    field.tufts=require("ruins.GrassTufts").Build(scene,field,checkpoint,sharedMaterial)
end

-- 显示层顶点网格上的草地权重（0..1）
function M.GrassAt(x, z)
    local GW = M.grassWeight --[[@as table<number, table<number, number>>?]]
    if GW == nil then return 0 end
    local i = floor((x + M.HALF) / M.CELL + 0.5)
    local k = floor((z + M.HALF) / M.CELL + 0.5)
    local row = GW[i]
    if row == nil then return 0 end
    return row[k] or 0
end

-- 角色 / 龙压草：每帧调用
local function updateInteractor(field,slot,pos,radius)
    local g = field.grass --[[@as RuinsGrassField?]]
    if g ~= nil and g.enabled then g:SetInteractor(slot, pos, radius) end
    local fl = field.flowers --[[@as RuinsGrassField?]]
    if fl ~= nil and fl.enabled then fl:SetInteractor(slot, pos, radius) end
end

function M.SetInteractor(slot,pos,radius)
    updateInteractor(M,slot,pos,radius)
    -- Move the old island's slot away on the same update as the new island's slot.
    if M.home and M.home.field then updateInteractor(M.home.field,slot,pos,radius) end
    if M.tree and M.tree.field then updateInteractor(M.tree.field,slot,pos,radius) end
end

---@param world VoxelPhysicsWorld
---@param scene Scene
-- Components are scene-owned. Never carry terrain/grass handles into a new world.
function M.Stop()
    hiddenMat_=nil
    M.terrain,M.terrainNode,M.grass,M.flowers,M.tufts=nil,nil,nil,nil,nil
    M.splat,M.groundMaterial,M.heightMap,M.grassWeight=nil,nil,nil,nil
end
function M.Build(world, scene)
    M.Stop()
    local t0 = os.clock()
    local vols = BuildCollision(world)
    BuildVisual(scene)
    local ok, err = pcall(M.BuildGrass, scene, M, nil, Checkpoint)
    if not ok then print("RuinsTerrain: grass FAILED: " .. tostring(err)) end
    print(string.format("RuinsTerrain: total %.2fs", os.clock() - t0))
    return { volumes = vols }
end

-- 查表取地面高度（平滑真实高度；建造 / 摆放时用；超出范围走解析函数）
function M.HeightAt(x, z)
    if not M.HasGround(x,z) then return M.VOID_Y end
    local H = M.heightMap --[[@as table<number, table<number, number>>?]]
    if H ~= nil then
        local i = floor((x + M.HALF) / M.CELL)
        local k = floor((z + M.HALF) / M.CELL)
        local row = H[i]
        if row ~= nil and row[k] ~= nil then return row[k] end
    end
    return M.Height(x, z)
end

-- 龙庭大阶梯的踏面查询：隐形斜坡架在前沿上方，模型按这里沉到看得见的台面。
require("ruins.StairAssist").Register("ruins", function(x, z, y)
    if M.InStair(x, z) and abs(y-M.StairY(z))<.55 then return M.StairY(z), M.STAIR_RISE end
    return nil
end)

return M
