-- Real scheduler and release path, with counting grid/solver adapters.
dofile('tests/combat/core_support.lua')
local Support=require('ruins.StructuralSupport')
local live,removed,casts,reads,finalized={},0,0,0,0
local world={}
local mt={};mt.__index=mt
BoundingBox=function(a,b)return setmetatable({min=a,max=b},mt) end
function mt:Transformed(offset)return BoundingBox(self.min+offset,self.max+offset)end
OUTSIDE=0
function mt:IsInsideFast(b)
    for _,axis in ipairs({'x','y','z'}) do
        if self.min[axis]>b.max[axis] or self.max[axis]<b.min[axis] then return OUTSIDE end
    end
    return 1
end
function mt:IsInside(p)return self:IsInsideFast(BoundingBox(p,p))end
Vector3.DOWN=-Vector3.UP
Ray=function(o,d)return {origin=o,direction=d}end
function world:GetVolumeCount()return #live end
function world:GetVolume(i)return live[i+1]end
local function make(nx,ny,nz,at,solid)
    local node={worldPosition=at,worldTransform=at,worldScale=Vector3(1,1,1),name='Structure'}
    function node:LocalToWorld(p)return self.worldPosition+p end
    function node:Dispose()assert(not self.disposed);self.disposed=true end
    local dims={x=nx,y=ny,z=nz}
    local grid={occupied=solid,n=0}
    function grid:GetDimensions()return dims end
    function grid:GetSolidCount()return self.n end
    function grid:IsSolid(x,y,z)reads=reads+1;return self.occupied(x,y,z) end
    local v={grid=grid,node=node,volumeId=#live+1,destructible=true,voxelSize=1,
        collisionLayer=1,collisionMask=1,static=true,revision=1,materialIndex=17}
    function v:GetNode()assert(not self.disposed);return node end
    function v:GetGrid()assert(not self.disposed);return grid end
    function v:IsStatic()return self.static end
    function v:IsCollidable()return true end
    function v:IsEnabledEffective()return true end
    function v:GetAttribute(key)
        if key=='Voxel Data' then return self.revision end
        if key=='Material Data' then return self.materialIndex end
        assert(key=='Interior Data');return 73
    end
    function v:SetAttribute(key,value)
        self[key]=value
        if key=='Voxel Data' then
            for _,source in ipairs(live) do
                if source.static and source.destructible and source.revision==value then grid.n=source.grid.n end
            end
        end
    end
    function v:GetPaletteBank()return 5 end
    function v:SetPaletteBank(bank)assert(bank==5)end
    function v:Activate()assert(self.finalized)end
    function v:RebuildGeometry()assert(self.finalized)end
    function v:Dispose()assert(self.removed and not self.disposed);self.disposed=true end
    live[#live+1]=v
    return v
end
function world:CreateVolume(nx,ny,nz,size,pos)
    local v=make(nx,ny,nz,pos,function()return false end)
    v.static=false;return v
end
function world:RemoveVolume(v)
    for i,item in ipairs(live) do
        if item==v then table.remove(live,i);v.removed=true;removed=removed+1;return end
    end
    error('duplicate world removal')
end
function world:FinalizeVolumeAsDynamic(v)
    assert(not v.finalized and v['Voxel Data'] and v['Interior Data']==73)
    finalized=finalized+1;v.finalized=true
end
local contact
function world:RaycastGridSingle(ray,len,mask,ignore)
    assert(len==.075 and mask==1 and ignore.static)
    casts=casts+1
    if contact and contact(ray.origin) then return {hit=true,volume=live[1],normal=Vector3.UP} end
    return {hit=false}
end
local function reset()
    Support.Reset();live={};casts,reads,finalized,removed=0,0,0,0
    contact=nil
end
local function slab()
    local floor=make(40,2,40,Vector3.ZERO,function()return false end)
    floor.destructible=false
    local v=make(32,16,32,Vector3.ZERO,function(_,y)return y>=1 end)
    v.grid.n=32*15*32
    Support.Queue(v);Support.Queue(v)
    return floor,v
end
local peakCells,peakRays=0,0
local function tick()
    local c,r=reads,casts
    local record=Support.Update(world)
    c,r=reads-c,casts-r
    assert(c<=2048 and r<=32)
    peakCells,peakRays=math.max(c,peakCells),math.max(r,peakRays)
    return record
end
reset()
local floor,v=slab()
local record,ticks
for i=1,60 do
    record=tick()
    if record then ticks=i;break end
    assert(v.static and not v.disposed and #live==2,'source owns the only body until commit')
end
assert(record and record.voxels==15360 and v.disposed and v.node.disposed and #live==2 and finalized==1)
assert(live[2]['Material Data']==17 and live[2]['Voxel Data']==v.revision)
assert(not tick() and removed==1)
print(('PASS structure: 16384 cells, %d slices, peaks %d cell reads / %d native probes, one replacement'):format(ticks,peakCells,peakRays))

-- Equal-count edits, a moving support, and an add/remove at equal world count
-- all introduce support under a face whose original ray already missed.
for _,change in ipairs({'cell','move','replace','source'}) do
    reset();floor,v=slab()
    repeat tick() until casts>=32
    if change=='cell' then floor.revision=2
    elseif change=='move' then floor.node.worldPosition=Vector3(.1,0,0);floor.node.worldTransform=floor.node.worldPosition
    elseif change=='replace' then world:RemoveVolume(floor);floor=make(40,2,40,Vector3.ZERO,function()return true end)
    else v.revision=2;v.materialIndex=20 end
    contact=function(o)return o.x==.5 and o.z==.5 end
    for _=1,64 do assert(not tick()) end
    assert(not v.disposed and finalized==0,change..' invalidated prior negatives')
end
reset();floor,v=slab();tick();world:RemoveVolume(v);v:Dispose();assert(not tick())
reset();floor,v=slab();tick();Support.Reset();assert(not tick() and not v.disposed)
print('PASS registered source lifetime, queue reset, live support changes and source edit during sliced work')

reset();floor,v=slab()
local finalize=world.FinalizeVolumeAsDynamic
world.FinalizeVolumeAsDynamic=function()error('injected solver failure')end
local ok=true
for _=1,60 do ok=pcall(tick);if not ok then break end end
assert(not ok and #live==2 and not v.removed and v.collisionMask==1 and removed==1)
world.FinalizeVolumeAsDynamic=finalize
assert(tick() and finalized==1 and v.disposed,'retry succeeds after rollback')
