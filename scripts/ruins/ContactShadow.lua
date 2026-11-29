-- ContactShadow.lua — 室内吊灯下的角色软影（所有平台可用的兜底）。
--
-- 点光阴影走引擎的局部光阴影图集，Web / 手机默认关闭（也依赖计算着色器），
-- 屋里只有吊灯照明时角色就完全没有影子。这里给离角色最近的 1~2 盏室内灯
-- 各画一张贴地的拉长暗斑，方向背离灯、长度随水平距离增加、强度跟灯的亮度走。
-- 引擎真的能画点光阴影时自动停用，避免双重影子。
local M = {}
M.__index = M

local MAX = 2

---@param scene Scene
function M.New(scene)
    local self = setmetatable({}, M)
    self.node = scene:CreateChild('ContactShadow')
    self.node.temporary = true
    self.quads = {}
    local m = Material:new()
    assert(m:SetSurfaceShader('Shaders/BLGL/ContactShadow.shader'), 'ContactShadow shader')
    m:SetShaderParameter('shadow_strength', Variant(1.0))
    self.material = m
    for i = 1, MAX do
        local n = self.node:CreateChild('Blob' .. i)
        local g = n:CreateComponent('CustomGeometry')
        g.castShadows, g.occluder, g.occludee = false, false, false
        g:SetDynamic(true)
        self.quads[i] = { node = n, geometry = g, alpha = -1.0 }
        self:Shape(i, 1.0)
        n.enabled = false
    end
    return self
end

-- 单位尺寸的地面四边形：x 横向 ±.5，z 从 -.2（脚后）到 1（影子末端）；浓度写在顶点 alpha。
function M:Shape(i, alpha)
    local q = self.quads[i]
    local a = math.floor(alpha * 32 + .5) / 32
    if q.alpha == a then return end
    q.alpha = a
    local g = q.geometry
    g:BeginGeometry(0, TRIANGLE_LIST)
    local corners = { { -.5, -.2, 0, 0 }, { .5, -.2, 1, 0 }, { .5, 1, 1, 1 }, { -.5, 1, 0, 1 } }
    for _, k in ipairs({ 1, 2, 3, 1, 3, 4 }) do
        local c = corners[k]
        g:DefineVertex(Vector3(c[1], 0, c[2]))
        g:DefineNormal(Vector3.UP)
        g:DefineTexCoord(Vector2(c[3], (c[2] + .2) / 1.2))
        g:DefineColor(Color(1, 1, 1, a))
    end
    g:Commit()
    g:SetMaterial(self.material)
end

-- 引擎能渲染局部光阴影（桌面 + 计算着色器 + 图集开启）时，点光自己会投影。
function M.EngineHasPointShadows()
    return graphics:GetComputeShaderSupport() and renderer:GetClusterLocalShadowsEnabled()
end

---@param lamps table[] WarmLights:NearShadowLamps() 的结果（按距离排序）
---@param feet Vector3 角色脚底世界坐标
---@param grounded boolean
function M:Update(lamps, feet, grounded)
    local active = grounded and not M.EngineHasPointShadows()
    for i, q in ipairs(self.quads) do
        local l = active and lamps[i] or nil
        local level = l and l.light.enabled and l.light.brightness / math.max(l.brightness, .01) or 0
        if l and level > .02 then
            local lp = l.node.worldPosition
            local dx, dz = feet.x - lp.x, feet.z - lp.z
            local h = math.sqrt(dx * dx + dz * dz)
            local drop = math.max(lp.y - feet.y, .6)
            -- 灯在头顶时影子是脚下一团，越偏越长；两盏灯时第二盏淡一些。
            local len = .55 + math.min(1.6, 1.0 * h / drop * 1.2)
            local width = .62 - .12 * math.min(1, h / 3)
            local fade = 1 - math.min(1, h / l.light.range) ^ 2
            self:Shape(i, math.min(1, level) * fade * (i == 1 and .62 or .40))
            local yaw = h > .05 and math.deg(math.atan(dx, dz)) or 0
            q.node.worldPosition = Vector3(feet.x, feet.y + .025, feet.z)
            q.node.worldRotation = Quaternion(yaw, Vector3.UP)
            q.node.scale = Vector3(width, 1, len)
            q.node.enabled = true
        else
            q.node.enabled = false
        end
    end
end

function M:Hide()
    for _, q in ipairs(self.quads) do q.node.enabled = false end
end

function M:Dispose()
    if self.node then self.node:Remove(); self.node = nil end
end

return M
