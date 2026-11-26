-- 临时诊断：家园外梯沿线「脚下地面」与「头顶净空」。
local Home = require("ruins.HomeIsland")
local Upper = require("ruins.HomeHouseUpper")

function Start()

    local scene = Scene()
    scene:CreateComponent("Octree")
    local world = scene:CreateComponent("VoxelPhysicsWorld")
    Home.Build(world, scene)
    Home.SetHouseStage(3)
    for _ = 1, 5 do world:Update(1 / 60, 1) end
    local S = Upper.Stair
    local ox, oz, base = Home.x, Home.z, Home.base
    local lane = (S.lane0 + S.lane1) * .5
    print(string.format("DIAG A: lane=%.3f startZ=%.2f landA=%.3f", lane, S.startZ, S.landA))
    for i = 0, 20 do
        local z = S.startZ - .8 + i * .5
        local from = Vector3(ox + lane, base + 3.2, oz + z)
        local down = world:RaycastSingle(Ray(from, Vector3(0, -1, 0)), 3.0)
        local floorY = down.hit and (base + 3.2 - down.distance) or nil
        -- 从地面往上找第一个障碍，看净空够不够一个 1.7 m 的胶囊。
        local up = nil
        if floorY then
            local ray = Ray(Vector3(ox + lane, floorY + .05, oz + z), Vector3(0, 1, 0))
            local hit = world:RaycastSingle(ray, 3.0)
            up = hit.hit and hit.distance or nil
        end
        print(string.format("DIAG z=%.2f floor=%s headroom=%s",
            z,
            floorY and string.format("%.3f", floorY) or "none",
            up and string.format("%.2f", up) or "clear"))
    end
    engine:Exit()
end
