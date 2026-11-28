-- Shares the HUD's UI.Panel/PixelDraw pipeline (logical dp, 2x nearest assets).
local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Settings=require('ruins.GameSettings')
local development=require('ruins.Development').enabled == true
local game,debugPage
local TouchInput=require('ui.TouchInput')
local BagPanel
local M={open=false}
---@type Widget?
local parent
---@type Widget?
local layer
---@type Node?
local eventNode
---@type LuaScriptObject?
local receiver
---@type fun(boolean)?
local changed
local page,advancedPage=1,1
local bag
local BAG_PAGE=5
local buttons={}
local information={}
local releaseLatch=false
local WIDTH,HEIGHT=0,0
local box={x=0,y=0,w=0,h=0}
local TAB_NAMES={'画质','控制','高级'}
if development then TAB_NAMES[4]='开发调试' end
local QUALITY={'high','medium','low','auto'}
local QUALITY_NAMES={high='高',medium='中',low='低',auto='自动降级'}
local DESCRIPTIONS={high='完整草地、远景阴影与天空特效',medium='半量草地、近景阴影，平衡性能与画质',low='稀疏草地，关闭阴影与天空特效，极限流畅',auto='持续低于28帧自动平滑降档，保障手机流畅降温'}
local SENSITIVITY_KEYS={'slow','medium','fast','ultra'}
local SENSITIVITY_NAMES={slow='慢速',medium='标准 (推荐)',fast='快速',ultra='极速'}
local P = {
    ink={49,62,68}, muted={86,100,98}, edge={137,151,143},
    paper={244,241,228}, paperDeep={227,224,207}, light={250,244,222},
    line={183,192,180}, green={46,82,75}, gold={215,177,102},
    roller={142,108,76}, rollerDark={98,72,48},
}
local LAYOUT_KEYS={'standard','compact','large'}
local LAYOUT_NAMES={standard='经典扇形 (推荐)',compact='紧凑单手',large='宽适大键'}
local ADVANCED={{'clouds','云层'},{'lowClouds','低空云'},{'cloudShadow','地面云影'},{'lightShafts','光柱'},{'floatingMotes','浮光'},{'volumetric','体积光'},{'grass','草地'},{'shadows','阴影'},{'postFx','后效'}}
local ENUMS={grass={'follow','full','half','off'},shadows={'follow','high','low','off'},postFx={'follow','full','lite','off'}}
local VALUE_NAMES={follow='跟随画质',full='完整',half='半量',off='关闭',high='高',low='低',lite='精简'}
local RELEASE_KEYS={KEY_W,KEY_A,KEY_S,KEY_D,KEY_SHIFT,KEY_SPACE,KEY_1,KEY_2,KEY_3,KEY_E,KEY_R,KEY_Q,KEY_F,KEY_ESCAPE,KEY_F10,KEY_TAB,KEY_C,KEY_B,KEY_G,KEY_L}
function M.IsOpen() return M.open end
function M.IsBlocked() return M.open or releaseLatch end
local function Add(label,x,y,w,h,action,active,disabled)
    buttons[#buttons+1]={label=label,x=x,y=y,w=w,h=h,action=action,active=active,disabled=disabled}
end
local function LeaveDebug()
    if debugPage then debugPage:Close();debugPage=nil end
end
local function SelectPage(i)
    LeaveDebug()
    page=i
    if page==4 then debugPage=require('debug.DebugPanel').New(game) end
end
local function SelectBagPage()
    if not bag or not bag.available() then return false end
    BagPanel=BagPanel or require('ui.BagPanel')
    BagPanel.Reset()
    SelectPage(BAG_PAGE)
    return true
end
local function Cycle(key)
    local value=Settings.Get(key)
    local list=ENUMS[key]
    if list then
        local index=1
        for i,item in ipairs(list) do if item==value then index=i; break end end
        local nextValue=list[index%#list+1]
        Settings.Set(key,nextValue~='follow' and nextValue or nil)
    elseif value==nil then Settings.Set(key,true)
    elseif value then Settings.Set(key,false)
    else Settings.Set(key,nil) end
end
local function Layout()
    local w,h,safe=Draw.Metrics()
    WIDTH,HEIGHT=w,h
    box.w=math.floor(math.min(600,w-safe.left-safe.right-40)/2)*2
    box.h=math.floor(math.min(350,h-safe.top-safe.bottom-40)/2)*2
    box.x=Draw.Snap(safe.left+(w-safe.left-safe.right-box.w)/2)
    box.y=Draw.Snap(safe.top+(h-safe.top-safe.bottom-box.h)/2)
    buttons={}; information={}
    local function Info(line)
        local limit=math.max(1,math.floor((box.w-40)/12))
        local count=utf8.len(line) or 0
        for first=1,count,limit do
            local a=utf8.offset(line,first)
            local b=utf8.offset(line,math.min(count+1,first+limit)) or (#line+1)
            information[#information+1]=line:sub(a,b-1)
        end
    end
    if debugPage then
        debugPage:Layout(box,Add,Layout,function() SelectPage(1);Layout() end,M.Close)
        return
    end
    if page==BAG_PAGE then
        buttons={}; information={}
        return
    end
    if page==1 then
        Info('画质预设档位与功耗降级机制：')
        Info(DESCRIPTIONS[Settings.Get('quality')])
        Info('【自动降级】启用动态保护：持续掉帧自动平滑降档')
        Info('高级选项可单独覆盖细节，即时生效')
    elseif page==2 then
        Info('触控操作与按键布局自定义：')
        Info('视角灵敏度：调整右侧屏幕滑动旋转视角的响应敏捷度')
        Info('触屏按键：经典扇形弧面，普攻为轴心，战技与机动顺滑触达')
        Info('折叠面板：右上角收起式菜单，集中收纳地图、整备与行囊')
    end
    local x,y,bw=box.x+16,box.y+48,box.w-32
    local tabCount = bag and (#TAB_NAMES + 1) or #TAB_NAMES
    local tw=math.floor(bw/tabCount/2)*2
    for i,name in ipairs(TAB_NAMES) do Add(name,x+(i-1)*tw,y,tw-4,36,function() SelectPage(i); Layout() end,page==i) end
    if bag then Add('背包',x+#TAB_NAMES*tw,y,tw-4,36,function()
        if SelectBagPage() then Layout() else bag.unavailable() end
    end,page==BAG_PAGE) end
    y=y+44
    if page==1 then
        local qw=math.floor(bw/4/2)*2
        for i,key in ipairs(QUALITY) do Add(QUALITY_NAMES[key],x+(i-1)*qw,y,qw-4,40,function() Settings.Set('quality',key); Layout() end,Settings.Get('quality')==key) end
    elseif page==2 then
        -- 控制页：灵敏度 + 布局自定义
        local currentSens = Settings.Get('sensitivity') or 'medium'
        local currentLayout = Settings.Get('touchLayout') or 'standard'

        -- 灵敏度 4 档
        local sw=math.floor(bw/4/2)*2
        for i,key in ipairs(SENSITIVITY_KEYS) do
            Add(SENSITIVITY_NAMES[key],x+(i-1)*sw,y,sw-4,38,function()
                Settings.Set('sensitivity',key); Layout()
            end,currentSens==key)
        end
        y=y+46
        -- 布局风格 3 档
        local lw=math.floor(bw/3/2)*2
        for i,key in ipairs(LAYOUT_KEYS) do
            Add(LAYOUT_NAMES[key],x+(i-1)*lw,y,lw-4,38,function()
                Settings.Set('touchLayout',key); Layout()
            end,currentLayout==key)
        end
    elseif page==3 then
        local rows=math.max(1,math.floor((box.h-196)/44))
        local pages=math.ceil(#ADVANCED/rows)
        advancedPage=math.min(advancedPage,pages)
        for i=(advancedPage-1)*rows+1,math.min(#ADVANCED,advancedPage*rows) do
            local entry=ADVANCED[i]
            local key=entry[1]
            local value=Settings.Get(key)
            local label=value==nil and '跟随画质' or (value==true and '开启' or (value==false and '关闭' or VALUE_NAMES[value]))
            Add(entry[2]..'：'..label,x,y,bw,40,function() Cycle(key); Layout() end,false)
            y=y+42
        end
        Add('上一页',x,box.y+box.h-90,bw/2-4,36,function() advancedPage=(advancedPage-2)%pages+1; Layout() end,false)
        Add('下一页',x+bw/2,box.y+box.h-90,bw/2-4,36,function() advancedPage=advancedPage%pages+1; Layout() end,false)
    end
    Add('关闭 · 返回游戏',x,box.y+box.h-46,bw,38,function() M.Close() end,false)
end
local Layer=UI.Panel:Extend('RuinsSettingsMenu')
function Layer:Render(vg)
    if page==BAG_PAGE then
        BagPanel.Render(vg,{
            bag=bag,
            onClose=function() M.Close() end,
            onSettings=function() page=1; Layout() end,
        })
        return
    end
    local w,h=Draw.Metrics()
    if w~=WIDTH or h~=HEIGHT then Layout() end
    Draw.Begin(vg,true)
    -- 半透明环境暗幕
    Draw.Rect(vg,0,0,w,h,Draw.colors.deep,.65)
    
    -- 卷轴底板：左右卷轴轴杆 + 卷轴羊皮纸底面（项目统一视觉语言）
    local roller=12
    -- 左轴木
    Draw.Rect(vg,box.x,box.y,roller,box.h,P.roller)
    Draw.Rect(vg,box.x+roller-2,box.y,2,box.h,P.rollerDark)
    -- 右轴木
    Draw.Rect(vg,box.x+box.w-roller,box.y,roller,box.h,P.roller)
    Draw.Rect(vg,box.x+box.w-roller,box.y,2,box.h,P.rollerDark)
    -- 卷轴中央纸面
    Draw.Rect(vg,box.x+roller,box.y,box.w-2*roller,box.h,P.paper)
    -- 卷轴内框与装饰边线
    Draw.Rect(vg,box.x+roller+2,box.y+2,box.w-2*roller-4,1,P.edge)
    Draw.Rect(vg,box.x+roller+2,box.y+box.h-3,box.w-2*roller-4,1,P.edge)
    Draw.Rect(vg,box.x+roller+2,box.y+2,1,box.h-4,P.edge)
    Draw.Rect(vg,box.x+box.w-roller-3,box.y+2,1,box.h-4,P.edge)

    -- 卷轴标题
    Draw.Text(vg,debugPage and '开发调试' or '旅途设置',box.x+box.w/2,box.y+26,20,P.ink,NVG_ALIGN_CENTER)
    
    -- 按钮统一渲染：卷轴浅底色 + 绿色选中切换态
    for _,b in ipairs(buttons) do
        local fill = b.active and P.green or P.paperDeep
        local border = b.active and P.green or P.edge
        local textColor = b.disabled and P.muted or (b.active and P.light or P.ink)
        Draw.Rect(vg,b.x,b.y,b.w,b.h-4,border)
        Draw.Rect(vg,b.x+1,b.y+1,b.w-2,b.h-6,fill)
        Draw.Text(vg,b.label,b.x+b.w/2,b.y+b.h/2-2,12,textColor,NVG_ALIGN_CENTER)
    end
    if debugPage then
        Draw.Text(vg,debugPage:Caption(),box.x+20,box.y+88,12,P.ink)
    elseif page==1 then
        Draw.Text(vg,'实际生效画质：'..QUALITY_NAMES[Settings.GetProfile().quality],box.x+24,box.y+152,12,P.ink)
        local maxRows=math.max(0,math.floor((box.h-210)/18))
        for i=1,math.min(#information,maxRows) do
            Draw.Text(vg,information[i],box.x+24,box.y+172+(i-1)*18,12,P.muted)
        end
    elseif page==2 then
        Draw.Text(vg,'视角旋转灵敏度设置（即时生效）：',box.x+24,box.y+82,12,P.ink)
        Draw.Text(vg,'触屏按键布局风格自定义：',box.x+24,box.y+128,12,P.ink)
        local maxRows=math.max(0,math.floor((box.h-230)/18))
        for i=1,math.min(#information,maxRows) do
            Draw.Text(vg,information[i],box.x+24,box.y+182+(i-1)*18,12,P.muted)
        end
    end
    Draw.Finish(vg)
end
function M.Click(x,y)
    if not M.open then return end
    local w,h=Draw.Metrics()
    if w~=WIDTH or h~=HEIGHT then Layout() end
    if page==BAG_PAGE then BagPanel.Click(x,y); return end
    for _,b in ipairs(buttons) do
        if x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h then
            if not b.disabled then b.action() end
            return
        end
    end
end
function M.Key(key,repeatKey)
    if not M.open then return false end
    if page==BAG_PAGE then
        return BagPanel.Key(key,repeatKey,{bag=bag,onClose=function() M.Close() end})
    end
    if repeatKey then return true end
    if key==KEY_ESCAPE then M.Close(); return true end
    if key==KEY_1 then SelectPage(1); Layout(); return true
    elseif key==KEY_2 then SelectPage(2); Layout(); return true
    elseif key==KEY_3 then SelectPage(3); Layout(); return true
    elseif key==KEY_5 and bag then
        if SelectBagPage() then Layout() else bag.unavailable() end
        return true
    end
    return false
end
local function ReleaseEvents()
    if receiver then receiver:UnsubscribeFromAllEvents() end
    if eventNode then eventNode:Remove() end
    receiver,eventNode=nil,nil
end
---@param data VariantMap
local function WaitForRelease(_,_,data)
    if input.numTouches>0 or input:GetMouseButtonDown(MOUSEB_LEFT) or input:GetMouseButtonDown(MOUSEB_RIGHT) or input:GetMouseButtonDown(MOUSEB_MIDDLE) then return end
    for _,key in ipairs(RELEASE_KEYS) do if input:GetKeyDown(key) then return end end
    releaseLatch=false; ReleaseEvents()
    if changed then changed(false) end
end
function M.Open(view)
    if view=='bag' and not SelectBagPage() then return false end
    if M.open then
        if view=='bag' then Layout() end
        return true
    end
    if not parent then return false end
    ReleaseEvents(); releaseLatch=false; M.open=true
    if view~='bag' then page=1 end
    if changed then changed(true) end
    Layout()
    layer=Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    parent:AddChild(layer)
    eventNode=Node(); receiver=eventNode:CreateScriptObject('LuaScriptObject')
    receiver:SubscribeToEvent('MouseButtonDown',function(_,_,data)
        if data:GetInt('Button')~=MOUSEB_LEFT then return end
        if TouchInput.IsEnabled() and not TouchInput.IsSimulated() then return end
        local k=Draw.PixelToHUD()
        M.Click(data:GetInt('X')*k,data:GetInt('Y')*k)
    end)
    receiver:SubscribeToEvent('MouseWheel',function(_,_,data)
        if page==BAG_PAGE then BagPanel.Wheel(data:GetInt('Wheel')) end
    end)
    return true
end
function M.Close()
    if not M.open then return end
    LeaveDebug()
    M.open=false; releaseLatch=true
    if BagPanel then BagPanel.OnClose() end
    if layer and parent then parent:RemoveChild(layer) end
    layer=nil; buttons={}; ReleaseEvents()
    -- Stay blocked through the closing click and held movement/skill keys.
    eventNode=Node(); receiver=eventNode:CreateScriptObject('LuaScriptObject')
    receiver:SubscribeToEvent('Update',WaitForRelease)
end
function M.Toggle() if M.open then M.Close() else M.Open() end end
function M.IsBagOpen() return M.open and page==BAG_PAGE end
function M.Attach(root,onChanged,bagCallbacks,scene)
    LeaveDebug();game=scene
    if layer and parent then parent:RemoveChild(layer) end
    layer=nil; parent=root; changed=onChanged; bag=bagCallbacks
    if M.open then M.open=false; M.Open() end
end
function M.Stop()
    LeaveDebug();game=nil
    ReleaseEvents()
    if layer and parent then parent:RemoveChild(layer) end
    layer,parent,changed,bag=nil,nil,nil,nil; buttons={}; M.open=false; releaseLatch=false
end
return M
