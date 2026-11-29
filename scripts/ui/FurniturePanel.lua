-- Modal furniture catalog. The scene owns the world-side placement controls.
local UI = require('urhox-libs/UI')
local Draw = require('ui.PixelDraw')
local TouchInput = require('ui.TouchInput')
local Furniture = require('ruins.HomeFurniture')
local Materials = require('combat.MaterialCatalog')
local Store = require('combat.WeaponStore')
local View = require('ui.FurniturePanelView')

local M = {}
local session
local GROUPS = { '室内', '室外' }
local RELEASE_KEYS = {
    KEY_ESCAPE, KEY_U, KEY_RETURN, KEY_SPACE, KEY_P, KEY_R, KEY_TAB,
    KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E, KEY_F, KEY_T, KEY_C, KEY_B,
    KEY_SHIFT, KEY_1, KEY_2, KEY_3, KEY_G, KEY_L, KEY_M, KEY_Z, KEY_F10,
    KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN,
}
local EMPTY = {}

local function Available(s)
    return s.callbacks.available() == true
end

local function PrepareItem(item, progress)
    local affordable = item.cost ~= nil
    for _, cost in ipairs(item.cost or EMPTY) do
        if Materials.Count(progress, cost.id) < cost.count then affordable = false end
    end
    return affordable, (progress.furniture and progress.furniture[item.id]) or 0
end

local function Progress(s)
    local config = s.callbacks.rig.config
    return config and config.progress or EMPTY
end

local function Select(s, index)
    local items = s.groups[s.group]
    s.index = math.max(1, math.min(index, #items))
    s.notice, s.hits = nil, {}
end

local function SetGroup(s, group)
    if s.group == group then return end
    s.group = group
    Select(s, s.selectedByGroup[group] or 1)
end

local function SaveSelection(s)
    s.selectedByGroup[s.group] = s.index
end

local function Page(s, delta)
    local page = (s.index - 1) // View.PAGE_SIZE + 1
    local pages = math.ceil(#s.groups[s.group] / View.PAGE_SIZE)
    local target = page + delta
    if target >= 1 and target <= pages then
        Select(s, (target - 1) * View.PAGE_SIZE + 1)
    end
end

local function Notice(s, ok, message)
    s.notice, s.noticeOk = message, ok
end

local function Craft(s)
    local item = s.groups[s.group][s.index]
    if not item or not Available(s) then return end
    if not PrepareItem(item, Progress(s)) then
        Notice(s, false, '材料不足')
        return
    end
    local ok, message = Store.CraftFurniture(s.callbacks.rig, item.id)
    Notice(s, ok, message or (ok and ('已制作 ' .. item.name) or '制作失败，请重试'))
end

local function Openness(s)
    return Draw.ScrollProgress(s.elapsed, s.phase == 'closing', s.closeFrom)
end

local function Dismiss(s, request)
    if s.phase == 'closing' then return end
    s.closeFrom = Openness(s)
    s.phase, s.elapsed, s.pointer, s.request = 'closing', 0, nil, request
    TouchInput.Clear()
end

local function Place(s, manage)
    if not Available(s) then return end
    if manage then
        Dismiss(s, {}) -- A placement request without an item enters management.
        return
    end
    local item = s.groups[s.group][s.index]
    if not item then return end
    local _, count = PrepareItem(item, Progress(s))
    if count < 1 then
        Notice(s, false, '库存为零，请先制作')
        return
    end
    Dismiss(s, { id = item.id })
end

local function Activate(s, action)
    if not Available(s) then Dismiss(s); return end
    if type(action) == 'number' then Select(s, action)
    elseif action == 'inside' then SetGroup(s, 1)
    elseif action == 'outside' then SetGroup(s, 2)
    elseif action == 'previous' then Page(s, -1)
    elseif action == 'next' then Page(s, 1)
    elseif action == 'craft' then Craft(s)
    elseif action == 'place' then Place(s, false)
    elseif action == 'manage' then Place(s, true)
    elseif action == 'close' then Dismiss(s) end
    SaveSelection(s)
end

local function Position(event)
    local x, y, scale = Draw.ScrollMetrics()
    local unit = UI.GetScale() * Draw.PixelToHUD()
    return (event.x * unit - x) / scale, (event.y * unit - y) / scale
end

local function Hit(s, x, y)
    for _, hit in ipairs(s.hits) do
        if x >= hit.x and y >= hit.y and x < hit.x + hit.w and y < hit.y + hit.h then
            return hit.action
        end
    end
end

local function Consume(event)
    event:StopPropagation()
    event:PreventDefault()
end

local function NativeTouch()
    return TouchInput.IsEnabled() and not TouchInput.IsSimulated()
end

local function BlockMouse(s)
    return NativeTouch() or (s.touchUntil and GetTime():GetElapsedTime() < s.touchUntil)
end

local function Down(event)
    Consume(event)
    local s = session
    if not s or s.phase ~= 'open' then return end
    local mouse = event.pointerType == 'mouse'
    if mouse then
        if BlockMouse(s) or not event:IsPrimaryButton() then return end
    else
        s.touchUntil = GetTime():GetElapsedTime() + .5
        -- Some devices announce the emulated mouse down before touch down.
        if s.pointer and s.pointer.mouse then s.pointer = nil end
    end
    if s.pointer then return end
    local x, y = Position(event)
    local action = Hit(s, x, y)
    if action then
        s.pointer = { id = event.pointerId, mouse = mouse, action = action, x = x, y = y }
    end
end

local function Move(event)
    Consume(event)
    local p = session and session.pointer
    if not p or p.id ~= event.pointerId or p.mouse ~= (event.pointerType == 'mouse') then return end
    local x, y = Position(event)
    if math.abs(x - p.x) + math.abs(y - p.y) >= 6 then p.moved = true end
end

local function Up(event)
    Consume(event)
    local s = session
    if s and event.pointerType ~= 'mouse' then s.touchUntil = GetTime():GetElapsedTime() + .5 end
    local p = s and s.pointer
    if not p or p.id ~= event.pointerId or p.mouse ~= (event.pointerType == 'mouse') then return end
    s.pointer = nil
    if p.moved or (p.mouse and BlockMouse(s)) then return end
    local x, y = Position(event)
    if math.abs(x - p.x) + math.abs(y - p.y) >= 6 then return end
    if p.action == Hit(s, x, y) then Activate(s, p.action) end
end

local function Cancel(event)
    Consume(event)
    local p = session and session.pointer
    if p and p.id == event.pointerId and p.mouse == (event.pointerType == 'mouse') then
        session.pointer = nil
    end
end

local Layer = UI.Panel:Extend('PixelFurniturePanel')
function Layer:Render()
    if session and session.layer == self then UI.QueueOverlay(session.render) end
end

local function Render(vg, s)
    local x, y, scale, w, h = Draw.ScrollMetrics()
    local openness = Openness(s)
    s.hits = {}
    if openness <= 0 then return end
    local left, right = Draw.ScrollBounds(w, openness)
    Draw.Begin(vg, true)
    Draw.Save(vg)
    nvgTranslate(vg, x, y)
    nvgScale(vg, scale, scale)
    View.DrawPaper(vg, w, h, left, right)
    Draw.Save(vg)
    nvgIntersectScissor(vg, left + 12, 0, math.max(0, right - left - 24), h)
    local progress = Progress(s)
    View.Draw(vg, s, progress, PrepareItem, Materials, NativeTouch() or TouchInput.IsSimulated())
    Draw.Restore(vg)
    Draw.Restore(vg)
    Draw.Finish(vg)
end

local function Released()
    if input.numTouches > 0 or input:GetMouseButtonDown(MOUSEB_LEFT)
        or input:GetMouseButtonDown(MOUSEB_RIGHT) or input:GetMouseButtonDown(MOUSEB_MIDDLE) then
        return false
    end
    for _, key in pairs(RELEASE_KEYS) do if input:GetKeyDown(key) then return false end end
    return true
end

local function Finish(s)
    session = nil
    local layer = s.layer
    layer.props.onPointerDown, layer.props.onPointerUp = Consume, Consume
    layer.props.onPointerMove, layer.props.onPointerCancel = Consume, Consume
    UI.PopOverlay(layer)
    s.root:RemoveChild(layer)
    layer.absoluteLayout = { x = 0, y = 0, w = 0, h = 0 }
    layer:Destroy()
    s.receiver:UnsubscribeFromAllEvents()
    s.node:Remove()
    if input.mouseMode == MM_ABSOLUTE then input.mouseMode = s.mouseMode end
    TouchInput.Clear()
    s.callbacks.close()

    if s.request then
        local ok, message = s.callbacks.place(s.request.id)
        if ok then
            if message and message ~= '' then require('ui.CombatHUD').Say(message, 1.6) end
        else
            local failure = message or '暂时无法进入布置'
            if M.Open(s.callbacks) then
                local opened = session
                opened.group, opened.index = s.group, s.index
                opened.selectedByGroup = s.selectedByGroup
                Notice(opened, false, failure)
            else
                require('ui.CombatHUD').Say(failure, 1.8)
            end
        end
    end
end

local function Update(s, data)
    if session ~= s then return end
    s.elapsed = s.elapsed + math.min(.1, math.max(0, data:GetFloat('TimeStep')))
    if s.phase == 'closing' then
        if s.elapsed >= Draw.ScrollCloseTime and Released() then Finish(s) end
    elseif not Available(s) then Dismiss(s)
    elseif s.phase == 'opening' and s.elapsed >= Draw.ScrollOpenTime then s.phase = 'open' end
end

local function Key(s, data)
    if session ~= s or s.phase ~= 'open' then return end
    local key, repeated = data:GetInt('Key'), data:GetBool('Repeat')
    if key == KEY_LEFT or key == KEY_A then Select(s, s.index - 1)
    elseif key == KEY_RIGHT or key == KEY_D then Select(s, s.index + 1)
    elseif key == KEY_UP or key == KEY_W then Select(s, s.index - View.COLUMNS)
    elseif key == KEY_DOWN or key == KEY_S then Select(s, s.index + View.COLUMNS)
    elseif repeated then return
    elseif key == KEY_ESCAPE or key == KEY_U then Activate(s, 'close')
    elseif key == KEY_Q then Activate(s, 'inside')
    elseif key == KEY_E then Activate(s, 'outside')
    elseif key == KEY_PAGEUP then Activate(s, 'previous')
    elseif key == KEY_PAGEDOWN then Activate(s, 'next')
    elseif key == KEY_RETURN then Activate(s, 'craft')
    elseif key == KEY_P then Activate(s, 'place')
    elseif key == KEY_R then Activate(s, 'manage') end
    SaveSelection(s)
end

function M.Open(callbacks)
    if session then return session.phase ~= 'closing' end
    local root = UI.GetRoot()
    if not root or not callbacks or not callbacks.rig or not callbacks.available() then return false end
    local groups = { {}, {} }
    local first = 1
    for _, item in ipairs(Furniture.items) do
        local group = item.group == GROUPS[2] and groups[2] or groups[1]
        group[#group + 1] = item
        if group == groups[1] and item.id == 'chair_wood' then first = #group end
    end
    local s = {
        callbacks = callbacks, root = root, mouseMode = input.mouseMode,
        groups = groups, group = 1, index = first, selectedByGroup = { first, 1 },
        phase = 'opening', elapsed = 0, hits = {},
    }
    session = s
    s.render = function(vg) if session == s then Render(vg, s) end end
    s.layer = Layer {
        position = 'absolute', left = 0, top = 0, width = '100%', height = '100%',
        pointerEvents = 'auto',
        onPointerDown = Down, onPointerMove = Move, onPointerUp = Up,
        onPointerCancel = Cancel,
        onClick = function(_, event) if event then Consume(event) end end,
    }
    s.layer.focusable = false
    root:AddChild(s.layer)
    UI.PushOverlay(s.layer)
    s.node = Node()
    s.receiver = s.node:CreateScriptObject('LuaScriptObject')
    s.receiver:SubscribeToEvent('Update', function(_, _, data) Update(s, data) end)
    s.receiver:SubscribeToEvent('KeyDown', function(_, _, data) Key(s, data) end)
    s.receiver:SubscribeToEvent('MouseWheel', function(_, _, data)
        local wheel = data:GetInt('Wheel')
        if session == s and s.phase == 'open' and not s.pointer and wheel ~= 0 then
            Activate(s, wheel > 0 and 'previous' or 'next')
        end
    end)
    s.receiver:SubscribeToEvent('InputFocus', function(_, _, data)
        if not data:GetBool('Focus') or data:GetBool('Minimized') then
            s.pointer, s.request = nil, nil
        end
    end)
    input.mouseMode = MM_ABSOLUTE
    TouchInput.Clear()
    return true
end

function M.IsOpen() return session ~= nil end

function M.Close(immediate)
    local s = session
    if not s then return true end
    s.request = nil
    if immediate then Finish(s) else Dismiss(s) end
    return true
end

return M
