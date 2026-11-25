-- 弓紫色面片特效 + 法器像素法阵的独立截图台（不是游戏入口，只给 UrhoXRuntime 直接运行）：
--   UrhoXRuntime ruins/tests/PurpleFxShot.lua -tapcode_dir=<项目根> -tool_mode -graphicssurfaceless ...
-- 第 1 轮：箭搭在弦上蓄力汇聚 → 拉满 → 离弦音爆环；第 2 轮：Q 贯穿箭飞出 40 米；
-- 第 3 轮：手印 / 地面范围圈 / 准星三种法阵 + 一次命中冲击（法阵撕开 + 蓝金冲击环）。
-- 截图写入当前工作目录 purplefx_<轮>_<帧>.png。
local SwordVfx = require("combat.SwordVfx")
local Sigil = require("ruins.TimeSigil")

---@type Scene
local scene_
---@type Node
local camNode_
---@type SwordVfx
local bow_
local sigils_
local frame = 0
local pending = nil ---@type string|nil
local DT = 1 / 60
local ROUND_FRAMES = { 48, 40, 50 }
local round, roundFrame = 0, 0

local function Look(pos, focus)
    camNode_.position = pos
    camNode_:LookAt(focus)
end

function Start()
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    local zone = scene_:CreateComponent("Zone") --[[@as Zone]]
    zone.boundingBox = BoundingBox(-300, 300)
    zone.ambientColor = Color(.35, .38, .45)
    zone.fogColor = Color(.42, .48, .58)
    zone.fogStart, zone.fogEnd = 60, 160
    local sun = scene_:CreateChild("Sun")
    sun.direction = Vector3(.4, -1, .6)
    local light = sun:CreateComponent("Light") --[[@as Light]]
    light.lightType = LIGHT_DIRECTIONAL
    light.brightness = 1.2
    local ground = scene_:CreateChild("Ground")
    ground.scale = Vector3(200, 1, 200)
    local gm = ground:CreateComponent("StaticModel") --[[@as StaticModel]]
    gm:SetModel(cache:GetResource("Model", "Models/Plane.mdl"))
    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    mat:SetShaderParameter("MatDiffColor", Variant(Color(.36, .40, .33, 1)))
    gm:SetMaterial(mat)
    camNode_ = scene_:CreateChild("Camera")
    local cam = camNode_:CreateComponent("Camera") --[[@as Camera]]
    cam.fov = 55
    cam.farClip = 300
    renderer:SetViewport(0, Viewport:new(scene_, cam))
    bow_ = SwordVfx.New(scene_, camNode_, SwordVfx.PURPLE)
    sigils_ = Sigil.New(scene_)
    SubscribeToEvent("Update", "HandleUpdate")
    print("PurpleFxShot: ready")
end

local function Snap(tag)
    pending = string.format("%d_%02d_%s", round, roundFrame, tag)
end

local function RoundBow()
    local nock, tip = Vector3(0, 1.4, -.35), Vector3(0, 1.4, .40)
    if roundFrame == 1 then Look(Vector3(1.9, 1.75, -.9), Vector3(0, 1.4, .6)) end
    if roundFrame <= 30 then
        bow_:Gather(nock, tip, math.min(1, roundFrame / 26), DT)
        if roundFrame == 26 then bow_:FullFlash(nock, tip) end
    end
    if roundFrame == 31 then bow_:Release(tip, Vector3(0, 0, 1), true) end
    if roundFrame == 10 or roundFrame == 20 or roundFrame == 27 or roundFrame == 32
        or roundFrame == 34 or roundFrame == 37 or roundFrame == 41 then Snap("bow") end
end

local boltPos = Vector3(0, 1.4, 0)
local function RoundBolt()
    local dir = Vector3(0, -.02, 1):Normalized()
    if roundFrame == 1 then
        Look(Vector3(5.5, 3.2, -4.0), Vector3(0, 1.2, 9))
        boltPos = Vector3(30, 1.4, 0)
        Look(Vector3(35.5, 3.2, -4.0), Vector3(30, 1.2, 9))
        bow_:Release(boltPos, dir, true)
        bow_:Begin("thrust", dir)
        bow_:ThrustSample(boltPos)
    elseif roundFrame <= 26 then
        boltPos = boltPos + dir * (96 * DT)
        bow_:ThrustSample(boltPos)
    elseif roundFrame == 27 then
        bow_:End()
    end
    if roundFrame % 3 == 0 then Snap("bolt") end
end

local function RoundSigil()
    local base = Vector3(-30, 0, 0)
    if roundFrame == 1 then
        Look(base + Vector3(0, 4.2, -5.5), base + Vector3(0, .8, 1.2))
        -- 地面范围圈
        local r = sigils_.range
        r.node.enabled = true
        r.node.worldPosition = base + Vector3(-2.2, .08, 1.5)
        r.node.worldRotation = Quaternion(Vector3.FORWARD, Vector3.UP)
        r.node.scale = Vector3(1.8, 1.8, 1.8)
        -- 手印（朝镜头）
        local h = sigils_.hand
        h.node.enabled = true
        h.node.worldPosition = base + Vector3(0, 1.5, 0)
        h.node.worldRotation = camNode_.worldRotation
        h.node.scale = Vector3(.8, .8, .8)
        -- 准星
        local t = sigils_.target
        t.node.enabled = true
        t.node.worldPosition = base + Vector3(2.2, 1.5, 0)
        t.node.worldRotation = camNode_.worldRotation
        t.node.scale = Vector3(.65, .65, .65)
        sigils_:Pulse(base + Vector3(2.0, 0, 2.5), Vector3.UP, Color(1, .3, .24, 1), 2.0)
    end
    sigils_.age = sigils_.age + DT
    for _, s in ipairs({ sigils_.range, sigils_.hand, sigils_.target }) do
        s.mat:SetShaderParameter("spin", Variant(sigils_.age))
        s.mat:SetShaderParameter("fade", Variant(1.0))
        s.mat:SetShaderParameter("progress", Variant(1.0))
    end
    for _, p in ipairs(sigils_.impacts) do
        if p.age then
            p.age = p.age + DT
            local t = p.age / .70
            if t >= 1 then p.age = nil; p.node.enabled = false
            else
                p.node.enabled = true
                p.node.worldPosition = p.pos
                p.node.worldRotation = p.rot
                local r = p.radius * (.80 + .25 * (1 - (1 - t) ^ 3))
                p.node.scale = Vector3(r, r, r)
                p.mat:SetShaderParameter("fade", Variant(1 - math.max(0, (t - .4) / .6)))
                p.mat:SetShaderParameter("spin", Variant(sigils_.age * 3))
            end
        end
    end
    sigils_.vfx:Update(DT)
    if roundFrame == 2 or roundFrame == 5 or roundFrame == 9 or roundFrame == 14 or roundFrame == 20
        or roundFrame == 28 or roundFrame == 36 then Snap("sigil") end
end

---@param eventType string
---@param eventData VariantMap
function HandleUpdate(eventType, eventData)
    frame = frame + 1
    if pending then
        local image = Image()
        if graphics:TakeScreenShot(image) then image:SavePNG("purplefx_" .. pending .. ".png") end
        pending = nil
    end
    if frame < 20 then return end
    if roundFrame == 0 then
        round = round + 1
        if round > #ROUND_FRAMES then
            engine:Exit()
            return
        end
    end
    roundFrame = roundFrame + 1
    if round == 1 then RoundBow() elseif round == 2 then RoundBolt() else RoundSigil() end
    if round ~= 3 then bow_:Update(DT) end
    if pending then
        print(string.format("PurpleFxShot: round %d frame %d items=%d wake=%d vertices=%d",
            round, roundFrame, #bow_.items, bow_:Count("wake"), bow_.vertices))
    end
    if roundFrame >= ROUND_FRAMES[round] then roundFrame = 0 end
end
