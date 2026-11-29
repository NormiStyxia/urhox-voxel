-- Jump cancels every light stage on the same frame, then movement is free.
local S=dofile('tests/combat/core_support.lua')
local A=require('combat.CombatAnim')
local State=require('combat.CombatState')
local C=require('combat.CombatMoves')
local D=require('combat.AnimClips')
local rig={SetActive=function()end,SetPose=function()end,GetStats=function()return {attack=10,speed=1,reach=1,poise=6}end}
local function New(weapon)
    State.Configure{rig=rig,explicitSelection=true,weapon=weapon};State.Enter();State.FinishTransition();State.Activity(true)
    return C.New{anim=A.New(S.anim.character(),nil),state=State,rig=rig,
        forward=function()return Vector3.FORWARD end,position=function()return Vector3.ZERO end,enemies=function()return {}end}
end
for stage,row in ipairs(D.Combo) do
    local clip=D.Clips[row.id]
    for _,at in ipairs({.02,clip.phases.active[1]+.01,clip.dur-.05}) do
        local m=New();m.combo=stage-1;assert(m:Action('light') and m.clip==row.id)
        m:Update(at,{allowed=true});assert(m.clip==row.id)
        m:Update(.01,{allowed=true,jump=true,onGround=true})
        assert(m.clip==nil and not m.hitOpen and m:MoveScale()==1,'jump frees movement on the same frame')
        assert(m.motion:Length()==0,'no leftover lunge after the cancel')
    end
end
-- Heavy release and charge are committed; jump does not cancel them.
local m=New();assert(m:Action('heavy'));m:Update(.05,{allowed=true,jump=true,onGround=true})
assert(m.clip=='sword_heavy_release')
-- In the air, jump has no effect on the ordinary light attack.
m=New();m.o.airState=function(out)out.onGround,out.height,out.y=false,2,2;return out end
assert(m:Action('light') and m.clip=='sword_light_1')
m:Update(.01,{allowed=true,jump=true,onGround=false});assert(m.clip=='sword_light_1')
print('PASS jump cancels all five light stages at start/active/recovery; heavy stays committed; airborne light uses ordinary rules')

for _,edge in ipairs({'attack','attackTap'}) do
    m=New()
    m:Update(.01,{allowed=true,[edge]=true,jumpReady=true})
    assert(not m.clip and not m.buffer and m.combo==0)
    m:Update(.01,{allowed=true,attack=edge=='attack'})
    assert(not m.clip,'losing edge must not reappear next frame')
end
m=New();assert(m:Action('light'))
local original=m.handle
m.buffer,m.bufferUntil='light',m.age+.3
m.stamina.value=0
assert(not m:TryWeaponSkill(nil,true) and m.handle==original and m.buffer=='light' and m.combo==1)
m.stamina.value=100;m.comboCooldownUntil=.5
assert(not m:TryWeaponSkill(nil,true) and m.handle==original and m.stamina.value==100)
m.comboCooldownUntil=nil;m.airThrustUsed=true
assert(not m:TryWeaponSkill(nil,false) and m.handle==original and m.buffer=='light')
m:Update(.17,{allowed=true,onGround=true})
assert(not State.CanUseTime() and m:TryWeaponSkill(nil,true))
assert(m.clip=='sword_heavy_release' and not m.hitPending and not m.buffer and m.combo==0 and m.stamina.value==75)
m:Update(.01,{allowed=true,attackTap=true,jumpReady=true})
assert(m.jumpLocked and not m.buffer)
m=New('bow')
local shots=0
m.o.fire=function() shots=shots+1;return true end
m:Update(.01,{allowed=true,attack=true});m:Update(.36,{allowed=true,attack=true})
m:Update(.01,{allowed=true});assert(m.pendingFire)
assert(m:TryWeaponSkill(nil,false) and m.pendingFire.stats.skill)
m:AfterPose();assert(shots==1)
for frame=1,75 do
    m:Update(.016,{allowed=true,attackTap=frame==2,jumpReady=frame==2})
    m:AfterPose()
end
assert(shots==1 and not m.buffer,'only the skill bolt survives')
m=New('bow');m.o.fire=function() shots=shots+1;return true end
m:Update(.01,{allowed=true,attack=true});m:Update(.36,{allowed=true,attack=true})
m:Update(.01,{allowed=true});m:AfterPose();assert(shots==2)
m:Update(.01,{allowed=true,jumpReady=true,attackTap=true});m:AfterPose()
assert(shots==2 and not m.clip and not m.buffer,'already emitted projectile is not recalled')
m=New();m:Play('knockdown')
assert(not m:TryWeaponSkill(nil,true) and m.clip=='knockdown' and m.stamina.value==100)
for _,settled in ipairs({false,true}) do
    m=New()
    local hits=0
    local target={active=true,GetHurtShapes=function()return {{id='body',center=Vector3(0,1,1),radius=.3}} end,
        ApplyHit=function()hits=hits+1;return {hit=true} end}
    m.o.enemies=function()return {target} end
    assert(m:Action('light'))
    m:Update((D.Clips.sword_light_1.phases.active[1]+.01)/.9,{allowed=true,attackTap=true})
    assert(m.hitPending and m.buffer=='light')
    if settled then m:AfterPose() end
    m:Update(.01,{allowed=true,jumpReady=true,attackTap=true})
    for frame=1,50 do m:AfterPose();m:Update(.02,{allowed=true}) end
    assert(hits==(settled and 1 or 0) and m.combo==0 and not m.clip)
end
m=New();State.Update(.8)
assert(State.GetPose()=='back')
assert(m:TryWeaponSkill(nil,true) and m.clip=='sword_draw' and m.pending=='heavy')
assert(m.stamina.value==75 and m:SkillActive())
m:Update(.6,{allowed=true,jumpReady=true,attackTap=true})
assert(m.clip=='sword_heavy_release' and m.stamina.value==75 and not m.buffer)
print('PASS Q/jump/attack arbitration, unpaid and cooldown rejection, queued versus settled arrows')
