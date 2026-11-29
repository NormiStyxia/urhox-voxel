-- Production modal, rasterizer and region handlers with offline engine ports.
package.path='scripts/?.lua;'..package.path
local noop=function()end
local now,pixelToHud=0,1
GetTime=function()return {GetElapsedTime=function()return now end} end
Vector3=function(x,y,z)return {x=x,y=y,z=z} end
NVG_ALIGN_CENTER,NVG_ALIGN_RIGHT=1,2
nvgTranslate,nvgScale,nvgIntersectScissor=nvgTranslate or noop,nvgScale or noop,nvgIntersectScissor or noop
nvgRGBA,nvgBeginPath,nvgRect,nvgFillColor,nvgFill=nvgRGBA or noop,nvgBeginPath or noop,nvgRect or noop,nvgFillColor or noop,nvgFill or noop
local draw=setmetatable(DrawPort or {},{__index=function()return noop end})
draw.colors={deep={18,23,31}}
draw.Metrics=function()return 896,504,{left=0,right=0,top=0,bottom=0} end
draw.PixelToHUD=function()return pixelToHud end
draw.Zoom=function()return 1 end
draw.Snap=function(v)return math.floor(v/2+.5)*2 end
package.loaded['ui.PixelDraw']=draw
package.loaded['urhox-libs/UI']={Panel={Extend=function()return setmetatable({},{__call=function(t)return setmetatable({},{__index=t}) end})end}}
local scroll=assert(loadfile('scripts/ui/PixelDraw.lua'))()
scroll.Metrics,scroll.PixelToHUD=draw.Metrics,draw.PixelToHUD
for _,key in ipairs({'ScrollMetrics','ScrollProgress','ScrollBounds','ScrollOpenTime','ScrollCloseTime'}) do draw[key]=scroll[key] end
local root={AddChild=function(self,c)self.layer=c end,RemoveChild=function(self)self.layer=nil end}
local mapPaper
local oldPaper,oldRect=draw.ScrollPaper,draw.Rect
draw.ScrollPaper=function(vg,w,h,left,right)
    assert(w==380 and h==214,'地图和锻造必须使用同一纸张尺寸')
    mapPaper={left,right};return oldPaper(vg,w,h,left,right)
end
draw.Rect=function(vg,x,y,w,h,...)
    assert(x~=0 or y~=0 or w~=896 or h~=504,'地图不能盖全屏遮罩')
    return oldRect(vg,x,y,w,h,...)
end
local model=require('ui.WorldMapModel');local new=model.New;local view
model.New=function()view=new();return view end
local map=require('ui.WorldMap')
local home=require('ruins.HomeIsland');local terrain=require('ruins.RuinsTerrain')
local tree=require('ruins.TreeIsland')
local f=assert(io.open('scripts/ruins/RuinsScene.lua'));local source=f:read('*a');f:close()
local ruinsEntry=terrain.EntrancePosition()
local function samePoint(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
local ctl={cc={onGround=true},safePos=Vector3(3,6.04,-63),TeleportToSafeGround=function(self,p)assert(terrain.IsSafeGround(p.x,p.y,p.z));self.safePos=p;return true end}
local builds,clears,pin,enemy,gateChecks=0,0,{},false,0
local homePort=setmetatable({BeginBuild=function()builds=builds+1;return {region='home',Step=function()return true end} end},{__index=home})
local treePort=setmetatable({Build=function() return {field={},water={}} end},{__index=tree})
local M={region='ruins',ride={mode='free',wander={}},dragonAwake=true,ctrl={loco={flightBounds={}},input={},Teleport=function(_,pos)pin=pos end}}
local visualsReady=false
M.dragonWorld={
    StepVisuals=function() return visualsReady end,
    Dock=function(_,nest) assert(nest==pin, 'travel should dock at the landing point') end,
    SetCourtHidden=noop,
}
-- Scene physics and on-disk furniture are exercised in home_furniture.lua.
-- The map route still has to restore the layout on every successful arrival.
local restores=0
M.placement={Restore=function() restores=restores+1 end,Exit=noop,Key=function()return false end}
M.dayNight={SetInnAmbient=function(self,on) self.innAmbient=on end}
local store=require('combat.WeaponStore')
local env=setmetatable({WeaponStore=store,combatRig_={config=store.Default()},M=M,HomeIsland=homePort,Terrain=terrain,WorldMap=map,PixelDraw=draw,
   CombatSettings=require('ruins.GameSettings'),
   HUD={root=root},RenderBudget={Apply=noop},TouchControls={Cancel=noop,Sync=noop},pointer={SetBlocked=noop,Resume=noop,Release=noop},drag={},
   nomi_=ctl,CombatState={Engaged=function()gateChecks=gateChecks+1;return enemy end},
   RefreshObjective=noop, combatArrows_={Clear=function()clears=clears+1 end},animPreview_={index=0},combatMoves_={},
   ForgePanel={IsOpen=function()return false end},SettingsMenu={IsBlocked=function()return false end},WeaponWheel={IsBlocked=function()return false end},TouchInput={IsEnabled=function()return false end}},{__index=_G})
env.require=function(name)
    if name=="ruins.TreeIsland" then return treePort end
    return require(name)
end
KEY_M,KEY_RETURN,KEY_RIGHT,KEY_LEFT,KEY_ESCAPE=77,13,39,37,27
MOUSEB_LEFT,MOUSEB_RIGHT=1,4
local held,restored=false,0
env.pointer.SetBlocked=function(_,b) held=b end
env.pointer.Resume=function() restored=restored+1 end
env.Furniture={blocked=function()return false end,cancel=noop}
env.OpeningSequence={IsActive=function()return false end}
env.DialogueBox={IsActive=function()return false end}
env.OnFoot=function() return not M.ride or M.ride.mode=='free' end
env.Follower={open=function()return false end,ownsPresentation=function()return false end,close=noop}
env.Training={blocked=function()return false end,leave=noop}
env.IslandFlight={}
local fn=assert(source:match('(function IslandFlight.BuildHome.-)local function AttachTouchControls'))
local handlers={fn,'TravelToRegion_test = TravelToRegion','step=AdvanceIslandTravel'}
for _,name in ipairs({'KeyDown','MouseDown','MouseMove','MouseUp'}) do
    handlers[#handlers+1]=assert(source:match('(function Ruins_Handle'..name..'.-\nend)'))
end
assert(load(table.concat(handlers,'\n'),'map entry points','t',env))()
local function press(k) env.Ruins_HandleKeyDown(nil,{GetInt=function()return k end,GetBool=function()return false end}) end
local function mouse(name,button,x,y)
    env['Ruins_HandleMouse'..name](nil,{GetInt=function(_,key)return ({X=x,Y=y,Button=button})[key] end})
end
local function shot(s)
    root.layer:Render(1)
    if Screenshot then Screenshot(s) end
end
-- Sample transforms at emitted geometry and at the named avatar image. The
-- paper can add or reorder its own transforms without affecting the measurement.
local tx,ty,sc,spans
local function getDisplay()
    local m={x=0,y=0,sx=1,sy=1};local stack={};local mesh,arrow,avatar
    local save,restore,rect,image=draw.Save,draw.Restore,draw.Rect,draw.Image
    local translate,scale,meshRect=nvgTranslate,nvgScale,nvgRect
    spans={}
    draw.Save=function(vg) stack[#stack+1]=m;save(vg) end
    draw.Restore=function(vg) m=assert(table.remove(stack));restore(vg) end
    nvgTranslate=function(vg,x,y)
        m={x=m.x+x*m.sx,y=m.y+y*m.sy,sx=m.sx,sy=m.sy};translate(vg,x,y)
    end
    nvgScale=function(vg,x,y)
        m={x=m.x,y=m.y,sx=m.sx*x,sy=m.sy*y};scale(vg,x,y)
    end
    nvgRect=function(vg,x,y,w,h)
        if mesh then assert(mesh.x==m.x and mesh.y==m.y and mesh.sx==m.sx and mesh.sy==m.sy) else mesh=m end
        local left,top=m.x+x*m.sx,m.y+y*m.sy
        spans[#spans+1]={left,top,left+w*m.sx,top+h*m.sy}
        meshRect(vg,x,y,w,h)
    end
    draw.Rect=function(vg,x,y,w,h,col,...)
        if w==1 and h==1 and col[1]==82 and col[2]==49 then arrow={x=m.x+x*m.sx,y=m.y+y*m.sy,k=m.sx} end
        rect(vg,x,y,w,h,col,...)
    end
    draw.Image=function(vg,name,x,y,...)
        if name=='map_nomi' then avatar={cx=m.x+(x+48)*m.sx,bottom=m.y+(y+96)*m.sy,sx=m.sx,sy=m.sy} end
        image(vg,name,x,y,...)
    end
    root.layer:Render(1)
    nvgTranslate,nvgScale,nvgRect=translate,scale,meshRect
    draw.Save,draw.Restore,draw.Rect,draw.Image=save,restore,rect,image
    assert(#stack==0 and mesh and arrow and avatar and #spans>10)
    tx,ty,sc=mesh.x,mesh.y,mesh.sx;assert(sc>0 and sc==mesh.sy)
    local ax,ay=model.Anchor(view,M.region)
    assert(math.abs(arrow.x-tx-ax*sc)<=arrow.k*.51 and math.abs(arrow.y-ty-ay*sc)<=arrow.k*.51,'arrow misses displayed landing')
    assert(avatar.sx==avatar.sy and avatar.sy>0 and math.abs(avatar.cx-arrow.x)<.01 and math.abs(avatar.bottom-arrow.y+13*arrow.k)<.01,'portrait misses leader')
end
local function location(id)
    getDisplay();local x,y=model.Anchor(view,id)
    local px,py=math.floor(x),math.floor(y)
    assert(model.Pick(view,px,py)==id,'landing target must be selectable: '..id)
    return tx+(px+.5)*sc,ty+(py+.5)*sc
end
local function click(x,y)
    mouse('Down',1,x,y);mouse('Up',1,x,y)
end
local function travelPoint()
    local left,top,k,W,H=draw.ScrollMetrics()
    return left+(W-53)*k,top+(H-38)*k
end
press(KEY_M);assert(map.IsOpen() and held);now=now+.13;shot('00-unrolling')
assert(mapPaper[1]==89 and mapPaper[2]==291,'半展开应保持地图原卷轴曲线')
click(629,207)
assert(builds==0);now=now+.16;shot('01-open')
assert(mapPaper[1]==0 and mapPaper[2]==380)
local x,y=location('home');mouse('Down',1,x,y);assert(builds==0);mouse('Move',1,x+20,y);mouse('Move',1,x,y);mouse('Up',1,x,y);assert(builds==0 and map.IsOpen())
click(42,72);assert(builds==0 and map.IsOpen());print('PASS blank tap and dragged release never initiate travel')
-- Find a contour in drawn screen-space spans, without consulting the ID buffer.
local function checkEdge()
    local x,y=location('home');local right=x;local extended=true
    while extended do
        extended=false
        for _,r in ipairs(spans) do
            if y>=r[2] and y<r[4] and r[1]<=right and r[3]>right then right=r[3];extended=true end
        end
    end
    local inside,outside=right-.25,right+.25
    local initial=gateChecks;enemy=true
    click(outside,y)
    mouse('Down',1,outside,y);mouse('Up',1,inside,y)
    mouse('Down',1,inside,y);mouse('Up',1,outside,y)
    assert(gateChecks==initial and builds==0,'blank or cross-edge clicks requested travel')
    click(inside,y)
    assert(gateChecks==initial and builds==0 and map.IsOpen(),'island click must only select, never travel')
    local tx,ty=travelPoint();click(tx,ty)
    assert(gateChecks==initial+1 and builds==0,'travel button did not request travel')
    enemy=false;print('PASS island selection is separate from travel button',right,y)
end
checkEdge()
local resting=view.groups
local old=view.yaw;mouse('Down',1,160,180);mouse('Move',1,510,180)
getDisplay();assert(view.cellSize==1 and view.groups~=resting);local dragGroups=view.groups;local dragX,dragY,dragScale=tx,ty,sc
mouse('Up',1,510,180);getDisplay()
assert(view.cellSize==1 and view.groups==dragGroups and tx==dragX and ty==dragY and sc==dragScale,'mouse release changed the camera transform')
assert(math.abs(view.yaw-old)>2.9 and builds==0);shot('02-back');assert(model.Anchor(view,'home')<model.Anchor(view,'ruins'))
for i=1,120 do
    root.layer:Render(1)
    assert(view.groups==dragGroups,'stationary map rerasterized')
end
print('PASS mouse orbit exposes back; island order reverses')
local oldX,oldY=view.panX,view.panY
mouse('Down',4,420,180);mouse('Move',4,484,204);mouse('Up',4,484,204);assert(view.panX>oldX and view.panY>oldY and builds==0);shot('03-pan')
assert(view.groups==dragGroups,'panning at a fixed angle rerasterized the islands')
print('PASS 120 stationary frames, orbit release and right-button pan reuse the raster');checkEdge()
x,y=location('home');enemy=true;click(x,y);assert(map.IsOpen() and builds==0);shot('04-gate');enemy=false
local tx,ty=travelPoint();mouse('Down',1,tx,ty);assert(builds==0);mouse('Up',1,tx,ty);assert(map.IsOpen() and builds==1);env.step()
assert(M.region=='ruins' and restores==0 and map.IsOpen(),'travel must wait for dragon geometry')
visualsReady=true; env.step()
assert(M.region=='home' and restores==1 and not map.IsOpen() and not held and pin.x==home.x+12);print('PASS rotated model click upon release, combat gate and asynchronous home arrival')
press(KEY_M);now=now+.3;assert(held);shot('05-home');assert(not home.NearForge(ctl.safePos))
-- Exercise the actual finger capture and release methods used by the raw Touch handlers.
GetPlatform=function()return 'Web' end
local touch=require('ui.TouchControls');package.loaded['ruins.GameSettings'].TouchDetected=noop
local touchEvents={}
input={numTouches=0}
Node=function()
    return {CreateScriptObject=function()
        return {SubscribeToEvent=function(_,name,handler)touchEvents[name]=handler end}
    end}
end
touch.Attach({AddChild=noop},function()return {cool={},cooldown={},blocked=map.IsOpen()}end)
local function touchEvent(name,id,x,y)
    touchEvents['Touch'..name](nil,nil,{GetInt=function(_,key)
        return ({TouchID=id,X=x/pixelToHud,Y=y/pixelToHud})[key]
    end})
end
pixelToHud=.5 -- raw events arrive in physical pixels at 2x density
x,y=location('ruins')
local gate=gateChecks
touchEvent('Begin',7,x,y);touchEvent('Begin',8,2,2)
touchEvent('End',8,2,2);touchEvent('End',7,x,y)
assert(gateChecks==gate and M.region=='home','second contact outside the chart must cancel the tap')
touchEvent('Begin',7,x,y);touchEvents.TouchCancel();touchEvent('End',7,x,y)
assert(gateChecks==gate and M.region=='home','cancelled touch must not travel')
local before=view.yaw;touchEvent('Begin',7,410,200);touchEvent('Move',7,450,210)
getDisplay();assert(view.cellSize==1);local touchGroups=view.groups;local touchYaw=view.yaw
touchEvent('End',7,450,210);getDisplay()
assert(view.cellSize==1 and view.groups==touchGroups and view.yaw==touchYaw and view.yaw~=before and M.region=='home')
local yaw=view.yaw;oldX,oldY=view.panX,view.panY
touchEvent('Begin',1,250,170);touchEvent('Move',1,255,170)
touchEvent('Begin',2,350,170)
touchEvent('Move',1,240,170);touchEvent('Move',2,365,170)
shot('06-touch-pinch')
assert(view.yaw==yaw and view.panX==oldX and view.panY==oldY,'pinch must not pan or rotate')
touchEvent('Move',1,270,182);touchEvent('Move',2,395,182)
shot('06-touch')
local _,_,mapScale=draw.ScrollMetrics()
assert(view.yaw==yaw and math.abs(view.panX-oldX-30/mapScale)<.001 and math.abs(view.panY-oldY-12/mapScale)<.001)
touchEvent('Begin',3,400,180)
oldX,oldY=view.panX,view.panY
touchEvent('Move',1,285,190);touchEvent('End',3,400,180);touchEvent('End',2,395,182)
assert(view.yaw==yaw and view.panX==oldX and view.panY==oldY,'finger count changes must not move the chart')
touchEvent('Move',1,290,190);assert(view.yaw==yaw)
touchEvent('Move',1,296,190);assert(view.yaw~=yaw and M.region=='home','remaining finger should resume orbit')
touchEvent('End',1,296,190)
x,y=location('ruins');touchEvent('Begin',2,x,y);assert(M.region=='home');touchEvent('End',2,x,y)
assert(M.region=='home' and map.IsOpen(),'touching the island must only select it')
local tx,ty=travelPoint();touchEvent('Begin',2,tx,ty);touchEvent('End',2,tx,ty)
assert(M.region=='ruins' and not map.IsOpen() and samePoint(ctl.safePos,ruinsEntry) and clears==2 and not held)
print('PASS one-finger orbit, two-finger pan, selection, and explicit travel button')
pixelToHud=1
press(KEY_M);now=now+.3;press(KEY_RIGHT);press(KEY_RETURN);assert(builds==1 and M.region=='home' and not map.IsOpen());press(KEY_M);now=now+.3;press(KEY_ESCAPE)
now=now+.08;assert(map.StepClosing() and map.IsOpen());shot('07-rolling-up');now=now+.09;assert(map.StepClosing());assert(not map.IsOpen() and not held and restored==4)
local flight=require('dragon.DragonFlight')
local f0=flight.EdgeSpeed({pos=Vector3(12,0,3),travelYaw=90})
local f1=flight.EdgeSpeed({pos=Vector3(home.x+12,0,3),arenaX=home.x,travelYaw=90})
assert(f0==f1 and f1>18);print('PASS keyboard travel, Escape, reopen, pointer restoration, build reuse and dragon pad')

-- Verify Tree Island travel integration
local okTree, whyTree = env.TravelToRegion_test('tree')
assert(okTree and M.dayNight.innAmbient and M.region=='tree' and pin.x==tree.x, 'travel to tree island must succeed')
assert(terrain.tree.field==M.treeIsland.field)
assert(pin.x==tree.x and pin.y==tree.base+2 and pin.z==tree.z-42)
local entry=tree.EntrancePosition()
assert(ctl.safePos.x==entry.x and ctl.safePos.y==entry.y and ctl.safePos.z==entry.z)
assert(terrain.GroundHeight(pin.x,pin.z)==pin.y and terrain.IsSafeGround(pin.x,pin.y,pin.z))
assert(not terrain.IsSafeGround(pin.x,tree.base+26,tree.z-25.5))
-- From the real region entry, exercise the same key and touch callbacks used
-- to call a lift and board it. Travel and the moving floor are tested separately.
do
    local island=M.treeIsland
    island.origin=setmetatable(Vector3(tree.x,tree.base,tree.z),{__add=function(a,b)
        return Vector3(a.x+b.x,a.y+b.y,a.z+b.z)
    end})
    island.lift={stop=1,y=2.5}
    local feet=island.origin+Vector3(-21.5,2.5,-18.75)
    function ctl:Position() return feet end
    local prompt,available
    local resources={prompt={Clear=function() prompt=nil end,
        Hit=function() return prompt end, Attach=function(_,f) available=f end}}
    env.Resources=resources
    env.Follower.attach=noop
    env.input={focus=true}
    assert(load(assert(source:match('(function Resources.available%(.-)\nfunction Follower.available')),
        'lift input adapters','t',env))()
    resources.attach()
    KEY_F=70
    press(KEY_F)
    assert(island.lift.dest==3 and resources.consumed)
    island.lift.stop,island.lift.y,island.lift.dest=3,26,nil
    feet=island.origin+Vector3(-19.25,15,-18.75)
    prompt=assert(resources.nearest())
    assert(prompt.dest==2 and prompt.verb=='呼叫吊篮' and available())
    local tapped=assert(env.TouchControls.onGatherHit(0,0))
    env.TouchControls.onGather(tapped)
    assert(island.lift.dest==2 and not available() and not prompt)
    print('PASS F to depart and touch to call a lift after tree island travel')
end
local okReturn, whyReturn = env.TravelToRegion_test('ruins')
assert(okReturn and not M.dayNight.innAmbient and M.region=='ruins', 'travel back from tree to ruins must succeed')
print('PASS tree island fast travel and dragon nest coordination')

-- Recreate a new game at the inn, then exercise every directed island route.
M.region='tree'
ctl.safePos=tree.GuestRoomPosition()
assert(ctl.safePos.y==tree.base+tree.GUEST_Y+.1)
assert(not terrain.IsSafeGround(ctl.safePos.x,ctl.safePos.y,ctl.safePos.z))
assert(env.TravelToRegion_test('ruins') and samePoint(ctl.safePos,ruinsEntry), 'first travel from the inn must use the ruins entrance')
M.region='tree'
local entries={ruins=ruinsEntry,home=home.EntrancePosition(),tree=tree.EntrancePosition()}
for _,region in ipairs({'home','ruins','tree','ruins','home','tree'}) do
    if M.region=='ruins' then ctl.safePos=Vector3(3,6.04,-63) end
    assert(env.TravelToRegion_test(region))
    assert(M.region==region and samePoint(ctl.safePos,entries[region]) and samePoint(ctl.fallbackPos,entries[region]))
end
assert(not env.TravelToRegion_test('unknown') and M.region=='tree')
print('PASS fixed entries and recovery points on all six routes from the inn')


env.TouchInput=require('ui.TouchInput')
env.TouchControls=touch
-- OpenWorldMap is local to the production chunk. Use its real M-key adapter.
touch.onMap=function()press(KEY_M)end
touch.Sync()
-- draw.Metrics() below uses the 896px replay surface; the first top button
-- is centered at width-safe.right-14-(2-1)*(48+6)-24 = 804.
local mapX,mapY=804,18
touchEvent('Begin',9,mapX,mapY);assert(not map.IsOpen(),'map button must wait for release')
touchEvent('Move',9,mapX+14,mapY);touchEvent('End',9,mapX,mapY);assert(not map.IsOpen())
touchEvent('Begin',9,mapX,mapY);touchEvents.TouchCancel();touchEvent('End',9,mapX,mapY);assert(not map.IsOpen())
touchEvent('Begin',9,mapX,mapY);touchEvent('End',9,mapX+2,mapY);assert(map.IsOpen())
print('PASS mobile map button tap opens once; drag and cancellation do not open')
map.Close()

-- Follow real powered flight across the old arena edge. The scene ports below
-- fail immediately if physical arrival tries to relocate either passenger.
do
    local vec={}
    function vec.__add(a,b) return Vector3(a.x+b.x,a.y+b.y,a.z+b.z) end
    function vec.__mul(a,b) return Vector3(a.x*b,a.y*b,a.z*b) end
    Vector3=function(x,y,z) return setmetatable({x=x,y=y,z=z},vec) end
    local function unexpected() error('flight used map teleport/dock') end
    ctl.TeleportToSafeGround,M.ctrl.Teleport,M.dragonWorld.Dock=unexpected,unexpected,unexpected
    M.ride.mode,M.mounted='mounted',true
    terrain.home=nil
    local function depart(goal,yaw)
        local p=tree.DragonLandingPosition()
        M.region,env.IslandFlight.goal='tree',goal
        local L={pos=p,yaw=yaw,speed=8,bank=0,yawRate=0,airborne=true,
            flightBounds={minX=tree.x-140,maxX=home.x-90,minZ=-140,maxZ=140}}
        flight.Reset(L,yaw)
        M.ctrl.loco=L
        return L
    end
    local function advance(L,untilX)
        for i=1,6000 do
            flight.Update(L,{move=1,turn=0,sprint=true,free=true},{flySpeed=8},1/60,true)
            flight.Move(L,1/60,true)
            env.IslandFlight.Update()
            if L.pos.x>=untilX then return end
        end
        error('edge brake stopped the crossing')
    end
    local L=depart('ruins',math.deg(math.atan(-tree.x,ruinsEntry.z-tree.DragonLandingPosition().z)))
    advance(L,-1)
    assert(M.region=='ruins' and samePoint(ctl.safePos,ruinsEntry) and M.mounted and L.airborne)
    assert(math.abs(L.pos.z-ruinsEntry.z)<1)
    print('PASS powered flight from tree perch to ruins entrance with the rider still aboard')

    env.combatEnemies_={boss={dead=true}}
    env.IslandFlight.EnterRegion('tree',tree.EntrancePosition())
    assert(tree.IsBurning(),'returning after the boss must activate the refuge clue')
    env.combatEnemies_=nil
    L=depart('home',90)
    L.pos=Vector3(tree.x,L.pos.y,home.DragonLandingPosition().z)
    local buildsBefore=builds
    advance(L,home.x-154)
    assert(builds==buildsBefore+1 and not terrain.home and M.region~='home')
    env.caster_={Say=noop}
    env.travelJob.Step=function() return false,'simulated load interruption' end
    env.step()
    env.IslandFlight.Update()
    assert(builds==buildsBefore+1 and L.flightBounds.maxX<home.x)
    L.pos=Vector3(home.x-180,L.pos.y,L.pos.z)
    env.IslandFlight.Update()
    advance(L,home.x-154)
    assert(builds==buildsBefore+2 and not terrain.home)
    local before=L.pos
    env.step()
    assert(terrain.home and L.pos==before and L.flightBounds.maxX>home.x)
    advance(L,home.DragonLandingPosition().x)
    assert(M.region=='home' and samePoint(ctl.fallbackPos,home.EntrancePosition()) and M.mounted and L.airborne)
    assert(L.edgeBrake==0 and L.speed>17 and not map.IsOpen())
    local perch=home.DragonLandingPosition()
    assert(terrain.HasGround(perch.x,perch.z,2.5) and terrain.IsSafeGround(perch.x,perch.y,perch.z))
    print('PASS home approach, failed load with bounded retry, loaded arrival without teleporting')
end
