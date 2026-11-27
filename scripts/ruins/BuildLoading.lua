-- BuildLoading.lua — 探索过场界面（原神风大画幅留空 × 严格对齐原案三视图像素小人）
-- 左侧：复用 M 键世界地图 3D 像素孤岛（WorldMapModel 真实体素投影，大气尺度展开）
-- 右侧：100% 严格对齐官方三视图的诺米（长款破边藏青风衣+黄领巾）与龙娘（红花黑斗篷+赤足脚环+红花尾）
-- 中央：金色微缩点阵航线（随加载进度逐块点亮）
-- 边缘：电影画幅四角标尺、典雅米金地名标题与意境手账碎碎念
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

-- 地点配置与意境碎碎念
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

    -- 平滑推进进度显示
    displayProgress = displayProgress + (progressValue - displayProgress) * 0.15

    -- 获取屏幕逻辑分辨率与像素对齐参数
    local dpr = graphics:GetDPR()
    local z = Draw.Zoom()
    local W = graphics:GetWidth() / dpr / z
    local H = graphics:GetHeight() / dpr / z

    Draw.Begin(vg, true)

    -- 1. 全屏沉静黑墨色留空底（极度护眼、原神感大留空）
    local C_BG = {14, 20, 24, 255}
    Draw.Rect(vg, 0, 0, W, H, C_BG)

    -- 2. 四角极简电影画幅准星刻度线
    local C_TICK = {34, 48, 56}
    local tickMarginX, tickMarginY = 32, 24
    local tickLen = 22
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

    -- 3. 顶部标题与副标（在上方约 24% 高度，舒展清晰）
    local titleY = math.floor(H * 0.24 + 0.5)
    local C_TITLE = {242, 228, 196}
    local C_SUB = {122, 142, 150}
    Draw.Text(vg, reg.title, midX, titleY, 20, C_TITLE, NVG_ALIGN_CENTER)
    Draw.Text(vg, reg.sub, midX, titleY + 24, 8, C_SUB, NVG_ALIGN_CENTER)

    -- 4. 核心微场景水平基线（在 58% 高度）
    local groundY = math.floor(H * 0.58 + 0.5)

    -- 5. 左侧：复用 M 键世界地图 3D 像素小岛（放大 2.2 倍，细节清晰舒展）
    if not mapView then
        mapView = Model.New()
    end
    mapView.yaw = reg.yaw
    mapView.pitch = reg.pitch

    Model.Update(mapView, 140, 100, 1, targetRegion)

    local ax, ay = Model.Anchor(mapView, targetRegion)
    local islandScale = 2.2
    local islandFloatY = math.floor(math.sin(clock * 1.8) * 2.0 + 0.5)
    local islandCenterX = midX - 190
    local islandCenterY = groundY - 60 + islandFloatY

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

    -- 6. 右侧：基于官方三视图的二头身诺米与龙娘（2-head-tall 纯正高精像素人设）
    -- 呼吸轻微微动：每 1.2 秒轻微浮动 1 像素
    local breathSuffix = (math.floor(clock * 1.6) % 2 == 1) and "_b.png" or ".png"
    local nomiPath = "ui/loading/actors/nomi_canon" .. breathSuffix
    local longnuPath = "ui/loading/actors/longnu_canon" .. breathSuffix

    -- 诺米（二头身）：宽 83，高 138，脚底锚点对齐 groundY
    local nomiW, nomiH = 83, 138
    local nomiX = midX + 70
    local nomiY = groundY - nomiH
    Draw.ImagePixels(vg, nomiPath, nomiX, nomiY, 0, 0, nomiW, nomiH)

    -- 龙娘（二头身）：宽 61，高 142，脚底赤足对齐 groundY
    local longnuW, longnuH = 61, 142
    local longnuX = nomiX + nomiW + 18
    local longnuY = groundY - longnuH
    Draw.ImagePixels(vg, longnuPath, longnuX, longnuY, 0, 0, longnuW, longnuH)

    -- 7. 中央：金色微缩点阵航线（从小岛延伸到诺米身旁）
    local trailStartX = midX - 60
    local trailEndX = nomiX - 16
    local stepX = 16
    local dotCount = math.max(1, math.floor((trailEndX - trailStartX) / stepX))

    local C_TRAIL_OFF = {42, 54, 62}
    local C_TRAIL_ON = {232, 186, 78}
    local C_TRAIL_GLOW = {255, 234, 140}

    for i = 0, dotCount do
        local dotX = trailStartX + i * stepX
        local frac = (dotCount > 0) and (i / dotCount) or 0
        local isActive = frac <= displayProgress

        if isActive then
            Draw.Rect(vg, dotX, groundY - 2, 6, 2, C_TRAIL_ON)
            if math.abs(frac - displayProgress) < 0.15 then
                Draw.Rect(vg, dotX - 1, groundY - 3, 8, 4, C_TRAIL_GLOW, 0.4)
            end
        else
            Draw.Rect(vg, dotX, groundY - 2, 5, 2, C_TRAIL_OFF, 0.7)
        end
    end

    -- 小人与小岛脚下的水平地表基准细线
    local C_DATUM = {28, 40, 48}
    Draw.Rect(vg, midX - 250, groundY + 1, 510, 1, C_DATUM, 0.5)

    -- 8. 底部意境手账碎碎念（在 74% 高度，字号 12，优雅耐看）
    local quoteY = math.floor(H * 0.74 + 0.5)
    local C_QUOTE = {182, 198, 204}
    local quoteToDisplay = isError and "“ 启程受阻，时空紊流尚未平息…… ”" or activeQuote
    Draw.Text(vg, quoteToDisplay, midX, quoteY, 12, C_QUOTE, NVG_ALIGN_CENTER)

    -- 9. 底部阶段状态提示（在 79% 高度）
    local C_STATUS = {100, 120, 130}
    local statusText = isError and (currentMessage or "生成失败") or currentMessage
    Draw.Text(vg, statusText, midX, quoteY + 22, 6, C_STATUS, NVG_ALIGN_CENTER)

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

---设置当前目标地点（支持从外部或者传送时直接指定）
---@param region string "tree" | "home" | "ruins"
function M.SetRegion(region)
    targetRegion = detectRegion(region)
    local reg = REGION_INFO[targetRegion] or REGION_INFO.ruins
    local quotes = reg.quotes or {"“ 旅途漫漫，脚步未停…… ”"}
    activeQuote = quotes[math.random(1, #quotes)]
end

---启动过场界面
---@param region? string 可选目标区域
function M.Start(region)
    if root then M.Stop() end
    progressValue = 0.0
    displayProgress = 0.0
    isError = false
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

---更新加载进度与阶段描述
---@param stage string
---@param progress number
---@param message? string
function M.Set(stage, progress, message)
    currentStage = stage or currentStage
    currentMessage = message or stage or currentMessage
    progressValue = math.max(progressValue, math.max(0, math.min(1, progress)))
    if message and not isError then
        if message:find("神木") then M.SetRegion("tree")
        elseif message:find("家园") then M.SetRegion("home")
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
    UI.Shutdown()
end

---是否正在显示
---@return boolean
function M.IsActive()
    return root ~= nil
end

return M
