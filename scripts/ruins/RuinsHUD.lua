-- Pixel HUD implemented as a UI.Panel subclass. UI owns the render event and
-- layout lifecycle; the whole display tree is pointerEvents="none".
local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Touch=require('ui.TouchInput')
local Controls=require('ui.TouchControls')
local CombatHUD=require('ui.CombatHUD')
local CombatState=require('combat.CombatState')
local M={}
-- Forge owns the visibility signal; the global survives module-cache key differences.
local forgeHiddenLogged=false
local forgeRead
function M.SetForgeVisibility(reader) forgeRead=reader end
local function ForgeHidden()
    local forge=package.loaded['ui.ForgePanel']
    local hidden=rawget(_G,'FORGE_HUD_HIDDEN')==true
        or (forgeRead and forgeRead()==true)
        or (type(forge)=='table' and forge.HudHidden and forge.HudHidden()==true)
    if hidden then
        if not forgeHiddenLogged then print('HUD: hidden by forge (layer=RuinsHUD)');forgeHiddenLogged=true end
    elseif not (type(forge)=='table' and forge.IsOpen and forge.IsOpen()) then forgeHiddenLogged=false end
    return hidden
end
local ready=false
local EMPTY={}
local SPELL_BUTTONS={{name='shatter',key='左键',main=true},{name='freeze',key='E'},{name='rewind',key='R'}}
local COMBAT_BUTTONS={{name='attack',icon='sword',key='左键',main=true},{name='heavy',key='右键'},{name='run',icon='sprint',key='Shift'},{name='swap',key='Tab'}}
local MESSAGE_STEPS={-4,0,4,0}
local MESSAGE_ALPHA={.34,.67,1,1}
local combatObjective={x=0,y=0,h=0}
local mobileLast,mobileResult
local site,title,sub,hint,message,target,clockText='时之遗迹','','','','','',''
local displayMessage=''
local messageFrame,hideFrame=3,0
local cool,cd={},{}
local charge,crossVisible,targetGold=0,true,false
local SKILL_FLASH=.35
local skillCool,skillTotal,skillFlash=0.0,1.0,0.0
local help=false
local C=Draw.colors
-- 三个法术的按键色：左键碎时红、E 冻结蓝、R 回溯黄
local SPELL_COLORS={shatter={255,92,76},freeze={96,160,255},rewind={255,206,96}}
local SPELL_TEXT_COLORS={shatter={255,148,136},freeze={148,196,255},rewind={255,224,140}}
local Layer=UI.Panel:Extend('RuinsPixelHUD')
local function MobileText(text)
    if not Touch.IsEnabled() then return text end
    if mobileLast==text then return mobileResult end
    local t=text:gsub('按左键施放','按住【碎时】蓄力，松手施放'):gsub('按 R 施放','点【回溯】施放')
        :gsub('按 E','点【冻结】'):gsub('按 F 骑乘，Space 起飞','点【上龙】骑乘，再点【起飞】')
        :gsub('%[R 回溯%]','【回溯】'):gsub('按 R','点【回溯】')
        :gsub('%[左键 碎时%]','【碎时】'):gsub('左键碎时','【碎时】')
        :gsub('U 摆家具　 J 家园房屋　 G 锻造　 M 地图','点右上【菜单】摆家具与家园房屋 · 地图')
        :gsub('走到水车旁乘吊篮，前往水榭、客房与茶楼　 M 地图','走到水车旁点吊篮，前往水榭、客房与茶楼')
    mobileLast,mobileResult=text,t
    return t
end
-- 每个缓存槽只保留最新文本；测量与绘制共用 HUD 坐标和12px字体状态，
-- 同时记录 DPR 与整数 Zoom，防止转屏或设备密度变化后沿用旧字宽。
local headingCache,titleCache,objectiveCache,hintCache,messageCache,clockCache={},{},{},{},{},{}
---@param cached table
local function Lines(vg,cached,text,maxWidth,size,touch,mobile)
    local scale=graphics:GetDPR()*Draw.Zoom()
    if cached.valid and cached.vg==vg and cached.text==text and cached.width==maxWidth
        and cached.size==size and cached.touch==touch and cached.scale==scale then
        return cached.lines,cached.widths
    end
    cached.vg,cached.text,cached.width,cached.size,cached.touch,cached.scale=vg,text,maxWidth,size,touch,scale
    if mobile then text=MobileText(text) end
    -- 每个槽复用一个字形边界数组，避免每个前缀或每帧创建对象。
    local bounds=cached.bounds or {}; cached.bounds=bounds
    local fontReady=Draw.TextWidth(vg,'M',size,bounds)>0
    local result,widths,offsets={}, {}, {}
    local line=''
    local lineWidth,lineLeft,lineTop,lineBottom=0,0,-size/2,size/2
    local top,bottom=-size/2,size/2
    local function Append()
        result[#result+1]=line; widths[#widths+1]=lineWidth
        offsets[#offsets+1]=-lineLeft
        top,bottom=math.min(top,lineTop),math.max(bottom,lineBottom)
    end
    local function Measure(t)
        local advance=fontReady and Draw.TextWidth(vg,t,size,bounds) or 0
        local x0=fontReady and math.floor(math.min(0,bounds[1] or 0)) or 0
        local x1=fontReady and math.ceil(math.max(advance,bounds[3] or advance)) or 0
        return x1-x0,x0,fontReady and (bounds[2] or -size/2) or -size/2,
            fontReady and (bounds[4] or size/2) or size/2
    end
    -- CRLF 只算一次换行；末尾显式换行保留最后一个空行。
    text=text:gsub('\r\n','\n'):gsub('\r','\n')
    for _,code in utf8.codes(text) do
        local ch=utf8.char(code)
        if ch=='\n' then
            Append(); line,lineWidth,lineLeft,lineTop,lineBottom='',0,0,-size/2,size/2
        else
            local nextLine=line..ch
            local nextWidth,nextLeft,nextTop,nextBottom=Measure(nextLine)
            if line~='' and nextWidth>maxWidth then
                Append(); line=ch
                lineWidth,lineLeft,lineTop,lineBottom=Measure(ch)
            else
                line,lineWidth,lineLeft,lineTop,lineBottom=nextLine,nextWidth,nextLeft,nextTop,nextBottom
            end
        end
    end
    if text~='' then Append() end
    cached.lines,cached.widths,cached.offsets,cached.top,cached.bottom=result,widths,offsets,top,bottom
    cached.valid=fontReady -- 字体加载失败不缓存；PixelDraw.Font 会节流重试。
    return result,widths
end
local OBJECTIVE_PAD_X,OBJECTIVE_PAD_Y,OBJECTIVE_ACCENT,OBJECTIVE_LINE=12,10,2,16
local objectiveLayout={}
local function ObjectiveSize(vg,width,touch)
    local contentWidth=math.max(12,width-2*OBJECTIVE_PAD_X-OBJECTIVE_ACCENT)
    Lines(vg,headingCache,site,contentWidth,12,touch,false)
    Lines(vg,titleCache,title,contentWidth,12,touch,true)
    Lines(vg,objectiveCache,sub,contentWidth,12,touch,true)
    local y0=math.min(headingCache.top,titleCache.top,objectiveCache.top)
    local y1=math.max(headingCache.bottom,titleCache.bottom,objectiveCache.bottom)
    local step=math.max(OBJECTIVE_LINE,math.ceil((y1-y0+4)/2)*2)
    local count=#headingCache.lines+#titleCache.lines+#objectiveCache.lines
    return 2*OBJECTIVE_PAD_Y+count*step,step,(y0+y1)/2
end
local function ObjectiveRows(vg,cached,color,x,y,step,mid,row)
    for i,line in ipairs(cached.lines) do
        Draw.Text(vg,line,x+cached.offsets[i],y+(row+.5)*step-mid,12,color)
        row=row+1
    end
    return row
end
local function Objective(vg,w,h,s,touch)
    local oh,step,mid=ObjectiveSize(vg,math.min(w<620 and 320 or 230,math.max(0,math.floor((w-s.right-16-(s.left+16))/2)*2)),touch)
    local left,top=Draw.Snap(s.left+16),Draw.Snap(touch and math.max(s.top+56,math.floor((h-oh)*0.36)) or (s.top+16))
    -- 可用宽度向下对齐像素网格，不能向上取整越过右侧安全区。
    local available=math.max(0,math.floor((w-s.right-16-left)/2)*2)
    local baseWidth=math.min(w<620 and 320 or 230,available)
    local height=h-s.bottom-16-top
    local scale=graphics:GetDPR()*Draw.Zoom()
    local c=objectiveLayout
    if not c.valid or c.vg~=vg or c.width~=baseWidth or c.available~=available or c.height~=height
        or c.site~=site or c.title~=title or c.sub~=sub or c.touch~=touch or c.scale~=scale then
        local oh,step,mid=ObjectiveSize(vg,baseWidth,touch)
        local ow=baseWidth
        -- 矮屏优先增加横向空间，再自适应高度。
        -- 不限制高度或行数，不允许静默丢弃任务末尾。
        if oh>height and ow<available then ow=available; oh,step,mid=ObjectiveSize(vg,ow,touch) end
        c.vg,c.width,c.available,c.height,c.site,c.title,c.sub,c.touch,c.scale=vg,baseWidth,available,height,site,title,sub,touch,scale
        c.ow,c.oh,c.step,c.mid=ow,oh,step,mid
        c.valid=headingCache.valid and titleCache.valid and objectiveCache.valid
    end
    local ow,oh,step,mid=c.ow,c.oh,c.step,c.mid
    Draw.Frame(vg,left,top,ow,oh,C.gold,.94,C.gold)
    local x,y=left+OBJECTIVE_PAD_X+OBJECTIVE_ACCENT,top+OBJECTIVE_PAD_Y
    Draw.Save(vg)
    nvgIntersectScissor(vg,x,y,math.max(0,ow-2*OBJECTIVE_PAD_X-OBJECTIVE_ACCENT),oh-2*OBJECTIVE_PAD_Y)
    local row=ObjectiveRows(vg,headingCache,C.gold,x,y,step,mid,0)
    row=ObjectiveRows(vg,titleCache,C.paper,x,y,step,mid,row)
    ObjectiveRows(vg,objectiveCache,C.muted,x,y,step,mid,row)
    Draw.Restore(vg)
    return left,top,ow,oh,available
end
function Layer:Update(dt)
    messageFrame=math.min(3,messageFrame+1)
    if message=='' and hideFrame>0 then hideFrame=hideFrame-1 end
    if input:GetKeyPress(KEY_H) and not Touch.IsEnabled() then help=not help end
end
local function RenderHUD(self,vg)
    if ForgeHidden() or (M.house and M.house.open) then return end
    Draw.Begin(vg,true) -- 全屏准星不继承父 UI 动画的局部变换。
    local w,h,s=Draw.Metrics()
    local touch=Touch.IsEnabled()
    local wheel=package.loaded['ui.WeaponWheel']
    local selecting=wheel and wheel.IsOpen and wheel.IsOpen()
    local preview=not touch and CombatHUD.Preview()
    local left,top,ow,oh,available=Objective(vg,w,h,s,touch)
    local _,clockWidths=Lines(vg,clockCache,clockText,math.max(12,available-24),12,touch,false)
    local cw=96
    for _,width in ipairs(clockWidths) do cw=math.max(cw,math.ceil((width+24)/2)*2) end
    cw=math.min(available,cw)
    local ch=math.max(28,12+#clockCache.lines*16)
    local cx=Draw.Snap(math.max(left,math.min((w-cw)/2,w-s.right-16-cw)))
    local cy=top
    if CombatHUD.HasBoss() then cy=top+48 end
    if touch and cx+cw>w-s.right-280 then cy=math.max(cy,s.top+48) end
    -- 按真实矩形避让，而不是固定断点；宽任务卡和非对称安全区
    -- 同样不能与居中的时钟重叠。
    if cx<left+ow+8 then cy=top+oh+6 end
    if not selecting then
        Draw.Frame(vg,cx,cy,cw,ch,{118,140,156},.94)
        for i,line in ipairs(clockCache.lines) do
            Draw.Text(vg,line,cx+cw/2,cy+ch/2+(i-(#clockCache.lines+1)/2)*16,12,C.gold,NVG_ALIGN_CENTER)
        end
    end
    if crossVisible and not selecting then
        local x,y=math.floor(w/2),math.floor(h/2)
        local c=CombatHUD.Active() and (CombatHUD.Aimed() and SPELL_COLORS.shatter or C.paper) or SPELL_COLORS.shatter
        Draw.Rect(vg,x-1,y-1,2,2,c)
        local gap=CombatHUD.Active() and CombatHUD.CrossGap() or 7
        Draw.Rect(vg,x-1,y-gap-6,2,6,c); Draw.Rect(vg,x-1,y+gap,2,6,c)
        Draw.Rect(vg,x-gap-6,y-1,6,2,c); Draw.Rect(vg,x+gap,y-1,6,2,c)
        if CombatHUD.Active() then CombatHUD.RenderHit(vg,x,y) end
    end
    if not selecting and not preview and not touch and not CombatHUD.Active() then
        for i,b in ipairs(SPELL_BUTTONS) do
            local x,y=Draw.Snap(w/2+(i-2)*78),Draw.Snap(h-s.bottom-62)
            Draw.Button(vg,b,x,y,.92,false,false,false,cool[b.name] or 0,cd[b.name] or 1,b.name=='shatter' and charge or 0)
            Draw.KeyBadge(vg,b.key,x,y+38,SPELL_COLORS[b.name],SPELL_TEXT_COLORS[b.name],.95)
        end
    end
    if not selecting and not preview and not touch and CombatHUD.Active() then
        local list=COMBAT_BUTTONS
        list[1].icon=CombatHUD.Weapon()
        -- Sword: Q = meteor thrust (cooldown mask); right button is the bow's crystal shot.
        local sword=CombatHUD.Weapon()~='bow'
        list[2].key=sword and 'Q' or '右键'
        for i,b in ipairs(list) do
            local x,y=Draw.Snap(w/2+(i-2.5)*78),Draw.Snap(h-s.bottom-62)
            local skill=sword and i==2
            Draw.Button(vg,b,x,y,.92,false,false,false,skill and skillCool or 0,skill and skillTotal or 1,i==1 and CombatHUD.Charge() or 0)
            if skill and skillFlash>0 then
                -- Ready pulse: the frame lights up once as the mask clears.
                local size,a=b.size or 64,skillFlash/SKILL_FLASH
                local bx,by=Draw.Snap(x-size*.5),Draw.Snap(y-size*.5)
                Draw.Rect(vg,bx-1,by-1,size+2,2,C.bright,a)
                Draw.Rect(vg,bx-1,by+size-1,size+2,2,C.bright,a)
                Draw.Rect(vg,bx-1,by+1,2,size-2,C.bright,a)
                Draw.Rect(vg,bx+size-1,by+1,2,size-2,C.bright,a)
            end
            Draw.KeyBadge(vg,b.key,x,y+38,i==1 and C.gold or nil,C.bright,.95)
        end
    end
    local actionHint=CombatHUD.Hint()
    if not actionHint and charge>0 then actionHint=touch and '碎时蓄力 · 松开【碎时】释放' or '碎时蓄力 · 松开左键释放' end
    local shownHint=M.SelectHint(actionHint,MobileText(target),touch and Controls.Hint() or hint)
    if not selecting and not preview and shownHint~='' then
        if touch then
            -- 移动端改小，字号10px，轻量半透胶囊，置于屏幕上方中央（时钟下方），绝不遮挡角色脚下视野
            local hs,widths=Lines(vg,hintCache,shownHint,260,10,true,false)
            local hw=56
            for _,width in ipairs(widths) do hw=math.max(hw,Draw.Snap(width+20)) end
            local hh=math.max(20,8+#hs*13)
            local hx=Draw.Snap((w-hw)/2)
            local hy=Draw.Snap(s.top+46)
            Draw.Rect(vg,hx,hy,hw,hh,{18,24,34},.75)
            Draw.Rect(vg,hx,hy,hw,1,C.gold,.85)
            Draw.Rect(vg,hx,hy+hh-1,hw,1,C.gold,.85)
            Draw.Rect(vg,hx,hy,1,hh,C.gold,.85)
            Draw.Rect(vg,hx+hw-1,hy,1,hh,C.gold,.85)
            for i,line in ipairs(hs) do Draw.Text(vg,line,hx+hw/2,hy+hh/2+(i-(#hs+1)/2)*13,10,C.white,NVG_ALIGN_CENTER) end
        else
            local maxW=math.min(460,w-40)
            local hs,widths=Lines(vg,hintCache,shownHint,maxW-32,12,false,false)
            local hw=72
            for _,width in ipairs(widths) do hw=math.max(hw,Draw.Snap(width+32)) end
            local hh=math.max(28,12+#hs*16)
            local hx=Draw.Snap((w-hw)/2)
            local hy=Draw.Snap(math.max(h-s.bottom-126-hh/2,h/2+40))
            Draw.Frame(vg,hx,hy,hw,hh,C.gold,.94)
            for i,line in ipairs(hs) do Draw.Text(vg,line,hx+hw/2,hy+hh/2+(i-(#hs+1)/2)*16,12,C.white,NVG_ALIGN_CENTER) end
        end
    end
    if not selecting and not preview and (message~='' or hideFrame>0) then
        local maxW=math.max(96,w-s.left-s.right-40)
        local fontSize=touch and 14 or 24
        local ml,widths=Lines(vg,messageCache,displayMessage,maxW-88,fontSize,touch,true)
        local mw=88
        for _,width in ipairs(widths) do mw=math.max(mw,Draw.Snap(width+48)) end
        local step=MESSAGE_STEPS[messageFrame+1]
        mw=math.min(maxW,mw+step)
        local my=Draw.Snap(touch and (s.top+46) or (h*.22))
        local alpha=message=='' and hideFrame/2 or MESSAGE_ALPHA[messageFrame+1]
        Draw.Scroll(vg,(w-mw)/2,my,mw,alpha)
        for i,line in ipairs(ml) do Draw.Text(vg,line,w/2,my+(touch and 26 or 48)+(i-(#ml+1)/2)*(touch and 16 or 26),fontSize,C.brown,NVG_ALIGN_CENTER,alpha) end
    end
    if not selecting and not preview and help and not touch then
        local hx=w-s.right-320
        local lines=M.HelpLines(CombatHUD.Active() and 'combat' or (CombatHUD.Mounted() and 'mounted'
            or (site=='家园小岛' and 'home' or site=='苍翠神木' and 'tree' or 'explore')))
        Draw.NineSlice(vg,'panel_paper',hx,top,304,24+#lines*20,8,.95)
        for i,line in ipairs(lines) do
            Draw.Text(vg,line,hx+16,top+22+(i-1)*20,12,C.brown)
        end
    end
    combatObjective.x,combatObjective.y,combatObjective.h=left,top,oh
    CombatHUD.Render(vg,w,h,s,combatObjective)
    Draw.Finish(vg)
end
function Layer:Render(vg)
    if (M.companionPanel and M.companionPanel.open) or ForgeHidden() then return end
    local depth=Draw.Depth(vg)
    CombatState.Isolated('HUD.Render',CombatState.PerfCall,'hudRebuild',RenderHUD,self,vg)
    Draw.Unwind(vg,depth)
end
-- The panel shares the HUD coordinate system with raw mouse and touch events.
local HouseLayer=UI.Panel:Extend('HomeHouseControls')
local stages={[0]='废墟','一层','两层','三层'}
local panelInk={37,55,56};local panelPaper={236,226,197};local brass={181,148,88}
local function houseLayout()
    local w,h,s=Draw.Metrics()
    local safeW,safeH=w-s.left-s.right,h-s.top-s.bottom
    local width,height=math.min(264,safeW-20),math.min(222,safeH-12)
    return s.left+16,Draw.Snap(s.top+safeH*.47),Draw.Snap(w-s.right-width-10),
        Draw.Snap(s.top+(safeH-height)*.5),width,height
end
local function inBox(x,y,l,t,w,h) return x>=l and x<l+w and y>=t and y<t+h end
local function houseTarget(self,x,y)
    local lx,ly,l,t,w,h=houseLayout()
    if not self.open then
        if inBox(x,y,lx,ly,108,42) then return 'open' end
        return
    end
    if inBox(x,y,l+w-66,t+4,62,40) then return 'close' end
    local bw=math.floor((w-32)/2);local bh=math.floor((h-99)/2)
    for n=0,3 do
        if inBox(x,y,l+12+n%2*(bw+8),t+61+n//2*(bh+6),bw,bh) then return n end
    end
end
function HouseLayer:Close()
    self.contact=nil
    if self.open then self.open=false;self.port.changed(false) end
end
function HouseLayer:Activate(action)
    if action=='close' then self:Close();return end
    if not self.port.available() then self:Close();return end
    if action=='open' then self.open=true;self.message=nil;self.port.changed(true);return end
    if stages[action]==nil then return end
    if self.port.get()==action then self.message='已是'..stages[action];return end
    local ok,why=self.port.set(action)
    if ok then
        self.message='已切换至'..stages[self.port.get()]
    else
        -- The HUD font subset contains 将要. Use it for the occupancy response.
        self.message=type(why)=='string' and why~='' and why:gsub('即将','将要') or '暂不可切换，请稍后再试'
    end
end
function HouseLayer:Key(key,repeatKey)
    if not self.open and (key~=KEY_J or not self.port.available()) then return false end
    if repeatKey then return true end
    if key==KEY_J then self:Activate(self.open and 'close' or 'open')
    elseif key==KEY_ESCAPE then self:Close()
    elseif key>=KEY_0 and key<=KEY_3 then self:Activate(key-KEY_0) end
    return true
end
function HouseLayer:Down(id,x,y)
    if not self.open and not self.port.available() then return false end
    local action=houseTarget(self,x,y)
    if not action and not self.open then return false end
    if not self.contact then self.contact={id=id,x=x,y=y,action=action} end
    return true
end
function HouseLayer:Move(id,x,y)
    local p=self.contact
    if p and p.id==id and (x-p.x)^2+(y-p.y)^2>36 then p.action=nil end
end
function HouseLayer:Up(id,x,y)
    local p=self.contact
    if not p or p.id~=id then return self.open end
    self.contact=nil
    if p.action~=nil and (x-p.x)^2+(y-p.y)^2<=36 and p.action==houseTarget(self,x,y) then self:Activate(p.action) end
    return true
end
function HouseLayer:Render(vg)
    if not self.port.available() then return end
    local lx,ly,l,t,w,h=houseLayout()
    Draw.Begin(vg,true)
    if not self.open then
        Draw.Rect(vg,lx,ly,108,42,panelInk,.94);Draw.Rect(vg,lx,ly,3,42,brass)
        Draw.Text(vg,Touch.IsEnabled() and '家园房屋' or '家园房屋  J',lx+54,ly+21,12,C.paper,NVG_ALIGN_CENTER)
    else
        local current=self.port.get()
        Draw.Rect(vg,l+3,t+4,w,h,C.deep,.55);Draw.Rect(vg,l,t,w,h,brass)
        Draw.Rect(vg,l+2,t+2,w-4,h-4,panelPaper);Draw.Rect(vg,l+2,t+2,w-4,39,panelInk)
        Draw.Text(vg,'家园房屋',l+14,t+21,24,C.paper);Draw.Text(vg,'返回 ×',l+w-12,t+21,12,C.paper,NVG_ALIGN_RIGHT)
        Draw.Text(vg,'当前 · '..(stages[current] or '等待中'),l+14,t+50,12,C.brown)
        local bw=math.floor((w-32)/2);local bh=math.floor((h-99)/2)
        for n=0,3 do
            local x,y=l+12+n%2*(bw+8),t+61+n//2*(bh+6)
            Draw.Rect(vg,x,y,bw,bh,n==current and panelInk or brass)
            Draw.Rect(vg,x+1,y+1,bw-2,bh-2,n==current and panelInk or panelPaper)
            Draw.Text(vg,stages[n],x+bw*.5,y+bh*.5,24,n==current and C.paper or C.brown,NVG_ALIGN_CENTER)
            if not Touch.IsEnabled() then Draw.Text(vg,tostring(n),x+6,y+9,12,n==current and C.gold or C.brown) end
        end
        Draw.Text(vg,self.message or (Touch.IsEnabled() and '点选房屋状态' or '按 0-3 切换 · Esc 返回'),l+14,t+h-15,12,C.brown)
    end
    Draw.Finish(vg)
end
function M.AttachHouse(port)
    local panel=HouseLayer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    panel.port=port;M.root:AddChild(panel);M.house=panel;return panel
end

function M.Build(spells)
    headingCache,titleCache,objectiveCache,hintCache,messageCache,clockCache={},{},{},{},{},{}
    objectiveLayout={}
    if not ready then UI.Init({theme='default-dark',scale=UI.Scale.DEFAULT,
        fonts={{family='sans',weights={normal='Fonts/ArkPixel-12px-zh_hans.ttf',bold='Fonts/ArkPixel-12px-zh_hans.ttf'}}}})
        if UI.Inspector and UI.Inspector.Init then UI.Inspector.Init(UI,{hotkey=KEY_F4}) end
        ready=true
    end
    cd={}
    for _,sp in ipairs(spells) do cd[sp.id]=sp.cooldown end
    M.root=UI.Panel{width='100%',height='100%',pointerEvents='none',children={Layer{width='100%',height='100%',pointerEvents='none'}}}
    UI.SetRoot(M.root,true)
end
function M.SetSite(name) site=name or '时之遗迹' end
function M.SetObjective(t,s) title,sub=t or '',s or '' end
function M.SelectHint(action,aim,pointerHint)
    if action and action~='' then return action end
    if aim and aim~='' then return aim end
    return pointerHint or ''
end
function M.HelpLines(mode)
    if M.helpLines then return M.helpLines[mode] or M.helpLines.explore end
    M.helpLines={
    combat= {'WASD 移动 · Space 跳跃','左键五连/蓄力','剑 Q 重击 · 弓右键强射 · Shift 冲刺','Tab 切武器 / 长按轮盘 · 1/2/3 直选','E 冻结 · R 回溯 · Q 武技','G 锻造（脱战后）· F7 动画预览','F5 伤害数字 · F6 辅助瞄准','F8 传送 · F9 木桩 · F4 UI检查','Shift+F9 触屏开关 · H 隐藏说明'},
    home= {'WASD 移动 · Space 跳跃','U 摆放家具 · R 旋转 · ← → 选家具','J 家园房屋 · G 锻造 · M 地图','Esc 释放鼠标 · H 隐藏说明'},
    tree= {'WASD 移动 · Space 跳跃','走到水车旁按 F 乘吊篮','吊篮可前往水榭 / 客房 / 茶楼','M 地图 · Esc 释放鼠标 · H 隐藏说明'},
    mounted= {'WASD 移动 · 左键/1 持续吐息','Space 起飞/上升 · C 下降','Shift 冲刺 · G 滑翔 · L 降落','B 大招 · F 下龙（着陆后）','Z 远景 · Esc 释放鼠标','H 隐藏说明'},
    explore= {'WASD 移动 · Space 跳跃','按住 Shift 冲刺（耗体力）','左键蓄力碎时 · E 冻结 · R 回溯','Tab 切换 / 长按轮盘 · Q 武技 · G 锻造 · B 背包 · F 上龙','F7 动画预览 · F8 传送 · F9 木桩','F4 UI检查 · Shift+F9 触屏开关','Z 远景 · 按住 T 快进时间','Esc 释放鼠标 · H 隐藏说明'}
    }
    return M.helpLines[mode] or M.helpLines.explore
end
function M.SetClock(t) clockText=t or '' end
function M.SetHint(t) hint=t or '' end
function M.SetMessage(t)
    t=t or ''
    if t==message then return end
    message=t
    if t=='' then hideFrame=2 else displayMessage=t; messageFrame=0; hideFrame=0 end
end
function M.SetTarget(t,obj) target,targetGold=t or '',obj~=nil end
function M.SetCrossVisible(v) crossVisible=v==true end
function M.IsCrossVisible() return crossVisible end
function M.UpdateSlots(c,q) cool,charge=c or EMPTY,q or 0 end
-- Sword Q cooldown for the bottom bar; dt drives the ready pulse.
function M.SetWeaponSkillCooldown(left,total,dt)
    if skillCool>0 and left<=0 then skillFlash=SKILL_FLASH end
    skillCool,skillTotal=math.max(0,left),math.max(.001,total)
    skillFlash=math.max(0,skillFlash-(dt or 0))
end
function M.IsPointerOverUI() return UI.IsPointerOverUI() end
function M.Stop()
    M.house=nil
    site,title,sub='时之遗迹','',''
    headingCache,titleCache,objectiveCache,hintCache,messageCache,clockCache={},{},{},{},{},{}
    objectiveLayout={}
    Draw.Release(); UI.Shutdown(); ready=false
end
return M
