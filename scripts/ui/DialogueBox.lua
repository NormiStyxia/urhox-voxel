-- ====================================================================
-- DialogueBox.lua — 剧情对话栏系统
-- 视觉规范：时之遗迹线上同款深海军蓝玻璃 (Navy Glass HUD)
-- 特性：
--   1. 角色立绘紧贴屏幕底部 (bottom: 0 对齐截断)
--   2. 中央对话框收窄居中，绝对避开左右立绘，零文字遮挡
--   3. 平滑插入滑入与消散过渡动画 (Slide-in / Fade-out)
--   4. 打字机逐字显示，支持点击/按键快进与下一句
--   5. 对话完成后自动更新左侧任务目标框 (RuinsHUD.SetObjective)
-- ====================================================================

local K = require('ui.HudKit')
local Draw = require('ui.PixelDraw')
local Glass = require('ui.Glass')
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
    slideY = 40.0,

    script = nil,
    index = 1,
    charIndex = 0,
    charTimer = 0.0,
    charSpeed = 0.028, -- 每字间隔秒数
    fullyRevealed = false,

    onFinish = nil,
    -- 材质缓存
    imgNomi = nil,
    imgStixia = nil,
    loadedImages = false,
}

local function loadImages(vg)
    if state.loadedImages then return end
    -- UrhoX 资源根目录为 assets/，引用时直接从 ui/ 开始 (规则 #1.5)
    state.imgNomi = nvgCreateImage(vg, "ui/dialogue/portrait_nomi_thinking.png", NVG_IMAGE_GENERATE_MIPMAPS) or 0
    state.imgStixia = nvgCreateImage(vg, "ui/dialogue/portrait_longnu_confident.png", NVG_IMAGE_GENERATE_MIPMAPS) or 0
    state.loadedImages = true
end

--- 启动一段剧情对话
---@param script table? 对话脚本数组，为空时默认使用 M.PROLOGUE
---@param onFinish function? 对话结束回调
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
    state.slideY = 40.0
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

--- 推进台词 (点击或按键触发)
function M.Advance()
    if not state.active or state.anim == 'exit' then return end
    local line = state.script and state.script[state.index]
    if not line then return end

    -- 若当前文本未打完，一击全显
    if not state.fullyRevealed then
        state.charIndex = utf8CharCount(line.text)
        state.fullyRevealed = true
        return
    end

    -- 下一句
    if state.index < #state.script then
        state.index = state.index + 1
        state.charIndex = 0
        state.charTimer = 0.0
        state.fullyRevealed = false
    else
        -- 全部播放完毕，启动退出消散动画
        M.Close()
    end
end

--- 每帧逻辑更新
function M.Update(dt)
    if not state.active then return end

    -- 输入响应 (鼠标左键 / 空格 / 回车 推进台词)
    local input = rawget(_G, 'input')
    if input and state.anim ~= 'exit' then
        if input:GetMouseButtonPress(MOUSEB_LEFT) or input:GetKeyPress(KEY_SPACE) or input:GetKeyPress(KEY_RETURN) then
            M.Advance()
        end
    end

    -- 动画状态机 (插值进入与消散)
    if state.anim == 'enter' then
        state.animTime = state.animTime + dt
        local t = math.min(1.0, state.animTime / state.animDuration)
        -- Ease-Out Cubic
        local ease = 1 - (1 - t) ^ 3
        state.alpha = ease
        state.slideY = (1 - ease) * 40.0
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
        state.slideY = ease * 40.0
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

    -- 打字机逐字步进 (支持 UTF-8 汉字)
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

--- 渲染对话栏主函数 (由 LevelHUD 在最后调用)
---@param vg userdata NanoVG 上下文
function M.Render(vg)
    if not state.active or state.alpha <= 0.001 then return end
    loadImages(vg)

    local w, h, s = Draw.Metrics()
    local k = K.Scale(w, h, false)
    local curLine = state.script and state.script[state.index]
    if not curLine then return end

    local alpha = state.alpha
    local slideY = state.slideY

    -- ================================================================
    -- 1. 角色立绘：紧贴屏幕底部对齐 (bottom: 0 对齐截断)
    -- ================================================================
    local portraitW = math.floor(270 * k)
    local portraitH = math.floor(420 * k)
    local portraitY = h - portraitH + math.floor(slideY * 0.5) -- 贴平底边

    -- 说话方高亮 (alpha*1.0)，非说话方暗沉 (alpha*0.35)
    local isNomiSpeaking = (curLine.side == "left")
    local alphaNomi = alpha * (isNomiSpeaking and 1.0 or 0.35)
    local alphaStixia = alpha * (not isNomiSpeaking and 1.0 or 0.35)

    -- 左侧：诺米立绘
    if state.imgNomi and state.imgNomi > 0 then
        local nomiX = s.left + 15
        nvgBeginPath(vg)
        nvgRect(vg, nomiX, portraitY, portraitW, portraitH)
        nvgFillPaint(vg, nvgImagePattern(vg, nomiX, portraitY, portraitW, portraitH, 0, state.imgNomi, alphaNomi))
        nvgFill(vg)
    end

    -- 右侧：斯缇希娅立绘
    if state.imgStixia and state.imgStixia > 0 then
        local stixiaX = w - s.right - portraitW - 15
        nvgBeginPath(vg)
        nvgRect(vg, stixiaX, portraitY, portraitW, portraitH)
        nvgFillPaint(vg, nvgImagePattern(vg, stixiaX, portraitY, portraitW, portraitH, 0, state.imgStixia, alphaStixia))
        nvgFill(vg)
    end

    -- ================================================================
    -- 2. 对话框主体：中央安全区收窄居中 (绝不遮挡文字)
    -- ================================================================
    local boxW = math.min(680 * k, w - (portraitW * 2 + 40))
    local boxH = math.floor(175 * k)
    local boxX = math.floor((w - boxW) * 0.5)
    local boxY = h - s.bottom - boxH - 20 + slideY

    -- 绘制深海军蓝玻璃切角面板 (8px 八边切角 + 鎏金发丝边)
    K.Glass(vg, boxX, boxY, boxW, boxH, 8, alpha, C.gold, 0.65)

    -- ================================================================
    -- 3. 姓名铭牌：左上方独立切角标牌 + 冰蓝时间宝石
    -- ================================================================
    local tagW = math.floor(125 * k)
    local tagH = math.floor(34 * k)
    local tagX = boxX + 16
    local tagY = boxY - math.floor(tagH * 0.45)

    K.Glass(vg, tagX, tagY, tagW, tagH, 6, alpha, C.gold, 0.75)
    -- 冰蓝菱形时间宝石
    K.Gem(vg, tagX + 14 * k, tagY + tagH * 0.5, 4 * k, C.freeze, alpha)
    -- 名字文字 (规范金色 #E8C070)
    K.Text(vg, curLine.speaker, tagX + 26 * k, tagY + tagH * 0.5, 14 * k, C.gold, NVG_ALIGN_LEFT, alpha, 'serif', 1.2)

    -- ================================================================
    -- 4. 对话正文：象牙白 #F6F0E2 逐字打字机渲染 (UTF-8 字符安全截取)
    -- ================================================================
    local displayedText = utf8Sub(curLine.text, state.charIndex)
    local textPadX = 32 * k
    local textPadY = 28 * k
    local textX = boxX + textPadX
    local textY = boxY + textPadY
    local textMaxW = boxW - textPadX * 2
    local fontSize = 16.5 * k
    local lineH = fontSize * 1.55

    local wrapped = K.Wrap(vg, displayedText, fontSize, 'sans', textMaxW)
    for i, lineStr in ipairs(wrapped) do
        K.Text(vg, lineStr, textX, textY + (i - 0.5) * lineH, fontSize, C.ivory, NVG_ALIGN_LEFT, alpha, 'sans', 1.2)
    end

    -- ================================================================
    -- 5. 继续提示符：金色菱形晶石指针
    -- ================================================================
    if state.fullyRevealed then
        local nowTime = (GetTime and GetTime():GetElapsedTime() or (time and time:GetElapsedTime() or 0))
        local pulse = 0.6 + 0.4 * math.sin(nowTime * 6)
        local curX = boxX + boxW - 32 * k
        local curY = boxY + boxH - 20 * k
        K.Diamond(vg, curX, curY, 4.5 * k, C.gold, alpha * pulse)
        K.Text(vg, "点击继续", curX - 8 * k, curY, 11 * k, C.gold, NVG_ALIGN_RIGHT, alpha * pulse, 'sans', 1.0)
    end
end

return M
