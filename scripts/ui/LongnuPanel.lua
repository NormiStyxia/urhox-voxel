local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Touch=require('ui.TouchInput')
local Catalog=require('combat.MaterialCatalog')
local Panel={}
Panel.__index=Panel

local ink={48,62,66}
local muted={81,99,96}
local jade={54,101,91}
local gold={210,166,89}
local rim={169,176,155}
local pale={245,239,218}
local cream={255,248,224}
local rose={139,74,61}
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
local function contains(b,x,y) return x>=b.x and y>=b.y and x<b.x+b.w and y<b.y+b.h end
local function button(panel,kind,key,x,y,w,h,title)
    local b={kind=kind,key=key,x=x,y=y,w=w,h=h,title=title}
    panel.buttons[#panel.buttons+1]=b
    return b
end

local function metrics()
    local w,h,inset=Draw.Metrics()
    local width,height=w-inset.left-inset.right,h-inset.top-inset.bottom
    if width>=height then return Draw.ScrollMetrics() end
    local W,H=190,370
    local u=Draw.PixelToHUD()
    local scale=math.min(width/W,height/H)
    if scale>=u then scale=math.floor(scale/u)*u end
    local x=inset.left+(width-W*scale)/2
    local y=inset.top+(height-H*scale)/2
    return math.floor(x/u+.5)*u,math.floor(y/u+.5)*u,scale,W,H,w,h
end
function Panel:Layout()
    self.buttons={}
    local _,_,_,W=metrics()
    self.narrow=W==190
    local narrow=self.narrow
    if self.page=='main' then
        for i,row in ipairs(modes) do
            local b=button(self,'mode',row[1],28+(i-1)*82,80,78,68,row[2])
            if narrow then b.x,b.y,b.w,b.h=18,62+(i-1)*50,154,45 end
            b.detail=row[3]
            b.icon=row[4]:find('/') and row[4] or 'ui/touch/'..row[4]..'.png'
        end
        button(self,'recall',nil,narrow and 18 or 28,narrow and 268 or 159,narrow and 154 or 111,narrow and 28 or 36,'回到身边')
        button(self,'filters',nil,narrow and 18 or 146,narrow and 302 or 159,narrow and 154 or 206,narrow and 38 or 36,'材料过滤规则 →')
        button(self,'close',nil,narrow and 141 or 311,17,narrow and 31 or 41,21,'关闭')
    else
        button(self,'back',nil,narrow and 18 or 26,16,narrow and 39 or 51,22,'返回')
        for i,row in ipairs(presets) do
            local b=button(self,'preset',row[1],26+(i-1)*83,53,79,20,row[2])
            if narrow then b.x,b.y,b.w,b.h=18+(i-1)%2*79,60+math.floor((i-1)/2)*27,75,24 end
        end
        for i,row in ipairs(categories) do
            local b=button(self,'category',row[1],26+(i-1)*110,90,106,20,row[2])
            if narrow then b.x,b.y,b.w,b.h=18+(i-1)%2*79,134+math.floor((i-1)/2)*26,i==3 and 154 or 75,23 end
        end
        local first=(self.sheet-1)*4+1
        for i=0,3 do
            local item=Catalog.Items[first+i]
            if item then
                local b=button(self,'item',item.id,26+(i%2)*165,137+math.floor(i/2)*27,161,25,item.name)
                if narrow then b.x,b.y,b.w,b.h=18,214+i*32,154,29 end
                b.icon=item.icon
            end
        end
        if self.sheet>1 then button(self,'previous',nil,narrow and 92 or 246,narrow and 188 or 115,24,20,'上页') end
        if self.sheet<math.ceil(#Catalog.Items/4) then button(self,'next',nil,narrow and 148 or 330,narrow and 188 or 115,24,20,'下页') end
    end
    self.focus=1
end
function Panel:SetPage(page)
    self.page,self.sheet,self.contact,self.keyboard=page,1,nil,false
    self.entered=clock()
    self:Layout()
end
function Panel:Open()
    if self.open or not self.port.near() then return false end
    self.open=true
    self.recallFailedUntil=0
    self:SetPage('main')
    self.port.changed(true)
    return true
end
function Panel:Close()
    self.contact=nil
    if not self.open then return end
    self.open=false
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
    local cfg=self.port.config()
    if k=='close' then self:Close()
    elseif k=='back' then self:SetPage('main')
    elseif k=='filters' then self:SetPage('filters')
    elseif k=='mode' then self.port.mode(id)
    elseif k=='recall' then
        if self.port.recall() then self:Close() else self.recallFailedUntil=clock()+2 end
    elseif k=='preset' then self.port.preset(id)
    elseif k=='category' then self.port.category(id,not cfg.categories[id])
    elseif k=='item' then self.port.item(id,nextRule[cfg.items[id] or 'inherit'])
    elseif k=='next' or k=='previous' then
        self.sheet=self.sheet+(k=='next' and 1 or -1)
        self:Layout()
        self.keyboard=false
    end
end
function Panel:Key(key,repeated)
    if not self.open then return false end
    if not repeated then
        if key==KEY_ESCAPE then
            if self.page=='filters' then self:SetPage('main') else self:Close() end
        elseif key==KEY_F then self:Close()
        elseif key==KEY_TAB or key==KEY_RIGHT or key==KEY_DOWN or key==KEY_LEFT or key==KEY_UP then
            local backward=key==KEY_LEFT or key==KEY_UP or (key==KEY_TAB and input:GetKeyDown(KEY_SHIFT))
            if self.keyboard then self.focus=(self.focus-1+(backward and -1 or 1))%#self.buttons+1 end
            self.keyboard=true
        elseif (key==KEY_RETURN or key==KEY_SPACE) and clock()-self.entered>=.16 then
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
    if clock()-self.entered<.16 then return end
    local l,t,k,W=metrics()
    if self.narrow~=(W==190) then self:Layout() end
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
    local frame=(self.keyboard and self.focus==i or self.contact and self.contact.b==b) and gold or active and jade or rim
    Draw.Rect(vg,x,y,w,h,frame)
    Draw.Rect(vg,x+1,y+1,w-2,h-2,active and jade or pale)
    local fg=active and cream or ink
    local center=NVG_ALIGN_CENTER
    if k=='mode' then
        if self.narrow then
            Draw.ImagePixels(vg,b.icon,x+11,y+12)
            Draw.Text(vg,b.title,x+42,y+14,12,fg)
            Draw.Text(vg,b.detail,x+42,y+29,9,active and cream or muted)
        else
            Draw.ImagePixels(vg,b.icon,x+29,y+7)
            Draw.Text(vg,b.title,x+39,y+38,12,fg,center)
            Draw.Text(vg,b.detail,x+39,y+55,8,active and cream or muted,center)
        end
        if active then Draw.Rect(vg,x+4,y+4,4,4,gold) end
    elseif k=='filters' then
        Draw.Text(vg,b.title,x+9,y+11,11,fg)
        Draw.Text(vg,'当前 · '..label(presets,cfg.preset,'自定义'),x+9,y+26,9,fg)
    elseif k=='category' then
        Draw.Rect(vg,x+5,y+math.floor(h/2)-3,7,7,active and cream or muted)
        Draw.Rect(vg,x+6,y+math.floor(h/2)-2,5,5,active and jade or pale)
        if active then Draw.Rect(vg,x+7,y+math.floor(h/2)-1,3,3,cream) end
        Draw.Text(vg,b.title,x+(w+10)/2,y+h/2,9,fg,center)
    elseif k=='item' then
        Draw.ImagePixels(vg,b.icon,x+3,y+2)
        Draw.Text(vg,b.title,x+26,y+12,9,ink)
        local state=cfg.items[id] or 'inherit'
        Draw.Text(vg,rules[state],x+w-6,y+12,8,state=='deny' and rose or state=='allow' and jade or muted,NVG_ALIGN_RIGHT)
    else
        local text=k=='recall' and clock()<self.recallFailedUntil and '附近无安全落点' or b.title
        Draw.Text(vg,text,x+w/2,y+h/2,k=='recall' and 11 or 9,fg,center)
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
        Draw.Text(vg,Touch.IsEnabled() and '随行设置' or 'F 随行设置 · Shift+F 骑乘',b.x+b.w/2,b.y+b.h/2,Touch.IsEnabled() and 16 or 14,cream,NVG_ALIGN_CENTER)
        Draw.Finish(vg)
        return
    end
    local l,t,k,W,H,sw,sh=metrics()
    if p.narrow~=(W==190) then p:Layout() end
    local n=p.narrow
    local cfg=p.port.config()
    Draw.Begin(vg,true)
    Draw.Rect(vg,0,0,sw,sh,Draw.colors.deep,.78)
    nvgTranslate(vg,l,t);nvgScale(vg,k,k)
    Draw.ScrollPaper(vg,W,H,0,W,false)
    if not n then Draw.ImagePixels(vg,'ui/touch/map_scroll.png',251,8,0,128,85,30) end
    Draw.Save(vg);nvgIntersectScissor(vg,15,9,W-30,H-18)
    local a=math.min(1,math.max(0,(clock()-p.entered)/.16))
    nvgTranslate(vg,math.floor((1-a)^2*(p.page=='main' and -18 or 18)+.5),0)
    if p.page=='main' then
        local x=n and 18 or 28
        Draw.Rect(vg,x,17,42,42,rim);Draw.Rect(vg,x+1,18,40,40,pale)
        Draw.ImagePixels(vg,portrait,x+2,19)
        Draw.Text(vg,'龙娘随行',x+51,30,n and 12 or 14,ink)
        Draw.Text(vg,label(modes,cfg.mode,'贴身跟随')..' · '..p.port.status(),x+51,49,n and 8 or 10,jade)
        Draw.Text(vg,'行为模式',n and 18 or 28,69,9,muted)
        Draw.Rect(vg,n and 60 or 72,69,n and 112 or 280,1,rim)
    else
        Draw.Text(vg,'材料过滤规则',n and 66 or 88,27,n and 12 or 14,ink)
        Draw.Text(vg,'快捷预设',n and 18 or 27,n and 50 or 44,9,muted)
        Draw.Text(vg,'分类开关',n and 18 or 27,n and 124 or 82,9,muted)
        Draw.Text(vg,'单品规则',n and 18 or 27,n and 198 or 125,10,ink)
        Draw.Text(vg,p.sheet..' / '..math.ceil(#Catalog.Items/4),n and 132 or 300,n and 198 or 125,9,muted,NVG_ALIGN_CENTER)
        Draw.Text(vg,n and '点按单品切换规则' or '点按材料切换：随分类 / 强制允许 / 强制排除',n and 18 or 27,n and 352 or 198,8,muted)
    end
    for i,b in ipairs(p.buttons) do drawButton(vg,p,b,cfg,i) end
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
