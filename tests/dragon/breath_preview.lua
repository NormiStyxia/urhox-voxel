-- Maker Web review scene. Space advances to the next sample. Real variant
-- rigs, controller poses, voxel ray hits and ground paint share one arena.
local Rig=require('dragon.DragonRig')
local Variants=require('dragon.DragonVariants')
local Controller=require('dragon.DragonAnimationController')
local Breath=require('dragon.DragonBreath')
local Stream=require('dragon.DragonStream')
local scene,world,eye,floorInfo,rig,ctrl,breath,stream
local view,tick,ready=1,0,false
local target=Vector3(0,0,8)
local probes={}
local frames={48,66,48,11,16,16}

local function dragon(id)
    if stream then stream:Destroy();breath:Destroy();rig:Destroy() end
    rig=Rig.Build(scene,world,nil,Variants.Get(id))
    ctrl=Controller.New(rig,world)
    breath=Breath.New(scene,rig,ctrl,id,floorInfo)
    assert(breath:Available(),id..' missing breath')
    stream=Stream.New(scene,breath)
    breath.aimTarget=target
    ctrl:Teleport(Vector3.ZERO,0)
end

local function camera()
    local at=Vector3(0,2.12,3.8)
    local offset=Vector3(-16,5.8,3.9)
    if view==4 then at=Vector3(0,2.65,1.2);offset=Vector3(-11.8,3.8,4.4) end
    if view==6 then at=Vector3(0,1.0,6.0);offset=Vector3(-12,6.2,3.6) end
    eye.position=at+offset
    eye:LookAt(at)
end

function Start()
    math.randomseed(1904)
    scene=Scene()
    scene:CreateComponent('Octree')
    world=scene:CreateComponent('VoxelPhysicsWorld')
    local zone=scene:CreateChild('Environment'):CreateComponent('Zone')
    zone.boundingBox=BoundingBox(Vector3(-65,-25,-65),Vector3(65,35,65))
    zone.ambientColor=Color(.45,.44,.48)
    zone.fogColor=Color(.15,.17,.19)
    zone.bloomMode=BLOOM_MODE_UE
    zone.bloomUEThreshold=1.2;zone.bloomUEIntensity=.45
    local sun=scene:CreateChild('Light')
    sun.direction=Vector3(.5,-.80,.3)
    local light=sun:CreateComponent('Light')
    light.lightType=LIGHT_DIRECTIONAL;light.brightness=.88
    local n,s=108,.35
    local origin=Vector3(-n*s/2,-s,-n*s/2)
    world:SetPaletteEntry(60,Color(.33,.34,.36),2)
    world:SetPaletteEntry(61,Color(.31,.32,.34),2)
    local floor=world:CreateVolume(n,1,n,s,origin)
    local grid=floor:GetGrid()
    grid:FillBox(0,0,0,n-1,0,n-1,true)
    for x=0,n-1 do for z=0,n-1 do grid:SetVoxelMaterial(x,0,z,60+((x//5+z//5)%2)) end end
    floor.destructible=false
    world:FinalizeVolume(floor);floor:RebuildGeometry()
    floorInfo={volume=floor,origin=origin,cell=s}
    eye=scene:CreateChild('Camera')
    local cam=eye:CreateComponent('Camera');cam.fov=44
    renderer:SetViewport(0,Viewport:new(scene,cam))
    -- Draw the production terrain variants briefly to exercise their scorch
    -- passes in WebGL before the six review frames are captured.
    for i,path in ipairs({'RuinsGround','RuinsVoxel'}) do
        local node=scene:CreateChild('ScorchMaterialProbe')
        node.position=Vector3(i,0,4)
        local model=node:CreateComponent('StaticModel')
        model:SetModel(cache:GetResource('Model','Models/Box.mdl'))
        local mat=Material:new()
        assert(mat:SetSurfaceShader('Shaders/BLGL/'..path..'.shader'))
        if i==2 then mat:SetSurfaceTexture('palette_tex',world:GetPaletteTexture()) end
        mat:SetShaderParameter('scorch_patch',Variant(Vector4(i,.5,4,1)))
        mat:SetShaderParameter('scorch_heat',Variant(.82))
        model:SetMaterial(mat)
        probes[i]=node
    end
    Breath.Register(Controller)
    dragon('medium')
    camera()
    SubscribeToEvent('Update','ReviewBreathFrame')
end

function ReviewBreathFrame()
    if ready then
        if not input:GetKeyPress(KEY_SPACE) then return end
        view=view+1;tick=0;ready=false
        if view>6 then stream:Destroy();breath:Destroy();rig:Destroy();print('BREATH_RELEASED');return end
        if view==3 then dragon('red_dragon') end
        if view==2 or view==4 then stream:Update(0,false,target,true);assert(breath:Trigger()) end
        camera()
    end
    if view>6 then return end
    if view==1 and tick==10 then
        for _,node in ipairs(probes) do node:Remove() end
        probes={}
    end
    local dt=1/30
    ctrl:Update(dt)
    stream:Update(dt,view==1 or view==3,target,true)
    breath:Update()
    tick=tick+1
    if tick==frames[view] then
        print(('BREATH_SAMPLE %d %s state=%s at=%.3f stream=%s hit=%s'):format(view,rig.spec.id,ctrl.state,ctrl.stateT,tostring(stream.active),tostring(breath.hitPos)))
        ready=true
        print('BREATH_VIEW_'..view)
    end
end
