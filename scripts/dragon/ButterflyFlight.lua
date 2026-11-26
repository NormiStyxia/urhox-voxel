-- 龙娘的蝴蝶：攻击弹、护盾环绕蝶都用诺米特效同一套像素语言（VoxelSprite 硬边方块，
-- 四档色阶跳变消散）。蝴蝶本体每帧由一组方块拼出，翅膀像素绕身体中轴翻折来扇动；
-- 沙粒尾迹、命中爆散、护盾挡击都是 VoxelFX.Motes / Debris。
-- DrawButterfly 保留旧的三角面画法，只给变身特效（DragonMorphFX）使用。
local VoxelFX=require('dragon.VoxelFX')
---@class ButterflyCanvas
---@field node Node
---@field bb BillboardSet
---@field n integer
---@field used integer
---@field prev integer
local _canvasDoc ---@diagnostic disable-line: unused-local
---@class WardBird
---@field pos Vector3
---@field prev Vector3
---@field from Vector3
---@field goal Vector3
---@field toward Vector3|nil
---@field phase number
---@field dir number
---@field lane number
---@field state string
---@field t number
---@field grain integer
---@field carry number|nil
local _birdDoc ---@diagnostic disable-line: unused-local
---@class ButterflyFX
---@field node Node
---@field canvas ButterflyCanvas
---@field sand VoxelFXMotes
---@field stars VoxelFXMotes
---@field debris VoxelFXDebris
---@field time number
---@field sandAcc number
---@field wardNode Node
---@field wardCanvas ButterflyCanvas
---@field wardSand VoxelFXMotes
---@field wardStars VoxelFXMotes
---@field wardDebris VoxelFXDebris
---@field wardTime number
---@field barriers table<string,{birds:WardBird[]|nil,on:boolean|nil}>
local FX={}
FX.__index=FX

local function tri(mesh,a,b,c)
    mesh:DefineVertex(a)
    mesh:DefineVertex(b)
    mesh:DefineVertex(c)
end

local function butterfly(mesh,shot,red,scale)
    local size=scale or 1
    local p=shot.position
    local direction=((p-shot.previous) --[[@as Vector3]]):Normalized()
    local right=Vector3(direction.z,0,-direction.x)
    if right:Length()<.001 then right=Vector3.RIGHT else right=right:Normalized() end
    local flap=.28+.60*math.sin(shot.age*33+shot.lane)
    for _,side in ipairs({-1,1}) do
        local span=right*side+Vector3.UP*flap
        local function wing(x,z)
            return p+(span*x+direction*z+(red and Vector3.UP*.012 or Vector3.ZERO))*size
        end
        if red then
            tri(mesh,wing(.025,.01),wing(.19,.092),wing(.14,-.012))
            tri(mesh,wing(.025,-.023),wing(.105,-.053),wing(.085,-.092))
        else
            tri(mesh,wing(0,.025),wing(.23,.125),wing(.18,-.025))
            tri(mesh,wing(0,.025),wing(.18,-.025),wing(0,-.05))
            tri(mesh,wing(0,-.025),wing(.15,-.03),wing(.11,-.135))
        end
    end
    if scale then return end
    local w=red and .013 or .031
    tri(mesh,p+right*w,p-right*w,shot.previous-direction*(red and .36 or .48))
end

FX.DrawButterfly=butterfly

local TAU=math.pi*2
local function C(r,g,b,a) return Color(r,g,b,a or 1) end
local INK={R=C(.80,.07,.18),G=C(1,.72,.27),W=C(1,.95,.81),D=C(.16,.02,.06)}
local FLASH=C(1,.97,.88)
-- 四档色阶：亮 → 主色 → 暗 → 抖动消散（与诺米刀光 / 箭尾同一节奏）
local RAMP_RED={C(1,.86,.70),C(.92,.12,.22),C(.55,.04,.10,.8),C(.30,.02,.06,.45)}
local RAMP_GOLD={C(1,.97,.84),C(1,.74,.30),C(.80,.36,.10,.75),C(.45,.12,.04,.4)}
local RAMP_CREAM={C(1,1,.95),C(1,.93,.78),C(.95,.60,.45,.7),C(.70,.20,.20,.4)}

-- 右翅像素图：列从身体往外，行从头到尾。左翅镜像。
local WING={
    "G......",
    ".GGG...",
    "GRRRGG.",
    "GRWRRRG",
    "RRRRRWG",
    "RRRRGG.",
    ".RRG...",
    "RRRG...",
    "RWRG...",
    "RRG....",
    ".G.....",
}
local ROW_CENTER=5.5
local PIXELS={}
for k,row in ipairs(WING) do
    for c=1,#row do
        local ch=row:sub(c,c)
        if INK[ch] then PIXELS[#PIXELS+1]={c=c-.35,k=k-1,ink=ch} end
    end
end

---@return ButterflyCanvas
local function newCanvas(parent,name,n)
    local node=parent:CreateChild(name)
    local bb=node:CreateComponent('BillboardSet')
    bb:SetMaterial(VoxelFX.Material('square',true))
    bb:SetRelative(false)
    bb:SetSorted(false)
    bb.castShadows=false
    bb:SetNumBillboards(n)
    for i=0,n-1 do bb:GetBillboard(i).enabled=false end
    bb:Commit()
    node.enabled=false
    return {node=node,bb=bb,n=n,used=0,prev=0}
end

local function put(canvas,pos,size,color)
    if canvas.used>=canvas.n then return end
    local b=canvas.bb:GetBillboard(canvas.used)
    b.enabled=true
    b.position=pos
    b.size=Vector2(size,size)
    b.color=color
    b.rotation=0
    canvas.used=canvas.used+1
end

local function flush(canvas)
    for i=canvas.used,canvas.prev-1 do canvas.bb:GetBillboard(i).enabled=false end
    canvas.prev,canvas.used=canvas.used,0
    canvas.bb:Commit()
    canvas.node.enabled=canvas.prev>0
end

-- fold：翅膀抬起的角度（弧度）；0 是完全展平。bright 时整只蝴蝶闪成米白。
---@param canvas ButterflyCanvas
---@param p Vector3
---@param forward Vector3
---@param up Vector3
local function pixelButterfly(canvas,p,forward,up,fold,cell,bright)
    local right=up:CrossProduct(forward)
    local half=cell*.55
    for side=-1,1,2 do
        local span=right*(side*math.cos(fold))+up*math.sin(fold)
        for _,px in ipairs(PIXELS) do
            put(canvas,p+span*(px.c*cell)+forward*((ROW_CENTER-px.k)*cell),half,bright and FLASH or INK[px.ink])
        end
    end
    for k=2,9 do put(canvas,p+forward*((ROW_CENTER-k)*cell),half*.9,bright and FLASH or INK.D) end
end

---@param forward Vector3
---@return Vector3
local function flightBasis(forward)
    local right=Vector3(forward.z,0,-forward.x)
    if right:Length()<.001 then right=Vector3.RIGHT else right=right:Normalized() end
    return forward:CrossProduct(right)
end

---@param a Vector3
---@param b Vector3
---@return Vector3
local function flat(a,b) return Vector3(a.x-b.x,0,a.z-b.z) end

local function ease(u) u=math.min(1,math.max(0,u)); return 1-(1-u)^3 end

function FX.New(parent)
    local node=parent:CreateChild('LongnuButterflies')
    ---@type ButterflyFX
    local self=setmetatable({node=node,time=0.0,sandAcc=0.0},FX)
    self.canvas=newCanvas(node,'ButterflyPixels',720)
    self.sand=VoxelFX.Motes(node,'ButterflySand',320,'square',true)
    self.stars=VoxelFX.Motes(node,'ButterflyStars',90,'star',true)
    self.debris=VoxelFX.Debris(node,40,true)
    return self
end

-- 彼岸花像素环：六瓣，每瓣几颗像素沿半径向外推开。
---@param center Vector3
---@param a Vector3
---@param b Vector3
local function lilyRing(pool,center,a,b,r0,r1,life,petalPixels,size)
    for j=1,6 do
        local ang=j*TAU/6+.3
        local dir=a*math.cos(ang)+b*math.sin(ang)
        local side=b*math.cos(ang)-a*math.sin(ang)
        for k=1,petalPixels do
            local t=k/petalPixels
            local bend=side*(.18*t*t)
            pool:Spawn{pos=center,life=life*(1-.15*t),size=size*(1.15-.35*t),
                colors=k==petalPixels and RAMP_GOLD or RAMP_RED,
                fn=function(m,_,u)
                    local reach=r0+(r1-r0)*ease(u*1.4)
                    m.pos=center+(dir*t+bend)*reach
                end}
        end
    end
end

---@param position Vector3
---@param dir Vector3|nil
function FX:Impact(position,dir,hits)
    dir=dir or Vector3.FORWARD
    local right=Vector3(dir.z,0,-dir.x)
    if right:Length()<.001 then right=Vector3.RIGHT else right=right:Normalized() end
    local n=hits==0 and 6 or 12
    for i=1,n do
        local a=i*2.39996
        local d=(right*math.cos(a)+Vector3.UP*math.sin(a))*(1.1+.35*(i%3))-dir*(.4+.2*(i%2))
        self.sand:Spawn{pos=position,vel=d,life=.30+.05*(i%3),size=.022+.008*(i%2),
            colors=i%3==0 and RAMP_GOLD or RAMP_RED,drag=2.6}
    end
    if hits==0 then return end
    for i=1,3 do
        local a=i*2.1
        self.stars:Spawn{pos=position+(right*math.cos(a)+Vector3.UP*math.sin(a))*.12,vel=Vector3.UP*.35,
            life=.42,size=.05,colors=RAMP_CREAM,drag=2}
    end
    if hits==1 then lilyRing(self.sand,position,right,Vector3.UP,.08,.62,.42,4,.026) end
    if hits==4 then
        -- 最后几只叠上来：大一号的爆环和方块碎片
        lilyRing(self.sand,position,right,Vector3.UP,.12,.95,.5,5,.032)
        for k=1,8 do
            local a=k*.785
            local out=right*math.cos(a)+Vector3.UP*math.sin(a)
            self.debris:Spawn{pos=position+out*.08,vel=out*(1.6+.3*(k%3))-dir*.8+Vector3.UP*1.2,
                size=.04+.012*(k%3),grav=7,spin=260,life=.45+.05*(k%3),color=k%2==0 and INK.G or INK.R,glow=.6}
        end
    end
end

function FX:Clear()
    self.sand:Clear()
    self.stars:Clear()
    self.debris:Clear()
    flush(self.canvas)
    self.node.enabled=false
end

---@param palm Vector3
local function chargeSigil(self,dt,palm,yaw,charge)
    local a=math.rad(yaw)
    local right,up=Vector3(math.cos(a),0,-math.sin(a)),Vector3.UP
    local forward=Vector3(math.sin(a),0,math.cos(a))
    local open=ease(charge/.4)
    local center=palm+forward*.12
    local r=.08+.20*open
    local spin=self.time*2.6
    for i=1,12 do
        local t=spin+i*TAU/12
        put(self.canvas,center+(right*math.cos(t)+up*math.sin(t))*r,.013,i%3==0 and INK.G or INK.R)
    end
    -- 内圈六瓣反向转，满蓄时变亮
    for j=1,6 do
        local t=-spin*1.3+j*TAU/6
        local radial=right*math.cos(t)+up*math.sin(t)
        for k=1,3 do
            put(self.canvas,center+radial*(r*(.22+.2*k)),.011,charge>=.5 and INK.W or INK.R)
        end
    end
    -- 沙粒从身边螺旋汇聚到掌心
    self.sandAcc=self.sandAcc+40*dt
    while self.sandAcc>=1 do
        self.sandAcc=self.sandAcc-1
        local a0=self.time*7+self.sandAcc*3.1+math.random()*TAU
        local r0,h0=.55+math.random()*.35,(math.random()-.4)*.7
        local swirl=math.random()<.5 and 1 or -1
        self.sand:Spawn{pos=center,life=.32,size=.016+.008*math.random(),
            colors=math.random()<.3 and RAMP_GOLD or RAMP_RED,
            fn=function(m,_,u)
                local k=1-ease(u)
                local ang=a0+swirl*u*2.4
                m.pos=center+(right*math.cos(ang)+forward*math.sin(ang))*(r0*k)+Vector3.UP*(h0*k)
            end}
    end
end

function FX:Update(dt,shots,palm,charge,yaw)
    self.time=self.time+dt
    local canvas=self.canvas
    if palm and charge then chargeSigil(self,dt,palm,yaw,charge) else self.sandAcc=0 end
    for _,shot in ipairs(shots) do ---@cast shot CompanionShot
        if shot.delay<=0 then
            local v=(shot.position-shot.previous) --[[@as Vector3]]
            local forward=v:Length()>1e-4 and v:Normalized() or Vector3.FORWARD
            local up=flightBasis(forward)
            local fold=.15+.95*(.5+.5*math.sin(shot.age*30+shot.lane*1.7))
            pixelButterfly(canvas,shot.position,forward,up,fold,.020,shot.age<.06)
            -- 每飞过 ~9cm 撒一颗沙
            shot.carry=(shot.carry or 0)+v:Length()
            while shot.carry>=.09 do
                shot.carry=shot.carry-.09
                shot.grain=(shot.grain or 0)+1
                local g=shot.grain
                self.sand:Spawn{pos=shot.position-forward*(.06+shot.carry)+up*(.03*math.sin(g*2.4)),
                    vel=up*.25-forward*.3,life=.26+.04*(g%3),size=g%4==0 and .026 or .017,
                    colors=g%3==0 and RAMP_GOLD or RAMP_RED,drag=2.2}
            end
        end
    end
    flush(canvas)
    self.sand:Update(dt)
    self.stars:Update(dt)
    self.debris:Update(dt)
    self.node.enabled=canvas.prev>0 or self.sand:Count()>0 or self.stars:Count()>0 or #(self.debris.live --[[@as table]])>0
end

-- ---------------------------------------------------------------- 护盾蝴蝶
-- 每只环绕蝴蝶就是一次格挡：挡一下，离攻击方向最近的那只冲过去、在受击面
-- 炸成彼岸花像素环；剩几只蝴蝶就还能挡几下。护盾到期时剩下的蝴蝶散成沙。
local WARD_CELL=.03
local ORBIT_R,ORBIT_SPEED,CHEST=.88,1.55,.98

---@param center Vector3
---@param bird WardBird
local function orbitPoint(center,bird,now)
    local a=now*ORBIT_SPEED*bird.dir+bird.phase
    local r=ORBIT_R+.12*math.sin(2*a+bird.phase)
    local h=CHEST-.18+bird.lane*.22+.08*math.sin(a*1.5+bird.phase)
    return Vector3(center.x+math.sin(a)*r,center.y+h,center.z+math.cos(a)*r)
end

function FX:InitWards(scene)
    self.wardNode=scene:CreateChild('LongnuWardButterflies')
    self.wardCanvas=newCanvas(self.wardNode,'WardButterflyPixels',720)
    self.wardSand=VoxelFX.Motes(self.wardNode,'WardSand',260,'square',true)
    self.wardStars=VoxelFX.Motes(self.wardNode,'WardStars',40,'star',true)
    self.wardDebris=VoxelFX.Debris(self.wardNode,48,true)
    self.barriers={player={birds={}},companion={birds={}}}
    self:ClearWards()
end

function FX:ClearWards()
    self.wardTime=0
    self.wardSand:Clear()
    self.wardStars:Clear()
    self.wardDebris:Clear()
    for _,barrier in pairs(self.barriers) do barrier.birds,barrier.on=nil,false end
    flush(self.wardCanvas)
    self.wardNode.enabled=false
end

-- 护盾到期由 Wards 自己把剩下的蝴蝶散掉；保留接口给旧调用方。
function FX:Shatter() end

---@param at Vector3
---@param toward Vector3
local function block(self,at,toward)
    local right=Vector3(toward.z,0,-toward.x)
    if right:Length()<.001 then right=Vector3.RIGHT else right=right:Normalized() end
    lilyRing(self.wardSand,at,right,Vector3.UP,.10,.70,.40,5,.030)
    for k=1,10 do
        local a=k*.628
        local out=right*math.cos(a)+Vector3.UP*math.sin(a)
        self.wardDebris:Spawn{pos=at+out*.1,vel=toward*(1.0+.3*(k%3))+out*(1.1+.25*(k%4))+Vector3.UP*.6,
            size=.034+.01*(k%3),grav=6,spin=240,life=.4+.04*(k%4),color=k%3==0 and INK.G or INK.R,glow=.6}
    end
    for i=1,2 do
        self.wardStars:Spawn{pos=at+right*(i==1 and .1 or -.1),vel=Vector3.UP*.3,life=.38,size=.06,colors=RAMP_CREAM}
    end
end

local function dissolve(self,bird)
    for k=1,12 do
        local a=k*2.4
        self.wardSand:Spawn{pos=bird.pos+Vector3(math.cos(a)*.1,(k%4)*.03,math.sin(a)*.1),
            vel=Vector3(math.cos(a)*.3,.45+.1*(k%3),math.sin(a)*.3),life=.45+.05*(k%3),size=.02,
            colors=k%3==0 and RAMP_GOLD or RAMP_RED,drag=1.6}
    end
end

---@param source Vector3
---@param center Vector3
local function startBarrier(barrier,source,count,center,now)
    barrier.on,barrier.birds=true,{}
    for i=1,count do
        ---@type WardBird
        local bird={phase=(i-1)*TAU/count,dir=1,lane=(i-1)%3-1,state='enter',t=-(i-1)*.09,from=source,
            grain=i}
        bird.pos=source
        bird.prev=source
        barrier.birds[i]=bird
        bird.goal=orbitPoint(center,bird,now)
    end
end

function FX:Wards(dt,wards,player,companion)
    self.wardTime=self.wardTime+dt
    local now=self.wardTime
    local canvas=self.wardCanvas
    local any=false
    for wearer,barrier in pairs(self.barriers) do
        local ward=wards[wearer]
        local feet=wearer=='player' and player or companion
        if ward and not barrier.on and ward.charges>0 then
            -- 开盾：给诺米的蝴蝶从龙娘胸口飞过去，龙娘自己的从身上散开
            local source=(companion or feet)+Vector3.UP*CHEST
            startBarrier(barrier,source,ward.charges+(ward.flash>0 and 1 or 0),feet,now)
        end
        local birds=barrier.birds
        if birds then
            local alive=0
            for _,bird in ipairs(birds) do
                if bird.state=='enter' or bird.state=='orbit' then alive=alive+1 end
            end
            local charges=ward and ward.charges or 0
            if alive>charges and ward and ward.angle and ward.flash>0 then
                -- 挡下一击：最近的一只冲向来袭方向
                local hit=Vector3(math.sin(ward.angle),0,math.cos(ward.angle))
                local best,score
                for _,bird in ipairs(birds) do
                    if bird.state=='enter' or bird.state=='orbit' then
                        local d=flat(bird.pos,feet)
                        local s=d:Length()>.01 and d:Normalized():DotProduct(hit) or -1
                        if not score or s>score then best,score=bird,s end
                    end
                end
                if best then
                    best.state,best.t,best.from=('dash'),0,best.pos
                    best.goal=feet+hit*.8+Vector3.UP*(CHEST+.05)
                    best.toward=hit
                    alive=alive-1
                end
            end
            if not ward or (ward.charges<=0 and alive>0 and not (ward.flash>0)) then
                for _,bird in ipairs(birds) do
                    if bird.state=='enter' or bird.state=='orbit' then dissolve(self,bird);bird.state='gone' end
                end
            end
            local live=0
            for _,bird in ipairs(birds) do
                bird.prev=bird.pos
                if bird.state=='enter' then
                    bird.t=bird.t+dt
                    local u=math.max(0,bird.t/.5)
                    local goal=orbitPoint(feet,bird,now)
                    local arc=Vector3.UP*(math.sin(math.min(1,u)*math.pi)*.6)
                    bird.pos=bird.from:Lerp(goal,ease(u))+arc
                    if u>=1 then bird.state='orbit' end
                elseif bird.state=='orbit' then
                    bird.pos=orbitPoint(feet,bird,now)
                elseif bird.state=='dash' then
                    bird.t=bird.t+dt
                    local u=bird.t/.09
                    bird.pos=bird.from:Lerp(bird.goal,ease(u))
                    if u>=1 then block(self,bird.goal,bird.toward);bird.state='gone' end
                end
                if bird.state~='gone' then
                    live=live+1
                    local v=(bird.pos-bird.prev) --[[@as Vector3]]
                    local forward=v:Length()>1e-5 and v:Normalized() or Vector3.FORWARD
                    local up=flightBasis(forward)
                    local fold=.2+.85*(.5+.5*math.sin(now*15+bird.phase*3))
                    pixelButterfly(canvas,bird.pos,forward,up,fold,WARD_CELL,bird.state=='dash')
                    bird.carry=(bird.carry or 0)+v:Length()
                    while bird.carry>=.11 do
                        bird.carry=bird.carry-.11
                        bird.grain=bird.grain+1
                        local g=bird.grain
                        self.wardSand:Spawn{pos=bird.pos-forward*.1+up*(.04*math.sin(g*2.4)),vel=up*.15,
                            life=.34+.05*(g%3),size=g%4==0 and .026 or .018,colors=g%3==0 and RAMP_GOLD or RAMP_RED,drag=2}
                    end
                end
            end
            if live==0 and not ward then barrier.birds,barrier.on=nil,false end
            if live==0 and ward and ward.charges<=0 then barrier.on=true end
            any=any or live>0
        end
    end
    flush(canvas)
    self.wardSand:Update(dt)
    self.wardStars:Update(dt)
    self.wardDebris:Update(dt)
    self.wardNode.enabled=any or self.wardSand:Count()>0 or self.wardStars:Count()>0 or #(self.wardDebris.live --[[@as table]])>0
end

return FX
