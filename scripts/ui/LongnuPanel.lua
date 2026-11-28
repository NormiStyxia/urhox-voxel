local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Touch=require('ui.TouchInput')
local Visibility=require('ui.HudVisibility')
local Catalog=require('combat.MaterialCatalog')
local Panel={}
Panel.__index=Panel

local INK,MUTED={38,30,27},{85,74,58}
local PAPER,CREAM={234,231,214},{255,248,224}
local GOLD,BRASS={126,91,42},{214,175,101}
local CRIMSON,WINE={150,45,64},{88,27,41}
local GREEN={53,87,68}
local snap=Draw.Snap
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
    -- Layout units have an integer physical pixel pitch, including on high-DPI screens.
    local pixel=Draw.PixelToHUD()
    local k=pixel*math.max(1,math.floor(1/pixel+.5))
    local room=math.floor(aw/k)
    local height=math.floor(ah/k)
    local scale=math.max(2,math.floor(math.min((height-24)/224,room*.72/175)))
    -- 横向拉宽至 340~360dp，内部空间充裕大气
    local baseW=math.min(175,math.floor(room*.48/scale))
    local width=baseW*scale
    local h=math.min(224*scale,2*math.floor((height-16)/2))
    -- 往左移：留出舒适的右侧安全呼吸边距 (至少 48dp)，绝不贴在屏幕最右边缘！
    local rightMargin=math.max(48,math.floor(room*.08))
    local left=math.floor((sw-safe.right-(width+rightMargin)*k)/pixel+.5)*pixel
    local top=math.floor((safe.top+(ah-h*k)/2)/pixel+.5)*pixel
    local target=Touch.IsEnabled() and math.ceil(48/(Draw.Zoom()*k)) or 28
    return left,top,k,width,h,sw,sh,target,width<230 or h<200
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
    self.paperScale=math.max(2,math.ceil(w/175))
    local rim=self.paperScale*14+6
    local PAD=w>=320 and 42 or 30
    self.padding=PAD
    local inner=w-2*PAD
    local half=snap((inner-8)/2)
    self.sections={}
    self.listX,self.listTop=PAD,rim+math.max(38,q)+6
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
    self.listBottom=h-rim-footer-12
    self.limit=0
    if tiny then
        self.buttons={}
        button(self,'close',nil,w/2-40,h/2,80,math.min(q,h*.4),'关闭')
        self.focus=1
        return
    end
    if self.page=='main' then
        local modeH=math.max(q,48)
        row('mode',nil,PAD,inner,modeH,'随行伴战状态')
        cursor=cursor+modeH+8
        section('行为配置')
        local toggleH=math.max(q,50)
        row('toggle','pickup',PAD,inner,toggleH,'自动代捡素材')
        cursor=cursor+toggleH+6
        row('toggle','assist',PAD,inner,toggleH,'协同作战支援')
        cursor=cursor+toggleH+8
        section('拾取过滤与单品规则')
        row('filters',nil,PAD,inner,82,'过滤规则设定')
        cursor=cursor+82
        local footerY=math.min(h-rim-footer,cursor+20)
        button(self,'recall',nil,PAD,footerY,half,footer,'回到身边')
        button(self,'morph',nil,PAD+half+8,footerY,inner-half-8,footer,'化身巨龙')
    else
        button(self,'back',nil,PAD,rim,math.max(q,44),self.listTop-rim-6,'返回')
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
        if self.sheet>1 then button(self,'previous',nil,PAD,h-rim-footer,66,footer,'上页') end
        if self.sheet<math.ceil(#Catalog.Items/4) then
            button(self,'next',nil,w-PAD-66,h-rim-footer,66,footer,'下页')
        end
    end
    button(self,'close',nil,w-PAD-math.max(q,28),rim,math.max(q,28),self.listTop-rim-6,'关闭')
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
    local pixel=Draw.PixelToHUD()
    return math.floor((l+(sw-l)*(1-self:Progress()))/pixel+.5)*pixel,t,w*k,h*k,sw,sh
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

local text,rect=Draw.Text,Draw.Rect
local function frame(vg,x,y,w,h,edge,fill)
    if fill then rect(vg,x,y,w,h,fill) end
    rect(vg,x,y,w,1,edge);rect(vg,x,y+h-1,w,1,edge)
    rect(vg,x,y+1,1,h-2,edge);rect(vg,x+w-1,y+1,1,h-2,edge)
end

-- Twelve-cell stamps, inked by hand. A horizontal run draws as a single rectangle.
local inks={
    K=INK,D=WINE,R=CRIMSON,A={214,93,74},G=BRASS,L=CREAM,W={255,255,247},
    B={32,82,132},C={44,153,203},I={157,228,243},S={113,127,130},H={197,210,205},
}
local stamps={
    pickup={
        '......W.....','.....IBC....','....IICCB...','...IWICCCB..',
        '..IWWICCCCB.','.BIWIICCCCB.','.BBCIICCCBB.','..BBICCCBB..',
        '...BBCCBB...','....BBCB....','.....BB.....','......B.....',
    },
    assist={
        'KS........SK','KHS......SWK','.KHS....SWK.','..KHS..SWK..',
        '...KHSWWK...','....KHKK....','..G.SWKS.G..','..GGSKKSGG..',
        '...GGLEGG...','..DSG..GSD..','.RD......DR.','GD........DG',
    },
    filters={
        '.KGGGGGGGGK.','.GLLLLLLLLG.','..KS....SK..','..SHGLGGHS..',
        '...SHGGHS...','....SGGS....','.....GS.....','....SGHS....',
        '...SHGGHS...','..SHGGGGHS..','.KGGLLLLGGK.','.KGGGGGGGGK.',
    },
    mode={
        'G.........G.','GLL..G.G.LLG','GALL..D.LLAG','DGALLDDLLAGD',
        '.DGLLDDLLGD.','..DGGLLGGD..','...AALLAA...','..GLLDDLLG..',
        '.GLLGDDGLLG.','.GGG.DD.GGG.','..G..DD..G..','.....D......',
    },
    recall={
        '........HHHK','.......HWWHS','.....HHWWHHS','....HWWWHHS.',
        '...HWWWHHS..','..SHHWHHHS..','..SHWHSS....','.SHWHS......',
        '.SHHS.......','..SH........','.GS.........','GK..........',
    },
    morph={
        '..G......GL.','..LG....GL..','...LG..GGLG.','..DAGGGGLL..',
        '.DARAAAGGG..','DRRAKLRAAG..','DRRAKWRRDDG.','.DAAARRGRRRG',
        '..DARDDDGLLG','..DRRRG..G..','.DRRRGGG....','DDDDDD......',
    },
    tick={'.....WW','....WW.','W..WW..','WWWW...','.WW....'},
    cross={'WW..WW','.WWWW.','..WW..','.WWWW.','WW..WW'},
    partial={'WWWWWW','WWWWWW'},
    cycle={'...WWWW..','..W....W.','.W.....WW','WW....WWW','WW.......','.W.....W.','..WW..WW.','...WWWW..'},
}
for id,rows in pairs(stamps) do
    local runs={}
    for y,row in ipairs(rows) do
        local x=1
        while x<=#row do
            local char=row:sub(x,x)
            local stop=x+1
            while row:sub(stop,stop)==char do stop=stop+1 end
            if inks[char] then runs[#runs+1]={x-1,y-1,stop-x,inks[char]} end
            x=stop
        end
    end
    stamps[id]=runs
end
local function stamp(vg,id,x,y,scale,tint)
    for _,run in ipairs(stamps[id]) do
        rect(vg,x+run[1]*scale,y+run[2]*scale,run[3]*scale,scale,tint or run[4])
    end
end

local function drawSpiderLilyCorner(vg,cx,cy,dirX,dirY)
    Draw.Save(vg)
    -- 花蕊核心
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx,cy)
    nvgLineTo(vg,cx+dirX*8,cy)
    nvgLineTo(vg,cx,cy+dirY*8)
    nvgClosePath(vg)
    nvgFillColor(vg,nvgRGBA(GOLD[1],GOLD[2],GOLD[3],230))
    nvgFill(vg)
    
    -- 3条反卷舒展彼岸花瓣 (暗绯红)
    nvgStrokeColor(vg,nvgRGBA(CRIMSON[1],CRIMSON[2],CRIMSON[3],230))
    nvgStrokeWidth(vg,1.5)
    
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx,cy)
    nvgQuadTo(vg,cx+dirX*24,cy-dirY*2,cx+dirX*28,cy+dirY*5)
    nvgStroke(vg)
    
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx,cy)
    nvgQuadTo(vg,cx+dirX*18,cy+dirY*18,cx+dirX*24,cy+dirY*16)
    nvgStroke(vg)
    
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx,cy)
    nvgQuadTo(vg,cx-dirX*2,cy+dirY*24,cx+dirX*5,cy+dirY*28)
    nvgStroke(vg)
    
    -- 金色纤长花丝
    nvgStrokeColor(vg,nvgRGBA(GOLD[1],GOLD[2],GOLD[3],200))
    nvgStrokeWidth(vg,1)
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx,cy)
    nvgLineTo(vg,cx+dirX*32,cy+dirY*10)
    nvgStroke(vg)
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx,cy)
    nvgLineTo(vg,cx+dirX*10,cy+dirY*32)
    nvgStroke(vg)
    
    Draw.Rect(vg,cx+dirX*32-1,cy+dirY*10-1,2,2,GOLD)
    Draw.Rect(vg,cx+dirX*10-1,cy+dirY*32-1,2,2,GOLD)
    Draw.Restore(vg)
end

local function scroll(vg,w,h,scale)
    -- 1. 绘制带自然残破撕边与上下轴木的竖向拉宽卷轴底板
    local path='ui/touch/longnu_scroll.png'
    local edgeW=math.floor(22*scale)
    local ready=Draw.ImagePixels(vg,path,0,0,0,0,edgeW,h)
    if ready then
        -- 右侧撕边与轴头
        Draw.ImagePixels(vg,path,w-edgeW,0,175-22,0,edgeW,h)
        -- 中间纸面与轴身平铺
        Draw.ImagePixels(vg,path,edgeW,0,30,0,w-2*edgeW,h)
    else
        frame(vg,0,0,w,h,INK,PAPER)
    end
    
    -- 2. 彻底抛弃原先粗暴涂白的整块大矩形 rect(PAPER) 和生硬的金铜大方块！
    -- 3. 在残破边缘内侧的安全区，绘制高贵的赤金彼岸花（曼珠沙华）细线内框
    local padX=math.floor(20*scale)
    local padY=math.floor(14*scale)
    local bx,by,bw,bh = padX, padY, w - 2*padX, h - 2*padY
    
    -- 赤金双层细线边框 (严格收缩在残破边缘内侧，绝不溢出)
    rect(vg,bx,by,bw,1,CRIMSON)
    rect(vg,bx,by+bh-1,bw,1,CRIMSON)
    rect(vg,bx,by,1,bh,CRIMSON)
    rect(vg,bx+bw-1,by,1,bh,CRIMSON)
    
    rect(vg,bx+3,by+3,bw-6,1,GOLD)
    rect(vg,bx+3,by+bh-4,bw-6,1,GOLD)
    rect(vg,bx+3,by+3,1,bh-6,GOLD)
    rect(vg,bx+bw-4,by+3,1,bh-6,GOLD)
    
    -- 4. 四角彼岸花饰 (曼珠沙华反卷花瓣 + 花丝流苏)
    drawSpiderLilyCorner(vg,bx+3,by+3,1,1)
    drawSpiderLilyCorner(vg,bx+bw-3,by+3,-1,1)
    drawSpiderLilyCorner(vg,bx+3,by+bh-3,1,-1)
    drawSpiderLilyCorner(vg,bx+bw-3,by+bh-3,-1,-1)
    
    -- 5. 标题下方彼岸花赤金微晶分割线
    local midX=bx+math.floor(bw/2)
    local sepY=by+38
    rect(vg,bx+16,sepY,midX-24-(bx+16),1,CRIMSON)
    rect(vg,midX+24,sepY,bx+bw-16-(midX+24),1,CRIMSON)
    Draw.Save(vg)
    nvgBeginPath(vg)
    nvgMoveTo(vg,midX,sepY-4)
    nvgLineTo(vg,midX+6,sepY)
    nvgLineTo(vg,midX,sepY+4)
    nvgLineTo(vg,midX-6,sepY)
    nvgClosePath(vg)
    nvgFillColor(vg,nvgRGBA(GOLD[1],GOLD[2],GOLD[3],255))
    nvgFill(vg)
    nvgStrokeColor(vg,nvgRGBA(CRIMSON[1],CRIMSON[2],CRIMSON[3],230))
    nvgStrokeWidth(vg,1)
    nvgBeginPath(vg)
    nvgMoveTo(vg,midX-8,sepY)
    nvgQuadTo(vg,midX-16,sepY-3,midX-22,sepY)
    nvgStroke(vg)
    nvgBeginPath(vg)
    nvgMoveTo(vg,midX+8,sepY)
    nvgQuadTo(vg,midX+16,sepY-3,midX+22,sepY)
    nvgStroke(vg)
    Draw.Restore(vg)
end

local settings={pickup='拾取附近的地面掉落物',assist='遇敌时释放灵蝶协助牵制'}
local chipNames={'木料','矿物','石料','兽材'}
local function chip(vg,x,y,w,label,decision)
    local ink=decision=='deny' and CRIMSON or decision=='mixed' and GOLD or GREEN
    frame(vg,x,y,w,20,ink,PAPER)
    local left=x+math.floor((w-35)/2)
    stamp(vg,decision=='deny' and 'cross' or decision=='mixed' and 'partial' or 'tick',left,y+8,1,ink)
    text(vg,label,left+11,y+10,12,ink)
end

local function drawButton(vg,self,b,cfg,i)
    local kind,id,x,y,w,h=b.kind,b.key,b.x,b.y,b.w,b.h
    local cx,cy=x+math.floor(w/2),y+math.floor(h/2)
    local compact=self.width<300
    if kind=='close' then
        frame(vg,cx-8,cy-8,17,17,INK)
        stamp(vg,'cross',cx-6,cy-5,2,INK)
    elseif kind=='back' then
        text(vg,'<',x+2,cy,12,INK)
        text(vg,'返回',x+15,cy,12,INK)
    elseif kind=='mode' then
        frame(vg,x,y,w,h,GOLD,CRIMSON)
        stamp(vg,'mode',x+8,cy-12,2)
        text(vg,cfg.stay and '原地待命状态' or '随行伴战状态',x+40,cy-7,compact and 12 or 16,CREAM)
        local detail=cfg.stay and '驻留原地' or '贴身随行'
        if not cfg.stay and not compact then
            if cfg.assist then detail=detail..' · 遇敌协战' end
            if cfg.pickup then detail=detail..' · 自动代捡' end
        end
        text(vg,detail,x+40,cy+10,12,CREAM)
        stamp(vg,'cycle',x+w-44,cy-4,1,CREAM)
        text(vg,'切换',x+w-6,cy,12,CREAM,NVG_ALIGN_RIGHT)
    elseif kind=='toggle' or kind=='filters' then
        local rowMid=kind=='filters' and y+22 or cy
        stamp(vg,id or kind,x+4,rowMid-12,2)
        local disabled=kind=='toggle' and cfg.stay
        text(vg,b.title,x+36,rowMid-7,compact and 12 or 16,disabled and MUTED or INK)
        if kind=='toggle' then
            text(vg,settings[id],x+36,rowMid+10,12,MUTED)
            local color=disabled and MUTED or CRIMSON
            frame(vg,x+w-23,cy-9,19,19,color,cfg[id] and color or PAPER)
            if cfg[id] then stamp(vg,'tick',x+w-20,cy-5,2,CREAM) end
        else
            text(vg,'当前：'..cfg.summary,x+36,rowMid+10,12,CRIMSON)
            text(vg,'>',x+w-7,rowMid,16,INK,NVG_ALIGN_RIGHT)
            local chipW=math.floor((w-9)/4)
            for n,name in ipairs(chipNames) do
                local decision
                if n==1 then decision=cfg.timberAllowed and 'allow' or 'deny'
                elseif n==2 then decision=cfg.groupSummary.rare
                elseif n==3 then decision=cfg.stoneAllowed and 'allow' or 'deny'
                else decision=cfg.groupSummary.monster end
                chip(vg,x+(n-1)*(chipW+3),y+h-25,chipW,name,decision)
            end
        end
    elseif kind=='item' then
        rect(vg,x,y+h-1,w,1,BRASS)
        text(vg,b.title,x+4,cy,12,INK)
        text(vg,rules[cfg.items[id] or 'inherit'],x+w-4,cy,12,cfg.items[id] and CRIMSON or MUTED,NVG_ALIGN_RIGHT)
    else
        local active=kind=='morph' or kind=='category' and cfg.categories[id] or kind=='preset' and cfg.preset==id
        frame(vg,x,y,w,h,active and BRASS or GOLD,active and CRIMSON or PAPER)
        local label=kind=='recall' and clock()<self.recallFailedUntil and '无安全落点' or b.title
        if kind=='recall' or kind=='morph' then
            local left=cx-38
            stamp(vg,kind,left,cy-9,compact and 1 or 2)
            text(vg,label,left+(compact and 18 or 30),cy,12,active and CREAM or INK)
        else
            if compact and kind=='category' and id=='monster' then label='怪物素材' end
            if compact and kind=='preset' and id=='exclude_stone' then label='排除石料' end
            if compact and kind=='preset' and id=='monster_only' then label='仅兽材' end
            text(vg,label,cx,cy,12,active and CREAM or INK,NVG_ALIGN_CENTER)
        end
    end
    if self.keyboard and self.focus==i or self.contact and self.contact.b==b then
        frame(vg,x+2,y+2,w-4,h-4,GOLD)
    end
end

local Layer=UI.Panel:Extend('CompanionDrawer')
function Layer:Render(vg)
    if Visibility.ForgeHidden('CompanionDrawer') then return end
    local p=self.panel
    if not p.open and p:Progress()<=0 then
        p.closing=nil
        if Visibility.CompanionOwnsHUD() or not p.port.near() then return end
        local b=entry()
        Draw.Begin(vg,true)
        frame(vg,b.x,b.y,b.w,b.h,GOLD,PAPER)
        text(vg,Touch.IsEnabled() and '伙伴随行' or 'F  伙伴随行   ·   Shift+F  骑乘',b.x+b.w/2,b.y+b.h/2,12,INK,NVG_ALIGN_CENTER)
        Draw.Finish(vg)
        return
    end

    local _,_,k,w,h=p:SyncLayout()
    local x,y=p:DrawerBounds()
    local cfg=p.port.config()
    if cfg.stay and p.buttons[p.focus] and p.buttons[p.focus].kind=='toggle' then p.focus=1 end
    Draw.Begin(vg,true)
    nvgTranslate(vg,x,y)
    nvgScale(vg,k,k)
    scroll(vg,w,h,p.paperScale)
    if not p.tiny then
        local PAD=p.padding
        local rim=p.paperScale*12+6
        local hy=rim+math.floor((p.listTop-rim-6)/2)
        rect(vg,PAD,p.listTop-2,w-2*PAD,1,BRASS)
        if p.page=='main' then
            local compact=w<300
            text(vg,'伙伴设置 · 龙娘',PAD+4,hy,compact and 16 or 18,INK)
            local size=compact and 16 or 18
            local sx=PAD+4+math.ceil(Draw.TextWidth(vg,'伙伴设置 · 龙娘',size))+10
            frame(vg,sx,hy-9,44,18,WINE,CRIMSON)
            text(vg,cfg.stay and '待命中' or '随行中',sx+22,hy,12,CREAM,NVG_ALIGN_CENTER)
        else
            text(vg,'拾取过滤规则',p.buttons[1].x+p.buttons[1].w+16,hy,16,INK)
            text(vg,p.sheet..' / '..math.ceil(#Catalog.Items/4),w/2,h-rim-math.max(44,p.target)/2,12,MUTED,NVG_ALIGN_CENTER)
        end
        Draw.Save(vg)
        nvgIntersectScissor(vg,PAD-1,p.listTop,w-PAD*2+2,p.listBottom-p.listTop)
        if p.switching then
            local u=math.min(1,(clock()-p.entered)/.16)
            nvgTranslate(vg,math.floor((p.page=='main' and -1 or 1)*10*(1-u)^2+.5),0)
            nvgGlobalAlpha(vg,u)
        end
        if p.open and p.limit>0 and input.mouseMoveWheel and input.mouseMoveWheel~=0 then
            p:SetScroll(p.scroll-input.mouseMoveWheel*38)
        end
        for _,section in ipairs(p.sections) do
            local yy=section.y-p.scroll
            rect(vg,PAD,yy-12,w-2*PAD,1,BRASS)
            text(vg,section.label,PAD,yy+1,12,GOLD)
        end
        for i,b in ipairs(p.buttons) do if b.row then drawButton(vg,p,b,cfg,i) end end
        Draw.Restore(vg)
    end
    for i,b in ipairs(p.buttons) do if not b.row then drawButton(vg,p,b,cfg,i) end end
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
