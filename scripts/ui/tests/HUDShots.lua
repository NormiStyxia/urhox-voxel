-- 只由 -validate-test=/workspace/scripts/ui/tests/HUDShots.lua 加载：真实时之遗迹场景下
-- 依次摆出关卡内 HUD 的典型状态并截图（hud_<前缀>_<状态>.png，写到 -hud-out 指定前缀）。
-- -hud-touch=1 切触屏 HUD；软渲染下场景生成约 1~2 分钟，RUINS 就绪后才开始。
local V = _G["V"]
local out, touch = "screenshots/hud_", false
local only = nil -- -hud-only=wheel：只跑名字以该前缀开头的状态（clean 总是保留）
for _, a in ipairs(GetArguments()) do
    local o = a:match("^%-hud%-out=(.+)$"); if o then out = o end
    local f = a:match("^%-hud%-only=(.+)$"); if f then only = f end
    if a == "-hud-touch=1" then touch = true end
    -- -hud-dpr=2：代理 graphics 模拟手机像素比（物理分辨率不变，逻辑尺寸 = 物理 / DPR）
    local d = tonumber(a:match("^%-hud%-dpr=([%d%.]+)$") or "")
    if d and d ~= 1 then
        local real = graphics
        graphics = setmetatable({ GetDPR = function() return d end }, { __index = function(_, key)
            local value = real[key]
            if type(value) == "function" then return function(_, ...) return value(real, ...) end end
            return value
        end })
    end
end
-- 无窗口渲染时 input.focus 恒为 false，武器轮/手势会立即按 focus-lost 关闭：测试里代理成有焦点。
do
    local real = input
    input = setmetatable({}, {
        __index = function(_, key)
            if key == "focus" then return true end
            if key == "minimized" then return false end
            local value = real[key]
            if type(value) == "function" then return function(_, ...) return value(real, ...) end end
            return value
        end,
        __newindex = function(_, key, value) real[key] = value end,
    })
end
local HUD = require("ruins.RuinsHUD")
local Wheel = require("ui.WeaponWheel")
local CombatHUD = require("ui.CombatHUD")
local CombatState = require("combat.CombatState")
local Touch = require("ui.TouchInput")
local Controls = require("ui.TouchControls")
---@type table
local game
local fakeBoss, fakeEnemy, fakeNumbers = false, false, false
local touchOverride = nil
local wheelPick = nil

-- 打开 Tab 武器轮：优先走真实手势（锚点跟随右手），被门控拒绝时退回直接打开。
local function OpenWheel()
    if Wheel.IsOpen() then return end
    local g = game.weaponGesture
    if not touch then game.fake = { [KEY_TAB] = true } end
    local ok = g and g:Open(touch)
    print("HUDShots: wheel via gesture " .. tostring(ok))
    if g and not ok then
        print("HUDShots: gesture gates blocked=" .. tostring(g.o.wheel.IsBlocked()) .. " canOpen=" .. tostring(g.o.canOpen())
            .. " canCancel=" .. tostring(g.o.moves:CanCancel()) .. " sameModule=" .. tostring(g.o.wheel == Wheel)
            .. " loaded=" .. tostring(package.loaded["ui.WeaponWheel"] == Wheel) .. " overlay=" .. tostring(require("urhox-libs/UI").GetTopOverlay()))
    end
    if not ok then
        ok = Wheel.Open({ items = g and g.o.items, weapon = CombatState.GetSelection and CombatState.GetSelection() or "sword",
            touch = touch, anchorX = .6, anchorY = .55 })
        print("HUDShots: wheel direct " .. tostring(ok))
    end
end

-- 在 CombatHUD.Set 之前注入演示用的敌人/首领数据（只影响截图，不改玩法状态）。
local origSet = CombatHUD.Set
local boss = { boss = true, aggro = true, dead = false, active = true, hp = 620, maxHP = 1000, poise = 64, maxPoise = 100,
    name = "石甲兽", parts = {} }
local grunt = { aggro = true, dead = false, active = true, hp = 46, maxHP = 80, config = { height = 0.8, name = "苔壳虫" },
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
            m.numbers[1] = { value = 128, pos = Vector3(p.x + f.x * 4 - .4, p.y + 2.3, p.z + f.z * 4), untilTime = m.age + 30, duration = 30.3, crit = true }
            m.numbers[2] = { value = 36, pos = Vector3(p.x + f.x * 4 + 1.1, p.y + 1.9, p.z + f.z * 4), untilTime = m.age + 30, duration = 30.2 }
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
        HUD.SetHint("")
    end, hold = function()
        -- 主循环每帧按真实输入重置蓄力/准星目标，截图期间逐帧覆盖
        HUD.SetTarget("◇ 碎石堆 · 左键碎时", true)
        HUD.UpdateSlots({ freeze = 3.2 }, 0.62)
    end },
    { name = "banner", setup = function()
        HUD.UpdateSlots({}, 0)
        HUD.SetTarget("")
    end, hold = function()
        game.caster.message, game.caster.messageT = "城门已打通", 3
    end },
    { name = "combat_sword", setup = function()
        game.caster.message, game.caster.messageT = nil, 0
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
    { name = "wheel_sword", setup = function()
        if HUD.root then HUD.root:SetVisible(true) end
        fakeBoss, fakeEnemy, fakeNumbers = false, false, false
        CombatState.Exit("stop")
        OpenWheel()
        wheelPick = 1
    end, hold = function() if wheelPick then Wheel.DebugSelect(wheelPick) end end },
    { name = "wheel_bow", setup = function() OpenWheel(); wheelPick = 2 end,
      hold = function() if wheelPick then Wheel.DebugSelect(wheelPick) end end },
    { name = "wheel_time", setup = function() OpenWheel(); wheelPick = 3 end,
      hold = function() if wheelPick then Wheel.DebugSelect(wheelPick) end end },
    { name = "wheel_closed", setup = function()
        wheelPick = nil
        if game.weaponGesture then game.weaponGesture:ForceClose("hud-shot") else Wheel.ForceClose("hud-shot") end
        game.fake = nil
    end },
    { name = "mounted_ground", touchOnly = true, setup = function()
        CombatState.Exit("stop")
        touchOverride = { mounted = true, airborne = false }
    end },
    { name = "mounted_air", touchOnly = true, setup = function()
        touchOverride = { mounted = true, airborne = true, gliding = true }
    end },
}
local WAIT = 16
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
    while step and ((step.touchOnly and not touch) or (only and step.name ~= "clean" and step.name:sub(1, #only) ~= only)) do
        index = index + 1; step = STEPS[index]
    end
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
-- hold 在 PostRenderUpdate 里执行：晚于游戏 Update/PostUpdate 的逐帧写入、早于 UI 绘制。
poller:SubscribeToEvent("PostRenderUpdate", function()
    local current = armed and STEPS[index]
    if current and current.hold then pcall(current.hold) end
end)
poller:SubscribeToEvent("Update", function()
    waits = waits + 1
    if not armed then
        if not Arm() and waits % 120 == 0 then print("HUDShots: waiting for RUINS " .. waits) end
        return
    end
    Tick()
end)
