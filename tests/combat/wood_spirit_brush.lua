-- Use the real actor with a scene/particle binding double. GPU shader output is
-- checked separately by sample_wood_spirit.py. The particle double records spawns and removal without simulating the GPU.
package.path='scripts/?.lua;tests/?.lua;'..package.path
local H=require('combat.actor_roles_support')
Vector2=Vector2 or function(x,y) return {x=x,y=y} end
local fail=false
local oldNew=Material.new
function Material:new()
    local m=oldNew(self)
    function m:SetSurfaceShader(path)
        assert(path=='Shaders/BLGL/WoodSpiritBrush.shader'); return not fail
    end
    return m
end
local oldGet=cache.GetResource
function cache:GetResource(kind,path)
    if kind=='CascadeParticleSystem' then
        local f=assert(io.open('assets/'..path));f:close()
        if not fail then return path end
        return nil
    end
    assert(path~='Textures/fx/WoodSpiritBrush.png','the ground warning must be texture-free')
    return oldGet(self,kind,path)
end
local shots={}
CASCADE_POOL_NONE=0
CascadeParticle={SpawnEmitterAttached=function(effect,parent,pos,rotation,scale,auto,mode,activate)
    assert(not auto and not activate and mode==0)
    local node=parent:CreateChild('one_shot'); node.position=pos
    local inst={effect=effect,node=node}
    function inst:SetFloatParameter(k,v) self[k]=v end
    function inst:SetVectorParameter(k,v) self[k]=v end
    function inst:Activate(reset) assert(reset and self.Size and self.Tint and self.Count>0);shots[#shots+1]=self end
    return inst
end}
local function spawn(index)
    local e=assert(H.newVisual('WoodSpirit'));e.aggro=true
    local target=Vector3(0,0,index==2 and 2.15 or 1.15)
    e:Face(target);e.lastTarget=target;e.attackIndex=index-1;assert(e:StartAttack());return e,target
end
for idx=1,2 do
    shots={}
    local e,target=spawn(idx); local pool=e.woodFX
    assert(pool.warnings.line.lane==1 and pool.warnings.fan.lane==0)
    H.T.Tick(e,.20,target);H.T.Near(pool.warnings[e.attack.warning].phase,.20/e.attack.telegraph)
    H.T.Tick(e,e.attack.telegraph-.20+e.attack.finish+.01,target)
    assert(#shots==(idx==1 and 3 or 6))
    for i,s in ipairs(shots) do
        local group=(i-1)%3+1
        if group==2 then assert(s.effect:find('Dust') and s.node.position.y<.05)
        elseif group==3 then assert(s.effect:find('Chips') and s.Count==4)
        else assert(s.effect:find('Flash') and s.Life<=.10) end
    end
    assert(pool.corePulse>0 and pool.coreMaterial.rage_glow>0)
    e:Stagger(1,false);assert(#pool.bursts==0 and pool.coreMaterial.rage_glow==0)
    for _,s in ipairs(shots) do assert(s.node.removed) end
    e:Destroy()
end
fail=true; local e,target=spawn(2);H.T.Tick(e,.47,target)
assert(e.warning.visible and e.visual.warnings.line.enabled and e.woodFX.slots[1].node.enabled)
e:Destroy()
print('PASS WoodSpirit: advancing fan/lane materials, genuine Flash/Dust/Chips resource bindings, ground/contact origins, core pulse, interrupted emitter removal and fallback')
