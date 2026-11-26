-- 苍翠神木空岛. All dimensions are metres, +Y up. From the perch, look along +Z.
-- Build(world, scene [, origin]) returns the physical & decorative volume manifest.
-- Scene owns the volumes via its VoxelPhysicsWorld. The standalone prototype is centred at zero.
local Brush = require("ruins.VoxelBrush")
local Terrain = require("ruins.RuinsTerrain")
local Noise = require("ruins.Noise")
local StairRamp = require("ruins.StairRamp")
local StairAssist = require("ruins.StairAssist")
local checkpoint = require("ruins.BuildScheduler").Checkpoint
local M = {}
local abs, floor, ceil, sin, cos, sqrt = math.abs, math.floor, math.ceil, math.sin, math.cos, math.sqrt
local min, max, pi = math.min, math.max, math.pi
local TAU = 2*pi
local PERCH_Z = -25.5
local function clamp(t) return min(1, max(0, t)) end

-- sRGB swatches; emissive paper and honey lanterns are assigned actual palette PBR.
local swatches = {
    {"basalt",0x474455}, {"shale",0x65616b}, {"granite",0x898487}, {"sunstone",0xb2a391},
    {"soil",0x806745}, {"moss",0x788336}, {"grass",0x92ab38}, {"fern",0x4e792f},
    {"bark",0x684127}, {"furrow",0x4c3429}, {"ridge",0x865733}, {"heartwood",0xa36d3e},
    {"beam",0x613b28}, {"board",0xa67244}, {"boardLight",0xba8a55}, {"rail",0xcd9a60},
    {"tile",0x475753}, {"tileEdge",0x738174}, {"paper",0xffdb85,.62}, {"honey",0xffac38,1.25},
    {"paver",0xa3a093}, {"paverLight",0xc2b69a}, {"grout",0x736f62}, {"inlay",0xc2a257},
    {"jade",0x468dc0}, {"water",0x64c5da}, {"foam",0xbce9e7},
    {"leafDeep",0x47692d}, {"leafFern",0x668631}, {"leafGreen",0x8ba139},
    {"leafLime",0xb4b43e}, {"ochre",0xce9331}, {"gold",0xedb735}, {"lemon",0xf6d653},
    {"blossom",0xcf81a3}, {"petal",0xf6c2cb},
}
local C = {}
for i, entry in ipairs(swatches) do C[entry[1]] = i end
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
    for i, entry in ipairs(swatches) do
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
    local key=shader.."/"..size.."/"..mode
    if not ctx.materials[key] then
        local m=Material:new()
        assert(m:SetSurfaceShader("Shaders/BLGL/"..shader..".shader"),"TreeIsland surface: "..shader)
        if shader=="HomeSpring" then
            local o=ctx.origin
            m:SetShaderParameter("stream_frame",Variant(Vector4(o.x,o.y,o.z,1)))
        else
            m:SetSurfaceTexture("palette_tex",ctx.world:GetPaletteTexture())
            if shader=="HomeTreeLeaves" then
                ctx.leaves=m
                m:SetShaderParameter("palette_leaves",Variant(1.0))
                m:SetShaderParameter("leaf_cell",Variant(size))
            else
                m:SetShaderParameter("tree_surface",Variant(mode+0.0))
                m:SetShaderParameter("home_stone_origin",Variant(ctx.origin))
                m:SetShaderParameter("window_light",Variant(.94))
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
local function chunk(ctx, group, name, size, lo, hi, visual, paint, offset, yaw)
    for axis=1,3 do
        local n = ceil(hi[axis]/size-1e-6)-floor(lo[axis]/size)
        assert(n > 0 and n <= 256, "TreeIsland grid out of range: "..name)
    end
    local b = Brush.New(ctx.world,{name=name,origin=offset and ctx.origin+offset or ctx.origin,
        yaw=yaw or 0,min=lo,max=hi,size=size})
    b.volume:SetPaletteBank(ctx.bank)
    paint(b)
    -- Work on the island lattice, including the quarter-turned porches.
    local q=(yaw or 0)%360
    local co,si=({[0]=1,[90]=0,[180]=-1,[270]=0})[q],({[0]=0,[90]=1,[180]=0,[270]=-1})[q]
    local x=(offset and offset.x or 0)+co*b.lmin[1]+si*b.lmin[3]
    local z=(offset and offset.z or 0)-si*b.lmin[1]+co*b.lmin[3]
    local x1,z1=x+(co*b.nx+si*b.nz)*size,z+(-si*b.nx+co*b.nz)*size
    ctx.pending[#ctx.pending+1]={brush=b,group=group,name=name,size=size,visual=visual,yaw=yaw,
        co=co,si=si,x=x,y=b.lmin[2],z=z,lo={min(x,x1),b.lmin[2],min(z,z1)},
        hi={max(x,x1),b.lmin[2]+b.ny*size,max(z,z1)},order=#ctx.pending+1}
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
                if a:IsSolid(i,j,k) and b:IsSolid(u,floor((y-owner.y)/owner.size),w) then a:SetSolid(i,j,k,false) end
            end
        end
    end
end

local function finishChunks(ctx)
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
        local mat,shader=surfaceFor(ctx,c.name,c.size,c.yaw)
        local proxy=c.name:match("^stair_collision") or c.name:match("^cascade_")
        -- The collision treads and stream survey grids have an authored surface.
        -- HiddenVoxel is the shared terrain collision material.
        local v=b:Finish({visual=c.visual,material=proxy and Terrain.HiddenMaterial() or mat})
        if v then
            local node=v:GetNode()
            node.name="TreeIsland/"..c.group.."/"..c.name
            ctx.chunks[#ctx.chunks+1]={volume=v,group=c.group,name=c.name,size=c.size,visual=c.visual,
                shader=shader,proxy=proxy and true or false,nx=b.nx,ny=b.ny,nz=b.nz,solids=n}
        end
    end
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

-- The shoreline is a single positive polar radius for every angle. Both
-- streams change only the elevation of the surface and spill over its edge.
local function shore(x,z)
    local u,v=x/60,z/55
    local a=math.atan(v,u)
    return 55*(1+.019*sin(3*a+.4)+.014*cos(5*a)-.012*sin(9*a)-sqrt(u*u+v*v))
end
local function waterCourse(x,z)
    if z>8 then return end
    local side=x<0 and -1 or 1
    local axis=side*(14.5-.13*z+2*sin(.13*z+side))
    local width=1.15+1.55*max(0,cos((z+side*2)*.39))^4
    local d=abs(x-axis)
    local level=1.5-.5*floor(max(0,-z+3+side)/8)
    return level,d-width,d/width
end
local function land(x,z)
    local edge=shore(x,z)
    if edge<0 then return end
    local n=Noise.Value2(x*.23,z*.23,91)
    local t=Noise.Value2(x*.063,z*.063,17)
    local y=1+2*t+.75*n+1.2*sin(.074*z+.8)*sin(.066*x)
    local nearBase=clamp((sqrt(x*x+z*z)-10)/12)
    y=y*nearBase
    local level,d=waterCourse(x,z)
    if d then
        if d<=0 then y=level-.5
        else y=y+(level+.5-y)*clamp(1-d/4)^2; level=nil end
    end
    if abs(x)<3.3 and z<0 and z>=-36 then y=min(y,0) end
    y=.5*floor(y*2)
    -- An irregular, deep keel with shelves of broken basalt beneath the lip.
    local r=1-clamp(edge/55)
    local cliff=Noise.Value2(x*.16,z*.16,53)
    local tooth=max(0,(cliff-.54)*2.25)^2
    local under=-3.5-29*(1-r)^.82-3.5*cliff-5*tooth-1.6*n
    return y,.5*floor(under*2),level,n
end
-- Bake the mask and grass sampling field from the same half-metre terrain
-- columns as the collidable crag. Row zero faces +Z in RuinsGround.
local function meadow(ctx,scene)
    local half,step=64,.5
    local dim=half*2/step
    local o=ctx.origin
    local image=Image:new()
    image:SetSize(dim,dim,4)
    local heights,density={},{}
    local height=Image:new()
    height:SetSize(dim+1,dim+1,3)
    for row=0,dim do
        checkpoint()
        local z=half-(row+.5)*step
        for col=0,dim do
            local x=(col+.5)*step-half
            local y,_,wet=land(x,z)
            local vertex=land(x-step*.5,z+step*.5) or -4
            height:SetPixelInt(col,row,floor((vertex+4)*16))
            if row<dim and col<dim and y then
                local edge=shore(x,z)
                local path=abs(x)<3.25 and z<0 and z>=-34 and 1 or 0
                local dirt=clamp((Noise.Value2(x*.13,z*.13,201)-.51)*1.8)
                local rock=wet and 1 or clamp(1-edge/2.5)
                local grass=0
                if not wet and path==0 and edge>1 and x*x+z*z>15^2 then
                    grass=Terrain.MeadowDensity(x,z,dirt)*(1-rock)
                end
                local key=1+col+dim*row
                if grass>0 and (vertex~=y or land(x+.25,z+.25)~=y or land(x-.25,z-.25)~=y or land(x+.25,z-.25)~=y) then grass=0 end
                heights[key],density[key]=o.y+y,grass
                image:SetPixelInt(col,row,(path*255) | (floor(dirt*255)<<8) |
                    (floor(rock*255)<<16) | (floor(grass*255)<<24))
            elseif row<dim and col<dim then image:SetPixelInt(col,row,0) end
        end
    end
    local mask=Texture2D:new()
    mask:SetNumLevels(1)
    mask:SetData(image,true)
    mask:SetFilterMode(FILTER_NEAREST)
    mask:SetAddressMode(COORD_U,ADDRESS_CLAMP)
    mask:SetAddressMode(COORD_V,ADDRESS_CLAMP)
    ctx.ground=Terrain.NewGroundMaterial(mask,half,Vector4(o.x,o.y,o.z,2))
    ctx.ground:SetShaderParameter("meadow_sun",Variant(.85))
    local function key(wx,wz)
        local col,row=floor((wx-o.x+half)/step),floor((half-wz+o.z)/step)
        if col>=0 and row>=0 and col<dim and row<dim then return 1+col+dim*row end
    end
    local field={x=o.x,z=o.z,grassExtent=66,splat=mask,meadowMaterial=ctx.ground}
    function field.Height(x,z) return heights[key(x,z)] or o.y-128 end
    function field.GrassAt(x,z) return density[key(x,z)] or 0 end
    function field.HasGround(x,z) return heights[key(x,z)]~=nil end
    local node=scene:CreateChild("TreeGrassHeight")
    node.position=Vector3(o.x,o.y-4,o.z)
    field.terrainNode=node
    local t=node:CreateComponent("Terrain")
    field.terrain=t
    t.visible=false; t.castShadows=false; t.viewMask=0; t.occluder=false
    Terrain.BuildGrass(scene,field,function()
        t.patchSize=32; t.spacing=Vector3(step,1/16,step)
        t.smoothing=false; t.heightMap=height
    end,checkpoint)
    if not field.grass then node:Remove(); field.terrain,field.terrainNode=nil,nil end
    ctx.field=field
    require("ruins.SceneQuality").ApplyGrass(field,require("ruins.GameSettings").GetProfile())
end

-- Ponds use the same open water sheet and camera capture as HomeIsland.
-- The retained survey grids describe wet columns for export and shoreline clipping.
local function streamSurface(ctx,scene)
    local o=ctx.origin
    local node=scene:CreateChild("TreeSpring")
    node.position=o
    local g=node:CreateComponent("CustomGeometry")
    g:BeginGeometry(0,TRIANGLE_LIST)
    local function quad(a,b,c,d,fall,foam)
        local n=fall and Vector3(0,0,-1) or Vector3.UP
        for _,v in ipairs({a,b,c,a,c,d}) do
            local _,_,bank=waterCourse(v.x,min(v.z,8))
            local edge=clamp((bank-.66)/.39)
            g:DefineVertex(v); g:DefineNormal(n); g:DefineColor(Color(fall and 1 or 0,foam and .74 or .58*edge,0,1))
            g:DefineTexCoord(Vector2(v.x,fall and v.y or v.z))
        end
    end
    for _,c in ipairs(ctx.chunks) do
        if c.shader=="HomeSpring" then
            local v=c.volume
            local pos=v:GetNode().position
            local grid=v:GetGrid()
            for k=0,c.nz-1 do for i=0,c.nx-1 do
                local x,z=pos.x-o.x+i*.5,pos.z-o.z+k*.5
                local _,_,level=land(x+.25,z+.25)
                if level then
                    local j=floor((level+o.y-pos.y)*2)-1
                    if j>=0 and j<c.ny and grid:IsSolid(i,j,k) then
                        local bed,_,lower=land(x+.25,z-.25)
                        local lip=not bed or lower and lower<level
                        local h=level-.055
                        quad(Vector3(x,h,z),Vector3(x,h,z+.5),Vector3(x+.5,h,z+.5),Vector3(x+.5,h,z),false,lip)
                        if lip then
                            local low=bed and lower-.055 or -11-2*Noise.Value2(x,2,81)
                            quad(Vector3(x,h,z),Vector3(x+.5,h,z),Vector3(x+.5,low,z-.35),Vector3(x,low,z-.35),true,true)
                        end
                    end
                end
            end end
        end
    end
    g:Commit(); g.castShadows=false; g.viewMask=0x10000000
    local mat=surfaceFor(ctx,"cascade_sheet",.5)
    mat:SetShaderParameter("stream_frame",Variant(Vector4(o.x,o.y,o.z,2)))
    g:SetMaterial(mat)
    ctx.water={spring=mat,x=o.x,z=o.z,base=o.y,planarReflectionEnabled=true,
        centreX=0,centreZ=-20,level=0,
        poolBounds=BoundingBox(o+Vector3(-30,-4,-58),o+Vector3(30,2,9))}
    function ctx.water.bed(x,z)
        local bed,_,level=land(floor(x*2)*.5+.25,floor(z*2)*.5+.25)
        if level then return bed,level-.055 end
    end
end

local function bedrock(ctx)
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
                span(b,i,k,y-.5,y,wet and C.granite or ground)
            end)
        end)
    end end
    for _,side in ipairs({-1,1}) do
        local x=side==-1 and -29 or 9
        chunk(ctx,"base","cascade_"..side,.5,{x,-15,-58},{x+20,2,9},true,function(b)
            columns(b,function(cx,cz,i,k)
                local bed,_,level=land(cx,cz)
                if not level then return end
                local below,_,nextLevel=land(cx,cz-.5)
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
                local terrain=land(x,z)
                local rib=height*(1-t)^1.65*(1-(side/half)^.82)^.82
                if rib<.26 then return end
                local top=terrain+rib
                if r>=10 and r<=15.5 and z<0 then
                    local t=(math.atan(x,-z)+pi/2)/pi
                    local deck=6.5+.25*min(12,floor(clamp((t-.045)/.91)*13))
                    top=min(top,deck-.75)
                end
                local grain=sin(side*3.8+t*9)
                span(b,i,k,terrain-.5,top,grain>.65 and C.ridge or grain<-.6 and C.furrow or C.bark)
                if rib<1.3 or side/half>.7 then
                    span(b,i,k,top-.45,top,Noise.Value2(x*.45,z*.45,3)>.48 and C.moss or C.ridge)
                end
            end)
        end)
    end
end

-- Four directions in island coordinates; +depth is outwards from the sapwood.
-- Only inhabited levels break the outer bark. The rest of the stair is inside.
local PORCHES={
    {q=3,door=18.5,y=21.5,shift=-6.5,name="west_lodge"},
    {q=1,door=15.5,y=19,shift=-5.5,name="east_tea_house"},
    {q=2,door=23,y=23,shift=0,name="north_study"},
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
    return 20+.25*min(24,max(0,floor((-z-7.5)/.5)))
end
local function axial(q,x,z)
    if q==0 then return x,-z end
    if q==1 then return z,x end
    if q==2 then return -x,z end
    return -z,-x
end
local function threshold(x,z)
    if z<0 and abs(x)<2.5 then return 20 end
    for _,p in ipairs(PORCHES) do
        local side,depth=axial(p.q,x,z)
        if depth>0 and abs(side)<1.5 then return p.door end
    end
end
local function trunk(ctx)
    for tier=0,4 do
        local f=2+6*tier
        local extent=tier==0 and 15 or 10
        chunk(ctx,"trunk","heartwood_"..tier,.25,{-extent,tier==0 and -1 or f-.5,-extent},
            {extent,f+6,extent},false,function(b)
            -- Precompute the leaning spine and root flare by height.
            local slices={}
            for j=0,b.ny-1 do
                local y=b.lmin[2]+(j+.5)*b.s
                local flare=6.35*clamp(1-max(0,y)/8)^1.8
                slices[j]={y=y,x=.9*sin(.16*y)-.42*cos(.29*y),z=.65*sin(.18*y-.6),
                    radius=7.42+.22*sin(.29*y)+flare}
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
                    local arch=z<0 and abs(x)<3 and y>=2 and y<5+1.65*sqrt(max(0,1-(x/3)^2))
                    local door=portal and y>=portal and y<portal+2.75
                    local recess=r<6.05 and (y-f-rise+.625)%6<4.125
                    local m
                    if (tier==0 or y>=f) and u*u+v*v<outer^2 and r>=3.875 and not (arch or door or recess) then
                        m=grain<-.56 and C.furrow or grain>.35 and C.ridge or C.bark
                    end
                    if y<f and r<2.25 then m=C.heartwood end
                    if tier==4 and r<5.95 and y<f and (rise<=2.25 or rise==6) then m=C.board end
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
            if v then out[#out+1]=v end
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
    local tier=floor((y-2)/6)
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
    local function quad(a,b,c,d,slot)
        local n=(b-a):CrossProduct(c-a):Normalized()
        local color=Color(slot/255,0,0,1)
        for _,v in ipairs({a,b,c,a,c,d}) do
            g:DefineVertex(v); g:DefineNormal(n); g:DefineColor(color)
        end
    end
    local function point(a,r,y) return Vector3(r*sin(a),y,-r*cos(a)) end
    -- A thin finish over the collision surface keeps the edge of the tread
    -- visible where the polygonal stair meets a voxel landing.
    local function tread(a,b,ri,ro,riEnd,roEnd,height,top,front,back)
        local y=height+.018
        local ia,oa=point(a,ri,y),point(a,ro,y)
        local ib,ob=point(b,riEnd,y),point(b,roEnd,y)
        local down=Vector3(0,.5,0)
        local ia0,oa0,ib0,ob0=ia-down,oa-down,ib-down,ob-down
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
        tread(a*pi/2,b*pi/2,r-2.25,r+2.25,s-2.25,s+2.25,26+.25*step,
            step%4==0 and C.boardLight or C.board,step>0 and .25 or 0,step<24 and .25 or 0)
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
    local west=18.5+.25*clamp((-x-7.25)/6.5)*13
    local south=20+clamp((-z-7.5)/12)*6
    return .25*floor((west+(south-west)*blend)*4)
end
local function terrace(ctx,upper)
    local f=upper and 26 or 18.5
    local start=upper and 0 or -pi/2
    if upper then
        chunk(ctx,"walkways","stair_collision_summit",.25,{-1,25,-24},{16,32,1},false,function(b)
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
                if r>radius+1.72 then
                    if not upper or t<.18 or t>=.78 then span(b,i,k,h-.9,h-.5,C.beam) end
                    local crossesWest=not upper and abs(z-approach(PORCHES[1],-x))<2.8
                    if t>.23 and t<.76 and not crossesWest then
                        span(b,i,k,h+1,h+1.25,C.rail)
                        span(b,i,k,h+.5,h+.75,C.heartwood)
                        if (t*13)%1<.2 then span(b,i,k,h,h+1.5,C.beam) end
                    end
                end
            end)
        end)
end

-- The local +Z axis runs outwards from the trunk to the tip of the porch.
local function pavilion(ctx,p)
    local q,f=p.q,p.y
    -- Local +X points toward world +Z on the west porch, -Z on the east.
    local handed=q==1 and -1 or 1
    local offset=Vector3(0,0,p.shift)
    chunk(ctx,"walkways",p.name,.25,{-10,p.door-3,5.75},{10,f+7,22.5},false,function(b)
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
        if q~=1 then
            for _,x in ipairs({-3.5,3.25}) do
                b:Box(x,f,15,x+.25,f+.75,20.25,C.beam)
                b:Box(x,f+.75,15,x+.25,f+3.5,20.25,q==3 and C.paper or C.board)
                for z=15,20 do b:Box(x-.125,f+.75,z,x+.375,f+3.5,z+.25,C.beam) end
                b:Box(x-.125,f+2,15,x+.375,f+2.25,20.25,C.beam)
            end
        end
        -- Rear wall, luminous paper screens and a timber transom above the entry.
        b:Box(-3.5,f,20.25,3.5,f+.75,20.75,C.heartwood)
        b:Box(-3.5,f+.75,20.25,3.5,f+3.5,20.5,C.paper)
        for x=-3,3 do b:Box(x-.125,f+.75,20,x+.125,f+3.5,20.75,C.beam) end
        for _,h in ipairs({1.5,2.5,3.25}) do b:Box(-3.5,f+h,20,3.5,f+h+.25,20.75,C.beam) end
        for _,x in ipairs({-1.25,1}) do b:Box(x,f,14.5,x+.25,f+2.75,15,C.heartwood) end
        b:Box(-1.5,f+2.5,14.5,1.5,f+2.75,15,C.rail)
        columns(b,function(x,z,i,k)
            local u,v=abs(x)/4.9,abs(z-17.5)/4.5
            local d=max(u,v)
            if d>1 then return end
            local pitch=q==3 and (1-u)*(1-.45*v) or (1-d)^1.35
            local h=f+3.8+2.65*pitch+1.25*(u*v)^3
            span(b,i,k,h,h+.5,d>.88 and C.tileEdge or (floor(x*1.6)%3==0 and C.furrow or C.tile))
        end)
        b:Box(-.75,f+6.25,17.25,.75,f+6.75,17.75,C.tileEdge)
    end,offset,180-q*90)
end

local function pavers(x,z)
    local row=floor(z)
    local u=x+(row%2)*.75
    if u%1.5<.24 or z%1<.24 then return C.grout end
    return Noise.Hash2(floor(u/1.5),row)>.62 and C.paverLight or C.paver
end
local function medallion(x,z,radius)
    local r=sqrt(x*x+z*z)
    if r>radius then return end
    local a=sector(x,z)
    if abs(r-radius+.6)<.16 or abs(r-radius*.47)<.14 or r<.5 then return C.inlay end
    if r>radius*.54 and r<radius*.76 and abs(sin(a*4+(r/radius-.55)*5))<.16 then return C.inlay end
    return pavers(x,z)
end

local function landing(ctx)
    chunk(ctx,"perch","carved_dais",.25,{-5.75,23.75,PERCH_Z-5.75},{5.75,26,PERCH_Z+5.75},false,function(b)
        columns(b,function(x,z,i,k)
            local dz=z-PERCH_Z
            local r=sqrt(x*x+dz*dz)
            local m=medallion(x,dz,5.75)
            if not m then return end
            span(b,i,k,23.75+floor(r*.27)*.5,25.25,C.grout)
            span(b,i,k,25.25,25.75,(r>5 and floor(sector(x,dz)*18/pi)%3==0) and C.inlay or C.paver)
            span(b,i,k,25.75,26,m)
        end)
    end)
    chunk(ctx,"perch","high_bridge",.25,{-2.5,19,-22},{2.5,28,-5.75},false,function(b)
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
    chunk(ctx,"walkways","crown_arena",.25,{-8,30,-8},{14,32,8},false,function(b)
        columns(b,function(x,z,i,k)
            local m=medallion(x,z,8)
            if m then
                local r=sqrt(x*x+z*z)
                span(b,i,k,30+floor(r/3)*.25,31.5,C.heartwood)
                span(b,i,k,31.5,31.75,C.paver)
                span(b,i,k,31.75,32,m)
            elseif x>0 and abs(z)<1.75 then
                span(b,i,k,31.5,32,C.boardLight)
            end
        end)
    end)
    chunk(ctx,"base","moss_gate_steps",.25,{-3.25,-.75,-34},{3.25,2,-5.75},false,function(b)
        columns(b,function(x,z,i,k)
            local y=min(2,max(0,floor((z+26)/.75)*.25))
            local stone=pavers(x,z)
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

local function joinery(x,y,z)
    if x*x+z*z<6.35^2 then return true end
    if x*x+z*z<8.6^2 and y>=32 and y<37.5 then return true end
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
            local h=26+.25*min(24,floor(clamp((angle-.18)/.60)*25))
            if y>=h-.55 and y<h+3.4 then return true end
        end
    end
    if abs(x)<2.8 and z<0 and z>-22 then
        local h=bridgeHeight(z)
        if y>=h-.55 and y<h+3.5 then return true end
    end
    if x*x+(z-PERCH_Z)^2<6^2 and y>=25.875 and y<30 then return true end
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
        local cy=tip[2]+ry*.64
        local seed=#clouds+11
        clouds[#clouds+1]={tip[1],cy,tip[3],rx,ry,rz,warm}
        for bud=1,5 do
            local a=seed*1.17+bud*TAU/5
            local scale=.40+.15*Noise.Hash2(seed,bud)
            clouds[#clouds+1]={tip[1]+.63*rx*cos(a),cy+.17*ry*sin(a*2+.8),
                tip[3]+.66*rz*sin(a),rx*scale,ry*(scale+.13),rz*scale,
                bud==4 and not warm or (bud~=4 and warm)}
        end
    end
    local sw=main("southwest_bough","trunk",{-5.5,12.5,-2.75},{-8,13,-5.5},
        {-14.5,17.5,-12.75},{-19.25,23.5,-13.75},2.4,1.85,.45)
    local se=main("southeast_bough","trunk",{5.75,12.75,-2.5},{9,13,-3.5},
        {17,17.25,-8},{20,21.25,-11.5},2.3,1.8,.68)
    local nw=main("northwest_bough","trunk",{-5,15.5,3.75},{-8,16.25,7.75},
        {-12.25,23,13.5},{-18,28.25,15},2.4,1.8,.76)
    local ne=main("northeast_bough","trunk",{5,16.5,4.75},{8,16.75,9.5},
        {13.5,24.5,11},{18,28.75,15.5},2.3,1.8,.67)
    local south=main("south_perch_bough","perch",{-.5,16,-6.75},{-1.75,17.75,-12},
        {-.5,23.25,-18.5},{0,24.5,-24.5},2.25,2.15,.72)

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

    leafy(sw,.83,{-27,26,-12},{-35,30,-7},{-40.5,32,-8},11.25,5.4,10,true)
    leafy(sw,1,{-23,26,-20},{-25,30,-25},{-29,32.5,-27},12,5.5,10,false)
    leafy(sw,1,{-27,26,-15},{-28,33,-5},{-24,35.5,-1},13,6.1,12,false)
    leafy(sw,.84,{-17,29,-14},{-15,34,-17},{-13,36,-18.5},13,5.4,12,true)
    leafy(se,.95,{26,26,-13},{34,31,-9},{40,32,-7},11.85,5.2,10,false)
    leafy(se,1,{24,25,-19},{30,30,-22},{29.5,32,-25},11,5.7,12,true)
    leafy(se,1,{29,24,-15},{30,32,-3},{23,35,3},13,6.4,13,true)
    leafy(se,.88,{18,26,-16},{17,32,-18},{13,35,-17},12.5,5.8,11,false)
    leafy(nw,.80,{-24,28,14},{-34,31,13},{-37.5,32,13},12.2,5.5,12,false)
    leafy(nw,1,{-22,30,22},{-26,32,26},{-25,33,29},12,5.8,10.5,true)
    leafy(nw,.72,{-15,32,14},{-13,36,12},{-12,38.5,10},13,5.8,12,true)
    leafy(nw,.89,{-16,32,23},{-10,33,33},{-6,33,34},13,5.6,10,false)
    leafy(ne,.85,{25,29,14},{32,32,16},{38,32,14},12,5.5,12,true)
    leafy(ne,1,{21,31,22},{24,32,29},{21,33,31},13,5.4,11,false)
    leafy(ne,.72,{16,32,15},{16,35,14},{13,37.5,15},12,5.7,13,false)
    leafy(ne,.72,{13,33,15},{7,38,13},{-.5,39.65,9},13,5.6,12,true)
    leafy(ne,.9,{18,32,18},{10,34,25},{4,35.5,25},11,5.3,12,true)
    leafy(south,.68,{-6,25,-23},{-12,30,-32},{-13,32.5,-34.5},11,5,9.5,true)
    leafy(south,.81,{6,24,-25},{9,29,-33},{10,32,-34},11.5,5.4,10,false)
    addShoot(south,.83,{-2,23,-23},{-2.5,23.8,-25.5},{-2.75,24.5,-28},1.6,1.35)
    addShoot(south,.85,{1.75,23,-24},{3,24,-25},{3,24.5,-27.5},1.65,1.4)
    return branches,clouds
end
local function boughs(ctx)
    local branches,clouds=scaffold()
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
        end)
        local hook=at(branch.spine,branch.lantern)
        local x,y,z=hook[1],hook[2],hook[3]
        -- 琥珀灯笼体中心（六圈灯环 y-5.75..y-3.59），夜灯在这里补点光
        ctx.amber[#ctx.amber+1]=Vector3(x,y-4.67,z)
        chunk(ctx,"canopy","amber_"..branch.name,.25,{x-1.5,y-6,z-1.5},{x+1.5,y,z+1.5},true,function(b)
            b:Cylinder(x,z,.50,y-2,y-.75,C.beam)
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
            chunk(ctx,"canopy","leaf_cloud_"..ix.."_"..iz,.5,{x0,28,z0},{x0+tile,51,z0+tile},true,function(b)
                columns(b,function(x,z,i,k)
                    local detail=Noise.Value2(x*.70,z*.70,76)-.5
                    local patch=Noise.Value2(x*.21,z*.21,44)
                    local lower,upper=60,0
                    local hits={}
                    local floorY=x*x+z*z<11^2 and 38 or 29.5
                    for _,p in ipairs(near) do
                        local u,v=(x-p[1])/p[4],(z-p[3])/p[6]
                        local q=u*u+v*v
                        local chord=1-q+.10*detail
                        if chord>0 then
                            local center=p[2]+.75*(patch-.5)
                            local dy=p[5]*sqrt(chord)
                            local bottom,top=max(floorY,center-dy),center+dy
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
                                if y>floorY+1 and abs(y-h[3])<h[4] then dominant=nil; break end
                                local d=min(y-h[1],h[2]-y)
                                if not depth or d>depth then dominant,depth=h,d end
                            end
                        end
                        if dominant then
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
                    -- Fronds hang from pockets around the outer drip line.
                    -- Quantised tendrils taper to a single cell below broader cuffs.
                    local r=(x/43)^2+(z/39)^2
                    if r>.74 and lower<36 and j0<=j1 then
                        local fringe=Noise.Value2(x*.50,z*.50,119)
                        if fringe>.65 and Noise.Hash2(floor(x*2),floor(z*2))>.32 then
                            local drop=1+5*clamp((fringe-.65)/.27)+patch
                            span(b,i,k,max(28,lower-drop),min(upper,lower+.55),fringe>.80 and C.leafDeep or C.leafFern)
                        end
                    end
                end)
            end)
        end
    end end
end

-- Keep the meadow itself open. The small trees on the rim use the same
-- bark, leaf relief, ambient occlusion and camera fade as the home orchard.
local function gardens(ctx,scene)
    local foliage=require("ruins.HomeTrees")
    local field=ctx.field
    for i,p in ipairs({{-36,-18,4.4},{-40,9,5.2},{-28,30,3.6},{-8,36,4.3},
            {21,34,5},{38,15,4.2},{41,-11,3.8},{30,-30,4.7},{-32,-32,3.2}}) do
        local x,z,h=ctx.origin.x+p[1],ctx.origin.z+p[2],p[3]
        local y=field.Height(x,z)
        foliage.Tree(scene,x,y-.13,z,{h=h,r=.51*h,trunk=.19+.025*h,
            lean=.36,leanA=i*2.4,gold=i==3 or i==7,seed=729+i*37})
        ctx.gardenTrees[#ctx.gardenTrees+1]={x=x,y=y-.13,z=z,h=h,a=i*2.4}
    end
end

M.x = -720
M.z = 0
M.base = 6
M.origin = Vector3(M.x, M.base, M.z)

function M.DragonLandingPosition()
    return Vector3(M.x, M.base + 26, M.z + PERCH_Z)
end

function M.LandingPerchPosition()
    return Vector3(M.x, M.base + 26, M.z + PERCH_Z)
end

function M.EntrancePosition()
    return Vector3(M.x, M.base + 2.0, M.z - 13.5)
end

function M.Contains(x, z)
    local lx, lz = x - M.x, z - M.z
    return (lx/68)^2 + (lz/62)^2 < 1.0
end

function M.Ground(x, z, margin)
    return shore(x - M.x, z - M.z) >= (margin or 0)
end

function M.Height(x, z)
    local y = land(x - M.x, z - M.z)
    return M.base + (y or 0)
end

function M.Safe(x, y, z)
    local lx, lz = x - M.x, z - M.z
    -- Check perch
    if (lx)^2 + (lz - PERCH_Z)^2 < 6.0^2 and abs(y - (M.base + 26)) < 1.2 then
        return true
    end
    -- Check entrance
    if (lx)^2 + (lz + 13.5)^2 < 6.0^2 and abs(y - (M.base + 2.0)) < 1.2 then
        return true
    end
    -- Check ground
    local edge = shore(lx, lz)
    if edge < 2.0 then return false end
    local h = M.Height(x, z)
    return abs(y - h) < 0.6
end

function M.UpdateLight(ctx,dn)
    local day=floor(dn.day*64+.5)/64
    local night=floor(dn.nightK*64+.5)/64
    local dusk=floor(dn.dusk*64+.5)/64
    if ctx.day==day and ctx.night==night and ctx.dusk==dusk then return end
    ctx.day,ctx.night,ctx.dusk=day,night,dusk
    ctx.ground:SetShaderParameter("meadow_sun",Variant(day*(1-night)))
    local glow=Variant(.035+.39*(1-day)+.10*dusk*(1-night)+.32*night)
    for key,m in pairs(ctx.materials) do
        if key:match("^RuinsVoxel/") then m:SetShaderParameter("window_light",glow) end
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
        local y,_,wet=land(x,z)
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

function M.ReflectionPool(ctx,eye)
    local w=ctx.water
    local z=max(-48,min(6,eye.z-w.z))
    local side=eye.x<w.x and -1 or 1
    local x=side*(14.5-.13*z+2*sin(.13*z+side))
    w.centreX,w.centreZ=x,z
    w.level=waterCourse(x,z)-.055
    return w
end

---@param world VoxelPhysicsWorld
---@param scene Scene
---@param origin? Vector3 island-local (0,0,0) in the caller's world
function M.Build(world,scene,origin)
    assert(world and scene,"TreeIsland.Build requires the scene and its VoxelPhysicsWorld")
    local ctx={world=world,origin=origin or Vector3(0,0,0),chunks={},pending={},materials={},bank=setupPalette(world),
        amber={},canopyHooks={},gardenTrees={}}
    meadow(ctx,scene)
    bedrock(ctx)
    roots(ctx)
    stairCollision(ctx)
    ctx.stairRamps=stairRamps(ctx)
    -- 注册踏面查询：图上四层旋梯靠脚底高度分辨，坐标按本次构建的原点换算。
    StairAssist.Register("tree", function(x, z, y)
        local localY = stairTreadY(x - ctx.origin.x, z - ctx.origin.z, y - ctx.origin.y)
        if localY == nil then return nil end
        local worldY = ctx.origin.y + localY
        if abs(y - worldY) < 2.5 then return worldY end
        return nil
    end)
    trunk(ctx)
    terrace(ctx,false)
    terrace(ctx,true)
    for _,p in ipairs(PORCHES) do pavilion(ctx,p) end
    landing(ctx)
    crown(ctx,boughs(ctx))
    finishChunks(ctx)
    stairFinish(ctx,scene)
    streamSurface(ctx,scene)
    gardens(ctx,scene)
    ctx.perch=ctx.origin+Vector3(0,26,PERCH_Z)
    ctx.entrance=ctx.origin+Vector3(0,2,-13.5)
    ctx.arena=ctx.origin+Vector3(0,32,0)
    return ctx
end
return M
