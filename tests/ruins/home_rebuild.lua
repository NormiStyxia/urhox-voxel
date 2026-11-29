-- Lua 5.4 offline test of the production context button, caster and staged house.
package.path='scripts/?.lua;tests/combat/?.lua;'..package.path
require('weapon_mock')
local noop=function()end
local function up(fn,name,value)
    for i=1,100 do
        if debug.getupvalue(fn,i)==name then debug.setupvalue(fn,i,value);return end
    end
    error(name)
end
local width,height=844,390
local root={AddChild=noop}
local ui={Panel={Extend=function()return setmetatable({},{__call=function(layer,p)return setmetatable(p,{__index=layer})end})end}}
package.loaded['urhox-libs/UI']=ui
package.loaded['ui.PixelDraw']={colors={},Metrics=function()return width,height,{left=0,right=0,top=0,bottom=0} end,Snap=function(x)return x end}
GetPlatform=function()return 'Web' end
Node=function()return {CreateScriptObject=function()return {SubscribeToEvent=noop}end}end
input={focus=true,numTouches=0,GetKeyDown=function()return false end}
KEY_F='F'
local home=require('ruins.HomeIsland')
local volume={}
local part={brush={s=.125,Range=function()return 0,0 end,grid={IsSolid=function()return true end}}}
up(home.SetHouseStage,'houseReady',true);up(home.SetHouseStage,'houseParts',{})
up(home.IsHouseVolume,'houseVolumes',{[volume]=true})
local caster=require('ruins.TimeSpells').NewCaster({rewindHouse=home.RewindHouse,handPos=noop,fx={Beam=noop,Burst=noop}})

-- Context building uses the same caster and occupancy checks as an aimed rewind.
up(home.HouseRepairTarget,'foundationVolume',volume)
up(home.HouseRepairTarget,'relicVolume',volume)
local feet=home.EntrancePosition()
assert(not home.HouseRepairTarget(feet))
for _,localPos in ipairs({{-4.25,3.75},{-15.75,7.25},{2.5,11.5},{-22.75,4.5},{.75,17}}) do
    feet=Vector3(home.x+localPos[1],home.base,home.z+localPos[2])
    assert(home.HouseRepairTarget(feet)==volume)
end
local f=assert(io.open('scripts/ruins/RuinsScene.lua'));local src=f:read('*a');f:close()
local prompt=require('ui.MaterialPrompt')
local objectives={}
local env=setmetatable({Resources={prompt=prompt},HomeIsland=home,caster_=caster,M={region='home',placement={}},
    Furniture={available=function()return true end,blocked=function()return false end},nomi_={cc={onGround=true},Position=function()return feet end},
    CombatState={CanUseTime=function()return true end},HUD={SetSite=noop,SetObjective=function(t) objectives[#objectives+1]=t end}},
    {__index=_G})
local function run(code)return assert(load(assert(code),'home context','t',env))() end
run(src:match('(Resources.houseIcon=.-)function Resources.nearest'))
run(src:match('(function Resources.interact.-)function Resources.present'))
env.RefreshObjective=run(src:match('(local function RefreshObjective%(%)%s+.-\nend)')..'\nreturn RefreshObjective')
assert(home.SetHouseStage(0));caster:Update(1)
local action=assert(env.Resources.homeAction())
local blockedPart={first=1,last=3,on=false,mask=1,brush=part.brush}
up(home.SetHouseStage,'houseParts',{blockedPart});home.GetHouseOccupants=function()return feet end
env.Resources.interact(action)
assert(home.GetHouseStage()==0 and caster.message:find('离开'))
up(home.SetHouseStage,'houseParts',{});caster:Update(1)
for stage=1,3 do
    local a=assert(env.Resources.homeAction())
    assert(a.houseStage==stage-1 and a.volume==volume)
    if stage==2 then
        env.Resources.interact(action);assert(home.GetHouseStage()==1,'ignore stale floor button')
    end
    if stage==1 then
        local off=function()return false end
        env.Follower={ownsPresentation=off}
        env.OpeningSequence,env.DialogueBox,env.SettingsMenu={IsActive=off},{IsActive=off},{IsBlocked=off}
        env.TouchInput={IsEnabled=off}
        env.Resources.nearest=env.Resources.homeAction
        run(src:match('(function Ruins_HandleKeyDown.-\nend)'))
        env.Ruins_HandleKeyDown(nil,{GetInt=function()return KEY_F end,GetBool=off})
    elseif stage==2 then
        local controls=require('ui.TouchControls')
        local virtual=require('ui.TouchInput')
        virtual.SetEnabled(true)
        require('ruins.GameSettings').TouchDetected=noop
        controls.Attach(root,function()return {} end)
        prompt.Attach(root,function()return true end)
        prompt.Set(a,env.Resources.houseIcon,'建造')
        controls.onGatherHit,controls.onGather=prompt.Hit,env.Resources.interact
        controls.longnuPanel={Down=function()error('house touch leaked to companion')end}
        local x,y=width*.5,height*.57-26
        controls.BeginTouch(17,x,y);controls.EndTouch(17,0,0)
        assert(home.GetHouseStage()==1)
        controls.BeginTouch(18,x,y);controls.EndTouch(18,x,y)
    else
        env.Resources.interact(a)
    end
    assert(home.GetHouseStage()==stage and objectives[#objectives]:find(stage==3 and '已建成' or stage..'/3',1,true))
    if stage<3 then
        env.Resources.interact(env.Resources.homeAction());assert(home.GetHouseStage()==stage and caster.message:find('等回溯'))
    end
    caster:Update(1)
end
assert(not env.Resources.homeAction() and caster.message:find('全部复原'))
assert(home.SetHouseStage(0))
env.M.placement.active=true;assert(not env.Resources.homeAction())
env.M.placement.active=false;feet=home.EntrancePosition();assert(not env.Resources.homeAction())
print('PASS house foundation and relic proximity, blocked and stale repair, shared rewind cooldown, three HUD milestones, completed and furniture modes')
