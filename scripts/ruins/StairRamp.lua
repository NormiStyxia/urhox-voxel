-- 楼梯的隐形碰撞替身：看得见的台阶照旧一格一格渲染，物理上改由一条薄斜板
-- 接住胶囊，所以上楼是连续上坡、不再每级猛抬。龙庭大阶梯最早这么做
-- （RuinsBuild.BuildStairRamp），家园外梯与神木旋梯现在共用这一份实现。
--
-- 约定：from/to 是斜面「顶面」上的两点（世界坐标），平面之上的东西都能踩；
-- 板厚只往下长，不改台面高度。
local M = {}

---@param world VoxelPhysicsWorld
---@param from Vector3 顶面起点
---@param to Vector3 顶面终点
---@param halfWidth number 垂直于坡度方向的半宽
---@param thickness number? 板厚，默认 0.35 m
---@param lift number? 台面上抬量，默认 0.02 m（压住踏面前沿，胶囊不会剐到棱角）
---@return VoxelVolume?
function M.Create(world, from, to, halfWidth, thickness, lift)
    if world == nil then return nil end
    local V=Vector3
    local up = lift or 0.02
    from = from + V(0, up, 0)
    to = to + V(0, up, 0)
    local d = to - from
    local run = math.sqrt(d.x * d.x + d.z * d.z)
    if run < 1e-4 then return nil end
    local length = math.sqrt(run * run + d.y * d.y)
    local yaw = math.atan(d.x, d.z)
    local pitch = math.atan(d.y, run)
    -- Quaternion(angle, axis) 的角度是**度**，不是弧度；转错会变成一块平的悬浮板。
    -- 先转向坡度方位，再绕自身 X 轴俯仰；两轴都是盒子的局部轴。
    local rot = Quaternion(math.deg(yaw), V(0, 1, 0)) * Quaternion(-math.deg(pitch), V(1, 0, 0))
    local thick = thickness or 0.35
    local normal = rot * V(0, 1, 0)
    local center = (from + to) * 0.5 - normal * (thick * 0.5)
    local origin = center - V(0.125, 0.125, 0.125)
    local volume = world:CreateVolume(1, 1, 1, 0.25, origin)
    if volume == nil then return nil end
    volume:GetGrid():FillBox(0, 0, 0, 0, 0, 0, true)
    -- 替身只负责接住脚步，永远不参与破坏/回滚/裁剪。
    volume.destructible, volume.evictable = false, false
    volume.material=require("ruins.RuinsTerrain").HiddenMaterial()
    world:FinalizeVolume(volume)
    volume:SetCollisionBox(V(halfWidth * 2, thick, length), V.ZERO, rot)
    return volume
end

return M
