-- 石甲巨兽休眠时坐着的基座环：三级台阶、蓝灯、四根灯柱。它是场景件，破封时沉入地面。
-- 地面空间：原点在龙庭地砖上、龟壳轴线正下方。
local Sculpt = require('combat.enemies.models.VoxelSculpt')
local Beast = require('combat.enemies.models.ColossusBeast')
local M = {}
local MAT = Beast.MAT
local sqrt, abs, floor, atan, deg = math.sqrt, math.abs, math.floor, math.atan, math.deg

M.OUTER = 1.36   -- 相对壳沿椭圆的外扩比例

local function rho(X, Z)
    local zr = Z >= 0 and 4.4 or 6.2
    return sqrt((X / 4.7) ^ 2 + (Z / zr) ^ 2)
end
M.Rho = rho

---@return table data {size, palette, parts}
function M.Build()
    local g = Sculpt.New(Beast.SIZE)
    local top = Beast.DORMANT_Y
    g:Shape(-6.6, 0, -8.6, 6.6, top, 6.2, function(X, Y, Z, x, y, z)
        local r = rho(X, Z)
        if r > M.OUTER then return nil end
        local h = (r < .84 and .2) or (r < 1.08 and top) or (r < 1.18 and .7) or (r < 1.27 and .4) or .2
        if Y > h then return nil end
        if r < .84 then return MAT.JOINT end
        local a = deg(atan(X, Z)) % 30
        if Y > h - .21 then
            if r > 1.04 and r < 1.08 then return MAT.GOLD end
            return Sculpt.Hash(floor(x / 2), y, floor(z / 2)) < .6 and MAT.MARBLE or MAT.MARBLE_B
        end
        -- 外立面上每 30° 一盏蓝灯
        if r > 1.14 and r < 1.18 and Y > .42 and a > 11 and a < 19 then return MAT.GLOW end
        if Y > h - .41 and r > 1.0 then return MAT.GOLD_D end
        return Sculpt.Hash(floor((x + z) / 2), y, 7) < .6 and MAT.STONE or MAT.STONE_D
    end)
    -- 四根矮灯柱
    for sx = -1, 1, 2 do
        for sz = -1, 1, 2 do
            local px, pz = sx * 4.0, sz > 0 and 3.75 or -5.3
            g:Shape(px - .4, .4, pz - .4, px + .4, 1.9, pz + .4, function(X, Y)
                if Y > 1.7 then return abs(X - px) < .2 and MAT.GOLD or nil end
                if Y > 1.3 then return MAT.GLOW end
                if Y > 1.1 then return MAT.GOLD end
                return MAT.MARBLE
            end)
        end
    end
    local part = g:Hollow():Part('plinth', { 0, 0, 0 })
    part.space = 'ground'
    return { size = Beast.SIZE, palette = Beast.PALETTE, parts = { part } }
end

return M
