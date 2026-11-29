-- Palette, clipped voxel painting and final material/collision ownership for one build.
local Layout = require("ruins.TreeIslandLayout")
local Brush = require("ruins.VoxelBrush")
local TreeSurface = require("ruins.TreeSurfaceMesh")
local Terrain = require("ruins.RuinsTerrain")
local GroundContact = require("ruins.GroundContact")
local checkpoint = require("ruins.BuildScheduler").Checkpoint
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local M = {}

-- sRGB swatches; emissive paper and honey lanterns are assigned actual palette PBR.
local swatches = {
    {"basalt",0x474455}, {"shale",0x65616b}, {"granite",0x898487}, {"sunstone",0xb2a391},
    {"soil",0x806745}, {"moss",0x788336}, {"grass",0x92ab38}, {"fern",0x4e792f},
    {"bark",0x684127}, {"furrow",0x4c3429}, {"ridge",0x865733}, {"heartwood",0xa36d3e},
    {"beam",0x613b28}, {"board",0xa67244}, {"boardLight",0xba8a55}, {"rail",0xcd9a60},
    {"tile",0x475753}, {"tileEdge",0x738174}, {"paper",0xffd38a,1.05}, {"honey",0xffac38,1.25},
    {"paver",0xa3a093}, {"paverLight",0xc2b69a}, {"grout",0x736f62}, {"inlay",0xc2a257},
    {"jade",0x468dc0}, {"water",0x64c5da}, {"foam",0xbce9e7},
    {"leafDeep",0x47692d}, {"leafFern",0x668631}, {"leafGreen",0x8ba139},
    {"leafLime",0xb4b43e}, {"ochre",0xce9331}, {"gold",0xedb735}, {"lemon",0xf6d653},
    {"blossom",0xcf81a3}, {"petal",0xf6c2cb}, {"litTimber",0x875734},
}
-- The private bank uses the same semantic slots as the home joinery and stonework.
swatches[38]={"mat",0xaab180}
swatches[39]={"weave",0x667b59}
swatches[40]={"cushion",0x628685}
swatches[99]={"sill",0x875c3c}
swatches[104]={"bedMoss",0x949e78}
swatches[125]={"sand",0xccbd99}
swatches[157]={"cedarPost",0x75432c}
swatches[158]={"cedarBeamZ",0xad7447}
swatches[192]={"homeAshlar",0x969480}
swatches[195]={"paving",0xb7ac94}
local C = {}
for i, entry in pairs(swatches) do C[entry[1]] = i end
C.beam,C.rail=C.cedarPost,C.cedarBeamZ
M.palette = swatches
-- 质感：roughness, metallic, specular。釉面瓦、漆栏杆、金嵌线在夜灯下要有高光；
-- 树皮、纸窗、苔藓保持哑光。未列出的沿用 .85 / 0 / .45。
local SURFACE = {
    tile={.46,0,.62}, tileEdge={.52,0,.58}, rail={.50,0,.56}, boardLight={.66,0,.48},
    board={.72,0,.44}, beam={.78,0,.40}, heartwood={.68,0,.44}, paper={.92,0,.22},
    honey={.32,0,.60}, inlay={.34,.72,.65}, paver={.77,0,.42}, paverLight={.74,0,.44},
    grout={.92,0,.30}, bark={.90,0,.32}, furrow={.94,0,.26}, ridge={.86,0,.36},
    jade={.28,0,.60}, water={.10,0,.70}, foam={.55,0,.50}, moss={.95,0,.24},
}
M.C = C
local banks = setmetatable({}, {__mode="k"})
local function setupPalette(world)
    local bank = banks[world]
    if bank then return bank end
    bank = world:GetPaletteBankCount()
    assert(bank < world:GetPaletteBankLimit(), "TreeIsland needs one free palette bank")
    for i, entry in pairs(swatches) do
        local rgb = entry[2]
        local r,g,b = (rgb >> 16)/255, ((rgb >> 8) & 255)/255, (rgb & 255)/255
        local id = bank*256+i
        world:SetPaletteEntry(id,Color(r,g,b),50)
        local pbr=SURFACE[entry[1]] or {.85,0,.45}
        world:SetPaletteEntryPBR(id,pbr[1],pbr[2],pbr[3],Color(r,g,b,entry[3] or 0))
    end
    banks[world] = bank
    return bank
end

-- Only these private-bank slots glow; neighbouring islands and stone stay untouched.
function M.SetBurningWood(ctx, on)
    for _,name in ipairs({'board','boardLight','cedarPost','cedarBeamZ','ridge'}) do
        local slot = C[name]
        local rgb = swatches[slot][2]
        local base = Color((rgb >> 16)/255, ((rgb >> 8) & 255)/255, (rgb & 255)/255, 0)
        local surface = SURFACE[name] or {.85,0,.45}
        ctx.world:SetPaletteEntryPBR(ctx.bank*256+slot, surface[1],surface[2],surface[3],
            on and Color(.96,.32,.06,name=='ridge' and .09 or .035) or base)
    end
end

-- All materials in this cache belong to one island and its palette bank.
local roomSurfaces={guest_rooms=true,west_lodge=true,east_tea_house=true,north_study=true}
local function surfaceFor(ctx,name,size,yaw)
    if name:match("^crag_") then return ctx.ground,"RuinsGround" end
    local shader,mode="RuinsVoxel",4
    if name:match("^leaf_cloud_") then shader="HomeTreeLeaves"
    elseif name:match("^cascade_") then shader="HomeSpring"
    elseif name:match("^buttress_") then mode=3
    elseif name:match("^amber_") then mode=4
    elseif name:match("_bough$") then mode=2
    elseif name:match("^heartwood_") then mode=1
    elseif name=="high_bridge" or yaw==0 or yaw==180 then mode=5 end
    local alongX=Layout.railAlongX[name] or false
    local key=shader.."/"..size.."/"..mode..(alongX and "/x" or "")
    if roomSurfaces[name] then key=key.."/"..name end
    local blocksIndoorLight = name:match("^heartwood_") or name=="welcome_gate" or roomSurfaces[name]
    if blocksIndoorLight then key=key.."/shell" end
    if not ctx.materials[key] then
        local m=Material:new()
        assert(m:SetSurfaceShader("Shaders/BLGL/"..shader..".shader"),"TreeIsland surface: "..shader)
        -- The carved shell and thin tile roof must cast from either side of each voxel surface.
        if blocksIndoorLight then
            if m.SetShadowCullMode then m:SetShadowCullMode(CULL_NONE)
            else m.shadowCullMode = CULL_NONE end
        end
        if shader=="HomeSpring" then
            local o=ctx.origin
            m:SetShaderParameter("stream_frame",Variant(Vector4(o.x,o.y,o.z,1)))
        else
            m:SetSurfaceTexture("palette_tex",ctx.world:GetPaletteTexture())
            if shader=="HomeTreeLeaves" then
                ctx.leaves=m
                m:SetShaderParameter("palette_leaves",Variant(1.0))
                m:SetShaderParameter("leaf_cell",Variant(size))
                local o=ctx.origin
                m:SetShaderParameter("crown_frame",Variant(Vector4(o.x,o.y,o.z,1)))
            else
                GroundContact.Register(m,"c")
                m:SetShaderParameter("cedar_along_x",Variant(alongX and 1 or 0))
                m:SetShaderParameter("tree_surface",Variant(mode+0.0))
                m:SetShaderParameter("home_stone_origin",Variant(ctx.origin))
                m:SetShaderParameter("window_light",Variant(0.0))
                m:SetShaderParameter("masonry_mode",Variant(1.0))
                m:SetShaderParameter("voxel_size",Variant(size))
            end
        end
        ctx.materials[key]=m
    end
    return ctx.materials[key],shader
end

-- Check the snapped allocation BEFORE passing it to the engine. Brush coordinates
-- are local to the island, except for quadrant-oriented pavilions and boughs.
local function trackVolume(ctx, volume)
    if ctx.buildIds then ctx.buildIds[volume:GetVolumeId()]=true end
end

local function chunk(ctx, group, name, size, lo, hi, visual, paint, offset, yaw)
    for axis=1,3 do
        local n = ceil(hi[axis]/size-1e-6)-floor(lo[axis]/size)
        assert(n > 0 and n <= 256, "TreeIsland grid out of range: "..name)
    end
    local b = Brush.New(ctx.world,{name=name,origin=offset and ctx.origin+offset or ctx.origin,
        yaw=yaw or 0,min=lo,max=hi,size=size})
    trackVolume(ctx,b.volume)
    b.volume:SetPaletteBank(ctx.bank)
    paint(b)
    -- Work on the island lattice, including the quarter-turned porches.
    local q=(yaw or 0)%360
    local co,si=({[0]=1,[90]=0,[180]=-1,[270]=0})[q],({[0]=0,[90]=1,[180]=0,[270]=-1})[q]
    local x=(offset and offset.x or 0)+co*b.lmin[1]+si*b.lmin[3]
    local z=(offset and offset.z or 0)-si*b.lmin[1]+co*b.lmin[3]
    local y=(offset and offset.y or 0)+b.lmin[2]
    local x1,z1=x+(co*b.nx+si*b.nz)*size,z+(-si*b.nx+co*b.nz)*size
    ctx.pending[#ctx.pending+1]={brush=b,group=group,name=name,size=size,visual=visual,yaw=yaw,
        co=co,si=si,x=x,y=y,z=z,lo={min(x,x1),y,min(z,z1)},
        hi={max(x,x1),y+b.ny*size,max(z,z1)},order=#ctx.pending+1}
    checkpoint()
end

-- Partition intersections before any physics or mesh is built. Both grids have
-- power-of-two pitches and quarter turns. Coarse physical cells own their whole
-- footprint; later fine cells abut them. Decorations never remove a walking cell.
local function trimIntersection(c,owner)
    local x0,x1=max(c.lo[1],owner.lo[1]),min(c.hi[1],owner.hi[1])
    local y0,y1=max(c.lo[2],owner.lo[2]),min(c.hi[2],owner.hi[2])
    local z0,z1=max(c.lo[3],owner.lo[3]),min(c.hi[3],owner.hi[3])
    if x1<=x0 or y1<=y0 or z1<=z0 then return end
    local pitch=min(c.size,owner.size)
    local a,b=c.brush.grid,owner.brush.grid
    for x=x0+pitch*.5,x1,pitch do
        checkpoint()
        for z=z0+pitch*.5,z1,pitch do
            local i=floor(((x-c.x)*c.co-(z-c.z)*c.si)/c.size)
            local k=floor(((x-c.x)*c.si+(z-c.z)*c.co)/c.size)
            local u=floor(((x-owner.x)*owner.co-(z-owner.z)*owner.si)/owner.size)
            local w=floor(((x-owner.x)*owner.si+(z-owner.z)*owner.co)/owner.size)
            for y=y0+pitch*.5,y1,pitch do
                local j=floor((y-c.y)/c.size)
                if a:IsSolid(i,j,k) and b:IsSolid(u,floor((y-owner.y)/owner.size),w) then
                    a:SetSolid(i,j,k,false)
                    local cuts=c.brush.sashCuts
                    if cuts then
                        cuts[1][i],cuts[1][i+1]=true,true
                        cuts[2][j],cuts[2][j+1]=true,true
                        cuts[3][k],cuts[3][k+1]=true,true
                    end
                end
            end
        end
    end
end

local function finishChunks(ctx,scene)
    local sashGrids={}
    local chunks=ctx.pending
    table.sort(chunks,function(a,b)
        if a.visual~=b.visual then return not a.visual end
        if a.size~=b.size then return a.size>b.size end
        return a.order<b.order
    end)
    for i,c in ipairs(chunks) do
        for j=1,i-1 do trimIntersection(c,chunks[j]) end
        local b=c.brush
        local n=b.grid:GetSolidCount()
        local mat,shader
        if ctx.detailRooms[c.name] then
            mat,shader=assert(ctx.roomMaterials[ctx.detailRooms[c.name]]),"RuinsVoxel"
        else
            mat,shader=surfaceFor(ctx,c.name,c.size,c.yaw)
        end
        if roomSurfaces[c.name] then ctx.roomMaterials[c.name]=mat end
        if b.sashCuts then
            -- Keep the painted grid until every later chunk has resolved ownership.
            -- The room owns the palette-bound material; its wicks update it in place.
            if n>0 then
                ctx.sashes[c.name]=TreeSurface.BuildSash(b,scene,c.name,mat)
            end
            sashGrids[#sashGrids+1]=b.volume
        else
            local proxy=c.name:match("^stair_collision") or c.name:match("^cascade_")
            -- The collision treads and stream survey grids have an authored surface.
            -- HiddenVoxel is the shared terrain collision material.
            local v=b:Finish({visual=c.visual,material=proxy and Terrain.HiddenMaterial() or mat})
            if v then
                local node=v:GetNode()
                node.name="TreeIsland/"..c.group.."/"..c.name
                ctx.chunks[#ctx.chunks+1]={volume=v,group=c.group,name=c.name,size=c.size,visual=c.visual,
                    shader=shader,room=ctx.detailRooms[c.name],proxy=proxy and true or false,nx=b.nx,ny=b.ny,nz=b.nz,solids=n}
            end
        end
    end
    for _,volume in ipairs(sashGrids) do ctx.world:RemoveVolume(volume) end
    ctx.pending=nil
end

-- Span of one column, clipped and snapped exactly as the shared brush snaps boxes.
local function span(b,i,k,bottom,top,material)
    local j0,j1 = b:Range(bottom,top,2)
    if j0>j1 then return end
    b.grid:FillBox(i,j0,k,i,j1,k,true)
    b.grid:PaintBox(i,j0,k,i,j1,k,material)
end

local function columns(b, fn)
    for i=0,b.nx-1 do
        checkpoint()
        for k=0,b.nz-1 do
            local x,_,z = b:Center(i,0,k)
            fn(x,z,i,k)
        end
    end
end
-- Read the actual half-metre wood surface. Moss follows each snapped riser,
-- so it also meets the bark where a root has been clipped by an approach.
local function woodFace(wood,x,z,underside)
    local i=floor((x-wood.lmin[1])/wood.s)
    local k=floor((z-wood.lmin[3])/wood.s)
    if i<0 or i>=wood.nx or k<0 or k>=wood.nz then return end
    local a,b,step=wood.ny-1,0,-1
    if underside then a,b,step=0,wood.ny-1,1 end
    for j=a,b,step do
        if wood.grid:IsSolid(i,j,k) then return wood.lmin[2]+(j+(underside and 0 or 1))*wood.s end
    end
end

M.chunk = chunk
M.columns = columns
M.finishChunks = finishChunks
M.setupPalette = setupPalette
M.span = span
M.surfaceFor = surfaceFor
M.trackVolume = trackVolume
M.woodFace = woodFace
function M.CollisionBox(ctx,x,y,z,w,h,d)
    local centre=ctx.origin+Vector3(x,y,z)
    local v=ctx.world:CreateVolume(1,1,1,.25,centre-Vector3(.125,.125,.125))
    trackVolume(ctx,v)
    v:GetGrid():FillBox(0,0,0,0,0,0,true)
    v.material=Terrain.HiddenMaterial(); v.destructible=false; v.evictable=false
    ctx.world:FinalizeVolume(v)
    v:SetCollisionBox(Vector3(w,h,d),Vector3.ZERO)
    return v
end

return M
