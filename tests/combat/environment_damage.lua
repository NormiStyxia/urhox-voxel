-- Actual repaired GridHit and weapon code, offline voxel/physics adapter.
-- Native fracture/GPU cost and visible results still require Web acceptance.
local F=dofile('tests/combat/perf_support.lua')
local N=F.LoadNomi()
local E=require('combat.EnvironmentDamage')
local P=require('combat.Projectile')
local Damage=require('ruins.VoxelDamage')
-- The base animation mock omits Inverse and returns its tiny vector stub.
-- GridHit needs the full arithmetic value type for transformed ray normals.
local qm=getmetatable(Quaternion(0,0,0))
local multiply=qm.__mul
function qm:Inverse()return Quaternion(self.w,-self.x,-self.y,-self.z)end
function qm.__mul(a,b)
    local v=multiply(a,b)
    return b.w==nil and Vector3(v.x,v.y,v.z) or v
end
local volumes,calls={},{}
local function volume(origin,size,dims,rotation,scale)
    rotation=rotation or Quaternion(0,0,0);scale=scale or Vector3(1,1,1)
    local removed={}
    local function key(x,y,z)return x..':'..y..':'..z end
    local node={worldPosition=origin,worldRotation=rotation,worldScale=scale,enabled=true}
    function node:IsEnabled()return self.enabled end
    function node:WorldToLocal(p)
        local d=rotation:Inverse()*(p-origin)
        return Vector3(d.x/scale.x,d.y/scale.y,d.z/scale.z)
    end
    function node:LocalToWorld(p)return origin+rotation*Vector3(p.x*scale.x,p.y*scale.y,p.z*scale.z)end
    local grid={}
    function grid:GetDimensions()return dims end
    function grid:IsSolid(x,y,z)
        return x>=0 and y>=0 and z>=0 and x<dims.x and y<dims.y and z<dims.z and not removed[key(x,y,z)]
    end
    function grid:GetVoxelMaterial()return 1 end
    function grid:Remove(x,y,z)removed[key(x,y,z)]=true end
    local v={destructible=true,collisionLayer=1,voxelSize=size,volumeId=#volumes+1,hardness=1,enabled=true}
    function v:IsEnabledEffective()return self.enabled end
    function v:GetNode()return node end
    function v:GetGrid()return grid end
    function v:GetPaletteDomain()return 0 end
    volumes[#volumes+1]=v
    return v
end
local world={}
function world:GetVolumeCount()return #volumes end
function world:GetVolume(i)return volumes[i+1] end
function world:ApplyDamage(v,center,radius,power)
    assert(v.destructible and not v.timeObject and v.collisionLayer==1,'only opted-in environment')
    assert(power==3,'do not bypass hardness with infinite power')
    local call={volume=v,center=center,radius=radius,removed=0};calls[#calls+1]=call
    if v.hardness>power then return 0 end
    local grid,node=v:GetGrid(),v:GetNode()
    local d=grid:GetDimensions()
    for x=0,d.x-1 do for y=0,d.y-1 do for z=0,d.z-1 do
        local p=node:LocalToWorld(Vector3((x+.5)*v.voxelSize,(y+.5)*v.voxelSize,(z+.5)*v.voxelSize))
        -- Conservative ragged radius: neighbours must STILL survive arrows.
        if grid:IsSolid(x,y,z) and (p-center):Length()<=radius*(self.damageEnvelope or 2) then
            grid:Remove(x,y,z);call.removed=call.removed+1
        end
    end end end
    if call.removed>0 then
        Damage.Observe(self,{GetPtr=function()return v end,GetInt=function()return call.removed end})
    end
    -- Reproduce the native engine defect while keeping real grid mutation.
    return self.misreports and 0 or call.removed
end
local actor=setmetatable({world=world,aimMask=1},{__index=N})
local castCount=0
local function cast(a,b)
    castCount=castCount+1
    local delta=b-a
    if delta:Length()<1e-8 then return nil end
    local h=actor:GridHit({origin=a,direction=delta:Normalized()},delta:Length())
    return h.hit and h.distance/delta:Length() or nil,h
end
local effects=0
local function new()
    return E.New({world=world,cast=cast,timeObject=function(v)return v.timeObject end,
        feedback=function(e)assert(e.removed>0);effects=effects+1 end})
end
local function reset()volumes={};calls={};castCount=0;effects=0;F.P.BeginFrame()end
local function hit(v,x,y,z)
    return {hit=true,volume=v,voxel={x=x,y=y,z=z},position=v:GetNode():LocalToWorld(Vector3(x*v.voxelSize,(y+.5)*v.voxelSize,(z+.5)*v.voxelSize)),normal=Vector3(-1,0,0)}
end
reset()
for _,size in ipairs({.0625,.125,.25,1}) do
    for _,scale in ipairs({Vector3(1,1,1),Vector3(.5,2,1),Vector3(-2,1,.5)}) do
        local v=volume(Vector3(12,4,-8),size,{x=4,y=4,z=4},Quaternion(0,37,0),scale)
        local damage=new();local h=hit(v,1,1,1)
        local before=F.P.revision
        assert(damage:Arrow({worldHit=h})==1,'one selected cell, including rotated/scaled volumes')
        assert(F.P.revision==before+2,'invalidate queries on both sides of damage callbacks')
        assert(v:GetGrid():IsSolid(0,1,1) and v:GetGrid():IsSolid(2,1,1))
        assert(damage:Arrow({worldHit=h})==0,'stale/empty cell cannot find another cell')
    end
end
local v=volume(Vector3.ZERO,.25,{x=4,y=8,z=4})
local damage=new();local h=hit(v,1,4,1)
local marks=0
damage.o.markHit=function(pos)
    assert((pos-h.position):Length()<.001)
    marks=marks+1
end
for _,field in ipairs({'destructible','enabled'}) do
    v[field]=false;assert(damage:Arrow({worldHit=h})==0);v[field]=true
end
v:GetNode().enabled=false;assert(damage:Arrow({worldHit=h})==0);v:GetNode().enabled=true
v.collisionLayer=2;assert(damage:Arrow({worldHit=h})==0);v.collisionLayer=1
assert(marks==0,'protected walls and disabled geometry stay unmarked')
v.timeObject,v.destructible=true,false
assert(damage:Arrow({worldHit=h})==0 and marks==1,'an arrow identifies a scripted time object without carving its volume')
v.timeObject,v.destructible=false,true
v.hardness=4;assert(damage:Arrow({worldHit=h})==0 and v:GetGrid():IsSolid(1,4,1));v.hardness=1
assert(damage:Arrow({})==0 and damage:Arrow({worldHit={hit=true}})==0,'missing target cannot dig')
assert(damage:Arrow({worldHit=hit(v,-1,0,0)})==0,'invalid cell rejected')
assert(damage:Arrow({worldHit=h})==1 and marks==2,'only confirmed contact marks ordinary rubble')
print('PASS arrow exact cell: size/rotation/scale, masks, protected/time objects, hardness, stale cells')

for _,fps in ipairs({30,60,120}) do
    reset();v=volume(Vector3.ZERO,.25,{x=8,y=12,z=8});damage=new()
    local swordMarks=0
    damage.o.markHit=function()swordMarks=swordMarks+1 end
    local feet=Vector3(-.8,0,.5)
    for frame=0,fps/5 do
        local t=frame/fps
        local root,tip=Vector3(-.4,1.5,.25+t*5),Vector3(.65,1.5,.25+t*5)
        damage:Melee(root,tip,feet,1,'sword_light_1',true,t)
        local n=#calls
        damage:Melee(root,tip,feet,1,'sword_light_1',true,t)
        assert(#calls==n,'same-frame/hitstop repeat cannot deepen cut')
    end
    assert(#calls>=1 and #calls<=7 and castCount<=E.MAX_RAYS,'one bounded wide cut at 30/60/120Hz')
    assert(effects>0 and swordMarks==1,'one impact marker per sword swing')
    for _,c in ipairs(calls) do assert(c.radius<=E.CUT_RADIUS and c.radius>E.LIGHT_RADIUS and c.center.y>feet.y+.15+c.radius*2) end
    for x=0,7 do for z=0,7 do assert(v:GetGrid():IsSolid(x,0,z),'floor intact')end end
    local n=#calls
    for _,id in ipairs({'plunge_start','plunge_loop','plunge_land','sword_light_6','unknown'}) do
        damage:Melee(Vector3(-.4,1.5,.5),Vector3(.5,1.5,.5),feet,2,id,true,1)
    end
    damage:Melee(Vector3(-.4,1.5,.5),Vector3(.5,1.5,.5),feet,3,'sword_light_1',false,2)
    assert(#calls==n,'removed/unknown clips and inactive attacks never excavate')
end
reset();v=volume(Vector3.ZERO,.25,{x=4,y=4,z=4});damage=new()
damage:Melee(Vector3(.5,1.5,.5),Vector3(.5,.2,.5),Vector3(-.8,0,.5),1,'sword_heavy_release',true,0)
assert(#calls==0,'upward-facing support protected even if destructible')
reset();v=volume(Vector3.ZERO,.25,{x=4,y=8,z=4});damage=new()
damage:Melee(Vector3(-.4,.3,.5),Vector3(.5,.3,.5),Vector3(-.8,0,.5),1,'sword_light_3',true,0)
assert(#calls==0,'foot-height side hits cannot dig ground')
reset()
local wall=volume(Vector3(-.5,0,0),.25,{x=1,y=12,z=8});wall.destructible=false
v=volume(Vector3.ZERO,.25,{x=4,y=12,z=8});damage=new()
damage:Melee(Vector3(-.1,1.5,.5),Vector3(.5,1.5,.5),Vector3(-1,0,.5),1,'sword_light_1',true,0)
assert(#calls==0,'LOS blocks damage through wall')
reset();v=volume(Vector3.ZERO,.25,{x=4,y=12,z=8});damage=new()
damage:Melee(Vector3(-.4,1.5,.5),Vector3(.5,1.5,.5),Vector3(-1,0,.5),2,'sword_heavy_release',true,0)
assert(#calls>=1 and #calls<=9 and calls[1].radius>E.HEAVY_RADIUS and calls[1].radius<=E.HEAVY_CUT_RADIUS)
print('PASS sword strip/budgets/duplicates/30-120Hz/ground/landing/occlusion')

reset()
local trunk=volume(Vector3.ZERO,.25,{x=4,y=12,z=4})
trunk.destructible=false
local treeContacts=0
local treeStrike=E.New({world=world,cast=cast,hitTree=function(h,feet,serial)
    assert(h.volume==trunk and feet.x==-.8 and serial==41)
    treeContacts=treeContacts+1
    return true
end})
local bladeRoot,bladeTip,treeFeet=Vector3(-.2,1.2,.5),Vector3(.5,1.2,.5),Vector3(-.8,0,.5)
treeStrike:Melee(bladeRoot,bladeTip,treeFeet,41,'sword_light_1',false,0)
assert(treeContacts==0,'no tree contact before the hit window')
treeStrike:Melee(bladeRoot,bladeTip,treeFeet,41,'sword_light_1',true,.1)
assert(treeContacts==1 and #calls==0,'register the real blade hit without breaking the trunk')

-- GridHit starts inside a solid cell with normal=(0,0,0). Visibility must
-- resolve its own exposed stone surface, not reject it as an unrelated wall.
for _,fps in ipairs({20,30,60,120}) do
    reset();v=volume(Vector3.ZERO,.25,{x=8,y=12,z=8});damage=new()
    damage:Melee(Vector3(.10,1.5,.5),Vector3(.65,1.5,.5),Vector3(-.8,0,.5),1,'sword_light_1',true,1/fps)
    assert(#calls>=1 and #calls<=7 and calls[1].removed>0,'inside-cell blade resolves exposed surface at '..fps..'Hz')
    assert(calls[1].center.x==.125,'cut first surface, not the hidden blade-origin cell')
    assert(v:GetGrid():IsSolid(7,5,2),'stone beyond the wide cut depth survives')
end
reset();v=volume(Vector3.ZERO,.25,{x=8,y=12,z=8});damage=new()
damage:Melee(Vector3(.7,1.5,.5),Vector3(1.2,1.5,.5),Vector3(-.8,0,.5),1,'sword_light_1',true,0)
assert(#calls==0,'same volume is not permission to carve a distant hidden surface')
reset()
local frontWall=volume(Vector3(-.5,0,0),.25,{x=1,y=12,z=8})
v=volume(Vector3.ZERO,.25,{x=8,y=12,z=8});damage=new()
damage:Melee(Vector3(.1,1.5,.5),Vector3(.65,1.5,.5),Vector3(-.8,0,.5),1,'sword_light_1',true,0)
assert(#calls==0,'even a destructible different volume must block the hidden blade')
reset();v=volume(Vector3.ZERO,.25,{x=8,y=12,z=8});damage=new()
damage:Melee(Vector3(.1,.3,.5),Vector3(.65,.3,.5),Vector3(-.8,0,.5),1,'sword_light_1',true,0)
assert(#calls==0,'inside-cell contact never relaxes floor clearance')
reset();v=volume(Vector3.ZERO,.25,{x=8,y=12,z=8});damage=new()
damage:Melee(Vector3(.1,1.5,.5),Vector3(.65,1.5,.5),Vector3(.1,.6,.5),1,'sword_light_1',true,0)
assert(#calls==0,'visibility origin inside solid cannot fabricate an exposed face')
print('PASS embedded blade: same-volume exposed contact, distance bound, different-volume wall, floor and embedded observer guards')

local function arrowCase(enemyFirst,initial,protected)
    reset();v=volume(Vector3(1,0,0),.25,{x=4,y=8,z=4});v.destructible=not protected
    damage=new()
    local count,enemyHits,drawVisible=0,0,nil
    local enemy={GetHurtShapes=function()return {{id='body',center=Vector3(.5,1.125,.375),radius=.1}}end,
        ApplyHit=function()enemyHits=enemyHits+1;return {hit=true}end}
    local pool=P.New({random=function()return .5 end,cast=cast,enemies=function()return enemyFirst and {enemy} or {}end,
        wallHit=function(event)count=count+1;assert(event.worldHit.volume==v);return damage:Arrow(event)>0 end,
        draw=function(_,visible)drawVisible=visible end})
    assert(pool:Fire(Vector3(0,1.125,.375),Vector3.RIGHT,1,{pierce=0},initial and Vector3(1.3,1.125,.375) or nil))
    pool:Update(.1);pool:Update(.1)
    if enemyFirst then assert(count==0 and #calls==0 and enemyHits==1,'nearest enemy wins')
    elseif protected then assert(count==1 and #calls==0 and pool.pool[1].embedded,'wall stops arrow')
    else assert(count==1 and #calls==1 and calls[1].removed==1 and not pool.pool[1].active and drawVisible==false,'retire once')end
end
arrowCase(false,false,false);arrowCase(false,true,false);arrowCase(true,false,false);arrowCase(false,false,true)
reset();v=volume(Vector3(1,0,0),.25,{x=4,y=8,z=4})
local predictor=P.NewPrediction()
for t=0,30 do P.Predict(predictor,Vector3(0,1.125,.375),Vector3.RIGHT,1,{},t*.016,false,10,cast,{})end
assert(#calls==0,'prediction is read-only')
print('PASS arrow flight/initial sweep/occlusion/retirement and read-only prediction')

local f=assert(io.open('scripts/ruins/RuinsScene.lua'));local source=f:read('*a');f:close()
local function extract(name)
    return assert(source:match('(local function '..name..'.-)\nend'))..'\nend\nreturn '..name
end
local captured={}
local env=setmetatable({combatEnvironment_={Melee=function(_,...)captured={...}end},
    Safe=function(_,fn,...)return pcall(fn,...)end,nomi_={Position=function()return Vector3.ZERO end},
    combatRig_={active='sword',visualState='hand',pose='hand',bladeRoot=Vector3(0,.2,0),bladeTip=Vector3(0,1.2,0),
        entries={sword={pivot={LocalToWorld=function(_,p)return p+Vector3(1,0,0)end}}}}}, {__index=_G})
local route=assert(load(extract('CombatMeleeEnvironment'),'Scene environment route','t',env))()
route({swingSerial=3,hitClip='sword_light_2',age=1},true)
assert(captured[1].x==1 and captured[2].y==1.2 and captured[4]==3 and captured[6]==true)
env.combatRig_.visualState='hang';route({swingSerial=3,hitClip='sword_light_2',age=1},true)
assert(captured[1]==nil and captured[2]==nil,'back-hanging weapon cannot damage world')
print('PASS Scene reads held blade only')

-- Real animation event clock -> CombatMoves.AfterPose -> damage. Tests above
-- exercise geometry; this catches missing or over-eager gameplay wiring.
local C=require('combat.CombatMoves')
local A=require('combat.CombatAnim')
local State=require('combat.CombatState')
local feet=Vector3(-.8,0,.5)
local rig={SetActive=function()end,SetPose=function()end,
    GetStats=function()return {attack=10,speed=1,reach=1,poise=6}end}
local function combat(clip,cancelOnHit)
    reset();v=volume(Vector3.ZERO,.25,{x=4,y=12,z=8});damage=new()
    State.Configure{rig=rig};State.Enter();State.FinishTransition();State.Activity(true)
    local moves
    local enemy={GetHurtShapes=function()return {{id='body',center=feet+Vector3(.5,.5,0),radius=.3}}end,
        ApplyHit=function()moves:Cancel('menu');return {hit=true}end}
    moves=C.New{anim=A.New(F.S.anim.character(),nil),state=State,rig=rig,
        position=function()return feet end,forward=function()return Vector3.RIGHT end,
        enemies=function()return cancelOnHit and {enemy} or {}end,
        environmentMelee=function(m,active)
            damage:Melee(Vector3(-.4,1.5,.5),Vector3(.5,1.5,.5),feet,m.swingSerial,m.hitClip,active,m.age)
        end}
    moves.combo=tonumber(clip:match('(%d)$')) or 0
    assert(moves:Play(clip));return moves
end
for _,clip in ipairs({'sword_light_1','sword_light_2','sword_light_3','sword_light_4','sword_light_5','sword_heavy_release'}) do
    local moves=combat(clip)
    moves:AfterPose();assert(#calls==0,'windup has no environment contact')
    for _=1,100 do moves:Update(.01,{allowed=true});moves:AfterPose() end
    assert(#calls>=1 and #calls<=9 and effects==1,'one bounded burst with stationary endpoints: '..clip)
    local count=#calls;moves.hitstop=.2
    moves:Update(.05,{allowed=true});moves:AfterPose()
    assert(#calls==count,'recovery cannot cut')
end
local moves=combat('sword_light_1')
moves:Cancel('menu')
for _=1,30 do moves:Update(.01,{allowed=true});moves:AfterPose()end
assert(#calls==0,'cancel before hit_on discards environment contact')
moves=combat('sword_light_1',true)
for _=1,30 do moves:Update(.01,{allowed=true});moves:AfterPose()end
assert(moves.clip==nil and #calls==0,'enemy callback cancellation precedes environment pass')
moves=combat('sword_light_1')
moves:Update(.4,{allowed=true});moves:AfterPose()
assert(#calls>=1 and #calls<=7 and effects==1,'hitch over hit_on/off preserves one burst')
local burstCalls=#calls
moves:AfterPose();assert(#calls==burstCalls,'pending contact is consumed once')
print('PASS real attack events: five stages/heavy/windup/recovery/cancel/reentrant cancellation/low FPS')

-- Diagnostics identify the failing stage without changing the carve contract.
reset();v=volume(Vector3.ZERO,.25,{x=4,y=8,z=4});damage=new()
local reports={}
damage.o.trace=function(kind,reason,_,center,radius,removed)
    reports[#reports+1]={kind=kind,reason=reason,center=center,radius=radius,removed=removed}
end
v.destructible=false
for _=1,100 do assert(damage:Arrow({worldHit=hit(v,1,4,1)})==0) end
assert(#reports==1 and reports[1].reason=='protected' and #calls==0)
v.destructible=true
assert(damage:Arrow({worldHit=hit(v,1,4,1)})==1)
assert(#reports==3 and reports[2].reason=='carve-start' and reports[3].reason=='removed')
assert(reports[3].removed==1 and reports[3].radius==.05)
damage.o.trace=function()error('diagnostic sink failed')end
assert(damage:Arrow({worldHit=hit(v,1,4,1)})==0,'diagnostics cannot break gameplay')
print('PASS bounded stage diagnostics: deduplication, real return value, no mutation on rejects, failing sink isolation')

world.misreports=true
arrowCase(false,false,false);arrowCase(false,true,false);arrowCase(false,false,true)
reset();v=volume(Vector3.ZERO,.25,{x=4,y=12,z=8});damage=new()
damage:Melee(Vector3(-.4,1.5,.5),Vector3(.5,1.5,.5),Vector3(-1,0,.5),2,'sword_light_1',true,0)
assert(effects==1 and calls[1].removed>0,'real deletion still produces sword feedback when native returns zero')
local native
v=volume(Vector3(20,0,0),.25,{x=4,y=12,z=8}) -- fresh target, outside the wide sword cut
damage.o.trace=function(_,stage,_,_,_,removed,raw)
    if stage=='removed' then assert(removed==1);native=raw end
end
damage:Arrow({worldHit=hit(v,1,9,1)})
assert(native==0,'diagnostics distinguish verified deletion from native return')
world.misreports=false
print('PASS native-zero compatibility: arrow retires, sword feedback, protected wall still embeds, diagnostic keeps raw value')

-- A nominal sphere comparison on identical fresh solid stone: broad sword cut
-- vs .9m uncharged Shatter. This measures Lua geometry, not native fragments/FPS.
world.damageEnvelope=1
local function wideCase(clip)
    reset();v=volume(Vector3(0,0,-3),.25,{x=16,y=20,z=24});damage=new()
    local feet=Vector3(-.8,0,0)
    local root,tip=Vector3(-.4,1.875,0),Vector3(.65,1.875,0)
    damage:Melee(root,tip,feet,1,clip,true,0)
    local total,lo,hi=0,math.huge,-math.huge
    for _,c in ipairs(calls) do total=total+c.removed;lo=math.min(lo,c.center.z-c.radius);hi=math.max(hi,c.center.z+c.radius) end
    local cuts=#calls
    for frame=1,30 do damage:Melee(root,tip+Vector3(0,0,frame*.02),feet,1,clip,true,frame/60) end
    assert(#calls==cuts,'one burst per swing, no continued drilling during hitstop/active frames')
    assert(effects==1,'one aggregate impact feedback, not five duplicated flashes/shakes')
    assert(cuts<=(clip=='sword_light_5' and 9 or 7) and castCount<=E.MAX_RAYS,'bounded native calls and rays')
    for x=0,15 do for z=0,23 do assert(v:GetGrid():IsSolid(x,0,z),'ground under entire wide cut survives') end end
    return total,hi-lo,cuts
end
local light,width,lightCalls=wideCase('sword_light_1')
local heavy,heavyWidth,heavyCalls=wideCase('sword_light_5')
reset();v=volume(Vector3(0,0,-3),.25,{x=16,y=20,z=24})
local spell=world:ApplyDamage(v,Vector3(0,1.875,0),.9,3)
assert(light>=spell*.8 and light>=40,'ordinary sword must remove a substantial amount comparable to ordinary Shatter')
assert(width>=2.5 and heavyWidth>width and heavy>light,'heavy/finisher should widen the cutting plane')
print('PASS wide-cut volume comparison: sword='..light..' shatter='..spell..' heavy='..heavy..' widths='..width..'/'..heavyWidth..' calls='..lightCalls..'/'..heavyCalls)
world.damageEnvelope=nil

-- Regression for native low contacts: the old radius cap reduced a fifth
-- strike at .875m to .3575m, scattering the strip. Test the actual production
-- Melee entry + GridHit at both reported heights, not WideCut in isolation.
local function lowStrip(clip,height,envelope)
    world.damageEnvelope=envelope
    reset();v=volume(Vector3(0,0,-3),.25,{x=16,y=20,z=24});damage=new()
    local feet=Vector3(-.8,0,0)
    damage:Melee(Vector3(-.4,height,0),Vector3(.65,height,0),feet,1,clip,true,0)
    local isHeavy=clip=='sword_light_5'
    local limit=isHeavy and 9 or 7
    assert(#calls>0 and #calls<=limit and effects==1)
    assert(castCount<=limit+2,'one visibility ray per lobe, plus initial blade and contact LOS')
    local total=0
    for _,c in ipairs(calls) do
        total=total+c.removed
        assert(c.radius==.5,'low contact must not shrink the horizontal radius')
        assert(c.center.y-c.radius*2>=feet.y+E.CUT_FLOOR-1e-8,'2x worst boundary clears floor')
        assert(c.center.y-height<=E.MAX_CUT_LIFT+1e-8,'cut stays near the actual blade')
        assert(math.abs(c.center.x-.125)<1e-8,'centres stay on initial surface depth, not newly exposed holes')
    end
    -- On this axis-aligned .25m stone, core of the strip is a continuous
    -- two-cell-deep, three-cell-high window across the whole authored span.
    local span=(isHeavy and 4 or 3)*E.CUT_STEP
    local cells=0
    for z=0,23 do
        local worldZ=-3+(z+.5)*.25
        if math.abs(worldZ-.125)<=span then
            for x=0,1 do for y=3,5 do
                assert(not v:GetGrid():IsSolid(x,y,z),'continuous core: no isolated pits/solid teeth at '..x..':'..y..':'..z)
                cells=cells+1
            end end
        end
    end
    assert(cells>50)
    for x=0,15 do for z=0,23 do
        assert(v:GetGrid():IsSolid(x,0,z),'entire original support row survives, including 2x damage boundary')
        assert(v:GetGrid():IsSolid(x,12,z),'overhead stone is not excavated')
    end end
    local count=#calls;local rays=castCount
    for f=1,20 do
        damage:Melee(Vector3(-.4,height,0),Vector3(.65,height,f*.01),feet,1,clip,true,f/60)
    end
    assert(#calls==count and castCount==rays and effects==1,'active/hitstop cannot issue a second cut')
    return total,cells
end
for _,envelope in ipairs({1,2}) do
    local light,lightCore=lowStrip('sword_light_1',1.125,envelope)
    local fifth,fifthCore=lowStrip('sword_light_5',.875,envelope)
    assert(fifth>light and fifthCore>lightCore,'lower fifth widens the same strip rather than becoming weaker')
    print('PASS low horizontal strip envelope='..envelope..': first='..light..' fifth='..fifth..' continuous core cells='..lightCore..'/'..fifthCore)
end

-- A close independent wall remains an occluder across the entire cut. Carving
-- the wall itself must never broadcast to the untouched rock behind it.
world.damageEnvelope=1
reset();wall=volume(Vector3(-.5,0,-3),.25,{x=1,y=20,z=24})
v=volume(Vector3(0,0,-3),.25,{x=16,y=20,z=24});damage=new()
damage:Melee(Vector3(-.8,1.125,0),Vector3(-.2,1.125,0),Vector3(-1.2,0,0),1,'sword_light_1',true,0)
assert(#calls>0 and effects==1)
for _,c in ipairs(calls) do assert(c.volume==wall,'specified volume only, never capsule/box broadcast') end
for x=0,15 do for y=0,19 do for z=0,23 do
    assert(v:GetGrid():IsSolid(x,y,z),'stone behind front wall survives')
end end end

-- A synchronous owner removal must not cause subsequent queries on a cached
-- target/grid or switch the remaining strip to another volume.
reset();v=volume(Vector3(0,0,-3),.25,{x=16,y=20,z=24});damage=new()
local originalDamage=world.ApplyDamage
local retired=false
world.ApplyDamage=function(self,target,center,radius,power)
    local n=originalDamage(self,target,center,radius,power)
    if not retired then
        retired=true;volumes={}
        target.GetGrid=function()error('stale grid after damage callback')end
        target.GetNode=function()error('stale node after damage callback')end
    end
    return n
end
damage:Melee(Vector3(-.4,1.125,0),Vector3(.65,1.125,0),Vector3(-.8,0,0),1,'sword_light_5',true,0)
assert(retired and #calls==1 and effects==1,'target removal safely ends remaining strip')
world.ApplyDamage=originalDamage;world.damageEnvelope=nil
print('PASS continuous strip: lower finisher, exact lateral width, floor/overhead/wall guards, bounded queries and synchronous owner removal')

-- Thrust breach: world-space bore through opted-in rock only, from the struck
-- entry face along the dash, never below the feet lip; protected stone stops it.
world.damageEnvelope=1
local impulses={}
function world:ApplyDamageAtWorldPoint(center,radius,power)
    local total=0
    for _,target in ipairs(volumes) do
        if target.destructible and target.collisionLayer==1 then total=total+self:ApplyDamage(target,center,radius,power) end
    end
    return total
end
function world:ApplyRadialImpulse(center,radius,impulse)impulses[#impulses+1]={center=center,radius=radius,impulse=impulse}end
reset();impulses={}
local floor=volume(Vector3(-4,-1,-4),.25,{x=32,y=4,z=40});floor.destructible=false
local rock=volume(Vector3(-2,0,1.5),.25,{x=16,y=12,z=8})
damage=new()
local feet=Vector3(0,0,0)
local first=damage:Breach(feet,Vector3.FORWARD,.4,7)
assert(first and first.kind=='stone' and first.removed>0 and math.abs(first.pos.z-1.5)<1e-6,'the rock bursts at the face the head strikes')
local g=rock:GetGrid()
for z=0,7 do for y=2,6 do assert(not g:IsSolid(8,y,z),'bore clears the body corridor through the whole rock') end end
for z=0,7 do assert(g:IsSolid(8,0,z),'bore never cuts below the feet lip') end
assert(g:IsSolid(0,6,0) and g:IsSolid(15,6,0),'rock beside the corridor survives')
for x=0,31 do for z=0,39 do assert(floor:GetGrid():IsSolid(x,3,z),'protected floor untouched') end end
assert(#impulses==1 and impulses[1].center.z<1.5,'debris blasted forward from behind the entry')
assert(damage:Breach(feet+Vector3(0,0,1),Vector3.FORWARD,.4,7)==nil,'open bore: nothing left to breach')
reset();impulses={}
local wall=volume(Vector3(-2,0,1.5),.25,{x=16,y=12,z=8});wall.destructible=false
damage=new()
assert(damage:Breach(feet,Vector3.FORWARD,.4,8)==nil and #calls==0 and #impulses==0,'protected stone stops the dash')
reset();impulses={}
local far=volume(Vector3(-2,0,4),.25,{x=16,y=12,z=8})
damage=new()
assert(damage:Breach(feet,Vector3.FORWARD,.4,9)==nil and #calls==0,'rock beyond the head is left for a later frame')
reset();impulses={}
local piece=volume(Vector3(-1,0,1.2),.25,{x=8,y=8,z=4});piece.destructible=false
local shattered
piece.timeObject={canShatter=true,Shatter=function(_,o)shattered=o;return true end}
damage=new()
local tb=damage:Breach(feet,Vector3.FORWARD,.4,10)
assert(tb and tb.kind=='time' and shattered and shattered.dir.z>.99 and #impulses==1,'time objects shatter along the dash')
world.damageEnvelope=nil
print('PASS thrust breach: bore corridor, feet lip, protected stone, reach, time objects')
