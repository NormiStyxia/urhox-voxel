-- Explicit -validate-test only. Sample consecutive frame starts (wall clock)
-- and CPU-side rendering events separately. Neither counter is a GPU timestamp.
local V = _G["V"]
local phase = "startup"
local samples = {}
local function bucket(name)
    local b = samples[name]
    if not b then
        b = {frames={}, render={}, first=nil}
        samples[name] = b
    end
    return b
end
local function summary(label, times)
    if #times == 0 then print("FrameAudit "..label.." no samples"); return end
    local slow33,slow50,peak,peakAt=0,0,0,0
    for i,ms in ipairs(times) do
        if ms>33 then slow33=slow33+1 end
        if ms>50 then slow50=slow50+1 end
        if ms>peak then peak,peakAt=ms,i end
    end
    table.sort(times)
    print(string.format("FrameAudit %s n=%d p95=%d p99=%d max=%d localFrame=%d over33=%d over50=%d",
        label,#times,times[math.ceil(#times*.95)],times[math.ceil(#times*.99)],peak,peakAt,slow33,slow50))
end
local previous, previousPhase, renderStart, renderBucket
local settled=0
local done=false
V.atFrame(1,function()
    SubscribeToEvent("BeginRendering",function()
        if done then return end
        renderBucket=bucket(phase)
        renderStart=Time:GetSystemTime()
    end)
    SubscribeToEvent("EndRendering",function()
        if done or not renderStart then return end
        local ms=Time:GetSystemTime()-renderStart
        if ms>=0 then table.insert(renderBucket.render,ms) end
        renderStart=nil
    end)
    SubscribeToEvent("BeginFrame",function()
        if done then return end
        local now=Time:GetSystemTime()
        if previous and now>=previous then table.insert(bucket(previousPhase).frames,now-previous) end
        local game=rawget(_G,"RUINS")
        if game and game.scene and game.scene.updateEnabled then
            settled=settled+1
            phase=settled<=60 and "settling" or "standing"
        end
        previous,previousPhase=now,phase
        if settled==361 then
            done=true
            for _,name in ipairs({"startup","settling","standing"}) do
                local b=bucket(name)
                summary(name..".frame",b.frames)
                summary(name..".renderCPUWall",b.render)
            end
            V.assert(game.nomiCtl~=nil and not game.startup.loading.IsActive(),"playable scene after startup")
            V.finish()
        end
    end)
end)
