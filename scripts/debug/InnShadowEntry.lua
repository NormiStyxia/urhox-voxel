-- 临时截图入口：只建神木岛 + 夜间暖灯 + 诺米，看客房里点光投影。
local Island = require("ruins.TreeIsland")
local TreeWarm = require("ruins.TreeWarmLayout")
local BlockCharacter = require("game.BlockCharacter")
---@type Scene
local scene
local warm, feet
local useShadow = true
local noLights = false
for _, a in ipairs(GetArguments()) do
    if a == "-no-near-shadow" then useShadow = false end
    if a == "-no-lights" then noLights = true end
end
local dn = { nightK = 1.0, dusk = 0.0, day = 0.0 }
function Start()
    scene = Scene()
    scene:CreateComponent("Octree")
    local world = scene:CreateComponent("VoxelPhysicsWorld")
    local ctx = Island.Build(world, scene, Island.origin)
    local zone = scene:CreateChild("Zone"):CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-1000,-240,-240), Vector3(240,240,240))
    zone.ambientColor = Color(.06,.06,.09)
    zone.fogColor = Color(.02,.03,.06)
    local moon = scene:CreateChild("Moon")
    moon.rotation = Quaternion(55, 30, 0)
    local ml = moon:CreateComponent("Light")
    ml.lightType, ml.brightness, ml.color = LIGHT_DIRECTIONAL, .12, Color(.6,.7,1)
    warm = TreeWarm.Build(scene, world, ctx)
    if not useShadow then
        for _, l in ipairs(warm.lamps) do l.nearShadow = false end
    end
    warm.nearShadowCount = 2
    if useShadow then
        renderer:SetClusterLocalShadowsEnabled(true)
        renderer:SetClusterLocalShadowMaxLights(4)
        renderer:SetClusterLocalShadowMaxFaces(24)
    end
    local o = Island.origin
    feet = Vector3(o.x + 1.9, o.y + Island.GUEST_Y + .05, o.z - 8.6)
    local nomi = scene:CreateChild("Nomi")
    nomi.worldPosition = feet
    nomi.rotation = Quaternion(150, Vector3.UP)
    BlockCharacter.CreateVoxel(nomi, require("game.NomiVoxelDataElbow"), BlockCharacter.SLENDER)
    warm:SetFocus(feet)
    warm:SetLightBudget(12)
    local cam = scene:CreateChild("Camera")
    cam.worldPosition = feet + Vector3(-1.6, 1.7, 2.6)
    cam:LookAt(feet + Vector3(0, .7, 0))
    local c = cam:CreateComponent("Camera")
    c.fov = 55
    renderer:SetViewport(0, Viewport:new(scene, c))
    SubscribeToEvent("Update", "HandleUpdate")
end
function HandleUpdate(_, e)
    warm:Update(e["TimeStep"]:GetFloat(), dn)
    if noLights then for _, l in ipairs(warm.lamps) do l.light.enabled = false end end
    local fr = (warm.fr or 0) + 1; warm.fr = fr
    if fr == 20 then
        local on = 0
        for _, l in ipairs(warm.lamps) do
            if l.light.enabled and l.light.brightness > 0 then on = on + 1 end
            local p = l.node.worldPosition
            if (p - feet):Length() < 8 then
                print(("InnShadow: f100 lamp %s enabled=%s b=%.2f w=%.2f cast=%s range=%.1f dist=%.1f"):format(l.kind,
                    tostring(l.light.enabled), l.light.brightness, l.w, tostring(l.light.castShadows), l.light.range, (p - feet):Length()))
            end
        end
        print("InnShadow: f100 api=" .. tostring(graphics:GetApiName()) .. " lights on=" .. on .. " compute=" .. tostring(graphics:GetComputeShaderSupport())
            .. " clusterShadows=" .. tostring(renderer:GetClusterLocalShadowsEnabled())
            .. " maxLights=" .. renderer:GetClusterLocalShadowMaxLights() .. " maxFaces=" .. renderer:GetClusterLocalShadowMaxFaces())
    end
    if not warm.printed then
        warm.printed = true
        for _, l in ipairs(warm.lamps) do
            if l.light.castShadows then
                local p = l.node.worldPosition
                print(("InnShadow: casting %s at (%.1f,%.1f,%.1f) dist=%.1f"):format(l.kind, p.x, p.y, p.z, (p - feet):Length()))
            end
        end
    end
end
