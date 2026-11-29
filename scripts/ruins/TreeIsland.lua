-- 苍翠神木空岛. All dimensions are metres, +Y up. From the perch, look along +Z.
-- Build(world, scene [, origin]) returns the physical & decorative volume manifest.
-- Scene owns the volumes via its VoxelPhysicsWorld. The standalone prototype is centred at zero.
local Layout = require("ruins.TreeIslandLayout")
local Voxels = require("ruins.TreeIslandVoxels")
local Ground = require("ruins.TreeIslandGround")
local Walkways = require("ruins.TreeIslandWalkways")
local Inn = require("ruins.TreeIslandInn")
local Canopy = require("ruins.TreeIslandCanopy")
local Lift = require("ruins.TreeIslandLift")
local WarmLights = require("ruins.WarmLights")
local Meadow = require("ruins.TreeMeadow")
local Scheduler = require("ruins.BuildScheduler")
local abs, floor, sin, cos, max = math.abs, math.floor, math.sin, math.cos, math.max
local M = {}

M.Burning = require('ruins.TreeIslandBurning')
M.SetBurning, M.IsBurning = M.Burning.SetBurning, M.Burning.IsBurning

M.palette, M.C = Voxels.palette, Voxels.C
M.PORCHES, M.StairRise = Layout.PORCHES, Layout.stair
M.GUEST_Y, M.ARENA_Y, M.PERCH_Y = Layout.GUEST_Y, Layout.ARENA_Y, Layout.PERCH_Y
M.LiftAction, M.UseLift, M.UpdateLift = Lift.LiftAction, Lift.UseLift, Lift.UpdateLift
M.MeadowSpots, M.ReflectionPool = Ground.MeadowSpots, Ground.ReflectionPool

M.x = -720
M.z = 0
M.base = 6
M.origin = Vector3(M.x, M.base, M.z)

function M.DragonLandingPosition()
    return Vector3(M.x, M.base + Layout.PERCH_Y, M.z + Layout.PERCH_Z)
end

function M.LandingPerchPosition()
    return Vector3(M.x, M.base + Layout.PERCH_Y, M.z + Layout.PERCH_Z)
end

function M.GuestRoomPosition()
    return Vector3(M.x, M.base + M.GUEST_Y + 0.1, M.z - 8)
end

function M.EntrancePosition()
    local ez = -28.0
    local ey = M.Height(M.x, M.z + ez) + 0.05
    return Vector3(M.x, ey, M.z + ez)
end

function M.Contains(x, z, origin)
    local lx, lz = x - (origin and origin.x or M.x), z - (origin and origin.z or M.z)
    return (lx/68)^2 + (lz/62)^2 < 1.0
end

function M.Ground(x, z, margin)
    return Ground.shore(x - M.x, z - M.z) >= (margin or 0)
end

function M.Height(x, z)
    local lx,lz=x-M.x,z-M.z
    if lx^2+(lz-Layout.PERCH_Z)^2<Layout.PERCH_RADIUS^2 or (abs(lx)<2.5 and lz>=Layout.PERCH_Z+4 and lz<=-32) then
        return M.base+Layout.PERCH_Y
    end
    if abs(lx)<3.25 and lz>=-32 and lz< -5.75 then return M.base+Layout.gateStep((floor(lz*4)+.5)*.25) end
    local y = Ground.surface(lx,lz)
    return M.base + (y or 0)
end

function M.Safe(x, y, z)
    local lx, lz = x - M.x, z - M.z
    if lx^2+(lz-Layout.PERCH_Z)^2<Layout.PERCH_RADIUS^2 then
        return abs(y-(M.base+Layout.PERCH_Y))<.6
    end
    -- 入口保护：山门石径落点
    if lx*lx + (lz + 28.0)^2 < 16.0 then
        return abs(y - M.Height(x, z)) < 1.5
    end
    -- Check ground
    local edge = Ground.shore(lx, lz)
    if edge < 2.0 then return false end
    local h = M.Height(x, z)
    return abs(y - h) < 0.8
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
    local id=ctx.bank*256+Voxels.C.honey
    ctx.world:SetPaletteEntryPBR(id,.32,0,.60,Color(1,.675,.22,.42+1.5*max(night,.6*dusk*(1-day))))
end
-- 夜灯布局用的几何查询（岛局部米坐标）
M.GalleryHeight=Layout.galleryHeight
M.SummitRadius=Layout.summitRadius
M.BridgeHeight=Layout.bridgeHeight
M.Approach=Layout.approach
M.Joinery=Layout.joinery
M.Land=Ground.land
M.WaterCourse=Ground.waterCourse
M.PERCH_Z=Layout.PERCH_Z
-- 从 (x,z) 沿 (dx,dz) 前进，返回高度 y 处第一次碰到主干树皮的位置（与 trunk() 同一解析式）
function M.BarkHit(x,z,dx,dz,y)
    local sx,sz=.9*sin(.16*y)-.42*cos(.29*y),.65*sin(.18*y-.6)
    local radius=7.42+.22*sin(.29*y)+6.35*Layout.clamp(1-max(0,y)/8)^1.8
    for _=1,400 do
        local u,v=x-sx,z-sz
        local a=math.atan(u,-v)
        local grain=sin(12*a+.16*y+1.2*sin(3*a-.1*y))
        local burr=Layout.clamp(1-abs(y-14)/4)*max(0,cos(2*a-.5))^8+Layout.clamp(1-abs(y-22)/4)*max(0,cos(3*a+1.4))^8
        local outer=radius+.32*grain+.58*burr
        if u*u+v*v<outer^2 then return x,z end
        x,z=x+dx*.05,z+dz*.05
    end
    return x,z
end

---@param world VoxelPhysicsWorld
---@param scene Scene
---@param origin? Vector3 island-local (0,0,0) in the caller's world
function M.Build(world,scene,origin,buildIds)
    assert(world and scene,"TreeIsland.Build requires the scene and its VoxelPhysicsWorld")
    local ctx={world=world,buildIds=buildIds,origin=origin or Vector3(0,0,0),chunks={},pending={},
        materials={},roomMaterials={},detailRooms={},sashBoxes={},sashes={},
        contains=M.Contains,
        bank=Voxels.setupPalette(world),amber={},canopyHooks={},gardenTrees={}}

    -- Submit physical grids in their original ownership order, then decorations.
    Ground.Build(ctx,scene)
    local exteriorTread=Walkways.BuildCollision(ctx)
    Canopy.BuildTrunk(ctx)
    Lift.BuildFrame(ctx)
    Walkways.BuildExterior(ctx)
    Inn.BuildFront(ctx)
    Walkways.BuildTerraces(ctx)
    Inn.BuildLodges(ctx)
    Walkways.BuildLanding(ctx)
    Canopy.BuildCrown(ctx)
    Meadow.BakeContact(ctx)
    Inn.BuildDetails(ctx)

    -- Material binding and overlap trimming precede mesh finishes and proxy bodies.
    Voxels.finishChunks(ctx,scene)
    Lift.Activate(ctx)
    Inn.FitCollision(ctx)
    Walkways.FinishStairs(ctx,scene)
    Inn.BuildCorbels(ctx,scene)
    Ground.BuildStreamSurface(ctx,scene)
    Ground.PlantGardens(ctx,scene)
    ctx.perch=ctx.origin+Vector3(0,Layout.PERCH_Y,Layout.PERCH_Z)
    ctx.entrance=ctx.origin+Vector3(0,Layout.PERCH_Y,Layout.ARRIVAL_Z)
    ctx.arena=ctx.origin+Vector3(0,Layout.ARENA_Y,0)
    Walkways.RegisterTreads(ctx,exteriorTread)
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
