-- 楼梯体验的唯一入口：每个区域报出「脚下真实踏面高度」，控制器据此把模型
-- 沉到看得见的台面上，而碰撞走一条看不见的斜坡，胶囊不再逐级弹跳。
-- 遗迹大阶梯最早这么做，家园外梯与神木旋梯现在共用同一套契约。
--
-- 约定：provider(x, z, y) 返回 treadY, maxSink 或 nil。
--   x,z,y   — 胶囊脚底（世界坐标），多层堆叠的旋梯靠 y 分辨自己在哪一层；
--   treadY — 该点可见踏面顶面（世界 Y），不在自家楼梯范围就返回 nil；
--   maxSink — 允许的最大下沉量，默认 0.45 m，遗迹沿用自己的一级高 0.25 m。
local M = {}
M.DEFAULT_SINK = 0.45
local providers = {}

---@param name string
---@param fn fun(x:number,z:number,y:number):number?,number?
function M.Register(name, fn)
    providers[name] = fn
end

---@param name string
function M.Unregister(name)
    providers[name] = nil
end

-- 返回（踏面Y, 最大下沉）。同一坐标只有一张地图命中，顺序不影响结果。
---@param x number
---@param z number
---@param y number
---@return number? treadY, number maxSink
function M.TreadAt(x, z, y)
    for _, fn in pairs(providers) do
        local tread, limit = fn(x, z, y)
        if tread then return tread, limit or M.DEFAULT_SINK end
    end
    return nil, M.DEFAULT_SINK
end

return M
