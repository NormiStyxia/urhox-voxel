-- 家园外梯与神木旋梯的楼梯体验回归。
-- 两个岛都自带世界，不依赖遗迹本体启动（遗迹异步构建在 headless 下会因武器特效
-- 字体/材质缺失中断，把楼梯测试连坐掉）。
--
-- 直接入口：.cli/UrhoXRuntime ruins/tests/IslandStairTest.lua -tapcode_dir=<根> -tool_mode -validate
-- 判据与 StairGeometryTest 对龙庭大阶梯的要求一致：minSpeed 不掉、maxPop < 0.1。
local V = _G["V"]
local Home = require("ruins.HomeIsland")
local Upper = require("ruins.HomeHouseUpper")
local Tree = require("ruins.TreeIsland")
local StairAssist = require("ruins.StairAssist")

local function Check(ok, message)
    if V ~= nil then V.assert(ok == true, message) else assert(ok == true, message) end
end

local host = { scene = nil, world = nil }

-- 与 StairGeometryTest 相同的真实胶囊：只测台阶几何，不跑相机/谜题。
local function Walker()
    local node = host.scene:CreateChild("IslandStairWalker")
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

-- 沿折线走：每段给方向和目标，全程记录单帧竖直跳变和水平掉速。
local function WalkCourse(node, walker, legs, maxFrames)
    local worstPop, worstSpeed, slowFrames, frames = 0, math.huge, 0, 0
    local last = node.worldPosition
    for _, leg in ipairs(legs) do
        walker.desiredVelocity = leg.dir * leg.speed
        local reached = false
        for _ = 1, maxFrames do
            host.world:Update(1 / 60, 1)
            frames = frames + 1
            local p = node.worldPosition
            local speed = Vector3(p.x - last.x, 0, p.z - last.z):Length() * 60
            if frames > 12 then
                worstSpeed = math.min(worstSpeed, speed)
                if speed < leg.speed * .6 then
                    slowFrames = slowFrames + 1
                    if slowFrames <= 12 then
                        print(string.format("IslandStairTest: slow %s f=%d speed=%.2f p=%.2f,%.2f,%.2f", leg.name, frames, speed, p.x, p.y, p.z))
                    end
                end
                worstPop = math.max(worstPop, math.abs(p.y - last.y))
            end
            last = p
            if leg.reached(p) then reached = true; break end
            if leg.debug and frames % 30 == 0 then
                print(string.format("IslandStairTest: %s f=%d p=%.2f,%.2f,%.2f", leg.name, frames, p.x, p.y, p.z))
            end
        end
        Check(reached, leg.name .. " 走到目标")
    end
    walker.desiredVelocity = Vector3.ZERO
    for _ = 1, 20 do host.world:Update(1 / 60, 1) end
    return node.worldPosition, worstPop, worstSpeed, slowFrames
end

local function HomeStair()
    Home.Build(host.world, host.scene)
    -- 外梯属于房产第三阶段，未回溯到那一步之前碰撞是关的（玩家真的看不到也上不去）。
    Home.SetHouseStage(3)
    local ramps = Home.StairRamps()
    Check(#ramps == 4 and ramps[1] ~= nil and ramps[4] ~= nil, "外梯铺了 2 段斜板 + 2 块平台替身")

    local S = Upper.Stair
    local ox, oz, base = Home.x, Home.z, Home.base
    local lane = (S.lane0 + S.lane1) * .5
    local back = (S.back0 + S.back1) * .5
    local node, walker = Walker()

    Settle(node, walker, Vector3(ox + lane, base + .1, oz + S.startZ - .6))
    local startY = node.worldPosition.y
    local finish, pop, speed, slow = WalkCourse(node, walker, {
        { name = "外梯A段", dir = Vector3(0, 0, 1), speed = 3.4, debug = true,
          reached = function(p) return p.z >= oz + back end },
        { name = "外梯B段", dir = Vector3(-1, 0, 0), speed = 3.4,
          reached = function(p) return p.x <= ox + S.endX + .35 end },
    }, 480)
    print(string.format("IslandStairTest: home startY=%.2f finish=%s pop=%.3f minSpeed=%.2f slow=%d",
        startY, tostring(finish), pop, speed, slow))
    Check(finish.y - startY > S.landB * .9, "家园外梯确实爬到了露台高度")
    Check(math.abs(finish.y - (base + S.landB)) < .25, "家园外梯终点与露台齐平")
    Check(pop < .1, "家园外梯没有单帧竖直猛抬/猛落（隐形斜坡）")
    Check(speed > 3.4 * .6 and slow == 0, "家园外梯全程不被台阶棱角刹停")

    -- 踏面查询必须落在看得见的那一级上，否则模型会沉进台阶或浮空。
    local tread = StairAssist.TreadAt(ox + lane, oz + S.startZ + S.tread * .5, base + .3)
    Check(tread ~= nil and math.abs(tread - (base + S.rise)) < 1e-4, "A 段第一级踏面高度正确")
    local landB = StairAssist.TreadAt(ox - 7, oz + back, base + S.landB)
    Check(landB ~= nil and math.abs(landB - (base + S.landB)) < 1e-4, "露台前平台踏面高度正确")
    node:Dispose()
end

local function TreeSpiral()
    local ctx = Tree.Build(host.world, host.scene, Tree.origin)
    Check(ctx.stairRamps ~= nil and #ctx.stairRamps > 0, "旋梯铺了隐形斜板")
    local ox, oy, oz = ctx.origin.x, ctx.origin.y, ctx.origin.z
    local R = 4.1
    local node, walker = Walker()
    -- 从零角度起步，沿切向连走一整圈，相当于爬完一层约 6 米。
    Settle(node, walker, Vector3(ox, oy + 2.1, oz - R))
    local a, worstPop, worstSpeed, slow = 0, 0, math.huge, 0
    local last = node.worldPosition
    for frame = 1, 480 do
        -- 真人会顺着旋梯修正半径；这里给同样的切向 + 半径回正，避免测试自己滑出梯面。
        local px, pz = node.worldPosition.x - ox, node.worldPosition.z - oz
        local rr = math.sqrt(px * px + pz * pz)
        local radial = Vector3(px / rr, 0, pz / rr) * ((R - rr) * 2.0)
        walker.desiredVelocity = Vector3(math.cos(a), 0, math.sin(a)) * 3.6 + radial
        host.world:Update(1 / 60, 1)
        a = a + 3.6 / R / 60
        local p = node.worldPosition
        local speed = Vector3(p.x - last.x, 0, p.z - last.z):Length() * 60
        if frame > 12 then
            worstSpeed = math.min(worstSpeed, speed)
            if speed < 3.6 * .6 then slow = slow + 1 end
            worstPop = math.max(worstPop, math.abs(p.y - last.y))
        end
        last = p
        if frame % 30 == 0 then
            print(string.format("IslandStairTest: tree f=%d p=%.2f,%.2f,%.2f a=%.2f", frame, p.x, p.y, p.z, a))
        end
    end
    walker.desiredVelocity = Vector3.ZERO
    for _ = 1, 20 do host.world:Update(1 / 60, 1) end
    local finish = node.worldPosition
    print(string.format("IslandStairTest: tree finish=%s pop=%.3f minSpeed=%.2f slow=%d",
        tostring(finish), worstPop, worstSpeed, slow))
    Check(finish.y > oy + 2.4, "神木旋梯确实在往上爬")
    Check(worstPop < .1, "神木旋梯没有单帧竖直猛抬/猛落（隐形斜坡）")
    Check(slow == 0, "神木旋梯全程不被台阶棱角刹停")
    node:Dispose()
end

local function Run()
    host.scene = Scene()
    host.scene:CreateComponent("Octree")
    host.world = host.scene:CreateComponent("VoxelPhysicsWorld")
    HomeStair()
    TreeSpiral()
    print("IslandStairTest: home and tree stair regressions completed")
end

if V ~= nil then
    V.atFrame(2, function()
        local ok, err = pcall(Run)
        if not ok then print("IslandStairTest: FAILED " .. tostring(err)) end
        if not ok then error(err) end
    end)
else
    function Start() Run(); engine:Exit() end
end
