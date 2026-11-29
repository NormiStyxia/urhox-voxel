-- 石甲巨兽：龟壳基座与完全体。龟壳只有一份几何，休眠时是地表神殿，苏醒后是背甲。
-- 这里只产出体素数据和晶槽位置，不调用引擎；晶柱由 AttachCrystals 用场景的六棱晶挂上去。
--
-- 两个坐标空间（+Z 头部，+X 右侧，Y 向上，单位米）：
--   壳空间  原点在壳顶圆台轴线与壳沿平面的交点。壳、躯干、头颈、尾都在这里。
--   地面空间 原点在巨兽脚下。四足在这里，按站立姿态摆好。
-- 站立时壳空间绕后髋轴抬头 STANCE.pitch 度并升到 STANCE.rearY；休眠时水平放在 DORMANT_Y。
local Sculpt = require('combat.enemies.models.VoxelSculpt')
local M = {}

M.SIZE = .2
M.SHELL_HEIGHT = 4.4          -- 壳沿到圆台顶面
M.SOCKET_RADIUS, M.SOCKET_DEPTH = .8, .4
M.SEAT_Y = M.SHELL_HEIGHT - M.SOCKET_DEPTH   -- 圣像插销落座的高度（壳空间）
M.DORMANT_Y = 1.0             -- 休眠时壳沿离地（坐在基座环上）
M.RISE = 1.8                  -- 苏醒时壳抬升的高度
M.STANCE = { pitch = 8, pivotZ = -3.4, rearY = M.DORMANT_Y + M.RISE,
    neck = { 0, .9, 3.6 }, headPitch = 6, jawOpen = 22 }

local MARBLE, MARBLE_B, STONE, STONE_D, JOINT, GOLD, GOLD_D, GLOW, BONE, MOUTH, BELLY, CORE, EYE =
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13
M.MAT = { MARBLE = MARBLE, MARBLE_B = MARBLE_B, STONE = STONE, STONE_D = STONE_D, JOINT = JOINT, GOLD = GOLD,
    GOLD_D = GOLD_D, GLOW = GLOW, BONE = BONE, MOUTH = MOUTH, BELLY = BELLY, CORE = CORE, EYE = EYE }
M.PALETTE = {
    { name = 'marble', rgb = { 236, 230, 216 }, roughness = .80 },
    { name = 'marble_shade', rgb = { 214, 207, 193 }, roughness = .84 },
    { name = 'stone', rgb = { 158, 156, 154 }, roughness = .90 },
    { name = 'stone_dark', rgb = { 112, 112, 118 }, roughness = .93 },
    { name = 'joint', rgb = { 54, 58, 72 }, roughness = .96 },
    { name = 'gold', rgb = { 238, 182, 60 }, roughness = .36, metallic = .85 },
    { name = 'gold_dark', rgb = { 190, 134, 44 }, roughness = .44, metallic = .85 },
    { name = 'rune_glow', rgb = { 60, 140, 255 }, roughness = .30, emission = 1.4 },
    { name = 'bone', rgb = { 246, 240, 222 }, roughness = .62 },
    { name = 'mouth', rgb = { 118, 46, 50 }, roughness = .80 },
    { name = 'belly', rgb = { 182, 166, 138 }, roughness = .88 },
    { name = 'core', rgb = { 150, 220, 255 }, roughness = .25, emission = 2.2 },
    { name = 'eye', rgb = { 70, 170, 255 }, roughness = .20, emission = 3.0 },
}

local sqrt, abs, max, min, floor, atan, sin, cos, rad = math.sqrt, math.abs, math.max, math.min, math.floor,
    math.atan, math.sin, math.cos, math.rad
local Hash = Sculpt.Hash

-- 错缝砌块：两格宽一格高，同一块砖同一个色调。
local function brick(a, b, x, y, z)
    local u = floor((x + z + (y % 2)) / 2)
    return Hash(u, y, floor((x - z) / 3)) < .62 and a or b
end

-- 壳空间 → 站立姿态下的地面空间。
---@return number, number, number
function M.ToGround(x, y, z)
    local st = M.STANCE
    local a = rad(st.pitch)
    local dz = z - st.pivotZ
    return x, st.rearY + y * cos(a) + dz * sin(a), st.pivotZ + dz * cos(a) - y * sin(a)
end

-- ---------------------------------------------------------------- 龟壳
local A, ZF, ZB = 4.7, 4.4, 6.2      -- 穹面半轴：左右、前、后
local PLATFORM = 1.8
local CROWN = M.SHELL_HEIGHT - .8    -- 穹面在圆台鼓座根部的高度
-- 每侧六个晶槽：与正前方的夹角（度）、径向位置、晶柱长度、粗细。落在星芒之间的暗石环里。
local SOCKETS = {
    { 22, .80, 1.7, .26 }, { 30, .58, 2.6, .34 }, { 66, .66, 3.1, .40 },
    { 113, .64, 2.9, .38 }, { 148, .58, 2.6, .34 }, { 160, .82, 1.8, .27 },
}

local function rho(X, Z)
    local zr = Z >= 0 and ZF or ZB
    return sqrt((X / A) ^ 2 + (Z / zr) ^ 2)
end
local R0 = .36                       -- 圆台外的第一环从这里开始
local function profile(t)
    t = max(0, min(1, t))
    return .7 + (CROWN - .7) * cos(t * 1.5708) ^ .8
end
local function dome(r)
    if r >= 1 then return 0 end
    return profile((r - R0) / (1 - R0))
end
---@return number 壳空间里穹面的高度
function M.DomeHeight(X, Z) return dome(rho(X, Z)) end

-- 八芒星：三条正向长脊（左、右、后；正前方让给神龛）与四片斜向的风筝形甲板。
-- 甲板比暗石环高出一截，边上压一格金线，尖端伸出壳沿后向上挑成金钩。
-- 返回 抬高量、离甲板边缘的距离（米）、伸出壳沿的长度。
local ARMS = {
    { 1, 0, 1.75, 5.35, .95, .30 }, { -1, 0, 1.75, 5.35, .95, .30 }, { 0, -1, 1.75, 6.95, .95, .30 },
}
local function star(X, Z)
    local lift, edge, over = 0, 9, 0
    for _, d in ipairs(ARMS) do
        local along = X * d[1] + Z * d[2]
        local across = abs(X * d[2] - Z * d[1])
        if along > d[3] and along < d[4] then
            local t = (along - d[3]) / (d[4] - d[3])
            local half = d[5] + (d[6] - d[5]) * t
            if across < half then
                local l = .95 - .25 * t + .2 * (1 - across / half)
                if l > lift then lift, edge = l, min(half - across, (d[4] - along) * .8) end
                over = max(over, along - (d[4] - .65))
            end
        end
    end
    for sx = -1, 1, 2 do
        for sz = -1, 1, 2 do
            local reach = sz > 0 and 4.9 or 5.7
            local along = (X * sx + Z * sz) * .7071
            local across = abs(X * sx - Z * sz) * .7071
            if along > 1.7 and along < reach then
                local t = (along - 1.7) / (reach - 1.7)
                local half = t < .32 and (.5 + 2.9 * t) or 1.43 * (1 - (t - .32) / .68) + .08
                if across < half then
                    local l = .72 - .2 * t
                    if l > lift then lift, edge = l, min(half - across, (reach - along) * .8) end
                    over = max(over, along - (reach - .6))
                end
            end
        end
    end
    return lift, edge, over
end

---@param g table VoxelSculpt 网格（壳空间）
local function sculptShell(g)
    local s = M.SIZE
    for x = floor(-5.8 / s), floor(5.8 / s) do
        local X = (x + .5) * s
        for z = floor(-7.2 / s), floor(5.2 / s) do
            local Z = (z + .5) * s
            local r = rho(X, Z)
            local rr = sqrt(X * X + Z * Z)
            local top, bottom, skin, core = 0, 0, MARBLE, STONE
            if rr <= PLATFORM then
                top, skin = M.SHELL_HEIGHT, MARBLE
                if rr > PLATFORM - .21 then skin = GOLD
                elseif rr > 1.28 and rr < 1.5 then skin = STONE
                elseif rr < M.SOCKET_RADIUS then
                    top = M.SEAT_Y
                    -- 槽底四向星芒刻线
                    skin = (min(abs(X), abs(Z)) < .1 and rr < .8) and GLOW or JOINT
                elseif rr < M.SOCKET_RADIUS + .21 then skin = GOLD_D end
            elseif r < 1 then
                -- 暗石环：五级台阶，层间一道深缝
                local t = max(0, (r - R0) / (1 - R0))
                local tt = t * 5
                local band = min(4, floor(tt))
                local f = tt - band
                top = profile((band + f * .35) / 5)
                skin = STONE
                if f < .16 and band > 0 then skin = JOINT end
                if band == 0 and f < .5 then skin = GOLD_D end
                if band == 3 and f > .55 and f < .8 then skin = GLOW end
                if r > .93 then top, skin = max(top, .85), MARBLE end
                if r > .975 then skin = GOLD end
                local lift, edge = star(X, Z)
                if lift > 0 then
                    top = dome(r) + lift
                    skin = edge < .21 and GOLD or MARBLE
                end
            else
                local lift, _, over = star(X, Z)
                if lift > 0 then
                    local hook = max(0, over - .2)
                    top = 1.1 + hook * 1.3
                    bottom = .45 + hook * 1.15
                    skin, core = GOLD, GOLD_D
                end
            end
            if top > 0 then
                local j1 = floor(top / s - .5)
                local j0 = floor(bottom / s + .5)
                for y = j0, j1 do
                    local m = core
                    if y >= j1 - 1 then
                        m = skin
                        if m == MARBLE then m = brick(MARBLE, MARBLE_B, x, y, z)
                        elseif m == STONE then m = brick(STONE, STONE_D, x, y, z) end
                    elseif core == STONE then
                        m = brick(STONE, STONE_D, x, y, z)
                        if rr <= PLATFORM then
                            -- 圆台鼓座：白石立面，腰上一道金线
                            m = brick(MARBLE, MARBLE_B, x, y, z)
                            if y == floor((M.SHELL_HEIGHT - .45) / s) then m = GOLD end
                        elseif r > .93 then
                            m = (y == 2) and GOLD_D or brick(MARBLE, MARBLE_B, x, y, z)
                        end
                    end
                    g:Set(x, y, z, m)
                end
            end
        end
    end

    -- 神龛山墙：两重尖拱。正面开门洞（巨首从这里探出），背面是层层内收的人字金纹。
    local function gable(zFace, dir, apex, half, doorHalf)
        g:Shape(-half - .1, 0, min(zFace - dir * 2.2, zFace), half + .1, apex + 1.3, max(zFace - dir * 2.2, zFace) + .01,
            function(X, Y, Z, x, y, z, current)
                local ax = abs(X)
                local inset = (zFace - Z) * dir
                local edge = apex - ax * (apex - .5) / half
                if ax > half or Y > edge then
                    -- 尖顶饰
                    if ax < .11 + max(0, (apex + .3 - Y)) * .12 and inset < .42 and Y < apex + .35 then return GOLD end
                    return nil
                end
                if inset > .82 and current then return nil end
                if inset > 1.8 then return nil end
                local rim = min(edge - Y, (half - ax) * 1.7)
                if doorHalf then
                    local door = (apex - 1.25) - ax * (apex - 1.9) / doorHalf
                    if ax < doorHalf and Y < door then
                        if inset < 1.4 then return false end
                        return (ax < .2 and Y < door - .6) and GLOW or JOINT
                    end
                    if inset < .42 and Y < door + .5 and ax < doorHalf + .32 then return GOLD end
                end
                if inset < .42 then
                    if rim < .36 then return GOLD end
                    if doorHalf then
                        if rim > .82 and rim < 1.04 then return GOLD_D end
                        return brick(MARBLE, MARBLE_B, x, y, z)
                    end
                    return (floor((rim - .36) / .44) % 2 == 0) and brick(MARBLE, MARBLE_B, x, y, z) or GOLD
                end
                if rim < .36 then return brick(MARBLE, MARBLE_B, x, y, z) end
                return brick(STONE, STONE_D, x, y, z)
            end)
    end
    gable(4.9, 1, 4.0, 2.3, 1.2)
    gable(-6.4, -1, 2.3, 1.7, nil)
    -- 尾孔
    g:Shape(-.6, 0, -6.8, .6, 1.0, -5.0, function(X, Y)
        if abs(X) < .5 and Y < .9 - abs(X) * .5 then return false end
    end)

    -- 十二个晶槽：凿孔、暗底、金箍。
    local sockets = {}
    for side = -1, 1, 2 do
        for index, spec in ipairs(SOCKETS) do
            local a = rad(spec[1]) * side
            local sx, sz = sin(a), cos(a)
            local zr = sz >= 0 and ZF or ZB
            local k = spec[2] / sqrt((sx / A) ^ 2 + (sz / zr) ^ 2)
            local X, Z = sx * k, sz * k
            local h = dome(spec[2])
            g:Shape(X - .9, h - 1.0, Z - .9, X + .9, h + .9, Z + .9, function(px, py, pz, _, _, _, current)
                local d = sqrt((px - X) ^ 2 + (pz - Z) ^ 2)
                if d < spec[4] + .06 then
                    if py > h - .3 then return false end
                    if current and py > h - .55 then return JOINT end
                elseif d < spec[4] + .3 and current and py > h - .45 then return GOLD_D end
            end)
            sockets[#sockets + 1] = { x = X, y = h - .3, z = Z, yaw = math.deg(a),
                tilt = 38 + 2 * ((index - 1) % 3), length = spec[3], radius = spec[4], side = side, index = index }
        end
    end
    return sockets
end

-- ---------------------------------------------------------------- 躯干、头颈、尾（壳空间）
local function bodyPart()
    local g = Sculpt.New(M.SIZE)
    g:Shape(-3.5, -1.9, -5.4, 3.5, 1.2, 4.2, function(X, Y, Z, x, y, z)
        local a, b, c = X / 3.4, (Y - .1) / 1.85, (Z + .6) / 4.7
        if a * a + b * b + c * c > 1 then return nil end
        if Y < -.75 and abs(X) < 2.4 then
            return (floor((Z + 6) / .6) % 2 == 0) and BELLY or STONE
        end
        return brick(STONE, STONE_D, x, y, z)
    end)
    -- 胸口核心：金环里的发光晶核。站立时藏在颈下，倒地后朝外露出
    g:Shape(-1.0, -1.5, 3.0, 1.0, .1, 4.3, function(X, Y, Z, _, _, _, current)
        local d = sqrt(X * X + (Y + .75) ^ 2)
        if not current or Z < 3.3 then return nil end
        if d < .46 then return CORE end
        if d < .72 then return GOLD end
    end)
    return g:Hollow():Part('body', { 0, 0, 0 })
end

local NECK = M.STANCE.neck
local function headPart()
    local g = Sculpt.New(M.SIZE)
    local nx, ny, nz = NECK[1], NECK[2], NECK[3]
    -- 分节的颈，颈根一道金箍
    g:Limb(nx, ny - .1, nz - .9, 0, .75, 6.0, 1.22, 1.08, function(_, _, Z, x, y, z)
        if Z > 4.75 and Z < 5.15 then return GOLD end
        return (floor(Z / .4) % 2 == 0) and BELLY or brick(STONE, STONE_D, x, y, z)
    end)
    -- 颅骨
    local cy, cz = 1.05, 7.0
    g:Shape(-1.7, .15, 5.6, 1.7, 2.6, 8.6, function(X, Y, Z, x, y, z)
        local a, b, c = X / 1.56, (Y - cy) / 1.28, (Z - cz) / 1.5
        if a * a + b * b + c * c > 1 then return nil end
        if Y < .5 then return nil end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    -- 上颌：向前收窄的吻，颌缘一圈牙
    g:Shape(-1.3, .3, 7.6, 1.3, 1.75, 9.6, function(X, Y, Z, x, y, z)
        local t = (Z - 7.6) / 2.0
        local half = 1.22 - .55 * t
        if abs(X) > half or t > 1 then return nil end
        if Y > 1.7 - .62 * t then return nil end
        if Y < .72 then
            local rim = abs(X) > half - .21 or t > .88
            if rim and Y > .3 and (x + z) % 2 == 0 then return BONE end
            return nil
        end
        if Y < .93 and abs(X) < half - .21 and t < .88 then return MOUTH end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    g:Box(-.9, .3, 7.2, .9, .75, 7.6, MOUTH)
    for sx = -1, 1, 2 do
        -- 金眉甲与眉下的蓝眼
        g:Shape(sx > 0 and .5 or -1.6, 1.15, 7.55, sx > 0 and 1.6 or -.5, 1.9, 8.5, function(X, Y, Z, _, _, _, current)
            local ax = X * sx
            if ax < .62 or ax > 1.5 then return nil end
            if Y > 1.62 and Y < 1.86 and Z < 8.4 then return GOLD end
            if current and Y > 1.3 and Y <= 1.62 and ax > .72 and ax < 1.3 and Z > 7.9 then return EYE end
        end)
        -- 颊刺、后掠的盔角
        g:Limb(sx * 1.3, .95, 7.1, sx * 2.6, 1.15, 6.5, .40, .10, BONE)
        g:Limb(sx * 1.25, .6, 6.7, sx * 2.2, .5, 6.0, .30, .08, BONE)
        g:Limb(sx * .95, 1.95, 7.1, sx * 1.75, 3.5, 5.7, .34, .10, GOLD)
        g:Limb(sx * 1.25, 1.7, 6.6, sx * 2.25, 2.55, 5.4, .27, .08, GOLD_D)
    end
    -- 额中金刃：从鼻梁升起、向后收的盔冠
    g:Shape(-.2, 1.5, 6.6, .2, 3.4, 9.0, function(X, Y, Z)
        if abs(X) > .19 then return nil end
        local t = (Z - 6.6) / 2.4
        if t < 0 or t > 1 then return nil end
        local peak = t < .4 and (2.3 + .9 * t / .4) or (3.2 - 1.7 * (t - .4) / .6)
        if Y < peak and Y > 1.5 then return GOLD end
    end)
    -- 鼻梁与颧上的金甲线
    g:Paint(-.21, 1.2, 7.6, .21, 2.4, 9.5, function() return GOLD end)
    return g:Hollow():Part('head', { nx, ny, nz })
end

local JAW = { 0, .55, 7.2 }
local function jawPart()
    local g = Sculpt.New(M.SIZE)
    g:Shape(-1.25, -.5, 6.9, 1.25, .62, 9.3, function(X, Y, Z, x, y, z)
        local t = max(0, (Z - 7.3) / 2.0)
        local half = 1.14 - .5 * t
        if abs(X) > half then return nil end
        if Y < -.42 + .26 * t then return nil end
        if Y > .2 then
            local rim = abs(X) > half - .21 or t > .86
            if rim and (x + z) % 2 == 1 and Z > 7.4 then return BONE end
            return nil
        end
        if Y > 0 and abs(X) < half - .21 and t < .86 then return MOUTH end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    -- 颏下的骨刺
    g:Limb(0, -.3, 8.6, 0, -1.05, 8.95, .30, .08, BONE)
    for sx = -1, 1, 2 do g:Limb(sx * .7, -.3, 7.9, sx * .95, -.9, 8.1, .24, .07, BONE) end
    return g:Part('jaw', { JAW[1], JAW[2], JAW[3] })
end

local TAIL = { 0, -.1, -5.0 }
local function tailPart()
    local g = Sculpt.New(M.SIZE)
    local function seg(_, _, Z, x, y, z)
        return (floor(Z / .4) % 2 == 0) and BELLY or brick(STONE, STONE_D, x, y, z)
    end
    g:Limb(0, -.1, -4.6, 0, -1.3, -7.1, .95, .62, seg)
    g:Limb(0, -1.3, -7.1, 0, -1.25, -8.3, .62, .42, seg)
    g:Limb(0, -1.25, -8.3, 0, -.2, -8.9, .42, .12, BONE)
    return g:Part('tail', { TAIL[1], TAIL[2], TAIL[3] })
end

-- ---------------------------------------------------------------- 四足（地面空间）
-- 髋 → 膝 → 踝的粗柱，膝上扣金护甲，踝部金箍，三枚象牙色趾爪。
local HIPS = { front = { 3.25, .15, 2.9 }, hind = { 3.2, -.1, -3.6 } }
local function sculptLeg(g, sx, front)
    local h = front and HIPS.front or HIPS.hind
    local hx, hy, hz = M.ToGround(h[1] * sx, h[2], h[3])
    local gz = front and 1 or -1
    local knee = { hx + .55 * sx, hy * .5 + .35, hz + .45 * gz }
    local ankle = { hx + .7 * sx, .8, hz + .25 * gz }
    local thigh = front and 1.22 or 1.32
    g:Limb(hx, hy, hz, knee[1], knee[2], knee[3], thigh, thigh - .12, function(_, _, _, x, y, z)
        return (floor(y / 2) % 2 == 0) and brick(STONE, STONE_D, x, y, z) or STONE_D
    end)
    g:Limb(knee[1], knee[2], knee[3], ankle[1], ankle[2], ankle[3], 1.08, 1.0, function(_, Y, _, x, y, z)
        if Y > .9 and Y < 1.25 then return GOLD end
        return brick(MARBLE, MARBLE_B, x, y, z)
    end)
    -- 足掌
    local fz = ankle[3] + .5 * gz * (front and 1 or -.2)
    g:Shape(ankle[1] - 1.35, 0, fz - 1.5, ankle[1] + 1.35, .9, fz + 1.5, function(X, Y, Z, x, y, z)
        local a, c = (X - ankle[1]) / 1.28, (Z - fz) / 1.45
        local d = a * a + c * c
        if d > 1 or Y > .86 * (1 - d * .5) then return nil end
        if Y > .55 then return GOLD_D end
        return brick(STONE, STONE_D, x, y, z)
    end)
    -- 趾爪朝前
    for i = -1, 1 do
        local cx = ankle[1] + i * .78
        g:Shape(cx - .34, 0, fz + .95, cx + .34, .82, fz + 2.2, function(X, Y, Z)
            local t = (Z - (fz + .95)) / 1.25
            if abs(X - cx) > .33 * (1 - .45 * t) then return nil end
            if Y > .78 - .55 * t * t then return nil end
            return BONE
        end)
    end
    -- 膝甲：朝外、朝行进方向的半个金壳，里面压白甲片
    g:Shape(knee[1] - 1.7, knee[2] - .85, knee[3] - 1.7, knee[1] + 1.7, knee[2] + 1.1, knee[3] + 1.7,
        function(X, Y, Z, x, y, z)
            local dx, dy, dz = X - knee[1], Y - knee[2], Z - knee[3]
            local d = sqrt(dx * dx + (dy * 1.15) ^ 2 + dz * dz)
            if d > 1.5 or d < 1.08 then return nil end
            local facing = dx * sx * .8 + dz * gz * .6
            if facing < .1 then return nil end
            local edge = min(dy + .85, 1.1 - dy, (facing - .1) * 2.2)
            if edge < .25 then return GOLD end
            return brick(MARBLE, MARBLE_B, x, y, z)
        end)
    return { hx, hy, hz }
end

local function legPart(id, sx, front)
    local g = Sculpt.New(M.SIZE)
    local hip = sculptLeg(g, sx, front)
    local part = g:Hollow():Part(id, hip)
    part.space = 'ground'
    part.hip = front and HIPS.front or HIPS.hind
    part.side = sx
    return part
end

-- ---------------------------------------------------------------- 导出
---@return table part, table[] sockets
function M.BuildCarapace()
    local g = Sculpt.New(M.SIZE)
    local sockets = sculptShell(g)
    local part = g:Hollow():Part('shell', { 0, 0, 0 })
    part.space = 'shell'
    return part, sockets
end

---@return table[] parts
function M.BuildLimbs()
    local parts = { bodyPart(), headPart(), jawPart(), tailPart() }
    for _, p in ipairs(parts) do p.space = 'shell' end
    parts[#parts + 1] = legPart('foreleg_r', 1, true)
    parts[#parts + 1] = legPart('foreleg_l', -1, true)
    parts[#parts + 1] = legPart('hindleg_r', 1, false)
    parts[#parts + 1] = legPart('hindleg_l', -1, false)
    return parts
end

-- 完全体：同一件龟壳加上躯干、头颈、四足与尾。
---@return table data {size, palette, parts, crystalSockets}
function M.BuildFullBoss()
    local shell, sockets = M.BuildCarapace()
    local parts = { shell }
    for _, p in ipairs(M.BuildLimbs()) do parts[#parts + 1] = p end
    return { size = M.SIZE, palette = M.PALETTE, parts = parts, crystalSockets = sockets }
end

M.CRYSTAL_BASE = { 0 / 255, 0x55 / 255, 0xd4 / 255 }
M.CRYSTAL_GLOW = { 0 / 255, 0x44 / 255, 0xcc / 255 }

-- 把场景的六棱晶挂进壳上的十二个晶槽。root 是壳空间的节点。
---@param root Node
---@param data table BuildFullBoss 的结果，或 BuildCarapace 返回的晶槽表
---@return table[] crystals {node, socket, material, rest, restRotation}
function M.AttachCrystals(root, data)
    local sockets = data.crystalSockets or data
    local bodyModel = CylinderGeometry(1.0, .9, 1.0, 6, 1, false):ToModel()
    local tipModel = ConeGeometry(1.0, 1.0, 6, 1, true):ToModel()
    local base, glow = M.CRYSTAL_BASE, M.CRYSTAL_GLOW
    local crystals = {}
    for i, socket in ipairs(sockets) do
        -- 每根晶柱一份材质：过载、离壳齐射时各自变亮
        local material = Material:new()
        assert(material:SetSurfaceShader('Shaders/BLGL/RuinsCrystal.shader'), 'RuinsCrystal.shader unavailable')
        material:SetShaderParameter('base_color', Variant(Vector3(base[1], base[2], base[3])))
        material:SetShaderParameter('glow_color', Variant(Vector3(glow[1], glow[2], glow[3])))
        material:SetShaderParameter('glow', Variant(1.4))
        local node = root:CreateChild('ColossusCrystal' .. i)
        node.position = Vector3(socket.x, socket.y, socket.z)
        -- 先朝外倾，再转到晶槽所在的方位
        node.rotation = Quaternion(socket.yaw, Vector3.UP) * Quaternion(socket.tilt, Vector3.RIGHT)
        local h, r = socket.length, socket.radius
        local function prism(parent, y0, height, radius, shadow)
            for _, piece in ipairs({ { bodyModel, y0 + height * .36, height * .72 }, { tipModel, y0 + height * .86, height * .28 } }) do
                local child = parent:CreateChild('Facet')
                child.position = Vector3(0, piece[2], 0)
                child.scale = Vector3(radius, piece[3], radius)
                local model = child:CreateComponent('StaticModel')
                model.model = piece[1]
                model.material = material
                model.castShadows = shadow
            end
        end
        prism(node, 0, h, r, true)
        -- 主晶旁簇生两根矮晶，粗细长短各不相同
        for k, twin in ipairs({ { 1.15, .45, 12, .58, .62 }, { -.95, .7, -14, .40, .5 } }) do
            local side = node:CreateChild('Twin' .. k)
            side.position = Vector3(r * twin[1], 0, r * twin[2])
            side.rotation = Quaternion(twin[3], Vector3.FORWARD)
            prism(side, 0, h * twin[4], r * twin[5], false)
        end
        crystals[i] = { node = node, socket = socket, material = material, rest = node.position, restRotation = node.rotation }
    end
    return crystals
end

return M
