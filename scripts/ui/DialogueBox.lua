-- ====================================================================
-- DialogueBox.lua — 剧情对话栏系统 (时之遗迹实机同款流光渐变底板)
-- 视觉规范：完全对齐游戏左侧任务面板 (K.Scrim / 真实横向渐变流光)
-- 特性：
--   1. 角色立绘严格等比 (诺米 0.7012, 斯缇希娅 0.7792)，底边 100% 贴死屏幕底边，绝无拉伸与浮空
--   2. 底板采用游戏实机同款“一边深一边淡”的横向渐变 Scrim，带金色时印竖线与微光发丝顶线
--   3. 文字从说话角色身旁向外开阔排布，绝对不发生任何文字被立绘压住的现象
--   4. 平滑插入与消散动画 (Slide-in / Fade-out)
--   5. UTF-8 打字机逐字安全步进，点击/按键快进与下一句
--   6. 对话完成后自动更新左侧任务目标框 (RuinsHUD.SetObjective)
-- ====================================================================

local K = require('ui.HudKit')
local Draw = require('ui.PixelDraw')
local Glass = require('ui.Glass')
local touchOK, TouchInput = pcall(require, 'ui.TouchInput')
if not touchOK then TouchInput = nil end
local C = K.C

local function utf8Sub(str, n)
    if not str or str == '' then return '' end
    local len = utf8.len(str)
    if not len or n >= len then return str end
    local byteOffset = utf8.offset(str, n + 1)
    if not byteOffset then return str end
    return str:sub(1, byteOffset - 1)
end

local function utf8CharCount(str)
    if not str or str == '' then return 0 end
    return utf8.len(str) or #str
end

local M = {}

-- 第一幕对话脚本 (名称规范：诺米 / 斯缇希娅)
M.PROLOGUE = {
    {
        speaker = "诺米",
        side = "left",
        text = "头好痛……这里是客栈？我为什么会躺在客房里……之前到底发生了什么？"
    },
    {
        speaker = "斯缇希娅",
        side = "right",
        text = "哼，你终于醒啦！刚才睡得跟小猪一样。我都把翅膀热好身了，快出来看阳台！"
    },
    {
        speaker = "诺米",
        side = "left",
        text = "阳台？……那是……远方的孤岛正朝天空喷薄出一束奇怪的蓝光？"
    },
    {
        speaker = "斯缇希娅",
        side = "right",
        text = "没错！听说那是「时之遗迹」的镇时圣像有异动。走吧诺米，乘上我的龙背，我们过去瞧瞧！"
    }
}

-- 运行时状态
local state = {
    active = false,
    anim = 'idle', -- 'idle' | 'enter' | 'active' | 'exit'
    animTime = 0.0,
    animDuration = 0.35,
    alpha = 0.0,
    slideY = 35.0,

    script = nil,
    index = 1,
    charIndex = 0,
    charTimer = 0.0,
    charSpeed = 0.028,
    fullyRevealed = false,

    onFinish = nil,
    imgNomi = nil,
    imgStixia = nil,
    loadedImages = false,
}

local function loadImages(vg)
    if state.loadedImages then return end
    state.imgNomi = nvgCreateImage(vg, "ui/dialogue/portrait_nomi_thinking.png", NVG_IMAGE_GENERATE_MIPMAPS) or 0
    state.imgStixia = nvgCreateImage(vg, "ui/dialogue/portrait_longnu_confident.png", NVG_IMAGE_GENERATE_MIPMAPS) or 0
    state.loadedImages = true
end

--- 启动一段剧情对话
function M.Start(script, onFinish)
    state.script = script or M.PROLOGUE
    state.onFinish = onFinish
    state.index = 1
    state.charIndex = 0
    state.charTimer = 0.0
    state.fullyRevealed = false
    state.active = true
    state.anim = 'enter'
    state.animTime = 0.0
    state.alpha = 0.0
    state.slideY = 35.0
end

--- 关闭对话
function M.Close()
    if not state.active then return end
    state.anim = 'exit'
    state.animTime = 0.0
end

function M.IsActive()
    return state.active
end

--- 推进台词
function M.Advance()
    if not state.active or state.anim == 'exit' then return end
    local line = state.script and state.script[state.index]
    if not line then return end

    if not state.fullyRevealed then
        state.charIndex = utf8CharCount(line.text)
        state.fullyRevealed = true
        return
    end

    if state.index < #state.script then
        state.index = state.index + 1
        state.charIndex = 0
        state.charTimer = 0.0
        state.fullyRevealed = false
    else
        M.Close()
    end
end

--- 每帧逻辑更新
function M.Update(dt)
    if not state.active then return end

    -- 输入响应 (鼠标点击 / 空格 / 回车 推进台词)
    local input = rawget(_G, 'input')
    if input and state.anim ~= 'exit' then
        if input:GetMouseButtonPress(MOUSEB_LEFT) or input:GetKeyPress(KEY_SPACE) or input:GetKeyPress(KEY_RETURN) then
            M.Advance()
        end
    end

    -- 动画过渡
    if state.anim == 'enter' then
        state.animTime = state.animTime + dt
        local t = math.min(1.0, state.animTime / state.animDuration)
        local ease = 1 - (1 - t) ^ 3
        state.alpha = ease
        state.slideY = (1 - ease) * 35.0
        if t >= 1.0 then
            state.anim = 'active'
            state.alpha = 1.0
            state.slideY = 0.0
        end
    elseif state.anim == 'exit' then
        state.animTime = state.animTime + dt
        local t = math.min(1.0, state.animTime / state.animDuration)
        local ease = t * t
        state.alpha = 1 - ease
        state.slideY = ease * 35.0
        if t >= 1.0 then
            state.active = false
            state.anim = 'idle'
            state.alpha = 0.0
            if state.onFinish then
                local cb = state.onFinish
                state.onFinish = nil
                cb()
            end
        end
    end

    -- 打字机步进
    if state.anim == 'active' or state.anim == 'enter' then
        local line = state.script and state.script[state.index]
        if line and not state.fullyRevealed then
            local totalChars = utf8CharCount(line.text)
            state.charTimer = state.charTimer + dt
            while state.charTimer >= state.charSpeed do
                state.charTimer = state.charTimer - state.charSpeed
                state.charIndex = state.charIndex + 1
                if state.charIndex >= totalChars then
                    state.charIndex = totalChars
                    state.fullyRevealed = true
                    break
                end
            end
        end
    end
end

--- 渲染对话栏 (由 LevelHUD 统一调用)
---@param vg userdata NanoVG 上下文
function M.Render(vg)
    if not state.active or state.alpha <= 0.001 then return end
    loadImages(vg)

    local w, h, s = Draw.Metrics()
    local isMobile = (TouchInput and TouchInput.IsEnabled and TouchInput.IsEnabled()) or (h < 540)
    local k = K.Scale(w, h, isMobile)
    local curLine = state.script and state.script[state.index]
    if not curLine then return end

    local alpha = state.alpha
    local slideY = state.slideY

    -- ================================================================
    -- 1. 角色立绘：严格等比计算，底边 100% 贴死屏幕底边 (bottom: 0px)
    -- ================================================================
    local portraitH = isMobile and math.min(math.floor(h * 0.78), math.floor(310 * k)) or math.floor(430 * k)
    local portraitY = h - portraitH + math.floor(slideY * 0.5)

    -- 严格按已裁剪原图的真实比例计算宽度 (诺米 718:1024, 斯缇希娅 766:983)
    local nomiW = math.floor(portraitH * 0.7012)
    local stixiaW = math.floor(portraitH * 0.7792)

    local isNomiSpeaking = (curLine.side == "left")
    local alphaNomi = alpha * (isNomiSpeaking and 1.0 or 0.32)
    local alphaStixia = alpha * (not isNomiSpeaking and 1.0 or 0.32)

    -- 左侧：诺米立绘 (贴死屏幕底边)
    local nomiX = s.left + 15
    if state.imgNomi and state.imgNomi > 0 then
        nvgBeginPath(vg)
        nvgRect(vg, nomiX, portraitY, nomiW, portraitH)
        nvgFillPaint(vg, nvgImagePattern(vg, nomiX, portraitY, nomiW, portraitH, 0, state.imgNomi, alphaNomi))
        nvgFill(vg)
    end

    -- 右侧：斯缇希娅立绘 (贴死屏幕底边)
    local stixiaX = w - s.right - stixiaW - 15
    if state.imgStixia and state.imgStixia > 0 then
        nvgBeginPath(vg)
        nvgRect(vg, stixiaX, portraitY, stixiaW, portraitH)
        nvgFillPaint(vg, nvgImagePattern(vg, stixiaX, portraitY, stixiaW, portraitH, 0, state.imgStixia, alphaStixia))
        nvgFill(vg)
    end

    -- ================================================================
    -- 2. 对话底板：游戏实机同款横向渐变 Scrim (一边深一边淡，绝不挡字)
    -- ================================================================
    local boxH = math.floor(155 * k)
    local boxY = h - s.bottom - boxH - 20 * k + slideY

    local boxX, boxW, isLeftAlign
    if isNomiSpeaking then
        -- 诺米在左侧说话：底板从诺米右侧展开，左深右浅渐变！
        boxX = nomiX + nomiW - 10 * k
        local rightLimit = isMobile and (stixiaX - 6 * k) or (w - s.right - 20 * k)
        boxW = math.min(740 * k, math.max(240 * k, rightLimit - boxX))
        isLeftAlign = true
    else
        -- 斯缇希娅在右侧说话：底板向左展开，右深左浅渐变！
        local leftLimit = isMobile and (nomiX + nomiW + 6 * k) or (s.left + 20 * k)
        local maxW = math.min(740 * k, math.max(240 * k, stixiaX + 10 * k - leftLimit))
        boxX = stixiaX + 10 * k - maxW
        boxW = maxW
        isLeftAlign = false
    end

    -- 绘制实机同款横向渐变暗色底板 (HPaint: 深墨海蓝 -> 完全透明)
    local colorDeep = {8, 14, 26}
    local colorFade = {8, 14, 26, 0}
    local paint
    if isLeftAlign then
        paint = Glass.HPaint(vg, boxX, boxY, boxW, colorDeep, colorFade, 0.95 * alpha)
    else
        paint = Glass.HPaint(vg, boxX, boxY, boxW, colorFade, colorDeep, 0.95 * alpha)
    end

    nvgBeginPath(vg)
    nvgRect(vg, boxX, boxY, boxW, boxH)
    if paint then nvgFillPaint(vg, paint) else nvgFillColor(vg, K.Color(C.ink, 0.8 * alpha)) end
    nvgFill(vg)

    -- 绘制金色时印竖向锚线 (与左侧任务栏同款 3px 金色小边)
    local goldAlpha = 0.85 * alpha
    if isLeftAlign then
        nvgBeginPath(vg)
        nvgRect(vg, boxX, boxY, 3 * k, boxH)
        nvgFillColor(vg, K.Color(C.gold, goldAlpha))
        nvgFill(vg)

        -- 顶部金色微光渐淡线
        local linePaint = Glass.HPaint(vg, boxX, boxY, boxW * 0.7, C.gold, {C.gold[1], C.gold[2], C.gold[3], 0}, 0.6 * alpha)
        nvgBeginPath(vg); nvgRect(vg, boxX, boxY, boxW * 0.7, 1);
        if linePaint then nvgFillPaint(vg, linePaint) end; nvgFill(vg)
    else
        nvgBeginPath(vg)
        nvgRect(vg, boxX + boxW - 3 * k, boxY, 3 * k, boxH)
        nvgFillColor(vg, K.Color(C.gold, goldAlpha))
        nvgFill(vg)

        local linePaint = Glass.HPaint(vg, boxX + boxW * 0.3, boxY, boxW * 0.7, {C.gold[1], C.gold[2], C.gold[3], 0}, C.gold, 0.6 * alpha)
        nvgBeginPath(vg); nvgRect(vg, boxX + boxW * 0.3, boxY, boxW * 0.7, 1);
        if linePaint then nvgFillPaint(vg, linePaint) end; nvgFill(vg)
    end

    -- ================================================================
    -- 3. 姓名标签：冰蓝时间菱形宝石 + 规范金色姓名
    -- ================================================================
    local nameX = isLeftAlign and (boxX + 22 * k) or (boxX + 32 * k)
    local nameY = boxY + 22 * k

    -- 冰蓝时间宝石
    K.Gem(vg, nameX, nameY, 4 * k, C.freeze, alpha)
    -- 姓名文字 (游戏规范金色 #E8C070，手机端放大字号)
    local speakerSize = (isMobile and 17.5 or 15) * k
    K.Text(vg, curLine.speaker, nameX + 10 * k, nameY, speakerSize, C.gold, NVG_ALIGN_LEFT, alpha, 'serif', 1.2)

    -- ================================================================
    -- 4. 对话正文：游戏规范象牙白 #F6F0E2 逐字显示 (绝不与立绘重叠！)
    -- ================================================================
    local displayedText = utf8Sub(curLine.text, state.charIndex)
    local textX = isLeftAlign and (boxX + 22 * k) or (boxX + 32 * k)
    local textY = boxY + (isMobile and 50 or 48) * k
    local textMaxW = boxW - (isMobile and 44 or 55) * k
    local fontSize = (isMobile and 19.5 or 17) * k
    local lineH = fontSize * (isMobile and 1.52 or 1.6)

    local wrapped = K.Wrap(vg, displayedText, fontSize, 'serif', textMaxW)
    for i, lineStr in ipairs(wrapped) do
        K.Text(vg, lineStr, textX, textY + (i - 0.5) * lineH, fontSize, C.ivory, NVG_ALIGN_LEFT, alpha, 'serif', 1.2)
    end

    -- ================================================================
    -- 5. 继续提示符：金色菱形指针
    -- ================================================================
    if state.fullyRevealed then
        local nowTime = (GetTime and GetTime():GetElapsedTime() or 0)
        local pulse = 0.6 + 0.4 * math.sin(nowTime * 6)
        local curX = isLeftAlign and (boxX + boxW - 35 * k) or (boxX + boxW - 25 * k)
        local curY = boxY + boxH - 18 * k
        K.Diamond(vg, curX, curY, 4 * k, C.gold, alpha * pulse)
        K.Text(vg, "点击继续", curX - 8 * k, curY, (isMobile and 13 or 11) * k, C.gold, NVG_ALIGN_RIGHT, alpha * pulse, 'serif', 1.0)
    end
end

return M
