-- Standalone preview / native grid smoke test. The active game does not import this entry.
local Island = require("ruins.TreeIsland")
---@type Scene
local scene
function Start()
    scene = Scene()
    scene:CreateComponent("Octree")
    local world=scene:CreateComponent("VoxelPhysicsWorld")
    local ctx=Island.Build(world,scene)
    local occupied,capacity,visual,largest=0,0,0,0
    for _,c in ipairs(ctx.chunks) do
        local v=c.volume
        local dims=v:GetGrid():GetDimensions()
        assert(dims.x==c.nx and dims.y==c.ny and dims.z==c.nz)
        largest=math.max(largest,dims.x,dims.y,dims.z)
        assert(largest<=256 and v:GetPaletteBank()==ctx.bank)
        assert(v:GetGrid():GetSolidCount()==c.solids and c.solids>0)
        assert(v:IsCollidable()~=c.visual)
        if c.visual then assert(v.collisionMask==0); visual=visual+1 end
        occupied=occupied+c.solids
        capacity=capacity+c.nx*c.ny*c.nz
    end
    -- The world registry can include empty/removed slots. Identify every physical
    -- contributor by its stable id and check that it is present exactly once.
    local simulated={}
    local slots=world:GetVolumeCount()
    local active=0
    for i=0,slots-1 do
        local v=world:GetVolume(i)
        if v and v:GetGrid():GetSolidCount()>0 then
            local id=v:GetVolumeId()
            assert(not simulated[id],"duplicate id in world registry")
            simulated[id]=true
            active=active+1
        end
    end
    print(("TreeIsland registry: %d slots, %d nonempty, %d generated"):format(slots,active,#ctx.chunks))
    for _,c in ipairs(ctx.chunks) do
        assert(c.visual or simulated[c.volume:GetVolumeId()],"missing physical volume "..c.name)
    end
    print(("TreeIsland native: %d volumes, %d visual, %d occupied / %d cells, max axis %d")
        :format(#ctx.chunks,visual,occupied,capacity,largest))
    local zone=scene:CreateChild("Zone"):CreateComponent("Zone")
    zone.boundingBox=BoundingBox(Vector3(-240,-240,-240),Vector3(240,240,240))
    zone.ambientColor=Color(.58,.60,.63)
    zone.fogColor=Color(.69,.83,.92)
    local sun=scene:CreateChild("Sun")
    sun.rotation=Quaternion(50,38,0)
    local light=sun:CreateComponent("Light")
    light.lightType=LIGHT_DIRECTIONAL
    light.castShadows=true
    light.shadowCascade=CascadeParameters(30,75,160,0,.8)
    local node=scene:CreateChild("Camera")
    node.position=Vector3(-64,39,-134)
    node:LookAt(Vector3(0,8,0))
    renderer:SetViewport(0,Viewport:new(scene,node:CreateComponent("Camera")))
end
