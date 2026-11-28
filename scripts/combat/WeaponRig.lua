-- Nomi's weapon sockets and visual motion. CombatAnim owns attack timing/poses.
-- All volumes are visual-only. No Finalize, collision or gameplay damage calls.
local Builder=require("combat.WeaponBuilder")
local WingVisual=require("combat.WingSwordVisual")
local Grains=require("combat.WeaponOrbitGrains")
local ThornVisual=require("combat.ThornBowVisual")
local IronVisual=require("combat.IronSwordVisual")
local WardenVisual=require("combat.WardenSwordVisual")
local HunterVisual=require("combat.HunterBowVisual")
local SilverVisual=require("combat.SilverBowVisual")
local BowChargeFx=require("combat.BowChargeFx")
local ImpactFX=require("combat.WeaponImpactFX")
local Catalog=require("combat.WeaponCatalog")
local Store=require("combat.WeaponStore")

---@class WeaponRigEntry
---@field pivot Node
---@field mesh WeaponMesh
---@field wing table?
---@field wingTip number?

---@class WeaponTrail
---@field volume VoxelVolume
---@field node Node
---@field material Material

---@class WeaponBand: WeaponTrail
---@field position Vector3
---@field rotation Quaternion
---@field xAxis Vector3
---@field yAxis Vector3
---@field zAxis Vector3

---@class WeaponRig
---@field scene Scene
---@field world VoxelPhysicsWorld
---@field controller NomiController
---@field body Node
---@field backAnchor Node? Imported model's shared BackpackLocator, owned by the character.
---@field sockets table<string, Node>
---@field entries table<string, WeaponRigEntry>
---@field config table
---@field active string
---@field coveredPose string? Latest gameplay request while the companion shot owns presentation.
---@field pose string requested pose
---@field attached string current visual socket
---@field transition table?
---@field swingOffset Vector3
---@field swingEuler Vector3
---@field previousBody Vector3
---@field lag Vector3
---@field poseRotation Quaternion
---@field swingRotation Quaternion
---@field gripRest Quaternion
---@field sampleRotation Quaternion
---@field trails WeaponBand[]
---@field samples table[] Distance-spaced blade root/tip samples, newest first.
---@field sampleCount integer
---@field distanceCarry number
---@field previousRoot Vector3
---@field previousTip Vector3
---@field sampleValid boolean
---@field visualActive boolean
---@field visualFresh boolean
---@field visualCharge number?
---@field wingGlow number?
---@field tailLeft number
---@field chargeFlashed boolean
---@field bladeRoot Vector3
---@field bladeTip Vector3
---@field bladeFlashX number
---@field flashes table
---@field flashKind string?
---@field flashLeft number
---@field fxAlpha Variant[]
---@field afterimages table? Borrowed animation array, never copied or modified.
---@field afterimagesFresh boolean
---@field imageElapsed number
---@field images WeaponTrail[]
---@field bowImages WeaponTrail[]
---@field bowImageMin Vector3
---@field bowImageKey string
---@field particles table[]
---@field imageMin Vector3
---@field imageKey string
---@field trailEnabled boolean
---@field disposed boolean
---@field swordVfx SwordVfx? nil when the voxel shader is unavailable
---@field pixelSwordFx boolean
---@field visualState string
---@field motion table
---@field layers table
---@field bowDrawMeshes table[]
---@field bowArrow table
---@field bowDraw number
---@field bowStage integer
---@field bowArrowOffset Vector3
---@field visualKeys table
---@field visualClock number
---@field events string[]
---@field eventOutput string[]
---@field hangPosition Vector3
---@field hangVelocity Vector3
---@field hangRotation Quaternion
---@field hangReady boolean
---@field hangTarget Vector3
---@field moveTarget Vector3
---@field moveRotation Quaternion
---@field recoil number
---@field glowColors Color[]
---@field glowBucket integer
---@field trailColors table
---@field arrivalFresh boolean
---@field retiring table Reused outgoing visual snapshot; never gameplay active.
---@field hangForward Vector3
---@field hangPreviousRoot Vector3
---@field hangMotionReady boolean
---@field hangClearance number Additional outward spacing, independent of the socket spring.
local Rig={}
Rig.__index=Rig
local TRAIL_SEGMENTS=8
local TRAIL_SPACING=.09 -- metres, not frames: eight 3-voxel-wide strips
local TRAIL_TAIL=.06
local FLASH_TIME=.08
local WHITE_PALETTE=174 -- reserved weapon bank, adjacent to accent slot 175
local SWORD_LENGTH,SWORD_WIDTH=1.25,1.3 -- visual only: pivot/GetHit remain unscaled
local REVEAL_TIME,HIDE_TIME,SWAP_HALF=.16,.12,.08
local HOLO_OUT,HOLO_IN=.30,.40 -- wing sword projection: slower dissolve / back-socket reform
local BACK_DEPTH=-.50 -- legacy voxel character; imported model is fitted below
local MAX_HANG_ANGLE=math.rad(5)
local HANG_SPEED_DEPTH=.028 -- m per actual horizontal m/s; walk .118, run .202, sprint capped at .24
local HANG_BOW_SPEED_DEPTH=.040 -- the curved limb/string sweep needs earlier walk clearance
local HANG_MAX_DEPTH,HANG_BOW_MAX_DEPTH=.24,.26
local HANG_OPEN_TIME,HANG_CLOSE_TIME=.07,.30
local function Vec(t) return Vector3(t[1],t[2],t[3]) end
local function Clamp(n,lo,hi) return math.max(lo,math.min(hi,n)) end
local function Delta(a,b) return (a-b+180)%360-180 end
-- Native Vector3 is a value, unlike Quaternion userdata. Every caller must
-- assign the returned value back to its table/property (mock tables hid this).
local function SetVec(v,x,y,z) v.x=x;v.y=y;v.z=z;return v end
local function CopyVec(to,from) return SetVec(to,from.x,from.y,from.z) end
local function SpringAxis(pos,vel,goal,dt,omega,decay)
    local d=pos-goal;local c=vel+omega*d
    return goal+(d+c*dt)*decay,(vel-omega*c*dt)*decay
end
local function CopyRot(to,from) to.w=from.w;to.x=from.x;to.y=from.y;to.z=from.z end
local function Rotate(out,q,v)
    local tx,ty,tz=2*(q.y*v.z-q.z*v.y),2*(q.z*v.x-q.x*v.z),2*(q.x*v.y-q.y*v.x)
    return SetVec(out,v.x+q.w*tx+q.y*tz-q.z*ty,v.y+q.w*ty+q.z*tx-q.x*tz,v.z+q.w*tz+q.x*ty-q.y*tx)
end
local function BlendRot(out,a,b,t)
    local dot=a.w*b.w+a.x*b.x+a.y*b.y+a.z*b.z
    local sign=dot<0 and -1 or 1
    dot=Clamp(math.abs(dot),0,1)
    local wa,wb=1-t,t
    if dot<.9995 then
        local angle=math.acos(dot);local sine=math.sin(angle)
        wa=math.sin((1-t)*angle)/sine;wb=math.sin(t*angle)/sine
    end
    wb=wb*sign
    local w,x,y,z=a.w*wa+b.w*wb,a.x*wa+b.x*wb,a.y*wa+b.y*wb,a.z*wa+b.z*wb
    local n=math.sqrt(w*w+x*x+y*y+z*z)
    out.w=w/n;out.x=x/n;out.y=y/n;out.z=z/n
end
local function ScaleSword(node,minimum)
    node.scale=Vector3(SWORD_WIDTH,SWORD_LENGTH,1)
    node.position=Vector3(minimum.x*SWORD_WIDTH,minimum.y*SWORD_LENGTH,minimum.z)
end
local function Distance(a,b) local x,y,z=a.x-b.x,a.y-b.y,a.z-b.z;return math.sqrt(x*x+y*y+z*z) end
local function Single(config,weapon)
    return {weapon=weapon,appearance=config[weapon].appearance,modelId=config[weapon].modelId,colors=config[weapon].colors}
end

-- The high-detail model only needs pose/opacity state. Allocate a fallback
-- volume (and draw stages for bows) only if the model cannot be loaded.
local function BuildFallback(self,entry)
    local state=entry.mesh
    if state.volume then return end
    local weapon=state.blueprint.config.weapon
    local mesh=assert(Builder.Build(self.world,entry.pivot,state.blueprint.config))
    Builder.SetOpacity(mesh,state.alpha)
    state.node:Remove()
    entry.mesh=mesh
    if weapon=='sword' then
        ScaleSword(mesh.node,Vec(mesh.blueprint.bounds.min))
    else
        for stage=0,2 do
            local shape=Builder.BowVisual(mesh.blueprint,stage)
            local limbs={}
            for _,cell in ipairs(shape.cells) do
                if cell.feature~='string' then limbs[#limbs+1]=cell end
            end
            local draw=Builder.VisualVolume(self.world,entry.pivot,mesh.blueprint,limbs,'BowDraw_'..stage)
            draw.stringZ,draw.nockZ=shape.stringMidpoint[3],shape.nockZ
            self.bowDrawMeshes[stage+1]=draw
        end
    end
end

---@param scene Scene
---@param world VoxelPhysicsWorld
---@param nomiController NomiController
---@return WeaponRig
function Rig.New(scene,world,nomiController)
    local self=setmetatable({},Rig)
    self:Init(scene,world,nomiController)
    return self
end

---@param scene Scene
---@param world VoxelPhysicsWorld
---@param controller NomiController
function Rig:Init(scene,world,controller)
    self.scene,self.world,self.controller=scene,world,controller
    self.config=Store.Load()
    self.active,self.pose,self.attached=self.config.active,"hidden","hidden"
    self.transition=nil
    self.swingOffset,self.swingEuler=Vector3.ZERO,Vector3.ZERO
    self.lag=Vector3()
    self.poseRotation,self.swingRotation,self.gripRest=Quaternion(),Quaternion(),Quaternion(90,0,0)
    self.sampleRotation=Quaternion()
    -- Dedicated visual-only impulse: mesh child, never gameplay pivot/socket.
    self.hitRotation,self.hitOffset=Quaternion(),Vector3()
    self.hitPosition=Vector3()
    self.hitAt,self.hitStop,self.hitWhite,self.hitAngle=-math.huge,0,0,0
    self.trails,self.samples,self.images,self.particles={},{},{},{}
    self.bowImages={}
    self.sampleCount,self.imageElapsed,self.distanceCarry=0,0,0
    self.previousRoot,self.previousTip=Vector3(),Vector3()
    self.sampleValid,self.visualActive,self.visualFresh=false,false,false
    self.tailLeft,self.flashLeft,self.chargeFlashed=0,0,false
    self.flashes,self.fxAlpha={},{}
    for i=0,16 do self.fxAlpha[i+1]=Variant(Color(1,1,1,i/16)) end
    for i=1,TRAIL_SEGMENTS do self.samples[i]={root=Vector3(),tip=Vector3(),tangent=Vector3()} end
    self.trailEnabled,self.disposed=true,false
    self.visualState,self.visualClock,self.recoil='hidden',0,0
    self.motion={elapsed=0,duration=0,from=Vector3(),rotation=Quaternion(),output=Vector3(),outRotation=Quaternion(),
        arc=Vector3(),curve=Vector3()}
    self.events,self.eventOutput,self.layers,self.visualKeys={},{},{},{}
    self.hangPosition,self.hangVelocity,self.hangTarget,self.moveTarget=Vector3(),Vector3(),Vector3(),Vector3()
    self.hangRotation,self.moveRotation=Quaternion(),Quaternion()
    self.hangForward,self.hangPreviousRoot=Vector3(),Vector3()
    self.hangMotionReady,self.hangClearance=false,0
    self.retiring={weapon=nil,elapsed=0,alpha=0,layerMask=0,bowStage=0,arrow=false,position=Vector3(),rotation=Quaternion()}
    self.hangReady=false
    self.bowDraw,self.bowStage,self.bowArrowOffset=0,0,Vector3()
    self.bowChargeFx=nil
    self.bowDrawMeshes={}
    self.glowColors,self.glowBucket,self.trailColors={},0,{}
    ---@type table<string, Node>
    local bones=controller.nomi.bones
    self.body=assert(bones.body,"WeaponRig requires body bone")
    self.previousBody=self.body.rotation.eulerAngles
    self.backAnchor=bones.BackpackLocator
    local backParent=self.backAnchor or self.body
    local backSword=backParent:CreateChild("back_sword")
    -- Nomi.bbmodel BackpackLocator=(0,24.98947,2), 0.05m/unit, Z flipped.
    -- Its -0.10m plane is inside the coat (back=-0.155m, hood=-0.205m).
    -- Start at Z=-0.32m for the taller fallback sword grip and bow branches
    -- to clear the long hair. AttachWing fits the shorter wing hilt closer,
    -- at Z=-0.27m, also allowing for the flared coat hem.
    backSword.position=self.backAnchor and Vector3(.12,-.07,-.22)
        or Vector3(.12,1.18-self.body.position.y,BACK_DEPTH-self.body.position.z)
    -- Actual blade axis is +Y. Rz(165): +Y=(-sin15,-cos15,0),
    -- so the point hangs down-left and the negative-Y handle points up-right.
    backSword.rotation=Quaternion(0,0,165)
    local backBow=backParent:CreateChild("back_bow")
    backBow.position=self.backAnchor and Vector3(0,-.39,-.22)
        or Vector3(0,.86-self.body.position.y,BACK_DEPTH-self.body.position.z)
    -- Ry(180)*Rz(35): +Y=(sin35,cos35,0), +Z=(0,0,-1).
    -- 35deg from vertical; the model's -Z string faces the character's +Z.
    backBow.rotation=Quaternion(0,180,35)
    -- Shared palms belong to BlockCharacter, including their mirrored calibration
    -- and arm/forearm ownership. Only our weapon_grip children apply gripRest.
    local right=assert(controller.nomi:HandSocket('right'),'WeaponRig requires calibrated right palm')
    local left=assert(controller.nomi:HandSocket('left'),'WeaponRig requires calibrated left palm')
    self.sockets={back_sword=backSword,back_bow=backBow,hand_right=right,hand_left=left}
    self.entries={}
    for _,weapon in ipairs({"sword","bow"}) do
        local pivot=self.body:CreateChild("weapon_grip_"..weapon)
        pivot.temporary=true
        local blueprint=assert(Builder.Compile(Single(self.config,weapon)))
        local stateNode=pivot:CreateChild('weapon_pose_'..weapon)
        stateNode.temporary=true
        stateNode.enabled=false
        local entry={pivot=pivot,mesh={node=stateNode,blueprint=blueprint,alpha=0},modelId=blueprint.config.modelId}
        self.entries[weapon]=entry
        if weapon=='sword' then self:AttachWing(entry,blueprint)
        else
            self.bowHalfHeight=Catalog.Definitions.bow.halfHeight
            self:AttachThorn(entry,blueprint)
        end
        if entry.wing or entry.thorn or entry.authored then Builder.ApplyPalette(world,blueprint.config)
        else BuildFallback(self,entry) end
    end
    do
        local ok,vfx=pcall(function() return require("combat.SwordVfx").New(scene) end)
        if ok then self.swordVfx=vfx
        else print('WeaponRig: sword voxel vfx unavailable: '..tostring(vfx)) end
    end
    self.pixelSwordFx=self.swordVfx~=nil
    do
        -- 弓：同一套面片特效的紫色版（蓄力汇聚、离弦音爆环、Q 的贯穿箭）
        local ok,vfx=pcall(function()
            local SwordVfx=require("combat.SwordVfx")
            return SwordVfx.New(scene,nil,SwordVfx.PURPLE)
        end)
        if ok then self.bowVfx=vfx
        else print('WeaponRig: bow sheet vfx unavailable: '..tostring(vfx)) end
    end
    self:CreateTrail()
    do
        local fx,err=BowChargeFx.New(scene)
        if fx then self.bowChargeFx=fx
        else print('WeaponRig: bow charge grains unavailable: '..tostring(err)) end
    end
    self:BuildSwordImages()
    self:BuildBowImages()
    self:BuildVisualPools('sword');self:BuildVisualPools('bow')
    self:PrepareTrailColor('sword');self:PrepareTrailColor('bow')
    self:UpdateTrailColor()
end

local function Effect(self,w,h,name,kind)
    local vol=self.world:CreateVolume(w,h,1,Catalog.VOXEL_SIZE,Vector3.ZERO,Quaternion())
    local grid=vol:GetGrid()
    for y=0,h-1 do for x=0,w-1 do
        if kind~='socket' or x==1 or y==1 then
            grid:SetSolid(x,y,0,true)
            local white=kind=='blade' or (kind=='band' and x>=1 and x<w-1) or (kind=='socket' and x==1 and y==1)
            grid:SetVoxelMaterial(x,y,0,white and WHITE_PALETTE or Builder.TRAIL_PALETTE)
        end
    end end
    vol.destructible=false;vol.evictable=false;vol.collisionMask=0;vol.collisionLayer=0
    -- Solid pixel ribbons/charge grains do not accumulate alpha where the blade
    -- fans around its root. Only silhouettes and the event flash are translucent.
    local opaque=kind=='band' or kind=='particle'
    local material=opaque and self.world:GetPaletteMaterial():Clone(name) or Builder.FadeMaterial(self.world,name)
    if opaque then
        local technique=material:GetTechnique(0):Clone(name..'Technique')
        technique:RemovePass('shadow')
        material:SetTechnique(0,technique)
        material:SetShaderParameter('VoxelJitter',Variant(0.0))
        material:SetShaderParameter('MatDiffColor',self.fxAlpha[17])
    end
    vol.material=material;vol:RebuildGeometry()
    local node=vol:GetNode();node.enabled=false;node.temporary=true;node.name=name
    return {volume=vol,node=node,material=material,position=Vector3(),rotation=Quaternion(),
        xAxis=Vector3(),yAxis=Vector3(),zAxis=Vector3(),offset=Vector3()}
end

function Rig:CreateTrail()
    -- All nodes/materials and alpha Variants are allocated once, outside combat.
    if not self.pixelSwordFx then
        for i=1,6 do
            local particle=Effect(self,1,1,'WeaponCharge_'..i,'particle')
            local angle=(i-1)*math.pi/3
            particle.direction=Vector3(math.cos(angle),.35*math.sin(angle*2),math.sin(angle))
            self.particles[i]=particle
        end
    end
    self.flashes.socket=Effect(self,3,3,'WeaponSocketFlash','socket')
end

local function BuildSilhouettes(self,weapon,blueprint,pool)
    for _,image in ipairs(pool) do self.world:RemoveVolume(image.volume);image.material:Dispose() end
    local b=blueprint.bounds
    for i=1,2 do
        local d=b.dimensions
        local volume=self.world:CreateVolume(d[1],d[2],d[3],Catalog.VOXEL_SIZE,Vector3.ZERO,Quaternion())
        local grid=volume:GetGrid()
        for _,cell in ipairs(blueprint.geometry.cells) do
            local x,y,z=cell.x-b.gridMin[1],cell.y-b.gridMin[2],cell.z-b.gridMin[3]
            grid:SetSolid(x,y,z,true);grid:SetVoxelMaterial(x,y,z,Builder.TRAIL_PALETTE)
        end
        volume.destructible=false;volume.evictable=false;volume.collisionMask=0;volume.collisionLayer=0
        local material=Builder.FadeMaterial(self.world,'WeaponAfterimage_'..weapon..'_'..i)
        volume.material=material;volume:RebuildGeometry()
        local node=volume:GetNode();node.enabled=false;node.temporary=true
        pool[i]={volume=volume,node=node,material=material}
        if weapon=='sword' then node.scale=Vector3(SWORD_WIDTH,SWORD_LENGTH,1) end
    end
end

function Rig:BuildBowImages()
    local blueprint=self.entries.bow.mesh.blueprint
    if self.bowImageKey==blueprint.geometry.key then return end
    self.bowImageKey=blueprint.geometry.key;self.bowImageMin=Vec(blueprint.bounds.min)
    BuildSilhouettes(self,'bow',blueprint,self.bowImages)
end

function Rig:BuildSwordImages()
    local blueprint=self.entries.sword.mesh.blueprint
    if self.imageKey==blueprint.geometry.key then return end
    self.imageKey=blueprint.geometry.key
    local b=blueprint.bounds
    self.imageMin=Vector3(b.min[1]*SWORD_WIDTH,b.min[2]*SWORD_LENGTH,b.min[3])
    local root,tip,edge=math.huge,-math.huge,-math.huge
    for _,cell in ipairs(blueprint.geometry.cells) do
        if cell.region=='blade' then root=math.min(root,cell.y);tip=math.max(tip,cell.y);edge=math.max(edge,cell.x) end
    end
    self.bladeRoot=Vector3(0,(root-.5)*Catalog.VOXEL_SIZE*SWORD_LENGTH,0)
    self.bladeTip=Vector3(0,(tip+.5)*Catalog.VOXEL_SIZE*SWORD_LENGTH,0)
    self.bladeFlashX=(edge+.5)*Catalog.VOXEL_SIZE*SWORD_WIDTH
    for _,trail in ipairs(self.trails) do self.world:RemoveVolume(trail.volume);trail.material:Dispose() end
    if not self.pixelSwordFx then
        for i=1,TRAIL_SEGMENTS do
            self.trails[i]=Effect(self,5,tip-root+1,'WeaponBand_'..i,'band') -- fallback only
            self.trails[i].node.scale=Vector3(1,SWORD_LENGTH,1)
        end
    end
    local oldFlash=self.flashes.blade
    if oldFlash then self.world:RemoveVolume(oldFlash.volume);oldFlash.material:Dispose() end
    if not self.pixelSwordFx then
        self.flashes.blade=Effect(self,1,tip-root+1,'WeaponFullChargeFlash','blade')
        self.flashes.blade.node.scale=Vector3(1,SWORD_LENGTH,1)
        BuildSilhouettes(self,'sword',blueprint,self.images)
    else
        self.flashes.blade=nil
        self.images={}
    end
end

local function DisposeEffect(self,effect)
    if effect then self.world:RemoveVolume(effect.volume);effect.material:Dispose() end
end

-- A late resource failure can leave a pose-only node. Keep the voxel body
-- until a replacement has finished uploading, then release it exactly once.
local function SyncFallback(self,entry,ready)
    local mesh=entry.mesh
    if ready and mesh.volume then
        local node=entry.pivot:CreateChild('weapon_pose_'..mesh.blueprint.config.weapon)
        node.temporary=true;node.enabled=mesh.alpha>0
        entry.mesh={node=node,blueprint=mesh.blueprint,alpha=mesh.alpha}
        Builder.Dispose(mesh)
        if entry==self.entries.bow then
            for _,draw in ipairs(self.bowDrawMeshes) do DisposeEffect(self,draw) end
            self.bowDrawMeshes={}
        end
    elseif not (entry.authored or entry.wing or entry.thorn or mesh.volume) then
        BuildFallback(self,entry)
    end
end

-- Six non-overlapping horizontal slices reveal bottom-to-top without rebuilding
-- grids or animating scale. Pools resize only when the appearance changes.
function Rig:BuildVisualPools(weapon)
    local entry=self.entries[weapon]
    local bp=entry.mesh.blueprint
    if self.visualKeys[weapon]==bp.geometry.key then return end
    self.visualKeys[weapon]=bp.geometry.key
    for _,layer in ipairs(self.layers[weapon] or {}) do DisposeEffect(self,layer) end
    ---@type table[][]
    local groups={{},{},{},{},{},{}}
    local b=bp.bounds
    for _,cell in ipairs(bp.geometry.cells) do
        local index=math.min(6,math.floor((cell.y-b.gridMin[2])/b.dimensions[2]*6)+1)
        groups[index][#groups[index]+1]=cell
    end
    local layers={}
    for i=1,6 do
        local layer=Builder.VisualVolume(self.world,entry.pivot,bp,groups[i],'WeaponReveal_'..weapon..i)
        if weapon=='sword' then ScaleSword(layer.node,layer.minimum) end
        layers[i]=layer
    end
    self.layers[weapon]=layers
    if weapon=='bow' then
        DisposeEffect(self,self.bowArrow)
        local arrow=Builder.NockedArrow(bp)
        self.bowArrow=Builder.VisualVolume(self.world,entry.pivot,bp,arrow,'BowNockedArrow')
        self.arrowTip=0
        for _,cell in ipairs(arrow) do self.arrowTip=math.max(self.arrowTip,(cell.z+.5)*.03) end
        for _,mesh in ipairs(self.bowStrings or {}) do DisposeEffect(self,mesh) end
        self.bowStrings={}
        for i=1,2 do
            local mesh=Builder.VisualVolume(self.world,entry.pivot,bp,{{x=0,y=0,z=0,channel='accent'}},'BowString_'..i)
            self.bowStrings[i]=mesh
        end
        -- Twelve complete arrows are rebuilt only on idle equipment geometry change.
        for _,mesh in ipairs(self.flightArrows or {}) do DisposeEffect(self,mesh);mesh.root:Remove() end
        self.flightArrows={}
        for i=1,12 do
            local root=self.scene:CreateChild('BowFlight_'..i)
            local mesh=Builder.VisualVolume(self.world,root,bp,arrow,'BowFlightGeometry_'..i)
            mesh.root,mesh.tip=root,self.arrowTip
            mesh.node.position=mesh.minimum-Vector3(0,0,self.arrowTip)
            root.enabled=false;mesh.node.enabled=true
            self.flightArrows[i]=mesh
        end
    end
end

--- Three cached draw shapes; no geometry work on this per-frame entry.
---@param p number
function Rig:SetBowDraw(p)
    if self.disposed then return end
    self.bowDraw=self.pose=='hand' and type(p)=='number' and p==p and Clamp(p,0,1) or 0
    self.bowStage=self.bowDraw<.65 and 0 or (self.bowDraw<.90 and 1 or 2)
end

function Rig:GetBowNockLocal(u)
    u=Clamp(u or self.bowDraw,0,1)
    local z=u<=.5 and -.36*u or -.18-.34*(u-.5)
    return Vector3(0,self.entries.bow.mesh.blueprint.hit.origin[2],z)
end

function Rig:GetBowArrowTip()
    local launch=self.entries.bow.mesh.blueprint.hit.origin
    local nock=self:GetBowNockLocal()
    return self.entries.bow.pivot:LocalToWorld(Vector3(launch[1],launch[2],nock.z+self.arrowTip))
end

-- Snapshot the equipped bow's visual id at the fire call. Projectile stores it
-- on that arrow so an in-flight tail is unaffected by an air-time weapon swap.
function Rig:GetBowModelId()
    local entry=self.entries and self.entries.bow
    local config=entry and entry.mesh and entry.mesh.blueprint and entry.mesh.blueprint.config
    return config and config.modelId or 'field'
end

-- With grip/rotation this evaluates this frame's target BEFORE rig rendering;
-- without them returns the rendered world point, for debug/launch checks.
function Rig:GetBowNock(u,grip,rotation)
    local localPoint=self:GetBowNockLocal(u)
    if grip and rotation then return grip+rotation*localPoint end
    return self.entries.bow.pivot:LocalToWorld(localPoint)
end

function Rig:ReleaseBow()
    self.bowReleaseAt=self.visualClock
    self.bowDraw=0;self.bowStage=0
    self:UpdateBowVisual()
end

--- 箭真正射出的那一刻（方向是实际飞行方向）。skill = Q 的贯穿箭：同时起一条贯穿尾迹，
--- 之后每帧用 BoltSample 喂箭的位置，箭停下时 BoltEnd。
---@param tip Vector3
---@param dir Vector3
---@param strong boolean
---@param skill boolean|nil
function Rig:BowShot(tip,dir,strong,skill)
    if self.coveredPose or self.disposed or not self.bowVfx or not self.trailEnabled then return false end
    self.bowVfx:Release(tip,dir,strong or skill)
    if skill then
        self.bowVfx:Begin('thrust',dir)
        self.bowVfx:ThrustSample(tip)
    end
    return true
end
---@param pos Vector3
function Rig:BoltSample(pos)
    if self.bowVfx and self.bowVfx.thrust.live then self.bowVfx:ThrustSample(pos) end
end
function Rig:BoltEnd()
    if self.bowVfx then self.bowVfx:End() end
end

function Rig:CancelBow()
    self.bowReleaseAt=nil
    self.bowDraw,self.bowStage=0,0
    self:UpdateBowVisual()
end

function Rig:FlashBowFull()
    if self.active~='bow' or self.pose~='hand' or not self.trailEnabled then return end
    if self.bowVfx then
        local entry=self.entries.bow
        local launch=entry.mesh.blueprint.hit.origin
        self.bowVfx:FullFlash(entry.pivot:LocalToWorld(Vector3(launch[1],launch[2],self:GetBowNockLocal(1).z)),self:GetBowArrowTip())
    end
    if self.bowChargeFx then
        BowChargeFx.Full(self.bowChargeFx)
        self.flashes.socket.node.enabled=false
        self.flashKind,self.flashLeft=nil,0
        return
    end
    -- Reuse the arrival spark's existing geometry/material; no full-body shake.
    local flash=self.flashes.socket
    self.flashKind,self.flashLeft='bow_full',.08
    flash.node:SetParent(self.entries.bow.pivot)
    flash.node.rotation=Quaternion()
    flash.node.position=self:GetBowNockLocal(1)-Vector3(.045,.045,.015)
    flash.node.enabled=true
    flash.material:SetShaderParameter('MatDiffColor',self.fxAlpha[13])
end

function Rig:DrawArrow(p,visible)
    local mesh=self.flightArrows and self.flightArrows[p.index]
    if not mesh then return end
    mesh.root.enabled=visible
    if not visible then return end
    local direction=p.vel:LengthSquared()>.01 and p.vel:Normalized() or Vector3.FORWARD
    mesh.root.position=(p.embedded and p.pos or p.renderPos or p.pos)
    mesh.root:SetDirection(direction)
    local shake=p.embedded and p.age<.35 and 4*math.sin(p.age*math.pi*14)*2^(-p.age/.1) or 0
    mesh.node.rotation=Quaternion(shake,0,0)
    mesh.node.position=mesh.node.rotation*(mesh.minimum-Vector3(0,0,mesh.tip))
    local alpha=p.embedded and p.age>.7 and (p.age>.75 and 0 or .5) or 1
    mesh.material:SetShaderParameter('MatDiffColor',self.fxAlpha[math.floor(alpha*16)+1])
end

---@param name string materialize | materialized | blade_draw | blade_sheath | dissolved
function Rig:EmitEvent(name)
    if #self.events>=8 then table.remove(self.events,1) end
    self.events[#self.events+1]=name
end

--- Borrowed string array, valid until the next PopEvents. Drain once per frame.
---@return string[]
function Rig:PopEvents()
    local output=self.eventOutput
    for i=#output,1,-1 do output[i]=nil end
    for i=1,#self.events do output[i]=self.events[i];self.events[i]=nil end
    return output
end

--- Array belongs to CombatAnim and is valid until the next animation update.
--- nil omits silhouettes; the distance-sampled band still follows active input.
---@param list table?
function Rig:SetAfterimages(list)
    if self.disposed or self.pose~='hand' then return end
    self.afterimages=list
    self.afterimagesFresh=true
    self.imageElapsed=0
end

---@param weapon string
function Rig:PrepareTrailColor(weapon)
    local index=self.config[weapon].colors.accent
    if self.trailColors[weapon] and self.trailColors[weapon].index==index then return end
    local preset=Catalog.ColorPresets[index]
    local rgb=preset.rgb --[[@as number[] ]]
    local r,g,b=rgb[1]/255,rgb[2]/255,rgb[3]/255
    local colors={index=index,color=Color(r,g,b,1),emissive=Color(r*1.2,g*1.2,b*1.2,.9),
        white=Color(1,1,1,1),whiteEmissive=Color(1.3,1.3,1.3,1),glow={}}
    for i=1,8 do local strength=.9+(i-1)/70;colors.glow[i]=Color(r*strength,g*strength,b*strength,.6) end
    self.trailColors[weapon]=colors
end

function Rig:UpdateTrailColor()
    local colors=self.trailColors[self.active]
    self.world:SetPaletteEntry(Builder.TRAIL_PALETTE,colors.color,1000)
    self.world:SetPaletteEntryPBR(Builder.TRAIL_PALETTE,.5,0,.5,colors.emissive)
    self.world:SetPaletteEntry(WHITE_PALETTE,colors.white,1000)
    self.world:SetPaletteEntryPBR(WHITE_PALETTE,.5,0,.5,colors.whiteEmissive)
    self.glowColors=colors.glow
    self.glowBucket=0
end

function Rig:ClearTrail()
    self.contactArc=false
    self.sampleCount,self.distanceCarry,self.sampleValid=0,0,false
    for _,trail in ipairs(self.trails) do trail.node.enabled=false end
    for _,image in ipairs(self.images) do image.node.enabled=false end
    for _,image in ipairs(self.bowImages) do image.node.enabled=false end
    for _,particle in ipairs(self.particles) do particle.node.enabled=false end
end

---@param on boolean
function Rig:SetTrail(on)
    self.trailEnabled=on==true
    if not self.trailEnabled then
        if self.swordVfx then self.swordVfx:ClearSword() end
        -- Decorative silhouettes/charge grains can be disabled independently
        -- of arrival flashes and essential hit confirmation.
        for _,image in ipairs(self.images) do image.node.enabled=false end
        for _,image in ipairs(self.bowImages) do image.node.enabled=false end
        for _,particle in ipairs(self.particles) do particle.node.enabled=false end
    end
end

--- Borrowed synchronous HitEvent; only scalar state is retained.
---@param dir Vector3|nil Thrust direction (flat); unused by ordinary slashes.
function Rig:BeginSlash(combo,heavy,dir)
    if self.coveredPose then return end
    if self.trailEnabled and self.swordVfx then
        self.swordVfx:Begin(heavy and "thrust" or (combo==5 and "moon" or (combo==4 and "heavy" or "light")),dir)
    end
    self.wingGlow=math.max(self.wingGlow or 0,heavy and 1 or .8)
end
--- Thrust press: the whole blade flashes and the tip glints as it launches.
function Rig:ThrustWindup()
    if self.disposed or self.pose~='hand' or self.active~='sword' or not self.swordVfx or not self.trailEnabled then return false end
    local pivot=self.entries.sword.pivot
    self.swordVfx:ChargeBurst(pivot:LocalToWorld(self.bladeRoot),pivot:LocalToWorld(self.bladeTip))
    self.wingGlow=1
    return true
end
--- Meteor impact at the end of the dash (hit or not): geometry crash plus a
--- spray of particles; on the ground a quake ring with dust and chips.
---@param feet Vector3
---@param dir Vector3
---@param grounded boolean
function Rig:ThrustCrash(feet,dir,grounded)
    if self.disposed or not self.trailEnabled or not self.swordVfx then return false end
    local th=self.swordVfx.thrust
    if not th.has then return false end
    self.swordVfx:Crash(grounded and feet.y or nil)
    ImpactFX.Play(self.scene,'thrustCrash',Vector3(th.hx,th.hy,th.hz),dir)
    if grounded then ImpactFX.Play(self.scene,'thrustQuake',feet+dir*.6,Vector3.UP) end
    return true
end
--- Rock breach: burst at the struck face, rubble blown out along the dash.
---@param b {pos: Vector3, normal: Vector3, dir: Vector3, exit: Vector3, radius: number}
function Rig:ThrustBreach(b)
    if self.coveredPose or self.disposed then return false end
    if self.swordVfx and self.trailEnabled then self.swordVfx:Contact(b.pos,true,b.dir) end
    ImpactFX.Play(self.scene,'thrustBreach',b.pos,b.dir)
    ImpactFX.Play(self.scene,'thrustBreachFace',b.pos,b.normal,b.radius)
    ImpactFX.Play(self.scene,'thrustBreachRubble',b.pos+b.dir*.6,b.dir)
    return true
end
--- While the meteor flies: shed a few streaks from alternating points on the
--- rim of its head, aimed backwards and outwards.
---@param dt number
function Rig:UpdateThrustEmbers(dt)
    local fx=self.swordVfx
    local th=fx and fx.thrust
    if not th or not th.live or not th.has or not self.trailEnabled then self.emberClock=0;return end
    self.emberClock=(self.emberClock or 0)-dt
    if self.emberClock>0 then return end
    self.emberClock=.03
    self.emberTurn=((self.emberTurn or 0)+2.4)%(math.pi*2)
    local c,s=math.cos(self.emberTurn),math.sin(self.emberTurn)
    local ex,ez=th.dz,-th.dx
    local r=.85
    local at=Vector3(th.hx-th.dx*.5+ex*c*r,th.hy+s*r,th.hz-th.dz*.5+ez*c*r)
    ImpactFX.Play(self.scene,'thrustEmbers',at,Vector3(-th.dx+ex*c*.6,s*.6,-th.dz+ez*c*.6))
end
--- Thrust launch: a grounded push-off kicks dust from behind the feet.
---@param feet Vector3
---@param dir Vector3
---@param grounded boolean
function Rig:ThrustLaunch(feet,dir,grounded)
    if self.disposed or self.pose~='hand' or not self.trailEnabled or not grounded then return false end
    return ImpactFX.Play(self.scene,'thrustDust',feet-dir*.25,Vector3.UP)
end
function Rig:ImpactFx(position,forward)
    if self.pose=='hand' and self.swordVfx then self.swordVfx:GroundWave(position,forward) end
end
function Rig:HitImpulse(event)
    if self.disposed or self.pose~='hand' or self.active~='sword' or self.retiring.weapon then return false end
    if self.hitGroup~=event.swingId or self.visualClock-self.hitAt>.25 then
        self.hitGroup,self.hitAt=event.swingId,self.visualClock
        self.hitStop,self.hitWhite,self.hitAngle=0,0,0
    end
    local strong=event.tier=='heavy' or event.tier=='third'
    self.hitStop=math.max(self.hitStop,event.attackerStop or 0)
    self.hitWhite=math.max(self.hitWhite,(strong or event.critical or event.killed) and .06 or .04)
    self.hitAngle=math.max(self.hitAngle,strong and 1.5 or .8)
    self.hitSign=event.combo==2 and 1 or -1
    self.wingGlow=1
    if event.thrust and self.trailEnabled then
        -- Thrust pierces along the dash: particles spray forward and burst outward.
        ImpactFX.Play(self.scene,'swordThrust',event.pos,event.dir)
    elseif event.attackKind=='sword' and self.trailEnabled and self.entries.sword.mesh.blueprint.config.modelId=='wing' then
        ImpactFX.Sword(self.scene,event)
    end
    if self.trailEnabled and self.swordVfx then
        self.swordVfx:Contact(event.pos,strong or event.critical or event.killed,event.thrust and event.dir or nil)
    end
    self:UpdateHitImpulse() -- AfterPose runs after Rig.Update; show on contact frame.
    return true
end

function Rig:UpdateHitImpulse()
    local entry=self.entries.sword
    local age=self.visualClock-self.hitAt
    local alive=self.pose=='hand' and self.active=='sword' and age<self.hitStop+.05
    local k=alive and math.max(0,1-math.max(0,age-self.hitStop)/.05) or 0
    self.hitRotation:FromEulerAngles(0,0,(self.hitSign or -1)*self.hitAngle*k)
    local b=entry.mesh.blueprint.bounds.min
    self.hitOffset=SetVec(self.hitOffset,b[1]*SWORD_WIDTH,b[2]*SWORD_LENGTH,b[3])
    entry.mesh.node.rotation=self.hitRotation
    self.hitPosition=Rotate(self.hitPosition,self.hitRotation,self.hitOffset)
    entry.mesh.node.position=self.hitPosition
    if alive and age<self.hitWhite-1e-8 then
        if self.pixelSwordFx then return true end
        local flash=self.flashes.blade
        flash.node:SetParent(entry.pivot)
        flash.offset=SetVec(flash.offset,self.bladeFlashX,self.bladeRoot.y,-.015)
        flash.node.position=flash.offset;flash.node.rotation=flash.rotation
        flash.node.enabled=true
        flash.material:SetShaderParameter('MatDiffColor',self.fxAlpha[17])
    elseif (not self.pixelSwordFx) and (self.flashKind~='full_charge' or self.flashLeft<=0) then self.flashes.blade.node.enabled=false end
end

--- Conservative contact confirmation, matching the existing gameplay sector.
--- Reuses the eight bands; no new volume, shader, table or hit is created.
function Rig:ShowContactArc(zone)
    if self.disposed or self.pose~='hand' or self.active~='sword' or self.retiring.weapon then return false end
    self:ClearTrail()
    if self.pixelSwordFx then return true end
    local count=self.trailEnabled and 8 or 4
    local half=math.rad(zone.angle*.5)
    local f,o=zone.forward,zone.origin
    for i=1,count do
        local a=-half+2*half*(i-.5)/count
        local x,z=math.sin(a),math.cos(a)
        local dx,dz=x*f.z+z*f.x,z*f.z-x*f.x
        local radius=zone.radius
        local inner=math.max(0,radius-(self.bladeTip.y-self.bladeRoot.y))
        self:RecordSample(o.x+dx*inner,o.y+.9,o.z+dz*inner,
            o.x+dx*radius,o.y+.9,o.z+dz*radius,dz,0,-dx)
    end
    self.contactArc=true;self.tailLeft=TRAIL_TAIL
    self:DrawBands()
    return true
end

--- Called each frame by the combat owner; no pose/motion inference.
---@param active boolean Actual sword hit_on..hit_off interval.
---@param charge number? Only sword_heavy_charge; nil outside that clip.
function Rig:SetCombatVisual(active,charge)
    if self.disposed then return end
    if self.pose~='hand' then active,charge=false,nil end
    active=active==true
    if active and not self.visualActive then self:ClearTrail() end
    if self.visualActive and not active then self.tailLeft=TRAIL_TAIL end
    if charge==nil and self.visualCharge~=nil then self.chargeFlashed=false end
    self.visualActive,self.visualFresh=active,true
    self.visualCharge=type(charge)=='number' and charge==charge and Clamp(charge,0,1) or nil
end

--- Full charge is event-only/latched; draw/sheath also fire at resolved arrival.
---@param kind string full_charge | draw | sheath
---@return boolean
function Rig:Flash(kind)
    if self.disposed or self.pose=='hidden' or self.retiring.weapon
        or (kind=='full_charge' and (self.active~='sword' or self.visualState~='hand')) then return false end
    if kind~='full_charge' and kind~='draw' and kind~='sheath' then return false end
    if kind=='full_charge' and self.chargeFlashed then return false end
    if self.flashLeft>0 and self.flashKind==kind then return false end
    if kind=='full_charge' then self.chargeFlashed=true end
    if self.flashes.blade then self.flashes.blade.node.enabled=false end
    self.flashes.socket.node.enabled=false
    if self.images[2] then self.images[2].node.enabled=false end
    if kind=='full_charge' and self.pixelSwordFx then
        local pivot=self.entries.sword.pivot
        self.swordVfx:ChargeBurst(pivot:LocalToWorld(self.bladeRoot),pivot:LocalToWorld(self.bladeTip))
        self.flashKind,self.flashLeft=kind,FLASH_TIME
        return true
    end
    self.flashKind,self.flashLeft=kind,FLASH_TIME
    local flash=kind=='full_charge' and self.flashes.blade or self.flashes.socket
    local parent=kind=='full_charge' and self.entries.sword.pivot
        or (kind=='draw' and self.sockets[self.active=='sword' and 'hand_right' or 'hand_left'] or self.sockets['back_'..self.active])
    flash.node:SetParent(parent);flash.node.rotation=flash.rotation
    local size=Catalog.VOXEL_SIZE
    flash.offset=SetVec(flash.offset,kind=='full_charge' and self.bladeFlashX or -1.5*size,
        kind=='full_charge' and self.bladeRoot.y or -1.5*size,-.5*size)
    flash.node.position=flash.offset;flash.node.enabled=true
    flash.material:SetShaderParameter('MatDiffColor',self.fxAlpha[13])
    return true
end

---@param pose string
function Rig:Attach(pose)
    local entry=self.entries[self.active]
    if pose=="hidden" then
        Builder.SetOpacity(entry.mesh,0)
    else
        local socket=self.sockets[pose=="hand" and (self.active=="sword" and "hand_right" or "hand_left") or ("back_"..self.active)]
        entry.pivot:SetParent(socket)
        entry.pivot.position=Vector3.ZERO
        entry.pivot.rotation=Quaternion()
        if pose=='back' and self.hangReady then
            -- Arrivals and holo reform use the same moving target as normal
            -- hanging; never snap one frame back inside the stationary socket.
            entry.pivot.worldPosition=self.hangPosition;entry.pivot.worldRotation=self.hangRotation
        end
    end
    self.attached=pose
end

local function MainAlpha(self,mesh,a)
    mesh.alpha=a;mesh.node.enabled=a>0
    if not mesh.volume then return end
    mesh.volume.material=a>=1 and mesh.opaque or mesh.fade
    if a>0 and a<1 then mesh.fade:SetShaderParameter('MatDiffColor',self.fxAlpha[math.floor(a*16+.5)+1]) end
end

function Rig:StopCombatVisual()
    BowChargeFx.Stop(self.bowChargeFx)
    -- A cancelled move ends the stroke; what is already in the air fades on its own.
    if self.swordVfx then self.swordVfx:Stop() end
    if self.bowVfx then self.bowVfx:DropCharge() end
    self:ClearTrail()
    self.hitAt,self.hitStop,self.hitWhite,self.hitAngle=-math.huge,0,0,0
    self.hitGroup,self.contactArc=nil,false
    self:UpdateHitImpulse()
    self.afterimages=nil;self.afterimagesFresh=false;self.imageElapsed=0
    self.visualActive,self.visualFresh,self.visualCharge=false,false,nil
    self.tailLeft,self.flashLeft,self.chargeFlashed=0,0,false
    if self.flashes.blade then self.flashes.blade.node.enabled=false end
    self.flashes.socket.node.enabled=false
end

function Rig:HideWeapon(weapon)
    MainAlpha(self,self.entries[weapon].mesh,0)
    for _,layer in ipairs(self.layers[weapon]) do layer.node.enabled=false end
    if weapon=='bow' then
        for _,mesh in ipairs(self.bowDrawMeshes) do mesh.node.enabled=false end
        for _,mesh in ipairs(self.bowStrings) do mesh.node.enabled=false end
        self.bowArrow.node.enabled=false
    end
end

function Rig:CancelRetiring()
    local r=self.retiring
    if r.weapon then self:HideWeapon(r.weapon);r.weapon=nil end
end

--- Freeze only already-visible outgoing geometry; latest selection stays the
--- gameplay owner. A second swap cancels this snapshot before taking another.
function Rig:RetireCurrent()
    local r,entry=self.retiring,self.entries[self.active]
    r.elapsed,r.layerMask,r.bowStage,r.arrow=0,0,0,false
    r.alpha=entry.mesh.node.enabled and entry.mesh.alpha or 0
    for i,layer in ipairs(self.layers[self.active]) do
        if layer.node.enabled then r.layerMask=r.layerMask|(1<<(i-1)) end
    end
    if self.active=='bow' then
        for _,mesh in ipairs(self.bowStrings) do mesh.node.enabled=false end
        for i,mesh in ipairs(self.bowDrawMeshes) do if mesh.node.enabled then r.bowStage=i end end
        r.arrow=self.bowArrow.node.enabled
    end
    if r.alpha<=0 and r.layerMask==0 and r.bowStage==0 then return end
    r.weapon=self.active
    r.position=CopyVec(r.position,entry.pivot.worldPosition);CopyRot(r.rotation,entry.pivot.worldRotation)
    entry.pivot:SetParent(self.scene);entry.pivot.worldPosition=r.position;entry.pivot.worldRotation=r.rotation
end

--- Returns leftover frame time for the incoming visual. At most one weapon
--- can be drawn in a frame; outgoing .08s + incoming .08s = .16s swap.
function Rig:AdvanceRetiring(dt)
    local r=self.retiring
    if not r.weapon then return dt end
    local remaining=SWAP_HALF-r.elapsed
    r.elapsed=math.min(SWAP_HALF,r.elapsed+dt)
    if SWAP_HALF-r.elapsed<1e-8 then self:CancelRetiring();return math.max(0,dt-remaining) end
    local a=math.ceil((1-r.elapsed/SWAP_HALF)*6)/6
    local alpha=self.fxAlpha[math.floor(a*16+.5)+1]
    local entry=self.entries[r.weapon]
    MainAlpha(self,entry.mesh,r.alpha*a)
    for i,layer in ipairs(self.layers[r.weapon]) do
        layer.node.enabled=(r.layerMask&(1<<(i-1)))~=0
        if layer.node.enabled then layer.material:SetShaderParameter('MatDiffColor',alpha) end
    end
    if r.weapon=='bow' then
        for i,mesh in ipairs(self.bowDrawMeshes) do
            mesh.node.enabled=i==r.bowStage
            if mesh.node.enabled then mesh.material:SetShaderParameter('MatDiffColor',alpha) end
        end
        self.bowArrow.node.enabled=r.arrow
        if r.arrow then self.bowArrow.material:SetShaderParameter('MatDiffColor',alpha) end
    end
    return 0
end

---@param weapon string
---@return boolean
function Rig:SetActive(weapon)
    if self.disposed or (weapon~="sword" and weapon~="bow") then return false end
    if self.active==weapon then return true end
    for i=#self.events,1,-1 do self.events[i]=nil end -- discard outgoing arrival notifications
    self:CancelRetiring()
    self:RetireCurrent()
    if not self.retiring.weapon then self:HideWeapon(self.active) end
    self:StopCombatVisual();self:SetBowDraw(0)
    if self.swordVfx then self.swordVfx:Clear() end
    self.active,self.config.active=weapon,weapon
    self.transition=nil
    self.visualState,self.hangReady='hidden',false
    self.attached="hidden"
    self.swingOffset,self.swingEuler=Vector3.ZERO,Vector3.ZERO
    -- 切换前 StopCombatVisual 已清空拖尾，无需重复处理。
    self:UpdateTrailColor()
    self:HideWeapon(weapon)
    -- Swapping stows the new weapon; the combat owner may then request hand.
    local nextPose=(self.coveredPose or self.pose)=="hidden" and "hidden" or "back"
    self.pose="hidden"
    self:SetPose(nextPose)
    return true
end

---@param pose string hidden | back | hand
---@return boolean
function Rig:SetPose(pose)
    if self.disposed or (pose~="hidden" and pose~="back" and pose~="hand") then return false end
    if self.coveredPose then self.coveredPose=pose;return true end
    if pose=='hidden' then self:CancelRetiring() end
    if self.pose==pose then
        -- Reasserting hidden is a teardown boundary, even during a dissolve.
        if pose=='hidden' then
            self:StopCombatVisual()
            if self.swordVfx then self.swordVfx:Clear() end
        end
        return true
    end
    for i=#self.events,1,-1 do self.events[i]=nil end -- a redirected flight owns a new arrival
    local previous=self.pose
    self.pose=pose
    self:StopCombatVisual()
    if pose=='hidden' and self.swordVfx then self.swordVfx:Clear() end
    if pose=='hidden' and self.bowVfx then self.bowVfx:Clear() end
    self:SetBowDraw(0)
    if pose=='hidden' then
        self:BeginMotion('dissolve',HIDE_TIME)
        -- No arrow, flash, trail or afterimage survives the setter itself.
        for _,mesh in ipairs(self.bowDrawMeshes) do mesh.node.enabled=false end
        for _,mesh in ipairs(self.bowStrings) do mesh.node.enabled=false end
        self.bowArrow.node.enabled=false
    elseif self.visualState=='hidden' then
        self:Attach('back');self.hangReady=false
        if pose=='hand' then self:BeginMotion('fly_to_hand',.08) -- direct attack cannot wait for a .30s reveal
        else self:BeginMotion('materialize',self.retiring.weapon and SWAP_HALF or REVEAL_TIME);self:EmitEvent('materialize') end
    elseif pose=='hand' then
        self:BeginMotion('fly_to_hand',self.visualState=='materialize' and .08 or .12)
    elseif previous=='hand' or self.visualState=='fly_to_hand' then
        self:BeginMotion('stow',.18)
    else
        -- Reverse an interrupted dissolve in-place: do not teleport its visible
        -- fragments to a back socket. A short flight resolves the new target.
        self:BeginMotion('stow',.16)
    end
    return true
end

---@param self WeaponRig
---@param out Quaternion
local function HandRotation(self,out)
    self.swingRotation:FromEulerAngles(self.swingEuler.x,self.swingEuler.y,self.swingEuler.z)
    local a,b=self.gripRest,self.swingRotation
    out.w=a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z
    out.x=a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y
    out.y=a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x
    out.z=a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w
end

---@param offset Vector3
---@param euler Vector3
function Rig:SetSwing(offset,euler)
    if self.disposed then return end
    self.swingOffset=offset or Vector3.ZERO
    self.swingEuler=euler or Vector3.ZERO
end

--- Current bones + latest SetSwing, without advancing Update or mutating nodes.
--- Call SetSwing with this frame's animation result BEFORE sampling this port.
--- Returned world-space values remain independent of the next sample.
---@return Vector3? position nil when not held in hand / disposed
---@return Quaternion? rotation
function Rig:GetAfterimagePose()
    if self.disposed or self.pose~='hand' or self.visualState~='hand' or self.attached~='hand' then return nil,nil end
    local socket=self.sockets[self.active=='sword' and 'hand_right' or 'hand_left']
    HandRotation(self,self.sampleRotation)
    return socket:LocalToWorld(self.swingOffset),socket.worldRotation*self.sampleRotation
end

---@return table world-space hit description; length is actual geometry, unscaled by reach
function Rig:GetHit()
    local entry=self.entries[self.active]
    local hit=Catalog.Definitions[self.active].hit
    return {origin=entry.pivot:LocalToWorld(Vec(hit.origin)),dir=entry.pivot.worldRotation*Vec(hit.dir),
        length=hit.length,radius=hit.radius}
end

---@return table
function Rig:GetStats(class)
    local progress=self.config.progress
    if self.statsProgress~=progress then
        self.statsProgress=progress
        self.statsByClass={}
        for _,kind in ipairs(Catalog.Classes) do self.statsByClass[kind]=Catalog.Stats(kind,progress) end
    end
    return self.statsByClass[class or self.active]
end

-- Apply only cosmetic values, retaining all fixed geometry and effect pools.
-- Persistence and loadout selection belong to WeaponLoadout, not the renderer.
function Rig:ApplyAppearance(config,deferred)
    if self.disposed then return false,'武器已释放' end
    local blueprint,err=Builder.Compile(config)
    if not blueprint then return false,err end
    local weapon=blueprint.config.weapon
    local entry=self.entries[weapon]
    local previous=entry.mesh.blueprint
    if previous.key==blueprint.key then return true end
    local oldConfig,oldTrail=self.config[weapon],self.trailColors[weapon]
    local wing,finished
    local transaction={}
    function transaction.Rollback()
        if finished then return end
        entry.mesh.blueprint=previous
        self.config[weapon],self.trailColors[weapon]=oldConfig,oldTrail
        if wing then wing.Rollback() end
        Builder.ApplyPalette(self.world,previous.config)
        if weapon==self.active then self:UpdateTrailColor() end
        finished=true
    end
    function transaction.Commit()
        if finished then return end
        if wing then wing.Commit() end
        finished=true
    end
    local ok,reason=pcall(function()
        Builder.ApplyPalette(self.world,blueprint.config)
        if entry.wing then wing=WingVisual.Recolor(entry.wing,blueprint.config.colors,true) end
        entry.mesh.blueprint=blueprint
        if weapon=='sword' then self:AttachWing(entry,blueprint) else self:AttachThorn(entry,blueprint) end
        self.config[weapon]=Catalog.CopyAppearance(weapon,blueprint.config)
        self:PrepareTrailColor(weapon)
        if weapon==self.active then self:UpdateTrailColor() end
    end)
    if not ok then
        local restored,restoreError=pcall(transaction.Rollback)
        return false,tostring(reason)..(restored and '' or '; rollback: '..tostring(restoreError))
    end
    if not deferred then transaction.Commit() end
    return true,nil,transaction
end

-- State storage and motion workspaces are reused across every transition.
function Rig:BeginMotion(state,duration)
    local m=self.motion
    m.elapsed,m.duration=0,duration
    m.visibleFrom=self.entries[self.active].mesh.alpha
    m.arc=SetVec(m.arc,self.active=='sword' and .18 or -.18,.35,0)
    self.visualState,self.transition=state,m
    local pivot=self.entries[self.active].pivot
    m.from=CopyVec(m.from,pivot.worldPosition);CopyRot(m.rotation,pivot.worldRotation)
    m.holo=self:HoloCapable()
    if m.holo then
        -- Projection transition: the blade dissolves where it is (following the
        -- hand or back) and reforms at the target; it never flies through the body.
        for _,layer in ipairs(self.layers[self.active]) do layer.node.enabled=false end
        local out=state~='materialize' and m.visibleFrom>0
        -- A direct attack from hidden (.08s request) reforms faster.
        local outTime=out and HOLO_OUT or 0
        local inTime=state=='dissolve' and 0 or (duration<=.08 and .10 or HOLO_IN)
        m.duration=math.max(1e-3,outTime+inTime)
        m.split=outTime/m.duration
        m.arrived=false
        return
    end
    if state=='fly_to_hand' or state=='stow' then
        for _,layer in ipairs(self.layers[self.active]) do layer.node.enabled=false end
        pivot:SetParent(self.scene)
        pivot.worldPosition=m.from;pivot.worldRotation=m.rotation
    end
end

---@return boolean
function Rig:HoloCapable()
    local entry=self.entries.sword
    return self.active=='sword' and entry~=nil and not entry.authored and WingVisual.HasHolo(entry.wing)
end

-- Keeps the pivot on whichever socket it currently rides (hand pose or back hang).
function Rig:HoldPivot(entry)
    local hand=self.sockets.hand_right
    if entry.pivot.parent==hand then
        entry.pivot.position=self.swingOffset
        HandRotation(self,self.poseRotation)
        entry.pivot.rotation=self.poseRotation
    else
        entry.pivot.worldPosition=self.hangPosition;entry.pivot.worldRotation=self.hangRotation
    end
end

--- Wing sword projection timeline. t in [0,1]; split marks dissolve -> reform.
--- Out: projection glow rises over the solid blade, solid hides, cells blow away.
--- In: cells assemble from the tip down, then the solid blade returns and the glow fades.
function Rig:AdvanceHolo(entry,m,t)
    local state=self.visualState
    local into=state~='dissolve'
    if t<m.split then
        local u=t/m.split
        self.holoSolid,self.holoGlow,self.holoCut=u<.30,math.min(1,u/.30),math.max(0,(u-.30)/.70)
        MainAlpha(self,entry.mesh,1-u)
    elseif into then
        if not m.arrived then
            m.arrived=true
            self:Attach(state=='fly_to_hand' and 'hand' or 'back')
        end
        local v=m.split<1 and (t-m.split)/(1-m.split) or 1
        self.holoSolid,self.holoGlow,self.holoCut=v>=.70,v<.70 and 1 or 1-(v-.70)/.30,math.max(0,1-v/.70)
        MainAlpha(self,entry.mesh,math.max(v,1e-3))
    else
        self.holoSolid,self.holoGlow,self.holoCut=false,0,1
    end
    self:HoldPivot(entry)
    if t>=1 then
        self.transition=nil;self:ClearTrail()
        if state=='dissolve' then
            self:Attach('hidden');self.visualState='hidden';self:EmitEvent('dissolved')
        elseif state=='fly_to_hand' then
            MainAlpha(self,entry.mesh,1)
            self:Attach('hand');self.visualState='hand';self:EmitEvent('blade_draw');self:ArrivalFlash('draw')
        else
            MainAlpha(self,entry.mesh,1);self:Attach('back');self.visualState='hang'
            if state=='materialize' then
                self:EmitEvent('materialized');self:ArrivalFlash('sheath')
                if self.pose=='hand' then self:BeginMotion('fly_to_hand',.12) end
            else
                self.recoil=.12;self:EmitEvent('blade_sheath');self:ArrivalFlash('sheath')
            end
        end
    end
end

-- Sample the actor root after physics/base pose, never the animated backpack
-- or desired velocity. Turning, camera orbit and vertical jumps have zero X/Z
-- travel. Keep this scalar alive through swaps and hand/back transitions.
function Rig:UpdateHangClearance(dt)
    local node=self.controller and self.controller.node
    if not node or dt<=0 then return end
    local position=node.worldPosition
    local goal=0
    if self.hangMotionReady then
        local old=self.hangPreviousRoot
        local x,y,z=position.x-old.x,position.y-old.y,position.z-old.z
        local speed=math.sqrt(x*x+z*z)/dt
        -- Faster than any locomotion, or a large discontinuity: do not turn a
        -- teleport/mount reset into run spacing or drag the old world spring.
        if speed>18 or math.sqrt(x*x+y*y+z*z)>math.max(2,18*dt) then
            self.hangClearance=0;self.hangReady=false
        else
            local rate=self.active=='bow' and HANG_BOW_SPEED_DEPTH or HANG_SPEED_DEPTH
            local limit=self.active=='bow' and HANG_BOW_MAX_DEPTH or HANG_MAX_DEPTH
            goal=math.min(limit,speed*rate)
        end
    end
    self.hangPreviousRoot=CopyVec(self.hangPreviousRoot or Vector3(),position)
    self.hangMotionReady=true
    local depth=self.hangClearance or 0
    local tau=goal>depth and HANG_OPEN_TIME or HANG_CLOSE_TIME
    self.hangClearance=goal+(depth-goal)*math.exp(-dt/tau)
end

-- The small tangential spring follows the socket; the independently damped
-- outward spacing opens promptly and closes about a beat after an actual stop.
-- A teleport resets the spring instead of dragging a weapon across the world.
function Rig:UpdateHang(dt)
    self:UpdateHangClearance(dt)
    local socket=self.sockets['back_'..self.active]
    self.hangForward=Rotate(self.hangForward,(self.backAnchor or self.body).worldRotation,Vector3.FORWARD)
    local f,depth=self.hangForward,self.hangClearance or 0
    local socketPosition=socket.worldPosition
    self.hangTarget=SetVec(self.hangTarget,socketPosition.x-f.x*depth,socketPosition.y-f.y*depth,socketPosition.z-f.z*depth)
    local target=self.hangTarget
    target.y=target.y+(self.backAnchor and .004 or .02)*math.sin(self.visualClock*math.pi*1.2)
    self.hangTarget=target
    if not self.hangReady or Distance(target,self.hangPosition)>2 then
        self.hangPosition=CopyVec(self.hangPosition,target);self.hangVelocity=SetVec(self.hangVelocity,0,0,0)
        CopyRot(self.hangRotation,socket.worldRotation);self.hangReady=true
    else
        local omega=25 -- critically damped lag ~2/omega = .08s
        local decay=math.exp(-omega*dt)
        local p,v=self.hangPosition,self.hangVelocity
        p.x,v.x=SpringAxis(p.x,v.x,target.x,dt,omega,decay)
        p.y,v.y=SpringAxis(p.y,v.y,target.y,dt,omega,decay)
        p.z,v.z=SpringAxis(p.z,v.z,target.z,dt,omega,decay)
        local distance=Distance(p,target)
        local maxLag=self.backAnchor and .012 or .12
        if distance>maxLag then
            local k=maxLag/distance
            p=SetVec(p,target.x+(p.x-target.x)*k,target.y+(p.y-target.y)*k,target.z+(p.z-target.z)*k)
        end
        -- A fast turn must not drag the hilt inward through the coat.
        self.hangForward=Rotate(self.hangForward,(self.backAnchor or self.body).worldRotation,Vector3.FORWARD)
        local f=self.hangForward
        local inward=(p.x-target.x)*f.x+(p.y-target.y)*f.y+(p.z-target.z)*f.z
        if self.backAnchor then
            -- Keep the scalar clearance exact along the coat normal; only the
            -- tiny tangential sway may lag, so turns cannot pull it inward.
            p=SetVec(p,p.x-f.x*inward,p.y-f.y*inward,p.z-f.z*inward)
            local normalVelocity=v.x*f.x+v.y*f.y+v.z*f.z
            v=SetVec(v,v.x-f.x*normalVelocity,v.y-f.y*normalVelocity,v.z-f.z*normalVelocity)
        elseif inward>.025 then
            p=SetVec(p,p.x-f.x*(inward-.025),p.y-f.y*(inward-.025),p.z-f.z*(inward-.025))
        end
        self.hangPosition,self.hangVelocity=p,v
        if self.backAnchor then CopyRot(self.hangRotation,socket.worldRotation)
        else BlendRot(self.hangRotation,self.hangRotation,socket.worldRotation,1-math.exp(-dt/.08)) end
        local a,b=self.hangRotation,socket.worldRotation
        local angle=2*math.acos(Clamp(math.abs(a.w*b.w+a.x*b.x+a.y*b.y+a.z*b.z),0,1))
        if angle>MAX_HANG_ANGLE then BlendRot(self.hangRotation,a,b,1-MAX_HANG_ANGLE/angle) end
    end
    self.recoil=math.max(0,self.recoil-dt)
end

function Rig:ShowLayers(visible)
    local entry=self.entries[self.active]
    MainAlpha(self,entry.mesh,Clamp(visible/6,0,1))
    entry.mesh.node.enabled=false
    for i,layer in ipairs(self.layers[self.active]) do
        layer.node.enabled=i<=visible
        if layer.node.enabled then layer.material:SetShaderParameter('MatDiffColor',self.fxAlpha[17]) end
    end
end

function Rig:ArrivalFlash(kind)
    -- A repeated animation draw/sheath event in the same 80ms window is ignored.
    self.arrivalFresh=self:Flash(kind)
end

function Rig:AdvanceTransition(dt)
    local entry=self.entries[self.active]
    local state=self.visualState
    if (state=='hang' or state=='materialize' or state=='dissolve' and entry.pivot.parent==self.sockets['back_'..self.active])
        and not (self.transition and self.transition.holo) then
        entry.pivot.worldPosition=self.hangPosition;entry.pivot.worldRotation=self.hangRotation
        if self.recoil>0 then
            local p=CopyVec(self.motion.output,self.hangPosition)
            self.motion.curve=Rotate(self.motion.curve,self.body.worldRotation,Vector3.FORWARD)
            local d=self.motion.curve;local amount=(self.backAnchor and .004 or .02)*math.sin((1-self.recoil/.12)*math.pi)
            p=SetVec(p,p.x-d.x*amount,p.y-d.y*amount,p.z-d.z*amount)
            self.motion.output=p
            entry.pivot.worldPosition=p
        end
    end
    local m=self.transition
    if not m then return end
    m.elapsed=math.min(m.duration,m.elapsed+dt)
    if m.duration-m.elapsed<1e-8 then m.elapsed=m.duration end
    local t=Clamp(m.elapsed/m.duration,0,1)
    if m.holo then self:AdvanceHolo(entry,m,t);return end
    if state=='materialize' or state=='dissolve' then
        local fraction=state=='materialize' and (m.visibleFrom+(1-m.visibleFrom)*t) or m.visibleFrom*(1-t)
        self:ShowLayers(math.min(6,math.floor(fraction*6+1e-7)))
        if t>=1 then
            for _,layer in ipairs(self.layers[self.active]) do layer.node.enabled=false end
            self.transition=nil
            if state=='dissolve' then
                self:Attach('hidden');self.visualState='hidden';self:EmitEvent('dissolved')
            else
                MainAlpha(self,entry.mesh,1);self:Attach('back');self.visualState='hang'
                self:EmitEvent('materialized');self:ArrivalFlash('sheath')
                if self.pose=='hand' then self:BeginMotion('fly_to_hand',.12) end
            end
        end
    elseif state=='fly_to_hand' or state=='stow' then
        local goal=self.moveTarget
        if state=='fly_to_hand' then
            local socket=self.sockets[self.active=='sword' and 'hand_right' or 'hand_left']
            goal=CopyVec(goal,socket:LocalToWorld(self.swingOffset))
            HandRotation(self,self.poseRotation)
            CopyRot(self.moveRotation,socket.worldRotation*self.poseRotation)
        else goal=CopyVec(goal,self.hangPosition);CopyRot(self.moveRotation,self.hangRotation) end
        self.moveTarget=goal
        local u=1-(1-t)*(1-t)
        m.curve=Rotate(m.curve,self.body.worldRotation,m.arc)
        local arc=4*u*(1-u)
        m.output=SetVec(m.output,m.from.x+(goal.x-m.from.x)*u+m.curve.x*arc,
            m.from.y+(goal.y-m.from.y)*u+m.curve.y*arc,m.from.z+(goal.z-m.from.z)*u+m.curve.z*arc)
        BlendRot(m.outRotation,m.rotation,self.moveRotation,u)
        entry.pivot.worldPosition=m.output;entry.pivot.worldRotation=m.outRotation
        -- Discrete fade-out / blackout / fade-in while the SAME pooled pivot
        -- follows its arc. No fractional scale, no two-position crossfade.
        local alpha=t<.4 and m.visibleFrom*(1-t/.4) or (t<=.6 and 0 or (t-.6)/.4)
        MainAlpha(self,entry.mesh,math.floor(Clamp(alpha,0,1)*6+1e-7)/6)
        if t>=1 then
            self.transition=nil;self:ClearTrail()
            if state=='fly_to_hand' then
                self:Attach('hand');self.visualState='hand';self:EmitEvent('blade_draw');self:ArrivalFlash('draw')
            else
                self:Attach('back');self.visualState='hang';self.recoil=.12
                self:EmitEvent('blade_sheath');self:ArrivalFlash('sheath')
            end
        end
    end
end

-- Alpha Variants, samples and vector workspaces are pooled outside the FX update.
local function Alpha(self,effect,value)
    effect.material:SetShaderParameter('MatDiffColor',self.fxAlpha[math.floor(Clamp(value,0,1)*16+.5)+1])
end

function Rig:RecordSample(rx,ry,rz,tx,ty,tz,dx,dy,dz)
    local recycled=self.samples[TRAIL_SEGMENTS]
    for i=TRAIL_SEGMENTS,2,-1 do self.samples[i]=self.samples[i-1] end
    self.samples[1]=recycled
    recycled.root=SetVec(recycled.root,rx,ry,rz);recycled.tip=SetVec(recycled.tip,tx,ty,tz);recycled.tangent=SetVec(recycled.tangent,dx,dy,dz)
    self.sampleCount=math.min(TRAIL_SEGMENTS,self.sampleCount+1)
end

---@param entry WeaponRigEntry
function Rig:SampleBlade(entry)
    local root=entry.pivot:LocalToWorld(self.bladeRoot)
    local tip=entry.pivot:LocalToWorld(self.bladeTip)
    local previousRoot,previousTip=self.previousRoot,self.previousTip
    local distance=self.sampleValid and math.max(Distance(root,previousRoot),Distance(tip,previousTip)) or 0
    local bend=(tip.x-root.x)*(previousTip.x-previousRoot.x)
        +(tip.y-root.y)*(previousTip.y-previousRoot.y)+(tip.z-root.z)*(previousTip.z-previousRoot.z)
    if distance>2 or (self.sampleValid and bend<0) then self:ClearTrail() end
    if not self.sampleValid then
        self:RecordSample(root.x,root.y,root.z,tip.x,tip.y,tip.z,0,0,0)
        self.sampleValid=true
    elseif distance>1e-9 then
        local rx,ry,rz=root.x-previousRoot.x,root.y-previousRoot.y,root.z-previousRoot.z
        local tx,ty,tz=tip.x-previousTip.x,tip.y-previousTip.y,tip.z-previousTip.z
        local step=TRAIL_SPACING-self.distanceCarry
        while step<=distance+1e-9 do
            local t=math.min(1,step/distance)
            self:RecordSample(previousRoot.x+rx*t,previousRoot.y+ry*t,previousRoot.z+rz*t,
                previousTip.x+tx*t,previousTip.y+ty*t,previousTip.z+tz*t,(rx+tx)*.5,(ry+ty)*.5,(rz+tz)*.5)
            step=step+TRAIL_SPACING
        end
        self.distanceCarry=(self.distanceCarry+distance)%TRAIL_SPACING
        if self.distanceCarry>TRAIL_SPACING-1e-9 then self.distanceCarry=0 end
    end
    self.previousRoot=CopyVec(previousRoot,root);self.previousTip=CopyVec(previousTip,tip)
end

function Rig:DrawBands()
    local flying=self.visualState=='fly_to_hand'
    local fade=(self.visualActive or flying) and 1 or math.ceil(Clamp(self.tailLeft/TRAIL_TAIL,0,1)*4)/4
    for i,band in ipairs(self.trails) do
        band.node.enabled=i<=math.ceil(self.sampleCount*fade) and self.sampleCount>=2 and fade>0 and (not flying or i<=4) and (self.trailEnabled or i<=4)
        if band.node.enabled then
            local sample=self.samples[i]
            local x,y,z=band.xAxis,band.yAxis,band.zAxis
            y=SetVec(y,sample.tip.x-sample.root.x,sample.tip.y-sample.root.y,sample.tip.z-sample.root.z)
            local length=math.sqrt(y.x*y.x+y.y*y.y+y.z*y.z)
            y=SetVec(y,y.x/length,y.y/length,y.z/length)
            local d=sample.tangent
            local dot=d.x*y.x+d.y*y.y+d.z*y.z
            x=SetVec(x,d.x-dot*y.x,d.y-dot*y.y,d.z-dot*y.z)
            length=math.sqrt(x.x*x.x+x.y*x.y+x.z*x.z)
            if length<1e-6 then
                if math.abs(y.x)<.9 then x=SetVec(x,1-y.x*y.x,-y.x*y.y,-y.x*y.z)
                else x=SetVec(x,-y.z*y.x,-y.z*y.y,1-y.z*y.z) end
                length=math.sqrt(x.x*x.x+x.y*x.y+x.z*x.z)
            end
            x=SetVec(x,x.x/length,x.y/length,x.z/length)
            z=SetVec(z,x.y*y.z-x.z*y.y,x.z*y.x-x.x*y.z,x.x*y.y-x.y*y.x)
            band.xAxis,band.yAxis,band.zAxis=x,y,z
            band.rotation:FromAxes(x,y,z)
            local halfWidth,halfDepth=Catalog.VOXEL_SIZE*2.5,Catalog.VOXEL_SIZE*.5
            band.position=SetVec(band.position,sample.root.x-x.x*halfWidth-z.x*halfDepth,
                sample.root.y-x.y*halfWidth-z.y*halfDepth,sample.root.z-x.z*halfWidth-z.z*halfDepth)
            band.node.worldPosition=band.position;band.node.worldRotation=band.rotation
            -- White centre/accent edges share one solid mesh. Tail recedes in
            -- four discrete steps rather than stacking transparent full-blade strips.
        end
    end
end

---@param entry WeaponRigEntry
---@param dt number
function Rig:UpdateImages(entry,dt)
    if self.pixelSwordFx then return end
    -- Event flash + one silhouette, or up to two silhouettes without the flash.
    -- Also retain only one silhouette over the band for a clean swing outline.
    local limit=((self.sampleCount>=2 or self.flashLeft>0) and 1 or 2)
    local pool=self.active=='sword' and self.images or self.bowImages
    local other=self.active=='sword' and self.bowImages or self.images
    local minimum=self.active=='sword' and self.imageMin or self.bowImageMin
    for i=1,2 do
        local shot=self.afterimages and self.afterimages[i]
        local image=pool[i]
        other[i].node.enabled=false
        local age=shot and (shot.age or 0)+self.imageElapsed or 1
        local life=.10
        local clipOK=shot and type(shot.clip)=='string' and (self.active=='sword' and shot.clip:sub(1,6)=='sword_')
        local valid=i<=limit and clipOK and age>=0 and age<life-1e-8 and Distance(entry.pivot.worldPosition,shot.position)<2
        image.node.enabled=not not valid
        if valid then
            image.node.worldPosition=shot.position+shot.rotation*minimum
            image.node.worldRotation=shot.rotation
            local tail=self.visualActive and 1 or Clamp(self.tailLeft/TRAIL_TAIL,0,1)
            Alpha(self,image,Clamp(math.min(shot.alpha or 1,1-age/life),0,1)*.5*tail)
        end
    end
end

---@param entry WeaponRigEntry
---@param dt number
function Rig:UpdateCharge(entry,dt)
    if self.pixelSwordFx then
        local root=entry.pivot:LocalToWorld(self.bladeRoot)
        local tip=entry.pivot:LocalToWorld(self.bladeTip)
        -- Rings are parented to the blade frame: keep it glued while they play out.
        if self.visualCharge==nil or self.visualCharge>=1 or self.visualActive then self.swordVfx:PlaceBlade(root,tip)
        else self.swordVfx:Charge(root,tip,self.visualCharge,dt) end
        return
    end
    local charge=self.visualCharge
    for _,particle in ipairs(self.particles) do
        particle.node.enabled=charge~=nil and charge<1 and not self.visualActive
        if particle.node.enabled then
            local radius=.24*(1-charge)+.015
            local d=particle.direction
            particle.offset=SetVec(particle.offset,d.x*radius,self.bladeRoot.y+d.y*radius,d.z*radius)
            local point=entry.pivot:LocalToWorld(particle.offset)
            local half=Catalog.VOXEL_SIZE*.5
            particle.position=SetVec(particle.position,point.x-half,point.y-half,point.z-half)
            particle.node.worldPosition=particle.position
        end
    end
end

---@param dt number
function Rig:UpdateFlash(dt)
    self.flashLeft=math.max(0,self.flashLeft-dt)
    if self.flashLeft<1e-8 then self.flashLeft=0 end
    if self.pixelSwordFx and self.flashKind=='full_charge' then
        if self.flashLeft<=0 then self.flashKind=nil end
        return
    end
    local flash=self.flashKind=='full_charge' and self.flashes.blade or self.flashes.socket
    if self.flashLeft<=0 then flash.node.enabled=false;return end
    Alpha(self,flash,math.ceil(self.flashLeft/FLASH_TIME*4)/4*.75)
end

function Rig:UpdateBowVisual()
    local drawn=self.active=='bow' and self.visualState=='hand' and self.bowDraw>.05
    local vibrating=self.bowReleaseAt and self.visualClock-self.bowReleaseAt<.05
    local showString=self.active=='bow' and self.visualState=='hand' and (drawn or vibrating)
    local nock=self:GetBowNockLocal()
    if vibrating then
        local t=self.visualClock-self.bowReleaseAt
        nock=nock+Vector3(.03*math.cos(t*math.pi*60)*(1-t/.05),0,0)
    end
    local bow=self.entries.bow
    local thorn=bow.authoredVisual or bow.thorn
    local bowVisual=bow.authored or ThornVisual
    local thornOn=thorn and thorn.ready and true or false
    -- Thorn bow: limb tips pull toward the archer while drawn; the voxel string follows them.
    local bend=thornOn and drawn and (.02+self.bowStage*.03) or 0
    local tipZ=thornOn and (bowVisual.StringZ(thorn)-bend) or (-2-self.bowStage)*.03
    if thornOn then
        bowVisual.SetBend(thorn,bend);bowVisual.SetStringVisible(thorn,not showString)
        self.thornAim=(drawn or vibrating) and 1 or 0
    end
    for i,mesh in ipairs(self.bowStrings) do
        mesh.node.enabled=showString
        if showString then
            local tip=thornOn and thorn.node.rotation*Vector3(0,(i==1 and 1 or -1)*bowVisual.StringHalf(thorn),tipZ)
                or Vector3(0,(i==1 and 1 or -1)*self.bowHalfHeight,tipZ)
            local delta=tip-nock
            mesh.node:SetDirection(delta:Normalized())
            mesh.node.scale=Vector3(.35,.35,delta:Length()/.03)
            mesh.node.position=nock-mesh.node.rotation*Vector3(.00525,.00525,0)
        end
    end
    for i,mesh in ipairs(self.bowDrawMeshes) do mesh.node.enabled=not thornOn and drawn and i==self.bowStage+1 end
    self.bowArrow.node.enabled=drawn
    if self.active=='bow' and self.visualState=='hand' then
        self.entries.bow.mesh.node.enabled=not (drawn or vibrating)
        if vibrating and not drawn and self.bowDrawMeshes[1] then self.bowDrawMeshes[1].node.enabled=true end
    end
    if drawn then
        local minimum=self.bowArrow.minimum
        local launch=self.entries.bow.mesh.blueprint.hit.origin
        self.bowArrowOffset=SetVec(self.bowArrowOffset,minimum.x+launch[1],minimum.y+launch[2],minimum.z+nock.z)
        self.bowArrow.node.position=self.bowArrowOffset
        self.bowArrow.material:SetShaderParameter('MatDiffColor',self.fxAlpha[17])
        if self.bowDrawMeshes[self.bowStage+1] then self.bowDrawMeshes[self.bowStage+1].material:SetShaderParameter('MatDiffColor',self.fxAlpha[17]) end
    end
end

-- The particle target is the same world-space point passed to Projectile:Fire.
-- This keeps grains attached to the actual nock/launch geometry while the bow
-- follows hand IK and the player moves. It never changes arrow direction or HUD.
function Rig:UpdateBowChargeFx(dt)
    if self.bowVfx then
        local drawing=self.active=='bow' and self.pose=='hand' and self.visualState=='hand'
            and self.attached=='hand' and self.bowDraw>.01 and not self.retiring.weapon and self.trailEnabled
        if drawing then
            local entry=self.entries.bow
            local launch=entry.mesh.blueprint.hit.origin
            local nock=entry.pivot:LocalToWorld(Vector3(launch[1],launch[2],self:GetBowNockLocal().z))
            self.bowVfx:Gather(nock,self:GetBowArrowTip(),self.bowDraw,dt)
        elseif self.bowGathering then
            self.bowVfx:DropCharge()
        end
        self.bowGathering=drawing
        self.bowVfx:Update(dt)
    end
    if not self.bowChargeFx then return end
    local active=self.active=='bow' and self.pose=='hand' and self.visualState=='hand'
        and self.attached=='hand' and self.bowDraw>.01 and not self.retiring.weapon
    local entry=self.entries.bow
    local launch=entry.mesh.blueprint.hit.origin
    local nock=self:GetBowNockLocal()
    local nockWorld=active and entry.pivot:LocalToWorld(Vector3(launch[1],launch[2],nock.z)) or nil
    local tip=active and self:GetBowArrowTip() or nil
    local rotation=entry.pivot.worldRotation
    local modelId=entry.mesh.blueprint.config and entry.mesh.blueprint.config.modelId or 'field'
    BowChargeFx.Update(self.bowChargeFx,dt,{active=active,charge=self.bowDraw,nock=nockWorld,tip=tip,
        arrowLength=self.arrowTip,rotation=rotation,modelId=modelId})
end

function Rig:UpdateMaterializeParticles()
    local state=self.visualState
    local visible=self.pose~='hidden' and state=='materialize'
    local t=visible and self.motion.elapsed/self.motion.duration or 0
    local center=self.entries[self.active].pivot.worldPosition
    for _,particle in ipairs(self.particles) do
        particle.node.enabled=visible
        if visible then
            local radius=.02+.3*(state=='materialize' and 1-t or t)
            local d=particle.direction
            particle.position=SetVec(particle.position,center.x+d.x*radius,center.y+d.z*radius,center.z+d.y*radius)
            particle.node.worldPosition=particle.position
        end
    end
end

function Rig:UpdateGlow()
    if self.visualState~='hang' then return end
    local bucket=math.floor((math.sin(self.visualClock*math.pi*1.2)+1)*3.5)+1
    if bucket~=self.glowBucket then
        self.glowBucket=bucket
        self.world:SetPaletteEntryPBR(Builder.PaletteBase[self.active]+Builder.ChannelOffset.accent,.5,0,.5,self.glowColors[bucket])
    end
end

---@param dt number
function Rig:UpdateCore(dt)
    if self.disposed then return end
    dt=math.max(0,dt)
    self.visualClock=self.visualClock+dt
    if self.swordVfx then
        if not self.visualActive then self.swordVfx:End() end
        self.swordVfx:Update(dt)
    end
    self:UpdateHang(dt)
    -- W2 submits the real hit_on state before Update and performs AfterPose
    -- sweeps afterwards. Never leave its first hit using a mid-flight pivot.
    if self.visualActive and self.visualFresh and self.pose=='hand' and self.visualState=='fly_to_hand' then
        self:CancelRetiring() -- hit timing wins; never sweep using an old/back pivot
        self.motion.elapsed=self.motion.duration
    end
    local motionDt=self:AdvanceRetiring(dt)
    if self.retiring.weapon then self:UpdateBowChargeFx(dt);return end
    self:AdvanceTransition(motionDt)
    local entry=self.entries[self.active]
    if self.visualState=='hand' then
        entry.pivot.position=self.swingOffset
        HandRotation(self,self.poseRotation)
        entry.pivot.rotation=self.poseRotation
    end
    self:UpdateBowVisual()
    -- Sample after the hand pivot and drawn nock have been applied this frame,
    -- so grains follow movement and aim without a frame of launch-point lag.
    self:UpdateBowChargeFx(dt)
    if not self.visualFresh then self:SetCombatVisual(false,nil) end
    self.visualFresh=false
    self.tailLeft=self.visualActive and TRAIL_TAIL or math.max(0,self.tailLeft-dt)
    if self.tailLeft<1e-8 then self.tailLeft=0 end
    if self.afterimagesFresh then self.afterimagesFresh=false else self.imageElapsed=self.imageElapsed+dt end
    self:UpdateFlash(self.arrivalFresh and 0 or dt);self.arrivalFresh=false
    self:UpdateHitImpulse()
    if self.contactArc then self:ClearTrail() end -- one presented contact frame
    if self.visualState~='hand' then
        if self.visualState=='fly_to_hand' and self.active=='sword' and entry.mesh.alpha>0 and not (self.transition and self.transition.holo) then
            self:SampleBlade(entry);self:DrawBands()
        else self:ClearTrail() end
        if self.trailEnabled then self:UpdateMaterializeParticles() end
        self:UpdateGlow()
        self.tailLeft=0;return
    end
    if self.pose~='hand' or self.attached~='hand' or entry.mesh.alpha<1 then self:ClearTrail();self.tailLeft=0;return end
    if self.active~='sword' then self:ClearTrail();self.tailLeft=0;return end
    -- Fed every frame the sword is held: the stroke connects from last frame's blade.
    if self.swordVfx then
        self.swordVfx:Sample(entry.pivot:LocalToWorld(self.bladeRoot),entry.pivot:LocalToWorld(self.bladeTip))
        self:UpdateThrustEmbers(dt)
    end
    if self.visualActive or self.tailLeft>0 then
        if self.visualActive then self:SampleBlade(entry) end
        self:DrawBands();if self.trailEnabled then self:UpdateImages(entry,dt) end
    else self:ClearTrail() end
    if self.trailEnabled then self:UpdateCharge(entry,dt) end
end

local function DisposeAuthored(entry)
    if entry.authored then entry.authored.Dispose(entry.authoredVisual) end
    entry.authored,entry.authoredVisual,entry.authoredId=nil,nil,nil
end

local function SyncAuthored(self,entry,visible)
    local visual=entry.authoredVisual
    if not visual then return false end
    if not (visual.ready or visual.complete) then
        local done,err=entry.authored.Step(visual)
        if done==nil or visual.failed then
            print('WeaponRig: '..entry.authoredId..' upload failed: '..tostring(err or visual.failed))
            DisposeAuthored(entry)
            return false
        end
    end
    SyncFallback(self,entry,visual.ready or visual.complete)
    entry.authored.SetVisible(visual,visible)
    return true
end

--- Wing sword visual (WingSwordVisual): shown instead of the voxel sword mesh when it loads.
--- Hit geometry, sockets, trails and afterimages keep using the voxel blueprint.
---@param entry table sword entry
---@param blueprint table? freshly compiled blueprint (Apply) else entry.mesh.blueprint
function Rig:AttachWing(entry,blueprint)
    blueprint=blueprint or entry.mesh.blueprint
    local modelId=blueprint.config and blueprint.config.modelId
    if modelId=='iron' or modelId=='warden' then
        if entry.wing then
            WingVisual.SetVisible(entry.wing,false)
            WingVisual.SetHolo(entry.wing,0,1)
        end
        if entry.authored and entry.authoredId==modelId then return end
        DisposeAuthored(entry)
        local visual,err=(modelId=='iron' and IronVisual or WardenVisual).New(entry.pivot,Catalog.Definitions.sword.visualTip,blueprint.config.colors)
        if not visual then print('WeaponRig: '..modelId..' sword unavailable, voxel sword kept: '..tostring(err));return end
        entry.authored=(modelId=='iron' and IronVisual or WardenVisual);entry.authoredVisual=visual;entry.authoredId=modelId
        return
    end
    DisposeAuthored(entry)
    local tipY=Catalog.Definitions.sword.visualTip
    local colors=blueprint.config and blueprint.config.colors
    if entry.wing and math.abs((entry.wingTip or 0)-tipY)>1e-6 then
        WingVisual.Dispose(entry.wing);entry.wing=nil
    end
    if self.backAnchor then
        local socket=self.sockets.back_sword
        local p=socket.position;p.z=entry.wing and -.17 or -.22;socket.position=p
    end
    if entry.wing then WingVisual.Recolor(entry.wing,colors)
    else
        local wing,err=WingVisual.New(entry.pivot,tipY,colors)
        if not wing then
            if not Rig.wingWarned then Rig.wingWarned=true;print('WeaponRig: wing sword unavailable, voxel sword kept: '..tostring(err)) end
            return
        end
        entry.wing,entry.wingTip=wing,tipY
    end
    if self.backAnchor then
        local socket=self.sockets.back_sword
        local p=socket.position;p.z=-.17;socket.position=p
    end
end
---@param dt number?
function Rig:SyncWing(dt)
    local entry=self.entries.sword
    if SyncAuthored(self,entry,self.active=='sword' and entry.mesh.alpha>=.5) then return end
    if entry.mesh.blueprint.config.modelId~='wing' then
        BuildFallback(self,entry)
        return
    end
    SyncFallback(self,entry,entry.wing~=nil)
    if not entry.wing then return end
    if self.transition and self.transition.holo and self.active=='sword' then
        WingVisual.SetVisible(entry.wing,self.holoSolid==true)
        WingVisual.SetHolo(entry.wing,self.holoGlow or 0,self.holoCut or 1)
    else
        WingVisual.SetVisible(entry.wing,self.active=='sword' and entry.mesh.alpha>=.5)
        WingVisual.SetHolo(entry.wing,0,1)
    end
    -- Crystal glow: swings/hits spike it, heavy charge holds it, then ~0.3s decay.
    local glow=math.max(0,(self.wingGlow or 0)-(dt or 0)*3.2)
    if self.visualActive then glow=math.max(glow,.55) end
    if self.visualCharge then glow=math.max(glow,.25+.75*self.visualCharge) end
    self.wingGlow=glow
    WingVisual.SetCharge(entry.wing,glow)
    Grains.Update(entry.wing.grains,dt)
end
--- Thorn-flower bow visual (ThornBowVisual): replaces the voxel bow's look in hand and on the back.
--- Nock, draw stages, arrows and the drawn string keep using the voxel blueprint.
---@param entry table bow entry
function Rig:AttachThorn(entry,blueprint)
    if not entry then return end
    blueprint=blueprint or entry.mesh.blueprint
    local modelId=blueprint.config and blueprint.config.modelId
    if modelId=='field' or modelId=='silver' then
        if entry.authored and entry.authoredId==modelId then return end
        DisposeAuthored(entry)
        local visual,err=(modelId=='field' and HunterVisual or SilverVisual).New(entry.pivot,Catalog.Definitions.bow.halfHeight)
        if not visual then print('WeaponRig: '..modelId..' bow unavailable, voxel bow kept: '..tostring(err));return end
        entry.authored=(modelId=='field' and HunterVisual or SilverVisual);entry.authoredVisual=visual;entry.authoredId=modelId
        ThornVisual.SetVisible(entry.thorn,false)
        return
    end
    DisposeAuthored(entry)
    local half=self.bowHalfHeight
    if not half then return end
    if entry.thorn and math.abs((entry.thornHalf or 0)-half)>1e-6 then
        ThornVisual.Dispose(entry.thorn);entry.thorn=nil
    end
    if not entry.thorn then
        local thorn,err=ThornVisual.New(entry.pivot,half)
        if not thorn then
            if not Rig.thornWarned then Rig.thornWarned=true;print('WeaponRig: thorn bow unavailable, voxel bow kept: '..tostring(err)) end
            return
        end
        entry.thorn,entry.thornHalf=thorn,half
        self.sockets.back_bow.rotation=ThornVisual.BackRotation()
    end
end
---@param dt number?
function Rig:SyncThorn(dt)
    local entry=self.entries.bow
    if SyncAuthored(self,entry,self.active=='bow' and entry.mesh.alpha>=.5) then return end
    if entry.mesh.blueprint.config.modelId~='thorn' then
        BuildFallback(self,entry)
        return
    end
    local thorn=entry and entry.thorn
    SyncFallback(self,entry,thorn and thorn.ready and not thorn.failed)
    if not thorn then return end
    if not thorn.ready then ThornVisual.Step(thorn) end
    if thorn.failed then
        ThornVisual.Dispose(thorn)
        entry.thorn=nil
        self.sockets.back_bow.rotation=Quaternion(0,180,35)
        BuildFallback(self,entry)
        return
    end
    if not thorn.ready then return end
    ThornVisual.SetVisible(thorn,self.active=='bow' and entry.mesh.alpha>=.5)
    -- Aim stance eases in/out (~.15s); the voxel string tips follow the rotated limbs (UpdateBowVisual).
    local target=(self.visualState=='hand' and self.thornAim) or 0
    local k=thorn.aimK or 0
    local step=(dt or 0)/.15
    k=k<target and math.min(target,k+step) or math.max(target,k-step)
    thorn.aimK=k
    ThornVisual.SetAim(thorn,k)
end
-- Builder caches blueprints and shares them between rigs: a model swap must
-- copy the blueprint, never write modelId into the cached table.
local function WithModelId(blueprint,modelId)
    local config,copy={},{}
    for k,v in pairs(blueprint.config) do config[k]=v end
    config.modelId=modelId
    for k,v in pairs(blueprint) do copy[k]=v end
    copy.config=config
    return copy
end
-- WeaponStore calls this after a saved equip change. Update also runs it for
-- configuration loaded at startup and gives interrupted model loads a retry.
function Rig:SyncEquipmentModels()
    local slots=self.config.progress.slots
    if self.swordId~=slots.sword.weapon then
        local id=slots.sword.weapon
        self.entries.sword.mesh.blueprint=WithModelId(self.entries.sword.mesh.blueprint,id)
        local _,grade=Catalog.Find(Catalog.Weapons.sword,id)
        self:AttachWing(self.entries.sword,self.entries.sword.mesh.blueprint)
        if self.entries.sword.authoredVisual then
            local colors=self.config.sword.colors
            self.entries.sword.authored.Recolor(self.entries.sword.authoredVisual,colors)
        else WingVisual.SetGrade(self.entries.sword.wing,grade) end
        self.swordId=id
    end
    if self.bowId~=slots.bow.weapon then
        local id=slots.bow.weapon
        self.entries.bow.mesh.blueprint=WithModelId(self.entries.bow.mesh.blueprint,id)
        local _,grade=Catalog.Find(Catalog.Weapons.bow,id)
        self:AttachThorn(self.entries.bow,self.entries.bow.mesh.blueprint)
        if self.entries.bow.authoredVisual then
            if self.entries.bow.authored.Recolor then self.entries.bow.authored.Recolor(self.entries.bow.authoredVisual,self.config.bow.colors) end
        else ThornVisual.SetGrade(self.entries.bow.thorn,grade) end
        self.bowId=id
    end
end

-- Flights and retiring weapons may be parented to the scene. Withdraw their
-- presentation at the source and keep accepting the combat owner's pose requests.
function Rig:SetPresentationHidden(hidden)
    if self.disposed or hidden==(self.coveredPose~=nil) then return end
    if hidden then
        self.coveredPose,self.pose=self.pose,'hidden'
        self:CancelRetiring()
        self.transition,self.visualState,self.attached=nil,'hidden','hidden'
        self:StopCombatVisual()
        if self.swordVfx then self.swordVfx:Clear() end
        if self.bowVfx then self.bowVfx:Clear() end
        self:CancelBow()
        self:HideWeapon('sword')
        self:HideWeapon('bow')
        self:SyncWing(0)
        self:SyncThorn(0)
        self:PopEvents()
    else
        self.pose,self.coveredPose=self.coveredPose,nil
        self.hangReady,self.hangMotionReady,self.recoil=false,false,0
        if self.pose~='hidden' then
            self:Attach(self.pose)
            self.visualState=self.pose=='back' and 'hang' or 'hand'
            MainAlpha(self,self.entries[self.active].mesh,1)
        end
        self:Update(0)
    end
end

function Rig:Update(dt)
    if self.coveredPose then return end
    self:SyncEquipmentModels()
    self:UpdateCore(dt)
    self:SyncWing(dt)
    self:SyncThorn(dt)
    self:ApplyNightFill()
end

--- 夜间武器可读性：k=1 白天原样，k=0 深夜。只写带 night_fill 参数的武器 Surface Shader
--- （剑、弓的手持与背挂模型）；体素后备武器和特效材质没有这个 uniform，写入被忽略。
--- 参数量化到 1/32；换武器 / 重建会换材质，所以强度不变时也每 30 帧补写一次。
---@param k number
function Rig:SetSceneLight(k)
    local fill=math.floor((1-math.max(0,math.min(1,k)))*32+.5)/32
    self.nightFillTarget=fill
end

function Rig:ApplyNightFill()
    local fill=self.nightFillTarget
    if fill==nil then return end
    self.nightFillTick=(self.nightFillTick or 0)+1
    -- 强度不变时每 30 帧补写一次，覆盖新换上 / 重建的武器材质
    if fill==self.nightFill and self.nightFillTick<30 then return end
    self.nightFillTick=0
    self.nightFill=fill
    local value=Variant(fill)
    local roots={}
    for _,entry in pairs(self.entries or {}) do if entry.pivot then roots[#roots+1]=entry.pivot end end
    for _,socket in pairs(self.sockets or {}) do roots[#roots+1]=socket end
    for _,root in ipairs(roots) do
        for _,c in ipairs(root:GetComponents('CustomGeometry',true)) do
            local d=c --[[@as CustomGeometry]]
            for i=0,d.numGeometries-1 do
                local m=d:GetMaterial(i)
                if m then m:SetShaderParameter('night_fill',value) end
            end
        end
    end
end

function Rig:Dispose()
    if self.disposed then return end
    self.disposed=true
    if self.swordVfx then self.swordVfx:Dispose() end
    if self.bowVfx then self.bowVfx:Dispose() end
    for _,layers in pairs(self.layers) do for _,layer in ipairs(layers) do DisposeEffect(self,layer) end end
    for _,mesh in ipairs(self.bowDrawMeshes) do DisposeEffect(self,mesh) end
    DisposeEffect(self,self.bowArrow)
    for _,mesh in ipairs(self.bowStrings or {}) do DisposeEffect(self,mesh) end
    for _,mesh in ipairs(self.flightArrows or {}) do DisposeEffect(self,mesh);mesh.root:Remove() end
    for _,trail in ipairs(self.trails) do self.world:RemoveVolume(trail.volume); trail.material:Dispose() end
    for _,image in ipairs(self.images) do self.world:RemoveVolume(image.volume);image.material:Dispose() end
    for _,image in ipairs(self.bowImages) do self.world:RemoveVolume(image.volume);image.material:Dispose() end
    for _,particle in ipairs(self.particles) do self.world:RemoveVolume(particle.volume);particle.material:Dispose() end
    BowChargeFx.Dispose(self.bowChargeFx);self.bowChargeFx=nil
    for _,flash in pairs(self.flashes) do self.world:RemoveVolume(flash.volume);flash.material:Dispose() end
    for _,entry in pairs(self.entries) do
        WingVisual.Dispose(entry.wing);entry.wing=nil;ThornVisual.Dispose(entry.thorn);entry.thorn=nil
        if entry.authored and entry.authoredVisual then entry.authored.Dispose(entry.authoredVisual);entry.authoredVisual=nil end
        Builder.Dispose(entry.mesh); entry.pivot:Remove()
    end
    self.sockets.back_sword:Remove()
    self.sockets.back_bow:Remove()
    -- Both palms are shared character-owned nodes: never delete, move or reset
    -- them. Our weapon pivots and child flash volumes have already been removed.
    self.trails,self.samples,self.images,self.particles={},{},{},{}
    self.bowImages={}
    self.afterimages=nil
end
return Rig
