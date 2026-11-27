local Terrain = require("ruins.RuinsTerrain")
local Noise = require("ruins.Noise")
local GroundContact = require("ruins.GroundContact")
local checkpoint = require("ruins.BuildScheduler").Checkpoint
local floor,ceil,abs,min,max=math.floor,math.ceil,math.abs,math.min,math.max
local function clamp(t) return min(1,max(0,t)) end
local Meadow={}

-- Bake the mask and grass sampling field from the same half-metre terrain
-- columns as the collidable crag. Row zero faces +Z in RuinsGround.
-- Half-metre samples are centred on the solid crag columns, including the
-- channel bed. Contact seeds are taken from the actual near-ground joinery.
function Meadow.BakeContact(ctx)
    local w,h,step=280,260,.5
    local o=ctx.origin
    local firstX,firstZ=-70+.25,65-.25
    local base,unit=o.y-8,.125
    local height,distance={},{}
    for z=0,h-1 do checkpoint(); for x=0,w-1 do
        local k=1+x+w*z
        height[k]=ctx.field.Height(o.x+firstX+x*step,o.z+firstZ-z*step)
        distance[k]=8
    end end
    for _,c in ipairs(ctx.pending) do
        if not c.visual and not c.name:match("^crag_") and c.lo[2]<6 and c.hi[2]>-2 then
            local b=c.brush
            for z=max(0,ceil((firstZ-c.hi[3])/step)),min(h-1,floor((firstZ-c.lo[3])/step)) do
                for x=max(0,ceil((c.lo[1]-firstX)/step)),min(w-1,floor((c.hi[1]-firstX)/step)) do
                    local k=1+x+w*z
                    local dx,dz=firstX+x*step-c.x,firstZ-z*step-c.z
                    local i=floor((dx*c.co-dz*c.si)/c.size)
                    local l=floor((dx*c.si+dz*c.co)/c.size)
                    if i>=0 and i<b.nx and l>=0 and l<b.nz then
                        local soil=height[k]-o.y-c.y
                        for j=max(0,floor(soil/c.size)),min(b.ny-1,floor((soil+.45)/c.size)) do
                            if b.grid:IsSolid(i,j,l) then distance[k]=0;break end
                        end
                    end
                end
            end
        end
    end
    -- Two chamfer sweeps extend contact onto the meadow beside each footprint.
    for _,dir in ipairs({1,-1}) do
        local start,stop=dir==1 and 1 or h-2,dir==1 and h-2 or 1
        for z=start,stop,dir do
            checkpoint()
            for x=dir==1 and 1 or w-2,dir==1 and w-2 or 1,dir do
                local k=1+x+w*z
                distance[k]=min(distance[k],distance[k-dir]+step,distance[k-w*dir]+step,
                    distance[k-(w+1)*dir]+.7071,distance[k-(w-1)*dir]+.7071)
            end
        end
    end
    local image=Image:new()
    image:SetSize(w,h,3)
    for z=0,h-1 do
        checkpoint()
        for x=0,w-1 do
            local k=1+x+w*z
            local shade=clamp(1-distance[k]/1.8)
            GroundContact.EncodeHeight(image,x,z,height[k],base,unit,floor(255*shade*shade+.5))
        end
    end
    assert(GroundContact.SetRegion("c",image,o.x+firstX,o.z+firstZ,2,base,unit),"tree contact texture upload")
    GroundContact.Register(ctx.ground,"c")
end

function Meadow.Build(ctx,scene,surface,shore,waterCourse,perchZ,perchRadius)
    local half,step=64,.5
    local dim=half*2/step
    local o=ctx.origin
    local image=Image:new()
    image:SetSize(dim,dim,4)
    local heights,density={},{}
    local height=Image:new()
    height:SetSize(dim+1,dim+1,3)
    -- Adjacent grass cells share their corner elevations and the Terrain heightmap.
    -- Keep two rows; nil means there is no land at that corner.
    local function sampleRow(row, out)
        local z=half-row*step
        for col=0,dim do
            local vertex=surface(col*step-half,z)
            out[col]=vertex
            height:SetPixelInt(col,row,floor(((vertex or -4)+4)*16))
        end
    end
    local north,south={},{}
    sampleRow(0,north)
    for row=0,dim-1 do
        checkpoint()
        sampleRow(row+1,south)
        local z=half-(row+.5)*step
        for col=0,dim-1 do
            local x=(col+.5)*step-half
            local y,wet,_,edge=surface(x,z)
            if y then
                local path=((abs(x)<3.25 and z<0 and z>perchZ) or x*x+(z-perchZ)^2<perchRadius^2) and 1 or 0
                local dirt=clamp((Noise.Value2(x*.13,z*.13,201)-.51)*1.8)
                local rock=wet and 1 or clamp(1-edge/2.5)
                local grass=0
                if not wet and path==0 and edge>1 and x*x+z*z>15^2 then
                    grass=Terrain.MeadowDensity(x,z,dirt)*(1-rock)
                    local _,bank=waterCourse(x,z)
                    if (bank and bank>0 and bank<2.5) or (abs(x)<6.25 and abs(x)>3.25 and z< -16 and z> -38) then
                        grass=max(grass,.96)
                    end
                end
                local key=1+col+dim*row
                if grass>0 and (north[col]~=y or north[col+1]~=y or south[col]~=y or south[col+1]~=y) then grass=0 end
                heights[key],density[key]=o.y+y,grass
                image:SetPixelInt(col,row,(path*255) | (floor(dirt*255)<<8) |
                    (floor(rock*255)<<16) | (floor(grass*255)<<24))
            else image:SetPixelInt(col,row,0) end
        end
        north,south=south,north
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
    function field.FireflyHeight(x,z)
        local _,bank=waterCourse(x-o.x,z-o.z)
        if not bank or bank<.5 or bank>3.6 or abs(x-o.x)<3.3 then return nil end
        local h=heights[key(x,z)]
        if h and shore(x-o.x,z-o.z)>2 then return h end
    end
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

return Meadow
