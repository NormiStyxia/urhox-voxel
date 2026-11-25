-- Opt-in diagnostics: no event owner, timers, buffers or formatting while disabled.
local M = {enabled=false, interval=5, quality='high'}
local probes = {}
---@type Node?
local node
---@type LuaScriptObject?
local receiver
---@type string[]?
local recent
---@type table<number, integer>?
local histogram
local head,count = 0,0
local wallLast
local aggregateElapsed,snapshotElapsed = 0,0
local frameCount,framePeak,slowFrames = 0,0,0
local frameSum,batchSum,primitiveSum,renderSamples = 0,0,0,0
local sequence = 0
local sampleStats = {}
local snapshot = {
    fps=0, frameMs=0, p95=0, peak=0, slowFrames=0, heapMB=0,
    batches=0, primitives=0, topText='none',
    coverageText='inclusive; hotspots overlap (not additive)',
}
local CAPACITY,BINS = 200,5000

local function ResetMetrics()
    recent,histogram = {},{}
    for i=1,BINS do histogram[i]=0 end
    head,count=0,0
    wallLast=nil
    aggregateElapsed,snapshotElapsed=0,0
    frameCount,framePeak,slowFrames=0,0,0
    frameSum,batchSum,primitiveSum,renderSamples=0,0,0,0
    sequence=0
    sampleStats={}
    snapshot={
        fps=0, frameMs=0, p95=0, peak=0, slowFrames=0, heapMB=0,
        batches=0, primitives=0, topText='none',
        coverageText='inclusive; hotspots overlap (not additive)',
    }
end

local function Write(level,tag,fmt,...)
    if not M.enabled then return end
    local ok,message = pcall(string.format,tostring(fmt),...)
    if not ok then message=tostring(fmt) end
    local line='['..level..':'..tostring(tag)..'] '..message
    head=head%CAPACITY+1; recent[head]=line; count=math.min(CAPACITY,count+1)
    print(line)
end
function M.Log(tag,fmt,...) if M.enabled then Write('debug',tag,fmt,...) end end
function M.Warn(tag,fmt,...) if M.enabled then Write('warn',tag,fmt,...) end end
function M.RegisterProbe(name,fn) probes[name]=fn end
function M.GetRecent(n)
    local result={}
    if not recent then return result end
    local take=math.min(count,math.max(0,math.floor(n or count)))
    for i=take-1,0,-1 do result[#result+1]=recent[(head-i-1)%CAPACITY+1] end
    return result
end

-- Timed samples are opt-in and use one independent token per call site.
function M.BeginSample(name)
    if not M.enabled then return nil end
    return {name=tostring(name),at=Time and Time.GetSystemTime and Time:GetSystemTime() or os.clock()*1000}
end
function M.RecordSample(name,elapsedMs)
    if not M.enabled or type(elapsedMs)~='number' or elapsedMs<0 or elapsedMs~=elapsedMs then return end
    local key=tostring(name)
    local item=sampleStats[key]
    if not item then item={total=0,calls=0};sampleStats[key]=item end
    item.total=item.total+elapsedMs
    item.calls=item.calls+1
end
function M.EndSample(token)
    if not M.enabled or not token then return end
    local at=token.at
    local now=Time and Time.GetSystemTime and Time:GetSystemTime() or os.clock()*1000
    M.RecordSample(token.name,math.max(0,now-at))
end

local function ActiveFrame()
    if input then
        if input.focus==false or input.minimized==true then return false end
    end
    return true
end
local function P95()
    if frameCount<=0 then return 0 end
    local threshold=math.max(1,math.ceil(frameCount*.95))
    local total=0
    for i=1,BINS do
        total=total+histogram[i]
        if total>=threshold then return i end
    end
    return BINS
end
local function ShortName(name)
    if #name<=22 then return name end
    return string.sub(name,1,21)..'~'
end
local function RefreshSnapshot()
    local elapsed=math.max(.001,aggregateElapsed)
    local topName,topMs
    local entries={}
    for name,item in pairs(sampleStats) do
        entries[#entries+1]={name=name,total=item.total}
    end
    table.sort(entries,function(a,b) return a.total>b.total end)
    if entries[1] then topName,topMs=entries[1].name,entries[1].total end
    snapshot.fps=frameCount/elapsed
    snapshot.frameMs=frameSum/math.max(1,frameCount)
    snapshot.p95=P95()
    snapshot.peak=framePeak
    snapshot.slowFrames=slowFrames
    snapshot.heapMB=collectgarbage('count')/1024
    snapshot.batches=batchSum/math.max(1,renderSamples)
    snapshot.primitives=primitiveSum/math.max(1,renderSamples)
    snapshot.topText=topName and string.format('%s %.1fms',ShortName(topName),topMs) or 'none'
    snapshot.coverageText='inclusive; hotspots overlap (not additive)'
    sampleStats={}
    snapshotElapsed=0
end
function M.GetPerformance() return snapshot end

local function EndFrame()
    if not M.enabled then return end
    local batches,primitives=0,0
    if renderer and renderer.GetNumBatches then
        local ok,value=pcall(renderer.GetNumBatches,renderer)
        if ok and type(value)=='number' then batches=value end
    end
    if renderer and renderer.GetNumPrimitives then
        local ok,value=pcall(renderer.GetNumPrimitives,renderer)
        if ok and type(value)=='number' then primitives=value end
    end
    batchSum,primitiveSum,renderSamples=batchSum+batches,primitiveSum+primitives,renderSamples+1
end

local function Summary()
    RefreshSnapshot()
    sequence=sequence+1
    M.Log('Perf','seq=%d fps=%.1f frame=%.1fms p95=%.0fms peak=%.0fms slow=%d heap=%.1fMB batches=%.0f primitives=%.0f top=%s coverage=%s quality=%s',
        sequence,snapshot.fps,snapshot.frameMs,snapshot.p95,snapshot.peak,snapshot.slowFrames,
        snapshot.heapMB,snapshot.batches,snapshot.primitives,snapshot.topText,snapshot.coverageText,M.quality)
    for name,fn in pairs(probes) do
        local ok,value=pcall(fn)
        if ok then
            if type(value)=='table' then
                local parts={}
                for key,item in pairs(value) do parts[#parts+1]=tostring(key)..'='..tostring(item) end
                table.sort(parts); value=table.concat(parts,' ')
            end
            M.Log(name,'%s',tostring(value))
        else M.Warn(name,'probe failed: %s',tostring(value)) end
    end
    aggregateElapsed=0
    frameCount,framePeak,slowFrames=0,0,0
    frameSum,batchSum,primitiveSum,renderSamples=0,0,0,0
    for i=1,BINS do histogram[i]=0 end
end

local function Update()
    if not M.enabled then return end
    local now=Time and Time.GetSystemTime and Time:GetSystemTime() or os.clock()*1000
    if not ActiveFrame() then
        wallLast=now
        return
    end
    if not wallLast then wallLast=now; return end
    local frameMs=now-wallLast
    wallLast=now
    if frameMs<=0 then return end
    local dt=frameMs/1000
    frameCount=frameCount+1
    frameSum=frameSum+frameMs
    framePeak=math.max(framePeak,frameMs)
    if frameMs>=33.333 then slowFrames=slowFrames+1 end
    local bin=math.min(BINS,math.max(1,math.ceil(frameMs)))
    histogram[bin]=histogram[bin]+1
    aggregateElapsed=aggregateElapsed+dt
    snapshotElapsed=snapshotElapsed+dt
    EndFrame()
    if snapshotElapsed>=1 then RefreshSnapshot() end
    if aggregateElapsed>=M.interval then Summary() end
end

local function Disable()
    if receiver then receiver:UnsubscribeFromAllEvents() end
    if node then node:Remove() end
    receiver,node=nil,nil
    M.enabled=false
    recent,histogram=nil,nil
    wallLast=nil
    aggregateElapsed,snapshotElapsed=0,0
    frameCount,framePeak,slowFrames=0,0,0
    frameSum,batchSum,primitiveSum,renderSamples=0,0,0,0
    sampleStats={}
end
function M.SetEnabled(on)
    on=on==true
    if on==M.enabled then return end
    if not on then Disable(); return end
    M.enabled=true
    ResetMetrics()
    -- This receiver is local to diagnostics and never replaces a global Update handler.
    node=Node(); receiver=node:CreateScriptObject('LuaScriptObject')
    receiver:SubscribeToEvent('Update',Update)
    M.Log('DebugLog','enabled; summary every %ds',M.interval)
end
function M.Stop()
    if M.enabled or receiver or node then Disable() else ResetMetrics() end
end
return M
