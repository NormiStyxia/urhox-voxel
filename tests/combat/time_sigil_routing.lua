-- Exercise actual Scene input and sigil presentation without a renderer.
package.path='scripts/?.lua;tests/combat/?.lua;'..package.path
require('weapon_mock')
local function Read(path)
    local f=assert(io.open(path));local source=f:read('*a');f:close();return source
end
local scene=Read('scripts/ruins/RuinsScene.lua')
local State=require('combat.CombatState')
State.Configure{explicitSelection=true,log=function()end}
local mouse,casts=false,{}
local pressed={}
local caster={charging=false,charge=0,castAnim=0}
function caster:BeginCharge()self.charging=true end
function caster:Cast(id)casts[#casts+1]=id;self.lastCast=id;self.castAnim=.35 end

local env=setmetatable({DialogueBox={IsActive=function()return false end},M={mounted=false},caster_=caster,CombatState=State,
    Follower={ownsPresentation=function()return false end},
    animPreview_={index=0},time_=10,time={frameNumber=0},KEY_E='e',KEY_R='r',KEY_Q='q',MOUSEB_LEFT=1,
    Press=function(key)local p=pressed[key];pressed[key]=nil;return p end,
    input={focus=true,GetMouseButtonDown=function()return mouse end},
    pointer={CanAttack=function()return true end,IsEnabled=function()return true end},
    WeaponWheel={IsBlocked=function()return false end},ForgePanel={IsOpen=function()return false end},
    SettingsMenu={IsBlocked=function()return false end},TouchControls={IsBlocked=function()return false end},
    TouchInput={IsEnabled=function()return false end,Down=function()return false end,Press=function()return false end}},
    {__index=_G})
local nl=string.char(10)
local inputBody=assert(scene:match('(local function HandleSpells.-)'..nl..'function Ruins_HandleSceneUpdate'))
local route=assert(load(inputBody..nl..'return HandleSpells','Scene spell input','t',env))()
local lastMouse=false
local function input(dt,aim)
    env.time.frameNumber=env.time.frameNumber+1
    route(dt,aim,{allowed=true,primaryPressed=mouse and not lastMouse,attack=mouse})
    lastMouse=mouse
end
local function Shape()return {node={enabled=false}}end
local sigils={age=0,target=Shape(),hand=Shape(),range=Shape(),impacts={},handReveal=0,rangeReveal=0,targetReveal=0}
local S={}
local sigilEnv=setmetatable({S=S,Show=function(shape)shape.node.enabled=true end,
    EaseOut=function(u)return u end,WAVE_LIFE=.65,SIGIL_HOLD=.40,SIGIL_LIFE=.85,
    -- Rotation values are irrelevant to the visibility assertions.
    Quaternion=function()return _G.Quaternion()end},{__index=_G})
local update=assert(Read('scripts/ruins/TimeSigil.lua'):match('(function S:MarkHit.-)'..nl..'return M'))
assert(load(update,'TimeSigil actual update','t',sigilEnv))()
local aim={hit=true,breakable=true,pos=Vector3(0,0,4),normal=Vector3.UP,dir=Vector3.FORWARD}
local camera={worldPosition=Vector3(0,1,0),worldRotation=Quaternion()}
env.M.sigils=sigils;env.dt=.016;env.aim=aim;env.cn=camera;env.targetVisible=true
env.nomi_={HandPos=function()return Vector3.ZERO end,CameraNode=function()return camera end,CanLaunchJump=function()return false end}
env.Spells={ShatterRadius=function()return 2 end}
env.Safe=function(_,fn,...)return fn(...)end
sigils.Update=S.Update
local sigilLine
for line in scene:gmatch('[^'..nl..']+')do
    if line:find("Safe('FX.Sigils'",1,true)then sigilLine=line;break end
end
local present=assert(load(assert(sigilLine),'Scene sigil presentation','t',env))
for _,weapon in ipairs({'sword','bow'})do
    State.SetBusy(false);State.FinishTransition();assert(State.SetWeapon(weapon))
    assert(State.Enter('loadout'));State.FinishTransition()
    mouse=true
    input(.016,aim)
    assert(not caster.charging and caster.charge==0 and #casts==0,weapon..' cannot charge shatter')
    mouse=false;caster.castAnim=0
    present()
    assert(sigils.target.node.enabled,weapon..' highlights breakable targets')
    aim.breakable=false;present()
    assert(not sigils.target.node.enabled,weapon..' leaves ordinary walls unmarked')
    S.MarkHit(sigils,aim.pos);State.SetBusy(true);present()
    assert(sigils.target.node.enabled,weapon..' confirms contact even while the attack is recovering')
    env.dt=.4;present();env.dt=.016
    assert(not sigils.target.node.enabled,'hit feedback expires after leaving the target')
    State.SetBusy(false);aim.breakable=true
    assert(not sigils.hand.node.enabled and not sigils.range.node.enabled,weapon..' has no casting circles at rest')
    -- Guard against stale shatter presentation after switching equipment.
    caster.charging,caster.charge,caster.castAnim,caster.lastCast=true,1,.3,'shatter'
    present()
    assert(not sigils.hand.node.enabled and not sigils.range.node.enabled,weapon..' must not display stale shatter charge')
    caster.charging,caster.charge,caster.castAnim=false,0,0
    for _,spell in ipairs({'freeze','rewind'})do
        pressed[spell=='freeze' and 'e' or 'r']=true;input(.016,aim)
        assert(casts[#casts]==spell,weapon..' keeps portable '..spell)
        present()
        assert(sigils.hand.node.enabled and sigils.target.node.enabled,spell..' retains its explicit cast feedback')
        caster.castAnim=0
    end
    casts={}
end
State.Exit('loadout');mouse=true;input(.016,aim);present()
assert(caster.charging and #casts==0 and sigils.hand.node.enabled and sigils.range.node.enabled,
    'switching back to the catalyst restores its hand and charge range')
mouse=false;input(.016,aim);present()
assert(not caster.charging and casts[1]=='shatter' and sigils.hand.node.enabled and not sigils.range.node.enabled,
    'release casts once and hides the charge range')
print('PASS time sigil routing: switch back, charge, release, weapon ownership and portable E/R feedback')
