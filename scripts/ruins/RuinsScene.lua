-- ====================================================================
-- RuinsScene.lua — 时之遗迹：场景装配、输入、相机、谜题流程、龙看守者
--
-- 模块：
--   RuinsTerrain  地形（主岛 / 环形虚空 / 遗迹外环）     RuinsBuild   静态建筑与景观
--   RuinsPuzzles  时之物件与谜题进度                 TimeObject   碎时 / 冻结 / 回溯的物件模型
--   TimeSpells    法术定义（数据驱动）+ 特效          NomiController 诺米步行 + 第三人称瞄准
--   RuinsHUD      目标 / 法术槽 / 准星 / 提示
-- 龙：复用 dragon/ 的骨架、动画控制器与骑乘（DragonRide 的步行部分交给 NomiController）。
-- 从南门进入遗迹，经四碑解谜解锁骑乘。
-- ====================================================================

local Pal = require("ruins.RuinsPalette")
local Brush = require("ruins.VoxelBrush")
local DayNight = require("ruins.DayNight")
local SkyAtmosphere = require("ruins.SkyAtmosphere")
local LightQuality = require("ruins.LightQuality")
local RenderBudget = require("ruins.RenderBudget")
local GroundContact = require("ruins.GroundContact")
local Terrain = require("ruins.RuinsTerrain")
local Build = require("ruins.RuinsBuild")
local Puzzles = require("ruins.RuinsPuzzles")
local Spells = require("ruins.TimeSpells")
local Sigil = require("ruins.TimeSigil")
local TimeCatalyst = require("combat.TimeCatalystVisual")
local RuinsDragon = require("ruins.RuinsDragon")
local Nomi = require("ruins.NomiController")
local HUD = require("ruins.RuinsHUD")
local VoidRewind = require("ruins.VoidRewind")
local TouchInput = require("ui.TouchInput")
local TouchControls = require("ui.TouchControls")
local HomeIsland = require("ruins.HomeIsland")
local HomeTrees = require("ruins.HomeTrees")
local RuinsWarmLayout = require("ruins.RuinsWarmLayout")
local WarmLights = require("ruins.WarmLights")
local WorldMap = require("ui.WorldMap")
local PixelDraw = require("ui.PixelDraw")
local travelJob
local IslandFlight = {}
local SettingsMenu = require("ui.SettingsMenu")
local PerformanceHUD = require("ui.PerformanceHUD")
local DebugLog = require("ruins.DebugLog")
local CombatState = require("combat.CombatState")
local Safe=CombatState.Isolated
local CombatMoves = require('combat.CombatMoves')
local SwingPerf=require('combat.SwingPerf')
local FootLocomotion=require('ruins.FootLocomotion')
local ClothInertia=require('combat.ClothInertia')
local FootPlant=require('combat.FootPlant')
local foot_
local combatControls,combatMoveOptions={},{}
local CombatAnim = require('combat.CombatAnim')
local WeaponSelectGesture=require('combat.WeaponSelectGesture')
local WeaponWheel=require('ui.WeaponWheel')
local weaponGesture_
local CombatHit = require('combat.Hit')
local Hit = CombatHit
local CombatAudio = require('combat.CombatAudio')
local BowArrowTrailFx = require('combat.BowArrowTrailFx')
local DialogueBox = require('ui.DialogueBox')
local OpeningSequence = require('ui.OpeningSequence')
local MusicManager = require('ruins.MusicManager')
local lastMusicRegion_ = nil
local departureStage = "prologue"
local openingWarmupFrames = 0
-- Keep failed audio playback from aborting damage/projectile settlement.
local combatAudioPort={}
function combatAudioPort.Play(name,opts)
    local _,handle=Safe('Audio.Play',CombatState.PerfCall,'audio',CombatAudio.Play,name,opts)
    return handle
end
function combatAudioPort.Stop(handle)
    if handle then Safe('Audio.Stop',CombatAudio.Stop,handle) end
end
local combatAudioWarmup_ = nil
-- Queue once after startup settles; resource work stays in Audio.Update's
-- per-engine-frame budget, on real time even during hitstop/menu/preview.
local function UpdateCombatAudio(realDt,playerScale)
    CombatAudio.SetTimeField(playerScale or 1)
    if combatAudioWarmup_ ~= nil then
        combatAudioWarmup_ = combatAudioWarmup_ + realDt
        if combatAudioWarmup_ >= 2 then
            combatAudioWarmup_ = nil
            Safe('Audio.Preload',CombatAudio.Preload)
        end
    end
    CombatAudio.Update(realDt,CombatState.Get()==CombatState.EXPLORE)
end
local CombatSettings = require('ruins.GameSettings')
local combatLowQuality_=false
local Projectile = require('combat.Projectile')
local EnvironmentDamage = require('combat.EnvironmentDamage')
local combatEnvironment_
local WeaponRig = require('combat.WeaponRig')
local EnemySpawner = require('combat.enemies.Spawner')
local CombatHUD = require('ui.CombatHUD')
local ForgePanel = require('ui.ForgePanel')
local WeaponStore = require('combat.WeaponStore')
local ForgeShowroom = require('combat.ForgeShowroom')
local combatMoves_,combatAnim_,combatArrows_,combatEnemies_
local bowArrowTrailFx_
-- Q 贯穿箭（飞行中的那一支）：每帧把位置喂给紫色贯穿尾迹，停下时收尾
local bowBolt_,bowBoltSerial_=nil,0
---@type ClothInertia?
local clothInertia_
---@type FootPlant|nil
local footPlant_
local combatParticles_
local hitParticleOwner_={position=Vector3.ZERO,radius=0,age=0,config={height=0,hover=0}}
local combatLookScale_=1
local combatHUDData={}
local hudClockMinute,hudClockPhase
local CombatCamera=require('combat.CombatCamera')
local combatCamera_,combatCameraFrame_
local arrowNodes_={}
local arrowTailMaterial_
local emptyAfterimages_={}
local Commands
local animPreview_={index=0}
local development=require('ruins.Development').enabled == true
local handMotes_
local handWasOn_
---@type table|nil
local combatRig_ = nil
local timeCatalyst_ = nil -- floating star-clock orb for time (casting) mode; visual only
local combatInputBlocked = false
local touchRevision = 0
local voidInputBlocked = false
local Rig = require("dragon.DragonRig")
local Controller = require("dragon.DragonAnimationController")
local Variants = require("dragon.DragonVariants")
local DragonRide = require("dragon.DragonRide")
local Breath = require("dragon.DragonBreath")
local PlatformUtils = require("urhox-libs.Platform.PlatformUtils")
local PointerCapture = require("ruins.PointerCapture")
Breath.Register(Controller)

---@class RuinsSceneModule
---@field fake table|nil
---@field fakePress table|nil
---@field forceCamMode string|nil
---@field stream table|nil Ordinary breath owned by RuinsDragon.
local M = {}
M.WEAPON_SKILL_COOLDOWN=CombatMoves.WEAPON_SKILL_COOLDOWN
---@class RuinsStartupState
---@field job RuinsBuildJob|nil
---@field node Node|nil
---@field receiver LuaScriptObject|nil
---@field scheduler table
---@field loading table
M.startup = {scheduler=require("ruins.BuildScheduler"), loading=require("ruins.BuildLoading")} --[[@as RuinsStartupState]]
local Resources={world=require('ruins.RuinsResources'),prompt=require('ui.MaterialPrompt'),catalog=require('combat.MaterialCatalog'),weapons=require('combat.WeaponCatalog'),cachePrompts={}}
local Follower={visibility=require('ui.HudVisibility')}
local Furniture={panel=require('ui.FurniturePanel')}
function Furniture.blocked()
    return Furniture.releaseFrame~=nil or Furniture.panel.IsOpen()
end
function Follower.open() return M.longnuPanel and M.longnuPanel.open end
local function OnFoot() return not M.ride or M.ride.mode=='free' end

-- Explicit frame hooks; the pacing service owns GC state and restores it on Stop.
local sceneGC=require('ruins.SceneGC').New()
M.gcEnabled,M.gcDebug=true,false
function M.SetGCEnabled(enabled)
    M.gcEnabled=enabled==true
    sceneGC:SetEnabled(M.gcEnabled)
end
local function StartSceneGC()
    sceneGC.enabled,sceneGC.debug=M.gcEnabled,M.gcDebug
    sceneGC:Start()
end
local function StopSceneGC() sceneGC:Stop() end
function Ruins_HandleGCBeginFrame()
    SwingPerf.BeginFrame(CombatState)
    sceneGC:BeginFrame()
end
function Ruins_HandleGCEndFrame()
    sceneGC.enabled,sceneGC.debug=M.gcEnabled,M.gcDebug
    Safe('GC.Step',sceneGC.Step,sceneGC)
    Safe('Perf.Flush',CombatState.FlushSwapPerf)
    SwingPerf.EndFrame()
end

M.DRAGON_POS = Vector3(0, Terrain.RING_Y, 35.0) -- 北阶梯顶端之外的平坦内环（阶梯止于 z=33.5）
M.DRAGON_YAW = 180.0                 -- 头朝南（面向入口阶梯）

---@type Scene
local scene_ = nil
---@type VoxelPhysicsWorld
local world_ = nil
---@type NomiController
local nomi_ = nil
---@type TimeCaster
local caster_ = nil
---@type TimeFX
local fx_ = nil
local time_ = 0
local mouseLocked = false
local farView = false
local isWeb = PlatformUtils.IsWebPlatform()
local resumeHint = isWeb and "点击激活画面 · 未锁定时按住鼠标拖动视角 · 再点击可锁定" or "点击画面锁定鼠标 · Esc 释放"
local inputTakenOver = false
local drag = { buttons = 0, x = 0, y = 0, distance = 0, samples = 0 }
local pointer = PointerCapture.New({
    web = isWeb,
    now = function() return GetTime():GetElapsedTime() end,
    focused = function() return input.focus and not input.minimized end,
    captured = function()
        if isWeb then return input:IsMouseLocked() end
        return input.mouseMode == MM_RELATIVE
    end,
    request = function()
        if not TouchInput.IsEnabled() then input:SetMouseMode(MM_RELATIVE) end
    end,
    release = function()
        input:SetMouseMode(MM_FREE)
        input:SetMouseGrabbed(false)
        input:SetMouseVisible(true)
    end,
    changed = function(locked, reason)
        mouseLocked = locked
        if locked or reason == "escape" or reason == "focus" or reason == "panel" or reason == "stop" then
            drag.buttons = 0
        end
        if not locked then input:SetMouseVisible(true) end
        if reason ~= "fallback" and not locked and caster_ ~= nil then
            caster_.charging, caster_.charge = false, 0
        end
        local hint = locked and "" or resumeHint
        if reason == "fallback" then hint = "未锁定：按住鼠标拖动视角 · 技能可用 · 点击可重试锁定" end
        if reason == "activate" then hint = "画面已激活：按住拖动视角 · 再点击可请求锁定" end
        HUD.SetHint(hint)
        if DebugLog.enabled then DebugLog.Log("RuinsInput","pointer %s mode=%s",reason,tostring(input.mouseMode)) end
    end,
})

local function Clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function Smooth(t) t = Clamp(t, 0, 1) return t * t * (3 - 2 * t) end

-- ---------------------------------------------------------------- 目标文本
local OBJECTIVES = {
    key = { "取得时之钥", "前往西南塔台，打碎悬石，冻结碎块作踏脚石，登上塔顶取得时之钥。" },
    steles = { "复原四座时之碑", "带着时之钥回到内环，对倒塌的时之碑按 R 施放「回溯」。（%d / 4）" },
    awake = { "打碎中央圣像", "四道锁链已解开。走进中央龙庭，用时间法器对准圣像胸前的蓝晶施放「碎时」。" },
    waking = { "石甲巨兽苏醒", "脚下的祭台正在升起，退开几步。" },
    colossus = { "中央圣像 · 巨兽苏醒", "避开重踏与冲撞，抓住提示按 R「回溯」弹反，或回溯碎岩。" },
    victory = { "返回神木岛", "遗迹的时间重新流动了。骑上斯缇希娅，返回西方的神木客栈。" },
}

local function RefreshObjective()
    if M.region=="home" then
        HUD.SetSite("家园小岛")
        local stage=HomeIsland.GetHouseStage()
        Resources.shownHouseStage=stage
        if stage==3 then
            HUD.SetObjective("家园已建成 · 三层", "U 摆家具　 G 锻造　 M 地图")
        else
            HUD.SetObjective(("重建家园 · %d/3 层"):format(stage), "走近池边的房屋地基或残柱，选择「建造」复原下一层")
        end
        return
    end
    if M.region=="tree" then
        HUD.SetSite("苍翠神木")
        if Terrain.tree and Terrain.tree.IsBurning() then
            if M.treeIsland.fireClue then
                HUD.SetObjective('前往家园小岛', '骑龙循航向飞往家园，或在地图上选择「家园小岛」')
            else
                HUD.SetObjective('神木的永恒之火', '留意巨龙的感应，小心灼烧')
            end
            return
        end
        if departureStage=="prologue" then
            HUD.SetObjective("神木客栈初醒", "看看窗外那道蓝光")
        elseif departureStage=="meet" then
            HUD.SetObjective("赴约 · 溪边石台", "沿木梯下楼，过溪桥，在圆石台与斯缇希娅交谈")
        elseif departureStage=="changing" or departureStage=="retry" then
            HUD.SetObjective("展翼 · 时之遗迹", departureStage=="retry" and "靠近斯缇希娅，再次唤出龙形" or "退开半步，等斯缇希娅展开双翼")
        elseif M.mounted then
            HUD.SetObjective("启程 · 时之遗迹", "升空向东飞，朝遗迹岛上的蓝光前进")
        else
            HUD.SetObjective("启程 · 时之遗迹", "靠近龙身，按 F 骑乘，Space 起飞，向东飞往时之遗迹")
        end
        return
    end
    HUD.SetSite("时之遗迹")
    local boss=combatEnemies_ and combatEnemies_.boss
    local objectiveStage=boss and boss.dead and 'victory'
        or (boss and not boss.dormant and (boss.awakeDone and 'colossus' or 'waking'))
        or (Puzzles.steps.awake and 'awake') or (Puzzles.steps.key and 'steles') or 'key'
    local o = OBJECTIVES[objectiveStage]
    if o == nil then return end
    local n = 0
    for i = 1, 4 do if Puzzles.steps["stele" .. i] then n = n + 1 end end
    HUD.SetObjective(o[1], string.format(o[2], n))
end

local banner = { text = nil, t = 0 }
local function Banner(text, dur)
    banner.text, banner.t = text, dur or 3.0
    HUD.SetMessage(text)
end

-- ---------------------------------------------------------------- 光照 / 氛围
M.START_HOUR = 23.5   -- 开局神木岛深夜静谧，挂灯笼客栈氛围。
local function SetupLighting()
    local lg = scene_:CreateChild("LightGroup")
    lg:LoadXML(cache:GetResource("XMLFile", "LightGroup/RuinsDay.xml"):GetRoot())
    local zone = lg:GetComponent("Zone")
    M.zone = zone
    local sunNode = lg:GetChild("Directional Light")
    M.sun = sunNode:GetComponent("Light")
    -- 保留近景阴影；减少远级联和每像素 PCF 采样，不关闭建筑/角色阴影。
    local sun = M.sun
    sun.castShadows = true
    sun.shadowCascade = CascadeParameters(10.0, 38.0, 140.0, 0.0, 0.85)
    LightQuality.ApplyShadowFocus(sun)
    renderer.shadowPCFSamples = 4
    sun.shadowBias = BiasParameters(0.00025, 0.6)
    sun.shadowIntensity = 0.0
    sun.shadowResolution = 1.0
    renderer.shadowMapSize = 2048
    -- 天空 + 昼夜（环境光由 SkyLightCapture 跟随天空，替代旧的渐变天空和补光）
    M.dayNight = DayNight.New({ scene = scene_, zone = zone, zoneNode = lg, sun = sun, sunNode = sunNode, hour = M.START_HOUR })
    M.atmosphere = SkyAtmosphere.New(scene_, M.dayNight)
    -- 尺寸与砌筑类型共同缓存；谜题、雕像、金饰不自动套墙砖纹。
    local vmats = {}
    M.surfaceMaterials = vmats
    Brush.materialFor = function(size, masonry)
        local key = tostring(size) .. ":" .. (masonry or "plain")
        if masonry == "meadow" then
            vmats[key] = HomeIsland.meadowMaterial
            return vmats[key]
        end
        local m = vmats[key]
        if m == nil then
            m = Material:new()
            if not m:SetSurfaceShader("Shaders/BLGL/RuinsVoxel.shader") then
                print("RuinsScene: RuinsVoxel.shader failed, using palette material")
                Brush.materialFor = nil
                return nil
            end
            m:SetSurfaceTexture("palette_tex", world_:GetPaletteTexture())
            m:SetShaderParameter("voxel_size", Variant(size))
            m:SetShaderParameter("masonry_mode", Variant(masonry == "court" and 4.0 or (masonry == "ring" and 2.0 or (masonry == "floor" and 3.0 or (masonry == "ashlar" and 1.0 or 0.0)))))
            m:SetShaderParameter("wall_radius", Variant(masonry == "court" and Terrain.COURT_R or Terrain.WALL_R))
            -- Home stone palette slots may share a bank/entrance/house volume with other surfaces.
            m:SetShaderParameter("home_stone_origin",Variant(Vector3(HomeIsland.x,HomeIsland.base,HomeIsland.z)))
            if masonry=="homeMasonry" then m:SetShaderParameter("dressed_stone_draw",Variant(1.0)) end
            if masonry=="homeWindows" then m:SetShaderParameter("home_house_draw",Variant(1.0)) end
            vmats[key] = m
            GroundContact.Register(m)
        end
        -- Rebind on cache hits as well when a cancelled home build is retried.
        if masonry=="homeWindows" then HomeIsland.BindWindowMaterial(m) end
        return m
    end
    -- 法阵灯：龙庭中央的蓝色点光（苏醒时变亮）
    local rl = scene_:CreateChild("CourtLight")
    rl.position = Vector3(0, 3.0, 0)
    local l = rl:CreateComponent("Light")
    l.lightType = LIGHT_POINT
    l.range = 26
    l.brightness = 0.0
    l.color = Color(0.35, 0.55, 1.0)
    M.courtLight = l
end

local function GameplayInputAllowed()
    return not Furniture.blocked() and not (M.placement and M.placement.active)
        and not Follower.ownsPresentation() and not WorldMap.IsOpen() and not WeaponWheel.IsBlocked() and not voidInputBlocked
        and not TouchControls.IsBlocked() and input.focus and not input.minimized
        and (TouchInput.IsEnabled() or pointer:IsEnabled() or M.fake~=nil)
end

-- ---------------------------------------------------------------- 龙
local function SetupDragon()
    M.variant = "red_dragon"
    local rig, buildVisuals = Rig.Prepare(scene_, world_, nil, Variants.Get(M.variant))
    local function configurePart(_, part)
        part.volume.collisionLayer, part.volume.collisionMask = 2, 0
    end
    local function build()
        buildVisuals(configurePart, M.startup.scheduler.Checkpoint)
    end
    build()
    local ctrl = Controller.New(rig, world_)
    M.rig, M.ctrl = rig, ctrl
    local initialNest = (M.region == 'tree' and Terrain.tree and Terrain.tree.DragonLandingPosition()) or M.DRAGON_POS
    -- A single flight space covers the three physical islands along X. Leave room
    -- to turn around their shores. The unloaded home approach has its own brake.
    ctrl.loco.flightBounds={minX=Terrain.tree.x-140,maxX=HomeIsland.x-90,minZ=-140,maxZ=140}
    if M.region=='tree' then ctrl.loco.arenaX,ctrl.loco.arenaZ=Terrain.tree.x,Terrain.tree.z end
    ctrl:Teleport(initialNest, M.DRAGON_YAW)
    M.breath = Breath.New(scene_, rig, ctrl, M.variant, nil)
    -- DragonRide 从宿主读取 nomi、nomiNode、rig、ctrl、breath。
    M.nomi = nomi_.nomi
    M.nomiNode = nomi_.node
    local ride = DragonRide.New(M, nomi_:Position(), nomi_.yaw)
    ride.external = true
    ride.aiOff = true
    ride.locked = true
    ride.lockedHint = ""
    ride.wander = { center = initialNest, min = 3, max = 11 }
    ride.node = nomi_.node
    ride.controlsEnabled = function() return not (M.companion and M.companion.morph.active) and GameplayInputAllowed()
        and not (combatMoves_ and combatMoves_.dead) and animPreview_.index==0 end
    ride.canMountInput=function()
        return not Resources.consumed and not Resources.nearest()
    end
    ride.onNotice = function(text) caster_:Say(text) end
    ride.onMount = function()
        IslandFlight.goal=nil
        if M.region=='tree' then
            IslandFlight.goal=Terrain.tree.IsBurning() and M.treeIsland.fireClue and 'home' or 'ruins'
        elseif M.region=='ruins' and combatEnemies_ and combatEnemies_.boss and combatEnemies_.boss.dead then
            IslandFlight.goal='tree'
        end
        if M.companion then M.companion:Withdraw() end
        nomi_:ResetJump()
        CombatState.SetMounted(true)
        caster_.charging,caster_.charge=false,0
        nomi_.cc.enabled = false
        M.mounted = true
        if M.region=='tree' then RefreshObjective() end
    end
    ride.onDismount = function(pos)
        nomi_:ResetJump()
        nomi_.cc.enabled = true
        nomi_.cc:Teleport(pos + Vector3(0, 0.2, 0))
        nomi_.node.rotation = Quaternion(nomi_.yaw, Vector3.UP)
        M.mounted = false
        if M.region=='tree' then RefreshObjective() end
        -- 龙息仍按住的左键/1 不能落地后直接变成碎时或攻击：等松开再接收。
        combatInputBlocked=true
        caster_.charging,caster_.charge=false,0
        if M.companion then M.companion.RequestForm('human') end
    end
    M.ride = ride
    M.dragonWorld=RuinsDragon.New(M,world_,nomi_,Puzzles,Terrain)
    -- 沉睡：趴伏 + 闭眼（动画控制器没有睡眠状态，用暂停在待机第一帧并降低身体）
    M.dragonAwake,M.roared,M.spread,M.settled=false,false,false,false
    M.wakeT,M.sleepK=0,1
    M.dragonWorld:SetCourtHidden(M.region=='ruins')
    print("RuinsScene: dragon ready (" .. M.variant .. ")")
end

-- 沉睡姿态用绝对基姿态，不依赖每帧完整 FK/IK 重置来避免累积下沉。
local sleepBase = { valid = false, position = Vector3.ZERO, neck = {} }
local function UpdateDragonPose(dt)
    local ctrl, rig = M.ctrl, M.rig
    local sleeping = M.ride.locked and not M.dragonAwake and ctrl.state == "IDLE"
        and not ctrl.jointTest.enabled and not ctrl.loco.airborne
    if not sleeping then
        sleepBase.valid = false
        ctrl:Update(dt)
        return
    end
    ctrl.input.move, ctrl.input.turn = 0, 0
    if not sleepBase.valid or sleepBase.epoch~=ctrl.motionEpoch then
        ctrl:Update(0)
        sleepBase.epoch=ctrl.motionEpoch
        sleepBase.position = rig.root.position
        for _, name in ipairs({ "neck1", "neck2", "head" }) do
            sleepBase.neck[name] = rig.bones[name].rotation
        end
        sleepBase.valid = true
        if DebugLog.enabled then DebugLog.Log("RuinsPerf","sleeping dragon pose cached") end
    end
end

local function ApplySleepPose(dt)
    local rig = M.rig
    if M.sleepK <= 0.001 or (not M.ride.locked and not M.dragonAwake) then return end
    local k = Smooth(M.sleepK)
    local breathe = math.sin(time_ * 0.9) * 0.04
    local base = sleepBase.valid and sleepBase.position or rig.root.position
    rig.root.position = base + Vector3(0, (-0.55 + breathe) * k * (rig.size or 1), 0)
    local function Bend(name, pitch)
        local b = rig.bones[name]
        if b ~= nil then
            local rotation = sleepBase.valid and sleepBase.neck[name] or b.rotation
            b.rotation = rotation * Quaternion(pitch * k, Vector3.RIGHT)
        end
    end
    Bend("neck1", 14); Bend("neck2", 10); Bend("head", 16)
end

local function WakeDragon()
    if M.dragonAwake then return end
    M.dragonAwake = true
    M.wakeT = 0
    M.ride.locked = false
    M.dragonWorld:SetCourtHidden(false)
    print("RuinsScene: dragon awakening")
end

-- ---------------------------------------------------------------- 谜题事件
local function OnPuzzle(name, data)
    if combatRig_ then
        local ok=WeaponStore.RecordDiscoveries(combatRig_,Puzzles.steps)
        Resources.discoverySavePending=not ok
        if not ok then CombatHUD.Say('探索进度保存失败，稍后重试',2) end
    end
    if name == "gate" then
        Banner("城门已打通", 2.5)
    elseif name == "bridge" then
        Banner("古桥 · 复原", 2.5)
    elseif name == "key" then
        Banner("获得「时之钥」——时之碑的封印解除了", 3.5)
        fx_:Burst(Puzzles.KEY_POS, "restore", 1.5)
        RefreshObjective()
    elseif name == "stele" then
        Banner(string.format("时之碑 %d / 4", data.count), 2.5)
        M.runeTarget = data.count / 4 * 0.6
        RefreshObjective()
    elseif name == "awake" then
        M.runeTarget = 1.0
        if combatEnemies_ and combatEnemies_.boss then combatEnemies_.boss.sealUnlocked=true end
        RefreshObjective()
        WakeDragon()
        Banner("四碑归位 · 中央圣像的锁链已解开",4)
    end
end

-- Touch state is sampled from the actual gameplay state, never inferred from UI.
local emptyEnemies={}
local function CombatEnemies()
    return combatEnemies_ and combatEnemies_:GetEnemies() or emptyEnemies
end

-- The boss owns its QTE real clock; callers scale only local simulation.
local function WorldTimeScale()
    local boss=combatEnemies_ and combatEnemies_.boss
    if not boss or boss.dead or not boss.GetWorldTimeScale then return 1 end
    return Clamp(tonumber(boss:GetWorldTimeScale()) or 1,.2,1)
end

-- Enemy fields compose by strongest local slowdown, then the boss world scale.
-- Only player movement/combat consumes this value; input and QTE keep real dt.
local function PlayerTimeScale(position)
    local scale=1
    for _,enemy in ipairs(CombatEnemies()) do
        if enemy and enemy.active~=false and not enemy.dead and type(enemy.GetPlayerTimeScale)=='function' then
            local candidate=enemy:GetPlayerTimeScale(position)
            if type(candidate)=='number' and candidate~=candidate then candidate=1 end
            if type(candidate)=='number' then scale=math.min(scale,math.max(.5,math.min(1,candidate))) end
        end
    end
    return scale*WorldTimeScale()
end

-- Independent ray safeguard: even a misconfigured native layer cannot let the
-- equipped model, sword afterimages or trail particles occlude aim/projectiles.
local function IsCombatVisualVolume(volume)
    local rig=combatRig_
    if not rig then return false end
    for _,entry in pairs(rig.entries) do if entry.mesh.volume==volume then return true end end
    for _,item in ipairs(rig.trails) do if item.volume==volume then return true end end
    for _,item in ipairs(rig.images) do if item.volume==volume then return true end end
    for _,item in ipairs(rig.bowImages or {}) do if item.volume==volume then return true end end
    for _,item in ipairs(rig.bowStrings or {}) do if item.volume==volume then return true end end
    for _,item in ipairs(rig.bowDrawMeshes or {}) do if item.volume==volume then return true end end
    for _,item in ipairs(rig.flightArrows or {}) do if item.volume==volume then return true end end
    if rig.bowArrow and rig.bowArrow.volume==volume then return true end
    for _,item in pairs(rig.flashes or {}) do if item.volume==volume then return true end end
    for _,item in ipairs(rig.particles) do if item.volume==volume then return true end end
    return false
end
-- Enemy poses/telegraphs author these cues. One native subscription owns their audio.
---@param data VariantMap
function Ruins_HandleEnemyAttackCue(_,data)
    if M.leaveArena or M.waitArenaRelease then return end
    if not M.combat then return end
    local cue=M.combat.enemyCue or {}
    cue.enemyId, cue.attack, cue.phase=data:GetString('EnemyId'),data:GetString('Attack'),data:GetString('Phase')
    cue.position, cue.duration=data:GetVector3('Position'),data:GetFloat('Duration')
    M.combat.enemyCue=cue
    local name=data:GetString('Event')
    if name=='camera_shake' then
        Safe('Camera.EnemyCue',combatMoves_.Envelope,combatMoves_,'enemy:'..cue.enemyId..':'..name..':'..time_,data:GetFloat('Magnitude'),data:GetFloat('Duration'),0,Vector3.RIGHT,0)
    elseif name~='attack_active' and name~='attack_stop' and name~='' then
        if name=='die' then name='enemy_die' end
        combatAudioPort.Play(name,{pos=cue.position,enemy=data:GetString('Enemy'),material=data:GetString('Material'),
            tier=data:GetBool('Danger') and 'danger' or data:GetString('Tier')})
    end
    DebugLog.Log('combat-cue','%s / %s / %s',cue.enemyId,cue.attack,cue.phase)
end
-- Read-only queries. The optional second result identifies the exact world cell
-- for real weapon impacts; aiming/LOS/prediction never damage geometry.
---@param a Vector3
---@param b Vector3
local function CombatCast(a,b,decorative)
    local delta=b-a
    local length=delta:Length()
    if length<.0001 then return nil end
    local hit=nomi_:GridHit(Ray(a,delta/length),length,decorative)
    return hit.hit and Clamp(hit.distance/length,0,1) or nil,hit
end
local function CombatFeedback(event)
    if not combatParticles_ or event.presentationConsumed then return end
    -- W3 owns real enemy particles at successful settlement. The same shared
    -- scene pool handles player impacts only, never a duplicate.
    if not event.player and event.enemy and (event.enemy.OnHitEvent or event.enemy.particles) then return end
    hitParticleOwner_.position,hitParticleOwner_.age=event.pos,time_
    combatParticles_:Emit(hitParticleOwner_,event)
end
local function CombatMeleeEnvironment(moves,active)
    if not combatEnvironment_ then return end
    local root,tip
    if not moves.dead and combatRig_.active=='sword' and combatRig_.visualState=='hand' and combatRig_.pose=='hand' then
        local pivot=combatRig_.entries.sword.pivot
        root=pivot:LocalToWorld(combatRig_.bladeRoot)
        tip=pivot:LocalToWorld(combatRig_.bladeTip)
    end
    Safe('Environment.Melee',combatEnvironment_.Melee,combatEnvironment_,root,tip,nomi_:Position(),
        moves.swingSerial,moves.hitClip,active,moves.age)
end
local function CombatArrowEnvironment(event)
    local ok,removed=Safe('Environment.Arrow',combatEnvironment_.Arrow,combatEnvironment_,event)
    CombatFeedback(event)
    return ok and removed>0
end
local function CombatEnvironmentTrace(kind,reason,hit,center,radius,removed)
    local volume=hit and hit.volume
    print(string.format('WeaponVoxel kind=%s stage=%s volume=%s destructible=%s layer=%s voxel=%s material=%s hit=%s normal=%s center=%s radius=%s removed=%s',
        kind,reason,tostring(volume and volume.volumeId),tostring(volume and volume.destructible),
        tostring(volume and volume.collisionLayer),tostring(hit and hit.voxel),tostring(hit and hit.material),
        tostring(hit and hit.position),tostring(hit and hit.normal),tostring(center),tostring(radius),tostring(removed)))
end
local function CombatHasAggro()
    for _,enemy in ipairs(CombatEnemies()) do if enemy.active and enemy.aggro and not enemy.dead then return true end end
    return false
end
local function CanOpenForge()
    if Furniture.blocked() or (M.placement and M.placement.active) or Follower.ownsPresentation() then return false end
    if WorldMap.IsOpen() or not nomi_ or not OnFoot() or CombatState.Engaged()
        or combatMoves_.dead or voidInputBlocked or SettingsMenu.IsBlocked() or animPreview_.index>0 then return false end
    local p=nomi_:Position()
    if M.region=="home" then return nomi_.cc.onGround and HomeIsland.NearForge(p) end
    return nomi_.cc.onGround and Terrain.IsSafeGround(p.x,p.y,p.z)
end
local function OpenForge()
    if weaponGesture_ then weaponGesture_:ForceClose('forge') end
    if not CanOpenForge() then
        print(('Forge: refused reason=blocked mode=%s onGround=%s aggro=%s dead=%s'):format(
            tostring(M.ride and M.ride.mode),tostring(nomi_ and nomi_.cc.onGround),tostring(CombatState.Engaged()),
            tostring(combatMoves_.dead)))
        caster_:Say(CombatState.Engaged() and '战斗中无法锻造' or (M.region=='home' and '走近屋前的锻造炉' or '请在安全地面、脱离警戒后锻造'),1.2); return
    end
    -- Bind the exact live module's read-only getter; no package.loaded key or
    -- separately maintained HUD state is required for the primary route.
    Follower.visibility.SetForgeVisibility(ForgePanel.HudHidden)
    ForgePanel.Open({rig=combatRig_,canOpen=CanOpenForge,
        onOpen=function()
            -- Once per opening: distinguish a stale/missing module cache from a
            -- phase issue in Web logs, without probing or printing each frame.
            print('Forge: HUD lookup cachedSame='..tostring(package.loaded['ui.ForgePanel']==ForgePanel)
                ..' getter='..tostring(type(ForgePanel.HudHidden)))
            pointer:Release('forge'); pointer:SetBlocked(true)
            TouchControls.Cancel(); drag.buttons=0
            caster_.charging,caster_.charge=false,0
        end,
        onClose=function()
            TouchControls.Cancel(); pointer:SetBlocked(SettingsMenu.IsBlocked())
            pointer:Release('forge-close')
        end})
end
function Resources.available()
    return Resources.live and M.region=='ruins' and OnFoot() and nomi_.cc.onGround and not combatMoves_.dead
        and input.focus and not input.minimized and not voidInputBlocked and not VoidRewind.IsActive()
        and not Follower.ownsPresentation() and animPreview_.index==0
        and not WorldMap.IsOpen() and not ForgePanel.IsOpen() and not WeaponWheel.IsBlocked()
        and not Furniture.blocked() and not SettingsMenu.IsBlocked() and not TouchControls.menuOpen
end

function Resources.liftAction()
    if M.region~='tree' or not M.treeIsland or not OnFoot() or not nomi_.cc.onGround
        or not input.focus or input.minimized or voidInputBlocked or combatMoves_.dead
        or WorldMap.IsOpen() or ForgePanel.IsOpen() or SettingsMenu.IsBlocked() or WeaponWheel.IsBlocked()
        or Furniture.blocked() or Follower.ownsPresentation() or TouchControls.menuOpen or animPreview_.index~=0 then return end
    return Terrain.tree.LiftAction(M.treeIsland,nomi_:Position())
end

Resources.houseIcon={icon='ui/touch/home_s.png'}
Resources.houseActions={
    [0]={id='home-floor-1',name='重建一层',houseStage=0},
    [1]={id='home-floor-2',name='加建二层',houseStage=1},
    [2]={id='home-floor-3',name='加建三层',houseStage=2},
}

function Resources.homeAction()
    if M.region~='home' or not Furniture.available() or Furniture.blocked() or M.placement.active
        or not nomi_.cc.onGround then return end
    local action=Resources.houseActions[HomeIsland.GetHouseStage()]
    if not action then return end
    local volume,x,y,z=HomeIsland.HouseRepairTarget(nomi_:Position())
    if volume then
        action.volume,action.x,action.y,action.z=volume,x,y,z
        return action
    end
end

function Resources.nearest()
    if M.region=='home' then return Resources.homeAction() end
    if M.region=='tree' then return Resources.liftAction() end
    if Resources.available() then return Resources.live:Nearest(nomi_:Position()) end
end

function Resources.cacheState(key)
    local progress=combatRig_.config.progress
    return progress.imprintCaches[key]==true,WeaponStore.CacheReady(progress,key)
end

function Resources.grant(item)
    if item.cacheKey then
        local _,available=Resources.cacheState(item.cacheKey)
        if not available then return false,'宝箱尚未解锁' end
        return WeaponStore.OpenImprintCache(combatRig_,item.cacheKey)
    end
    if item.treeKey then return WeaponStore.CollectTree(combatRig_,item.treeKey,item.count) end
    return WeaponStore.AddMaterial(combatRig_,item.itemId,item.count,nil,
        item.source=='site' and item.key or nil)
end

function Resources.interact(target)
    if target and target.houseStage~=nil then
        Resources.consumed=true
        if Resources.homeAction()~=target then return end
        if not caster_:Ready('rewind') then caster_:Say('等回溯印记亮起再建造',1);return end
        if not CombatState.CanUseTime() then caster_:Say('请先收招，再复原房屋',1);return end
        local ok=caster_:Cast('rewind',{hit=true,house=true,volume=target.volume,
            pos=Vector3(target.x,target.y,target.z),normal=Vector3.UP})
        if ok then
            local stage=HomeIsland.GetHouseStage()
            caster_:Say(stage==3 and '三层房屋已全部复原，可以布置家具了' or ('已复原第 %d 层'):format(stage))
            Resources.prompt.Clear()
            RefreshObjective()
        end
        return
    end
    if target and target.dest then
        local current=Resources.liftAction()
        if current and current.id==target.id and Terrain.tree.UseLift(M.treeIsland,nomi_:Position(),target.id) then
            Resources.consumed=true
            Resources.prompt.Clear()
        end
        return
    end
    if not target or not Resources.available() then return end
    Resources.consumed=true
    local ok,message=Resources.live:Claim(target.id,nomi_:Position(),Resources.grant)
    if ok then
        Resources.prompt.Clear()
        if target.seal then
            local seal=target.seal
            CombatHUD.Say(('获得 %s · %s'):format(Resources.weapons.Tiers[seal.rarity],seal.name),2.5,seal.rarity)
        else
            CombatHUD.Say(('%s +%d'):format(target.name,target.count),1.6)
        end
        DebugLog.Log('Ruins','Material pickup %s x%d from %s',target.itemId,target.count,target.id)
    elseif message then CombatHUD.Say(message,1.7) end
end

function Resources.present(cameraNode,dt)
    if Resources.live and time_>=(Resources.nextRefreshAt or 0) then
        Resources.nextRefreshAt=time_+1
        if Resources.discoverySavePending then
            Resources.discoverySavePending=not WeaponStore.RecordDiscoveries(combatRig_,Puzzles.steps)
        end
        Resources.live:Refresh()
    end
    if M.region=='home' and Resources.shownHouseStage~=HomeIsland.GetHouseStage() then RefreshObjective() end
    local target=Resources.nearest()
    if Resources.live then Resources.live:Update(dt,target and not target.dest and target.houseStage==nil and target or nil) end
    if target and target.houseStage~=nil then
        Resources.prompt.Set(target,Resources.houseIcon,'建造')
        return
    end
    if target and target.dest then
        Resources.prompt.Set(target,Resources.catalog.ById.timber,target.verb,target.position,nomi_:Camera(),cameraNode)
        return
    end
    if target then
        local offset=target.source=='drop' and .45 or 1.15
        local material=Resources.catalog.ById[target.itemId]
        if target.seal then
            material=Resources.cachePrompts[target.itemId]
            if not material then
                material={name=target.name,icon='ui/forge/imprints/'..require('ui.ForgePreview').Icon(target.itemId)..'_20.png'}
                Resources.cachePrompts[target.itemId]=material
            end
        end
        Resources.prompt.Set(target,material,target.verb,
            target.position+Vector3(0,offset,0),nomi_:Camera(),cameraNode)
    else
        Resources.prompt.Clear()
    end
    local anchor,remaining,cooldown
    if Resources.available() then anchor,remaining,cooldown=Resources.live:NearestTree(nomi_:Position()) end
    Resources.prompt.SetTree(anchor,remaining,cooldown,nomi_:Camera(),cameraNode)
end

function Resources.attach()
    TouchControls.onGatherHit=function(x,y)
        if Resources.available() or Resources.liftAction() or Resources.homeAction() then return Resources.prompt.Hit(x,y) end
    end
    TouchControls.onGather=Resources.interact
    Resources.prompt.Attach(HUD.root,function() return Resources.available() or Resources.liftAction() or Resources.homeAction() end)
    Follower.attach()
end

function Follower.available()
    return not DialogueBox.IsActive() and not OpeningSequence.IsActive()
        and M.companion and M.companion.position and not (M.companion.morph and M.companion.morph.active) and input.focus and not input.minimized
        and OnFoot() and nomi_.cc.onGround and not combatMoves_.dead and not CombatState.Engaged()
        and not voidInputBlocked and not VoidRewind.IsActive() and animPreview_.index==0
        and not WorldMap.IsOpen() and not SettingsMenu.IsBlocked() and not ForgePanel.IsOpen()
        and not Furniture.blocked() and not WeaponWheel.IsBlocked() and not TouchControls.menuOpen
        and not Follower.visibility.ForgeHidden('CompanionDrawer')
        and not (M.placement and M.placement.active)
end
function Follower.near()
    if not Follower.available() or (M.region=='home' and Resources.homeAction()) then return false end
    local p,q=nomi_:Position(),M.companion.position
    local dx,dz=p.x-q.x,p.z-q.z
    return dx*dx+dz*dz<=2.7^2 and math.abs(p.y-q.y)<=1.25
end
function Follower.departurePrompt()
    if M.region~='tree' then return end
    if departureStage=='meet' then return '与斯缇希娅交谈' end
    if departureStage=='retry' then return '唤出龙形' end
end

function Follower.startDeparture()
    if not Follower.near() or not Follower.departurePrompt() then return false end
    Resources.consumed=true
    local function changeForm()
        pointer:SetBlocked(false)
        pointer:Resume()
        M.ride.locked=false
        local p,dest=M.companion.position,Terrain.EntrancePosition()
        local yaw=math.deg(math.atan(dest.x-p.x,dest.z-p.z))
        departureStage=M.companion.RequestForm('dragon',false,yaw) and 'changing' or 'retry'
        RefreshObjective()
    end
    if departureStage=='retry' then
        changeForm()
    else
        TouchControls.Cancel()
        drag.buttons=0
        combatInputBlocked=true
        pointer:SetBlocked(true)
        DialogueBox.Start(DialogueBox.DEPARTURE,changeForm)
    end
    return true
end

function Follower.ownsPresentation()
    return Follower.open() or (nomi_ and nomi_.companionShot~=nil) or false
end

function Follower.syncPresentation()
    local covered=Follower.ownsPresentation()
    if combatRig_ then combatRig_:SetPresentationHidden(covered) end
    pointer:SetBlocked(covered or Furniture.blocked() or voidInputBlocked or WorldMap.IsOpen() or SettingsMenu.IsBlocked()
        or ForgePanel.IsOpen() or WeaponWheel.IsBlocked())
    if covered and not TouchInput.IsEnabled() then input:SetMouseMode(MM_ABSOLUTE)
    elseif not covered and not pointer.blocked then
        pointer:Resume()
        if Follower.restoreLock and not isWeb and pointer:IsEnabled() and not TouchInput.IsEnabled() then
            input:SetMouseMode(MM_RELATIVE)
        end
    end
end

function Follower.updateCamera(dt)
    if Follower.ownsPresentation() then
        local worldFraction
        if Follower.open() then
            local left,_,_,_,_,screenWidth=M.longnuPanel:Metrics()
            worldFraction=left/screenWidth
        end
        Safe('Camera.Companion',nomi_.UpdateCompanionCamera,nomi_,dt,Follower.open() and M.companion or nil,worldFraction)
        if not Follower.ownsPresentation() then Follower.syncPresentation() end
    end
end

function Follower.changed(open)
    if open and not (nomi_ and nomi_.companionShot) then Follower.restoreLock=mouseLocked end
    TouchControls.Cancel()
    drag.buttons=0
    combatInputBlocked=true
    Resources.consumed=true
    caster_.charging,caster_.charge=false,0
    Follower.syncPresentation()
    TouchControls.Sync()
end
function Follower.attach()
    if not M.companion then return end
    if not Follower.port then
        Follower.port=require('ui.LongnuRules').Bind(M.companion)
        Follower.port.departurePrompt,Follower.port.startDeparture=Follower.departurePrompt,Follower.startDeparture
        Follower.port.near,Follower.port.available,Follower.port.changed=Follower.near,Follower.available,Follower.changed
    end
    M.longnuPanel=require('ui.LongnuPanel').Attach(HUD.root,Follower.port)
    Follower.visibility.SetCompanionVisibility(Follower.ownsPresentation)
    TouchControls.longnuPanel=M.longnuPanel
end
function Follower.close()
    local panel=M.longnuPanel
    if not panel then return end
    -- Aggro (每秒)/受击都会调用；面板未打开时不能重放 changed(false) 的整套输入重置，
    -- 否则 TouchControls.Cancel→combatMoves_:Cancel 与 combatInputBlocked 会反复打断拉弓/蓄力。
    if panel.open then panel:Close() else panel.contact,panel.morphRequested=nil,nil end
end

local bowPrediction=Projectile.NewPrediction()
local bowAssistScale,bowAssistTarget=1,nil
local function StartCombat()
    CombatAudio.New(scene_)
    combatAudioWarmup_ = 0
    if MusicManager then
        MusicManager.Init(scene_)
        local startTrack = (M.region == 'tree') and 'tree' or ((M.region == 'home') and 'home' or 'ruins')
        lastMusicRegion_ = M.region
        MusicManager.Play(startTrack, 2.0)
    end
    combatCamera_=CombatCamera.New()
    combatAnim_=CombatAnim.New(nomi_.nomi,nomi_.node,{bowRig=combatRig_})
    clothInertia_=ClothInertia.New(nomi_.nomi)
    footPlant_=FootPlant.New(nomi_.nomi,combatAnim_)
    M.footPlant=footPlant_
    local bowFireHits,bowFirePool={},{}
    for i=1,64 do bowFirePool[i]={} end
    combatMoves_=CombatMoves.New({anim=combatAnim_,rig=combatRig_,state=CombatState,
        clear=function(reason) if weaponGesture_ then weaponGesture_:Interrupt(reason) end end,
        position=function() return nomi_:Position() end,forward=function() return nomi_.node.worldDirection end,
        enemies=CombatEnemies,cast=CombatCast,feedback=CombatFeedback,audio=combatAudioPort,camera=combatCamera_,
        environmentMelee=CombatMeleeEnvironment,
        breach=function(serial,dir,step)
            if not combatEnvironment_ then return nil end
            local ok,b=Safe('Environment.Breach',combatEnvironment_.Breach,combatEnvironment_,nomi_:Position(),dir,step,serial)
            return ok and b or nil
        end,
        impactRing=function(pos,dir)
            if not nomi_.cc.onGround then return end
            CombatMoves.EmitImpactRing(combatParticles_,hitParticleOwner_,pos,dir)
        end,
        attackMotion=function(motion,air) return nomi_:ClipAttackMotion(motion,air) end,
        aimPitch=function()return nomi_.camPitch end,
        intent=function() local a=math.rad(nomi_.camYaw);return Vector3(math.sin(a),0,math.cos(a)) end,
        assist=function(intent,selectTarget,opts)
            return nomi_:AssistMelee(CombatEnemies(),CombatCast,intent,selectTarget and CombatState.GetSetting('aimAssist'),opts)
        end,
        protected=function() return not OnFoot() or voidInputBlocked or animPreview_.index>0 end,
        absorbHit=function(info) return M.companion and M.companion:Protect('player',info) end,
        captureBowShot=function(shot)
            local cn=nomi_:CameraNode()
            shot.cameraOrigin,shot.cameraDirection=cn.worldPosition,cn.worldDirection
        end,
        fire=function(charge,stats,forceCrystal,snapshot)
            local hit=combatRig_:GetHit()
            local cn=nomi_:CameraNode()
            local a=snapshot and snapshot.cameraOrigin or cn.worldPosition
            local b=a+(snapshot and snapshot.cameraDirection or cn.worldDirection)*64
            local wall=CombatCast(a,b)
            local contacts=CombatHit.Query(CombatEnemies(),a,b,0,nil,bowFireHits,bowFirePool)
            local reach=wall or 1
            if contacts[1] and contacts[1].t<reach then reach=contacts[1].t end
            local target=a+(b-a)*reach
            local shotStats=stats
            if forceCrystal and not snapshot then
                shotStats={}; for key,value in pairs(stats) do shotStats[key]=value end
                shotStats.crystalRadius=.8; shotStats.crystalDamageMultiplier=.25
            end
            local tip=combatRig_:GetBowArrowTip()
            local fired,shot=combatArrows_:Fire(hit.origin,(target-tip):Normalized(),charge,shotStats,tip,combatRig_:GetBowModelId())
            if fired and shot then
                combatRig_:BowShot(tip,shot.vel,shot.full,shot.skill)
                if shot.skill then bowBolt_,bowBoltSerial_=shot,shot.serial end
            end
            return fired
        end,
        respawn=function()
            -- Use the established safe-point/fallback and camera snap; puzzle
            -- progress is untouched. Avoid starting the cinematic void path.
            nomi_:ReturnFromVoid()
            combatArrows_:Clear()
            combatEnemies_:Reset()
            caster_:Say('时之印记 · 生命已恢复',1.2)
        end})
    foot_=FootLocomotion.New({
        legAngles=function()
            return nomi_.nomi.bones.leg_right.rotation:EulerAngles().x,nomi_.nomi.bones.leg_left.rotation:EulerAngles().x
        end,
        start=function()
            caster_.charging,caster_.charge,caster_.castAnim=false,0,0
            local params=foot_.animOpts.params
            params.weaponInHand=combatMoves_:WeaponInHand() and 1 or 0
            params.sprintWeight,params.gaitPhase=foot_.weight,foot_.phase
            params.sprintAccel,params.bow,params.airborne=1,CombatState.GetWeapon()=='bow' and 1 or 0,nomi_.cc and not nomi_.cc.onGround and 1 or 0
            foot_.animHandle=combatAnim_:Play('sprint_loop',foot_.animOpts)
        end,
        step=function()
            if not combatLowQuality_ and nomi_.cc.onGround then
                combatMoves_:Sound('run_step',{pos=nomi_:Position(),volume=.35})
                CombatMoves.EmitDustStreak(combatParticles_,hitParticleOwner_,nomi_:Position(),
                    foot_.direction or nomi_.node.worldDirection,nomi_.slideGroundPort,1)
            end
        end})
    combatMoves_.o.locomotion=foot_
    foot_:Soles(nomi_.nomi,require('game.NomiVoxelDataElbow'),require('game.BlockCharacter').SLENDER)
    M.foot=foot_
    weaponGesture_=WeaponSelectGesture.New({character=nomi_.nomi,root=nomi_.node,
        wheel=WeaponWheel,moves=combatMoves_,rig=combatRig_,state=CombatState,
        items={{id='sword',name='长剑',tag='近距离 / 削切'},
            {id='bow',name='长弓',tag='远距离 / 单点'},
            {id='time',name='时间法器',tag='中距离 / 碎时 · 冻结 · 回溯'}},
        selection=CombatState.GetSelection,
        select=function(id) return combatMoves_:SelectLoadout(id) end,
        canOpen=function()
            if Follower.ownsPresentation() then return false end
            local clip=combatMoves_.clip
            return OnFoot() and not combatMoves_.dead
                and not voidInputBlocked and not Furniture.blocked() and not ForgePanel.IsOpen() and not SettingsMenu.IsBlocked()
                and input.focus and not input.minimized and animPreview_.index==0
                and clip~='getup' and clip~='knockdown' and clip~='death'
                and not (clip and clip:find('hit_',1,true))
        end,
        takeInput=function()
            combatInputBlocked=true
            -- WeaponWheel's gameplay gates own input without releasing pointer lock.
            TouchControls.Cancel(); drag.buttons=0
            pointer.attackArmed,pointer.skipLook=false,true
            caster_.charging,caster_.charge,caster_.castAnim=false,0,0
        end,
        releaseInput=function()
            combatInputBlocked=true; drag.buttons=0
            TouchControls.Cancel()
            pointer:SetBlocked(Furniture.blocked() or SettingsMenu.IsBlocked() or ForgePanel.IsOpen() or voidInputBlocked)
            pointer.attackArmed,pointer.skipLook=false,true
            if input.focus and not input.minimized then pointer:Resume() end
        end})
    M.weaponGesture=weaponGesture_
    local tailMaterial=Material:new()
    arrowTailMaterial_=tailMaterial
    tailMaterial:SetTechnique(0,cache:GetResource('Technique','Techniques/NoTextureUnlit.xml'))
    tailMaterial:SetShaderParameter('MatDiffColor',Variant(Color(.65,.70,.65,1)))
    for i=1,12 do
        local node=scene_:CreateChild('CombatArrow_'..i)
        node.enabled=false
        local tails={}
        for j=1,4 do
            local tail=node:CreateChild('tail_'..j)
            local mesh=tail:CreateComponent('StaticModel')
            mesh:SetModel(cache:GetResource('Model','Models/Box.mdl')); mesh:SetMaterial(tailMaterial)
            tail.scale=Vector3(.022-(j-1)*.004,.022-(j-1)*.004,.09)
            tails[j]=tail
        end
        arrowNodes_[i]={node=node,tails=tails}
    end
    combatEnvironment_=EnvironmentDamage.New({world=world_,cast=CombatCast,timeObject=Puzzles.FindByVolume,
        feedback=CombatFeedback,trace=CombatEnvironmentTrace,
        markHit=function(pos) M.sigils:MarkHit(pos) end,
        hitTree=function(hit,feet,serial)
            if not Resources.available() then return false end
            local handled,message=Resources.live:HitTree(hit,feet,serial)
            if message then CombatHUD.Say(message,1.7) end
            return handled
        end})
    bowArrowTrailFx_=BowArrowTrailFx.New(scene_)
    combatArrows_=Projectile.New({scene=scene_,enemies=CombatEnemies,cast=CombatCast,log=CombatState.Log,audio=combatAudioPort,
        hit=function(...) combatMoves_:Feedback(...) end,wallHit=CombatArrowEnvironment,
        draw=function(p,visible)
            local entry=arrowNodes_[p.index]
            entry.node.enabled=visible
            combatRig_:DrawArrow(p,visible)
            if bowArrowTrailFx_ then BowArrowTrailFx.Draw(bowArrowTrailFx_,p,visible) end
            if p==bowBolt_ and p.serial==bowBoltSerial_ then
                if visible and not p.embedded then combatRig_:BoltSample(p.renderPos or p.pos)
                else combatRig_:BoltEnd();bowBolt_=nil end
            end
            if visible then
                entry.node.position=Vector3.ZERO
                local current=p.renderPos or p.pos
                for j,tail in ipairs(entry.tails) do
                    tail.enabled=not p.embedded and j<=p.historyCount
                    if tail.enabled then
                        local previous=p.history[(p.historyWrite-j)%4+1]
                        local delta=current-previous
                        local distance=math.min(.15,delta:Length())
                        if distance<.001 then tail.enabled=false
                        else
                            tail.position=current-delta:Normalized()*(distance*.5)
                            tail:SetDirection(delta:Normalized())
                            local width=(p.critical and .014 or .007)*(1-(j-1)*.18)
                            tail.scale=Vector3(width,width,distance)
                        end
                        current=previous
                    end
                end
            end
        end})
    ---@type table<string,string>
    local bossSounds={break_seal='colossus_break_seal',rumble='colossus_rumble',rise='colossus_rumble',
        stomp='colossus_stomp',slam='colossus_stomp',charge_hit='colossus_charge_hit',
        roar='colossus_roar',slow='colossus_slow',parry='colossus_parry'}
    ---@type table<string,string>
    local bossCueNames={T0='break_seal',stomp_active='stomp',slam_impact='slam',
        charge_crash='charge_hit',spear='slow',spear_parry='parry'}
    combatEnemies_=EnemySpawner.NewMainline(scene_,world_,Terrain,{
        CanBreakSeal=function() return Puzzles.steps.awake==true end,
        BossCue=function(name,boss)
            -- Attack names mark telegraphs; impact feedback belongs to contact cues.
            if name=='stomp' or name=='slam' then return end
            name=bossCueNames[name] or name
            combatCamera_:BossCue(name)
            local sound=bossSounds[name]
            if sound then combatAudioPort.Play(sound,{pos=boss.position}) end
            local frames=(name=='parry' or name=='charge_hit' or name=='slam') and 8
                or (name=='break_seal' or name=='stomp') and 4 or 0
            if frames>0 then
                combatMoves_.hitstop=math.max(combatMoves_.hitstop,frames/60)
                boss.hitStop=math.max(boss.hitStop or 0,frames/60)
            end
            if name=='break_seal' then
                RefreshObjective()
                Banner('中央圣像 · 封印破碎，巨兽正在苏醒',4)
            elseif name=='awake' or name=='reset' then
                RefreshObjective()
            elseif name=='victory' then
                RefreshObjective()
                Banner('中央圣像 · 巨兽已被击败',6)
                CombatHUD.Say('巨兽已被击败 · 时之遗迹重归宁静',6)
            end
        end,
        PlayerPos=function() return nomi_:Position() end,
        CompanionPos=function() return M.companion and M.companion.mode==3 and M.companion.position end,
        DamageCompanion=function(info) if M.companion then M.companion:Protect('companion',info) end end,
        DamagePlayer=function(info)
            Follower.close()
            Furniture.cancel()
            if ForgePanel.IsOpen() then ForgePanel.Close(true) end
            if SettingsMenu.IsBagOpen() then SettingsMenu.Close() end
            return CombatHit.Apply(combatMoves_,info)
        end,
        OnEnemyAggro=function(id)
            Follower.close()
            Furniture.cancel()
            if ForgePanel.IsOpen() then ForgePanel.Close(true) end
            if SettingsMenu.IsBagOpen() then SettingsMenu.Close() end
            if animPreview_.index==0 then CombatState.OnEnemyAggro(id) end
        end,
        OnEnemyDead=function(enemy)
            if Resources.live then Resources.live:SpawnDrop(enemy.kind,enemy.position,nomi_.safePos) end
            combatMoves_.target=enemy
            if ForgePanel.IsOpen() then ForgePanel.Close(true) end
            local _,message=WeaponStore.RewardKill(combatRig_)
            CombatHUD.Say(enemy.boss and ('中央圣像 · 巨兽已被击败\n'..(message or '')) or message,enemy.boss and 6 or 2.5)
            if enemy.boss then RefreshObjective() end
        end})
    combatCamera_:SetBoss(combatEnemies_.boss)
    M.bossScreenFX=require('combat.ColossusScreenFX').New(nomi_:CameraNode(),nomi_:Camera())
    M.combat={state=CombatState,moves=combatMoves_,enemies=combatEnemies_,anim=combatAnim_,arrows=combatArrows_}
    combatParticles_=combatEnemies_:GetParticlePool()
    CombatSettings.RegisterQuality('combat-presentation',function(profile)
        combatLowQuality_=profile.quality=='low'
        combatParticles_:SetLimit(combatLowQuality_ and 32 or 64)
        CombatAudio.SetQuality(combatLowQuality_ and 'low' or 'mid')
    end)
end

function Furniture.available()
    return M.region=='home' and M.placement~=nil and not M.placement.visiting and combatRig_~=nil
        and OnFoot() and not combatMoves_.dead and not CombatState.Engaged()
        and not M.leaveArena and not M.waitArenaRelease and not travelJob
        and not voidInputBlocked and not VoidRewind.IsActive() and input.focus and not input.minimized
        and not OpeningSequence.IsActive() and not DialogueBox.IsActive() and animPreview_.index==0
        and not WorldMap.IsOpen() and not Follower.ownsPresentation() and not ForgePanel.IsOpen()
        and not SettingsMenu.IsBlocked() and not WeaponWheel.IsBlocked() and not TouchControls.menuOpen
end

function Furniture.release()
    -- Keep world input blocked through the pointer or keyboard event that closed the panel.
    if Furniture.releaseFrame==true then return end
    Furniture.releaseFrame=true
    drag.buttons=0
    TouchControls.Cancel()
    pointer:SetBlocked(true)
end

function Furniture.exitPlacement()
    if M.placement and M.placement.active then M.placement:Exit() end
end

function Furniture.cancel()
    if Furniture.panel.IsOpen() then Furniture.panel.Close(true) end
    Furniture.exitPlacement()
end

function Furniture.canPlace()
    local id=M.placement and M.placement.selected
    local stock=combatRig_ and combatRig_.config.progress.furniture
    return id~=nil and stock~=nil and (stock[id] or 0)>0
end

function Furniture.place(id)
    -- The panel releases its handlers before invoking this callback.
    Furniture.release()
    local placement=M.placement
    if not Furniture.available() or not nomi_.cc.onGround then return false,'请在家园地面开始布置' end
    return placement:Enter(id)
end

function Furniture.open()
    if Furniture.blocked() then return end
    if M.region~='home' then
        CombatHUD.Say('回到家园小岛后才能布置家具',1.6)
        return
    end
    if not Furniture.available() or not nomi_.cc.onGround then
        CombatHUD.Say('请脱离警戒、回到地面后打开制作目录',1.6)
        return
    end
    Furniture.resumePointer,Furniture.restoreLock=pointer:IsEnabled(),mouseLocked
    Furniture.exitPlacement()
    TouchControls.Cancel()
    drag.buttons=0
    pointer:SetBlocked(true)
    nomi_.vel=Vector3.ZERO
    nomi_.cc.desiredVelocity=Vector3.ZERO
    caster_.charging,caster_.charge,caster_.castAnim=false,0,0
    Furniture.panel.Open({rig=combatRig_,place=Furniture.place,close=Furniture.release,available=Furniture.available})
    if not Furniture.panel.IsOpen() then Furniture.release() end
    TouchControls.Sync()
end

Furniture.releaseKeys={KEY_W,KEY_A,KEY_S,KEY_D,KEY_SHIFT,KEY_SPACE,KEY_1,KEY_2,KEY_3,KEY_P,
    KEY_E,KEY_R,KEY_Q,KEY_F,KEY_TAB,KEY_C,KEY_B,KEY_G,KEY_L,KEY_M,KEY_U,KEY_Z,KEY_H,KEY_F8,KEY_F10,
    KEY_ESCAPE,KEY_RETURN,KEY_KP_ENTER,KEY_DELETE,KEY_BACKSPACE,KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN}

function Furniture.update()
    if Furniture.panel.IsOpen() then
        if not Furniture.available() or not nomi_.cc.onGround then Furniture.cancel() end
        return
    end
    if Furniture.releaseFrame==nil then return end
    if Furniture.releaseFrame then Furniture.releaseFrame=false; return end
    if input.numTouches>0 or input:GetMouseButtonDown(MOUSEB_LEFT) or input:GetMouseButtonDown(MOUSEB_RIGHT)
        or input:GetMouseButtonDown(MOUSEB_MIDDLE) then return end
    for _,key in ipairs(Furniture.releaseKeys) do
        if input:GetKeyDown(key) or input:GetKeyPress(key) then return end
    end
    Furniture.releaseFrame=nil
    pointer:SetBlocked(voidInputBlocked or SettingsMenu.IsBlocked() or WorldMap.IsOpen() or ForgePanel.IsOpen()
        or Follower.ownsPresentation() or WeaponWheel.IsBlocked() or DialogueBox.IsActive())
    if (Furniture.resumePointer or (M.placement and M.placement.active)) and not TouchInput.IsEnabled() then
        pointer:Resume()
        if Furniture.restoreLock and not isWeb and pointer:IsEnabled() then input:SetMouseMode(MM_RELATIVE) end
    end
    Furniture.resumePointer,Furniture.restoreLock=nil,nil
end

function Furniture.key(key,repeated)
    if key==KEY_U then
        if not repeated then Furniture.open() end
        return true
    end
    local placement=M.placement
    if not placement or not placement.active then return false end
    if key==KEY_ESCAPE then
        if not repeated then Furniture.exitPlacement() end
    elseif key==KEY_DELETE or key==KEY_BACKSPACE then
        placement:Key(key,repeated)
    elseif key==KEY_R or key==KEY_RETURN then
        if Furniture.canPlace() then placement:Key(key,repeated)
        elseif key==KEY_RETURN and not repeated then CombatHUD.Say('打开制作目录选择可用家具',1.6) end
    end
    return true
end

function IslandFlight.BuildHome(inFlight)
    HomeIsland.GetHouseOccupants=function()
        if not M.rig or (M.companion and M.companion.position) then return nomi_:Position(),{} end
        local root=M.rig.root.worldPosition
        local bounds={{base=root,radius=.65*M.rig.size,height=.2}}
        local rotation=Quaternion(M.ctrl.loco.yaw,Vector3.UP)
        for _,ball in ipairs(M.dragonWorld.hull) do
            local center=root+rotation*ball.offset
            bounds[#bounds+1]={base=Vector3(center.x,center.y-ball.radius,center.z),
                radius=ball.radius,height=2*ball.radius}
        end
        return nomi_:Position(),bounds
    end
    travelJob=HomeIsland.BeginBuild(world_,scene_,M.dayNight)
    travelJob.inFlight=inFlight
    if M.startup and M.startup.loading then
        M.startup.loading.Start('home')
        M.startup.loading.Set('expand', 0.25, '正在展开家园小岛…')
    end
end

function IslandFlight.EnterRegion(region,destination)
    if M.treeIsland then HomeIsland.ClearRipples(M.treeIsland.water) end
    HomeIsland.ClearRipples()
    if region~=M.region then HomeIsland.ReleaseReflection() end
    if region~='home' then
        HomeIsland.SetWindowLightingActive(false)
    end
    M.region=region
    nomi_.fallbackPos,nomi_.safePos=destination,destination
    nomi_.safeT=0
    if region=='tree' and combatEnemies_ and combatEnemies_.boss and combatEnemies_.boss.dead then
        Terrain.tree.SetBurning(true)
    end
    if region=='home' then
        if not M.placement then
            M.placement=require('ruins.HomePlacement').New(world_,scene_,HomeIsland,{
                available=Furniture.available,
                rig=function() return combatRig_ end,
                touch=TouchInput.IsEnabled,
                occupants=function()
                    local player,others=HomeIsland.GetHouseOccupants()
                    if M.companion and M.companion.position then
                        others[#others+1]={base=M.companion.position,radius=.36,height=1.7}
                    end
                    return player,others
                end,
                player=function() return nomi_:Position() end,
                aim=function()
                    local camera=nomi_:CameraNode()
                    return world_:RaycastSingle(Ray(camera.worldPosition,camera.worldDirection),28,1)
                end,
                say=function(s) CombatHUD.Say(s,1.6) end,
            })
        end
        M.placement:Restore()
    end
    M.dayNight:SetInnAmbient(region=="tree")
    RefreshObjective()
end

-- Check the collision-resolved root. Keep the rider, altitude and velocity
-- intact when another island's HUD, lighting and respawn point take over.
function IslandFlight.Update()
    local loco=M.ctrl.loco
    local x,z=loco.pos.x,loco.pos.z
    if not Terrain.home then
        if x<HomeIsland.x-175 then IslandFlight.homeFailed=false end
        if x>=HomeIsland.x-155 and not IslandFlight.homeFailed and not travelJob then
            IslandFlight.BuildHome(true)
        end
    end
    local region,entrance,nest
    if M.region~='ruins' and x*x+z*z<=Terrain.HALF^2 then
        region,entrance,nest='ruins',Terrain.EntrancePosition(),M.DRAGON_POS
    elseif M.region~='tree' and Terrain.tree.Contains(x,z) then
        region,entrance,nest='tree',Terrain.tree.EntrancePosition(),Terrain.tree.DragonLandingPosition()
    elseif M.region~='home' and Terrain.home and HomeIsland.Contains(x,z) then
        region,entrance,nest='home',HomeIsland.EntrancePosition(),HomeIsland.DragonLandingPosition()
    end
    if region then
        M.ride.wander.center=nest
        IslandFlight.EnterRegion(region,entrance)
    end
    if IslandFlight.goal then
        local home=IslandFlight.goal=='home'
        local dest,label
        if home then dest,label=HomeIsland.DragonLandingPosition(),'家园龙台'
        elseif IslandFlight.goal=='tree' then dest,label=Terrain.tree.DragonLandingPosition(),'神木石台'
        else dest,label=Terrain.EntrancePosition(),'遗迹南门' end
        local dx,dz=dest.x-x,dest.z-z
        local distance=math.sqrt(dx*dx+dz*dz)
        -- Skirt the southern edge of the ruins on the longer homeward leg.
        if home and x<Terrain.HALF then dx,dz=Terrain.HALF+16-x,-110-z end
        local angle=(math.deg(math.atan(dx,dz))-loco.yaw+180)%360-180
        local heading=angle>12 and '向右转' or angle< -12 and '向左转' or '直飞'
        if not loco.airborne and distance<12 then
            heading=TouchInput.IsEnabled() and '落稳后点下龙' or '落稳后按 F 下龙'
        elseif not loco.airborne then
            heading=TouchInput.IsEnabled() and '点起飞' or '按 Space 起飞'
        elseif distance<45 and loco.speed>7 then
            heading=TouchInput.IsEnabled() and '下拉摇杆减速' or '按住 S 减速'
        elseif distance<10 then
            heading=TouchInput.IsEnabled() and '点降落' or '按 L 降落'
        end
        return ('%s · %d 米 · %s'):format(label,math.floor(distance+.5),heading)
    end
end

local function TravelToRegion(region)
    if not OnFoot() then return false,'先下龙，再启程' end
    if CombatState.Engaged() or combatMoves_.dead then return false,'脱离战斗后可启程' end
    if voidInputBlocked or not nomi_.cc.onGround then return false,'请先回到地面' end
    if travelJob then return false,'正在展开小岛…' end
    Furniture.cancel()
    local destination,yaw
    if region=='home' then
        if not Terrain.home then
            IslandFlight.BuildHome(false)
            return false,'正在展开家园小岛…'
        end
        destination=HomeIsland.EntrancePosition()
        yaw=-28
    elseif region=='tree' then
        local TreeIsland = Terrain.tree or require("ruins.TreeIsland")
        if not Terrain.tree then
            if not M.treeIsland and WorldMap.IsOpen() then
                travelJob=TreeIsland.BeginBuild(world_,scene_,TreeIsland.origin)
                if M.startup and M.startup.loading then
                    M.startup.loading.Start('tree')
                    M.startup.loading.Set('expand', 0.25, '正在展开神木岛…')
                end
                return false,'正在展开神木岛…'
            end
            M.treeIsland=M.treeIsland or TreeIsland.Build(world_,scene_,TreeIsland.origin)
            TreeIsland.field=M.treeIsland.field
            Terrain.tree=TreeIsland
            if scene_ and world_ then
                local island=M.treeIsland
                island.zone,island.onHeat,island.onObjective=M.zone,HUD.SetHeat,RefreshObjective
                island.onDamage=function(n) combatMoves_:ApplyHeat(n) end
                island.onClue=function(line) Banner('巨龙：'..line,10) end
                local TreeWarm=require('ruins.TreeWarmLayout')
                local flies=CombatSettings.GetProfile().fireflies or 0
                island.flies=TreeWarm.Fireflies(scene_,island,math.min(110,flies*2))
                TreeIsland.Burning.Init(scene_,island)
            end
            RenderBudget.Apply(scene_)
        end
        destination=TreeIsland.EntrancePosition()
        yaw=0
    elseif region=='ruins' then
        destination=Terrain.EntrancePosition()
        yaw=0
    else
        return false,'未知的目的地'
    end
    if not nomi_:TeleportToSafeGround(destination,yaw) then return false,'此落点暂不可用' end
    if M.companion then M.companion.morph:Cancel() end
    Follower.close()
    if M.ride then
        M.ride.pos=destination
        M.ride.vy,M.ride.speed=0,0
        M.ride.locked=not M.dragonAwake and region=='ruins'
    end
    if M.ctrl then
        local nest=region=='home' and HomeIsland.DragonLandingPosition()
            or (region=='tree' and Terrain.tree.DragonLandingPosition() or M.DRAGON_POS)
        M.ctrl.loco.arenaX=region=='home' and HomeIsland.x or (region=='tree' and Terrain.tree.x or 0)
        M.ctrl.loco.arenaZ=region=='home' and HomeIsland.z or (region=='tree' and Terrain.tree.z or 0)
        M.ctrl:Teleport(nest,M.DRAGON_YAW)
        if region=='tree' and (departureStage=='meet' or departureStage=='retry' or departureStage=='changing') then
            if departureStage=='changing' then departureStage='retry' end
            M.ride.locked=departureStage=='meet'
            M.companion:Appear(nest,0)
        else
            M.dragonWorld:Dock(nest, M.DRAGON_YAW)
        end
        M.ride.wander.center=nest
        M.ride.aiOff=region=='home' or region=='tree' or not M.settled
        M.ctrl.input.move,M.ctrl.input.turn=0,0
        if M.ctrl.state=='WALK' then M.ctrl:Request('IDLE') end
    end
    combatArrows_:Clear()
    if M.dragonWorld then M.dragonWorld:SetCourtHidden(region=='ruins' and not M.dragonAwake) end
    IslandFlight.EnterRegion(region,destination)
    TouchControls.Cancel()
    TouchControls.Sync()
    return true
end
local function AdvanceIslandTravel()
    local region,inFlight=travelJob.region,travelJob.inFlight
    -- Complete the parked dragon behind the island loading screen.
    local ready,err=M.dragonWorld:StepVisuals()
    if not ready and not err then return end
    local done,result
    if err then travelJob:Cancel() else done,err,result=travelJob:Step() end
    if err then
        travelJob=nil
        if M.startup and M.startup.loading and M.startup.loading.IsActive() then M.startup.loading.Stop() end
        print(region..' island build failed: '..tostring(err))
        if inFlight then
            IslandFlight.homeFailed=true
            caster_:Say('家园载入中断，飞离后再靠近可重试',4)
        else WorldMap.SetNotice('载入中断，点小岛重试') end
    elseif done then
        travelJob=nil
        if region=='tree' then
            M.treeIsland=result
        else
            Terrain.home=HomeIsland
            M.ctrl.loco.flightBounds.maxX=HomeIsland.x+140
            RenderBudget.Apply(scene_)
        end
        if not inFlight then
            local ok,why=TravelToRegion(region)
            if ok then WorldMap.Close() else WorldMap.SetNotice(why) end
        end
        if M.startup and M.startup.loading and M.startup.loading.IsActive() then M.startup.loading.Stop() end
        TouchControls.Cancel()
        TouchControls.Sync()
    else
        if M.startup and M.startup.loading and M.startup.loading.IsActive() then
            M.startup.loading.Set('building', 0.65, '正在生成' .. (region == 'tree' and '苍翠神木' or '家园浮岛') .. '…')
        end
    end
end
M.TravelToRegion=TravelToRegion -- 验证脚本直达区域
local function OpenWorldMap()
    if travelJob then return end
    if Furniture.blocked() or (M.placement and M.placement.active) or Follower.ownsPresentation() then return end
    if voidInputBlocked or combatMoves_.dead or SettingsMenu.IsBlocked() or ForgePanel.IsOpen()
        or WeaponWheel.IsBlocked() or animPreview_.index>0 then return end
    if weaponGesture_ then weaponGesture_:ForceClose('map') end
    TouchControls.Cancel();pointer:SetBlocked(true);drag.buttons=0
    local done,total=WeaponStore.RuinsExploration(combatRig_.config.progress)
    WorldMap.Open(HUD.root,M.region,TravelToRegion,function()
        if travelJob then travelJob:Cancel();travelJob=nil end
        TouchControls.Cancel();combatInputBlocked=true;pointer:SetBlocked(false);pointer:Release('map-close');pointer:Resume()
    end,TouchInput.IsEnabled(),('遗迹探索 %d/%d'):format(done,total),
        M.region=='tree' and Terrain.tree.IsBurning() and M.treeIsland.fireClue and 'home' or nil)
end
local function CanOpenWeaponBag()
    if M.leaveArena or Furniture.blocked() or (M.placement and M.placement.active) then return false end
    return OnFoot() and not Follower.ownsPresentation() and nomi_.cc.onGround and not combatMoves_.dead
        and input.focus and not input.minimized
        and not CombatState.Engaged() and not voidInputBlocked
        and not WorldMap.IsOpen() and not ForgePanel.IsOpen() and not WeaponWheel.IsBlocked()
        and animPreview_.index==0
end
local function AttachTouchControls()
    local touchState={}
    local cooldown = {}
    for _,sp in ipairs(Spells.SPELLS) do cooldown[sp.id]=sp.cooldown end
    TouchControls.Attach(HUD.root,function()
        local ride,ctrl=M.ride,M.ctrl
        touchState.mounted,touchState.mounting=not OnFoot(),ride and ride.mode=="mounting"
        touchState.airborne,touchState.gliding=ctrl and ctrl.loco.airborne,ctrl and ctrl.state=="GLIDE"
        touchState.furnitureBlocked=Furniture.blocked()
        touchState.blocked=touchState.furnitureBlocked or Follower.ownsPresentation() or voidInputBlocked
            or ForgePanel.IsOpen() or WeaponWheel.IsBlocked() or WorldMap.IsOpen()
            or OpeningSequence.IsActive() or DialogueBox.IsActive()
        touchState.breathActive=M.stream and M.stream.active
        touchState.skillLeft=math.max(0,(M.weaponSkillReadyAt or 0)-time_)
        touchState.skillTotal=M.WEAPON_SKILL_COOLDOWN
        touchState.skillFlash=M.weaponSkillReadyAt and M.weaponSkillReadyAt>0 and time_>=M.weaponSkillReadyAt and time_-M.weaponSkillReadyAt<.25
        touchState.noSpells=not CombatState.CanUseTime()
        touchState.noSkill=touchState.noSpells and not CombatState.CanUseWeaponSkill(combatMoves_ and combatMoves_:BasicActive())
        touchState.readyFlash,touchState.aggro=CombatState.ReadyFlash(),CombatState.Engaged()
        touchState.unifiedSelection=true
        touchState.combat,touchState.weapon=CombatState.InCombat(),CombatState.GetWeapon()
        local boss=M.region=='ruins' and combatEnemies_ and combatEnemies_.boss or nil
        touchState.bossQTE=boss~=nil and not boss.dead and boss.qte~=nil and boss.qte.active==true
        touchState.combatCharge=combatMoves_ and combatMoves_.charge or 0
        touchState.sprinting=foot_ and foot_:IsSprinting()
        touchState.canMount=ride~=nil and not M.companion.morph.active and not ride.locked and ride.mode=="free" and ride.onGround and ride:NearDragon()<3.6
        touchState.cool,touchState.cooldown,touchState.charging=caster_.cool,cooldown,caster_.charging
        touchState.charge=caster_.charging and caster_.charge or 0
        touchState.placing=M.region=='home' and M.placement~=nil and M.placement.active==true
        touchState.placeHint=touchState.placing and M.placement.hint or nil
        touchState.canPlace=touchState.placing and Furniture.canPlace()
        return touchState
    end,function(on)
        if not Furniture.blocked() then pointer:Release("touch-mode") end
        drag.buttons=0
        caster_.charging,caster_.charge=false,0
    end,function()
        if foot_ then foot_:Cancel('touch-cancel') end
        combatInputBlocked=true
        local selecting=weaponGesture_ and (weaponGesture_:IsOpen() or weaponGesture_.committing or weaponGesture_.closing or WeaponWheel.IsBlocked())
        if not selecting and combatMoves_ and not combatMoves_.dead and combatMoves_.clip~='getup' then combatMoves_:Cancel('touch-clear') end
        caster_.charging,caster_.charge=false,0
        if M.stream then M.stream:Stop(true) end
    end)
    TouchControls.onMap=OpenWorldMap
    TouchControls.onHome=Furniture.open
    local placeKeys={catalog=KEY_U,rotate=KEY_R,place=KEY_RETURN,remove=KEY_DELETE,exit=KEY_ESCAPE}
    TouchControls.onPlacement=function(act)
        local key=placeKeys[act]
        if key and not Furniture.blocked() and M.placement and M.placement.active then
            Furniture.key(key,false)
        end
    end
    local rideHUD={}
    HUD.SetInputBlocker(Furniture.blocked)
    HUD.SetRideState(function()
        local ctrl=M.ctrl
        rideHUD.mounted=not OnFoot()
        rideHUD.airborne=rideHUD.mounted and ctrl~=nil and ctrl.loco.airborne==true
        rideHUD.gliding=rideHUD.mounted and ctrl~=nil and ctrl.state=="GLIDE"
        rideHUD.breath=M.stream~=nil and M.stream.active==true
        return rideHUD
    end)
    VoidRewind.Attach(HUD.root)
    DebugLog.RegisterProbe('Ruins',function()
        local pieces=0
        for _,object in ipairs(Puzzles.list) do pieces=pieces+#object.pieces end
        return {volumes=world_:GetVolumeCount(),pieces=pieces,particles=fx_.motesB:Count()+fx_.motesG:Count(),awake=M.dragonAwake}
    end)
    PerformanceHUD.Attach(HUD.root)
    local resumePointer,restoreLock
    -- The settings overlay follows the active viewport while its owning menu
    -- retains the current page, pointer subscriptions and release latch.
    M.settingsLayer=require('urhox-libs/UI').Panel{position='absolute',left=0,top=0,
        width='100%',height='100%',pointerEvents='box-none'}
    HUD.root:AddChild(M.settingsLayer)
    SettingsMenu.Attach(M.settingsLayer,function(blocked)
        if M.leaveArena then return end
        if blocked then resumePointer,restoreLock=pointer:IsEnabled(),mouseLocked end
        if blocked and weaponGesture_ then weaponGesture_:ForceClose('settings') end
        pointer:SetBlocked(blocked or Furniture.blocked() or voidInputBlocked or WorldMap.IsOpen()
            or ForgePanel.IsOpen() or Follower.ownsPresentation() or WeaponWheel.IsBlocked())
        if not blocked and resumePointer and not pointer.blocked then
            pointer:Resume()
            if restoreLock and pointer:IsEnabled() and not isWeb and not TouchInput.IsEnabled() then input:SetMouseMode(MM_RELATIVE) end
        end
        TouchControls.Cancel()
        drag.buttons=0
        caster_.charging,caster_.charge=false,0
        if M.stream then M.stream:Stop(true) end
    end,{
        available=CanOpenWeaponBag,
        unavailable=function() CombatHUD.Say('请脱离警戒并回到地面，再打开背包',1.5) end,
        selection=CombatState.GetSelection,
        progress=function() return combatRig_.config.progress end,
        equip=function(class,id)
            if not CanOpenWeaponBag() then return false,'请脱离警戒后换装' end
            local ok,message=WeaponStore.Forge(combatRig_,class,'select',id)
            return ok,ok and '已装备' or message
        end,
        equipImprint=function(class,id)
            if not CanOpenWeaponBag() then return false,'请脱离警戒后换装' end
            local ok,message=WeaponStore.Forge(combatRig_,class,'imprint',id)
            return ok,ok and '已装备' or message
        end,
    },M)
end

-- ---------------------------------------------------------------- 启动
do
-- Startup-only closure leaves no additional locals alive in the module chunk.
local function StartSceneNow(onReady)
    M.region,Terrain.home='tree',nil
    IslandFlight.goal,IslandFlight.homeFailed=nil,nil
    time_,farView=0,false
    M.mounted,M.roared,M.spread,M.settled,M.wakeT=false,false,false,false,0
    M.gateHover,M.gateHoverTarget,M.lastGateHover=0,0,nil
    M.runeK,M.runeTarget,M.lastRuneQ=0,0,nil
    M.aim,M.lastAimSignature,M.nextAimLog=nil,nil,nil
    M.fake,M.fakePress,M.forceCamMode=nil,nil,nil
    hudClockMinute,hudClockPhase=nil,nil
    CombatState.ResetIsolation()
    Safe('GC.Start',StartSceneGC)
    voidInputBlocked=false
    combatInputBlocked=false
    M.weaponSkillReadyAt=0
    M.timeSkillCastSerial,M.fakeShatterHeld=nil,nil
    TouchInput.Detect()
    -- 引擎的自动点击重锁没有 UI / pending 过滤；接管一次，避免两个管理者竞争。
    if not inputTakenOver then
        local uninstall = _G["InputExtensions_Uninstall"]
        if type(uninstall) == "function" then uninstall() end
        inputTakenOver = true
    end
    pointer:Release("start")
    pointer:SetBlocked(OpeningSequence.IsActive() or DialogueBox.IsActive()) -- 开场序幕期间阻止鼠标锁定与提示条干扰

    local t0 = GetTime():GetElapsedTime()
    GroundContact.Reset()
    scene_ = Scene()
    scene_.updateEnabled = false -- No physics/scene updates while the build coroutine yields.
    scene_:CreateComponent("Octree")
    scene_:CreateComponent("DebugRenderer")
    world_ = scene_:CreateComponent("VoxelPhysicsWorld")
    -- 体素结构断裂后由 solver 接管脱离部分：失去下方支撑的上部会
    -- 自动成为动态碎块，使用统一重力下落并与地面碰撞；不要在玩法层把它
    -- 留成静态体积，否则底座被打掉后上半部分会悬空。
    world_:SetGravity(Vector3(0, -9.81, 0))
    world_:SetStressBreakFactor(200.0)
    -- 碎块预算（移动端友好）
    world_.maxFrozenFragments = 220
    world_.maxSpallChunks = 14
    world_.spallChunkVoxels = 3
    world_.spallSpeed = 3.0
    world_.minFragmentVoxels = 4
    world_.debrisMaxAge = 25.0
    world_.damageNoise = 0.45
    world_:SetMeshLodDistance(55.0)
    Pal.Setup(world_)
    SetupLighting()
    Terrain.Build(world_, scene_)
    M.startup.loading.Set("terrain", 0.18, "地形完成，正在生成遗迹结构…")
    ---@type table<string, number[]>
    local ranges = {
        court={.18,.22}, colonnade={.22,.25}, fallen={.25,.27},
        dome={.27,.29}, steles={.29,.31}, parapet={.31,.33}, stairs={.33,.36},
        wall={.36,.60}, hall={.60,.63}, aqueduct={.63,.66},
        vegetation={.66,.94}, floaters={.94,.96},
    }
    local function BuildProgress(stage, completed, total)
        local range = ranges[stage] or {.18,.18}
        local fraction = math.max(0, math.min(1, completed / math.max(1, total)))
        local message = stage == "wall" and "正在生成外城墙…"
            or stage == "vegetation" and "正在生成植被…"
            or stage == "floaters" and "正在布置悬浮碎岩…" or "正在生成遗迹结构…"
        M.startup.loading.Set(stage, range[1] + (range[2]-range[1])*fraction, message)
        M.startup.scheduler.Checkpoint()
    end
    Build.Build(world_, scene_, BuildProgress)
    M.startup.loading.Set("structures", 0.96, "正在准备光照和谜题…")
    M.atmosphere:SetPillarLayout(Build,Terrain.RING_Y) -- intact/broken layout now known
    M.warm = RuinsWarmLayout.Build(scene_, world_) -- 外环草地上的夜间篝火
    Puzzles.Build(world_, scene_)
    -- 碎石堆独立材质也要接收霜冻等全局材质参数
    if Puzzles.gateMaterial ~= nil then M.surfaceMaterials.gateRubble = Puzzles.gateMaterial; GroundContact.Register(Puzzles.gateMaterial) end
    world_:OptimizeBroadPhase()
    Puzzles.On(OnPuzzle)

    -- 同步生成开局首个探索地点：苍翠神木空岛 (神木客栈)
    local TreeIsland = require("ruins.TreeIsland")
    M.treeIsland = TreeIsland.Build(world_, scene_, TreeIsland.origin)
    TreeIsland.field = M.treeIsland.field
    Terrain.tree = TreeIsland
    local island = M.treeIsland
    island.zone, island.onHeat, island.onObjective = M.zone, HUD.SetHeat, RefreshObjective
    island.onDamage = function(n) combatMoves_:ApplyHeat(n) end
    island.onClue = function(line) Banner('巨龙：'..line, 10) end
    local TreeWarm = require('ruins.TreeWarmLayout')
    local flies = CombatSettings.GetProfile().fireflies or 0
    island.flies = TreeWarm.Fireflies(scene_, island, math.min(110, flies * 2))
    TreeIsland.Burning.Init(scene_, island)
    -- 开局处于静谧夜晚客栈，未发生神火灾难
    TreeIsland.SetBurning(false)

    -- 开局初始地点切换为神木岛客栈二楼客房
    nomi_ = Nomi.New(scene_, world_, TreeIsland.GuestRoomPosition(), 180, Terrain, TreeIsland.EntrancePosition()) -- 初始面朝南方阳台大门
    M.dayNight:SetInnAmbient(true)
    -- 环境光专用天空只给 SkyLightCapture 看，主相机排除它。
    nomi_:Camera().viewMask = nomi_:Camera().viewMask & ~DayNight.IBL_VIEW
    if not ForgeShowroom.Active() then renderer:SetViewport(0, Viewport:new(scene_, nomi_:Camera())) end
    fx_ = Spells.NewFX(scene_, nomi_:CameraNode())
    handMotes_=require('dragon.VoxelFX').WorldMotes(fx_.root,'CombatHandMotes',32,'square',true,nomi_:CameraNode())
    M.sigils=Sigil.New(scene_)
    caster_ = Spells.NewCaster({ world = world_, puzzles = Puzzles, scene = scene_, fx = fx_, sigils = M.sigils,
        rewindHouse=HomeIsland.RewindHouse,
        canCast=function(id) return CombatState.CanUseTime() and (id~='shatter' or CombatState.GetSelection()=='time') end,
        enemies=function() return CombatEnemies() end,
        catalystStats=function() return combatRig_:GetStats('time') end,
        spellHit=function(enemy,info) return combatMoves_ and combatMoves_:SpellHit(enemy,info) or false end,
        handPos = function() return nomi_:HandPos() end,
        prepareCast = function(aim) nomi_:PrepareCast(aim) end }) -- 同帧转身与抬手
    combatRig_=WeaponRig.New(scene_,world_,nomi_)
    M.startup.scheduler.Checkpoint(true)
    combatRig_:PrepareInitialVisuals(M.startup.scheduler.Checkpoint)
    Resources.live=Resources.world.New(scene_,world_,{cast=CombatCast,trees=Build.trees,
        fx=require('ruins.RuinsResourceFX').New(scene_),cacheState=Resources.cacheState,
        treeState=function(key) return WeaponStore.TreeStock(combatRig_.config.progress,key) end,
        cutTree=function(key) return WeaponStore.CutTree(combatRig_,key) end,
        wasClaimed=function(key)
            local progress=combatRig_.config.progress
            return Resources.catalog.IsSiteClaimed(progress.siteClaims,key,WeaponStore.NowSeconds())
        end})
    world_:OptimizeBroadPhase()
    do
        local catalyst,err=TimeCatalyst.New(scene_,nomi_:CameraNode())
        if catalyst then
            timeCatalyst_=catalyst
            repeat
                M.startup.scheduler.Checkpoint(true)
            until TimeCatalyst.Step(catalyst) or catalyst.failed
        else print('TimeCatalyst unavailable: '..tostring(err)) end
    end
    nomi_.ignoreAimVolume=IsCombatVisualVolume
    CombatState.Configure({rig=combatRig_,weapon=combatRig_.active,aggro=CombatHasAggro,explicitSelection=true,
        cancel=function(reason)
            if weaponGesture_ and reason~='weapon' and reason~='attack' then weaponGesture_:Interrupt(reason) end
            if reason=='manual' or reason=='aggro' or reason=='quiet' or reason=='weapon' or reason=='attack' or reason=='loadout' then
                TouchControls.CancelActions()
            else TouchControls.Cancel() end
            combatInputBlocked=true
            caster_.charging,caster_.charge,caster_.castAnim=false,0,0
            if M.stream then M.stream:Stop(true) end
        end,
        changed=function(state)
            if state~=CombatState.EXPLORE then
                Safe('Audio.Preload',CombatAudio.Preload)
                fx_.handGlow,fx_.handAcc,fx_.handL.brightness=0,0,0
                fx_.handLight.enabled=false
                handMotes_:Clear(); handMotes_.handAcc=0
            end
        end,
        say=function(text) CombatHUD.Say(text,1.2) end})
    M.combatState=CombatState
    SetupDragon()
    M.companion=M.dragonWorld:BindCompanion(scene_,{
        enemies=CombatEnemies,wall=CombatCast,
        -- 诺米最近命中的目标与距今秒数；伙伴只协助这个目标或逼近诺米的敌人。
        focus=function()
            local target=combatMoves_.target
            if not target or not combatMoves_.targetAt then return nil end
            return target,combatMoves_.age-combatMoves_.targetAt
        end,
        sound=function(cue,p) combatAudioPort.Play(cue,{pos=p,volume=.40,pitch=1.16}) end,
        drop=function(p,filter)
            if Resources.available() then return Resources.live:NearestDrop(p,filter) end
        end,
        claim=function(id,feet,p,filter)
            if not Resources.available() then return false end
            return Resources.live:ClaimDrop(id,feet,p,filter,Resources.grant)
        end,
        say=function(message) CombatHUD.Say(message,1.7) end
    })
    M.companion.mode=4
    M.companion:Appear(TreeIsland.DragonLandingPosition(),0)
    StartCombat()
    nomi_.onVoidReturn=function(pos)
        if weaponGesture_ then weaponGesture_:ForceClose('void') end
        CombatState.Exit('void')
        TouchControls.Cancel()
        caster_.charging,caster_.charge=false,0
        drag.buttons=0
        voidInputBlocked=true -- PC 仍物理按住的键必须松开，不能返回后自动施法/继续跑落崖
        if M.ride then
            M.ride.pos=pos
            M.ride.vy,M.ride.speed=0,0
        end
        if M.stream then M.stream:Stop(true) end
        caster_:Say("时之印记将你带回安全处")
    end
    local function ReturnUnderBlack() nomi_:ReturnFromVoid() end
    local function FinishVoidReturn()
        nomi_.voidReturning=false
        TouchControls.Cancel()
        -- Keep voidInputBlocked until held PC keys/buttons are released.
    end
    nomi_.onVoidFall=function(pos,forced)
        if not VoidRewind.CONFIG.enabled then return false end
        if not forced and (nomi_.cc.onGround or pos.y>=Terrain.RING_Y-VoidRewind.CONFIG.fallDepth
            or nomi_.cc:GetLinearVelocity().y>=-.1) then return false end
        if not VoidRewind.Start(ReturnUnderBlack,FinishVoidReturn) then return false end
        if SettingsMenu.IsOpen() then SettingsMenu.Close() end
        Furniture.cancel()
        voidInputBlocked=true
        if weaponGesture_ then weaponGesture_:ForceClose('void') end
        TouchControls.Cancel()
        Safe('Touch.Sync',TouchControls.Sync)
        caster_.charging,caster_.charge=false,0
        drag.buttons=0
        if M.stream then M.stream:Stop(true) end
        return true
    end

    sleepBase.valid = false
    -- 龙体是纯视觉部件，不让瞄准 Grid 把它当成可破坏场景。
    nomi_.aimMask = 0xffffffff & ~2
    M.scene, M.world, M.puzzles, M.nomiCtl, M.caster, M.fx = scene_, world_, Puzzles, nomi_, caster_, fx_
    -- Quality requires the completed scene, but gameplay stays suspended until loading is gone.
    if onReady then onReady() end
    M.startup.loading.Set("complete", 1.0, "生成完成")
    coroutine.yield() -- Render 100% for a full frame with no gameplay handlers bound.
    M.startup.loading.Stop()
    HUD.Build(Spells.SPELLS)
    AttachTouchControls()
    Resources.attach()
    RefreshObjective()
    -- 预留 12 帧后台实机渲染预热（阴影级联、SkyLightCapture 环境光与暖灯就绪后再允许睁眼入画）
    if OpeningSequence.IsActive() then
        openingWarmupFrames = 12
    else
        OpeningSequence.NotifySceneReady()
    end
    HUD.SetHint(resumeHint .. "  ·  M 地图 · F10 设置 · H 隐藏说明")
    if development then
        M.BindSceneCommands=function(module)
            if Commands then return end
            Commands=module
            animPreview_=Commands.NewPreview()
            Commands.Bind(M,{
                preview=animPreview_,rig=combatRig_,catalyst=timeCatalyst_,cast=CombatCast,
                available=function()
                    return OnFoot() and not voidInputBlocked and not travelJob and not VoidRewind.IsActive()
                        and not combatMoves_.dead and not CombatState.Engaged() and not Follower.ownsPresentation()
                        and not Furniture.blocked() and not ForgePanel.IsOpen() and not WorldMap.IsOpen() and not WeaponWheel.IsBlocked()
                        and not (M.placement and M.placement.active)
                        end,
                blockInput=function(transfer)
                    drag.buttons=0
                    combatInputBlocked=true
                    if transfer then voidInputBlocked=true end
                end,
            })
        end
    end

    SubscribeToEvent("BeginFrame", "Ruins_HandleGCBeginFrame")
    SubscribeToEvent("EndFrame", "Ruins_HandleGCEndFrame")
    SubscribeToEvent("Update", "Ruins_HandleUpdate")
    SubscribeToEvent("PostUpdate", "Ruins_HandlePostUpdate")
    SubscribeToEvent("SceneUpdate", "Ruins_HandleSceneUpdate")
    SubscribeToEvent("MouseButtonDown", "Ruins_HandleMouseDown")
    SubscribeToEvent("MouseButtonUp", "Ruins_HandleMouseUp")
    SubscribeToEvent("MouseMove", "Ruins_HandleMouseMove")
    SubscribeToEvent("TouchBegin", "Ruins_HandleTouchBegin")
    SubscribeToEvent("MouseModeChanged", "Ruins_HandleMouseModeChanged")
    SubscribeToEvent("KeyDown", "Ruins_HandleKeyDown")
    SubscribeToEvent("InputFocus", "Ruins_HandleInputFocus")
    SubscribeToEvent("EnemyAttackCue", "Ruins_HandleEnemyAttackCue")
    scene_.updateEnabled = true
    RUINS = M
    print(string.format("RuinsScene: ready in %.2fs, volumes %d", GetTime():GetElapsedTime() - t0, world_:GetVolumeCount()))
end

function M.CancelStartup()
    local state = M.startup
    if state.receiver then state.receiver:UnsubscribeFromAllEvents() end
    if state.node then state.node:Remove() end
    state.node, state.receiver = nil, nil
    if state.job then state.scheduler.Cancel(state.job); state.job=nil end
end

---@param onReady? fun()
function M.Start(onReady)
    if scene_ or M.startup.job or M.startup.loading.IsActive() then M.Stop() end
    -- 首帧立即进入黑金主视觉标题幕，后台异步构建场景与预热光影
    OpeningSequence.Init(function()
        DialogueBox.Start(DialogueBox.PROLOGUE, function()
            departureStage = "meet"
            pointer:SetBlocked(false)
            pointer:Resume()
            RefreshObjective()
        end)
    end)
    M.startup.loading.Start()
    M.startup.loading.Set("prepare", 0.0, "准备生成时之遗迹…")
    M.startup.job = M.startup.scheduler.New(function()
        -- 先让加载界面完成至少一帧渲染，避免首个体素阶段遮住进度条。
        coroutine.yield()
        StartSceneNow(onReady)
    end, 0.024, 1024) -- Full-screen startup can spend more of each frame building.
    M.startup.node = Node()
    M.startup.receiver = M.startup.node:CreateScriptObject("LuaScriptObject")
    M.startup.receiver:SubscribeToEvent("Update", function(_, _, eventData)
        local dt = eventData and eventData:GetFloat("TimeStep") or 0.016
        if OpeningSequence.IsActive() then OpeningSequence.Update(dt) end
        local job = M.startup.job
        if not job then return end
        M.startup.scheduler.Step(job)
        if job.error then
            print("RuinsScene: async build failed: " .. tostring(job.error))
            -- Cleanup may destroy the UI context; create the error page afterwards.
            M.Stop()
            M.startup.loading.Start()
            M.startup.loading.Error("场景生成失败，请重新打开预览")
        elseif job.done then
            M.CancelStartup()
        end
    end)
    M.startup.receiver:SubscribeToEvent("MouseMove", function(_, _, eventData)
        if OpeningSequence.IsActive() then
            OpeningSequence.OnPointerMove(eventData:GetInt("X"), eventData:GetInt("Y"))
        end
    end)
    M.startup.receiver:SubscribeToEvent("MouseButtonDown", function(_, _, eventData)
        if OpeningSequence.IsActive() and eventData:GetInt("Button") == MOUSEB_LEFT then
            OpeningSequence.Advance(eventData:GetInt("X"), eventData:GetInt("Y"))
        end
    end)
    M.startup.receiver:SubscribeToEvent("TouchBegin", function(_, _, eventData)
        if OpeningSequence.IsActive() then
            OpeningSequence.Advance(eventData:GetInt("X"), eventData:GetInt("Y"))
        end
    end)
    M.startup.receiver:SubscribeToEvent("KeyDown", function(_, _, eventData)
        if OpeningSequence.IsActive() and not eventData:GetBool("Repeat") then
            local k = eventData:GetInt("Key")
            if k == KEY_SPACE or k == KEY_RETURN or k == KEY_E or k == KEY_F then
                OpeningSequence.Advance()
            end
        end
    end)
end
end -- startup closure scope

-- ---------------------------------------------------------------- 输入
-- 拖动走事件中的绝对坐标差，不依赖未锁定时可能被归零的帧级 mouseMove。
---@param eventType string
---@param eventData MouseButtonDownEventData
function Ruins_HandleMouseDown(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease or Furniture.blocked() then return end
    -- 开场标题幕与黑屏序幕优先推进
    if OpeningSequence.IsActive() then
        if eventData:GetInt('Button') == MOUSEB_LEFT then
            OpeningSequence.Advance(eventData:GetInt('X'), eventData:GetInt('Y'))
        end
        return
    end
    -- 剧情对话优先响应推进
    if DialogueBox.IsActive() then
        if eventData:GetInt('Button') == MOUSEB_LEFT then
            DialogueBox.Advance()
        end
        return
    end
    if Follower.open() then
        if not TouchInput.IsEnabled() and eventData:GetInt('Button')==MOUSEB_LEFT then
            local k=PixelDraw.PixelToHUD()
            M.longnuPanel:Down('mouse',eventData:GetInt('X')*k,eventData:GetInt('Y')*k)
        end
        return
    end
    if Follower.ownsPresentation() then return end
    if WorldMap.IsOpen() then
        local button=eventData:GetInt('Button')
        if not TouchInput.IsEnabled() and (button==MOUSEB_LEFT or button==MOUSEB_RIGHT) then
            local k=PixelDraw.PixelToHUD()
            WorldMap.Down(-button,eventData:GetInt('X')*k,eventData:GetInt('Y')*k,button==MOUSEB_LEFT and 'orbit' or 'pan')
        end
        return
    end
    if (weaponGesture_ and WeaponWheel.IsBlocked()) or voidInputBlocked or SettingsMenu.IsBlocked() or ForgePanel.IsOpen() or TouchInput.IsEnabled() then return end
    local button = eventData:GetInt("Button")
    if button ~= MOUSEB_LEFT and button ~= MOUSEB_RIGHT and button ~= MOUSEB_MIDDLE then return end
    -- 正常 HUD 全部是展示层；只有打开调试面板时才禁止玩法拖动。
    if not mouseLocked then
        drag.buttons = drag.buttons | (1 << button)
        drag.x, drag.y = eventData:GetInt("X"), eventData:GetInt("Y")
        drag.distance, drag.samples = 0, 0
        if DebugLog.enabled then DebugLog.Log("Ruins","RuinsInput: drag begin button=%d pos=%d,%d focus=%s", button, drag.x, drag.y, tostring(input.focus)) end
    end
    pointer:Resume()
end

---@param eventType string
---@param eventData MouseMoveEventData
function Ruins_HandleMouseMove(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease or Furniture.blocked() then return end
    if OpeningSequence.IsActive() then
        OpeningSequence.OnPointerMove(eventData:GetInt('X'), eventData:GetInt('Y'))
        return
    end
    if DialogueBox.IsActive() then return end
    if Follower.open() then
        if not TouchInput.IsEnabled() then
            local k=PixelDraw.PixelToHUD()
            M.longnuPanel:Move('mouse',eventData:GetInt('X')*k,eventData:GetInt('Y')*k)
        end
        return
    end
    if Follower.ownsPresentation() then return end
    if WorldMap.IsOpen() then
        if not TouchInput.IsEnabled() then
            local k=PixelDraw.PixelToHUD()
            local x,y=eventData:GetInt('X')*k,eventData:GetInt('Y')*k
            WorldMap.Move(-MOUSEB_LEFT,x,y);WorldMap.Move(-MOUSEB_RIGHT,x,y)
        end
        return
    end
    if (weaponGesture_ and WeaponWheel.IsBlocked()) or voidInputBlocked or SettingsMenu.IsBlocked() or ForgePanel.IsOpen() or TouchInput.IsEnabled() then return end
    if mouseLocked or nomi_ == nil or drag.buttons == 0 then return end
    local x, y = eventData:GetInt("X"), eventData:GetInt("Y")
    local dx, dy = x - drag.x, y - drag.y
    drag.x, drag.y = x, y
    if dx == 0 and dy == 0 then return end
    if animPreview_.index>0 then
        animPreview_.orbit=Clamp((animPreview_.orbit or 0)+dx*.12,-25,25)
    else nomi_:Look(dx, dy, 0.12*combatLookScale_) end
    drag.distance = drag.distance + math.abs(dx) + math.abs(dy)
    drag.samples = drag.samples + 1
    if drag.samples == 1 then
        if DebugLog.enabled then DebugLog.Log("Ruins","RuinsInput: drag move delta=%d,%d yaw=%.2f", dx, dy, nomi_.camYaw) end
    end
end

---@param eventType string
---@param eventData MouseButtonUpEventData
function Ruins_HandleMouseUp(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease or Furniture.blocked() then return end
    if DialogueBox.IsActive() then return end
    if Follower.open() then
        if not TouchInput.IsEnabled() and eventData:GetInt('Button')==MOUSEB_LEFT then
            local k=PixelDraw.PixelToHUD()
            M.longnuPanel:Up('mouse',eventData:GetInt('X')*k,eventData:GetInt('Y')*k)
        end
        return
    end
    if Follower.ownsPresentation() then return end
    if WorldMap.IsOpen() then
        if not TouchInput.IsEnabled() then
            local k=PixelDraw.PixelToHUD()
            WorldMap.Up(-eventData:GetInt('Button'),eventData:GetInt('X')*k,eventData:GetInt('Y')*k)
        end
        return
    end
    if (weaponGesture_ and WeaponWheel.IsBlocked()) or SettingsMenu.IsBlocked() or ForgePanel.IsOpen() then return end
    if TouchInput.IsEnabled() then return end
    local button = eventData:GetInt("Button")
    local bit = 1 << button
    if drag.buttons & bit == 0 then return end
    drag.buttons = drag.buttons & (~bit)
    if DebugLog.enabled then DebugLog.Log("Ruins","RuinsInput: drag end samples=%d distance=%d", drag.samples, drag.distance) end
    -- 纯点击才申请锁定；拖动途中不切换模式，否则失败请求会破坏绝对坐标输入。
    if button == MOUSEB_LEFT and drag.distance < 4 then pointer:Click(false) end
end

function Ruins_HandleTouchBegin(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease or Furniture.blocked() then return end
    if OpeningSequence.IsActive() then
        OpeningSequence.Advance(eventData:GetInt('X'), eventData:GetInt('Y'))
        return
    end
    if DialogueBox.IsActive() then
        DialogueBox.Advance()
        return
    end
end

---@param eventType string
---@param eventData MouseModeChangedEventData
function Ruins_HandleMouseModeChanged(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease then return end
    if TouchInput.IsEnabled() then return end
    pointer:ModeChanged(eventData:GetInt("Mode") == MM_RELATIVE, eventData:GetBool("MouseLocked"))
end

---@param eventType string
---@param eventData KeyDownEventData
function Ruins_HandleKeyDown(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease or Furniture.blocked() then return end
    local mapKey=eventData:GetInt('Key')
    local repeated=eventData:GetBool('Repeat')
    -- 开场标题幕与黑屏序幕按键推进
    if OpeningSequence.IsActive() then
        if not repeated and (mapKey == KEY_SPACE or mapKey == KEY_RETURN or mapKey == KEY_E or mapKey == KEY_F) then
            OpeningSequence.Advance()
        end
        return
    end
    -- 剧情对话按键推进 (空格/回车/E/F)
    if DialogueBox.IsActive() then
        if not repeated and (mapKey == KEY_SPACE or mapKey == KEY_RETURN or mapKey == KEY_E or mapKey == KEY_F) then
            DialogueBox.Advance()
        end
        return
    end
    if SettingsMenu.IsBlocked() then
        if SettingsMenu.IsOpen() then
            if not repeated and (mapKey==KEY_F10 or (mapKey==KEY_B and SettingsMenu.IsBagOpen())) then SettingsMenu.Close()
            else SettingsMenu.Key(mapKey,repeated) end
        end
        return
    end
    if Follower.ownsPresentation() then
        if Follower.open() then M.longnuPanel:Key(mapKey,repeated) end
        return
    end
    if M.placement and M.placement.active and Furniture.key(mapKey,repeated) then return end
    if mapKey==KEY_F and M.longnuPanel and Follower.near() then
        if not repeated then
            if Follower.departurePrompt() then Follower.startDeparture()
            elseif input:GetKeyDown(KEY_SHIFT) then M.ride:Mount()
            else
                local target=not TouchInput.IsEnabled() and Resources.nearest()
                if type(target)=='table' and (target.cacheKey or target.houseStage~=nil) then Resources.interact(target)
                else M.longnuPanel:Open() end
            end
        end
        return
    end
    if mapKey==KEY_F and not TouchInput.IsEnabled() then
        local target=Resources.nearest()
        if target then
            if not repeated then Resources.interact(target) end
            return
        end
    end
    if WorldMap.IsOpen() then
        if not eventData:GetBool('Repeat') then WorldMap.Key(mapKey) end
        return
    end
    if mapKey==KEY_M then
        if not eventData:GetBool('Repeat') then OpenWorldMap() end
        return
    end
    if weaponGesture_ and WeaponWheel.IsBlocked() and eventData:GetInt("Key")~=KEY_F10 then return end
    if ForgePanel.IsOpen() then return end -- ForgePanel owns Escape and its release latch.
    if mapKey==KEY_U and M.region=='home' then Furniture.key(mapKey,repeated); return end
    local menuKey=eventData:GetInt("Key")
    if development and menuKey==KEY_F8 and M.region=='tree' and not repeated then
        Terrain.tree.SetBurning(not Terrain.tree.IsBurning())
        return
    end
    if menuKey==KEY_F10 then
        if not eventData:GetBool("Repeat") and not voidInputBlocked then SettingsMenu.Toggle() end
        return
    end
    if menuKey==KEY_B and OnFoot() then
        if eventData:GetBool('Repeat') then return end
        if SettingsMenu.IsBagOpen() then SettingsMenu.Close()
        elseif not SettingsMenu.IsBlocked() and not SettingsMenu.Open('bag') then
            CombatHUD.Say('请脱离警戒并回到地面，再打开背包',1.5)
        end
        return
    end
    if TouchInput.IsEnabled() then return end
    local key = eventData:GetInt("Key")
    if key == KEY_ESCAPE then
        pointer:Release("escape")
    elseif key == KEY_E or key == KEY_R or key == KEY_Q or key == KEY_W or key == KEY_A or key == KEY_S or key == KEY_D then
        pointer:Resume()
    end
end

---@param eventType string
---@param eventData InputFocusEventData
function Ruins_HandleInputFocus(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease then return end
    if not eventData:GetBool("Focus") or eventData:GetBool("Minimized") then
        if SettingsMenu.IsOpen() then SettingsMenu.Close() end
        Furniture.cancel()
        Furniture.resumePointer,Furniture.restoreLock=nil,nil
        Follower.close()
        Resources.prompt.Clear()
        if WorldMap.IsOpen() then WorldMap.CancelPointers() end
        combatInputBlocked=true
        if weaponGesture_ then weaponGesture_:ForceClose('focus') end
        if combatMoves_ and not combatMoves_.dead and combatMoves_.clip~='getup' then combatMoves_:Cancel('focus') end
        drag.buttons = 0
        pointer:Release("focus")
    end
end

-- M.fake / M.fakePress：自动化测试注入按键（正常游戏为 nil）
local function Down(k)
    if Furniture.blocked() or Follower.ownsPresentation() then return false end
    if M.fake ~= nil and M.fake[k] ~= nil then return M.fake[k] end
    return input:GetKeyDown(k) or TouchInput.KeyDown(k)
end
local function Press(k)
    if Furniture.blocked() or Follower.ownsPresentation() then return false end
    if M.fakePress ~= nil and M.fakePress[k] then M.fakePress[k] = nil return true end
    return input:GetKeyPress(k) or TouchInput.KeyPress(k)
end
-- Temporary PC-only controls; the settings task owns future menu entries.

-- Ordinary breath: the right-hand breath button is held input. Keyboard B
-- remains the separate special breath in DragonRide; simulated touch mouse is ignored.
function M.readStreamInput()
    local touch=TouchInput.IsEnabled()
    local mounted=M.ride and M.ride.mode=="mounted"
    local allowed=mounted and M.ctrl.state~="BREATH"
        and not TouchControls.IsBlocked()
        and input.focus and not input.minimized
        and (touch or pointer:CanAttack() or M.fake~=nil)
    local held=mounted and (TouchInput.Down("breath") or Down(KEY_1)
        or (not touch and pointer:CanAttack() and input:GetMouseButtonDown(MOUSEB_LEFT)))
    return held,allowed
end

-- 当前瞄准目标（时之物件）
local aimTextCache={}
local AIM_STATE_NAMES={WHOLE="完整",SHATTERED="破碎中",FROZEN="已碎",REWIND="回溯中"}
local enemyAimHits,enemyAimPool={},{}
local function UpdateAim(presentation)
    local aim = nomi_:Aim(60.0)
    aim.enemy,aim.part=nil,nil
    local cam=nomi_:CameraNode()
    local a,b=cam.worldPosition,cam.worldPosition+cam.worldDirection*60
    local enemyHits=CombatHit.Query(CombatEnemies(),a,b,0,nil,enemyAimHits,enemyAimPool)
    local contact=enemyHits[1]
    if contact then
        local wall=CombatCast(a,b)
        if not wall or contact.t<wall then
            aim.enemy,aim.part=contact.enemy,contact.shape.id
            aim.hit,aim.pos,aim.distance=true,contact.pos,contact.t*60
            local normal=contact.pos-contact.shape.center
            aim.normal=normal:LengthSquared()>.000001 and normal:Normalized() or -cam.worldDirection
            aim.origin,aim.dir=a,cam.worldDirection
            aim.volume,aim.volumeId,aim.object,aim.voxel,aim.material,aim.paletteDomain=nil,nil,nil,nil,nil,nil
            aim.breakable,aim.assisted=false,false
        end
    end
    if aim.hit and not aim.enemy then aim.object = aim.object or Puzzles.FindByVolume(aim.volume) end
    aim.house = M.region=="home" and aim.hit and not aim.enemy and not aim.object and HomeIsland.IsHouseVolume(aim.volume)
    M.aim = aim
    if presentation==false then return aim end
    if CombatState.InCombat() then
        M.gateHoverTarget=0
        HUD.SetTarget('')
        return aim
    end
    local obj = aim.object --[[@as TimeObject?]]
    if DebugLog.enabled then
    local signature = obj and (obj.id .. ":" .. obj.state) or (aim.breakable and "breakable" or "none")
    if signature ~= M.lastAimSignature or time_ >= (M.nextAimLog or 0) then
        M.lastAimSignature = signature
        M.nextAimLog = time_ + 3
        local volume = aim.volume --[[@as VoxelVolume?]]
        local node = volume and volume:GetNode()
        DebugLog.Log("RuinsAim","target=%s assisted=%s origin=%s dir=%s hit=%s distance=%.3f volume=%s id=%s layer=%s voxel=%s player=%s yaw=%.2f pitch=%.2f",
            signature, tostring(aim.assisted == true), tostring(aim.origin), tostring(aim.dir), tostring(aim.pos),
            aim.distance or -1, node and node.name or "none", tostring(aim.volumeId),
            volume and tostring(volume.collisionLayer) or "none", tostring(aim.voxel),
            tostring(nomi_:Position()), nomi_.camYaw, nomi_.camPitch)
    end
    end -- opt-in aim diagnostics
    local gateAimed = obj == nil and aim.hit and aim.breakable and aim.volume == Puzzles.gateRubble
    M.gateHoverTarget = gateAimed and 1 or 0
    if aim.enemy and aim.enemy.boss and aim.part=='seal' then
        HUD.SetTarget('◇ 中央圣像 · 左键碎时解除封印',true)
    elseif aim.enemy and aim.enemy.boss then
        HUD.SetTarget(aim.part and aim.part:find('stone_',1,true)==1 and '◇ 碎岩 · R 回溯' or '◇ 圣像巨兽',true)
    elseif obj ~= nil then
        obj.hoverTarget = 1
        -- 可回溯时为黄，其余为碎时红。
        local rewindable = obj.canRewind and (obj.state == "SHATTERED" or obj.state == "FROZEN")
        obj.hoverColor = not rewindable and Spells.SHATTER_COLOR or Spells.REWIND_COLOR
        local label=obj.title or obj.id
        local c=aimTextCache
        if c.object~=obj or c.state~=obj.state or c.label~=label or c.rubble~=obj.rubble
            or c.shatter~=obj.canShatter or c.rewind~=obj.canRewind then
            c.object,c.state,c.label,c.rubble,c.shatter,c.rewind=obj,obj.state,label,obj.rubble,obj.canShatter,obj.canRewind
            local st=AIM_STATE_NAMES[obj.state] or ""
            if obj.state=="FROZEN" and not obj.rubble then st="冻结" end
            local actions=(obj.canShatter and "  [左键 碎时]" or "")..(obj.canRewind and "  [R 回溯]" or "")
            c.text=string.format("◆ %s · %s%s",label,st,actions)
        end
        HUD.SetTarget(c.text,obj)
    elseif aim.house then
        HUD.SetTarget(HomeIsland.GetHouseStage()<3 and "◇ 家园房屋 · 回溯建造" or "◇ 家园房屋 · 已复原",true)
    elseif aim.hit and aim.breakable then
        HUD.SetTarget(aim.volume == Puzzles.gateRubble and "◇ 碎石堆 · 左键碎时" or "◇ 可破坏 · 左键碎时", true)
    else
        HUD.SetTarget("")
    end
    return aim
end

local function HandleSpells(dt, aim, controls)
    local touch=TouchInput.IsEnabled()
    local testInput=M.fake~=nil or M.fakePress~=nil
    -- Rewind counters consume a fresh R edge before loadout/busy/cooldown gates.
    -- Menu/death/focus/placement gates still apply, including touch input.
    local rewindPressed=Press(KEY_R)
    if rewindPressed then
        if M.rewindInputFrame==time.frameNumber then rewindPressed=false
        else M.rewindInputFrame=time.frameNumber end
    end
    local boss=rewindPressed and M.region=='ruins' and combatEnemies_ and combatEnemies_.boss
    if boss and not boss.dead and boss.TryRewind
        and GameplayInputAllowed() and not controls.selecting and OnFoot()
        and not (combatMoves_ and combatMoves_.dead) and animPreview_.index==0
        and not ForgePanel.IsOpen() and not SettingsMenu.IsBlocked()
        and not OpeningSequence.IsActive() and not DialogueBox.IsActive()
        and boss:TryRewind(nomi_:Position()) then
        caster_.charging,caster_.charge=false,0
        controls.skillAccepted,controls.jump=true,false
        return
    end
    local sprinting=foot_ and foot_:IsSprinting()
    if sprinting then caster_.castAnim=0 end
    local canInput=controls.allowed and not controls.selecting and not (combatMoves_ and combatMoves_.dead)
        and not sprinting and not (M.placement and M.placement.active) and animPreview_.index==0
        and not M.mounted and not voidInputBlocked and not combatInputBlocked and input.focus and not input.minimized
        and not WeaponWheel.IsBlocked() and not ForgePanel.IsOpen() and not SettingsMenu.IsBlocked()
        and not TouchControls.IsBlocked() and not DialogueBox.IsActive() and (touch or pointer:IsEnabled() or testInput)
    local canUseTime=canInput and CombatState.CanUseTime()
    if canUseTime then
        if Press(KEY_E) then caster_:Cast('freeze',aim) end
        if rewindPressed then caster_:Cast('rewind',aim) end
    end
    local armed=CombatState.InCombat()
    local accepted=false
    if canInput and Press(KEY_Q) and time_>=(M.weaponSkillReadyAt or 0) then
        if armed then
            accepted=combatMoves_:TryWeaponSkill(controls.axis,controls.onGround)
        elseif canUseTime and CombatState.GetSelection()=='time' then
            local serial=caster_.castSerial
            caster_:Cast('shatter',aim,1)
            accepted=caster_.castSerial~=serial
            if accepted then
                M.timeSkillCastSerial=caster_.castSerial
                combatMoves_:Envelope('shatter:'..caster_.castSerial,.025,.16,0)
            end
        end
        if accepted then
            M.weaponSkillReadyAt=time_+M.WEAPON_SKILL_COOLDOWN
            nomi_:InterruptJump()
        end
    end
    controls.skillAccepted=accepted==true
    controls.timeSkillActive=M.timeSkillCastSerial~=nil and M.timeSkillCastSerial==caster_.castSerial and caster_.castAnim>0
    if not controls.timeSkillActive then M.timeSkillCastSerial=nil end
    controls.jumpReady=controls.allowed and not controls.selecting and not accepted and not controls.timeSkillActive
        and not (combatMoves_ and (combatMoves_.dead or combatMoves_:SkillActive()))
        and nomi_:CanLaunchJump(dt,controls.jump) or false
    local fakeHeld=M.fake and M.fake.shatter
    local primary=controls.primaryPressed or (fakeHeld and not M.fakeShatterHeld)
    M.fakeShatterHeld=fakeHeld
    if accepted or controls.jumpReady or armed or not canUseTime
        or not (touch or pointer:CanAttack() or testInput) then
        caster_.charging,caster_.charge=false,0
        return
    end
    local held=controls.attack or fakeHeld
    if primary and not caster_.charging and CombatState.GetSelection()=='time' then
        if held then caster_:BeginCharge() else caster_:Cast('shatter',aim,0) end
    end
    if caster_.charging then
        if not held then
            caster_:Cast('shatter',aim)
            caster_.charging,caster_.charge=false,0
        elseif not controls.sprintIntent then
            controls.runIntent=false
        end
    end
end

function Ruins_HandleSceneUpdate(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease then return end
    -- 角色意图在物理步进之前写入（见 voxel-physics.md 铁规 1）
    local dt = eventData["TimeStep"]:GetFloat()
    if nomi_ == nil then return end
    if M.mounted or not OnFoot() then
        caster_.charging,caster_.charge=false,0
        nomi_:SetPlayerTimeScale(1,dt)
        nomi_:ResetJump()
        if foot_ then foot_:Cancel('mounted') end
        return
    end
    if Furniture.blocked() or Follower.ownsPresentation() then
        caster_.charging,caster_.charge=false,0
        nomi_:SetPlayerTimeScale(1,dt)
        nomi_:Move(dt,0,0,false,false,false,{scale=0,motion=Vector3.ZERO,playerTimeScale=1})
        return
    end
    local playerTimeScale=PlayerTimeScale(nomi_:Position())
    nomi_:SetPlayerTimeScale(playerTimeScale,dt)
    nomi_:MeasureMotion(dt)
    local allowed=GameplayInputAllowed()
    local f = (Down(KEY_W) and 1 or 0) - (Down(KEY_S) and 1 or 0)
    local r = (Down(KEY_D) and 1 or 0) - (Down(KEY_A) and 1 or 0)
    local tf,tr=TouchInput.MoveAxis()
    f,r=Clamp(f+tf,-1,1),Clamp(r+tr,-1,1)
    if M.placement and M.placement.active then
        local canMove=Furniture.available() and (TouchInput.IsEnabled() or pointer:IsEnabled())
        caster_.charging,caster_.charge=false,0
        nomi_:Move(dt,canMove and f or 0,canMove and r or 0,false,false,false,
            {baseSpeed=4.2,jumpAllowed=false,playerTimeScale=playerTimeScale})
        return
    end
    if animPreview_.index>0 then
        caster_.charging,caster_.charge=false,0
        if foot_ then foot_:Cancel('preview') end
        nomi_:Move(dt,0,0,false,false,false,{scale=0,motion=Vector3.ZERO}); return
    end
    if combatMoves_ then
        local touch=TouchInput.IsEnabled()
        local attack=TouchInput.Down('attack') or (not touch and pointer:CanAttack() and input:GetMouseButtonDown(MOUSEB_LEFT))
        local angle=math.rad(nomi_.camYaw)
        local axis=Vector3(math.sin(angle)*f+math.cos(angle)*r,0,math.cos(angle)*f-math.sin(angle)*r)
        if animPreview_.index==0 then
            local controls=combatControls
            controls.allowed,controls.selecting=allowed and not combatInputBlocked,weaponGesture_ and weaponGesture_:IsOpen()
            controls.attack=attack
            controls.primaryPressed=TouchInput.Press('attack') or
                (not touch and pointer:CanAttack() and input:GetMouseButtonPress(MOUSEB_LEFT))
            controls.attackTap=controls.primaryPressed and not attack
            local keyHeld=M.fake and M.fake[KEY_SHIFT]
            if keyHeld==nil then keyHeld=input:GetKeyDown(KEY_SHIFT) end
            TouchInput.SampleRun(controls,keyHeld)
            controls.axis=axis
            controls.jump=allowed and not combatInputBlocked and Press(KEY_SPACE)
            controls.onGround,controls.actualSpeed=nomi_.cc.onGround,nomi_.actualSpeed
            controls.travel,controls.motionSampleDt=nomi_.frameTravel,nomi_.actualDt
            controls.actualForwardSpeed=foot_ and foot_.direction and nomi_.actualVelocity:DotProduct(foot_.direction) or nil
            controls.normalSpeed=CombatState.Engaged() and 5 or 4.2
            controls.playerTimeScale=playerTimeScale
            controls.skillAccepted,controls.timeSkillActive,controls.jumpReady=false,false,false
            Safe('Spells.Input',HandleSpells,dt,UpdateAim,controls)
            if not Safe('Combat.Moves',combatMoves_.Update,combatMoves_,dt,controls) then
                -- Do not repeat a stale lunge/hit window while moves are disabled.
                combatMoves_.motion=Vector3.ZERO
                combatMoves_.hitOpen,combatMoves_.hitPending=false,false
            end
        end
        if foot_ or CombatState.InCombat() or combatMoves_.dead or combatMoves_.clip=='getup' then
            local options=combatMoveOptions
            options.jumpAllowed=allowed and not combatInputBlocked and not combatMoves_.dead
                and not combatMoves_.jumpLocked and not combatControls.timeSkillActive
            options.scale=allowed and not combatMoves_.motionChecked and combatMoves_:MoveScale() or 0
            options.motion=allowed and combatMoves_.motion or Vector3.ZERO
            options.explore=not CombatState.InCombat()
            local aiming=combatMoves_.clip=='bow_draw' or combatMoves_.clip=='bow_hold'
                or (options.explore and (caster_.charging or caster_.castAnim>0))
            options.baseSpeed=options.explore and (aiming and 4.2*.6 or 4.2) or 5
            options.playerTimeScale=playerTimeScale
            options.sprinting=foot_ and foot_:IsRunning()
            options.fast=foot_ and foot_:IsSprinting()
            options.facing,options.motionChecked=combatMoves_:Facing(),combatMoves_.motionChecked
            options.hover=combatMoves_:Hovering()
            nomi_:Move(dt,allowed and f or 0,allowed and r or 0,allowed and not combatInputBlocked and combatControls.runIntent==true,
                combatControls.jump,
                aiming,options)
            return
        end
    end
    if not allowed or animPreview_.index>0 then nomi_:Move(dt,0,0,false,false,false,{scale=0}); return end
    nomi_:Move(dt, f, r, true, Press(KEY_SPACE), caster_.charging or caster_.castAnim > 0,
        {playerTimeScale=playerTimeScale})
end

local function UpdateCombatActions(combatAllowed,dt)
    -- External interruptions are independent of the wheel's own blocker.
    if weaponGesture_ and weaponGesture_:IsOpen() then
        if not weaponGesture_.o.canOpen() then weaponGesture_:ForceClose('interrupted')
        elseif not weaponGesture_.touch and not Down(KEY_TAB) then weaponGesture_:Confirm() end
        return
    end
    if weaponGesture_ and weaponGesture_.pending then
        weaponGesture_:UpdatePress(dt,Down(KEY_TAB),combatAllowed and not combatInputBlocked)
        return
    end
    if combatAllowed and animPreview_.index==0 and not combatMoves_.dead then
        if Press(KEY_G) or TouchInput.Press('forge') then OpenForge();return end
        if not combatInputBlocked and Press(KEY_C) then
            combatMoves_:SelectLoadout(CombatState.InCombat() and 'time' or CombatState.GetWeapon())
        end
        if not combatInputBlocked then
            local touchSwap=TouchInput.Press('swap') or TouchInput.Press('sheath')
            if touchSwap then weaponGesture_:Open(true)
            elseif Press(KEY_TAB) then weaponGesture_:BeginPress()
            elseif Press(KEY_1) then combatMoves_:SelectLoadout('sword')
            elseif Press(KEY_2) then combatMoves_:SelectLoadout('bow')
            elseif Press(KEY_3) then combatMoves_:SelectLoadout('time') end
        end
    end
end

local function UpdateCombatAnimationParams()
    local p,pitch=combatMoves_:BowParameters(nomi_.camPitch)
    Safe('Animation.Params',combatAnim_.SetParam,combatAnim_,'weaponInHand',combatMoves_:WeaponInHand() and 1 or 0)
    Safe('Animation.Params',combatAnim_.SetParam,combatAnim_,'aimPitch',pitch)
    Safe('Animation.Params',combatAnim_.SetParam,combatAnim_,'p',p)
    if foot_ and animPreview_.index==0 then
        if foot_.weight>0 and not combatAnim_:IsPlaying('sprint_loop') then
            local params=foot_.animOpts.params
            params.weaponInHand=combatMoves_:WeaponInHand() and 1 or 0
            params.sprintWeight,params.gaitPhase=foot_.weight,foot_.phase
            params.sprintAccel,params.bow=1,CombatState.GetWeapon()=='bow' and 1 or 0
            foot_.animHandle=combatAnim_:Play('sprint_loop',foot_.animOpts)
        end
        if foot_.weight<=0 and combatAnim_:IsPlaying('sprint_loop') then combatAnim_:Stop(foot_.animHandle,.04);foot_.animHandle=nil end
        combatAnim_:SetParam('sprintWeight',foot_.weight)
        combatAnim_:SetParam('gaitPhase',foot_.phase)
        combatAnim_:SetParam('sprintAccel',1)
        combatAnim_:SetParam('bow',CombatState.GetWeapon()=='bow' and 1 or 0)
        combatAnim_:SetParam('airborne',nomi_.cc and not nomi_.cc.onGround and 1 or 0)
    end
end

local function UpdateCombatRig(dt)
    if combatRig_ then
        if combatRig_.SetBowDraw then
            local p=(combatMoves_.clip=='bow_draw' or combatMoves_.clip=='bow_hold') and combatMoves_.charge or 0
            if combatMoves_.pendingFire then p=combatMoves_.pendingFire.u end
            if animPreview_.index>0 then
                local id=animPreview_.clip.id
                p=(id=='bow_hold' or id=='bow_draw') and animPreview_.params.p or 0
            end
            combatRig_:SetBowDraw(p)
        end
        local offset,euler=combatAnim_:GetWeaponPose()
        combatRig_:SetSwing(offset,euler)
        if combatRig_.SetTrail then combatRig_:SetTrail(not combatLowQuality_ and (CombatState.InCombat() or animPreview_.index>0)) end
        if combatRig_.SetCombatVisual then
            combatRig_:SetCombatVisual(CombatState.GetWeapon()=='sword' and (combatMoves_.hitOpen or combatMoves_.hitPending),nil)
        end
        combatRig_:SetAfterimages(combatLowQuality_ and emptyAfterimages_ or combatAnim_:GetAfterimages())
        Safe('Rig.Update',combatRig_.Update,combatRig_,dt)
        if combatRig_.PopEvents then
            for _,event in ipairs(combatRig_:PopEvents() or {}) do
                local name=type(event)=='string' and event or event.name
                if name=='blade_draw' or name=='blade_sheath' then
                    Safe('Audio.Play',CombatState.PerfCall,'audio',CombatAudio.Play,name,{pos=nomi_:Position()})
                    if not combatRig_.ArrivalFlash and combatRig_.Flash then combatRig_:Flash(name=='blade_draw' and 'draw' or 'sheath') end
                elseif name=='materialize' then
                    Safe('Audio.Play',CombatState.PerfCall,'audio',CombatAudio.Play,'blade_draw',{pos=nomi_:Position(),volume=.35})
                elseif name=='materialized' and not combatRig_.ArrivalFlash and combatRig_.Flash then
                    combatRig_:Flash('sheath')
                end
            end
        end
    end
end

local arenaReleaseKeys={KEY_W,KEY_A,KEY_S,KEY_D,KEY_SPACE,KEY_SHIFT,KEY_ESCAPE,KEY_TAB,KEY_Q,KEY_F,KEY_E,KEY_R,KEY_1,KEY_2,KEY_3}
function Ruins_HandleUpdate(eventType, eventData)
    if M.leaveArena then return end
    if M.waitArenaRelease then
        if input.numTouches==0 and not input:GetMouseButtonDown(MOUSEB_LEFT) and not input:GetMouseButtonDown(MOUSEB_RIGHT)
            and not input:GetMouseButtonDown(MOUSEB_MIDDLE) then
            for _,key in ipairs(arenaReleaseKeys) do if input:GetKeyDown(key) then return end end
            M.waitArenaRelease=nil
            TouchControls.arenaSuspended=nil
        end
        return
    end
    local dt = eventData["TimeStep"]:GetFloat()
    time_ = time_ + dt

    if openingWarmupFrames > 0 then
        openingWarmupFrames = openingWarmupFrames - 1
        if openingWarmupFrames <= 0 then
            OpeningSequence.NotifySceneReady()
        end
    end

    Furniture.update()
    Safe('Touch.Update',TouchControls.Update,dt)
    if Follower.open() and not Follower.near() then Follower.close() end
    local audioScale=OnFoot() and GameplayInputAllowed() and not travelJob
        and not combatMoves_.dead and animPreview_.index==0
        and not SettingsMenu.IsBlocked() and not ForgePanel.IsOpen()
        and not OpeningSequence.IsActive() and not DialogueBox.IsActive()
        and PlayerTimeScale(nomi_:Position()) or 1
    Safe('Audio.Listener',CombatAudio.SetListenerPosition,nomi_:Position())
    Safe('Audio.Update',UpdateCombatAudio,dt,audioScale)
    if MusicManager then
        MusicManager.Update(dt)
        if M.region ~= lastMusicRegion_ then
            lastMusicRegion_ = M.region
            local reg = M.region or 'ruins'
            MusicManager.SetScene(reg)
        end
        local boss=combatEnemies_ and combatEnemies_.boss
        if M.region=='ruins' and boss and not boss.dead and not boss.dormant and boss.aggro then
            MusicManager.EnterBoss()
        elseif MusicManager.GetCurrentTrack()=='boss' then
            MusicManager.LeaveBoss()
        elseif CombatState.Engaged() then
            MusicManager.EnterCombat()
        else
            MusicManager.LeaveCombat()
        end
    end
    if travelJob and not WorldMap.IsOpen() then AdvanceIslandTravel(); return end
    if WorldMap.IsOpen() then
        if voidInputBlocked or combatMoves_.dead then WorldMap.Close()
        elseif WorldMap.StepClosing() then return
        elseif travelJob then AdvanceIslandTravel();return
        else return end
    end
    if combatInputBlocked then
        local held=input:GetMouseButtonDown(MOUSEB_LEFT) or input:GetMouseButtonDown(MOUSEB_RIGHT)
            or TouchInput.Down('attack') or TouchInput.Down('skill')
        for _,key in ipairs({KEY_1,KEY_2,KEY_3,KEY_E,KEY_R,KEY_Q,KEY_TAB,KEY_SHIFT}) do held=held or Down(key) end
        if not held then combatInputBlocked=false end
    end
    if VoidRewind.IsActive() then Safe('FX.VoidRewind',VoidRewind.Update,dt) end
    if voidInputBlocked and not VoidRewind.IsActive() then
        local held=input:GetMouseButtonDown(MOUSEB_LEFT) or input:GetMouseButtonDown(MOUSEB_RIGHT) or input:GetMouseButtonDown(MOUSEB_MIDDLE)
        for _,key in ipairs({KEY_W,KEY_A,KEY_S,KEY_D,KEY_SHIFT,KEY_SPACE,KEY_1,KEY_2,KEY_3,KEY_E,KEY_R,KEY_Q,KEY_F,KEY_TAB,KEY_F10}) do
            held=held or Down(key)
        end
        if not held then voidInputBlocked=false end
    end
    if touchRevision~=TouchInput.revision then
        touchRevision=TouchInput.revision
        combatInputBlocked=true
        caster_.charging,caster_.charge=false,0
    end
    if not TouchInput.IsEnabled() then pointer:Update(input:GetMouseButtonDown(MOUSEB_LEFT)) end
    local tx,ty=TouchInput.ConsumeLook()
    if TouchInput.IsEnabled() and not Furniture.blocked() and not WeaponWheel.IsBlocked()
        and not voidInputBlocked and not TouchControls.IsBlocked() then
        local sens = CombatSettings.GetSensitivityScale() or 0.22
        nomi_:Look(tx*sens,ty*(sens*0.85),combatLookScale_)
    end
    if not WeaponWheel.IsBlocked() and not voidInputBlocked and not SettingsMenu.IsBlocked() and not ForgePanel.IsOpen() and Press(KEY_Z) then farView = not farView end
    if not WeaponWheel.IsBlocked() and not Down(KEY_TAB)
        and not Furniture.blocked() and not voidInputBlocked and not TouchInput.IsEnabled()
        and mouseLocked and pointer:CanLook(false) then
        local mm = input.mouseMove
        if animPreview_.index>0 then
            animPreview_.orbit=Clamp((animPreview_.orbit or 0)+mm.x*.12,-25,25)
        else nomi_:Look(mm.x, mm.y, 0.12*combatLookScale_) end
    end
    -- 龙
    if M.ride then
        M.ride.externalGround = nomi_.cc.onGround
        Safe('Dragon.Ride',M.ride.Update,M.ride,dt,nomi_.camYaw)
    end
    Resources.consumed=false
    -- Observe mounting in the same Update before rendering; do not clear the
    -- touch mount edge before DragonRide consumes it.
    Safe('Combat.MountState',CombatState.SetMounted,not OnFoot())
    Safe('Combat.State',CombatState.Update,dt)
    local combatAllowed=OnFoot() and GameplayInputAllowed()
    if animPreview_.index>0 and not Safe('Debug.Preview',Commands.Update,M,dt,combatAllowed) then
        Commands.StopPreview(M)
    end
    Safe('Combat.Actions',UpdateCombatActions,combatAllowed,dt)
    if combatEnemies_ and not voidInputBlocked and animPreview_.index==0 then Safe('Enemies.Update',combatEnemies_.Update,combatEnemies_,dt,nomi_:Position()) end
    if M.companion then
        local p=nomi_:Position()
        local morph=M.companion.morph
        if morph.active then
            if combatMoves_.dead or voidInputBlocked or VoidRewind.IsActive() then morph:Cancel()
            elseif input.focus and not input.minimized and not WorldMap.IsOpen() and not SettingsMenu.IsBlocked() then
                Safe('Dragon.Morph',morph.Update,morph,dt)
            end
        end
        if M.region=='tree' and departureStage=='changing' and not morph.active then
            departureStage=M.companion.position and 'retry' or 'board'
            RefreshObjective()
        end
        local grounded=nomi_.cc.onGround
        if M.companion.pending then grounded=grounded and Terrain.IsSafeGround(p.x,p.y,p.z) end
        Safe('Dragon.Companion',M.companion.Update,M.companion,dt,grounded,
            M.dragonWorld.docking or morph.active or not OnFoot() or combatMoves_.dead or voidInputBlocked or VoidRewind.IsActive()
                or not input.focus or input.minimized or animPreview_.index>0 or WorldMap.IsOpen()
                or Follower.ownsPresentation() or SettingsMenu.IsBlocked() or ForgePanel.IsOpen() or WeaponWheel.IsBlocked(),
            CombatHasAggro())
        if Follower.open() and M.companion.position then
            Safe('Dragon.CompanionIdle',M.companion.ports.pose,M.companion.position,M.companion.heading,0,false,dt)
        end
    end
    if combatArrows_ then Safe('Arrows.Update',combatArrows_.Update,combatArrows_,dt*WorldTimeScale()) end
    if bowArrowTrailFx_ then Safe('ArrowTrail.Update',BowArrowTrailFx.Update,bowArrowTrailFx_,dt) end
    if combatParticles_ then Safe('Particles.Update',combatParticles_.UpdateOwner,combatParticles_,hitParticleOwner_,dt) end
    if M.rig and not M.dragonHidden and not (M.companion and M.companion.position) then
        local ctrl=M.ctrl
        Safe('Dragon.Pose',UpdateDragonPose,dt)
        if M.ride.mode=="mounted" then
            Safe('Dragon.SeatPose',M.ride.SeatPose,M.ride); Safe('Dragon.Saddle',M.ride.AttachToSaddle,M.ride)
            M.ride.pos=nomi_.node.worldPosition
        end
        if M.mounted then
            local a=nomi_:Aim(100)
            M.breath.aimTarget=a.hit and a.pos or a.far
            local flightHint=IslandFlight.Update()
            if flightHint then HUD.SetTarget(flightHint)
            elseif TouchInput.IsEnabled() then HUD.SetTarget("按住【龙息】持续吐息 · 朝准星方向喷射")
            else HUD.SetTarget("长按破坏键持续吐息（左键/1）") end
        else M.breath.aimTarget=nil end
        Safe('Dragon.Breath',M.breath.Update,M.breath)
        if M.ride.locked then
            ctrl.input.move, ctrl.input.turn = 0, 0
        elseif M.dragonAwake then
            M.wakeT = (M.wakeT or 0) + dt
            M.sleepK = math.max(0, 1 - M.wakeT / 2.5)
            if M.wakeT > 2.0 and not M.roared then
                M.roared = true
                ctrl:Request("ROAR")
            end
            if M.wakeT > 6.5 and not M.spread then
                M.spread = true
                ctrl:Request("SPREAD_WINGS")
            end
            if M.wakeT > 10.0 and M.spread and not M.settled then
                M.settled = true
                ctrl:Request("IDLE")
                M.ride.aiOff = M.region=='home'
            end
        end
        Safe('Dragon.SleepPose',ApplySleepPose,dt)
    end
    if M.dragonWorld then Safe('Dragon.World',M.dragonWorld.Update,M.dragonWorld,dt) end
    -- 谜题 / 法术
    Safe('Spells.Update',caster_.Update,caster_,dt)
    -- 法阵、手光读取本帧骨骼；不再先画特效再更新手臂。
    if OnFoot() then Safe('Animation.Base',nomi_.Animate,nomi_,combatMoves_.hitstop>0 and 0 or dt,caster_.charging or caster_.castAnim > 0 or combatMoves_:BaseArmed()) end
    if combatAnim_ and animPreview_.index==0 then
        Safe('Animation.BowParameters',UpdateCombatAnimationParams)
    end
    if combatAnim_ and (CombatState.InCombat() or combatMoves_.dead or combatMoves_.clip~=nil or (foot_ and foot_.weight>0) or animPreview_.index>0) then Safe('Animation.Apply',combatAnim_.Apply,combatAnim_) end
    -- Ground foot planting assumes a floor. Airborne light sword attacks use
    -- the guarded leg pose authored by CombatAnim instead; applying FootPlant
    -- there would pull both feet toward the ground and can swing them behind
    -- the torso. The dedicated fifth jump strike keeps its authored footwork.
    local airborneLight = combatMoves_ and combatMoves_.onGround==false
        and combatMoves_.clip and combatMoves_.clip:match('^sword_light_[1-4]$')
    if footPlant_ and OnFoot() and animPreview_.index==0 and not airborneLight then Safe('Animation.FootPlant',footPlant_.Apply,footPlant_,dt) end
    if foot_ and OnFoot() then
        local preview=animPreview_.index>0 and animPreview_.clip.id
        Safe('Locomotion.Ground',nomi_.GroundFeet,nomi_,foot_,dt,
            foot_.weight>0 or preview=='sprint_loop')
    end
    if weaponGesture_ then Safe('WeaponSelect.Pose',weaponGesture_.Apply,weaponGesture_,dt) end
    if clothInertia_ and OnFoot() then Safe('Animation.Cloth',clothInertia_.Apply,clothInertia_,dt) end
    if animPreview_.index>0 then Safe('Debug.PreviewHUD',Commands.UpdateText,M) end
    Safe('Rig.Visuals',UpdateCombatRig,dt)
    if animPreview_.index==0 then
        nomi_:BeginQueryScope()
        Safe('Combat.AfterPose',combatMoves_.AfterPose,combatMoves_)
        nomi_:EndQueryScope()
    end
    -- 法阵只更新一次，在 PostUpdate 中使用本帧最终相机与施法方向。
    Safe('Puzzles.Update',Puzzles.Update,dt,true)
    Safe('Puzzles.Gate',Puzzles.CheckGate)
    Safe('Puzzles.Key',Puzzles.UpdateKey,time_,nomi_:Position())
    -- 法阵点亮
    M.runeK = (M.runeK or 0) + ((M.runeTarget or 0) - (M.runeK or 0)) * (1 - math.exp(-1.2 * dt))
    local pulse = 0.5 + 0.5 * math.sin(time_ * 2.0)
    local q = math.floor((M.runeK * 40 + pulse * 4)) / 40
    if q ~= M.lastRuneQ then
        M.lastRuneQ = q
        Pal.SetFloorRune(world_, M.runeK, pulse)
    end
    local dn = M.dayNight
    Safe('Sky.DayNight',dn.Update,dn,dt)
    if M.atmosphere.active then
        local ground=M.region=='tree' and M.treeIsland.ground or M.region=='home' and HomeIsland.meadowMaterial or Terrain.groundMaterial
        Safe('Sky.Atmosphere',M.atmosphere.Update,M.atmosphere,dt,M.mounted and M.rig.root.worldPosition or nomi_.node.worldPosition,ground)
    end
    local clockMinute,clockPhase=math.floor(dn.hour*60),dn:PhaseName()
    if hudClockMinute~=clockMinute or hudClockPhase~=clockPhase then
        hudClockMinute,hudClockPhase=clockMinute,clockPhase
        HUD.SetClock(dn:ClockText())
    end
    -- 法阵灯：苏醒后常亮；夜里本来就有一点微光
    M.courtLight.brightness = 2.2 * M.runeK + 0.6 * (dn.nightK or 0)
    -- 角色与手中武器跟随昼夜：白天原色，夜里降低自发光并接受篝火 / 灯光
    local night=WarmLights.NightLevel(dn)
    if nomi_.nomi.SetSceneLight then nomi_.nomi:SetSceneLight(1-night) end
    if combatRig_ and combatRig_.SetSceneLight then combatRig_:SetSceneLight(1-night) end
    -- The islands are spaced along X. Include each island's extent so flight
    -- can wake distant effects before the camera reaches the island.
    local eyeX=nomi_:CameraNode().worldPosition.x
    local far=nomi_:Camera().farClip
    if M.warm and math.abs(eyeX) <= far+Terrain.HALF then
        -- 篝火点光预算随画质档：高 7 / 中 5 / 低 3（超出的只保留火焰）
        local tier=CombatSettings.GetProfile().quality
        local budget=tier=='low' and 3 or (tier=='medium' and 5 or 7)
        if budget~=M.warm.lightBudget then M.warm:SetLightBudget(budget) end
        M.warm:Update(dt,dn)
    elseif M.warm then
        M.warm:Sleep()
    end
    -- 草：诺米 / 龙脚下压开
    local playerFeet=nomi_:Position() -- VoxelCharacterController syncs the root to the foot of the capsule.
    Terrain.SetInteractor(0, playerFeet, 0.6)
    if M.companion and M.companion.position then Terrain.SetInteractor(1,M.companion.position,.5)
    elseif M.rig then Terrain.SetInteractor(1,M.rig.root.worldPosition,M.dragonHidden and 0 or (M.rig.size or 1)*2.2) end
    if Terrain.home then
        local walking=M.region=='home' and OnFoot() and not voidInputBlocked
        HomeIsland.SetWindowLightingActive(M.region=='home',CombatSettings.GetProfile().quality)
        if M.region=='home' or math.abs(eyeX-HomeIsland.x)<=far+48 then
            HomeIsland.Update(dt,walking and playerFeet or nil,dn)
        else
            HomeIsland.UpdateAway(dt)
        end
    end
    local treeInRange=false
    if Terrain.tree then
        local exploring=not combatMoves_.dead and not voidInputBlocked and not SettingsMenu.IsBlocked()
            and not ForgePanel.IsOpen() and not Follower.ownsPresentation() and input.focus and not input.minimized
        treeInRange=M.region=='tree' or math.abs(eyeX-Terrain.tree.x)<=far+80
            or Terrain.tree.Contains(playerFeet.x,playerFeet.z,Terrain.tree.origin)
        Terrain.tree.Burning.Update(dt,exploring and playerFeet or nil,nomi_:CameraNode(),not treeInRange)
    end
    if M.region=='tree' then
        local island=M.treeIsland
        HomeIsland.UpdateWater(dt,OnFoot() and not voidInputBlocked and playerFeet or nil,island.water)
        HomeIsland.UpdateWaterLight(dt,dn,island.water)
        Terrain.tree.UpdateLight(island,dn)
        Terrain.tree.UpdateLift(island,dt,OnFoot() and not combatMoves_.dead and nomi_ or nil)
        island.warm=island.warm or require('ruins.TreeWarmLayout').Build(scene_,world_,island)
        if island.flies then island.flies:Update(dn.nightK or 0,time_,playerFeet) end
    end
    local treeWarm=M.treeIsland and M.treeIsland.warm
    if treeWarm and treeInRange then
        -- 大厅与楼阁主光常驻；此额度单独分给街灯与栈道。
        local tier=CombatSettings.GetProfile().quality
        local budget=tier=='low' and 7 or (tier=='medium' and 9 or 12)
        -- 屋内离玩家最近的吊灯投影（高档两盏，让相邻两灯的影子交叠）。
        treeWarm.nearShadowCount=tier=='high' and 2 or 1
        treeWarm:SetFocus(playerFeet)
        if budget~=treeWarm.lightBudget then treeWarm:SetLightBudget(budget) end
        treeWarm:Update(dt,dn)
        -- Web / 手机没有点光阴影：把诺米从最近的室内灯投到地板上，补出人形影子。
        local island=M.treeIsland
        if island.contactShadow==nil then
            island.contactShadow=require('ruins.ContactShadow').New(nomi_.bodyMeshes) or false
        end
        if island.contactShadow then
            island.contactShadow:Update(treeWarm:NearShadowLamps(),playerFeet,OnFoot() and nomi_.cc.onGround==true)
        end
    elseif treeWarm then
        treeWarm:Sleep()
        if M.treeIsland.contactShadow then M.treeIsland.contactShadow:Hide() end
    end
    Build.UpdateFloaters(time_, 1.0)
    -- 特效 / 手光
    -- 碎石堆选中红光（平滑淡入淡出，量化后才写材质参数）
    local gm = Puzzles.gateMaterial
    if gm ~= nil then
        M.gateHover = (M.gateHover or 0) + ((M.gateHoverTarget or 0) - (M.gateHover or 0)) * (1 - math.exp(-12 * dt))
        local gq = math.floor(M.gateHover * 20 + 0.5) / 20
        if gq ~= M.lastGateHover then
            M.lastGateHover = gq
            gm:SetShaderParameter("hover", Variant(gq))
        end
    end
    local lastSpell = caster_.lastCast and Spells.BY_ID[caster_.lastCast]
    local glowCol = caster_.charging and Spells.SHATTER_COLOR
        or (caster_.castAnim > 0 and lastSpell and lastSpell.color) or Spells.WHITE
    local glow = caster_.charging and (0.4 + 0.6 * caster_.charge) or (caster_.castAnim > 0 and 1.0 or 0.28)
    if CombatState.InCombat() then fx_.handGlow=0 end
    glow=Follower.ownsPresentation() and 0 or glow*CombatState.Glow()
    Safe('FX.Hand',CombatMoves.UpdateHandFX,fx_,handMotes_,dt,nomi_:HandPos(),glowCol,glow)
    if timeCatalyst_ then
        Safe('TimeCatalyst',function()
            TimeCatalyst.Step(timeCatalyst_)
            local active=CombatState.GetSelection()=='time' and not M.mounted and not (combatMoves_ and combatMoves_.dead)
                and not ForgeShowroom.Active()
            TimeCatalyst.Update(timeCatalyst_,dt,{active=active,presentationHidden=Follower.ownsPresentation(),position=nomi_:Position(),yaw=nomi_.yaw or 0,
                hand=nomi_:HandPos(),aiming=caster_.charging or caster_.castAnim>0,charge=caster_.charging and caster_.charge or 0,
                casting=caster_.castAnim>0})
        end)
    end
    M.combat.handEffect=M.combat.handEffect or {}
    local handEffect=M.combat.handEffect
    handEffect.requested,handEffect.glow=glow,fx_.handGlow
    handEffect.brightness,handEffect.particles=fx_.handL.brightness,handMotes_:Count()
    if handWasOn_~=(glow>0) then
        handWasOn_=glow>0
        CombatState.Log('hand-glow','Combat: hand glow state=%s requested=%.2f brightness=%.3f motes=%d',CombatState.Get(),glow,fx_.handL.brightness,handMotes_:Count())
    end
    -- HUD
    HUD.UpdateSlots(caster_.cool, caster_.charging and caster_.charge or 0,Spells.ShatterRadius(caster_.charge))
    HUD.SetWeaponSkillCooldown((M.weaponSkillReadyAt or 0)-time_,M.WEAPON_SKILL_COOLDOWN,dt)
    if banner.t > 0 then
        banner.t = banner.t - dt
        if banner.t <= 0 then HUD.SetMessage(caster_.message) end
    else
        HUD.SetMessage(caster_.message)
    end
    if mouseLocked and M.ride then
        local h = M.ride.hint
        if Follower.near() then
            local story=Follower.departurePrompt()
            h=story and ('F '..story) or "F 伙伴随行 · Shift+F 骑乘"
        elseif M.ride.locked or OnFoot() and (h == nil or h:find("WASD")) then h = "" end
        HUD.SetHint(h)
    end
    Safe('Touch.Sync',TouchControls.Sync)
    HUD.SetCrossVisible(not Furniture.blocked())
end

local function UpdateBaseCamera(dt)
    if ForgeShowroom and ForgeShowroom.Active() then return end
    if animPreview_.index>0 and OnFoot() then
        nomi_:UpdateCombatPreview(dt,animPreview_.view or 4,animPreview_.orbit or 0)
    elseif M.mounted or not OnFoot() then
        nomi_:UpdateCamera(dt, "mounted", M.rig.bones.chest)
        local breath=M.breath
        if M.mounted and breath and breath.cfg and breath.cfg.element=='fire'
            and breath.shake>.001 and CombatState.GetSetting('cameraShake') then
            local camera=nomi_:CameraNode()
            local phase=M.ctrl.time
            local offset=camera.worldRight*math.sin(phase*67)+camera.worldUp*math.sin(phase*83)
            nomi_:ApplyCombatOffset(offset*(.075*breath.shake))
        end
    else
        local mode = farView and "far" or ((caster_.charging or caster_.castAnim > 0) and "aim" or "normal")
        -- 拉弓时不管有没有敌人警戒，都进越肩瞄准镜头。
        local drawing=combatMoves_.clip=='bow_draw' or combatMoves_.clip=='bow_hold'
        if (CombatState.Engaged() or drawing) and not farView then
            local target=M.combat.aimed or combatMoves_.target
            if target and (target.dead or target.active==false) then target=nil end
            local boss=false
            for _,enemy in ipairs(CombatEnemies()) do if enemy.boss and enemy.aggro and not enemy.dead then boss=true; target=target or enemy end end
            local focus=target and not target.dead and target.position or nil
            if drawing then focus=nil end -- keep the reticle ray stable while aiming
            nomi_:SetCombatCamera(focus,boss,drawing,false) -- charge envelope owns zoom, avoid double FOV
            mode='combat'
        end
        if M.forceCamMode ~= nil then mode = M.forceCamMode end
        nomi_:UpdateCamera(dt, mode, nomi_.node)
    end
end

local function UpdateCombatCamera(dt,cn)
        if ForgeShowroom and ForgeShowroom.Active() then
            if M.bossScreenFX then M.bossScreenFX:Update({},combatEnemies_.boss) end
            return
        end
        combatCameraFrame_=combatCamera_:Update(dt,combatMoves_,CombatState.GetSetting('cameraFov'),CombatState.GetSetting('cameraShake'),not combatLowQuality_)
        if OnFoot() and animPreview_.index==0 then
            local action=combatCameraFrame_
            local offset=combatMoves_:ShakeOffset(cn.worldRight,cn.worldUp)+(action.impact or Vector3.ZERO)
            local impactLength=offset:Length()
            if impactLength>.03 then offset=offset*(.03/impactLength) end
            local footCamera=CombatState.Engaged() or (combatCamera_.bow or 0)>0 or (not Down(KEY_Z) and not caster_.charging
                and ((foot_ and foot_.weight>0) or (combatCamera_.sprint or 0)>0))
            if footCamera then offset=offset+action.focus-cn.worldDirection*action.distance end
            -- Boss framing is authored in metres; only weapon micro-shake is capped above.
            offset=offset+(action.bossOffset or Vector3.ZERO)-cn.worldDirection*(action.bossDistance or 0)
            if footCamera or offset:LengthSquared()>0 then nomi_:ApplyCombatOffset(offset) end
            if footCamera then
                -- The base library resets fov each frame. Merge impacts by maximum,
                -- not addition, so heavy hits cannot double the authored +2 degrees.
                local impact=not combatLowQuality_ and combatMoves_:FovOffset() or 0
                nomi_:Camera().fov=nomi_:Camera().fov+math.min(0,action.fov)+math.max(0,action.fov,impact)
            end
            if action.bossFov~=nil then nomi_:Camera().fov=action.bossFov end
            if action.bossRoll and action.bossRoll~=0 then
                cn.rotation=cn.rotation*Quaternion(action.bossRoll,Vector3.FORWARD)
            end
        end
        if M.bossScreenFX then
            M.bossScreenFX:Update(OnFoot() and animPreview_.index==0 and combatCameraFrame_ or {},combatEnemies_.boss)
        end
end

-- Hide obstructed boundary samples; never paint a promise through a wall or void.
local rangeRayPool={}
for i=1,16 do rangeRayPool[i]={} end
local rangeRayCount,rangeRevision=0,-1
---@param source Vector3
---@param point Vector3
local function CombatRangeClear(source,point)
    local delta=point-source --[[@as Vector3]]
    local length=delta:Length()
    if length<.001 then return true end
    if rangeRevision~=SwingPerf.revision then rangeRayCount=0;rangeRevision=SwingPerf.revision end
    local mask,layer=nomi_.cc.collisionMask,nomi_.cc.collisionLayer
    for i=1,rangeRayCount do
        local c=rangeRayPool[i]
        if c.sx==source.x and c.sy==source.y and c.sz==source.z and c.x==point.x and c.y==point.y and c.z==point.z
            and c.mask==mask and c.layer==layer and c.filter==nomi_.ignoreAimVolume then return c.clear end
    end
    if SwingPerf.rangeRays>=16 then return false end
    local hit=nomi_:SlideRay(Ray(source,delta/length),length,'range')
    local clear=not hit or hit.distance>=length-.02
    if rangeRayCount<16 then
        rangeRayCount=rangeRayCount+1
        local c=rangeRayPool[rangeRayCount]
        c.sx,c.sy,c.sz,c.x,c.y,c.z=source.x,source.y,source.z,point.x,point.y,point.z
        c.mask,c.layer,c.filter,c.clear=mask,layer,nomi_.ignoreAimVolume,clear
    end
    return clear
end
local function CombatRangeVisible(source,point)
    if not Terrain.HasGround(point.x,point.z,.05) then return false end
    local cn=nomi_:CameraNode()
    local p=cn.worldPosition;local f=cn.worldDirection
    if (point.x-p.x)*f.x+(point.y-p.y)*f.y+(point.z-p.z)*f.z<=0 then return false end
    return CombatRangeClear(source,point) and CombatRangeClear(p,point)
end

local hudAimHits,hudAimPool,hudNearHits,hudNearPool={},{},{},{}
for i=1,64 do hudAimPool[i]={};hudNearPool[i]={} end
-- Bow aim, two-sided assistance LOS, trajectory and range hints share 16 rays.
-- Grid fallback exhaustion is blocked/unknown, never a fabricated landing dot.
local function CombatBowCast(a,b)
    if SwingPerf.rangeRays>=16 then return 0,false end
    SwingPerf.rangeRays=SwingPerf.rangeRays+1
    local denied=SwingPerf.gridBudgetExceeded
    local hit=CombatCast(a,b,true)
    return hit,SwingPerf.gridBudgetExceeded==denied
end
---@param cn Node
local function UpdateCombatHUD(cn,dt)
        local enemies=CombatEnemies()
        local drawing=CombatState.InCombat() and (combatMoves_.clip=='bow_draw' or combatMoves_.clip=='bow_hold')
        local a,b=cn.worldPosition,cn.worldPosition+cn.worldDirection*(combatRig_:GetStats().range or 60)
        local hits=CombatHit.Query(enemies,a,b,.03,nil,hudAimHits,hudAimPool)
        local wall
        -- The wall only disqualifies an enemy hit or terminates a drawn bow trajectory.
        if drawing then
            wall=CombatBowCast(a,b)
        elseif hits[1] then
            wall=CombatCast(a,b,true)
        end
        local aimed=hits[1] and (not wall or hits[1].t<wall) and hits[1].enemy or nil
        M.combat.aimed=aimed
        combatLookScale_=(CombatState.Engaged() or drawing) and combatCameraFrame_ and combatCameraFrame_.look or 1
        local assisted=false
        local budget=math.max(0,16-SwingPerf.rangeRays)
        local launch=drawing and combatRig_:GetHit().origin or nil
        if drawing and CombatState.GetSetting('aimAssist') then
            local near=CombatHit.Query(enemies,a,b,2,nil,hudNearHits,hudNearPool)
            for _,candidate in ipairs(near) do
                local ray=candidate.shape.center-a
                local distance=ray:Length()
                local limit=candidate.enemy==bowAssistTarget and 3.5 or 2.5
                if distance>=8 and distance<=32 and ray:Normalized():DotProduct(cn.worldDirection)>=math.cos(math.rad(limit)) and budget>=2 then
                    budget=budget-2
                    if CombatHit.Visible(a,candidate.shape.center,CombatBowCast) and CombatHit.Visible(launch,candidate.shape.center,CombatBowCast) then
                        assisted=true;bowAssistTarget=candidate.enemy;break
                    end
                end
            end
        end
        if not assisted then bowAssistTarget=nil end
        bowAssistScale=bowAssistScale+((assisted and .8 or 1)-bowAssistScale)*(1-math.exp(-(dt or 0)/(assisted and .08 or .14)))
        combatLookScale_=combatLookScale_*bowAssistScale
        if drawing and CombatHUD.BOW_PREDICTION and budget>0 then
            local target=a+(b-a)*(hits[1] and (not wall or hits[1].t<wall) and hits[1].t or wall or 1)
            local tip=combatRig_:GetBowArrowTip()
            budget=budget-1
            local blocked=CombatBowCast(launch,tip)
            if blocked then bowPrediction.valid,bowPrediction.working=false,false
            else Projectile.Predict(bowPrediction,tip,(target-tip):Normalized(),combatMoves_.charge,
                combatRig_:GetStats(),time_,combatLowQuality_,math.min(budget,combatLowQuality_ and 8 or 16),CombatBowCast,enemies) end
        else bowPrediction.valid,bowPrediction.working=false,false end
        local hud=combatHUDData
        hud.rangeVisible=CombatRangeVisible
        hud.showBoss=M.region=='ruins'
        hud.moves,hud.combat,hud.mounted=combatMoves_,CombatState.InCombat(),not OnFoot()
        hud.weapon,hud.charge=CombatState.GetWeapon(),combatMoves_.charge
        hud.aimed,hud.enemies,hud.camera,hud.cameraNode=aimed,enemies,nomi_:Camera(),cn
        hud.bowCameraCharge=combatCameraFrame_ and combatCameraFrame_.cross or 0
        hud.bowPrediction=bowPrediction
        hud.debug=animPreview_.text
        if hud.debug then
            hud.audioReady=CombatAudio.IsReady()
            hud.hitKernels=combatParticles_ and combatParticles_.kernels or 0
            hud.hitDropped=combatParticles_ and combatParticles_.dropped or 0
        end
        hud.preview=animPreview_.index>0
        CombatHUD.Set(hud)
end

function Ruins_HandlePostUpdate(eventType, eventData)
    if M.leaveArena or M.waitArenaRelease then return end
    local dt = eventData["TimeStep"]:GetFloat()
    local furnitureBlocked=Furniture.blocked()
    if not furnitureBlocked then
        nomi_:BeginQueryScope()
        Safe('Camera.Base',UpdateBaseCamera,dt)
        nomi_:EndQueryScope()
    end
    local cn=nomi_:CameraNode()
    if Commands then Commands.Draw(M) end
    if combatMoves_ then SwingPerf.Invalidate() end
    if combatMoves_ and not furnitureBlocked then Safe('Camera.Combat',UpdateCombatCamera,dt,cn) end
    Follower.updateCamera(dt)
    HomeTrees.UpdateView(cn.worldPosition,nomi_:Position()+Vector3(0,1.25,0),
        not ForgeShowroom.Active() and not WorldMap.IsOpen(),M.treeIsland and M.treeIsland.leaves)
    if (M.region=='home' or M.region=='tree') and not ForgeShowroom.Active() and not WorldMap.IsOpen() then
        local water
        if M.region=='tree' then water=Terrain.tree.ReflectionPool(M.treeIsland,cn.worldPosition,cn.worldDirection) end
        HomeIsland.UpdateReflection(dt,scene_,nomi_:Camera(),CombatSettings.GetProfile().quality,M.dayNight.sky.skybox,water)
    end
    -- 展示准星必须读取最终相机；不能把上一帧射线的结果画在当前帧视角。
    -- 施法输入按需独立取样；此处读取物理、回溯和最终相机更新后的世界。
    local aim=not M.mounted and UpdateAim() or {hit=false,far=nomi_:HandPos()+nomi_.node.worldDirection*60}
    if M.region=='home' and M.placement then
        M.placement:Update(dt)
        if M.placement.active and not furnitureBlocked then
            HUD.SetTarget(TouchInput.IsEnabled() and '◇ 家具摆放 · 用底部工具条操作'
                or (M.placement.hint or '')..(Furniture.canPlace() and '　R 旋转' or '')..'　U 制作目录　Esc 退出')
        end
    end
    Safe('Puzzles.Presentation',Puzzles.UpdatePresentation,dt)
    local targetVisible=not M.mounted and not Follower.ownsPresentation() and not (combatMoves_ and combatMoves_.dead)
        and not (M.placement and M.placement.active) and not furnitureBlocked and not voidInputBlocked
        and not WorldMap.IsOpen() and not ForgePanel.IsOpen() and not SettingsMenu.IsBlocked()
        and not OpeningSequence.IsActive() and not DialogueBox.IsActive() and not WeaponWheel.IsBlocked()
    Safe('FX.Sigils',M.sigils.Update,M.sigils,dt,aim,nomi_:HandPos(),cn,caster_,Spells.ShatterRadius(caster_.charge),targetVisible and CombatState.CanUseTime(),CombatState.GetSelection()=='time',targetVisible)
    if combatMoves_ then
        -- Placement and tree visibility can change the world since the camera read.
        nomi_:BeginQueryScope()
        Safe('HUD.Update',UpdateCombatHUD,cn,dt)
        nomi_:EndQueryScope()
    end
    Safe('HUD.Material',Resources.present,cn,dt)
    if combatMoves_ and weaponGesture_ then Safe('WeaponSelect.Anchor',weaponGesture_.Update,weaponGesture_,dt,nomi_:Camera()) end
    Safe('FX.MotesB',fx_.motesB.Draw,fx_.motesB); Safe('FX.MotesG',fx_.motesG.Draw,fx_.motesG)
    Safe('FX.HandMotes',handMotes_.Draw,handMotes_)
    if timeCatalyst_ then Safe('TimeCatalyst.Draw',TimeCatalyst.Draw,timeCatalyst_) end
end

-- The active scene owns all gameplay input, including global engine events.
function M.SuspendForArena(leave)
    if not development then return false end
    Furniture.cancel()
    M.leaveArena=leave
    Safe('Audio.TimeField',CombatAudio.SetTimeField,1)
    if M.bossScreenFX then M.bossScreenFX:Update({},combatEnemies_.boss) end
    TouchControls.arenaSuspended=true
    TouchControls.Cancel()
    drag.buttons=0
    return true
end

function M.ResumeFromArena()
    M.leaveArena=nil
    Safe('Audio.TimeField',CombatAudio.SetTimeField,1)
    pointer:SetBlocked(Furniture.blocked() or SettingsMenu.IsBlocked())
    M.waitArenaRelease=true
    combatInputBlocked=true
end

function M.Stop()
    if M.leaveArena then M.leaveArena() end
    M.waitArenaRelease=nil
    M.rewindInputFrame=nil
    M.dragonHidden=nil
    if M.bossScreenFX then M.bossScreenFX:Destroy(); M.bossScreenFX=nil end
    M.settingsLayer=nil
    TouchControls.arenaSuspended=nil
    M.BindSceneCommands=nil
    if Commands then Commands.Unbind(M); Commands=nil end
    Furniture.cancel()
    Furniture.releaseFrame,Furniture.resumePointer,Furniture.restoreLock=nil,nil,nil
    HUD.SetInputBlocker(nil)
    if M.placement then M.placement:Destroy(); M.placement=nil end
    Follower.close()
    Follower.visibility.SetCompanionVisibility(nil)
    M.longnuPanel,TouchControls.longnuPanel,Follower.port=nil,nil,nil
    if M.dragonWorld then M.dragonWorld:CancelVisuals() end
    if M.companion then M.companion:Destroy(); M.companion=nil end
    if scene_ then scene_.updateEnabled = false end
    M.CancelStartup()
    if M.startup.loading.IsActive() then M.startup.loading.Stop() end
    Resources.prompt.Clear();Resources.consumed=false;Resources.nextRefreshAt=nil;Resources.discoverySavePending=nil
    if Resources.live then Resources.live:Destroy();Resources.live=nil end
    TouchControls.onGatherHit,TouchControls.onGather=nil,nil
    if weaponGesture_ then weaponGesture_:ForceClose('stop'); weaponGesture_=nil end
    ForgePanel.Close(true)
    local forceClose=rawget(ForgePanel,'ForceClose')
    if type(forceClose)=='function' then forceClose() end
    if ForgeShowroom then ForgeShowroom.Exit() end -- teardown between panel fades
    if Terrain.tree then Terrain.tree.Burning.Dispose() end
    if M.atmosphere then M.atmosphere:Stop() end
    if M.dayNight then M.dayNight:SetInnAmbient(false) end
    DebugLog.RegisterProbe('Ruins',nil)
    WorldMap.Close(); TouchControls.onMap=nil; TouchControls.onHome,TouchControls.onPlacement=nil,nil
    if travelJob then travelJob:Cancel();travelJob=nil end
    HomeTrees.Stop()
    departureStage = "prologue"
    DialogueBox.Cancel()
    if M.treeIsland then
        if M.treeIsland.warm then M.treeIsland.warm:Release(false) end
        if M.treeIsland.flies then M.treeIsland.flies:Dispose() end
        if M.treeIsland.contactShadow then M.treeIsland.contactShadow:Dispose() end
    end
    M.treeIsland=nil
    if Terrain.tree then Terrain.tree.field=nil end
    HomeIsland.Stop(); HomeIsland.GetHouseOccupants=nil; Terrain.home=nil; Terrain.tree=nil
    if M.warm then M.warm:Release(false); M.warm=nil end
    SettingsMenu.Stop()
    PerformanceHUD.Stop()
    CombatState.Stop()
    CombatSettings.RegisterQuality('combat-presentation',nil)
    Safe('Audio.TimeField',CombatAudio.SetTimeField,1)
    CombatAudio.Dispose()
    combatAudioWarmup_ = nil
    if MusicManager then
        MusicManager.Dispose()
    end
    combatCamera_,combatCameraFrame_=nil,nil
    for key in pairs(aimTextCache) do aimTextCache[key]=nil end
    for key in pairs(combatHUDData) do combatHUDData[key]=nil end
    if handMotes_ then handMotes_:Clear(); handMotes_=nil end
    handWasOn_=nil
    if combatArrows_ then combatArrows_:Clear() end
    if bowArrowTrailFx_ then BowArrowTrailFx.Dispose(bowArrowTrailFx_);bowArrowTrailFx_=nil end
    if combatParticles_ then combatParticles_:ClearOwner(hitParticleOwner_); combatParticles_=nil end
    if combatEnemies_ then combatEnemies_:Destroy() end
    if combatAnim_ then combatAnim_:Stop(nil,0) end
    if foot_ then foot_:Cancel('scene-stop') end
    foot_,M.foot=nil,nil
    combatMoves_,combatAnim_,combatArrows_,combatEnemies_=nil,nil,nil,nil
    combatEnvironment_=nil
    for _,entry in pairs(arrowNodes_) do entry.node:Remove() end
    if arrowTailMaterial_ then arrowTailMaterial_:Dispose();arrowTailMaterial_=nil end
    arrowNodes_={}; animPreview_={index=0}; CombatHUD.Set(nil)
    if combatRig_ and combatRig_.Dispose then combatRig_:Dispose() end
    combatRig_=nil
    if timeCatalyst_ then TimeCatalyst.Dispose(timeCatalyst_);timeCatalyst_=nil end
    VoidRewind.Stop() -- release images while the UI NanoVG context is still alive
    TouchControls.Stop()
    HUD.Stop()
    Safe('GC.Stop',StopSceneGC)
    UnsubscribeFromEvent("BeginFrame")
    UnsubscribeFromEvent("EndFrame")
    UnsubscribeFromEvent("Update")
    UnsubscribeFromEvent("PostUpdate")
    UnsubscribeFromEvent("SceneUpdate")
    UnsubscribeFromEvent("MouseButtonDown")
    UnsubscribeFromEvent("MouseButtonUp")
    UnsubscribeFromEvent("MouseMove")
    UnsubscribeFromEvent("MouseModeChanged")
    UnsubscribeFromEvent("KeyDown")
    UnsubscribeFromEvent("InputFocus")
    UnsubscribeFromEvent("EnemyAttackCue")
    pointer:Release("stop")
    if M.stream then M.stream:Destroy(); M.stream=nil end
    if M.breath then M.breath:Destroy(); M.breath=nil end
    Puzzles.Stop()
    Build.Stop()
    Terrain.Stop()
    Brush.materialFor=nil
    if scene_ then scene_:Clear() end
    scene_,world_,nomi_,caster_,fx_=nil,nil,nil,nil,nil
    clothInertia_=nil
    footPlant_=nil
    sleepBase.valid=false
    for _,key in ipairs({'scene','world','puzzles','nomiCtl','caster','fx','rig','ctrl','ride','breath',
        'dragonWorld','nomi','nomiNode','stream','sigils','atmosphere','surfaceMaterials',
        'sun','zone','courtLight','combat','foot','footPlant','dayNight','aim'}) do M[key]=nil end
    if rawget(_G,'RUINS')==M then rawset(_G,'RUINS',nil) end
end

return M
