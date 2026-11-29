-- ====================================================================
-- OpeningSequence.lua — 黑金烫金主视觉标题幕与衬线体粒子显影序幕系统
-- 特性：
--   1. 第一帧秒开黑金 SVG 烫金质感主画面（诺米与斯缇希娅 + 遗迹神木地平线 + 动态星盘）
--   2. 全程采用衬线体（HudSerif-Bold + HudCinzel-Bold），彻底杜绝黑体字
--   3. 鼠标微视差响应、按钮悬停高亮、点击金色涟漪扩散过渡
--   4. 四段冷开场引言逐字凝光浮现（雾化显影 + 星芒掠过）与化沙上浮消散特效
--   5. 后台异步完成体素构建 + 12 帧实机光影预热后才睁眼入画，光影零穿帮
--   6. 仅首次冷启动展示，后续跨岛传送走常规加载页
-- ====================================================================

local UI = require('urhox-libs/UI')

local M = {}

M.hasShown = false

-- 预拆分 UTF-8 单字符数组（启动期一次性完成，渲染期零字符串分配）
local function splitUtf8(str)
    local chars = {}
    local i, len = 1, #str
    while i <= len do
        local b = str:byte(i)
        local n = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
        chars[#chars + 1] = str:sub(i, i + n - 1)
        i = i + n
    end
    return chars
end

local QUOTES = {
    { lines = { "大时钟碎裂的那天，长河停止了奔流。" }, hold = 1.9 },
    { lines = { "每一座孤岛，都成为被永恒定格的切片。" }, hold = 1.9 },
    { lines = { "神火在远方永恒焚烧，伪神在祭坛长眠。" }, hold = 1.9 },
    { lines = { "醒来吧……诺米。", "敲碎停滞的假象，让世界的钟摆再次跳动。" }, hold = 2.4, gold = true },
}
for _, q in ipairs(QUOTES) do
    q.chars = {}
    q.totalChars = 0
    for li, line in ipairs(q.lines) do
        local arr = splitUtf8(line)
        q.chars[li] = arr
        q.totalChars = q.totalChars + #arr
    end
end

-- 原画精确吸色配色表（与 title_black_gold.png 底色和香槟金完全一致）
local COL = {
    obsidian = { 6, 5, 4 },
    gold     = { 232, 184, 111 },
    goldHi   = { 248, 222, 168 },
    goldDim  = { 156, 118, 62 },
    ivory    = { 242, 232, 210 },
}

local IMAGE_PATHS = {
    bg    = 'ui/opening/title_black_gold.png',
    ring  = 'ui/rewind/rewind_ring.png',
    dial  = 'ui/rewind/rewind_dial.png',
    spark = 'ui/rewind/rewind_spark.png',
}

-- 天空星点相对原画归一化坐标 (nx, ny, size)
local SKY_STARS = {
    { 0.208, 0.273, 18 },
    { 0.056, 0.296, 14 },
    { 0.348, 0.036, 14 },
    { 0.928, 0.181, 20 },
}

-- 按 NanoVG 上下文隔离缓存，跨 BuildLoading -> LevelHUD 切换零失效句柄
local contexts = setmetatable({}, { __mode = 'k' })

local function clamp(v, a, b)
    if v < a then return a end
    if v > b then return b end
    return v
end

local function rgba(c, a)
    local alpha = math.floor(clamp(a or 1, 0, 1) * 255 + 0.5)
    return nvgRGBA(c[1], c[2], c[3], alpha)
end

local function nowSeconds()
    local gt = rawget(_G, 'GetTime')
    if gt then
        local t = gt()
        if t and t.GetElapsedTime then return t:GetElapsedTime() end
    end
    local tm = rawget(_G, 'time')
    if tm and tm.GetElapsedTime then return tm:GetElapsedTime() end
    return 0
end

local function getCtx(vg)
    local c = contexts[vg]
    if c then return c end
    c = {
        serif = -1,
        latin = -1,
        fallback = -1,
        fontRetry = 0,
        images = {},
        charWidths = {},
    }
    for k in pairs(IMAGE_PATHS) do
        c.images[k] = { handle = 0, ready = false, retry = 0, w = 0, h = 0 }
    end
    contexts[vg] = c
    return c
end

local function ensureFonts(vg, c)
    if c.serif >= 0 and c.latin >= 0 then return true end
    local now = nowSeconds()
    if now < c.fontRetry then return c.serif >= 0 end
    c.fontRetry = now + 0.4
    if c.fallback < 0 then
        c.fallback = nvgCreateFont(vg, 'open-fallback', 'Fonts/MiSans-Regular.ttf') or -1
    end
    if c.serif < 0 then
        c.serif = nvgCreateFont(vg, 'open-serif', 'Fonts/HudSerif-Bold.ttf') or -1
        if c.serif >= 0 and c.fallback >= 0 and nvgAddFallbackFontId then
            nvgAddFallbackFontId(vg, c.serif, c.fallback)
        end
    end
    if c.latin < 0 then
        c.latin = nvgCreateFont(vg, 'open-latin', 'Fonts/HudCinzel-Bold.ttf') or -1
        if c.latin >= 0 and c.serif >= 0 and nvgAddFallbackFontId then
            nvgAddFallbackFontId(vg, c.latin, c.serif)
        end
    end
    return c.serif >= 0
end

local function getImage(vg, c, key)
    local slot = c.images[key]
    if not slot then return nil end
    if slot.ready then return slot end
    local now = nowSeconds()
    if now < slot.retry then return nil end
    slot.retry = now + 0.25
    if slot.handle > 0 then
        local iw, ih = nvgImageSize(vg, slot.handle)
        if iw and ih and iw > 0 and ih > 0 then
            slot.w, slot.h, slot.ready = iw, ih, true
            return slot
        end
        nvgDeleteImage(vg, slot.handle)
        slot.handle = 0
    end
    slot.handle = nvgCreateImage(vg, IMAGE_PATHS[key], 0) or 0
    if slot.handle > 0 then
        local iw, ih = nvgImageSize(vg, slot.handle)
        if iw and ih and iw > 0 and ih > 0 then
            slot.w, slot.h, slot.ready = iw, ih, true
            return slot
        end
    end
    return nil
end

local function drawRotatedImg(vg, c, key, cx, cy, size, angle, alpha)
    if alpha <= 0.003 then return false end
    local slot = getImage(vg, c, key)
    if not slot then return false end
    local half = size * 0.5
    nvgSave(vg)
    nvgTranslate(vg, cx, cy)
    if angle ~= 0 then nvgRotate(vg, angle) end
    nvgBeginPath(vg)
    nvgRect(vg, -half, -half, size, size)
    nvgFillPaint(vg, nvgImagePattern(vg, -half, -half, size, size, 0, slot.handle, clamp(alpha, 0, 1)))
    nvgFill(vg)
    nvgRestore(vg)
    return true
end

local function drawDiamond(vg, cx, cy, r, col, alpha)
    if alpha <= 0.003 then return end
    nvgBeginPath(vg)
    nvgMoveTo(vg, cx, cy - r)
    nvgLineTo(vg, cx + r, cy)
    nvgLineTo(vg, cx, cy + r)
    nvgLineTo(vg, cx - r, cy)
    nvgClosePath(vg)
    nvgFillColor(vg, rgba(col, alpha))
    nvgFill(vg)
end

local function drawSparkOrDiamond(vg, c, cx, cy, size, angle, alpha)
    if alpha <= 0.003 then return end
    if not drawRotatedImg(vg, c, 'spark', cx, cy, size, angle, alpha) then
        drawDiamond(vg, cx, cy, size * 0.22, COL.goldHi, alpha)
    end
end

local function drawOrnament(vg, cx, cy, halfW, gap, alpha)
    if alpha <= 0.003 or halfW <= gap then return end
    for side = -1, 1, 2 do
        local x0 = cx + side * gap
        local x1 = cx + side * halfW
        local left = math.min(x0, x1)
        local width = math.abs(x1 - x0)
        local c0 = side < 0 and rgba(COL.gold, 0) or rgba(COL.gold, 0.85 * alpha)
        local c1 = side < 0 and rgba(COL.gold, 0.85 * alpha) or rgba(COL.gold, 0)
        nvgBeginPath(vg)
        nvgRect(vg, left, cy - 0.55, width, 1.1)
        nvgFillPaint(vg, nvgLinearGradient(vg, left, cy, left + width, cy, c0, c1))
        nvgFill(vg)
        if gap > 0 then
            drawDiamond(vg, x0 + side * 4, cy, 2.5, COL.gold, 0.9 * alpha)
        end
    end
end

local function chamferPath(vg, x, y, w, h, cut)
    nvgBeginPath(vg)
    nvgMoveTo(vg, x + cut, y)
    nvgLineTo(vg, x + w - cut, y)
    nvgLineTo(vg, x + w, y + cut)
    nvgLineTo(vg, x + w, y + h - cut)
    nvgLineTo(vg, x + w - cut, y + h)
    nvgLineTo(vg, x + cut, y + h)
    nvgLineTo(vg, x, y + h - cut)
    nvgLineTo(vg, x, y + cut)
    nvgClosePath(vg)
end

local function drawSerifText(vg, c, text, x, y, size, col, alpha, spacing, blur, isLatin)
    if alpha <= 0.003 or not ensureFonts(vg, c) then return end
    local face = (isLatin and c.latin >= 0) and c.latin or c.serif
    if face < 0 then return end
    nvgFontFaceId(vg, face)
    nvgFontSize(vg, size)
    nvgTextLetterSpacing(vg, spacing or 0)
    nvgFontBlur(vg, blur or 0)
    nvgTextAlign(vg, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgFillColor(vg, rgba(col, alpha))
    nvgText(vg, x, y, text)
    if blur and blur > 0 then nvgFontBlur(vg, 0) end
end

local function measureCharWidth(vg, c, ch, size)
    local key = size .. '\0' .. ch
    local w = c.charWidths[key]
    if w then return w end
    if not ensureFonts(vg, c) or c.serif < 0 then return size end
    nvgFontFaceId(vg, c.serif)
    nvgFontSize(vg, size)
    nvgTextLetterSpacing(vg, 0)
    nvgFontBlur(vg, 0)
    nvgTextAlign(vg, NVG_ALIGN_LEFT + NVG_ALIGN_MIDDLE)
    w = nvgTextBounds(vg, 0, 0, ch) or size
    c.charWidths[key] = w
    return w
end

-- 运行时状态
local state = {
    mode = 'done', -- 'title' | 'title_exit' | 'cold_open' | 'opening_eyes' | 'done'
    active = false,
    clock = 2.4,
    timer = 0.0,
    lastStepFrame = -1,

    quoteIndex = 1,
    quotePhase = 'fade_in', -- 'fade_in' | 'hold' | 'fade_out'
    phaseTimer = 0.0,

    eyelidRatio = 1.0,
    sceneReady = false,
    onComplete = nil,

    mx = 0.0,
    my = 0.0,
    targetMx = 0.0,
    targetMy = 0.0,
    cursorX = -100,
    cursorY = -100,
    clickX = 640,
    clickY = 360,
    btnRect = { x = 0, y = 0, w = 0, h = 0 },
}

function M.Init(onComplete)
    -- 自动化测试模式 (-validate-test) 自动旁路，不拦截回归测试输入
    if M.hasShown or rawget(_G, 'V') ~= nil then
        M.hasShown = true
        if onComplete then onComplete() end
        return
    end
    state.mode = 'title'
    state.active = true
    state.clock = 2.4
    state.timer = 0.0
    state.lastStepFrame = -1
    state.quoteIndex = 1
    state.quotePhase = 'fade_in'
    state.phaseTimer = 0.0
    state.eyelidRatio = 1.0
    state.sceneReady = false
    state.onComplete = onComplete
    state.mx, state.my, state.targetMx, state.targetMy = 0, 0, 0, 0
end

function M.NotifySceneReady()
    state.sceneReady = true
end

function M.IsActive()
    return state.active and state.mode ~= 'done'
end

function M.IsOpaque()
    return state.active and (state.mode == 'title' or state.mode == 'title_exit' or state.mode == 'cold_open')
end

function M.OnPointerMove(physX, physY)
    if not state.active or not graphics then return end
    local dpr = graphics:GetDPR()
    local w, h = graphics:GetWidth() / dpr, graphics:GetHeight() / dpr
    state.cursorX = physX / dpr
    state.cursorY = physY / dpr
    state.targetMx = clamp((state.cursorX / math.max(1, w) - 0.5) * 2.0, -1, 1)
    state.targetMy = clamp((state.cursorY / math.max(1, h) - 0.5) * 2.0, -1, 1)
end

function M.Advance(physX, physY)
    if not state.active then return end
    if physX and physY and graphics then
        local dpr = graphics:GetDPR()
        state.clickX = physX / dpr
        state.clickY = physY / dpr
    elseif graphics then
        local dpr = graphics:GetDPR()
        state.clickX = graphics:GetWidth() / dpr * 0.44
        state.clickY = graphics:GetHeight() / dpr * 0.48
    end

    if state.mode == 'title' then
        state.mode = 'title_exit'
        state.timer = 0.0
        return
    end

    if state.mode == 'cold_open' then
        local q = QUOTES[state.quoteIndex]
        if not q then return end
        local inDur = q.totalChars * 0.042 + 0.56
        if state.quotePhase == 'fade_in' and state.phaseTimer < inDur * 0.85 then
            -- 未显影完时轻触：立即完成当前句显影进入停留态
            state.quotePhase = 'hold'
            state.phaseTimer = 0.0
        elseif state.quotePhase ~= 'fade_out' then
            -- 触发当前句化沙上浮消散（最后一句须等后台光影预热完成才进入消散睁眼）
            if state.quoteIndex < #QUOTES or state.sceneReady then
                state.quotePhase = 'fade_out'
                state.phaseTimer = 0.0
            end
        end
    end
end

function M.Update(dt)
    if not state.active or state.mode == 'done' then return end

    -- 防止加载协程与 HUD 同帧重复调用 Update
    local gt = rawget(_G, 'GetTime')
    local timerObj = gt and gt() or nil
    local frameNo = timerObj and timerObj.GetFrameNumber and timerObj:GetFrameNumber() or nil
    if frameNo and frameNo == state.lastStepFrame then return end
    state.lastStepFrame = frameNo or -1

    local step = clamp(dt or 0.016, 0.0, 0.05)
    state.clock = state.clock + step

    -- 同步鼠标悬停与微视差
    local inp = rawget(_G, 'input')
    if inp and inp.GetMousePosition then
        local mp = inp:GetMousePosition()
        if mp then M.OnPointerMove(mp.x, mp.y) end
    end
    state.mx = state.mx + (state.targetMx - state.mx) * math.min(1.0, step * 5.0)
    state.my = state.my + (state.targetMy - state.my) * math.min(1.0, step * 5.0)

    if state.mode == 'title' then
        return
    end

    if state.mode == 'title_exit' then
        state.timer = state.timer + step
        if state.timer >= 0.78 then
            state.mode = 'cold_open'
            state.quoteIndex = 1
            state.quotePhase = 'fade_in'
            state.phaseTimer = 0.0
        end
        return
    end

    if state.mode == 'cold_open' then
        state.phaseTimer = state.phaseTimer + step
        local q = QUOTES[state.quoteIndex]
        if not q then return end
        local inDur = q.totalChars * 0.042 + 0.56
        local outDur = q.totalChars * 0.026 + 0.54

        if state.quotePhase == 'fade_in' then
            if state.phaseTimer >= inDur then
                state.quotePhase = 'hold'
                state.phaseTimer = 0.0
            end
        elseif state.quotePhase == 'hold' then
            local canLeave = (state.quoteIndex < #QUOTES) or state.sceneReady
            if canLeave and state.phaseTimer >= q.hold then
                state.quotePhase = 'fade_out'
                state.phaseTimer = 0.0
            end
        elseif state.quotePhase == 'fade_out' then
            if state.phaseTimer >= outDur then
                if state.quoteIndex < #QUOTES then
                    state.quoteIndex = state.quoteIndex + 1
                    state.quotePhase = 'fade_in'
                    state.phaseTimer = 0.0
                else
                    state.mode = 'opening_eyes'
                    state.timer = 0.0
                end
            end
        end
        return
    end

    if state.mode == 'opening_eyes' then
        state.timer = state.timer + step
        local t = clamp(state.timer / 1.25, 0.0, 1.0)
        local ease = t < 0.5 and (2 * t * t) or (1 - (-2 * t + 2) ^ 2 / 2)
        state.eyelidRatio = 1.0 - ease
        if t >= 1.0 then
            state.mode = 'done'
            state.active = false
            M.hasShown = true
            if state.onComplete then
                local cb = state.onComplete
                state.onComplete = nil
                cb()
            end
        end
    end
end

function M.Render(vg)
    if not state.active or state.mode == 'done' or not graphics then return end

    local c = getCtx(vg)
    ensureFonts(vg, c)

    -- 采用原生逻辑高清分辨率绘制（1:1 锐利衬线字与黑金矢量线条，不受 2x 像素放大影响）
    local dpr = graphics:GetDPR()
    local w, h = graphics:GetWidth() / dpr, graphics:GetHeight() / dpr
    local uiScale = UI.GetScale() / dpr
    local k = clamp(math.min(w / 1280, h / 720), 0.72, 1.55)
    local cx, cy = w * 0.5, h * 0.5
    local clock = state.clock

    nvgSave(vg)
    nvgResetTransform(vg)
    nvgResetScissor(vg)
    nvgScale(vg, 1.0 / uiScale, 1.0 / uiScale)
    nvgGlobalAlpha(vg, 1.0)
    nvgShapeAntiAlias(vg, 1)
    nvgTextScaleMode(vg, NVG_TEXT_SCALE_FULL)
    nvgFontSizeMethod(vg, NVG_SIZE_PIXEL)

    -- ================================================================
    -- 第一步：黑金烫金主视觉标题幕 (Title & Title Exit)
    -- ================================================================
    if state.mode == 'title' or state.mode == 'title_exit' then
        nvgBeginPath(vg)
        nvgRect(vg, 0, 0, w, h)
        nvgFillColor(vg, rgba(COL.obsidian, 1.0))
        nvgFill(vg)

        local exitP = state.mode == 'title_exit' and clamp(state.timer / 0.78, 0.0, 1.0) or 0.0
        local masterA = 1.0 - exitP * exitP
        local spinBoost = exitP * 1.9

        -- 适配任意宽高比绘制 1536x864 黑金原画
        local imgAspect = 1536.0 / 864.0
        local artW, artH, artX, artY
        if (w / math.max(1, h)) >= imgAspect then
            artH = h
            artW = h * imgAspect
            artX = (w - artW) * 0.5
            artY = 0
        else
            artW = w
            artH = w / imgAspect
            artX = 0
            artY = h - artH
        end

        local bgPx = -state.mx * 6.0 * k
        local bgPy = -state.my * 4.0 * k
        local fgPx = state.mx * 5.0 * k
        local fgPy = state.my * 3.0 * k

        local bgSlot = getImage(vg, c, 'bg')
        if bgSlot then
            nvgBeginPath(vg)
            nvgRect(vg, artX + bgPx, artY + bgPy, artW, artH)
            nvgFillPaint(vg, nvgImagePattern(vg, artX + bgPx, artY + bgPy, artW, artH, 0, bgSlot.handle, masterA))
            nvgFill(vg)
        end

        -- 无限延伸金色地平线，完美兼容 20:9 / 21:9 超宽手机屏
        local horizonY = artY + bgPy + artH * 0.9045
        nvgBeginPath(vg)
        nvgMoveTo(vg, 0, horizonY)
        nvgLineTo(vg, w, horizonY)
        nvgStrokeColor(vg, rgba(COL.gold, 0.88 * masterA))
        nvgStrokeWidth(vg, 1.25)
        nvgStroke(vg)

        -- 左上星盘钟摆微芒呼吸点缀（精准对齐原画左上星盘圆球）
        local pendulumX = artX + bgPx + artW * 0.1565
        local pendulumY = artY + bgPy + artH * 0.123
        drawSparkOrDiamond(vg, c, pendulumX, pendulumY, 22 * k, 0, (0.35 + 0.35 * math.sin(clock * 2.1)) * masterA)

        -- 从左侧神木遗迹与右侧诺米/斯缇希娅身畔升起的金色微尘流光
        for i = 1, 26 do
            local life = (i * 0.618034 + clock * (0.042 + (i % 3) * 0.012)) % 1.0
            local onRight = (i % 3 == 0)
            local normX = onRight and (0.60 + ((i * 0.371) % 0.34)) or (0.06 + ((i * 0.293) % 0.46))
            local baseY = onRight and 0.88 or 0.84
            local sx = artX + bgPx + artW * normX + math.sin(clock * 0.9 + i * 1.7) * 8.0 * k
            local sy = artY + bgPy + artH * (baseY - life * 0.55)
            local sa = math.sin(life * math.pi) * 0.62 * masterA
            drawSparkOrDiamond(vg, c, sx, sy, (8 + (i % 4) * 3) * k, clock * 0.3 + i, sa)
        end

        -- 夜空星芒呼吸闪烁
        for i, st in ipairs(SKY_STARS) do
            local pulse = 0.25 + 0.55 * (0.5 + 0.5 * math.sin(clock * 2.2 + i * 1.9))
            drawSparkOrDiamond(vg, c, artX + bgPx + artW * st[1], artY + bgPy + artH * st[2], st[3] * k, 0, pulse * masterA)
        end

        -- ============================================================
        -- 中央偏上留白区：旋转星盘圣环 + 衬线体《时 隙》主视觉徽章
        -- ============================================================
        local tx = artX + artW * 0.44 + fgPx
        local ty = artY + artH * 0.31 + fgPy - exitP * 18.0 * k

        drawRotatedImg(vg, c, 'ring', tx, ty - 6 * k, 252 * k, -clock * 0.035 - spinBoost, 0.20 * masterA)
        drawRotatedImg(vg, c, 'dial', tx, ty - 6 * k, 186 * k, clock * 0.02 + spinBoost * 0.6, 0.12 * masterA)

        -- 星盘中心柔和黑曜暗晕，衬托标题文字 100% 纯净锐利
        nvgBeginPath(vg)
        nvgCircle(vg, tx, ty, 108 * k)
        nvgFillPaint(vg, nvgRadialGradient(vg, tx, ty, 14 * k, 108 * k, rgba(COL.obsidian, 0.90 * masterA), rgba(COL.obsidian, 0)))
        nvgFill(vg)

        -- 暖金微光晕
        nvgBeginPath(vg)
        nvgCircle(vg, tx, ty - 8 * k, 92 * k)
        nvgFillPaint(vg, nvgRadialGradient(vg, tx, ty - 8 * k, 6 * k, 92 * k, rgba(COL.gold, 0.16 * masterA), rgba(COL.gold, 0)))
        nvgFill(vg)

        -- 《时》与《隙》之间的垂直时隙金针与星芒
        nvgBeginPath(vg)
        nvgRect(vg, tx - 0.6, ty - 52 * k, 1.2, 86 * k)
        nvgFillPaint(vg, nvgLinearGradient(vg, tx, ty - 52 * k, tx, ty + 34 * k, rgba(COL.goldHi, 0), rgba(COL.goldHi, 0.72 * masterA)))
        nvgFill(vg)
        drawSparkOrDiamond(vg, c, tx, ty - 10 * k, 24 * k, 0, (0.65 + 0.25 * math.sin(clock * 2.4)) * masterA)

        -- 主标题：时   隙（固定双档 blur=5 柔光层 + blur=0 锐利衬线层，零图集抖动）
        local titleSize = math.floor(58 * k + 0.5)
        local haloA = (0.42 + exitP * 0.45) * masterA
        drawSerifText(vg, c, "时", tx - 56 * k, ty - 10 * k, titleSize, COL.gold, haloA, 0, 5, false)
        drawSerifText(vg, c, "隙", tx + 56 * k, ty - 10 * k, titleSize, COL.gold, haloA, 0, 5, false)
        drawSerifText(vg, c, "时", tx - 56 * k, ty - 10 * k, titleSize, COL.goldHi, masterA, 0, 0, false)
        drawSerifText(vg, c, "隙", tx + 56 * k, ty - 10 * k, titleSize, COL.goldHi, masterA, 0, 0, false)

        -- 英文副标与鎏金细线
        local subY = ty + 42 * k
        drawOrnament(vg, tx, subY, 155 * k, 80 * k, 0.78 * masterA)
        drawSerifText(vg, c, "CHRONO RIFT", tx, subY, math.floor(11.5 * k + 0.5), COL.gold, 0.88 * masterA, 4.2 * k, 0, true)

        -- 意境副标（纯正衬线体 HudSerif-Bold，绝不用黑体）
        local tagY = ty + 76 * k
        drawSerifText(vg, c, "时间定格在毁灭前夜，直到她敲碎了伪神的圣像", tx, tagY, math.floor(14.5 * k + 0.5), COL.ivory, 0.86 * masterA, 1.2 * k, 0, false)

        -- 黑金烫金双切角交互铭牌按钮
        local btnW, btnH = 208 * k, 38 * k
        local btnX, btnY = tx - btnW * 0.5, ty + 114 * k
        state.btnRect.x, state.btnRect.y, state.btnRect.w, state.btnRect.h = btnX, btnY, btnW, btnH
        local hovered = state.cursorX >= btnX and state.cursorX <= (btnX + btnW)
            and state.cursorY >= btnY and state.cursorY <= (btnY + btnH)
        local breathe = 0.68 + 0.32 * (0.5 + 0.5 * math.sin(clock * 2.6))
        local btnGlow = hovered and 1.0 or breathe

        if hovered then
            nvgBeginPath(vg)
            nvgCircle(vg, tx, btnY + btnH * 0.5, btnW * 0.55)
            nvgFillPaint(vg, nvgRadialGradient(vg, tx, btnY + btnH * 0.5, 4, btnW * 0.55, rgba(COL.gold, 0.16 * masterA), rgba(COL.gold, 0)))
            nvgFill(vg)
        end

        chamferPath(vg, btnX, btnY, btnW, btnH, 7 * k)
        nvgFillColor(vg, rgba({ 12, 10, 8 }, 0.80 * masterA))
        nvgFill(vg)
        nvgStrokeColor(vg, rgba(COL.gold, (0.45 + 0.45 * btnGlow) * masterA))
        nvgStrokeWidth(vg, hovered and 1.5 or 1.1)
        nvgStroke(vg)

        chamferPath(vg, btnX + 3.5 * k, btnY + 3.5 * k, btnW - 7 * k, btnH - 7 * k, 4.5 * k)
        nvgStrokeColor(vg, rgba(COL.gold, 0.22 * masterA))
        nvgStrokeWidth(vg, 0.8)
        nvgStroke(vg)

        drawDiamond(vg, btnX + 18 * k, btnY + btnH * 0.5, 3.2 * k, COL.goldHi, btnGlow * masterA)
        drawDiamond(vg, btnX + btnW - 18 * k, btnY + btnH * 0.5, 3.2 * k, COL.goldHi, btnGlow * masterA)
        drawSerifText(vg, c, "开启旅途", tx, btnY + btnH * 0.5, math.floor(14 * k + 0.5), COL.goldHi, (0.82 + 0.18 * btnGlow) * masterA, 3.5 * k, 0, false)

        -- 点击瞬间的金色涟漪扩散环
        if exitP > 0 then
            nvgBeginPath(vg)
            nvgCircle(vg, state.clickX, state.clickY, exitP * 320 * k)
            nvgStrokeColor(vg, rgba(COL.goldHi, (1.0 - exitP) * 0.75))
            nvgStrokeWidth(vg, math.max(0.5, 2.0 * (1.0 - exitP)))
            nvgStroke(vg)
        end

        -- 精致星盘准星光标（仅桌面鼠标移动后显示）
        if state.cursorX > 0 and state.cursorY > 0 then
            nvgBeginPath(vg)
            nvgCircle(vg, state.cursorX, state.cursorY, 8.5)
            nvgStrokeColor(vg, rgba(COL.goldHi, 0.42 * masterA))
            nvgStrokeWidth(vg, 1.0)
            nvgStroke(vg)
            drawDiamond(vg, state.cursorX, state.cursorY, 2.2, COL.goldHi, 0.85 * masterA)
        end

        nvgRestore(vg)
        return
    end

    -- ================================================================
    -- 第二步：黑屏冷开场引言（纯正衬线体 + 逐字雾化凝光显影 & 化沙上浮消散）
    -- ================================================================
    if state.mode == 'cold_open' then
        nvgBeginPath(vg)
        nvgRect(vg, 0, 0, w, h)
        nvgFillColor(vg, rgba(COL.obsidian, 1.0))
        nvgFill(vg)

        -- 深渊背景极淡逆转星盘暗纹与上浮金尘
        local wmSize = math.min(w, h) * 0.68
        drawRotatedImg(vg, c, 'ring', cx, cy, wmSize, -clock * 0.025, 0.065)
        drawRotatedImg(vg, c, 'dial', cx, cy, wmSize * 0.72, clock * 0.015, 0.045)

        for i = 1, 14 do
            local life = (i * 0.618034 + clock * 0.04) % 1.0
            local sx = cx + math.sin(i * 2.39996) * w * 0.36
            local sy = cy + (0.5 - life) * h * 0.68
            drawSparkOrDiamond(vg, c, sx, sy, 9 * k, 0, math.sin(life * math.pi) * 0.30)
        end

        local q = QUOTES[state.quoteIndex]
        if q then
            local fontSize = math.floor((q.gold and 22 or 20) * k + 0.5)
            local lineH = fontSize * 2.05
            local startY = cy - (#q.lines - 1) * lineH * 0.5 - 8 * k
            local tracking = 2.5 * k
            local baseCol = q.gold and COL.goldHi or COL.ivory

            local globalIdx = 0
            for li, chars in ipairs(q.chars) do
                -- 计算整行居中起点
                local totalW = math.max(0, #chars - 1) * tracking
                for ci = 1, #chars do
                    totalW = totalW + measureCharWidth(vg, c, chars[ci], fontSize)
                end
                local curX = cx - totalW * 0.5
                local baseLineY = startY + (li - 1) * lineH

                for ci = 1, #chars do
                    local ch = chars[ci]
                    local cw = measureCharWidth(vg, c, ch, fontSize)
                    local charCx = curX + cw * 0.5
                    curX = curX + cw + tracking
                    globalIdx = globalIdx + 1

                    local crispA, glowA, dy, sparkA = 1.0, 0.0, 0.0, 0.0
                    if state.quotePhase == 'fade_in' then
                        local u = clamp((state.phaseTimer - (globalIdx - 1) * 0.042) / 0.56, 0.0, 1.0)
                        local ease = 1.0 - (1.0 - u) ^ 3
                        crispA = ease * ease
                        glowA = math.sin(u * math.pi) * 0.82
                        dy = (1.0 - ease) * 11.0 * k
                        if u > 0.12 and u < 0.52 then
                            sparkA = math.sin((u - 0.12) / 0.40 * math.pi) * 0.72
                        end
                    elseif state.quotePhase == 'hold' then
                        crispA = 1.0
                        glowA = q.gold and (0.24 + 0.14 * math.sin(clock * 2.5)) or 0.10
                        dy = 0.0
                    elseif state.quotePhase == 'fade_out' then
                        local u = clamp((state.phaseTimer - (globalIdx - 1) * 0.026) / 0.54, 0.0, 1.0)
                        local ease = u * u * (3.0 - 2.0 * u)
                        crispA = math.max(0.0, 1.0 - u * 1.42) ^ 1.6
                        glowA = math.sin(u * math.pi) * 0.78
                        dy = -ease * 14.0 * k
                        if u > 0.10 and u < 0.85 and (globalIdx % 2 == 0) then
                            local spX = charCx + math.sin(globalIdx * 3.1 + u * 5.0) * 7.0 * k
                            local spY = baseLineY + dy - u * 18.0 * k
                            drawSparkOrDiamond(vg, c, spX, spY, 12 * k, u * 2.0, math.sin((u - 0.10) / 0.75 * math.pi) * 0.62)
                        end
                    end

                    -- 柔光雾化层（固定 blur=5，丝滑凝光与消散）
                    if glowA > 0.01 then
                        drawSerifText(vg, c, ch, charCx, baseLineY + dy, fontSize, COL.goldHi, glowA * 0.68, 0, 5, false)
                    end
                    -- 锐利衬线主体层（blur=0）
                    if crispA > 0.005 then
                        drawSerifText(vg, c, ch, charCx, baseLineY + dy, fontSize, baseCol, crispA, 0, 0, false)
                    end
                    -- 显影锋面掠过的四角金芒
                    if sparkA > 0.02 then
                        drawSparkOrDiamond(vg, c, charCx, baseLineY + dy - 2 * k, 20 * k, 0, sparkA)
                    end
                end
            end

            -- 诗句下方展开的鎏金细线与中心菱晶
            local ornScale = 1.0
            if state.quotePhase == 'fade_in' then
                ornScale = clamp(state.phaseTimer / 0.9, 0.0, 1.0)
            elseif state.quotePhase == 'fade_out' then
                ornScale = clamp(1.0 - state.phaseTimer / 0.5, 0.0, 1.0)
            end
            local ornY = startY + #q.lines * lineH + 8 * k
            drawOrnament(vg, cx, ornY, 140 * k * ornScale, 12 * k, 0.55 * ornScale)
            drawDiamond(vg, cx, ornY, 3 * k, COL.gold, 0.75 * ornScale)
        end

        -- 底部四枚章节进度菱形印记 + 轻触继续提示
        local progY = h - 44 * k
        for i = 1, #QUOTES do
            local px = cx + (i - (#QUOTES + 1) * 0.5) * 18 * k
            local isCur = (i == state.quoteIndex)
            drawDiamond(vg, px, progY, (isCur and 3.8 or 2.3) * k, isCur and COL.goldHi or COL.goldDim, isCur and 0.92 or 0.35)
        end

        if state.quoteIndex < #QUOTES or state.sceneReady then
            local hintPulse = 0.35 + 0.30 * (0.5 + 0.5 * math.sin(clock * 2.4))
            drawSerifText(vg, c, "轻触继续", w - 58 * k, progY, math.floor(12 * k + 0.5), COL.gold, hintPulse, 1.5 * k, 0, false)
        end

        nvgRestore(vg)
        return
    end

    -- ================================================================
    -- 第三步：眨眼睁开入画动画 (Opening Eyes · 光影已完全预热就绪)
    -- ================================================================
    if state.mode == 'opening_eyes' then
        local ratio = state.eyelidRatio
        if ratio > 0.001 then
            local halfH = h * 0.5 * ratio
            nvgBeginPath(vg)
            nvgRect(vg, 0, 0, w, halfH)
            nvgRect(vg, 0, h - halfH, w, halfH)
            nvgFillColor(vg, rgba(COL.obsidian, 1.0))
            nvgFill(vg)

            local feather = math.min(28 * k, h * 0.16)
            nvgBeginPath(vg)
            nvgRect(vg, 0, halfH, w, feather)
            nvgFillPaint(vg, nvgLinearGradient(vg, 0, halfH, 0, halfH + feather, rgba(COL.obsidian, 0.85 * ratio), rgba(COL.obsidian, 0)))
            nvgFill(vg)

            nvgBeginPath(vg)
            nvgRect(vg, 0, h - halfH - feather, w, feather)
            nvgFillPaint(vg, nvgLinearGradient(vg, 0, h - halfH - feather, 0, h - halfH, rgba(COL.obsidian, 0), rgba(COL.obsidian, 0.85 * ratio)))
            nvgFill(vg)
        end
    end

    nvgRestore(vg)
end

return M
