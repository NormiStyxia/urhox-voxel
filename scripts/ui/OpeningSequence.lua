-- ====================================================================
-- OpeningSequence.lua — 游戏开局电影感标题幕与冷开场序幕系统
-- 功能：
--   1. 进游戏第一帧秒开极简电影感标题幕《时隙》(Chrono Rift)，零卡顿
--   2. 点击后进入黑屏谜语人逐行浮现，遮蔽后台场景、光影与体素加载尖峰
--   3. 待场景完全就绪后，以眨眼开眼动画 (Eyelid Open) 无缝滑入神木客栈
--   4. 仅初次开局进入时播放一次，后续读图/传送自动走普通加载页
-- ====================================================================

local K = require('ui.HudKit')
local Draw = require('ui.PixelDraw')
local Glass = require('ui.Glass')
local C = K.C

local M = {}

-- 仅在首次开局冷启动时展示，后续读图/传送不重复触发
M.hasShown = false

-- 谜语人引言配置
local QUOTES = {
    { text = "大时钟碎裂的那天，长河停止了奔流。", hold = 2.2 },
    { text = "每一座孤岛，都成为被永恒定格的切片。", hold = 2.2 },
    { text = "神火在远方永恒焚烧，伪神在祭坛长眠。", hold = 2.2 },
    { text = "醒来吧……诺米。\n敲碎停滞的假象，让世界的钟摆再次跳动。", hold = 2.8, gold = true },
}

-- 状态定义: 'title' | 'cold_open' | 'opening_eyes' | 'done'
local state = {
    mode = 'title',
    active = false,
    timer = 0.0,
    quoteIndex = 1,
    quoteAlpha = 0.0,
    quotePhase = 'fade_in', -- 'fade_in' | 'hold' | 'fade_out'
    phaseTimer = 0.0,

    eyelidRatio = 1.0, -- 1.0 闭眼，0.0 完全睁开
    onComplete = nil,
    sceneReady = false, -- 后台场景是否已完全渲染就绪
}

function M.Init(onComplete)
    if M.hasShown then
        if onComplete then onComplete() end
        return
    end
    state.mode = 'title'
    state.active = true
    state.timer = 0.0
    state.quoteIndex = 1
    state.quoteAlpha = 0.0
    state.quotePhase = 'fade_in'
    state.phaseTimer = 0.0
    state.eyelidRatio = 1.0
    state.sceneReady = false
    state.onComplete = onComplete
end

--- 标记后台场景已完成构建并预热完毕
function M.NotifySceneReady()
    state.sceneReady = true
end

function M.IsActive()
    return state.active and state.mode ~= 'done'
end

function M.IsInTitle()
    return state.active and state.mode == 'title'
end

--- 点击/按键交互推进
function M.Advance()
    if not state.active then return end

    if state.mode == 'title' then
        -- 点击标题幕，进入黑屏谜语人序幕
        state.mode = 'cold_open'
        state.timer = 0.0
        state.quoteIndex = 1
        state.quoteAlpha = 0.0
        state.quotePhase = 'fade_in'
        state.phaseTimer = 0.0
        return
    end

    if state.mode == 'cold_open' then
        -- 允许玩家点击快速跳到下一句 (但只有场景完全 Ready 时才能最终睁眼)
        if state.quoteIndex < #QUOTES then
            state.quoteIndex = state.quoteIndex + 1
            state.quotePhase = 'fade_in'
            state.phaseTimer = 0.0
            state.quoteAlpha = 0.0
        else
            -- 已经是最后一句，若场景已就绪，立即启动睁眼
            if state.sceneReady then
                state.mode = 'opening_eyes'
                state.timer = 0.0
            end
        end
    end
end

--- 每帧更新
function M.Update(dt)
    if not state.active or state.mode == 'done' then return end
    state.timer = state.timer + dt

    -- 输入检测 (鼠标左键 / 空格 / 回车 / 任意按键)
    local input = rawget(_G, 'input')
    if input then
        if input:GetMouseButtonPress(MOUSEB_LEFT) or input:GetKeyPress(KEY_SPACE) or input:GetKeyPress(KEY_RETURN) then
            M.Advance()
        end
    end

    if state.mode == 'title' then
        -- 标题幕呼吸效果由 Render 中的时间函数控制
        return
    end

    if state.mode == 'cold_open' then
        state.phaseTimer = state.phaseTimer + dt
        local q = QUOTES[state.quoteIndex]

        if state.quotePhase == 'fade_in' then
            state.quoteAlpha = math.min(1.0, state.phaseTimer / 0.6)
            if state.phaseTimer >= 0.6 then
                state.quotePhase = 'hold'
                state.phaseTimer = 0.0
            end
        elseif state.quotePhase == 'hold' then
            state.quoteAlpha = 1.0
            -- 若是最后一句，必须等待场景完全准备好，否则一直 hold 住黑屏保护不穿帮
            local canAdvance = (state.quoteIndex < #QUOTES) or state.sceneReady
            if canAdvance and state.phaseTimer >= q.hold then
                if state.quoteIndex < #QUOTES then
                    state.quotePhase = 'fade_out'
                    state.phaseTimer = 0.0
                else
                    -- 全部读完且场景就绪，进入眨眼开眼演出
                    state.mode = 'opening_eyes'
                    state.timer = 0.0
                end
            end
        elseif state.quotePhase == 'fade_out' then
            state.quoteAlpha = math.max(0.0, 1.0 - state.phaseTimer / 0.5)
            if state.phaseTimer >= 0.5 then
                state.quoteIndex = state.quoteIndex + 1
                state.quotePhase = 'fade_in'
                state.phaseTimer = 0.0
            end
        end
        return
    end

    if state.mode == 'opening_eyes' then
        -- 眨眼睁开眼睑动画 (1.3 秒，平滑从上下拉开)
        local t = math.min(1.0, state.timer / 1.3)
        -- Ease-In-Out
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

--- 渲染开场序列
---@param vg userdata NanoVG 上下文
function M.Render(vg)
    if not state.active or state.mode == 'done' then return end

    local w, h = Draw.Metrics()
    local cx = w * 0.5
    local cy = h * 0.5
    local nowTime = (GetTime and GetTime():GetElapsedTime() or 0)

    K.Begin(vg)

    -- ================================================================
    -- 第一步：极简电影感主标题幕 (Title Screen)
    -- ================================================================
    if state.mode == 'title' then
        -- 纯黑深邃背景
        nvgBeginPath(vg); nvgRect(vg, 0, 0, w, h);
        nvgFillColor(vg, K.Color(C.ink, 1.0)); nvgFill(vg)

        -- 缓慢旋转的微弱背景时钟日芒线圈 (极轻透明度 0.15)
        local dialR = math.min(w, h) * 0.38
        nvgBeginPath(vg)
        nvgCircle(vg, cx, cy - 20, dialR)
        nvgStrokeColor(vg, K.Color(C.gold, 0.12)); nvgStrokeWidth(vg, 1); nvgStroke(vg)

        for i = 0, 11 do
            local ang = i / 12 * math.pi * 2 + nowTime * 0.05
            local cs, sn = math.cos(ang), math.sin(ang)
            nvgBeginPath(vg)
            nvgMoveTo(vg, cx + cs * (dialR - 8), cy - 20 + sn * (dialR - 8))
            nvgLineTo(vg, cx + cs * dialR, cy - 20 + sn * dialR)
            nvgStrokeColor(vg, K.Color(C.gold, 0.22)); nvgStrokeWidth(vg, 1.5); nvgStroke(vg)
        end

        -- 大字主标题：《时 隙》
        local pulse = 0.85 + 0.15 * math.sin(nowTime * 2.0)
        K.Text(vg, "时  隙", cx, cy - 40, 48, C.goldHi, NVG_ALIGN_CENTER, 1.0, 'serif', 2, 8)

        -- 英文副标：C H R O N O   R I F T
        K.Text(vg, "C H R O N O   R I F T", cx, cy + 12, 12, C.gold, NVG_ALIGN_CENTER, 0.8, 'latin', 1, 4)

        -- 一句话意境副标
        K.Text(vg, "“ 时间定格在毁灭前夜，直到她敲碎了伪神的圣像 ”", cx, cy + 52, 14, C.ivory, NVG_ALIGN_CENTER, 0.75, 'sans', 1, 1)

        -- 底部呼吸闪烁提示
        local tipAlpha = 0.4 + 0.6 * math.abs(math.sin(nowTime * 2.5))
        K.Text(vg, "[ 点击画面 · 开启旅途 ]", cx, h - 60, 13, C.gold, NVG_ALIGN_CENTER, tipAlpha, 'sans', 1, 1.5)

        K.Finish(vg)
        return
    end

    -- ================================================================
    -- 第二步：黑屏冷开场谜语人 (Cold Open Quote · 遮盖加载)
    -- ================================================================
    if state.mode == 'cold_open' then
        -- 纯黑实心遮罩 (100% 遮蔽后台任何体素与光影加载闪烁)
        nvgBeginPath(vg); nvgRect(vg, 0, 0, w, h);
        nvgFillColor(vg, K.Color(C.ink, 1.0)); nvgFill(vg)

        local q = QUOTES[state.quoteIndex]
        if q and state.quoteAlpha > 0 then
            local color = q.gold and C.goldHi or C.ivory
            local size = q.gold and 18 or 17
            local shadow = 1.2
            -- 分行渲染
            local lines = {}
            for line in q.text:gmatch("[^\n]+") do lines[#lines + 1] = line end
            local lineH = size * 1.8
            local startY = cy - (#lines - 1) * lineH * 0.5

            for i, str in ipairs(lines) do
                K.Text(vg, str, cx, startY + (i - 1) * lineH, size, color, NVG_ALIGN_CENTER, state.quoteAlpha, 'sans', shadow, 1.2)
            end

            -- 微弱跳过提示
            if state.sceneReady then
                K.Text(vg, "轻触继续 ▼", w - 40, h - 30, 11, C.dim, NVG_ALIGN_RIGHT, 0.5 * state.quoteAlpha, 'sans', 0)
            end
        end

        K.Finish(vg)
        return
    end

    -- ================================================================
    -- 第三步：眨眼睁开入画动画 (Opening Eyes)
    -- ================================================================
    if state.mode == 'opening_eyes' then
        local ratio = state.eyelidRatio
        if ratio > 0.001 then
            local halfH = h * 0.5 * ratio
            -- 上眼皮
            nvgBeginPath(vg); nvgRect(vg, 0, 0, w, halfH);
            nvgFillColor(vg, K.Color(C.ink, 1.0)); nvgFill(vg)
            -- 下眼皮
            nvgBeginPath(vg); nvgRect(vg, 0, h - halfH, w, halfH);
            nvgFillColor(vg, K.Color(C.ink, 1.0)); nvgFill(vg)

            -- 眼睑边缘柔和模糊渐变 (模拟睫毛与眼睑缝隙)
            local blurH = math.min(18, halfH)
            if halfH > 0 then
                local topPaint = Glass.Paint(vg, 0, halfH - blurH, blurH, {8, 12, 24}, {8, 12, 24, 0}, 0.8)
                nvgBeginPath(vg); nvgRect(vg, 0, halfH, w, blurH);
                if topPaint then nvgFillPaint(vg, topPaint) end; nvgFill(vg)

                local btmPaint = Glass.Paint(vg, 0, h - halfH, blurH, {8, 12, 24, 0}, {8, 12, 24}, 0.8)
                nvgBeginPath(vg); nvgRect(vg, 0, h - halfH - blurH, w, blurH);
                if btmPaint then nvgFillPaint(vg, btmPaint) end; nvgFill(vg)
            end
        end
    end

    K.Finish(vg)
end

return M
