-- 大气预算与基础光照。统一设置存在时，阴影/Bloom只由SceneQuality热更新。
local Platform = require("urhox-libs.Platform.PlatformUtils")
local M = {}
M.DEFAULT = "high" -- 无GameSettings时的默认；Web仍禁止真实体积雾。
M.FEATURES = {clouds=true,lowClouds=true,cloudShadow=true,shafts=true,motes=true,volumetric=true,bloom=true}
M.PROFILES = {
    high={quality="high",cloudsEnabled=true,cloudCount=24,lightShafts=8,motes=80,volumetric="full",shadowOn=true,shadowCascades=3,shadowDistance=110,shadowMapSize=2048,shadowPCFSamples=4,bloom=true,postFx="full"},
    medium={quality="medium",cloudsEnabled=true,cloudCount=12,lightShafts=3,motes=28,volumetric="lite",shadowOn=true,shadowCascades=2,shadowDistance=65,shadowMapSize=1024,shadowPCFSamples=2,bloom=false,postFx="lite"},
    low={quality="low",cloudsEnabled=false,cloudCount=0,lightShafts=0,motes=0,volumetric="off",shadowOn=false,shadowCascades=0,shadowDistance=0,shadowMapSize=512,shadowPCFSamples=1,bloom=false,postFx="off"},
}
M.PROFILES.off = M.PROFILES.low

-- Keep a square split footprint independent of the visible caster bounds.
-- A moving sun otherwise changes the fitted width and height independently.
function M.ApplyShadowFocus(sun)
    if not sun or not FocusParameters then return end
    sun.shadowFocus = FocusParameters(false, false, false, 0.75, 3.0)
end

function M.Default()
    return M.PROFILES[M.DEFAULT] and M.DEFAULT or "high"
end

---@param zone Zone
---@param sun Light
function M.ApplyVolume(zone,sun,mode,enabled)
    local constrained = Platform.IsWebPlatform() or Platform.IsMobilePlatform()
    local realFog = enabled and mode~="off" and not constrained and graphics:GetComputeShaderSupport()
    zone.volumetricFogEnabled = realFog
    renderer:SetVolumetricFogFroxelEnabled(realFog)
    if realFog then
        -- 只用 LOW froxel：16px × 64，high 是场景档名，不等于引擎 HIGH 体积档。
        renderer:SetVolumetricFogQuality(VOLUMETRIC_FOG_QUALITY_LOW)
        zone.volumetricFogDensity = mode=="lite" and 0.0015 or 0.0025
        zone.volumetricFogHeight = 3
        zone.volumetricFogHeightFalloff = 0.025
        zone.volumetricFogViewDistance = mode=="lite" and 60 or 90
        zone.volumetricFogPhaseG = 0.45
        zone.volumetricFogStartDistance = 3
        zone.volumetricFogMaxOpacity = 0.35
        zone.skyLightVolumetricScatteringIntensity = 0.25
        sun.volumetricFogShadows = true
    end
    sun.affectVolumetricFog = realFog
    return realFog
end

---@param zone Zone
---@param sun Light
function M.ConfigureScene(zone,sun)
    sun.useTemperature = false -- DayNight 自己给 RGB 色温，避免预设叠加温度。
    -- 降低全画面泛白；保留 Bloom 合成 pass 中的 tonemap 与固定曝光。
    zone.tonemapMode = TONEMAP_MODE_ACES
    zone.bloomMode = BLOOM_MODE_UE
    -- 柔光：阈值 1.0 让阳光下的白石、云顶、水面高光都带一圈淡光晕；
    -- 后三级（大半径）加重一点，光晕更宽更柔，不是贴边的硬亮边。
    zone.bloomUEThreshold,zone.bloomThreshold = 1.0,1.0
    zone.bloomUEIntensity = 0.50
    zone.bloomWeight = 0.16
    zone:SetBloomUETint(4, Color(0.090, 0.088, 0.080))
    zone:SetBloomUETint(5, Color(0.090, 0.088, 0.080))
    zone:SetBloomUETint(6, Color(0.075, 0.074, 0.070))
    zone.autoExposureEnabled,zone.autoExposurePlusEnabled = true,true
    zone.autoExposureMinBrightness,zone.autoExposureMaxBrightness = 1,1
    zone.autoExposureBias,zone.autoExposureForceTarget = 1,true
    zone.ssrEnabled,zone.ssgiEnabled,zone.motionBlurEnabled = false,false,false
    M.ApplyGrade(zone)
    zone.depthFogEnable,zone.heightFogEnable = true,true
    zone.heightFogHeight,zone.heightFogFalloff,zone.heightFogDensity = -12,0.12,0.009
end

-- 明亮奔放的白天调色（参考原神式卡通写实）：ACES 会把中间调压灰、饱和度吃掉约三成，
-- 在色调映射后的调色阶段补回来。整体饱和 +28%，暗部饱和再 +18% 并偏一点青蓝（阴影不发灰），
-- 高光略暖，对比度 +5%、Gamma 提亮中间调 5%，曝光 +0.12EV。
-- 高光不再提亮：白石墙、云已接近 1.0，再加会糊成一片。这些都是 Zone 调色属性，只能 SetAttribute。
-- 所有平台、所有档位都生效（全屏合成里本来就做，没有额外 pass）。
M.GRADE = {
    saturation = 1.24, shadowSaturation = 1.18, contrast = 1.05, gamma = 1.05,
    highlightGain = { 1.03, 1.01, 0.97 }, shadowOffset = { 0.0, 0.004, 0.012 },
    exposureBias = 1.12,
}
---@param zone Zone
function M.ApplyGrade(zone)
    local g = M.GRADE
    local function All(x) return Variant(Vector4(x, x, x, 1)) end
    zone:SetAttribute("Color Saturation", All(g.saturation))
    zone:SetAttribute("Color Saturation Shadows", All(g.shadowSaturation))
    zone:SetAttribute("Color Contrast", All(g.contrast))
    zone:SetAttribute("Color Gamma", All(g.gamma))
    zone:SetAttribute("Color Gain Highlights", Variant(Vector4(g.highlightGain[1], g.highlightGain[2], g.highlightGain[3], 1)))
    zone:SetAttribute("Color Offset Shadows", Variant(Vector4(g.shadowOffset[1], g.shadowOffset[2], g.shadowOffset[3], 0)))
    zone.autoExposureBias = g.exposureBias
end

-- 仅无统一设置时使用；不会在SkyFx的RegisterQuality回调中改动共享阴影/后处理。
---@param zone Zone
---@param sun Light
function M.ApplyStandaloneScene(zone,sun,profile,bloom)
    sun.castShadows = profile.shadowOn
    if profile.shadowOn and profile.shadowCascades>0 then M.ApplyShadowFocus(sun) end
    if profile.shadowCascades>=3 then sun.shadowCascade=CascadeParameters(10,38,profile.shadowDistance,0,0.82)
    elseif profile.shadowCascades==2 then sun.shadowCascade=CascadeParameters(12,profile.shadowDistance,0,0,0.82) end
    renderer.shadowMapSize,renderer.shadowPCFSamples = profile.shadowMapSize,profile.shadowPCFSamples
    sun.shadowResolution = 1
    zone.bloomMode = profile.postFx=="full" and BLOOM_MODE_UE or BLOOM_MODE_LEGACY
    zone.bloomUEIntensity = bloom and profile.bloom and 0.50 or 0
    zone.bloomWeight = bloom and profile.bloom and 0.16 or 0
end

return M
