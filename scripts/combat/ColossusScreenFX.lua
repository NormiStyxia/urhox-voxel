-- Scene-owned screenread effect. No event subscriptions or work at require time.
-- New(cameraNode,camera), Update(frame,boss) after final camera/FOV, Destroy().
-- frame.blur / flash / optional dim are [0,1]. All zero disables the drawable.
-- The engine owns screen_color capture and queue boundaries: renderOrder only
-- requests late ordering within that queue, not a post-UI/final-composite pass.
local FX={}
FX.__index=FX

---@class ColossusScreenFrame
---@field blur? number
---@field flash? number
---@field dim? number Optional blue-spear charge dimming; zero by default.

---@class ColossusScreenEffect
---@field camera Camera|nil
---@field node Node|nil
---@field geometry CustomGeometry|nil
---@field material Material|nil
---@field destroyed boolean
---@field enabled boolean
---@field lastBlur number
---@field lastFlash number
---@field lastDim number
---@field lastAspect number
local Instance={}
Instance.__index=Instance

local function unit(value)
    if type(value)~='number' or value~=value then return 0.0 end
    return math.max(0,math.min(1,value))
end

---@param self ColossusScreenEffect
---@param cameraNode Node
---@param camera Camera
function Instance:Init(cameraNode,camera)
    self.camera=camera
    self.destroyed,self.enabled=false,false
    self.lastBlur,self.lastFlash,self.lastDim,self.lastAspect=-1.0,-1.0,-1.0,-1.0
    local material=Material.new()
    if not material:SetSurfaceShader('Shaders/BLGL/ColossusScreen.shader') then
        self.destroyed=true
        self.camera=nil
        print('[ColossusScreenFX] SurfaceShader load failed; screen effects disabled')
        return
    end
    material:SetRenderOrder(255)
    material:SetOcclusion(false)
    self.material=material
    local node=cameraNode:CreateChild('ColossusScreenFX',LOCAL)
    node:SetEnabled(false)
    self.node=node
    local geometry=node:CreateComponent('CustomGeometry') --[[@as CustomGeometry]]
    self.geometry=geometry
    geometry:SetNumGeometries(1)
    geometry:BeginGeometry(0,TRIANGLE_LIST)
    -- Real XY-plane geometry, +Z in front of the engine's left-handed camera.
    -- Depth is pulled to the near plane by Z_CLIP_SCALE, without writing depth.
    geometry:DefineVertex(Vector3(-1,-1,0))
    geometry:DefineNormal(Vector3(0,0,-1))
    geometry:DefineVertex(Vector3(-1,1,0))
    geometry:DefineNormal(Vector3(0,0,-1))
    geometry:DefineVertex(Vector3(1,1,0))
    geometry:DefineNormal(Vector3(0,0,-1))
    geometry:DefineVertex(Vector3(-1,-1,0))
    geometry:DefineNormal(Vector3(0,0,-1))
    geometry:DefineVertex(Vector3(1,1,0))
    geometry:DefineNormal(Vector3(0,0,-1))
    geometry:DefineVertex(Vector3(1,-1,0))
    geometry:DefineNormal(Vector3(0,0,-1))
    geometry:Commit()
    geometry:SetMaterial(material)
    geometry.castShadows=false
    geometry.occluder=false
    geometry.occludee=false
    geometry.viewMask=camera.viewMask
    print('[ColossusScreenFX] Ready: radial screen blur, edge chromatic split, flash')
end

-- Accept both ScreenFX.New(cameraNode,camera) and ScreenFX:New(cameraNode,camera).
---@param first Node|table
---@param second Camera|Node
---@param third? Camera
---@return ColossusScreenEffect
function FX.New(first,second,third)
    local cameraNode,camera
    if first==FX then cameraNode,camera=second,third
    else cameraNode,camera=first,second end
    local self=setmetatable({},Instance) --[[@as ColossusScreenEffect]]
    Instance.Init(self,cameraNode --[[@as Node]],camera --[[@as Camera]])
    return self
end

---@param self ColossusScreenEffect
---@param frame? ColossusScreenFrame
---@param boss? table Live enemy; a dead enemy suppresses lingering frame effects.
function Instance:Update(frame,boss)
    if self.destroyed then return end
    local node,geometry,material,camera=self.node,self.geometry,self.material,self.camera
    if not node or not geometry or not material or not camera then return end
    local blur=unit(frame and frame.blur)
    local flash=unit(frame and frame.flash)
    local dim=unit(frame and frame.dim)
    if boss and boss.dead then blur,flash,dim=0,0,0 end
    local enabled=blur>0 or flash>0 or dim>0
    if enabled~=self.enabled then node:SetEnabled(enabled);self.enabled=enabled end
    if not enabled then return end
    -- Resize after the host has applied boss FOV/zoom. Padding also covers TAA
    -- jitter and projectionOffset, without assuming a fixed viewport resolution.
    local near=math.max(.001,camera:GetNearClip())
    local z=near*1.1
    local zoom=math.max(.001,camera:GetZoom())
    local halfHeight
    if camera:IsOrthographic() then halfHeight=camera:GetOrthoSize()*.5/zoom
    else halfHeight=math.tan(math.rad(camera:GetFov())*.5)*z/zoom end
    local aspect=math.max(.01,camera:GetAspectRatio())
    local offset=camera:GetProjectionOffset()
    node.position=Vector3(0,0,z)
    node.scale=Vector3(halfHeight*aspect*(1.04+2*math.abs(offset.x)),halfHeight*(1.04+2*math.abs(offset.y)),1)
    geometry.viewMask=camera.viewMask
    if blur~=self.lastBlur then material:SetShaderParameter('blur_amount',Variant(blur));self.lastBlur=blur end
    if flash~=self.lastFlash then material:SetShaderParameter('flash_amount',Variant(flash));self.lastFlash=flash end
    if dim~=self.lastDim then material:SetShaderParameter('dim_amount',Variant(dim));self.lastDim=dim end
    if aspect~=self.lastAspect then material:SetShaderParameter('screen_aspect',Variant(aspect));self.lastAspect=aspect end
end

---@param self ColossusScreenEffect
function Instance:Destroy()
    if self.node then self.node:Remove() end
    self.node,self.geometry,self.material,self.camera=nil,nil,nil,nil
    self.enabled,self.destroyed=false,true
end

return FX
