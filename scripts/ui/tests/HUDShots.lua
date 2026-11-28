-- 只由 -validate-test=/workspace/scripts/ui/tests/HUDShots.lua 加载：真实时之遗迹场景下
-- 依次摆出关卡内 HUD 的典型状态并截图（hud_<前缀>_<状态>.png，写到 -hud-out 指定前缀）。
-- -hud-touch=1 切触屏 HUD；软渲染下场景生成约 1~2 分钟，RUINS 就绪后才开始。
local V = _G["V"]
local out, touch = "screenshots/hud_", false
for _, a in ipairs(GetArguments()) do
    local o = a:match("^%-hud%-out=(.+)$"); if o then out = o end
    if a == "-hud-touch=1" then touch = true end
end
-- 仓库当前的 ui/LongnuPanel.lua 引用了尚未入库的 ui.HudVisibility；仅在截图测试里注入替身，
-- 不改协作者的文件。模块入库后这里自动让位。
if not package.loaded["ui.HudVisibility"] then
    local ok = pcall(require, "ui.HudVisibility")
    if not ok then
        package.loaded["ui.HudVisibility"] = {
            ForgeHidden = function() return rawget(_G, "FORGE_HUD_HIDDEN") == true end,
            CompanionOwnsHUD = function() return false end,
        }
        print("HUDShots: ui.HudVisibility missing, test stub installed")
    end
end
local HUD = require("ruins.RuinsHUD")
local CombatHUD = require("ui.CombatHUD")
local CombatState = require("combat.CombatState")
local Touch = require("ui.TouchInput")
local Controls = require("ui.TouchControls")
local game
local fakeBoss, fakeEnemy, fakeNumbers = false, false, false
local touchOverride = nil

-- 在 CombatHUD.Set 之前注入演示用的敌人/首领数据（只影响截图，不改玩法状态）。
local origSet = CombatHUD.Set
local boss = { boss = true, aggro = true, dead = false, active = true, hp = 620, maxHP = 1000, poise = 64, maxPoise = 100,
    name = "石甲兽", parts = {} }
local grunt = { aggro = true, dead = false, active = true, hp = 46, maxHP = 80, name = "苔甲虫", config = { height = 0.8 },
    parts = { head = { armor = 6, maxArmor = 10 }, back_armor = { armor = 0, maxArmor = 12, broken = true } } }
local list = {}
CombatHUD.Set = function(d)
    if d and (fakeBoss or fakeEnemy) then
        for i = #list, 1, -1 do list[i] = nil end
        for _, e in ipairs(d.enemies or {}) do list[#list + 1] = e end
        if fakeBoss then list[#list + 1] = boss end
        if fakeEnemy then
            local p = game.nomiCtl:Position()
            local f = game.nomiCtl:CameraNode().worldDirection
            grunt.position = Vector3(p.x + f.x * 4, p.y, p.z + f.z * 4)
            d.aimed = grunt
            list[#list + 1] = grunt
        end
        d.enemies = list
    end
    if d and d.moves and fakeNumbers then
        local m = d.moves
        m.numbers = m.numbers or {}
        if #m.numbers == 0 then
            local p = game.nomiCtl:Position()
            local f = game.nomiCtl:CameraNode().worldDirection
            m.numbers[1] = { value = 128, pos = Vector3(p.x + f.x * 4, p.y + 1.4, p.z + f.z * 4), untilTime = m.age + 30, duration = 30.3, crit = true }
            m.numbers[2] = { value = 36, pos = Vector3(p.x + f.x * 4 + .6, p.y + 1.0, p.z + f.z * 4), untilTime = m.age + 30, duration = 30.2 }
        end
    end
    return origSet(d)
end

---@type table[]
local STEPS = {
    { name = "clean", setup = function()
        if HUD.root then HUD.root:SetVisible(false) end
    end },
    { name = "explore", setup = function()
        if HUD.root then HUD.root:SetVisible(true) end
        CombatState.Exit("stop")
        HUD.SetTarget("")
        HUD.SetHint("点击画面锁定鼠标 · Esc 释放  ·  M 地图 · F10 设置 · H 隐藏说明")
    end },
    { name = "aim_charge", setup = function()
        HUD.SetTarget("◇ 碎石堆 · 左键碎时", true)
        game.caster.charging, game.caster.charge = true, 0.62
    end },
    { name = "banner", setup = function()
        game.caster.charging, game.caster.charge = false, 0
        HUD.SetTarget("")
        HUD.SetMessage("城门已打通")
    end },
    { name = "combat_sword", setup = function()
        HUD.SetMessage("")
        CombatState.Enter("hud-shot")
        game.combat.moves.hp = 64
        fakeEnemy, fakeNumbers = true, true
    end },
    { name = "combat_boss", setup = function()
        fakeEnemy, fakeNumbers = false, false
        game.combat.moves.numbers = {}
        fakeBoss = true
        game.combat.moves.hp = 22
    end },
    { name = "combat_bow", setup = function()
        fakeBoss = false
        game.combat.moves.hp = 100
        CombatState.FinishTransition()
        CombatState.SetBusy(false)
        CombatState.SetWeapon("bow")
        CombatState.FinishTransition()
    end },
    { name = "mounted_ground", touchOnly = true, setup = function()
        CombatState.Exit("stop")
        touchOverride = { mounted = true, airborne = false }
    end },
    { name = "mounted_air", touchOnly = true, setup = function()
        touchOverride = { mounted = true, airborne = true, gliding = true }
    end },
}
local WAIT = 26
local index, wait, pending = 0, 0, nil
local frame = 0

local function Shot(name)
    local image = Image()
    local ok = graphics:TakeScreenShot(image) and image:SavePNG(out .. name .. ".png")
    print("HUDShots: saved " .. out .. name .. ".png " .. tostring(ok))
end

local function Tick()
    frame = frame + 1
    if pending then Shot(pending); pending = nil end
    if wait > 0 then
        wait = wait - 1
        if wait == 0 then pending = STEPS[index].name end
        return
    end
    index = index + 1
    local step = STEPS[index]
    while step and step.touchOnly and not touch do index = index + 1; step = STEPS[index] end
    if not step then
        print("HUDShots: done")
        V.finish()
        return
    end
    local ok, err = pcall(step.setup)
    if not ok then print("HUDShots: setup " .. step.name .. " failed " .. tostring(err)) end
    print("HUDShots: step " .. step.name .. " frame " .. frame)
    wait = WAIT
end

local armed = false
local function Arm()
    if armed then return true end
    game = _G["RUINS"]
    if not game or not game.nomiCtl or not HUD.root then return false end
    if touch ~= Touch.IsEnabled() then Touch.Toggle() end
    if Controls.SetStateFilter then
        Controls.SetStateFilter(function(s)
            if touchOverride then for k, v in pairs(touchOverride) do s[k] = v end end
            return s
        end)
    end
    -- 固定正午、看向城门：与实机开局同一视角
    game.dayNight.lockHour = 12.3
    game.dayNight:SetHour(12.3)
    armed = true
    print("HUDShots: armed touch=" .. tostring(touch))
    return true
end

local bootstrap = Node()
local poller = bootstrap:CreateScriptObject("LuaScriptObject")
local waits = 0
poller:SubscribeToEvent("Update", function()
    waits = waits + 1
    if not armed then
        if not Arm() and waits % 120 == 0 then print("HUDShots: waiting for RUINS " .. waits) end
        return
    end
    Tick()
end)
