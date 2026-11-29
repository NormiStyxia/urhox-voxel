-- Production scene event handlers, TouchControls, drawer layout and companion API.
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
local mounts,allowMount=0,false
companion.RequestForm=function(target,mount)
    assert(target=='dragon' and mount==true)
    if not allowMount then return false end
    mounts=mounts+1;form='dragon';companion.position=nil
    return true
end
M.ride.Mount=function() return companion.RequestForm('dragon',true) end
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
local env=setmetatable({M=M,Follower={visibility=require("ui.HudVisibility")},OnFoot=on,TouchInput=T,TouchControls=Controls,PixelDraw=Draw,HUD={root=root},
    nomi_={cc={onGround=true},Position=function()return at end},combatMoves_={Cancel=noop},animPreview_={index=0},
    CombatState={Engaged=function()return engaged end,OnEnemyAggro=function()engaged=true end},VoidRewind={IsActive=off},
    WorldMap={IsOpen=off},ForgePanel={IsOpen=off},SettingsMenu={IsBlocked=off,IsOpen=off,IsBagOpen=off},
    WeaponWheel={IsBlocked=off},Training={near=off,blocked=off},Furniture={blocked=off,key=off,cancel=noop},
    OpeningSequence={IsActive=off},DialogueBox={IsActive=off},Resources={nearest=off,prompt={Clear=noop}},
    drag={},caster_={},pointer=pointer,CombatHit={Apply=function()return 42 end}}, {__index=_G})
local f=assert(io.open('scripts/ruins/RuinsScene.lua'))
local src=f:read('*a');f:close()
local function run(code) return assert(load(assert(code),'scene routes','t',env))() end
run(src:match('(function Follower.open%(%) .- end)\n'))
run(src:match('(function Follower.available.-)local bowPrediction'))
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
    local l,t,k=panel:Metrics()
    panel:Reveal(b)
    return l+(b.x+b.w/2)*k,t+(b.y+b.h/2)*k
end
local function click(kind,id)
    now=now+.30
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
env.Resources.nearest=on;env.Resources.interact=function()gathered=true end
key(KEY_F);assert(not gathered and panel.open and mounts==0,'human owns the interaction')
key(KEY_ESCAPE)
companion.position.x=8;key(KEY_F);assert(gathered and not panel.open)
env.Resources.nearest=off
companion.position.x=2
inputKeys.SHIFT=true;allowMount=true
key(KEY_F,true);assert(not panel.open and mounts==0)
key(KEY_F);assert(not panel.open and mounts==1)
inputKeys.SHIFT=false
key(KEY_F);assert(not panel.open,'parked dragon has no talk action')
form='human';companion.position=at;allowMount=false
key(KEY_F);assert(panel.open and panel.page=='main' and pointer.blocked)
key(KEY_F,true);assert(panel.open and mounts==1);now=now+.2
assert(#panel.buttons==7 and panel.buttons[panel.focus].kind=='mode')
click('morph');assert(panel.open and form=='human','unsafe mount leaves panel available')
allowMount=true
click('morph');assert(not panel.open and form=='dragon' and mounts==2)
form='human';companion.position=at
key(KEY_F);assert(panel.open);now=now+.3
local function expect(stay,pickup,assist)
    local cfg=panel.port.config()
    assert(cfg.stay==stay and cfg.pickup==pickup and cfg.assist==assist)
    local excluded=companion.GetFilter()
    local basic=excluded.timber==excluded.stone and (excluded.stone and 'deny' or 'allow') or 'mixed'
    assert(cfg.groupSummary.basic==basic)
    assert(cfg.groupSummary.rare==(excluded.crystal_ore and 'deny' or 'allow'))
end
expect(true,true,true)
click('toggle','pickup');expect(true,true,true)
click('mode');expect(false,true,true)
click('toggle','pickup');expect(false,false,true)
click('toggle','assist');expect(false,false,false)
click('toggle','pickup');expect(false,true,false)
click('mode');expect(true,true,false)
click('toggle','assist');expect(true,true,false)
click('mode');expect(false,true,false)
key(KEY_SPACE,true);expect(false,true,false)
click('toggle','assist');expect(false,true,true)
assert(panel.port.status()=='随行中')
panel.port.preset('exclude_stone')
assert(panel.port.config().summary=='已排除普通石料')
assert(panel.port.config().groupSummary.basic=='mixed' and panel.port.config().groupSummary.monster=='allow')
local l,t,k=panel:Metrics()
local dx,dy,dw,dh=panel:DrawerBounds()
assert(dx==l and dy==0 and dh==h and dx+dw==w and dw>=w*.40 and dw<=w*.52)
w,h=1280,720
panel:SyncLayout()
dx,dy,dw,dh=panel:DrawerBounds()
assert(dx==1280-dw and dy==0 and dh==720 and dw>=1280*.42 and dw<=1280*.50)
w,h=896,504
panel:SyncLayout()
local sx,sy=l/2,t+90*k
assert(not panel:Hit(sx,sy),'the visible world must not activate a control')
local fx,fy=center(pick('filters'))
mouse('Down',sx,sy);mouse('Move',fx,fy);mouse('Up',fx,fy)
assert(panel.page=='main' and not panel.contact,'dragging across the world must not activate the drawer')
companion.drop={}
assert(panel.port.status()=='拾取中')
companion.target={}
assert(panel.port.status()=='协战中')
companion.target,companion.drop=nil,nil
assert(panel.port.status()=='随行中')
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
click('previous')
panel.port.preset('paused');expect(false,false,true)
panel.port.preset('exclude_stone');panel.port.item('stone','allow')
assert(panel.port.config().summary=='全部拾取')
click('preset','exclude_stone')
key(KEY_ESCAPE);assert(panel.page=='main' and panel.open);now=now+.2
companion.SetMode(3);companion.SetFilter({timber=true});assert(panel.port.config().assist and not panel.port.config().pickup and panel.port.config().items.timber=='deny')
print('PASS distance, competing F actions, single cycle, four independent switch combinations, suspended preferences, all presets, three categories, all catalog entries and live two-way rules')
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
touch('Begin',7,ex,ey);touch('End',7,ex,ey);assert(panel.open and T.IsEnabled());now=now+.30
touch('Begin',3,sx,sy);touch('Move',3,sx+20*k,sy)
touch('Begin',4,sx,sy);touch('Move',4,sx-20*k,sy);touch('End',4,sx,sy)
touch('End',3,sx+20*k,sy)
assert(panel.page=='main' and not panel.contact)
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
assert(panel.buttons[panel.focus].kind=='filters')
inputKeys.SHIFT=true;key(KEY_TAB);inputKeys.SHIFT=false
assert(panel.buttons[panel.focus].key=='assist')
key(KEY_RETURN);expect(false,false,false)
key(KEY_UP);key(KEY_UP);key(KEY_RETURN);expect(true,false,false)
key(KEY_TAB);assert(panel.buttons[panel.focus].kind=='filters')
local rx,ry=center(pick('recall'));touch('Begin',9,rx,ry);touch('End',9,rx,ry);assert(not panel.open and companion.position==at)
print('PASS touch launcher, drag cancellation, subpage return, portrait/landscape hit alignment, keyboard navigation and recall')

-- Compact touch controls stay reachable through the same transform used for drawing.
w,h=640,320
assert(panel:Open());now=now+.3
local l,t,k=panel:SyncLayout()
assert(panel.compact and panel.limit>0 and panel.target*k>=48)
local b=pick('mode')
local sx,sy=l+(b.x+12)*k,t+(panel.listBottom-12)*k
panel:Down(32,sx,sy);panel:Move(32,sx,sy-90*k);panel:Up(32,sx,sy-90*k)
assert(panel.scroll>0 and panel.scroll%2==0 and panel.port.config().stay)
x,y=center(pick('filters'));assert(panel:Hit(x,y).kind=='filters')
key(KEY_ESCAPE);assert(not panel.open)
print('PASS compact touch scroll, 48 dp target, snapped offset and visible hit region')

assert(panel:Progress()==1);now=now+.125;assert(math.abs(panel:Progress()-.5)<.001)
now=now+.125;assert(panel:Progress()==0)
assert(panel:Open() and panel:Progress()==0);now=now+.125
assert(math.abs(panel:Progress()-.5)<.001);now=now+.125;assert(panel:Progress()==1)
print('PASS live status, world pointer isolation, right-aligned bounds and reversible quarter-second drawer transition')

-- The fold-out menu no longer grants a held time action.
now=now+.3
panel:Close()
M.companion.position=nil
w,h=844,390
Controls.Sync()
Controls.menuOpen=true
touch('Begin',52,300,208);touch('End',52,2,2)
assert(not Controls.menuOpen and not T.Down('fastTime') and not T.Press('fastTime'))
print('PASS ordinary touch menu has no hold-to-fast-forward action')

-- Use scene key events and real touch release hit-testing for the first meeting.
env.DialogueBox=require('ui.DialogueBox')
env.RefreshObjective=noop
env.Terrain={EntrancePosition=function()return {x=0,z=-70} end}
run(src:match('(function Ruins_HandleTouchBegin.-\nend)'))
M.region='tree'
at.x,at.y,at.z=-720,8,-42
companion.position=at
local shapeRequests=0
companion.RequestForm=function(target,mount,yaw)
    assert(target=='dragon' and not mount and yaw>90 and yaw<95 and not M.ride.locked)
    shapeRequests=shapeRequests+1
    return true
end
for n,device in ipairs({'keyboard','touch'}) do
    T.SetEnabled(device=='touch')
    M.ride.locked,env.departureStage=true,'meet'
    if device=='keyboard' then
        inputKeys.SHIFT=true
        key(KEY_F)
        inputKeys.SHIFT=false
    else
        local x,y=w/2,Draw.Snap(h*.64)+22
        touch('Begin',19,x,y)
        touch('End',19,x,y)
    end
    assert(env.DialogueBox.IsActive() and not panel.open and M.ride.locked)
    for _=1,#env.DialogueBox.DEPARTURE do
        env.DialogueBox.Update(2)
        if device=='keyboard' then key(KEY_RETURN)
        else env.Ruins_HandleTouchBegin(nil,event{TouchID=20}) end
    end
    env.DialogueBox.Update(.4)
    assert(not env.DialogueBox.IsActive() and env.departureStage=='changing')
    assert(shapeRequests==n and pointer:IsEnabled())
end
print('PASS first departure by F and touch, modal dialogue, ride unlock, facing ruins and restored gameplay input')
