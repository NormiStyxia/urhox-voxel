-- Drive the same command rows as the panel and the actual Scene spell/release gates.
local S=dofile('tests/combat/core_support.lua')
local Anim=require('combat.CombatAnim')
local state=require('combat.CombatState')
local moves=require('combat.CombatMoves')
local noop=function() end
local notices={}
local controls={Cancel=noop,Sync=noop,IsBlocked=function() return false end}
local forge={flow=.7,CanSetFlowStrength=function() return false end}
function forge.GetFlowStrength() return forge.flow end
function forge.SetFlowStrength(v) forge.flow=v end
local development={enabled=true}
local mobile=false
local inspections=0
local ui={Inspector={Init=function(_,options) assert(options.hotkey==-1) end,
    Toggle=function() inspections=inspections+1 end,Shutdown=function() inspections=0 end}}
package.loaded['urhox-libs/UI']=ui
package.loaded['urhox-libs.Platform.PlatformUtils']={IsMobilePlatform=function() return mobile end}
package.loaded['ruins.Development']=development
package.loaded['ruins.RuinsTerrain']={}
package.loaded['ui.TouchControls']=controls
package.loaded['ui.CombatHUD']={Say=function(text) notices[#notices+1]=text end}
package.loaded['combat.ForgeShowroom']=forge
package.loaded['combat.TimeCatalystVisual']={}
package.loaded['combat.CombatAudio']={}
local Commands=require('debug.SceneCommands')
local touch=require('ui.TouchInput')
GetPlatform=function() return 'Web' end
local character=S.anim.character()
local anim=Anim.New(character,nil)
local rig={SetActive=noop,SetPose=noop}
state.Configure{rig=rig,explicitSelection=true}
local says,charges,casts=0,0,{}
local casterLastDown
local caster={charge=0,Say=function() says=says+1 end,
    HandleCharge=function(_,down) charges=charges+1;casterLastDown=down end,
    Cast=function(_,id) casts[#casts+1]=id end}
local game={scene={updateEnabled=true},region='ruins',nomiCtl={camPitch=12,cc={onGround=true}},caster=caster,
    combat={anim=anim,state=state,arrows={Clear=noop},moves={Cancel=noop}}}
local preview=Commands.NewPreview()
local available=true
local pressed,keys={},{}
for _,key in ipairs({'1','2','3','E','Q','R'}) do keys['KEY_'..key]=key end
local env=setmetatable({WeaponWheel={IsBlocked=function()return false end},ForgePanel={IsOpen=function()return false end},
    SettingsMenu={IsBlocked=function()return false end},animPreview_=preview,CombatState=state,
    TouchControls=controls,TouchInput=touch,M={},caster_=caster,time_=10,combatNoticeAt=0,
    Press=function(k)return pressed[k]==true end,Down=function(k)return pressed[k]==true end,
    pointer={IsEnabled=function()return true end,CanAttack=function()return false end},
    input={focus=true,GetMouseButtonDown=function()return false end}}, {__index=function(_,k)return keys[k]or _G[k]end})
state.CanUseTime=function() return not state.InCombat() end
local function bind()
    Commands.Bind(game,{preview=preview,rig=rig,available=function()return available end,
        blockInput=function()env.combatInputBlocked=true end})
end
local function row(label)
    for _,r in ipairs(Commands.Actions(game)) do
        assert(type(r.enabled)=='boolean' and type(r.label)=='string' and type(r.run)=='function')
        if r.label==label then return r end
    end
    error(label)
end
local function run(label) local r=row(label);assert(r.enabled and r.run(),label) end
development.enabled=false
bind()
assert(#Commands.Actions(game)==0)
development.enabled=true
bind()
assert(#Commands.Actions({})==0)
local f=assert(io.open('scripts/ruins/RuinsScene.lua'));local source=f:read('*a');f:close()
local route=assert(load(assert(source:match('(local function HandleSpells.-)\nfunction Ruins_HandleSceneUpdate'))..'\nreturn HandleSpells','actual spell routing','t',env))()
env.nomi_={CanLaunchJump=function()return false end}
local function spells(dt,aim) route(dt,aim,{allowed=true}) end
run('进入动画预览')
assert(env.animPreview_.index==1 and state.InCombat())
for _,key in ipairs({'1','2','3','E','Q'})do
 pressed[key]=true;spells(.016,{});pressed[key]=nil
end
assert(says==0 and charges==0 and #casts==0 and not caster.charging and caster.charge==0,'preview exclusively owns shortcuts')
run('退出动画预览')
assert(env.animPreview_.index==0 and not state.InCombat() and env.combatInputBlocked,'exit waits for held preview keys')
pressed['2']=true;spells(.016,{});assert(#casts==0,'exit cannot immediately freeze via held preview key')
pressed['2']=nil
-- Execute Scene existing release gate, rather than handwaving its restoration.
local updateBody=assert(source:match('function Ruins_HandleUpdate.-$'))
local gate=assert(updateBody:match('(    if combatInputBlocked then.-)\n    if VoidRewind'))
local gateEnv=env;env.input.GetMouseButtonDown=function()return false end
assert(load(gate,'actual input release gate','t',gateEnv))()
assert(not env.combatInputBlocked)
for _,k in ipairs({'E','R'})do pressed[k]=true;spells(.016,{});pressed[k]=nil end
assert(charges==2 and casts[1]=='freeze' and casts[2]=='rewind','normal puzzle shortcuts restore')
touch.IsEnabled=function()return true end
touch.Down=function(k)return k=='shatter'end
spells(.016,{});assert(casterLastDown==true,'touch puzzle charge unaffected after exit')
assert(source:find('hud.preview=animPreview_.index>0',1,true),'Scene forwards only current F7 state, not stale debug text')


-- Cached rows re-check live context. Both generation and flag invalidate old callbacks.
local disabledScene=row('镜头震动')
game.scene.updateEnabled=false
assert(#Commands.Actions(game)==0 and not disabledScene.run())
game.scene.updateEnabled=true
local transfer=row('遗迹 · 传送至下一处遭遇')
assert(transfer.enabled)
game.region='home';assert(not transfer.run());game.region='ruins'
available=false
assert(not row('进入动画预览').enabled)
available=true
game.nomiCtl.cc.onGround=false
assert(not row('进入动画预览').enabled)
game.nomiCtl.cc.onGround=true
for _,pair in ipairs({{'镜头震动','cameraShake'},{'动作镜头 FOV','cameraFov'},{'辅助瞄准','aimAssist'},{'伤害数字','damageNumbers'}}) do
    local before=state.GetSetting(pair[2])
    run(pair[1]);assert(state.GetSetting(pair[2])~=before)
    run(pair[1]);assert(state.GetSetting(pair[2])==before)
end
assert(not row('锻造展柜 · 切换剑身流光').enabled)
local showroom=assert(io.open('scripts/combat/ForgeShowroom.lua'))
local sourceCode=showroom:read('*a');showroom:close()
local flowEnv={M=forge,WingSword={ENABLED=true}}
assert(load(assert(sourceCode:match('(function M.CanSetFlowStrength.-)\nfunction M.GetFlowStrength')),'showroom flow context','t',flowEnv))()
rig.config={sword={modelId='wing'}}
assert(not row('锻造展柜 · 切换剑身流光').enabled)
state.Enter();state.FinishTransition()
assert(row('锻造展柜 · 切换剑身流光').enabled)
rig.config.sword.modelId='iron'
assert(not row('锻造展柜 · 切换剑身流光').enabled)
flowEnv.session={selection={weapon='sword',modelId='wing'},mesh={wingSword=true}}
run('锻造展柜 · 切换剑身流光');assert(forge.flow==0)
run('动作采样自检')
local ok,report=row('战斗沙盒 · 范围和箭道').run()
assert(ok and report:find('6 段近战和 3 档箭道',1,true))
assert(not row('巨龙骨架 / 翼膜 / 命中区 / 足点').enabled)
flowEnv.session.selection.modelId='iron'
assert(not row('锻造展柜 · 切换剑身流光').enabled)
local before=row('切换模拟触屏')
mobile=true;assert(not before.run());mobile=false
-- Restore the real input accessors overridden above for the spell route.
touch.IsEnabled=function()return touch.enabled end
run('切换模拟触屏');assert(touch.IsEnabled())
run('UI 检查器');assert(inspections==1)
state.Enter();state.FinishTransition()
run('进入动画预览')
run('下一片段');run('上一片段')
run('切换持手 / 背挂');assert(preview.params.weaponInHand==0)
run('对比 IK / 旧轨道');assert(preview.params.legacyPose==1)
run('暂停 / 播放')
run('前进一帧')
local t=preview.t
assert(t>0)
Commands.Update(game,.25,true)
assert(preview.t==t)
character.time=1
S.anim.reset(character);anim:Apply()
S.near(anim.tracks[1].t,t)
run('后退一帧')
run('暂停 / 播放')
Commands.Update(game,.2,false);assert(preview.t==0)
preview.t=preview.clip.dur+.35
Commands.Update(game,.2,true);assert(preview.t==0)
local stale=row('镜头震动')
development.enabled=false
assert(not stale.run() and #Commands.Actions(game)==0)
Commands.Unbind(game)
assert(forge.flow==.7 and not touch.enabled and inspections==0 and preview.index==0 and state.InCombat())
development.enabled=true;bind()
assert(not stale.run() and row('镜头震动').enabled)
Commands.Unbind(game)
print('PASS scene command gating, preview clock, ownership of settings/touch/inspector, stale rows, player spell routing')
