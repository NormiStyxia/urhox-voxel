-- Fault presentation in a mock scene: crack / stone material binding, staged telegraph,
-- translate-not-scale eruption, danger stripped with the hit window, crumble, cleanup, fallback.
local H=dofile('tests/combat/actor_roles_support.lua')
local F=require('combat.enemies.actors.RockColossusFault')
local newMaterial=Material.new
local failure,bound=nil,{}
function Material:new()
    local m=newMaterial(self)
    function m:SetSurfaceShader(path)
        assert(path=='Shaders/BLGL/RockFaultCrack.shader' or path=='Shaders/BLGL/RockFaultStone.shader',path)
        bound[path]=(bound[path] or 0)+1
        return failure~='shader'
    end
    return m
end
local e,_,combat=H.newLogic('RockColossus');local target=Vector3(1.3,0,3)
-- No texture atlas any more: the whole effect is procedural.
assert(F.Atlas==nil)
-- Shards are a cluster of leaning slabs, not one extruded prism: three slabs, roots below
-- ground, every vertex carries its height along the slab for the shader.
local tris,slabs=F.Mesh(1,1.55)
assert(#slabs==3 and #tris==3*(3*8+2))
local low,high,used=0,0,{}
for _,t in ipairs(tris) do
    used[t[1]]=true
    for k=2,4 do
        local p=t[k];low,high=math.min(low,p[2]),math.max(high,p[2])
        assert(p[4]>=0 and p[4]<=1)
    end
end
assert(used[1] and used[2] and used[3] and low<-.2 and high>1.3 and high<1.55*1.3)
local a,b=F.Mesh(1,1),F.Mesh(2,1)
assert(a[1][2][1]~=b[1][2][1],'neighbouring sections lean to opposite sides')

for _,case in ipairs({'ok','shader'}) do
    failure=case;bound={}
    local f=F.New(H.scene)
    assert(bound['Shaders/BLGL/RockFaultCrack.shader']==5 and bound['Shaders/BLGL/RockFaultStone.shader']==5)
    assert(f.vfx==nil,'no particle system in the mock: pooled chips stay the fallback')
    f:Lock(e);assert(f.sections[5].crackdanger>=.6 and f.sections[5].crackfade==1)
    f:Telegraph(.48)
    local first,last=f.sections[1],f.sections[5]
    assert(first.warn and last.warn and first.marker.enabled and not first.rock.enabled)
    assert(first.crackreveal>last.crackreveal and last.crackreveal<0,'the crack tears forward section by section')
    assert(first.crackheat>0 and first.crackdanger>=.62 and first.crackdanger<1)
    assert(first.crackflash and first.crackflash>0 and first.crackflash<1,'telegraph pulses')
    if case=='ok' then assert(first.mats.crack.reveal==first.crackreveal and first.mats.crack.offset==first.distance)
    else assert(first.mats.crack.reveal==nil) end
    f:Telegraph(1);assert(first.crackdanger==1 and last.crackreveal>=1,'footprint edge is lit before the first eruption')
    -- Eruption: the shards translate out of the ground, overshoot and settle. Never a Y scale.
    f:Step(e,F.IMPACT+.02,.01,target)
    assert(first.erupted and first.rock.enabled and first.rock.scale.y==1 and first.rock.position.y<0 and last.warn)
    assert(last.crackheat>first.crackheat-1 and last.crackdanger==1)
    f:Step(e,F.IMPACT+F.BURST,.01,target);assert(first.rock.position.y>0,'overshoot')
    f:Step(e,F.IMPACT+F.SETTLE,.01,target);assert(math.abs(first.rock.position.y)<1e-6 and first.stoneheat==1)
    -- The frame the hit window closes, the danger read is gone; the stone is just stone.
    f:Step(e,F.IMPACT+F.RISE+.001,.01,target);assert(first.crackdanger==0 and first.stoneerode==0)
    f:Step(e,F.IMPACT+F.RISE+.11,.01,target);assert(first.stoneheat==0 and first.crackheat==0 and first.rock.enabled)
    -- Crumble from the tip down. No sinking back into the ground.
    f:Step(e,F.IMPACT+F.HOLD+.1,.01,target)
    assert(first.crumbled and first.stoneerode>0 and first.rock.scale.y==1 and math.abs(first.rock.position.y)<1e-6)
    assert(first.rock.enabled==(case=='ok'))
    f:Step(e,F.IMPACT+F.END+.01,.01,target);assert(not first.rock.enabled and not first.marker.enabled)
    f:Clear();assert(not f.root.enabled and not f.active)
    f:Lock(e);assert(first.crackreveal<0 and first.crackfade==1 and first.stoneerode==0 and not first.rock.enabled)
    f:Destroy();assert(not f.root and combat.hits==0)
end
Material.new=newMaterial;e:Destroy()
print('PASS RockColossus fault: procedural crack + lit shards, progressive tear, translate/overshoot/settle, danger off with the hit window, tip-down crumble, cleanup and shader fallback')
