-- The furniture sprites and the common scroll both use native-sized texels.
local Draw = require('ui.PixelDraw')
local V = { COLUMNS = 2, PAGE_SIZE = 6 }

local P = {
    backing = {234,231,216}, paper = {244,241,228}, soft = {228,230,215},
    line = {186,192,178}, edge = {136,149,140}, ink = {49,62,68},
    muted = {82,100,94}, green = {46,82,75}, light = {250,244,222},
    gold = {215,177,102}, red = {140,67,50},
}
local SPRITE, ATLAS = 26, 'ui/furniture/catalog.png'
local ICONS = {
    bed_single = 0, desk_study = 1, chair_wood = 2, bookshelf = 3, fireplace = 4,
    table_dining = 5, stool_round = 6, nightstand = 7, weapon_rack = 8, carpet_weave = 9,
    bench_garden = 10, stone_well = 11, pergola = 12, lamppost = 13, woodpile = 14,
    planter_box = 15, table_parasol = 16, pier_bollard = 17, outdoor_grill = 18, stone_lantern = 19,
}
local GRID_X, CARD_W, CARD_H, COL_GAP, ROW_GAP = 20, 94, 34, 5, 5
local DETAIL_X, DETAIL_R = 224, 360
local bounds = {}

local function Text(vg, label, x, y, size, color, align)
    Draw.Text(vg, label, x, y, size, color or P.ink, align)
end

local function Fit(vg, value, width, size)
    if Draw.TextWidth(vg, value, size, bounds) <= width then return value end
    local last = ''
    for _, code in utf8.codes(value) do
        local nextText = last .. utf8.char(code)
        if Draw.TextWidth(vg, nextText .. '…', size, bounds) > width then break end
        last = nextText
    end
    return last .. '…'
end

local function Line(vg, x, y, width)
    Draw.Rect(vg, x, y, width, 1, P.line)
end

local function Add(s, action, x, y, w, h)
    s.hits[#s.hits + 1] = { action = action, x = x, y = y, w = w, h = h }
end

local function Button(vg, s, action, label, x, y, w, h, active, disabled)
    local edge = active and P.green or (disabled and P.line or P.edge)
    local fill = active and P.green or (disabled and P.soft or P.paper)
    Draw.Rect(vg, x, y, w, h, edge)
    Draw.Rect(vg, x + 1, y + 1, w - 2, h - 2, fill)
    Text(vg, label, x + w / 2, y + h / 2, 8,
        active and P.light or (disabled and P.muted or P.ink), NVG_ALIGN_CENTER)
    if not disabled then Add(s, action, x, y, w, h) end
end

local function Icon(vg, id, x, y)
    local tile = ICONS[id]
    if tile == nil then return end
    Draw.ImagePixels(vg, ATLAS, x, y, tile % 5 * SPRITE, tile // 5 * SPRITE, SPRITE, SPRITE)
end

local function Card(vg, s, item, index, position, affordable, count)
    local x = GRID_X + (position - 1) % V.COLUMNS * (CARD_W + COL_GAP)
    local y = 49 + (position - 1) // V.COLUMNS * (CARD_H + ROW_GAP)
    local selected = index == s.index
    Draw.Rect(vg, x, y, CARD_W, CARD_H, selected and P.green or P.line)
    Draw.Rect(vg, x + 1, y + 1, CARD_W - 2, CARD_H - 2, selected and P.soft or P.paper)
    if selected then Draw.Rect(vg, x + 1, y + 5, 2, 24, P.gold) end
    Icon(vg, item.id, x + 4, y + 4)
    Text(vg, Fit(vg, item.name, CARD_W - 36, 7), x + 31, y + 11, 7)
    Text(vg, '库存 ' .. Draw.Number(count), x + 31, y + 24, 6, count > 0 and P.green or P.muted)
    Text(vg, affordable and '可制作' or '缺材料', x + CARD_W - 5, y + 24, 6,
        affordable and P.green or P.red, NVG_ALIGN_RIGHT)
    Add(s, index, x, y, CARD_W, CARD_H)
end

local function DrawRecipe(vg, s, item, progress, itemState, materials)
    if not item then return end
    local affordable, count = itemState(item, progress)
    Icon(vg, item.id, DETAIL_X, 47)
    Text(vg, Fit(vg, item.name, DETAIL_R - DETAIL_X - 32, 9), DETAIL_X + 31, 54, 9)
    Text(vg, '可摆放库存  ' .. Draw.Number(count), DETAIL_X + 31, 68, 7,
        count > 0 and P.green or P.muted)
    Line(vg, DETAIL_X, 79, DETAIL_R - DETAIL_X)
    Text(vg, '制作材料', DETAIL_X, 87, 7, P.muted)
    Text(vg, '持有 / 需要', DETAIL_R, 87, 7, P.muted, NVG_ALIGN_RIGHT)
    local costs = item.cost
    if costs then
        local gap = math.min(18, 60 // math.max(1, #costs - 1))
        for i, cost in ipairs(costs) do
            local mat = materials.ById[cost.id]
            local owned = materials.Count(progress, cost.id)
            local y = 103 + (i - 1) * gap
            if mat and mat.icon then Draw.ImagePixels(vg, mat.icon, DETAIL_X, y - 10) end
            Text(vg, mat and mat.name or cost.id, DETAIL_X + 23, y, 8)
            Text(vg, Draw.Number(owned) .. ' / ' .. Draw.Number(cost.count),
                DETAIL_R, y, 8, owned >= cost.count and P.green or P.red, NVG_ALIGN_RIGHT)
        end
    else
        Text(vg, '暂无配方', DETAIL_X, 106, 8, P.muted)
    end
    Button(vg, s, 'craft', '制作', DETAIL_X, 169, 65, 27, affordable, not affordable)
    Button(vg, s, 'place', '摆放', DETAIL_X + 71, 169, 65, 27, count > 0, count < 1)
end

function V.DrawPaper(vg, width, height, left, right)
    Draw.Rect(vg, left, 0, right - left, height, P.backing)
    Draw.ScrollPaper(vg, width, height, left, right)
end

function V.Draw(vg, s, progress, itemState, materials, touch)
    Draw.Rect(vg, 21, 22, 1, 7, P.edge)
    Draw.Rect(vg, 18, 25, 7, 1, P.edge)
    Draw.Rect(vg, 20, 24, 3, 3, P.gold)
    Text(vg, '家具目录', 29, 25, 10)
    Button(vg, s, 'inside', '室内', 95, 12, 51, 27, s.group == 1)
    Button(vg, s, 'outside', '室外', 151, 12, 51, 27, s.group == 2)
    Button(vg, s, 'manage', '整理 / 收回', 224, 12, 79, 27)
    Button(vg, s, 'close', '收起 ×', 310, 12, 50, 27)
    Line(vg, 17, 44, 346)
    Draw.Rect(vg, 216, 46, 1, 151, P.line)

    local items = s.groups[s.group]
    local page = (s.index - 1) // V.PAGE_SIZE + 1
    local pages = math.max(1, math.ceil(#items / V.PAGE_SIZE))
    local first = (page - 1) * V.PAGE_SIZE + 1
    for i = first, math.min(#items, first + V.PAGE_SIZE - 1) do
        local affordable, count = itemState(items[i], progress)
        Card(vg, s, items[i], i, i - first + 1, affordable, count)
    end
    Button(vg, s, 'previous', '‹ 上一页', GRID_X, 169, 61, 27, false, page == 1)
    Text(vg, page .. ' / ' .. pages, 116, 183, 8, P.ink, NVG_ALIGN_CENTER)
    Button(vg, s, 'next', '下一页 ›', 152, 169, 61, 27, false, page >= pages)
    DrawRecipe(vg, s, items[s.index], progress, itemState, materials)

    if s.notice then
        Text(vg, Fit(vg, s.notice, 335, 7), 190, 202, 7,
            s.noticeOk and P.green or P.red, NVG_ALIGN_CENTER)
    elseif not touch then
        Text(vg, '方向键选家具 · Enter 制作 · P 摆放 · R 整理 · Esc 收起',
            190, 202, 6, P.muted, NVG_ALIGN_CENTER)
    end
end

return V
