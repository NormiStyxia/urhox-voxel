local support = dofile('tests/combat/core_support.lua')
local near = support.near
local controller = assert(io.open('scripts/ruins/NomiController.lua'))
local source = controller:read('*a')
controller:close()
local focus = assert(source:match('(function N:UpdateCompanionCamera%b().-\nend)'))
local methods = {}
local width, height = 1280, 720
local env = setmetatable({
    N = methods,
    WrapDeg = function(a) return (a + 180) % 360 - 180 end,
    Quaternion = function(angle, axis) return Quaternion(angle * axis.x, angle * axis.y, angle * axis.z) end,
    Sphere = function(center, radius) return {center = center, radius = radius} end,
    graphics = {GetWidth = function() return width end, GetHeight = function() return height end},
}, {__index = _G})
assert(load(focus, 'production companion camera', 't', env))()

local node, camera = {}, {}
local body,disabled={enabled=true},{enabled=false}
local obstruction
local companion = {position = Vector3(3, 1, 5), heading = -24}
local player = setmetatable({
    bodyMeshes={body,disabled},
    CameraNode = function() return node end,
    Camera = function() return camera end,
    aimMask = 9,
    world = {SphereCast = function(_, sphere, direction, length, mask)
        near(sphere.radius, .10)
        near(direction:Length(), 1)
        assert(mask == 9 and length > 0)
        return {hit = obstruction ~= nil, distance = obstruction}
    end},
}, {__index = methods})
local base = Vector3(5, 4, 1)
local rotation = Quaternion(10, 30, 0)
local function frame(dt, target, worldFraction)
    node.worldPosition, node.worldRotation, camera.fov = base, rotation, 55
    player:UpdateCompanionCamera(dt, target, worldFraction)
end
frame(.125, companion)
near(camera.fov, 52.5)
frame(.0625, nil)
assert(camera.fov > 52.5 and camera.fov < 55)
frame(.1875, companion)
near(camera.fov, 50)
assert(not body.enabled and not disabled.enabled)
local center = player.companionShot.center
local fromCenter = node.worldPosition - center
near(math.sqrt(fromCenter.x ^ 2 + fromCenter.z ^ 2), 2.75)
for _, aspect in ipairs({390 / 844, 16 / 9, 4 / 3}) do
    local worldFraction=aspect<1 and .283 or .592
    width = height * aspect
    frame(.016, companion, worldFraction)
    local q = node.worldRotation
    local view = Quaternion(q.w, -q.x, -q.y, -q.z) * (center - node.worldPosition)
    local projectedX = .5 + .5 * view.x / (view.z * math.tan(math.rad(camera.fov / 2)) * aspect)
    assert(view.z > 0 and math.abs(projectedX - worldFraction*.52) < .003)
end
obstruction = 1.1
frame(.016, companion)
near((node.worldPosition - center):Length(), 1.06)
obstruction = nil
base = Vector3(2, 2, 8)
frame(.125, nil)
near(camera.fov, 52.5)
frame(.125, nil)
near(camera.fov, 55)
assert(node.worldPosition == base and node.worldRotation == rotation)
assert(body.enabled and not disabled.enabled and not player.companionShot)
frame(.016, nil)
assert(body.enabled and not disabled.enabled)
print('PASS companion camera framing, obstruction, reversible 250ms focus and gameplay restore')

-- Use the scene's opening and post-camera handoff with the production weapon rig.
-- Only native nodes/volumes and input devices are substituted.
local cameraVec,cameraQuat=Vector3,Quaternion
env.Vector3=cameraVec
env.Quaternion=function(angle,axis)return cameraQuat(angle*axis.x,angle*axis.y,angle*axis.z)end
local Mock=require('weapon_mock')
local Rig=require('combat.WeaponRig')
local state=require('combat.CombatState')
local scene=Mock.Node('scene')
local rig=Rig.New(scene,Mock.World(scene),Mock.Nomi(scene))
local file=assert(io.open('scripts/ruins/RuinsScene.lua'))
local routes=file:read('*a');file:close()
local off=function()return false end
local noop=function()end
local panel={open=false,Metrics=function()return width*.6,0,0,0,0,width end}
local F={}
local scope=setmetatable({
    M={longnuPanel=panel,companion=companion},nomi_=player,Follower=F,combatRig_=rig,
    TouchInput={IsEnabled=function()return true end},TouchControls={Cancel=noop,Sync=noop},
    WorldMap={IsOpen=off},SettingsMenu={IsBlocked=off},ForgePanel={IsOpen=off},
    WeaponWheel={IsBlocked=off},Training={blocked=off},pointer={SetBlocked=noop,Resume=noop},
    drag={},caster_={},Resources={},Safe=function(_,fn,...)return fn(...)end,
},{__index=_G})
for _,name in ipairs({'open','ownsPresentation','syncPresentation','updateCamera','changed'}) do
    local code=name=='open' and routes:match('(function Follower.open%b() .- end)')
        or routes:match('(function Follower%.'..name..'%b().-\nend)')
    assert(load(assert(code),name,'t',scope))()
end
local function tick(dt)
    node.worldPosition,node.worldRotation,camera.fov=base,rotation,55
    rig:Update(dt)
    F.updateCamera(dt)
end
local function visible(weapon)
    local entry=rig.entries[weapon]
    if entry.mesh.node.enabled or entry.wing and entry.wing.node.enabled
        or entry.authoredVisual and entry.authoredVisual.node.enabled then return true end
    for _,layer in ipairs(rig.layers[weapon]) do if layer.node.enabled then return true end end
    return false
end
local function covered()
    assert(not body.enabled and F.ownsPresentation())
    assert(not visible('sword') and not visible('bow') and not rig.bowArrow.node.enabled)
    for _,pool in ipairs({rig.trails,rig.images,rig.bowImages,rig.particles,rig.bowStrings,rig.bowDrawMeshes}) do
        for _,item in ipairs(pool) do assert(not item.node.enabled) end
    end
end
local function panelOpen(value) panel.open=value;F.changed(value) end
for _,weapon in ipairs({'sword','bow'}) do
    for _,inFlight in ipairs({false,true}) do
        rig:SetActive(weapon);rig:SetPose('back');tick(.45)
        assert(visible(weapon))
        if inFlight then
            rig:SetPose('hand');tick(.02)
            assert(rig.entries[weapon].pivot.parent==scene)
        end
        panelOpen(true);tick(.25);covered()
        panelOpen(false);tick(.125);covered()
        panelOpen(true);tick(.125);covered()
        panelOpen(false);tick(.24);covered()
        tick(.011)
        assert(body.enabled and not disabled.enabled and not F.ownsPresentation() and visible(weapon))
        assert(rig.pose==(inFlight and 'hand' or 'back') and #rig:PopEvents()==0)
    end
end
state.Configure({rig=rig,explicitSelection=true})
state.Enter('manual');tick(.4)
panelOpen(true);tick(.25);panelOpen(false)
state.SetMounted(true);tick(.125);covered();tick(.125)
assert(body.enabled and rig.pose=='hidden' and not visible('sword') and not visible('bow'))
state.SetMounted(false);state.Enter('manual');tick(.4)
assert(visible(rig.active),'first unmounted equip restores normally')
rig:Dispose()
print('PASS real rig + scene/camera: back, detached flight, close/reopen, final frame, mount and dismount')
