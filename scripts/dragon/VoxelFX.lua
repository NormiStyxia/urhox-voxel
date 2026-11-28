-- ====================================================================
-- VoxelFX.lua — 体素风特效工具箱（龙息先用，之后的破坏特效也走这里）
--
--   * 像素贴图：硬边小图（方块 / 十字星 / 雪花 / 像素云团），最近邻采样，不做柔边
--   * Emitter：引擎粒子发射器的薄封装（大量粒子：吐息流、烟、火花）；
--     颜色按阶梯跳变（Steps），不做平滑渐变
--   * Motes：Lua 驱动的像素公告板粒子（需要自定义轨迹的：螺旋汇聚、绕束旋转、弹跳火星）
--   * Debris：真正的小立方体碎块（重力、落地弹跳、旋转、结尾逐级缩小）
--   * IceCluster：刻面冰晶簇（平面六棱晶体网格，配 IceCrystal.shader），从地里升起、碎裂成立方体碎块
--   * GroundPainter：把地面体素临时改色（结霜 / 灼烧），可按半径蔓延和退回
-- 全部为纯视觉，不建物理体。
-- ====================================================================

local M = {}

-- 移动端 / Web 没有 LUT 色调映射兜底，加法混合粒子的 HDR 亮度会被泛光放大成整屏白，
-- 这里压低发光倍数；桌面端保持原样。
local IsLowFx = false
do
    local ok, PL = pcall(require, "urhox-libs.Platform.PlatformUtils")
    if ok and PL ~= nil then
        IsLowFx = PL.IsWebPlatform() or PL.IsMobilePlatform()
    end
end
M.IsLowFx = IsLowFx

local function Clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function Hash(n) return (math.sin(n * 127.1 + 311.7) * 43758.5453) % 1 end
M.Hash = Hash

-- ---------------------------------------------------------------- 像素贴图
-- 每种贴图是一张小图（字符画），'#' 实心、'+' 半亮、'.' 透明；放大显示时保持硬边。
local SPRITES = {
    square = {
        "######",
        "#++++#",
        "#++++#",
        "#++++#",
        "#++++#",
        "######",
    },
    cross = {
        "..#..",
        "..#..",
        "#####",
        "..#..",
        "..#..",
    },
    star = {
        "...#...",
        "...#...",
        "..+#+..",
        "###+###",
        "..+#+..",
        "...#...",
        "...#...",
    },
    flake = {
        "#..#..#",
        ".#.#.#.",
        "..###..",
        "###+###",
        "..###..",
        ".#.#.#.",
        "#..#..#",
    },
    cloud = {
        "...####...",
        "..######..",
        ".###++###.",
        "###++++###",
        "##++++++##",
        "##++++++##",
        "###++++###",
        ".###++###.",
        "..######..",
        "...####...",
    },
    dot = {
        "##",
        "##",
    },
}

---@type table<string, Texture2D>
local texCache = {}

---@return Texture2D
function M.Texture(kind)
    local cached = texCache[kind]
    if cached ~= nil then return cached end
    ---@type string[]
    local rows = SPRITES[kind] or SPRITES.square
    local h, w = #rows, #rows[1]
    -- 外留 1 像素透明边，避免最近邻采样在边缘取到相邻像素
    local W, H = w + 2, h + 2
    local img = Image()
    img:SetSize(W, H, 4)
    for y = 0, H - 1 do
        for x = 0, W - 1 do img:SetPixel(x, y, Color(0, 0, 0, 0)) end
    end
    for y = 1, h do
        local row = rows[y] or ""
        for x = 1, w do
            local ch = row:sub(x, x)
            if ch == "#" then img:SetPixel(x, y, Color(1, 1, 1, 1))
            elseif ch == "+" then img:SetPixel(x, y, Color(0.72, 0.72, 0.72, 1)) end
        end
    end
    local tex = Texture2D:new()
    tex:SetNumLevels(1)
    tex:SetFilterMode(FILTER_NEAREST)
    tex:SetData(img, true)
    texCache[kind] = tex
    return tex
end

-- 像素粒子材质（VoxelSprite.shader）：硬边、像素抖动淡出；glow = true 时颜色进 HDR 发光
function M.Material(kind, glow)
    local m = Material:new()
    if not m:SetSurfaceShader("Shaders/BLGL/VoxelSprite.shader") then
        print("VoxelFX: VoxelSprite.shader failed, fallback to particle technique")
        m:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffUnlitParticleAlpha.xml"))
        m:SetTexture(TU_DIFFUSE, M.Texture(kind))
        return m
    end
    m:SetSurfaceTexture("sprite_tex", M.Texture(kind))
    local rows = SPRITES[kind] or SPRITES.square
    m:SetShaderParameter("cells", Variant(#rows + 2))
    m:SetShaderParameter("glow", Variant(glow and (IsLowFx and 1.0 or 1.35) or 1.0))
    return m
end

-- 阶梯颜色：steps = { {t, Color}, ... }，每段颜色保持到下一个时间点再跳变
function M.Steps(fx, steps)
    for i, s in ipairs(steps) do
        fx:AddColorTime(s[2], s[1])
        local nxt = steps[i + 1]
        if nxt ~= nil then fx:AddColorTime(s[2], nxt[1] - 0.001) end
    end
end

-- ---------------------------------------------------------------- 引擎粒子发射器
---@class VoxelFXEmitter
---@field node Node
---@field fx ParticleEffect
---@field em ParticleEmitter
---@field on boolean
---@field rate number|nil

---@param parent Node
---@param o table { kind, additive, n, face, setup = function(fx) }
---@return VoxelFXEmitter
function M.Emitter(parent, name, o)
    local node = parent:CreateChild(name)
    local fx = ParticleEffect:new()
    fx:SetMaterial(M.Material(o.kind or "square", o.additive))
    fx:SetNumParticles(o.n or 300)
    fx:SetRelative(false)
    fx:SetUpdateInvisible(true)
    fx:SetMinEmissionRate(0)
    fx:SetMaxEmissionRate(0)
    o.setup(fx)
    local em = node:CreateComponent("ParticleEmitter")
    em:SetEffect(fx)
    em.castShadows = false
    if o.face ~= nil then em:SetFaceCameraMode(o.face) end
    em:SetEmitting(false)
    return { node = node, fx = fx, em = em, on = false }
end

---@param e VoxelFXEmitter
function M.SetEmit(e, on)
    if e.on ~= on then
        e.on = on
        e.em:SetEmitting(on)
    end
end

-- 调整发射率（同一个发射器在不同阶段喷得多 / 少）
---@param e VoxelFXEmitter
function M.SetRate(e, rate)
    if e.rate ~= rate then
        e.rate = rate
        e.fx:SetMinEmissionRate(rate * 0.85)
        e.fx:SetMaxEmissionRate(rate * 1.15)
    end
end

-- ---------------------------------------------------------------- Lua 驱动的像素粒子
---@class VoxelFXMoteItem
---@field idx integer
---@field age number
---@field pos Vector3
---@field vel Vector3
---@field life number
---@field size number
---@field colors Color[]
---@field grav number|nil
---@field drag number|nil
---@field ground number|nil
---@field bounce number|nil
---@field fn fun(m: VoxelFXMoteItem, dt: number, u: number)|nil

---@class VoxelFXMotes
---@field list VoxelFXMoteItem[]
local Motes = {}
Motes.__index = Motes

-- 临时调试：_G.FXTRACE 打开后按池统计生成次数与起始颜色，供验证脚本 FXTOP/FXBOT 调用。
local trace = {}
---@type { n: integer, cols: table<string, integer> }[]
---@param name string
---@param p VoxelFXMoteItem
function M.TraceSpawn(name, p)
    local t = trace[name]
    if t == nil then
        t = { n = 0, cols = {} }
        trace[name] = t
    end
    t.n = t.n + 1
    local c = p.colors and p.colors[1]
    if c ~= nil then
        local k = string.format('%.2f/%.2f/%.2f', c.r, c.g, c.b)
        t.cols[k] = (t.cols[k] or 0) + 1
    end
end

---@param tag string
function M.TraceDump(tag)
    local names = {}
    for k in pairs(trace) do names[#names + 1] = k end
    table.sort(names)
    print('FXTRACE ' .. tag)
    for _, k in ipairs(names) do
        local t = trace[k]
        local list = {}
        for c, n in pairs(t.cols) do list[#list + 1] = string.format('%s=%d', c, n) end
        table.sort(list)
        print(string.format('FXTRACE %-24s n=%d %s', k, t.n, table.concat(list, ' ')))
        trace[k] = nil
    end
end

---@param parent Node
function M.Motes(parent, name, n, kind, additive)
    local self = setmetatable({}, Motes)
    local node = parent:CreateChild(name)
    local bb = node:CreateComponent("BillboardSet")
    bb:SetMaterial(M.Material(kind, additive))
    bb:SetRelative(false)
    bb:SetSorted(false)
    bb.castShadows = false
    bb:SetNumBillboards(n)
    for i = 0, n - 1 do bb:GetBillboard(i).enabled = false end
    bb:Commit()
    self.node, self.bb, self.n, self.list, self.free = node, bb, n, {}, {}
    self.name = name
    for i = n, 1, -1 do self.free[#self.free + 1] = i - 1 end
    return self
end

-- 诺米法术专用：直接提交米制四边形，绕过 BILLBOARD 尺寸流/扩张矩阵。
-- 龙息仍使用原来的 Motes/Emitter，避免改变其性能和视觉路径。
---@param parent Node
---@param camera Node|nil
function M.WorldMotes(parent, name, n, kind, additive, camera)
    local self = setmetatable({}, Motes)
    local node = parent:CreateChild(name)
    local geometry = node:CreateComponent("CustomGeometry")
    geometry:SetNumGeometries(1)
    geometry:SetDynamic(true)
    geometry:SetMaterial(M.Material(kind, additive))
    geometry.castShadows = false
    node.enabled = false
    self.geometry, self.node, self.camera = geometry, node, camera
    self.deferDraw = camera ~= nil
    self.n, self.list, self.free = n, {}, {}
    self.name = name
    for i = n, 1, -1 do self.free[#self.free + 1] = i - 1 end
    print("VoxelFX: " .. name .. " uses world-space quads, capacity=" .. n)
    return self
end

function Motes:Draw()
    local geometry = self.geometry
    if geometry == nil then return end
    if #self.list == 0 then self.node.enabled = false; return end
    local camera = self.camera --[[@as Node?]]
    local right = camera and camera.worldRight or Vector3.RIGHT
    local up = camera and camera.worldUp or Vector3.UP
    local normal = -right:CrossProduct(up)
    geometry:BeginGeometry(0, TRIANGLE_LIST)
    local function Vertex(pos, x, y, color)
        geometry:DefineVertex(self.node:WorldToLocal(pos))
        geometry:DefineNormal(normal)
        geometry:DefineTexCoord(Vector2(x, y))
        geometry:DefineColor(color)
    end
    for _, m in ipairs(self.list) do
        local u = m.age / m.life
        -- Billboard.size 是半尺寸；改为明确顶点后保留同等米制面积。
        local size = m.size * ((u > .85) and .5 or ((u > .7) and .75 or 1))
        local r, h = right * size, up * size
        local p = m.pos
        local color = m.colors[math.min(#m.colors, math.floor(u * #m.colors) + 1)]
        Vertex(p-r-h,0,1,color); Vertex(p-r+h,0,0,color); Vertex(p+r+h,1,0,color)
        Vertex(p-r-h,0,1,color); Vertex(p+r+h,1,0,color); Vertex(p+r-h,1,1,color)
    end
    geometry:Commit()
    self.node.enabled = true
end

-- p = { pos, vel, life, size, colors = {Color...}（按寿命均分阶梯）, grav, drag, bounce, ground, fn(m, dt) }
function Motes:Spawn(p)
    local idx = table.remove(self.free)
    if idx == nil then return nil end
    p.idx, p.age = idx, 0.0
    if _G.FXTRACE and self.name ~= nil then M.TraceSpawn(self.name, p) end
    p.vel = p.vel or Vector3(0, 0, 0)
    p.size = p.size or 0.1
    self.list[#self.list + 1] = p
    return p
end

function Motes:Update(dt)
    local bb, list = self.bb, self.list
    local count = #list
    if count == 0 then return end
    local liveCount = 0
    for i = 1, count do
        local m = list[i]
        m.age = m.age + dt
        local u = m.age / m.life
        if u >= 1 then
            if bb ~= nil then bb:GetBillboard(m.idx).enabled = false end
            self.free[#self.free + 1] = m.idx
        else
            if m.fn ~= nil then
                m.fn(m, dt, u)
            else
                if m.grav ~= nil then m.vel = m.vel + Vector3(0, -m.grav * dt, 0) end
                if m.drag ~= nil then m.vel = m.vel * math.max(0, 1 - m.drag * dt) end
                m.pos = m.pos + m.vel * dt
                if m.ground ~= nil and m.pos.y < m.ground then
                    m.pos = Vector3(m.pos.x, m.ground, m.pos.z)
                    local b = m.bounce or 0
                    m.vel = Vector3(m.vel.x * 0.6, -m.vel.y * b, m.vel.z * 0.6)
                end
            end
            if bb ~= nil then
                local b = bb:GetBillboard(m.idx)
                b.enabled = true
                b.position = m.pos
                -- 尺寸也按阶梯：结尾两级缩小
                local s = m.size * ((u > 0.85) and 0.5 or ((u > 0.7) and 0.75 or 1.0))
                b.size = Vector2(s, s)
                local cs = m.colors
                local ci = math.min(#cs, math.floor(u * #cs) + 1)
                b.color = cs[ci]
                b.rotation = 0
            end
            liveCount = liveCount + 1
            list[liveCount] = m
        end
    end
    for i = liveCount + 1, count do list[i] = nil end
    -- Commit even when this frame killed the last mote: the disabled flags
    -- must reach the renderer before subsequent empty Update calls return.
    if bb ~= nil then bb:Commit()
    elseif not self.deferDraw then self:Draw()
    elseif #list == 0 then self.node.enabled = false end
end

function Motes:Count() return #self.list end

function Motes:Clear()
    local list = self.list
    if #list == 0 then return end
    for i = #list, 1, -1 do
        local m = list[i]
        if self.bb ~= nil then self.bb:GetBillboard(m.idx).enabled = false end
        self.free[#self.free + 1] = m.idx
        list[i] = nil
    end
    if self.bb ~= nil then self.bb:Commit() else self:Draw() end
end

-- ---------------------------------------------------------------- 立方体碎块
---@class VoxelFXDebrisItem
---@field node Node
---@field sm StaticModel
---@field pos Vector3
---@field vel Vector3

---@class VoxelFXDebris
local Debris = {}
Debris.__index = Debris

---@type table<string, Material>
local matCache = {}
-- 体素块材质（VoxelCube.shader）：纯色 + 自发光 + 边缘压暗；按颜色缓存
local function CubeMaterial(c, glow)
    local key = string.format("%.2f_%.2f_%.2f_%.2f", c.r, c.g, c.b, glow or 0)
    local m = matCache[key]
    if m ~= nil then return m end
    m = Material:new()
    local g = glow or 0
    if m:SetSurfaceShader("Shaders/BLGL/VoxelCube.shader") then
        m:SetShaderParameter("base_color", Variant(Color(c.r, c.g, c.b, 1.0)))
        m:SetShaderParameter("emit_color", Variant(Color(c.r * g, c.g * g, c.b * g, 1.0)))
    else
        m:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
        m:SetShaderParameter("MatDiffColor", Variant(Color(c.r, c.g, c.b, 1.0)))
        m:SetShaderParameter("MatEmissiveColor", Variant(Color(c.r * g, c.g * g, c.b * g)))
    end
    matCache[key] = m
    return m
end
M.CubeMaterial = CubeMaterial

---@param parent Node
---@param lazy boolean|nil Allocate cube nodes on first Spawn when true.
function M.Debris(parent, n, lazy)
    local self = setmetatable({}, Debris)
    self.items, self.free, self.live = {}, {}, {}
    self.parent, self.capacity, self.initialized = parent, n, false
    if not lazy then self:InitPool() end
    return self
end

function Debris:InitPool()
    if self.initialized then return end
    self.initialized = true
    local model = cache:GetResource("Model", "Models/Box.mdl")
    for i = 1, self.capacity do
        local node = self.parent:CreateChild("Cube" .. i)
        local sm = node:CreateComponent("StaticModel")
        sm:SetModel(model)
        sm.castShadows = (i % 3 == 0)
        node.enabled = false
        self.items[i] = { node = node, sm = sm }
        self.free[#self.free + 1] = self.items[i]
    end
end

-- p = { pos, vel, size, color, glow, life, spin, groundFn, bounce }
function Debris:Spawn(p)
    if not self.initialized then self:InitPool() end
    local it = table.remove(self.free)
    if it == nil then return nil end
    it.pos, it.vel, it.size, it.life, it.age = p.pos, p.vel or Vector3.ZERO, p.size or 0.1, p.life or 1.5, 0
    it.rot = Quaternion(math.random() * 360, math.random() * 360, math.random() * 360)
    it.spinAxis = Vector3(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5):Normalized()
    it.spin = p.spin or 360
    it.groundFn, it.bounce = p.groundFn, p.bounce or 0.35
    it.grav = p.grav or 22
    it.sm:SetMaterial(CubeMaterial(p.color, p.glow))
    it.node.enabled = true
    self.live[#self.live + 1] = it
    return it
end

function Debris:Update(dt)
    local live = self.live
    local count = #live
    if count == 0 then return end
    local liveCount = 0
    for i = 1, count do
        local it = live[i]
        it.age = it.age + dt
        local u = it.age / it.life
        if u >= 1 then
            it.node.enabled = false
            self.free[#self.free + 1] = it
        else
            it.vel = it.vel + Vector3(0, -it.grav * dt, 0)
            local p = Vector3(it.pos.x + it.vel.x * dt, it.pos.y + it.vel.y * dt, it.pos.z + it.vel.z * dt)
            local gy = it.groundFn ~= nil and it.groundFn(p.x, p.z) or -1e9
            local half = it.size * 0.5
            if p.y < gy + half then
                p = Vector3(p.x, gy + half, p.z)
                if math.abs(it.vel.y) > 1.2 then
                    it.vel = Vector3(it.vel.x * 0.55, -it.vel.y * it.bounce, it.vel.z * 0.55)
                    it.spin = it.spin * 0.6
                else
                    it.vel = Vector3(it.vel.x * 0.8, 0, it.vel.z * 0.8)
                    it.spin = it.spin * 0.9
                end
            end
            it.pos = p
            it.rot = Quaternion(it.spin * dt, it.spinAxis) * it.rot
            it.node.position = p
            it.node.rotation = it.rot
            -- 结尾逐级缩小（体素感：一档一档变小）
            local s = it.size * ((u > 0.9) and 0.35 or ((u > 0.78) and 0.65 or 1.0))
            it.node.scale = Vector3(s, s, s)
            liveCount = liveCount + 1
            live[liveCount] = it
        end
    end
    for i = liveCount + 1, count do live[i] = nil end
end

function Debris:Clear()
    local live = self.live
    for i = #live, 1, -1 do
        local it = live[i]
        it.node.enabled = false
        self.free[#self.free + 1] = it
        live[i] = nil
    end
end

-- ---------------------------------------------------------------- 晶簇数据
---@class VoxelFXCrystal
---@field holder Node
---@field volume VoxelVolume|nil
---@field height number
---@field radius number
---@field voxels integer
---@field off Vector3
---@field base Vector3
---@field delay number
---@field yaw number
---@field state string
---@field grow number
---@field age number
---@field lean number
---@field out Vector3
---@field glint number

-- ---------------------------------------------------------------- 冰晶簇（平面刻面网格）
-- 一簇 = 一根主晶 + 若干外倾侧晶。每根晶体是六棱柱 + 六棱锥尖顶，逐面平直法线（硬朗刻面，
-- 不是体素小方块），配 IceCrystal.shader 做三档明暗 / 透光 / 棱线。顶点数据约定见 shader 头注释。
-- opts = { height, radius, count, seed, tip(尖顶占高度比例), sides }
-- 返回 VoxelFXCrystal（holder 初始隐藏；volume 为 nil）
---@param parent Node
---@param material Material
function M.IceCluster(parent, name, material, opts)
    local seed = opts.seed or 1
    local count = opts.count or 3
    local sides = opts.sides or 6
    local holder = parent:CreateChild(name)
    -- 网格直接挂在 holder 上：Node.enabled 只管自己这一层，挂子节点会隐藏不掉
    local geom = holder:CreateComponent("CustomGeometry")
    geom:BeginGeometry(0, TRIANGLE_LIST)

    local function Vert(p, n, u, v, h, tipFlag, rnd)
        geom:DefineVertex(p)
        geom:DefineNormal(n)
        geom:DefineColor(Color(h, tipFlag, rnd, 1.0))
        geom:DefineTexCoord(Vector2(u, v))
    end
    -- 平面三角形：法线取朝外（远离晶轴）的那一侧
    ---@param pts Vector3[]
    ---@param axisP Vector3
    ---@param axisD Vector3
    local function Face(pts, uvs, hs, tipFlag, rnd, axisP, axisD)
        local a, b, c = pts[1], pts[2], pts[3]
        local ab = Vector3(b.x - a.x, b.y - a.y, b.z - a.z)
        local ac = Vector3(c.x - a.x, c.y - a.y, c.z - a.z)
        local n = ab:CrossProduct(ac):Normalized()
        local mid = Vector3((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3, (a.z + b.z + c.z) / 3)
        local onAxis = axisP + axisD * (mid - axisP):DotProduct(axisD)
        if n:DotProduct(mid - onAxis) < 0 then n = n * -1.0 end
        for i = 1, 3 do Vert(pts[i], n, uvs[i][1], uvs[i][2], hs[i], tipFlag, rnd) end
    end

    for i = 1, count do
        local main = (i == 1)
        local a = Hash(seed * 7.3 + i * 1.9) * math.pi * 2
        local tilt = main and (Hash(seed + 0.3) * 8) or (18 + Hash(seed * 3.1 + i) * 24)
        local h = opts.height * (main and 1.0 or (0.4 + 0.32 * Hash(seed * 1.7 + i * 5.1)))
        local r = opts.radius * (main and 1.0 or (0.5 + 0.25 * Hash(seed * 9.1 + i)))
        local off = main and 0 or (opts.radius * (0.55 + 0.45 * Hash(seed * 4.4 + i)))
        local tr = math.rad(tilt)
        local base = Vector3(math.cos(a) * off, 0, math.sin(a) * off)
        local dir = Vector3(math.cos(a) * math.sin(tr), math.cos(tr), math.sin(a) * math.sin(tr)):Normalized()
        local e1 = dir:CrossProduct(Vector3(0, 0, 1))
        if e1:LengthSquared() < 1e-4 then e1 = dir:CrossProduct(Vector3(1, 0, 0)) end
        e1 = e1:Normalized()
        local e2 = dir:CrossProduct(e1):Normalized()
        local spin = Hash(seed * 2.2 + i) * math.pi
        local rnd = Hash(seed * 5.5 + i * 3.3)
        local tipFrac = (opts.tip or 0.3) * (0.85 + 0.3 * Hash(seed * 6.6 + i))
        local bodyTop = h * (1 - tipFrac)
        local bottom = -0.35 * r -- 根部埋进地里
        local lo, hi = {}, {}
        for k = 0, sides - 1 do
            local ang = spin + k * math.pi * 2 / sides
            local jr = 1 + (Hash(seed * 1.3 + i * 13.7 + k * 3.1) - 0.5) * 0.22
            local rad = (e1 * math.cos(ang) + e2 * math.sin(ang)) * (r * jr)
            lo[k] = base + dir * bottom + rad
            hi[k] = base + dir * bodyTop + rad * 0.88
        end
        local apex = base + dir * h + (e1 * (Hash(seed + i * 2.9) - 0.5) + e2 * (Hash(seed + i * 4.1) - 0.5)) * (r * 0.3)
        local hTop = bodyTop / h
        for k = 0, sides - 1 do
            local k2 = (k + 1) % sides
            -- 柱身一面（两个三角形共用同一法线方向判断）
            Face({ lo[k], lo[k2], hi[k2] }, { { 0, 0 }, { 1, 0 }, { 1, 1 } }, { 0, 0, hTop }, 0, rnd, base, dir)
            Face({ lo[k], hi[k2], hi[k] }, { { 0, 0 }, { 1, 1 }, { 0, 1 } }, { 0, hTop, hTop }, 0, rnd, base, dir)
            -- 尖顶一面
            Face({ hi[k], hi[k2], apex }, { { 0, 0 }, { 1, 0 }, { 0.5, 1 } }, { hTop, hTop, 1 }, 1, rnd, base, dir)
        end
    end
    geom:Commit()
    geom:SetMaterial(material)
    geom.castShadows = true
    holder.enabled = false
    ---@type VoxelFXCrystal
    return { holder = holder, height = opts.height, radius = opts.radius, voxels = 0 }
end

-- ---------------------------------------------------------------- 地面改色
---@class VoxelFXGround
local Ground = {}
Ground.__index = Ground

-- volume：地面体积（单层）；origin：体积最小角世界坐标；cell：体素边长；layer：被改色的 y 层
---@param volume VoxelVolume
function M.GroundPainter(volume, origin, cell, layer)
    local self = setmetatable({}, Ground)
    self.volume, self.origin, self.cell, self.layer = volume, origin, cell, layer or 0
    self.grid = volume:GetGrid()
    local d = self.grid:GetDimensions()
    self.nx, self.nz = d.x, d.z
    self.saved = {}  -- key → 原材质
    self.dirty = nil
    return self
end

local function Key(i, k) return i * 4096 + k end

---@param i integer
---@param k integer
function Ground:Mark(i, k)
    ---@type integer[]|nil
    local d = self.dirty
    if d == nil then self.dirty = { i, k, i, k }
    else
        if i < d[1] then d[1] = i end
        if k < d[2] then d[2] = k end
        if i > d[3] then d[3] = i end
        if k > d[4] then d[4] = k end
    end
end

-- 以 (x, z) 为圆心、半径 radius 内尚未改色的格子按 pick(i, k, dist01) 改色
function Ground:Paint(x, z, radius, pick)
    local c, o = self.cell, self.origin
    local ci, ck = (x - o.x) / c, (z - o.z) / c
    local R = radius / c
    local i0, i1 = math.max(0, math.floor(ci - R)), math.min(self.nx - 1, math.floor(ci + R))
    local k0, k1 = math.max(0, math.floor(ck - R)), math.min(self.nz - 1, math.floor(ck + R))
    local y = self.layer
    for i = i0, i1 do
        for k = k0, k1 do
            local dx, dz = i + 0.5 - ci, k + 0.5 - ck
            local d = math.sqrt(dx * dx + dz * dz)
            -- 边缘带一点随机，蔓延轮廓不是正圆
            if d <= R * (0.82 + 0.18 * Hash(i * 13.1 + k * 7.9)) then
                local key = Key(i, k)
                local m = pick(i, k, d / math.max(R, 1e-3))
                if m ~= nil then
                    if self.saved[key] == nil then self.saved[key] = self.grid:GetVoxelMaterial(i, y, k) end
                    if self.grid:GetVoxelMaterial(i, y, k) ~= m then
                        self.grid:SetVoxelMaterial(i, y, k, m)
                        self:Mark(i, k)
                    end
                end
            end
        end
    end
end

-- 退回：离圆心超过 radius 的已改色格子恢复原色（radius <= 0 全部恢复）
function Ground:Recede(x, z, radius)
    local c, o, y = self.cell, self.origin, self.layer
    local R = radius / c
    local ci, ck = (x - o.x) / c, (z - o.z) / c
    for key, m in pairs(self.saved) do
        local i, k = key // 4096, key % 4096
        local dx, dz = i + 0.5 - ci, k + 0.5 - ck
        if radius <= 0 or math.sqrt(dx * dx + dz * dz) > R * (0.82 + 0.18 * Hash(i * 13.1 + k * 7.9)) then
            self.grid:SetVoxelMaterial(i, y, k, m)
            self.saved[key] = nil
            self:Mark(i, k)
        end
    end
end

function Ground:HasPaint() return next(self.saved) ~= nil end

-- 把累积的改动提交为一次局部重建
function Ground:Flush()
    ---@type integer[]|nil
    local d = self.dirty
    if d == nil then return end
    self.volume:MarkRegionDirty(d[1], self.layer, d[2], d[3], self.layer, d[4])
    self.dirty = nil
end

return M
