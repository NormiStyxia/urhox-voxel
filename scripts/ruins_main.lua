-- ====================================================================
-- ruins_main.lua — 时之遗迹入口（project.json 的 entry）
-- 运行：UrhoXRuntime ruins_main.lua -tapcode_dir=<项目根>
-- 开局由 ruins/Development.lua 的 trainingGround 选择。
-- ====================================================================

local RuinsScene = require("ruins.RuinsScene")
local Settings = require("ruins.GameSettings")
local SceneQuality = require("ruins.SceneQuality")
local WeaponStore = require("combat.WeaponStore")
---@type Node|nil
local saveNode
---@type LuaScriptObject|nil
local saveReceiver
local generation = 0

function Start()
    generation = generation + 1
    local token = generation
    Settings.Load()
    -- 去掉跟随头顶的环境浮光；手部与施法粒子使用独立系统，保持不变。
    Settings.Set("floatingMotes", false)
    if saveReceiver then saveReceiver:UnsubscribeFromAllEvents() end
    if saveNode then saveNode:Remove() end
    saveNode=Node()
    saveReceiver=saveNode:CreateScriptObject('LuaScriptObject')
    saveReceiver:SubscribeToEvent('Update',function(_,_,data) WeaponStore.Update(data:GetFloat('TimeStep')) end)
    WeaponStore.Prepare(function()
        if generation ~= token then return end
        RuinsScene.Start(function()
            if generation ~= token then return end
            SceneQuality.Attach(RuinsScene)
        end)
    end)
end

function Stop()
    generation = generation + 1 -- Ignore a late Prepare callback after shutdown.
    if saveReceiver then saveReceiver:UnsubscribeFromAllEvents();saveReceiver=nil end
    if saveNode then saveNode:Remove();saveNode=nil end
    WeaponStore.Stop()
    RuinsScene.Stop()
    Settings.Stop()
end
