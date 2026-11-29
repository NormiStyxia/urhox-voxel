-- TreeIslandBurning.lua — 神木岛永恒燃烧状态与火场探索机制
-- 树冠分散大片火焰轮廓、树叶火星飘散、客栈通透采光、火场灼烧与避难指引
local M = {}
local burning = true
---@type table?
local run
local function noop() end
local CLUE = '诺米，神木的火带着古老的时间诅咒，根本扑不灭……但我感应到遗迹的另一侧还有一处干净的无火小岛，我们先去那里落脚吧！'

local function resetExposure(s)
    if s.last then
        s.motes:Clear()
    end
    s.ctx.onHeat(0)
    s.last, s.exposure, s.damage, s.spawn = nil, 0, 0, 0
end

-- Coordinates are island-local metres. On a generated island the crown and fork
-- sockets snap to the top occupied voxel in their own column, including side buds.
---@class FireSpot
---@field name string
---@field x number
---@field y number
---@field z number
---@field scale number
---@field range number?
---@field crown boolean?
---@field surface string?
---@field fixed boolean?

---@type FireSpot[]
local spots = {
    {name='WestFork',  x=-12, z=-10, y=29, surface='southwest_bough', scale=2.6, range=8},
    {name='EastFork',  x=15, z=-11, y=29, surface='southeast_bough', scale=3.1, range=9},
    {name='WestWing',  x=-44, z=-9, y=40, crown=true, scale=3.8, range=10},
    {name='SouthFan',  x=-15, z=-38, y=39, crown=true, scale=3.2},
    {name='EastWing',  x=44, z=-12, y=43, crown=true, scale=4.1, range=10},
    {name='NorthFan',  x=12, z=38, y=40, crown=true, scale=3.1},
    {name='GoldShoulder', x=-26, z=-22, y=48, crown=true, scale=4.2},
    {name='Summit',    x=5, z=0, y=60, crown=true, scale=4.4},
    {name='Terrace',   x=-5.5, z=-15.6, y=14.5, scale=2.1, range=6},
    -- 分簇：主火点周围的副火簇，让树冠上的火是一团一团的，而不是零星几点。
    {name='WestWingB', x=-36, z=-2, y=40, crown=true, scale=2.6},
    {name='EastWingB', x=36, z=-20, y=42, crown=true, scale=2.8},
    {name='SouthFanB', x=-6, z=-30, y=40, crown=true, scale=2.4},
    {name='NorthFanB', x=22, z=30, y=40, crown=true, scale=2.5},
    {name='GoldB',     x=-18, z=-14, y=46, crown=true, scale=2.9},
    {name='SummitB',   x=-4, z=8, y=58, crown=true, scale=3.0},
    {name='SummitC',   x=12, z=-6, y=56, crown=true, scale=2.6},
    {name='WestCrownN', x=-30, z=22, y=40, crown=true, scale=3.0, range=10},
    {name='EastCrownS', x=28, z=-34, y=40, crown=true, scale=2.8},
    -- 树干分叉处的熔岩口
    {name='TrunkWest', x=-8.5, z=2, y=20, scale=1.5},
    {name='TrunkEast', x=8.5, z=-2, y=24, scale=1.4},
}

---@param spot FireSpot
local function surfaceHeight(ctx, spot)
    for _,chunk in ipairs(ctx.chunks or {}) do
        if chunk.name == spot.surface or (spot.crown and chunk.shader == 'HomeTreeLeaves') then
            local origin = chunk.volume:GetNode().worldPosition - (ctx.origin --[[@as Vector3]])
            local i = math.floor((spot.x-origin.x)/chunk.size)
            local k = math.floor((spot.z-origin.z)/chunk.size)
            if i >= 0 and i < chunk.nx and k >= 0 and k < chunk.nz then
                local grid = chunk.volume:GetGrid()
                for j = chunk.ny-1, 0, -1 do
                    if grid:IsSolid(i,j,k) then return origin.y + (j+1)*chunk.size end
                end
            end
        end
    end
    return spot.y
end

-- 燃烧外观（shader 参数 + 体素缺损）只跟随 burning，不随远景休眠切换。
local function setScorch(s, on)
    if s.scorched == on then return end
    s.scorched = on
    local v = Variant(on and 1.0 or 0.0)
    for key, m in pairs(s.ctx.materials or {}) do
        if key:match('^RuinsVoxel/') then m:SetShaderParameter('fire_burn', v) end
    end
    if s.ctx.leaves then s.ctx.leaves:SetShaderParameter('crown_burn', v) end
    for _, hole in ipairs(s.holes) do
        local grid = hole.volume:GetGrid()
        if grid then
            for _, c in ipairs(hole.cells) do
                if on then grid:SetSolid(c[1], c[2], c[3], false)
                else grid:SetSolid(c[1], c[2], c[3], true); grid:SetVoxelMaterial(c[1], c[2], c[3], c[4]) end
            end
            hole.volume:MarkGeometryDirty()
        end
    end
end

-- 烧穿的屋面、檐口与叶冠：只挖纯装饰体积（visual），不动任何可行走的碰撞体。
local function burnHoles(ctx)
    local holes, rng = {}, 1
    local function rand(n) rng = (rng * 1103515245 + 12345) % 2147483648; return rng % n end
    for _, c in ipairs(ctx.chunks or {}) do
        local roof = c.name:match('_eave_') or c.name:match('_ridge$') or c.name:match('^inn_')
        local leaf = c.shader == 'HomeTreeLeaves'
        if c.visual and not c.proxy and (roof or leaf) and c.nx and c.solids and c.solids > 0 then
            local grid = c.volume:GetGrid()
            local count = leaf and 3 or math.min(4, c.solids // 2500 + 1)
            local radius = leaf and 3 or math.max(2, math.min(7, math.floor(.35 / c.size)))
            local cells = {}
            for _ = 1, count do
                for _ = 1, 60 do
                    local ci, cj, ck = rand(c.nx), rand(c.ny), rand(c.nz)
                    if grid:IsSolid(ci, cj, ck) then
                        local r2 = radius * radius
                        for i = math.max(0, ci - radius), math.min(c.nx - 1, ci + radius) do
                            for j = math.max(0, cj - radius), math.min(c.ny - 1, cj + radius) do
                                for k = math.max(0, ck - radius), math.min(c.nz - 1, ck + radius) do
                                    local d = (i - ci)^2 + (j - cj)^2 * 2 + (k - ck)^2
                                    -- 边缘按哈希啃得参差，不是圆洞。
                                    if d <= r2 * (.55 + .45 * ((i * 7 + j * 13 + k * 5) % 5) / 4)
                                        and grid:IsSolid(i, j, k) then
                                        cells[#cells+1] = {i, j, k, grid:GetVoxelMaterial(i, j, k)}
                                        grid:SetSolid(i, j, k, false)
                                    end
                                end
                            end
                        end
                        break
                    end
                end
            end
            -- 先挖出再记录，统计后恢复原样；真正挖开由 setScorch 统一执行。
            for _, cell in ipairs(cells) do
                grid:SetSolid(cell[1], cell[2], cell[3], true)
                grid:SetVoxelMaterial(cell[1], cell[2], cell[3], cell[4])
            end
            if #cells > 0 then holes[#holes+1] = {volume = c.volume, cells = cells} end
        end
    end
    return holes
end

-- 屋脊顶部的火点（世界坐标），从实际体积包围盒取，避免手写客栈坐标。
---@return Vector3[]
local function roofSpots(ctx, limit)
    ---@type Vector3[]
    local out = {}
    for _, c in ipairs(ctx.chunks or {}) do
        if #out >= limit then break end
        if c.name:match('_ridge$') and c.nx then
            local node = c.volume:GetNode()
            local top = node:LocalToWorld(Vector3(c.nx * c.size * .5, c.ny * c.size, c.nz * c.size * .5))
            out[#out+1] = top
        end
    end
    return out
end

local function apply(s, enabled)
    for _,flame in ipairs(s.flames) do
        flame.anchor.enabled = enabled
        if flame.instance then
            if enabled then flame.instance:Activate(false) else flame.instance:Deactivate() end
        end
    end
    for _,light in ipairs(s.lights) do light.enabled = enabled end
    if not enabled then
        s.crownEmbers:Clear()
        s.crownSpawn = 0
        resetExposure(s)
    end
end

function M.SetBurning(enabled)
    enabled = enabled == true
    if burning == enabled then return end
    burning = enabled
    if run then
        apply(run, burning and not run.sleeping)
        setScorch(run, burning)
        run.ctx.onObjective()
    end
end
function M.IsBurning() return burning end

---@param scene Scene
function M.Init(scene, treeIslandContext)
    if run then M.Dispose() end
    local FX = require('dragon.VoxelFX')
    local ctx = treeIslandContext
    ctx.onHeat, ctx.onDamage = ctx.onHeat or noop, ctx.onDamage or noop
    ctx.onClue, ctx.onObjective = ctx.onClue or noop, ctx.onObjective or noop
    local root = scene:CreateChild('TreeIslandFire')

    local flames, lights, crownSources = {}, {}, {}
    local effect = cache:GetResource('CascadeParticleSystem', 'Effects/Fire/TreeBlaze.effect')
        or cache:GetResource('CascadeParticleSystem', 'Effects/Forge/ForgeFire.effect')
    local cascadeParticle = rawget(_G, 'CascadeParticle')
    ---@type FireSpot[]
    local all = {}
    for _,spot in ipairs(spots) do all[#all+1] = spot end
    -- 客栈屋脊上的火簇（世界坐标 → 岛局部）
    for i,top in ipairs(roofSpots(ctx, 6)) do
        ---@type Vector3
        local p = top - (ctx.origin --[[@as Vector3]])
        all[#all+1] = {name='Roof'..i, x=p.x, z=p.z, y=p.y, scale=1.6, range=i <= 2 and 7 or nil, fixed=true}
    end
    for _,spot in ipairs(all) do
        local anchor = root:CreateChild('Fire_' .. spot.name)
        anchor.position = ctx.origin + Vector3(spot.x, spot.fixed and spot.y or surfaceHeight(ctx, spot), spot.z)
        anchor.rotation = Quaternion(math.random() * 360, Vector3.UP)
        local scale = Vector3(spot.scale, spot.scale, spot.scale)
        local flameInstance = nil
        if effect and cascadeParticle then
            flameInstance = cascadeParticle.SpawnEmitterAttached(effect, anchor, Vector3.ZERO,
                Quaternion(), scale, false, CASCADE_POOL_NONE, false)
        end
        flames[#flames+1] = {anchor=anchor, instance=flameInstance}
        if spot.crown then
            crownSources[#crownSources+1] = anchor.position + Vector3.UP * (spot.scale * .7)
        end
        if spot.range then
            local wick = anchor:CreateChild('Firelight')
            wick.position = Vector3(0, .9, 0)
            local light = wick:CreateComponent('Light')
            light.lightType, light.range = LIGHT_POINT, spot.range
            light.color, light.brightness = Color(1, .64, .35), 1.35
            light.affectVolumetricFog, light.castShadows = false, false
            light.specularIntensity = .25
            lights[#lights+1] = light
        end
    end
    -- 叶冠顶面零散冒出的小火苗：每个主叶团顶上一簇，贴着实际叶面高度。
    local small = cache:GetResource('CascadeParticleSystem', 'Effects/Fire/CrownFlame.effect')
    if small and cascadeParticle then
        for i,lobe in ipairs(ctx.lobes or {}) do
            local spot = {name='Lobe'..i, x=lobe[1], z=lobe[3], y=lobe[2]+lobe[5], crown=true, scale=1}
            local anchor = root:CreateChild('Fire_' .. spot.name)
            anchor.position = ctx.origin + Vector3(spot.x, surfaceHeight(ctx, spot), spot.z)
            anchor.rotation = Quaternion(math.random() * 360, Vector3.UP)
            local k = 1.2 + (i % 3) * .35
            local inst = cascadeParticle.SpawnEmitterAttached(small, anchor, Vector3.ZERO,
                Quaternion(), Vector3(k, k, k), false, CASCADE_POOL_NONE, false)
            flames[#flames+1] = {anchor=anchor, instance=inst}
        end
    end
    -- 叶冠下方一盏大范围红光：把整片树冠底面与客栈屋顶映成火色。
    local glowNode = root:CreateChild('CrownFireGlow')
    glowNode.position = ctx.origin + Vector3(0, 33, -6)
    local glow = glowNode:CreateComponent('Light')
    glow.lightType, glow.range = LIGHT_POINT, 40
    glow.color, glow.brightness = Color(1, .38, .12), .8
    glow.affectVolumetricFog, glow.castShadows = false, false
    glow.specularIntensity = .15
    lights[#lights+1] = glow
    run = {
        ctx = ctx,
        root = root,
        lights = lights,
        holes = burnHoles(ctx),
        colors = { Color(1, .82, .28), Color(1, .42, .06), Color(.72, .12, .02) },
        motes = FX.Motes(root, 'FlameEmbers', 16, 'square', true),
        crownEmbers = FX.Motes(root, 'CrownFlameEmbers', 120, 'square', true),
        crownSources = crownSources,
        flames = flames,
        clock = 0,
        exposure = 0,
        damage = 0,
        spawn = 0,
        crownSpawn = 0
    }
    apply(run, burning)
    setScorch(run, burning)
end

---@param player Vector3? world-space feet; nil when gameplay is blocked
---@param camera Node?
function M.Update(dt, player, camera, beyondView)
    local s = run
    if not s or not burning then return end
    if beyondView then
        if not s.sleeping then apply(s,false); s.sleeping=true end
        return
    end
    if s.sleeping then apply(s,true); s.sleeping=false end
    local inside = player and s.ctx.contains(player.x, player.z, s.ctx.origin)
    local eye = camera and camera.worldPosition or player
    local visible = inside or (eye and (eye - s.ctx.origin):LengthSquared() < 200 * 200)

    if visible then
        s.clock = s.clock + dt
        for i,light in ipairs(s.lights) do
            local phase = s.clock * 3.1 + i * 2.2
            light.brightness = 1.35 + .12 * math.sin(phase) + .06 * math.sin(phase * 2.7)
        end
        s.crownSpawn = s.crownSpawn + dt
        if s.crownSpawn >= .045 then
            s.crownSpawn = s.crownSpawn % .045
            local source = s.crownSources[math.random(#s.crownSources)]
            s.crownEmbers:Spawn{
                pos = source + Vector3((math.random()-.5)*2, math.random()*.6, math.random()-.5),
                vel = Vector3(.8 + math.random()*.65, 1.4 + math.random()*1.2, .2 + math.random()*.4),
                life = 1.4 + math.random(), size = .05 + math.random()*.06, colors = s.colors
            }
        end
    end
    s.crownEmbers:Update(dt)

    if not inside then
        resetExposure(s)
        return
    end

    s.exposure, s.damage, s.spawn = s.exposure + dt, s.damage + dt, s.spawn + dt

    -- 角色脚步拖曳火星
    if s.spawn >= .10 then
        s.spawn = s.spawn % .10
        local previous = s.last or player
        local dx, dz = previous.x - player.x, previous.z - player.z
        local drag = .5 / math.max(.001, dt, math.sqrt(dx * dx + dz * dz) / 8)
        s.motes:Spawn{
            pos = player + Vector3((math.random() - .5) * .36, .08 + math.random() * .57, (math.random() - .5) * .36),
            vel = Vector3(dx * drag + (math.random() - .5) * .35, .65 + math.random() * .6, dz * drag),
            life = .55 + math.random() * .4,
            size = .025 + math.random() * .025,
            colors = s.colors
        }
    end
    s.last = player
    s.motes:Update(dt)

    -- 环境灼烧：每 3 秒扣 4 点生命值
    if s.damage >= 3 then
        local ticks = math.floor(s.damage / 3)
        s.damage = s.damage % 3
        s.ctx.onDamage(4 * ticks)
    end
    s.ctx.onHeat(.26 + .06 * math.max(0, 1 - s.damage / .65))

    -- 停留 5 秒触发巨龙避难对白
    if not s.ctx.fireClue and s.exposure >= 5 then
        s.ctx.fireClue = true
        s.ctx.onClue(CLUE)
        s.ctx.onObjective()
    end
end

function M.Dispose()
    if run then
        apply(run, false)
        setScorch(run, false)
        run.root:Remove()
        run = nil
    end
    burning = true
end

return M
