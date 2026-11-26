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
    return {CreateComponent=function()
        local g={SetDynamic=noop,SetNumGeometries=noop,SetMaterial=noop,DefineNormal=noop,groups={}}
        function g:BeginGeometry(k) self.current=k;self.groups[k]=0 end
        function g:DefineVertex(v)
            assert(v.x==v.x and v:Length()<100)
            self.groups[self.current]=self.groups[self.current]+1
        end
        function g:Commit() for _,n in pairs(self.groups) do assert(n%3==0) end end
        meshes[#meshes+1]=g
        return g
    end}
end
Color=function(r,g,b,a) return {r=r,g=g,b=b,a=a} end
Variant=function(v) return v end
cache={GetResource=function(_,_,id) return id end}
Material={new=function() return {SetTechnique=noop,SetShaderParameter=noop,SetCullMode=noop} end}
local fx=require('dragon.ButterflyFlight').New(scene)
fx:InitWards(scene)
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
tick(1,true);assert(fx.wardNode.enabled and meshes[2].groups[3]>0)
assert(c:Protect('player',info) and not c.wards.player and shatters==1)
assert(not c:Protect('player',info) and c.wards.companion.charges==2)
assert(c:Protect('companion',info));tick(182);assert(not c.wards.companion and shatters==2)
assert(not c:Protect('companion',info));tick(180);assert(c:Protect('companion',info))
assert(c.wards.player.charges==2 and c.wards.companion.charges==1)
assert(c.SetMode(1));assert(not next(c.wards) and not fx.wardNode.enabled)
assert(not c:Protect('player',info))
enemies={};c:Withdraw();assert(not shown and not c.position and not c.Recall())
tick(50);assert(not shown)
local model=require('game.LongnuYSMData')
local owned={}
for _,b in ipairs(model.bones) do assert(not b.parent or owned[b.parent]);owned[b.name]=true end
assert(owned.arm_right and owned.RightHandLocator and model.animations.idle and model.animations.run)
assert(#model.cubes>1000 and model.texture=='Textures/Characters/longnu.png')
print('PASS follow, landing, exclusions, merged grants, aggro interrupt, recall, occlusion, three butterflies, cooldown, dual ward, meshes, asset')
