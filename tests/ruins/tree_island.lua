-- Lua 5.4, from project root. Builds the production generator into byte-indexed
-- grids. Tests query the union of those grids in world space, including yaw.
package.path="scripts/?.lua;"..package.path
local floor,abs,max,min=math.floor,math.abs,math.max,math.min
local mt={}
Vector3=setmetatable({}, {__call=function(_,x,y,z) return setmetatable({x=x,y=y,z=z},mt) end})
function mt.__add(a,b) return Vector3(a.x+b.x,a.y+b.y,a.z+b.z) end
function mt.__sub(a,b) return Vector3(a.x-b.x,a.y-b.y,a.z-b.z) end
mt.__index=mt
function mt.__mul(a,b) return Vector3(a.x*b,a.y*b,a.z*b) end
function mt:Length() return math.sqrt(self:LengthSquared()) end
function mt:LengthSquared() return self.x^2+self.y^2+self.z^2 end
function mt:CrossProduct(b) return Vector3(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
function mt:Normalized() local s=assert(math.sqrt(self.x^2+self.y^2+self.z^2)); return Vector3(self.x/s,self.y/s,self.z/s) end
BoundingBox=function(lo,hi) return {min=lo,max=hi} end
Technique={new=function() return {} end}
Vector3.UP=Vector3(0,1,0)
Vector3.ZERO=Vector3(0,0,0)
local rotation={}
function rotation.__mul(a,b)
    if b.apply then
        return setmetatable({apply=function(v) return a.apply(b.apply(v)) end},rotation)
    end
    return a.apply(b)
end
Quaternion=function(degrees,axis)
    degrees,axis=degrees or 0,axis or Vector3.UP
    local c,s=math.cos(math.rad(degrees)),math.sin(math.rad(degrees))
    return setmetatable({c=c,s=s,yaw=degrees,apply=function(v)
        if axis.x==1 then return Vector3(v.x,c*v.y-s*v.z,s*v.y+c*v.z) end
        return Vector3(c*v.x+s*v.z,v.y,-s*v.x+c*v.z)
    end},rotation)
end
Color=function(r,g,b,a) return {r,g,b,a or 1,r=r,g=g,b=b,a=a or 1} end
-- Capture the engine-facing surface and tuft bindings during the same Build.
Variant=function(v) return v end
Vector4=function(x,y,z,w) return {x=x,y=y,z=z,w=w} end
GetPlatform=function() return "Web" end
Vector2=function(x,y) return {x=x,y=y} end
Material={}
function Material:new()
    return {params={},textures={},
        Clone=function(self)
            local m=Material:new();m.path=self.path
            for k,v in pairs(self.params) do m.params[k]=v end
            for k,v in pairs(self.textures) do m.textures[k]=v end
            return m
        end,
        SetTechnique=function(m,i,t) m.technique=t end,
        SetSurfaceShader=function(m,path)
            local f=assert(io.open("assets/"..path)); f:close(); m.path=path; return true
        end,
        SetShaderParameter=function(m,k,v) m.params[k]=v end,
        SetShadowCullMode=function(m,mode) m.shadowCullMode=mode end,
        SetSurfaceTexture=function(m,k,v) m.textures[k]=v end}
end
cache={GetResource=function(_,kind,path)
    if kind=="CascadeParticleSystem" then local f=assert(io.open("assets/"..path));f:close();return {path=path} end
    assert(kind=="Material")
    local m=Material:new()
    function m:Clone() return Material:new() end
    return m
end}
local grassVertices=0
local function noop() end
local meshes={}
local sashSurvey={}
local nodeCounts={}
local function sceneNode(parent,name)
    if name then nodeCounts[name]=(nodeCounts[name] or 0)+1 end
    local node={parent=parent,name=name,CreateChild=sceneNode,Remove=noop,RemoveComponent=noop,SetWorldDirection=function(self,d) self.direction=d end}
    node.position=Vector3.ZERO
    node.SetDeepEnabled=function(self,v) self.enabled=v end
    setmetatable(node,{__index=function(n,k)
        if k=="worldPosition" then return (n.parent and n.parent.worldPosition or Vector3.ZERO)+n.position end
    end})
    function node:CreateComponent(kind)
        if kind=="Terrain" then return {} end
        if kind=="Light" then return {node=node} end
        if kind=="GrassField" then
            if not TreeIslandNativeGrass then return nil end
            return {supported=true,material={Clone=function() return Material:new() end},
                SetInteractor=function(g,slot,pos,radius) g.slot,g.pos,g.radius=slot,pos,radius end}
        end
        assert(kind=="CustomGeometry")
        local g={vertices=0,BeginGeometry=noop,SetMaterial=function(self,m) self.material=m end}
        local records=TreeIslandExport and {}
        local pos,normal,color,uv
        local origin=Vector3(0,0,0)
        local ancestor=node
        while ancestor do
            if ancestor.position then origin=origin+ancestor.position end
            ancestor=ancestor.parent
        end
        local function emit()
            if not pos or not records then return end
            local function byte(v) return math.floor(math.min(1,v)*255+.5) end
            local p,n=pos,normal
            if node.rotation then p,n=node.rotation*p,node.rotation*n end
            local bin=string.pack("<ffffffffBBBB",p.x+origin.x,p.y+origin.y,p.z+origin.z,
                n.x,n.y,n.z,uv and uv.x or 0,uv and uv.y or 0,
                byte(color.r),byte(color.g),byte(color.b),byte(color.a))
            records[#records+1]=bin
        end
        function g:DefineVertex(p)
            emit()
            pos,uv=p,nil
            self.vertices=self.vertices+1
            if name=="Tufts" then grassVertices=grassVertices+1 end
        end
        function g:DefineColor(c)
            color=c
            if sashSurvey[name] then
                local record=sashSurvey[name]
                record.vertices[#record.vertices+1]={pos,normal,c}
            end
        end
        function g:DefineNormal(n) normal=n end
        function g:DefineTexCoord(t) uv=t end
        function g:Commit()
            emit()
            if records then
                -- Send binary buffers to Python without passing them through UTF-8.
                local bytes=table.concat(records)
                TreeIslandExport(name,(bytes:gsub(".",function(c) return ("%02x"):format(c:byte()) end)))
                records=nil
            end
        end
        meshes[name]=g
        return g
    end
    return node
end
Image={new=function() return {SetSize=function(im,w,h) im.w=w; im.h=h; im.width=w; im.height=h; im.texels={} end,
    SetPixelInt=function(im,x,y,rgba) im.texels[1+x+im.w*y]=rgba end} end}
Texture2D={new=function() return {SetNumLevels=noop,SetAddressMode=noop,SetFilterMode=noop,
    SetData=function(t,img) t.image=img;return true end} end}
local world={palette={},allocations=0,removed=0}
world.SetPaletteCutColor=noop
function world:GetPaletteTexture() return self.palette end
function world:GetPaletteBankCount() return 1 end
function world:GetPaletteBankLimit() return 256 end
function world:SetPaletteEntry(slot,color) assert(slot>0); self.palette[slot]=color end
function world:SetPaletteEntryPBR(slot,rough,metal,spec,emissive) self.palette[slot].emission=emissive[4] end
function world:FinalizeVolume(v) assert(not v.finalized); v.finalized=true end
function world:RemoveVolume() self.removed=self.removed+1 end
function world:CreateVolume(nx,ny,nz,s,pos,rot)
    self.allocations=self.allocations+1
    assert(max(nx,ny,nz)<=256 and min(nx,ny,nz)>0)
    local cells,count={},0
    local function address(i,j,k)
        assert(i>=0 and i<nx and j>=0 and j<ny and k>=0 and k<nz,"unclipped grid write")
        return 1+i+nx*(j+ny*k)
    end
    local g={cells=cells}
    function g:GetDimensions() return {x=nx,y=ny,z=nz} end
    function g:IsSolid(i,j,k) return cells[address(i,j,k)]~=nil end
    function g:GetSolidCount() return count end
    function g:GetVoxelMaterial(i,j,k) return cells[address(i,j,k)] end
    function g:SetSolid(i,j,k,on)
        local p=address(i,j,k)
        if on and not cells[p] then cells[p]=0; count=count+1
        elseif not on and cells[p] then cells[p]=nil; count=count-1 end
    end
    function g:SetVoxelMaterial(i,j,k,m)
        local p=address(i,j,k)
        assert(cells[p] and (world.palette[256+m] or world.palette[m]),"material write to air or unregistered slot")
        cells[p]=m
    end
    function g:FillBox(i,j,k,ii,jj,kk,on)
        for z=k,kk do for y=j,jj do for x=i,ii do self:SetSolid(x,y,z,on) end end end
    end
    function g:PaintBox(i,j,k,ii,jj,kk,m)
        for z=k,kk do for y=j,jj do for x=i,ii do self:SetVoxelMaterial(x,y,z,m) end end end
    end
    local drawable={}
    local v={grid=g,cellSize=s,pos=pos,rot=rot,drawable=drawable,node={position=pos,GetComponents=function(_,kind)
        return kind=="StaticModel" and {drawable} or {}
    end}}
    local id=self.allocations
    function v:GetVolumeId() return id end
    function v:SetCollisionBox(size,offset,rot) self.box=size; self.orientation=rot end
    function v:GetGrid() return g end
    function v:GetNode() return self.node end
    function v:SetPaletteBank(bank) self.bank=bank end
    function v:SetCollidable(on) self.collidable=on end
    function v:RebuildGeometry() assert(not self.rebuilt); self.rebuilt=true end
    return v
end
-- Retain the temporary survey grids here so probes can check the emitted screens.
local surfaces=require("ruins.TreeSurfaceMesh")
local buildSash=surfaces.BuildSash
function surfaces.BuildSash(b,parent,name,mat)
    sashSurvey[name]={vertices={},volume=b.volume,size=b.s,nx=b.nx,ny=b.ny,nz=b.nz}
    return buildSash(b,parent,name,mat)
end
local Island=require("ruins.TreeIsland")
-- Exercise the same geometry/physics assertions on either public entry point.
-- Set TreeIslandStepped=true in an isolated VM to replay the frame scheduler.
local function buildIsland()
    if not TreeIslandStepped then return Island.Build(world,sceneNode()) end
    Time={GetSystemTime=function() return 0 end} -- deterministic checkpoint budget
    local job=Island.BeginBuild(world,sceneNode())
    local frames=0
    while true do
        local done,err,result=job:Step()
        assert(not err,err)
        frames=frames+1
        if done then
            assert(frames>1 and result.buildIds==nil)
            print(('PASS staged island build in %d checkpoint slices'):format(frames))
            return result
        end
        assert(not result and frames<100000,'unexpected partial island or exhausted step budget')
    end
end
local ctx=buildIsland()
assert(meshes.TreeSpiralTreads.vertices>160*4*6 and meshes.TreeSpiralTreads.material.params.tree_surface)
assert(meshes.TreeSpring.vertices>0 and meshes.TreeSpring.viewMask==0x10000000 and meshes.TreeSpring.material==ctx.water.spring and not ctx.water.spring.params.stream_frame)
local chunks=ctx.chunks
local byName,groups,space={},{},{}
-- Bedrock and roots share a .5 m cell lattice. Record the top of every land
-- column straight from its occupied cells, without consulting the shore function.
local surface,leaves,leafBottom={},{},{}
local leafCells=0
local function columnKey(x,z) return floor(x*2)+512*floor(z*2) end
local maxAxis,visual,total,allocated=0,0,0,0
local bounds={1e6,1e6,1e6,-1e6,-1e6,-1e6}
local function bucket(x,z) return floor(x/4)+1000*floor(z/4) end
for _,c in ipairs(chunks) do
    local v=c.volume
    local mat=v.material
    local expected="RuinsVoxel"
    if c.name:match("^crag_") then expected="RuinsGround"
    elseif c.name:match("^cascade_") then expected="HomeSpring"
    elseif c.name:match("^leaf_cloud_") then expected="HomeTreeLeaves" end
    assert(c.shader==expected)
    if c.proxy then assert(mat.path=="Shaders/BLGL/HiddenVoxel.shader")
    else assert(mat.path=="Shaders/BLGL/"..expected..".shader") end
    if c.proxy then assert(c.name:match("^stair_collision") or c.name:match("^cascade_"))
    elseif expected=="RuinsVoxel" then
        assert(mat.textures.palette_tex==world.palette and mat.params.masonry_mode==1 and mat.params.window_light==0)
        if c.name:match("_bough$") and not c.name:match("^amber_") then assert(mat.params.tree_surface==2) end
    elseif expected=="HomeTreeLeaves" then
        assert(mat.textures.palette_tex==world.palette and mat.params.palette_leaves==1 and mat.params.leaf_cell==.5)
    elseif expected=="RuinsGround" then
        assert(mat.params.ground_frame.w==2 and mat.textures.splat_map.image.texels[1+140+256*150])
    else assert(mat.params.stream_frame.w==1) end
    assert(not byName[c.name]); byName[c.name]=c
    assert(v.rebuilt and v.bank==ctx.bank and c.solids==v.grid:GetSolidCount())
    assert(c.visual and v.collidable==false and v.collisionMask==0 and not v.finalized or not c.visual and v.finalized)
    if c.visual then visual=visual+1 end
    if c.group=="canopy" then assert(c.visual and (c.size==.5 or c.size==.25)) end
    local n=c.nx*c.ny*c.nz
    local g=groups[c.group] or {0,0,0,0}
    g[1],g[2],g[3],g[4]=g[1]+1,g[2]+c.solids,g[3]+n,g[4]+c.solids*c.size^3
    groups[c.group]=g
    maxAxis=max(maxAxis,c.nx,c.ny,c.nz)
    total,allocated=total+c.solids,allocated+n
    local co,si=v.rot.c,v.rot.s
    local x1=v.pos.x+c.size*(co*c.nx+si*c.nz)
    local z1=v.pos.z+c.size*(-si*c.nx+co*c.nz)
    for bx=floor(min(x1,v.pos.x)/4),floor(max(x1,v.pos.x)/4) do
        for bz=floor(min(z1,v.pos.z)/4),floor(max(z1,v.pos.z)/4) do
            local key=bx+bz*1000
            space[key]=space[key] or {}; table.insert(space[key],c)
        end
    end
    for p in pairs(v.grid.cells) do
        local k=(p-1)//(c.nx*c.ny)
        local j=((p-1)//c.nx)%c.ny
        local i=(p-1)%c.nx
        local x=v.pos.x+c.size*(co*(i+.5)+si*(k+.5))
        local z=v.pos.z+c.size*(-si*(i+.5)+co*(k+.5))
        local y=v.pos.y+c.size*(j+.5)
        local h=c.size/2
        if c.name:match("^crag_") then
            local key=columnKey(x,z)
            surface[key]=max(surface[key] or -100,y+h)
        elseif c.name:match("^leaf_cloud_") then
            local key=columnKey(x,z)
            leaves[key]=max(leaves[key] or -100,y+h)
            leafBottom[key]=min(leafBottom[key] or 100,y-h)
            leafCells=leafCells+1
        end
        bounds[1],bounds[2],bounds[3]=min(bounds[1],x-h),min(bounds[2],y-h),min(bounds[3],z-h)
        bounds[4],bounds[5],bounds[6]=max(bounds[4],x+h),max(bounds[5],y+h),max(bounds[6],z+h)
    end
end
assert(#ctx.stairRamps>64)
for _,r in ipairs(ctx.stairRamps) do
    local d=r.grid:GetDimensions()
    assert(d.x==1 and d.y==1 and d.z==1 and r.finalized and r.box.x>=1.5 and r.box.y>0 and r.box.z>0)
end
assert(world.allocations-world.removed==#chunks+#ctx.stairRamps+1+#ctx.gateTrim+#ctx.windowCollision+#(ctx.lift.walls or {}))
print(("PASS %d separate one-cell collision ramps"):format(#ctx.stairRamps))
local function hit(x,y,z,includeVisual)
    for _,c in ipairs(space[bucket(x,z)] or {}) do
        local v=c.volume
        if includeVisual or not c.visual then
            local dx,dz=x+1e-6-v.pos.x,z+1e-6-v.pos.z
            local i=floor((dx*v.rot.c-dz*v.rot.s)/c.size+1e-8)
            local j=floor((y-v.pos.y)/c.size+1e-8)
            local k=floor((dx*v.rot.s+dz*v.rot.c)/c.size+1e-8)
            if i>=0 and i<c.nx and j>=0 and j<c.ny and k>=0 and k<c.nz then
                local m=v.grid.cells[1+i+c.nx*(j+c.ny*k)]
                if m then return c.name,m end
            end
        end
    end
end
local function support(x,y,z)
    assert(hit(x,y-.06,z),("missing floor at %.3f %.3f %.3f"):format(x,y,z))
end
local probes=0
local function air(x,y,z,all)
    probes=probes+1
    local who=hit(x,y,z,all)
    assert(not who,("obstructed by %s at %.3f %.3f %.3f"):format(tostring(who),x,y,z))
end
print(("occupied bounds XYZ [%.2f %.2f %.2f] .. [%.2f %.2f %.2f]"):format(table.unpack(bounds)))
for _,name in ipairs({"base","trunk","walkways","perch","canopy"}) do
    print(("%s: %d volumes, %d occupied / %d allocated, %.2f m3"):format(name,table.unpack(groups[name])))
end
print(("TOTAL %d volumes (%d physical, %d visual), %d occupied / %d allocated, max axis %d")
    :format(#chunks,#chunks-visual,visual,total,allocated,maxAxis))
assert(bounds[4]-bounds[1]>=117 and bounds[4]-bounds[1]<=125)
assert(bounds[6]-bounds[3]>=106 and bounds[6]-bounds[3]<=115)
assert(bounds[5]>=58 and bounds[5]<=62)

assert(world.palette[256+19].emission>0 and world.palette[256+20].emission>1)
local settings=require("ruins.GameSettings")
local quality=require("ruins.SceneQuality")
local terrain=require("ruins.RuinsTerrain")
if TreeIslandNativeGrass then
    local f=ctx.field
    assert(f.grass and f.flowers and f.terrain and not f.tufts)
    assert(f.splat==f.grass.densityMap and f.splat==f.flowers.densityMap)
    local image=f.terrain.heightMap
    local planted=0
    for row=0,255 do for col=0,255 do
        local x,z=(col+.5)*.5-64,64-(row+.5)*.5
        if f.GrassAt(x,z)>0 then
            local i=1+col+row*257
            local h=image.texels[i]
            assert(h==image.texels[i+1] and h==image.texels[i+257] and h==image.texels[i+258])
            assert(f.Height(x,z)==h/16-4)
            planted=planted+1
        end
    end end
    assert(planted>10000)
    terrain.tree={field=f}
    local feet=Vector3(-4,2,-5)
    terrain.SetInteractor(1,feet,1)
    assert(f.grass.pos==feet and f.flowers.pos==feet)
    for _,profile in pairs(settings.PROFILES) do
        quality.ApplyGrass(f,profile)
        assert(f.grass.viewDistance==profile.grassDistance and f.grass.density==110*profile.grassDensity)
    end
    print(("PASS shared native grass, flowers, quality levels and %d level planting cells"):format(planted))
else
    assert(#ctx.field.tufts.tiles>0 and grassVertices>0 and ctx.field.tufts.material.path=="Shaders/BLGL/RuinsGrassTuft.shader")
    print(("PASS surface bindings, paper and amber emission, %d wind-grass tiles / %d blades")
        :format(#ctx.field.tufts.tiles,grassVertices//3))
end
local eye,target=Vector3(-20,34,15),Vector3(-15,33,11)
require("ruins.HomeTrees").UpdateView(eye,target,true,ctx.leaves)
assert(ctx.leaves.params.foliage_eye.x==eye.x and ctx.leaves.params.foliage_eye.w==1 and ctx.leaves.params.foliage_target.z==target.z)
local w=Island.ReflectionPool(ctx,Vector3(15,3,-23))
local bed,level=w.bed(w.centreX,w.centreZ)
assert(bed<level and w.level==level)
local home=require("ruins.HomeIsland")
home.UpdateWater(.1,Vector3(w.centreX,bed,w.centreZ),w)
assert(w.spring.params.foot_wave1.w==1)
home.ClearRipples(w)
assert(w.spring.params.foot_wave1.w==0)
-- From the bridge the viewed terrace can be different from the one nearest the eye.
local near=Vector3(15,3,-23)
local targetX,targetZ=8.25,-32.75
local centreBed,centreLevel=w.bed(targetX,targetZ)
assert(centreLevel and centreLevel-centreBed>1)
local aimed=Island.ReflectionPool(ctx,near,Vector3(targetX,centreLevel,targetZ)-near)
assert(aimed.level==centreLevel and abs(aimed.centreX-targetX)<.001 and abs(aimed.centreZ-targetZ)<.001)
print("PASS camera occlusion, viewed pool terrace, deep channel and entry ripple")

-- A continuous solid inner ellipse, followed by exactly one shoreline on
-- every bearing; this also examines the former missing southern sector.
local landCount=0
for key in pairs(surface) do landCount=landCount+1 end
for x=-56.75,56.75,.5 do for z=-52.25,52.25,.5 do
    if (x/57)^2+(z/52.25)^2<=1 then assert(surface[columnKey(x,z)],"land hole") end
end end
for degree=0,359 do
    local a=math.rad(degree)
    local last=0
    for step=0,112 do
        local r=step/100
        local x,z=60*r*math.cos(a),55*r*math.sin(a)
        if surface[columnKey(x,z)] then
            assert(step-last<=1,"island shoreline re-entry "..degree)
            last=step
        end
    end
    assert(last>=95 and last<=106,"island contour cut on bearing "..degree)
end
print(("PASS intact terrain: %d occupied ground columns, 360 shoreline transects"):format(landCount))

local rootColumns=0
for n=1,5 do
    local c=assert(byName["buttress_"..n])
    local v=c.volume
    local stacks={}
    for p in pairs(v.grid.cells) do
        local i,j,k=(p-1)%c.nx,((p-1)//c.nx)%c.ny,(p-1)//(c.nx*c.ny)
        local key=i+c.nx*k
        local s=stacks[key] or {100,-1,0}
        s[1],s[2],s[3]=min(s[1],j),max(s[2],j),s[3]+1
        stacks[key]=s
    end
    local tipHeight,baseHeight,far,wide=10,0,0,0
    for key,s in pairs(stacks) do
        local x=v.pos.x+(key%c.nx+.5)*.5
        local z=v.pos.z+(key//c.nx+.5)*.5
        local r=math.sqrt(x*x+z*z)
        local ground=assert(surface[columnKey(x,z)])
        local top=v.pos.y+(s[2]+1)*.5
        local height=v.pos.y+(s[2]+1)*.5-ground
        for y=ground+.125,top,.25 do assert(hit(x,y,z),"air under root "..n) end
        if r<11 then baseHeight=max(baseHeight,height) end
        if r>far then far,tipHeight=r,height end
        if r>10 and r<15 and height>=1 then wide=wide+1 end
        rootColumns=rootColumns+1
    end
    assert(baseHeight>=7 and far>30 and tipHeight<=1 and wide>60,"root has no broad heel or fading tip")
end
print(("PASS all %d buttress columns meet bedrock; five full wedges fade into the surface"):format(rootColumns))

-- Compare the low skirt and upper trunk from actual wood rather than its nominal radius.
local function trunkWidth(h)
    local left,right=20,-20
    for _,c in ipairs(chunks) do
        if c.name:match("^heartwood_") then
            local v=c.volume
            local j=floor((h-v.pos.y)/c.size)
            if j>=0 and j<c.ny then
                for i=0,c.nx-1 do
                    for k=0,c.nz-1 do
                        local mat=v.grid.cells[1+i+c.nx*(j+c.ny*k)]
                        local name=mat and Island.palette[mat][1]
                        if name=="bark" or name=="ridge" or name=="furrow" then
                            left=min(left,v.pos.x+i*c.size)
                            right=max(right,v.pos.x+(i+1)*c.size)
                            break
                        end
                    end
                end
            end
        end
    end
    return right-left
end
-- Measure the skirt on 360 rays. Buttresses and trunk share its outer bark.
-- Median diameter excludes the five projecting toes.
local diameters={}
local function woodRadius(a)
    local radius=0
    for k=16,120 do
        local r=k*.25
        local _,m=hit(r*math.cos(a),.125,r*math.sin(a))
        if m and m>=9 and m<=12 then radius=r end
    end
    return radius
end
for deg=0,179 do
    local a=math.rad(deg)
    diameters[#diameters+1]=woodRadius(a)+woodRadius(a+math.pi)
end
table.sort(diameters)
local flare=diameters[90]
assert(flare>=32 and flare<=35,"basal flare width "..flare)
for _,y in ipairs({8.125,14.125,20.125,30.125}) do
    local width=trunkWidth(y)
    print(("trunk width at Y %.2f = %.2f m"):format(y,width))
    assert(width>=18 and width<=20,"trunk width "..width)
end
local summitArea,totalArea,innerPeak,outerPeak=0,0,0,0
local left,right,front,back,minLeaf=100,-100,100,-100,100
local envelope,fringe=0,0
local sidePeaks={{-27,-20,0},{25,-19,0},{-22,21,0},{24,20,0}}
for key,h in pairs(leaves) do
    local ix=(key+256)%512-256
    local iz=(key-ix)//512
    local r=math.sqrt((ix*.5+.25)^2+(iz*.5+.25)^2)
    left,right=min(left,ix*.5),max(right,(ix+1)*.5)
    front,back=min(front,iz*.5),max(back,(iz+1)*.5)
    local low=leafBottom[key]
    minLeaf=min(minLeaf,low)
    if low<=41 and r>=30 then fringe=fringe+1 end
    envelope=envelope+math.floor((h-low)*2+.5)
    if h>=59 then summitArea=summitArea+1 end
    if r<=14 then innerPeak=max(innerPeak,h) end
    if r>=38 then outerPeak=max(outerPeak,h) end
    for _,p in ipairs(sidePeaks) do
        if (ix*.5+.25-p[1])^2+(iz*.5+.25-p[2])^2<=49 then p[3]=max(p[3],h) end
    end
    totalArea=totalArea+1
end
local width,depth=right-left,back-front
local proportion=width/(bounds[4]-bounds[1])
local hollow=1-leafCells/envelope
assert(width>=95 and width<=105 and proportion>=.85 and proportion<=.90)
assert(depth>=85 and minLeaf>=32 and minLeaf<=36 and fringe>400 and hollow>.5)
print(("PASS crown %.1f x %.1f m, %.1f%% of island width, footprint %.1f m2; leaf tips Y=%.1f, %d outer columns below Y=41, %.1f%% hollow inside occupied column spans")
    :format(width,depth,100*proportion,totalArea*.25,minLeaf,fringe,100*hollow))
assert(innerPeak>=60 and innerPeak<=62 and innerPeak-outerPeak>=5 and summitArea/totalArea<.10,"flat crown")
for _,p in ipairs(sidePeaks) do assert(p[3]>=48 and p[3]<=54 and innerPeak-p[3]>=6,"side peak") end
print(("PASS foliage heights of four branch-end peaks: %.1f / %.1f / %.1f / %.1f m")
    :format(sidePeaks[1][3],sidePeaks[2][3],sidePeaks[3][3],sidePeaks[4][3]))
print(("PASS trunk skirt %.2f m; crown centre %.2f m, outer foliage %.2f m, top two metres %.1f%% of plan")
    :format(flare,innerPeak,outerPeak,100*summitArea/totalArea))

local function materialIn(c,x,y,z)
    local v=c.volume
    local dx,dz=x-v.pos.x,z-v.pos.z
    local i=floor((dx*v.rot.c-dz*v.rot.s)/c.size+1e-8)
    local j=floor((y-v.pos.y)/c.size+1e-8)
    local k=floor((dx*v.rot.s+dz*v.rot.c)/c.size+1e-8)
    if i>=0 and i<c.nx and j>=0 and j<c.ny and k>=0 and k<c.nz then
        return v.grid.cells[1+i+c.nx*(j+c.ny*k)]
    end
end
-- A clipped wheel can look correct at rest while losing buckets as it turns.
-- Sample both cheeks, the outer lip and the hollow in every bucket.
do
    local function detail(name)
        local c=assert(byName[name],name)
        assert(c.visual and c.size==1/16 and c.solids>0,name)
        return c
    end
    local wheel,gear=detail("waterwheel"),detail("winch_gear")
    for i=0,15 do
        local a=i*math.pi/8
        local function bucketCell(x,r,t)
            return materialIn(wheel,-21.5+x,6.25+r*math.cos(a)-t*math.sin(a),
                -14.5+r*math.sin(a)+t*math.cos(a))
        end
        assert(bucketCell(0,3.03,.21)==nil,"closed bucket mouth")
        assert(bucketCell(0,3.37,.21)==158 and bucketCell(.75,3.03,.21)==158 and bucketCell(-.75,3.03,.21)==158,"missing bucket lip")
    end
    for i=0,11 do
        local a=i*math.pi/6
        assert(materialIn(gear,-24,6.25+1.32*math.cos(a),-14.5+1.32*math.sin(a))==157)
        a=a+math.pi/12
        assert(not materialIn(gear,-24,6.25+1.32*math.cos(a),-14.5+1.32*math.sin(a)))
    end
    detail("lift_cage");detail("gate_tablet")
    for _,side in ipairs({-1,1}) do detail("stream_balustrade_"..side) end
    for i=1,5 do detail("root_moss_"..i) end
    for _,arm in ipairs({"southwest","southeast","northwest","northeast","south"}) do
        detail("fork_vines_"..arm.."_bough_ivy")
    end
    for _,p in ipairs(Island.PORCHES) do
        for _,x in ipairs({-1.25,1.25}) do detail(p.name.."_balcony_knee_"..x) end
    end
    print("PASS 16 hollow buckets with 32 cheeks and 16 lips, 12 interlocking tooth gaps, 6 balcony knees, 5 moss seats and 5 draped forks")
end
local feet,backed=0,0
for _,p in ipairs({{3,24.5,27.5,-6.5,"southwest_bough","west_lodge"},
    {1,21.5,25,-5.5,"southeast_bough","east_tea_house"},{2,23,25,0,false,"north_study"}}) do
    local q,entry,f,shift,arm,house=table.unpack(p)
    local function point(side,y,r,offset)
        if q==2 then return side,y,r end
        return q==3 and -r or r,y,offset+side
    end
    for x=-.875,.875,.25 do
        for h=.125,2.375,.25 do air(point(x,f+h,14.625,shift)) end
        support(point(x,f,14.625,shift))
    end
    for _,x in ipairs({-1.125,1.125}) do assert(hit(point(x,f+1,14.625,shift))) end
    assert(hit(point(0,f+2.625,14.625,shift)),"missing lintel")
    for r=6.125,20,.25 do
        local t=min(1,max(0,(r-7.25)/6.5))
        local zShift=shift*t*t*(3-2*t)
        local h=entry+.25*min((f-entry)*4,floor(t*((f-entry)*4+1)))
        local door=r<9.75 or abs(r-14.75)<.65
        for x=(door and -.875 or -1.5),(door and .875 or 1.5),.25 do
            support(point(x,h,r,zShift))
            for up=.125,(door and 2.375 or 3.125),.25 do air(point(x,h+up,r,zShift)) end
        end
        if r>=8 and r<=14 then
            local x,y,z=point(0,h-1.125,r,zShift)
            assert(materialIn(byName[arm or "northwest_bough"],x,y,z),"path has no underlying limb")
            backed=backed+1
        end
    end
    for depth=9.875,13.625,.25 do
        local t=(depth-7.25)/6.5
        local slope=shift*6*t*(1-t)/6.5
        local centre=shift*t*t*(3-2*t)
        for off=-1.5,1.5,.25 do
            local lateral=off/math.sqrt(1+slope*slope)
            local d=depth-slope*lateral
            -- Sample cell centres in the porch's own quarter-turned lattice.
            local snapped=(floor(d*4)+.5)/4
            local frac=min(1,max(0,(snapped-7.25)/6.5))
            local h=entry+.25*min((f-entry)*4,floor(frac*((f-entry)*4+1)))
            support(point(lateral,h,d,centre))
            for up=.125,2.875,.25 do air(point(lateral,h+up,d,centre)) end
        end
    end
    for _,r in ipairs({14.75,20.25}) do for _,side in ipairs({-3.5,3.5}) do
        local x,y,z=point(side,f-1.5,r,shift)
        local c=byName[arm or (side<0 and "northwest_bough" or "northeast_bough")]
        local post=byName[house]
        local wood,branchContact=false,false
        for h=y-1,y+2,.125 do
            if materialIn(c,x,h,z) then wood=true end
            if wood and materialIn(post,x,h,z) then branchContact=true;break end
            if not hit(x,h,z) then wood=false end
        end
        assert(branchContact,"column misses its supporting fork "..house)
        feet=feet+1
    end end
end
print(("PASS %d column feet embedded in their assigned live forks and %d supported approach samples"):format(feet,backed))
-- The full interior helix, its three-metre running band and both exterior arcs.
for tier=0,3 do
    for sample=0,359 do
        local a=math.rad(sample+.35)
        for r=2.75,5.75,.25 do
            local x,z=r*math.sin(a),-r*math.cos(a)
            local cx,cz=(floor(x*4+1e-8)+.5)/4,(floor(z*4+1e-8)+.5)/4
            local bay=floor((math.atan(cx,-cz)%(2*math.pi))*40/(2*math.pi)+2)%40
            local y=2+tier*6+(6*(bay//10)+max(0,bay%10-3))*.25
            support(x,y,z)
            for h=.125,2.875,.25 do air(x,y+h,z) end
        end
    end
end
for _,upper in ipairs({false,true}) do
    local start=upper and 0 or -math.pi/2
    local arc=math.pi/2
    local f,steps=upper and 32 or 24.5,upper and 24 or 6
    for degree=0,180 do
        local t=(degree+.071)/180
        local a=start+arc*t
        local radius=upper and 11.75+10.25*(1-t*t*(3-2*t)) or 10.75
        for r=radius-1.5,radius+1.5,.25 do
            local x,z=r*math.sin(a),-r*math.cos(a)
            local cx,cz=(floor(x*4+1e-8)+.5)/4,(floor(z*4+1e-8)+.5)/4
            local snapped=(math.atan(cx,-cz)-start)/arc
            local h=f+min(steps,max(0,floor((snapped-.18)/.60*(steps+1))))*.25
            if not upper then
                local w=24.5+.25*min(12,max(0,floor((-cx-7.25)/6.5*13)))
                local south=26+.25*min(24,max(0,floor((-cz-7.5)/.5)))
                if snapped<=.38 then h=w
                elseif snapped>=.80 then h=south
                else
                    local blend=(snapped-.38)/.42
                    local wh=24.5+3.25*min(1,max(0,(-cx-7.25)/6.5))
                    local sh=26+6*min(1,max(0,(-cz-7.5)/12))
                    h=.25*floor((wh+(sh-wh)*blend)*4)
                end
            end
            support(x,h,z)
            for up=.125,2.875,.25 do air(x,h+up,z,true) end
        end
    end
end
for z=-22.875,-5.75,.25 do
    local y=26+.25*min(24,max(0,floor((-z-7.5)/.5)))
    for x=-1.375,1.375,.25 do
        support(x,y,z)
        for h=.125,2.625,.25 do air(x,y+h,z,true) end
    end
end
for z=-41.875,-5.75,.25 do
    local y=max(min(2,max(0,floor((z+26)/.75)*.25)),min(2,max(0,floor((-z-26)/.75)*.25)))
    local half=abs(z+9.5)<.5 and 1.125 or 1.375
    for x=-half,half,.25 do
        support(x,y,z)
        for h=.125,2.625,.25 do air(x,y+h,z) end
    end
end
for ix=-32,31 do for iz=-32,31 do
    local x,z=(ix+.5)/4,(iz+.5)/4
    if x*x+z*z<=64 then
        support(x,38,z)
        for up=.125,4.875,.25 do air(x,38+up,z,true) end
    end
end end
for _,n in ipairs({"south_bough","southwest_bough","southeast_bough","northwest_bough","northeast_bough","cascade_-1","cascade_1"}) do
    assert(byName[n] and byName[n].solids>0)
end
-- Follow connected wood from each socket. A grounded post on an isolated
-- wood fragment would pass a point contact test but cannot carry the house.
local socketCells,leafContacts=0,0
for _,name in ipairs({"southwest_bough","southeast_bough","northwest_bough","northeast_bough","south_bough"}) do
    local c=byName[name]
    local cells=c.volume.grid.cells
    local first=next(cells)
    local seen,queue={[first]=true},{first}
    local cursor,root,leaves,hook=1,0,0,0
    local nk=c.nx*c.ny
    local function enqueue(k)
        if cells[k] and not seen[k] then seen[k]=true;queue[#queue+1]=k end
    end
    while cursor<=#queue do
        local k=queue[cursor];cursor=cursor+1
        local i,j,z=(k-1)%c.nx,((k-1)//c.nx)%c.ny,(k-1)//nk
        if i>0 then enqueue(k-1) end
        if i+1<c.nx then enqueue(k+1) end
        if j>0 then enqueue(k-c.nx) end
        if j+1<c.ny then enqueue(k+c.nx) end
        if z>0 then enqueue(k-nk) end
        if z+1<c.nz then enqueue(k+nk) end
        local x=c.volume.pos.x+(i+.5)*.5
        local y=c.volume.pos.y+(j+.5)*.5
        local wz=c.volume.pos.z+(z+.5)*.5
        -- Sample just beyond each face: quarter-metre joinery can meet any
        -- quadrant of a half-metre bough face without occupying the same cell.
        for _,d in ipairs({{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}}) do
            local bx,by,bz=x+d[1]*.3125,y+d[2]*.3125,wz+d[3]*.3125
            if not materialIn(c,bx,by,bz) then
                for _,v in ipairs({-.125,.125}) do for _,u in ipairs({-.125,.125}) do
                    local px=bx+(d[1]==0 and u or 0)
                    local py=by+(d[1]~=0 and u or d[3]~=0 and v or 0)
                    local pz=bz+(d[3]==0 and v or 0)
                    for _,other in ipairs(space[bucket(px,pz)] or {}) do
                        local m=materialIn(other,px,py,pz)
                        if m then
                            if other.name:match("^heartwood_") and (Island.palette[m][1]=="bark"
                                or Island.palette[m][1]=="ridge" or Island.palette[m][1]=="furrow") then root=root+1 end
                            if other.name:match("^leaf_cloud_") then leaves=leaves+1 end
                            if other.name=="amber_"..name then hook=hook+1 end
                        end
                    end
                end end
            end
        end
    end
    assert(#queue==c.solids,("disconnected %s: %d of %d"):format(name,#queue,c.solids))
    assert(root>8 and leaves>8 and hook>0,("unattached %s: socket %d leaf %d hook %d"):format(name,root,leaves,hook))
    socketCells=socketCells+root;leafContacts=leafContacts+leaves
end
print(("PASS five connected boughs, %d wood/socket and %d wood/leaf face contacts; five anchored pendant lights"):format(socketCells,leafContacts))
-- Measure both sides of the guest room door and its clear balcony from real cells.
for z=-14.375,-5.875,.25 do for x=-.875,.875,.25 do
    support(x,14,z)
    for y=14.125,16.375,.25 do air(x,y,z,true) end
end end
assert(hit(-1.125,15,-11.125) and hit(1.125,15,-11.125) and hit(0,16.625,-11.125))
for x=-7.625,7.625,.25 do for z=-14.375,-11.625,.25 do
    support(x,14,z)
    for y=14.125,16.875,.25 do air(x,y,z,true) end
end end
for x=-2.25,2.25,.25 do for z=-17,-10.25,.25 do
    support(x,2,z)
    for h=.125,3.875,.25 do air(x,2+h,z,true) end
end end
for x=-4.75,4.75,.5 do for dz=-4.75,4.75,.5 do
    if x*x+dz*dz<25 then
        for y=surface[columnKey(x,-42+dz)]+.125,1.875,.25 do assert(hit(x,y,-42+dz),"unseated dais") end
        support(x,2,-42+dz)
        for h=.125,5,.5 do air(x,2+h,-42+dz,true) end
    end
end end
assert(hit(0,1.875,-34)=="stream_bridge")
assert(ctx.water.bed(.25,-34) and not hit(.25,.875,-34))
-- Door checks run through the jamb and over the threshold in the tree-root hall.
for x=-1.125,1.125,.25 do for z=-9.875,-9.125,.25 do
    support(x,2,z)
    for h=.125,2.875,.25 do air(x,2+h,z,true) end
end end
assert(hit(-1.375,3,-9.5) and hit(1.375,3,-9.5) and hit(0,5.125,-9.5))
local leftJamb,rightJamb,lintel=table.unpack(ctx.gateTrim)
local leftEdge=leftJamb.pos.x+.125+leftJamb.box.x/2
local rightEdge=rightJamb.pos.x+.125-rightJamb.box.x/2
assert(abs(rightEdge-leftEdge-2.4)<1e-6 and abs(lintel.pos.y+.125-lintel.box.y/2-2-2.8)<1e-6)

local paths={
    {"lower stair",15,-26,-12,-26,2.5,14},{"upper stair",-12,-18.75,15,-18.75,14,26},
    {"watch stair",-25.5,-6.5,-25.5,-24,27.5,32},{"sky bridge",-25.5,-24,0,-24,32,32},
    {"guest turn",-12,-26,-12,-13,14,14},{"waterside",15,-17,15,-26,2.5,2.5},
    {"guest door",-12,-13,-6,-13,14,14},{"tea turn",15,-18.75,15,-13,26,26},
    {"high station",-17.5,-18.75,-17.5,-10.75,26,27.5},
    {"rear balcony",-20.75,-6.5,-25.5,-6.5,27.5,27.5},
}
for _,p in ipairs(paths) do
    local name,x0,z0,x1,z1,y0,y1=table.unpack(p)
    local len=abs(x1-x0)+abs(z1-z0)
    local dx,dz=(x1-x0)/len,(z1-z0)/len
    local steps=abs(y1-y0)*4
    local tread=steps>=12 and .45 or (steps>0 and min(.75,(len-2)/steps) or .5)
    assert(tread>=.45)
    for t=.125,len,.25 do
        local h=y0+(y1>=y0 and 1 or -1)*.25*max(0,min(steps,floor((t-(len-steps*tread)*.5)/tread)+1))
        for w=-1.625,1.625,.25 do
            local x,z=x0+t*dx+w*dz,z0+t*dz-w*dx
            support(x,h,z)
            for v=.125,2.625,.25 do air(x,h+v,z,true) end
        end
    end
end
-- Sample both physical side rails along every long exposed flight and the sky bridge.
for _,p in ipairs({paths[1],paths[2],paths[3],paths[4]}) do
    local name,x0,z0,x1,z1,y0,y1=table.unpack(p)
    local run=abs(x1-x0)+abs(z1-z0)
    local dx,dz=(x1-x0)/run,(z1-z0)/run
    local n=abs(y1-y0)*4
    for t=4.125,run-4,.25 do
        local rise=min(n,max(0,floor((t-(run-n*.45)/2)/.45)+1))*.25
        for _,w in ipairs({-1.875,1.875}) do
            local x,z=x0+t*dx+w*dz,z0+t*dz-w*dx
            assert(hit(x,y0+rise+.625,z),name.." side rail at "..t)
        end
    end
end
for _,name in ipairs({"arrival_sign","dock_freight","reception","tea_service","study_desk",
    "washstand","balcony_bench","terrace_pine","bell_-2.75","bell_2.75"}) do
    local c=assert(byName["inn_"..name],name)
    assert(c.visual and c.size==1/16 and c.solids>=25,name)
end
print("PASS both physical rails on all three long flights and the sky bridge; 10 compact furnished groups")
local l=ctx.lift
assert(l.floor.finalized and l.floor.box.x==3 and l.floor.box.z==3)
local rider={p=Vector3(-21.5,2.5,-18.75)}
function rider:Position() return self.p end
rider.cc={Teleport=function(_,v) rider.p=v end,GetLinearVelocity=function() return Vector3.ZERO end,SetLinearVelocity=function() end}
local function ride(i,z)
    rider.p=Vector3(-21.5,l.y,z)
    local action=assert(Island.LiftAction(ctx,rider.p))
    assert(action.dest==i and Island.UseLift(ctx,rider.p,action.id))
    assert(not Island.UseLift(ctx,rider.p,action.id))
    while l.dest do
        local old=l.y
        Island.UpdateLift(ctx,.05,rider)
        assert(abs(l.y-old)<=.21 and abs(rider.p.y-l.y)<.03)
    end
    assert(l.stop==i)
end
ride(3,-18.75);ride(2,-19.25);ride(1,-19.25)
local pier=Vector3(-19.25,15,-18.75)
assert(Island.UseLift(ctx,pier,Island.LiftAction(ctx,pier).id))
while l.dest do Island.UpdateLift(ctx,.1,nil) end
assert(l.stop==2 and abs(l.y-15)<.001)
local groundDock=Vector3(-19.25,2.5,-18.75)
assert(Island.UseLift(ctx,groundDock,Island.LiftAction(ctx,groundDock).id))
while l.dest do Island.UpdateLift(ctx,.1,nil) end
print("PASS waterwheel lift express, intermediate stops, empty car calls and passenger travel")
local windowCells=0
for _,c in ipairs(chunks) do
    if (c.room and c.size<.25) or c.name:match("lodge$") or c.name=="north_study" or c.name=="welcome_gate" then
        for _,m in pairs(c.volume.grid.cells) do if m==19 then windowCells=windowCells+1 end end
    end
end
local windows=0
local function glazed(name,x,y,z)
    assert(materialIn(byName[name] or sashSurvey[name],x,y,z)==19,("missing paper in %s at %.3f %.3f %.3f"):format(name,x,y,z))
    windows=windows+1
end
-- Sample inside the paper thickness, halfway between two 1/32 m bars.
for _,side in ipairs({-1,1}) do
    for i=1,7 do
        local x=(side<0 and -8.5 or 1)+(i-.62)*7.5/7
        glazed("guest_sash_"..side,x,15.36,-11.25+4.5/32)
    end
    glazed("guest_side_"..side,side*(8.5-4.5/32),15.36,-8.7)
end
assert(#ctx.windowCollision==12)
local detailCount={sashes=0,shoes=0,capitals=0,furniture=0}
for _,c in ipairs(chunks) do
    if c.room then
        assert(c.volume.material==ctx.roomMaterials[c.room])
        if c.size==1/16 then
            assert(not c.visual and c.solids>0)
            detailCount.furniture=detailCount.furniture+1
        end
    elseif c.size==1/16 and (c.name:match("_shoe$") or c.name:match("_capital$")) then
        assert(c.visual and c.solids>0)
        local slots={}
        for _,slot in pairs(c.volume.grid.cells) do slots[slot]=true end
        if c.name:match("_shoe$") then
            assert(slots[192],c.name)
            detailCount.shoes=detailCount.shoes+1
        else
            assert(c.name:match("_capital$") and slots[157] and slots[158],c.name)
            detailCount.capitals=detailCount.capitals+1
        end
    end
    if c.name:match("^leaf_cloud") then assert(c.size==.5 and c.visual) end
end
local sashVertices=0
for name,record in pairs(sashSurvey) do
    dofile("tests/ruins/check_sash_faces.lua")(record)
    local mesh=assert(ctx.sashes[name])
    assert(mesh==meshes[name] and mesh.vertices>0 and mesh.castShadows)
    assert(mesh.material==ctx.roomMaterials[ctx.detailRooms[name]] and not record.volume.rebuilt)
    assert(not byName[name] and record.nx<=240)
    sashVertices=sashVertices+mesh.vertices
    detailCount.sashes=detailCount.sashes+1
end
assert(sashVertices<=20000,"sash vertex budget")
print(("Sash meshes: %d emitted triangle-list vertices (%d triangles)"):format(sashVertices,sashVertices//3))
assert(detailCount.sashes==12 and detailCount.shoes==24 and detailCount.capitals==24 and detailCount.furniture==4)
for _,side in ipairs({-1,1}) do
    local base=Vector3(side*5.5,14,-8.625)
    assert(materialIn(byName["guest_daybed_"..side],base.x,14.62,base.z)==38)
end
for _,house in ipairs({{"west_lodge",-90,-6.5,27.5},{"east_tea_house",90,-5.5,25},{"north_study",0,0,25}}) do
    local name,angle,shift,h=table.unpack(house)
    local co,si=math.cos(math.rad(angle)),math.sin(math.rad(angle))
    local function pane(x,y,z) glazed(name,co*x+si*z,h+y,shift-si*x+co*z) end
    for _,x in ipairs({-3.375,3.375}) do
        if not ((angle==-90 and x<0) or (angle==90 and x>0)) then
            if name=="east_tea_house" then
                for _,z in ipairs({15.25,17.75}) do
                    glazed("tea_side_"..z,z+.81,h+1.36,shift+3.5-4.5/32)
                end
            else
                for _,z in ipairs({15.625,18.125}) do pane(x,1.375,z) end
            end
        end
    end
    if name=="east_tea_house" then
        for _,x in ipairs({-3.25,2}) do glazed("tea_back_"..x,20.75-4.5/32,h+1.36,shift-x-.45) end
    else
        for _,x in ipairs({-2.625,2.625}) do pane(x,1.375,20.625) end
    end
    if angle==-90 then
        for _,z in ipairs({16.625,18.375}) do
            for _,side in ipairs({-1,1}) do
                pane(2.625*side,6.125,z)
                pane(1.875*side,9.125,z)
            end
        end
    end
end
assert(windows>=30 and windows<=40)
local contact=byName.buttress_1.volume.material
local map=contact.textures.ground_height_c
local frame=contact.params.ground_frame_c
local range=contact.params.ground_range_c
assert(map==ctx.ground.textures.ground_height_c and frame.w==280 and range.z==260 and frame.z==2)
local soilPixels,footPixels,softPixels=0,0,0
for key,h in pairs(surface) do
    local ix=(key+256)%512-256
    local iz=(key-ix)//512
    local x,z=ix*.5+.25,iz*.5+.25
    local i,j=floor((x-frame.x)*2+.5),floor((frame.y-z)*2+.5)
    local pix=assert(map.image.texels[1+i+280*j])
    local decoded=range.x+((pix&255)+((pix>>8)&255)/256)*range.y
    assert(abs(decoded-h)<.001,"contact map differs from the crag")
    soilPixels=soilPixels+1
    local weight=(pix>>16)&255
    if weight==255 then footPixels=footPixels+1 elseif weight>0 then softPixels=softPixels+1 end
end
assert(footPixels>3000 and softPixels>600)
assert(nodeCounts.Tree==7 and nodeCounts.Bush==4 and not nodeCounts.TreeGardenCards)
assert(ctx.corbelCount>60 and meshes.TreeCorbels.vertices==ctx.corbelCount*8*(3*4+2*12+2)*3)
local function hasSlot(name,slot)
    for _,m in pairs(byName[name].volume.grid.cells) do if m==slot then return true end end
end
assert(hasSlot("mountain_lower_flight",157) and hasSlot("mountain_lower_flight",158))
assert(hasSlot("welcome_gate",192) and hasSlot("moss_gate_steps",195) and hasSlot("carved_dais",195) and hasSlot("stream_bridge",195))
local fireflies=require("ruins.Fireflies")
Island.field=ctx.field
terrain.tree=Island
assert(fireflies.SafeHeight(Island.origin.x,Island.origin.z-90)==nil)
local banks={0,0}
for x=-30,30,.5 do for z=-45,2,1 do
    local h=ctx.field.FireflyHeight(x,z)
    if h then
        assert(h==fireflies.SafeHeight(x,z) and not ctx.water.bed(x,z))
        local i=x<0 and 1 or 2;banks[i]=banks[i]+1
    end
end end
assert(banks[1]>100 and banks[2]>100)
print(("PASS contact atlas 280x260: %d visible heights, %d contact and %d penumbra cells; %d pegged corbels, %d solid trees and shrubs, %d/%d firefly bank samples")
    :format(soilPixels,footPixels,softPixels,ctx.corbelCount,nodeCounts.Tree+nodeCounts.Bush,banks[1],banks[2]))
local function lightFrame(day,night,dusk)
    Island.UpdateLight(ctx,{day=day,dusk=dusk or 0,nightK=night})
    local glow=byName.guest_rooms.volume.material.params.window_light
    assert(byName.amber_south_bough.volume.material.params.window_light==glow)
    return glow
end
local noon=lightFrame(1,0)
assert(not nodeCounts.SacredTreeUplight)
assert(noon==0)
for _,id in ipairs({9,10,11,14,15,17,18,37,157,158}) do assert(world.palette[256+id].emission==0) end
local sunset=lightFrame(.45,.3,1)
local midnight=lightFrame(0,1)
assert(world.palette[256+19].emission*midnight>=1.05-1e-6 and world.palette[256+19].emission*midnight<=1.2)
assert(world.palette[256+20].emission>=1.25)
assert(noon<sunset and sunset<midnight)
print(("PASS grounded arrival, gateway, recessed guest rooms and gallery, three fork lodges, skybridge and 16 m arena; %d clearance probes"):format(probes))
print(("PASS %d lattice windows, %d luminous paper cells, budgeted point lights and 5 pendant lanterns; noon / dusk / night multiplier %.2f / %.2f / %.2f"):format(windows,windowCells,noon,sunset,midnight))
-- Run the production fixture and allocation path, including particle activation.
LIGHT_POINT=2
CASCADE_POOL_NONE=0
CascadeParticle={SpawnEmitterAttached=function(effect)
    return {effect=effect,Activate=function(e) e.on=true end,Deactivate=function(e) e.on=false end}
end}
require("ruins.RuinsPalette").Setup(world)
local warm=require("ruins.TreeWarmLayout").Build(sceneNode(),world,ctx)
ctx.warm=warm
local core=0
local definitions=require("ruins.TreeWarmLayout").Definitions(ctx)
for index,l in ipairs(warm.lamps) do
    local d=definitions[index]
    if l.permanent then
        core=core+1
        assert(l.kind=="hanging" and l.light.lightType==LIGHT_POINT and l.light.drawDistance==0)
        assert(l.light.range>=10 and l.light.range<=14 and l.brightness>=8 and #l.fx==1)
        assert(l.fx[1].effect.path=="Effects/Warm/LanternFlame.effect")
        local p=l.node.worldPosition
        air(p.x,p.y,p.z,true)
        assert(hit(p.x,d.pos.y+.02,p.z,true),"unseated fixture at "..d.pos.y)
        if l.room then
            assert(l.priority==1 and ctx.roomMaterials[l.room]==byName[l.room].volume.material)
        else
            assert(l.light.castShadows and d.pos.z<0)
        end
    elseif l.kind=="streetlamp" or l.kind=="wall" or l.kind=="floor" or
        (l.kind=="fixture" and l.light.range~=10) then
        assert(l.light.range>=7 and l.light.range<=9)
    end
end
assert(core==8)
local daytime={day=1,dusk=0,nightK=0}
local night={day=0,dusk=0,nightK=1}
for _,focus in ipairs({ctx.perch,ctx.arena,ctx.entrance,ctx.origin+Vector3(0,0,-220)}) do
    warm:SetFocus(focus)
    for _,budget in ipairs({0,7,9,12}) do
        warm:SetLightBudget(budget)
        warm:Update(.5,night)
        assert(warm:LitCount()==core+budget)
        for _,l in ipairs(warm.lamps) do
            if l.permanent then assert(l.lit and l.light.enabled and l.light.brightness>5 and l.fx[1].on) end
        end
    end
end
for _,group in pairs(warm.roomWindows) do
    for i,l in ipairs(group.lamps) do
        local pos=l.node.worldPosition-ctx.origin
        local source=group.material.params["room_wick_"..i]
        assert(source.x==pos.x and source.y==pos.y and source.z==pos.z and source.w==l.light.range)
    end
    assert(group.material.params.room_flux.x>0)
end
warm:Update(.5,daytime)
for _,group in pairs(warm.roomWindows) do assert(group.material.params.room_flux.x==0) end
for _,l in ipairs(warm.lamps) do for _,fx in ipairs(l.fx) do assert(not fx.on) end end
Island.UpdateLight(ctx,daytime);assert(ctx.leaves.params.crown_night==0)
Island.UpdateLight(ctx,night);assert(ctx.leaves.params.crown_night==1)
warm:SetFocus(ctx.perch);warm:SetLightBudget(7);warm:Update(.5,night)
print(("PASS %d permanent points with wicks; window bindings and 0/7/9/12 exterior budgets from 4 destinations; %d fixture volumes"):format(core,#warm.volumes))
return ctx
