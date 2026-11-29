-- TreeIslandBurning.lua — 神木岛永恒燃烧状态与火场探索机制
-- 树冠分散大片火焰轮廓、树叶火星飘散、客栈通透采光、火场灼烧与避难指引
local M = {}
local burning = true
---@type table?
local run
local function noop() end
local CLUE = '诺米，神木的火带着古老的时间诅咒，根本扑不灭……但我感应到西南方还有一处干净的无火小岛，我们先去那里落脚吧！'

local function resetExposure(s)
    if s.last then
        s.motes:Clear()
    end
    s.ctx.onHeat(0)
    s.last, s.exposure, s.damage, s.spawn = nil, 0, 0, 0
end

-- Coordinates are island-local metres. On a generated island the crown and fork
-- sockets snap to the top occupied voxel in their own column, including side buds.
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
}

local function surfaceHeight(ctx, spot)
    for _,chunk in ipairs(ctx.chunks or {}) do
        if chunk.name == spot.surface or (spot.crown and chunk.shader == 'HomeTreeLeaves') then
            local origin = chunk.volume:GetNode().worldPosition - ctx.origin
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
    local effect = cache:GetResource('CascadeParticleSystem', 'Effects/Forge/ForgeFire.effect')
    local cascadeParticle = rawget(_G, 'CascadeParticle')
    for _,spot in ipairs(spots) do
        local anchor = root:CreateChild('Fire_' .. spot.name)
        anchor.position = ctx.origin + Vector3(spot.x, surfaceHeight(ctx, spot), spot.z)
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
    run = {
        ctx = ctx,
        root = root,
        lights = lights,
        colors = { Color(1, .82, .28), Color(1, .42, .06), Color(.72, .12, .02) },
        motes = FX.Motes(root, 'FlameEmbers', 16, 'square', true),
        crownEmbers = FX.Motes(root, 'CrownFlameEmbers', 48, 'square', true),
        crownSources = crownSources,
        flames = flames,
        clock = 0,
        exposure = 0,
        damage = 0,
        spawn = 0,
        crownSpawn = 0
    }
    apply(run, burning)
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
        if s.crownSpawn >= .12 then
            s.crownSpawn = s.crownSpawn % .12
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
        run.root:Remove()
        run = nil
    end
    burning = true
end

return M
