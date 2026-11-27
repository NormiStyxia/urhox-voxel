local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Glass=require('ui.Glass')
local Touch=require('ui.TouchInput')
local Catalog=require('combat.MaterialCatalog')
local Panel={}
Panel.__index=Panel

local BACK,EDGE={16,15,20,225},{180,142,70,180}
local WHITE,MUTED,GOLD={249,242,232},{195,183,177},{221,188,127}
local CRIMSON,ROSE={150,45,64},{210,104,123}
local SURFACE,LINE={43,37,44},{96,82,87}
local snap=Draw.Snap
local WIDTH,PAD=416,22
local presets={{'all','全部拾取'},{'exclude_stone','排除普通石料'},{'monster_only','仅怪物素材'}}
local categories={{'basic','基础材料'},{'rare','稀有矿石'},{'monster','怪物专属素材'}}
local rules={inherit='随分类',allow='强制允许',deny='强制排除'}
local nextRule={inherit='allow',allow='deny',deny='inherit'}

local function clock() return GetTime():GetElapsedTime() end
local function contains(b,x,y) return x>=b.x and y>=b.y and x<b.x+b.w and y<b.y+b.h end
local function button(panel,kind,key,x,y,w,h,title)
    local b={kind=kind,key=key,x=snap(x),y=snap(y),w=snap(x+w)-snap(x),h=snap(y+h)-snap(y),title=title}
    panel.buttons[#panel.buttons+1]=b
    return b
end

function Panel:Metrics()
    local sw,sh,safe=Draw.Metrics()
    local aw,ah=sw-safe.left-safe.right,sh-safe.top-safe.bottom
    local margin=math.min(24,math.floor(math.min(aw,ah)*.034))
    -- On portrait phones retain a strip of world while keeping touch rows readable.
    local width=math.min(aw-2*margin,math.max(aw*.39,math.min(268,aw*.72)))
    local k=width/WIDTH
    local h=math.floor((ah-2*margin)/k)
    local target=Touch.IsEnabled() and math.ceil(48/(Draw.Zoom()*k)) or 34
    return sw-safe.right-margin-width,safe.top+margin,k,WIDTH,h,sw,sh,target,h<target*2+32 or width<110
end

function Panel:SyncLayout()
    local l,t,k,w,h,sw,sh,q,tiny=self:Metrics()
    if self.width~=w or self.height~=h or self.target~=q or self.tiny~=tiny then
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
    local _,_,_,w,h,_,_,q,tiny=self:Metrics()
    self.width,self.height,self.target,self.tiny=w,h,q,tiny
    local inner=w-2*PAD
    local half=snap((inner-8)/2)
    self.sections={}
    self.listX,self.listTop=PAD,math.max(64,q+16)
    local cursor=self.listTop+8
    local function row(kind,id,x,width,height,title)
        local b=button(self,kind,id,x,cursor,width,height,title)
        b.row=b.y
    end
    local function section(label)
        cursor=cursor+12
        self.sections[#self.sections+1]={label=label,y=cursor+8}
        cursor=cursor+26
    end
    local function triple(kind,data)
        local width=(inner-12)/3
        local height=math.max(38,q)
        for i,v in ipairs(data) do row(kind,v[1],PAD+(i-1)*(width+6),width,height,v[2]) end
        cursor=cursor+height+4
    end
    local footer=math.max(44,q)
    self.listBottom=h-PAD-footer-16
    self.limit=0
    if tiny then
        self.buttons={}
        button(self,'close',nil,w/2-40,h/2,80,math.min(q,h*.4),'关闭')
        self.focus=1
        return
    end
    if self.page=='main' then
        local modeH=math.max(q,48)
        row('mode',nil,PAD,inner,modeH,'随行伴战')
        cursor=cursor+modeH+8
        section('行为配置')
        local toggleH=math.max(q,62)
        row('toggle','pickup',PAD,inner,toggleH,'自动代捡素材')
        cursor=cursor+toggleH+6
        row('toggle','assist',PAD,inner,toggleH,'协同作战支援')
        cursor=cursor+toggleH+8
        section('拾取设置')
        row('filters',nil,PAD,inner,104,'拾取过滤规则')
        cursor=cursor+104
        button(self,'recall',nil,PAD,h-PAD-footer,half,footer,'回到身边')
        button(self,'morph',nil,PAD+half+8,h-PAD-footer,inner-half-8,footer,'化身巨龙')
    else
        button(self,'back',nil,10,8,math.max(q,40),self.listTop-16,'返回')
        section('快捷预设')
        triple('preset',presets)
        section('材料分类')
        triple('category',categories)
        section('单品例外')
        local first=(self.sheet-1)*4+1
        local itemH=math.max(q,42)
        for i=first,math.min(first+3,#Catalog.Items) do
            local item=Catalog.Items[i]
            row('item',item.id,PAD,inner,itemH,item.name)
            cursor=cursor+itemH+4
        end
        if self.sheet>1 then button(self,'previous',nil,PAD,h-PAD-footer,88,footer,'上页') end
        if self.sheet<math.ceil(#Catalog.Items/4) then
            button(self,'next',nil,w-PAD-88,h-PAD-footer,88,footer,'下页')
        end
    end
    button(self,'close',nil,w-PAD-math.max(q,36)+8,8,math.max(q,36),self.listTop-16,'关闭')
    self.limit=math.max(0,snap(cursor+6-self.listBottom))
    self.compact=self.limit>0
    self:SetScroll(self.scroll or 0)
    self.focus=math.min(self.focus or 1,#self.buttons)
end

function Panel:Progress()
    local elapsed=clock()-(self.closing or self.opened or clock())
    local t=math.max(0,math.min(1,elapsed/.25))
    local ease=t*t*(3-2*t)
    if self.closing then return self.closeFrom*(1-ease) end
    return self.open and self.openFrom+(1-self.openFrom)*ease or 0
end

function Panel:DrawerBounds()
    local l,t,k,w,h,sw,sh=self:Metrics()
    return l+(sw-l)*(1-self:Progress()),t,w*k,h*k,sw,sh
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
    local bw=math.min(Touch.IsEnabled() and 150 or 226,w-s.left-s.right)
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
        list=dx>=self.listX and dx<self.width-12 and dy>=self.listTop and dy<self.listBottom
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

local function text(vg,value,x,y,size,color,align)
    Glass.Text(vg,value,x,y,size,color,align,1,0,'ui')
end

local function box(vg,x,y,w,h,fill,edge,r)
    Glass.Round(vg,x,y,w,h,r or 5,fill)
    if edge then Glass.Stroke(vg,x,y,w,h,r or 5,edge) end
end

local function chevron(vg,x,y,dir,color)
    Glass.Line(vg,x-3*dir,y-5,x+2*dir,y,color,1,1.4)
    Glass.Line(vg,x+2*dir,y,x-3*dir,y+5,color,1,1.4)
end

local settings={
    pickup='主动拾取周围可达范围内的地面掉落物',
    assist='遇敌时释放灵蝶协助牵制与输出伤害',
}
local summaryLabels={allow='拾取',mixed='部分',deny='排除'}
local chipLabels={basic='基础',rare='矿石',monster='怪物'}
local DEEP_RED={97,35,48}
local function drawButton(vg,self,b,cfg,i)
    local k,id,x,y,w,h=b.kind,b.key,b.x,b.y,b.w,b.h
    local cx,cy=x+w/2,y+h/2
    local focus=self.keyboard and self.focus==i or self.contact and self.contact.b==b
    if k=='close' then
        Glass.Line(vg,cx-5,cy-5,cx+5,cy+5,MUTED,1,1.5)
        Glass.Line(vg,cx+5,cy-5,cx-5,cy+5,MUTED,1,1.5)
    elseif k=='back' then
        chevron(vg,cx,cy,-1,GOLD)
    elseif k=='mode' then
        box(vg,x,y,w,h,CRIMSON,ROSE)
        text(vg,cfg.stay and '原地待命' or '随行伴战',x+16,cy,18,WHITE)
        local ax=x+w-52
        nvgBeginPath(vg)
        nvgArc(vg,ax,cy,5,-.3,math.pi*1.6,NVG_CW)
        nvgStrokeColor(vg,Glass.Color(WHITE,.9));nvgStrokeWidth(vg,1.2);nvgStroke(vg)
        Glass.Poly(vg,WHITE,.9,ax+1,cy-8,ax+5,cy-5,ax,cy-3)
        text(vg,'切换',x+w-16,cy,12,WHITE,NVG_ALIGN_RIGHT)
    elseif k=='toggle' then
        local enabled=cfg[id]
        box(vg,x,y,w,h,SURFACE,LINE)
        text(vg,b.title,x+14,cy-9,16,cfg.stay and MUTED or WHITE)
        text(vg,settings[id],x+14,cy+12,12,MUTED)
        local trackX=x+w-52
        Glass.Round(vg,trackX,cy-9,36,18,9,cfg.stay and LINE or enabled and CRIMSON or BACK)
        Glass.Stroke(vg,trackX,cy-9,36,18,9,cfg.stay and MUTED or enabled and ROSE or LINE,.85)
        Glass.Circle(vg,trackX+(enabled and 26 or 10),cy,6.5,cfg.stay and MUTED or WHITE)
    elseif k=='filters' then
        box(vg,x,y,w,h,SURFACE,EDGE)
        text(vg,b.title,x+14,y+20,16,GOLD)
        text(vg,'当前：'..cfg.summary,x+14,y+46,14,WHITE)
        chevron(vg,x+w-18,y+44,1,MUTED)
        local chipW=(w-40)/3
        for n,v in ipairs(categories) do
            local decision=cfg.groupSummary[v[1]]
            local allow=decision=='allow'
            local left=x+14+(n-1)*(chipW+6)
            box(vg,left,y+h-35,chipW,22,allow and SURFACE or DEEP_RED,allow and LINE or CRIMSON,11)
            text(vg,chipLabels[v[1]]..' · '..summaryLabels[decision],left+chipW/2,y+h-24,11,allow and MUTED or WHITE,NVG_ALIGN_CENTER)
        end
    elseif k=='item' then
        Glass.Line(vg,x,y+h-1,x+w,y+h-1,LINE,.6)
        text(vg,b.title,x+10,cy,15,WHITE)
        text(vg,rules[cfg.items[id] or 'inherit'],x+w-12,cy,13,cfg.items[id] and GOLD or MUTED,NVG_ALIGN_RIGHT)
    else
        local active=k=='morph' or k=='category' and cfg.categories[id] or k=='preset' and cfg.preset==id
        box(vg,x,y,w,h,active and CRIMSON or SURFACE,active and ROSE or LINE)
        local label=k=='recall' and clock()<self.recallFailedUntil and '附近无安全落点' or b.title
        text(vg,label,cx,cy,(k=='morph' or k=='recall') and 16 or 14,WHITE,NVG_ALIGN_CENTER)
    end
    if focus and not (k=='toggle' and cfg.stay) then Glass.Stroke(vg,x,y,w,h,5,GOLD,1,1.5) end
end

local Layer=UI.Panel:Extend('CompanionDrawer')
function Layer:Render(vg)
    local p=self.panel
    local progress=p:Progress()
    if not p.open and progress<=0 then
        p.closing=nil
        if not p.port.near() then return end
        local b=entry()
        Glass.Begin(vg)
        box(vg,b.x,b.y,b.w,b.h,BACK,EDGE)
        text(vg,Touch.IsEnabled() and '伙伴随行' or 'F  伙伴随行   ·   Shift+F  骑乘',b.x+b.w/2,b.y+b.h/2,14,WHITE,NVG_ALIGN_CENTER)
        Glass.Finish(vg)
        return
    end

    local _,_,k,w,h=p:SyncLayout()
    local x,y=p:DrawerBounds()
    local cfg=p.port.config()
    if cfg.stay and p.buttons[p.focus] and p.buttons[p.focus].kind=='toggle' then p.focus=1 end
    Glass.Begin(vg)
    Glass.Backdrop(vg,self,x,y,w*k,h*k,7*k)
    nvgTranslate(vg,x,y)
    nvgScale(vg,k,k)
    box(vg,0,0,w,h,BACK,EDGE,7)
    local main=p.page=='main'
    if not p.tiny then
        local hy=p.listTop/2
        Glass.Line(vg,PAD,p.listTop-4,w-PAD,p.listTop-4,LINE,.8)
        if main then
            text(vg,'伙伴设置 · 龙娘',PAD,hy,21,WHITE)
            box(vg,PAD+158,hy-10,59,20,DEEP_RED,CRIMSON,10)
            text(vg,cfg.stay and '待命中' or '随行中',PAD+187,hy,12,WHITE,NVG_ALIGN_CENTER)
        else
            text(vg,'拾取过滤规则',p.buttons[1].x+p.buttons[1].w+8,hy,20,WHITE)
            text(vg,p.sheet..' / '..math.ceil(#Catalog.Items/4),w/2,(p.listBottom+h-PAD)/2+8,13,MUTED,NVG_ALIGN_CENTER)
        end
        Draw.Save(vg)
        nvgIntersectScissor(vg,PAD-1,p.listTop,w-PAD*2+2,p.listBottom-p.listTop)
        if p.switching then
            local u=math.min(1,(clock()-p.entered)/.16)
            nvgTranslate(vg,(main and -1 or 1)*10*(1-u)^2,0)
            nvgGlobalAlpha(vg,u)
        end
        if p.open and p.limit>0 and input.mouseMoveWheel and input.mouseMoveWheel~=0 then
            p:SetScroll(p.scroll-input.mouseMoveWheel*38)
        end
        for _,section in ipairs(p.sections) do
            text(vg,section.label,PAD,section.y-p.scroll,12,MUTED)
        end
        for i,b in ipairs(p.buttons) do if b.row then drawButton(vg,p,b,cfg,i) end end
        Draw.Restore(vg)
        Glass.Line(vg,PAD,p.listBottom+5,w-PAD,p.listBottom+5,LINE,.65)
    end
    for i,b in ipairs(p.buttons) do if not b.row then drawButton(vg,p,b,cfg,i) end end
    Glass.Finish(vg)
end

function Panel.Attach(root,port)
    local panel=setmetatable({port=port,open=false},Panel)
    local layer=Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    layer.panel=panel
    root:AddChild(layer)
    return panel
end

return Panel
