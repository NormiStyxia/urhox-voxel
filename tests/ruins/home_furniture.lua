-- Run with home_furniture.py (Lua 5.4 and real JSON interop).
package.path='scripts/?.lua;tests/combat/?.lua;'..package.path
local Mock=require('weapon_mock')
local oldQ=Quaternion
Quaternion=function(angle,axis) return oldQ(0,angle or 0,0) end
Vector3.DOWN=Vector3(0,-1,0)
local V=getmetatable(Vector3.ZERO)
function V:DotProduct(b) return self.x*b.x+self.y*b.y+self.z*b.z end
Ray=function(origin,direction) return {origin=origin,direction=direction} end
local noop=function() end
LINE_LIST=TRIANGLE_LIST
cache={GetResource=function(_,_,s)return s end}
Material={new=function()return {SetSurfaceShader=function() return false end,SetTechnique=noop,SetShaderParameter=noop} end}
local scene=Mock.Node('Scene')
local world={volumes={},SetPaletteEntry=noop,SetPaletteEntryPBR=noop}
function world:CreateVolume(nx,ny,nz,s,p,q)
    assert(nx>0 and ny>0 and nz>0 and math.max(nx,ny,nz)<=128)
    local n=Mock.Node('volume')
    n.position,n.rotation,n.worldScale=p,q,Vector3(1,1,1)
    local mesh={}
    function n:GetComponents() return {mesh} end
    function n:SetDeepEnabled(on) self.enabled=on end
    function n:WorldToLocal(v)
        local inv=oldQ(0,-(self.angle or 0),0)
        return inv*(v-self.position)
    end
    local g={cells={}}
    function g:GetDimensions() return Vector3(nx,ny,nz) end
    local function key(x,y,z)
        assert(x>=0 and x<nx and y>=0 and y<ny and z>=0 and z<nz)
        return x+nx*(y+ny*z)
    end
    function g:SetSolid(x,y,z,on) self.cells[key(x,y,z)]=on and 0 or nil end
    function g:SetVoxelMaterial(x,y,z,m) self.cells[key(x,y,z)]=m end
    function g:FillBox(x,y,z,X,Y,Z,on)
        for i=x,X do for j=y,Y do for k=z,Z do self:SetSolid(i,j,k,on) end end end
    end
    function g:PaintBox(x,y,z,X,Y,Z,m)
        for i=x,X do for j=y,Y do for k=z,Z do self:SetVoxelMaterial(i,j,k,m) end end end
    end
    function g:GetSolidCount() local count=0;for _ in pairs(self.cells) do count=count+1 end;return count end
    function g:IsSolid(x,y,z) return self.cells[key(x,y,z)]~=nil end
    local v={voxelSize=s,collisionMask=1,collisionLayer=1,mesh=mesh}
    function v:GetGrid() return g end
    function v:GetNode() return n end
    function v:IsCollidable() return self.collisionMask~=0 end
    function v:SetCollidable(on) self.collidable=on end
    function v:RebuildGeometry() self.built=true end
    self.volumes[#self.volumes+1]=v
    return v
end
function world:GetVolumeCount() return #self.volumes end
function world:GetVolume(i) return self.volumes[i+1] end
function world:FinalizeVolume(v) v.static=true end
function world:RemoveVolume(v)
    for i,o in ipairs(self.volumes) do if o==v then table.remove(self.volumes,i);return end end
    error('duplicate disposal')
end
function world:RaycastSingle(ray,length)
    if ray.direction.y==0 then
        return {hit=self.wall==true,normal=Vector3(0,0,-1)}
    end
    local y=self.floor or 6
    if self.hole or y>ray.origin.y or ray.origin.y-y>length then return {hit=false} end
    return {hit=true,normal=Vector3.UP,position=Vector3(ray.origin.x,y,ray.origin.z)}
end
local Furniture=require('ruins.HomeFurniture')
local Placement=require('ruins.HomePlacement')
assert(#Furniture.items==20)
local groups={}
local csv=os.getenv('FURNITURE_VOXELS')
local dump=csv and assert(io.open(csv,'w'))
local function checkStool(volumes)
    local x0,x1,top=math.huge,-math.huge,-math.huge
    local legArea=0
    for _,v in ipairs(volumes) do
        local p,s=v:GetNode().position,v.voxelSize
        local g=v:GetGrid()
        local d=g:GetDimensions()
        for idx in pairs(g.cells) do
            local x=p.x+(idx%d.x)*s
            local y=p.y+((idx//d.x)%d.y)*s
            x0,x1,top=math.min(x0,x),math.max(x1,x+s),math.max(top,y+s)
            if y<=.25 and .25<y+s then legArea=legArea+s*s end
        end
    end
    assert(x1-x0==13/32 and top==15/32 and legArea==3*(2/32)^2)
    print('PASS measured stool: 0.40625 m wide, 0.46875 m high, three 0.0625 m square legs')
end
for _,r in ipairs(Furniture.items) do
    groups[r.group]=(groups[r.group] or 0)+1
    local counts={}
    for yaw=0,270,90 do
        local volumes=Furniture.Build(world,r.id,Vector3.ZERO,yaw)
        assert(#volumes>=1 and #volumes<=2)
        if r.id=='stool_round' and yaw==0 then checkStool(volumes) end
        local total=0
        for _,v in ipairs(volumes) do
            assert(v.built and v.static and v.mesh.castShadows and v:IsCollidable())
            local g,d=v:GetGrid(),v:GetGrid():GetDimensions()
            total=total+g:GetSolidCount()
            if dump and yaw==0 then
                local p=v:GetNode().position
                for idx,mat in pairs(g.cells) do
                    local x=idx%d.x
                    local y=(idx//d.x)%d.y
                    local z=idx//(d.x*d.y)
                    local s=v.voxelSize
                    dump:write(('%s,%d,%d,%d,%d,%d\n'):format(r.id,(p.x+x*s)*32,(p.y+y*s)*32,(p.z+z*s)*32,s*32,mat))
                end
            end
        end
        counts[#counts+1]=total
        Furniture.Remove(world,volumes)
        assert(#world.volumes==0)
    end
    assert(counts[1]>0 and counts[1]==counts[2] and counts[2]==counts[3] and counts[3]==counts[4])
    print(('PASS %s %s: %d occupied cells, four headings, collision and shadow'):format(r.id,r.name,counts[1]))
end
if dump then dump:close() end
assert(groups['室内']==10 and groups['室外']==10)
local disk={}
fileSystem={FileExists=function(_,k)return disk[k]~=nil end,Delete=function(_,k)disk[k]=nil;return true end,
    Rename=function(_,k,d) if disk[k]==nil or disk[d]~=nil then return false end;disk[d],disk[k]=disk[k],nil;return true end}
FILE_WRITE,FILE_READ=1,2
local fail=false
File=function(k,mode)
    return {IsOpen=function()return mode==FILE_WRITE or disk[k]~=nil end,Close=noop,
        WriteLine=function(_,s) if fail then return false end;disk[k]=s..'\n';return true end,
        GetSize=function()return #disk[k] end,ReadLine=function()return disk[k]:match('^[^\r\n]*') end}
end
local stage=0
local home={x=720,z=0,base=6,Safe=function(_,y) return math.abs(y-6)<.1 end,GetHouseStage=function() return stage end}
local aim={hit=true,position=Vector3(718.11,6,1.11),normal=Vector3.UP}
local player=Vector3(718,6,-3)
local ports={aim=function()return aim end,available=function()return true end,player=function()return player end,
    occupants=function()return player,{} end,say=noop}
local s=Placement.New(world,scene,home,ports)
s:Restore();assert(s:Enter())
assert(s.candidate.x==-2 and s.candidate.z==1)
assert(s.hint=='[1/20] 单人软垫木床 · Enter 放置')
assert(s:Select('desk_study'));s:Update(1)
assert(s.hint=='[2/20] 雕花小书桌 · Enter 放置')
assert(s:Select('stone_lantern'));aim.hit=false;s:Update(1)
assert(s.hint=='[20/20] 遗迹符文石灯笼 · 请将准星对准地面');aim.hit=true
assert(s:Select('chair_wood'));s:Rotate()
assert(s:Place())
local original=s:ExportLayout()
local first=s.rows[1]
assert(first.id=='chair_wood' and first.yaw==90 and not s:Place())
aim.position=Vector3(715,6,-1)
world.hole=true;assert(not s:Place())
world.hole=false;fail=true;assert(not s:Place() and #s.rows==1);fail=false
assert(s:Place() and #s.rows==2)
aim.volume=s.objects[1][1]
fail=true;assert(not s:RemoveTarget() and #s.rows==2);fail=false
assert(s:RemoveTarget() and #s.rows==1)
local save=s:ExportLayout()
s:Destroy();assert(#world.volumes==0)
s=Placement.New(world,scene,home,ports);s:Restore()
assert(s.rows[1].x==-5 and s.rows[1].z==-1 and s.objects[1])
local resident=s.objects[1][1]
for _=1,5 do s:Restore() end
assert(s.objects[1][1]==resident,'returning home must reuse the resident furniture')
disk['home-furniture-v1.json']=original
s:Restore()
assert(s.rows[1].x==-2 and s.objects[1][1]~=resident,'an external layout change must still reload')
disk['home-furniture-v1.json']=save
s:Restore()
assert(not s:LoadLayout('{"version":1,"items":[{"id":"no-such-item"}]}') and s:ExportLayout()==save)
local build=Furniture.Build
local failNext=true
Furniture.Build=function(...)
    if failNext then failNext=false;error('simulated volume failure') end
    return build(...)
end
assert(not s:LoadLayout(original) and not s.visiting and s:ExportLayout()==save and s.objects[1])
Furniture.Build=build
assert(s:LoadLayout(original) and not s:Enter() and s.rows[1].x==-2)
s:Restore();assert(not s.visiting and s:ExportLayout()==save)
local duplicate=cjson.encode({version=1,items={first,first}})
assert(not s:LoadLayout(duplicate))
local room={id='bed_single',x=-9,y=6,z=11,yaw=270}
local roomLayout=cjson.encode({version=1,items={room}})
world.floor=12
assert(s:LoadLayout(roomLayout) and not s.objects[1])
stage=2;s:Update(1);assert(s.objects[1])
stage=0;s:Update(1);assert(not s.objects[1] and #s.rows==1)
s:Destroy()
world.floor=6
assert(not s:Site({id='pergola',x=5,y=0,z=-12,yaw=90},false),'travel landing stays accessible')
local rack={id='weapon_rack',x=-4,y=1.25,z=1,yaw=0}
assert(not s:Site(rack,false));world.wall=true;assert(s:Site(rack,false));world.wall=false
local obstacle=world:CreateVolume(1,1,1,.0625,Vector3(716,6.5,1),Quaternion(0,Vector3.UP))
obstacle:GetGrid():SetSolid(0,0,0,true)
assert(not s:Site({id='bookshelf',x=-4,y=0,z=1,yaw=90},false),'thin real occupied voxel')
world:RemoveVolume(obstacle)
print('PASS snap, occupancy, floor, wall mount, failed saves, removal, restart, visitor isolation and stage restoration')
