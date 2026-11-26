local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Touch=require('ui.TouchInput')
local Catalog=require('combat.MaterialCatalog')
local Panel={}
Panel.__index=Panel

local ink={49,62,68}
local muted={86,100,98}
local edge={137,151,143}
local paper={226,226,207}
local light={250,244,222}
local line={183,192,180}
local green={46,82,75}
local gold={215,177,102}
local red={134,69,52}
local portrait='ui/touch/longnu_portrait.png'

local modes={
    {'follow','贴身跟随','陪在你身边','glide_s'},
    {'pickup','拾取优先','先收集掉落','ui/materials/amber_silk_20.png'},
    {'assist','战斗协助','协助你作战','sword_s'},
    {'stay','原地待命','在原地等候','land_s'},
}
local presets={{'all','全部拾取'},{'exclude_stone','排除石料'},{'monster_only','仅怪物素材'},{'paused','暂停代捡'}}
local categories={{'basic','基础木料'},{'rare','稀有矿石'},{'monster','怪物专属素材'}}
local rules={inherit='随分类',allow='强制允许',deny='强制排除'}
local nextRule={inherit='allow',allow='deny',deny='inherit'}

local function label(rows,id,default)
    for _,row in ipairs(rows) do if row[1]==id then return row[2] end end
    return default
end
local function clock() return GetTime():GetElapsedTime() end
local function round(n) return math.floor(n+.5) end
local function contains(b,x,y) return x>=b.x and y>=b.y and x<b.x+b.w and y<b.y+b.h end
local function button(panel,kind,key,x,y,w,h,title)
    local b={kind=kind,key=key,x=x,y=y,w=w,h=h,title=title}
    panel.buttons[#panel.buttons+1]=b
    return b
end

local function metrics() return Draw.ScrollMetrics() end

local function chartBorder(vg,W,H)
    local l,r,t,b=17,W-17,31,H-24
    for inset=0,2,2 do
        local color=inset==0 and edge or line
        local x,y=l+inset,t+inset
        local w,h=r-l-inset*2,b-t-inset*2
        Draw.Rect(vg,x,y,w+1,1,color);Draw.Rect(vg,x,y+h,w+1,1,color)
        Draw.Rect(vg,x,y,1,h,color);Draw.Rect(vg,x+w,y,1,h,color)
    end
    -- Keep illustrated cloud corner motifs from map_scroll atlas.
    Draw.ImagePixels(vg,'ui/touch/map_scroll.png',l+3,t+3,0,171,91,40)
    Draw.ImagePixels(vg,'ui/touch/map_scroll.png',r-94,t+3,94,171,91,40)
end

function Panel:Layout()
    self.buttons={}
    local _,_,_,W,H=metrics()
    if self.page=='main' then
        button(self,'close',nil,W-48,13,32,16,'关闭 ×')
        for i,row in ipairs(modes) do
            local b=button(self,'mode',row[1],25+(i-1)*83,44,80,88,row[2])
            b.detail=row[3]
            b.icon=row[4]:find('/') and row[4] or 'ui/touch/'..row[4]..'.png'
        end
        button(self,'recall',nil,25,142,94,24,'回到身边')
        button(self,'filters',nil,125,142,130,24,'材料过滤规则 →')
        button(self,'morph',nil,261,142,94,24,self.port.form()=='human' and '显现龙身' or '化为人形')
    else
        button(self,'back',nil,25,13,44,16,'← 返回')
        button(self,'close',nil,W-48,13,32,16,'关闭 ×')
        for i,row in ipairs(presets) do
            button(self,'preset',row[1],25+(i-1)*83,42,80,18,row[2])
        end
        for i,row in ipairs(categories) do
            button(self,'category',row[1],25+(i-1)*111,70,108,18,row[2])
        end
        local first=(self.sheet-1)*4+1
        for i=0,3 do
            local item=Catalog.Items[first+i]
            if item then
                local b=button(self,'item',item.id,25+(i%2)*168,98+math.floor(i/2)*24,164,21,item.name)
                b.icon=item.icon
            end
        end
        if self.sheet>1 then button(self,'previous',nil,25,152,42,16,'上页') end
        if self.sheet<math.ceil(#Catalog.Items/4) then button(self,'next',nil,73,152,42,16,'下页') end
    end
    self.focus=math.min(self.focus or 1,#self.buttons)
end

function Panel:Progress()
    if not self.opened then return 0 end
    return Draw.ScrollProgress(clock()-(self.closing or self.opened),self.closing~=nil,self.closeFrom)
end

function Panel:SetPage(page)
    self.page,self.sheet,self.contact,self.keyboard=page,1,nil,false
    self.focus=1
    self.entered=clock()
    self:Layout()
end

function Panel:Open()
    if self.open or not self.port.near() then return false end
    self.open=true
    self.opened=clock()
    self.closing=nil
    self.closeFrom=nil
    self.recallFailedUntil=0
    self:SetPage('main')
    self.port.changed(true)
    return true
end

function Panel:Close()
    self.contact=nil
    self.open=false
    self.closing=nil
    self.opened=nil
    self.closeFrom=nil
    self.port.changed(false)
end

function Panel:Dismiss()
    if not self.open or self.closing then return end
    self.closeFrom=self:Progress()
    self.closing=clock()
    self.contact=nil
end

function Panel:StepClosing()
    if not self.closing or not self.open then return false end
    if self:Progress()<=0 then
        self:Close()
        return false
    end
    return true
end

function Panel:Act(b)
    if not b then return end
    if not self.open then
        if b.kind=='entry' then self:Open() end
        return
    end
    if not self.port.available() then self:Close(true);return end
    local k,id=b.kind,b.key
    local cfg=self.port.config()
    if k=='close' then
        self:Close(true)
    elseif k=='back' then
        self:SetPage('main')
    elseif k=='filters' then
        self:SetPage('filters')
    elseif k=='mode' then
        self.port.mode(id)
    elseif k=='preset' then
        self.port.preset(id)
    elseif k=='category' then
        self.port.category(id,not cfg.categories[id])
    elseif k=='item' then
        self.port.item(id,nextRule[cfg.items[id] or 'inherit'])
    elseif k=='previous' then
        self.sheet=math.max(1,self.sheet-1);self:Layout()
    elseif k=='next' then
        self.sheet=math.min(math.ceil(#Catalog.Items/4),self.sheet+1);self:Layout()
    elseif k=='morph' then
        if self.port.morph(self.port.form()=='human' and 'dragon' or 'human') then self:Close() end
    elseif k=='recall' then
        if self.port.recall() then self:Close() else self.recallFailedUntil=clock()+1.6 end
    end
end

function Panel:Key(key,repeated)
    if not self.open then return false end
    if key==KEY_ESCAPE then
        if self.page=='filters' then self:SetPage('main') else self:Close(true) end
        return true
    end
    if repeated then return true end
    local count=#self.buttons
    if count==0 then return true end
    if key==KEY_TAB or key==KEY_DOWN or key==KEY_RIGHT then
        self.focus=(self.focus%count)+1;self.keyboard=true
    elseif key==KEY_UP or key==KEY_LEFT then
        self.focus=((self.focus-2+count)%count)+1;self.keyboard=true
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
    local l,t,k=metrics()
    x,y=(x-l)/k,(y-t)/k
    for _,b in ipairs(self.buttons) do if contains(b,x,y) then return b end end
end

function Panel:Down(id,x,y)
    if self.contact then return self.open end
    local b=self:Hit(x,y)
    if b then self.contact={id=id,b=b,x=x,y=y};self.keyboard=false end
    return self.open or b~=nil
end

function Panel:Move(id,x,y)
    local c=self.contact
    if c and c.id==id and (math.abs(x-c.x)>8 or math.abs(y-c.y)>8) then c.cancelled=true end
end

function Panel:Up(id,x,y)
    local c=self.contact
    if not c or c.id~=id then return self.open end
    self:Move(id,x,y)
    self.contact=nil
    local b=self:Hit(x,y)
    if b and not c.cancelled and b.kind==c.b.kind and b.key==c.b.key then self:Act(b) end
    return true
end

local function drawButton(vg,self,b,cfg,i)
    local k,id,x,y,w,h=b.kind,b.key,b.x,b.y,b.w,b.h
    local active=(k=='mode' and cfg.mode==id) or (k=='preset' and cfg.preset==id)
        or (k=='category' and cfg.categories[id]) or k=='filters'
    local frame=(self.keyboard and self.focus==i or self.contact and self.contact.b==b) and gold or active and green or edge
    Draw.Rect(vg,x,y,w,h,frame)
    Draw.Rect(vg,x+1,y+1,w-2,h-2,active and green or paper)
    local fg=active and light or ink
    local center=NVG_ALIGN_CENTER
    if k=='mode' then
        Draw.ImagePixels(vg,b.icon,x+round(w*.5-8),y+11)
        Draw.Text(vg,b.title,x+w*.5,y+42,5.5,fg,center)
        Draw.Text(vg,b.detail,x+w*.5,y+64,4.5,active and light or muted,center)
        if active then
            Draw.Rect(vg,x+2,y+2,4,4,gold)
            Draw.Rect(vg,x+w-6,y+2,4,4,gold)
        end
    elseif k=='filters' then
        Draw.Text(vg,b.title,x+10,y+9,5.5,ink)
        Draw.Text(vg,'当前 · '..label(presets,cfg.preset,'自定义'),x+10,y+17,4.5,green)
    elseif k=='category' then
        Draw.Rect(vg,x+6,y+5,8,8,active and green or muted)
        Draw.Rect(vg,x+7,y+6,6,6,active and green or paper)
        if active then Draw.Rect(vg,x+8,y+7,4,4,light) end
        Draw.Text(vg,b.title,x+w*.5+5,y+h*.5,5,fg,center)
    elseif k=='item' then
        Draw.ImagePixels(vg,b.icon,x+3,y+2)
        Draw.Text(vg,b.title,x+22,y+11,5,ink)
        local state=cfg.items[id] or 'inherit'
        Draw.Text(vg,rules[state],x+w-6,y+11,4.5,state=='deny' and red or state=='allow' and green or muted,NVG_ALIGN_RIGHT)
    else
        local text=k=='recall' and clock()<self.recallFailedUntil and '附近无安全落点' or b.title
        Draw.Text(vg,text,x+w*.5,y+h*.5,5,fg,center)
    end
end

local Layer=UI.Panel:Extend('RuinsLongnuScroll')
function Layer:Render(vg)
    local p=self.panel
    if not p.open then
        if not p.port.near() then return end
        local b=entry()
        Draw.Begin(vg,true)
        Draw.Rect(vg,b.x,b.y,b.w,b.h,gold)
        Draw.Rect(vg,b.x+2,b.y+2,b.w-4,b.h-4,ink)
        Draw.Text(vg,Touch.IsEnabled() and '随行交谈' or 'F 随行交谈 · Shift+F 骑乘',b.x+b.w/2,b.y+b.h/2,10,light,NVG_ALIGN_CENTER)
        Draw.Finish(vg)
        return
    end
    p:StepClosing()
    if not p.open then return end
    local l,t,k,W,H,sw,sh=metrics()
    p:Layout()
    local cfg=p.port.config()
    local prog=p:Progress()
    local left,right=Draw.ScrollBounds(W,prog)

    Draw.Begin(vg,true)
    -- Dark backdrop mask fading with scroll progress
    Draw.Rect(vg,0,0,sw,sh,Draw.colors.deep,0.65*math.min(1,prog))

    -- Scroll paper unrolling from center
    Draw.Save(vg);nvgTranslate(vg,l,t);nvgScale(vg,k,k)
    Draw.ScrollPaper(vg,W,H,left,right,false)

    -- Scissor clip to unrolled paper window
    Draw.Save(vg);nvgIntersectScissor(vg,left+12,0,math.max(0,right-left-24),H)
    chartBorder(vg,W,H)

    if p.page=='main' then
        Draw.Rect(vg,25,12,20,20,edge);Draw.Rect(vg,26,13,18,18,paper)
        Draw.ImagePixels(vg,portrait,25,12,0,0,20,20)
        Draw.Text(vg,'龙娘随行',50,22,6,ink)
        Draw.Text(vg,label(modes,cfg.mode,'贴身跟随')..' · '..p.port.status(),92,22,4.5,green)
        Draw.Text(vg,'靠近按 F 开启交互 · 受到攻击或进战自动收起',25,180,4.5,muted)
    else
        Draw.Text(vg,'材料过滤规则',76,21,6,ink)
        Draw.Text(vg,'快捷预设',25,34,4.5,muted)
        Draw.Text(vg,'大类开关',25,62,4.5,muted)
        Draw.Text(vg,'单品微调（点击切换状态）',25,90,4.5,muted)
        Draw.Text(vg,p.sheet..' / '..math.ceil(#Catalog.Items/4),354,90,4.5,muted,NVG_ALIGN_RIGHT)
        Draw.Text(vg,'随分类：遵循大类 · 允许：必定拾取 · 排除：绝不拾取',124,160,4.5,muted)
    end

    for i,b in ipairs(p.buttons) do drawButton(vg,p,b,cfg,i) end

    Draw.Restore(vg)
    Draw.Restore(vg)
    Draw.Finish(vg)
end

function Panel.Attach(root,port)
    local panel=setmetatable({port=port,open=false},Panel)
    local layer=Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    layer.panel=panel
    root:AddChild(layer)
    return panel
end

return Panel
