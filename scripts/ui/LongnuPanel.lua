local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Touch=require('ui.TouchInput')
local Catalog=require('combat.MaterialCatalog')
local Panel={}
Panel.__index=Panel

local PAPER,STAGE,INK={234,231,216},{217,210,187},{27,23,20}
local MUTED,GOLD={81,68,59},{121,89,40}
local WHITE,CRIMSON,DARK={255,255,255},{150,45,64},{53,40,32}
local DISABLED,DISABLED_INK={214,206,187},{87,75,64}
local atlas='ui/touch/longnu_portrait.png'
local snap=Draw.Snap
local TITLE_SIZE,BODY_SIZE,DETAIL_SIZE=8,6,5
local presets={{'all','全部拾取'},{'exclude_stone','排除普通石料'},{'monster_only','仅怪物素材'}}
local categories={{'basic','基础木料'},{'rare','稀有矿石'},{'monster','怪物专属素材'}}
local rules={inherit='随分类',allow='强制允许',deny='强制排除'}
local nextRule={inherit='allow',allow='deny',deny='inherit'}

local function clock() return GetTime():GetElapsedTime() end
local function contains(b,x,y) return x>=b.x and y>=b.y and x<b.x+b.w and y<b.y+b.h end
local function button(panel,kind,key,x,y,w,h,title)
    local b={kind=kind,key=key,x=snap(x),y=snap(y),w=snap(x+w)-snap(x),h=snap(y+h)-snap(y),title=title}
    panel.buttons[#panel.buttons+1]=b
    return b
end

local stageW,stageH=128,152
local idle={onGround=true,moveSpeed=0}

local function stageOrigin(panel)
    if panel.single then return 44,panel.listTop-panel.scroll end
    return 24,22
end

local function disposeStage(s)
    if not s then return end
    s.build=nil
    if s.image and s.image~=0 then nvgDeleteVideo(s.vg,s.image) end
    if s.surface then s.surface:SetNumViewports(0) end
    if s.rig then s.rig:Destroy() end
    if s.scene then s.scene:Clear() end
    if s.texture then s.texture:Dispose() end
end

function Panel:ReleaseStage()
    disposeStage(self.stage)
    disposeStage(self.nextStage)
    self.stage,self.nextStage=nil,nil
end

local function buildStage(s,form,vg)
    s.scene=Scene()
    s.scene:CreateComponent('Octree')
    local zone=s.scene:CreateComponent('Zone')
    zone.boundingBox=BoundingBox(Vector3(-100,-100,-100),Vector3(100,100,100))
    zone.ambientColor=Color(.7,.66,.63)
    local sun=s.scene:CreateChild('KeyLight')
    sun.direction=Vector3(.36,-.75,-.54)
    sun:CreateComponent('Light').lightType=LIGHT_DIRECTIONAL

    local model=s.scene:CreateChild('Companion')
    if form=='human' then
        s.human=require('game.BlockCharacter').Create(model,require('game.LongnuYSMData'),.25)
        s.human:SetSceneLight(1)
        s.human:Update(.05,idle)
    else
        local world=s.scene:CreateComponent('VoxelPhysicsWorld')
        s.rig=require('dragon.DragonRig').Build(s.scene,world,model,require('dragon.DragonVariants').Get('red_dragon'),function(rig)
            s.rig=rig
            coroutine.yield()
        end)
        local pose=require('dragon.DragonPose')
        local poses=require('dragon.DragonPoses')
        local rest=pose.New()
        poses.Wings(rest,poses.LerpWing(poses.WING_DISPLAY,poses.WING_FOLD,.6))
        pose.Apply(s.rig,rest)
        s.rig:UpdateMembranes()
    end
    -- Frame the posed mesh, including horns, hair, tail and wing tips, at any yaw.
    local bounds=BoundingBox()
    local corners={}
    if s.rig then
        -- The membrane shader deforms its vertices on the GPU. Its culling
        -- bounds include unused space below the feet; fit to the posed bones.
        for _,part in pairs(s.rig.parts) do
            if part.volume then
                local dims=part.volume:GetGrid():GetDimensions()
                for ix=0,1 do for iy=0,1 do for iz=0,1 do
                    local corner=part.node:LocalToWorld(Vector3(ix*dims.x,iy*dims.y,iz*dims.z)*part.size)
                    bounds:Merge(corner)
                    corners[#corners+1]=corner
                end end end
            end
        end
    else
        for _,mesh in ipairs(model:GetComponents('CustomGeometry',true)) do bounds:Merge(mesh.worldBoundingBox) end
    end
    local size=bounds.size
    local diameter=math.sqrt(size.x*size.x+size.z*size.z)
    s.center=bounds.center
    if s.rig then
        diameter=0
        for _,v in ipairs(corners) do
            local x,z=v.x-s.center.x,v.z-s.center.z
            diameter=math.max(diameter,2*math.sqrt(x*x+z*z))
        end
    end
    -- A low plinth makes the feet readable against the scroll paper.
    local plinth=s.scene:CreateChild('Plinth')
    local thickness=size.y*.025
    plinth.position=Vector3(s.center.x,bounds.min.y-thickness*.5,s.center.z)
    local width=math.max(size.x,size.z)*1.06
    plinth.scale=Vector3(width,thickness,width)
    local geom=plinth:CreateComponent('StaticModel')
    geom:SetModel(cache:GetResource('Model','Models/Cylinder.mdl'))
    local mat=Material:new()
    mat:SetTechnique(0,cache:GetResource('Technique','Techniques/NoTextureUnlit.xml'))
    mat:SetShaderParameter('MatDiffColor',Variant(Color(.73,.68,.57)))
    geom:SetMaterial(mat)
    s.eye=s.scene:CreateChild('StageCamera')
    local camera=s.eye:CreateComponent('Camera')
    camera.orthographic=true
    camera.orthoSize=math.max(size.y+.18*diameter,diameter*stageH/stageW)*1.13
    camera.nearClip=.1
    camera.farClip=100

    s.texture=Texture2D:new()
    s.texture:SetNumLevels(1)
    assert(s.texture:SetSize(stageW*2,stageH*2,Graphics:GetRGBAFormat(),TEXTURE_RENDERTARGET))
    s.texture:SetFilterMode(FILTER_NEAREST)
    s.viewport=Viewport:new(s.scene,camera)
    s.viewport:SetRenderPath(assert(cache:GetResource('XMLFile','RenderPaths/Forward.xml')))
    local path=s.viewport:GetRenderPath()
    for i=0,path:GetNumCommands()-1 do
        local cmd=path:GetCommand(i)
        if cmd.type==CMD_CLEAR then cmd.useFogColor=false;cmd.clearColor=Color(0,0,0,0) end
    end
    s.surface=s.texture:GetRenderSurface()
    s.surface:SetViewport(0,s.viewport)
    s.surface:SetUpdateMode(SURFACE_MANUALUPDATE)
    s.image=nvgCreateVideo(vg,s.texture)
    assert(s.image and s.image~=0,'could not bind stage render target')
end

function Panel:DrawStage(vg,x,y)
    Draw.Rect(vg,x,y,stageW,stageH,STAGE)
    local now,form=clock(),self.port.form()
    local s=self.stage
    if (s and s.vg~=vg) or (self.nextStage and self.nextStage.vg~=vg) then self:ReleaseStage();s=nil end
    local pending=self.nextStage
    if pending and pending.form~=form then disposeStage(pending);self.nextStage=nil;pending=nil end
    local opacity=1
    if not s or s.form~=form then
        if not pending then
            pending={vg=vg,form=form}
            pending.build=coroutine.create(buildStage)
            self.nextStage=pending
        end
        if pending.build then
            local ok,err=coroutine.resume(pending.build,pending,form,vg)
            if not ok then
                disposeStage(pending)
                self.nextStage={form=form,vg=vg,failed=true}
                pending=self.nextStage
                print('Companion stage: '..tostring(err))
            elseif coroutine.status(pending.build)=='dead' then pending.build=nil end
        end
        if not pending.build and not pending.failed then
            if s then
                s.exitAt=s.exitAt or now
                opacity=math.max(0,1-(now-s.exitAt)/.12)
            end
            if not s or opacity==0 then
                disposeStage(s)
                s=pending
                self.stage,self.nextStage=s,nil
                s.born=now
                opacity=1
            end
        end
    elseif s then s.exitAt=nil end
    if not s then return end
    if s.yaw~=self.stageYaw or not s.last or (s.human and now-s.last>=1/24) then
        if s.human then s.human:Update(math.min(.1,now-(s.last or now)),idle) end
        local a=math.rad(self.stageYaw)
        s.eye.position=s.center+Vector3(math.sin(a)*24,4.2,math.cos(a)*24)
        s.eye:LookAt(s.center)
        s.surface:QueueUpdate()
        s.yaw,s.last=self.stageYaw,now
    end
    nvgBeginPath(vg);nvgRect(vg,x,y,stageW,stageH)
    nvgFillPaint(vg,nvgImagePattern(vg,x,y,stageW,stageH,0,s.image,opacity*math.min(1,(now-s.born)/.18)))
    nvgFill(vg)
end

function Panel:Metrics()
    local x,y,k,w,h,sw,sh=Draw.ScrollMetrics()
    local px=Draw.PixelToHUD()
    local _,_,safe=Draw.Metrics()
    local aw,ah=sw-safe.left-safe.right,sh-safe.top-safe.bottom
    if k<px then
        w=216
        k=math.max(px,math.floor(math.min(aw/w,ah/96)/px)*px)
        h=math.min(380,2*math.floor(ah/k/2))
        x=math.floor((safe.left+(aw-w*k)/2)/px+.5)*px
        y=math.floor((safe.top+(ah-h*k)/2)/px+.5)*px
    end
    local q=Touch.IsEnabled() and 2*math.ceil(24/(k*Draw.Zoom())) or 24
    local tiny=w*k>aw+.001 or h<96 or q+48>h
    return x,y,k,w,h,sw,sh,q,tiny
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
    self.single=w==216
    self.compact=self.single or Touch.IsEnabled() and q>(self.page=='filters' and 22 or 30)
    self.limit=0
    if tiny then
        button(self,'close',nil,snap(w/2)-32,snap(h/2)+8,64,24,'关闭')
        self.focus=1
        return
    end
    if self.page=='main' then
        button(self,'mode',nil,164,40,192,24,'随行伴战')
        button(self,'toggle','pickup',164,70,94,26,'自动代捡')
        button(self,'toggle','assist',262,70,94,26,'协同作战')
        button(self,'filters',nil,164,100,192,74,'拾取过滤规则')
        button(self,'recall',nil,164,178,94,24,'回到身边')
        button(self,'morph',nil,262,178,94,24,'化身巨龙')
        button(self,'close',nil,328,10,28,24,'关闭')
    else
        button(self,'back',nil,24,12,50,22,'返回')
        for i,row in ipairs(presets) do
            button(self,'preset',row[1],24+(i-1)*112,46,108,22,row[2])
        end
        for i,row in ipairs(categories) do
            button(self,'category',row[1],24+(i-1)*112,84,108,22,row[2])
        end
        local first=(self.sheet-1)*4+1
        for i=0,3 do
            local item=Catalog.Items[first+i]
            if item then
                button(self,'item',item.id,24+(i%2)*168,124+math.floor(i/2)*26,164,24,item.name)
            end
        end
        if self.sheet>1 then button(self,'previous',nil,24,178,54,24,'上页') end
        if self.sheet<math.ceil(#Catalog.Items/4) then button(self,'next',nil,82,178,54,24,'下页') end
        button(self,'close',nil,328,10,28,24,'关闭')
    end
    if self.compact then
        local main=self.page=='main'
        local x=self.single and 12 or main and 164 or 24
        local width=(main or self.single) and 192 or 332
        self.listX,self.listTop,self.listBottom=x,q+14,h-12
        local cursor=self.listTop+(main and self.single and 156 or 0)
        local half=2*math.floor((width-4)/4)
        for _,b in ipairs(self.buttons) do
            if b.kind=='close' or b.kind=='back' then
                b.h,b.y=q,8
                b.w=math.max(q,b.kind=='back' and 50 or 28)
                b.x=b.kind=='close' and w-(self.single and 12 or 24)-b.w or x
            else
                local pair=main and not self.single and half>=q and (b.kind=='toggle' or b.kind=='recall' or b.kind=='morph')
                b.w=pair and half or width
                b.h=math.max(b.kind=='filters' and 74 or 24,q)
                local second=pair and (b.key=='assist' or b.kind=='morph')
                if second then cursor=cursor-b.h-4 end
                b.row,b.x=cursor,second and x+width-half or x
                cursor=cursor+b.h+4
            end
        end
        self.limit=math.max(0,cursor-self.listBottom)
    end
    self:SetScroll(self.scroll or 0)
    self.focus=math.min(self.focus or 1,#self.buttons)
end

function Panel:Progress()
    if not self.opened then return 0 end
    return Draw.ScrollProgress(clock()-(self.closing or self.opened),self.closing~=nil,self.closeFrom)
end

function Panel:SetPage(page)
    local returning=self.page=='filters' and page=='main' and self.opened~=nil
    if page~='main' then self:ReleaseStage() end
    self.page,self.sheet,self.contact=page,1,nil
    self.focus=returning and 4 or 1
    self.scroll=0
    self.entered=clock()
    self:Layout()
    if returning then self:Reveal(self.buttons[self.focus]) end
end

function Panel:Open()
    if self.open or not self.port.near() then return false end
    self.open=true
    self.opened=clock()
    self.closing=nil
    self.closeFrom=nil
    self.recallFailedUntil=0
    self.stageYaw=25
    self.page,self.keyboard=nil,false
    self:SetPage('main')
    self.port.changed(true)
    return true
end

function Panel:Close()
    self:ReleaseStage()
    self.morphRequested=nil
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
        self.morphRequested=self.port.morph(self.port.form()=='human' and 'dragon' or 'human')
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
    if self.closing or self:Progress()<1 then return end
    local stay=self.port.config().stay
    for _,b in ipairs(self.buttons) do
        local top,height=b.y,b.h
        if not self.compact and not self.tiny and self.page=='main' then
            if b.kind=='close' then top,height=8,30
            elseif b.kind=='mode' then top,height=38,30
            elseif b.kind=='toggle' then top,height=68,30
            elseif b.kind=='morph' or b.kind=='recall' then top,height=174,30 end
        end
        local left=b.kind=='close' and b.x-2 or b.x
        local visible=not b.row or (y>=self.listTop and y<self.listBottom)
        if visible and x>=left and x<b.x+b.w and y>=top and y<top+height and not (stay and b.kind=='toggle') then return b end
    end
end

function Panel:Down(id,x,y)
    if self.contact then return self.open end
    if self.open and self.page=='main' and not self.closing and self:Progress()==1 then
        local l,t,k=self:SyncLayout()
        local sx,sy=stageOrigin(self)
        local dx,dy=(x-l)/k,(y-t)/k
        if not self.tiny and dx>=sx and dx<sx+stageW and dy>=sy and dy<sy+stageH
            and (not self.single or dy>=self.listTop and dy<self.listBottom) then
            self.contact={stage=true,id=id,x=x,k=k,left=l+sx*k,right=l+(sx+stageW)*k,yaw=self.stageYaw}
            return true
        end
    end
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
    if c and c.id==id and c.stage then
        local px=math.max(c.left,math.min(c.right,x))
        self.stageYaw=(c.yaw+(px-c.x)*1.8/c.k)%360
        return
    end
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
    if c.stage then return true end
    local b=self:Hit(x,y)
    if b and c.b and not c.cancelled and b.kind==c.b.kind and b.key==c.b.key then self:Act(b) end
    return true
end

local function frame(vg,x,y,w,h,edge,fill)
    Draw.Rect(vg,x,y,w,h,edge)
    Draw.Rect(vg,x+2,y+2,w-4,h-4,fill)
end

local glyphs={
    close={'1001','0110','0110','1001'},
    cycle={'011101','100011','000111','100000','110001','101110'},
    enter={'100','010','001','010','100'},
    check={'00001','00010','10100','01000'},
}
local function glyph(vg,id,x,y,color)
    for row,pattern in ipairs(glyphs[id]) do
        for col=1,#pattern do
            if pattern:sub(col,col)=='1' then Draw.Rect(vg,x+(col-1)*2,y+(row-1)*2,2,2,color) end
        end
    end
end

-- Rule-card portrait. Every source texel covers 2 x 2 D.
local function sprite(vg,x,y,sx,sy,w,h)
    Draw.Save(vg)
    nvgTranslate(vg,snap(x),snap(y))
    nvgScale(vg,2,2)
    Draw.ImagePixels(vg,atlas,0,0,sx,sy,w,h)
    Draw.Restore(vg)
end

local function drawButton(vg,self,b,cfg,i)
    local k,id,x,y,w,h=b.kind,b.key,b.x,b.y,b.w,b.h
    local cx,cy=snap(x+w/2),snap(y+h/2)
    local focused=self.keyboard and self.focus==i or self.contact and self.contact.b==b
    local active=k=='mode' or k=='preset' and cfg.preset==id or k=='category' and cfg.categories[id]
    local disabled=k=='toggle' and cfg.stay
    local fill=k=='morph' and CRIMSON or active and DARK or disabled and DISABLED or PAPER
    local ink=(active or k=='morph') and WHITE or disabled and DISABLED_INK or INK
    if focused and not disabled then Draw.Rect(vg,x-2,y-2,w+4,h+4,GOLD) end
    if k=='filters' then
        frame(vg,x,y,w,h,GOLD,WHITE)
        frame(vg,x+4,y+4,w-8,h-8,GOLD,WHITE)
        Draw.Rect(vg,x+6,y+6,64,62,STAGE)
        sprite(vg,x+6,y+6,322,2,32,32)
        Draw.Text(vg,b.title,x+80,cy-6,BODY_SIZE,INK)
        Draw.Text(vg,'当前：'..cfg.summary,x+80,cy+6,DETAIL_SIZE,MUTED)
        glyph(vg,'enter',x+w-18,y+30,GOLD)
    else
        frame(vg,x,y,w,h,disabled and DISABLED_INK or GOLD,fill)
        if k=='toggle' then
            local mark=disabled and DISABLED_INK or DARK
            frame(vg,x+8,cy-6,12,12,mark,cfg[id] and mark or fill)
            if cfg[id] then glyph(vg,'check',x+10,cy-4,WHITE) end
            Draw.Text(vg,b.title,x+28,cy,BODY_SIZE,ink)
        elseif k=='item' then
            Draw.Text(vg,b.title,x+6,cy,BODY_SIZE,INK)
            Draw.Text(vg,rules[cfg.items[id] or 'inherit'],x+w-6,cy,DETAIL_SIZE,MUTED,NVG_ALIGN_RIGHT)
        elseif k=='close' then
            glyph(vg,'close',cx-4,cy-4,INK)
        else
            local title=b.title
            if k=='mode' then
                title=cfg.stay and '原地驻留' or '随行伴战'
                glyph(vg,'cycle',x+w-20,cy-6,WHITE)
            elseif k=='recall' and clock()<self.recallFailedUntil then title='附近无安全落点'
            elseif k=='morph' and self.port.form()=='dragon' then title='恢复人形' end
            Draw.Text(vg,title,cx,cy,BODY_SIZE,ink,NVG_ALIGN_CENTER)
        end
    end
end

local Layer=UI.Panel:Extend('RuinsLongnuScroll')
function Layer:Render(vg)
    local p=self.panel
    if not p.open then
        if not p.port.near() then return end
        local b=entry()
        Draw.Begin(vg,true)
        Draw.Rect(vg,b.x,b.y,b.w,b.h,GOLD)
        Draw.Rect(vg,b.x+2,b.y+2,b.w-4,b.h-4,DARK)
        Draw.Text(vg,Touch.IsEnabled() and '伙伴随行' or 'F 伙伴随行 · Shift+F 骑乘',b.x+b.w/2,b.y+b.h/2,BODY_SIZE,WHITE,NVG_ALIGN_CENTER)
        Draw.Finish(vg)
        return
    end
    p:StepClosing()
    if not p.open then return end
    local l,t,k,W,H,sw,sh=p:SyncLayout()
    local cfg=p.port.config()
    if cfg.stay and p.buttons[p.focus] and p.buttons[p.focus].kind=='toggle' then p.focus=1 end
    local prog=p:Progress()
    local left=snap(Draw.ScrollBounds(W,prog))
    local right=W-left

    Draw.Begin(vg,true)
    -- Dark backdrop mask fading with scroll progress
    Draw.Rect(vg,0,0,sw,sh,Draw.colors.deep,0.65*math.min(1,prog))

    -- Scroll paper unrolling from center
    Draw.Save(vg);nvgTranslate(vg,l,t);nvgScale(vg,k,k)
    Draw.ScrollPaper(vg,W,H,left,right,false)

    -- Scissor clip to unrolled paper window
    Draw.Save(vg);nvgIntersectScissor(vg,left+12,0,math.max(0,right-left-24),H)
    local main=p.page=='main'
    local headerY=p.compact and snap(8+p.target/2) or 22
    if p.tiny then
        Draw.Text(vg,'窗口空间不足',snap(W/2),snap(H/2)-8,BODY_SIZE,INK,NVG_ALIGN_CENTER)
    elseif main then
        local x=p.single and 12 or 164
        Draw.Text(vg,'伙伴',x,headerY,TITLE_SIZE,INK)
        local badge=p.single and 64 or p.compact and 230 or 254
        Draw.Rect(vg,badge,headerY-8,60,16,STAGE)
        Draw.Text(vg,p.port.status(),badge+30,headerY,DETAIL_SIZE,MUTED,NVG_ALIGN_CENTER)
    else
        local headerX=p.single and snap(W/2) or 86
        Draw.Text(vg,'拾取过滤规则',headerX,headerY,TITLE_SIZE,INK,p.single and NVG_ALIGN_CENTER or nil)
        if not p.compact then
            Draw.Text(vg,'快捷预设',24,38,DETAIL_SIZE,MUTED)
            Draw.Text(vg,'材料分类',24,76,DETAIL_SIZE,MUTED)
            Draw.Text(vg,'单品例外',24,116,DETAIL_SIZE,MUTED)
            Draw.Text(vg,p.sheet..' / '..math.ceil(#Catalog.Items/4),356,116,DETAIL_SIZE,MUTED,NVG_ALIGN_RIGHT)
        end
    end
    if main and not p.tiny then
        Draw.Save(vg)
        local x,y=stageOrigin(p)
        if p.single then
            nvgIntersectScissor(vg,12,p.listTop,192,p.listBottom-p.listTop)
        end
        nvgIntersectScissor(vg,x,y,128,152)
        if not p.single or y+stageH>p.listTop and y<p.listBottom then p:DrawStage(vg,x,y) end
        Draw.Restore(vg)
    end
    for i,b in ipairs(p.buttons) do
        if b.row then
            Draw.Save(vg)
            nvgIntersectScissor(vg,p.listX-2,p.listTop,W-p.listX,p.listBottom-p.listTop)
            drawButton(vg,p,b,cfg,i)
            Draw.Restore(vg)
        else drawButton(vg,p,b,cfg,i) end
    end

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
