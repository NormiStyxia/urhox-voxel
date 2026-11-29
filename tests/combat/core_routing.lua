package.path='scripts/?.lua;tests/?.lua;'..package.path
-- Exercise actual Scene charge/breath routing with an offline input/caster mock.
local file=assert(io.open('scripts/ruins/RuinsScene.lua','r'))
local source=file:read('*a');file:close()
local state={allowed=true,combat=false}
local keys,press,touchDown,touchPress={},{},{},{}
local touch=false
local casts,charges={},{}
local caster={charging=false,charge=0,castSerial=0,castAnim=0}
function caster:Ready() return true end
function caster:HandleCharge(on) charges[#charges+1]=on;self.charging=on end
function caster:Cast(id)
    casts[#casts+1]=id
    self.castSerial,self.castAnim=self.castSerial+1,.35
    return false
end
function caster:Say(text) self.message=text end
local env=setmetatable({WeaponWheel={IsBlocked=function()return false end},ForgePanel={IsOpen=function()return false end},SettingsMenu={IsBlocked=function()return false end},Safe=function(_,fn,...)return pcall(fn,...)end,M={WEAPON_SKILL_COOLDOWN=4,mounted=false,debugOn=false,ride={mode='free'},ctrl={state='IDLE'}},
    caster_=caster,animPreview_={index=0},voidInputBlocked=false,combatInputBlocked=false,combatNoticeAt=0,time_=10,
    KEY_1=1,KEY_2=2,KEY_3=3,KEY_E=4,KEY_Q=5,KEY_R=6,MOUSEB_LEFT=1,
    CombatState={CanUseTime=function() return state.allowed end,InCombat=function() return state.combat end},
    TouchControls={IsBlocked=function() return false end},
    TouchInput={IsEnabled=function() return touch end,Down=function(k) return touchDown[k] or false end,
        Press=function(k) local p=touchPress[k];touchPress[k]=nil;return p end},
    input={focus=true,minimized=false,GetMouseButtonDown=function() return keys.mouse or false end},
    pointer={CanAttack=function() return not keys.blocked end,IsEnabled=function() return true end},
    Down=function(k) return keys[k] or false end,
    Press=function(k) local p=press[k];press[k]=nil;return p end}, {__index=_G})
-- Use actual newline boundaries (not a Lua runtime function approximation).
local body=source:match('(local function HandleSpells.-)'..string.char(10)..'function Ruins_HandleSceneUpdate')
local route=assert(load(body..string.char(10)..'return HandleSpells','Scene.HandleSpells','t',env))()
local controls={allowed=true}
local interrupted=0
env.nomi_={
    CanLaunchJump=function(self,dt,pressed) return pressed==true end,
    InterruptJump=function() interrupted=interrupted+1 end,
}
local function handle(dt,aim) route(dt,aim,controls) end
keys.mouse=true;handle(.1,{});assert(caster.charging and #charges==1)
keys.mouse=false;handle(.1,{});assert(not caster.charging and #charges==2)
controls.jump=true
press[5]=true;handle(.1,{})
assert(casts[1]=='shatter' and env.M.weaponSkillReadyAt==14 and interrupted==1 and controls.skillAccepted and not controls.jumpReady,
    'time Q consumes cooldown on a real cast even when it misses, and wins same-frame jump')
handle(.1,{});assert(controls.timeSkillActive and not controls.jumpReady)
caster.castAnim=0;controls.jump=false
state.combat=true
press[4],press[6]=true,true;handle(.1,{});assert(casts[2]=='freeze' and casts[3]=='rewind')
local used,weaponAccepts=0,true
env.combatMoves_={
    TryWeaponSkill=function(_,axis,onGround)
        assert(axis==controls.axis and onGround==controls.onGround)
        used=used+1
        return weaponAccepts
    end,
    SkillActive=function() return false end,
}
controls.axis,controls.onGround,controls.jump={},true,true
state.allowed=false
env.time_=15;press[5]=true;handle(.1,{})
assert(used==1 and interrupted==2 and controls.skillAccepted and not controls.jumpReady,'weapon Q has a distinct gate')
env.time_=16;press[5]=true;handle(.1,{})
assert(used==1 and interrupted==2 and controls.jumpReady and not controls.skillAccepted,'cooling Q must not swallow jump')
env.time_=20;weaponAccepts=false
press[5]=true;handle(.1,{})
assert(used==2 and interrupted==2 and controls.jumpReady and env.M.weaponSkillReadyAt==19,'rejected Q preserves prior state')
controls.jump=false
state.allowed=true
for _,gate in ipairs({{env.WeaponWheel,'IsBlocked'},{env.ForgePanel,'IsOpen'},{env.SettingsMenu,'IsBlocked'}}) do
    local owner,key=gate[1],gate[2]
    local original=owner[key]
    owner[key]=function() return true end
    env.time_=21;press[4],press[5]=true,true;handle(.1,{})
    assert(used==2 and #casts==3)
    owner[key]=original
end
env.input.focus=false;handle(.1,{});assert(used==2 and #casts==3)
env.input.focus=true;press[4],press[5]=nil,nil
state.allowed=false;caster.charging=true;keys.mouse=true;press[4]=true
handle(.1,{});assert(not caster.charging and #casts==3)
local count=#charges
state.combat=false;handle(.1,{});assert(#charges==count)
state.allowed=true;env.combatInputBlocked=true;handle(.1,{});assert(#charges==count)
env.combatInputBlocked=false;keys.mouse=false;touch=true;touchPress.shatter=true
handle(.1,{});assert(charges[#charges-1]==true and charges[#charges]==false)
touchDown.shatter=true;handle(.1,{});assert(caster.charging)
count=#charges;controls.jump=true;touchPress.shatter=true
handle(.1,{});assert(not caster.charging and #charges==count and not touchPress.shatter)
controls.jump=false
handle(.1,{});assert(not caster.charging and #charges==count)
touchDown.shatter=false;handle(.1,{});assert(#charges==count,'interrupted charge release cannot cast')
touchDown.shatter=true;handle(.1,{});assert(caster.charging,'a fresh hold can charge again')
local arbitration=assert(source:find("Safe('Spells.Input',HandleSpells,dt,UpdateAim,controls)",1,true))
local movesStep=assert(source:find("Safe('Combat.Moves'",arbitration,true))
local settle=assert(source:find("Safe('Combat.AfterPose'",movesStep,true))
assert(source:find('function Ruins_HandleSceneUpdate',1,true)<arbitration and arbitration<movesStep and movesStep<settle)
env.M.mounted=true;touchDown.shatter=true;handle(.1,{});assert(not caster.charging)
local keyHandler=assert(source:match('(function Ruins_HandleKeyDown.-)\n%-%-%-@param eventType'))
assert(load(keyHandler,'Scene resource key priority','t',env))()
local collected,opened,mounted,repeated,shift=0,0,0,false,false
local target={cacheKey='old_bridge'}
env.KEY_F,env.KEY_SHIFT='f','shift'
env.input.GetKeyDown=function(self,key) return key==env.KEY_SHIFT and shift end
env.M.longnuPanel={Open=function() opened=opened+1 end}
env.M.ride.Mount=function() mounted=mounted+1 end
env.Follower={near=function() return true end,ownsPresentation=function() return false end}
env.Resources={nearest=function() return target end,interact=function(item) assert(item==target);collected=collected+1 end}
local event={GetInt=function() return env.KEY_F end,GetBool=function() return repeated end}
touch=false
env.Ruins_HandleKeyDown(nil,event);assert(collected==1 and opened==0 and mounted==0)
repeated=true;env.Ruins_HandleKeyDown(nil,event);assert(collected==1)
repeated=false;shift=true;env.Ruins_HandleKeyDown(nil,event);assert(collected==1 and mounted==1)
shift=false;target={};env.Ruins_HandleKeyDown(nil,event);assert(collected==1 and opened==1)
local stream=assert(source:match('(function M.readStreamInput.-)'..string.char(10)..'%-%- 当前瞄准目标'))
assert(load(stream,'Scene.readStreamInput','t',env))()
env.M.ride.mode='mounted';touchDown.breath=true
local held,allowed=env.M.readStreamInput();assert(held and allowed)
env.M.ctrl.state='BREATH';held,allowed=env.M.readStreamInput();assert(held and not allowed)
env.M.ctrl.state='IDLE';touchDown.breath=false;touch=false;keys.mouse=true;keys.blocked=true
held,allowed=env.M.readStreamInput();assert(not held and not allowed)
keys.blocked=false;held,allowed=env.M.readStreamInput();assert(held and allowed)
env.M.ride.mode='free';held,allowed=env.M.readStreamInput();assert(not held and not allowed)
local cue=assert(source:match('(function Ruins_HandleEnemyAttackCue.-)\nend'))..'\nend'
env.M.combat={};env.DebugLog={Log=function() end}
local sounds={}
env.CombatAudio={Play=function(name,opts) sounds[#sounds+1]=name end};env.combatAudioPort=env.CombatAudio
assert(load(cue,'Scene.EnemyAttackCue','t',env))()
local fields={EnemyId='sentry_1',Attack='stone',Phase='telegraph',Position={x=1,y=2,z=3},Duration=.9,Event='enemy_windup',Enemy='sentry',Material='stone',Tier='light'}
local event={GetBool=function(_,key) return fields[key]==true end,GetString=function(_,key) return fields[key] end,GetFloat=function(_,key) return fields[key] end,
    GetVector3=function(_,key) return fields[key] end}
---@cast event VariantMap Offline adapter implements only fields consumed by handler.
env.Ruins_HandleEnemyAttackCue(nil,event)
local snapshot=env.M.combat.enemyCue
assert(snapshot.enemyId=='sentry_1' and snapshot.duration==.9 and snapshot.phase=='telegraph')
assert(sounds[1]=='enemy_windup')
fields.Event='attack_active';fields.Phase='active';env.Ruins_HandleEnemyAttackCue(nil,event)
assert(env.M.combat.enemyCue==snapshot and snapshot.phase=='active','sound event reuses one bounded event snapshot')
assert(#sounds==1,'active visual cue does not replay windup audio')
env.CombatState=dofile('scripts/combat/CombatState.lua')
local stopped=0
env.ForgePanel={Close=function(keep) assert(keep);stopped=stopped+1 end}
local stop='function M.Stop()\n'..assert(source:match('function M.Stop%(%).-(ForgePanel.Close%(true%).-)%s+if M.atmosphere'))..'\nend'
assert(load(stop,'Scene forge disposal prefix','t',env))()
env.M.Stop();assert(stopped==1,'forced close works without optional ForceClose API')
env.ForgePanel.ForceClose=function() stopped=stopped+10 end
env.M.Stop();assert(stopped==12,'Scene also invokes optional ForceClose')
print('PASS core_routing: Scene exploration charge/tap/freeze/rewind, combat+exit gates, mounted breath, pointer gate, special exclusivity')

-- Particle integration borrows the Spawner pool; never emits a second enemy hit.
local feedbackBody=assert(source:match('(local function CombatFeedback.-)\nend'))..'\nend\nreturn CombatFeedback'
local particleCalls={}
local particleOwner={}
local feedbackEnv=setmetatable({combatParticles_={Emit=function(_,owner,event)
 assert(owner==particleOwner and type(event)=='table' and event.pos and event.dir)
 particleCalls[#particleCalls+1]=event
end},hitParticleOwner_=particleOwner,time_=1},{__index=_G})
local feedback=assert(load(feedbackBody,'Scene shared particle consumer','t',feedbackEnv))()
local enemyImpact={enemy={particles={}},kind='hit',pos={},dir={},material='armor'}
feedback(enemyImpact);assert(#particleCalls==0,'enemy settlement already owns impact particles')
feedback({player=true,kind='hit',pos={},dir={},material='soft'})
feedback({kind='hit',pos={},dir={},material='stone',tier='arrow_mid'})
assert(#particleCalls==2,'player and wall arrow use shared pool new table signature')
assert(source:find('combatEnemies_:GetParticlePool()',1,true))
assert(not source:find('combatParticles_:Release',1,true),'borrower must not release owner pool reference')
local rigStart=assert(source:find('local offset,euler=combatAnim_:GetWeaponPose()',1,true))
local swing=assert(source:find('combatRig_:SetSwing(offset,euler)',rigStart,true))
local sample=assert(source:find('combatRig_:SetAfterimages(',rigStart,true))
local update=assert(source:find("Safe('Rig.Update',combatRig_.Update,combatRig_,dt)",rigStart,true))
assert(swing<sample and sample<update,'SetSwing this frame before world pose sample, then advance Rig once')
print('PASS no duplicate enemy particles, player/wall shared pool table port, borrower cleanup, animation afterimage consumer order')

local exclusionBody=assert(source:match('(local function IsCombatVisualVolume.-)\nend'))..'\nend\nreturn IsCombatVisualVolume'
local volumes={{},{},{},{},{},{},{}}
local visualRig={entries={sword={mesh={volume=volumes[1]}}},trails={{volume=volumes[2]}},
 images={{volume=volumes[3]}},bowImages={{volume=volumes[4]}},particles={{volume=volumes[5]}},
 flashes={blade={volume=volumes[6]},socket={volume=volumes[7]}}}
local excludes=assert(load(exclusionBody,'Scene independent visual exclusion','t',setmetatable({combatRig_=visualRig},{__index=_G})))()
for _,volume in ipairs(volumes) do assert(excludes(volume)) end
assert(not excludes({}),'new bow images and flashes cannot occlude aim even with incorrect native layers')
print('PASS independent ray exclusion for main weapon/trail/sword+bow images/charge particles/blade+socket flashes')

-- The exploration scene has no synthetic opponent or keyboard runner.
for _,token in ipairs({'StartCombatTest','ToggleTrainingDummy','KEY_F11','KEY_F9','KEY_F7','KEY_F3'}) do
    assert(not source:find(token,1,true),token)
end
-- Suspended exploration must ignore global input before accessing event data.
local keyBody=assert(source:match('(function Ruins_HandleKeyDown.-)\nend'))..'\nend'
local keyEnv={M={leaveArena=function()end}}
assert(load(keyBody,'suspended exploration key input','t',keyEnv))()
keyEnv.Ruins_HandleKeyDown(nil,nil)
keyEnv.M.leaveArena=nil;keyEnv.M.waitArenaRelease=true
keyEnv.Ruins_HandleKeyDown(nil,nil)
local suspend=assert(source:match('(function M.SuspendForArena.-)\nend'))..'\nend'
local release={M={},development=false}
assert(load(suspend,'release build arena gate','t',release))()
assert(release.M.SuspendForArena(function() end)==false and not release.M.leaveArena)
print('PASS arena consumes exploration key dispatch through exit release, disabled mode rejects entry')

-- Execute the Scene warmup hook against W5's real incremental loader.
local Audio=require('combat.CombatAudio')
local audioMock=require('combat.audio_mock').New()
Audio.New(audioMock.scene)
local queued,updates,elapsed=0,0,0
local exploring=true
local audioEnv={CombatState={EXPLORE='explore',Get=function()return exploring and 'explore' or 'busy' end},Safe=function(_,fn,...)return pcall(fn,...)end,combatAudioWarmup_=0,CombatAudio={
    Preload=function() queued=queued+1; return Audio.Preload() end,
    Update=function(dt,allowWarmup) assert(allowWarmup==exploring);updates=updates+1;elapsed=elapsed+dt;Audio.Update(dt,allowWarmup) end}}
local warmupBody=assert(source:match('(local function UpdateCombatAudio.-)\nend'))..'\nend\nreturn UpdateCombatAudio'
local warmup=assert(load(warmupBody,'Scene incremental audio warmup','t',audioEnv))()
warmup(1);warmup(.99)
assert(queued==0 and audioMock.readCount==1,'New schedules first swing before old two-second hook; second idle frame polls async completion')
warmup(.02)
assert(queued==1 and audioMock.readCount==2,'two-second hook is idempotent while priority preload already runs')
local loaded,total=Audio.PreloadProgress()
assert(loaded==1 and total==37 and not Audio.IsReady(),'second value is total, not missing')
local before=audioMock.readCount
local n,t=Audio.Preload() -- existing enter/draw call remains idempotent and performs zero IO
assert(n==1 and t==total and audioMock.readCount==before)
for _=1,total*2+5 do
    before=audioMock.readCount;warmup(.016)
    assert(audioMock.readCount-before<=1,'Scene never batches resource loads')
end
assert(queued==1 and Audio.IsReady() and audioMock.readCount==total)
assert(updates==3+total*2+5 and math.abs(elapsed-(2.01+(total*2+5)*.016))<1e-9,'every call forwards unscaled real dt')
audioEnv.combatAudioWarmup_=nil;warmup(.5);assert(queued==1,'cleared/finished timer stays dormant')
audioEnv.combatAudioWarmup_=0;warmup(2);assert(queued==2,'new scene can warm up again')
assert(source:find('CombatAudio.New(scene_)\n    combatAudioWarmup_ = 0',1,true))
assert(source:find('CombatAudio.Dispose()\n    combatAudioWarmup_ = nil',1,true))
local commandsFile=assert(io.open('scripts/debug/SceneCommands.lua'))
assert(commandsFile:read('*a'):find('音频预加载 %d/%d',1,true));commandsFile:close()
exploring=false;warmup(.5)
Audio.Dispose()
print('PASS Scene 2s warmup, real-time single-frame budget, idempotent enter preload, progress and lifecycle reset')
