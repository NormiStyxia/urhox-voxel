-- 石甲巨兽：龟壳基座与完全体。龟壳只有一份几何，休眠时是地表神殿，苏醒后是背甲。
-- 这里只产出体素数据和晶槽位置，不调用引擎；晶柱由 AttachCrystals 用场景的六棱晶挂上去。
-- 模型空间：+Z 头部，+X 右侧，Y 向上，地面 y = 0，站立姿态。原点是壳顶圆台的轴线。
local Sculpt = require('combat.enemies.models.VoxelSculpt')
local M = {}

M.SIZE = .2
M.SHELL_Y = 2.8      -- 站立时壳底离地
M.RISE = 1.8         -- 休眠 → 站立，壳抬升的高度
M.SHELL_HEIGHT = 3.6 -- 壳底到圆台顶面
M.SOCKET_RADIUS, M.SOCKET_DEPTH = .9, .4

local MARBLE, MARBLE_B, STONE, STONE_D, JOINT, GOLD, GOLD_D, GLOW, BONE, MOUTH, BELLY, CORE, EYE =
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13
M.MAT = { MARBLE = MARBLE, MARBLE_B = MARBLE_B, STONE = STONE, STONE_D = STONE_D, JOINT = JOINT, GOLD = GOLD,
    GOLD_D = GOLD_D, GLOW = GLOW, BONE = BONE, MOUTH = MOUTH, BELLY = BELLY, CORE = CORE, EYE = EYE }
M.PALETTE = {
    { name = 'marble', rgb = { 232, 226, 212 }, roughness = .80 },
    { name = 'marble_shade', rgb = { 208, 201, 188 }, roughness = .84 },
    { name = 'stone', rgb = { 150, 148, 146 }, roughness = .90 },
    { name = 'stone_dark', rgb = { 104, 104, 108 }, roughness = .93 },
    { name = 'joint', rgb = { 52, 56, 68 }, roughness = .96 },
    { name = 'gold', rgb = { 236, 180, 62 }, roughness = .36, metallic = .85 },
    { name = 'gold_dark', rgb = { 184, 130, 44 }, roughness = .44, metallic = .85 },
    { name = 'rune_glow', rgb = { 60, 140, 255 }, roughness = .30, emission = 1.4 },
    { name = 'bone', rgb = { 244, 238, 220 }, roughness = .62 },
    { name = 'mouth', rgb = { 112, 44, 48 }, roughness = .80 },
    { name = 'belly', rgb = { 176, 160, 132 }, roughness = .88 },
    { name = 'core', rgb = { 150, 220, 255 }, roughness = .25, emission = 2.2 },
    { name = 'eye', rgb = { 70, 170, 255 }, roughness = .20, emission = 3.0 },
}

local sqrt, abs, max, min, floor, atan, sin, cos, pi = math.sqrt, math.abs, math.max, math.min, math.floor,
    math.atan, math.sin, math.cos, math.pi
local Hash, Smooth = Sculpt.Hash, Sculpt.Smooth

-- 砌块明暗：两格宽、一格高的错缝砖，同一块砖同一个色调。
local function brick(a, b, x, y, z)
    local row = y
    local u = floor((x + z + (row % 2)) / 2)
    return Hash(u, row, floor((x - z) / 3)) < .62 and a or b
end

local A, ZF, ZB = 4.7, 4.5, 6.1      -- 穹面半轴：左右、前、后
local PLATFORM = 1.8
-- 两侧各六个晶槽：与正前方的夹角（度）、径向位置、晶柱长度、粗细。
local SOCKETS = {
    { 27, .64, 2.5, .34 }, { 52, .74, 2.9, .38 }, { 78, .70, 2.3, .32 },
    { 104, .72, 2.7, .36 }, { 129, .70, 2.4, .33 }, { 153, .66, 2.0, .29 },
}

local function rho(X, Z)
    local zr = Z >= 0 and ZF or ZB
    return sqrt((X / A) ^ 2 + (Z / zr) ^ 2)
end
-- 穹面本体的高度（壳底为 0）。
local function dome(r)
    if r >= 1 then return 0 end
    return .5 + 2.7 * (1 - r ^ 2.2) ^ .75
end
M.DomeHeight = function(X, Z) return dome(rho(X, Z)) end

-- 四条正向脊与四条斜向星芒。返回抬高量与是否金边。
local SPINES = { { 1, 0, 5.2 }, { -1, 0, 5.2 }, { 0, -1, 6.6 } }
local function ridge(X, Z)
    local lift, gold = 0, false
    for _, d in ipairs(SPINES) do
        local along = X * d[1] + Z * d[2]
        local across = abs(X * d[2] - Z * d[1])
        if along > 1.5 then
            local t = (along - 1.5) / (d[3] - 1.5)
            local half = .62 - .34 * t
            if across < half and t < 1 then
                lift = max(lift, .5 - .12 * t)
                gold = gold or across > half - .2
            end
        end
    end
    for sx = -1, 1, 2 do
        for sz = -1, 1, 2 do
            local along = (X * sx + Z * sz) * .7071
            local across = abs(X * sx - Z * sz) * .7071
            if along > 1.7 and along < 4.3 then
                local t = (along - 1.7) / 2.6
                local half = (t < .35 and .35 + 1.3 * t or .80 * (1 - (t - .35) / .65))
                if across < half then
                    lift = max(lift, .3)
                    gold = gold or across > half - .2
                end
            end
        end
    end
    return lift, gold
end

---@param g table VoxelSculpt grid
---@param y0 number 壳底在模型空间的高度
local function sculptShell(g, y0)
    local s = M.SIZE
    -- 穹面、圆台、鳞甲带。按列计算，再自下而上填。
    for x = floor(-5.6 / s), floor(5.6 / s) do
        local X = (x + .5) * s
        for z = floor(-6.8 / s), floor(5.2 / s) do
            local Z = (z + .5) * s
            local r = rho(X, Z)
            local rr = sqrt(X * X + Z * Z)
            local top, mat, body, bottom = 0, MARBLE, STONE, 0
            if rr <= PLATFORM then
                top = M.SHELL_HEIGHT
                mat = rr > PLATFORM - .22 and GOLD or ((rr > 1.25 and rr < 1.42) and STONE or MARBLE)
                if rr < M.SOCKET_RADIUS then
                    top = M.SHELL_HEIGHT - M.SOCKET_DEPTH
                    -- 槽底四向星芒刻线
                    local d = min(abs(X), abs(Z))
                    mat = (d < .1 and rr < .78) and GOLD or JOINT
                elseif rr < M.SOCKET_RADIUS + .2 then mat = GOLD_D end
            elseif r < 1 then
                local h = dome(r)
                local u = (r - .34) / .66
                local theta = atan(X, Z)
                u = u - .05 * abs(sin(4 * theta))
                local band = max(0, min(4, floor(u * 5)))
                local t = max(0, u * 5 - band)
                local lip = .30 * t * t
                top = h + lip
                mat = band % 2 == 0 and MARBLE or STONE
                if t > .80 then mat = GOLD_D end
                if r > .93 then top, mat = max(top, .72), GOLD end
                local lift, gold = ridge(X, Z)
                if lift > 0 then
                    top = h + lift + .1
                    mat = gold and GOLD or MARBLE
                end
            else
                -- 壳沿之外：只有脊的尖鳍伸出去，末端向上挑起
                local lift, gold = ridge(X, Z)
                if lift > 0 then
                    local reach = max(abs(X) - 4.4, -Z - 5.7)
                    local hook = max(0, reach - .15)
                    top = .95 + hook * 1.0
                    bottom = .45 + hook * .9
                    mat = (gold or hook > .25) and GOLD or MARBLE
                    body = mat
                end
            end
            if top > 0 then
                local j1 = floor((y0 + top) / s - .5)
                local j0 = floor((y0 + bottom) / s + .5)
                for y = j0, j1 do
                    local m = body
                    if y >= j1 - 1 then
                        m = mat
                        if m == MARBLE then m = brick(MARBLE, MARBLE_B, x, y, z)
                        elseif m == STONE then m = brick(STONE, STONE_D, x, y, z) end
                    elseif r > .86 or rr > PLATFORM - .25 then
                        -- 侧壁：壳沿下的立面
                        m = brick(STONE, STONE_D, x, y, z)
                        if y - j0 == 2 and r > .9 then m = GOLD_D end
                    end
                    if y == j0 and bottom == 0 then m = STONE_D end
                    g:Set(x, y, z, m)
                end
            end
        end
    end

    -- 正面神龛：尖拱山墙从壳沿一直升到圆台前缘，门洞里透蓝光。
    local function gable(zFront, depth, apex, half, open)
        g:Shape(-half - .3, y0, zFront - depth, half + .3, y0 + apex + .9, zFront + .01, function(X, Y, Z, x, y, z)
            local ax = abs(X)
            local yl = Y - y0
            local edge = apex - ax * (apex - .7) / half
            if ax > half or yl > edge then
                -- 尖顶饰
                if ax < .12 and yl < apex + .75 - ax * 4 and Z > zFront - .5 then return GOLD end
                return nil
            end
            local inset = zFront - Z
            local frame = edge - yl
            local side = half - ax
            local rim = min(frame, side * 1.6)
            if inset < .41 then
                if rim < .34 then return GOLD end
                if rim < .68 then return brick(MARBLE, MARBLE_B, x, y, z) end
                if rim < .92 then return GOLD end
            elseif rim < .34 then return GOLD_D end
            if open then
                -- 门洞：内层尖拱
                local door = (apex - 1.25) - ax * 1.55
                if ax < .82 and yl < door then
                    if inset < depth - .4 then return false end
                    return (ax < .22 or yl < .3) and GLOW or JOINT
                end
            else
                -- 背面：层层内收的金色人字纹
                local k = floor(frame / .46)
                if inset < .41 then return (k % 2 == 1) and GOLD or brick(MARBLE, MARBLE_B, x, y, z) end
            end
            if inset < .41 then return JOINT end
            return brick(STONE, STONE_D, x, y, z)
        end)
    end
    gable(4.9, 3.2, 3.35, 1.75, true)
    -- 山墙屋脊与两侧护翼：从尖顶斜落到壳沿，翼尖挑金钩
    g:Shape(-3.6, y0, 2.0, 3.6, y0 + 3.2, 4.7, function(X, Y, Z, x, y, z)
        local ax = abs(X)
        if ax < 1.75 then return nil end
        local yl = Y - y0
        local t = (ax - 1.75) / 1.7
        if t > 1 then return nil end
        local line = 2.5 - 1.75 * t + (t > .82 and (t - .82) * 3.4 or 0)
        local depth = Z - (3.3 + .9 * (1 - t))
        if depth < 0 or depth > .62 then return nil end
        if yl > line or yl < line - .75 then return nil end
        if yl > line - .22 or t > .86 then return GOLD end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    gable(-6.25, 1.6, 2.55, 1.5, false)
    -- 尾孔
    g:Shape(-.5, y0, -6.8, .5, y0 + .9, -5.2, function(X, Y, Z)
        if abs(X) < .42 and Y - y0 < .78 and Z < -5.6 then return JOINT end
    end)

    -- 十二个晶槽：凿孔、暗底、金箍。
    local sockets = {}
    for side = -1, 1, 2 do
        for _, spec in ipairs(SOCKETS) do
            local a = math.rad(spec[1]) * side
            local sx, sz = sin(a), cos(a)
            local zr = sz >= 0 and ZF or ZB
            -- 沿该方向求 rho = spec[2] 的位置
            local k = spec[2] / sqrt((sx / A) ^ 2 + (sz / zr) ^ 2)
            local X, Z = sx * k, sz * k
            local h = dome(spec[2]) + .1
            g:Shape(X - .7, y0 + h - .9, Z - .7, X + .7, y0 + h + .7, Z + .7, function(px, py, pz, _, _, _, current)
                local d = sqrt((px - X) ^ 2 + (pz - Z) ^ 2)
                if d < .34 then
                    if py > y0 + h - .35 then return false end
                    if current and py > y0 + h - .6 then return JOINT end
                elseif d < .58 and current and py > y0 + h - .5 then return GOLD_D end
            end)
            sockets[#sockets + 1] = { x = X, y = y0 + h - .25, z = Z, yaw = math.deg(a),
                tilt = 38 + 4 * ((#sockets % 3) / 2), length = spec[3], radius = spec[4], side = side }
        end
    end
    return sockets
end

-- 壳的体素（模型空间，站立高度）与晶槽。
local function shellGrid()
    local g = Sculpt.New(M.SIZE)
    local sockets = sculptShell(g, M.SHELL_Y)
    return g, sockets
end

-- 腿：髋 → 膝 → 踝的粗柱，膝上扣金护甲，踝部金箍，三枚象牙色趾爪。
local function sculptLeg(g, sx, front)
    local hz = front and 3.0 or -3.7
    local kz = front and 3.35 or -3.95
    local az = front and 3.3 or -3.75
    local hip = { 3.15 * sx, 3.1, hz }
    local knee = { 3.95 * sx, 1.75, kz }
    local ankle = { 4.05 * sx, .75, az }
    g:Limb(hip[1], hip[2], hip[3], knee[1], knee[2], knee[3], 1.2, 1.08, function(_, _, _, x, y, z)
        return (floor(y / 2) % 2 == 0) and brick(STONE, STONE_D, x, y, z) or STONE_D
    end)
    g:Limb(knee[1], knee[2], knee[3], ankle[1], ankle[2], ankle[3], 1.05, .98, function(_, Y, _, x, y, z)
        if Y > .82 and Y < 1.16 then return GOLD end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    -- 足掌
    local fz = az + .55
    g:Shape(ankle[1] - 1.3, 0, fz - 1.45, ankle[1] + 1.3, .85, fz + 1.45, function(X, Y, Z, x, y, z)
        local a, c = (X - ankle[1]) / 1.22, (Z - fz) / 1.4
        local d = a * a + c * c
        if d > 1 then return nil end
        if Y > .82 * (1 - d * .55) then return nil end
        if Y > .5 then return GOLD_D end
        return brick(STONE, STONE_D, x, y, z)
    end)
    -- 趾爪：三枚，向前伸出并下收
    for i = -1, 1 do
        local cx = ankle[1] + i * .72
        g:Shape(cx - .3, 0, fz + .9, cx + .3, .78, fz + 2.05, function(X, Y, Z)
            local t = (Z - (fz + .9)) / 1.15
            if abs(X - cx) > .29 * (1 - .45 * t) then return nil end
            if Y > .74 - .52 * t * t then return nil end
            return BONE
        end)
    end
    -- 膝甲：朝外、朝前的半个金壳，里面压白甲片
    local gz = front and 1 or -1
    g:Shape(knee[1] - 1.6, knee[2] - .75, knee[3] - 1.6, knee[1] + 1.6, knee[2] + 1.0, knee[3] + 1.6,
        function(X, Y, Z, x, y, z)
            local dx, dy, dz = X - knee[1], Y - knee[2], Z - knee[3]
            local d = sqrt(dx * dx + (dy * 1.15) ^ 2 + dz * dz)
            if d > 1.42 or d < 1.02 then return nil end
            local facing = (dx * sx * .8 + dz * gz * .6)
            if facing < .15 then return nil end
            local edge = min(dy + .75, 1.0 - dy, (facing - .15) * 2.2)
            if edge < .24 then return GOLD end
            return brick(MARBLE, MARBLE_B, x, y, z)
        end)
    return hip
end

local function legPart(id, sx, front)
    local g = Sculpt.New(M.SIZE)
    local hip = sculptLeg(g, sx, front)
    return g:Part(id, { hip[1], hip[2], hip[3] })
end

-- 躯干：壳下的灰石身体，腹面是浅色横纹，胸口嵌着核心。
local function bodyPart()
    local g = Sculpt.New(M.SIZE)
    g:Shape(-3.5, .8, -5.4, 3.5, 3.4, 4.3, function(X, Y, Z, x, y, z)
        local a, b, c = X / 3.4, (Y - 2.5) / 1.7, (Z + .6) / 4.8
        if a * a + b * b + c * c > 1 then return nil end
        if Y < 1.7 and abs(X) < 2.3 then
            return (floor((Z + 6) / .6) % 2 == 0) and BELLY or STONE
        end
        return brick(STONE, STONE_D, x, y, z)
    end)
    -- 胸口核心：金环里的发光晶核，平时被头颈挡在阴影里，倒地时朝外露出
    g:Shape(-.9, 1.0, 3.2, .9, 2.4, 4.4, function(X, Y, Z, _, _, _, current)
        local d = sqrt(X * X + (Y - 1.7) ^ 2)
        if not current or Z < 3.4 then return nil end
        if d < .42 then return CORE end
        if d < .66 then return GOLD end
    end)
    return g:Part('body', { 0, M.SHELL_Y, 0 })
end

-- 头颈：分节的颈、战盔颅骨、上颌。下颌单独成件，方便张嘴。
local NECK = { 0, 2.75, 4.0 }
local SKULL = { 0, 2.75, 6.55 }
local function headPart()
    local g = Sculpt.New(M.SIZE)
    g:Limb(NECK[1], NECK[2], NECK[3] - .6, 0, 2.55, 5.7, 1.02, .9, function(_, _, Z, x, y, z)
        return (floor(Z / .4) % 2 == 0) and BELLY or brick(STONE, STONE_D, x, y, z)
    end)
    -- 颅骨
    g:Shape(-1.5, 2.0, 5.2, 1.5, 4.0, 8.2, function(X, Y, Z, x, y, z)
        local a, b, c = X / 1.3, (Y - SKULL[2] - .1) / 1.02, (Z - SKULL[3]) / 1.45
        if a * a + b * b + c * c > 1 then return nil end
        if Y < 2.35 then return nil end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    -- 吻部（上颌）
    g:Shape(-1.0, 2.3, 7.2, 1.0, 3.25, 8.75, function(X, Y, Z, x, y, z)
        local t = (Z - 7.2) / 1.55
        local half = .92 - .38 * t
        if abs(X) > half then return nil end
        if Y > 3.2 - .42 * t then return nil end
        if Y < 2.5 then
            -- 上排牙：沿颌缘隔一格一颗
            local rim = abs(X) > half - .22 or t > .86
            if rim and (x + z) % 2 == 0 then return BONE end
            return nil
        end
        if Y < 2.72 and abs(X) < half - .22 and t < .86 then return MOUTH end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    -- 口腔后壁
    g:Box(-.7, 2.0, 6.9, .7, 2.5, 7.2, MOUTH)
    -- 眼：金眉甲下的蓝光
    for sx = -1, 1, 2 do
        g:Shape(sx * .55 - .5, 2.85, 7.0, sx * .55 + .5, 3.5, 7.9, function(X, Y, Z, _, _, _, current)
            local ax = X * sx
            if ax < .62 or ax > 1.28 then return nil end
            if Y > 3.22 and Y < 3.45 and Z < 7.85 then return GOLD end
            if current and Y > 2.95 and Y <= 3.22 and Z > 7.2 and Z < 7.7 and ax > .7 then return EYE end
        end)
        -- 颊刺：白色横刺
        g:Limb(sx * 1.1, 2.7, 6.8, sx * 2.35, 2.85, 6.3, .36, .10, MARBLE)
        -- 盔角：从眉后向后上方挑起
        g:Limb(sx * .85, 3.5, 6.7, sx * 1.5, 4.75, 5.5, .30, .10, GOLD)
        g:Limb(sx * 1.05, 3.3, 6.2, sx * 1.9, 3.95, 5.2, .24, .08, GOLD_D)
    end
    -- 额中金刃
    g:Shape(-.16, 3.3, 6.2, .16, 5.0, 8.2, function(_, Y, Z)
        local t = (Z - 6.2) / 2.0
        local peak = 3.55 + 1.35 * (1 - abs(t - .42) / .58)
        if Y < peak and t >= 0 and t <= 1 then return GOLD end
    end)
    -- 鼻梁金线
    g:Paint(-.16, 3.0, 7.6, .16, 3.4, 8.8, function() return GOLD_D end)
    return g:Part('head', { NECK[1], NECK[2], NECK[3] })
end

local JAW = { 0, 2.3, 6.9 }
local function jawPart()
    local g = Sculpt.New(M.SIZE)
    g:Shape(-.95, 1.55, 6.6, .95, 2.4, 8.55, function(X, Y, Z, x, y, z)
        local t = max(0, (Z - 6.9) / 1.65)
        local half = .86 - .36 * t
        if abs(X) > half then return nil end
        local floorY = 1.62 + .22 * t
        if Y < floorY then return nil end
        if Y > 2.05 then
            local rim = abs(X) > half - .22 or t > .84
            if rim and (x + z) % 2 == 1 and Z > 6.9 then return BONE end
            return nil
        end
        if Y > 1.86 and abs(X) < half - .22 and t < .84 then return MOUTH end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    -- 颏刺
    g:Limb(0, 1.7, 8.0, 0, 1.2, 8.3, .26, .08, BONE)
    return g:Part('jaw', { JAW[1], JAW[2], JAW[3] })
end

local TAIL = { 0, 2.6, -5.6 }
local function tailPart()
    local g = Sculpt.New(M.SIZE)
    local function seg(_, _, Z, x, y, z)
        return (floor(Z / .4) % 2 == 0) and BELLY or brick(STONE, STONE_D, x, y, z)
    end
    g:Limb(0, 2.6, -5.0, 0, 1.5, -6.9, .78, .52, seg)
    g:Limb(0, 1.5, -6.9, 0, 1.6, -7.8, .52, .34, seg)
    g:Limb(0, 1.6, -7.8, 0, 2.5, -8.2, .34, .12, BONE)
    return g:Part('tail', { TAIL[1], TAIL[2], TAIL[3] })
end

---@return table part, table[] sockets
function M.BuildCarapace()
    local g, sockets = shellGrid()
    return g:Part('shell', { 0, M.SHELL_Y, 0 }), sockets
end

---@return table[] parts
function M.BuildLimbs()
    return {
        bodyPart(), headPart(), jawPart(), tailPart(),
        legPart('foreleg_r', 1, true), legPart('foreleg_l', -1, true),
        legPart('hindleg_r', 1, false), legPart('hindleg_l', -1, false),
    }
end

-- 完全体：同一件龟壳加上身体、头颈、四足与尾。
---@return table data {size, palette, parts, crystalSockets}
function M.BuildFullBoss()
    local shell, sockets = M.BuildCarapace()
    local parts = { shell }
    for _, p in ipairs(M.BuildLimbs()) do parts[#parts + 1] = p end
    return { size = M.SIZE, palette = M.PALETTE, parts = parts, crystalSockets = sockets,
        parents = { jaw = 'head' } }
end

M.CRYSTAL_BASE = { 0 / 255, 0x55 / 255, 0xd4 / 255 }
M.CRYSTAL_GLOW = { 0 / 255, 0x44 / 255, 0xcc / 255 }

-- 把场景的六棱晶挂到壳上的十二个晶槽里。root 是壳的节点（壳局部坐标与模型空间一致）。
---@param root Node
---@param data table BuildFullBoss / BuildCarapace 返回的晶槽表所在的数据
---@return table[] crystals {node, body, tip, socket, material}
function M.AttachCrystals(root, data)
    local sockets = data.crystalSockets or data
    local material = Material:new()
    assert(material:SetSurfaceShader('Shaders/BLGL/RuinsCrystal.shader'), 'RuinsCrystal.shader unavailable')
    local base, glow = M.CRYSTAL_BASE, M.CRYSTAL_GLOW
    material:SetShaderParameter('base_color', Variant(Vector3(base[1], base[2], base[3])))
    material:SetShaderParameter('glow_color', Variant(Vector3(glow[1], glow[2], glow[3] * 1.2)))
    material:SetShaderParameter('glow', Variant(1.5))
    local bodyModel = CylinderGeometry(1.0, .9, 1.0, 6, 1, false):ToModel()
    local tipModel = ConeGeometry(1.0, 1.0, 6, 1, true):ToModel()
    local crystals = {}
    for i, socket in ipairs(sockets) do
        local node = root:CreateChild('ColossusCrystal' .. i)
        node.position = Vector3(socket.x, socket.y, socket.z)
        -- 先朝外倾，再转到晶槽所在的方位
        node.rotation = Quaternion(socket.yaw, Vector3.UP) * Quaternion(socket.tilt, Vector3.RIGHT)
        local h, r = socket.length, socket.radius
        local entry = { node = node, socket = socket, material = material, rest = node.position, restRotation = node.rotation }
        for _, piece in ipairs({ { 'Body', bodyModel, h * .36, h * .72 }, { 'Tip', tipModel, h * .86, h * .28 } }) do
            local child = node:CreateChild(piece[1])
            child.position = Vector3(0, piece[3], 0)
            child.scale = Vector3(r, piece[4], r)
            local model = child:CreateComponent('StaticModel')
            model.model = piece[2]
            model.material = material
            model.castShadows = true
            entry[piece[1] == 'Body' and 'body' or 'tip'] = child
        end
        -- 主晶旁的一根矮晶，簇生感来自粗细长短不同的两根，而不是方块
        local twin = node:CreateChild('Twin')
        twin.position = Vector3(r * 1.1, 0, r * .5)
        twin.rotation = Quaternion(11, Vector3.FORWARD)
        for _, piece in ipairs({ { bodyModel, h * .21, h * .42 }, { tipModel, h * .50, h * .16 } }) do
            local child = twin:CreateChild('Piece')
            child.position = Vector3(0, piece[2], 0)
            child.scale = Vector3(r * .6, piece[3], r * .6)
            local model = child:CreateComponent('StaticModel')
            model.model = piece[1]
            model.material = material
            model.castShadows = false
        end
        crystals[i] = entry
    end
    return crystals
end

return M
