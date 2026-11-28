-- -validate-test only. No terrain generation, proximity or save edits are needed
-- to exercise native scene parenting, drawable flags and the production camera.
local V=_G.V
V.atFrame(3,function()
    local scene=Scene()
    scene:CreateComponent('Octree')
    local world=scene:CreateComponent('VoxelPhysicsWorld')
    local player=require('ruins.NomiController').New(scene,world,Vector3(0,1,0),0)
    player.aimMask=0xffffffff & ~2 -- same exclusion as the scene controller
    local rig=require('combat.WeaponRig').New(scene,world,player)
    local companion={position=Vector3(1,1,1),heading=20}
    local original=rig.active
    local function frame(dt,open)
        player:CameraNode().worldPosition=Vector3(0,3,-4)
        player:Camera().fov=55
        rig:Update(dt)
        player:UpdateCompanionCamera(dt,open and companion or nil,.6)
        rig:SetPresentationHidden(open or player.companionShot~=nil)
    end
    local function hasDrawable(weapon)
        local entry=rig.entries[weapon]
        if entry.mesh.volume and entry.mesh.node.enabled then return true end
        for _,g in ipairs(entry.pivot:GetComponents('CustomGeometry',true)) do
            if g.enabledEffective then return true end
        end
        for _,layer in ipairs(rig.layers[weapon]) do if layer.node.enabled then return true end end
        return false
    end
    V.assert(#player.bodyMeshes>0,'native player body present')
    for _,weapon in ipairs({'sword','bow'}) do
        rig:SetActive(weapon);rig:SetPose('back')
        -- Imported meshes upload in batches (the iron sword takes 68 steps).
        for _=1,240 do
            rig:Update(.02)
            if rig.visualState=='hang' and hasDrawable(weapon) then break end
        end
        V.assert(hasDrawable(weapon),weapon..' visible on back')
        rig:SetPose('hand');rig:Update(.02)
        rig:SetPresentationHidden(true)
        frame(.25,true)
        V.assert(not player.bodyMeshes[1].enabled and not hasDrawable(weapon),weapon..' hidden on entry')
        frame(.125,false)
        V.assert(player.companionShot~=nil and not hasDrawable(weapon),weapon..' hidden during return')
        frame(.125,true)
        V.assert(not hasDrawable(weapon),weapon..' stays hidden on reopen')
        frame(.25,false)
        V.assert(player.bodyMeshes[1].enabled and hasDrawable(weapon) and rig.pose=='hand',weapon..' restored after return')
    end
    rig:SetActive(original)
    rig:Dispose()
    scene:RemoveAllChildren()
end)
