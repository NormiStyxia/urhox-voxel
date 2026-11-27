-- Shared planar water capture, including its render target and refresh policy.
local Mirror={DefaultLevel=-.375}
local floor,sqrt=math.floor,math.sqrt
local MIRROR_VIEW = 0x08000000
-- The mirror keeps direct sun lighting but must not prepare the sun shadow map.
-- The generated Lua metadata leaves this enum nil; UrhoXRuntime registers 2.
local MIRROR_VIEW_FLAGS = rawget(_G, 'VO_DISABLE_SHADOWS') or 2
local mirror
local mirrorTiers={
    high={size=640,hz=24,idleSeconds=.5,moveMetres=.025},
    medium={size=448,hz=16,idleSeconds=.5,moveMetres=.025},
    low={size=288,hz=6,idleSeconds=2,moveMetres=.10},
}
function Mirror.Release()
    if not mirror then return end
    if mirror.surface then mirror.surface:SetNumViewports(0) end
    local owner=mirror.owner
    if owner.spring then
        owner.spring:SetShaderParameter('mirror_weight',Variant(0.0))
        if mirror.bindingAttempted then owner.spring:SetSurfaceTexture('mirror_color',nil) end
    end
    if mirror.node then mirror.node:Remove() end
    if mirror.skybox then mirror.skybox.viewMask=mirror.skybox.viewMask | MIRROR_VIEW end
    if mirror.texture then mirror.texture:Dispose() end
    mirror=nil
end

---@param scene Scene
local function createReflection(r,scene,skybox,w,h)
    local owner=r.owner
    r.texture=Texture2D:new()
    r.texture:SetNumLevels(1)
    r.texture:SetSRGB(false)
    if not r.texture:SetSize(w,h,Graphics:GetRGBAFloat16Format(),TEXTURE_RENDERTARGET) then return false end
    r.texture:SetFilterMode(FILTER_BILINEAR)
    r.texture:SetAddressMode(COORD_U,ADDRESS_CLAMP)
    r.texture:SetAddressMode(COORD_V,ADDRESS_CLAMP)
    r.surface=r.texture:GetRenderSurface()
    if not r.surface then return false end
    r.node=scene:CreateChild('HomeSpringMirror')
    local camera=r.node:CreateComponent('Camera')
    r.camera=camera
    camera.useReflection=true
    camera.reflectionPlane=Plane(Vector3.UP,Vector3(owner.x,owner.base+(owner.level or Mirror.DefaultLevel),owner.z))
    camera.useClipping=true
    camera.clipPlane=Plane(Vector3.UP,Vector3(owner.x,owner.base+(owner.level or Mirror.DefaultLevel)-.06,owner.z))
    camera.autoAspectRatio=false
    -- A single reserved bit selects ordinary world drawables. Sky stays in the
    -- Zone's time-sliced cube; transparent black represents a miss in this view.
    camera.viewMask=MIRROR_VIEW
    if skybox and (skybox.viewMask & MIRROR_VIEW)~=0 then
        r.skybox=skybox
        skybox.viewMask=skybox.viewMask & ~MIRROR_VIEW
    end
    r.view=Viewport:new(scene,camera)
    r.view.drawDebug=false
    local forward=cache:GetResource('XMLFile','RenderPaths/Forward.xml')
    if not forward then return false end
    r.view:SetRenderPath(forward)
    -- Opaque and alpha-tested voxel/leaf geometry plus actual local lights.
    -- Exclude transparent passes (including their scene-colour copies) and post FX.
    local path=r.view:GetRenderPath()
    local hasBase=false
    for i=path:GetNumCommands()-1,0,-1 do
        local cmd=path:GetCommand(i)
        if cmd.type==CMD_CLEAR then
            cmd.useFogColor=false
            cmd.clearColor=Color(0,0,0,0)
        elseif cmd.type==CMD_SCENEPASS and cmd.pass=='base' then
            hasBase=true
        elseif cmd.type~=CMD_FORWARDLIGHTS then
            path:RemoveCommand(i)
        end
    end
    if not hasBase then return false end
    r.surface:SetUpdateMode(SURFACE_MANUALUPDATE)
    r.surface:SetViewport(0,r.view)
    r.bindingAttempted=true
    return owner.spring:SetSurfaceTexture('mirror_color',r.texture)
end

-- On the banks, aim the capture at the pool independently of camera yaw. A
-- stationary player can turn right around using the same projective texture.
---@param dt number
---@param scene Scene
---@param source Camera
function Mirror.Update(dt,scene,source,tier,skybox,owner)
    if mirror and mirror.owner~=owner then Mirror.Release() end
    if not owner.spring then return end
    if not owner.planarReflectionEnabled then Mirror.Release(); return end
    if not owner.poolBounds then
        owner.poolBounds=BoundingBox(Vector3(owner.x-18.5,owner.base+(owner.level or Mirror.DefaultLevel)-.08,owner.z-21),
            Vector3(owner.x+5,owner.base+(owner.level or Mirror.DefaultLevel)+.08,owner.z+2.5))
    end
    local node=source.node
    local pos=node.worldPosition
    local beyondRange=(pos.x-owner.x)^2+(pos.z-owner.z)^2>110^2
    if mirror then
        -- A failed allocation follows the same lifetime as a live capture.
        -- Crossing back inside resets the grace period even with the pool offscreen.
        mirror.farSeconds=beyondRange and ((mirror.farSeconds or 0)+dt) or 0
        if mirror.farSeconds>=1 then Mirror.Release(); return end
    end
    if pos.y<=owner.base+(owner.level or Mirror.DefaultLevel) or beyondRange or source.viewMask & MIRROR_VIEW==0
        or source.frustum:IsInsideFast(owner.poolBounds)==OUTSIDE then
        if mirror and mirror.queued then
            mirror.queued,mirror.weight,mirror.elapsed=false,0,1
            owner.spring:SetShaderParameter('mirror_weight',Variant(0.0))
        end
        return
    end
    local profile=mirrorTiers[tier] or mirrorTiers.medium
    local sw,sh=graphics:GetWidth(),graphics:GetHeight()
    if sw<=0 or sh<=0 then return end
    local scale=math.min(.5,profile.size/math.max(sw,sh))
    local w,h=math.max(1,floor(sw*scale+.5)),math.max(1,floor(sh*scale+.5))
    if not mirror or mirror.w~=w or mirror.h~=h then
        Mirror.Release()
        mirror={owner=owner,w=w,h=h,elapsed=1,weight=0}
        local ok,ready=pcall(createReflection,mirror,scene,skybox,w,h)
        if not ok or not ready then
            Mirror.Release()
            mirror={owner=owner,w=w,h=h,failed=true}
            print('HomeSpring: local reflection unavailable; using Zone environment ('..tostring(ready)..')')
        end
    end
    local r=mirror
    if r.failed then return end
    if owner.level and r.level~=owner.level then
        r.level=owner.level
        local plane=Vector3(owner.x,owner.base+r.level,owner.z)
        r.camera.reflectionPlane=Plane(Vector3.UP,plane)
        r.camera.clipPlane=Plane(Vector3.UP,plane-Vector3(0,.06,0))
        r.elapsed,r.queued=1,false
    end
    if r.queued and r.weight<1 then
        r.weight=math.min(1,r.weight+dt/.22)
        owner.spring:SetShaderParameter('mirror_weight',Variant(r.weight))
    end
    r.elapsed=r.elapsed+dt
    local interval=1/profile.hz
    if r.elapsed<interval then return end
    local centre=Vector3(owner.x+(owner.centreX or -7.5),owner.base+(owner.level or Mirror.DefaultLevel),owner.z+(owner.centreZ or -5.25))
    local distance=sqrt((pos.x-centre.x)^2+(pos.z-centre.z)^2)
    local aim=math.max(0,math.min(1,(distance-5)/6))
    aim=aim*aim*(3-2*aim)
    local direction=aim==1 and (centre-pos):Normalized() or node.worldDirection
    -- Refresh still views for changing foliage and light. On low, wait up to
    -- two seconds and ignore small movements of the camera between captures.
    if r.queued and r.elapsed<profile.idleSeconds and (pos-r.eye):LengthSquared()<profile.moveMetres^2
        and direction:DotProduct(r.forward)>.9998 and source.fov==r.fov and source.zoom==r.zoom then return end
    r.elapsed=r.elapsed%interval
    local c=r.camera
    r.node:SetWorldTransform(pos,node.worldRotation)
    if aim>0 then
        r.node:SetWorldDirection((centre-pos):Normalized())
        if aim<1 then r.node.worldRotation=node.worldRotation:Slerp(r.node.worldRotation,aim) end
    end
    -- A queued reflection is a second scene view. Reusing the main flags here
    -- makes its Forward/base pass prepare the directional shadow map again and
    -- lets the view order move the map under the primary camera. Keep direct
    -- illumination in the reflection while excluding only shadow-map work.
    c.viewOverrideFlags=(source.viewOverrideFlags or 0) | MIRROR_VIEW_FLAGS
    -- Keep a guard band around the near shore even as waves displace the sample.
    c.fov,c.zoom,c.aspectRatio=source.fov,source.zoom/(1.36+.39*aim),sw/sh
    c.nearClip,c.farClip=source.nearClip,math.min(145,source.farClip,(pos-centre):Length()+38)
    c.lodBias=.8
    local sy=.5*c.zoom/math.tan(math.rad(c.fov)*.5)
    owner.spring:SetShaderParameter('mirror_eye',Variant(Vector4(pos.x,pos.y,pos.z,owner.base+(owner.level or Mirror.DefaultLevel))))
    owner.spring:SetShaderParameter('mirror_right',Variant(r.node.worldRight*(sy/c.aspectRatio)))
    owner.spring:SetShaderParameter('mirror_up',Variant(r.node.worldUp*(-sy)))
    owner.spring:SetShaderParameter('mirror_forward',Variant(r.node.worldDirection))
    r.surface:QueueUpdate()
    r.queued,r.eye,r.forward,r.fov,r.zoom=true,pos,direction,source.fov,source.zoom
end

return Mirror
