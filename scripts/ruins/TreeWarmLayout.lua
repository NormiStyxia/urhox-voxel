-- TreeWarmLayout.lua — 苍翠神木的夜间暖光布局（岛局部米坐标，原点 TreeIsland.origin）。
--
--   山门：石径两侧四盏中世纪路灯，树洞拱门两侧各一盏铁壁灯
--   树屋：三座亭子檐柱上的琥珀灯盒补点光，屋内各吊一盏灯笼（纸窗从里面透亮）
--   廊道：西南回廊、登顶阶梯、空中栈桥栏杆内侧落地灯盏；树顶圆台四角灯盏
--   落龙台：外圈金嵌线上的蜡烛簇
--   树内：螺旋梯每层一盏壁灯（只在走进树干时由动态预算点亮）
--   树上：五条主枝原有的琥珀大灯补点光；叶团下沿与庭院小树上垂挂灯笼
-- 室内主光与门廊溢光常驻，室外点光按「离玩家距离 + 优先级」动态分配（WarmLights:SetFocus），换灯时淡入淡出。
local WarmLights = require('ruins.WarmLights')
local Island = require('ruins.TreeIsland')

local M = {}
local sin, cos, pi, sqrt = math.sin, math.cos, math.pi, math.sqrt

---@param list table[]
---@param o table
local function lamp(list, o) list[#list + 1] = o end

-- 亭子局部坐标 → 岛局部坐标（与 TreeIsland.pavilion 的 chunk 偏移 / 朝向一致）
---@return Vector3
local function porchPoint(p, x, y, z)
    local rot = Quaternion(180 - p.q * 90, Vector3.UP)
    return Vector3(0, 0, p.shift) + rot * Vector3(x, y, z)
end

---@param ctx table TreeIsland.Build 的返回值
---@return table[] 灯具定义（pos 为岛局部坐标）
function M.Definitions(ctx)
    local list = {}
    -- 山门石径（|x|<3.25，z -34..-6）：两侧草地上四盏路灯，挑臂伸向石径
    for _, z in ipairs({ -31, -21.5 }) do
        for _, side in ipairs({ -1, 1 }) do
            local x = side * 4.3
            local y = Island.Land(x, z)
            if y then
                lamp(list, { kind = 'streetlamp', pos = Vector3(x, y, z), yaw = side < 0 and 0 or 180, height = 3.0,
                    priority = z > -25 and 1 or 3 })
            end
        end
    end
    -- 树洞拱门（|x|<3，y 2..6.6）两侧树皮上的铁壁灯，朝南
    for _, side in ipairs({ -1, 1 }) do
        local x, z = Island.BarkHit(side * 3.75, -22, 0, 1, 4.1)
        lamp(list, { kind = 'wall', pos = Vector3(x, 4.1, z - .04), yaw = 180, range = 8, priority = 1 })
    end
    -- Tree hollow ceiling and the underside of the outer gate beam. The door
    -- remains open from the paving to the lintel between these two pools.
    lamp(list, { kind='hanging', pos=Vector3(1.75,7.75,-7.75), drop=1.55,
        permanent=true, shadows=true, range=14, brightness=12 })
    lamp(list, { kind='hanging', pos=Vector3(-.875,6.75,-16.75), drop=.95,
        permanent=true, shadows=true, range=10.5, brightness=10.5 })
    local f=Island.GUEST_Y
    for i,x in ipairs({-5.75,.75,6.875}) do
        lamp(list,{kind='hanging',room='guest_rooms',priority=1,pos=Vector3(x,f+3.75,-9.25),
            drop=i==1 and 1.15 or .95, permanent=true, shadows=i==1,
            range=i==2 and 12 or 10.5, brightness=i==2 and 8.8 or 9.6})
    end
    -- 三座树屋
    for i, p in ipairs(Island.PORCHES) do
        local f = p.y
        -- 檐柱顶的琥珀灯盒（体素已发光）只补点光
        for _, x in ipairs({ -3.5, 3.5 }) do
            for _, z in ipairs({ 14.75, 20.25 }) do
                lamp(list, { kind = 'fixture', pos = porchPoint(p, x, f + 2.625, z + .625),
                    range = 7.5, brightness = 4.5, priority = z < 15 and 2 or 4 })
            end
        end
        -- 屋内吊灯：从屋脊下垂到檐口高度，纸窗与后墙从里面透出暖光
        lamp(list, { kind = 'hanging', pos = porchPoint(p, i==2 and -1.8 or 1.4, f+3.75, 18.5), drop = 1.25, priority = 1, room=p.name,
            permanent = true, range = 12, brightness = 10, seed = i })
    end
    for _,p in ipairs(ctx.railLamps) do
        -- 栏杆灯只照栈道本身：贴地光压低，不抢客栈主光（原 4.8 让台阶成为全画面最亮处）
        lamp(list,{kind="fixture",pos=p,flame=false,range=7,brightness=2.6,priority=1})
    end
    -- 客栈外立面的常驻暖光（客房楼 x±9、z-15..-6、地板 y=14）：两盏在楼前左右檐下，
    -- 一盏在屋顶上方贴树干，照亮梁柱与屋檐体块，并把树冠底部染暖。
    -- 这是望舒客栈式夜景的「主光」，所有档位常驻，换灯预算不影响。
    for _, s in ipairs({ { -7.5, f + 4.25, -16.5 }, { 7.5, f + 4.25, -16.5 }, { 0, f + 9.5, -9 } }) do
        lamp(list, { kind = 'fixture', pos = Vector3(s[1], s[2], s[3]), flame = false,
            permanent = true, range = 17, brightness = 7.5, halo = false })
    end
    -- 整树暖色「灯火反弹」补光：大半径、低亮度、无阴影的点光包住楼阁正面、栈道与叶冠底，
    -- 模拟满楼灯笼照到木构和叶底后的漫反弹，让暗部是暖褐而不是死黑（不是聚光、没有明暗硬边）。
    for _, s in ipairs({ { 0, 19, -21 }, { -14, 24, -12 }, { 12, 27, -10 }, { 0, 30, -15 } }) do
        lamp(list, { kind = 'fixture', pos = Vector3(s[1], s[2], s[3]), flame = false,
            permanent = true, range = 24, brightness = 3.4, halo = false })
    end
    -- 西南回廊（r=10.75，栏杆在 r>12.47）：栏杆内侧两盏落地灯盏
    for _, t in ipairs({ .5, .7 }) do
        local a = -pi / 2 + t * pi / 2
        local x, z = 12.0 * sin(a), -12.0 * cos(a)
        lamp(list, { kind = 'floor', range = 7.5, pos = Vector3(x, Island.GalleryHeight(x, z, t), z), priority = 3 })
    end
    -- 登顶阶梯（外缘栏杆内侧）：三盏落地灯盏，高度与 stairFinish 的踏面一致
    for _, t in ipairs({ .30, .50, .70 }) do
        local step = math.floor((t - .18) / .6 * 25)
        local r = Island.SummitRadius(t) + 1.3
        local a = t * pi / 2
        lamp(list, { kind = 'floor', range = 7.5, pos = Vector3(r * sin(a), Island.ARENA_Y-6 + .25 * step + .02, -r * cos(a)), priority = 3 })
    end
    -- 空中栈桥（落龙台 → 树干）两侧灯盏
    for _, side in ipairs({ -1, 1 }) do
        lamp(list, { kind = 'floor', range = 7.5, pos = Vector3(side * 1.85, Island.BridgeHeight(-20.5), -20.5), priority = 3 })
    end
    -- 树顶圆台（y=32，半径 8；+X 方向接登顶阶梯）四个斜角
    for k = 0, 3 do
        local a = pi / 4 + k * pi / 2
        lamp(list, { kind = 'floor', range = 7.5, pos = Vector3(7.0 * cos(a), Island.ARENA_Y, 7.0 * sin(a)), priority = k % 2 == 0 and 2 or 4 })
    end
    -- 落龙台外圈（半径 5.75，北侧接栈桥）蜡烛簇
    local pz = Island.PERCH_Z
    for k = 0, 5 do
        local a = pi + k * pi / 5
        lamp(list, { kind = 'candles', pos = Vector3(5.05 * cos(a), Island.PERCH_Y, pz + 5.05 * sin(a)), seed = k, priority = 6 })
    end
    -- 螺旋梯（树干内，踏面 r 2.25..5.95，内壁 r≈6.05）：每层在一处平台壁上挂灯，朝向树心。
    -- 平台方位避开南拱门、栈桥入口和三座树屋的门洞（东 / 西 / 北各有一处）。
    for tier, bay in ipairs({ 11, 31, 21, 31 }) do
        local a = (bay - 1.5) * 2 * pi / 40
        local x, z = 6.04 * sin(a), -6.04 * cos(a)
        local rise = Island.StairRise(x * .9, z * .9)
        lamp(list, { kind = 'wall', pos = Vector3(x, 2 + (tier - 1) * 6 + rise + 2.7, z), yaw = -math.deg(a), range = 7, priority = 2 })
    end
    -- 五条主枝上原有的琥珀大灯：只补点光（体素灯体本身就发光）
    for _, p in ipairs(ctx.amber) do
        lamp(list, { kind = 'fixture', pos = p, flame = false, range = 14, brightness = 6, priority = 2 })
    end
    -- 叶团下沿垂挂的小灯笼：每三个取一个，挂在树冠外缘
    for k = 1, #ctx.canopyHooks, 3 do
        local h = ctx.canopyHooks[k]
        lamp(list, { kind = 'hanging', pos = h, drop = 1.6, priority = 5, range = 9, brightness = 4.5 })
    end
    -- 庭院小树：从树冠下沿垂一盏灯笼（世界坐标 → 岛局部）
    local o = ctx.origin
    for _, t in ipairs(ctx.gardenTrees) do
        local a = t.a + pi / 2
        local r = .25 * t.h
        local x = t.x - o.x + cos(a) * r + cos(t.a) * .26
        local z = t.z - o.z + sin(a) * r + sin(t.a) * .26
        lamp(list, { kind = 'hanging', pos = Vector3(x, t.y - o.y + t.h * .8, z), drop = .25 * t.h,
            priority = 4, range = 6, brightness = 4 })
    end
    return list
end

---@param scene Scene
---@param world VoxelPhysicsWorld
---@param ctx table TreeIsland.Build 的返回值
---@return RuinsWarmLights
function M.Build(scene, world, ctx)
    WarmLights.SetupPalette(world)
    local lights = WarmLights.New(scene, world, 'TreeWarmLights')
    lights.roomWindows={}
    local o = ctx.origin
    for _, d in ipairs(M.Definitions(ctx)) do
        d.pos = d.pos + o
        local l=lights:Add(d)
        if d.room then
            local m=assert(ctx.roomMaterials[d.room])
            local group=lights.roomWindows[d.room]
            if not group then
                group={material=m,lamps={}}
                lights.roomWindows[d.room]=group
            end
            local lamps=group.lamps
            lamps[#lamps+1]=l
            local wick=l.node.worldPosition-o
            m:SetShaderParameter('room_wick_'..#lamps,Variant(Vector4(wick.x,wick.y,wick.z,l.light.range)))
        end
    end
    -- 有灯体的灯（灯笼、灯盏、琥珀灯、路灯）都带一圈暖雾光晕；蜡烛太小不加。
    lights:BuildHalos({ filter = function(l) return l.halo and l.kind ~= 'candles' and l.priority < 5 end, strength = .22, size = 2.2 })
    print(('TreeWarmLayout: %d lamps'):format(#lights.lamps))
    return lights
end

-- 草地萤火虫：固定在草坪与溪岸上方的一批光点（与玩家身边那群共用材质，但不跟随玩家）
---@param scene Scene
---@param ctx table
---@param count integer
---@return table|nil
function M.Fireflies(scene, ctx, count)
    if count <= 0 then return nil end
    local spots = Island.MeadowSpots(ctx, count)
    local swarm = { node = nil, material = nil, level = -1, count = #spots, disposed = false }
    cache:GetResourceAsync('Material', 'Materials/RuinsFireflies.xml', function(source)
        ---@cast source Material|nil
        if swarm.disposed or not source then return end
        local material = source:Clone()
        material:SetShaderParameter('far_fade', Variant(90.0))
        material:SetShaderParameter('size_scale', Variant(1.35))
        local node = scene:CreateChild('TreeMeadowFireflies')
        node.enabled = false
        local g = node:CreateComponent('CustomGeometry')
        g.castShadows, g.occluder, g.occludee = false, false, false
        g.drawDistance = 160
        g:BeginGeometry(0, TRIANGLE_LIST)
        local uv = { Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1) }
        local order = { 1, 2, 3, 1, 3, 4 }
        local function hash(x) local v = sin(x * 127.1 + 311.7) * 43758.5453; return v - math.floor(v) end
        for i, p in ipairs(spots) do
            -- 一半贴着草尖，一半飘在半人高
            local at = Vector3(p.x, p.y + .45 + hash(i + 3) * 1.3, p.z)
            for _, k in ipairs(order) do
                g:DefineVertex(at); g:DefineNormal(Vector3.UP)
                g:DefineTexCoord(uv[k]); g:DefineColor(Color(hash(i), hash(i + 9), hash(i + 29), 1))
            end
        end
        g:Commit(); g:SetMaterial(material)
        swarm.node, swarm.material = node, material
    end)
    return swarm
end

---@param swarm table|nil
---@param night number 0..1
---@param clock number
---@param center Vector3 玩家位置（只用于近处淡出，避免光点糊在镜头上）
function M.UpdateFireflies(swarm, night, clock, center)
    if not swarm or swarm.disposed or not swarm.node then return end
    local x = math.max(0, math.min(1, (night - .18) / .72))
    local level = x * x * (3 - 2 * x)
    swarm.node.enabled = level > 0
    if level <= 0 then return end
    local m = swarm.material
    m:SetShaderParameter('flight_time', Variant(clock))
    m:SetShaderParameter('player_center', Variant(center))
    m:SetShaderParameter('night_strength', Variant(level))
end

function M.DisposeFireflies(swarm)
    if not swarm or swarm.disposed then return end
    swarm.disposed = true
    if swarm.node then swarm.node:Remove() end
    swarm.node, swarm.material = nil, nil
end

return M
