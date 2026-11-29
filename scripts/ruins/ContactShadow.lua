-- ContactShadow.lua — 室内吊灯下的角色投影（所有平台可用）。
--
-- 点光阴影走引擎的局部光阴影图集，Web / 手机默认关闭（也依赖计算着色器），
-- 屋里只靠吊灯照明时角色就完全没有影子。这里把诺米身体的每块网格复制一份
-- StaticModel（共享顶点数据，挂在同一骨骼下，自动跟着动画动），用 PlanarShadow
-- 材质从离角色最近的室内灯位置投到地板平面，得到真实人形的影子。
-- 引擎真的能画点光阴影时自动停用，避免双重影子。
---@class ContactShadow
---@field casters { drawable: StaticModel, source: CustomGeometry }[]
---@field material Material
---@field strength number
---@field floorY number|nil
local M = {}
M.__index = M

local SHADER = 'Shaders/BLGL/PlanarShadow.shader'

---@param meshes CustomGeometry[] 角色身体网格（NomiController.bodyMeshes）
---@return ContactShadow|nil
function M.New(meshes)
    ---@type ContactShadow
    local self = setmetatable({ casters = {}, strength = -1.0 }, M)
    local m = Material:new()
    if not m:SetSurfaceShader(SHADER) then
        print('ContactShadow: shader unavailable, indoor shadow disabled')
        return nil
    end
    -- 在不透明物体之后画，地板深度已在，影子被家具挡住的部分自然消失。
    m.renderOrder = 200
    self.material = m
    for _, g in ipairs(meshes) do
        local model = Model:new()
        if g:FillModel(model) then
            local node = g:GetNode()
            local caster = node:CreateComponent('StaticModel')
            caster:SetModel(model)
            caster:SetMaterial(m)
            caster.castShadows, caster.occluder, caster.occludee = false, false, false
            caster.enabled = false
            -- 原包围盒只罩住身体，投到地上的影子会伸出去：放大避免被剔除。
            local bb = model.boundingBox
            local pad = Vector3(3, 3, 3)
            model.boundingBox = BoundingBox(bb.min - pad, bb.max + pad)
            self.casters[#self.casters + 1] = { drawable = caster, source = g }
        end
    end
    print(('ContactShadow: %d body parts'):format(#self.casters))
    return self
end

-- 引擎能渲染局部光阴影（计算着色器 + 图集开启）时，点光自己会投影。
function M.EngineHasPointShadows()
    return graphics:GetComputeShaderSupport() and renderer:GetClusterLocalShadowsEnabled()
end

-- 每帧跟随原网格的开关（战斗 / 同伴镜头会临时隐藏身体网格）。
---@param visible boolean
function M:SetVisible(visible)
    for _, c in ipairs(self.casters) do
        local on = visible and c.source.enabled
        if c.drawable.enabled ~= on then c.drawable.enabled = on end
    end
end

---@param lamps table[] WarmLights:NearShadowLamps() 的结果（按距离排序）
---@param feet Vector3 角色脚底世界坐标
---@param grounded boolean
function M:Update(lamps, feet, grounded)
    local l = lamps[1]
    local level = l and l.light.enabled and l.light.brightness / math.max(l.brightness, .01) or 0
    if not grounded or not l or level <= .02 or M.EngineHasPointShadows() then
        self:SetVisible(false)
        return
    end
    local lp = l.node.worldPosition + Vector3(0, l.def.lift or 0, 0)
    local dx, dz = feet.x - lp.x, feet.z - lp.z
    local fade = 1 - math.min(1, math.sqrt(dx * dx + dz * dz) / l.light.range) ^ 2
    local strength = math.floor(math.min(1, level) * fade * .62 * 32 + .5) / 32
    local m = self.material
    m:SetShaderParameter('light_pos', Variant(Vector4(lp.x, lp.y, lp.z, 0)))
    if strength ~= self.strength or feet.y ~= self.floorY then
        self.strength, self.floorY = strength, feet.y
        m:SetShaderParameter('floor_y', Variant(Vector4(feet.y, strength, 0, 0)))
    end
    self:SetVisible(strength > 0)
end

function M:Hide()
    self:SetVisible(false)
end

function M:Dispose()
    for _, c in ipairs(self.casters) do
        if c.drawable then c.drawable:Remove() end
    end
    self.casters = {}
end

return M
