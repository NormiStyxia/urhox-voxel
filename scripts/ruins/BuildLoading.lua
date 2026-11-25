local UI = require("urhox-libs/UI")

local M = {}
---@type Panel|nil
local root
---@type Label|nil
local title
---@type Label|nil
local detail
---@type ProgressBar|nil
local bar
---@type Label|nil
local percent
local progressValue = 0.0

function M.Start()
    if root then M.Stop() end
    progressValue = 0.0
    UI.Init({ theme = "default-dark", scale = UI.Scale.DEFAULT })
    title = UI.Label {
        text = "正在生成时之遗迹",
        fontSize = 26,
        fontWeight = "bold",
        fontColor = { 245, 228, 200, 255 },
        textAlign = "center",
    }
    detail = UI.Label {
        text = "准备地形…",
        fontSize = 16,
        fontColor = { 190, 200, 204, 255 },
        textAlign = "center",
    }
    percent = UI.Label {
        text = "0%", fontSize = 18,
        fontColor = { 245, 228, 200, 255 }, textAlign = "center",
    }
    bar = UI.ProgressBar {
        width = "100%",
        value = 0,
        max = 1,
        height = 12,
        borderRadius = 6,
        fillGradient = {
            direction = "to-right",
            from = { 220, 170, 84, 255 },
            to = { 255, 224, 140, 255 },
        },
        trackBgColor = { 28, 38, 42, 230 },
    }
    root = UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = { 13, 20, 23, 255 },
        pointerEvents = "none",
        justifyContent = "center",
        alignItems = "center",
        children = {
            UI.Panel {
                width = 420,
                maxWidth = "82%",
                padding = 28,
                gap = 14,
                backgroundColor = { 31, 43, 46, 245 },
                borderColor = { 133, 109, 68, 255 },
                borderWidth = 2,
                borderRadius = 10,
                children = { title, detail, percent, bar },
            },
        },
    }
    UI.SetRoot(root, true)
end

---@param stage string
---@param progress number
---@param message? string
function M.Set(stage, progress, message)
    progressValue = math.max(progressValue, math.max(0, math.min(1, progress)))
    if detail then detail:SetText(message or stage or "生成中…") end
    if bar then bar:SetValue(progressValue) end
    if percent then percent:SetText(string.format("%d%%", math.floor(progressValue * 100))) end
end

function M.Error(message)
    if title then title:SetText("场景生成失败") end
    if detail then detail:SetText(message or "请重新打开预览") end
end

function M.Stop()
    if not root then return end -- Never shut down the HUD after loading has relinquished ownership.
    root, title, detail, bar, percent = nil, nil, nil, nil, nil
    UI.Shutdown()
end

function M.IsActive()
    return root ~= nil
end

return M
