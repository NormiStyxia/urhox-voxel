-- Shader/node contract, using actual attack updates and the normal cleanup entry points.
package.path='scripts/?.lua;tests/?.lua;'..package.path
local H=require('combat.actor_roles_support')
Vector2=Vector2 or function(x,y) return {x=x,y=y} end
local FX=require('combat.enemies.actors.RuinConstructFX')
local target=Vector3(0,0,8)
local e=assert(H.newVisual('RuinConstruct'))
local marks=assert(e.optics.marks)
local normal=Vector3(.6,0,-.8)
e.world.RaycastSingle=function(_,ray,d)
    local denom=ray.direction.x*normal.x+ray.direction.z*normal.z
    if math.abs(denom)<.001 then return {hit=false} end
    local t=((4-ray.origin.z)*normal.z-ray.origin.x*normal.x)/denom
    return {hit=t>=0 and t<=d,distance=t,position=ray.origin+ray.direction*t,normal=normal}
end
e.aggro=true;e.lastTarget=target;e:Face(target);e.attackIndex=1;e:StartAttack()
H.T.Tick(e,.31,target);assert(marks[1].node.enabled and not marks[2].node.enabled)
H.T.Tick(e,.78,target);assert(marks[2].frame>=5 and not marks[3].node.enabled)
H.T.Tick(e,.25,target);assert(marks[3].node.enabled and marks[4].node.enabled and marks[5].node.enabled)
assert(marks[3].frame~=marks[4].frame and marks[3].runs==marks[4].runs)
local hit=e.beamWall
assert((marks[5].node.position-(hit.position+normal*.018)):Length()<.00001)
assert((marks[5].node.lookAt-marks[5].node.position-normal):Length()<.00001)
H.T.Tick(e,3.05,target);assert(marks[6].node.enabled and e:PartEnabled(e.parts.core.spec))
assert(not marks[5].node.enabled and not marks[3].node.enabled)
assert(e:Stagger(.5,false));for _,m in ipairs(marks) do assert(not m.node.enabled) end
assert(not e:PartEnabled(e.parts.core.spec));e:SetActive(false);e:Destroy()
assert(marks[5].node.removed and marks[6].node.removed)

local get,new=cache.GetResource,Material.new
for _,failure in ipairs({'texture','shader','sampler'}) do
    cache.GetResource=function(c,k,p) if k=='Texture2D' and failure=='texture' then return nil end;return get(c,k,p) end
    Material.new=function(...)
        local m=new(...)
        if failure=='shader' then m.SetSurfaceShader=function() return false end end
        if failure=='sampler' then m.SetSurfaceTexture=function() return false end end
        return m
    end
    local fx=FX.New(H.scene);assert(not fx.marks)
    fx:Draw(Vector3.ZERO,Vector3.FORWARD,4,1,1,true,true,nil,.25)
    assert(fx.rings[1].enabled and fx.halo.enabled and fx.spine.enabled and fx.sparks[1].enabled)
    fx:Hide();assert(not fx.root.enabled);fx:Destroy()
end
Material.new,cache.GetResource=new,get
print('PASS construct optics: 6 painted layers, separate phases, oblique wall, vent gate, freeze, disposal, 3 fallback paths')

-- This mock intentionally does not cascade parent.enabled to descendants.
local function hidden(fx)
    assert(not fx.root.enabled)
    for _,n in ipairs(fx.root.children) do assert(n.enabled==false,n.name..' survived') end
    for _,m in ipairs(fx.marks or {}) do assert(m.node.enabled==false,m.node.name..' survived') end
end
for _,exit in ipairs({'normal','frozen','death','disabled','clear','destroy'}) do
    local actor=assert(H.newVisual('RuinConstruct'))
    local fx=actor.optics
    hidden(fx)
    actor.aggro=true;actor.lastTarget=target;actor:Face(target);actor.attackIndex=1;actor:StartAttack()
    H.T.Tick(actor,.8,target);assert(fx.guide.enabled and fx.axis.enabled)
    H.T.Tick(actor,.5,target);assert(fx.halo.enabled and fx.spine.enabled and fx.tip.enabled and fx.sparks[1].enabled)
    if exit=='normal' then H.T.Tick(actor,3.05+2.35,target)
    elseif exit=='frozen' then assert(actor:Stagger(.4,false))
    elseif exit=='death' then assert(actor:ApplyHit({dmg=9999,part='torso',kind='arrow'}).killed)
    elseif exit=='disabled' then actor:SetActive(false)
    elseif exit=='clear' then actor:ClearExtras()
    else actor:Destroy() end
    hidden(fx)
    if exit~='destroy' then actor:Destroy() end
end
print('PASS construct explicit component cleanup after completion, freeze, death, disable, clear, destroy')

-- Instrument the actual Light/SoundSource3D component boundary. Ordinary
-- geometry still goes through the shared visual mock and the production actor.
do
    local methods=getmetatable(H.scene).__index
    local component,resource=methods.CreateComponent,cache.GetResource
    local oldLight,oldSound=LIGHT_POINT,SOUND_EFFECT
    LIGHT_POINT,SOUND_EFFECT=0,'Effect'
    methods.CreateComponent=function(node,kind)
        if kind=='Light' then return {} end
        if kind=='SoundSource3D' then return {plays=0,SetDistanceAttenuation=function() end,
            Play=function(s,asset,hz,gain) assert(hz>0 and gain>0);s.asset=asset;s.plays=s.plays+1;s.playing=true end,
            Stop=function(s)s.playing=false end} end
        return component(node,kind)
    end
    cache.GetResource=function(c,kind,path)
        if kind=='Sound' then
            local f=assert(io.open('assets/'..path,'rb'));f:close()
            return {frequency=44100,path=path}
        end
        return resource(c,kind,path)
    end
    for _,exit in ipairs({'finish','freeze','death','disable','reset','destroy'}) do
        local actor=assert(H.newVisual('RuinConstruct'));local fx=actor.optics
        actor.world.RaycastSingle=function(_,ray,d)
            local t=(4-ray.origin.z)/ray.direction.z
            return {hit=t>=0 and t<=d,distance=t,position=ray.origin+ray.direction*t,normal=Vector3(0,0,-1)}
        end
        actor.aggro=true;actor.lastTarget=target;actor:Face(target);actor.attackIndex=1;actor:StartAttack()
        assert(fx.audio.charge.src.playing and fx.audio.charge.src.plays==1)
        H.T.Tick(actor,.20,target)
        assert(fx.stars[1].enabled and fx.streams[1].enabled and not fx.wheels[1].rim.enabled)
        local outer=fx.stars[1].position:Length()
        H.T.Tick(actor,.88,target)
        assert(fx.stars[1].position:Length()<outer*.55 and fx.coreLevel==1)
        H.T.Tick(actor,.17,target)
        assert(not fx.audio.charge.src.playing and fx.audio.beam.src.playing and fx.audio.impact.src.playing)
        assert(fx.lamp.enabled and fx.lamp.brightness>1 and fx.lamp.range==6 and fx.bursts[1].enabled)
        local a,b=fx.wheels[1].rim.rotation.angle,fx.wheels[2].rim.rotation.angle
        H.T.Tick(actor,.01,target);assert(fx.wheels[1].rim.rotation.angle==a)
        H.T.Tick(actor,.08,target)
        assert((fx.wheels[1].rim.rotation.angle-a)*(fx.wheels[2].rim.rotation.angle-b)<0)
        assert(fx.audio.impact.src.plays==1 and fx.audio.beam.src.plays==1)
        if exit=='finish' then H.T.Tick(actor,5.2,target)
        elseif exit=='freeze' then actor:Stagger(.5,false)
        elseif exit=='death' then actor:ApplyHit({dmg=9999,kind='arrow',part='torso'})
        elseif exit=='disable' then actor:SetActive(false)
        elseif exit=='reset' then assert(actor:Reset())
        else actor:Destroy() end
        assert(not fx.lamp.enabled and fx.lamp.brightness==0 and fx.coreLevel==0)
        for _,n in ipairs(fx.root.children) do assert(not n.enabled,n.name) end
        for _,n in ipairs(fx.bursts) do assert(not n.enabled) end
        for _,v in pairs(fx.audio) do assert(not v.node.enabled and not v.src.playing) end
        if exit~='destroy' then actor:Destroy() end
    end
    methods.CreateComponent,cache.GetResource=component,resource
    LIGHT_POINT,SOUND_EFFECT=oldLight,oldSound
end
print('PASS construct: four spiral intakes, overload, 13 Hz focus plates, impact sparks, light and 3 positional sounds, six exits')

-- Inspect the vertices actually submitted to the floor mesh at a court step.
do
    local actor=assert(H.newVisual('RuinConstruct'))
    local fx=actor.optics
    local vertices={}
    fx.floorRail.DefineVertex=function(_,v) vertices[#vertices+1]=v end
    actor.world.RaycastSingle=function(_,ray,d)
        if ray.direction.y<-.9 then
            local y=ray.origin.z>=2 and .50 or 0
            return {hit=true,normal=Vector3.UP,distance=ray.origin.y-y}
        end
        local dz=ray.direction.z
        local t=dz>.01 and (4-ray.origin.z)/dz or -1
        return {hit=t>=0 and t<=d,distance=t,position=ray.origin+ray.direction*t,normal=Vector3(0,0,-1)}
    end
    actor.aggro=true;actor.lastTarget=target;actor:Face(target);actor.attackIndex=1;actor:StartAttack()
    assert(fx.axis.enabled and fx.guide.enabled and #vertices>0 and not actor.warning.visible)
    local low,high,left,right,far=10,-10,1,-1,0
    for _,v in ipairs(vertices) do
        low,high=math.min(low,v.y),math.max(high,v.y)
        left,right,far=math.min(left,v.x),math.max(right,v.x),math.max(far,v.z)
    end
    H.T.Near(high-low,.50);H.T.Near(right-left,.68);H.T.Near(far+actor.beamOrigin.z,4)
    local elapsed=0
    for _,point in ipairs({{1.01,0},{1.03,1},{1.08,0},{1.12,1},{1.17,0}}) do
        H.T.Tick(actor,point[1]-elapsed,target);elapsed=point[1]
        assert(fx.flash==point[2] and actor.directionLocked==(elapsed>=1.02))
    end
    H.T.Tick(actor,.03,target)
    assert(fx.starburst.enabled and fx.shock.enabled and fx.starEdge.enabled and not fx.axis.enabled)
    local pose={}
    actor.config.posePart(actor,'torso',pose);H.T.Near(pose.z,-.15)
    for _,w in ipairs(fx.wheels) do
        assert(w.rim.enabled and w.liner.enabled and w.gem.enabled)
        local pos=w.rim.position
        local radius=math.sqrt(pos.x^2+pos.y^2);assert(radius>=.60 and radius<=.85)
    end
    H.T.Tick(actor,2.92,target)
    assert(not fx.starburst.enabled and not fx.spine.enabled and fx.beamPass.tear>.70)
    H.T.Tick(actor,.18+2.35,target);hidden(fx);actor:Destroy()
end
print('PASS construct: full clipped 0.68 m floor projection over a step, two lock flashes, ignition recoil, plates, late tear')
