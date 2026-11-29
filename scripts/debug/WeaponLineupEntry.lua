-- 武器外观对比入口（仅截图用）：六把手持武器并排，暖色室内灯 + 冷月光。
-- -lineup-close 时只拍左侧四把的近景。
local scene = Scene()
local jobs = {}
local close, far = false, false
local view = nil
for _, a in ipairs(GetArguments()) do
    if a == "-lineup-close" then close = true end
    if a == "-lineup-far" then far = true end
    if a == "-lineup-swords" then view = "swords" end
    if a == "-lineup-bows" then view = "bows" end
end
function Start()
    scene:CreateComponent("Octree")
    local zone = scene:CreateChild("Zone"):CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-100,-100,-100),Vector3(100,100,100))
    zone.ambientColor = Color(.28,.24,.22)
    zone.fogColor = Color(.12,.09,.07)
    local sun = scene:CreateChild("Sun")
    sun.rotation = Quaternion(40, -35, 0)
    local light = sun:CreateComponent("Light")
    light.lightType, light.brightness, light.color = LIGHT_DIRECTIONAL, .6, Color(.7,.8,1)
    local lamp = scene:CreateChild("Lamp")
    lamp.position = Vector3(-1.2, 2.2, -1.6)
    local pl = lamp:CreateComponent("Light")
    pl.lightType, pl.range, pl.brightness, pl.color = LIGHT_POINT, 8, 3.5, Color(1,.62,.3)
    local root = scene:CreateChild("Weapons")
    local function slot(x) local n = root:CreateChild("slot"); n.position = Vector3(x, 0, 0); return n end
    local Hunter = require("combat.HunterBowVisual")
    local Silver = require("combat.SilverBowVisual")
    local Thorn = require("combat.ThornBowVisual")
    local Iron = require("combat.IronSwordVisual")
    local Warden = require("combat.WardenSwordVisual")
    local h = assert(Hunter.BeginShowroom(slot(-1.5), 0xFFFFFFFF, false))
    h.node.scale = Vector3(1.7,1.7,1.7); h.node.position = Vector3(0,.85,0)
    jobs[#jobs+1] = function() return h.step(h) end
    local s = assert(Silver.BeginShowroom(slot(-.75), 0xFFFFFFFF, false))
    s.node.scale = Vector3(1.7,1.7,1.7); s.node.position = Vector3(0,.85,0)
    jobs[#jobs+1] = function() return s.step(s) end
    local i = assert(Iron.New(slot(0), nil, nil)); i.node.position = Vector3(0,.35,0)
    jobs[#jobs+1] = function() return Iron.Step(i) end
    local w = assert(Warden.New(slot(.6), nil, nil)); w.node.position = Vector3(0,.35,0)
    jobs[#jobs+1] = function() return Warden.Step(w) end
    if not close then
        local Wing = require("combat.WingSwordVisual")
        local ws = assert(Wing.New(slot(1.9), 1.2, nil)); ws.node.position = Vector3(0,.35,0)
        if Wing.SetVisible then Wing.SetVisible(ws, true) end
        local t = assert(Thorn.BeginShowroom(slot(1.3), 0xFFFFFFFF, false))
        t.node.scale = Vector3(1.7,1.7,1.7); t.node.position = Vector3(0,.85,0)
        jobs[#jobs+1] = function() return t.step(t) end
    end
    local cameraNode = scene:CreateChild("Camera")
    if view == "swords" then
        cameraNode.position = Vector3(.3, 1.05, -1.75)
        cameraNode:LookAt(Vector3(.3, .95, 0))
    elseif view == "bows" then
        cameraNode.position = Vector3(-1.12, .95, -1.95)
        cameraNode:LookAt(Vector3(-1.12, .85, 0))
    elseif close then
        cameraNode.position = Vector3(-.45, 1.25, -1.9)
        cameraNode:LookAt(Vector3(-.45, 1.0, 0))
    elseif far then
        cameraNode.position = Vector3(0, 1.0, -11)
        cameraNode:LookAt(Vector3(0, .95, 0))
    else
        cameraNode.position = Vector3(.2, 1.0, -3.9)
        cameraNode:LookAt(Vector3(0, .95, 0))
    end
    local camera = cameraNode:CreateComponent("Camera")
    camera.fov = 40
    renderer:SetViewport(0, Viewport:new(scene, camera))
    SubscribeToEvent("Update", "HandleUpdate")
end
function HandleUpdate()
    for _, j in ipairs(jobs) do j() end
end
