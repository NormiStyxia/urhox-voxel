-- Space advances a walking wearer through the orbit, a wing close-up and two
-- samples of the same impact. Step the production wake clock between views.
local scene,fx,eye,player,model
local index,frames=1,0
local elapsed={.83,1.82,2.012,2.117}
function Start()
    scene=Scene()
    scene:CreateComponent('Octree')
    player=scene:CreateChild('Nomi')
    model=require('game.BlockCharacter').Create(player,require('game.NomiYSMData'))
    model:Update(.01,{moveSpeed=0,onGround=true})
    local zone=scene:CreateChild('Zone'):CreateComponent('Zone')
    zone.boundingBox=BoundingBox(Vector3(-30,-30,-30),Vector3(30,30,30))
    zone.ambientColor=Color(.70,.72,.73);zone.fogColor=Color(.37,.42,.47)
    local sun=scene:CreateChild('Sun')
    sun.rotation=Quaternion(50,36,0)
    local light=sun:CreateComponent('Light');light.lightType=LIGHT_DIRECTIONAL
    local stone=Material:new()
    stone:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTexture.xml'))
    stone:SetShaderParameter('MatDiffColor',Variant(Color(.65,.63,.62)))
    local base=scene:CreateChild('Stone')
    base.position=Vector3(0,-.11,0);base.scale=Vector3(7,.2,7)
    local platform=base:CreateComponent('StaticModel')
    platform:SetModel(cache:GetResource('Model','Models/Cylinder.mdl'));platform:SetMaterial(stone)
    eye=scene:CreateChild('Camera')
    eye.position=Vector3(1.55,2.14,4.45);eye:LookAt(Vector3(0,.96,0))
    local cam=eye:CreateComponent('Camera');cam.fov=33
    renderer:SetViewport(0,Viewport:new(scene,cam))
    fx=require('dragon.ButterflyFlight').New(scene)
    fx:InitWards(scene)
    SubscribeToEvent('Update','WardReviewFrame')
end
function WardReviewFrame()
    if input:GetKeyPress(KEY_SPACE) then index=index+1;frames=0 end
    if index>#elapsed then return end
    frames=frames+1
    if frames==1 then
        local t=elapsed[index]
        local function step(dt)
            local time=fx.wardTime+dt
            local feet=Vector3(.72*time,0,0)
            player.position=feet
            fx.time=time
            model:Update(dt,{moveSpeed=.72,onGround=true})
            fx:Wards(dt,{player={time=9-time,flash=time>=2 and math.max(0,2.22-time) or 0,
                angle=.30}},feet,Vector3.ZERO)
        end
        while t-fx.wardTime>1/60 do step(1/60) end
        step(t-fx.wardTime)
        local center=player.position+Vector3.UP*.95
        if index==2 then
            local focus=fx.barriers.player.last.orbit[2]
            eye.position=focus+Vector3(.42,.98,1.34)
            eye:LookAt(focus)
        else
            local offset=index==4 and Vector3(-1.35,1.38,4.15) or Vector3(1.55,1.90,4.15)
            eye.position=center+offset
            eye:LookAt(center)
        end
    elseif frames==8 then print('WARD_VIEW_'..index) end
end
