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
function V:Lerp(b,t)return self+(b-self)*t end
function V:DotProduct(b)return self.x*b.x+self.y*b.y+self.z*b.z end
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
assert(fx.canvas.n==1800 and fx.circle.n==700 and fx.wardCanvas.n==720)
assert(not fx.wardCanvas.node.enabled and not fx.wardNode.enabled)

local p=Vector3.ZERO
local y,solid,blocked,shown=0,true,false,false
local drops,notices,hits,stuns,casts,bursts,shatters=2,{},0,0,0,0,0
local enemy={active=true,aggro=true,state='CHASE',position=Vector3(0,0,6)}
enemy.hurtShapes={{enabled=true,center=enemy.position+Vector3.UP,radius=.48}}
function enemy:ApplyHit(info)
    assert(info.dmg==1.2 and info.poise>0 and info.kind=='butterfly')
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
    impact=function(...) bursts=bursts+1;fx:Impact(...) end,
    sound=function(id) if id=='bow_fire' then casts=casts+1 end end,
    say=function(s) notices[#notices+1]=s end,
    drop=function(_,filter)
        if drops>0 and not filter.wood_resin then return {position=Vector3(1,0,1),itemId='wood_resin',id=drops,count=1} end
    end,
    claim=function(id,pos) assert(id==drops and (pos-Vector3(1,0,1)):Length()<=1);drops=drops-1;return true end
})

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
p=spawn+Vector3(0,0,6.6);tick(1)
assert(c.position.z>spawn.z and moveSpeed>0,'chase the player in world space')
y=180;tick(30)
assert((c.position-p):Length()<3 and moveSpeed==0,'continue past the start radius and then stop')
local stopped=c.position
p=stopped+Vector3(20,0,0);solid=false;tick(40)
assert(c.position==stopped and moveSpeed==0,'blocked chase waits on safe ground')
solid=true;tick(1)
assert(c.position.x>stopped.x and c.position.x-stopped.x<=.53,'resume by moving, without snapping')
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
blocked=false
local function beginCast()
    for _=1,160 do
        tick(1,true)
        if c.cast then return c.cast end
    end
    error('companion did not start channeling')
end
local blockedCast=beginCast()
assert(blockedCast.windup==.6 and blockedCast.channel==2.2)
tick(8,true)
assert(fx.node.enabled and fx.circle.prev>0 and blockedCast.spawned==0 and hits==0)
for _=1,8 do if blockedCast.spawned>0 then break end;tick(1,true) end
assert(casts==1 and blockedCast.spawned==1 and #c.shots==1 and fx.canvas.prev>0)
blocked=true;tick(1,true)
assert(#c.shots==0 and hits==0 and bursts==1,'wall intercepts the first projectile')
tick(72,true)
assert(hits==0 and not c.cast and #c.shots==0)
local wallBursts=bursts
blocked=false
local clearCast=beginCast()
for _=1,80 do
    local previous=clearCast.spawned
    tick(1,true)
    assert(clearCast.spawned-previous<=1,'release butterflies progressively')
    if clearCast.done and #c.shots==0 then break end
end
assert(clearCast.done and clearCast.spawned==19 and hits==19)
assert(clearCast.volley.hits==hits and bursts==wallBursts+hits and stuns==4)
local info={dmg=8,pos=Vector3(1,0,0),dir=Vector3.FORWARD}
assert(c:Protect('player',info) and c.wards.player.charges==2 and c.wards.companion.charges==3)
tick(1,true);assert(fx.wardNode.enabled and fx.wardCanvas.prev>0)
local barrier=fx.barriers.player
assert(#barrier.birds==3 and #fx.barriers.companion.birds==3)
local dash=0
for _,bird in ipairs(barrier.birds) do
    if bird.state=='dash' then
        assert(bird.toward.x>.99);dash=dash+1
    end
end
assert(dash==1)
tick(1,true)
assert(#fx.wardDebris.live==10 and fx.wardSand:Count()>0)
tick(1,true);assert(#fx.wardDebris.live==10,'one burst per block')
assert(c:Protect('player',info));tick(2,true)
assert(c:Protect('player',info) and c.wards.player.charges==0)
assert(not c:Protect('player',info) and c.wards.companion.charges==3)
tick(8,true);assert(not c.wards.player and shatters==1)
assert(c:Protect('companion',info));tick(182);assert(not c.wards.companion and shatters==2)
assert(not c:Protect('companion',info));tick(180);assert(c:Protect('companion',info))
assert(c.wards.player.charges==3 and c.wards.companion.charges==2)
assert(c.SetMode(1));assert(not next(c.wards) and not fx.wardNode.enabled)
assert(not c:Protect('player',info))
-- 闲逛与战斗走位
local function flat(a,b) return Vector3(a.x-b.x,0,a.z-b.z) end
enemies={};p=Vector3.ZERO;y=0
assert(c.SetMode(1) and c.Recall())
local roamStart,roamMax,roamMoved,roamIdle=c.position,0,0,0
local roamSpeeds={}
for _=1,400 do
    tick(1)
    roamMax=math.max(roamMax,(c.position-p):Length())
    if moveSpeed>0 then roamMoved=roamMoved+1;roamSpeeds[moveSpeed]=true else roamIdle=roamIdle+1 end
end
assert(roamMoved>60 and roamIdle>60,'闲逛：走走停停，不是一直走也不是一直站')
assert(roamMax<=5.5,'闲逛始终在起追距离以内：'..roamMax)
for speed in pairs(roamSpeeds) do assert(speed<=3.5,'闲逛速度小于追赶速度') end
assert((c.position-roamStart):Length()>.2 or roamMoved>60)
local far=Vector3(30,0,0);p=far;tick(1);tick(100)
assert((c.position-far):Length()<5.5,'诺米走远后仍回到身边：'..(c.position-far):Length())
p=Vector3.ZERO;assert(c.Recall())
assert(c.SetMode(4))
local standing=c.position;tick(100)
assert(c.position==standing and moveSpeed==0,'原地待命不闲逛')
assert(c.SetMode(2) and c.Recall());drops=0
roamMoved=0;for _=1,200 do tick(1);if moveSpeed>0 then roamMoved=roamMoved+1 end end
assert(roamMoved>20,'拾取优先没有掉落时也会闲逛')
-- Reposition within casting range, then stop to cast while facing the enemy.
enemy.position=Vector3(0,0,6);enemy.hurtShapes[1].center=enemy.position+Vector3.UP
enemies={enemy};assert(c.SetMode(3) and c.Recall());blocked=false
for _=1,140 do tick(1,true);if c.cast then break end end
assert(c.cast and moveSpeed==0 and c.target==enemy)
local face=flat(enemy.position,c.position)
assert(face:Length()>=4.5 and face:Length()<=12 and math.abs(((heading-math.deg(math.atan(face.x,face.z))+180)%360)-180)<25)
local castAt=c.position;tick(3,true)
assert(c.cast and c.position==castAt and moveSpeed==0)
assert(c.SetMode(1))
print('PASS free roaming, grounded pursuit, stationary standby and facing the target to cast')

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
print('PASS follow, landing, exclusions, merged grants, aggro interrupt, recall, occlusion, channeled butterflies, cooldown, dual ward, pixel sprites, asset')

assert(fx.wardSand:Count()==0 and #fx.wardDebris.live==0 and not fx.wardNode.enabled)
print('PASS pixel butterfly canvas, three ward intercepts, directional dash, debris and cleanup')
