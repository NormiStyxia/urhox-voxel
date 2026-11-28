-- 苍翠神木空岛. All dimensions are metres, +Y up. From the perch, look along +Z.
-- Build(world, scene [, origin]) returns the physical & decorative volume manifest.
-- Scene owns the volumes via its VoxelPhysicsWorld. The standalone prototype is centred at zero.
local Brush = require("ruins.VoxelBrush")
local TreeSurface = require("ruins.TreeSurfaceMesh")
local Terrain = require("ruins.RuinsTerrain")
local WarmLights = require("ruins.WarmLights")
local Meadow = require("ruins.TreeMeadow")
local GroundContact = require("ruins.GroundContact")
local Noise = require("ruins.Noise")
local StairRamp = require("ruins.StairRamp")
local StairAssist = require("ruins.StairAssist")
local Scheduler = require("ruins.BuildScheduler")
local checkpoint = Scheduler.Checkpoint
local M = {}
local abs, floor, ceil, sin, cos, sqrt = math.abs, math.floor, math.ceil, math.sin, math.cos, math.sqrt
local min, max, pi = math.min, math.max, math.pi
local TAU = 2*pi
local PERCH_Z, PERCH_Y, PERCH_RADIUS = -42, 2, 5.75
local ARRIVAL_Z = PERCH_Z+4.25
local GUEST_Y, TEA_ENTRY, ARENA_Y = 14, 26, 38
M.GUEST_Y,M.ARENA_Y,M.PERCH_Y=GUEST_Y,ARENA_Y,PERCH_Y
local function clamp(t) return min(1, max(0, t)) end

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

-- All materials in this cache belong to one island and its palette bank.
local railAlongX={}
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
    local alongX=railAlongX[name] or false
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

local function sector(x,z) return math.atan(x,-z) % TAU end
-- Forty angular bays per revolution. Four flat bays straddle each cardinal
-- landing, followed by six .25 m risers. Each revolution climbs exactly 6 m.
local function stair(x,z)
    local bay = floor(sector(x,z)*40/TAU+2) % 40
    return (6*(bay//10) + max(0,bay%10-3))*.25, bay
end
M.StairRise = stair

-- Centre lines in island metres. Square landings extend two metres past each
-- corner, with a full flat bay before the first riser after a turn.
local liftX,liftZ=-21.5,-18.75
local floors={2.5,15,26}
local walks={}
local function lane(name,x0,z0,x1,z1,y0,y1,rail)
    local dx,dz=x1-x0,z1-z0
    local run=abs(dx)+abs(dz)
    railAlongX["mountain_"..name]=dx~=0
    local steps=math.floor(abs(y1-y0)*4+.5)
    local tread=steps>=12 and .45 or (steps>0 and min(.75,(run-2)/steps) or 1)
    assert(tread>=.45,name.." tread too short")
    walks[#walks+1]={name=name,index=#walks+1,x=x0,z=z0,dx=dx/run,dz=dz/run,run=run,
        a=y0,b=y1,tread=tread,steps=steps,rail=rail,
        x0=min(x0,x1)-2,x1=max(x0,x1)+2,z0=min(z0,z1)-2,z1=max(z0,z1)+2}
end
lane("gate_east",4,-17,15,-17,2,2.5,1)
lane("waterside",15,-17,15,-26,2.5,2.5,1)
lane("lower_flight",15,-26,-12,-26,2.5,14,1)
lane("lower_turn",-12,-26,-12,-18.75,14,14,1)
lane("guest_entry",-12,-13,-6,-13,14,14,1)
lane("guest_turn",-12,-18.75,-12,-13,14,14,-1)
lane("middle_dock",-17.75,-18.75,-12,-18.75,15,14,1)
lane("upper_flight",-12,-18.75,15,-18.75,14,26,-1)
lane("tea_turn",15,-18.75,15,-13,26,26,1)
lane("tea_south",15,-13,18,-13,26,26,1)
lane("tea_door",18,-13,18,-8,26,25,1)
lane("creek_dock",-17.75,-18.75,-12,-18.75,2.5,2.5,1)
lane("gate_west",-12,-18.75,-4,-18.75,2.5,2,1)
lane("high_dock",-17.5,-18.75,-17.5,-10.75,26,27.5,-1)

lane("watch_balcony",-20.75,-6.5,-25.5,-6.5,27.5,27.5,1)
lane("watch_stair",-25.5,-6.5,-25.5,-24,27.5,32,-1)
lane("sky_bridge",-25.5,-24,0,-24,32,32,-1)
lane("sky_join",0,-24,0,-21.5,32,32,1)

local function pathHeight(p,x,z)
    if x<p.x0 or x>=p.x1 or z<p.z0 or z>=p.z1 then return end
    local t=(x-p.x)*p.dx+(z-p.z)*p.dz
    local across=(x-p.x)*p.dz-(z-p.z)*p.dx
    local ramp=(p.run-p.steps*p.tread)*.5
    local rise=min(p.steps,max(0,floor((t-ramp)/p.tread)+1))
    return p.a+(p.b>=p.a and rise or -rise)*.25,across,t
end
local function exteriorClear(x,y,z)
    if x< -28 or x>21 or z< -28.5 or z> -4 then return false end
    for _,p in ipairs(walks) do
        local h=pathHeight(p,x,z)
        if h and y>=h-.5 and y<h+3.5 then return true end
    end
    return abs(x-liftX)<1.85 and abs(z-liftZ)<1.85 and y>=2 and y<30
end
local function inclined(p,t)
    local edge=(p.run-p.steps*p.tread)*.5
    return p.steps>=12 and t>=edge and t<edge+p.steps*p.tread
end
-- Test the outer face, so the exposed rim of a shared landing runs through
-- the corner while the side entered from the next flight stays open.
local function railHere(p,t,side,h)
    if not h then return false end
    local x=p.x+p.dx*t+p.dz*side*2.0625
    local z=p.z+p.dz*t-p.dx*side*2.0625
    if h<3 and abs(x)<5.75 and z>=-20.875 then return false end -- arrival hall
    if p.name=="guest_entry" and x>=-9 then return false end -- guest balcony
    if p.name=="tea_door" and z>-10 then return false end
    if p.name=="watch_balcony" and x>=-23 then return false end
    if p.name=="high_dock" and ((x<liftX+3 and abs(z-liftZ)<1.75) or z> -12) then return false end
    if p.name=="sky_join" and z>=-24.25 then return false end -- summit arc
    if p.name=="sky_bridge" and abs(x)<2.5 and z> -24 then return false end
    local innerX=x-p.dz*side*.25
    local innerZ=z+p.dx*side*.25
    for index,other in ipairs(walks) do
        if other~=p then
            local oh=pathHeight(other,x,z)
            if oh and abs(oh-h)<1 then return false end
            -- Collinear segments share the same edge across a landing.
            if index<p.index and p.dx*other.dz==p.dz*other.dx then
                oh=pathHeight(other,innerX,innerZ)
                if oh and abs(oh-h)<.001 then return false end
            end
        end
    end
    return true
end
local function exterior(ctx)
    ctx.railLamps={}
    for _,p in ipairs(walks) do
        if p.steps>=12 then
            for t=5,p.run-1.5,5 do
                local d=t+.25
                local side=1.8*p.rail
                local x,z=p.x+p.dx*d+p.dz*side,p.z+p.dz*d-p.dx*side
                local h=pathHeight(p,x,z)
                if h and railHere(p,d,p.rail,h) then
                    -- Just inside the luminous post so the timber receives light.
                    ctx.railLamps[#ctx.railLamps+1]=Vector3(x-.45*p.dz*p.rail,h+.66,z+.45*p.dx*p.rail)
                end
            end
            chunk(ctx,"walkways","stair_collision_"..p.name,.25,{p.x0,min(p.a,p.b)-.75,p.z0},
                {p.x1,max(p.a,p.b),p.z1},false,function(b)
                columns(b,function(x,z,i,k)
                    local h,_,t=pathHeight(p,x,z)
                    if h and inclined(p,t) then span(b,i,k,h-.5,h,C.board) end
                end)
            end)
        end
        chunk(ctx,"walkways","mountain_"..p.name,.25,{p.x0,min(p.a,p.b)-2,p.z0},
            {p.x1,max(p.a,p.b)+1.5,p.z1},false,function(b)
            columns(b,function(x,z,i,k)
                local h,side,t=pathHeight(p,x,z)
                if not h then return end
                if not inclined(p,t) then
                    span(b,i,k,h-.5,h-.25,C.beam)
                    span(b,i,k,h-.25,h,floor(t*2)%4==0 and C.boardLight or C.board)
                end
                if abs(side)>1.5 then span(b,i,k,h-.75,h-.5,C.heartwood) end
                if abs(side)<1.65 or not railHere(p,t,side<0 and -1 or 1,h) then return end
                if t%2.5<.5 then span(b,i,k,h,h+1,C.beam) end
                span(b,i,k,h+.5,h+.75,C.rail)
                if side*p.rail>0 and t%5<.5 then span(b,i,k,h+.25,h+.5,C.paper) end
            end)
        end)
    end
end

-- The shoreline is a single positive polar radius for every angle. Both
-- streams change only the elevation of the surface and spill over its edge.
local function shore(x,z)
    local u,v=x/60,z/55
    local a=math.atan(v,u)
    return 55*(1+.019*sin(3*a+.4)+.014*cos(5*a)-.012*sin(9*a)-sqrt(u*u+v*v))
end
-- A shallow side channel joins the two streams below the arrival bridge.
local function channelAxis(x) return -34+1.25*sin(x*.23) end
local function waterCourse(x,z)
    if z>8 then return end
    local side=x<0 and -1 or 1
    local axis=side*(14.5-.13*z+2*sin(.13*z+side))
    local width=1.15+1.55*max(0,cos((z+side*2)*.39))^4
    local d=abs(x-axis)
    if abs(x)<abs(axis) then
        local cross=abs(z-channelAxis(x))
        if cross/1.25<d/width then d,width=cross,1.25 end
    end
    local level=1.5-.5*floor(max(0,-z+3+side)/8)
    if abs(z-channelAxis(x))<3 and abs(x)<abs(axis)-2 then level=-.5 end
    return level,d-width,d/width
end
local function surface(x,z)
    local edge=shore(x,z)
    if edge<0 then return end
    local n=Noise.Value2(x*.23,z*.23,91)
    local t=Noise.Value2(x*.063,z*.063,17)
    local y=1+2*t+.75*n+1.2*sin(.074*z+.8)*sin(.066*x)
    local nearBase=clamp((sqrt(x*x+z*z)-17)/10)
    y=y*nearBase
    local level,d,bank=waterCourse(x,z)
    if d then
        if d<=0 then y=level-.5-.5*floor(2.5*(1-bank*bank))
        else y=y+(level+.5-y)*clamp(1-d/4)^2; level=nil end
    end
    if not level then
        if x*x+(z-PERCH_Z)^2<(PERCH_RADIUS+.75)^2 then y=min(y,1) end
        if abs(x)<3.3 and z<0 and z>PERCH_Z then y=min(y,0) end
    end
    if z< -4 and z>=-29 then
        for _,p in ipairs(walks) do
            if p.a<=2.5 or p.b<=2.5 then
                local h=pathHeight(p,x,z)
                if h and not level then y=min(y,h-.5) end
            end
        end
        if abs(x-liftX)<2 and abs(z-liftZ)<2 then y=min(y,1.75) end
    end
    y=.5*floor(y*2)
    return y,level,n,edge
end

local function land(x,z)
    local y,level,n,edge=surface(x,z)
    if not y then return end
    -- An irregular, deep keel with shelves of broken basalt beneath the lip.
    local r=1-clamp(edge/55)
    local cliff=Noise.Value2(x*.16,z*.16,53)
    local tooth=max(0,(cliff-.54)*2.25)^2
    local under=-3.5-29*(1-r)^.82-3.5*cliff-5*tooth-1.6*n
    return y,.5*floor(under*2),level,n
end
-- Flat receivers and falling sheets use the HomeIsland vertex convention.
-- Keep the actual wet runs for choosing the reflected terrace from the bank.
local function streamSurface(ctx,scene)
    local o=ctx.origin
    local node=scene:CreateChild("TreeSpring")
    node.position=o
    local g=node:CreateComponent("CustomGeometry")
    g.viewMask=0x10000000
    g:BeginGeometry(0,TRIANGLE_LIST)
    local rows={}
    for _,chunk in ipairs(ctx.chunks) do
        if chunk.shader=="HomeSpring" then
            local v=chunk.volume
            local pos=v:GetNode().position-o
            local grid=v:GetGrid()
            for k=0,chunk.nz-1 do
                checkpoint()
                local z=pos.z+k*.5
                for i=0,chunk.nx-1 do
                    local x=pos.x+i*.5
                    local bed,level=surface(x+.25,z+.25)
                    if level then
                        local j=floor((level-pos.y)*2)-1
                        if j>=0 and j<chunk.ny and grid:IsSolid(i,j,k) then
                            rows[z]=rows[z] or {}
                            rows[z][x]={bed=bed,h=level-.055}
                        end
                    end
                end
            end
        end
    end
    local function at(x,z)
        local row=rows[floor(z*2)*.5]
        return row and row[floor(x*2)*.5]
    end
    local runs,levels={},{}
    local function poolVertex(x,h,z,lip)
        local _,_,bank=waterCourse(x,min(z,8))
        local foam=.3*clamp((bank-.72)/.30)
        g:DefineVertex(Vector3(x,h,z));g:DefineNormal(Vector3.UP)
        g:DefineTexCoord(Vector2(x,z));g:DefineColor(Color(0,foam,0,lip and 0 or 1))
    end
    local function fallVertex(x,z,h,t,u,drop,lean)
        g:DefineVertex(Vector3(x,h-drop*t,z-lean*t*t))
        g:DefineNormal(Vector3(0,2*lean*t/drop,-1):Normalized())
        g:DefineTexCoord(Vector2(u,drop*t))
        g:DefineColor(Color(1,0,min(1,drop/12),1))
    end
    local outlets={}
    local function curtain(x0,x1,z,h,bottom)
        local drop=h-bottom
        -- 微小落差（缓坡、溪流小阶梯）不生成独立水帘面片，避免在水面上切出突兀的发光白色横杠
        if drop < 1.2 then return end
        local bands=max(1,ceil(drop))
        local lean=min(.55,drop*.12)
        for j=0,bands-1 do
            local t,b=j/bands,(j+1)/bands
            for x=x0,x1-.25,.5 do
                local u,v=(x-x0)/(x1-x0),(x+.5-x0)/(x1-x0)
                fallVertex(x,z,h,t,u,drop,lean);fallVertex(x+.5,z,h,t,v,drop,lean)
                fallVertex(x+.5,z,h,b,v,drop,lean);fallVertex(x,z,h,t,u,drop,lean)
                fallVertex(x+.5,z,h,b,v,drop,lean);fallVertex(x,z,h,b,u,drop,lean)
            end
        end
        if drop>3 then
            local side=x0<0 and 1 or 2
            local best=outlets[side]
            if not best or best.width<x1-x0 then
                outlets[side]={x=(x0+x1)*.5,z=z-lean,y=bottom,width=x1-x0}
            end
        end
    end
    for z=-58,8,.5 do
        local row=rows[z]
        if row then
            local run,lip
            for x=-29,29,.5 do
                local cell=row[x]
                local h=cell and cell.h
                if run and run.h~=h then run.x1=x;run=nil end
                if cell and not run then
                    run={x0=x,x1=x+.5,z=z,h=h}
                    runs[#runs+1]=run
                    levels[h]=true
                end
                local bottom
                if cell then
                    local nextCell=at(x+.25,z-.25)
                    if nextCell and nextCell.h<h then bottom=nextCell.h
                    elseif not nextCell and shore(x+.25,z-.25)<0 then bottom=-10.6 end
                    poolVertex(x,h,z,bottom);poolVertex(x,h,z+.5);poolVertex(x+.5,h,z+.5)
                    poolVertex(x,h,z,bottom);poolVertex(x+.5,h,z+.5);poolVertex(x+.5,h,z,bottom)
                end
                -- Terminate each spill at its own bank. East and west outlets
                -- can share a Z row with dry meadow or a bridge between them.
                if lip and (lip.h~=h or lip.bottom~=bottom) then
                    curtain(lip.x,x,z,lip.h,lip.bottom)
                    lip=nil
                end
                if bottom and not lip then lip={x=x,h=h,bottom=bottom} end
            end
        end
    end
    g:Commit();g.castShadows=false
    local cascade=rawget(_G,"CascadeParticle")
    if cascade and cascade.SpawnEmitterAttached then
        local splash=cache:GetResource("CascadeParticleSystem","Effects/Water/WaterfallSplash.effect")
        if splash then for _,outlet in pairs(outlets) do
            cascade.SpawnEmitterAttached(splash,node,Vector3(outlet.x,outlet.y+.15,outlet.z-.22),
                Quaternion(),Vector3.ONE,false)
        end end
    end
    local mat=require("ruins.HomeIsland").CreateSpringMaterial()
    g:SetMaterial(mat)
    ctx.water={spring=mat,x=o.x,z=o.z,base=o.y,planarReflectionEnabled=true,
        centreX=0,centreZ=-34,level=-.555,runs=runs,levels=levels,
        poolBounds=BoundingBox(o+Vector3(-30,-4,-58),o+Vector3(30,2,9))}
    function ctx.water.bed(x,z)
        local cell=at(x,z)
        if cell then return cell.bed,cell.h end
    end
end

local function bedrock(ctx)
    local springBed=require("ruins.HomeIsland").SpringBedMaterial
    for ix=-2,1 do for iz=-2,1 do
        local x,z=ix*32,iz*29
        chunk(ctx,"base","crag_"..ix.."_"..iz,.5,{x,-42,z},{x+32,8,z+29},false,function(b)
            columns(b,function(cx,cz,i,k)
                local y,foot,wet,n=land(cx,cz)
                if not y then return end
                local d=Noise.Value2(cx*.47,cz*.47,78)
                local seam=foot+1.5+floor(n*5)*.5
                span(b,i,k,foot,seam,n>.55 and C.shale or C.basalt)
                span(b,i,k,seam,y-2,d>.4 and C.shale or C.granite)
                local vein=y-4.5+floor(n*4)*.5
                if d>.32 then span(b,i,k,max(foot,vein-.75),vein,d>.55 and C.granite or C.basalt) end
                span(b,i,k,y-2,y-.5,d>.55 and C.sunstone or C.granite)
                local ground=n>.67 and C.moss or n<.31 and C.fern or C.grass
                if d>.68 and shore(cx,cz)<3+n*4 then ground=C.sunstone end
                span(b,i,k,y-.5,y,wet and springBed(cx,cz) or ground)
            end)
        end)
    end end
    for _,side in ipairs({-1,1}) do
        local x=side==-1 and -29 or 0
        chunk(ctx,"base","cascade_"..side,.5,{x,-15,-58},{x+29,2,9},true,function(b)
            columns(b,function(cx,cz,i,k)
                local bed,level=surface(cx,cz)
                if not level then return end
                local below,nextLevel=surface(cx,cz-.5)
                local bottom=not below and -10-3*Noise.Value2(cx,2,81) or nextLevel and min(bed,nextLevel-.25) or bed
                local _,_,bank=waterCourse(cx,cz)
                local foam=bottom<level-.55 or bank>.87
                span(b,i,k,bottom,level,foam and (i%3==0 and C.water or C.foam) or C.jade)
            end)
        end)
    end
end

-- A buttress is a wedge of wood rooted in every underlying terrain column.
-- Each blade fans out tangentially at its base and disappears below moss at its tip.
local ROOTS={{-148,37,5.4,9},{-42,35.5,6,8.5},{15,39,5,8},{76,36,5.8,9.5},{143,34.5,6.2,9}}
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

local function rootMoss(ctx,index,wood,dx,dz)
    local x,z=floor(17*dx+.5),floor(17*dz+.5)
    local s=1/16
    local low,high=100,-100
    for i=-4,4 do for k=-3,3 do
        local y=woodFace(wood,x+i*.5,z+k*.5)
        if y then low=min(low,y);high=max(high,y) end
    end end
    if high<low then return end
    chunk(ctx,"base","root_moss_"..index,s,{x-2.125,low-.5,z-1.625},{x+2.125,high+.25,z+1.625},true,function(b)
        columns(b,function(u,v,i,k)
            local h=woodFace(wood,u,v)
            if not h then return end
            local d=((u-x)/2)^2+((v-z)/1.5)^2
            local mottling=Noise.Value2(u*1.7,v*1.7,index)
            if d>mottling+.38 then return end
            local thickness=mottling>.58 and 2*s or s
            -- Wrap the edge down one riser wherever this seat faces open air.
            span(b,i,k,h,h+thickness,mottling>.54 and C.moss or C.fern)
            for _,delta in ipairs({{s,0},{-s,0},{0,s},{0,-s}}) do
                local a,c=u+delta[1],v+delta[2]
                local nextH=woodFace(wood,a,c)
                if nextH and nextH<h then
                    b:Box(a-s/2,h-.375,c-s/2,a+s/2,h+thickness,c+s/2,C.fern)
                end
            end
        end)
    end)
end

local function roots(ctx)
    for index,p in ipairs(ROOTS) do
        local a=math.rad(p[1])
        local dx,dz=cos(a),sin(a)
        local reach,width,height=p[2],p[3],p[4]
        local bx,bz=dx*reach,dz*reach
        chunk(ctx,"base","buttress_"..index,.5,{min(0,bx)-8,-5,min(0,bz)-8},
            {max(0,bx)+8,13,max(0,bz)+8},false,function(b)
            columns(b,function(x,z,i,k)
                local along=x*dx+z*dz
                local t=(along-6)/(reach-6)
                if t<0 or t>1 then return end
                local side=abs(-x*dz+z*dx-2*sin(t*pi)*(index%2==0 and 1 or -1))
                local half=width*(1-t)^.64+.3
                local r=sqrt(x*x+z*z)
                if r<6.5 or side>=half or (z<0 and abs(x)<3.25) then return end
                local terrain=surface(x,z)
                local rib=height*(1-t)^1.65*(1-(side/half)^.82)^.82
                if rib<.26 then return end
                local top=terrain+rib
                if r>=10 and r<=15.5 and z<0 then
                    local t=(math.atan(x,-z)+pi/2)/pi
                    local deck=6.5+.25*min(12,floor(clamp((t-.045)/.91)*13))
                    top=min(top,deck-.75)
                end
                if z< -4 then
                    for _,path in ipairs(walks) do
                        local deck=pathHeight(path,x,z)
                        if deck and deck<=2.5 then top=min(top,deck-.5) end
                    end
                end
                if top<=terrain then return end
                local grain=sin(side*3.8+t*9)
                span(b,i,k,terrain-.5,top,grain>.65 and C.ridge or grain<-.6 and C.furrow or C.bark)
                if rib<1.3 or side/half>.7 then
                    span(b,i,k,top-.45,top,Noise.Value2(x*.45,z*.45,3)>.48 and C.moss or C.ridge)
                end
            end)
        end)
        rootMoss(ctx,index,ctx.pending[#ctx.pending].brush,dx,dz)
    end
end

-- Four directions in island coordinates; +depth is outwards from the sapwood.
-- Only inhabited levels break the outer bark. The rest of the stair is inside.
local PORCHES={
    {q=3,door=24.5,y=27.5,shift=-6.5,name="west_lodge"},
    {q=1,door=21.5,y=25,shift=-5.5,name="east_tea_house"},
    {q=2,door=23,y=25,shift=0,name="north_study"},
}
M.PORCHES=PORCHES
-- The access stair bends south as it climbs the back of its fork. All three
-- porches still meet a flat landing on the inner spiral at the original radius.
local function approach(p,depth)
    local t=clamp((depth-7.25)/6.5)
    local shift=p.shift*t*t*(3-2*t)
    local steps=(p.y-p.door)*4
    local slope=p.shift*6*t*(1-t)/6.5
    local halfWidth=max(2.25,2.10*sqrt(1+slope*slope)+.25*sin(pi*t))
    return shift,p.door+.25*min(steps,floor(t*(steps+1))),halfWidth
end
local function bridgeHeight(z)
    return TEA_ENTRY+.25*min(24,max(0,floor((-z-7.5)/.5)))
end
local function axial(q,x,z)
    if q==0 then return x,-z end
    if q==1 then return z,x end
    if q==2 then return -x,z end
    return -z,-x
end
local function threshold(x,z)
    if z<0 and abs(x)<2.5 then return TEA_ENTRY end
    for _,p in ipairs(PORCHES) do
        local side,depth=axial(p.q,x,z)
        if depth>0 and abs(side)<1.5 then return p.door end
    end
end
local joinery
local function trunk(ctx)
    for tier=0,5 do
        local f=2+6*tier
        local extent=tier==0 and 18 or 11.5
        chunk(ctx,"trunk","heartwood_"..tier,.25,{-extent,tier==0 and -1 or f-.5,-extent},
            {extent,f+6,extent},false,function(b)
            -- Precompute the leaning spine and root flare by height.
            local slices={}
            for j=0,b.ny-1 do
                local y=b.lmin[2]+(j+.5)*b.s
                local flare=7.4*clamp(1-max(0,y)/9)^1.8
                slices[j]={y=y,x=.9*sin(.16*y)-.42*cos(.29*y),z=.65*sin(.18*y-.6),
                    radius=9.28+.20*sin(.29*y)+flare-2*clamp((y-32)/6)}
            end
            columns(b,function(x,z,i,k)
                local r=sqrt(x*x+z*z)
                if r>extent+.3 then return end
                local rise=stair(x,z)
                local portal=threshold(x,z)
                for j=0,b.ny-1 do
                    local s=slices[j]
                    local y=s.y
                    local u,v=x-s.x,z-s.z
                    local a=math.atan(u,-v)
                    local grain=sin(12*a+.16*y+1.2*sin(3*a-.1*y))
                    local burr=clamp(1-abs(y-14)/4)*max(0,cos(2*a-.5))^8+
                        clamp(1-abs(y-22)/4)*max(0,cos(3*a+1.4))^8
                    local outer=s.radius+.32*grain+.58*burr
                    local hall=z< -5.75 and abs(x)<5.5 and y>=2 and y<7.75
                    local arch=z<0 and abs(x)<3 and y>=2 and y<5+1.65*sqrt(max(0,1-(x/3)^2))
                    local room=z< -5.5 and abs(x)<7.5 and y>=GUEST_Y and y<GUEST_Y+4.25
                    local door=portal and y>=portal and y<portal+2.75
                    local recess=r<6.05 and (y-f-rise+.625)%6<4.125
                    local m
                    if (tier==0 or y>=f) and u*u+v*v<outer^2 and r>=3.875 and not (arch or hall or door or recess or room) then
                        m=grain<-.56 and C.furrow or grain>.35 and C.ridge or C.bark
                    end
                    if y<f and r<2.25 then m=C.heartwood end
                    if tier==4 and r<5.95 and y<f and (rise<=2.25 or rise==6) then m=C.board end
                    if m and r>=6 and y>=20 and joinery(x,y,z) then m=nil end
                    if portal and r>=5.75 and r<9.75 and y<portal and y>=portal-.5 then m=C.board end
                    if y<2 and y>=1.5 and abs(x)<3 and r>=5.95 and z<0 and z>=-15 then m=C.paver end
                    if m then b:Set(i,j,k,m) end
                end
            end)
        end)
    end
end

-- Collision follows the original quarter-metre walkable band. Each visible
-- tread is one full-width slab with straight radial ends, in island metres.
local function stairCollision(ctx)
    for tier=0,3 do
        local f=2+tier*6
        chunk(ctx,"trunk","stair_collision_"..tier,.25,{-6,f-.5,-6},{6,f+6,6},false,function(b)
            columns(b,function(x,z,i,k)
                local r=x*x+z*z
                if r>=2.25^2 and r<5.95^2 then
                    local y=f+stair(x,z)
                    span(b,i,k,y-.5,y,C.paver)
                end
            end)
        end)
    end
end

-- 旋梯的隐形斜板：每级台阶仍是看得见的一格，但碰撞改由几段同坡度的薄斜板接住胶囊，
-- 上楼变成连续螺旋而不是逐级猛提。一个十区（90°）拆四段：两段爬 6 级、两段平推 4 区，
-- 段与段首尾严格等高（平面整体抬高一级），所以接缝处没有台阶也没有缝。
-- 模型靠 StairAssist 沉回看得见的踏面。
local STAIR_R_IN, STAIR_R_OUT = 2.25, 5.95
local RAMP_LIFT = .25      -- 平面比踏面高一级
local RAMP_OVERLAP = .004   -- 段与段等高对接，只留 0.004 rad 的微量重叠封住接缝针孔
local function stairRamps(ctx)
    local out={}
    local midR=(STAIR_R_IN+STAIR_R_OUT)*.5
    -- 斜板梯形角会伸出圆环外沿；收窄一点，保证不会在看不见的踏面之外接住人。
    local halfW=(STAIR_R_OUT-STAIR_R_IN)*.5-.3
    local bay=TAU/40
    local function height(decade,k) return (6*decade+max(0,k-3))*.25 end
    for tier=0,3 do
        local f=2+tier*6
        local function at(a,h)
            return ctx.origin+Vector3(midR*sin(a),f+h+RAMP_LIFT,-midR*cos(a))
        end
        local function ramp(a0,h0,a1,h1)
            local v=StairRamp.Create(ctx.world,at(a0,h0),at(a1,h1),halfW,.3,0)
            if v then
                trackVolume(ctx,v)
                v.material=Terrain.HiddenMaterial()
                out[#out+1]=v
            end
        end
        if tier==0 then
            -- At the entry level there is no preceding revolution to supply
            -- the south landing. Ease up to the first sloped segment.
            ramp(-2*bay-RAMP_OVERLAP,-RAMP_LIFT+.015,0,-RAMP_LIFT+.015)
            ramp(-RAMP_OVERLAP,-RAMP_LIFT+.015,2*bay+RAMP_OVERLAP,0)
        end
        for decade=0,3 do
            local base=decade*10
            -- 爬升 6 级（扇区 4..9）分两段，转角各 27°
            ramp((base+4-2)*bay-RAMP_OVERLAP,height(decade,3),(base+7-2)*bay+RAMP_OVERLAP,height(decade,6))
            ramp((base+7-2)*bay-RAMP_OVERLAP,height(decade,6),(base+10-2)*bay+RAMP_OVERLAP,height(decade,9))
            -- 平推 4 区（扇区 10..13）分两段，等高
            local flat=height(decade,9)
            ramp((base+10-2)*bay-RAMP_OVERLAP,flat,(base+12-2)*bay+RAMP_OVERLAP,flat)
            ramp((base+12-2)*bay-RAMP_OVERLAP,flat,(base+14-2)*bay+RAMP_OVERLAP,flat)
        end
    end
    return out
end

-- 旋梯踏面查询：同一 (x,z) 上下叠了四层，靠脚底高度分辨自己在哪一层。
local function stairTreadY(x,z,y)
    local r2=x*x+z*z
    if r2<STAIR_R_IN^2 or r2>=STAIR_R_OUT^2 then return nil end
    local tier=floor((y-2-stair(x,z))/6+.5)
    if tier<0 or tier>3 then return nil end
    return 2+tier*6+stair(x,z)
end

local function summitRadius(t)
    t=clamp(t)
    return 11.75+10.25*(1-t*t*(3-2*t))
end

local function stairFinish(ctx,scene)
    local node=scene:CreateChild("TreeSpiralTreads")
    node.position=ctx.origin
    local g=node:CreateComponent("CustomGeometry")
    g:BeginGeometry(0,TRIANGLE_LIST)
    local boardX=false
    local function quad(a,b,c,d,slot)
        local n=(b-a):CrossProduct(c-a):Normalized()
        local color=Color(slot/255,0,boardX and 1 or 0,1)
        for _,v in ipairs({a,b,c,a,c,d}) do
            g:DefineVertex(v); g:DefineNormal(n); g:DefineColor(color)
        end
    end
    local function point(a,r,y) return Vector3(r*sin(a),y,-r*cos(a)) end
    -- A thin finish over the collision surface keeps the edge of the tread
    -- visible where the polygonal stair meets a voxel landing.
    local function tread(a,b,ri,ro,riEnd,roEnd,height,top,front,back,nosing)
        local y=height+.018
        local ia,oa=point(a,ri,y),point(a,ro,y)
        local ib,ob=point(b,riEnd,y),point(b,roEnd,y)
        local down=Vector3(0,.5,0)
        local ia0,oa0,ib0,ob0=ia-down,oa-down,ib-down,ob-down
        if nosing then
            local nose=(ia-ib):Normalized()*.04
            local lip=Vector3(0,1/16,0)
            quad(ia+nose,ia,oa,oa+nose,top)
            quad(ia+nose,oa+nose,oa+nose-lip,ia+nose-lip,C.boardLight)
            quad(ia+nose-lip,oa+nose-lip,oa-lip,ia-lip,C.board)
            quad(ia,ia+nose,ia+nose-lip,ia-lip,top)
            quad(oa+nose,oa,oa-lip,oa+nose-lip,top)
        end
        quad(ia,ib,ob,oa,top)
        quad(ia0,oa0,ob0,ib0,C.beam)
        quad(ia,ia0,ib0,ib,C.beam)
        quad(oa,ob,ob0,oa0,C.beam)
        if front>0 then
            local drop=Vector3(0,front,0)
            quad(ia,oa,oa-drop,ia-drop,top)
        end
        if back>0 then
            local rise=Vector3(0,back,0)
            quad(ib0,ob0,ob0+rise,ib0+rise,C.beam)
        end
    end
    for tier=0,3 do for bay=0,39 do
        local a,b=(bay-2)*TAU/40,(bay-1)*TAU/40
        local h=2+tier*6+(6*(bay//10)+max(0,bay%10-3))*.25
        local front=bay%10>=4 and .25 or 0
        local back=(bay+1)%10>=4 and .25 or 0
        if tier==0 and bay==0 then front=.5 end
        if tier==3 and bay==39 then back=.5 end
        tread(a,b,2.25,5.95,2.25,5.95,h,bay%5==0 and C.paverLight or C.paver,front,back)
    end end
    for step=0,24 do
        local a,b=.18+.60*step/25,.18+.60*(step+1)/25
        local r,s=summitRadius(a),summitRadius(b)
        tread(a*pi/2,b*pi/2,r-2.25,r+2.25,s-2.25,s+2.25,ARENA_Y-6+.25*step,
            step%4==0 and C.boardLight or C.board,step>0 and .25 or 0,step<24 and .25 or 0,true)
    end
    local function box(x0,y0,z0,x1,y1,z1,slot)
        local a,b,c,d=Vector3(x0,y1,z0),Vector3(x0,y1,z1),Vector3(x1,y1,z1),Vector3(x1,y1,z0)
        local drop=Vector3(0,y1-y0,0)
        local e,f,h,j=a-drop,b-drop,c-drop,d-drop
        quad(a,b,c,d,slot); quad(j,h,f,e,slot)
        quad(a,d,j,e,slot); quad(b,f,h,c,slot); quad(a,e,f,b,slot); quad(d,c,h,j,slot)
    end
    -- Trim over the quarter-metre structural frame gives the entrance its
    -- exact 2.40 x 2.80 opening, including its physics reveal.
    box(-1.25,2,-9.75,-1.20,4.80,-9.25,C.heartwood)
    box(1.20,2,-9.75,1.25,4.80,-9.25,C.heartwood)
    box(-1.25,4.80,-9.75,1.25,5,-9.25,C.heartwood)
    for _,p in ipairs(walks) do
        boardX=p.dx~=0
        local function timber(t0,t1,s0,s1,y0,y1,slot)
            local x=p.x+t0*p.dx+s0*p.dz
            local z=p.z+t0*p.dz-s0*p.dx
            local xx=p.x+t1*p.dx+s1*p.dz
            local zz=p.z+t1*p.dz-s1*p.dx
            box(min(x,xx),y0,min(z,zz),max(x,xx),y1,max(z,zz),slot)
        end
        if p.steps>=12 then
            local begin=(p.run-p.steps*p.tread)*.5
            for i=1,p.steps do
                local t=begin+(i-1)*p.tread
                local h=p.a+(p.b>=p.a and i or -i)*.25+.018
                local lead=p.b>=p.a and t or t+p.tread
                timber(t,t+p.tread,-2,2,h-.48,h-.0625,C.board)
                timber(min(t,lead-.04),max(t+p.tread,lead+.04),-2,2,h-.0625,h,
                    i%2==0 and C.boardLight or C.board)
            end
        end
        if p.steps>0 and p.steps<12 then
            local previous=p.a
            for i=0,p.run*4-1 do
                local t=(i+.5)*.25
                local h=pathHeight(p,p.x+p.dx*t,p.z+p.dz*t)
                if h and h~=previous then
                    local edge=i*.25
                    local extension=h>previous and -.04 or .04
                    timber(min(edge,edge+extension),max(edge,edge+extension),-2,2,
                        max(h,previous)-.0625,max(h,previous),i%2==0 and C.board or C.boardLight)
                    previous=h
                end
            end
        end
        -- The cap follows the stair pitch in one timber, with level returns
        -- at either end. Its opening mask is shared with the collidable rail.
        local runStart=(p.run-p.steps*p.tread)*.5-p.tread*.5
        local runEnd=runStart+p.steps*p.tread
        local profile={{1.625,1},{1.625,1.0625},{1.6875,1.125},
                       {1.9375,1.125},{2,1.0625},{2,1}}
        local function capSection(t,side)
            local h=p.a
            if p.steps>0 then h=h+(p.b-p.a)*clamp((t-runStart)/(runEnd-runStart)) end
            local ring={}
            for i,v in ipairs(profile) do
                local w=v[1]*side
                ring[i]=Vector3(p.x+p.dx*t+p.dz*w,h+v[2],p.z+p.dz*t-p.dx*w)
            end
            return ring
        end
        local function cap(first,last,side)
            local cuts={first}
            if p.steps>0 then
                for _,t in ipairs({runStart,runEnd}) do
                    if t>first and t<last then cuts[#cuts+1]=t end
                end
            end
            cuts[#cuts+1]=last
            local start=capSection(first,side)
            local prev=start
            for j=2,#cuts do
                local nextRing=capSection(cuts[j],side)
                local a,b=prev,nextRing
                if side<0 then a,b=b,a end
                for k=1,6 do local n=k%6+1;quad(a[k],b[k],b[n],a[n],C.rail) end
                prev=nextRing
            end
            local a,b=start,prev
            if side<0 then a,b=b,a end
            quad(a[1],a[2],a[3],a[6],C.rail);quad(a[6],a[3],a[4],a[5],C.rail)
            quad(b[6],b[3],b[2],b[1],C.rail);quad(b[5],b[4],b[3],b[6],C.rail)
        end
        for _,side in ipairs({-1,1}) do
            local first
            for i=-8,floor(p.run*4)+8 do
                local t=(i+.5)*.25
                local x,z=p.x+p.dx*t+p.dz*1.81*side,p.z+p.dz*t-p.dx*1.81*side
                local h=pathHeight(p,x,z)
                if railHere(p,t,side,h) then
                    first=first or i*.25
                elseif first then
                    cap(first,i*.25,side)
                    first=nil
                end
            end
        end
    end
    g:Commit(); g.castShadows=true
    -- Reuse the physical trunk material, already bound to this palette bank.
    local mat=surfaceFor(ctx,"heartwood_0",.25)
    g:SetMaterial(mat)
end

-- A short west-to-south gallery and a separate summit stair off the head
-- of the landing limb. Landings are flat across the widths of the crossings.
local function galleryHeight(x,z,t)
    -- Where two routes cross they use the same transverse tread, including
    -- both edges of the crossing. The intervening arc climbs in quarter metres.
    if t<=.38 then return select(2,approach(PORCHES[1],-x)) end
    if t>=.80 then return bridgeHeight(z) end
    local blend=(t-.38)/.42
    local west=PORCHES[1].door+.25*clamp((-x-7.25)/6.5)*13
    local south=TEA_ENTRY+clamp((-z-7.5)/12)*6
    return .25*floor((west+(south-west)*blend)*4)
end
local function terrace(ctx,upper)
    local f=upper and ARENA_Y-6 or PORCHES[1].door
    local start=upper and 0 or -pi/2
    if upper then
        chunk(ctx,"walkways","stair_collision_summit",.25,{-1,f-1,-24},{16,ARENA_Y,1},false,function(b)
            columns(b,function(x,z,i,k)
                local t=math.atan(x,-z)/(pi/2)
                if t<.18 or t>=.78 then return end
                if abs(sqrt(x*x+z*z)-summitRadius(t))<=2.25 then
                    local h=f+.25*min(24,floor((t-.18)/.60*25))
                    span(b,i,k,h-.5,h,C.board)
                end
            end)
        end)
    end
    chunk(ctx,"walkways",upper and "summit_stair" or "lodge_crescent",.25,
        {-16,f-1,-24},{16,f+8,4},false,function(b)
            columns(b,function(x,z,i,k)
                local t=(math.atan(x,-z)-start)/(pi/2)
                if t<-.09 or t>1.09 then return end
                local radius=upper and summitRadius(t) or 10.75
                local r=sqrt(x*x+z*z)
                if abs(r-radius)>2.25 then return end
                local steps=upper and 24 or 6
                local h=upper and f+.25*min(steps,floor(clamp((t-.18)/.60)*(steps+1))) or galleryHeight(x,z,t)
                if not upper or t<.18 or t>=.78 then
                    span(b,i,k,h-.5,h,floor(t*90)%4==0 and C.boardLight or C.board)
                end
                if abs(r-radius)>1.72 then
                    if not upper or t<.18 or t>=.78 then span(b,i,k,h-.9,h-.5,C.beam) end
                    local crossesWest=not upper and abs(z-approach(PORCHES[1],-x))<2.8
                    if t>.23 and t<.76 and not crossesWest then
                        span(b,i,k,h+1,h+1.25,C.rail)
                        span(b,i,k,h+.5,h+.75,C.rail)
                        if (t*13)%1<.2 then span(b,i,k,h,h+1.5,C.beam) end
                    end
                end
            end)
        end)
end

-- Hipped tile courses sweep upward at the four corners. The ridge is continuous
-- along the long axis and each projecting course has a visible timber underside.
local function tiledRoof(b,cx,cz,halfX,halfZ,eave,rise)
    columns(b,function(x,z,i,k)
        local u,v=abs(x-cx)/halfX,abs(z-cz)/halfZ
        local slope=max(v,1-(1-u)*halfX/halfZ)
        if slope>1 then return end
        local h=eave+rise*(1-slope)^1.3+1.05*(u*v)^3
        span(b,i,k,h-.25,h,C.heartwood)
        span(b,i,k,h,h+.25,slope>.91 and C.tileEdge or C.tile)
        if abs((x-cx)%1-.5)<.14 or slope<.10 then span(b,i,k,h+.25,h+.5,C.tileEdge) end
    end)
end

-- South elevation. The arrival gate straddles the stone approach. The floor
-- behind the guest screens continues into the excavated room and stair landing.
local function southFront(ctx)
    chunk(ctx,"walkways","welcome_gate",.25,{-7.75,-1,-18.75},{7.75,10.5,-9},false,function(b)
        b:Box(-5.5,1.5,-17.5,5.5,2,-6,C.paver)
        -- Inner gate in the bark reveal; an open two-storey hall behind it.
        for _,x in ipairs({-1.75,1.25}) do b:Box(x,2,-9.75,x+.5,5.25,-9.25,C.beam) end
        b:Box(-2,5,-10,2,5.5,-9,C.furrow)
        for _,x in ipairs({-5.25,4.5}) do
            b:Box(x,2,-9,x+.75,2.5,-6.75,C.board)
            b:Box(x,3.75,-8.25,x+.75,4.5,-7.75,C.paper)
        end
        for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do
            for _,z in ipairs({-16.75,-11.5}) do
                b:Box(x-.5,surface(x,z)-.25,z-.5,x+.5,2.75,z+.5,C.homeAshlar)
                b:Box(x-.25,2.75,z-.25,x+.25,7,z+.25,C.beam)
                b:Box(x-.75,6.25,z-.5,x+.75,6.75,z+.5,C.heartwood)
                b:Box(x-.50,6.25,z-.50,x+.5,6.5,z-.25,C.litTimber)
            end
        end
        b:Box(-6.5,6.75,-17.25,6.5,7.25,-16.25,C.heartwood)
        b:Box(-2,6.25,-17.5,2,7,-17.25,C.beam)
        for _,x in ipairs({-4.5,4.5}) do
            b:Box(x-.125,5.5,-17,x+.125,6.75,-16.75,C.beam)
            b:Box(x-.5,4.5,-17.25,x+.5,5.5,-16.5,C.paper)
            b:Box(x-.625,5.5,-17.5,x+.625,5.75,-16.25,C.tile)
        end
        tiledRoof(b,0,-14,7.75,4.5,7.25,2.25)
    end)
    chunk(ctx,"walkways","waterside_pavilion",.25,{11.75,-1,-25.25},{18.25,9,-18},false,function(b)
        for _,x in ipairs({12.75,17.25}) do for _,z in ipairs({-24,-19}) do
            b:Box(x-.25,surface(x,z)-.25,z-.25,x+.25,6.25,z+.25,C.beam)
            b:Box(x-.5,5.75,z-.5,x+.5,6.25,z+.5,C.heartwood)
            b:Box(x-.25,5.25,z-.25,x+.25,5.75,z+.25,C.paper)
        end end
        tiledRoof(b,15,-21.5,3.25,3.75,6.25,1.75)
    end)
    chunk(ctx,"walkways","observatory",.25,{-29,25.5,-9.5},{-23,29.5,-3.5},false,function(b)
        b:Box(-29,27,-9.5,-25.5,27.5,-3.5,C.board)
        b:Box(-29,28.25,-9.5,-28.75,28.5,-3.5,C.rail)
        for _,z in ipairs({-9.375,-3.625}) do
            b:Box(-29,28.25,z-.125,-27.5,28.5,z+.125,C.rail)
            for _,x in ipairs({-28.75,-27.75}) do
                b:Box(x-.125,26.75,z-.125,x+.125,28.5,z+.125,C.beam)
            end
        end
        b:Cylinder(-28,-6.5,.5,27.5,28,C.heartwood)
        b:Cylinder(-28,-6.5,.75,28,28.25,C.inlay)
    end)
    local f=GUEST_Y
    chunk(ctx,"walkways","balcony_planters",.25,{-6,f-.5,-16.25},{6,f+.5,-14.75},false,function(b)
        for _,x in ipairs({-5.5,5.5}) do
            b:Box(x-.5,f-.5,-16.25,x+.5,f,-14.75,C.heartwood)
            b:Box(x-.5,f,-16.25,x+.5,f+.5,-15,C.homeAshlar)
            b:Box(x-.25,f+.25,-16,x+.25,f+.5,-15.25,C.soil)
        end
    end)
    chunk(ctx,"walkways","guest_rooms",.25,{-10,f-3,-15.75},{10,f+6.5,-5.5},false,function(b)
        b:Box(-9,f-.5,-15,9,f,-6,C.board)
        b:Box(-1.25,f-.5,-6.25,1.25,f,-5.75,C.board)
        for x=-8,8,2 do
            b:Box(x-.25,f-.75,-15.25,x+.25,f-.5,-6,C.heartwood)
            for j=0,17 do
                local z=-14.5+j*.25
                local h=f-.75-j*.25
                b:Box(x-.375,h-.5,z,x+.375,h,z+.25,C.heartwood)
            end
        end
        for _,x in ipairs({-8.5,8.25}) do
            b:Box(x,f,-11.25,x+.25,f+3.75,-6,C.board)
            b:Carve(x,f+.75,-10.75,x+.25,f+3.25,-7)
            if x>0 then b:Box(x,f+1,-14.75,x+.25,f+1.25,-11,C.rail) end
        end
        -- Crossbeam under the south roof carries the two guest-room pendants.
        b:Box(-8.5,f+3.75,-9.5,8.5,f+4,-9.0,C.rail)
        for _,side in ipairs({-1,1}) do
            local x0,x1=side<0 and -8.5 or 1,side<0 and -1 or 8.5
            b:Box(x0,f,-11.25,x1,f+.75,-10.75,C.heartwood)
        end
        for _,x in ipairs({-1.25,1}) do b:Box(x,f,-11.25,x+.25,f+2.5,-10.75,C.beam) end
        b:Box(-1.25,f+2.5,-11.25,1.25,f+3.75,-10.75,C.heartwood)
        b:Box(-9,f+3.75,-11.5,9,f+4,-10.5,C.beam)
        for x=-8,8,4 do
            if x~= -8 then b:Box(x-.25,f,-15,x+.25,f+3.75,-14.5,C.beam) end
            b:Box(x-.625,f+3.25,-15.25,x+.625,f+3.75,-14.25,C.heartwood)
            b:Box(x-.5,f+3,-14.75,x+.5,f+3.25,-14.5,C.litTimber)
        end
        for _,h in ipairs({.5,1}) do b:Box(-7.75,f+h,-15,9,f+h+.25,-14.75,C.rail) end
        tiledRoof(b,0,-11,10,4.75,f+4,2)
    end)
end

-- The local +Z axis runs outwards from the trunk to the tip of the porch.
local function pavilion(ctx,p)
    local q,f=p.q,p.y
    -- Local +X points toward world +Z on the west porch, -Z on the east.
    local handed=q==1 and -1 or 1
    local offset=Vector3(0,0,p.shift)
    chunk(ctx,"walkways",p.name,.25,{-10,p.door-3,5.75},{10,f+15,23.75},false,function(b)
        columns(b,function(x,z,i,k)
            if z>15 then return end
            local center,h,halfWidth=approach(p,z)
            local across=x-handed*(center-p.shift)
            if abs(across)<=halfWidth then
                span(b,i,k,h-.75,h-.25,C.beam)
                span(b,i,k,h-.25,h,floor(z*2)%3==0 and C.boardLight or C.board)
            end
        end)
        b:Box(-4.25,f-.5,14,4.25,f,21.25,C.boardLight)
        for _,x in ipairs({-3.5,3.5}) do
            b:Box(x-.25,f-1,14,x+.25,f-.5,21.25,C.beam)
            for _,z in ipairs({14.75,20.25}) do
                b:Box(x-.375,f-1.25,z-.375,x+.375,f+.25,z+.375,C.grout)
                b:Box(x-.25,f-2,z-.25,x+.25,f+3.75,z+.25,C.beam)
                b:Box(x-.625,f+3.25,z-.5,x+.625,f+3.75,z+.5,C.heartwood)
                b:Box(x-.25,f+2.25,z+.375,x+.25,f+3,z+.875,C.honey)
                b:Box(x-.375,f+3,z+.25,x+.375,f+3.25,z+1,C.tile)
            end
            for _,h in ipairs({.5,1}) do b:Box(x,f+h,15,x+.25,f+h+.25,20,C.rail) end
        end
        for _,z in ipairs({14.75,20.25}) do
            b:Box(-4.75,f-1,z-.375,4.75,f-.5,z+.375,C.heartwood)
            for _,x in ipairs({-4.75,4.5}) do b:Box(x,f-1,z-.375,x+.25,f-.5,z+.375,C.rail) end
        end
        for i=0,12 do
            local z=12+i*.5
            for _,x in ipairs({-1.75,1.75}) do
                local h=f-1.75+i*.1
                b:Box(x-.25,h-.25,z,x+.25,h+.25,z+.5,C.beam)
            end
        end
        -- One enclosed sleeping lodge, one open tea pavilion and a rear study.
        -- Side screens face sideways into the landscape, outside the walking lane.
        for _,x in ipairs({-3.5,3.25}) do
            local sideDoor=(q==3 and x<0) or (q==1 and x>0)
            b:Box(x,f,15,x+.25,f+3.75,20.25,C.beam)
            if not sideDoor then
                for _,z in ipairs({15.25,17.75}) do
                    b:Box(x,f+.75,z,x+.25,f+3.25,z+2,C.paper)
                    b:Box(x,f+2,z,x+.25,f+2.25,z+2,C.rail)
                    b:Box(x,f+.75,z+.875,x+.25,f+3.25,z+1.125,C.heartwood)
                end
            end
        end
        b:Box(-3.5,f+3.75,18.25,3.5,f+4,18.75,C.rail)
        -- Rear wall, luminous paper screens and a timber transom above the entry.
        b:Box(-3.5,f,20.25,3.5,f+3.75,20.75,C.heartwood)
        for _,x in ipairs({-3.25,2}) do
            b:Box(x,f+.75,20.25,x+1.25,f+3.25,20.75,C.paper)
            b:Box(x,f+2,20.25,x+1.25,f+2.25,20.75,C.rail)
        end
        for _,x in ipairs({-1.25,1}) do b:Box(x,f,14.5,x+.25,f+2.75,15,C.heartwood) end
        b:Box(-1.5,f+2.5,14.5,1.5,f+2.75,15,C.rail)
        if q==3 or q==1 then
            -- Glazed side doors lead to the lift/gallery and keep the hearth lane open.
            local side=q==3 and -3.5 or 3.5
            b:Carve(side-.5,f,16,side+.5,f+2.75,20)
            if q==3 then
                b:Carve(-2,f,19.75,2,f+2.75,21)
                -- Exposed living crotch passes through a floor collar in one side bay.
                b:Cylinder(2.75,18,.75,f-.6,f+.8,C.ridge)
                b:Cylinder(2.75,18,.5,f+.8,f+1.25,C.bark)
            end
        end
        if q==1 then
            for _,z in ipairs({15.25,17.75}) do b:Carve(-3.5,f+.75,z,-3.25,f+3.25,z+2) end
            for _,x in ipairs({-3.25,2}) do b:Carve(x,f+.75,20.25,x+1.25,f+3.25,20.75) end
        end
        if q==3 then
            tiledRoof(b,0,17.5,5.75,5.25,f+4,1.75)
            b:Box(-2.75,f+4.75,15,2.75,f+6.75,20,C.beam)
            for _,x in ipairs({-2.75,2.5}) do
                b:Box(x,f+5.5,15.25,x+.25,f+6.5,19.75,C.paper)
                b:Box(x-.125,f+5.5,17.25,x+.375,f+6.5,17.75,C.beam)
            end
            tiledRoof(b,0,17.5,4.5,4,f+6.75,2)
            b:Box(-2,f+7.5,15.75,2,f+10.5,19.25,C.heartwood)
            for _,x in ipairs({-2,1.75}) do
                b:Box(x,f+8.5,16,x+.25,f+10,19,C.paper)
                b:Box(x-.125,f+8.5,17.25,x+.375,f+10,17.75,C.beam)
            end
            tiledRoof(b,0,17.5,3.5,3.25,f+10.5,2.25)
        else
            tiledRoof(b,0,17.5,5,4.5,f+4,2.5)
        end
        for _,x in ipairs({-3.75,3.5}) do
            b:Box(x,f+3.5,15,x+.25,f+3.75,20,C.litTimber)
        end
    end,offset,180-q*90)
end

-- The strips of paper sit four lattice cells behind the face of each sash.
-- Model one leaf in its own plane, then rotate it onto the building.
local function fineJoinery(ctx)
    local q=1/32
    local function sash(name,room,o,yaw,w,h,bays,door)
        ctx.detailRooms[name]=room
        chunk(ctx,"walkways",name,q,{0,0,-2*q},{w,h,7*q},true,function(b)
            TreeSurface.TrackSash(b)
            local function frame(x0,y0,x1,y1,z,d,t,slot)
                b:Box(x0,y0,z,x1,y0+t,z+d,slot)
                b:Box(x0,y1-t,z,x1,y1,z+d,slot)
                b:Box(x0,y0+t,z,x0+t,y1-t,z+d,slot)
                b:Box(x1-t,y0+t,z,x1,y1-t,z+d,slot)
            end
            for i=0,bays-1 do
                local a=w*i/bays
                local e=w*(i+1)/bays
                local foot=door and .625 or .125
                b:Box(a,0,0,e,foot,6*q,door and C.board or C.sill)
                frame(a,foot,e,h,0,6*q,2*q,C.beam)
                frame(a+2*q,foot+2*q,e-2*q,h-2*q,3*q,3*q,q,C.boardLight)
                b:Box(a+3*q,foot+3*q,4*q,e-3*q,h-3*q,5*q,C.paper)
                -- Both sides of the paper have actual bars, including the
                -- square returns in the upper panel of the sliding leaves.
                local strips=max(2,floor((e-a)/.34+.5))
                for j=1,strips-1 do
                    local x=q*floor((a+(e-a)*j/strips)/q)
                    b:Box(x,foot+2*q,2*q,x+q,h-2*q,6*q,C.rail)
                end
                for j=1,floor((h-foot)/.375)-1 do
                    local y=foot+j*.375
                    b:Box(a+2*q,y,2*q,e-2*q,y+q,6*q,C.rail)
                end
                frame(a+4*q,h-.65625,e-4*q,h-4*q,q,2*q,q,C.heartwood)
                if door then
                    b:Box(a+2*q,.25,-q,e-2*q,.4375,q,C.heartwood)
                    b:Box(e-4*q,.9375,-q,e-2*q,1.1875,q,C.inlay)
                end
            end
            if not door then b:Box(0,0,-2*q,w,2*q,7*q,C.sill) end
        end,o,yaw)
        local rot=Quaternion(yaw,Vector3.UP)
        local centre=o+rot*Vector3(w*.5,h*.5,4.5*q)
        local size=(yaw%180==0) and Vector3(w,h,3*q) or Vector3(3*q,h,w)
        ctx.sashBoxes[#ctx.sashBoxes+1]={centre,size}
    end
    local f=GUEST_Y
    for _,side in ipairs({-1,1}) do
        local x=side<0 and -8.5 or 1
        sash("guest_sash_"..side,"guest_rooms",Vector3(x,f+.75,-11.25),0,7.5,3,7)
        sash("guest_side_"..side,"guest_rooms",
            Vector3(side*8.5,f+.75,side<0 and -7 or -10.75),-side*90,3.75,2.5,3)
        -- The two sliding door leaves are parked outside the clear doorway.
        sash("guest_slider_"..side,"guest_rooms",Vector3(side<0 and -2 or 1,f,-11.53125),0,1,2.5,1,true)
    end
    local tea=PORCHES[2]
    local function teaAt(x,y,z) return Vector3(z,tea.y+y,tea.shift-x) end
    for _,x in ipairs({-3.25,2}) do
        sash("tea_back_"..x,"east_tea_house",teaAt(x+1.25,.75,20.75),-90,1.25,2.5,1)
    end
    for _,z in ipairs({15.25,17.75}) do
        sash("tea_side_"..z,"east_tea_house",teaAt(-3.5,.75,z+2),180,2,2.5,2)
    end
    for _,x in ipairs({-2.125,1.25}) do
        sash("tea_slider_"..x,"east_tea_house",teaAt(x,0,14.3125),90,.875,2.5,1,true)
    end

    for _,side in ipairs({-1,1}) do
        local name="guest_daybed_"..side
        ctx.detailRooms[name]="guest_rooms"
        chunk(ctx,"walkways",name,1/16,{-1.375,0,-.9375},{1.375,2,.9375},false,function(b)
            -- Four feet, framed apron, slatted bed, bound mat, head bolster.
            for _,x in ipairs({-1.1875,1.0625}) do for _,z in ipairs({-.75,.625}) do
                b:Box(x,0,z,x+.125,.5,z+.125,C.beam)
            end end
            b:Box(-1.25,.3125,-.8125,1.25,.5,.8125,C.heartwood)
            b:Box(-1.375,.5,-.875,1.375,.5625,.875,C.boardLight)
            b:Box(-1.25,.5625,-.75,1.25,.6875,.75,C.mat)
            for _,z in ipairs({-.6875,.5625}) do b:Box(-1.25,.6875,z,1.25,.75,z+.0625,C.weave) end
            local endX=side<0 and -1.1875 or .8125
            b:Box(endX,.6875,-.625,endX+.375,.875,.625,C.cushion)
            b:Box(endX+.0625,.875,-.5625,endX+.3125,.9375,.5625,C.cushion)
            -- Timber niche and an open screen at the head, outside the aisle.
            local x=side<0 and -1.3125 or 1.1875
            for _,z in ipairs({-.8125,.75}) do b:Box(x,.5,z,x+.125,2,z+.0625,C.beam) end
            for _,y in ipairs({1.0625,1.5,1.9375}) do b:Box(x,y,-.8125,x+.125,y+.0625,.8125,C.rail) end
            for z=-.625,.625,.25 do b:Box(x,1.5,z,x+.0625,2,z+.0625,C.boardLight) end
            -- A recessed cubby built into the head screen, open toward the bed.
            local front=x+(side<0 and .25 or -.1875)
            local back=front+side*.25
            local lo,hi=min(front,back),max(front,back)
            b:Box(lo,1.0625,.1875,hi,1.125,.75,C.boardLight)
            b:Box(lo,1.5,.1875,hi,1.5625,.75,C.heartwood)
            for _,z in ipairs({.1875,.6875}) do b:Box(lo,1.125,z,hi,1.5,z+.0625,C.beam) end
            b:Box(back,1.125,.1875,back-side*.0625,1.5,.75,C.board)
        end,Vector3(side*5.5,f,-8.625))
        name="tea_table_"..side
        ctx.detailRooms[name]="east_tea_house"
        chunk(ctx,"walkways",name,1/16, {-.625,0,-.9375},{.625,1.25,.9375},false,function(b)
            for _,x in ipairs({-.5,.375}) do for _,z in ipairs({-.8125,.6875}) do
                b:Box(x,0,z,x+.125,.75,z+.125,C.beam)
            end end
            b:Box(-.5,.625,-.8125,.5,.75,.8125,C.heartwood)
            b:Box(-.625,.75,-.9375,.625,.875,.9375,C.board)
            b:Box(-.5625,.875,-.875,.5625,.9375,.875,C.boardLight)
            b:Box(-.3125,.9375,-.5625,.3125,1,.625,C.mat)
            for _,z in ipairs({-.3125,.3125}) do
                b:Cylinder(0,z,.125,1,1.125,C.tileEdge)
                b:Cylinder(0,z,.0625,1.125,1.1875,C.sill)
            end
        end,teaAt(side*2.625,0,17.5),90)
    end

    local function moulding(name,x,y,z,capital)
        local half=capital and .875 or .625
        chunk(ctx,"walkways",name,1/16,{-half,0,-.625},{half,capital and .5625 or .375,.625},true,function(b)
            if capital then
                b:Box(-.375,0,-.375,.375,.125,.375,C.heartwood)
                b:Box(-.5625,.125,-.375,.5625,.3125,.375,C.rail)
                b:Box(-.375,.1875,-.5625,.375,.375,.5625,C.beam)
                b:Box(-.8125,.3125,-.3125,.8125,.5,.3125,C.heartwood)
                for _,s in ipairs({-1,1}) do
                    b:Box(s*.8125-.0625,.375,-.1875,s*.8125+.0625,.4375,.1875,C.boardLight)
                end
            else
                b:Box(-.625,0,-.625,.625,.125,.625,C.homeAshlar)
                b:Box(-.5625,.125,-.5625,.5625,.25,.5625,C.homeAshlar)
                b:Box(-.4375,.25,-.4375,.4375,.375,.4375,C.homeAshlar)
            end
            if name:match("^guest_post") then b:Carve(-half,0,.25,half,.625,.625) end
        end,Vector3(x,y,z))
    end
    local function column(name,x,z,base,top)
        moulding(name.."_shoe",x,base,z,false)
        moulding(name.."_capital",x,top,z,true)
    end
    for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do for _,z in ipairs({-16.75,-11.5}) do
        column("gate_"..x.."_"..z,x,z,2.6875,5.875)
    end end
    for _,x in ipairs({-4,0,4,8}) do column("guest_post_"..x,x,-14.75,f,f+2.875) end
    for _,p in ipairs(PORCHES) do
        local rot=Quaternion(180-p.q*90,Vector3.UP)
        for _,x in ipairs({-3.5,3.5}) do for _,z in ipairs({14.75,20.25}) do
            local a=Vector3(0,0,p.shift)+rot*Vector3(x,0,z)
            column(p.name.."_"..x.."_"..z,a.x,a.z,p.y+.1875,p.y+2.875)
        end end
    end
end

-- Hand-scale groups use the same island lattice as the surrounding joinery.
-- Each vignette is clipped against the building before its mesh is finalized.
local function innFurnishings(ctx)
    local q=1/16
    local function prop(name,x,y,z,lo,hi,paint)
        chunk(ctx,"walkways","inn_"..name,q,lo,hi,true,paint,Vector3(x,y,z))
    end
    local function tableFrame(b,x,y,z,w,d,h)
        for _,sx in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
            local a,c=x+sx*(w-.125),z+sz*(d-.125)
            b:Box(a-q,y,c-q,a+q,y+h,c+q,C.beam)
        end end
        b:Box(x-w+q,y+h-.1875,z-d+q,x+w-q,y+h-q,z+d-q,C.heartwood)
        b:Box(x-w,y+h-q,z-d,x+w,y+h,z+d,C.boardLight)
    end
    local function jar(b,x,y,z,r,h,body,lid)
        b:Cylinder(x,z,r*.62,y,y+q,body)
        b:Ellipsoid(x,y+h*.46,z,r,h*.45,r,body)
        b:Cylinder(x,z,r*.53,y+h*.72,y+h-q,body)
        b:Cylinder(x,z,r*.66,y+h-q,y+h,lid)
    end
    local function ledger(b,x,y,z)
        b:Box(x-.25,y,z-.1875,x+.25,y+q,z+.1875,C.heartwood)
        b:Box(x-.25,y+q,z-.1875,x+.25,y+.125,z+.1875,C.sand)
        b:Box(x-.25,y+.125,z-.1875,x+.25,y+.1875,z+.1875,C.weave)
        b:Box(x-.1875,y+.1875,z-.1875,x-.125,y+.25,z+.1875,C.mat)
    end
    local function crate(b,x,y,z)
        b:Box(x,y,z,x+.875,y+.6875,z+.75,C.board)
        for _,a in ipairs({x,x+.75}) do
            b:Box(a,y,z-q,a+.125,y+.75,z+.8125,C.heartwood)
        end
        for i=0,7 do
            b:Box(x+i*.09375,y+.0625+i*.0625,z-q,x+.1875+i*.09375,y+.1875+i*.0625,z,C.rail)
        end
    end
    prop("reception",-3.875,2,-10.5,{-1.125,0,-.625},{1.125,2.625,1.5},function(b)
        tableFrame(b,0,0,0,1.0625,.5,1)
        ledger(b,-.375,1,0)
        b:Box(.125,1,-.25,.375,1.0625,.0625,C.tile)
        b:Box(.25,1.0625,-.125,.3125,1.4375,-.0625,C.rail)
        jar(b,.6875,1,.125,.1875,.3125,C.inlay,C.tile)
        for _,x in ipairs({-1,.875}) do b:Box(x,0,.875,x+.125,2.5,1.375,C.beam) end
        for _,h in ipairs({.5,1.1875,1.875,2.5}) do
            b:Box(-1.0625,h-q,.8125,1.0625,h,1.4375,C.heartwood)
            if h<2.5 then
                jar(b,-.625,h,1.125,.1875,.4375,C.cushion,C.tile)
                jar(b,0,h,1.125,.25,.5,C.furrow,C.weave)
                jar(b,.625,h,1.125,.1875,.375,C.tileEdge,C.inlay)
            end
        end
    end)
    prop("arrival_sign",4.5,2,-15,{-1,0,-.5},{1.25,1.875,.5},function(b)
        for _,x in ipairs({-.875,-.1875}) do
            b:Box(x,0,-.3125,x+.125,q,.375,C.heartwood)
            b:Box(x,0,-q,x+.125,1.75,q,C.beam)
        end
        b:Box(-.9375,.625,-.125,0,1.5625,.125,C.sill)
        b:Box(-1,1.5625,-.1875,.0625,1.6875,.1875,C.rail)
        for _,x in ipairs({-.75,-.5,-.3125}) do
            b:Box(x,.8125,-.1875,x+q,1.375,-.125,C.sand)
        end
        crate(b,.25,0,-.375)
    end)
    -- Level loading pallet sits into the sloping bank beside the pier.
    prop("dock_freight",-17,1.5625,-22,{-1.625,-1.5,-.8125},{1.625,1.625,.75},function(b)
        for _,x in ipairs({-1.375,0,1.375}) do for _,z in ipairs({-.5,.5}) do
            b:Box(x-.125,-1.5,z-.125,x+.125,.125,z+.125,C.beam)
        end end
        b:Box(-1.625,.0625,-.8125,1.625,.1875,.75,C.boardLight)
        crate(b,-1.4375,.1875,-.625)
        crate(b,-1.375,.9375,-.5625)
        for _,y in ipairs({.25,.875}) do b:Cylinder(.0625,-.1875,.4375,y,y+.125,C.tile) end
        b:Ellipsoid(.0625,.625,-.1875,.4375,.4375,.4375,C.board)
        b:Cylinder(.0625,-.1875,.375,.9375,1.0625,C.heartwood)
        for i=0,2 do
            local x=i==2 and 1 or .875+i*.25
            local y=i==2 and .6875 or .4375
            local z=i==1 and .3125 or -.25
            b:Ellipsoid(x,y,z,.4375,.25,.3125,C.sand)
            b:Cylinder(x+.1875,z,.09375,y+.1875,y+.3125,C.weave)
        end
    end)
    prop("tea_service",17.5,26,-8.125,{-.53125,0,-.3125},{.5625,.4375,.3125},function(b)
        jar(b,-.0625,0,0,.1875,.3125,C.cushion,C.tileEdge)
        b:Box(-.3125,.1875,-q,-.1875,.25,q,C.cushion)
        b:Box(.0625,.125,-q,.25,.1875,q,C.cushion)
        b:Box(.1875,.1875,-q,.25,.3125,q,C.cushion)
        b:Box(.0625,.25,-q,.25,.3125,q,C.cushion)
        b:Cylinder(.375,0,.1875,0,q,C.tileEdge)
        b:Ellipsoid(.375,.09375,0,.125,q,.125,C.sand)
    end)
    prop("study_desk",2.25,25,18.375,{-.625,0,-1.125},{.625,1.625,1.125},function(b)
        tableFrame(b,0,0,0,.5,1,.875)
        ledger(b,0,.875,-.5)
        b:Box(-.25,.875,.125,0,.9375,.5,C.tile)
        for i=0,3 do
            local z=.5625+i*.125
            b:Box(.1875,.875,z,.4375,1.375,z+q,i%2==0 and C.mat or C.sill)
        end
    end)
    prop("washstand",7.25,14,-8.5,{-.5,0,-.5},{.5,1.125,.5},function(b)
        tableFrame(b,0,0,0,.4375,.4375,.8125)
        b:Cylinder(0,0,.25,.8125,.875,C.inlay)
        b:Cylinder(0,0,.375,.875,1.0625,C.inlay)
        b:Cylinder(0,0,.3125,.9375,1.0625,false)
    end)
    prop("balcony_bench",8.125,14,-13,{-.4375,0,-1.375},{.4375,.875,1.375},function(b)
        tableFrame(b,0,0,0,.375,1.3125,.5)
        for _,z in ipairs({-.75,.375}) do b:Box(-.3125,.5,z,.3125,.625,z+.625,C.cushion) end
    end)
    prop("terrace_pine",5.5,14.5,-15.5,{-.75,0,-.5625},{.75,1.6875,.5625},function(b)
        b:Box(-.4375,0,-.3125,.4375,.125,.3125,C.homeAshlar)
        b:Box(-.5,.125,-.375,.5,.4375,.375,C.tile)
        b:Box(-.5625,.375,-.4375,.5625,.5,.4375,C.tileEdge)
        b:Box(-.4375,.5,-.3125,.4375,.5625,.3125,C.bedMoss)
        for i=0,6 do
            local x=i<4 and -.1875+i*q or (6-i)*q
            b:Box(x,.5625+i*.125,-q,x+.1875,.75+i*.125,q,C.bark)
        end
        b:Ellipsoid(-.25,.9375,0,.4375,.1875,.3125,C.leafDeep)
        b:Ellipsoid(.3125,1.1875,0,.375,.1875,.25,C.fern)
        b:Ellipsoid(0,1.5,0,.375,.1875,.25,C.leafFern)
    end)
    for _,x in ipairs({-2.75,2.75}) do
        prop("bell_"..x,x,6.75,-16.75,{-.1875,-.875,-.1875},{.1875,0,.1875},function(b)
            b:Box(0,-.25,0,q,0,q,C.sill)
            b:Cylinder(0,0,.125,-.375,-.25,C.inlay)
            b:Cylinder(0,0,.1875,-.4375,-.375,C.inlay)
            b:Box(0,-.6875,0,q,-.4375,q,C.inlay)
            b:Box(-q,-.875,0,q,-.6875,q,C.mat)
        end)
    end
end

-- The eaves follow the original hipped roof's cubic corner rise. Each strip
-- has its own shallow allocation; even the gate fascia is split at midspan.
local function roofTrim(ctx,name,centre,yaw,rx,rz,rise,showRidge)
    local q=1/16
    local rot=Quaternion(yaw,Vector3.UP)
    for edge=0,3 do
        local edgeYaw=edge*90
        local width=edge%2==0 and rx or rz
        local depth=edge%2==0 and rz or rx
        local face=Quaternion(edgeYaw,Vector3.UP)
        local o=centre+rot*(face*Vector3(0,0,depth))
        local reach=width+.5625
        local splits=reach>8 and 2 or 1
        for part=1,splits do
            local lo=-reach+(part-1)*2*reach/splits
            local hi=-reach+part*2*reach/splits
            chunk(ctx,"walkways",name.."_eave_"..edge.."_"..part,q,{lo,-.25,-.375},{hi,2.375,.8125},true,function(b)
                columns(b,function(x,z,i,k)
                    local tip=max(0,abs(x)-width)
                    local u=min(1,abs(x)/width)
                    local lift=1.05*u^3+tip*(1+tip)
                    local sweep=max(0,u-.72)^2*2.8+tip*.65
                    local dz=z-sweep
                    if dz<-.3125 or dz>.375 then return end
                    local rib=abs((x+.1875)%.375-.1875)
                    if dz<.125 then
                        span(b,i,k,lift-.1875,lift+.0625,tip>.01 and C.rail or C.beam)
                        span(b,i,k,lift+.0625,lift+.25,C.tile)
                    end
                    -- Curved tile caps project past the continuous drip edge.
                    if rib<.15625 and dz>=-.25 and dz<.3125 then
                        local arch=sqrt(max(0,.15625^2-rib^2))
                        span(b,i,k,lift+.1875+arch-.0625,lift+.1875+arch,C.tileEdge)
                        if dz>.1875 and rib>.09375 then span(b,i,k,lift+.125,lift+.25,C.tileEdge) end
                    end
                    if tip>.375 and dz>-.0625 and dz<.1875 then
                        span(b,i,k,lift+.25,lift+.4375,C.tileEdge)
                    end
                end)
            end,o,(yaw+edgeYaw)%360)
        end
    end
    if showRidge then
        -- The hip lines meet near the centre of these nearly square roofs.
        local length=max(.875,rx-rz+.625)
        chunk(ctx,"walkways",name.."_ridge",q,{-length,rise-.1875,-.3125},{length,rise+1.125,.3125},true,function(b)
            columns(b,function(x,z,i,k)
                local endLift=max(0,abs(x)-length+.5625)^2*1.8
                local cap=sqrt(max(0,.3125^2-z*z))
                local collar=floor((x+length)*16)%6==0
                span(b,i,k,rise-.1875,rise+.375+endLift,C.tile)
                span(b,i,k,rise+.375+endLift,rise+.375+endLift+cap+(collar and q or 0),
                    collar and C.tileEdge or C.tile)
            end)
        end,centre,yaw)
    end
end

local function arrivalCarpentry(ctx)
    local q=1/16
    roofTrim(ctx,"gate",Vector3(0,7.25,-14),0,7.75,4.5,2.25,true)
    chunk(ctx,"walkways","gate_tablet",q,{-2.625,5.375,-18},{2.625,7,-17.25},true,function(b)
        b:Box(-2.5625,5.4375,-17.75,2.5625,6.6875,-17.5,C.furrow)
        for _,h in ipairs({5.4375,6.625}) do
            b:Box(-2.5625,h,-17.8125,2.5625,h+q,-17.6875,C.rail)
        end
        for _,x in ipairs({-2.5625,2.5}) do b:Box(x,5.5,-17.8125,x+q,6.625,-17.6875,C.rail) end
        for _,x in ipairs({-1.875,1.875}) do
            b:Box(x-q,6.6875,-17.6875,x+q,6.9375,-17.5625,C.beam)
            b:Box(x-.125,6.875,-17.6875,x+.125,7,-17.25,C.beam)
        end
        -- Raised lettering, read left to right from the southern bridge.
        local glyphs={
            {0,0x0618,0x0418,0x3f80,0x24be,0x24b0,0x2498,0x3f98,0x24bc,0x24be,0x3f9a,0x2498,0x0418,0x0418,0x0418,0},
            {0,0x0080,0x0080,0x0080,0x3ffe,0x01c0,0x03e0,0x02b0,0x06b0,0x0c98,0x188c,0x388e,0x0086,0x0080,0x0080,0},
            {0x0180,0x3ffe,0x3006,0x3066,0x07f0,0x0638,0x03e8,0x03e0,0x3e3c,0x0ffc,0x0c10,0x0c10,0x0ff8,0x0c18,0,0},
            {0,0x0318,0x0b08,0x0b08,0x3f3e,0x0fc8,0x231c,0x3e3c,0x07fc,0x1a4e,0x0e0a,0x0e08,0x2f18,0x39d8,0x3000,0},
        }
        for g,rows in ipairs(glyphs) do for row,mask in ipairs(rows) do for col=0,15 do
            if mask & (1<<col)~=0 then
                local x=-2.1875+(g-1)*1.125+col*q
                local y=6.5625-row*q
                b:Box(x,y,-17.8125,x+q,y+q,-17.75,C.inlay)
            end
        end end end
    end)
    for _,z in ipairs({-16.75,-11.5}) do for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do
        chunk(ctx,"walkways","gate_stone_toe_"..x.."_"..z,q,{-.75,0,-.75},{.75,.25,.75},true,function(b)
            columns(b,function(u,v,i,k)
                if abs(u)+abs(v)<1.3125 then
                    span(b,i,k,0,.125,C.homeAshlar)
                    if max(abs(u),abs(v))<.6875 then span(b,i,k,.125,.25,C.homeAshlar) end
                end
            end)
        end,Vector3(x,2.4375,z))
    end end
    for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do
        chunk(ctx,"walkways","gate_eave_bracket_"..x,q,{-.75,0,-1.375},{.75,.8125,.125},true,function(b)
            for j=0,3 do
                local y=j*.1875
                local tip=-.3125-j*.3125
                b:Box(-.1875,y,tip,.1875,y+.1875,.125,C.beam)
                b:Box(-.375-j*.125,y,tip,.375+j*.125,y+.125,tip+.25,C.rail)
                b:Box(-q,y,tip-q,q,y+.125,tip,C.heartwood)
            end
        end,Vector3(x,6.3125,-17))
    end
    for _,side in ipairs({-1,1}) do
        chunk(ctx,"perch","stream_balustrade_"..side,q,{-.3125,0,0},{.3125,1.875,5.375},true,function(b)
            b:Box(-q,.25,.0625,q,.375,5,C.heartwood)
            b:Box(-q,.8125,.0625,q,.9375,5,C.rail)
            for i=0,18 do
                local z=.1875+i*.25
                b:Box(-q,.3125,z,q,.875,z+q,C.beam)
                local h=i%2==0 and .4375 or .625
                b:Box(-q,h,z,q,h+q,z+.3125,C.boardLight)
            end
            for i=0,2 do
                local z=i*2+.125
                b:Box(-.1875,.8125,z-.1875,.1875,.9375,z+.1875,C.rail)
                for tier=0,2 do
                    local r=.25-tier*q
                    b:Cylinder(0,z,r,1.5+tier*q,1.5625+tier*q,C.beam)
                end
                b:Box(-.1875,1.1875,z-q,.1875,1.3125,z+q,C.heartwood)
            end
        end,Vector3(side*2.375,2,-37))
    end
end

local function porchTrim(ctx)
    for _,p in ipairs(PORCHES) do
        local yaw=(180-p.q*90)%360
        local centre=Vector3(0,p.y,p.shift)
        local rot=Quaternion(yaw,Vector3.UP)
        local function trim(tier,height,rx,rz,rise,top)
            roofTrim(ctx,p.name.."_"..tier,centre+rot*Vector3(0,height,17.5),yaw,rx,rz,rise,top)
        end
        if p.q==3 then
            trim("lower",4,5.75,5.25,1.75,false)
            trim("middle",6.75,4.5,4,2,false)
            trim("tower",10.5,3.5,3.25,2.25,true)
        else
            trim("roof",4,5,4.5,2.5,true)
        end
        -- The outer rim projects beyond the branch saddle. Pegged knees sit
        -- between the three existing beam brackets on this face.
        for _,lateral in ipairs({-1.25,1.25}) do
            local o=centre+rot*Vector3(lateral,-.5,21.625)
            chunk(ctx,"walkways",p.name.."_balcony_knee_"..lateral,1/16,
                {-1.375,-1.5625,-.3125},{.375,0,.3125},true,function(b)
                    b:Shape(-1.375,-1.5625,-.3125,.375,0,.3125,function(x,y,w)
                        local edge=max(0,x-.1875)+max(0,abs(w)-.125)
                        local pin=abs(x+.1875)<.125 and abs(y+.25)<.125
                        if pin and abs(w)<.25 then
                            if abs(w)<.1875 then return C.boardLight end
                            return
                        end
                        if y>=-.375 and y< -edge and abs(w)<.25 then return C.rail end
                        if x<=0 and abs(y-x+.25)<.1875 and abs(w)<.1875 then return C.beam end
                    end)
                end,o,(yaw-90)%360)
        end
    end
end

local function medallion(x,z,radius)
    local r=sqrt(x*x+z*z)
    if r>radius then return end
    local a=sector(x,z)
    if abs(r-radius+.6)<.16 or abs(r-radius*.47)<.14 or r<.5 then return C.inlay end
    if r>radius*.54 and r<radius*.76 and abs(sin(a*4+(r/radius-.55)*5))<.16 then return C.inlay end
    return C.paving
end

local function gateStep(z)
    return min(2,max(0,floor(abs(z+26)/.75)*.25))
end

-- Each board spans the walking width. Keep its tread sampler with the collider:
-- several different landings lie above exactly the same patch of meadow.
local function exteriorRamps(ctx)
    local strips={}
    local function place(ax,az,ay,bx,bz,by,width,tread,lift)
        local dx,dz=bx-ax,bz-az
        local run=sqrt(dx*dx+dz*dz)
        local v=StairRamp.Create(ctx.world,ctx.origin+Vector3(ax,ay,az),
            ctx.origin+Vector3(bx,by,bz),width,.25,lift or .025)
        trackVolume(ctx,v)
        ctx.stairRamps[#ctx.stairRamps+1]=v
        strips[#strips+1]={x=ax,z=az,dx=dx/run,dz=dz/run,run=run,w=width,
            low=min(ay,by)-.55,high=max(ay,by)+.55,tread=tread}
    end
    for _,p in ipairs(walks) do
        if p.steps>0 then
            local start=(p.run-p.steps*p.tread)*.5
            -- Ascending steps rise at the leading edge. On descending runs
            -- the highest edge of a tread is at its far end.
            if p.b>p.a then start=start-p.tread end
            local stop=start+p.steps*p.tread
            -- Bury both end faces in the level decks. The extended low end
            -- clears the snapped tread noses without a vertical collision lip.
            local lead=.07*p.tread/.25
            local y0,y1=p.a,p.b
            if p.b>p.a then start=start-lead;y1=y1+.07
            else stop=stop+lead;y0=y0+.07 end
            place(p.x+p.dx*start,p.z+p.dz*start,y0,p.x+p.dx*stop,p.z+p.dz*stop,y1,2,
                function(x,z)
                    if p.steps>=12 then return pathHeight(p,x,z)+.018 end
                    return pathHeight(p,(floor(x*4)+.5)/4,(floor(z*4)+.5)/4)
                end,.012)
        end
    end
    local function gate(_,z) return gateStep((floor(z*4)+.5)/4) end
    place(0,-26,0,0,-32,2,3.25,gate)
    place(0,-26,0,0,-20,2,3.25,gate)
    place(0,-7.5,TEA_ENTRY,0,-19.5,TEA_ENTRY+6,2.5,function(_,z) return bridgeHeight(z) end)
    for _,p in ipairs(PORCHES) do
        local function localXZ(depth,offset)
            if p.q==3 then return -depth,offset end
            if p.q==1 then return depth,offset end
            return 0,depth
        end
        local function tread(x,z)
            local _,depth=axial(p.q,x,z)
            return select(2,approach(p,(floor(depth*4)+.5)/4))
        end
        local count=(p.y-p.door)*4
        local run=6.5*count/(count+1)
        for k=0,7 do
            local a,b=k/8,(k+1)/8
            local d0,d1=7.25+run*a,7.25+run*b
            local side,_,width=approach(p,(d0+d1)*.5)
            local x,z=localXZ(d0,side)
            local xx,zz=localXZ(d1,side)
            place(x,z,p.door+(p.y-p.door)*a,xx,zz,p.door+(p.y-p.door)*b,width,tread,.075)
        end
    end
    -- Tangent segments keep the plane horizontal across each radial tread.
    -- A small angular overlap closes the wedge on the outside of each bend.
    local function arc(start,t0,t1,count,radius,height,tread)
        for k=0,count-1 do
            local a=t0+(t1-t0)*k/count
            local b=t0+(t1-t0)*(k+1)/count
            local mid=(a+b)*.5
            local angle=start+mid*pi/2
            local r=radius(mid)
            local half=(r+2.25)*math.tan((b-a)*pi/4)
            local x,z=r*sin(angle),-r*cos(angle)
            local dx,dz=half*cos(angle),half*sin(angle)
            local ext=(half/r)/ (pi/2)
            place(x-dx,z-dz,height(mid-ext),x+dx,z+dz,height(mid+ext),2.25,tread,.07)
        end
    end
    local function summitTread(x,z)
        local t=math.atan(x,-z)/(pi/2)
        return ARENA_Y-6+.25*min(24,floor(clamp((t-.18)/.60)*25))+.018
    end
    arc(0,.18,.18+.60*24/25,16,summitRadius,function(t)
        return ARENA_Y-6+6*clamp((t-.18)/(.60*24/25))
    end,summitTread)
    local function galleryTread(x,z) return galleryHeight(x,z,1+math.atan(x,-z)/(pi/2)) end
    -- Centre and edges of this crescent meet two transverse flights. Split
    -- the width into lanes so each ramp follows that lane's landing height.
    for band=-1,1 do
        local radius=10.75+1.5*band
        for k=0,19 do
            local function point(t)
                local angle=(t-1)*pi/2
                local x,z=radius*sin(angle),-radius*cos(angle)
                return x,z,galleryHeight(x,z,t)
            end
            local x,z,h=point(k/20)
            local xx,zz,h1=point((k+1)/20)
            place(x,z,h,xx,zz,h1,.78,galleryTread,.14)
        end
    end
    return function(x,z,y)
        local best,gap
        for _,s in ipairs(strips) do
            if y>=s.low and y<=s.high then
                local dx,dz=x-s.x,z-s.z
                local t=dx*s.dx+dz*s.dz
                if t>=-.001 and t<=s.run+.001 and abs(dx*s.dz-dz*s.dx)<=s.w then
                    local h=s.tread(x,z)
                    if h and abs(y-h)<(gap or .55) then best,gap=h,abs(y-h) end
                end
            end
        end
        return best
    end
end

local function landing(ctx)
    chunk(ctx,"perch","carved_dais",.25,{-PERCH_RADIUS,-1,PERCH_Z-PERCH_RADIUS},{PERCH_RADIUS,PERCH_Y,PERCH_Z+PERCH_RADIUS},false,function(b)
        columns(b,function(x,z,i,k)
            local dz=z-PERCH_Z
            local r=sqrt(x*x+dz*dz)
            local m=medallion(x,dz,PERCH_RADIUS)
            if not m then return end
            span(b,i,k,min(surface(floor(x*2)*.5+.25,floor(z*2)*.5+.25),1),1.25,C.grout)
            span(b,i,k,1.25,1.75,(r>5 and floor(sector(x,dz)*18/pi)%3==0) and C.inlay or C.paver)
            span(b,i,k,1.75,PERCH_Y,m)
        end)
    end)
    chunk(ctx,"walkways","high_bridge",.25,{-2.5,TEA_ENTRY-1,-23},{2.5,ARENA_Y-4,-5.75},false,function(b)
        columns(b,function(x,z,i,k)
            local h=bridgeHeight(z)
            span(b,i,k,h-.75,h-.25,C.beam)
            span(b,i,k,h-.25,h,C.boardLight)
            if abs(x)>2 and z< -14 and z> -18 then
                span(b,i,k,h+1,h+1.25,C.rail)
                if (z+18)%2<.5 then span(b,i,k,h,h+1.5,C.beam) end
            end
        end)
    end)
    chunk(ctx,"walkways","crown_arena",.25,{-8,ARENA_Y-2,-8},{14,ARENA_Y,8},false,function(b)
        columns(b,function(x,z,i,k)
            local m=medallion(x,z,8)
            if m then
                local r=sqrt(x*x+z*z)
                span(b,i,k,ARENA_Y-2+floor(r/3)*.25,ARENA_Y-.5,C.heartwood)
                span(b,i,k,ARENA_Y-.5,ARENA_Y-.25,C.paver)
                span(b,i,k,ARENA_Y-.25,ARENA_Y,m)
            elseif x>0 and abs(z)<1.75 then
                span(b,i,k,ARENA_Y-.5,ARENA_Y,C.boardLight)
            end
        end)
    end)
    chunk(ctx,"perch","stream_bridge",.25,{-2.75,0,PERCH_Z+4},{2.75,3.5,-32},false,function(b)
        b:Box(-2.5,1.5,PERCH_Z+4,2.5,1.75,-32,C.heartwood)
        b:Box(-2.5,1.75,PERCH_Z+4,2.5,2,-32,C.paving)
        for _,x in ipairs({-2.5,2.25}) do
            b:Box(x,1.25,PERCH_Z+4,x+.25,1.5,-32,C.beam)
            b:Box(x,3,PERCH_Z+5,x+.25,3.25,-32,C.rail)
            for z=-37,-32,2 do b:Box(x,1.75,z,x+.25,3.5,z+.25,C.beam) end
        end
    end)
    chunk(ctx,"base","moss_gate_steps",.25,{-3.25,-1,-32},{3.25,2,-5.75},false,function(b)
        columns(b,function(x,z,i,k)
            local y=gateStep(z)
            local stone=C.paving
            if abs(x)>2.25 and Noise.Value2(x*.4,z*.6,52)>.47 then stone=C.moss end
            span(b,i,k,-.75,y,stone)
        end)
    end)
end

-- Cubic centreline and radii in metres. Side shoots start on their parent's
-- actual curve; their tip positions also place the corresponding foliage.
local function at(curve,t)
    local u=1-t
    local p={}
    for axis=1,3 do
        p[axis]=u^3*curve[1][axis]+3*u*u*t*curve[2][axis]+3*u*t*t*curve[3][axis]+t^3*curve[4][axis]
    end
    return p
end
local function addShoot(branch,t,b,c,d,r0,r1)
    local curve={at(branch.spine,t),b,c,d,r0,r1}
    branch.wood[#branch.wood+1]=curve
    return curve
end

joinery=function(x,y,z)
    if exteriorClear(x,y,z) then return true end
    if x*x+z*z<6.35^2 then return true end
    if x*x+z*z<8.6^2 and y>=ARENA_Y-.5 and y<ARENA_Y+5.5 then return true end
    local t=(math.atan(x,-z)+pi/2)/(pi/2)
    local radius=sqrt(x*x+z*z)
    if t>=-.115 and t<=1.115 and abs(radius-10.75)<2.65 then
        local h=galleryHeight(x,z,t)
        if y>=h-.55 and y<h+3.4 then return true end
    end
    local angle=math.atan(x,-z)/(pi/2)
    if angle>=-.115 and angle<=1.115 then
        local u=clamp(angle)
        local centre=11.75+10.25*(1-u*u*(3-2*u))
        if abs(radius-centre)<2.7 then
            local h=ARENA_Y-6+.25*min(24,floor(clamp((angle-.18)/.60)*25))
            if y>=h-.55 and y<h+3.4 then return true end
        end
    end
    if abs(x)<2.8 and z<0 and z>-24 then
        local h=bridgeHeight(z)
        if y>=h-.55 and y<h+3.5 then return true end
    end

    for _,p in ipairs(PORCHES) do
        local side,depth=axial(p.q,x,z)
        local lateral=p.q==2 and side or z
        if depth>5.75 and depth<22.5 then
            local shift,h,halfWidth=approach(p,depth)
            if abs(lateral-shift)<halfWidth+.4 and y>=h-.55 and y<h+3.5 then return true end
            if depth>=13.5 and abs(lateral-p.shift)<4.6 and y>=p.y-.125 and y<p.y+6.75 then return true end
        end
    end
    return false
end

-- Voxelize a 3D sweep in short overlapping capsules. An angular flute twists
-- down the grain and a local burl swells one flank midway along each member.
local function grow(b,curve)
    local a=curve[1]
    local path=0
    for n=1,3 do
        local u,v=curve[n],curve[n+1]
        path=path+sqrt((v[1]-u[1])^2+(v[2]-u[2])^2+(v[3]-u[3])^2)
    end
    local steps=max(1,ceil(path/1.25))
    for n=1,steps do
        local e=at(curve,n/steps)
        local dx,dy,dz=e[1]-a[1],e[2]-a[2],e[3]-a[3]
        local len2=dx*dx+dy*dy+dz*dz
        local flat=max(.01,sqrt(dx*dx+dz*dz))
        local pad=max(curve[5],curve[6])+.5
        b:Shape(min(a[1],e[1])-pad,min(a[2],e[2])-pad,min(a[3],e[3])-pad,
            max(a[1],e[1])+pad,max(a[2],e[2])+pad,max(a[3],e[3])+pad,function(x,y,z)
                local u,v,w=x-a[1],y-a[2],z-a[3]
                local h=clamp((u*dx+v*dy+w*dz)/max(.0001,len2))
                u,v,w=u-h*dx,v-h*dy,w-h*dz
                local t=(n-1+h)/steps
                local angle=math.atan(v,(-u*dz+w*dx)/flat)
                local grain=sin(8*angle+4*t+sin(3*angle-5*t))
                local bulge=.31*max(0,1-abs(t-.46)*7)*max(0,cos(angle-.8))^2
                local radius=curve[5]+(curve[6]-curve[5])*t+.075*grain+bulge
                if u*u+v*v+w*w<=radius*radius and not joinery(x,y,z) then
                    local crossgrain=((x-curve[1][1])*(curve[4][3]-curve[1][3])-
                        (z-curve[1][3])*(curve[4][1]-curve[1][1]))/max(1,path)
                    local stripe=sin(2.45*crossgrain+.40*y+.75*sin(.22*y+x*.1))
                    return stripe>.54 and C.ridge or stripe<-.80 and C.furrow or C.bark
                end
            end)
        a=e
    end
end

local function scaffold()
    local branches,clouds={},{}
    local function main(name,group,a,b,c,d,r0,r1,lantern)
        local spine={a,b,c,d,r0,r1}
        local branch={name=name,group=group,spine=spine,wood={spine},lantern=lantern}
        branches[#branches+1]=branch
        return branch
    end
    local function leafy(branch,t,b,c,tip,rx,ry,rz,warm)
        addShoot(branch,t,b,c,tip,1.6,.85)
        -- The shoot enters through the lower skin of its own fan. Smaller
        -- lobes overlap the shoulder instead of repeating one level ellipsoid.
        local summit=ry>12
        local cy=summit and 47.5 or tip[2]+ry*.52
        local seed=#clouds+11
        clouds[#clouds+1]={tip[1],cy,tip[3],rx,ry,rz,warm}
        for bud=1,9 do
            local a=seed+bud*TAU/9
            local w=.28+.17*Noise.Hash2(seed,bud)
            local lift=summit and (-.07+.22*sin(a*2+seed)) or .25+.42*sin(a*2+seed)
            clouds[#clouds+1]={tip[1]+.78*rx*cos(a),cy+ry*lift,
                tip[3]+.78*rz*sin(a),rx*w,ry*(w+.14),rz*w,warm and bud%6~=0}
        end
    end
    local sw=main("southwest_bough","trunk",{-5.5,22.5,-2.75},{-8,23,-5.5},
        {-14.5,27.5,-12.75},{-19.25,33.5,-13.75},2.4,1.85,.45)
    local se=main("southeast_bough","trunk",{5.75,22.75,-6},{10,23,-11},
        {17,29,-11.5},{22.75,32.5,-13.75},2.3,1.8,.93)
    local nw=main("northwest_bough","trunk",{-5,24.5,3.75},{-8,25.25,7.75},
        {-12.25,32,13.5},{-18,37.25,15},2.4,1.8,.76)
    local ne=main("northeast_bough","trunk",{5,25.5,4.75},{8,25.75,9.5},
        {13.5,33.5,11},{18,37.75,15.5},2.3,1.8,.67)
    local south=main("south_bough","trunk",{-3,25,-6.75},{-4.75,25.5,-12},
        {-7.5,30,-18},{-6.75,36.25,-23.75},2.25,2.15,.72)

    -- Split each southern limb into two continuous timber saddles. Each
    -- saddle passes through the inner and outer column foot on its side.
    for i,p in ipairs(PORCHES) do
        for _,side in ipairs({-1,1}) do
            local branch=i==1 and sw or i==2 and se or side==-1 and nw or ne
            local sx=p.q==3 and -1 or 1
            local function seat(depth,y,lateral)
                if p.q==2 then return {lateral,y,depth} end
                return {sx*depth,y,p.shift+lateral}
            end
            local fork=seat(14.75,p.y-1.65,side*3.5)
            addShoot(branch,i==3 and .29 or .33,seat(10,p.y-3.8,side*.8),
                seat(12.25,p.y-2.3,side*3.1),fork,1.95,1.65)
            branch.wood[#branch.wood+1]={fork,seat(16.5,p.y-1.8,side*3.85),
                seat(18.25,p.y-1.9,side*4),seat(20.75,p.y-1.6,side*3.5),1.65,1.55}
        end
    end
    -- A living ridge underneath each winding access stair. Its top follows
    -- the stepped deck where the stair crosses the fork.
    for i,p in ipairs(PORCHES) do
        local parent=i==1 and sw or i==2 and se or nw
        local function point(depth)
            local shift,h=approach(p,depth)
            if p.q==2 then return {0,h-1.4,depth} end
            return {p.q==3 and -depth or depth,h-1.4,shift}
        end
        local ridge={point(6),point(9),point(12),point(14.75),1.5,1.5}
        parent.wood[#parent.wood+1]=ridge
    end

    -- A separate living tip enters every wing, including the low, green drip line.
    leafy(sw,.86,{-27,34,-11},{-34,35,-7},{-39,35.5,-8},11.5,4.1,10,false)
    leafy(sw,1,{-23,36,-18},{-26,40,-19},{-27,38.75,-20},12,7.1,10,true)
    leafy(sw,.90,{-16,34,-10},{-16,35,-6},{-18,36,-4},7,4.7,6,true)
    leafy(se,1,{26,32,-14},{33,36,-9},{39,37,-7},12,4.5,10,false)
    leafy(se,.92,{22,34,-14},{26,39,-18},{25,38.25,-19},12,7.4,11,true)
    leafy(nw,.82,{-22,35,17},{-31,38,15},{-37.5,36.5,14},11,4.2,11,false)
    leafy(nw,1,{-20,38,21},{-23,39,22},{-22,39.5,21},13,6.9,11,true)
    leafy(nw,.86,{-16,36,23},{-9,36,30},{-7,36,32.5},12,4.7,11,false)
    leafy(ne,.84,{25,36,16},{33,39,18},{38,37.5,17},11,4.5,11,false)
    leafy(ne,1,{20,39,20},{23,40,22},{24,39.25,20},12,7.0,12,true)
    leafy(ne,.9,{17,38,22},{12,36,29},{10,35.5,32.5},10,4,10,false)
    leafy(south,1,{-8,38,-26},{-12,36,-30},{-13,34.5,-32},12,4.3,10,false)
    leafy(south,1,{-2,38,-26},{6,37,-29},{10,36.5,-32.5},10.5,4.1,10,false)
    -- Rounded central summit and two shoulders, above the fighting floor.
    leafy(ne,.71,{10,40,13},{3,44,8},{0,46,3},15.75,14,13.5,true)
    leafy(nw,.79,{-10,40,14},{-7,43,10},{-9,44,8},10,6.6,9,true)
    leafy(ne,.94,{15,46,13},{12,48,-2},{7,44,-4},9,6.9,9,true)
    return branches,clouds
end
local function forkVines(ctx,branch,wood)
    local a=at(branch.spine,.54)
    local strands={}
    local lo,hi=100,-100
    for i=-1,1 do
        local x=floor(a[1]*2)*.5+i*.625
        local z=floor(a[3]*2)*.5+i*.3125
        local h=woodFace(wood,x+.03125,z+.03125,true)
        if h then
            strands[#strands+1]={x,z,h,22+(i+1)*8}
            lo=min(lo,h-2.625);hi=max(hi,h)
        end
    end
    if #strands==0 then return end
    local q=1/16
    chunk(ctx,"trunk","fork_vines_"..branch.name.."_ivy",q,{a[1]-1.5,lo,a[3]-1.25},
        {a[1]+1.375,hi,a[3]+1.25},true,function(b)
        for _,strand in ipairs(strands) do
            local x,z,h,len=table.unpack(strand)
            for i=1,len do
                local y=h-i*q
                local bend=i%5==0 and (i%20<10 and q or -q) or 0
                b:Box(min(x,x+bend),y,z,max(x,x+bend)+q,y+q,z+q,C.fern)
                x=x+bend
                if i%6==2 then
                    local side=i%12==2 and -1 or 1
                    b:Box(x+side*q,y,z,x+side*q+q,y+2*q,z+q,C.moss)
                    b:Box(x+side*2*q,y-q,z,x+side*2*q+q,y+q,z+q,C.fern)
                end
            end
        end
    end)
end

local function boughs(ctx)
    local branches,clouds=scaffold()
    -- 每个 leafy() 的主叶团（每 10 个里的第 1 个）：夜间叶冠用它们的椭球算「叶簇法线」，
    -- 整团共用一个明暗过渡，而不是每个方块各算各的。
    ctx.lobes={}
    for i=1,#clouds,10 do ctx.lobes[#ctx.lobes+1]=clouds[i] end
    -- 主叶团（每 6 个里的第 1 个）底面中心：吊挂小灯笼的挂点
    for i=1,#clouds,6 do
        local p=clouds[i]
        local bottom=max(29.5,p[2]-p[5])
        if p[1]*p[1]+p[3]*p[3]>14^2 then ctx.canopyHooks[#ctx.canopyHooks+1]=Vector3(p[1],bottom+.35,p[3]) end
    end
    for _,branch in ipairs(branches) do
        local lo,hi={100,100,100},{-100,-100,-100}
        for _,curve in ipairs(branch.wood) do
            local pad=max(curve[5],curve[6])+.55
            for n=1,4 do for axis=1,3 do
                lo[axis]=min(lo[axis],curve[n][axis]-pad)
                hi[axis]=max(hi[axis],curve[n][axis]+pad)
            end end
        end
        chunk(ctx,branch.group,branch.name,.5,lo,hi,false,function(b)
            for _,curve in ipairs(branch.wood) do grow(b,curve) end
            -- Recess a warm timber into the underside of each living socket.
            local socket=at(branch.spine,.36)
            for dx=-1.5,1.5,.5 do for dz=-.5,.5,.5 do
                local i=floor((socket[1]+dx-b.lmin[1])/b.s)
                local k=floor((socket[3]+dz-b.lmin[3])/b.s)
                if i>=0 and i<b.nx and k>=0 and k<b.nz then
                    for j=0,b.ny-1 do
                        if b.grid:IsSolid(i,j,k) then b:Set(i,j,k,C.litTimber);break end
                    end
                end
            end end
        end)
        forkVines(ctx,branch,ctx.pending[#ctx.pending].brush)
        local hook=at(branch.spine,branch.lantern)
        local x,y,z=hook[1],hook[2],hook[3]
        -- 琥珀灯笼体中心（六圈灯环 y-5.75..y-3.59），夜灯在这里补点光
        ctx.amber[#ctx.amber+1]=Vector3(x,y-4.67,z)
        chunk(ctx,"canopy","amber_"..branch.name,.25,{x-1.5,y-6,z-1.5},{x+1.5,y,z+1.5},true,function(b)
            b:Cylinder(x,z,.50,y-2,y-.75,C.litTimber)
            b:Box(x-.14,y-3.5,z-.14,x+.14,y,z+.14,C.beam)
            b:Cylinder(x,z,1.1,y-3.75,y-3.5,C.tile)
            for ring=0,5 do
                local r=.30+.15*ring
                b:Cylinder(x,z,r,y-5.75+ring*.36,y-5.39+ring*.36,ring%2==0 and C.honey or C.gold)
            end
        end)
    end
    return clouds
end

-- Union of overlapping ellipsoids, sampled at 0.5 m. Subtract the union
-- of their inset interiors too, so buried lobes do not leave internal sheets.
local function crown(ctx,clouds)
    local tile=18
    for ix=-3,2 do for iz=-3,2 do
        local x0,z0=ix*tile,iz*tile
        local near={}
        for _,p in ipairs(clouds) do
            if p[1]+p[4]+2>x0 and p[1]-p[4]-2<x0+tile and
               p[3]+p[6]+2>z0 and p[3]-p[6]-2<z0+tile then near[#near+1]=p end
        end
        if #near>0 then
            chunk(ctx,"canopy","leaf_cloud_"..ix.."_"..iz,.5,{x0,29,z0},{x0+tile,63,z0+tile},true,function(b)
                columns(b,function(x,z,i,k)
                    local detail=Noise.Value2(x*.70,z*.70,76)-.5
                    local patch=Noise.Value2(x*.21,z*.21,44)
                    local lower,upper=math.huge,0
                    local hits={}
                    -- The upper battle floor and the open side of the tea-house ridge get daylight.
                    local inArena=x*x+z*z<8.6^2
                    local ridgePocket=((x+17.5)/4.8)^2+((z+7.8)/3.6)^2
                    local wave=1.25*sin(x*.64+sin(z*.35))+.8*cos(z*.83+x*.18)
                    local floorY=inArena and 44+.3*wave or -math.huge
                    -- Lift the lower leaf surface over the last curved flight and
                    -- its landing. The half-metre leaves straddle finer stair cells.
                    local turn=math.atan(x,-z)/(pi/2)
                    if turn>=-.09 and turn<=1.09 and abs(sqrt(x*x+z*z)-summitRadius(turn))<=2.75 then
                        local deck=ARENA_Y-6+6*clamp((turn-.18)/.60)
                        floorY=max(floorY,deck+3.75)
                    end
                    for _,p in ipairs(near) do
                        local u,v=(x-p[1])/p[4],(z-p[3])/p[6]
                        local q=u*u+v*v
                        local chord=1-q+.10*detail
                        if chord>0 then
                            local center=p[2]+1.3*(patch-.5)+.55*wave
                            if p[2]<40 then center=center+.6 end
                            local dy=p[5]*sqrt(chord)
                            local bottom,top=max(floorY,center-dy),center+dy
                            if ridgePocket<1 and center<45 then
                                top=min(top,34+4*ridgePocket)
                            end
                            if top>bottom then
                                local inner=1-(u*p[4]/(p[4]-1.35))^2-(v*p[6]/(p[6]-1.35))^2+.10*detail
                                hits[#hits+1]={bottom,top,center,inner>0 and (p[5]-1.35)*sqrt(inner) or 0,p[7]}
                                lower,upper=min(lower,bottom),max(upper,top)
                            end
                        end
                    end
                    if #hits==0 then return end
                    local j0,j1=b:Range(lower,upper,2)
                    for j=j0,j1 do
                        local y=b.lmin[2]+(j+.5)*b.s
                        local dominant,depth
                        for _,h in ipairs(hits) do
                            if y>=h[1] and y<=h[2] then
                                if y>floorY+.5 and abs(y-h[3])<h[4] then dominant=nil; break end
                                local d=min(y-h[1],h[2]-y)
                                if not depth or d>depth then dominant,depth=h,d end
                            end
                        end
                        if dominant and not exteriorClear(x,y,z) then
                            local shade=patch+.45*detail+.19*(y-dominant[3])
                            local m
                            if dominant[5] then
                                m=shade<-.05 and C.ochre or shade>.94 and C.lemon or C.gold
                            else
                                m=shade<-.25 and C.leafDeep or shade<.25 and C.leafFern or
                                    shade>1 and C.leafLime or C.leafGreen
                            end
                            b:Set(i,j,k,m)
                        end
                    end
                end)
            end)
        end
    end end
end

-- Octagonal cross-sections shave the four timber arrises. One static draw
-- contains all braces and their through-pegs; the running surfaces stay clear.
local function corbels(ctx,scene)
    local node=scene:CreateChild("TreeCorbels")
    node.position=ctx.origin
    local g=node:CreateComponent("CustomGeometry")
    g:BeginGeometry(0,TRIANGLE_LIST)
    local section={{-1,-.68},{-.68,-1},{.68,-1},{1,-.68},{1,.68},{.68,1},{-.68,1},{-1,.68}}
    local function beam(a,b,width,height,slot,socket,bevelEnd)
        local axis=(b-a):Normalized()
        local side=abs(axis.y)>.98 and Vector3(1,0,0) or axis:CrossProduct(Vector3.UP):Normalized()
        local up=axis:CrossProduct(side):Normalized()
        local start,finish={},{}
        local color=Color(slot/255,0,0,1)
        for i,p in ipairs(section) do
            local offset=side*(p[1]*width*.5)+up*(p[2]*height*.5)
            start[i],finish[i]=a+offset,b+offset
        end
        local function triangle(p,q,r)
            local n=(q-p):CrossProduct(r-p):Normalized()
            for _,v in ipairs({p,q,r}) do
                g:DefineVertex(v);g:DefineNormal(n);g:DefineColor(color)
                -- Grain axis of this particular member; the material is shared.
                g:DefineTexCoord(Vector2(math.atan(axis.z,axis.x),math.asin(axis.y)))
            end
        end
        local shoulder=finish
        if bevelEnd then
            shoulder={}
            for i=1,8 do
                shoulder[i]=finish[i]-axis*.0625
                finish[i]=b+(finish[i]-b)*.72
            end
        end
        for i=1,8 do
            local j=i%8+1
            triangle(start[i],start[j],shoulder[j]);triangle(start[i],shoulder[j],shoulder[i])
            if bevelEnd then
                triangle(shoulder[i],shoulder[j],finish[j]);triangle(shoulder[i],finish[j],finish[i])
            end
            if socket then
                -- Octagonal mortise lip, chamfer and recessed peg end.
                for _,endFace in ipairs({false,true}) do
                    local centre=endFace and b or a
                    local ring=endFace and finish or start
                    local outerI,outerJ=ring[i],ring[j]
                    local innerI=centre+(outerI-centre)*.65
                    local innerJ=centre+(outerJ-centre)*.65
                    local depth=axis*(endFace and -.0625 or .0625)
                    if not endFace then outerI,outerJ=outerJ,outerI;innerI,innerJ=innerJ,innerI end
                    triangle(outerI,outerJ,innerJ);triangle(outerI,innerJ,innerI)
                    triangle(innerI,innerJ,innerJ+depth);triangle(innerI,innerJ+depth,innerI+depth)
                    triangle(centre+depth,innerI+depth,innerJ+depth)
                end
            else
                triangle(a,start[j],start[i]);triangle(b,finish[i],finish[j])
            end
        end
    end
    local count=0
    local function bracket(x,y,z,dx,dz,reach)
        local top=Vector3(x,y-.52,z)
        local out=Vector3(dx,0,dz)
        local pin=Vector3(-dz,0,dx)*.3125
        local heel=top-out*reach-Vector3.UP*reach
        beam(heel,top,.34,.40,C.rail)
        beam(heel-Vector3.UP*.14,top-out*reach+Vector3.UP*.25,.37,.39,C.beam)
        beam(top-out*(reach+.22),top+out*.32,.42,.28,C.rail,false,true)
        for _,point in ipairs({heel+Vector3.UP*.10,top-out*.20}) do beam(point-pin,point+pin,.25,.25,C.heartwood,true) end
        count=count+1
    end
    for x=-7.5,7.5,2.5 do bracket(x,GUEST_Y,-15,0,-1,2) end
    for _,p in ipairs(PORCHES) do
        local x,z=p.q==3 and -1 or p.q==1 and 1 or 0,p.q==2 and 1 or 0
        for i=-2.5,2.5,2.5 do bracket(21*x+i*z,p.y,p.shift+21*z+i*x,x,z,1.8) end
    end
    for _,p in ipairs(walks) do
        if p.name=="sky_bridge" or p.name=="lower_flight" or p.name=="upper_flight" or p.name=="watch_stair" then
            for t=1.25,p.run-1,2.5 do
                local x,z=p.x+p.dx*t,p.z+p.dz*t
                local dx,dz=p.dz*p.rail,-p.dx*p.rail
                bracket(x+dx*1.72,pathHeight(p,x,z),z+dz*1.72,dx,dz,1.25)
            end
        end
    end
    for z=-21.25,-8.75,2.5 do bracket(2,bridgeHeight(z),z,1,0,1.4) end
    for z=-8.875,-3.875,2.5 do bracket(-28.75,27.5,z,-1,0,1.45) end
    for _,x in ipairs({12.75,17.25}) do for z=-24,-19,2.5 do
        bracket(x,6.25,z,x<15 and -1 or 1,0,.85)
    end end
    g:Commit();g.castShadows=true
    -- Clone an already-bound volume material so the custom mesh inherits
    -- the engine-assigned palette atlas coordinates, including virtual banks.
    local source=surfaceFor(ctx,"heartwood_0",.25)
    local material=source:Clone()
    material:SetShaderParameter("tree_surface",Variant(6.0))
    GroundContact.Register(material,"c")
    ctx.materials["RuinsVoxel/corbels"]=material
    g:SetMaterial(material)
    ctx.corbelCount=count
end

-- The orchard uses one solid voxel crown per tree.
local function gardens(ctx,scene)
    local trees=require("ruins.RuinsTrees")
    local plants={{-36,-18,4.4},{-40,9,5.2},{-28,30,3.6},{-8,36,4.3},
        {21,34,5},{38,15,4.2},{41,-11,3.8},{-16,-30,1.25},{18,-33,1.1},{-5.5,-15.625,.85,14.50},{5.5,-15.625,.85,14.50}}
    for i,p in ipairs(plants) do
        local x,z,h=p[1],p[2],p[3]
        local wx,wz=ctx.origin.x+x,ctx.origin.z+z
        local base=p[4] or (ctx.field.Height(wx,wz)-ctx.origin.y)
        if h>2 then
            trees.Tree(scene,nil,wx,ctx.origin.y+base-.13,wz,{h=h,r=.46*h,trunk=.19+.025*h,
                lean=.32,leanA=i*2.4,gold=i==3 or i==7,seed=729+i*37})
        else
            trees.Bush(scene,wx,ctx.origin.y+base,wz,h*.68,Noise.Rng(729+i*37))
        end
    end
end

M.x = -720
M.z = 0
M.base = 6
M.origin = Vector3(M.x, M.base, M.z)

function M.DragonLandingPosition()
    return Vector3(M.x, M.base + PERCH_Y, M.z + PERCH_Z)
end

function M.LandingPerchPosition()
    return Vector3(M.x, M.base + PERCH_Y, M.z + PERCH_Z)
end

function M.EntrancePosition()
    local ez = -28.0
    local ey = M.Height(M.x, M.z + ez) + 0.05
    return Vector3(M.x, ey, M.z + ez)
end

function M.Contains(x, z)
    local lx, lz = x - M.x, z - M.z
    return (lx/68)^2 + (lz/62)^2 < 1.0
end

function M.Ground(x, z, margin)
    return shore(x - M.x, z - M.z) >= (margin or 0)
end

function M.Height(x, z)
    local lx,lz=x-M.x,z-M.z
    if lx^2+(lz-PERCH_Z)^2<PERCH_RADIUS^2 or (abs(lx)<2.5 and lz>=PERCH_Z+4 and lz<=-32) then
        return M.base+PERCH_Y
    end
    if abs(lx)<3.25 and lz>=-32 and lz< -5.75 then return M.base+gateStep((floor(lz*4)+.5)*.25) end
    local y = surface(lx,lz)
    return M.base + (y or 0)
end

function M.Safe(x, y, z)
    local lx, lz = x - M.x, z - M.z
    if lx^2+(lz-PERCH_Z)^2<PERCH_RADIUS^2 then
        return abs(y-(M.base+PERCH_Y))<.6
    end
    -- 入口保护：山门石径落点
    if lx*lx + (lz + 28.0)^2 < 16.0 then
        return abs(y - M.Height(x, z)) < 1.5
    end
    -- Check ground
    local edge = shore(lx, lz)
    if edge < 2.0 then return false end
    local h = M.Height(x, z)
    return abs(y - h) < 0.8
end

-- The moving car and wheel have independent, pivoted visual grids. The car
-- keeps one analytic floor in the solver. No mesh is baked again on a trip.
local wheelX,wheelY,wheelZ=-21.5,6.25,-14.5
local function liftWorks(ctx)
    chunk(ctx,"walkways","lift_trestle",.25,{liftX-3.5,-2,liftZ-2.5},{liftX+3,31,liftZ+6},false,function(b)
        for _,dx in ipairs({-2,2}) do for _,dz in ipairs({-2,2}) do
            local x,z=liftX+dx,liftZ+dz
            b:Box(x-.25,surface(x,z)-.5,z-.25,x+.25,29.5,z+.25,C.beam)
            b:Box(x-.5,.5,z-.5,x+.5,1.5,z+.5,C.grout)
        end end
        for _,h in ipairs(floors) do
            b:Box(liftX+1.5,h-.5,liftZ-1.75,liftX+3,h,liftZ+1.75,C.board)
            for _,dz in ipairs({-2,2}) do
                b:Box(liftX-2.25,h-.75,liftZ+dz-.125,liftX+2.25,h-.25,liftZ+dz+.125,C.heartwood)
            end
        end
        for h=3,25,4 do
            for j=0,15 do
                local z=liftZ-2+j*.25
                b:Box(liftX-2.25,h+j*.25,z,liftX-2,h+j*.25+.5,z+.25,C.ridge)
            end
        end
        b:Box(liftX-2.5,29.5,liftZ-2.25,liftX+2.5,30,liftZ+2.25,C.beam)
        b:Box(liftX-.875,30,liftZ-.5,liftX+.875,30.75,liftZ+.5,C.tileEdge)
        -- The bearings stand outboard of the swept wheel and geared drum.
        -- Keep the spokes and all sixteen scoops clear of the sloping bank.
        for _,x in ipairs({liftX-3.25,liftX+1.5}) do
            b:Box(x-.25,surface(x,wheelZ)-.25,wheelZ-.375,x+.25,wheelY,wheelZ+.375,C.beam)
            b:Box(x-.25,wheelY-.375,wheelZ-.5,x+.25,wheelY+.375,wheelZ+.5,C.heartwood)
        end
        b:Box(liftX-3.5,wheelY-.25,wheelZ-.25,liftX+1.75,wheelY+.25,wheelZ+.25,C.heartwood)
        b:Box(liftX-3.25,wheelY,liftZ+.5,liftX-3,30.5,liftZ+.75,C.furrow)
        b:Box(liftX-3.25,wheelY-.25,liftZ+.5,liftX-3,wheelY+.25,wheelZ+.25,C.beam)
        b:Box(liftX-3.25,29.5,liftZ+.25,liftX-2,30,liftZ+1,C.heartwood)
    end)
    -- Model the moving parts in their own metre coordinates. Their original
    -- node names and pivots drive both rotation and the moving floor.
    local q=1/16
    chunk(ctx,"walkways","waterwheel",q,{-1.125,-3.5,-3.5},{1.125,3.5,3.5},true,function(b)
        b:Shape(-1.125,-3.5,-3.5,1.125,3.5,3.5,function(x,y,z)
            local r=sqrt(y*y+z*z)
            local face=abs(x)
            if r<.375 then return end -- clearance around the fixed axle
            local a=math.atan(z,y)
            if face>=.75 then
                if r<=.65 and face<.9375 then return C.rail end
                if r<=.5 and face<1 then return C.heartwood end
                if abs(r-.52)<.075 and abs(sin(a*3))<.32 then return C.inlay end
            elseif r<.875 then return C.heartwood
            elseif r<2.75 and face<.375 and r*abs(sin(a*4))<.49 then return C.beam
            elseif r>=2.42 and r<2.81 and face>=.50 then return C.heartwood
            end
            -- Sixteen open scoops: a radial plank, outer lip and two side cheeks.
            local sectorWidth=TAU/16
            local localAngle=(a+sectorWidth*.5)%sectorWidth-sectorWidth*.5
            local radial,tangent=r*cos(localAngle),r*sin(localAngle)
            if radial<2.69 or radial>3.44 or face>.8125 then return end
            if abs(tangent)<.085 then return C.boardLight end
            if tangent<0 or tangent>.37 then return end
            if radial>3.30 or face>.68 then return C.rail end
        end)
    end,Vector3(wheelX,wheelY,wheelZ))
    chunk(ctx,"walkways","winch_gear",q,{-.4375,-1.5,-1.5},{.4375,1.5,1.5},true,function(b)
        b:Shape(-.4375,-1.5,-1.5,.4375,1.5,1.5,function(x,y,z)
            local r=sqrt(y*y+z*z)
            if r<.375 then return end
            local a=math.atan(z,y)
            if abs(x)>.25 then
                if r<.55 then return C.rail end
                if abs(y)<.10 and abs(z)<.76 then return C.boardLight end
            elseif r<.56 or (r<1 and r*abs(sin(a*3))<.30) then return C.beam
            elseif r>=.86 and r<1.14 then return C.heartwood
            else
                local angle=(a+pi/12)%(TAU/12)-pi/12
                local depth,side=r*cos(angle),abs(r*sin(angle))
                if depth>=1.08 and depth<1.44 and side<.165-(depth-1.08)*.14 then return C.beam end
            end
        end)
    end,Vector3(liftX-2.5,wheelY,wheelZ))
    local h=floors[1]
    chunk(ctx,"walkways","lift_cage",q,{-1.5,-.5,-1.5},{1.5,2.875,1.5},true,function(b)
        b:Box(-1.5,-.5,-1.5,1.5,-.125,1.5,C.heartwood)
        for i=0,7 do
            b:Box(-1.5+i*.375,-.125,-1.5,-1.5+(i+1)*.375,0,1.5,i%3==0 and C.boardLight or C.board)
        end
        for _,x in ipairs({-1.3125,1.3125}) do for _,z in ipairs({-1.3125,1.3125}) do
            b:Box(x-.125,0,z-.125,x+.125,2.75,z+.125,C.beam)
            for _,y in ipairs({0,.25,1,2.375,2.625}) do
                b:Box(x-.1875,y,z-.1875,x+.1875,y+.125,z+.1875,C.rail)
            end
        end end
        -- Three openwork sides. The +X face stays open onto all three docks.
        for face=1,3 do
            local function rail(a,y,c,yy,r,slot)
                if face==3 then b:Box(-1.3125-r,y,a,-1.3125+r,yy,c,slot)
                else
                    local z=face==1 and -1.3125 or 1.3125
                    b:Box(a,y,z-r,c,yy,z+r,slot)
                end
            end
            for _,y in ipairs({.25,.5,.9375,2.625}) do rail(-1.4375,y,1.4375,y+.125,.09375,C.rail) end
            for i=-4,4 do
                local x=i*.25
                rail(x,.25,x+q,.9375,.03125,C.beam)
                if i%2==0 then rail(x-.125,.6875,x+.1875,.75,.03125,C.boardLight) end
            end
        end
        b:Box(-.125,2.6875,-1.375,.125,2.875,1.375,C.heartwood)
        -- Small hanging lantern inside each rear corner, clear of the rider.
        for _,z in ipairs({-1,1}) do
            local x=-1.0625
            b:Box(-1.3125,2.625,z-q,x+q,2.75,z+q,C.beam)
            b:Box(x-q,2.4375,z-q,x+q,2.625,z+q,C.rail)
            b:Box(x-.125,2.0625,z-.125,x+.125,2.4375,z+.125,C.paper)
            for _,y in ipairs({2,2.375}) do
                b:Box(x-.1875,y,z-.1875,x+.1875,y+q,z+.1875,C.heartwood)
            end
            for _,dx in ipairs({-.125,.0625}) do for _,dz in ipairs({-.125,.0625}) do
                b:Box(x+dx,2.0625,z+dz,x+dx+q,2.375,z+dz+q,C.beam)
            end end
        end
    end,Vector3(liftX,h,liftZ))
    chunk(ctx,"walkways","lift_rope",.25,{liftX-.25,h+2.75,liftZ-.25},{liftX+.25,29.5,liftZ+.25},true,function(b)
        b:Box(liftX-.125,h+2.75,liftZ-.125,liftX+.125,29.5,liftZ+.125,C.heartwood)
    end)
end

local function prepareLift(ctx)
    local o=ctx.origin
    local lift={y=floors[1],stop=1,angle=0,stations=floors}
    lift.x,lift.z=o.x+liftX,o.z+liftZ
    for _,c in ipairs(ctx.chunks) do
        if c.name=="lift_cage" or c.name=="waterwheel" or c.name=="winch_gear" or c.name=="lift_rope" then
            local n=c.volume:GetNode()
            lift[c.name]={node=n,base=n.position}
        end
    end
    lift.waterwheel.pivot=o+Vector3(wheelX,wheelY,wheelZ)
    lift.winch_gear.pivot=o+Vector3(liftX-2.5,wheelY,wheelZ)
    local at=o+Vector3(liftX,floors[1]-.125,liftZ)
    local proxy=ctx.world:CreateVolume(1,1,1,.25,at-Vector3(.125,.125,.125))
    trackVolume(ctx,proxy)
    proxy:GetGrid():FillBox(0,0,0,0,0,0,true)
    proxy.destructible=false; proxy.evictable=false; proxy.material=Terrain.HiddenMaterial()
    ctx.world:FinalizeVolume(proxy)
    lift.size=Vector3(3,.25,3)
    proxy:SetCollisionBox(lift.size,Vector3.ZERO)
    lift.floor=proxy
    ctx.gateTrim={}
    local function staticBox(x,y,z,w,h,d)
        local centre=o+Vector3(x,y,z)
        local v=ctx.world:CreateVolume(1,1,1,.25,centre-Vector3(.125,.125,.125))
        trackVolume(ctx,v)
        v:GetGrid():FillBox(0,0,0,0,0,0,true)
        v.material=Terrain.HiddenMaterial(); v.destructible=false; v.evictable=false
        ctx.world:FinalizeVolume(v)
        v:SetCollisionBox(Vector3(w,h,d),Vector3.ZERO)
        return v
    end
    ctx.windowCollision={}
    -- 吊篮笼体是 visual 体素（SetCollidable(false)），只有地板代理盒随升降移动，
    -- 栏杆完全没有物理体，玩家会直接穿过栏杆掉出吊篮。三面实体栏杆各补一个
    -- 隐形碰撞盒，随吊篮高度平移；+X 面是上下客开口，保持贯通。
    lift.walls={}
    local wallH=2.6
    local function railWall(x,z,w,d)
        local v=staticBox(x,floors[1]+wallH*.5,z,w,wallH,d)
        lift.walls[#lift.walls+1]={volume=v,size=Vector3(w,wallH,d)}
    end
    railWall(liftX-1.3125,liftZ,.19,2.875) -- -X 面
    railWall(liftX,liftZ-1.3125,2.875,.19) -- -Z 面
    railWall(liftX,liftZ+1.3125,2.875,.19) -- +Z 面
    for _,box in ipairs(ctx.sashBoxes) do
        local p,size=box[1],box[2]
        ctx.windowCollision[#ctx.windowCollision+1]=staticBox(p.x,p.y,p.z,size.x,size.y,size.z)
    end
    local function jamb(...) ctx.gateTrim[#ctx.gateTrim+1]=staticBox(...) end
    jamb(-1.225,3.4,-9.5,.05,2.8,.5)
    jamb(1.225,3.4,-9.5,.05,2.8,.5)
    jamb(0,4.9,-9.5,2.5,.2,.5)
    ctx.lift=lift
end

local stationNames={"水榭","客房","茶楼"}
function M.LiftAction(ctx,feet)
    local l=ctx.lift
    if l.dest then return end
    local x,z=feet.x-ctx.origin.x-liftX,feet.z-ctx.origin.z-liftZ
    local y=feet.y-ctx.origin.y
    if abs(z)>1.55 or x< -1.48 or x>3.4 then return end
    for i,h in ipairs(floors) do if abs(y-h)<.55 then
        local dest,verb
        if x>=1.50 then
            if l.stop==i then return end
            dest,verb=i,"呼叫吊篮"
        elseif l.stop==i then
            -- The two pull cords select the other landings. At the centre
            -- use the express cord: ground to tea house and back in one press.
            dest=z<-.35 and (i==1 and 2 or i==2 and 1 or 2) or (i==3 and 1 or 3)
            verb="前往"..stationNames[dest]
        end
        if dest then return {id="tree-lift-"..dest,dest=dest,verb=verb,name="水车吊篮",
            position=ctx.origin+Vector3(liftX,h+1.75,liftZ)} end
    end end
end

function M.UseLift(ctx,feet,id)
    local a=M.LiftAction(ctx,feet)
    if not a or a.id~=id then return false end
    local l=ctx.lift
    l.from,l.dest,l.elapsed=l.y,a.dest,0
    l.duration=max(1,abs(floors[a.dest]-l.y)/2.75)
    return true
end

function M.UpdateLift(ctx,dt,player)
    local l=ctx.lift
    if dt<=0 then return end
    l.angle=(l.angle+dt*9)%360
    local function spin(part,mult)
        local centre=part.pivot
        local rot=Quaternion(l.angle*mult,Vector3(1,0,0))
        part.node.rotation=rot
        part.node.position=centre+rot*(part.base-centre)
    end
    spin(l.waterwheel,1)
    spin(l.winch_gear,-2)
    if not l.dest then return end
    local old=l.y
    l.elapsed=min(l.duration,l.elapsed+dt)
    local t=l.elapsed/l.duration
    l.y=l.from+(floors[l.dest]-l.from)*t*t*(3-2*t)
    local travel=l.y-floors[1]
    l.lift_cage.node.position=l.lift_cage.base+Vector3(0,travel,0)
    l.lift_rope.node.position=l.lift_rope.base+Vector3(0,travel,0)
    l.lift_rope.node.scale=Vector3(1,(29.5-l.y-2.75)/(29.5-floors[1]-2.75),1)
    l.floor:SetCollisionBox(l.size,Vector3(0,travel,0))
    for _,w in ipairs(l.walls) do w.volume:SetCollisionBox(w.size,Vector3(0,travel,0)) end
    if player then
        local p=player:Position()
        local cx,cz=l.x,l.z
        local dx,dz=p.x-cx,p.z-cz
        if abs(dx)<1.48 and abs(dz)<1.48 and abs(p.y-ctx.origin.y-old)<.4 then
            -- 行驶中把乘客收进栏杆内侧：+X 面是上下客开口，没有栏杆挡，
            -- 不夹住的话玩家会直接从开口走出去掉下吊篮。
            dx=max(-1.34,min(1.34,dx)); dz=max(-1.34,min(1.34,dz))
            player.cc:Teleport(Vector3(cx+dx,ctx.origin.y+l.y+.015,cz+dz))
            local v=player.cc:GetLinearVelocity()
            player.cc:SetLinearVelocity(Vector3(v.x,0,v.z))
        end
    end
    if t==1 then l.stop,l.dest=l.dest,nil end
end

function M.UpdateLight(ctx,dn)
    local day=floor(dn.day*64+.5)/64
    local night=floor(dn.nightK*64+.5)/64
    local dusk=floor(dn.dusk*64+.5)/64
    if ctx.day==day and ctx.night==night and ctx.dusk==dusk then return end
    ctx.day,ctx.night,ctx.dusk=day,night,dusk
    ctx.leaves:SetShaderParameter("crown_night",Variant(night))
    -- 叶冠月光光泽：月光颜色 × 亮度（线性）与「指向月亮」的方向，随昼夜同步写入。
    local sun=dn.sun
    if sun then
        local c,b=sun.color,sun.brightness
        ctx.leaves:SetShaderParameter("moon_tint",Variant(Vector3(c.r*c.r*b,c.g*c.g*b,c.b*c.b*b)))
        local d=dn.lightDir or (dn.sunNode and dn.sunNode.direction) or Vector3.DOWN
        ctx.leaves:SetShaderParameter("moon_dir",Variant(Vector3(-d.x,-d.y,-d.z)))
    end
    if rawget(_G, "VectorBuffer") and not ctx.lobesSent and ctx.lobes then
        ctx.lobesSent=true
        local centers,radii=VectorBuffer(),VectorBuffer()
        local n=math.min(#ctx.lobes,20)
        for k=1,20 do
            local p=ctx.lobes[math.min(k,n)]
            centers:WriteFloat(p[1]);centers:WriteFloat(p[2]);centers:WriteFloat(p[3]);centers:WriteFloat(p[7] and 1 or 0)
            radii:WriteFloat(p[4]);radii:WriteFloat(p[5]);radii:WriteFloat(p[6]);radii:WriteFloat(0)
        end
        ctx.leaves:SetShaderParameter("lobe_center",centers)
        ctx.leaves:SetShaderParameter("lobe_radius",radii)
        ctx.leaves:SetShaderParameter("lobe_count",Variant(n+0.0))
        print(("TreeIsland: crown lobes %d"):format(n))
    end
    ctx.ground:SetShaderParameter("meadow_sun",Variant(day*(1-night)))
    local glow=Variant(WarmLights.NightLevel(dn))
    local o=ctx.origin
    local bounce=Variant(Vector4(o.x,o.y,o.z,night))
    for key,m in pairs(ctx.materials) do
        if key:match("^RuinsVoxel/") then
            m:SetShaderParameter("window_light",glow)
            m:SetShaderParameter("inn_bounce",bounce)
        end
    end
    -- 琥珀灯：白天只是温润的琥珀色，入夜才真正点亮（与暖光点光同步）
    local id=ctx.bank*256+C.honey
    ctx.world:SetPaletteEntryPBR(id,.32,0,.60,Color(1,.675,.22,.42+1.5*max(night,.6*dusk*(1-day))))
end

-- 萤火虫锚点（世界坐标）：草地与溪岸，离开石径和断崖边缘。确定性取样。
function M.MeadowSpots(ctx,count)
    local o,field,list=ctx.origin,ctx.field,{}
    local tries=0
    while #list<count and tries<count*40 do
        tries=tries+1
        local a=Noise.Hash2(tries,7)*TAU
        local r=16+34*sqrt(Noise.Hash2(tries,19))
        local x,z=r*cos(a),r*sin(a)*.92
        local y,wet=surface(x,z)
        local _,bank=waterCourse(x,z)
        local nearWater=bank and bank<2.5
        if y and shore(x,z)>3 and not wet and (nearWater or field.GrassAt(o.x+x,o.z+z)>.3) then
            list[#list+1]=Vector3(o.x+x,o.y+y,o.z+z)
        end
    end
    return list
end

-- 夜灯布局用的几何查询（岛局部米坐标）
M.GalleryHeight=galleryHeight
M.SummitRadius=summitRadius
M.BridgeHeight=bridgeHeight
M.Approach=approach
M.Joinery=joinery
M.Land=land
M.WaterCourse=waterCourse
M.PERCH_Z=PERCH_Z
-- 从 (x,z) 沿 (dx,dz) 前进，返回高度 y 处第一次碰到主干树皮的位置（与 trunk() 同一解析式）
function M.BarkHit(x,z,dx,dz,y)
    local sx,sz=.9*sin(.16*y)-.42*cos(.29*y),.65*sin(.18*y-.6)
    local radius=7.42+.22*sin(.29*y)+6.35*clamp(1-max(0,y)/8)^1.8
    for _=1,400 do
        local u,v=x-sx,z-sz
        local a=math.atan(u,-v)
        local grain=sin(12*a+.16*y+1.2*sin(3*a-.1*y))
        local burr=clamp(1-abs(y-14)/4)*max(0,cos(2*a-.5))^8+clamp(1-abs(y-22)/4)*max(0,cos(3*a+1.4))^8
        local outer=radius+.32*grain+.58*burr
        if u*u+v*v<outer^2 then return x,z end
        x,z=x+dx*.05,z+dz*.05
    end
    return x,z
end

function M.ReflectionPool(ctx,eye,direction)
    local w=ctx.water
    local x,y,z=eye.x-w.x,eye.y-w.base,eye.z-w.z
    -- A bridge can overlook another terrace. Prefer the surface actually
    -- under the view ray, then the nearest wet run beside the observer.
    if direction and direction.y<-.001 then
        local nearest=math.huge
        for h in pairs(w.levels) do
            local t=(h-y)/direction.y
            if t>0 and t<nearest then
                local u,v=x+t*direction.x,z+t*direction.z
                local _,level=w.bed(u,v)
                if level==h then w.centreX,w.centreZ,w.level=u,v,h;nearest=t end
            end
        end
        if nearest<math.huge then return w end
    end
    local best=math.huge
    for _,run in ipairs(w.runs) do
        local u=max(run.x0+.125,min(x,run.x1-.125))
        local v=run.z+.25
        local distance=(u-x)^2+(v-z)^2
        if distance<best then best=distance;w.centreX,w.centreZ,w.level=u,v,run.h end
    end
    return w
end

---@param world VoxelPhysicsWorld
---@param scene Scene
---@param origin? Vector3 island-local (0,0,0) in the caller's world
function M.Build(world,scene,origin,buildIds)
    assert(world and scene,"TreeIsland.Build requires the scene and its VoxelPhysicsWorld")
    local ctx={world=world,buildIds=buildIds,origin=origin or Vector3(0,0,0),chunks={},pending={},materials={},roomMaterials={},detailRooms={},sashBoxes={},sashes={},bank=setupPalette(world),
        amber={},canopyHooks={},gardenTrees={}}
    Meadow.Build(ctx,scene,surface,shore,waterCourse,PERCH_Z,PERCH_RADIUS)
    bedrock(ctx)
    roots(ctx)
    stairCollision(ctx)
    ctx.stairRamps=stairRamps(ctx)
    local exteriorTread=exteriorRamps(ctx)
    trunk(ctx)
    liftWorks(ctx)
    exterior(ctx)
    southFront(ctx)
    terrace(ctx,false)
    terrace(ctx,true)
    for _,p in ipairs(PORCHES) do pavilion(ctx,p) end
    landing(ctx)
    crown(ctx,boughs(ctx))
    Meadow.BakeContact(ctx)
    fineJoinery(ctx)
    innFurnishings(ctx)
    arrivalCarpentry(ctx)
    porchTrim(ctx)
    finishChunks(ctx,scene)
    prepareLift(ctx)
    stairFinish(ctx,scene)
    corbels(ctx,scene)
    streamSurface(ctx,scene)
    gardens(ctx,scene)
    ctx.perch=ctx.origin+Vector3(0,PERCH_Y,PERCH_Z)
    ctx.entrance=ctx.origin+Vector3(0,PERCH_Y,ARRIVAL_Z)
    ctx.arena=ctx.origin+Vector3(0,ARENA_Y,0)
    -- 注册踏面查询：图上四层旋梯靠脚底高度分辨，坐标按本次构建的原点换算。
    StairAssist.Register("tree", function(x, z, y)
        local lx,lz,ly=x-ctx.origin.x,z-ctx.origin.z,y-ctx.origin.y
        if abs(lx)>33 or lz< -34 or lz>16 then return nil end
        local h=exteriorTread(lx,lz,ly) or stairTreadY(lx,lz,ly)
        if h and abs(ly-h)<.55 then return ctx.origin.y+h end
        return nil
    end)
    ctx.buildIds=nil
    return ctx
end

-- The map advances the same generator once per update. Its root and volume IDs
-- allow closing the map or retrying after an error without touching other islands.
function M.BeginBuild(world,scene,origin)
    local root=scene:CreateChild("TreeIslandScenery")
    local ids={}
    local result
    local work=Scheduler.New(function() result=M.Build(world,root,origin,ids) end)
    local job={region="tree"}
    function job:Cancel()
        if work.cancelled then return end
        Scheduler.Cancel(work)
        for i=world:GetVolumeCount()-1,0,-1 do
            local v=world:GetVolume(i)
            if v and ids[v:GetVolumeId()] then
                local node=v:GetNode()
                world:RemoveVolume(v)
                v:Dispose()
                if node then node:Dispose() end
            end
        end
        root:Remove()
    end
    function job:Step()
        Scheduler.Step(work)
        if work.error then self:Cancel() end
        return work.done,work.error,result
    end
    return job
end
return M
