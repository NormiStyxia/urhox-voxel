-- 拳风拖尾：横扫时右拳在身前划出一道弧，沿这条弧扬起一层石尘。
-- 和人物挥剑的拖尾是同一种带子，但消散顺序是显式的：每个采样只按自己的年龄
-- 淡出，最先入队的先消失，所以拖尾从起手处开始化开，消散方向就是拳头挥动的
-- 方向，不会两头一起散。带子横跨约半米高，任何机位都能读出来。
local Trail = {}
Trail.__index = Trail
local CAPACITY = 44
local LIFE = .16      -- 比人物挥剑的拖尾短一截
local STEP = .10      -- 两帧之间按这个间距补采样，低帧率下弧线也不折

---@class RockFistTrail
---@field node Node
---@field geometry CustomGeometry
---@field material Material
---@field shaded boolean
---@field samples table[]
---@field count integer
---@field head integer
---@field emitting boolean
---@field hasLast boolean
---@field lx number
---@field ly number
---@field lz number

---@param scene Scene
---@return RockFistTrail
function Trail.New(scene)
    local self = setmetatable({}, Trail) --[[@as RockFistTrail]]
    self.node = scene:CreateChild('quarry_fist_wake')
    self.node.enabled = false
    local geometry = self.node:CreateComponent('CustomGeometry')
    geometry:SetNumGeometries(1)
    geometry:SetDynamic(true)
    geometry.castShadows = false
    local material = Material:new()
    local shaded = material.SetSurfaceShader and material:SetSurfaceShader('Shaders/BLGL/FistWake.shader')
    if not shaded then
        -- 着色器不可用时退回引擎自带的顶点色叠加材质，至少有条带子
        material:SetTechnique(0, cache:GetResource('Technique', 'Techniques/NoTextureVColAddAlpha.xml'))
    end
    material:SetCullMode(CULL_NONE)
    geometry:BeginGeometry(0, TRIANGLE_LIST)
    geometry:Commit()
    geometry:SetMaterial(0, material)
    self.geometry, self.material, self.shaded = geometry, material, shaded == true
    self.samples = {}
    for i = 1, CAPACITY do
        self.samples[i] = {px=0, py=0, pz=0, ox=0, oz=0, age=1, j=0,
            ax=0, ay=0, az=0, bx=0, by=0, bz=0, cx=0, cy=0, cz=0,
            dx=0, dy=0, dz=0}
    end
    self.count, self.head = 0, 0
    self.emitting, self.hasLast = false, false
    self.lx, self.ly, self.lz = 0, 0, 0
    return self
end

---@param light number
function Trail:SetLight(light)
    if self.shaded then self.material:SetShaderParameter('light', Variant(light + 0.0)) end
end

function Trail:Begin()
    self.count, self.head = 0, 0
    self.emitting, self.hasLast = true, false
end

function Trail:End()
    self.emitting, self.hasLast = false, false
end

function Trail:Clear()
    self.count, self.head = 0, 0
    self.emitting, self.hasLast = false, false
    self.node.enabled = false
end

---@param x number 拳头中心（世界坐标）
---@param y number
---@param z number
---@param cx number 巨兽中心，用来求“向外”的径向
---@param cz number
function Trail:Push(x, y, z, cx, cz)
    local rx, rz = x - cx, z - cz
    local len = math.sqrt(rx * rx + rz * rz)
    if len < 1e-4 then rx, rz, len = 0, 1, 1 end
    rx, rz = rx / len, rz / len
    self.head = self.head % CAPACITY + 1
    local s = self.samples[self.head]
    s.px, s.py, s.pz, s.ox, s.oz, s.age = x, y, z, rx, rz, 0
    s.j = math.sin(self.head * 2.7 + x * 3.1 + z * 1.7) * .5 + .5
    self.count = math.min(CAPACITY, self.count + 1)
end

-- 把这一帧的拳位接到上一帧上，按 STEP 补点：帧率再低弧也是圆的。
---@param x number
---@param y number
---@param z number
---@param cx number
---@param cz number
function Trail:Sample(x, y, z, cx, cz)
    if not self.emitting then return end
    if not self.hasLast then
        self:Push(x, y, z, cx, cz)
    else
        local dx, dy, dz = x - self.lx, y - self.ly, z - self.lz
        local len = math.sqrt(dx * dx + dy * dy + dz * dz)
        if len > .02 then
            local steps = math.min(8, math.max(1, math.ceil(len / STEP)))
            for i = 1, steps do
                local u = i / steps
                self:Push(self.lx + dx * u, self.ly + dy * u, self.lz + dz * u, cx, cz)
            end
        end
    end
    self.lx, self.ly, self.lz = x, y, z
    self.hasLast = true
end

local function vert(g, x, y, z, u, v, r, gr, b, a)
    g:DefineVertex(Vector3(x, y, z))
    g:DefineColor(Color(r, gr, b, a))
    if Vector2 then g:DefineTexCoord(Vector2(u, v)) end
end

-- 一条样本的四根轨：拳侧、中、外侧、外缘（外缘透明，把带的边化开）。
local RAILS = {
    {u=0, r=.52, g=.49, b=.44, a0=.06},
    {u=.33, r=.72, g=.67, b=.59, a0=.34},
    {u=.66, r=.82, g=.78, b=.70, a0=.60},
    {u=1, r=.84, g=.80, b=.72, a0=0},
}

---@param dt number
function Trail:Update(dt)
    local live = 0
    for i = 1, self.count do
        local s = self.samples[i]
        s.age = s.age + dt
        if s.age < LIFE then live = live + 1 end
    end
    if live < 2 then
        self.node.enabled = false
        if not self.emitting then self.count, self.head = 0, 0 end
        return
    end
    local g = self.geometry
    g:BeginGeometry(0, TRIANGLE_LIST)
    -- 从新到旧走；相邻两个样本之间拉三块四边形。最旧的样本先被跳过、先透明。
    local prev = nil
    local index = self.head
    local along = 0
    for _ = 1, self.count do
        local s = self.samples[index]
        if s.age < LIFE then
            local u = s.age / LIFE
            -- 越旧：外翻越远、整体越往上飘（尘土扩散），透明度先掉
            local w = .46 + .30 * u
            local lift = .10 * u
            local jitter = .85 + .30 * s.j
            s.ax, s.ay, s.az = s.px - s.ox * .10, s.py - .16 + lift, s.pz - s.oz * .10
            s.bx, s.by, s.bz = s.px + s.ox * w * .55, s.py + .06 + lift, s.pz + s.oz * w * .55
            s.cx, s.cy, s.cz = s.px + s.ox * w * jitter, s.py + .28 + lift, s.pz + s.oz * w * jitter
            s.dx, s.dy, s.dz = s.px + s.ox * (w * jitter + .16), s.py + .30 + lift, s.pz + s.oz * (w * jitter + .16)
            s.fade = (1 - u) * (1 - u)
            s.v = math.min(1, along / 6)
            if prev then
                local p, c = prev, s
                for k = 1, 3 do
                    local r1, r2 = RAILS[k], RAILS[k + 1]
                    local a1 = (r1.a0 * p.fade + 0.0) * 1.0
                    local b1 = (r2.a0 * p.fade + 0.0) * 1.0
                    local a2 = r1.a0 * c.fade
                    local b2 = r2.a0 * c.fade
                    local px1, py1, pz1
                    local px2, py2, pz2
                    local sx1, sy1, sz1
                    local sx2, sy2, sz2
                    if k == 1 then
                        px1, py1, pz1, px2, py2, pz2 = p.ax, p.ay, p.az, p.bx, p.by, p.bz
                        sx1, sy1, sz1, sx2, sy2, sz2 = c.ax, c.ay, c.az, c.bx, c.by, c.bz
                    elseif k == 2 then
                        px1, py1, pz1, px2, py2, pz2 = p.bx, p.by, p.bz, p.cx, p.cy, p.cz
                        sx1, sy1, sz1, sx2, sy2, sz2 = c.bx, c.by, c.bz, c.cx, c.cy, c.cz
                    else
                        px1, py1, pz1, px2, py2, pz2 = p.cx, p.cy, p.cz, p.dx, p.dy, p.dz
                        sx1, sy1, sz1, sx2, sy2, sz2 = c.cx, c.cy, c.cz, c.dx, c.dy, c.dz
                    end
                    vert(g, px1, py1, pz1, r1.u, p.v, r1.r, r1.g, r1.b, a1)
                    vert(g, sx1, sy1, sz1, r1.u, c.v, r1.r, r1.g, r1.b, a2)
                    vert(g, sx2, sy2, sz2, r2.u, c.v, r2.r, r2.g, r2.b, b2)
                    vert(g, px1, py1, pz1, r1.u, p.v, r1.r, r1.g, r1.b, a1)
                    vert(g, sx2, sy2, sz2, r2.u, c.v, r2.r, r2.g, r2.b, b2)
                    vert(g, px2, py2, pz2, r2.u, p.v, r2.r, r2.g, r2.b, b1)
                end
                along = along + 1
            end
            prev = s
        end
        index = (index - 2) % CAPACITY + 1
    end
    g:Commit()
    self.node.enabled = true
end

function Trail:Dispose()
    self.node:Remove()
    if self.material then self.material:Dispose() end
end

return Trail
