-- Production scene event handlers, TouchControls, paper layout and companion API.
package.path='scripts/?.lua;'..package.path
local noop=function()end
local off=function()return false end
local on=function()return true end
local now=1
GetTime=function()return {GetElapsedTime=function()return now end}end
NVG_ALIGN_CENTER,NVG_ALIGN_RIGHT=1,2
local w,h=896,504
local root={AddChild=function(self,layer)self.layer=layer end}
local ui={Panel={Extend=function()return setmetatable({},{__call=function(layer,p)return setmetatable(p,{__index=layer})end})end},
    GetScale=function()return 1 end,GetSafeAreaInsets=function()return {left=0,right=0,top=0,bottom=0}end}
package.loaded['urhox-libs/UI']=ui
graphics={GetWidth=function()return w end,GetHeight=function()return h end,GetDPR=function()return 1 end}
local Draw=require('ui.PixelDraw')
if InstallRenderer then InstallRenderer(Draw) end
local T=require('ui.TouchInput')
local Controls=require('ui.TouchControls')
local catalog=require('combat.MaterialCatalog')
local companion=require('dragon.DragonCompanion').New({clearFX=noop,pose=noop,yaw=function()return 0 end})
local at={x=0,y=0,z=0}
companion.position={x=2,y=0,z=0}
companion.FollowPoint=function()return at end
local M={companion=companion,ride={locked=false},rig={root={worldPosition=at}}}
local form='human'
companion.GetForm=function()return form end
companion.RequestForm=function(target)
    form=target;companion.position=target=='human' and at or nil
    return true
end
local inputKeys={}
for _,k in ipairs({'F','F3','F10','SHIFT','ESCAPE','RETURN','SPACE','TAB','RIGHT','LEFT','UP','DOWN','M','B','J','E','Q','R','W','A','S','D'}) do _G['KEY_'..k]=k end
MM_RELATIVE,MM_ABSOLUTE=1,0
MOUSEB_LEFT,MOUSEB_RIGHT=1,2
GetPlatform=function()return 'Web' end
Node=function()return {CreateScriptObject=function()return {SubscribeToEvent=noop}end}end
input={numTouches=0,focus=true,GetKeyDown=function(_,k)return inputKeys[k]==true end,SetMouseMode=function(self,k)self.mouseMode=k end}
require('ruins.GameSettings').TouchDetected=noop
local pointer=require('ruins.PointerCapture').New({web=false,focused=function()return input.focus end,release=noop,changed=noop,now=function()return now end})
local engaged=false
local env=setmetatable({M=M,Follower={},OnFoot=on,TouchInput=T,TouchControls=Controls,PixelDraw=Draw,HUD={root=root},
    nomi_={cc={onGround=true},Position=function()return at end},combatMoves_={Cancel=noop},animPreview_={index=0},
    CombatState={Engaged=function()return engaged end,OnEnemyAggro=function()engaged=true end},VoidRewind={IsActive=off},
    WorldMap={IsOpen=off},ForgePanel={IsOpen=off},SettingsMenu={IsBlocked=off,IsOpen=off,IsBagOpen=off},
    WeaponWheel={IsBlocked=off},Training={near=off,blocked=off},Resources={nearest=off,prompt={Clear=noop}},
    drag={},caster_={},pointer=pointer,CombatHit={Apply=function()return 42 end}}, {__index=_G})
local f=assert(io.open('scripts/ruins/RuinsScene.lua'))
local src=f:read('*a');f:close()
local function run(code) return assert(load(assert(code),'scene routes','t',env))() end
run(src:match('(function Follower.open%(%) .- end)\n'))
run(src:match('(function Follower.available%(%) .-)function Training.openChanged') or src:match('(function Follower.available.-)function Training.openChanged'))
for _,name in ipairs({'KeyDown','MouseDown','MouseUp','MouseMove','InputFocus'}) do run(src:match('(function Ruins_Handle'..name..'.-\nend)')) end
local damage=run('return '..src:match('DamagePlayer=(function%(info%).-\n        end),'))
local aggro=run('return '..src:match('OnEnemyAggro=(function%(id%).-\n        end),'))
local function event(t)return {GetInt=function(_,k)return t[k] end,GetBool=function(_,k)return t[k]==true end}end
local function key(k,repeated)env.Ruins_HandleKeyDown(nil,event{Key=k,Repeat=repeated})end
local function mouse(which,x,y)env['Ruins_HandleMouse'..which](nil,event{X=x,Y=y,Button=MOUSEB_LEFT})end
env.Follower.attach()
local panel=M.longnuPanel
Controls.Attach({AddChild=noop},function()return {blocked=panel.open}end)
local function pick(kind,id)
    for _,b in ipairs(panel.buttons) do if b.kind==kind and b.key==id then return b end end
    error(kind..' '..tostring(id))
end
local function center(b)
    local l,t,k=Draw.ScrollMetrics()
    return l+(b.x+b.w/2)*k,t+(b.y+b.h/2)*k
end
local function click(kind,id)
    local x,y=center(pick(kind,id))
    mouse('Down',x,y);mouse('Up',x,y);now=now+.2
end
local function touch(which,id,x,y)
    _G['RuinsTouch_'..which](nil,event{TouchID=id,X=x,Y=y})
end
local function shot(name)
    if not Screenshot then return end
    BeginShot(w,h)
    root.layer:Render(1)
    Screenshot(name)
end
assert(not panel.open)
companion.position.x=8;key(KEY_F);assert(not panel.open)
companion.position.x=2;companion.position.y=2;key(KEY_F);assert(not panel.open)
companion.position.y=0
local gathered=false
env.Resources.nearest=on;env.Resources.interact=function()gathered=true end;key(KEY_F);assert(gathered and not panel.open)
env.Resources.nearest=off
inputKeys.SHIFT=true;key(KEY_F);assert(not panel.open);inputKeys.SHIFT=false
key(KEY_F);assert(panel.open and panel.page=='main' and pointer.blocked)
key(KEY_F,true);assert(panel.open);now=now+.2
assert(#panel.buttons==8)
click('morph');assert(form=='dragon' and not panel.open)
key(KEY_F);assert(panel.open and pick('morph').title=='化为人形')
click('morph');assert(form=='human' and not panel.open)
key(KEY_F);assert(panel.open)
for i,id in ipairs({'follow','pickup','assist','stay'}) do click('mode',id);assert(companion.GetMode()==i) end
click('mode','pickup')
shot('main')
click('filters');assert(panel.page=='filters')
click('preset','exclude_stone')
local map=companion.GetFilter();assert(map.stone and not map.crystal_ore and not map.armor_crystal and not map.timber)
shot('filters')
click('preset','monster_only')
map=companion.GetFilter();assert(map.timber and map.stone and map.crystal_ore and map.ore and not map.time_dust)
click('preset','all');assert(not next(companion.GetFilter()))
for _,id in ipairs({'basic','rare','monster'}) do click('category',id) end
map=companion.GetFilter();assert(map.timber and map.crystal_ore and map.wood_resin)
local i=0
while true do
    for _,b in ipairs(panel.buttons) do
        if b.kind=='item' then
            i=i+1;assert(b.key==catalog.Items[i].id)
            click('item',b.key);assert(not companion.GetFilter()[b.key] and panel.port.config().items[b.key]=='allow')
            click('item',b.key);assert(companion.GetFilter()[b.key] and panel.port.config().items[b.key]=='deny')
            click('item',b.key);assert(panel.port.config().items[b.key]==nil)
        end
    end
    if i>=#catalog.Items then break end
    click('next')
end
click('previous');click('preset','paused');click('item','armor_crystal')
for _,it in ipairs(catalog.Items) do assert(companion.GetFilter()[it.id]) end
click('preset','exclude_stone')
key(KEY_ESCAPE);assert(panel.page=='main' and panel.open);now=now+.2
companion.SetMode(3);companion.SetFilter({timber=true});assert(panel.port.config().mode=='assist' and panel.port.config().items.timber=='deny')
print('PASS distance, competing F actions, three modes, all presets, three categories, all catalog entries and live two-way rules')
click('filters')
local x,y=center(pick('category','basic'))
mouse('Down',x,y);assert(damage({})==42 and not panel.open and pointer:IsEnabled())
mouse('Up',x,y);assert(companion.GetFilter().timber)
key(KEY_F);assert(panel.open);aggro(3);assert(not panel.open and pointer:IsEnabled());key(KEY_F);assert(not panel.open)
engaged=false
key(KEY_F);assert(panel.open)
env.Ruins_HandleInputFocus(nil,event{Focus=false});assert(not panel.open and not pointer.active)
print('PASS damage and aggro close immediately, stale release ignored, focus relinquished')
-- Scene launcher and modal dispatch through real native touch event routes.
local ex,ey=w/2,Draw.Snap(h*.64)+22
touch('Begin',7,ex,ey);touch('End',7,ex,ey);assert(panel.open and T.IsEnabled());now=now+.2
x,y=center(pick('filters'))
touch('Begin',5,x,y);touch('Move',5,x+30,y);touch('End',5,x,y);assert(panel.page=='main')
touch('Begin',6,x,y);touch('End',6,x,y);assert(panel.page=='filters');now=now+.2
x,y=center(pick('preset','exclude_stone'));touch('Begin',3,x,y);touch('End',3,x,y);assert(companion.GetFilter().stone)
for _,viewport in ipairs({{390,844,'portrait'},{844,390,'landscape'}}) do
    w,h=viewport[1],viewport[2]
    panel:Hit(0,0)
    for _,b in ipairs(panel.buttons) do
        x,y=center(b);assert(x>=0 and y>=0 and x<w and y<h and panel:Hit(x,y)==b)
    end
    shot(viewport[3])
end
key(KEY_ESCAPE);now=now+.2
key(KEY_TAB);key(KEY_RIGHT);key(KEY_RETURN);assert(companion.GetMode()==2)
local rx,ry=center(pick('recall'));touch('Begin',9,rx,ry);touch('End',9,rx,ry);assert(not panel.open and companion.position==at)
print('PASS touch launcher, drag cancellation, subpage return, portrait/landscape hit alignment, keyboard navigation and recall')
