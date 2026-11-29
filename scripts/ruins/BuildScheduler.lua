-- 启动专用协作调度；普通同步建造和家园协程不会被检查点打断。
local M = {}
---@class RuinsBuildJob
---@field thread thread
---@field deadline number
---@field budget number
---@field done boolean
---@field cancelled boolean
---@field error string|nil
---@field frames integer
---@field maxSlice number
---@field checkLimit integer
---@field checks integer
---@type RuinsBuildJob|nil
local active

function M.Checkpoint(force)
    if not active or coroutine.running() ~= active.thread then return end
    active.checks = active.checks + 1
    -- 某些 Runtime 的 elapsedTime 只在换帧时刷新；次数上限保证仍会让出执行权。
    if force or active.checks >= active.checkLimit or Time:GetSystemTime() * .001 >= active.deadline then
        coroutine.yield()
    end
end

-- 离线截图/验证（CPU 软渲染每帧 60ms+）可传 -build-budget=秒 放大每帧建造时间片，避免按帧摊出十分钟加载。
local budgetOverride = nil
for _, a in ipairs(GetArguments and GetArguments() or {}) do
    local v = a:match("^%-build%-budget=([%d.]+)$")
    if v then budgetOverride = tonumber(v) end
end

---@param work fun()
---@param budget? number
---@param checkLimit? integer
---@return RuinsBuildJob
function M.New(work, budget, checkLimit)
    return { thread = coroutine.create(work), deadline = 0.0, budget = budgetOverride or budget or .008,
        done = false, cancelled = false, frames = 0, maxSlice = 0.0, checks = 0, checkLimit = checkLimit or 64 }
end

---@param job RuinsBuildJob
function M.Step(job)
    if job.done or job.cancelled or job.error then return end
    local started = Time:GetSystemTime() * .001
    job.deadline = started + job.budget
    job.checks = 0
    active = job
    local ok, err = coroutine.resume(job.thread)
    active = nil
    job.frames = job.frames + 1
    job.maxSlice = math.max(job.maxSlice, Time:GetSystemTime() * .001 - started)
    if not ok then
        job.error = debug.traceback(job.thread, tostring(err))
    else
        job.done = coroutine.status(job.thread) == 'dead'
    end
end

---@param job RuinsBuildJob
function M.Cancel(job)
    job.cancelled = true
    -- 不再恢复协程；释放其中持有的场景、Grid 和生成中的局部表。
    coroutine.close(job.thread)
end

return M
