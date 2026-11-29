-- Raw Touch events own fingers; UI.Panel owns rendering/lifetime. HUD never
-- participates in hit testing and mouse emulation is deliberately ignored.
local UI = require('urhox-libs/UI')
local Input = require('ui.TouchInput')
local Draw = require('ui.PixelDraw')
local Kit = require('ui.HudKit')
local btnOpts,navOpts={},{}
local WorldMap = require('ui.WorldMap')
local SettingsMenu = require('ui.SettingsMenu')
local Settings = require('ruins.GameSettings')
local CombatState=require('combat.CombatState')
local M = { menuOpen=false }
local Visibility=require('ui.HudVisibility')
M.SetForgeVisibility=Visibility.SetForgeVisibility
local provider, onModeChanged, onCancel
local owners, buttons = {}, {}
local joy, lookID
local EMPTY={}
local liveTouches={}
local state = EMPTY
local current, previous, transition = 'foot', nil, 5
local clock, idle, frame, fullFlash, lastCharge = 0, 0, 0, 0, 0
local releasedJoy, releasedFrame
local width, height, safe = 844,390,{left=0,right=0,top=0,bottom=0}
local oldEnabled=false
local wasBlocked=false
local started=false
---@type Node?
local eventNode
local eventObject
---@type table<string, table[]>
local SETS = {
    combat={
        {name='attack',icon='sword',size=84,main=true,x=-52,y=-52},
        {name='skill',icon='skill',size=60,label='武技',x=-130,y=-126},
        {name='run',icon='sprint',size=56,label='冲',x=-148,y=-36},
        {name='jump',icon='jump',size=54,x=-44,y=-146},
        {name='freeze',icon='freeze',size=50,label='冻结',x=-118,y=-196},
        {name='rewind',icon='rewind',size=50,label='回溯',x=-198,y=-112},
        {name='swap',icon='swap',size=44,x=-44,y=-212},
    },
    foot={
        {name='attack',icon='shatter',size=84,main=true,x=-52,y=-52},
        {name='skill',icon='skill',size=60,label='武技',x=-130,y=-126},
        {name='run',icon='sprint',size=56,label='冲',x=-148,y=-36},
        {name='jump',icon='jump',size=54,x=-44,y=-146},
        {name='freeze',icon='freeze',size=50,label='冻结',x=-118,y=-196},
        {name='rewind',icon='rewind',size=50,label='回溯',x=-198,y=-112},
        {name='mount',icon='mount',size=62,main=true,label='上龙',x=-188,y=-178},
        {name='swap',icon='swap',size=44,x=-44,y=-212},
    },
    ground={
        {name='breath',icon='breath',size=84,main=true,x=-52,y=-52},
        {name='ascend',icon='ascend',size=56,label='起飞',x=-44,y=-146},
        {name='breathSpecial',icon='breath',size=62,main=true,label='大招',x=-130,y=-126},
        {name='dismount',icon='dismount',size=54,label='下龙',x=-148,y=-36},
    },
    air={
        {name='breath',icon='breath',size=84,main=true,x=-52,y=-52},
        {name='ascend',icon='ascend',size=56,label='上升',x=-44,y=-146},
        {name='dash',icon='dash',size=56,label='冲刺',x=-148,y=-36},
        {name='descend',icon='descend',size=52,label='下降',x=-130,y=-126},
        {name='breathSpecial',icon='breath',size=62,main=true,label='大招',x=-188,y=-178},
        {name='glide',icon='glide',size=48,label='滑翔',x=-198,y=-112},
        {name='land',icon='land',size=48,label='降落',x=-118,y=-196},
    },
}
local HELP_LINES={'操作说明','左摇杆移动 · 右侧拖动看四周','推动摇杆奔跑 · 按住【冲】冲刺耗体力','主键挥剑、拉弓或碎时 · 点武技立即施放','按住【龙息】持续吐息 · 点【大招】施法','点【起飞】升空 · 摇杆控制方向','按住【上升】/【下降】· 点【滑翔】省力','轻触屏幕返回'}
local TOP = {
    {name='worldMap',icon='map',label='地图'},
    {name='menu',icon='menu',label='菜单'},
}
local function TopButtons()
    return TOP
end
local ESC_MENU_ITEMS = {
    {id='map',icon='map_s',title='世界地图',desc='全岛卷轴与标记'},
    {id='forge',icon='forge_s',title='武器整备',desc='锻造·时印·换装'},
    {id='bag',icon='sheath_s',title='随身行囊',desc='材料道具背包'},
    {id='farview',icon='farview_s',title='远景广角',desc='风景广角机位'},
    {id='settings',icon='menu_s',title='系统设置',desc='画质·灵敏度·布局'},
    {id='home',icon='home_s',title='家园布置',desc='制作·摆放·收回'},
}
-- 家具摆放模式的底部工具条（仅家园岛、摆放中显示）
local PLACE_BAR={
    {id='rotate',label='旋转'},
    {id='place',label='放置',main=true},
    {id='remove',label='收回'},
    {id='catalog',label='制作目录'},
    {id='exit',label='退出'},
}
local function PlaceBarLayout()
    local span=width-safe.left-safe.right
    local gap,bh=8,52
    local cols=span>=352 and #PLACE_BAR or 3
    local bw=math.min(80,math.floor((span-24-(cols-1)*gap)/cols))
    local rows=math.ceil(#PLACE_BAR/cols)
    local cx=Draw.Snap(safe.left+span/2)
    local y0=Draw.Snap(height-safe.bottom-14-rows*bh-(rows-1)*gap)
    return cx,y0,bw,bh,gap,cols
end
local function PlaceBarButton(i,cx,y0,bw,bh,gap,cols)
    local row=math.floor((i-1)/cols)
    local count=math.min(cols,#PLACE_BAR-row*cols)
    local x0=Draw.Snap(cx-(count*bw+(count-1)*gap)/2)
    return x0+(i-1)%cols*(bw+gap),y0+row*(bh+gap)
end
local function PlaceBarHit(x,y)
    local cx,y0,bw,bh,gap,cols=PlaceBarLayout()
    for i,button in ipairs(PLACE_BAR) do
        local bx,by=PlaceBarButton(i,cx,y0,bw,bh,gap,cols)
        if x>=bx and x<bx+bw and y>=by and y<by+bh then return button.id end
    end
end
local function PlaceBarDisabled(act)
    return (act=='place' or act=='rotate') and not state.canPlace
end
local function LayoutScale()
    local layout = Settings.GetTouchLayout and Settings.GetTouchLayout() or 'standard'
    if layout == 'compact' then return 0.88, 0.90 end
    if layout == 'large' then return 1.12, 1.08 end
    return 1.0, 1.0
end
local function Clamp(v,a,b) return math.max(a,math.min(b,v)) end
local function Cancel()
    if M.longnuPanel then M.longnuPanel.contact=nil end
    if WorldMap.IsOpen() then WorldMap.CancelPointers() end
    owners,buttons={},{}
    joy,lookID=nil,nil
    Input.Clear()
    if onCancel then onCancel() end
end
function M.Cancel() Cancel() end
-- Changing the right-hand action group does not steal a live joystick/look.
function M.CancelActions()
    for _,o in pairs(owners) do if o.kind=='button' then o.kind='retired' end end
    buttons={}
    Input.CancelActions()
    if onCancel then onCancel() end
end
function M.IsBlocked() return Visibility.CompanionOwnsHUD() or SettingsMenu.IsBlocked() or M.menuOpen or state.blocked == true end
function M.Hint()
    if state.bossQTE==true then return '点【回溯】· 逆转巨兽攻势' end
    if current=='combat' then return state.weapon=='bow' and '点按速射 · 按住拉弓并拖动瞄准 · 松手射击' or '' end
    if current=='ground' then return '点【起飞】升空 · 摇杆控制方向' end
    if current=='air' then return '按住【上升】/【下降】· 点【滑翔】省力' end
    if state.canMount then return '靠近龙，点【上龙】' end
    return '左摇杆移动 · 右侧拖动看四周'
end
-- 仅供截图/验收脚本覆盖骑乘等状态；正常游戏为 nil。
local stateFilter
function M.SetStateFilter(fn) stateFilter=fn end
function M.Sync()
    if provider then state=provider() or EMPTY end
    if stateFilter and state~=EMPTY then state=stateFilter(state) or state end
    width,height,safe=Draw.Metrics()
    local nextMode=state.mounted and (state.airborne and 'air' or 'ground') or (state.combat and 'combat' or 'foot')
    if nextMode~=current then
        previous,current,transition=current,nextMode,0
        -- A held ground button must not silently become an airborne button.
        -- Preserve joystick/look fingers; retire action fingers until lifted.
        M.CancelActions()
    end
    if state.blocked and not wasBlocked then Cancel() end
    wasBlocked=state.blocked==true
    local enabled=Input.IsEnabled()
    if enabled~=oldEnabled then
        oldEnabled=enabled; Cancel(); M.menuOpen=false
        if onModeChanged then onModeChanged(enabled) end
    end
end
local function Visible(b)
    return b.name~='mount' or state.canMount==true
end
local function Disabled(b)
    if b.name=='rewind' and state.bossQTE==true then return false end
    if b.name=='skill' then
        local disabled=state.noSkill
        if disabled==nil then disabled=state.noSpells end
        return disabled or (state.skillLeft or 0)>0
    end
    if b.name=='sheath' then return not state.unifiedSelection and state.combat and state.aggro end
    if b.name=='attack' and current=='foot' then return state.noSpells or (state.cool and (state.cool.shatter or 0)>0) end
    if b.name=='freeze' or b.name=='rewind' then return (state.cool and (state.cool[b.name] or 0)>0) or state.noSpells end
    return state.mounting==true or (state.disabled and state.disabled[b.name])
end
local function Position(b,top,index)
    if top then
        local total=#TOP
        local btnW,btnGap=44,10
        local right=width-safe.right-14
        local x=right-(total-index)*(btnW+btnGap)-btnW*0.5
        local y=safe.top+22
        return Draw.Snap(x),Draw.Snap(y)
    end
    local szScale,posScale=LayoutScale()
    local x,y=width-safe.right-20+b.x*posScale,height-safe.bottom-20+b.y*posScale
    local half=((b.size or 64)*szScale)/2
    local minX=math.ceil((safe.left+20+half)/2)*2
    local minY=math.ceil((safe.top+20+half)/2)*2
    local maxX=math.max(minX,math.floor((width-safe.right-20-half)/2)*2)
    local maxY=math.max(minY,math.floor((height-safe.bottom-20-half)/2)*2)
    return Clamp(Draw.Snap(x),minX,maxX),Clamp(Draw.Snap(y),minY,maxY)
end
local function Hit(b,x,y,top,index)
    local bx,by=Position(b,top,index)
    if top then
        return math.abs(x-bx)<=27 and y-by>=-20 and y-by<=32
    end
    local szScale=LayoutScale()
    local r=((b.size or 64)*szScale)*0.5
    return (x-bx)^2+(y-by)^2<=r*r
end
-- 按住即蓄力/拉弓的键：手指按住后可以拖出按钮，拖动量直接转镜头；另一根手指仍可同时转。
local function AimDrag(name)
    return current=='combat' and state.weapon=='bow' and name=='attack'
end
local function JoyMove(x,y)
    if not joy then return end
    local dx,dy=x-joy.x,y-joy.y
    local len=math.sqrt(dx*dx+dy*dy)
    local k=len>40 and 40/len or 1
    joy.dx,joy.dy=Draw.Snap(dx*k),Draw.Snap(dy*k)
    local magnitude=Clamp((len/40-.15)/.85,0,1)
    Input.SetMove(len>0 and -dy/len*magnitude or 0,len>0 and dx/len*magnitude or 0)
    Input.Set('runIntent',(current=='foot' or current=='combat') and magnitude>0)
    local atTop=(current=='air' or current=='ground') and -dy>=36 and math.abs(dx)<18
    if atTop and not joy.atTop then joy.flash=frame end
    joy.atTop=atTop
end
local function GetEscMenuLayout()
    local mw = math.min(360, math.max(310, math.floor(width * 0.44)))
    local mh = 216
    local mx = Draw.Snap((width - mw) / 2)
    local my = Draw.Snap(math.max(safe.top + 16, (height - mh) / 2))
    local roller = 10
    local cols, rows = 3, 2
    local cardW = math.floor((mw - 2 * roller - 24 - (cols - 1) * 8) / cols)
    local cardH = 56
    return mw, mh, mx, my, roller, cols, rows, cardW, cardH
end
function M.BeginTouch(id,x,y)
    Input.OnTouch(); M.Sync()
    if state.furnitureBlocked then return end
    Settings.TouchDetected()
    if WorldMap.IsOpen() then
        owners[id]={kind='map'};WorldMap.Down(id,x,y,'touch');return
    end
    if SettingsMenu.IsOpen() then SettingsMenu.Click(x,y); return end
    if SettingsMenu.IsBlocked() then return end
    if not Input.IsEnabled() or owners[id] or Visibility.ForgeHidden('TouchControls') then return end
    local target
    if not M.menuOpen then
        if not state.blocked and not state.placing and M.onGatherHit then
            target=M.onGatherHit(x,y)
            if target and target.houseStage~=nil then
                owners[id]={kind='gather',target=target.id}
                return
            end
        end
        if M.longnuPanel and (M.longnuPanel.open or not state.blocked) and M.longnuPanel:Down(id,x,y) then
            owners[id]={kind='longnu',x=x,y=y};return
        end
        if Visibility.CompanionOwnsHUD() then return end
    end
    if state.blocked then return end
    idle=0
    -- 原神式 ESC 综合折叠菜单打开时的触控消费与卡片点击响应
    if M.menuOpen then
        local mw,mh,mx,my,roller,cols,rows,cardW,cardH = GetEscMenuLayout()
        local hitCard=nil
        for i,item in ipairs(ESC_MENU_ITEMS) do
            local col=(i-1)%cols
            local row=math.floor((i-1)/cols)
            local cx=mx+roller+12+col*(cardW+8)
            local cy=my+34+row*(cardH+8)
            if x>=cx and x<cx+cardW and y>=cy and y<cy+cardH then
                hitCard=item.id; break
            end
        end
        M.menuOpen=false; Cancel(); owners[id]={kind='retired'}
        if hitCard=='map' then
            if M.onMap then M.onMap() end
        elseif hitCard=='forge' then
            Input.Set('forge',true)
        elseif hitCard=='bag' then
            SettingsMenu.Open('bag')
        elseif hitCard=='farview' then
            Input.Set('farview',true)
        elseif hitCard=='settings' then
            SettingsMenu.Open()
        elseif hitCard=='home' then
            owners[id]={kind='homeMenu',x=x,y=y}
        end
        return
    end
    if state.placing then
        local act=PlaceBarHit(x,y)
        if act then
            owners[id]={kind=PlaceBarDisabled(act) and 'retired' or 'placementButton',action=act}
            return
        end
    end
    if target then owners[id]={kind='gather',target=target.id}; return end
    for i,b in ipairs(state.placing and EMPTY or TopButtons()) do
        if Hit(b,x,y,true,i) then
            if b.name=='worldMap' and M.onMap then
                owners[id]={kind='mapButton',x=x,y=y,button=b,index=i}
            elseif b.name=='menu' then
                Cancel(); M.menuOpen=not M.menuOpen; owners[id]={kind='retired'}
            elseif not Disabled(b) and not buttons[b.name] then buttons[b.name]=id; owners[id]={kind='button',name=b.name}; Input.Set(b.name,true) end
            return
        end
    end
    for _,b in ipairs(state.placing and EMPTY or SETS[current]) do
        if Visible(b) and Hit(b,x,y) then
            owners[id]={kind='retired'}
            if not Disabled(b) and buttons[b.name]==nil then
                buttons[b.name]=id; owners[id]={kind='button',name=b.name,x=x,y=y}; Input.Set(b.name,true)
                if b.name=='run' then Input.Set('sprint',true) end
            end
            return
        end
    end
    if x<width*.45 and y>height*.3 and not joy then
        joy={id=id,x=Draw.Snap(Clamp(x,math.ceil((safe.left+84)/2)*2,math.floor(math.max(safe.left+84,width*.45-64)/2)*2)),
            y=Draw.Snap(Clamp(y,math.ceil(math.max(safe.top+84,height*.3)/2)*2,math.floor(math.max(safe.top+84,height-safe.bottom-84)/2)*2)),dx=0,dy=0}
        owners[id]={kind='joy'}; releasedJoy=nil
    elseif x>=width*.5 and not lookID then
        lookID=id; owners[id]={kind='look',x=x,y=y}
    else owners[id]={kind='retired'} end
end
function M.MoveTouch(id,x,y)
    local o=owners[id]
    if not o then return end
    if o.kind=='longnu' then
        o.x,o.y=x,y
        if M.longnuPanel then M.longnuPanel:Move(id,x,y) end
        return
    end
    idle=0
    if o.kind=='map' then
        if WorldMap.IsOpen() then WorldMap.Move(id,x,y) end
    elseif o.kind=='mapButton' or o.kind=='homeMenu' then
        if WorldMap.TouchMoved(x-o.x,y-o.y) then o.kind='retired' end
    elseif o.kind=='joy' then JoyMove(x,y)
    elseif o.kind=='look' then Input.AddLook(x-o.x,y-o.y); o.x,o.y=x,y
    elseif o.kind=='button' and AimDrag(o.name) then
        -- The attack finger remains captured outside the button. It can aim and
        -- release while an independent third finger simultaneously looks.
        if o.x then
            local dx,dy=x-o.x,y-o.y
            if not o.bowDragging then
                o.bowDX,o.bowDY=(o.bowDX or 0)+dx,(o.bowDY or 0)+dy
                if o.bowDX*o.bowDX+o.bowDY*o.bowDY>=4 then
                    o.bowDragging=true;Input.AddLook(o.bowDX,o.bowDY)
                end
            else Input.AddLook(dx,dy) end
        end
        o.x,o.y=x,y
    end
end
function M.EndTouch(id,x,y)
    local o=owners[id]
    if not o then return end
    if o.kind=='longnu' then
        if M.longnuPanel then M.longnuPanel:Up(id,x or o.x,y or o.y) end
    elseif o.kind=='gather' then
        local target=x and y and M.onGatherHit and M.onGatherHit(x,y)
        if target and target.id==o.target and M.onGather then M.onGather(target) end
    elseif o.kind=='map' then
        if WorldMap.IsOpen() then WorldMap.Up(id,x,y) end
    elseif o.kind=='mapButton' then
        if x and y and M.onMap and not WorldMap.IsOpen() and not M.IsBlocked()
            and not WorldMap.TouchMoved(x-o.x,y-o.y) and Hit(o.button,x,y,true,o.index) then
            M.onMap()
        end
    elseif o.kind=='homeMenu' then
        if x and y and M.onHome and not M.IsBlocked() and not WorldMap.TouchMoved(x-o.x,y-o.y) then M.onHome() end
    elseif o.kind=='placementButton' then
        if x and y and M.onPlacement and state.placing and not M.IsBlocked()
            and PlaceBarHit(x,y)==o.action and not PlaceBarDisabled(o.action) then
            M.onPlacement(o.action)
        end
    elseif o.kind=='joy' then
        releasedJoy,releasedFrame=joy,frame
        joy=nil; Input.SetMove(0,0); Input.Set('runIntent',false)
    elseif o.kind=='look' then lookID=nil
    elseif o.kind=='button' then
        buttons[o.name]=nil; Input.Set(o.name,false)
        if o.name=='run' then Input.Set('sprint',false) end
    end
    owners[id]=nil; idle=0
end
function M.Update(dt)
    if not provider then return end
    clock,idle,frame=clock+dt,idle+dt,frame+1
    transition=math.min(5,transition+1)
    if transition>=5 then previous=nil end
    M.Sync()
    -- Reconcile native owners if a backend drops cancelled touches without TouchEnd.
    if not input.focus or input.minimized then
        if next(owners) then Cancel() end
    else
        local live=liveTouches
        for id in pairs(live) do live[id]=nil end
        for i=0,input.numTouches-1 do live[input:GetTouch(i).touchID]=true end
        for id,o in pairs(owners) do
            if o.native and not live[id] then Cancel(); break end
        end
    end
    local charge=state.combat and (state.combatCharge or 0) or (state.charge or 0)
    local threshold=1
    if charge>=threshold and lastCharge<threshold then fullFlash=2 elseif fullFlash>0 then fullFlash=fullFlash-1 end
    lastCharge=charge
end
local ACCENT={shatter=Kit.C.shatter,freeze=Kit.C.freeze,rewind=Kit.C.rewind,skill=Kit.C.skill,
    breath={255,150,90},breathSpecial={255,120,80},attack=Kit.C.gold,dash=Kit.C.freeze,mount=Kit.C.goldHi}
local function DrawSet(vg,mode,alpha,offset)
    for _,b in ipairs(SETS[mode]) do if Visible(b) then
        if b.name=='attack' then b.icon=mode=='foot' and 'shatter' or state.weapon=='bow' and 'bow' or 'sword' end
        if b.name=='skill' then
            if mode=='foot' then b.icon,b.label='shatter','广域碎时'
            elseif state.weapon=='bow' then b.icon,b.label='arrow_crystal','贯通箭'
            else b.icon,b.label='skill','突刺' end
        end
        local szScale=LayoutScale()
        local size=math.floor((b.size or 64)*szScale)
        local x,y=Position(b)
        y=y+offset
        local down=mode==current and (Input.Down(b.name) or (b.name=='breath' and state.breathActive))
        local qte=b.name=='rewind' and state.bossQTE==true
        local active=qte or (b.name=='glide' and state.gliding) or (b.name=='dash' and down) or (b.name=='run' and state.sprinting)
        local holding=state.combatCharge and state.combatCharge>0
        local a=(down and 1 or (idle>=6 and not holding and .72 or .95))*alpha
        local spell=mode=='foot' and b.name=='attack' and 'shatter' or b.name
        local cd=(b.name=='skill' and (state.skillLeft or 0)) or (state.cool and state.cool[spell]) or 0
        local total=(b.name=='skill' and state.skillTotal) or (state.cooldown and state.cooldown[spell]) or 1
        local charge=mode=='combat' and b.name=='attack' and state.weapon=='bow' and (state.combatCharge or 0) or 0
        local o=btnOpts
        o.main,o.active,o.down,o.disabled=b.main,active,down,Disabled(b)
        o.cool,o.total,o.charge,o.label=qte and 0 or cd,total,charge,b.label
        o.accent=qte and Kit.C.goldHi or (not b.main and ACCENT[b.name] or nil)
        o.gem=qte and Kit.C.goldHi or ACCENT[b.name] or Kit.C.freeze
        if qte then a=alpha end
        Kit.RoundButton(vg,x,y,size*.5,b.icon or b.name,a,o)
        if qte then
            local glow=.65+.25*math.sin(clock*9)
            Kit.Ring(vg,x,y,size*.5+3,2,Kit.C.goldHi,glow*alpha)
            Kit.Glow(vg,x,y,size*.8,Kit.C.goldHi,.3*glow*alpha)
        elseif (b.name=='skill' and state.skillFlash)
            or (state.readyFlash and (spell=='shatter' or b.name=='freeze' or b.name=='rewind')) then
            Kit.Ring(vg,x,y,size*.5+3,2,Kit.C.goldHi,.9*alpha)
            Kit.Glow(vg,x,y,size*.8,Kit.C.goldHi,.3*alpha)
        end
        if b.name=='mount' then
            -- 情景按钮：外扩光环呼吸，吸引注意但不缩放本体
            local p=(clock%1.1)/1.1
            Kit.Ring(vg,x,y,size*.5+3+p*12,2*(1-p),Kit.C.goldHi,(1-p)*a)
        end
        if fullFlash>0 and charge>0 then Kit.Glow(vg,x,y,size*.9,Kit.C.goldHi,.6) end
    end end
end
local Layer=UI.Panel:Extend('RuinsTouchControls')
-- 右上功能键：圆形玻璃徽章 + 下方标签。
local function TopNav(vg,b,x,y,alpha,down)
    local r=15
    local cy=y
    local o=navOpts
    o.main,o.down,o.label=b.name=='worldMap',down,nil
    o.gem=Kit.C.freeze
    Kit.RoundButton(vg,x,cy,r,b.icon or b.name,alpha,o)
    Kit.Text(vg,b.label,x,cy+r+9,9.5,Kit.C.ivory,NVG_ALIGN_CENTER,alpha,'sans',1.6)
end
local function RenderControls(self,vg)
    if not Input.IsEnabled() or state.blocked or SettingsMenu.IsBlocked() then return end
    Draw.Begin(vg,true) -- 重置屏幕空间绝对坐标，确保 16:9 与 20:9 下触屏按键严格对齐物理命中点
    local alpha=idle>=6 and .75 or .92
    Kit.Begin(vg)
    local jr=60
    if joy then
        local running=Input.Down('runIntent') and joy.dx*joy.dx+joy.dy*joy.dy>=34*34
        Kit.Joystick(vg,joy.x,joy.y,jr,joy.x+joy.dx*1.15,joy.y+joy.dy*1.15,1,true,running)
    else
        local gx=math.ceil((safe.left+20)/2)*2+64
        local gy=math.floor((height-safe.bottom-148)/2)*2+64
        if state.placing and width-safe.left-safe.right<500 then
            local _,barTop=PlaceBarLayout()
            gy=math.min(gy,barTop-jr-10)
        end
        if releasedJoy and frame-releasedFrame<6 then
            local t=(frame-releasedFrame)/6
            Kit.Joystick(vg,releasedJoy.x,releasedJoy.y,jr,releasedJoy.x,releasedJoy.y,(1-t)*.8,false,false)
        end
        Kit.Joystick(vg,gx,gy,jr,gx,gy,.5,false,false)
    end
    if state.placing then
        Kit.Finish(vg)
        local cx,y0,bw,bh,gap,cols=PlaceBarLayout()
        local ink,paper,green,light={49,62,68},{244,241,228},{46,82,75},{250,244,222}
        Draw.Text(vg,state.placeHint or '',cx,y0-12,12,light,NVG_ALIGN_CENTER)
        for i,b in ipairs(PLACE_BAR) do
            local bx,by=PlaceBarButton(i,cx,y0,bw,bh,gap,cols)
            local enabled=not PlaceBarDisabled(b.id)
            local primary=b.main and enabled
            Draw.Rect(vg,bx,by,bw,bh,{137,151,143},.95)
            Draw.Rect(vg,bx+1,by+1,bw-2,bh-2,primary and green or paper,.95)
            Draw.Text(vg,b.label,bx+bw/2,by+bh/2,12,primary and light or ink,NVG_ALIGN_CENTER,enabled and 1 or .48)
        end
        Kit.Begin(vg)
    else
    if previous and transition<2 then DrawSet(vg,previous,transition==0 and 1 or .65,0) end
    local a=transition<2 and 0 or math.min(1,(transition-1)/3)
    if a>0 then DrawSet(vg,current,a,transition<4 and (4-transition)*2 or 0) end
    end
    for i,b in ipairs(state.placing and EMPTY or TopButtons()) do
        local x,y=Position(b,true,i)
        local down=Input.Down(b.name) or (buttons[b.name]~=nil)
        TopNav(vg,b,x,y,math.min(.95,alpha+.05),down)
    end
    Kit.Finish(vg)
    -- 原神式 ESC 综合折叠菜单面板绘制（采用展开卷轴底板与绿色切换视觉语言）
    if M.menuOpen then
        local mw,mh,mx,my,roller,cols,rows,cardW,cardH = GetEscMenuLayout()
        local P = {
            ink={49,62,68}, muted={86,100,98}, edge={137,151,143},
            paper={244,241,228}, paperDeep={227,224,207}, light={250,244,222},
            green={46,82,75}, gold={215,177,102}, roller={142,108,76}, rollerDark={98,72,48}
        }
        -- 半透明背景暗幕
        Draw.Rect(vg,0,0,width,height,Draw.colors.deep,0.50)

        -- 卷轴底托：左右轴木 + 羊皮纸纸面
        Draw.Rect(vg,mx,my,roller,mh,P.roller)
        Draw.Rect(vg,mx+roller-2,my,2,mh,P.rollerDark)
        Draw.Rect(vg,mx+mw-roller,my,roller,mh,P.roller)
        Draw.Rect(vg,mx+mw-roller,my,2,mh,P.rollerDark)
        Draw.Rect(vg,mx+roller,my,mw-2*roller,mh,P.paper)
        Draw.Rect(vg,mx+roller+2,my+2,mw-2*roller-4,1,P.edge)
        Draw.Rect(vg,mx+roller+2,my+mh-3,mw-2*roller-4,1,P.edge)

        -- 标题与收起按钮
        Draw.Text(vg,'旅行备忘 · 综合菜单 (ESC)',mx+roller+12,my+18,12,P.ink,NVG_ALIGN_LEFT)
        Draw.Rect(vg,mx+mw-roller-54,my+10,46,18,P.green)
        Draw.Text(vg,'收起 ×',mx+mw-roller-31,my+19,10,P.light,NVG_ALIGN_CENTER)

        -- 6 个功能卡片（3 列 2 行，采用卷轴底色与绿色切换视觉语言，图文严密排版对齐）
        for i,item in ipairs(ESC_MENU_ITEMS) do
            local col=(i-1)%cols
            local row=math.floor((i-1)/cols)
            local cx=mx+roller+12+col*(cardW+8)
            local cy=my+34+row*(cardH+8)
            -- 卡片底板（卷轴暗纸底色 + 石青边框）
            Draw.Rect(vg,cx,cy,cardW,cardH,P.edge)
            Draw.Rect(vg,cx+1,cy+1,cardW-2,cardH-2,P.paperDeep)
            -- 卡片左侧图标（精准 20x20，绝不放大覆盖文字）
            Draw.DrawImageFit(vg,item.icon,cx+6,cy+math.floor((cardH-20)*0.5),20,20,1)
            -- 卡片右侧文字（cx+32 起写，与图标留 6dp 安全间隔，绝对不重叠）
            Draw.Text(vg,item.title,cx+32,cy+18,11,P.ink,NVG_ALIGN_LEFT)
            Draw.Text(vg,item.desc,cx+32,cy+36,9,P.muted,NVG_ALIGN_LEFT)
        end
        -- 底部说明
        Draw.Text(vg,'轻触卡片直达 · 点击空白处返回',mx+mw/2,my+mh-16,10,P.muted,NVG_ALIGN_CENTER)
    end
    Draw.Finish(vg)
end
function Layer:Render(vg)
    if Visibility.Hidden('TouchControls') then return end
    local wheel=require('ui.WeaponWheel')
    if wheel and wheel.IsOpen and wheel.IsOpen() then return end
    local depth=Draw.Depth(vg)
    CombatState.Isolated('Touch.Render',RenderControls,self,vg)
    Draw.Unwind(vg,depth)
end
function M.Attach(parent,getState,changed,cancelled)
    if not parent then return end
    provider,onModeChanged,onCancel=getState,changed,cancelled
    Input.Detect()
    if not started then
        eventNode=Node()
        eventObject=eventNode:CreateScriptObject('LuaScriptObject')
        eventObject:SubscribeToEvent('TouchBegin',function(_,t,d) RuinsTouch_Begin(t,d --[[@as TouchBeginEventData]]) end)
        eventObject:SubscribeToEvent('TouchMove',function(_,t,d) RuinsTouch_Move(t,d --[[@as TouchMoveEventData]]) end)
        eventObject:SubscribeToEvent('TouchEnd',function(_,t,d) RuinsTouch_End(t,d --[[@as TouchEndEventData]]) end)
        -- Optional host cancellation signal; unlike TouchEnd this must not cast.
        eventObject:SubscribeToEvent('TouchCancel',function() Cancel() end)
        eventObject:SubscribeToEvent('InputFocus',function(_,t,d) RuinsTouch_Focus(t,d --[[@as InputFocusEventData]]) end)
        eventObject:SubscribeToEvent('EndFrame',function() Input.EndFrame() end)
        started=true
    end
    M.Reattach(parent)
    M.Sync()
end
function M.Reattach(parent)
    if parent then parent:AddChild(Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}) end
end
function M.Stop()
    Cancel(); provider,onModeChanged,onCancel=nil,nil,nil; M.menuOpen=false
    if eventObject then eventObject:UnsubscribeFromAllEvents() end
    if eventNode then eventNode:Remove() end
    eventObject,eventNode=nil,nil
    started=false;oldEnabled=false;wasBlocked=false;previous=nil;transition=5
end
---@param data TouchBeginEventData
function RuinsTouch_Begin(_,data)
    if M.arenaSuspended then return end
    if not provider then return end
    local k=Draw.PixelToHUD()
    local id=data:GetInt('TouchID')
    M.BeginTouch(id,data:GetInt('X')*k,data:GetInt('Y')*k)
    for i=0,input.numTouches-1 do
        if input:GetTouch(i).touchID==id and owners[id] then owners[id].native=true; break end
    end
end
---@param data TouchMoveEventData
function RuinsTouch_Move(_,data)
    if M.arenaSuspended then return end
    local k=Draw.PixelToHUD()
    M.MoveTouch(data:GetInt('TouchID'),data:GetInt('X')*k,data:GetInt('Y')*k)
end
---@param data TouchEndEventData
function RuinsTouch_End(_,data)
    if M.arenaSuspended then return end
    local k=Draw.PixelToHUD()
    M.EndTouch(data:GetInt('TouchID'),data:GetInt('X')*k,data:GetInt('Y')*k)
end
---@param data InputFocusEventData
function RuinsTouch_Focus(_,data)
    if M.arenaSuspended then return end
    if not data:GetBool('Focus') or data:GetBool('Minimized') then Cancel() end
end
function RuinsTouch_EndFrame() Input.EndFrame() end
return M
