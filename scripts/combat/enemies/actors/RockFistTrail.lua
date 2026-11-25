-- 拳风拖尾：横扫时右拳在身前划出一道弧，沿这条弧拉一道琥珀色的刃带。
-- 和人物挥剑的拖尾是同一种带子，但消散顺序是显式的：每个采样只按自己的年龄
-- 走，最先入队的最先碎掉，所以拖尾从起手处开始化开，方向和挥拳一致。
-- 巨兽的拳头有一米多高，带子要比拳头高、并且向外倾，才不会整条躲在拳头后面。
local Trail = {}
Trail.__index = Trail
local CAPACITY = 56
local LIFE = .22      -- 人物重击是 .24，这里略短
local STEP = .12      -- 两帧之间按这个间距补采样，低帧率下弧线也不折
local HEAD = .10      -- 紧贴拳头的这一小段渐入，带子不从拳头里硬切出来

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
---@field arc number

---@param scene Scene
---@return RockFistTrail
function Trail.New(scene)
    local self = setmetatable({}, Trail) --[[@as RockFistTrail]]
    self.node = scene:CreateChild('quarry_fist_wake')
    self.node.enabled = false
    local geometry = self.node:CreateComponent('CustomGeometry')
    geometry:SetNumGeometries(1)
    if geometry.SetDynamic then geometry:SetDynamic(true) end
    geometry.castShadows = false
    local material = Material:new()
    local shaded = material.SetSurfaceShader and material:SetSurfaceShader('Shaders/BLGL/FistWake.shader')
    if not shaded then
        material:SetTechnique(0, cache:GetResource('Technique', 'Techniques/NoTextureUnlit.xml'))
        material:SetShaderParameter('MatDiffColor', Variant(Color(.9, .55, .12, 1)))
    end
    material:SetCullMode(CULL_NONE)
    geometry:BeginGeometry(0, TRIANGLE_LIST)
    geometry:Commit()
    geometry:SetMaterial(0, material)
    self.geometry, self.material, self.shaded = geometry, material, shaded == true
    self.samples = {}
    for i = 1, CAPACITY do
        self.samples[i] = {px=0.0, py=0.0, pz=0.0, ox=0.0, oz=0.0, age=1.0, arc=0.0, life=0.0, head=0.0,
            ax=0.0, ay=0.0, az=0.0, bx=0.0, by=0.0, bz=0.0, cx=0.0, cy=0.0, cz=0.0}
    end
    self.count, self.head = 0, 0
    self.emitting, self.hasLast = false, false
    self.lx, self.ly, self.lz, self.arc = 0.0, 0.0, 0.0, 0.0
    return self
end

---@param light number
function Trail:SetLight(light)
    if self.shaded and self.light ~= light then
        self.light = light
        self.material:SetShaderParameter('light', Variant(light + 0.0))
    end
end

function Trail:Begin()
    self.count, self.head, self.arc = 0, 0, 0.0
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
    s.px, s.py, s.pz, s.ox, s.oz, s.age, s.arc = x, y, z, rx, rz, 0.0, self.arc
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
        if len < .02 then return end
        local steps = math.min(10, math.max(1, math.ceil(len / STEP)))
        for i = 1, steps do
            local u = i / steps
            self.arc = self.arc + len / steps
            self:Push(self.lx + dx * u, self.ly + dy * u, self.lz + dz * u, cx, cz)
        end
    end
    self.lx, self.ly, self.lz = x, y, z
    self.hasLast = true
end

local function vert(g, x, y, z, u, v, head, life)
    g:DefineVertex(Vector3(x, y, z))
    if Vector2 then g:DefineTexCoord(Vector2(u, v)) end
    g:DefineColor(Color(head, 1, 1, life))
end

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
    -- 从新到旧走；相邻两个样本之间拉两块四边形（下沿-腰-上沿，腰向外鼓成月牙）。
    local prev = nil
    local index = self.head
    local newest = self.samples[self.head]
    for _ = 1, self.count do
        local s = self.samples[index]
        if s.age < LIFE then
            local u = s.age / LIFE
            -- 越旧：整条越往外甩、越往上飘一点
            local out = .10 + .22 * u
            local lift = .08 * u
            s.ax, s.ay, s.az = s.px + s.ox * (out + .42), s.py - .62 + lift, s.pz + s.oz * (out + .42)
            s.bx, s.by, s.bz = s.px + s.ox * (out + .62), s.py + .10 + lift, s.pz + s.oz * (out + .62)
            s.cx, s.cy, s.cz = s.px + s.ox * (out + .30), s.py + .78 + lift, s.pz + s.oz * (out + .30)
            s.life = 1 - u
            s.head = self.emitting and math.min(1, (newest.arc - s.arc) / HEAD + .15) or 1
            if prev then
                local p, c = prev, s
                vert(g, p.ax, p.ay, p.az, 0, p.arc, p.head, p.life)
                vert(g, c.ax, c.ay, c.az, 0, c.arc, c.head, c.life)
                vert(g, c.bx, c.by, c.bz, .5, c.arc, c.head, c.life)
                vert(g, p.ax, p.ay, p.az, 0, p.arc, p.head, p.life)
                vert(g, c.bx, c.by, c.bz, .5, c.arc, c.head, c.life)
                vert(g, p.bx, p.by, p.bz, .5, p.arc, p.head, p.life)
                vert(g, p.bx, p.by, p.bz, .5, p.arc, p.head, p.life)
                vert(g, c.bx, c.by, c.bz, .5, c.arc, c.head, c.life)
                vert(g, c.cx, c.cy, c.cz, 1, c.arc, c.head, c.life)
                vert(g, p.bx, p.by, p.bz, .5, p.arc, p.head, p.life)
                vert(g, c.cx, c.cy, c.cz, 1, c.arc, c.head, c.life)
                vert(g, p.cx, p.cy, p.cz, 1, p.arc, p.head, p.life)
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
    if self.material and self.material.Dispose then self.material:Dispose() end
end

return Trail
