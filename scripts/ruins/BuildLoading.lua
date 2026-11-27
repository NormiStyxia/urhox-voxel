-- BuildLoading.lua — 探索过场界面（原神风大画幅留空 × 纯正二头身双人 × 像素灵蝶加载轨）
-- 1. 左侧：复用 M 键世界地图 3D 浮岛（WorldMapModel 真实体素投影，大气展开撑起大画幅）
-- 2. 右侧：严格对齐 2D 原案三视图的二头身诺米与龙娘（等高、纯正 1:1 大头二头身比例）
-- 3. 中央偏下：横向长星轨 + 翩翩扇翅的像素红白灵蝶 + 跟随百分比（代替传统进度条）
-- 4. 修复文字跳动：手账诗句在 Start 时只锁定一次，坐标基准严格锁定，零抖动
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
        title = "正 在 前 往  ·  苍 翠 神 木",
        sub = "EN ROUTE TO THE SACRED TREE",
        yaw = 0.0,
        pitch = 0.46,
        quotes = {
            "“ 巨木遮云，山脚客栈檐下的灯火总在黄昏准时亮起…… ”",
            "“ 栈道在枝杈间攀援，古老的云雀在客栈檐角收起翅膀。 ”",
        },
    },
    home = {
        title = "正 在 前 往  ·  家 园 小 岛",
        sub = "EN ROUTE TO HOME ISLAND",
        yaw = -2.094,
        pitch = 0.50,
        quotes = {
            "“ 回溯的水痕还没干透，残柱底下不知谁留了一炉锻造的余温。 ”",
            "“ 断柱立在无风的水边，浮岛倒影里浮动着褪色的晴天。 ”",
        },
    },
    ruins = {
        title = "正 在 前 往  ·  时 之 遗 迹",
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

    Draw.Begin(vg, true)

    -- 1. 全屏沉静黑墨色留空底（大面积呼吸留白）
    local C_BG = {14, 20, 24, 255}
    Draw.Rect(vg, 0, 0, W, H, C_BG)

    -- 2. 四角极简电影画幅准星刻度线
    local C_TICK = {34, 48, 56}
    local tickMarginX, tickMarginY = 32, 24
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

    -- 3. 顶部标题与副标（在上方约 20% 高度，固定基准，绝无跳动）
    local titleY = math.floor(H * 0.20 + 0.5)
    local C_TITLE = {242, 228, 196}
    local C_SUB = {122, 142, 150}
    Draw.Text(vg, reg.title, midX, titleY, 20, C_TITLE, NVG_ALIGN_CENTER)
    Draw.Text(vg, reg.sub, midX, titleY + 26, 8, C_SUB, NVG_ALIGN_CENTER)

    -- 4. 核心微场景水平基线（在 56% 高度）
    local groundY = math.floor(H * 0.56 + 0.5)

    -- 5. 左侧：复用 M 键世界地图 3D 像素小岛（大幅放大，按红框尺度撑起 500~560px 宽）
    if not mapView then
        mapView = Model.New()
    end
    mapView.yaw = reg.yaw
    mapView.pitch = reg.pitch

    Model.Update(mapView, 140, 100, 1, targetRegion)

    local ax, ay = Model.Anchor(mapView, targetRegion)
    -- 大尺度缩放：4.2 倍放大，填满用户画的大红框
    local islandScale = math.max(2.8, math.min(4.6, (W * 0.38) / 100))
    local islandFloatY = math.floor(math.sin(clock * 1.8) * 2.0 + 0.5)
    local islandCenterX = midX - math.floor(W * 0.22)
    local islandCenterY = groundY - math.floor(110 * (islandScale / 3.0)) + islandFloatY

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

    -- 6. 右侧：基于官方原案三视图的纯正二头身像素小人（诺米 + 龙娘，高约 190~195px）
    local breathSuffix = (math.floor(clock * 1.6) % 2 == 1) and "_b.png" or ".png"
    local nomiPath = "ui/loading/actors/nomi_canon" .. breathSuffix
    local longnuPath = "ui/loading/actors/longnu_canon" .. breathSuffix

    local actorScale = 1.38
    local nomiW = math.floor(83 * actorScale + 0.5)
    local nomiH = math.floor(138 * actorScale + 0.5)
    local longnuW = math.floor(61 * actorScale + 0.5)
    local longnuH = math.floor(142 * actorScale + 0.5)

    local actorsBaseX = midX + math.floor(W * 0.10)
    local nomiX = actorsBaseX
    local nomiY = groundY - nomiH

    local longnuX = nomiX + nomiW + 20
    local longnuY = groundY - longnuH

    Draw.ImagePixels(vg, nomiPath, nomiX, nomiY, 0, 0, nomiW, nomiH)
    Draw.ImagePixels(vg, longnuPath, longnuX, longnuY, 0, 0, longnuW, longnuH)

    -- 7. 中间偏下：横向长星轨加载条 + 像素灵蝶 + 跟随百分比（代替传统进度条）
    local trackY = groundY + 48
    local trackW = math.floor(math.min(820, W * 0.76))
    local trackLeft = midX - math.floor(trackW * 0.5)
    local trackRight = trackLeft + trackW

    -- 两端菱形星辰刻度
    local C_GOLD = {232, 186, 78}
    local C_TRACK_OFF = {38, 50, 60}
    local C_GLOW = {255, 230, 130}

    -- 绘制轨道虚线小段
    local stepX = 14
    for x = trackLeft, trackRight - 8, stepX do
        local frac = (x - trackLeft) / math.max(1, trackW - 8)
        if frac <= displayProgress then
            -- 已激活点亮段
            Draw.Rect(vg, x, trackY - 1, 6, 2, C_GOLD)
        else
            -- 未激活暗星轨
            Draw.Rect(vg, x, trackY - 1, 5, 2, C_TRACK_OFF, 0.7)
        end
    end

    -- 轨道两端小菱形端点
    local function drawDiamond(dx, dy, r, col, alpha)
        for yy = -r, r do
            local wSpan = r - math.abs(yy)
            if wSpan >= 0 then
                Draw.Rect(vg, dx - wSpan, dy + yy, wSpan * 2 + 1, 1, col, alpha)
            end
        end
    end
    drawDiamond(trackLeft - 10, trackY, 3, C_GOLD, 0.9)
    drawDiamond(trackRight + 10, trackY, 3, C_SUB, 0.7)

    -- 像素灵蝶：随进度飞舞，带 3 帧扇翅动画与轻柔上下波浪飞行动画
    local bfFrame = math.floor(clock * 6.0) % 3
    local bfPath = "ui/loading/actors/butterfly_" .. bfFrame .. ".png"
    local bfW, bfH = 36, 30
    local bfX = math.floor(trackLeft + (trackW - bfW) * displayProgress + 0.5)
    local bfWaveY = math.floor(math.sin(clock * 5.0) * 3.0 + 0.5)
    local bfY = trackY - bfH - 4 + bfWaveY

    Draw.ImagePixels(vg, bfPath, bfX, bfY, 0, 0, bfW, bfH)

    -- 灵蝶飞过的尾随金色星粉
    for i = 1, 3 do
        local sparkX = bfX - i * 10
        local sparkY = trackY - 8 + (i % 2 == 0 and 2 or -2)
        if sparkX >= trackLeft then
            Draw.Rect(vg, sparkX, sparkY, 2, 2, C_GLOW, 0.6 / i)
        end
    end

    -- 跟随灵蝶的百分比显示
    local pctValue = math.min(100, math.floor(displayProgress * 100 + 0.5))
    local pctStr = string.format("%d%%", pctValue)
    Draw.Text(vg, pctStr, bfX + math.floor(bfW * 0.5), bfY - 10, 10, C_TITLE, NVG_ALIGN_CENTER)

    -- 8. 底部意境手账碎碎念（固定在 76% 高度，严格锁死同一句话，绝不跳动！）
    local quoteY = math.floor(H * 0.76 + 0.5)
    local C_QUOTE = {182, 198, 204}
    local quoteToDisplay = isError and "“ 启程受阻，时空紊流尚未平息…… ”" or activeQuote
    Draw.Text(vg, quoteToDisplay, midX, quoteY, 12, C_QUOTE, NVG_ALIGN_CENTER)

    -- 9. 底部阶段状态提示（固定在 81% 高度，基准绝对固定）
    local C_STATUS = {100, 120, 130}
    local statusText = isError and (currentMessage or "生成失败") or currentMessage
    Draw.Text(vg, statusText, midX, quoteY + 24, 6, C_STATUS, NVG_ALIGN_CENTER)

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
    activeQuote = "" -- 重置，以便选定本次过场的诗句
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
    -- 仅当目标岛屿真正变化时才做感知，绝不重刷名言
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
