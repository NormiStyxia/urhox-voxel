local F=dofile('tests/combat/perf_support.lua')
local S,P=F.S,F.P
local N,trace=F.LoadNomi()
local rotation={Inverse=function(self)return self end}
setmetatable(rotation,{__mul=function(_,v)return v end})
local function volume(x,solid,dims)
 local node={worldPosition=Vector3(x,0,0),worldRotation=rotation,worldScale=Vector3(1,1,1),IsEnabled=function()return true end,WorldToLocal=function(_,p)return p-Vector3(x,0,0)end}
 local grid={GetDimensions=function()return dims or {x=4,y=4,z=4}end,
  IsSolid=function(_,a,b,c)assert(math.type(a)=='integer' and math.type(b)=='integer' and math.type(c)=='integer');return solid(a,b,c)end,
  GetVoxelMaterial=function()return 1 end}
 return {collisionLayer=1,voxelSize=1,volumeId=x,IsEnabledEffective=function()return true end,GetNode=function()return node end,GetGrid=function()return grid end,GetPaletteDomain=function()return 0 end}
end
local v=volume(0,function(x)return x==0 end)
local hit=trace(v,{origin=Vector3(4,1.5,1.5),direction=Vector3(-1,0,0)},10)
assert(hit and hit.hit);S.near(hit.distance,3);assert(hit.voxel.x==0)
local before=P.cells
assert(trace(v,{origin=Vector3(5,10,5),direction=Vector3(1,0,0)},10)==nil and P.cells==before,'bounds rejection enters no DDA cells')
local empty=volume(0,function()return false end,{x=10000,y=4,z=4})
P.BeginFrame();local _,exhausted=trace(empty,{origin=Vector3(0,1.5,1.5),direction=Vector3.RIGHT},10000,4096)
assert(exhausted and P.cells==4096,'optional DDA budget exact')
local native={hit=false}
local count,nativeCalls=0,0
local world={RaycastGridSingle=function(_,ray,distance,mask)
 assert(type(ray.origin)=='table' and type(ray.direction)=='table' and type(distance)=='number' and math.type(mask)=='integer')
 nativeCalls=nativeCalls+1;return native
end,GetVolumeCount=function()count=count+1;return 1 end,GetVolume=function(_,i)assert(i==0);return v end}
local n=setmetatable({world=world,aimMask=1},{__index=N})
local ray={origin=Vector3(4,1.5,1.5),direction=Vector3(-1,0,0)}
P.BeginFrame();n:BeginQueryScope()
local a=n:GridHit(ray,10);assert(n:GridHit(ray,10)==a and count==1)
n:GridHit(ray,9);assert(count==2)
n.aimMask=3;n:GridHit(ray,10);assert(count==3)
P.Invalidate();n:GridHit(ray,10);assert(count==4)
n:EndQueryScope();n:GridHit(ray,10);n:GridHit(ray,10);assert(count==6,'uncached by default')
-- Native foreground/miss/empty-origin hints never truncate the full Grid trace; scope remains opt-in.
n.aimMask=1
local ignored={}
n.ignoreAimVolume=function(vol)return vol==ignored end
native={hit=true,distance=1,volume=ignored}
P.BeginFrame();n:BeginQueryScope();local repaired=n:GridHit(ray,10)
assert(repaired.volume==v and repaired.distance==3 and P.fallbackReason=='fullTrace')
assert(n:GridHit(ray,10)==repaired and P.fallbacks==1)
n:EndQueryScope()
P.fallbacks=4
local hidden=n:GridHit(ray,10,true);assert(hidden.hit and hidden.distance==0 and P.gridBudgetExceeded==1)
local exact=n:GridHit(ray,10);assert(exact.volume==v and exact.distance==3,'gameplay cannot be dropped by HUD budget')
P.BeginFrame();n.ignoreAimVolume=nil
native={hit=true,distance=0,volume=empty}
local repairedEmpty=n:GridHit(ray,10);assert(repairedEmpty.volume==v and P.fallbackReason=='fullTrace')
assert(nativeCalls==0,'fullTrace never consults native first hit')
local queries=count
P.BeginFrame();v.IsEnabledEffective=function()return false end
assert(not n:GridHit(ray,10).hit and P.cells==0 and count==queries+1,'disabled volumes are rejected before DDA')
v.IsEnabledEffective=function()return true end
v:GetNode().IsEnabled=function()return false end
assert(not n:GridHit(ray,10).hit and P.cells==0,'disabled nodes are rejected before DDA')
v:GetNode().IsEnabled=function()return true end
print('PASS Grid slab rejection, negative-boundary DDA, exact ray/mask/distance/scope invalidation, 4096-cell optional cap, gameplay fallback preserved')

local _,oldTrace=F.LoadNomi('validation/combat/sword-hitch/before/NomiController.lua.txt')
local miss={origin=Vector3(5,10,5),direction=Vector3.RIGHT}
F.results=0;for _=1,100 do oldTrace(v,miss,10) end;local beforeResults=F.results
F.results=0;for _=1,100 do trace(v,miss,10) end
assert(beforeResults==100 and F.results==0)
print('R10 Grid 100 disjoint bounds: VoxelRaycastResult allocations 100 -> 0; DDA cells 0 -> 0')

-- Compare production culling against a full DDA oracle, including mutations
-- between the input and presentation phases (the registry count can stay equal).
local dims={x=2,y=2,z=2}
local moving=volume(0,function()return true end,dims)
moving.collisionMask=0 -- visible during rewind
local wall=volume(8,function()return true end)
local live={moving,wall}
local visits,scans=0,0
n.world={GetVolumeCount=function()scans=scans+1;return #live end,
    GetVolume=function(_,i)visits=visits+1;return live[i+1]end}
n.ignoreAimVolume=nil;n.aimMask=1
local node=moving:GetNode()
local rot=setmetatable({},{__mul=function(_,p)return Vector3(p.z,p.y,-p.x)end})
local inverse=setmetatable({},{__mul=function(_,p)return Vector3(-p.z,p.y,p.x)end})
rot.Inverse=function()return inverse end
function node:WorldToLocal(p)
    local v=self.worldRotation:Inverse()*(p-self.worldPosition)
    return Vector3(v.x/self.worldScale.x,v.y/self.worldScale.y,v.z/self.worldScale.z)
end
local function compare(r,length)
    local actual=n:GridHit(r,length)
    local best
    for _,vol in ipairs(live) do
        if (vol.collisionLayer & n.aimMask)~=0 and vol:IsEnabledEffective() and vol:GetNode():IsEnabled() then
            local h=trace(vol,r,length)
            if h and (not best or h.distance<best.distance) then best=h end
        end
    end
    assert(actual.volume==(best and best.volume))
    if best then
        S.near(actual.distance,best.distance)
        assert(actual.voxel.x==best.voxel.x and actual.voxel.y==best.voxel.y and actual.voxel.z==best.voxel.z)
        assert(actual.material==best.material and (actual.normal-best.normal):LengthSquared()<1e-8)
    end
    return actual
end
local sight={origin=Vector3(-5,.5,.5),direction=Vector3.RIGHT}
assert(compare(sight,40).volume==moving)
live[1]=volume(60,function()return true end)
assert(compare(sight,40).volume==wall)
live[1]=moving;node.worldPosition=Vector3(1,0,16);node.worldRotation=rot
node.worldScale=Vector3(2,1,.5)
assert(compare(sight,40).volume==wall)
dims.x=12
assert(compare(sight,40).volume==moving,'resized transformed grid remains visible')
math.randomseed(428)
for _=1,512 do
    local o=Vector3(math.random(-12,12),math.random(-4,4),math.random(-12,22))
    local d=Vector3(math.random()-.5,math.random()-.5,math.random()-.5):Normalized()
    compare({origin=o,direction=d},math.random(1,40))
end
print('PASS full-DDA oracle: 516 rays, nearest cell/normal/material/distance, mask=0, swapped registry, rotation, nonuniform scale and live resize')

-- Exercise the actual input call site and post-camera aim call site with a
-- real caster and GridHit. Only UI, camera, keyboard and native bindings are mocked.
local function source(path)
    local f=assert(io.open(path));local s=f:read('*a');f:close();return s
end
local scene=source('scripts/ruins/RuinsScene.lua')
local spellSource=source('scripts/ruins/TimeSpells.lua')
local C={};C.__index=C
local spell={BY_ID={freeze={color={},cooldown=1,cast=function(_,hit)assert(hit.volume==moving);return true end}}}
local casterEnv=setmetatable({C=C,M=spell},{__index=_G})
assert(load(assert(spellSource:match('(function M.NewCaster.-)\n%-%-')),'caster','t',casterEnv))()
local caster=spell.NewCaster{fx={Beam=function()end},handPos=function()return Vector3.ZERO end}
local key,held=nil,false
local env=setmetatable({M={},DialogueBox={IsActive=function()return false end},caster_=caster,animPreview_={index=0},KEY_E='e',KEY_Q='q',KEY_R='r',
    CombatState={CanUseTime=function()return true end,InCombat=function()return false end},
    input={focus=true,GetMouseButtonDown=function()return held end},pointer={IsEnabled=function()return true end,CanAttack=function()return true end},
    TouchInput={Down=function()return false end,IsEnabled=function()return false end,Press=function()return false end},
    Press=function(k)return key==k end,Safe=function(_,fn,...)return fn(...)end,dt=1/60,
    controls={allowed=true},nomi_={CanLaunchJump=function()return false end},
    UpdateAim=function()return n:GridHit(sight,40)end},{__index=_G})
for _,name in ipairs({'TouchControls','SettingsMenu','ForgePanel','WeaponWheel'}) do env[name]={IsBlocked=function()return false end} end
env.ForgePanel.IsOpen=function()return false end
env.HandleSpells=assert(load(assert(scene:match('(local function HandleSpells.-)\nfunction Ruins_HandleSceneUpdate'))..'\nreturn HandleSpells','input','t',env))()
local call=assert(scene:match("[^\n]*Safe%('Spells.Input'[^\n]+"))
local post=assert(scene:match('    local aim=not M.mounted and UpdateAim%(%) or [^\n]+'))
local run=assert(load(call..'\n'..post..'\nreturn aim','frame aim','t',env))
for i=3,256 do live[i]=volume(100+i,function()return true end) end
visits,scans=0,0
for _=1,120 do assert(run().volume==moving) end
assert(scans==120 and visits==120*256)
print(('PASS walking: 120 frames, %d actual grid scans and %d GetVolume calls (256 volumes)'):format(scans,visits))
key='e';assert(run().volume==moving and scans==122 and caster.castSerial==1)
assert(run().volume==moving and scans==123 and caster.castSerial==1,'cooldown avoids input query')
