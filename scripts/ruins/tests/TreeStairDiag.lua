-- 临时诊断：神木旋梯在层与层交接处（bay 36..46）的实际碰撞面。
local Tree = require("ruins.TreeIsland")

function Start()
    local scene = Scene()
    scene:CreateComponent("Octree")
    local world = scene:CreateComponent("VoxelPhysicsWorld")
    local ctx = Tree.Build(world, scene, Tree.origin)
    for _ = 1, 5 do world:Update(1 / 60, 1) end
    local ox, oy, oz = ctx.origin.x, ctx.origin.y, ctx.origin.z
    local R = 4.1
    print("DIAG ramps=" .. tostring(#(ctx.stairRamps or {})))
    for b = 30, 50 do
        local a = (b - 2) * math.pi * 2 / 40
        local x, z = R * math.sin(a), -R * math.cos(a)
        local from = Vector3(ox + x, oy + 16, oz + z)
        local hit = world:RaycastSingle(Ray(from, Vector3(0, -1, 0)), 16)
        local y = hit.hit and (oy + 16 - hit.distance - oy) or nil
        -- 期望：tier 1 的连续螺旋面（本地坐标）
        local tier1 = 8 + (6 * ((b % 40) // 10) + math.max(0, (b % 40) % 10 - 3)) * .25
        print(string.format("DIAG bay=%2d a=%.1fdeg hit=%s expectTier1=%.2f",
            b, math.deg(a) % 360, y and string.format("%.3f", y) or "none", tier1))
    end
    engine:Exit()
end
