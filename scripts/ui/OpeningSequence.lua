-- ====================================================================
-- OpeningSequence.lua — 黑金烫金主视觉标题幕、衬线诗句与时钟加载环系统
-- 特性：
--   1. 首帧秒开黑金 SVG 烫金主画面（诺米与斯缇希娅 + 遗迹神木地平线 + 动态星盘）
--   2. 全程采用衬线体（HudSerif-Bold + HudCinzel-Bold），PC 保持精致比例，移动端专门放大字号
--   3. 四段冷开场诗句逐字雾化凝光显影 & 化沙上浮消散，第 4 句读完绝不卡死
--   4. 若后台场景仍在构建/预热，平滑切回黑金主视觉 + 罗马时钟圆形加载环 + 进度条 + 点击切换意境小贴士
--   5. 待体素构建与 12 帧实机光影预热全部完成后眨眼入画，光影零穿帮
-- ====================================================================

local UI = require('urhox-libs/UI')
local touchOK, TouchInput = pcall(require, 'ui.TouchInput')
if not touchOK then TouchInput = nil end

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
    { lines = { "大时钟碎裂的那天，长河停止了奔流。" }, hold = 1.8 },
    { lines = { "每一座孤岛，都成为被永恒定格的切片。" }, hold = 1.8 },
    { lines = { "神火在远方永恒焚烧，伪神在祭坛长眠。" }, hold = 1.8 },
    { lines = { "醒来吧……诺米。", "敲碎停滞的假象，让世界的钟摆再次跳动。" }, hold = 2.1, gold = true },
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

-- 意境诗句与旅途小贴士（支持 PC 单行 / 手机双行优雅折行，点击切换下一句）
local LOADING_TIPS = {
    {
        pc = { "“ 巨木遮云，山脚客栈檐下的灯火总在黄昏准时亮起…… ”" },
        mobile = { "“ 巨木遮云，山脚客栈檐下的灯火", "总在黄昏准时亮起…… ”" },
    },
    {
        pc = { "“ 风停在断裂的表盘上，这里的时间早已不再流向明天。 ”" },
        mobile = { "“ 风停在断裂的表盘上，", "这里的时间早已不再流向明天。 ”" },
    },
    {
        pc = { "“ 唯有铭刻「时之印记」的古石与机关，方能回应碎时与回溯之力。 ”" },
        mobile = { "“ 唯有铭刻「时之印记」的古石与机关，", "方能回应碎时与回溯之力。 ”" },
    },
    {
        pc = { "“ 回溯的水痕还没干透，残柱底下不知谁留了一炉锻造的余温。 ”" },
        mobile = { "“ 回溯的水痕还没干透，", "残柱底下不知谁留了一炉锻造的余温。 ”" },
    },
    {
        pc = { "“ 穿越云海航道飞往异岛时，静止与流动的昼夜将在雾中交汇。 ”" },
        mobile = { "“ 穿越云海航道飞往异岛时，", "静止与流动的昼夜将在雾中交汇。 ”" },
    },
    {
        pc = { "“ 时针已经锈蚀，但日晷深处依然跳动着不息的回音。 ”" },
        mobile = { "“ 时针已经锈蚀，", "但日晷深处依然跳动着不息的回音。 ”" },
    },
    {
        pc = { "“ 栈道在枝杈间攀援，古老的云雀在客栈檐角收起翅膀。 ”" },
        mobile = { "“ 栈道在枝杈间攀援，", "古老的云雀在客栈檐角收起翅膀。 ”" },
    },
    {
        pc = { "“ 断柱立在无风的水边，浮岛倒影里浮动着褪色的晴天。 ”" },
        mobile = { "“ 断柱立在无风的水边，", "浮岛倒影里浮动着褪色的晴天。 ”" },
    },
}

-- 原画精确吸色配色表
local COL = {
    obsidian = { 6, 5, 4 },
    gold     = { 232, 184, 111 },
    goldHi   = { 248, 222, 168 },
    goldDim  = { 156, 118, 62 },
    ivory    = { 242, 232, 210 },
}

local IMAGE_PATHS = {
    bg     = 'ui/opening/title_black_gold.png',
    ring   = 'ui/rewind/rewind_ring.png',
    dial   = 'ui/rewind/rewind_dial.png',
    hour   = 'ui/rewind/rewind_hand_hour.png',
    minute = 'ui/rewind/rewind_hand_minute.png',
    spark  = 'ui/rewind/rewind_spark.png',
}

local SKY_STARS = {
    { 0.208, 0.273, 18 },
    { 0.056, 0.296, 14 },
    { 0.348, 0.036, 14 },
    { 0.928, 0.181, 20 },
}

local TAU = math.pi * 2.0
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

local function drawClockHandFallback(vg, cx, cy, len, width, angle, alpha)
    if alpha <= 0.003 then return end
    nvgSave(vg)
    nvgTranslate(vg, cx, cy)
    nvgRotate(vg, angle)
    nvgBeginPath(vg)
    nvgMoveTo(vg, 0, -len)
    nvgLineTo(vg, width, -len * 0.22)
    nvgLineTo(vg, 0, len * 0.14)
    nvgLineTo(vg, -width, -len * 0.22)
    nvgClosePath(vg)
    nvgFillColor(vg, rgba(COL.goldHi, alpha))
    nvgFill(vg)
    nvgRestore(vg)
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
-- mode: 'title' | 'title_exit' | 'cold_open' | 'loading' | 'loading_exit' | 'opening_eyes' | 'done'
local state = {
    mode = 'done',
    active = false,
    clock = 2.4,
    timer = 0.0,
    lastStepFrame = -1,

    quoteIndex = 1,
    quotePhase = 'fade_in',
    phaseTimer = 0.0,

    -- 加载进度与贴士轮换状态
    targetProgress = 0.04,
    displayProgress = 0.02,
    stageMessage = "正在构筑时间切片 · 生成地形与遗迹结构……",
    tipIndex = 1,
    tipPhase = 'in', -- 'in' | 'hold' | 'out'
    tipTimer = 0.0,
    loadingFade = 0.0,
    rippleT = 1.0,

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
}

-- 开屏背景音乐控制
local audioNode = nil
local audioSource = nil
local audioVolume = 0.0
local targetAudioVol = 0.72

local function startOpeningMusic()
    if audioNode or rawget(_G, 'V') ~= nil then return end
    local sound = cache:GetResource("Sound", "audio/bgm_opening_title.mp3")
    if not sound then return end
    sound.looped = true
    audioNode = Node()
    audioSource = audioNode:CreateComponent("SoundSource")
    if rawget(_G, "SOUND_MUSIC") then
        audioSource.soundType = SOUND_MUSIC
    end
    audioSource.gain = 0.0
    audioSource:Play(sound)
    audioVolume = 0.0
end

local function updateOpeningMusic(dt, isFadingOut, fadeOutRatio)
    if not audioSource then return end
    if isFadingOut then
        audioVolume = math.max(0.0, targetAudioVol * (fadeOutRatio or 0.0))
        audioSource.gain = audioVolume
        if audioVolume <= 0.001 then
            audioSource:Stop()
        end
    else
        if audioVolume < targetAudioVol then
            audioVolume = math.min(targetAudioVol, audioVolume + dt * 0.5)
            audioSource.gain = audioVolume
        end
    end
end

local function stopOpeningMusic()
    if audioSource then
        audioSource:Stop()
        audioSource = nil
    end
    if audioNode then
        audioNode:Remove()
        audioNode = nil
    end
    audioVolume = 0.0
end

function M.Init(onComplete)
    if M.hasShown or rawget(_G, 'V') ~= nil then
        M.hasShown = true
        if onComplete then onComplete() end
        return
    end
    startOpeningMusic()
    state.mode = 'title'
    state.active = true
    state.clock = 2.4
    state.timer = 0.0
    state.lastStepFrame = -1
    state.quoteIndex = 1
    state.quotePhase = 'fade_in'
    state.phaseTimer = 0.0
    state.targetProgress = 0.04
    state.displayProgress = 0.02
    state.stageMessage = "正在构筑时间切片 · 生成地形与遗迹结构……"
    state.tipIndex = math.random(1, #LOADING_TIPS)
    state.tipPhase = 'in'
    state.tipTimer = 0.0
    state.loadingFade = 0.0
    state.rippleT = 1.0
    state.eyelidRatio = 1.0
    state.sceneReady = false
    state.onComplete = onComplete
    state.mx, state.my, state.targetMx, state.targetMy = 0, 0, 0, 0
end

--- 由 BuildLoading.Set 实时同步后台构建进度与阶段说明
function M.SetProgress(progress, message)
    if type(progress) == 'number' then
        -- 在实机光影预热帧完成前最高停在 0.96，预热完毕冲向 1.0
        state.targetProgress = math.max(state.targetProgress, clamp(progress * 0.96, 0.02, 0.96))
    end
    if type(message) == 'string' and message ~= '' then
        if message:find("外城墙") then
            state.stageMessage = "正在构筑时间切片 · 砌筑远古外城墙……"
        elseif message:find("植被") then
            state.stageMessage = "正在构筑时间切片 · 生长苍翠神木与林冠……"
        elseif message:find("碎岩") then
            state.stageMessage = "正在构筑时间切片 · 悬停虚空碎岩……"
        elseif message:find("光照") or message:find("完成") then
            state.stageMessage = "正在构筑时间切片 · 唤醒客栈灯火与光影……"
        else
            state.stageMessage = "正在构筑时间切片 · 生成遗迹与客栈结构……"
        end
    end
end

function M.NotifySceneReady()
    state.sceneReady = true
    state.targetProgress = 1.0
end

function M.IsActive()
    return state.active and state.mode ~= 'done'
end

function M.IsOpaque()
    return state.active and state.mode ~= 'opening_eyes' and state.mode ~= 'done'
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
    state.rippleT = 0.0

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
            state.quotePhase = 'hold'
            state.phaseTimer = 0.0
        elseif state.quotePhase ~= 'fade_out' then
            -- 任何一句（包括第 4 句）点击都直接消散，绝不卡住！
            state.quotePhase = 'fade_out'
            state.phaseTimer = 0.0
        end
        return
    end

    if state.mode == 'loading' then
        -- 点击立即切换下一句意境诗句/小贴士
        if state.tipPhase ~= 'out' then
            state.tipPhase = 'out'
            state.tipTimer = 0.0
        end
    end
end

function M.Update(dt)
    if not state.active or state.mode == 'done' then return end

    local gt = rawget(_G, 'GetTime')
    local timerObj = gt and gt() or nil
    local frameNo = timerObj and timerObj.GetFrameNumber and timerObj:GetFrameNumber() or nil
    if frameNo and frameNo == state.lastStepFrame then return end
    state.lastStepFrame = frameNo or -1

    local step = clamp(dt or 0.016, 0.0, 0.05)
    state.clock = state.clock + step
    if state.rippleT < 1.0 then
        state.rippleT = math.min(1.0, state.rippleT + step * 1.9)
    end

    -- 平滑推进进度显示
    local targetP = state.sceneReady and 1.0 or state.targetProgress
    state.displayProgress = state.displayProgress + (targetP - state.displayProgress) * math.min(1.0, step * 4.5)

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
            -- 读满停留时长立即消散，绝不在第 4 句死等卡住！
            if state.phaseTimer >= q.hold then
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
                    -- 4 句全部播完：若后台已完全就绪直接睁眼，否则平滑切入黑金时钟加载页！
                    if state.sceneReady then
                        state.mode = 'opening_eyes'
                        state.timer = 0.0
                    else
                        state.mode = 'loading'
                        state.loadingFade = 0.0
                        state.tipPhase = 'in'
                        state.tipTimer = 0.0
                    end
                end
            end
        end
        return
    end

    if state.mode == 'loading' then
        state.loadingFade = math.min(1.0, state.loadingFade + step / 0.45)
        state.tipTimer = state.tipTimer + step

        if state.tipPhase == 'in' then
            if state.tipTimer >= 0.45 then
                state.tipPhase = 'hold'
                state.tipTimer = 0.0
            end
        elseif state.tipPhase == 'hold' then
            if state.tipTimer >= 5.5 then
                state.tipPhase = 'out'
                state.tipTimer = 0.0
            end
        elseif state.tipPhase == 'out' then
            if state.tipTimer >= 0.30 then
                state.tipIndex = (state.tipIndex % #LOADING_TIPS) + 1
                state.tipPhase = 'in'
                state.tipTimer = 0.0
            end
        end

        -- 场景构建与光影预热全部完成，且时钟环平滑走满，进入消散睁眼
        if state.sceneReady and state.displayProgress >= 0.985 then
            state.mode = 'loading_exit'
            state.timer = 0.0
        end
        return
    end

    if state.mode == 'loading_exit' then
        state.timer = state.timer + step
        if state.timer >= 0.42 then
            state.mode = 'opening_eyes'
            state.timer = 0.0
        end
        return
    end

    if state.mode == 'opening_eyes' then
        state.timer = state.timer + step
        local t = clamp(state.timer / 1.25, 0.0, 1.0)
        local ease = t < 0.5 and (2 * t * t) or (1 - (-2 * t + 2) ^ 2 / 2)
        state.eyelidRatio = 1.0 - ease
        updateOpeningMusic(step, true, 1.0 - t)
        if t >= 1.0 then
            stopOpeningMusic()
            state.mode = 'done'
            state.active = false
            M.hasShown = true
            if state.onComplete then
                local cb = state.onComplete
                state.onComplete = nil
                cb()
            end
        end
    else
        updateOpeningMusic(step, false)
    end
end

-- 绘制共享的黑金烫金原画场景与流光微尘
local function drawBlackGoldBackdrop(vg, c, w, h, sceneK, masterA, clock)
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

    local bgPx = -state.mx * 6.0 * sceneK
    local bgPy = -state.my * 4.0 * sceneK
    local fgPx = state.mx * 5.0 * sceneK
    local fgPy = state.my * 3.0 * sceneK

    local bgSlot = getImage(vg, c, 'bg')
    if bgSlot then
        nvgBeginPath(vg)
        nvgRect(vg, artX + bgPx, artY + bgPy, artW, artH)
        nvgFillPaint(vg, nvgImagePattern(vg, artX + bgPx, artY + bgPy, artW, artH, 0, bgSlot.handle, masterA))
        nvgFill(vg)
    end

    -- 无限延伸金色地平线，兼容任意超宽手机屏
    local horizonY = artY + bgPy + artH * 0.9045
    nvgBeginPath(vg)
    nvgMoveTo(vg, 0, horizonY)
    nvgLineTo(vg, w, horizonY)
    nvgStrokeColor(vg, rgba(COL.gold, 0.88 * masterA))
    nvgStrokeWidth(vg, 1.25)
    nvgStroke(vg)

    -- 左上星盘钟摆微芒
    drawSparkOrDiamond(vg, c, artX + bgPx + artW * 0.1565, artY + bgPy + artH * 0.123, 22 * sceneK, 0,
        (0.35 + 0.35 * math.sin(clock * 2.1)) * masterA)

    -- 上浮金色微尘
    for i = 1, 24 do
        local life = (i * 0.618034 + clock * (0.042 + (i % 3) * 0.012)) % 1.0
        local onRight = (i % 3 == 0)
        local normX = onRight and (0.60 + ((i * 0.371) % 0.34)) or (0.06 + ((i * 0.293) % 0.46))
        local baseY = onRight and 0.88 or 0.84
        local sx = artX + bgPx + artW * normX + math.sin(clock * 0.9 + i * 1.7) * 8.0 * sceneK
        local sy = artY + bgPy + artH * (baseY - life * 0.55)
        local sa = math.sin(life * math.pi) * 0.62 * masterA
        drawSparkOrDiamond(vg, c, sx, sy, (8 + (i % 4) * 3) * sceneK, clock * 0.3 + i, sa)
    end

    -- 夜空星芒闪烁
    for i, st in ipairs(SKY_STARS) do
        local pulse = 0.25 + 0.55 * (0.5 + 0.5 * math.sin(clock * 2.2 + i * 1.9))
        drawSparkOrDiamond(vg, c, artX + bgPx + artW * st[1], artY + bgPy + artH * st[2], st[3] * sceneK, 0, pulse * masterA)
    end

    return artX, artY, artW, artH, fgPx, fgPy
end

function M.Render(vg)
    if not state.active or state.mode == 'done' or not graphics then return end

    local c = getCtx(vg)
    ensureFonts(vg, c)

    local dpr = graphics:GetDPR()
    local w, h = graphics:GetWidth() / dpr, graphics:GetHeight() / dpr
    local uiScale = UI.GetScale() / dpr
    local isMobile = (TouchInput and TouchInput.IsEnabled and TouchInput.IsEnabled()) or (h < 560)

    -- PC 保持原有比例完全不变；手机端采用独立易读比例放大字体
    local k = isMobile
        and clamp(math.min(w / 844, h / 390), 0.92, 1.30)
        or clamp(math.min(w / 1280, h / 720), 0.85, 1.55)
    local tk = isMobile and (k * 1.08) or k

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
        local sceneK = isMobile and (k * 0.75) or k

        local artX, artY, artW, artH, fgPx, fgPy = drawBlackGoldBackdrop(vg, c, w, h, sceneK, masterA, clock)

        local tx = artX + artW * (isMobile and 0.435 or 0.44) + fgPx
        local ty = artY + artH * (isMobile and 0.25 or 0.31) + fgPy - exitP * 18.0 * sceneK
        local ringScale = isMobile and (k * 0.74) or k

        drawRotatedImg(vg, c, 'ring', tx, ty - 6 * ringScale, 252 * ringScale, -clock * 0.035 - spinBoost, 0.20 * masterA)
        drawRotatedImg(vg, c, 'dial', tx, ty - 6 * ringScale, 186 * ringScale, clock * 0.02 + spinBoost * 0.6, 0.12 * masterA)

        nvgBeginPath(vg)
        nvgCircle(vg, tx, ty, 108 * ringScale)
        nvgFillPaint(vg, nvgRadialGradient(vg, tx, ty, 14 * ringScale, 108 * ringScale, rgba(COL.obsidian, 0.90 * masterA), rgba(COL.obsidian, 0)))
        nvgFill(vg)

        nvgBeginPath(vg)
        nvgCircle(vg, tx, ty - 8 * ringScale, 92 * ringScale)
        nvgFillPaint(vg, nvgRadialGradient(vg, tx, ty - 8 * ringScale, 6 * ringScale, 92 * ringScale, rgba(COL.gold, 0.16 * masterA), rgba(COL.gold, 0)))
        nvgFill(vg)

        -- 垂直时隙金针与星芒
        nvgBeginPath(vg)
        nvgRect(vg, tx - 0.6, ty - 48 * ringScale, 1.2, 80 * ringScale)
        nvgFillPaint(vg, nvgLinearGradient(vg, tx, ty - 48 * ringScale, tx, ty + 32 * ringScale, rgba(COL.goldHi, 0), rgba(COL.goldHi, 0.72 * masterA)))
        nvgFill(vg)
        drawSparkOrDiamond(vg, c, tx, ty - 9 * ringScale, 23 * ringScale, 0, (0.65 + 0.25 * math.sin(clock * 2.4)) * masterA)

        local titleSize = math.floor((isMobile and 46 or 58) * k + 0.5)
        local titleGap = (isMobile and 44 or 56) * k
        local haloA = (0.42 + exitP * 0.45) * masterA
        drawSerifText(vg, c, "时", tx - titleGap, ty - 9 * ringScale, titleSize, COL.gold, haloA, 0, 5, false)
        drawSerifText(vg, c, "隙", tx + titleGap, ty - 9 * ringScale, titleSize, COL.gold, haloA, 0, 5, false)
        drawSerifText(vg, c, "时", tx - titleGap, ty - 9 * ringScale, titleSize, COL.goldHi, masterA, 0, 0, false)
        drawSerifText(vg, c, "隙", tx + titleGap, ty - 9 * ringScale, titleSize, COL.goldHi, masterA, 0, 0, false)

        local subY = ty + (isMobile and 31 or 42) * k
        drawOrnament(vg, tx, subY, (isMobile and 132 or 155) * k, (isMobile and 74 or 80) * k, 0.78 * masterA)
        drawSerifText(vg, c, "CHRONO RIFT", tx, subY, math.floor(11.5 * tk + 0.5), COL.gold, 0.88 * masterA, 4.0 * k, 0, true)

        -- 副标文案：手机端双行大字号不挤边，PC 端保持原有单行排版
        local tagSize = math.floor((isMobile and 15.0 or 14.5) * tk + 0.5)
        if isMobile then
            drawSerifText(vg, c, "时间定格在毁灭前夜", tx, subY + 25 * k, tagSize, COL.ivory, 0.90 * masterA, 1.0 * k, 0, false)
            drawSerifText(vg, c, "直到她敲碎了伪神的圣像", tx, subY + 47 * k, tagSize, COL.ivory, 0.90 * masterA, 1.0 * k, 0, false)
        else
            drawSerifText(vg, c, "时间定格在毁灭前夜，直到她敲碎了伪神的圣像", tx, ty + 76 * k, tagSize, COL.ivory, 0.86 * masterA, 1.2 * k, 0, false)
        end

        local btnW, btnH = (isMobile and 196 or 208) * k, 38 * k
        local btnX = tx - btnW * 0.5
        local btnY = isMobile and (subY + 69 * k) or (ty + 114 * k)
        local hovered = state.cursorX >= btnX and state.cursorX <= (btnX + btnW)
            and state.cursorY >= btnY and state.cursorY <= (btnY + btnH)
        local breathe = 0.68 + 0.32 * (0.5 + 0.5 * math.sin(clock * 2.6))
        local btnGlow = hovered and 1.0 or breathe

        chamferPath(vg, btnX, btnY, btnW, btnH, 7 * k)
        nvgFillColor(vg, rgba({ 12, 10, 8 }, 0.82 * masterA))
        nvgFill(vg)
        nvgStrokeColor(vg, rgba(COL.gold, (0.48 + 0.42 * btnGlow) * masterA))
        nvgStrokeWidth(vg, hovered and 1.5 or 1.15)
        nvgStroke(vg)

        chamferPath(vg, btnX + 3.5 * k, btnY + 3.5 * k, btnW - 7 * k, btnH - 7 * k, 4.5 * k)
        nvgStrokeColor(vg, rgba(COL.gold, 0.22 * masterA))
        nvgStrokeWidth(vg, 0.8)
        nvgStroke(vg)

        drawDiamond(vg, btnX + 18 * k, btnY + btnH * 0.5, 3.2 * k, COL.goldHi, btnGlow * masterA)
        drawDiamond(vg, btnX + btnW - 18 * k, btnY + btnH * 0.5, 3.2 * k, COL.goldHi, btnGlow * masterA)
        local btnFontSize = math.floor((isMobile and 15.5 or 14.0) * tk + 0.5)
        drawSerifText(vg, c, "开启旅途", tx, btnY + btnH * 0.5, btnFontSize, COL.goldHi, (0.85 + 0.15 * btnGlow) * masterA, 3.5 * k, 0, false)

        if state.rippleT < 1.0 then
            nvgBeginPath(vg)
            nvgCircle(vg, state.clickX, state.clickY, state.rippleT * 260 * k)
            nvgStrokeColor(vg, rgba(COL.goldHi, (1.0 - state.rippleT) * 0.72))
            nvgStrokeWidth(vg, math.max(0.5, 1.8 * (1.0 - state.rippleT)))
            nvgStroke(vg)
        end

        if not isMobile and state.cursorX > 0 and state.cursorY > 0 then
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
    -- 第二步：黑屏冷开场诗句（纯正衬线体 + 手机端大字号 + 逐字显影与消散）
    -- ================================================================
    if state.mode == 'cold_open' then
        nvgBeginPath(vg)
        nvgRect(vg, 0, 0, w, h)
        nvgFillColor(vg, rgba(COL.obsidian, 1.0))
        nvgFill(vg)

        local wmSize = math.min(w, h) * (isMobile and 0.82 or 0.68)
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
            local basePt = isMobile and (q.gold and 23.5 or 21.5) or (q.gold and 22.0 or 20.0)
            local fontSize = math.floor(basePt * tk + 0.5)
            local lineH = fontSize * 1.98
            local startY = cy - (#q.lines - 1) * lineH * 0.5 - 6 * k
            local tracking = (isMobile and 1.8 or 2.5) * k
            local baseCol = q.gold and COL.goldHi or COL.ivory

            local globalIdx = 0
            for li, chars in ipairs(q.chars) do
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

                    if glowA > 0.01 then
                        drawSerifText(vg, c, ch, charCx, baseLineY + dy, fontSize, COL.goldHi, glowA * 0.68, 0, 5, false)
                    end
                    if crispA > 0.005 then
                        drawSerifText(vg, c, ch, charCx, baseLineY + dy, fontSize, baseCol, crispA, 0, 0, false)
                    end
                    if sparkA > 0.02 then
                        drawSparkOrDiamond(vg, c, charCx, baseLineY + dy - 2 * k, 20 * k, 0, sparkA)
                    end
                end
            end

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

        local progY = h - (isMobile and 26 or 44) * k
        for i = 1, #QUOTES do
            local px = cx + (i - (#QUOTES + 1) * 0.5) * 18 * k
            local isCur = (i == state.quoteIndex)
            drawDiamond(vg, px, progY, (isCur and 4.0 or 2.4) * k, isCur and COL.goldHi or COL.goldDim, isCur and 0.92 or 0.35)
        end

        local hintPulse = 0.42 + 0.30 * (0.5 + 0.5 * math.sin(clock * 2.4))
        local hintSize = math.floor((isMobile and 14.0 or 12.0) * tk + 0.5)
        drawSerifText(vg, c, "轻触继续", w - (isMobile and 48 or 58) * k, progY, hintSize, COL.gold, hintPulse, 1.2 * k, 0, false)

        nvgRestore(vg)
        return
    end

    -- ================================================================
    -- 第三步：黑金主视觉 + 罗马时钟圆形加载环 + 进度条 + 点击切换意境小贴士
    -- ================================================================
    if state.mode == 'loading' or state.mode == 'loading_exit' then
        nvgBeginPath(vg)
        nvgRect(vg, 0, 0, w, h)
        nvgFillColor(vg, rgba(COL.obsidian, 1.0))
        nvgFill(vg)

        local exitP = state.mode == 'loading_exit' and clamp(state.timer / 0.42, 0.0, 1.0) or 0.0
        local masterA = state.loadingFade * (1.0 - exitP * exitP)
        local sceneK = isMobile and (k * 0.75) or k
        local ringScale = isMobile and (k * 0.68) or k

        local artX, artY, artW, artH, fgPx, fgPy = drawBlackGoldBackdrop(vg, c, w, h, sceneK, masterA, clock)

        local tx = artX + artW * 0.432 + fgPx
        local ringCy = artY + artH * (isMobile and 0.23 or 0.27) + fgPy

        local outerSz = 170 * ringScale
        local dialSz = 128 * ringScale
        local arcR = 66 * ringScale
        local prog = clamp(state.displayProgress, 0.01, 1.0)

        -- 中央柔和黑曜暗晕，保证时钟与小贴士文字对比鲜明
        nvgBeginPath(vg)
        nvgCircle(vg, tx, ringCy + 42 * ringScale, 190 * ringScale)
        nvgFillPaint(vg, nvgRadialGradient(vg, tx, ringCy + 42 * ringScale, 18 * ringScale, 190 * ringScale,
            rgba(COL.obsidian, 0.92 * masterA), rgba(COL.obsidian, 0)))
        nvgFill(vg)

        -- 1. 旋转星盘外环 + 罗马数字表盘 + 时分双针
        drawRotatedImg(vg, c, 'ring', tx, ringCy, outerSz, clock * 0.06, 0.34 * masterA)
        drawRotatedImg(vg, c, 'dial', tx, ringCy, dialSz, 0, 0.54 * masterA)

        local hourAng = prog * TAU
        local minAng = prog * TAU * 4.0 + clock * 0.65
        if not drawRotatedImg(vg, c, 'hour', tx, ringCy, dialSz * 0.92, hourAng, 0.76 * masterA) then
            drawClockHandFallback(vg, tx, ringCy, dialSz * 0.28, 3.0 * ringScale, hourAng, 0.76 * masterA)
        end
        if not drawRotatedImg(vg, c, 'minute', tx, ringCy, dialSz * 0.96, minAng, 0.90 * masterA) then
            drawClockHandFallback(vg, tx, ringCy, dialSz * 0.38, 2.2 * ringScale, minAng, 0.90 * masterA)
        end

        -- 圆形金色加载进度环 + 锋面旋转四角金芒
        nvgBeginPath(vg)
        nvgCircle(vg, tx, ringCy, arcR)
        nvgStrokeColor(vg, rgba(COL.gold, 0.20 * masterA))
        nvgStrokeWidth(vg, 2.0 * ringScale)
        nvgStroke(vg)

        local startAng = -math.pi * 0.5
        local endAng = startAng + prog * TAU
        nvgBeginPath(vg)
        nvgArc(vg, tx, ringCy, arcR, startAng, endAng, NVG_CW)
        nvgStrokeColor(vg, rgba(COL.goldHi, 0.96 * masterA))
        nvgStrokeWidth(vg, 2.8 * ringScale)
        nvgLineCap(vg, NVG_ROUND)
        nvgStroke(vg)
        nvgLineCap(vg, NVG_BUTT)

        local tipX = tx + math.cos(endAng) * arcR
        local tipY = ringCy + math.sin(endAng) * arcR
        drawSparkOrDiamond(vg, c, tipX, tipY, 22 * ringScale, clock * 1.2, 0.95 * masterA)

        -- 百分比读数（置于外环下方，不压表盘花纹）
        local pctY = ringCy + outerSz * 0.5 + (isMobile and 9 or 12) * ringScale
        local pctStr = string.format("%d%%", math.floor(prog * 100 + 0.5))
        drawSerifText(vg, c, pctStr, tx, pctY, math.floor((isMobile and 14.5 or 15.0) * tk + 0.5), COL.goldHi, masterA, 1.5 * k, 0, true)

        -- 2. 当前加载阶段说明 + 黑金细长进度条
        local statusY = pctY + (isMobile and 19 or 24) * k
        drawSerifText(vg, c, state.stageMessage, tx, statusY, math.floor((isMobile and 13.5 or 13.5) * tk + 0.5), COL.gold, 0.90 * masterA, 0.8 * k, 0, false)

        local barW = (isMobile and 220 or 290) * k
        local barH = math.max(3.0, 4.0 * ringScale)
        local barX = tx - barW * 0.5
        local barY = statusY + (isMobile and 13 or 17) * k

        nvgBeginPath(vg)
        nvgRect(vg, barX, barY, barW, barH)
        nvgFillColor(vg, rgba({ 18, 14, 10 }, 0.90 * masterA))
        nvgFill(vg)
        nvgStrokeColor(vg, rgba(COL.gold, 0.42 * masterA))
        nvgStrokeWidth(vg, 1.0)
        nvgStroke(vg)

        local fillW = barW * prog
        if fillW > 1.0 then
            nvgBeginPath(vg)
            nvgRect(vg, barX, barY, fillW, barH)
            nvgFillPaint(vg, nvgLinearGradient(vg, barX, barY, barX + fillW, barY,
                rgba(COL.goldDim, 0.90 * masterA), rgba(COL.goldHi, masterA)))
            nvgFill(vg)
            drawSparkOrDiamond(vg, c, barX + fillW, barY + barH * 0.5, 15 * ringScale, 0, 0.90 * masterA)
        end
        drawDiamond(vg, barX - 6 * k, barY + barH * 0.5, 2.6 * ringScale, COL.gold, 0.85 * masterA)
        drawDiamond(vg, barX + barW + 6 * k, barY + barH * 0.5, 2.6 * ringScale, COL.gold, 0.85 * masterA)

        -- 3. 意境诗句与旅途小贴士（点击切换下一句，带微浮显影与消散过渡）
        local tipEntry = LOADING_TIPS[state.tipIndex] or LOADING_TIPS[1]
        local tipLines = isMobile and tipEntry.mobile or tipEntry.pc
        local tipA, tipDy = 1.0, 0.0
        if state.tipPhase == 'in' then
            local u = clamp(state.tipTimer / 0.45, 0.0, 1.0)
            local ease = 1.0 - (1.0 - u) ^ 3
            tipA = ease
            tipDy = (1.0 - ease) * 7.0 * k
        elseif state.tipPhase == 'out' then
            local u = clamp(state.tipTimer / 0.30, 0.0, 1.0)
            tipA = 1.0 - u
            tipDy = -u * 7.0 * k
        end

        local tipFontSize = math.floor((isMobile and 14.5 or 15.5) * tk + 0.5)
        local tipLineH = tipFontSize * 1.48
        local tipStartY = barY + (isMobile and 20 or 30) * k
        for i, lineStr in ipairs(tipLines) do
            local ly = tipStartY + (i - 1) * tipLineH + tipDy
            if state.tipPhase ~= 'hold' then
                drawSerifText(vg, c, lineStr, tx, ly, tipFontSize, COL.goldHi, tipA * (1.0 - tipA) * 0.85 * masterA, 0.6 * k, 5, false)
            end
            drawSerifText(vg, c, lineStr, tx, ly, tipFontSize, COL.ivory, 0.92 * tipA * masterA, 0.6 * k, 0, false)
        end

        local switchY = tipStartY + (#tipLines - 1) * tipLineH + (isMobile and 20 or 26) * k
        local swPulse = (0.48 + 0.28 * (0.5 + 0.5 * math.sin(clock * 2.4))) * masterA
        local swSize = math.floor((isMobile and 12.0 or 12.0) * tk + 0.5)
        drawSerifText(vg, c, "◆  轻触画面 · 切换旅途小贴士  ◆", tx, switchY, swSize, COL.gold, swPulse, 1.0 * k, 0, false)

        if state.rippleT < 1.0 then
            nvgBeginPath(vg)
            nvgCircle(vg, state.clickX, state.clickY, state.rippleT * 160 * k)
            nvgStrokeColor(vg, rgba(COL.goldHi, (1.0 - state.rippleT) * 0.65 * masterA))
            nvgStrokeWidth(vg, math.max(0.5, 1.6 * (1.0 - state.rippleT)))
            nvgStroke(vg)
        end

        nvgRestore(vg)
        return
    end

    -- ================================================================
    -- 第四步：眨眼睁开入画动画 (Opening Eyes)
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
