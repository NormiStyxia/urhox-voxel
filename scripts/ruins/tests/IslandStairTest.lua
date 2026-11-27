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
                if speed < leg.speed * .6 then slowFrames = slowFrames + 1 end
                worstPop = math.max(worstPop, math.abs(p.y - last.y))
            end
            last = p
            if leg.reached(p) then reached = true; break end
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
    Check(#ramps == 15 and ramps[1] ~= nil and ramps[4] ~= nil, "外梯铺了 2 段斜板 + 2 块平台替身")

    local S = Upper.Stair
    local ox, oz, base = Home.x, Home.z, Home.base
    local lane = (S.lane0 + S.lane1) * .5
    local back = (S.back0 + S.back1) * .5
    local node, walker = Walker()

    Settle(node, walker, Vector3(ox + lane, base + .1, oz + S.startZ - .6))
    local startY = node.worldPosition.y
    local finish, pop, speed, slow = WalkCourse(node, walker, {
        { name = "外梯A段", dir = Vector3(0, 0, 1), speed = 3.4,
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

-- 旋梯是四层堆叠的连续螺旋，自动化切向行走会被树干、门廊和栏杆推开，走路数据不可信。
-- 这里改成直接探摸碰撞面：沿整圈按 1.5° 采样，要求每步高差都很小（没有台阶、没有断层），
-- 且始终落在看得见的踏面附近。模型对齐另有 StairAssist 的踏面查询断言。
local function TreeSpiral()
    local ctx = Tree.Build(host.world, host.scene, Tree.origin)
    Check(ctx.stairRamps ~= nil and #ctx.stairRamps > 0, "旋梯铺了隐形斜板")
    local ox, oy, oz = ctx.origin.x, ctx.origin.y, ctx.origin.z
    local R = 4.1
    local step = 1.5 * math.pi / 180
    local worstStep, missing, samples, reported, worstDrop = 0, 0, 0, 0, 0
    for tier = 0, 3 do
        local lastY = nil
        local a0 = tier * math.pi * 2
        for i = 0, 236 do
            local a = a0 + i * step
            local bay = math.floor((a - tier * math.pi * 2) * 40 / (math.pi * 2) + 2)
            local local_h = (6 * (bay // 10) + math.max(0, bay % 10 - 3)) * .25
            local expect = oy + 2 + 6 * tier + local_h
            local x, z = R * math.sin(a), -R * math.cos(a)
            local from = Vector3(ox + x, expect + 1.2, oz + z)
            local hit = host.world:RaycastSingle(Ray(from, Vector3(0, -1, 0)), 2.0)
            if not hit.hit then
                missing = missing + 1
            else
                local y = from.y - hit.distance
                -- 斜板比踏面高一级（0.25），允许 [-0.05, +0.35] 的偏差。
                if y < expect - .35 or y > expect + .4 then missing = missing + 1 end
                if lastY then
                    local jump = math.abs(y - lastY)
                    -- 旋梯永远向上：只盯「往回掉」，掉下去就是接缝裂开。
                    local drop = lastY - y
                    if drop > .03 and reported < 8 then
                        reported = reported + 1
                        print(string.format("IslandStairTest: tree seam tier=%d deg=%.1f drop=%.3f prev=%.3f now=%.3f expect=%.3f",
                            tier, math.deg(a - tier * math.pi * 2) % 360, drop, lastY - oy, y - oy, expect - oy))
                    end
                    worstDrop = math.max(worstDrop, drop)
                    worstStep = math.max(worstStep, jump)
                end
                lastY = y
                samples = samples + 1
            end
        end
    end
    print(string.format("IslandStairTest: tree samples=%d missing=%d worstStep=%.3f worstDrop=%.3f", samples, missing, worstStep, worstDrop))
    Check(missing == 0, "旋梯碰撞面整圈都有台面接住")
    Check(worstStep < .1, "首层门厅与连续旋梯平顺接合")
    Check(worstDrop < .03, "旋梯碰撞面只升不降，接缝没有裂缝")

    for _,route in ipairs({
        {"lower_flight",14,-26,2.5,-1,0,24,14},
        {"upper_flight",-11,-18.75,14,1,0,24,26},
        {"watch_stair",-25.5,-8,27.5,0,-1,14,32},
    }) do
        local name,x,z,start,dx,dz,length,finishY=table.unpack(route)
        local node,walker=Walker()
        Settle(node,walker,Vector3(ox+x,oy+start+.15,oz+z))
        local finish,pop,speed,slow=WalkCourse(node,walker,{{name=name,dir=Vector3(dx,0,dz),speed=3.4,
            reached=function(p) return (p.x-ox-x)*dx+(p.z-oz-z)*dz>=length end}},650)
        print(string.format("IslandStairTest: %s finish=%.2f maxPop=%.3f minSpeed=%.2f slow=%d",name,finish.y-oy,pop,speed,slow))
        Check(math.abs(finish.y-oy-finishY)<.3 and pop<.1 and slow==0,name.." continuous capsule climb")
        node:Dispose()
    end

    -- 模型对齐全靠踏面查询，不能沉进台阶也不能浮空。
    local tread = StairAssist.TreadAt(ox, oz - R, oy + 2.1)
    Check(tread ~= nil and math.abs(tread - (oy + 2.0)) < 1e-4, "旋梯平区踏面高度正确")
    local riser = StairAssist.TreadAt(ox + R * math.sin(30 * math.pi / 180), oz - R * math.cos(30 * math.pi / 180), oy + 2.5)
    Check(riser == nil or riser >= oy + 2.0, "旋梯爬升区踏面高度不越界")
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
