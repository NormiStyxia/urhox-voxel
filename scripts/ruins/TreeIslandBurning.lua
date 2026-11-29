-- The island stays alight between visits. Exposure, unlike the story clue, lasts
-- only for one continuous visit. No engine objects survive scene teardown.
local M = {}
local burning = true
---@type table?
local run
local function noop() end
local CLUE = '诺米，神木的火带着古老的时间诅咒，根本扑不灭……但我感应到西南方还有一处干净的无火小岛，我们先去那里落脚吧！'

local function resetExposure(s)
    if s.last then
        s.motes:Clear()
        s.ctx.onHeat(0)
    end
    s.last, s.exposure, s.damage, s.spawn = nil, 0, 0, 0
end

-- The islands share one sky Zone. Borrow only three fields, and only while
-- viewing the fire; leave the renderer's platform/froxel budget alone.
local function fog(s, on)
    local z = s.zone
    if not z then return end
    if on then
        if not s.fog then
            s.fog = {z.volumetricFogEnabled, z.volumetricFogDensity, z.volumetricFogViewDistance}
        elseif z.volumetricFogEnabled and math.abs(z.volumetricFogDensity-.003)<1e-7 and z.volumetricFogViewDistance==300 then
            return
        else -- A quality change wrote a new baseline during the visit.
            s.fog[1] = z.volumetricFogEnabled
            if math.abs(z.volumetricFogDensity-.003)>1e-7 then s.fog[2]=z.volumetricFogDensity end
            if z.volumetricFogViewDistance~=300 then s.fog[3]=z.volumetricFogViewDistance end
        end
        z.volumetricFogEnabled, z.volumetricFogDensity, z.volumetricFogViewDistance = true, .003, 300
    elseif s.fog then
        z.volumetricFogEnabled, z.volumetricFogDensity, z.volumetricFogViewDistance = table.unpack(s.fog)
        s.fog = nil
    end
end

local function apply(s, enabled)
    s.light.enabled = enabled
    if s.flame then
        if enabled then s.flame:Activate(false) else s.flame:Deactivate() end
    end
    s.ctx.leaves:SetShaderParameter('crown_burning', Variant(enabled and 1.0 or 0.0))
    s.ctx.setBurningWood(s.ctx, enabled)
    if s.ctx.warm and s.warmHidden~=enabled then
        if enabled then s.ctx.warm.root:SetDeepEnabled(false) else s.ctx.warm.root:ResetDeepEnabled() end
        s.warmHidden=enabled
    end
    if not enabled then resetExposure(s); fog(s,false) end
end

function M.SetBurning(enabled)
    enabled = enabled == true
    if burning == enabled then return end
    burning = enabled
    if run then
        apply(run,burning)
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
    local lamp = root:CreateChild('InnRootFire')
    lamp.position = ctx.origin + Vector3(0,12,-9)
    lamp.direction = Vector3(0,1,.24):Normalized()
    local light = lamp:CreateComponent('Light')
    light.lightType, light.range, light.fov = LIGHT_SPOT, 75, 105
    light.color, light.useTemperature = Color(1,.42,.12), false
    light.brightness, light.castShadows = 480, false
    light.affectVolumetricFog, light.volumetricFogIntensity = true, 5.0
    run = {ctx=ctx, root=root, light=light, zone=ctx.zone or scene:GetComponent('Zone',true),
        colors={Color(1,.76,.22),Color(1,.32,.04),Color(.62,.08,.015)}, warmHidden=false, hash=FX.Hash,
        motes=FX.Motes(root,'FlameEmbers',16,'square',true), clock=0, exposure=0, damage=0, spawn=0}
    local effect = cache:GetResource('CascadeParticleSystem','Effects/Warm/Campfire.effect')
    if effect then
        run.flame = CascadeParticle.SpawnEmitterAttached(effect,root,lamp.position,Quaternion(),Vector3(5,8,5),false,CASCADE_POOL_NONE,false)
    end
    apply(run,burning)
end

---@param player Vector3? world-space feet; nil when gameplay is blocked
---@param camera Node?
function M.Update(dt, player, camera)
    local s = run
    if not s or not burning then return end
    local inside = player and s.ctx.contains(player.x,player.z,s.ctx.origin)
    local eye = camera and camera.worldPosition or player
    local visible = inside or (eye and (eye-s.ctx.origin):LengthSquared()<160*160)
    fog(s,visible)
    if visible then
        s.clock = s.clock + dt*8
        local i = math.floor(s.clock)
        local t = s.clock-i
        t = t*t*(3-2*t)
        local a,b = s.hash(i),s.hash(i+1)
        s.light.brightness = 480*(1+.15*(2*(a+(b-a)*t)-1))
    end
    if not inside then resetExposure(s); return end
    s.exposure, s.damage, s.spawn = s.exposure+dt, s.damage+dt, s.spawn+dt
    if s.spawn >= .10 then
        s.spawn = s.spawn % .10
        local previous = s.last or player
        local dx,dz = previous.x-player.x,previous.z-player.z
        local drag = .5/math.max(.001,dt,math.sqrt(dx*dx+dz*dz)/8)
        s.motes:Spawn{pos=player+Vector3((math.random()-.5)*.36,.08+math.random()*.57,(math.random()-.5)*.36),
            vel=Vector3(dx*drag+(math.random()-.5)*.35,.65+math.random()*.6,dz*drag),
            life=.55+math.random()*.4, size=.025+math.random()*.025, colors=s.colors}
    end
    s.last = player
    s.motes:Update(dt)
    if s.damage >= 3 then
        s.damage = s.damage % 3 -- never pile up damage on the same frame after a hitch
        s.ctx.onDamage(4)
    end
    s.ctx.onHeat(.26+.08*math.max(0,1-s.damage/.65))
    if not s.ctx.fireClue and s.exposure>=5 then
        s.ctx.fireClue = true
        s.ctx.onClue(CLUE)
        s.ctx.onObjective()
    end
end

function M.Dispose()
    if run then
        apply(run,false)
        run.root:Remove()
        run = nil
    end
    burning = true
end
return M
