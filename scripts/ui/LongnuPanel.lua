-- 伙伴随行面板：左侧实景 3D 聚焦斯缇希娅 + 右侧半屏模糊暗色遮罩（与关卡 HUD 同源视觉语言）。
-- 无卷轴底板、无像素锯齿贴图：统一采用 ui.HudKit 矢量字体（HudSerif / HudSans / HudCinzel）
-- 与 assets/ui/hud/*.png 高清矢量风图标，自适应全分辨率弹性纵向排布，绝不溢出或留白断层。
local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Glass=require('ui.Glass')
local K=require('ui.HudKit')
local Touch=require('ui.TouchInput')
local Visibility=require('ui.HudVisibility')
local Catalog=require('combat.MaterialCatalog')
local C=K.C
local Panel={}
Panel.__index=Panel

local RUBY,RUBY_HI,RUBY_DEEP={172,46,66},{228,96,114},{92,22,36}
local snap=Draw.Snap
local presets={{'all','全部拾取'},{'exclude_stone','排除普通石料'},{'monster_only','仅怪物素材'}}
local categories={{'basic','基础材料'},{'rare','稀有矿石'},{'monster','怪物专属素材'}}
local rules={inherit='随分类',allow='强制允许',deny='强制排除'}
local nextRule={inherit='allow',allow='deny',deny='inherit'}
local settings={
    pickup='主动拾取周围可达范围内的地面掉落物',
    assist='遇敌时释放灵蝶协助牵制与输出伤害',
}
local toggleIcons={pickup='bag',assist='sword'}
local chipNames={'木料','矿物','石料','兽材'}

local function clock() return GetTime():GetElapsedTime() end
local function contains(b,x,y) return x>=b.x and y>=b.y and x<b.x+b.w and y<b.y+b.h end
local function button(panel,kind,key,x,y,w,h,title)
    local b={kind=kind,key=key,x=snap(x),y=snap(y),w=math.max(8,snap(x+w)-snap(x)),h=math.max(8,snap(y+h)-snap(y)),title=title}
    panel.buttons[#panel.buttons+1]=b
    return b
end

-- 自适应字号与安全截断：保证任何分辨率、任何语言长度下文字绝不溢出容器。
local function fitSize(vg,str,ideal,minSize,family,maxW,spacing)
    if not str or str=='' or maxW<=0 then return minSize end
    local w=K.TextWidth(vg,str,ideal,family,spacing)
    if w<=maxW or w<=0 then return ideal end
    return math.max(minSize,ideal*maxW/w)
end

local function fitText(vg,str,ideal,minSize,family,maxW,spacing)
    if not str or str=='' then return '',ideal end
    if maxW<=4 then return '',minSize end
    local size=fitSize(vg,str,ideal,minSize,family,maxW,spacing)
    if K.TextWidth(vg,str,size,family,spacing)<=maxW then return str,size end
    local ell='…'
    local ew=K.TextWidth(vg,ell,size,family,spacing)
    local out={}
    for _,cp in utf8.codes(str) do
        out[#out+1]=cp
        local candidate=utf8.char(table.unpack(out))
        if K.TextWidth(vg,candidate,size,family,spacing)+ew>maxW then
            out[#out]=nil
            break
        end
    end
    if #out==0 then return '',size end
    return utf8.char(table.unpack(out))..ell,size
end

function Panel:Metrics()
    local sw,sh,safe=Draw.Metrics()
    local aw,ah=sw-safe.left-safe.right,sh-safe.top-safe.bottom
    local veilW
    if sw<sh then
        -- 竖屏保留左侧世界窄窗，右侧遮罩保证文字宽裕可读
        veilW=math.min(sw-safe.left,math.max(264,math.floor(sw*.78)))
    else
        -- 横屏右侧半屏模糊遮罩（约占屏宽 45%，超宽屏按高度温和收敛避免过宽）
        veilW=math.floor(math.min(sw-math.max(180,sw*.42),math.max(300,math.min(sw*.46,sh*.96))))
    end
    veilW=math.max(160,math.min(sw,veilW))
    local usableW=math.max(120,veilW-safe.right)
    local usableH=math.max(120,ah)
    local k=math.max(.68,math.min(usableW/412,math.max(.76,usableH/560)))
    local w=usableW/k
    local h=sh/k
    local left=sw-veilW
    local top=0
    local target=Touch.IsEnabled() and math.ceil(48/(Draw.Zoom()*k)) or 34
    local tiny=usableW<170 or usableH<160
    return left,top,k,w,h,sw,sh,target,tiny,veilW,safe.top/k,safe.bottom/k
end

function Panel:SyncLayout()
    local l,t,k,w,h,sw,sh,q,tiny,veilW,safeTop,safeBot=self:Metrics()
    if self.width~=w or self.height~=h or self.target~=q or self.tiny~=tiny or self.veilW~=veilW then
        self.contact=nil
        self:Layout()
    end
    return l,t,k,w,h,sw,sh
end

function Panel:SetScroll(value)
    self.scroll=snap(math.max(0,math.min(value,self.limit or 0)))
    for _,b in ipairs(self.buttons) do
        if b.row then b.y=b.row-self.scroll end
    end
end

function Panel:Reveal(b)
    if b and b.row then
        if b.y<self.listTop then self:SetScroll(b.row-self.listTop)
        elseif b.y+b.h>self.listBottom then self:SetScroll(b.row+b.h-self.listBottom) end
    end
end

function Panel:Layout()
    self.buttons={}
    self.sections={}
    local _,_,_,w,h,_,_,q,tiny,veilW,safeTop,safeBot=self:Metrics()
    self.width,self.height,self.target,self.tiny,self.veilW=w,h,q,tiny,veilW
    local inner=math.min(w-44,396)
    local PAD=math.max(22,snap((w-inner)*.5))
    inner=w-2*PAD
    local half=snap((inner-10)/2)
    self.padding,self.inner=PAD,inner

    local topBound=math.max(18,(safeTop or 0)+16)
    local botBound=math.max(18,(safeBot or 0)+16)
    local availH=math.max(100,h-topBound-botBound)

    self.limit=0
    if tiny then
        self.headerY,self.listTop,self.listBottom=topBound,topBound,h-botBound
        button(self,'close',nil,w/2-40,h/2-18,80,math.min(q,h*.4),'关闭')
        self.focus=1
        return
    end

    local headerH=math.max(38,q)
    local footerH=math.max(42,q)

    if self.page=='main' then
        local modeH=math.max(q,56)
        local toggleH=math.max(q,54)
        local filterH=math.max(q+34,88)
        local baseBodyH=modeH+18+(20+toggleH+6+toggleH)+18+(20+filterH)
        local baseTotalH=headerH+14+baseBodyH+22+footerH
        local slack=availH-baseTotalH
        local grow=slack>0 and math.min(34,slack*.34) or 0
        local secGap=18+grow*.32
        local rowGap=6+grow*.10
        local footGap=22+grow*.26
        local totalH=headerH+14+modeH+secGap+(20+toggleH+rowGap+toggleH)+secGap+(20+filterH)+footGap+footerH

        local startY=slack>=0 and snap(topBound+(availH-totalH)*.45) or snap(topBound)
        local footerY=slack>=0 and snap(startY+totalH-footerH) or snap(h-botBound-footerH)
        self.headerY=startY
        self.headerLineY=snap(startY+headerH+4)
        self.listX=PAD
        self.listTop=snap(self.headerLineY+10)
        self.listBottom=snap(footerY-10)
        self.footerY=footerY

        local cursor=self.listTop
        local function row(kind,id,x,width,height,title)
            local b=button(self,kind,id,x,cursor,width,height,title)
            b.row=b.y
        end
        local function section(label)
            cursor=cursor+secGap
            self.sections[#self.sections+1]={label=label,y=cursor+7}
            cursor=cursor+20
        end

        row('mode',nil,PAD,inner,modeH,'随行伴战')
        cursor=cursor+modeH
        section('行为配置')
        row('toggle','pickup',PAD,inner,toggleH,'自动代捡素材')
        cursor=cursor+toggleH+rowGap
        row('toggle','assist',PAD,inner,toggleH,'协同作战支援')
        cursor=cursor+toggleH
        section('拾取过滤')
        row('filters',nil,PAD,inner,filterH,'拾取过滤规则')
        cursor=cursor+filterH

        button(self,'recall',nil,PAD,footerY,half,footerH,'回到身边')
        button(self,'morph',nil,PAD+half+10,footerY,inner-half-10,footerH,'化身巨龙')
        button(self,'close',nil,w-PAD-math.max(q,30),startY,math.max(q,30),headerH,'关闭')
        self.limit=slack<0 and math.max(0,snap(cursor+4-self.listBottom)) or 0
    else
        local pillH=math.max(q,36)
        local itemH=math.max(q,40)
        local count=math.min(4,math.max(0,#Catalog.Items-(self.sheet-1)*4))
        local baseBodyH=(20+pillH)+14+(20+pillH)+14+(20+4*itemH+3*4)
        local baseTotalH=headerH+12+baseBodyH+18+footerH
        local slack=availH-baseTotalH
        local grow=slack>0 and math.min(28,slack*.30) or 0
        local secGap=14+grow*.35
        local footGap=18+grow*.30
        local totalH=headerH+12+(20+pillH)+secGap+(20+pillH)+secGap+(20+4*itemH+3*4)+footGap+footerH

        local startY=slack>=0 and snap(topBound+(availH-totalH)*.45) or snap(topBound)
        local footerY=slack>=0 and snap(startY+totalH-footerH) or snap(h-botBound-footerH)
        self.headerY=startY
        self.headerLineY=snap(startY+headerH+4)
        self.listX=PAD
        self.listTop=snap(self.headerLineY+8)
        self.listBottom=snap(footerY-8)
        self.footerY=footerY

        local cursor=self.listTop
        local function row(kind,id,x,width,height,title)
            local b=button(self,kind,id,x,cursor,width,height,title)
            b.row=b.y
        end
        local function section(label,firstSec)
            if not firstSec then cursor=cursor+secGap end
            self.sections[#self.sections+1]={label=label,y=cursor+7}
            cursor=cursor+20
        end
        local function triple(kind,data)
            local gap=8
            local colW=(inner-gap*2)/3
            for i,v in ipairs(data) do row(kind,v[1],PAD+(i-1)*(colW+gap),colW,pillH,v[2]) end
            cursor=cursor+pillH
        end

        button(self,'back',nil,PAD,startY,math.max(q,56),headerH,'返回')
        section('快捷预设',true)
        triple('preset',presets)
        section('材料分类')
        triple('category',categories)
        section('单品例外')
        local first=(self.sheet-1)*4+1
        for i=first,first+count-1 do
            local item=Catalog.Items[i]
            row('item',item.id,PAD,inner,itemH,item.name)
            cursor=cursor+itemH+4
        end
        if self.sheet>1 then button(self,'previous',nil,PAD,footerY,82,footerH,'上页') end
        if self.sheet<math.ceil(#Catalog.Items/4) then
            button(self,'next',nil,w-PAD-82,footerY,82,footerH,'下页')
        end
        button(self,'close',nil,w-PAD-math.max(q,30),startY,math.max(q,30),headerH,'关闭')
        self.limit=slack<0 and math.max(0,snap(cursor+4-self.listBottom)) or 0
    end

    self.compact=self.limit>0
    self:SetScroll(self.scroll or 0)
    self.focus=math.min(self.focus or 1,#self.buttons)
end

function Panel:Progress()
    local elapsed=clock()-(self.closing or self.opened or clock())
    local t=math.max(0,math.min(1,elapsed/.25))
    local ease=t*t*(3-2*t)
    if self.closing then return (self.closeFrom or 1)*(1-ease) end
    local from=self.openFrom or 0
    return self.open and from+(1-from)*ease or 0
end

function Panel:DrawerBounds()
    local l,t,_,_,_,sw,sh,_,_,veilW=self:Metrics()
    local p=self:Progress()
    return l+(sw-l)*(1-p),t,veilW,sh,sw,sh
end

function Panel:SetPage(page)
    local returning=self.page=='filters' and page=='main' and self.opened~=nil
    self.switching=self.page~=nil
    self.page,self.sheet,self.contact=page,1,nil
    self.focus=returning and 4 or 1
    self.scroll=0
    self.entered=clock()
    self:Layout()
    if returning then self:Reveal(self.buttons[self.focus]) end
end

function Panel:Open()
    if self.open or not self.port.near() then return false end
    if self.port.departurePrompt and self.port.departurePrompt() then
        return self.port.startDeparture()
    end
    self.openFrom=self:Progress()
    self.open=true
    self.opened=clock()
    self.closing=nil
    self.closeFrom=nil
    self.recallFailedUntil=0
    self.page,self.keyboard=nil,false
    self:SetPage('main')
    self.port.changed(true)
    return true
end

function Panel:Close(animate)
    if not self.open then return end
    self.closeFrom=animate and self:Progress() or 0
    self.closing=animate and clock() or nil
    self.contact,self.open,self.opened=nil,false,nil
    self.port.changed(false)
end

function Panel:Act(b)
    if not b then return end
    if not self.open then
        if b.kind=='entry' then self:Open() end
        return
    end
    if not self.port.available() then self:Close();return end
    local k,id=b.kind,b.key
    if self.port.morphing and self.port.morphing() and k~='close' then return end
    if k=='close' then
        self:Close(true)
    elseif k=='back' then
        self:SetPage('main')
    elseif k=='filters' then
        self:SetPage('filters')
    elseif k=='mode' then
        self.port.cycle()
    elseif k=='toggle' then
        self.port.toggle(id)
    elseif k=='preset' then
        self.port.preset(id)
    elseif k=='category' then
        self.port.category(id,not self.port.config().categories[id])
    elseif k=='item' then
        self.port.item(id,nextRule[self.port.config().items[id] or 'inherit'])
    elseif k=='previous' then
        self.sheet=math.max(1,self.sheet-1);self:Layout()
    elseif k=='next' then
        self.sheet=math.min(math.ceil(#Catalog.Items/4),self.sheet+1);self:Layout()
    elseif k=='morph' then
        if self.port.mount() then self:Close() end
    elseif k=='recall' then
        if self.port.recall() then self:Close() else self.recallFailedUntil=clock()+1.6 end
    end
end

function Panel:Key(key,repeated)
    if not self.open then return false end
    self:SyncLayout()
    if key==KEY_ESCAPE then
        if self.page=='filters' then self:SetPage('main') else self:Close(true) end
        return true
    end
    if repeated or self.closing or self:Progress()<1 then return true end
    local count=#self.buttons
    if count==0 then return true end
    if key==KEY_TAB or key==KEY_DOWN or key==KEY_RIGHT or key==KEY_UP or key==KEY_LEFT then
        local stay=self.port.config().stay
        if key==KEY_TAB then
            local step=input:GetKeyDown(KEY_SHIFT) and -1 or 1
            repeat
                self.focus=(self.focus-1+step)%count+1
            until not (stay and self.buttons[self.focus].kind=='toggle')
        else
            local from=self.buttons[self.focus]
            local dx=key==KEY_RIGHT and 1 or key==KEY_LEFT and -1 or 0
            local dy=key==KEY_DOWN and 1 or key==KEY_UP and -1 or 0
            local best=math.huge
            for i,to in ipairs(self.buttons) do
                local x=to.x-from.x+(to.w-from.w)/2
                local y=(to.row or to.y)-(from.row or from.y)+(to.h-from.h)/2
                local ahead=x*dx+y*dy
                local score=ahead+3*math.abs(x*dy-y*dx)
                if ahead>0 and score<best and not (stay and to.kind=='toggle') then
                    self.focus,best=i,score
                end
            end
        end
        self:Reveal(self.buttons[self.focus])
        self.keyboard=true
    elseif key==KEY_RETURN or key==KEY_SPACE then
        self.keyboard=true
        if self.buttons[self.focus] then
            self:Act(self.buttons[self.focus])
        end
    end
    return true
end

local function entry()
    local w,h,s=Draw.Metrics()
    local bw=math.min(Touch.IsEnabled() and 156 or 240,w-s.left-s.right)
    return {kind='entry',x=Draw.Snap(s.left+(w-s.left-s.right-bw)/2),
        y=Draw.Snap(s.top+(h-s.top-s.bottom)*.64),w=bw,h=44}
end

function Panel:Hit(x,y)
    if not self.open then
        if self.port.near() then local b=entry();if contains(b,x,y) then return b end end
        return
    end
    local l,t,k=self:SyncLayout()
    x,y=(x-l)/k,(y-t)/k
    if self.closing or self:Progress()<1 or self.switching and clock()-self.entered<.16 then return end
    local stay=self.port.config().stay
    for _,b in ipairs(self.buttons) do
        local visible=not b.row or (y>=self.listTop and y<self.listBottom)
        if visible and contains(b,x,y) and not (stay and b.kind=='toggle') then return b end
    end
end

function Panel:Down(id,x,y)
    if self.contact then return self.open end
    local b=self:Hit(x,y)
    local list=false
    if self.open and self.compact and not self.tiny then
        local l,t,k=self:Metrics()
        local dx,dy=(x-l)/k,(y-t)/k
        list=dx>=0 and dx<self.width and dy>=self.listTop and dy<self.listBottom
    end
    if b or list then
        self.contact={id=id,b=b,x=x,y=y,scroll=list and self.scroll}
        self.keyboard=false
        for i,control in ipairs(self.buttons or {}) do if control==b then self.focus=i;break end end
    end
    return self.open or b~=nil
end

function Panel:Move(id,x,y)
    local c=self.contact
    if c and c.id==id and (math.abs(x-c.x)>8 or math.abs(y-c.y)>8) then
        c.cancelled=true
        if c.scroll then
            local _,_,k=self:Metrics()
            self:SetScroll(c.scroll+(c.y-y)/k)
        end
    end
end

function Panel:Up(id,x,y)
    local c=self.contact
    if not c or c.id~=id then return self.open end
    self:Move(id,x,y)
    self.contact=nil
    local b=self:Hit(x,y)
    if b and c.b and not c.cancelled and b.kind==c.b.kind and b.key==c.b.key then self:Act(b) end
    return true
end

-- ---------------------------------------------------------------- HUD 风格绘制组件
local function chevron(vg,cx,cy,dir,size,color,alpha,width)
    local s=size or 4.5
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx-s*.55*dir,cy-s)
    nvgLineTo(vg,cx+s*.55*dir,cy)
    nvgLineTo(vg,cx-s*.55*dir,cy+s)
    nvgStrokeColor(vg,K.Color(color or C.ivory,alpha or 1))
    nvgStrokeWidth(vg,width or 1.6)
    nvgLineCap(vg,NVG_ROUND);nvgLineJoin(vg,NVG_ROUND)
    nvgStroke(vg)
    nvgLineCap(vg,NVG_BUTT);nvgLineJoin(vg,NVG_MITER)
end

local function chamferFill(vg,x,y,w,h,cut,topCol,botCol,alpha,borderCol,borderAlpha)
    K.ChamferPath(vg,x,y,w,h,cut)
    if botCol then
        local paint=Glass.Paint(vg,x,y,h,topCol,botCol,alpha or 1)
        if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,K.Color(topCol,alpha or 1)) end
    else
        nvgFillColor(vg,K.Color(topCol,alpha or 1))
    end
    nvgFill(vg)
    if borderCol then
        K.ChamferPath(vg,x+.5,y+.5,w-1,h-1,math.max(0,cut-.3))
        nvgStrokeColor(vg,K.Color(borderCol,borderAlpha or .55))
        nvgStrokeWidth(vg,1)
        nvgStroke(vg)
    end
end

local function drawIconBadge(vg,cx,cy,r,iconName,accent,active,disabled)
    local a=disabled and .38 or 1
    if active and not disabled then K.Glow(vg,cx,cy,r*1.35,accent,.22) end
    K.Circle(vg,cx,cy,r,C.ink,.48*a)
    K.Ring(vg,cx,cy,r-.5,1,active and accent or C.dim,(active and .62 or .28)*a)
    K.Icon(vg,iconName,cx,cy,r*1.32,a,disabled and C.dim or (active and C.ivory or C.muted))
end

local function drawSwitch(vg,x,cy,enabled,disabled)
    local sw,sh=38,20
    local y=cy-sh*.5
    local a=disabled and .40 or 1
    local fill=enabled and RUBY or {14,20,34}
    local edge=enabled and C.gold or C.dim
    K.Round(vg,x,y,sw,sh,sh*.5,fill,(enabled and .86 or .55)*a)
    Glass.Stroke(vg,x,y,sw,sh,sh*.5,edge,(enabled and .78 or .40)*a,1)
    local kx=x+(enabled and sw-10 or 10)
    if enabled and not disabled then K.Glow(vg,kx,cy,10,C.goldHi,.28) end
    K.Circle(vg,kx,cy,6.8,C.ivory,a)
    if enabled then K.Diamond(vg,kx,cy,2.2,RUBY,a) end
end

local function drawChip(vg,x,y,w,h,label,decision)
    local accent=decision=='deny' and C.hpLow or decision=='mixed' and C.gold or C.hp
    local bg=decision=='deny' and {84,22,32} or {16,24,42}
    K.Round(vg,x,y,w,h,4,bg,decision=='deny' and .42 or .34)
    Glass.Stroke(vg,x,y,w,h,4,accent,.38,1)
    local cy=y+h*.5
    local shown,fs=fitText(vg,label,11.5,9.5,'sans',w-20)
    local tw=K.TextWidth(vg,shown,fs,'sans')
    local totalW=8+tw
    local startX=x+(w-totalW)*.5
    K.Diamond(vg,startX+2.5,cy,2.8,accent,.95)
    K.Text(vg,shown,startX+8,cy,fs,decision=='deny' and {255,196,192} or C.ivory,NVG_ALIGN_LEFT,1,'sans',1)
end

local function drawSectionHeader(vg,x,y,w,label)
    K.Diamond(vg,x+3.5,y,2.8,C.gold,.9)
    K.Text(vg,label,x+12,y,11.5,C.gold,NVG_ALIGN_LEFT,.92,'sans',1,.6)
    local lw=K.TextWidth(vg,label,11.5,'sans',.6)
    local lx=x+12+lw+10
    if lx<x+w-8 then
        local paint=Glass.HPaint(vg,lx,y,x+w-lx,C.gold,{C.gold[1],C.gold[2],C.gold[3],0},.32)
        nvgBeginPath(vg);nvgRect(vg,lx,y-.5,x+w-lx,1)
        if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,K.Color(C.gold,.2)) end
        nvgFill(vg)
    end
end

local function drawButton(vg,self,b,cfg,i)
    local kind,id,x,y,w,h=b.kind,b.key,b.x,b.y,b.w,b.h
    local cx,cy=x+w*.5,y+h*.5
    local focused=self.keyboard and self.focus==i or self.contact and self.contact.b==b

    if kind=='close' then
        local r=13
        if focused then
            K.Circle(vg,cx,cy,r,{255,255,255},.10)
            K.Ring(vg,cx,cy,r,1,C.gold,.65)
        end
        local col=focused and C.ivory or C.muted
        Glass.Line(vg,cx-5,cy-5,cx+5,cy+5,col,.92,1.6)
        Glass.Line(vg,cx+5,cy-5,cx-5,cy+5,col,.92,1.6)
        return
    elseif kind=='back' then
        if focused then K.Round(vg,x,cy-14,w,28,4,{255,255,255},.08) end
        chevron(vg,x+6,cy,-1,4.8,C.goldHi,1,1.7)
        local shown,fs=fitText(vg,'返回',13.5,11,'sans',w-16)
        K.Text(vg,shown,x+15,cy,fs,C.goldHi,NVG_ALIGN_LEFT,1,'sans',1)
        return
    elseif kind=='mode' then
        local active=not cfg.stay
        local topCol=active and {148,38,58} or {26,38,66}
        local botCol=active and {68,18,32} or {12,18,36}
        chamferFill(vg,x,y,w,h,6,topCol,botCol,.76,active and C.gold or C.muted,focused and .92 or (active and .62 or .35))
        -- 左侧鎏金立柱与 HUD 图标徽章
        K.Rect(vg,x+1,y+7,2.5,h-14,active and C.goldHi or C.dim,.85)
        drawIconBadge(vg,x+28,cy,15,active and 'swap' or 'land',active and C.goldHi or C.freeze,active,false)

        -- 右侧切换提示固定宽度，保证左侧双行文字绝不撞车
        local cueText='切换'
        local cueW=K.TextWidth(vg,cueText,12,'sans')+24
        K.Icon(vg,'swap',x+w-cueW+4,cy,14,.9,C.goldHi)
        K.Text(vg,cueText,x+w-10,cy,12,C.goldHi,NVG_ALIGN_RIGHT,.95,'sans',1)

        local textX=x+52
        local maxTextW=math.max(40,w-52-cueW-12)
        local titleStr=cfg.stay and '原地待命' or '随行伴战'
        local detail=cfg.stay and '驻留当前位置 · 暂停跟随与协战' or '贴身随行'
        if not cfg.stay then
            if cfg.assist then detail=detail..' · 遇敌协战' end
            if cfg.pickup then detail=detail..' · 自动代捡' end
        end
        local tShown,tSize=fitText(vg,titleStr,15.5,12,'serif',maxTextW)
        local dShown,dSize=fitText(vg,detail,11.5,9.5,'sans',maxTextW)
        K.Text(vg,tShown,textX,cy-8.5,tSize,C.ivory,NVG_ALIGN_LEFT,1,'serif',1.4)
        K.Text(vg,dShown,textX,cy+9.5,dSize,active and C.goldHi or C.muted,NVG_ALIGN_LEFT,.88,'sans',1)
        return
    elseif kind=='toggle' then
        local disabled=cfg.stay
        local enabled=cfg[id]
        if focused and not disabled then
            K.Round(vg,x-4,y+1,w+8,h-2,5,{255,255,255},.07)
        end
        Glass.Line(vg,x,y+h-.5,x+w,y+h-.5,C.gold,.14,1)
        drawIconBadge(vg,x+18,cy,14.5,toggleIcons[id] or 'bag',C.gold,enabled,disabled)

        local swLeft=x+w-42
        local textX=x+42
        local maxW=math.max(40,swLeft-textX-12)
        local tShown,tSize=fitText(vg,b.title,14.5,11.5,'sans',maxW)
        local dShown,dSize=fitText(vg,settings[id] or '',11.5,9.5,'sans',maxW)
        K.Text(vg,tShown,textX,cy-8,tSize,disabled and C.dim or C.ivory,NVG_ALIGN_LEFT,1,'sans',1.2)
        K.Text(vg,dShown,textX,cy+9.5,dSize,disabled and C.dim or C.muted,NVG_ALIGN_LEFT,.85,'sans',1)
        drawSwitch(vg,swLeft,cy,enabled,disabled)
        return
    elseif kind=='filters' then
        if focused then
            K.Round(vg,x-4,y,w+8,h,6,{255,255,255},.07)
        end
        local topCy=y+24
        drawIconBadge(vg,x+18,topCy,14.5,'hourglass',C.gold,true,false)
        chevron(vg,x+w-8,topCy,1,4.8,C.gold,.9,1.7)

        local textX=x+42
        local maxW=math.max(40,w-42-22)
        local tShown,tSize=fitText(vg,b.title,14.5,11.5,'sans',maxW)
        local sShown,sSize=fitText(vg,'当前：'..cfg.summary,11.5,9.5,'sans',maxW)
        K.Text(vg,tShown,textX,topCy-8,tSize,C.ivory,NVG_ALIGN_LEFT,1,'sans',1.2)
        K.Text(vg,sShown,textX,topCy+9.5,sSize,C.goldHi,NVG_ALIGN_LEFT,.92,'sans',1)

        local chipGap=7
        local chipW=(w-chipGap*3)/4
        local chipH=24
        local chipY=y+h-chipH-4
        for n,name in ipairs(chipNames) do
            local decision
            if n==1 then decision=cfg.timberAllowed and 'allow' or 'deny'
            elseif n==2 then decision=cfg.groupSummary.rare
            elseif n==3 then decision=cfg.stoneAllowed and 'allow' or 'deny'
            else decision=cfg.groupSummary.monster end
            drawChip(vg,x+(n-1)*(chipW+chipGap),chipY,chipW,chipH,name,decision)
        end
        return
    elseif kind=='item' then
        if focused then K.Round(vg,x-4,y+1,w+8,h-2,4,{255,255,255},.07) end
        Glass.Line(vg,x,y+h-.5,x+w,y+h-.5,C.gold,.13,1)
        local ruleKey=cfg.items[id] or 'inherit'
        local ruleLabel=rules[ruleKey]
        local ruleCol=ruleKey=='allow' and C.hp or ruleKey=='deny' and C.hpLow or C.muted
        local rw=K.TextWidth(vg,ruleLabel,12,'sans')+20

        K.Diamond(vg,x+5,cy,2.6,ruleCol,.9)
        local maxNameW=math.max(40,w-18-rw-8)
        local nShown,nSize=fitText(vg,b.title,14,11,'sans',maxNameW)
        K.Text(vg,nShown,x+15,cy,nSize,C.ivory,NVG_ALIGN_LEFT,1,'sans',1.2)

        K.Round(vg,x+w-rw,cy-10,rw,20,4,{14,20,36},.45)
        Glass.Stroke(vg,x+w-rw,cy-10,rw,20,4,ruleCol,ruleKey=='inherit' and .25 or .55,1)
        K.Text(vg,ruleLabel,x+w-rw*.5,cy,11.5,ruleCol,NVG_ALIGN_CENTER,1,'sans',1)
        return
    else
        -- 预设胶囊 / 分类胶囊 / 底部操作键 / 翻页键
        local active=kind=='morph' or kind=='category' and cfg.categories[id] or kind=='preset' and cfg.preset==id
        local isPrimary=kind=='morph'
        local topCol=isPrimary and {164,44,64} or active and {132,36,54} or {20,30,52}
        local botCol=isPrimary and {96,22,36} or active and {64,18,30} or {10,16,30}
        local borderCol=(active or focused) and C.gold or C.muted
        local borderA=focused and .92 or (active and .72 or .34)
        chamferFill(vg,x,y,w,h,5,topCol,botCol,isPrimary and .88 or (active and .78 or .48),borderCol,borderA)

        local label=kind=='recall' and clock()<self.recallFailedUntil and '附近无安全落点' or b.title
        if kind=='recall' or kind=='morph' then
            local iconName=kind=='morph' and 'dragon' or 'land'
            local maxLabelW=math.max(32,w-42)
            local shown,fs=fitText(vg,label,14,10.5,'sans',maxLabelW)
            local tw=K.TextWidth(vg,shown,fs,'sans')
            local groupW=24+tw
            local gx=cx-groupW*.5
            K.Icon(vg,iconName,gx+9,cy,19,1,isPrimary and C.goldHi or C.ivory)
            local textCol=(kind=='recall' and clock()<self.recallFailedUntil) and C.hpLow or C.ivory
            K.Text(vg,shown,gx+24,cy,fs,textCol,NVG_ALIGN_LEFT,1,'sans',1.2)
            if isPrimary then
                K.Diamond(vg,x+6,cy,2.2,C.goldHi,.85)
                K.Diamond(vg,x+w-6,cy,2.2,C.goldHi,.85)
            end
        else
            local maxLabelW=math.max(24,w-14)
            local shown,fs=fitText(vg,label,12.5,9.5,'sans',maxLabelW)
            K.Text(vg,shown,cx,cy,fs,active and C.ivory or C.muted,NVG_ALIGN_CENTER,1,'sans',1)
        end
    end
end

local Layer=UI.Panel:Extend('CompanionDrawer')
function Layer:Render(vg)
    if Visibility.ForgeHidden('CompanionDrawer') then return end
    local p=self.panel
    local prog=p:Progress()
    if not p.open and prog<=0 then
        p.closing=nil
        if Visibility.CompanionOwnsHUD() or not p.port.near() then return end
        local b=entry()
        K.Begin(vg)
        K.Glass(vg,b.x,b.y,b.w,b.h,6,.92,C.gold,.62)
        local prompt=Touch.IsEnabled() and '伙伴随行' or 'F  伙伴随行   ·   Shift+F  骑乘'
        local story=p.port.departurePrompt and p.port.departurePrompt()
        if story then prompt=(Touch.IsEnabled() and '' or 'F  ')..story end
        local shown,fs=fitText(vg,prompt,13,10.5,'sans',b.w-24)
        K.Text(vg,shown,b.x+b.w*.5,b.y+b.h*.5,fs,C.ivory,NVG_ALIGN_CENTER,1,'sans',1.2)
        K.Finish(vg)
        return
    end

    local _,_,k,w,h=p:SyncLayout()
    local dx,dy,dw,dh=p:DrawerBounds()
    local cfg=p.port.config()
    if cfg.stay and p.buttons[p.focus] and p.buttons[p.focus].kind=='toggle' then p.focus=1 end

    K.Begin(vg)
    -- 1. 右侧半屏实时背景模糊 + 柔和暗色遮罩（无底板、无封闭外框）
    if self.RenderBackdropBlur then Glass.Backdrop(vg,self,dx,dy,dw,dh,0) end
    local feather=math.min(44*k,math.max(0,dx))
    if feather>0 then
        Glass.HGradient(vg,dx-feather,0,feather,dh,{6,10,20,0},{6,10,20,math.floor(150*prog)},1)
    end
    Glass.HGradient(vg,dx,dy,dw,dh,{8,12,24,192},{4,7,15,228},1)
    -- 左侧模糊交界处极淡消隐丝线（不垫底板、无外框感）
    local seamPaint=Glass.Paint(vg,dx,0,dh*.5,{232,192,112,0},C.gold,.15*prog)
    nvgBeginPath(vg);nvgRect(vg,dx,0,1,dh*.5)
    if seamPaint then nvgFillPaint(vg,seamPaint) else nvgFillColor(vg,K.Color(C.gold,.10*prog)) end
    nvgFill(vg)
    local seamBot=Glass.Paint(vg,dx,dh*.5,dh*.5,C.gold,{232,192,112,0},.15*prog)
    nvgBeginPath(vg);nvgRect(vg,dx,dh*.5,1,dh*.5)
    if seamBot then nvgFillPaint(vg,seamBot) else nvgFillColor(vg,K.Color(C.gold,.10*prog)) end
    nvgFill(vg)

    -- 2. 局部逻辑坐标系排版绘制
    Draw.Save(vg)
    nvgTranslate(vg,dx,dy)
    nvgScale(vg,k,k)

    if p.tiny then
        local shown,fs=fitText(vg,'窗口空间不足',14,10,'sans',w-24)
        K.Text(vg,shown,w*.5,h*.5-28,fs,C.ivory,NVG_ALIGN_CENTER,1,'sans',1)
        for i,b in ipairs(p.buttons) do drawButton(vg,p,b,cfg,i) end
    else
        local PAD,inner=p.padding,p.inner
        local closeBtn=p.buttons[#p.buttons]
        local closeLeft=closeBtn and closeBtn.x or (w-PAD-32)
        local hy=p.headerY+(closeBtn and closeBtn.h or 38)*.5

        if p.page=='main' then
            local statusStr=p.port.status()
            local badgeW=math.max(56,K.TextWidth(vg,statusStr,11,'sans')+24)
            local badgeX=closeLeft-badgeW-10
            local statusActive=not cfg.stay
            local badgeAccent=statusActive and RUBY_HI or C.gold
            K.Round(vg,badgeX,hy-10,badgeW,20,10,statusActive and RUBY_DEEP or {18,26,44},.72)
            Glass.Stroke(vg,badgeX,hy-10,badgeW,20,10,badgeAccent,.58,1)
            K.Diamond(vg,badgeX+10,hy,2.4,statusActive and C.hp or C.gold,.95)
            K.Text(vg,statusStr,badgeX+18+(badgeW-24)*.5,hy,11,C.ivory,NVG_ALIGN_CENTER,1,'sans',1)

            K.Gem(vg,PAD+5,hy,3.6,C.gold,1)
            local maxTitleW=math.max(60,badgeX-(PAD+16)-10)
            local tShown,tSize=fitText(vg,'伙伴 · 斯缇希娅',20,14,'serif',maxTitleW)
            K.Text(vg,tShown,PAD+16,hy,tSize,C.ivory,NVG_ALIGN_LEFT,1,'serif',1.6)
            local tw=K.TextWidth(vg,tShown,tSize,'serif')
            local subW=K.TextWidth(vg,'COMPANION',8.5,'latin',1.6)
            if PAD+16+tw+10+subW<badgeX-8 then
                K.Text(vg,'COMPANION',PAD+16+tw+10,hy+1.5,8.5,C.gold,NVG_ALIGN_LEFT,.75,'latin',0,1.6)
            end
        else
            local backBtn=p.buttons[1]
            local titleLeft=backBtn and (backBtn.x+backBtn.w+8) or (PAD+64)
            local maxTitleW=math.max(60,closeLeft-titleLeft-10)
            local tShown,tSize=fitText(vg,'拾取过滤规则',18.5,13,'serif',maxTitleW)
            K.Text(vg,tShown,titleLeft,hy,tSize,C.ivory,NVG_ALIGN_LEFT,1,'serif',1.5)

            local pageText=p.sheet..' / '..math.ceil(#Catalog.Items/4)
            local fy=p.footerY+math.max(42,p.target)*.5
            K.Text(vg,pageText,w*.5,fy,12.5,C.gold,NVG_ALIGN_CENTER,.9,'latin',1,1.2)
        end

        K.Ornament(vg,w*.5,p.headerLineY,inner*.5,.62,C.gold,0)

        -- 中间列表区（自适应不裁剪；超矮触屏自动启用平滑滚动裁剪）
        Draw.Save(vg)
        if p.compact then
            nvgIntersectScissor(vg,0,p.listTop,w,math.max(0,p.listBottom-p.listTop))
        end
        if p.switching then
            local u=math.min(1,(clock()-p.entered)/.16)
            nvgTranslate(vg,(p.page=='main' and -1 or 1)*10*(1-u)^2,0)
            nvgGlobalAlpha(vg,u)
        end
        if p.open and p.limit>0 and input.mouseMoveWheel and input.mouseMoveWheel~=0 then
            p:SetScroll(p.scroll-input.mouseMoveWheel*38)
        end
        for _,sec in ipairs(p.sections) do
            drawSectionHeader(vg,PAD,sec.y-p.scroll,inner,sec.label)
        end
        for i,b in ipairs(p.buttons) do
            if b.row then drawButton(vg,p,b,cfg,i) end
        end
        Draw.Restore(vg)

        K.Ornament(vg,w*.5,p.footerY-10,inner*.5,.38,C.gold,0)
        for i,b in ipairs(p.buttons) do
            if not b.row then drawButton(vg,p,b,cfg,i) end
        end
    end

    Draw.Restore(vg)
    K.Finish(vg)
end

function Panel.Attach(root,port)
    local panel=setmetatable({port=port,open=false},Panel)
    local layer=Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    layer.panel=panel
    root:AddChild(layer)
    return panel
end

return Panel
