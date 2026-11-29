-- One disposable combat session. The host retains ownership of its scene and save.
local UI=require('urhox-libs/UI')
local Menu=require('ui.SettingsMenu')
local Touch=require('ui.TouchInput')
local Pixels=require('ui.PixelDraw')
local Nomi=require('ruins.NomiController')
local Palette=require('ruins.RuinsPalette')
local State=require('combat.CombatState')
local Moves=require('combat.CombatMoves')
local Anim=require('combat.CombatAnim')
local Rig=require('combat.WeaponRig')
local Store=require('combat.WeaponStore')
local Projectile=require('combat.Projectile')
local Hit=require('combat.Hit')
local Spawner=require('combat.enemies.Spawner')
local Arena={}
local session
local models={'WoodSpirit','NestWeaver','RockColossus','RuinConstruct','TimeWraith','MossBeetle','StoneSentry','ColossusBeast'}
local terrain={RING_Y=0,ISLAND={fallY=-3,hardFallY=-8}}
function terrain.HasGround(x,z,margin)
    local edge=24-(margin or 0)
    return math.abs(x)<edge and math.abs(z)<edge
end
function terrain.GroundHeight(x,z)
    if terrain.HasGround(x,z) then return 0 end
end
function terrain.IsSafeGround(x,y,z)
    return terrain.HasGround(x,z,.5) and math.abs(y)<1
end

local function buildWorld(s)
    local scene=Scene()
    s.scene=scene
    scene:CreateComponent('Octree')
    local zone=scene:CreateComponent('Zone')
    zone.boundingBox=BoundingBox(-100,100)
    zone.ambientColor=Color(.45,.48,.54)
    zone.fogColor=Color(.34,.39,.45)
    zone.fogStart,zone.fogEnd=38,80
    local sun=scene:CreateChild('Sun')
    sun.direction=Vector3(.4,-1,.55)
    local light=sun:CreateComponent('Light')
    light.lightType=LIGHT_DIRECTIONAL
    light.brightness=1.3
    local world=scene:CreateComponent('VoxelPhysicsWorld')
    s.world=world
    world:SetGravity(Vector3(0,-9.81,0))
    Palette.Setup(world)
    local floor=world:CreateVolume(48,1,48,1,Vector3(-24,-1,-24))
    floor.destructible,floor.evictable=false,false
    local grid=floor:GetGrid()
    grid:FillBox(0,0,0,47,0,47,true)
    grid:PaintBox(0,0,0,47,0,47,216)
    for i=0,47,4 do
        grid:PaintBox(i,0,0,i,0,47,217)
        grid:PaintBox(0,0,i,47,0,i,217)
    end
    world:FinalizeVolume(floor)
    floor:RebuildGeometry()
end

local function buildCombat(s)
    local n=Nomi.New(s.scene,s.world,Vector3(0,.12,-3),0,terrain)
    n.aimMask=0xffffffff & ~2
    s.player=n
    local rig=Rig.New(s.scene,s.world,n,Store.Default())
    s.rig=rig
    local state=State.NewSession()
    local anim=Anim.New(n.nomi,n.node,{bowRig=rig})
    s.state,s.anim=state,anim
    local function enemies() return s.spawner:GetEnemies() end
    local function cast(a,b)
        local delta=b-a
        local length=delta:Length()
        if length<.0001 then return end
        local h=n:GridHit(Ray(a,delta/length),length)
        return h.hit and h.distance/length or nil,h
    end
    s.arrows=Projectile.New({enemies=enemies,cast=cast,draw=function(p,visible) rig:DrawArrow(p,visible) end})
    local position=function() return n:Position() end
    s.moves=Moves.New({anim=anim,rig=rig,state=state,position=position,
        forward=function() return n.node.worldDirection end,enemies=enemies,cast=cast,
        aimPitch=function() return n.camPitch end,
        assist=function(dir,select,opts) return n:AssistMelee(enemies(),cast,dir,select,opts) end,
        attackMotion=function(motion,air) return n:ClipAttackMotion(motion,air) end,
        fire=function(charge,stats)
            local tip=rig:GetBowArrowTip()
            local camera=n:CameraNode()
            local a=camera.worldPosition
            local b=a+camera.worldDirection*64
            local hits=Hit.Query(enemies(),a,b,0)
            local t=math.min(cast(a,b) or 1,hits[1] and hits[1].t or 1)
            local fired,arrow=s.arrows:Fire(tip,(a+(b-a)*t-tip):Normalized(),charge,stats,tip,rig:GetBowModelId())
            if fired then rig:BowShot(tip,arrow.vel,arrow.full,arrow.skill) end
            return fired
        end,
        respawn=function()
            n:ReturnFromVoid()
            s.arrows:Clear()
            s.spawner:Reset()
            state.Enter('arena')
        end})
    s.spawner=Spawner.NewTraining(s.scene,s.world,terrain,{
        PlayerPos=position,
        DamagePlayer=function(info) return Hit.Apply(s.moves,info) end,
        OnEnemyAggro=state.OnEnemyAggro})
    state.Configure({rig=rig,explicitSelection=true,cancel=function(reason) s.moves:Cancel(reason) end})
    state.Enter('arena')
end

function Arena.IsActive() return session~=nil end

function Arena.Clear()
    local s=session
    if not s then return false end
    s.moves.target,s.moves.strikeTarget=nil,nil
    if not s.moves.dead and s.moves.clip~='getup' then s.moves:Cancel('clear') end
    s.arrows:Clear()
    return s.spawner:ClearTraining()
end

function Arena.Spawn(model)
    local s=session
    if not s then return false end
    local index
    for i,name in ipairs(models) do
        if name:lower()==tostring(model):lower():gsub('_','') then index=i; break end
    end
    if not index then return false,'未知敌人' end
    Arena.Clear()
    s.index=index
    local p=s.player:Position()
    local dir=Quaternion(s.player.camYaw,Vector3.UP)*Vector3.FORWARD
    local function inside(x) return math.min(20,math.max(-20,x)) end
    if models[index]=='ColossusBeast' then
        s.player:TeleportForCombatDebug(Vector3(0,.12,-16),0)
        return s.spawner:SpawnTraining(models[index],Vector3.ZERO)
    end
    return s.spawner:SpawnTraining(models[index],Vector3(inside(p.x+dir.x*5),0,inside(p.z+dir.z*5)))
end

local function switchWeapon(s)
    s.state.SetWeapon(s.state.GetWeapon()=='sword' and 'bow' or 'sword')
    s.state.Enter('arena')
end

local function buildHUD(s)
    local function button(label,action)
        return UI.Button{text=label,height=44,minWidth=52,onClick=function() if session==s and not Menu.IsBlocked() then action() end end}
    end
    local function hold(label,key)
        local function release() s.held[key]=nil end
        return UI.Panel{height=44,minWidth=48,alignItems='center',justifyContent='center',
            backgroundColor={37,48,59,230},pointerEvents='auto',
            onPointerDown=function() if not Menu.IsBlocked() then s.held[key]=true end end,
            onPointerUp=release,onPointerCancel=release,onPointerLeave=release,
            children={UI.Label{text=label,pointerEvents='none'}}}
    end
    local safe=UI.GetSafeAreaInsets()
    s.status=UI.Label{text='敌人测试场',pointerEvents='none',fontSize=15}
    s.content=UI.Panel{width='100%',height='100%',pointerEvents='box-none',children={
        UI.Panel{position='absolute',top=8+safe.top,left=8+safe.left,right=8+safe.right,alignItems='flex-end',
            pointerEvents='box-none',children={
                UI.Panel{flexDirection='row',gap=4,pointerEvents='box-none',children={
                    button('返回',Arena.Leave),button('菜单',Menu.Open),button('下一敌人',function() Arena.Spawn(models[s.index%#models+1]) end),
                    button('清场',Arena.Clear),button('换武器',function() switchWeapon(s) end)}},s.status}},
        UI.Panel{position='absolute',bottom=8+safe.bottom,left=8+safe.left,flexDirection='row',children={
            hold('左转','left'),hold('前进','up'),hold('后退','down'),hold('右转','right')}},
        UI.Panel{position='absolute',bottom=58+safe.bottom,right=8+safe.right,flexDirection='row',children={
            hold('攻击','attack'),button('Q 武技',function() s.skillPressed=true end)}}
    }}
    s.content:SetVisible(not Menu.IsOpen())
    s.root=UI.Panel{width='100%',height='100%',pointerEvents='box-none',children={s.content}}
    if s.game.settingsLayer then s.root:AddChild(s.game.settingsLayer) end
    UI.SetRoot(s.root,false)
end

local function update(s,dt)
    local open=Menu.IsOpen()
    if s.menuOpen~=open then
        s.menuOpen=open
        s.content:SetVisible(not open)
    end
    if Menu.IsBlocked() then
        s.skillPressed=false
        for key in pairs(s.held) do s.held[key]=nil end
        return
    end
    local n,held=s.player,s.held
    local enemy=s.spawner.trainingEnemy
    local active=input.focus and not input.minimized and not UI.GetTopOverlay()
    local mouse=active and input.numTouches==0 and not UI.GetHoveredWidget()
    local function down(key,touch) return active and (input:GetKeyDown(key) or held[touch]) and 1 or 0 end
    local f=down(KEY_W,'up')-down(KEY_S,'down')
    local r=down(KEY_D)-down(KEY_A)
    local turn=down(KEY_RIGHT,'right')-down(KEY_LEFT,'left')
    local mm=input.mouseMove
    local drag=mouse and input:GetMouseButtonDown(MOUSEB_MIDDLE)
    n:Look(turn*dt*110+(drag and mm.x*.15 or 0),drag and mm.y*.15 or 0,1)
    if active and input:GetKeyPress(KEY_TAB) then switchWeapon(s) end
    if active and enemy and enemy.TryRewind and input:GetKeyPress(KEY_R) then enemy:TryRewind(n:Position()) end
    local scale=enemy and enemy.GetPlayerTimeScale and enemy:GetPlayerTimeScale(n:Position()) or 1
    n:SetPlayerTimeScale(scale,dt)
    local angle=math.rad(n.camYaw)
    local controls=s.controls
    controls.axis=Vector3(math.sin(angle)*f+math.cos(angle)*r,0,math.cos(angle)*f-math.sin(angle)*r)
    controls.allowed=active
    controls.attack=active and (held.attack or (mouse and input:GetMouseButtonDown(MOUSEB_LEFT))) or false
    controls.onGround,controls.playerTimeScale=n.cc.onGround,scale
    n:MeasureMotion(dt)
    s.state.Update(dt)
    controls.skillAccepted=false
    if active and (input:GetKeyPress(KEY_Q) or s.skillPressed) and s.moves.age>=(s.skillReadyAt or 0) then
        controls.skillAccepted=s.moves:TryWeaponSkill(controls.axis,controls.onGround)
        if controls.skillAccepted then s.skillReadyAt=s.moves.age+Moves.WEAPON_SKILL_COOLDOWN end
    end
    s.skillPressed=false
    s.moves:Update(dt,controls)
    n:Move(dt,f,r,false,active and input:GetKeyPress(KEY_SPACE),false,{
        motion=s.moves.motion,motionChecked=s.moves.motionChecked,facing=s.moves:Facing(),
        hover=s.moves:Hovering(),scale=s.moves:MoveScale(),playerTimeScale=scale})
    s.spawner:Update(dt,n:Position())
    s.arrows:Update(dt)
    n:Animate(dt,s.moves:BaseArmed())
    s.anim:Apply()
    s.rig:Update(dt)
    s.moves:AfterPose()
    n:SetCombatCamera(nil,enemy and enemy.boss,s.state.GetWeapon()=='bow',false)
    n:UpdateCamera(dt,'combat')
    local label=string.format('生命 %d　%s',math.ceil(s.moves.hp),enemy and
        (enemy.config.name..' '..math.ceil(enemy.hp)..'/'..enemy.maxHP) or '场地已清空')
    if s.label~=label then s.label=label; s.status:SetText(label) end
end

function Arena.Leave()
    local s=session
    if not s then return false end
    session=nil
    if s.events then s.events:UnsubscribeFromAllEvents() end
    renderer:SetViewport(0,s.previousViewport)
    if s.root then
        if s.game.settingsLayer then s.previousRoot:AddChild(s.game.settingsLayer) end
        UI.SetRoot(s.previousRoot,false)
        s.root:Destroy()
    end
    s.game.scene.updateEnabled=s.previousUpdate
    input:SetMouseMode(s.previousMode)
    input:SetMouseVisible(s.previousVisible)
    s.game.ResumeFromArena()
    if s.spawner then s.spawner:Destroy() end
    if s.rig then s.rig:Dispose() end
    if s.scene then s.scene.updateEnabled=false; s.scene:Clear() end
    return true
end

function Arena.Enter(game)
    if session then return session.game==game end
    if not game or not game.scene or not game.combat then return false,'遗迹尚未就绪' end
    local s={game=game,previousViewport=renderer:GetViewport(0),previousRoot=UI.GetRoot(),
        previousUpdate=game.scene.updateEnabled,previousMode=input.mouseMode,
        previousVisible=input.mouseVisible,held={},controls={},index=0}
    if game.SuspendForArena(Arena.Leave)==false then return false,'开发模式已关闭' end
    session=s
    local ok,err=pcall(function()
        game.scene.updateEnabled=false
        buildWorld(s)
        buildCombat(s)
        buildHUD(s)
        renderer:SetViewport(0,Viewport:new(s.scene,s.player:Camera()))
        input:SetMouseMode(MM_ABSOLUTE)
        input:SetMouseVisible(true)
        s.events=s.scene:CreateChild('ArenaEvents'):CreateScriptObject('LuaScriptObject')
        s.events:SubscribeToEvent('KeyDown',function(_,_,data)
            if session~=s then return end
            local key,repeated=data:GetInt('Key'),data:GetBool('Repeat')
            if Menu.IsOpen() then Menu.Key(key,repeated); return end
            if repeated or Menu.IsBlocked() then return end
            if key==KEY_ESCAPE then Arena.Leave()
            elseif key==KEY_F10 then Menu.Open() end
        end)
        s.events:SubscribeToEvent('TouchBegin',function(_,_,data)
            if session~=s then return end
            Touch.OnTouch()
            if Menu.IsOpen() then
                local k=Pixels.PixelToHUD()
                Menu.Click(data:GetInt('X')*k,data:GetInt('Y')*k)
            end
        end)
        s.events:SubscribeToEvent(s.scene,'SceneUpdate',function(_,_,data)
            if session==s then update(s,data:GetFloat('TimeStep')) end
        end)
    end)
    if not ok then Arena.Leave(); return false,err end
    return true
end
return Arena
