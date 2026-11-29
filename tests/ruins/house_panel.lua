-- Drive the settings layer through its actual mouse receiver / native touch routes.
package.path='scripts/?.lua;tests/combat/?.lua;'..package.path
require('weapon_mock')
local noop=function() end
local width,height=844,320
local labels={}
local root={AddChild=function(self,layer) self.layer=layer end,RemoveChild=noop}
local events={}
for _,key in ipairs({'W','A','S','D','SHIFT','SPACE','1','2','3','4','5','E','R','Q','F','ESCAPE','F10','TAB','C','B','G','L'}) do
    _G['KEY_'..key]=key
end
MOUSEB_LEFT,MOUSEB_RIGHT,MOUSEB_MIDDLE=1,2,3
local keys={}
input={focus=true,numTouches=0,GetTouch=function()return {touchID=4}end,GetKeyDown=function(_,k)return keys[k] end,GetMouseButtonDown=function()return false end}
GetPlatform=function()return 'Web' end
Node=function()return {Remove=noop,CreateScriptObject=function()
    return {SubscribeToEvent=function(_,name,fn) events[name]=fn end,UnsubscribeFromAllEvents=noop}
end} end
local ui={Panel={Extend=function()return setmetatable({},{__call=function(self,p)return setmetatable(p,{__index=self})end})end}}
package.loaded['urhox-libs/UI']=ui
package.loaded['ui.PixelDraw']=setmetatable({
    Metrics=function()return width,height,{left=0,top=0,right=0,bottom=0}end,
    PixelToHUD=function()return 1 end,Snap=function(v)return math.floor(v/2+.5)*2 end,
    colors={},Text=function(_,label,x,y) labels[label]={x,y} end,
},{__index=function()return noop end})
local function has(label)
    labels={};root.layer:Render(1);return labels[label]
end
local function event(t)return {GetInt=function(_,k)return t[k]end}end
local function mouse(label)
    local p=assert(has(label),label)
    events.MouseButtonDown(nil,nil,event{Button=1,X=p[1],Y=p[2]})
end
local function touch(label,release)
    local p=assert(has(label),label)
    local data=event{TouchID=4,X=p[1],Y=p[2]}
    RuinsTouch_Begin(nil,data)
    if release~=false then RuinsTouch_End(nil,data) end
    return data
end
local home=require('ruins.HomeIsland')
local clock=setmetatable({hour=12,speed=.01,fast=false,captureElapsed=0,capture={},Apply=noop},{__index=require('ruins.DayNight')})
local game={region='home',ride={mode='free'},dayNight=clock}
local menu=require('ui.SettingsMenu')
local controls=require('ui.TouchControls')
local settings=require('ruins.GameSettings')
settings.Load()
controls.Attach(root,function()return {}end)
local blocked={}
menu.Attach(root,function(on) blocked[#blocked+1]=on end,nil,game)
assert(menu.Open() and not package.loaded['debug.DebugPanel'])
menu.Key(KEY_4,false);assert(not package.loaded['debug.DebugPanel'])
local virtual=require('ui.TouchInput')
virtual.Toggle();assert(virtual.IsSimulated())
mouse('开发调试')
assert(package.loaded['debug.DebugPanel'] and not package.loaded['debug.EnemyArena'] and not package.loaded['debug.SceneCommands'])
for _,step in ipairs({{'一层',1},{'两层',2},{'三层',3},{'一层',1},{'废墟',0},{'三层',3}}) do
    mouse(step[1]);assert(home.GetHouseStage()==step[2])
end
local function up(fn,name,value)
    for i=1,100 do
        local key,old=debug.getupvalue(fn,i)
        if key==name then debug.setupvalue(fn,i,value);return old end
    end
    error(name)
end
local volume={}
local part={first=3,last=3,on=true,mask=1,brush={s=.125,Range=function()return 0,0 end,grid={IsSolid=function()return true end}}}
up(home.SetHouseStage,'houseReady',true);up(home.SetHouseStage,'houseParts',{part})
up(home.IsHouseVolume,'houseVolumes',{[volume]=true})
local occupant={x=home.x,y=home.base,z=home.z}
home.GetHouseOccupants=function()return occupant end
mouse('一层');assert(home.GetHouseStage()==3 and has('请先离开即将变化的墙、楼板或屋顶'))
home.GetHouseOccupants=function()return nil,{{base=occupant,radius=1,height=2}} end
mouse('废墟');assert(home.GetHouseStage()==3)
up(home.SetHouseStage,'houseParts',{})
game.region='ruins';mouse('废墟');assert(home.GetHouseStage()==3)
mouse('家园');mouse('废墟');assert(home.GetHouseStage()==3)
game.region='home';mouse('家园');mouse('废墟');assert(home.GetHouseStage()==0)
print('PASS four home stages, player / dragon overlap refusal, stale and disabled actions')

local function preloadArena()
    local active=false
    return {
        Enter=function(g)assert(g==game);active=true end,Leave=function()active=false end,
        IsActive=function()return active end,Spawn=function(m)assert(active);game.spawn=m end,
        Clear=function()assert(active);game.spawn=nil end,
    }
end
package.preload['debug.EnemyArena']=preloadArena
package.preload['debug.SceneCommands']=function()
    return {Actions=function(g)
        assert(g==game)
        local rows={}
        for i=1,13 do rows[i]={label='指令 '..i,enabled=i~=1,run=function()game.command=i end} end
        return rows
    end}
end
mouse('怪物');assert(package.loaded['debug.EnemyArena'] and not package.loaded['debug.SceneCommands'])
mouse('木灵');assert(not game.spawn);mouse('进入试怪场');mouse('木灵');assert(game.spawn=='WoodSpirit')
mouse('下一页');mouse('石甲巨兽');assert(game.spawn=='ColossusBeast');mouse('清除怪物');assert(not game.spawn)
mouse('上一页');mouse('离开试怪场');assert(not package.loaded['debug.EnemyArena'].IsActive())
mouse('场景');assert(package.loaded['debug.SceneCommands']);mouse('指令 1');assert(not game.command)
mouse('下一页');mouse('指令 7');assert(game.command==7)
touch('时钟');touch('18:00');assert(clock.hour==18);touch('快进 ×30');clock:Update(1)
assert(math.abs(clock.hour-18.3)<1e-9 and has(clock:ClockText()))
touch('家园');assert(not clock.fast)
touch('时钟');touch('06:00');touch('快进 ×30')
input.numTouches=1
local closing=touch('返回游戏',false)
assert(not menu.IsOpen() and menu.IsBlocked() and not clock.fast)
events.Update();assert(menu.IsBlocked() and #blocked==1)
RuinsTouch_End(nil,closing);input.numTouches=0;keys.W=true;events.Update();assert(menu.IsBlocked())
keys.W=false;events.Update();assert(not menu.IsBlocked() and blocked[2]==false)
clock:Update(1);assert(math.abs(clock.hour-6.01)<1e-9)
print('PASS lazy arena / scene contracts, disabled actions, pagination, touch clock at normal / 30x, release on close')
menu.Stop();controls.Stop()

-- Reboot the production menu with the master switch off and a previous developer save.
package.loaded['ruins.Development']={enabled=false}
for _,mod in ipairs({'ui.SettingsMenu','ruins.GameSettings','debug.DebugPanel','debug.SceneCommands','debug.EnemyArena'}) do package.loaded[mod]=nil end
File=function()return {IsOpen=function()return true end,ReadString=function()return '{}' end,Close=noop} end
cjson={decode=function()return {version=1,values={perfHud=true,debugLog=true}} end}
settings=require('ruins.GameSettings');settings.Load()
assert(not settings.Get('perfHud') and not require('ruins.DebugLog').enabled)
menu=require('ui.SettingsMenu');menu.Attach(root,nil,nil,game);menu.Open()
assert(has('旅途设置') and not has('开发调试'));menu.Key(KEY_4,false)
assert(not package.loaded['debug.DebugPanel'] and not package.loaded['debug.EnemyArena'] and not package.loaded['debug.SceneCommands'])
local caster=require('ruins.TimeSpells').NewCaster({rewindHouse=home.RewindHouse,handPos=noop,fx={Beam=noop,Burst=noop}})
local aim={hit=true,house=true,volume=volume}
assert(not home.IsHouseVolume({}) and home.IsHouseVolume(volume))
assert(not home.RewindHouse({}))
for stage=1,3 do
    assert(caster:Cast('rewind',aim) and home.GetHouseStage()==stage)
    assert(not caster:Cast('rewind',aim));caster:Update(1)
end
assert(not caster:Cast('rewind',aim) and home.GetHouseStage()==3)
menu.Stop()
print('PASS disabled build hides debug entry and saved diagnostics, ordinary rewind restores exactly one storey per accepted cast')
-- Maker preview registers its inspector during UI.Init. Both first roots must release it.
local currentRoot,inspecting
setmetatable(ui.Panel,{__call=function(_,props)return props end})
ui.Scale={DEFAULT=1};ui.GetRoot=function()return currentRoot end
ui.SetRoot=function(widget)currentRoot=widget end
ui.Init=function()inspecting=true end
ui.Shutdown=function()currentRoot=nil end
ui.Inspector={Shutdown=function()assert(inspecting);inspecting=false end}
GetTime=function()return {GetElapsedTime=function()return 1 end}end
local loading=require('ruins.BuildLoading')
loading.Start();assert(not inspecting);loading.Stop()
local hud=require('ruins.RuinsHUD');hud.Build({});assert(not inspecting and currentRoot==hud.root)
loading.Start('home');loading.Stop();assert(currentRoot==hud.root and not inspecting)
print('PASS loading / HUD release the automatic Inspector; island travel restores original UI root')

local visibility=require('ui.HudVisibility')
local companionHUD,forgeGetter,forgeCached=false,false,false
visibility.SetCompanionVisibility(function()return companionHUD end)
visibility.SetForgeVisibility(function()return forgeGetter end)
package.loaded['ui.ForgePanel']={HudHidden=function()return forgeCached end}
for mask=0,15 do
    companionHUD=(mask & 1)~=0
    forgeGetter=(mask & 2)~=0
    forgeCached=(mask & 4)~=0
    rawset(_G,'FORGE_HUD_HIDDEN',(mask & 8)~=0)
    assert((visibility.Hidden('RuinsHUD')==true)==(mask~=0))
    assert((visibility.ForgeHidden('RuinsHUD')==true)==(mask>=2))
end
visibility.SetCompanionVisibility(nil);visibility.SetForgeVisibility(nil)
package.loaded['ui.ForgePanel']=nil;rawset(_G,'FORGE_HUD_HIDDEN',nil)
assert(not visibility.Hidden('RuinsHUD'))
print('PASS all 16 overlapping companion/global/direct getter/cached forge HUD combinations')
