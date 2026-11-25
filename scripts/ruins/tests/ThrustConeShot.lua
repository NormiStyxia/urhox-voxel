-- 突刺破风锥的独立截图台（不是游戏入口，只给 UrhoXRuntime 直接运行）：
--   UrhoXRuntime ruins/tests/ThrustConeShot.lua -tapcode_dir=<项目根> -tool_mode -graphicssurfaceless ...
-- 完整遗迹场景在软件渲染下加载太慢，这里只放地面、代表角色的方块、真实的 SwordVfx 与命中粒子，
-- 按 sword_heavy_release 的节奏（.08 起步、.30 停下，半 outQuad 位移 5 米）推动剑尖，
-- 依次从侧面 / 斜后 / 正面放三次，最后一次撞上木桩。截图写入当前工作目录 thrustcone_<轮>_<帧>.png。
local SwordVfx = require("combat.SwordVfx")
local ImpactFX = require("combat.WeaponImpactFX")

---@type Scene
local scene_
---@type Node
local camNode_
---@type SwordVfx
local fx_
---@type Node
local body_
local frame = 0
local pending = nil ---@type string|nil
local DT = 1 / 60
local CLIP = { start = .08, stop = .30, distance = 5.0, hitOn = .10, hitOff = .30, dur = .70 }
-- 每轮：相机偏航（相对 +Z 突进方向）、俯仰、距离；是否有木桩
local ROUNDS = {
    { yaw = 90, pitch = 8, dist = 9.0 },
    { yaw = 155, pitch = 14, dist = 7.5 },
    { yaw = -15, pitch = 8, dist = 10.0 },
    { yaw = 75, pitch = 10, dist = 8.5, dummy = true },
}
local ROUND_FRAMES = 60
local round, roundFrame = 0, 0
local x0 = 0.0
---@type Node|nil
local dummy_
local hitDone = false

local function Travel(t)
    if t <= CLIP.start then return 0 end
    local u = math.min(1, (t - CLIP.start) / (CLIP.stop - CLIP.start))
    return CLIP.distance * u * (1.5 - .5 * u)
end

function Start()
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    local zone = scene_:CreateComponent("Zone") --[[@as Zone]]
    zone.boundingBox = BoundingBox(-200, 200)
    zone.ambientColor = Color(.35, .38, .45)
    zone.fogColor = Color(.42, .48, .58)
    zone.fogStart, zone.fogEnd = 40, 120
    local sun = scene_:CreateChild("Sun")
    sun.direction = Vector3(.4, -1, .6)
    local light = sun:CreateComponent("Light") --[[@as Light]]
    light.lightType = LIGHT_DIRECTIONAL
    light.brightness = 1.2
    local ground = scene_:CreateChild("Ground")
    ground.scale = Vector3(60, 1, 60)
    local gm = ground:CreateComponent("StaticModel") --[[@as StaticModel]]
    gm:SetModel(cache:GetResource("Model", "Models/Plane.mdl"))
    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    mat:SetShaderParameter("MatDiffColor", Variant(Color(.36, .40, .33, 1)))
    gm:SetMaterial(mat)
    body_ = scene_:CreateChild("Body")
    body_.scale = Vector3(.5, 1.6, .35)
    local bm = body_:CreateComponent("StaticModel") --[[@as StaticModel]]
    bm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    local bmat = Material:new()
    bmat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    bmat:SetShaderParameter("MatDiffColor", Variant(Color(.75, .55, .45, 1)))
    bm:SetMaterial(bmat)
    camNode_ = scene_:CreateChild("Camera")
    local cam = camNode_:CreateComponent("Camera") --[[@as Camera]]
    cam.fov = 55
    renderer:SetViewport(0, Viewport:new(scene_, cam))
    fx_ = SwordVfx.New(scene_, camNode_)
    SubscribeToEvent("Update", "HandleUpdate")
    print("ThrustConeShot: ready")
end

local function PlaceCamera(r, bodyZ)
    local yaw, pitch = math.rad(r.yaw), math.rad(r.pitch)
    local focus = Vector3(x0, 1.1, bodyZ + 2.2)
    local back = Vector3(math.sin(yaw) * math.cos(pitch), math.sin(pitch), math.cos(yaw) * math.cos(pitch))
    camNode_.position = focus + back * r.dist
    camNode_:LookAt(focus)
end

---@param eventType string
---@param eventData VariantMap
function HandleUpdate(eventType, eventData)
    frame = frame + 1
    if pending then
        local image = Image()
        if graphics:TakeScreenShot(image) then image:SavePNG("thrustcone_" .. pending .. ".png") end
        pending = nil
    end
    if frame < 20 then return end
    if roundFrame == 0 then
        round = round + 1
        if round > #ROUNDS then
            if frame == 20 + #ROUNDS * ROUND_FRAMES + 30 then engine:Exit() end
            return
        end
        x0 = (round - 1) * 9.0
        hitDone = false
        if ROUNDS[round].dummy then
            dummy_ = scene_:CreateChild("Dummy")
            dummy_.position = Vector3(x0, .9, 4.5)
            dummy_.scale = Vector3(.75, 1.8, .5)
            local m = dummy_:CreateComponent("StaticModel") --[[@as StaticModel]]
            m:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
            local dm = Material:new()
            dm:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
            dm:SetShaderParameter("MatDiffColor", Variant(Color(.45, .27, .12, 1)))
            m:SetMaterial(dm)
        end
    end
    roundFrame = roundFrame + 1
    local r = ROUNDS[round]
    local t = (roundFrame - 1) * DT
    -- 有木桩时停在它前方 1 米：全程按比例缩短
    local scale = r.dummy and (4.5 - 1.0) / CLIP.distance or 1
    local z = Travel(t) * scale
    body_.position = Vector3(x0 + .2, .8, z)
    if roundFrame == 1 then PlaceCamera(r, 0) end
    -- 剑平举在胸前偏右，剑尖朝前
    local root = Vector3(x0 + .16, 1.28, z + .30)
    local tip = Vector3(x0 + .16, 1.28, z + 1.25)
    if t >= .06 and t < .06 + DT then
        fx_:ChargeBurst(root, tip)
    end
    if t >= CLIP.hitOn and t < CLIP.hitOn + DT then
        ImpactFX.Play(scene_, "thrustDust", Vector3(x0, 0, z - .25), Vector3.UP)
    end
    if t >= CLIP.hitOn and t < CLIP.hitOn + DT then fx_:Begin("thrust", Vector3(0, 0, 1)) end
    if t >= CLIP.hitOff and t < CLIP.hitOff + DT then
        -- 与 WeaponRig:ThrustCrash 相同：几何撞击 + 粒子；地面上加贴地冲击波
        fx_:Crash(0)
        local th = fx_.thrust
        ImpactFX.Play(scene_, "thrustCrash", Vector3(th.hx, th.hy, th.hz), Vector3(0, 0, 1))
        ImpactFX.Play(scene_, "thrustQuake", Vector3(x0, 0, z + .6), Vector3.UP)
        fx_:End()
    end
    -- 与 WeaponRig:UpdateThrustEmbers 相同：每 .03 秒从头部外缘向后甩一簇碎火
    local th = fx_.thrust
    if th.live and th.has and roundFrame % 2 == 0 then
        local a = roundFrame * 2.4
        local c, sn = math.cos(a), math.sin(a)
        local at = Vector3(th.hx + c * .85, th.hy + sn * .85, th.hz - .5)
        ImpactFX.Play(scene_, "thrustEmbers", at, Vector3(c * .6, sn * .6, -1))
    end
    if r.dummy and not hitDone and t >= .27 then
        hitDone = true
        local at = Vector3(x0 + .1, 1.25, 4.5 - .3)
        fx_:Contact(at, true, Vector3(0, 0, 1))
        ImpactFX.Play(scene_, "swordThrust", at, Vector3(0, 0, 1))
    end
    fx_:Sample(root, tip)
    fx_:Update(DT)
    if roundFrame % 3 == 0 or (roundFrame >= 6 and roundFrame <= 30 and roundFrame % 2 == 0) then
        pending = string.format("%d_%02d", round, roundFrame)
        print(string.format("ThrustConeShot: round %d frame %d t=%.3f z=%.2f wake=%d head=%s items=%d vertices=%d",
            round, roundFrame, t, z, fx_:Count("wake"), tostring(fx_:HeadAlive()), #fx_.items, fx_.vertices))
    end
    if roundFrame >= ROUND_FRAMES then
        roundFrame = 0
        if dummy_ then dummy_:Remove(); dummy_ = nil end
    end
end
