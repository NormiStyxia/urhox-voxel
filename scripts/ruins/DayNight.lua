-- ====================================================================
-- DayNight.lua — 昼夜 / 晨昏循环
--
-- ProceduralSky 画天空与太阳，SkyLightCapture 把天空实时捕获成环境光（漫反射 SH + 反射），
-- 本模块按"游戏时刻"驱动：太阳方向、太阳色温与亮度、天空四色、雾色（= 地平线色，无接缝）、
-- 体积雾散射色。夜里同一盏方向光转成冷色月光（低亮度、仍投影）。
--
-- 时间流速：白天 1 游戏小时 ≈ 120 秒；夜里 3 倍速（不让玩家在黑夜里待太久）。
-- 开发调试面板可快进（×30）。M.SetHour(h) 直接跳到某个时刻（测试 / 截图）。
-- ====================================================================

local logOK,DebugLog = pcall(require,"ruins.DebugLog")
if not logOK then DebugLog=nil end

---@class DayNight
---@field zone Zone
---@field sun Light
---@field sunNode Node
---@field sky ProceduralSky
---@field iblSky ProceduralSky|nil 只进环境光捕获的天空（IBL_VIEW 位）
---@field capture SkyLightCapture
---@field hour number
---@field speed number
---@field fast boolean
---@field lockHour number|nil 非 nil 时时间固定在该时刻（调试面板「固定白天」）
---@field lastCapturedHour number|nil
---@field elev number|nil
---@field day number|nil
---@field dusk number|nil
---@field nightK number|nil
---@field captureElapsed number
---@field capturePending boolean
---@field nightMoon number
---@field innAmbient boolean
---@field outsideShadowBias BiasParameters|nil
---@field outsideShadowSoftness number|nil
---@field baseAmbient Color
---@field nightIBL number
---@field contactAO RuinsContactAO|nil
---@field lightDir Vector3|nil 方向光当前实际朝向（按小台阶转动，见 Apply）
local M = {}
M.__index = M

local function Clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function SmoothStep(e0, e1, x)
    local t = Clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
end

-- sRGB 调色（拾色器里取的值）
local TOP_DAY, TOP_DUSK, TOP_NIGHT = Color(0.24, 0.44, 0.82), Color(0.30, 0.34, 0.62), Color(0.12, 0.17, 0.30)
local HOR_DAY, HOR_DUSK, HOR_NIGHT = Color(0.70, 0.80, 0.93), Color(1.00, 0.56, 0.30), Color(0.26, 0.32, 0.44)
-- 空岛下方仍是天空：低饱和蓝灰，底色亮度不高于旧土色，避免岩底被 IBL 照蓝。
local GND_DAY, GND_NIGHT = Color(0.30, 0.35, 0.42), Color(0.13, 0.17, 0.24)
local SUN_DAY, SUN_GOLD, SUN_RED = Color(1.0, 0.95, 0.86), Color(1.0, 0.72, 0.42), Color(1.0, 0.42, 0.22)
-- 银蓝月光：保留冷色倾向，但不把白石整片染成饱和蓝。
local MOON = Color(0.76, 0.82, 0.97)
-- 环境光专用天空（主相机看不到）：上半球比可见天空低饱和，下半球是岛面反弹光。
-- 空岛上大部分受光面的"下方"是被照亮的草地与石面，而不是远处的天底；
-- 用可见天空的蓝灰天底做漫反射会让墙脚、拱底、阴影面整体发蓝。
local IBL_DESAT_DAY, IBL_DESAT_NIGHT = 0.28, 0.30 -- 白天天光保留更多天蓝，背光面通透一点
local BOUNCE_DAY, BOUNCE_DUSK, BOUNCE_NIGHT = Color(0.44, 0.43, 0.34), Color(0.50, 0.38, 0.27), Color(0.12, 0.13, 0.16)
-- 方向光每转过约 0.08°（单位向量弦长 0.0014）才更新一次：常速约 0.6 秒一次，
-- 10m 高的投影物影子端点每次移动约 1.5cm。
-- 神木夜：暗部是看得清木纹的蓝灰（不死黑），暖色交给灯笼。
local INN_NIGHT_AMBIENT = Color(.095, .105, .128)
-- 银灰月光保留叶冠的冷边，把夜景的主要亮部留给灯笼。
local INN_MOON = Color(0.80, 0.86, 0.96)
local INN_MOON_BRIGHTNESS = 0.8
-- 神木夜空（参考望舒客栈实拍：天空是明亮饱和的月夜蓝，不是深藏青）。
-- 可见天空与环境光捕获天空同时换色，叶子、木构、地面被同一层月夜环境光托住。
local INN_TOP_NIGHT, INN_HOR_NIGHT = Color(0.07, 0.20, 0.42), Color(0.18, 0.30, 0.48)
-- 照明用的环境光只带轻微冷调（高饱和蓝会把木构整体染蓝）；下半球是被灯笼照亮的暖色反弹。
local INN_IBL_TOP, INN_IBL_HOR, INN_IBL_BOUNCE = Color(0.21, 0.26, 0.36), Color(0.20, 0.23, 0.29), Color(0.21, 0.15, 0.10)
local LIGHT_TICK = math.rad(0.08)
M.IBL_VIEW = 0x04000000 -- 与家园水面 0x10000000、镜像 0x08000000 互不重叠

---@param c Color
---@param k number
local function Desaturate(c, k)
    local l = c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
    return Color(c.r + (l - c.r) * k, c.g + (l - c.g) * k, c.b + (l - c.b) * k)
end

---@param o table { scene, zone, zoneNode, sun(Light), sunNode, hour }
---@return DayNight
function M.New(o)
    local self = setmetatable({}, M) --[[@as DayNight]]
    self.zone = o.zone
    self.baseAmbient = o.zone.ambientColor
    self.innAmbient = false
    self.sun = o.sun
    self.sunNode = o.sunNode
    self.hour = o.hour or 12.0
    self.speed = 1.0 / 120.0 -- 游戏小时 / 秒
    self.fast = false
    self.captureElapsed, self.capturePending = 0, true
    self.nightMoon,self.nightIBL=0.82,1.08
    self.contactAO=nil
    -- 直射光逐帧移动；环境光捕获独立节流，不能让阴影跟着捕获间隔跳动。
    self.capture = o.zoneNode:CreateComponent("SkyLightCapture")
    self.capture.updateMode = SKY_CAPTURE_MANUAL
    self.capture.resolution = 64
    self.capture.timeSliced = true
    self.capture.minCaptureInterval = 0.5
    if self.capture.supported then
        self.zone.envTextureDiffIntensity = 0.68
        self.zone.envTextureSpecIntensity = 0.38
    else
        if DebugLog and DebugLog.enabled then DebugLog.Log("SkyFx","SkyLightCapture not supported; keeping preset ambient") end
    end
    local skyNode = o.scene:CreateChild("Sky")
    self.sky = skyNode:CreateComponent("ProceduralSky")
    self.sky.sunLight = self.sun
    self.sky.skyCurve = 0.18
    self.sky.groundCurve = 0.28 -- 扩宽地平线到天底的渐变，裂隙中不再像平涂的沟底
    self.sky.sunDiskSize = 1.6
    self.sky.sunCurve = 0.08
    -- 第二个 ProceduralSky 只进环境光捕获。主相机与水面镜像相机不含 IBL_VIEW 位，
    -- 捕获只看这一位，所以画面里的天空保持原样，只改漫反射/反射的来源。
    self.sky.skybox.viewMask = self.sky.skybox.viewMask & ~M.IBL_VIEW
    local iblNode = o.scene:CreateChild("SkyIBL")
    self.iblSky = iblNode:CreateComponent("ProceduralSky")
    self.iblSky.skybox.viewMask = M.IBL_VIEW
    self.iblSky.sunLight = self.sun
    self.iblSky.skyCurve = 0.18
    self.iblSky.groundCurve = 0.12 -- 地平线以下很快过渡到反弹色
    self.iblSky.sunDiskSize = 1.6
    self.iblSky.sunCurve = 0.08
    self.capture.viewMask = M.IBL_VIEW
    self:Apply()
    if DebugLog and DebugLog.enabled then
        DebugLog.Log("SkyFx","DayNight ready hour=%.1f capture=%s (manual,64px,time-sliced)",self.hour,tostring(self.capture.supported))
    end
    return self
end

-- Apply on arrival as well as during the time cycle (the clock may be locked).
function M:SetInnAmbient(active)
    if self.innAmbient == active then return end
    self.innAmbient = active
    if active then
        local bias = self.sun and self.sun.shadowBias
        if bias then
            self.outsideShadowBias = BiasParameters(bias.constantBias, bias.slopeScaledBias, bias.normalOffset)
            self.outsideShadowSoftness = renderer and renderer.shadowSoftness
            if rawget(_G, "BiasParameters") then
                self.sun.shadowBias = BiasParameters(0.00015, 0.35)
            end
            if renderer and self.outsideShadowSoftness then
                renderer.shadowSoftness = self.outsideShadowSoftness * 1.5
            end
        end
    else
        if self.outsideShadowBias and self.sun then self.sun.shadowBias = self.outsideShadowBias end
        if self.outsideShadowSoftness and renderer then renderer.shadowSoftness = self.outsideShadowSoftness end
        self.outsideShadowBias, self.outsideShadowSoftness = nil, nil
    end
    self.lightDir = nil -- 月光朝向随区域切换，立即对齐
    self.zone.ambientColor = active and self.baseAmbient:Lerp(INN_NIGHT_AMBIENT, self.nightK) or self.baseAmbient
    self:Apply()
    self.capturePending = true -- 天空配色随区域切换，环境光重新捕获
end

function M:SetHour(h)
    self.hour = h % 24
    self.lightDir = nil -- a jump in time snaps the light straight to the new hour
    self:Apply()
    self.capturePending = true
end

-- 当前时段名（HUD 用）
function M:PhaseName()
    local h = self.hour
    if h >= 5.0 and h < 7.0 then return "黎明" end
    if h >= 7.0 and h < 16.5 then return "白昼" end
    if h >= 16.5 and h < 19.2 then return "黄昏" end
    return "夜晚"
end

function M:ClockText()
    local h = self.hour
    return string.format("%s %02d:%02d", self:PhaseName(), math.floor(h), math.floor((h % 1) * 60))
end

function M:Update(dt)
    self.captureElapsed = self.captureElapsed + math.max(0, dt)
    if self.lockHour ~= nil then
        if math.abs(self.hour - self.lockHour) > 1e-4 then self:SetHour(self.lockHour) end
    else
        local h = self.hour
        local night = (h < 5.2 or h > 19.6)
        local rate = self.speed * (night and 3.0 or 1.0) * (self.fast and 30.0 or 1.0)
        self.hour = (h + dt * rate) % 24
        if self.hour ~= h then self:Apply() end
    end
    -- 捕获昂贵，太阳方向并不昂贵：常速仍约每 6 秒捕获，快进最多每 0.5 秒一次。
    -- 24 点跨日按环形距离判断；正在捕获时不排队，完成后只取最新天空。
    local distance = math.abs(self.hour - (self.lastCapturedHour or self.hour))
    distance = math.min(distance, 24 - distance)
    local capture = self.capture
    if capture.supported and not capture.capturing
        and (self.capturePending or distance >= 0.05)
        and (self.lastCapturedHour == nil or self.captureElapsed >= capture.minCaptureInterval) then
        capture:RequestCapture()
        self.captureElapsed, self.capturePending = 0, false
        self.lastCapturedHour = self.hour
    end
end

function M:Apply()
    local h = self.hour
    -- 太阳：6 点东升（+X），12 点最高（偏南，柱廊投影落在龙庭里），18 点西落
    local ang = (h - 6.0) / 12.0 * math.pi
    local elev = math.sin(ang)                -- -1..1
    local sunDir = Vector3(-math.cos(ang), -math.max(-1, elev) * 0.85, 0.45):Normalized()
    local day = SmoothStep(-0.08, 0.30, elev)
    local dusk = math.exp(-((elev - 0.04) / 0.16) ^ 2)
    local nightK = 1.0 - SmoothStep(-0.22, -0.04, elev)
    self.elev, self.day, self.dusk, self.nightK = elev, day, dusk, nightK

    local inn = self.innAmbient
    local horNight = inn and INN_HOR_NIGHT or HOR_NIGHT
    local horizon = horNight:Lerp(HOR_DAY, day):Lerp(HOR_DUSK, dusk * 0.85)
    local sky = self.sky
    sky.skyTopColor = (inn and INN_TOP_NIGHT or TOP_NIGHT):Lerp(TOP_DAY, day):Lerp(TOP_DUSK, dusk * 0.4)
    sky.skyHorizonColor = horizon
    sky.groundHorizonColor = horizon
    sky.groundBottomColor = GND_NIGHT:Lerp(GND_DAY, day)
    sky.sunEnergy = 1.0 * (1 - nightK) + 0.15 * nightK
    local ibl = self.iblSky
    if ibl then
        local desat = IBL_DESAT_NIGHT + (IBL_DESAT_DAY - IBL_DESAT_NIGHT) * day
        local bounce = BOUNCE_NIGHT:Lerp(BOUNCE_DAY, day):Lerp(BOUNCE_DUSK, dusk * 0.6)
        local iblHorizon = Desaturate(horizon, desat * 0.6)
        ibl.skyTopColor = Desaturate(sky.skyTopColor, desat)
        ibl.skyHorizonColor = iblHorizon
        ibl.groundHorizonColor = iblHorizon:Lerp(bounce, 0.55)
        ibl.groundBottomColor = bounce
        if inn then
            -- 夜里环境光改用月夜蓝（不降饱和），暗部是通透的蓝而不是灰黑。
            ibl.skyTopColor = ibl.skyTopColor:Lerp(INN_IBL_TOP, nightK)
            ibl.skyHorizonColor = ibl.skyHorizonColor:Lerp(INN_IBL_HOR, nightK)
            ibl.groundHorizonColor = ibl.groundHorizonColor:Lerp(INN_IBL_HOR:Lerp(INN_IBL_BOUNCE, 0.5), nightK)
            ibl.groundBottomColor = ibl.groundBottomColor:Lerp(INN_IBL_BOUNCE, nightK)
        end
        ibl.sunEnergy = sky.sunEnergy
    end

    local sun = self.sun
    local m = (h + 12.0 - 6.0) / 12.0 * math.pi
    -- 神木的入口与主视角都在岛南侧朝北看：月亮放到西南斜后方，正面受冷光、檐口和树冠留月光边。
    -- 其余岛沿用北侧月光（各自机位已按此调过）。
    local moonDir=self.innAmbient and Vector3(0.55,-0.72,0.42):Normalized()
        or Vector3(-math.cos(m)*0.7,-0.75,-0.45):Normalized()
    -- One continuous dusk handover: no colour/direction jump at elev=-.06.
    -- Every turn of the light re-rasterises the shadow map on a rotated texel grid,
    -- so a sun creeping a few thousandths of a degree per frame makes every shadow
    -- edge on the ground crawl and flicker (worst under the house's eaves and frames).
    -- The light therefore turns in small ticks (~1 shadow texel for a 10 m caster)
    -- and stays exactly still in between; colours and brightness stay continuous.
    local lightDir=sunDir:Lerp(moonDir,nightK):Normalized()
    if self.lightDir==nil or (lightDir-self.lightDir):Length()>=LIGHT_TICK then
        self.lightDir=lightDir
        self.sunNode.direction=lightDir
    end
    local warm=SUN_RED:Lerp(SUN_GOLD,SmoothStep(-0.02,0.18,elev)):Lerp(SUN_DAY,SmoothStep(0.18,0.55,elev))
    sun.color=warm:Lerp(self.innAmbient and INN_MOON or MOON,nightK)
    -- True solar direction/tint for sky clouds; the light node turns into the moon at night.
    self.sunToward=Vector3(-sunDir.x,-sunDir.y,-sunDir.z)
    self.sunWarm=warm
    local moonLevel=self.innAmbient and INN_MOON_BRIGHTNESS or self.nightMoon
    sun.brightness=(2.04*SmoothStep(-0.06,0.16,elev)+0.16)*(1-nightK)+moonLevel*nightK
    -- Captured sky is linear radiance, not an additive flat ambient colour.
    -- Lift the night hemisphere and its diffuse IBL together; leave day intact.
    if self.capture.supported then
        -- 神木夜：天空捕获的漫反射再抬一档，暗部木构有冷色天光托底（通透而不是死黑）。
        local nightIBL = self.innAmbient and self.nightIBL * 1.35 or self.nightIBL
        self.zone.envTextureDiffIntensity=0.68+(nightIBL-0.68)*nightK
        self.zone.envTextureSpecIntensity=0.38+0.06*nightK
    end
    if self.contactAO then self.contactAO:Apply(day) end
    -- 雾：颜色跟地平线；夜里雾更近一点，压住远山
    local zone = self.zone
    if self.innAmbient then zone.ambientColor = self.baseAmbient:Lerp(INN_NIGHT_AMBIENT, nightK) end
    zone.fogColor = horizon
    zone.depthFogStart = 80 + day * 20
    zone.depthFogEnd = 240 + day * 60
    if zone.volumetricFogEnabled then
        sun.volumetricFogIntensity = 1.1 + day * 0.6
        zone.volumetricFogScatteringColor = Color(1, 1, 1):Lerp(Color(1.0, 0.72, 0.5), dusk * 0.7):Lerp(MOON, nightK * 0.8)
    end
end

return M
