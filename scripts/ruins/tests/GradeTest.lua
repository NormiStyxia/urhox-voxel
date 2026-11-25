-- 只由 -validate-test 加载：调色方案对比。固定机位、固定时刻，逐个方案截图并读回
-- 画面中心的平均饱和度/亮度。-grade-view=gate|home|court 选机位，-ta-out= 指定文件名前缀。
local V = _G["V"]
local game, zone
local out, view = "grade_", "gate"
for _, a in ipairs(GetArguments()) do
    local o = a:match("^%-ta%-out=(.+)$"); if o then out = o end
    local g = a:match("^%-grade%-view=(.+)$"); if g then view = g end
end
local VIEWS = {
    gate = { hour = 12, pos = Vector3(4, 8.3, -74), look = Vector3(0, 7.1, -40) },
    court = { hour = 11, pos = Vector3(30, 18, -40), look = Vector3(0, 4, 0) },
    home = { hour = 13, pos = Vector3(735, 20, -30), look = Vector3(720, 7, 2) },
}
local cam = VIEWS[view] or VIEWS.gate

local function V4(x, y, z) return Variant(Vector4(x, y or x, z or x, 1)) end
local GRADE_KEYS = { "Color Saturation", "Color Contrast", "Color Gamma", "Color Gain", "Color Offset",
    "Color Saturation Shadows", "Color Gain Shadows", "Color Offset Shadows", "Color Gain Highlights", "Color Saturation Highlights" }
---@type table<string, Variant>
local saved = {}
local savedBloomI, savedBloomT, savedBias = 0.0, 0.0, 0.0
local function Reset()
    for k, v in pairs(saved) do zone:SetAttribute(k, v) end
    zone.bloomUEIntensity, zone.bloomUEThreshold = savedBloomI, savedBloomT
    zone.autoExposureBias = savedBias
end
local function Apply(g)
    Reset()
    for k, v in pairs(g) do
        if k == "bloom" then zone.bloomUEIntensity, zone.bloomUEThreshold = v[1], v[2]
        elseif k == "bias" then zone.autoExposureBias = v
        else zone:SetAttribute(k, v) end
    end
end
local variants = {
    { name = "final", g = {} },
}
local index, wait = 0, 40

local function Stats(image)
    local w, h = image.width, image.height
    local sum, lum, n = 0, 0, 0
    for y = math.floor(h * 0.15), math.floor(h * 0.85), 8 do
        for x = math.floor(w * 0.1), math.floor(w * 0.9), 8 do
            local c = image:GetPixel(x, y)
            local mx, mn = math.max(c.r, c.g, c.b), math.min(c.r, c.g, c.b)
            sum = sum + (mx > 0 and (mx - mn) / mx or 0)
            lum = lum + (c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722)
            n = n + 1
        end
    end
    return sum / n, lum / n
end

function Grade_PostUpdate(eventType, eventData)
    Ruins_HandlePostUpdate(eventType, eventData)
    local cn = game.nomiCtl:CameraNode()
    cn.worldPosition = cam.pos
    cn:LookAt(cam.look, Vector3.UP)
    wait = wait - 1
    if wait > 0 then return end
    local v = variants[index]
    if v then
        local image = Image()
        if graphics:TakeScreenShot(image) then
            local sat, lum = Stats(image)
            print(string.format("GradeTest: %s %-10s saturation=%.3f luminance=%.3f", view, v.name, sat, lum))
            image:SavePNG(out .. view .. "_" .. v.name .. ".png")
        end
    end
    index = index + 1
    v = variants[index]
    if not v then return end
    Apply(v.g)
    wait = 6
end

V.atFrame(4, function()
    game = _G["RUINS"]
    local Settings = require("ruins.GameSettings")
    Settings.Set("quality", "high")
    Settings.Set("volumetric", false)
    if view == "home" then
        local Home = require("ruins.HomeIsland")
        local job = Home.BeginBuild(game.world, game.scene, game.dayNight)
        for _ = 1, 100000 do local done, err = job:Step(); if done or err then break end end
        require("ruins.RuinsTerrain").home = Home
        game.region = "home"
        game.nomiCtl.cc:Teleport(Vector3(725, 6.2, -12))
    end
    game.dayNight.lockHour = cam.hour
    game.dayNight:SetHour(cam.hour)
    game.nomiCtl.node:SetDeepEnabled(false)
    zone = game.dayNight.zone
    for _, k in ipairs(GRADE_KEYS) do saved[k] = zone:GetAttribute(k) end
    savedBloomI, savedBloomT, savedBias = zone.bloomUEIntensity, zone.bloomUEThreshold, zone.autoExposureBias
    local UI = require("urhox-libs/UI")
    local root = UI.GetRoot and UI.GetRoot()
    if root and root.SetVisible then root:SetVisible(false) end
    SubscribeToEvent("PostUpdate", "Grade_PostUpdate")
end)
