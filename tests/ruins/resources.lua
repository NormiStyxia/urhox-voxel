-- Run from the project root with Lua 5.4: lua tests/ruins/resources.lua
-- Exercises the real catalog, terrain, models and resource lifecycle with engine doubles.
package.path='scripts/?.lua;'..package.path
local Vec={}; Vec.__index=Vec
Vector3=setmetatable({},{__call=function(_,x,y,z) return setmetatable({x=x,y=y,z=z},Vec) end})
Vector3.RIGHT=Vector3(1,0,0)
function Vec.__sub(a,b) return Vector3(a.x-b.x,a.y-b.y,a.z-b.z) end
function Vec.__add(a,b) return Vector3(a.x+b.x,a.y+b.y,a.z+b.z) end
function Vec.__div(a,n) return Vector3(a.x/n,a.y/n,a.z/n) end
function Vec:Length() return math.sqrt(self.x^2+self.y^2+self.z^2) end
function Vec:Lerp(b,t)
    return Vector3(self.x+(b.x-self.x)*t,self.y+(b.y-self.y)*t,self.z+(b.z-self.z)*t)
end
function Vec:Normalized()
    local length=self:Length()
    assert(length>1e-10,'degenerate mesh face')
    return self/length
end
function Vec:CrossProduct(b)
    return Vector3(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x)
end
function Ray(origin,direction) return {origin=origin,direction=direction} end
function Quaternion(deg,axis) return {deg=deg,axis=axis} end
function Color(r,g,b,a)
    assert(r>=0 and r<=1 and g>=0 and g<=1 and b>=0 and b<=1,'resource colour out of range')
    return {r,g,b,a}
end
function Variant(v) return v end
local function noop() end
CULL_NONE=0
Material={new=function() return {SetTechnique=noop,SetShaderParameter=noop,SetCullMode=noop,SetSurfaceShader=function() return true end} end}
cache={GetResource=function(_,_,path) return path end}
TRIANGLE_LIST=0

local Node={}; Node.__index=Node
function Node:CreateChild(name) return setmetatable({name=name},Node) end
function Node:Remove() assert(not self.removed); self.removed=true end
function Node:CreateComponent(kind)
    assert(kind=='CustomGeometry')
    local mesh={count=0,DefineColor=noop,BeginGeometry=noop}
    function mesh:DefineVertex() self.count=self.count+1 end
    function mesh:DefineNormal(n) assert(math.abs(n:Length()-1)<.0001,'invalid mesh normal') end
    function mesh:SetMaterial(m) self.material=m end
    function mesh:Commit() assert(self.count>0 and self.count%3==0 and self.material,'incomplete mesh') end
    return mesh
end

local Terrain=require('ruins.RuinsTerrain')
local Catalog=require('combat.MaterialCatalog')
local Resources=require('ruins.RuinsResources')
local World={}; World.__index=World
local wall={collisionMask=1}
function World:CreateVolume()
    local volume={GetGrid=function() return {FillBox=noop} end,RebuildGeometry=noop}
    self.volumes[volume]=true
    return volume
end
function World:FinalizeVolume(v) assert(self.volumes[v]) end
function World:RemoveVolume(v) assert(self.volumes[v]); self.volumes[v]=nil end
function World:Raycast(ray,length,mask)
    assert((mask & 2)==0,'character visual layer included')
    local p=ray.origin
    if ray.direction.y==-1 then
        local h=Terrain.GroundHeight(p.x,p.z)
        if self.holes and p.x>19 then return {} end
        if h and p.y>=h and p.y-length<=h then
            return {{hit=true,volume=wall,normal=Vector3(0,1,0),distance=p.y-h,position=Vector3(p.x,h,p.z)}}
        end
    elseif self.blocked then
        return {{hit=true,volume=wall,distance=.2}}
    end
    return {}
end
local function build(options)
    local world=setmetatable({volumes={}},World)
    return Resources.New(Node,world,options),world
end
local function unexpectedGrant() error('unexpected inventory grant') end
local safe=Vector3(3,0,-5.4)

local Store=require('combat.WeaponStore')
local freshProgress=Store.Default().progress
local caches=build({cacheState=function(key)
    return freshProgress.imprintCaches[key]==true,Store.CacheReady(freshProgress,key)
end})
local bridgeId='cache:old_bridge'
local bridgeBox=assert(caches.entries[bridgeId])
assert(bridgeBox.node.enabled and not bridgeBox.locked,'bridge approach cache hidden on first visit')
assert(not caches.entries['cache:four_steles'].node.enabled,'legendary cache still needs four steles')
local approach
for routeZ=-64,-54,.25 do
    local feet=Vector3(0,assert(Terrain.GroundHeight(0,routeZ)),routeZ)
    local focus=caches:Nearest(feet)
    if focus and focus.id==bridgeId then
        assert(focus.verb=='开启' and focus.itemId=='ruishi')
        approach=feet
        break
    end
end
assert(approach,'no open prompt along the road before gate rubble')
assert(not caches:Claim(bridgeId,Vector3(0,6,-64),unexpectedGrant),'cannot open from spawn')
caches.cast=function() return .3,{volume=wall} end
assert(not caches:Nearest(approach) and not caches:Claim(bridgeId,approach,unexpectedGrant))
caches.cast=function() return .8,{volume=bridgeBox.baseCollider} end
assert(caches:Claim(bridgeId,approach,function(item) return item.cacheKey=='old_bridge' end))
assert(not caches:Nearest(approach) and not caches:Claim(bridgeId,approach,unexpectedGrant))
caches:Destroy()

-- Restore one receipt and collect every other standing site.
local restored='site:'..Catalog.Sites[#Catalog.Sites][1]
local claimedMap={[restored]=true}
local trunk={collisionMask=1}
local sampleTree={id='east_ancient',x=30.5,z=-14,volume=trunk}
sampleTree.y=Terrain.GroundHeight(sampleTree.x,sampleTree.z)
local remaining,pending=5,0
local treeOptions={trees={sampleTree},treeState=function()
    return remaining,remaining==0 and 86400 or 0,pending
end,cutTree=function()
    if remaining==0 then return false end
    remaining,pending=remaining-1,pending+1
    return true
end}
local training,world=build({training=true,wasClaimed=function(key,kind)
    return kind=='time_wraith' or claimedMap[key]==true
end})
for _,site in ipairs(Catalog.Sites) do
    local name,itemId,count,x,z=table.unpack(site)
    local key='site:'..name
    local item=assert(training.entries[key],key..' missing')
    assert(item.itemId==itemId and item.count==count,key..' yield')
    assert(item.position.x==x and item.position.z==z,key..' anchor')
    if key==restored then
        assert(item.spent and not item.stock and not item.upperCollider,key..' receipt')
    else
        local target=assert(training:Nearest(item.position))
        assert(target.id==key and target.name==Catalog.ById[itemId].name)
        local upper,stock=item.upperCollider,item.stock
        assert(training:Claim(key,item.position,function(t)
            assert(t.key==key and t.source=='site' and t.itemId==itemId and t.count==count and not t.trainingKind)
            return true
        end))
        assert(item.spent and stock.removed)
        assert(not world.volumes[upper] and world.volumes[item.baseCollider])
    end
    assert(not training:Claim(key,item.position,unexpectedGrant))
end
local grove,groveWorld=build(treeOptions)
local x,z=sampleTree.x,sampleTree.z
local forester=Vector3(x-1.4,Terrain.GroundHeight(x-1.4,z),z)
local strike={volume=trunk,position=Vector3(x-.5,sampleTree.y+1,z),normal=Vector3(-1,0,0)}
local dropKey='timber:east_ancient'
assert(not grove:Nearest(forester) and not grove.entries[dropKey],'no woodpile before an attack')
local label,available=grove:NearestTree(forester)
assert(label and available==5)
assert(not grove:NearestTree(Vector3(x-4,forester.y,z)),'no status at a distance')
groveWorld.blocked=true
assert(not grove:NearestTree(forester))
assert(grove:HitTree(strike,forester,1) and remaining==5,'wall blocks chopping')
groveWorld.blocked=false
for i=1,5 do
    assert(grove:HitTree(strike,forester,i))
    assert(grove:HitTree(strike,forester,i) and remaining==5-i,'one log per swing')
end
assert(grove:HitTree(strike,forester,6) and pending==5)
local _,empty,cooldown=grove:NearestTree(forester)
assert(empty==0 and cooldown==86400)
assert(not grove:Nearest(forester),'wood has not landed yet')
grove:Update(.4)
local drop=assert(grove:Nearest(forester))
assert(drop.id==dropKey and drop.treeKey=='site:east_ancient' and drop.count==5 and drop.verb=='拾取')
assert(not grove:Claim(dropKey,forester,function() return false end) and pending==5)
grove:Destroy()
grove=build(treeOptions)
local restoredWood=assert(grove.entries[dropKey],'unclaimed timber survives a scene reload')
assert(grove:Claim(dropKey,restoredWood.position,function(item)
    pending=pending-item.count
    return true
end))
assert(pending==0 and not grove.entries[dropKey])
grove:Destroy()

-- Respawn replenishes the stone and crystal sites after their own receipts expire.
claimedMap[restored]=false
assert(training:Refresh()>=1)
assert(not training.entries[restored].spent and training.entries[restored].stock and training.entries[restored].upperCollider)
assert(not training:SpawnDrop('beetle',safe),'unknown kind')
assert(not training:SpawnDrop('time_wraith',safe),'restored training receipt')
local id=assert(training:SpawnDrop('wood_spirit',Vector3(0,12,-45),safe))
assert(id==training:SpawnDrop('wood_spirit',safe),'one pending drop per training kind')
local pos=training.entries[id].position
assert(Terrain.HasGround(pos.x,pos.z) and pos.y<1,'flyer over ravine')
local feet=pos+Vector3(.5,0,.25)
assert(training:NearestDrop(pos+Vector3(6,0,0),{}).id==id)
assert(not training:NearestDrop(pos+Vector3(6.01,0,0),{}))
assert(not training:NearestDrop(feet,{wood_resin=true}))
assert(not training:ClaimDrop(restored,feet,feet,{},unexpectedGrant),'never gather a standing site')
assert(not training:ClaimDrop(id,pos,pos+Vector3(6.01,0,0),{},unexpectedGrant),'leash on settlement')
assert(not training:ClaimDrop(id,pos+Vector3(1.1,0,0),pos,{},unexpectedGrant),'walk to the drop')
assert(not training:ClaimDrop(id,feet,feet,{},function() return false end),'store rejected')
assert(training:Nearest(feet).id==id)
assert(not training:Nearest(feet+Vector3(0,2,0)),'different floor')
world.blocked=true
assert(not training:Nearest(feet) and not training:Claim(id,feet,unexpectedGrant),'wall must block HUD and claim')
world.blocked=false
local accepted,reason=training:Claim(id,feet,function() return false,'full' end)
assert(not accepted and reason=='full' and training:Nearest(feet).id==id,'rejected grant must be retryable')
assert(not pcall(training.Claim,training,id,feet,function() error('simulated rollback') end))
assert(training:ClaimDrop(id,feet,feet,{},function(t)
    local reward=Catalog.EnemyDrops.wood_spirit
    assert(t.trainingKind=='wood_spirit' and t.itemId==reward.id and t.count==reward.count)
    assert(not training:Claim(id,feet,unexpectedGrant),'reentrant claim')
    return true
end))
assert(not training:Claim(id,feet,unexpectedGrant) and not training:SpawnDrop('wood_spirit',safe))
training:Destroy(); training:Destroy(); assert(next(world.volumes)==nil,'training collider leak')

-- All ordinary kinds die in the same spot, with overlapping interaction radii.
local normal,normalWorld=build()
local ids={}
for kind,drop in pairs(Catalog.EnemyDrops) do
    local key=assert(normal:SpawnDrop(kind,Vector3(12,13,-7),safe))
    assert(not ids[key],'duplicate ordinary drop ID')
    ids[key]=drop
end
for key,drop in pairs(ids) do
    local entry=normal.entries[key]
    assert(normal:Nearest(entry.position).id==key,'nearest item among overlapping pickup radii')
    assert(normal:Claim(key,entry.position,function(t)
        assert(not t.trainingKind and not t.key and t.itemId==drop.id and t.count==drop.count)
        return true
    end))
    assert(not normal.entries[key])
end
normalWorld.holes=true
local holeDrop=assert(normal:SpawnDrop('time_wraith',Vector3(30,12,0),safe))
assert(normal.entries[holeDrop].position.x<19,'terrain height alone cannot support a drop')
normal:Destroy(); assert(next(normalWorld.volumes)==nil,'ordinary collider leak')

-- Exercise the scene's exact cast adapter as well as the native Raycast path.
local hitVolume
local gate,gateWorld=build({cast=function(a,b)
    if hitVolume then return .5,{volume=hitVolume} end
    if (a.x>7)~=(b.x>7) then return .4,{volume=wall} end
end})
local gateDrop=assert(gate:SpawnDrop('time_wraith',Vector3(13,12,-7),safe))
assert(gate.entries[gateDrop].position.x<=7,'airborne kill behind closed gate')
local site=gate.entries['site:court_vein']
local near=site.position+Vector3(1.3,0,0)
hitVolume=site.upperCollider
assert(gate:Nearest(near).id==site.id,'visible resource shell')
hitVolume=wall
assert(not gate:Nearest(near) and not gate:Claim(site.id,near,unexpectedGrant),'occluded resource shell')
gate:Destroy(); assert(next(gateWorld.volumes)==nil,'gate collider leak')
print(('PASS ruins resource sites (%d), catalog drops, wall/ground probes, training receipts, claims and cleanup'):format(#Catalog.Sites))
