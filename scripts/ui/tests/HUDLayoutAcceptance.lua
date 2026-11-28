-- 独立 HUDLayout 入口的渲染断言（-validate-test=ui/tests/HUDLayoutAcceptance.lua，需离屏渲染）。
-- 针对 ui.LevelHUD 的矢量布局：任务全文保留、任务卡/状态区/时钟均在安全区内且互不重叠。
-- DPR 通过 graphics 代理模拟，覆盖缩放与缓存路径，但不等于高 DPI 真机验收。
local V=_G['V']
local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Touch=require('ui.TouchInput')
local HUD=require('ruins.RuinsHUD')
local oldGraphics,oldSafeArea=graphics,UI.GetSafeAreaInsets
local oldTouch=Touch.IsEnabled()
local dpr=oldGraphics:GetDPR()
local safe=false
local caseIndex,stable,verified=0,0,0
local function Flat(t) return (HUD.MobileText(t):gsub('[\r\n]','')) end
local function Join(lines) return lines and table.concat(lines) or '' end
local function Check()
    if caseIndex==0 then return end
    local c=_G['HUD_LAYOUT'].cases[caseIndex]
    local L=HUD.Layout()
    local key='用例'..caseIndex..' DPR='..dpr..' 安全区='..tostring(safe)..' 触控='..tostring(Touch.IsEnabled())
    local title,sub=Join(L.questTitle),Join(L.questSub)
    if c[1]=='' and c[2]=='' then
        if L.questTitle~=nil then return end
    elseif title~=Flat(c[1]) or sub~=Flat(c[2]) then return end -- 字体未就绪时下帧再试
    stable=stable+1
    if stable~=2 then return end
    local w,h,s=Draw.Metrics()
    V.assert(title==Flat(c[1]) and sub==Flat(c[2]),key..' 标题与正文全文保留')
    V.assert((L.questBottom or 0)<=h-s.bottom+.01,key..' 任务卡高度位于安全区内')
    V.assert((L.questRight or 0)<=w-s.right+.01,key..' 任务卡宽度位于安全区内')
    V.assert((L.statusRight or 0)<(L.clockLeft or w),key..' 时钟避开状态区')
    V.assert((L.clockLeft or w)>=s.left,key..' 时钟位于安全区内')
    verified=verified+1
end
local function Mode(ratio,insets,touch)
    dpr=ratio;safe=insets
    graphics=setmetatable({GetDPR=function() return dpr end},{__index=function(_,key)
        local value=oldGraphics[key]
        if type(value)=='function' then return function(_,...) return value(oldGraphics,...) end end
        return value
    end})
    UI.SetScale(UI.Scale.DEFAULT)
    UI.GetSafeAreaInsets=function()
        if not safe then return oldSafeArea() end
        local factor=dpr*Draw.Zoom()/UI.GetScale()
        return {left=12*factor,right=22*factor,top=10*factor,bottom=12*factor}
    end
    if Touch.IsEnabled()~=touch then Touch.Toggle() end
end
local node=Node()
local receiver=node:CreateScriptObject('LuaScriptObject')
receiver:SubscribeToEvent('EndFrame',function() Check() end)
local frame=6
for _,mode in ipairs({{1,false,false},{2,true,false},{2,true,true}}) do
    local ratio,insets,touch=mode[1],mode[2],mode[3]
    V.atFrame(frame,function() Mode(ratio,insets,touch) end)
    for i=1,7 do
        local index=i
        V.atFrame(frame+1,function() caseIndex=index;stable=0;_G['HUD_LAYOUT'].Show(index) end)
        frame=frame+6
    end
end
V.atFrame(frame+2,function()
    V.assert(verified==21,'七组全文用例均通过DPR1、DPR2与触控安全区验证 ('..verified..'/21)')
    receiver:UnsubscribeFromAllEvents();node:Remove()
    graphics=oldGraphics;UI.GetSafeAreaInsets=oldSafeArea;UI.SetScale(UI.Scale.DEFAULT)
    if Touch.IsEnabled()~=oldTouch then Touch.Toggle() end
    V.finish()
end)
