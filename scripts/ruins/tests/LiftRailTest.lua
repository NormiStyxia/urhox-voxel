-- 临时验证：吊篮栅栏碰撞。单独构建神木岛，用真实胶囊顶三面栏杆，
-- 要求顶不出去；+X 上下客口保持通行；升降途中乘客被收在栏内并随地板上升。
local V = _G["V"]
local Tree = require("ruins.TreeIsland")

local function Check(ok, message)
    if V ~= nil then V.assert(ok == true, message) else assert(ok == true, message) end
end

local host = { scene = nil, world = nil }

local function Walker()
    local node = host.scene:CreateChild("LiftWalker")
    local walker = node:CreateComponent("VoxelCharacterController")
    walker.height, walker.radius, walker.supportRadius = 1.65, .32, .26
    walker.stepHeight, walker.maxSlopeAngle = .55, 55
    walker.enhancedInternalEdgeRemoval = true
    walker.collisionMask = 0xffffffff & ~2
    return node, walker
end

local function Settle(node, walker, p)
    walker:Teleport(p)
    walker.linearVelocity, walker.desiredVelocity = Vector3.ZERO, Vector3.ZERO
    for _ = 1, 45 do host.world:Update(1 / 60, 1) end
end

-- 朝 dir 推 maxFrames 帧，返回相对吊篮中心的最终偏移。
local function Push(node, walker, centre, dir, maxFrames)
    walker.desiredVelocity = dir * 3.4
    for _ = 1, maxFrames do host.world:Update(1 / 60, 1) end
    walker.desiredVelocity = Vector3.ZERO
    for _ = 1, 10 do host.world:Update(1 / 60, 1) end
    local p = node.worldPosition
    return p.x - centre.x, p.z - centre.z, p.y
end

local function Run()
    host.scene = Scene()
    host.scene:CreateComponent("Octree")
    host.world = host.scene:CreateComponent("VoxelPhysicsWorld")
    local ctx = Tree.Build(host.world, host.scene, Tree.origin)
    local lift = ctx.lift
    Check(lift ~= nil, "吊篮已装配")
    Check(lift.walls ~= nil and #lift.walls == 3, "三面栏杆各有一个碰撞盒")

    local o = ctx.origin
    local liftX, liftZ = Tree.liftX, Tree.liftZ
    local centre = Vector3(o.x + liftX, o.y + lift.y, o.z + liftZ)
    local node, walker = Walker()
    Settle(node, walker, centre + Vector3(0, .05, 0))
    Check(math.abs(node.worldPosition.y - centre.y) < .35, "胶囊站上了吊篮地板")

    local function Probe(name, dir)
        Settle(node, walker, centre + Vector3(0, .05, 0))
        local dx, dz, y = Push(node, walker, centre, dir, 90)
        print(string.format("LiftRailTest: %s dx=%.2f dz=%.2f dy=%.2f", name, dx, dz, y - centre.y))
        return dx, dz, y
    end

    local dx = Probe("push -X", Vector3(-1, 0, 0))
    Check(dx > -1.36, "栏杆挡住玩家穿出 -X 面")
    local _, dz = Probe("push -Z", Vector3(0, 0, -1))
    Check(dz > -1.36, "栏杆挡住玩家穿出 -Z 面")
    _, dz = Probe("push +Z", Vector3(0, 0, 1))
    Check(dz < 1.36, "栏杆挡住玩家穿出 +Z 面")
    dx = Probe("push +X", Vector3(1, 0, 0))
    Check(dx > 1.55, "+X 上下客口仍可走出去")

    -- 升降途中：乘客必须被收在栏内并跟着地板走。
    Settle(node, walker, centre + Vector3(0, .05, 0))
    local stations = lift.stations
    lift.from, lift.dest, lift.elapsed = lift.y, #stations, 0
    lift.duration = math.max(1, math.abs(stations[#stations] - lift.y) / 2.75)
    local player = { cc = walker, Position = function() return node.worldPosition end }
    local startY = node.worldPosition.y
    for _ = 1, 240 do
        Tree.UpdateLift(ctx, 1 / 60, player)
        host.world:Update(1 / 60, 1)
    end
    local p = node.worldPosition
    local outside = math.max(math.abs(p.x - (o.x + liftX)), math.abs(p.z - (o.z + liftZ)))
    print(string.format("LiftRailTest: ride y=%.2f startY=%.2f outside=%.2f liftY=%.2f",
        p.y - o.y, startY - o.y, outside, lift.y))
    Check(p.y - startY > 3, "吊篮把乘客带到了上层站点")
    Check(outside < 1.45, "升降途中乘客没有掉出吊篮")
    Check(lift.dest == nil, "吊篮到站停下")
    node:Dispose()
    print("LiftRailTest: completed")
end

local function Main()
    local ok, err = pcall(Run)
    if not ok then print("LiftRailTest: FAILED " .. tostring(err)) end
    if not ok then error(err) end
end

if V ~= nil then
    V.atFrame(2, Main)
else
    function Start() Main(); engine:Exit() end
end
