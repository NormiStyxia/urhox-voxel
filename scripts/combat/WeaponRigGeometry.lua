-- Voxel meshes owned by a weapon rig. Construction runs on setup or a geometry
-- change; animation only reads the resulting pools and moves their nodes.
local Builder=require('combat.WeaponBuilder')
local Catalog=require('combat.WeaponCatalog')
local Geometry={}
Geometry.WHITE_PALETTE=174 -- reserved weapon bank, adjacent to accent slot 175
Geometry.SWORD_LENGTH,Geometry.SWORD_WIDTH=1.25,1.3 -- visual scale only
local SWORD_LENGTH,SWORD_WIDTH=Geometry.SWORD_LENGTH,Geometry.SWORD_WIDTH

function Geometry.Dispose(world,effect)
    if effect then world:RemoveVolume(effect.volume);effect.material:Dispose() end
end

function Geometry.DisposePool(world,pool)
    if not pool then return end
    for _,effect in ipairs(pool) do Geometry.Dispose(world,effect) end
end

function Geometry.DisposeFlights(world,flights)
    if not flights then return end
    for _,mesh in ipairs(flights) do
        Geometry.Dispose(world,mesh)
        mesh.root:Remove()
    end
end

function Geometry.ScaleSword(node,minimum)
    node.scale=Vector3(SWORD_WIDTH,SWORD_LENGTH,1)
    node.position=Vector3(minimum.x*SWORD_WIDTH,minimum.y*SWORD_LENGTH,minimum.z)
end

function Geometry.Effect(world,w,h,name,kind,opaqueColor)
    local vol=world:CreateVolume(w,h,1,Catalog.VOXEL_SIZE,Vector3.ZERO,Quaternion())
    local grid=vol:GetGrid()
    for y=0,h-1 do for x=0,w-1 do
        if kind~='socket' or x==1 or y==1 then
            grid:SetSolid(x,y,0,true)
            local white=kind=='blade' or (kind=='band' and x>=1 and x<w-1) or (kind=='socket' and x==1 and y==1)
            grid:SetVoxelMaterial(x,y,0,white and Geometry.WHITE_PALETTE or Builder.TRAIL_PALETTE)
        end
    end end
    vol.destructible=false;vol.evictable=false;vol.collisionMask=0;vol.collisionLayer=0
    -- Solid pixel ribbons/charge grains do not accumulate alpha where the blade
    -- fans around its root. Only silhouettes and the event flash are translucent.
    local opaque=kind=='band' or kind=='particle'
    local material=opaque and world:GetPaletteMaterial():Clone(name) or Builder.FadeMaterial(world,name)
    if opaque then
        local technique=material:GetTechnique(0):Clone(name..'Technique')
        technique:RemovePass('shadow')
        material:SetTechnique(0,technique)
        material:SetShaderParameter('VoxelJitter',Variant(0.0))
        material:SetShaderParameter('MatDiffColor',opaqueColor)
    end
    vol.material=material;vol:RebuildGeometry()
    local node=vol:GetNode();node.enabled=false;node.temporary=true;node.name=name
    return {volume=vol,node=node,material=material,position=Vector3(),rotation=Quaternion(),
        xAxis=Vector3(),yAxis=Vector3(),zAxis=Vector3(),offset=Vector3()}
end

function Geometry.BuildSilhouettes(world,weapon,blueprint,pool)
    Geometry.DisposePool(world,pool)
    local b=blueprint.bounds
    for i=1,2 do
        local d=b.dimensions
        local volume=world:CreateVolume(d[1],d[2],d[3],Catalog.VOXEL_SIZE,Vector3.ZERO,Quaternion())
        local grid=volume:GetGrid()
        for _,cell in ipairs(blueprint.geometry.cells) do
            local x,y,z=cell.x-b.gridMin[1],cell.y-b.gridMin[2],cell.z-b.gridMin[3]
            grid:SetSolid(x,y,z,true);grid:SetVoxelMaterial(x,y,z,Builder.TRAIL_PALETTE)
        end
        volume.destructible=false;volume.evictable=false;volume.collisionMask=0;volume.collisionLayer=0
        local material=Builder.FadeMaterial(world,'WeaponAfterimage_'..weapon..'_'..i)
        volume.material=material;volume:RebuildGeometry()
        local node=volume:GetNode();node.enabled=false;node.temporary=true
        pool[i]={volume=volume,node=node,material=material}
        if weapon=='sword' then node.scale=Vector3(SWORD_WIDTH,SWORD_LENGTH,1) end
    end
end

function Geometry.BuildRevealLayers(world,pivot,bp,weapon)
    ---@type table[][]
    local groups={{},{},{},{},{},{}}
    local b=bp.bounds
    for _,cell in ipairs(bp.geometry.cells) do
        local index=math.min(6,math.floor((cell.y-b.gridMin[2])/b.dimensions[2]*6)+1)
        groups[index][#groups[index]+1]=cell
    end
    local layers={}
    for i=1,6 do
        local layer=Builder.VisualVolume(world,pivot,bp,groups[i],'WeaponReveal_'..weapon..i)
        if weapon=='sword' then Geometry.ScaleSword(layer.node,layer.minimum) end
        layers[i]=layer
    end
    return layers
end

function Geometry.BuildNockedArrow(world,pivot,bp)
    local arrow=Builder.NockedArrow(bp)
    local nocked=Builder.VisualVolume(world,pivot,bp,arrow,'BowNockedArrow')
    local tip=0
    for _,cell in ipairs(arrow) do tip=math.max(tip,(cell.z+.5)*Catalog.VOXEL_SIZE) end
    return nocked,tip,arrow
end

function Geometry.BuildBowStrings(world,pivot,bp,strings)
    for i=1,2 do
        local mesh=Builder.VisualVolume(world,pivot,bp,{{x=0,y=0,z=0,channel='accent'}},'BowString_'..i)
        strings[i]=mesh
    end
end

-- Publish each scene-owned root to the rig as its arrow becomes available.
function Geometry.BuildFlightArrows(scene,world,bp,arrow,tip,flights)
    for i=1,12 do
        local root=scene:CreateChild('BowFlight_'..i)
        local mesh=Builder.VisualVolume(world,root,bp,arrow,'BowFlightGeometry_'..i)
        mesh.root,mesh.tip=root,tip
        mesh.node.position=mesh.minimum-Vector3(0,0,tip)
        root.enabled=false;mesh.node.enabled=true
        flights[i]=mesh
    end
end

return Geometry
