-- ====================================================================
-- MusicManager.lua — 游戏全局动态配乐与交叉淡入淡出管理器
--
-- 预置 5 首核心原声体系：
--   1. 'ruins'  - 时之遗迹探索《白昼凝滞 · 遗迹残垣》
--   2. 'tree'   - 神木岛主题《苍翠神木 · 烬火之歌》
--   3. 'home'   - 家园岛避难《避风之所 · 炉火微光》
--   4. 'combat' - 普通遭遇战《疾风骤雨》
--   5. 'boss'   - 首领决战曲《地脉天倾 · 时之玄武》
-- ====================================================================

local M = {}

local TRACKS = {
    opening = "audio/bgm_opening_title.mp3",
    ruins   = "audio/bgm_ruins_explore.mp3",
    tree    = "audio/bgm_tree_island.mp3",
    home    = "audio/bgm_home_island.mp3",
    combat  = "audio/bgm_combat_normal.mp3",
    boss    = "audio/bgm_boss_colossus.mp3",
}
M.TRACKS = TRACKS

-- 优先级定义（越高越优先打断）
local PRIORITY = {
    scene   = 1, -- 场景探索 (ruins, tree, home)
    combat  = 2, -- 普通小怪战 (combat)
    boss    = 3, -- 首领战 (boss)
    opening = 4, -- 开屏序章 (opening)
}

local currentTrack = nil
local currentPriority = 0
local activeSceneTrack = "ruins"

---@type Node?
local musicNode = nil
---@type SoundSource?
local sourceA = nil
---@type SoundSource?
local sourceB = nil
local activeSource = nil

local fadeTimer = 0.0
local fadeDuration = 1.5
local fadeFromVol = 1.0
local fadeToVol = 1.0
local isFading = false
local masterVolume = 0.75

---@param scene Scene
function M.Init(scene)
    if musicNode then M.Dispose() end
    musicNode = scene:CreateChild("GlobalMusicManager")
    sourceA = musicNode:CreateComponent("SoundSource")
    sourceB = musicNode:CreateComponent("SoundSource")
    
    if rawget(_G, "SOUND_MUSIC") then
        sourceA.soundType = SOUND_MUSIC
        sourceB.soundType = SOUND_MUSIC
    end
    
    sourceA.gain = 0.0
    sourceB.gain = 0.0
    activeSource = sourceA
    currentTrack = nil
    currentPriority = 0
    activeSceneTrack = "ruins"
    isFading = false
end

--- 平滑播放指定曲目
---@param trackKey string "ruins" | "tree" | "home" | "combat" | "boss"
---@param fadeTime? number 交叉淡入淡出秒数，默认 1.5s
function M.Play(trackKey, fadeTime)
    if not TRACKS[trackKey] or not musicNode then return end
    if currentTrack == trackKey and not isFading then return end

    local path = TRACKS[trackKey]
    local sound = cache:GetResource("Sound", path)
    if not sound then return end
    
    -- 设置循环播放
    sound.looped = true

    fadeTime = fadeTime or 1.5
    local nextSource = (activeSource == sourceA) and sourceB or sourceA
    local prevSource = activeSource

    -- 启动下一音轨
    nextSource:Stop()
    nextSource:Play(sound)
    nextSource.gain = 0.0

    activeSource = nextSource
    currentTrack = trackKey

    -- 记录场景底轨
    if trackKey == "ruins" or trackKey == "tree" or trackKey == "home" then
        activeSceneTrack = trackKey
        currentPriority = PRIORITY.scene
    elseif trackKey == "combat" then
        currentPriority = PRIORITY.combat
    elseif trackKey == "boss" then
        currentPriority = PRIORITY.boss
    elseif trackKey == "opening" then
        currentPriority = PRIORITY.opening
    end

    -- 启动交叉淡变计时器
    fadeDuration = math.max(0.1, fadeTime)
    fadeTimer = 0.0
    isFading = true
end

--- 进入开屏序章模式
function M.EnterOpening()
    M.Play("opening", 1.0)
end

--- 离开开屏序章，平滑交接至场景探索曲
function M.LeaveOpening(targetSceneTrack)
    currentPriority = 0
    local target = targetSceneTrack or activeSceneTrack or "ruins"
    M.Play(target, 2.0)
end

--- 进入普通战斗模式
function M.EnterCombat()
    if currentPriority < PRIORITY.boss then
        M.Play("combat", 1.0)
    end
end

--- 脱离普通战斗模式，恢复当前场景探索曲
function M.LeaveCombat()
    if currentPriority == PRIORITY.combat then
        M.Play(activeSceneTrack or "ruins", 2.0)
    end
end

--- 进入 Boss 战模式（最高优先级）
function M.EnterBoss()
    M.Play("boss", 1.2)
end

--- Boss 战结束，恢复场景曲
function M.LeaveBoss()
    currentPriority = 0
    M.Play(activeSceneTrack or "ruins", 2.5)
end

--- 切换当前所在岛屿
function M.SetScene(islandKey)
    activeSceneTrack = islandKey
    if currentPriority <= PRIORITY.scene then
        M.Play(islandKey, 2.0)
    end
end

--- 每帧由外部调用，更新交叉淡入淡出音量
---@param dt number
function M.Update(dt)
    if not isFading or not activeSource then return end

    fadeTimer = fadeTimer + dt
    local progress = math.min(1.0, fadeTimer / fadeDuration)
    -- 平滑 S 曲线
    local smooth = progress * progress * (3 - 2 * progress)

    local prevSource = (activeSource == sourceA) and sourceB or sourceA
    if prevSource then
        prevSource.gain = (1.0 - smooth) * masterVolume
        if progress >= 1.0 then
            prevSource:Stop()
        end
    end

    if activeSource then
        activeSource.gain = smooth * masterVolume
    end

    if progress >= 1.0 then
        isFading = false
    end
end

function M.SetMasterVolume(vol)
    masterVolume = math.max(0, math.min(1, vol))
    if activeSource and not isFading then
        activeSource.gain = masterVolume
    end
end

function M.GetCurrentTrack()
    return currentTrack
end

function M.Dispose()
    if sourceA then sourceA:Stop() end
    if sourceB then sourceB:Stop() end
    if musicNode then
        musicNode:Remove()
        musicNode = nil
    end
    sourceA, sourceB, activeSource = nil, nil, nil
    currentTrack = nil
    isFading = false
end

return M
