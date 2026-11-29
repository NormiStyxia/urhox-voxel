-- 六翼时之圣像：封印石甲巨兽的神使像。纯体素数据，不调用引擎。
-- 原点在插销底面圆心（落进壳顶圆台的插槽底），+Z 是正面，Y 向上，单位米。
local Sculpt = require('combat.enemies.models.VoxelSculpt')
local Beast = require('combat.enemies.models.ColossusBeast')
local M = {}
local MAT = Beast.MAT
local MARBLE, MARBLE_B, STONE, JOINT, GOLD, GOLD_D, GLOW, CORE =
    MAT.MARBLE, MAT.MARBLE_B, MAT.STONE, MAT.JOINT, MAT.GOLD, MAT.GOLD_D, MAT.GLOW, MAT.CORE
local sqrt, abs, max, min, floor, atan = math.sqrt, math.abs, math.max, math.min, math.floor, math.atan

M.SIZE = .125
M.PIN_RADIUS = Beast.SOCKET_RADIUS - .04
M.PIN_DEPTH = Beast.SOCKET_DEPTH
M.WINGSPAN = 10.4
M.HEIGHT = 8.3                 -- 插销底到光环尖
M.CRYSTAL = { 0, 4.3, .9 }   -- 掌心蓝晶，碎时的瞄准点

local D = M.PIN_DEPTH          -- 圆台顶面的高度
local FEET, SHOULDER = D + .15, D + 4.5

local function robeMat(X, Z, x, y, z)
    -- 竖向衣褶：按方位角分瓣
    local fold = floor(atan(X, Z) * 5.1 + 40)
    if fold % 2 == 0 then return MARBLE end
    return Sculpt.Hash(x, y, z) < .8 and MARBLE_B or MARBLE
end

local function figure(g)
    -- 插销与薄底盘
    g:Shape(-1.5, 0, -1.5, 1.5, FEET, 1.5, function(X, Y, Z)
        local r = sqrt(X * X + Z * Z)
        if Y < D then return r < M.PIN_RADIUS and (r > M.PIN_RADIUS - .13 and GOLD_D or STONE) or nil end
        if r < 1.25 then return r > 1.08 and GOLD or MARBLE end
    end)
    -- 长袍：下摆外张，正面开襟露出暗色内袍与一道蓝光
    g:Shape(-1.5, FEET, -1.3, 1.5, SHOULDER, 1.3, function(X, Y, Z, x, y, z)
        local t = (SHOULDER - Y) / (SHOULDER - FEET)
        local rx = .56 + .62 * t ^ 1.5
        local rz = .46 + .5 * t ^ 1.5
        local d = sqrt((X / rx) ^ 2 + (Z / rz) ^ 2)
        if d > 1 then return nil end
        local open = .1 + .3 * t
        if Z > 0 and abs(X) < open + .14 and t > .12 then
            if abs(X) < open then
                if d > .8 then return nil end
                return (abs(X) < .07 and t < .55) and GLOW or JOINT
            end
            return GOLD
        end
        if t > .93 then return GOLD end
        if d > .86 and Z < -.1 and abs(X) < .2 then
            -- 背脊金带，三枚方扣
            local band = (Y - D) % .8
            return band < .42 and GOLD or GOLD_D
        end
        return robeMat(X, Z, x, y, z)
    end)
    -- 脚尖
    for sx = -1, 1, 2 do g:Ellipsoid(sx * .22, FEET + .12, .62, .16, .14, .26, MAT.BONE) end
    -- 肩与披肩
    g:Ellipsoid(0, SHOULDER - .05, -.02, .8, .36, .55, function(X, Y, Z, x, y, z)
        if Y < SHOULDER - .26 then return GOLD end
        return robeMat(X, Z, x, y, z)
    end)
    -- 双臂合于胸前托晶：宽袖
    for sx = -1, 1, 2 do
        g:Limb(sx * .66, SHOULDER - .1, 0, sx * .7, SHOULDER - .9, .3, .26, .28, MARBLE)
        g:Limb(sx * .7, SHOULDER - .9, .3, sx * .2, SHOULDER - .7, .8, .28, .17, function(_, _, _, _, _, _, t)
            return t > .82 and MAT.BONE or (t < .16 and GOLD or MARBLE_B)
        end)
    end
    -- 掌心蓝晶：竖直的菱形
    local c = M.CRYSTAL
    g:Shape(c[1] - .3, c[2] - .6, c[3] - .3, c[1] + .3, c[2] + .6, c[3] + .3, function(X, Y, Z)
        local k = abs(Y - c[2]) / .58
        if abs(X - c[1]) + abs(Z - c[3]) < .26 * (1 - k) + .03 then
            return (abs(X - c[1]) + abs(Z - c[3]) < .1) and CORE or GLOW
        end
    end)
    -- 兜帽：尖顶，面部是空的暗洞，洞口一圈金边
    local hy = SHOULDER + .62
    g:Shape(-.9, SHOULDER - .2, -.9, .9, hy + 1.4, .9, function(X, Y, Z, x, y, z)
        local up = Y - hy
        local rx, ry, rz = .7, up > 0 and 1.25 or .75, .74
        local d = (X / rx) ^ 2 + (up / ry) ^ 2 + ((Z + .04) / rz) ^ 2
        if up > 0 then d = d + up * .55 end
        if d > 1 then return nil end
        local face = (X / .4) ^ 2 + ((up + .02) / .58) ^ 2
        if Z > .05 and face < 1 then
            if Z > .3 then return false end
            return JOINT
        end
        if Z > .22 and face < 1.75 then return GOLD end
        return robeMat(X, Z, x, y, z)
    end)
end

-- 翼的前缘折线（|x|, y），羽片从前缘向下垂。三对：上扬、平展、下垂。
local WINGS = {
    { id = 'upper', z = -.62, depth = 1.55, pts = { { .45, SHOULDER - .1 }, { 1.7, SHOULDER + .15 }, { 2.6, SHOULDER + 1.25 }, { 5.2, SHOULDER + 2.35 } } },
    { id = 'mid', z = -.50, depth = 1.25, pts = { { .45, SHOULDER - .5 }, { 1.9, SHOULDER - .75 }, { 2.7, SHOULDER - .1 }, { 5.2, SHOULDER + .45 } } },
    { id = 'lower', z = -.38, depth = 1.35, pts = { { .45, SHOULDER - .95 }, { 1.6, SHOULDER - 1.5 }, { 2.5, SHOULDER - 1.35 }, { 5.0, SHOULDER - 2.6 } } },
}
local function lead(pts, ax)
    for i = 1, #pts - 1 do
        local a, b = pts[i], pts[i + 1]
        if ax >= a[1] and ax <= b[1] then return a[2] + (b[2] - a[2]) * (ax - a[1]) / (b[1] - a[1]) end
    end
end

local function wings(g, sx)
    for _, w in ipairs(WINGS) do
        local tipX = w.pts[#w.pts][1]
        g:Shape(sx > 0 and .4 or -tipX, D, -1.6, sx > 0 and tipX or -.4, M.HEIGHT, 0, function(X, Y, Z)
            local ax = X * sx
            local top = lead(w.pts, ax)
            if not top then return nil end
            local zc = w.z - ax * .1
            if abs(Z - zc) > .13 then return nil end
            local t = (ax - .45) / (tipX - .45)
            -- 羽片一枚 0.375m 宽，长短参差；翼根窄、翼中最长、翼尖收
            local feather = floor(ax / .375)
            local span = w.depth * min(1, .35 + t * 2.2) * (1 - .78 * max(0, t - .3) / .7)
            span = span * (.82 + .3 * Sculpt.Hash(feather, 3, sx + 5)) + .2
            local below = top - Y
            if below < 0 or below > span then return nil end
            if below < .26 then return GOLD end
            if below > span * .42 and below < span * .42 + .13 and t > .12 and t < .8 then return GOLD_D end
            if ax % .375 < .125 and below > .5 then return MARBLE_B end
            return MARBLE
        end)
        -- 翼折处的金扣
        local j = w.pts[3]
        g:Box(sx * j[1] - .13, j[2] - .4, w.z - j[1] * .1 - .19, sx * j[1] + .13, j[2] - .1, w.z - j[1] * .1 + .19, GOLD_D)
    end
end

local function halo(g)
    local cy = M.HEIGHT - 1.1
    g:Shape(-1.9, cy - 1.1, -1.2, 1.9, cy + 1.1, 1.2, function(X, Y, Z)
        local r = sqrt(X * X + Z * Z)
        -- 横环
        if abs(Y - cy) < .13 and abs(r - .98) < .14 then return GOLD end
        -- 上下的星芒尖与左右的短芒
        local up = abs(Y - cy)
        if abs(X) + abs(Z) < .2 * (1 - up / 1.08) + .03 then return up < .3 and GOLD_D or GOLD end
        if abs(Z) < .07 and abs(X) > .98 and up < .2 * (1 - (abs(X) - .98) / .85) then return GOLD end
    end)
end

---@return table data {size, palette, parts}；parts: figure（含插销）、wing_l、wing_r、halo
function M.Build()
    local parts = {}
    local function add(id, pivot, fn)
        local g = Sculpt.New(M.SIZE)
        fn(g)
        local part = g:Hollow():Part(id, pivot)
        part.space = 'seat'
        parts[#parts + 1] = part
    end
    add('figure', { 0, 0, 0 }, figure)
    add('wing_r', { .45, SHOULDER - .5, -.5 }, function(g) wings(g, 1) end)
    add('wing_l', { -.45, SHOULDER - .5, -.5 }, function(g) wings(g, -1) end)
    add('halo', { 0, M.HEIGHT - 1.1, 0 }, halo)
    return { size = M.SIZE, palette = Beast.PALETTE, parts = parts }
end

return M
