-- Commands hold scene ports only between the completed startup and Stop.
-- A panel row can outlive both its context and the scene that created it.
local Development=require('ruins.Development')
local Anim=require('combat.CombatAnim')
local Moves=require('combat.CombatMoves')
local Audio=require('combat.CombatAudio')
local Forge=require('combat.ForgeShowroom')
local Catalyst=require('combat.TimeCatalystVisual')
local Terrain=require('ruins.RuinsTerrain')
local HUD=require('ui.CombatHUD')
local Touch=require('ui.TouchInput')
local Controls -- TouchControls also imports the settings menu that hosts these actions.
local Platform=require('urhox-libs.Platform.PlatformUtils')
local UI=require('urhox-libs/UI')
local M={}
local active

function M.NewPreview()
    return {index=0,t=0,view=4,params={moveX=0,moveZ=-1,bow=0,p=.5,weaponInHand=1}}
end

local function stopPreview(s)
    local p=s.preview
    if p.index==0 then return end
    local combat=s.game.combat
    p.index,p.text,p.clip=0,nil,nil
    combat.anim:Stop(nil,0)
    combat.anim:Poll()
    combat.state.SetBusy(false)
    if not p.wasArmed then combat.state.Exit('preview-end') end
    s.rig:SetActive(combat.state.GetWeapon())
    s.rig:SetPose(combat.state.GetPose())
    s.blockInput(false)
end

function M.Unbind(game)
    local s=active
    if not s or s.game~=game then return end
    active=nil
    stopPreview(s)
    if s.originalFlow~=nil then Forge.SetFlowStrength(s.originalFlow) end
    if s.touchOverride then Touch.ResetOverride(); Controls.Sync() end
    if s.inspector then UI.Inspector.Shutdown() end
    -- Stale rows keep this identity, never the engine objects.
    for key in pairs(s) do s[key]=nil end
end

function M.Bind(game,ports)
    if active then M.Unbind(active.game) end
    if not Development.enabled then return end
    Controls=require('ui.TouchControls')
    active=ports
    active.game=game
end

local function selectClip(s,index)
    local combat,p=s.game.combat,s.preview
    if p.index==0 then
        p.wasArmed=combat.state.InCombat()
        combat.moves:Cancel('animation-preview')
        Controls.Cancel()
        combat.arrows:Clear()
        if not combat.state.Enter('preview') then return end
    end
    combat.state.SetBusy(true)
    combat.anim:Stop(nil,0)
    combat.anim:Poll()
    p.clips=p.clips or Anim.DebugList()
    p.index=(index-1)%#p.clips+1
    p.clip=p.clips[p.index]
    p.t,p.paused,p.orbit,p.events=0,false,0,'—'
    s.rig:SetActive(p.clip.weaponType or combat.state.GetWeapon())
    s.rig:SetPose(p.params.weaponInHand==1 and 'hand' or 'back')
    combat.anim:Play(p.clip.id,{fadeIn=0,params=p.params})
end

local function seek(s,step)
    local p=s.preview
    p.t,p.events=Moves.SeekPreview(s.game.combat.anim,p.clip.id,p.t+step,p.t,p.params)
end

function M.StopPreview(game)
    if active and active.game==game then stopPreview(active) end
end

function M.Update(game,dt,allowProgress)
    local s=active
    if not s or s.game~=game or s.preview.index==0 then return end
    if not Development.enabled or not s.available() then stopPreview(s); return end
    local p,anim=s.preview,game.combat.anim
    local id=p.clip.id
    p.params.aimPitch=math.max(-35,math.min(35,game.nomiCtl.camPitch))
    anim:SetParam('sprintWeight',1)
    anim:SetParam('gaitPhase',p.t/.38)
    anim:SetParam('sprintAccel',1)
    anim:SetParam('aimPitch',p.params.aimPitch)
    anim:SetParam('weaponInHand',p.params.weaponInHand)
    s.rig:SetPose(p.params.weaponInHand==1 and 'hand' or 'back')
    if allowProgress and not p.paused then
        p.t=p.t+dt
        if p.t>=p.clip.dur+.35 then
            anim:Stop(nil,0)
            anim:Poll()
            anim:Play(id,{fadeIn=0,params=p.params})
            p.t,dt=0,0
        end
        local bow=id=='bow_hold' or id=='bow_release' or id=='bow_cancel'
        anim:SetParam('p',bow and p.params.p or math.min(1,p.t/math.max(.01,p.clip.dur)))
        anim:Update(dt,dt)
        p.events=Moves.PreviewEvents(anim:Poll(),-1,math.huge)
    else
        anim:Update(0,0)
    end
end
-- Debug-only measurements use character-owned sockets, never an assumed
-- shoulder-to-hand vector. Gameplay and shared socket transforms are untouched.
local function AppendHandDebug(lines,character,sample,legacy)
    local body=character.bones.body
    local targets=0
    for _,side in ipairs({'right','left'}) do
        local name='arm_'..side
        local result=sample and sample[name]
        local label=side=='right' and '右' or '左'
        if not legacy and result and result.target then
            local target=result.target
            targets=targets+1
            lines[#lines+1]=string.format('%s握点目标 (%.3f, %.3f, %.3f)m',label,target.x or target[1],target.y or target[2],target.z or target[3])
        end
        local palm=character:HandSocket(side)
        if body and palm then
            local actual=body:WorldToLocal(palm.worldPosition)
            lines[#lines+1]=string.format('%s握点实际 (%.3f, %.3f, %.3f)m',label,actual.x,actual.y,actual.z)
            local shoulder=character.bones[name]
            local elbow=character.bones['forearm_'..side]
            if shoulder and elbow then
                local at=body:WorldToLocal(elbow.worldPosition)
                local upper=(elbow.worldPosition-shoulder.worldPosition):Length()
                local lower=(palm.worldPosition-elbow.worldPosition):Length()
                lines[#lines+1]=string.format('%s肘 (%.3f, %.3f, %.3f)m',label,at.x,at.y,at.z)
                lines[#lines+1]=string.format('%s骨长 上臂%.3fm / 前臂%.3fm',label,upper,lower)
            elseif shoulder then
                lines[#lines+1]=string.format('%s单段臂长 %.3fm',label,(palm.worldPosition-shoulder.worldPosition):Length())
            end
        end
    end
    if targets==0 then lines[#lines+1]=legacy and '旧轨道对比：不显示残留IK目标' or '此片段未提供握点轨迹' end
end

function M.UpdateText(game)
    local s=active
    if not s or s.game~=game or s.preview.index==0 then return end
    local p,anim,character=s.preview,game.combat.anim,game.nomiCtl.nomi
    local id=p.clip.id
    local legacy=p.params.legacyPose==1
    local sample
    if not legacy then
        sample=anim:GetIKDebug(id)
        if not sample then
            local pose=Anim.DebugSample(id,id=='bow_hold' and p.params.p or p.t,p.params)
            sample=pose and pose._ik
        end
    end
    local loaded,total=Audio.PreloadProgress()
    local lines={
        string.format('%s · %.3fs · %s%s',id,p.t,Moves.PreviewPhase(id,p.t),p.paused and ' · 暂停' or ''),
        '事件：'..p.events,
        string.format('机位 %d · 拉弓 %.1f · %s · %s',p.view,p.params.p,p.params.weaponInHand==1 and '持手' or '背挂',legacy and '旧轨道' or 'IK'),
        string.format('音频预加载 %d/%d',loaded,total),
    }
    AppendHandDebug(lines,character,sample,legacy)
    local foot=game.foot
    if foot and id=='sprint_loop' and foot.soles then
        lines[#lines+1]=string.format('髋Y %.3f · root修正 %+.3fm · 支撑 %s',character.bones.body.worldPosition.y,foot.groundDelta or 0,foot.phase<.5 and '右' or '左')
        for i,sole in ipairs(foot.soles) do
            lines[#lines+1]=string.format('%s%d 脚Y %.3f / 地Y %.3f',i<=4 and '右' or '左',(i-1)%4+1,sole.world.y,sole.ground or 0)
        end
    end
    p.text=table.concat(lines,'\n')
end

local function transfer(s)
    local game=s.game
    local function clear(pos)
        for _,height in ipairs({.4,1,1.7}) do
            local center=pos+Vector3(0,height,0)
            for _,axis in ipairs({Vector3.RIGHT,Vector3.FORWARD}) do
                if s.cast(center-axis*.4,center+axis*.4) then return false end
            end
        end
        return true
    end
    local enemies=game.combat.enemies:GetEnemies()
    for _=1,3 do
        s.destination=(s.destination or 0)%3+1
        local pos,anchor,label=Moves.DebugDestination(enemies,Terrain,s.destination,clear)
        if pos and game.nomiCtl:TeleportForCombatDebug(pos,math.deg(math.atan(anchor.x-pos.x,anchor.z-pos.z))) then
            game.combat.moves:Cancel('debug-transfer')
            game.combat.arrows:Clear()
            Controls.Cancel()
            game.caster.charging,game.caster.charge,game.caster.castAnim=false,0,0
            s.blockInput(true)
            game.ride.pos,game.ride.vy,game.ride.speed=pos,0,0
            game.combat.moves.invuln=math.max(1,game.combat.moves.invuln)
            HUD.Say('传送：'..label,2)
            return
        end
    end
    HUD.Say('没有找到安全传送点')
end

local function dragonVisible(s)
    local rig=s.game.rig
    return rig~=nil and rig.root.enabled
end

local function drawGuides(s)
    local game=s.game
    local draw=game.scene:GetComponent('DebugRenderer')
    if s.dragonGuides and dragonVisible(s) then
        game.rig:DrawSkeleton(draw,true)
        game.rig:DrawHitZones(draw)
        for _,foot in ipairs(game.ctrl.gait.feet) do
            if foot.pos then draw:AddCross(foot.pos,.2,Color(.2,1,.8),false) end
        end
    end
    if s.zones then
        for _,enemy in ipairs(game.combat.enemies:GetEnemies()) do
            for _,shape in ipairs(enemy:GetHurtShapes()) do
                if shape.enabled~=false and shape.center and (shape.radius or 0)>0 then
                    draw:AddSphere(Sphere(shape.center,shape.radius),Color(1,.5,.1),false)
                end
            end
        end
        local rigHit=s.rig:GetHit()
        if rigHit then
            draw:AddLine(rigHit.origin,rigHit.origin+rigHit.dir*rigHit.length,Color(1,1,0),false)
        end
    end
    if s.skeleton then
        local color=Color(.2,1,.8)
        for _,node in pairs(game.nomiCtl.nomi.bones) do
            if node.parent then draw:AddLine(node.parent.worldPosition,node.worldPosition,color,false) end
        end
    end
end

function M.Draw(game)
    local s=active
    if s and s.game==game and Development.enabled and (s.zones or s.skeleton or s.dragonGuides) then
        game.combat.state.Isolated('Debug.Guides',drawGuides,s)
    end
end

-- Exercise the authored combo ranges and the actual projectile integrator on
-- numerical samples. No live player input, roster, collision grid or rewards.
local function checkCombatGeometry()
    local hit=require('combat.Hit')
    local arrows=require('combat.Projectile')
    local origin,forward=Vector3.ZERO,Vector3.FORWARD
    local shapes={{id='sample',center=Vector3(0,1,1.35),radius=.3}}
    local sample={GetHurtShapes=function() return shapes end}
    local stages=require('combat.AnimClips').Combo
    for i=1,#stages+1 do
        local id=stages[i] and stages[i].id or 'sword_heavy_release'
        local zone=Moves.MeleeZone(id,origin,forward,1,false)
        if #hit.QueryZone({sample},zone)~=1 then return false,'近战范围失败 · '..id end
    end
    local previous=0
    for _,charge in ipairs({.18,.5,1}) do
        local velocity=forward*(60*arrows.Power(charge))
        local whole=arrows.Integrate(origin,velocity,.1)
        local half,nextVelocity=arrows.Integrate(origin,velocity,.05)
        local twice=arrows.Integrate(half,nextVelocity,.05)
        if whole.z<=previous or (whole-twice):Length()>.0001 then return false,'箭道步长校验失败' end
        previous=whole.z
    end
    return true,string.format('沙盒通过 · %d 段近战和 3 档箭道',#stages+1)
end

local function idle(s)
    return s.preview.index==0 and s.available() and s.game.nomiCtl.cc.onGround
        and not s.game.combat.moves.clip and not s.game.caster.charging
end
local function previewing(s) return s.preview.index>0 and s.available() end
local function paused(s) return previewing(s) and s.preview.paused end
local function bowHold(s) return previewing(s) and s.preview.clip.id=='bow_hold' end
local function isDesktop() return not Platform.IsMobilePlatform() end

function M.Actions(game)
    local rows,s={},active
    if not Development.enabled or not s or s.game~=game or not game.scene.updateEnabled then return rows end
    local function add(label,action,available)
        rows[#rows+1]={label=label,enabled=not available or available(s)==true,run=function()
            if active~=s or not Development.enabled or not s.game.scene.updateEnabled or (available and not available(s)) then return false end
            local ok,message=action(s)
            return ok~=false,message
        end}
    end
    for _,option in ipairs({{'cameraShake','镜头震动'},{'cameraFov','动作镜头 FOV'},{'damageNumbers','伤害数字'},{'aimAssist','辅助瞄准'}}) do
        local key,label=option[1],option[2]
        add(label,function(ctx)
            local state=ctx.game.combat.state
            local on=not state.GetSetting(key)
            state.SetSetting(key,on)
            HUD.Say(label..(on and ' · 开' or ' · 关'))
        end)
    end
    add('UI 检查器',function(ctx)
        if not ctx.inspector then UI.Inspector.Init(UI,{hotkey=-1}); ctx.inspector=true end
        UI.Inspector.Toggle()
    end,function() return UI.Inspector~=nil end)
    add('切换模拟触屏',function(ctx)
        Touch.Toggle()
        ctx.touchOverride=true
        Controls.Sync()
    end,isDesktop)
    add('锻造展柜 · 切换剑身流光',function(ctx)
        local flow=Forge.GetFlowStrength()
        if ctx.originalFlow==nil then ctx.originalFlow=flow end
        Forge.SetFlowStrength(flow>0 and 0 or .7)
    end,function(ctx)
        local config=ctx.rig.config
        local nextSword=idle(ctx) and ctx.game.combat.state.GetSelection()=='sword'
            and config and config.sword and config.sword.modelId
        return Forge.CanSetFlowStrength(nextSword)
    end)
    add('切换法器特效',function(ctx)
        local mode=Catalyst.SetFxMode(ctx.catalyst)
        HUD.Say('法器特效 · '..(mode=='pixel' and '像素粒子' or '关闭'))
    end,function(ctx) return idle(ctx) and ctx.catalyst~=nil and ctx.catalyst.fx~=nil and ctx.game.combat.state.GetSelection()=='time' end)
    add('遗迹 · 传送至下一处遭遇',transfer,function(ctx)
        return idle(ctx) and ctx.game.region=='ruins' and not ctx.game.trainingStation
    end)
    add('显示 / 隐藏碰撞范围',function(ctx) ctx.zones=not ctx.zones end)
    add('显示 / 隐藏角色骨架',function(ctx) ctx.skeleton=not ctx.skeleton end)
    add('巨龙骨架 / 翼膜 / 命中区 / 足点',function(ctx) ctx.dragonGuides=not ctx.dragonGuides end,dragonVisible)
    add('战斗沙盒 · 范围和箭道',checkCombatGeometry,idle)
    add('动作采样自检',function()
        local clips=Anim.DebugList()
        for _,clip in ipairs(clips) do
            local pose=Anim.DebugSample(clip.id,clip.dur*.5)
            if not pose or not pose.body then return false,'无姿态：'..clip.id end
        end
        return true,string.format('动作采样通过 · %d 个片段',#clips)
    end,idle)
    add('进入动画预览',function(ctx) selectClip(ctx,1) end,idle)
    add('退出动画预览',stopPreview,function(ctx) return ctx.preview.index>0 end)
    add('上一片段',function(ctx) selectClip(ctx,ctx.preview.index-1) end,previewing)
    add('下一片段',function(ctx) selectClip(ctx,ctx.preview.index+1) end,previewing)
    add('暂停 / 播放',function(ctx) ctx.preview.paused=not ctx.preview.paused end,previewing)
    add('后退一帧',function(ctx) seek(ctx,-1/30) end,paused)
    add('前进一帧',function(ctx) seek(ctx,1/30) end,paused)
    add('切换预览机位',function(ctx) ctx.preview.view,ctx.preview.orbit=ctx.preview.view%4+1,0 end,previewing)
    add('切换持手 / 背挂',function(ctx)
        ctx.preview.params.weaponInHand=1-ctx.preview.params.weaponInHand
        seek(ctx,0)
    end,previewing)
    add('对比 IK / 旧轨道',function(ctx)
        ctx.preview.params.legacyPose=1-(ctx.preview.params.legacyPose or 0)
        seek(ctx,0)
    end,previewing)
    add('减少拉弓',function(ctx) ctx.preview.params.p=math.max(0,ctx.preview.params.p-.1); seek(ctx,0) end,bowHold)
    add('增加拉弓',function(ctx) ctx.preview.params.p=math.min(1,ctx.preview.params.p+.1); seek(ctx,0) end,bowHold)
    return rows
end

return M
