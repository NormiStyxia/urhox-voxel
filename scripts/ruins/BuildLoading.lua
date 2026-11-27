-- BuildLoading.lua — 探索过场界面（原神风大画幅留空 × 纯净大色块二头身 × 统一像素网格）
-- 1. 小岛在右边：作为旅途目的地，大尺度 3D 浮岛展开，严格避让上方文字，绝不遮挡重叠
-- 2. 人物像素精度与地图 100% 对齐：同比例 islandScale 放大，大色块纯净黑描边，消除脏色与杂色
-- 3. 动态行进：灵蝶在前领路扇翅，头顶跟随百分比，二头身诺米与龙娘踏步跟随向右行进
-- 4. 标题文字逐字波浪弹跳：从左到右依次跳起，落回水平线带有向下的缓冲和回弹 (Overshoot)
-- 5. 适配 16:9 与 20:9 屏幕：上方纯净留白，电脑大屏字号清晰易读，名言诗句严格锁定零抖动
local UI = require("urhox-libs/UI")
local Draw = require("ui.PixelDraw")
local Model = require("ui.WorldMapModel")

local M = {}

---@type Panel|nil
local root
local progressValue = 0.0
local displayProgress = 0.0
local targetRegion = "ruins"
local currentStage = "prepare"
local currentMessage = "准备启程…"
local isError = false
local startTime = 0.0
local mapView
local islandPalette = {}

-- 地点配置与意境碎碎念（整场加载期间严格锁定同一句，绝不跳动）
local REGION_INFO = {
    tree = {
        title = "正在前往 · 苍翠神木",
        sub = "EN ROUTE TO THE SACRED TREE",
        yaw = 0.0,
        pitch = 0.46,
        quotes = {
            "“ 巨木遮云，山脚客栈檐下的灯火总在黄昏准时亮起…… ”",
            "“ 栈道在枝杈间攀援，古老的云雀在客栈檐角收起翅膀。 ”",
        },
    },
    home = {
        title = "正在前往 · 家园小岛",
        sub = "EN ROUTE TO HOME ISLAND",
        yaw = -2.094,
        pitch = 0.50,
        quotes = {
            "“ 回溯的水痕还没干透，残柱底下不知谁留了一炉锻造的余温。 ”",
            "“ 断柱立在无风的水边，浮岛倒影里浮动着褪色的晴天。 ”",
        },
    },
    ruins = {
        title = "正在前往 · 时之遗迹",
        sub = "EN ROUTE TO RUINS OF TIME",
        yaw = 2.094,
        pitch = 0.48,
        quotes = {
            "“ 风停在断裂的表盘上，这里的时间早已不再流向明天。 ”",
            "“ 时针已经锈蚀，但日晷深处依然跳动着不息的回音。 ”",
        },
    },
}

local activeQuote = ""

---拆分 UTF-8 字符串为单字符数组
local function splitUtf8(str)
    local chars = {}
    local i = 1
    local len = #str
    while i <= len do
        local b = str:byte(i)
        local charLen = 1
        if b >= 240 then charLen = 4
        elseif b >= 224 then charLen = 3
        elseif b >= 192 then charLen = 2 end
        chars[#chars + 1] = str:sub(i, i + charLen - 1)
        i = i + charLen
    end
    return chars
end

-- 自绘制 Loading Layer（全屏 NanoVG 像素级纯净绘制）
local LoadingLayer = UI.Panel:Extend("RuinsBuildLoadingLayer")

function LoadingLayer:Render(vg)
    local timer = GetTime()
    local clock = timer and timer:GetElapsedTime() or 0.0

    -- 平滑推进进度显示（0.0 ~ 1.0）
    displayProgress = displayProgress + (progressValue - displayProgress) * 0.12

    -- 获取屏幕逻辑分辨率与像素对齐参数
    local dpr = graphics:GetDPR()
    local z = Draw.Zoom()
    local W = graphics:GetWidth() / dpr / z
    local H = graphics:GetHeight() / dpr / z
    local aspect = W / math.max(1, H)
    local isWide = aspect > 1.90 -- 20:9 等宽屏判定

    Draw.Begin(vg, true)

    -- 1. 全屏沉静黑墨色留空底（大面积呼吸留白）
    local C_BG = {14, 20, 24, 255}
    Draw.Rect(vg, 0, 0, W, H, C_BG)

    -- 2. 四角极简电影画幅准星刻度线
    local C_TICK = {34, 48, 56}
    local tickMarginX = isWide and 40 or 28
    local tickMarginY = 22
    local tickLen = 24
    Draw.Rect(vg, tickMarginX, tickMarginY, tickLen, 1, C_TICK, 0.6)
    Draw.Rect(vg, tickMarginX, tickMarginY, 1, tickLen, C_TICK, 0.6)
    Draw.Rect(vg, W - tickMarginX - tickLen, tickMarginY, tickLen, 1, C_TICK, 0.6)
    Draw.Rect(vg, W - tickMarginX, tickMarginY, 1, tickLen, C_TICK, 0.6)
    Draw.Rect(vg, tickMarginX, H - tickMarginY, tickLen, 1, C_TICK, 0.6)
    Draw.Rect(vg, tickMarginX, H - tickMarginY - tickLen, 1, tickLen, C_TICK, 0.6)
    Draw.Rect(vg, W - tickMarginX - tickLen, H - tickMarginY, tickLen, 1, C_TICK, 0.6)
    Draw.Rect(vg, W - tickMarginX, H - tickMarginY - tickLen, 1, tickLen, C_TICK, 0.6)

    local reg = REGION_INFO[targetRegion] or REGION_INFO.ruins
    local midX = math.floor(W * 0.5 + 0.5)

    -- 3. 【响应式布局参数】：16:9 与 20:9 严格避让，杜绝重叠
    -- 顶部标题在 12%~14% 高度
    local titleBaseY = math.floor(H * (isWide and 0.12 or 0.14) + 0.5)
    -- 小岛与队伍基准线在 58%~62% 高度
    local groundY = math.floor(H * (isWide and 0.62 or 0.58) + 0.5)

    -- 小岛缩放尺度：与小人像素密度 100% 锁死！
    -- 控制在合适体量，顶部绝不冒进标题区域
    local islandScale = math.max(2.4, math.min(3.8, (H * 0.38) / 75))

    -- 小岛位置（右侧，与中线标题彻底错开）
    local islandRightMargin = math.floor(W * (isWide and 0.18 or 0.20))
    local islandCenterX = W - islandRightMargin
    local islandFloatY = math.floor(math.sin(clock * 1.8) * 2.0 + 0.5)
    local islandCenterY = groundY - math.floor(70 * (islandScale / 3.0)) + islandFloatY

    -- 4. 【右侧小岛渲染】：复用 M 键世界地图 3D 浮岛（只渲染目标岛屿）
    if not mapView then
        mapView = Model.New()
    end
    mapView.yaw = reg.yaw
    mapView.pitch = reg.pitch

    Model.Update(mapView, 140, 100, 1, targetRegion)

    local ax, ay = Model.Anchor(mapView, targetRegion)
    local islandDrawX = math.floor(islandCenterX - ax * islandScale + 0.5)
    local islandDrawY = math.floor(islandCenterY - ay * islandScale + 0.5)

    Draw.Save(vg)
    nvgTranslate(vg, islandDrawX, islandDrawY)
    nvgScale(vg, islandScale, islandScale)
    for colId, rects in pairs(mapView.groups) do
        local rgb = Model.colours[colId]
        if rgb then
            islandPalette[colId] = islandPalette[colId] or nvgRGBA(rgb[1], rgb[2], rgb[3], 255)
            nvgBeginPath(vg)
            for _, r in ipairs(rects) do
                nvgRect(vg, r[1], r[2], r[3], r[4])
            end
            nvgFillColor(vg, islandPalette[colId])
            nvgFill(vg)
        end
    end
    Draw.Restore(vg)

    -- 5. 【下方加载轨道】：长星轨横跨在小岛前方
    local trackY = groundY + 12
    local trackLeft = math.floor(W * (isWide and 0.12 or 0.14))
    local trackRight = islandCenterX - math.floor(110 * (islandScale / 3.0))
    local trackW = math.max(160, trackRight - trackLeft)

    local C_GOLD = {232, 186, 78}
    local C_TRACK_OFF = {38, 50, 60}
    local C_GLOW = {255, 230, 130}

    -- 轨道两端小菱形端点
    local function drawDiamond(dx, dy, r, col, alpha)
        for yy = -r, r do
            local wSpan = r - math.abs(yy)
            if wSpan >= 0 then
                Draw.Rect(vg, dx - wSpan, dy + yy, wSpan * 2 + 1, 1, col, alpha)
            end
        end
    end
    drawDiamond(trackLeft - 8, trackY, 3, C_GOLD, 0.9)
    drawDiamond(trackRight + 8, trackY, 3, {122, 142, 150}, 0.7)

    -- 轨道虚线小段
    local stepX = 14
    for x = trackLeft, trackRight - 8, stepX do
        local frac = (x - trackLeft) / math.max(1, trackW - 8)
        if frac <= displayProgress then
            Draw.Rect(vg, x, trackY - 1, 6, 2, C_GOLD)
        else
            Draw.Rect(vg, x, trackY - 1, 5, 2, C_TRACK_OFF, 0.7)
        end
    end

    -- 6. 【小人与灵蝶向右行进】：
    -- 灵蝶在前领跑，小人踏步跟随，全部面向右侧，像素网格与地图 100% 对齐（使用相同 islandScale）
    local leadX = math.floor(trackLeft + trackW * displayProgress + 0.5)

    -- 像素灵蝶（最前端领跑，带 3 帧扇翅动画 + 波浪微动）
    local bfFrame = math.floor(clock * 6.0) % 3
    local bfPath = "ui/loading/actors/butterfly_" .. bfFrame .. ".png"
    local bfW, bfH = 36, 30
    local bfX = leadX - 6
    local bfWaveY = math.floor(math.sin(clock * 5.0) * 3.0 + 0.5)
    local bfY = trackY - bfH - 16 + bfWaveY

    Draw.ImagePixels(vg, bfPath, bfX, bfY, 0, 0, bfW, bfH)

    -- 灵蝶身后跟随的金色星粉光尘
    for i = 1, 3 do
        local sparkX = bfX - i * 10
        local sparkY = trackY - 12 + (i % 2 == 0 and 2 or -2)
        if sparkX >= trackLeft then
            Draw.Rect(vg, sparkX, sparkY, 2, 2, C_GLOW, 0.6 / i)
        end
    end

    -- 灵蝶头顶跟随的加载百分比数字（大号清晰点阵）
    local pctValue = math.min(100, math.floor(displayProgress * 100 + 0.5))
    local pctStr = string.format("%d%%", pctValue)
    Draw.Text(vg, pctStr, bfX + math.floor(bfW * 0.5), bfY - 12, 12, C_GOLD, NVG_ALIGN_CENTER)

    -- 【纯净大色块二头身小人】：原生 1x 像素网格，按小岛同等 islandScale 放大，纹素密度绝对一致！
    local stepSuffix = (math.floor(clock * 4.8) % 2 == 1) and "_1.png" or "_0.png"
    local nomiGridPath = "ui/loading/actors/nomi_grid_clean" .. stepSuffix
    local longnuGridPath = "ui/loading/actors/longnu_grid_clean" .. stepSuffix

    -- 诺米（原生 27x38 像素网格）
    local nomiNativeW, nomiNativeH = 27, 38
    local nomiDispW = math.floor(nomiNativeW * islandScale + 0.5)
    local nomiDispH = math.floor(nomiNativeH * islandScale + 0.5)
    local nomiStepY = math.floor(math.sin(clock * 7.0) * 2.0 + 0.5)
    local nomiX = leadX - nomiDispW - 12
    local nomiY = trackY - nomiDispH + nomiStepY

    Draw.Save(vg)
    nvgTranslate(vg, nomiX, nomiY)
    nvgScale(vg, islandScale, islandScale)
    Draw.ImagePixels(vg, nomiGridPath, 0, 0, 0, 0, nomiNativeW, nomiNativeH)
    Draw.Restore(vg)

    -- 龙娘（原生 27x40 像素网格，等高并排，面向右侧走步）
    local longnuNativeW, longnuNativeH = 27, 40
    local longnuDispW = math.floor(longnuNativeW * islandScale + 0.5)
    local longnuDispH = math.floor(longnuNativeH * islandScale + 0.5)
    local longnuStepY = math.floor(math.sin(clock * 7.0 + 1.6) * 2.0 + 0.5)
    local longnuX = nomiX - longnuDispW - 14
    local longnuY = trackY - longnuDispH + longnuStepY

    Draw.Save(vg)
    nvgTranslate(vg, longnuX, longnuY)
    nvgScale(vg, islandScale, islandScale)
    Draw.ImagePixels(vg, longnuGridPath, 0, 0, 0, 0, longnuNativeW, longnuNativeH)
    Draw.Restore(vg)

    -- 7. 【顶部标题】：波浪按顺序逐字弹跳，落回水平线带有向下的缓冲和回弹 (Overshoot)
    -- 文字置于最高视觉层级，且与小岛在垂直空间上彻底隔离
    local C_TITLE = {242, 228, 196}
    local C_SUB = {122, 142, 150}
    local titleFontSize = isWide and 26 or 24

    local titleChars = splitUtf8(reg.title)
    local charWidths = {}
    local totalTitleW = 0
    local charGap = 6

    for i, ch in ipairs(titleChars) do
        local cw = Draw.TextWidth(vg, ch, titleFontSize) or 16
        charWidths[i] = cw
        totalTitleW = totalTitleW + cw + charGap
    end
    totalTitleW = totalTitleW - charGap

    local curCharX = midX - math.floor(totalTitleW * 0.5)
    local bouncePeriod = 2.4
    local jumpDuration = 0.52

    for i, ch in ipairs(titleChars) do
        local cw = charWidths[i]
        local charCenterX = curCharX + math.floor(cw * 0.5)
        
        -- 逐字波浪弹跳动画（带阻尼缓冲和回弹）
        local charDelay = (i - 1) * 0.08
        local charT = (clock - charDelay) % bouncePeriod
        local bounceY = 0

        if charT >= 0 and charT < jumpDuration then
            local p = charT / jumpDuration
            -- 阻尼振荡公式：向上弹起约 12px -> 穿过 0 轴落回基线 -> 向下沉 2.5px 缓冲 (overshoot) -> 回弹至 0 轴停稳
            bounceY = -math.sin(p * math.pi * 1.5) * math.exp(-p * 3.2) * 13.0
            if math.abs(bounceY) < 0.1 then bounceY = 0 end
        end

        Draw.Text(vg, ch, charCenterX, titleBaseY + math.floor(bounceY + 0.5), titleFontSize, C_TITLE, NVG_ALIGN_CENTER)
        curCharX = curCharX + cw + charGap
    end

    -- 英文副标题
    Draw.Text(vg, reg.sub, midX, titleBaseY + 30, 10, C_SUB, NVG_ALIGN_CENTER)

    -- 8. 【底部意境手账碎碎念】：字号放大到 18，在电脑大屏和手机上清晰醒目，严格锁定同一句绝不跳动
    local quoteY = math.floor(H * (isWide and 0.82 or 0.78) + 0.5)
    local C_QUOTE = {214, 226, 230}
    local quoteToDisplay = isError and "“ 启程受阻，时空紊流尚未平息…… ”" or activeQuote
    Draw.Text(vg, quoteToDisplay, midX, quoteY, 18, C_QUOTE, NVG_ALIGN_CENTER)

    -- 9. 底部阶段状态提示（基准绝对固定，绝无抖动）
    local C_STATUS = {130, 150, 158}
    local statusText = isError and (currentMessage or "生成失败") or currentMessage
    Draw.Text(vg, statusText, midX, quoteY + 28, 9, C_STATUS, NVG_ALIGN_CENTER)

    Draw.Finish(vg)
end

---根据区域 ID 或消息自动识别目标岛屿
---@param reg? string
local function detectRegion(reg)
    if reg == "tree" or reg == "home" or reg == "ruins" then
        return reg
    end
    if type(reg) == "string" then
        if reg:find("神木") or reg:find("tree") then return "tree" end
        if reg:find("家园") or reg:find("home") then return "home" end
    end
    return "ruins"
end

---设置当前目标地点（仅首次启动或目标真正变化时锁定诗句，绝对不乱跳）
---@param region string "tree" | "home" | "ruins"
function M.SetRegion(region)
    local newReg = detectRegion(region)
    if newReg ~= targetRegion or activeQuote == "" then
        targetRegion = newReg
        local reg = REGION_INFO[targetRegion] or REGION_INFO.ruins
        local quotes = reg.quotes or {"“ 旅途漫漫，脚步未停…… ”"}
        activeQuote = quotes[math.random(1, #quotes)]
    end
end

---启动过场界面
---@param region? string 可选目标区域
function M.Start(region)
    if root then M.Stop() end
    progressValue = 0.0
    displayProgress = 0.0
    isError = false
    activeQuote = ""
    startTime = GetTime() and GetTime():GetElapsedTime() or 0.0
    M.SetRegion(region or "ruins")

    UI.Init({ theme = "default-dark", scale = UI.Scale.DEFAULT })

    local layer = LoadingLayer {
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        pointerEvents = "none",
    }

    root = UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = { 14, 20, 24, 255 },
        pointerEvents = "none",
        children = { layer },
    }

    UI.SetRoot(root, true)
end

---更新加载进度与阶段描述（注意：绝不在这里重新随机诗句，杜绝跳动）
---@param stage string
---@param progress number
---@param message? string
function M.Set(stage, progress, message)
    currentStage = stage or currentStage
    currentMessage = message or stage or currentMessage
    progressValue = math.max(progressValue, math.max(0, math.min(1, progress)))
    if message and not isError then
        if message:find("神木") and targetRegion ~= "tree" then
            M.SetRegion("tree")
        elseif message:find("家园") and targetRegion ~= "home" then
            M.SetRegion("home")
        end
    end
end

---报告错误信息
---@param message string
function M.Error(message)
    isError = true
    currentMessage = message or "场景生成失败，请重新尝试"
end

---关闭并清理过场
function M.Stop()
    if not root then return end
    root = nil
    mapView = nil
    activeQuote = ""
    UI.Shutdown()
end

---是否正在显示
---@return boolean
function M.IsActive()
    return root ~= nil
end

return M
