-- Lua 5.4, with scene and inventory ports replaced. Exercise the production AI,
-- VFX mesh generation, timeline and the real model's required bones/clips.
package.path='scripts/?.lua;'..package.path
local V={}
V.__index=V
Vector3=setmetatable({}, {__call=function(_,x,y,z) return setmetatable({x=x,y=y,z=z},V) end})
function V.__add(a,b) return Vector3(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return Vector3(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__mul(a,n) return Vector3(a.x*n,a.y*n,a.z*n) end
function V.__div(a,n) return a*(1/n) end
function V:Length() return math.sqrt(self.x^2+self.y^2+self.z^2) end
function V:Normalized() assert(self:Length()>1e-14);return self/self:Length() end
function V:CrossProduct(b) return Vector3(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
Vector3.ZERO,Vector3.UP,Vector3.FORWARD,Vector3.RIGHT=Vector3(0,0,0),Vector3(0,1,0),Vector3(0,0,1),Vector3(1,0,0)
local function noop() end
local scene={}
local meshes={}
function scene:CreateChild()
    local node={enabled=true,children={},CreateChild=self.CreateChild,SetDeepEnabled=function(n,on)
        n.enabled=on
        for _,child in ipairs(n.children) do child:SetDeepEnabled(on) end
    end,CreateComponent=function(_,kind)
        if kind=='StaticModel' then return {SetModel=noop,SetMaterial=noop} end
        if kind=='BillboardSet' then
            return {slots={},SetMaterial=noop,SetRelative=noop,SetSorted=noop,Commit=noop,
                SetNumBillboards=function(bb,n) for j=0,n-1 do bb.slots[j]={} end end,
                GetBillboard=function(bb,j)return bb.slots[j] end}
        end
        local g={SetDynamic=noop,SetNumGeometries=noop,SetMaterial=noop,DefineNormal=noop,groups={},vertices={}}
        function g:BeginGeometry(k) self.current=k;self.groups[k]=0 end
        function g:DefineVertex(v)
            assert(v.x==v.x and v:Length()<100)
            self.groups[self.current]=self.groups[self.current]+1
            if self.capture then self.vertices[#self.vertices+1]={p=v} end
        end
        function g:DefineTexCoord(uv) if self.capture then self.vertices[#self.vertices].uv=uv end end
        function g:DefineNormal(n) if self.capture then self.vertices[#self.vertices].normal=n end end
        g.capture=#meshes>=2
        function g:Commit() for _,n in pairs(self.groups) do assert(n%3==0) end end
        meshes[#meshes+1]=g
        return g
    end}
    self.children=self.children or {}
    self.children[#self.children+1]=node
    return node
end
Color=function(r,g,b,a) return {r=r,g=g,b=b,a=a} end
Variant=function(v) return v end
Vector2=function(x,y)return {x=x,y=y}end
Vector4=function(x,y,z,w)return {x=x,y=y,z=z,w=w}end
local quat={__mul=function(a,b)return a end}
Quaternion=function(angle,axis)return setmetatable({angle=angle,axis=axis},quat) end
Image=function() return {SetSize=noop,SetPixel=noop} end
Texture2D={new=function()return {SetNumLevels=noop,SetFilterMode=noop,SetData=noop}end}
cache={GetResource=function(_,_,id) return id end}
Material={new=function() return {SetTechnique=noop,SetShaderParameter=function(s,k,v)s[k]=v end,SetCullMode=noop,
    SetSurfaceTexture=noop,SetSurfaceShader=function(_,path)return path=='Shaders/BLGL/CrystalWard.shader' or path=='Shaders/BLGL/WardSpirit.shader' or path=='Shaders/BLGL/VoxelSprite.shader' or path=='Shaders/BLGL/VoxelCube.shader' end} end}
GetPlatform=function() return 'Mac OS X' end
local fx=require('dragon.ButterflyFlight').New(scene)
fx:InitWards(scene)
-- One six-sided micro-block per occupied cell; validate the actual grid,
-- open area and staircase outline rather than just the mesh bounds.
assert(#meshes==12)
for j=3,#meshes do
    local vertices=meshes[j].vertices
    assert(#vertices%36==0)
    local cells,outline,interior={},0,0
    for i=1,#vertices,36 do
        local a,c=vertices[i],vertices[i+2]
        local center=(a.p+c.p)*.5
        assert(center.z>0 and vertices[i+6].p.z<0)
        local x,y=math.floor(center.x/.034+.5),math.floor(center.y/.034+.5)
        local key=x..','..y
        assert(not cells[key]);cells[key]=true
        if a.uv.x>0 then outline=outline+1 else interior=interior+1 end
    end
    assert(outline>=56 and interior>20 and interior<50)
    assert(cells['0,11'] and cells['0,-11'] and cells['10,0'] and cells['-10,0'])
    assert(not cells['1,1'] and not cells['10,10'])
end
for _,barrier in pairs(fx.barriers) do
    assert(#barrier.plates==5)
    for i,plate in ipairs(barrier.plates) do
        local neighbour=barrier.plates[i%5+1]
        assert(not plate.node.enabled)
        assert(math.abs(plate.offset:Length()-1.02)<1e-6)
        assert(math.abs((plate.offset-neighbour.offset):Length()-2*1.02*math.sin(math.pi/5))<1e-6)
        assert((plate.offset-neighbour.offset):Length()-.82>.37)
    end
end

local p=Vector3.ZERO
local y,solid,blocked,shown=0,true,false,false
local drops,notices,hits,stuns,casts,bursts,shatters=2,{},0,0,0,0,0
local enemy={active=true,aggro=true,position=Vector3(0,0,6)}
enemy.hurtShapes={{enabled=true,center=enemy.position+Vector3.UP,radius=.48}}
function enemy:ApplyHit(info)
    assert(info.dmg==4 and info.poise>0 and info.kind=='butterfly')
    assert(math.abs((info.pos-self.hurtShapes[1].center):Length()-.48)<.0001,'surface contact')
    hits=hits+1
    return {hit=true}
end
function enemy:Stumble(t) assert(t>0 and t<.3);stuns=stuns+1 end
local enemies={enemy}
local hand, heading, moveSpeed
local c=require('dragon.DragonCompanion').New({
    player=function() return p end,yaw=function() return y end,
    show=function(v) shown=v end,ground=function(q) if solid then return q end end,
    wall=function() return blocked end,enemies=function() return enemies end,
    pose=function(pos,yaw,speed,casting)
        hand=pos+Vector3(0,casting and 1.4 or .8,0)
        heading,moveSpeed=yaw,speed
    end,
    hand=function() return hand end,clearFX=function() fx:Clear() end,
    fx=function(...) fx:Update(...) end,
    wardFX=function(...) fx:Wards(...) end,clearWards=function() fx:ClearWards() end,
    shatter=function(...) shatters=shatters+1;fx:Shatter(...) end,
    impact=function(pos) bursts=bursts+1;fx:Impact(pos) end,
    sound=function(id) if id=='bow_fire' then casts=casts+1 end end,
    say=function(s) notices[#notices+1]=s end,
    drop=function(_,filter)
        if drops>0 and not filter.wood_resin then return {position=Vector3(1,0,1),itemId='wood_resin',id=drops,count=1} end
    end,
    claim=function(id,pos) assert(id==drops and (pos-Vector3(1,0,1)):Length()<=1);drops=drops-1;return true end
})
c.roam=false -- 旧回归逐项验证静止、追赶与出手；闲逛和绕圈在文件末尾单独验证
local function tick(n,engaged,ground,paused)
    for _=1,n do c:Update(.05,ground~=false,paused==true,engaged==true) end
end
assert(c.GetMode()==4 and c.SetMode(1) and not c.SetMode(5) and not c.SetMode('assist'))
c.pending=true;tick(1,false,false);assert(not shown)
solid=false;tick(1);assert(not shown and c.pending)
solid=true;tick(1);assert(shown and c.position.z<0 and c.position:Length()>=1.5 and c.position:Length()<=2.5)
local spawn=c.position
local spawnHeading=heading
y=90;p=spawn+Vector3(0,0,4.4);tick(30)
assert(c.position==spawn and heading==spawnHeading and moveSpeed==0,'wait within the start radius even when facing changes')
p=spawn+Vector3(0,0,4.6);tick(1)
assert(c.position.z>spawn.z and heading==0 and moveSpeed>0,'chase the player in world space')
y=180;tick(30)
assert(math.abs((c.position-p):Length()-2.5)<.01 and moveSpeed==0,'continue past the start radius and then stop')
local stopped=c.position
p=stopped+Vector3(20,0,0);solid=false;tick(40)
assert(c.position==stopped and moveSpeed==0,'blocked chase waits on safe ground')
solid=true;tick(1)
assert(c.position.x>stopped.x and c.position.x-stopped.x<.4 and heading==90,'resume by moving, without snapping')
p=Vector3.ZERO;tick(1)
assert(c.Recall())
assert(c.SetMode(2))
local filter={wood_resin=true};assert(c.SetFilter(filter));filter.wood_resin=false
c.GetFilter().wood_resin=nil
tick(20);assert(drops==2)
assert(not c.SetFilter({wrong=true}));assert(c.SetFilter({}))
tick(2,false);assert(c.drop and drops==2);tick(10,true);assert(not c.drop and drops==2)
tick(40);assert(drops==0 and #notices==1 and notices[1]:find('+2',1,true))
assert(c.Recall() and (c.position-p):Length()<2.5)
assert(c.SetMode(3));blocked=true;tick(30,true);assert(casts==0)
blocked=false;tick(5,true);assert(c.charge and fx.node.enabled and meshes[1].groups[0]>20)
tick(5,true);assert(casts==1 and #c.shots==3 and hits==0)
blocked=true;tick(1,true);assert(#c.shots==0 and hits==0)
blocked=false;tick(65,true);assert(casts==1)
tick(28,true);assert(casts==2 and hits==3 and bursts==1 and stuns==3)
local info={dmg=8,pos=Vector3(1,0,0),dir=Vector3.FORWARD}
assert(c:Protect('player',info) and c.wards.player.charges==1 and c.wards.companion.charges==2)
tick(1,true);assert(fx.wardNode.enabled)
local playerBarrier=fx.barriers.player
local hitCount=0
for i,plate in ipairs(playerBarrier.plates) do
    if plate.lit then
        assert(plate.material.impact.x>0 and plate.material.impact.y>0)
        local hitYaw=playerBarrier.node.rotation.angle*math.pi/180-.78*.05+plate.phase
        assert(math.sin(hitYaw)>=math.cos(math.pi/4))
        hitCount=hitCount+1
    end
    assert(plate.node.enabled and not fx.barriers.companion.plates[i].lit)
    assert(math.abs(plate.node.position.y)<=.055)
end
assert(hitCount==1 or hitCount==2)
assert(#fx.debris.live==18)
assert(meshes[2].groups[0]==2*4*2*4*6)
assert(playerBarrier.node.position.y==.95)
local yaw,height=playerBarrier.node.rotation.angle,playerBarrier.plates[1].node.position.y
tick(1,true)
assert(#fx.debris.live==18,'one burst per incoming hit')
assert(playerBarrier.node.rotation.angle>yaw and playerBarrier.plates[1].node.position.y~=height)
assert(c:Protect('player',info) and not c.wards.player and shatters==1)
assert(not c:Protect('player',info) and c.wards.companion.charges==2 and #fx.debris.live==36)
assert(c:Protect('companion',info));tick(182);assert(not c.wards.companion and shatters==2)
assert(not c:Protect('companion',info));tick(180);assert(c:Protect('companion',info))
assert(c.wards.player.charges==2 and c.wards.companion.charges==1)
assert(c.SetMode(1));assert(not next(c.wards) and not fx.wardNode.enabled)
assert(not c:Protect('player',info))
-- 闲逛与战斗走位
local function flat(a,b) return Vector3(a.x-b.x,0,a.z-b.z) end
c.roam=true;enemies={};p=Vector3.ZERO;y=0
assert(c.SetMode(1) and c.Recall())
local roamStart,roamMax,roamMoved,roamIdle=c.position,0,0,0
local roamSpeeds={}
for _=1,400 do
    tick(1)
    roamMax=math.max(roamMax,(c.position-p):Length())
    if moveSpeed>0 then roamMoved=roamMoved+1;roamSpeeds[moveSpeed]=true else roamIdle=roamIdle+1 end
end
assert(roamMoved>60 and roamIdle>60,'闲逛：走走停停，不是一直走也不是一直站')
assert(roamMax<=4.6,'闲逛始终在起追距离以内：'..roamMax)
for speed in pairs(roamSpeeds) do assert(speed<=3.5,'闲逛速度小于追赶速度') end
assert((c.position-roamStart):Length()>.2 or roamMoved>60)
local far=Vector3(30,0,0);p=far;tick(1);tick(100)
assert((c.position-far):Length()<4.6,'诺米走远后仍回到身边：'..(c.position-far):Length())
p=Vector3.ZERO;assert(c.Recall())
assert(c.SetMode(4))
local standing=c.position;tick(100)
assert(c.position==standing and moveSpeed==0,'原地待命不闲逛')
assert(c.SetMode(2) and c.Recall());drops=0
roamMoved=0;for _=1,200 do tick(1);if moveSpeed>0 then roamMoved=roamMoved+1 end end
assert(roamMoved>20,'拾取优先没有掉落时也会闲逛')
-- 战斗：冷却中不站桩，在 5–10 米环带内绕敌人转圈，且始终面向敌人
enemy.position=Vector3(0,0,6);enemy.hurtShapes[1].center=enemy.position+Vector3.UP
enemies={enemy};assert(c.SetMode(3) and c.Recall());blocked=false
tick(1,true)
local path,last,minDist,maxDist,sides=0,c.position,99,0,{}
for _=1,160 do
    c.cooldown=3.5
    tick(1,true)
    path=path+(c.position-last):Length();last=c.position
    local d=flat(c.position,enemy.position):Length()
    minDist,maxDist=math.min(minDist,d),math.max(maxDist,d)
    local sideKey=c.position.x>enemy.position.x and 'r' or 'l';sides[sideKey]=true
    local face=flat(enemy.position,c.position)
    assert(math.abs(((heading-math.deg(math.atan(face.x,face.z))+180)%360)-180)<1,'绕圈时面向敌人')
end
assert(path>12,'战斗走位：冷却中持续移动 '..path)
assert(minDist>=4.8 and maxDist<=10.2,'始终留在环带内 '..minDist..'~'..maxDist)
assert(sides.r and sides.l,'会换方向，来回绕')
c.cooldown=0;c.recoil=0;tick(1,true);local castAt=c.position
tick(3,true);assert(c.charge and c.position==castAt and moveSpeed==0,'出手前摇站定')
assert(c.SetMode(1)) -- 退出战斗清空走位状态
assert(not c.strafe)
print('PASS roam keeps near the player, stays idle in stay mode, pickup mode roams, combat strafe orbits inside the ring and faces the enemy')

-- Both preferences remain live on the same follower. A confirmed fight wins
-- over an available drop, which is reconsidered after combat ends.
blocked=false;enemies={enemy};drops=1
assert(c.SetBehavior(false,true,true) and c.Recall())
local before=casts
c.cooldown=0;tick(60,true)
assert(casts>before and drops==1 and not c.drop)
tick(60,false);assert(drops==0)
print('PASS simultaneous assist and pickup, combat priority and resumption')

enemies={};c:Withdraw();assert(not shown and not c.position and not c.Recall())
tick(50);assert(not shown)
local model=require('game.LongnuYSMData')
local owned={}
for _,b in ipairs(model.bones) do assert(not b.parent or owned[b.parent]);owned[b.name]=true end
assert(owned.arm_right and owned.RightHandLocator and model.animations.idle and model.animations.run)
assert(#model.cubes>1000 and model.texture=='Textures/Characters/longnu.png')
print('PASS follow, landing, exclusions, merged grants, aggro interrupt, recall, occlusion, three butterflies, cooldown, dual ward, meshes, asset')

print('PASS five spaced regular hexes per wearer, horizontal orbit, independent bob and directional impact')

fx:ClearWards()
fx:Wards(.1,{player={flash=.22,angle=.1*.78+math.pi/5}},Vector3.ZERO,Vector3.ZERO)
for i,plate in ipairs(playerBarrier.plates) do
    assert(plate.lit==(i<=2))
end
fx:Wards(.23,{player={flash=0}},Vector3.ZERO,Vector3.ZERO)
for i=1,2 do assert(playerBarrier.plates[i].material.impact.y==0) end

-- The same pool and square sprite as an attack retain emitted motes in world space.
fx:ClearWards()
local ward={time=6,flash=0}
fx:Wards(.01,{player=ward},p,p)
local pool=playerBarrier.motes
local first=pool.list[1]
local firstPos=first.pos
assert(pool:Count()==8 and first.life==.35)
for _,plate in ipairs(fx.barriers.companion.plates) do assert(not plate.node.enabled) end
fx:Wards(.20,{player=ward},p+Vector3(.55,0,0),p)
assert(pool:Count()>40 and (first.pos-firstPos):Length()<1e-6)
fx:Wards(.11,{},p,p)
local sprite=pool.bb:GetBillboard(first.idx)
assert(sprite.enabled and sprite.size.x==first.size*.5)
assert(pool:Count()>0 and (sprite.position-firstPos):Length()<1e-6)
fx:Wards(.24,{},p,p)
assert(pool:Count()==0 and not sprite.enabled)
fx:Wards(.01,{player=ward},p,p)
fx:Wards(.05,{player=ward},p+Vector3(8,0,0),p)
assert(pool:Count()==8)
for _,m in ipairs(pool.list) do assert(m.pos.x>p.x+6) end
fx:ClearWards()
assert(pool:Count()==0 and #fx.debris.live==0 and not playerBarrier.last)
print('PASS open voxel lattice, directional 18-cube bursts, world-space square mote chain, stepped shrink, 0.35 s expiry and teleport reset')
