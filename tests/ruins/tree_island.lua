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
function mt:LengthSquared() return self.x^2+self.y^2+self.z^2 end
function mt:CrossProduct(b) return Vector3(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
function mt:Normalized() local s=assert(math.sqrt(self.x^2+self.y^2+self.z^2)); return Vector3(self.x/s,self.y/s,self.z/s) end
BoundingBox=function(lo,hi) return {min=lo,max=hi} end
Technique={new=function() return {} end}
Vector3.UP=Vector3(0,1,0)
Quaternion=function(yaw)
    local a=math.rad(yaw)
    local c,s=math.cos(a),math.sin(a)
    return setmetatable({c=c,s=s,yaw=yaw},{__mul=function(_,v)
        return Vector3(c*v.x+s*v.z,v.y,-s*v.x+c*v.z)
    end})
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
        SetTechnique=function(m,i,t) m.technique=t end,
        SetSurfaceShader=function(m,path)
            local f=assert(io.open("assets/"..path)); f:close(); m.path=path; return true
        end,
        SetShaderParameter=function(m,k,v) m.params[k]=v end,
        SetSurfaceTexture=function(m,k,v) m.textures[k]=v end}
end
cache={GetResource=function(_,kind,path)
    assert(kind=="Material")
    local m=Material:new()
    function m:Clone() return Material:new() end
    return m
end}
local grassVertices=0
local function noop() end
local meshes={}
local function sceneNode(parent,name)
    local node={parent=parent,name=name,CreateChild=sceneNode,Remove=noop,RemoveComponent=noop}
    function node:CreateComponent(kind)
        if kind=="Terrain" then return {} end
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
            local bin=string.pack("<ffffffffBBBB",pos.x+origin.x,pos.y+origin.y,pos.z+origin.z,
                normal.x,normal.y,normal.z,uv and uv.x or 0,uv and uv.y or 0,
                byte(color.r),byte(color.g),byte(color.b),byte(color.a))
            records[#records+1]=bin
        end
        function g:DefineVertex(p)
            emit()
            pos,uv=p,nil
            self.vertices=self.vertices+1
            if name=="Tufts" then grassVertices=grassVertices+1 end
        end
        function g:DefineColor(c) color=c end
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
Image={new=function() return {SetSize=function(im,w,h) im.w=w; im.h=h; im.texels={} end,
    SetPixelInt=function(im,x,y,rgba) im.texels[1+x+im.w*y]=rgba end} end}
Texture2D={new=function() return {SetNumLevels=noop,SetAddressMode=noop,SetFilterMode=noop,
    SetData=function(t,img) t.image=img end} end}
local world={palette={},allocations=0,removed=0}
function world:GetPaletteTexture() return self.palette end
function world:GetPaletteBankCount() return 1 end
function world:GetPaletteBankLimit() return 256 end
function world:SetPaletteEntry(slot,color) assert(slot>256); self.palette[slot]=color end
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
    function g:SetSolid(i,j,k,on)
        local p=address(i,j,k)
        if on and not cells[p] then cells[p]=0; count=count+1
        elseif not on and cells[p] then cells[p]=nil; count=count-1 end
    end
    function g:SetVoxelMaterial(i,j,k,m)
        local p=address(i,j,k)
        assert(cells[p] and world.palette[256+m],"material write to air or unregistered slot")
        cells[p]=m
    end
    function g:FillBox(i,j,k,ii,jj,kk,on)
        for z=k,kk do for y=j,jj do for x=i,ii do self:SetSolid(x,y,z,on) end end end
    end
    function g:PaintBox(i,j,k,ii,jj,kk,m)
        for z=k,kk do for y=j,jj do for x=i,ii do self:SetVoxelMaterial(x,y,z,m) end end end
    end
    local drawable={}
    local v={grid=g,pos=pos,rot=rot,drawable=drawable,node={position=pos,GetComponents=function(_,kind)
        return kind=="StaticModel" and {drawable} or {}
    end}}
    function v:GetGrid() return g end
    function v:GetNode() return self.node end
    function v:SetPaletteBank(bank) self.bank=bank end
    function v:SetCollidable(on) self.collidable=on end
    function v:RebuildGeometry() assert(not self.rebuilt); self.rebuilt=true end
    return v
end
local Island=require("ruins.TreeIsland")
local ctx=Island.Build(world,sceneNode())
assert(meshes.TreeSpiralTreads.vertices>160*4*6 and meshes.TreeSpiralTreads.material.params.tree_surface)
assert(meshes.TreeSpring.vertices>0 and meshes.TreeSpring.viewMask==0x10000000 and meshes.TreeSpring.material.params.stream_frame.w==2)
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
        assert(mat.textures.palette_tex==world.palette and mat.params.masonry_mode==1 and mat.params.window_light>0)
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
assert(world.allocations-world.removed==#chunks)
local function hit(x,y,z,includeVisual)
    for _,c in ipairs(space[bucket(x,z)] or {}) do
        local v=c.volume
        if includeVisual or not c.visual then
            local dx,dz=x-v.pos.x,z-v.pos.z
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
assert(bounds[5]>=48 and bounds[5]<=50)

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
print("PASS camera occlusion, shared pool plane and entry ripple")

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
assert(flare>=24 and flare<=30,"basal flare width "..flare)
for _,y in ipairs({8.125,14.125,20.125,30.125}) do
    local width=trunkWidth(y)
    assert(width>=14 and width<=16,"trunk width "..width)
end
local summitArea,totalArea,innerPeak,outerPeak=0,0,0,0
local left,right,front,back,minLeaf=100,-100,100,-100,100
local envelope,fringe=0,0
for key,h in pairs(leaves) do
    local ix=(key+256)%512-256
    local iz=(key-ix)//512
    local r=math.sqrt((ix*.5+.25)^2+(iz*.5+.25)^2)
    left,right=min(left,ix*.5),max(right,(ix+1)*.5)
    front,back=min(front,iz*.5),max(back,(iz+1)*.5)
    local low=leafBottom[key]
    minLeaf=min(minLeaf,low)
    if low<=30 and r>=30 then fringe=fringe+1 end
    envelope=envelope+math.floor((h-low)*2+.5)
    if h>=48 then summitArea=summitArea+1 end
    if r<=14 then innerPeak=max(innerPeak,h) end
    if r>=38 then outerPeak=max(outerPeak,h) end
    totalArea=totalArea+1
end
local width,depth=right-left,back-front
local proportion=width/(bounds[4]-bounds[1])
local hollow=1-leafCells/envelope
assert(width>=95 and width<=105 and proportion>=.85 and proportion<=.90)
assert(depth>=85 and minLeaf>=28 and minLeaf<=30 and fringe>400 and hollow>.5)
print(("PASS crown %.1f x %.1f m, %.1f%% of island width, footprint %.1f m2; leaf tips Y=%.1f, %d outer columns below Y=30, %.1f%% hollow inside occupied column spans")
    :format(width,depth,100*proportion,totalArea*.25,minLeaf,fringe,100*hollow))
assert(innerPeak>=48 and innerPeak-outerPeak>=5 and summitArea/totalArea<.10,"flat crown")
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
local feet,backed=0,0
for _,p in ipairs({{3,18.5,21.5,-6.5,"southwest_bough","west_lodge"},
    {1,15.5,19,-5.5,"southeast_bough","east_tea_house"},{2,23,23,0,false,"north_study"}}) do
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
    local f,steps=upper and 26 or 18.5,upper and 24 or 6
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
                local w=18.5+.25*min(12,max(0,floor((-cx-7.25)/6.5*13)))
                local south=20+.25*min(24,max(0,floor((-cz-7.5)/.5)))
                if snapped<=.38 then h=w
                elseif snapped>=.80 then h=south
                else
                    local blend=(snapped-.38)/.42
                    local wh=18.5+3.25*min(1,max(0,(-cx-7.25)/6.5))
                    local sh=20+6*min(1,max(0,(-cz-7.5)/12))
                    h=.25*floor((wh+(sh-wh)*blend)*4)
                end
            end
            support(x,h,z)
            for up=.125,2.875,.25 do air(x,h+up,z,true) end
        end
    end
end
for z=-25.375,-5.75,.25 do
    local y=20+.25*min(24,max(0,floor((-z-7.5)/.5)))
    for x=-1.375,1.375,.25 do
        support(x,y,z)
        for h=.125,2.625,.25 do air(x,y+h,z,true) end
    end
end
for z=-33.875,-5.75,.25 do
    local y=min(2,max(0,floor((z+26)/.75)*.25))
    for x=-1.375,1.375,.25 do
        support(x,y,z)
        for h=.125,2.625,.25 do air(x,y+h,z) end
    end
end
for ix=-32,31 do for iz=-32,31 do
    local x,z=(ix+.5)/4,(iz+.5)/4
    if x*x+z*z<=64 then
        support(x,32,z)
        for up=.125,4.875,.25 do air(x,32+up,z,true) end
    end
end end
for _,n in ipairs({"south_perch_bough","southwest_bough","southeast_bough","northwest_bough","northeast_bough","cascade_-1","cascade_1"}) do
    assert(byName[n] and byName[n].solids>0)
end
-- Follow connected wood from each socket. A grounded post on an isolated
-- wood fragment would pass a point contact test but cannot carry the house.
local socketCells,leafContacts=0,0
for _,name in ipairs({"southwest_bough","southeast_bough","northwest_bough","northeast_bough","south_perch_bough"}) do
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
-- The high landing slab intersects its woody support underneath the disk.
local perchSupport=0
for i=-3,3,.5 do for k=-3,3,.5 do
    local w=hit(i,24.375,-25.5+k)
    if w=="south_perch_bough" then perchSupport=perchSupport+1 end
end end
-- Read the bough directly where the dais overlaps it (the union may return either one).
local branch=byName.south_perch_bough
for p in pairs(branch.volume.grid.cells) do
    local i,j,k=(p-1)%branch.nx,((p-1)//branch.nx)%branch.ny,(p-1)//(branch.nx*branch.ny)
    local x,y,z=branch.volume.pos.x+(i+.5)*.5,branch.volume.pos.y+(j+.5)*.5,branch.volume.pos.z+(k+.5)*.5
    if x*x+(z+25.5)^2<16 and y>=24.5 and y<=25.25 then perchSupport=perchSupport+1 end
end
assert(perchSupport>30)
print(("PASS three lodge doors 2.0 x 2.5 m; interior stair, open terraces, ground gate, high bridge, and 16 m arena: %d clearance probes"):format(probes))
return ctx
