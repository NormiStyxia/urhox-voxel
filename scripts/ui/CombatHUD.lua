-- Rendered by RuinsHUD's pointer-transparent UI.Panel, in the same DPR space.
local Draw=require('ui.PixelDraw')
local TouchInput=require('ui.TouchInput')
local H={}
local Visibility=require('ui.HudVisibility')
H.SetForgeVisibility=Visibility.SetForgeVisibility
H.BOW_PREDICTION=true -- independently switchable; never changes actual shot direction
local bowPoint={visible=false,x=0,y=0}
local Moves=require('combat.CombatMoves')
local EMPTY={}
local data=EMPTY
local bossIntro={enemy=nil,at=-10}
local function IsColossus(enemy)
    return enemy.kind=='colossus_beast' or enemy.id=='colossus_beast'
        or (enemy.config and enemy.config.kind=='colossus_beast')
end
local function CurrentBoss(includeAwakening)
    if data.showBoss==false then return nil end
    local fallback
    for _,enemy in ipairs(data.enemies or EMPTY) do
        if not enemy.dead then
            if IsColossus(enemy) then
                if enemy.active~=false and (includeAwakening or (enemy.awakeDone==true and not enemy.dormant)) then return enemy end
            elseif enemy.boss and enemy.aggro then fallback=fallback or enemy end
        end
    end
    return fallback
end
local debugLines={}
local debugText
local feedbackDebug,feedbackMetrics='',{}
local enemyScreen={visible=false}
-- Stamina wheel beside the player's right shoulder (screen fraction).
local staminaScreen={visible=false,x=0,y=0}
local staminaPoint=Vector3(0,0,0)
local STAMINA={255,214,92}
local STAMINA_OUT={232,76,60}
local headOffset=Vector3(0,0,0)
local PART_TEXT={}
local BOW_HINT={'弱蓄 · 松手射击 · 切换取消','中蓄 · 松手射击 · 切换取消','满蓄 · 松手射击 · 切换取消'}
local C=Draw.colors
local RED={240,91,76}
local trails=setmetatable({}, {__mode="k"})
local notice,noticeUntil,noticeRarity='',0,nil
local PART_NAMES={head='头部',foreleg_l='左前腿',foreleg_r='右前腿',back_armor='背甲',core='核心',body='躯干',belly='腹部',flank='侧腹'}
for id,name in pairs(PART_NAMES) do PART_TEXT[id]=name..' · 破甲' end
function H.Say(text,seconds,rarity)
    notice,noticeUntil,noticeRarity=text,GetTime():GetElapsedTime()+(seconds or 1.2),rarity
end
-- First loss anchors the hold/catch-up window. Repeated hits change the target,
-- not its deadline; recovery/respawn snaps instead of showing phantom damage.
function H.HealthTrail(record,hp,now)
    if not record.hp or hp>record.hp then
        record.hp,record.shown,record.from,record.at=hp,hp,hp,nil
    elseif hp<record.hp then
        if not record.at then record.from,record.at=record.shown,now end
        record.hp=hp
    end
    if record.at then
        local t=math.max(0,math.min(1,(now-record.at-.12)/.25))
        record.shown=math.max(hp,record.from+(hp-record.from)*t)
        if t>=1 then record.at=nil end
    end
    return record.shown
end
function H.Set(value)
    data=value or EMPTY
    if not CurrentBoss() then bossIntro.enemy,bossIntro.at=nil,-10 end
    bowPoint.visible=false
    if not value then trails=setmetatable({}, {__mode="k"}); enemyScreen.visible=false;enemyScreen.enemy=nil;debugText=nil;for i=#debugLines,1,-1 do debugLines[i]=nil end;return end
    if debugText~=data.debug then
        debugText=data.debug
        for i=#debugLines,1,-1 do debugLines[i]=nil end
        if debugText then for line in debugText:gmatch('[^\n]+') do debugLines[#debugLines+1]=line end end
    end
    local moves=data.moves
    if not moves then return end
    if data.debug then
        local d=feedbackMetrics
        if d.profile~=moves.lastProfile or d.stop~=moves.lastStop or d.flash~=moves.lastFlash
            or d.ready~=data.audioReady or d.kernels~=data.hitKernels or d.dropped~=data.hitDropped then
            d.profile,d.stop,d.flash=moves.lastProfile,moves.lastStop,moves.lastFlash
            d.ready,d.kernels,d.dropped=data.audioReady,data.hitKernels,data.hitDropped
            feedbackDebug=string.format('%s stop %.0fms flash %.0fms 核 %d ready %s dropped %d',
                d.profile or '-',(d.stop or 0)*1000,(d.flash or 0)*1000,d.kernels or 0,tostring(d.ready==true),d.dropped or 0)
        end
    end
    bowPoint.visible=false
    local predicted=data.bowPrediction
    if H.BOW_PREDICTION and predicted and predicted.valid and data.camera
        and (predicted.contact-data.cameraNode.worldPosition):DotProduct(data.cameraNode.worldDirection)>0 then
        local sp=data.camera:WorldToScreenPoint(predicted.contact)
        bowPoint.x,bowPoint.y=sp.x,sp.y
        bowPoint.visible=sp.x>0 and sp.x<1 and sp.y>0 and sp.y<1
    end
    staminaScreen.visible=false
    if moves.stamina and moves.o and moves.o.position and data.camera then
        local p=moves.o.position() --[[@as Vector3]]
        local right=data.cameraNode.worldRight --[[@as Vector3]]
        staminaPoint.x,staminaPoint.y,staminaPoint.z=p.x+right.x*.55,p.y+1.35,p.z+right.z*.55
        if (staminaPoint-data.cameraNode.worldPosition):DotProduct(data.cameraNode.worldDirection)>0 then
            local sp=data.camera:WorldToScreenPoint(staminaPoint)
            staminaScreen.x,staminaScreen.y=sp.x,sp.y
            staminaScreen.visible=sp.x>0 and sp.x<1 and sp.y>0 and sp.y<1
        end
    end
    local aimedEnemy=data.aimed or (moves.age-(moves.targetAt or -100)<3 and moves.target)
    enemyScreen.visible=false
    if aimedEnemy and not aimedEnemy.boss and not aimedEnemy.dead and aimedEnemy.active and data.camera then
        headOffset.x,headOffset.y,headOffset.z=aimedEnemy.position.x,aimedEnemy.position.y+(aimedEnemy.config and aimedEnemy.config.height or 1.5)+.5,aimedEnemy.position.z
        if (headOffset-data.cameraNode.worldPosition):DotProduct(data.cameraNode.worldDirection)>0 then
            local sp=data.camera:WorldToScreenPoint(headOffset)
            enemyScreen.x,enemyScreen.y,enemyScreen.enemy=sp.x,sp.y,aimedEnemy
            enemyScreen.visible=sp.x>0 and sp.x<1 and sp.y>0 and sp.y<1
        end
    end
    for _,number in ipairs(moves.numbers or EMPTY) do
        if number.cachedValue~=number.value then number.cachedValue,number.text=number.value,Draw.Number(number.value) end
        number.screenVisible=false
        if number.untilTime>moves.age and data.camera and (number.pos-data.cameraNode.worldPosition):DotProduct(data.cameraNode.worldDirection)>0 then
            local sp=data.camera:WorldToScreenPoint(number.pos)
            number.screenX,number.screenY,number.screenVisible=sp.x,sp.y,true
        end
    end
    trails[moves]=trails[moves] or {}
    H.HealthTrail(trails[moves],moves.hp,moves.age)
    for _,enemy in ipairs(data.enemies or EMPTY) do
        trails[enemy]=trails[enemy] or {}
        H.HealthTrail(trails[enemy],enemy.hp,moves.age)
    end
end
-- Pure hit-clock output, used by the existing central crosshair renderer.
function H.HitPulse(moves)
    if not moves or not moves.lastHitAt then return nil end
    local age=moves.age-moves.lastHitAt
    if age<0 or age>= (moves.lastHitWeak and .18 or .08) then return nil end
    return age<.04 and 10 or 8,moves.lastHitWeak==true
end
function H.RenderHit(vg,x,y)
    if Visibility.Hidden('CombatHUD') then return end
    local distance,weak=H.HitPulse(data.moves)
    if not distance then return end
    -- 命中确认：四条斜向短线（X 形）外扩。
    local color=weak and {255,214,120} or {255,250,236}
    local d=distance+2
    nvgBeginPath(vg)
    for sx=-1,1,2 do for sy=-1,1,2 do
        nvgMoveTo(vg,x+sx*d,y+sy*d);nvgLineTo(vg,x+sx*(d+6),y+sy*(d+6))
    end end
    nvgStrokeColor(vg,nvgRGBA(8,12,24,150));nvgStrokeWidth(vg,3.4);nvgStroke(vg)
    nvgStrokeColor(vg,nvgRGBA(color[1],color[2],color[3],255));nvgStrokeWidth(vg,1.6);nvgStroke(vg)
end
function H.Active() return data.combat==true end
function H.Aimed() return data.aimed~=nil end
function H.Weapon() return data.weapon or 'sword' end
function H.Charge() return data.charge or 0 end
function H.CrossGap()
    local p=math.max(0,math.min(1,data.bowCameraCharge or 0))
    return 7-2*math.floor(p*2+.5) -- integer two-pixel steps; centre never moves
end
function H.Mounted() return data.mounted==true end
-- Only RuinsHUD renders this text: combat and pointer hints share one slot.
function H.Hint()
    local boss=CurrentBoss(true)
    if boss and IsColossus(boss) then
        local qte=boss.qte
        if qte and qte.success then return '回溯成功',nil end
        if qte and qte.active then return TouchInput.IsEnabled() and '点【回溯】· 逆转巨兽攻势' or '按 R 回溯 · 逆转巨兽攻势',nil end
        if boss.hint and boss.hint~='' then return boss.hint,nil end
    end
    local moves=data.moves
    if moves and moves.bowFailedUntil and moves.age<moves.bowFailedUntil then return '未发出' end
    if moves and (moves.clip=='bow_draw' or moves.clip=='bow_hold') then
        if moves.quickRelease then return '速射' end
        return BOW_HINT[moves.charge>=1 and 3 or (moves.charge>=.65 and 2 or 1)]
    end
    if moves and moves.cancelUntil and moves.age<moves.cancelUntil then return '已取消拉弓' end
    if noticeUntil>GetTime():GetElapsedTime() then return notice,noticeRarity end
end
function H.HasBoss() return CurrentBoss()~=nil end
function H.Preview() return data.preview==true end
--- 玩家战斗数据（LevelHUD 的状态区读血量与体力）。
function H.Moves() return data.moves end
local Kit=require('ui.HudKit')
local K=Kit.C
local FORELEGS={'foreleg_l','foreleg_r'}
local function RenderCompactBoss(vg,boss,w,s,objective,k,intro)
    -- The clock shares the top row with the two 44px touch navigation buttons.
    local left=math.max(s.left,objective.statusRight or 0)+8*k
    local right=math.min(w-s.right-112,objective.clockLeft or w)-8*k
    local top=s.top+3*k
    local titleY,barY,detailY=top+8*k,top+18*k,top+37*k
    if right-left<90*k then
        -- Above the clock there is room for the gauges; the labels fit below it.
        left=math.max(left,s.left+14*k+math.min(230*k,w*.34)+8*k)
        right=w-s.right-112-8*k
        barY=top
        titleY,detailY=s.top+52*k,s.top+68*k
    end
    local width=math.min(326*k,right-left)
    if width<=4*k then return end
    local x=math.max(left,math.min(w*.5-width*.5,right-width))
    local hp=boss.hp/boss.maxHP
    local trail=trails[boss] and trails[boss].shown/boss.maxHP or hp
    local pct=string.format('%d%%',math.max(0,math.ceil(hp*100)))
    local name=boss.config and boss.config.name or boss.name or '石甲兽'
    local pctW=Kit.TextWidth(vg,pct,10*k,'latin')+6*k
    nvgSave(vg);nvgIntersectScissor(vg,x,titleY-8*k,math.max(0,width-pctW),17*k)
    Kit.Text(vg,name,x+1,titleY,13*k,K.ivory,NVG_ALIGN_LEFT,intro,'serif',1.5)
    nvgRestore(vg)
    Kit.Text(vg,pct,x+width,titleY,10*k,K.goldHi,NVG_ALIGN_RIGHT,intro,'latin',1)
    Kit.SlantBar(vg,x,barY,width,6*k,hp,trail,K.boss,K.bossDeep,intro,0)
    Kit.SlantBar(vg,x,barY+8*k,width,2*k,(boss.poise or 0)/(boss.maxPoise or 100),nil,K.poise,K.poiseDeep,intro,0)
    if not IsColossus(boss) or width<82*k then return end
    local qte=boss.qte
    if qte and (qte.active or qte.success) then
        local open=qte.window==true or (type(qte.window)=='number' and qte.window>0)
        local label=qte.success and '回溯成功' or (open and '点回溯' or '等待时机')
        Kit.Text(vg,label,x,detailY,10*k,K.goldHi,NVG_ALIGN_LEFT,intro,'sans',1)
        Kit.SlantBar(vg,x+48*k,detailY-2*k,width-48*k,4*k,qte.success and 1 or (qte.progress or 0),nil,K.goldHi,K.poiseDeep,intro,0)
    else
        local partW=(width-33*k)*.5
        Kit.Text(vg,'阶段 '..tostring(boss.phase or 1),x,detailY,10*k,K.goldHi,NVG_ALIGN_LEFT,intro,'sans',1)
        for i,id in ipairs(FORELEGS) do
            local part=boss.parts and boss.parts[id]
            if part then
                local px=x+33*k+(i-1)*partW
                Kit.Text(vg,i==1 and '左足' or '右足',px,detailY,9*k,K.ivory,NVG_ALIGN_LEFT,intro,'sans',1)
                Kit.SlantBar(vg,px+20*k,detailY-2*k,partW-23*k,3*k,(part.armor or 0)/math.max(1,part.maxArmor or 1),nil,K.freeze,K.poiseDeep,intro,0)
            end
        end
    end
end
local function RenderColossus(vg,boss,cx,by,bw,h,k,intro,isTouch)
    Kit.Text(vg,'阶段 '..tostring(boss.phase or 1),cx,by+28*k,10*k,K.goldHi,NVG_ALIGN_CENTER,intro,'serif',1.5,1)
    local aw=math.min(142*k,bw*.36)
    for i,id in ipairs(FORELEGS) do
        local part=boss.parts and boss.parts[id]
        local x=cx+(i==1 and -1 or 1)*(aw*.5+24*k)-aw*.5
        local fraction=part and math.max(0,math.min(1,(part.armor or 0)/math.max(1,part.maxArmor or 1))) or 0
        local broken=part and (part.broken or fraction<=0)
        local name=(i==1 and '左前足' or '右前足')..' · '..(part and (broken and '破甲' or string.format('%d%%',math.ceil(fraction*100))) or '—')
        Kit.Text(vg,name,x+aw*.5,by+44*k,10*k,broken and K.goldHi or K.freeze,NVG_ALIGN_CENTER,intro,'sans',1.2)
        Kit.SlantBar(vg,x,by+53*k,aw,4*k,fraction,nil,K.freeze,K.poiseDeep,intro,2*k)
        Kit.Gem(vg,x-7*k,by+55*k,3*k,broken and K.goldHi or K.freeze,intro)
    end
    if boss.hint and boss.hint~='' then
        -- Keep long encounter hints inside the same safe width as the boss bar.
        nvgSave(vg);nvgIntersectScissor(vg,cx-bw*.5,by+62*k,bw,22*k)
        Kit.Text(vg,tostring(boss.hint),cx,by+72*k,11*k,K.ivory,NVG_ALIGN_CENTER,intro,'sans',1.5)
        nvgRestore(vg)
    end
    local qte=boss.qte
    if not qte or (not qte.active and not qte.success) then return end
    -- progress: normalized [0,1]; window: open boolean or seconds (>0=open).
    -- The encounter owns timing and success; this panel never handles input.
    local progress=math.max(0,math.min(1,tonumber(qte.progress) or 0))
    local window=qte.window
    local open=window==true or (type(window)=='number' and window>0)
    local success=qte.success==true
    local accent=(open or success) and K.goldHi or K.freeze
    local qw=math.min(320*k,bw)
    local qy=math.max(by+109*k,h*.58)
    Kit.Band(vg,cx,qy-23*k,qw*.5+20*k,80*k,.85)
    Kit.Ornament(vg,cx,qy-20*k,qw*.5,.85,K.gold,24*k)
    Kit.Text(vg,success and '回溯成功' or '时隙回溯',cx,qy,17*k,accent,NVG_ALIGN_CENTER,1,'serif',2,2*k)
    local hint=success and '巨兽攻势已逆转' or (isTouch and '点【回溯】' or '按 R 回溯')
    if not success then
        if type(window)=='number' then hint=hint..string.format(' · 窗口 %.2fs',math.max(0,window))
        elseif window~=nil then hint=hint..(open and ' · 反击窗口' or ' · 等待时机') end
    end
    Kit.Text(vg,hint,cx,qy+22*k,12*k,K.ivory,NVG_ALIGN_CENTER,1,'sans',1.5)
    Kit.SlantBar(vg,cx-qw*.5,qy+38*k,qw,6*k,success and 1 or progress,nil,accent,open and K.goldDeep or K.poiseDeep,1,3*k)
    Kit.Gem(vg,cx-qw*.5+qw*(success and 1 or progress),qy+41*k,4*k,accent,1)
end
function H.Render(vg,w,h,s,objective)
    if Visibility.Hidden('CombatHUD') then return end
    if not data.moves then return end
    local moves=data.moves
    local isTouch=TouchInput.IsEnabled()
    local k=Kit.Scale(w,h,isTouch)
    local now=moves.age
    if moves.bowFullAt and now-moves.bowFullAt>=0 and now-moves.bowFullAt<.45
        and (moves.clip=='bow_hold' or moves.clip=='bow_draw') then
        local t=(now-moves.bowFullAt)/.45
        Kit.Text(vg,'满蓄',w*.5,h*.5-40*k-t*8,13*k,K.goldHi,NVG_ALIGN_CENTER,1-t*t,'serif',2,2)
    end
    if bowPoint.visible then
        local px,py=bowPoint.x*w,bowPoint.y*h
        Kit.Ring(vg,px,py,5,2.6,K.ink,.5)
        Kit.Ring(vg,px,py,5,1.3,K.goldHi,.95)
        Kit.Circle(vg,px,py,1.2,K.goldHi,1)
    end
    local stamina=moves.stamina
    if staminaScreen.visible and stamina then
        local since=stamina.clock-stamina.shownAt
        local alpha=stamina.value<stamina.max and 1 or math.max(0,1-(since-1.2)/.4)
        if alpha>0 then
            local denied=stamina.clock-stamina.denyAt<.45 and math.floor((stamina.clock-stamina.denyAt)*12)%2==0
            local color=(stamina.exhausted or denied) and STAMINA_OUT or STAMINA
            local cx,cy=staminaScreen.x*w,staminaScreen.y*h
            Kit.Ring(vg,cx,cy,11,4.5,K.ink,.55*alpha)
            Kit.Arc(vg,cx,cy,11,3,stamina.value/stamina.max,color,alpha)
        end
    end
    if enemyScreen.visible then
        local enemy=enemyScreen.enemy
        local bw=86*k
        local bx,by=enemyScreen.x*w-bw*.5,enemyScreen.y*h-4
        local name=enemy.config and enemy.config.name
        if name then Kit.Text(vg,name,bx+bw*.5,by-9*k,10.5*k,K.ivory,NVG_ALIGN_CENTER,.95,'sans',1.5) end
        local trail=trails[enemy] and trails[enemy].shown or enemy.hp
        Kit.SlantBar(vg,bx,by,bw,6*k,enemy.hp/enemy.maxHP,trail/enemy.maxHP,K.boss,K.bossDeep,1,3*k)
        local index,count=0,0
        for _,p in pairs(enemy.parts) do if p.maxArmor>0 then count=count+1 end end
        local gx=bx+bw*.5-(count-1)*7*k
        for _,p in pairs(enemy.parts) do if p.maxArmor>0 then
            local cx,cy=gx+index*14*k,by+15*k
            if p.broken then
                Kit.Diamond(vg,cx,cy,4.5*k,K.ink,.7)
                Kit.Diamond(vg,cx,cy,3.5*k,RED,1)
            else
                Kit.Gem(vg,cx,cy,4*k,K.goldHi,.4+.6*(p.armor/p.maxArmor))
            end
            index=index+1
        end end
    end
    local boss=CurrentBoss()
    if boss then
        if bossIntro.enemy~=boss then bossIntro.enemy,bossIntro.at=boss,now end
        local intro=Kit.EaseOut((now-bossIntro.at)/.7)
        if isTouch and w>h then
            RenderCompactBoss(vg,boss,w,s,objective,k,intro)
        else
            -- 首领条居中，宽度避开左上状态区与右上时钟；放不下时整体下移到状态区下方。
            local cx=w*.5
            local room=math.min(cx-(objective.statusRight or 0),(objective.clockLeft or w)-cx)-34*k
            local bw=math.min(520*k,room*2)
            local by=s.top+(isTouch and 50 or 44)*k
            if bw<300*k then bw=math.min(520*k,w-s.left-s.right-160*k);by=(objective.statusBottom or 0)+(isTouch and 30 or 36)*k end
            local name=boss.config and boss.config.name or boss.name or '石甲兽'
            local half=bw*.5*intro
            Kit.Band(vg,cx,by-42*k,half+60*k,62*k,.55*intro)
            Kit.Text(vg,name,cx,by-15*k,(isTouch and 15 or 18)*k,K.ivory,NVG_ALIGN_CENTER,intro,'serif',2,3*k)
            Kit.Text(vg,'RUIN GUARDIAN',cx,by-32*k,9*k,K.gold,NVG_ALIGN_CENTER,.9*intro,'latin',1,2.5*k)
            local nameHalf=Kit.TextWidth(vg,name,(isTouch and 15 or 18)*k,'serif',3*k)*.5
            Kit.Ornament(vg,cx,by-15*k,nameHalf+70*k*intro,.85*intro,K.gold,nameHalf+10*k)
            local barH=9*k
            local x0=cx-half
            local trail=(trails[boss] and trails[boss].shown or boss.hp)/boss.maxHP
            Kit.SlantBar(vg,x0,by,half*2,barH,boss.hp/boss.maxHP,trail,K.boss,K.bossDeep,intro,0)
            -- 端头菱形
            Kit.Gem(vg,x0-7*k,by+barH*.5,4.5*k,K.boss,intro)
            Kit.Gem(vg,x0+half*2+7*k,by+barH*.5,4.5*k,K.boss,intro)
            -- 25% 分段
            nvgBeginPath(vg)
            for i=1,3 do local sx=x0+half*2*i/4;nvgMoveTo(vg,sx,by+1);nvgLineTo(vg,sx,by+barH-1) end
            nvgStrokeColor(vg,Kit.Color(K.ink,.5*intro));nvgStrokeWidth(vg,1);nvgStroke(vg)
            local pr=(boss.poise or 0)/(boss.maxPoise or 100)
            Kit.SlantBar(vg,x0+half*.25,by+barH+4*k,half*1.5,3.5*k,pr,nil,K.poise,K.poiseDeep,.95*intro,0)
            local pct=string.format('%d%%',math.max(0,math.ceil(boss.hp/boss.maxHP*100)))
            Kit.Text(vg,pct,x0+half*2+18*k,by+barH*.5+1,10.5*k,K.ivory,NVG_ALIGN_LEFT,.95*intro,'latin',1.5)
            if IsColossus(boss) then RenderColossus(vg,boss,cx,by,bw,h,k,intro,isTouch) end
        end
    end
    local partNotice=moves.partNotice --[[@as {part:string,untilTime:number}|nil]]
    if partNotice and now<partNotice.untilTime then
        local t=1-(partNotice.untilTime-now)/1.2
        local a=math.min(1,(1-t)*4)
        local pop=Kit.EaseBack(math.min(1,t*5))
        if not PART_TEXT[partNotice.part] then PART_TEXT[partNotice.part]=partNotice.part..' · 破甲' end
        local text=PART_TEXT[partNotice.part]
        local cy=h*.3
        Kit.Band(vg,w*.5,cy-14*k,120*k,28*k,.55*a)
        Kit.Icon(vg,'armor_break',w*.5-Kit.TextWidth(vg,text,14*k,'serif')*.5-16*k,cy,22*k*pop,a)
        Kit.Text(vg,text,w*.5+8*k,cy,14*k*pop,K.goldHi,NVG_ALIGN_CENTER,a,'serif',2,1.5)
    elseif moves.weakUntil and now<moves.weakUntil then
        local a=math.min(1,(moves.weakUntil-now)*4)
        Kit.Text(vg,'弱点命中',w*.5,h*.3,14*k,K.goldHi,NVG_ALIGN_CENTER,a,'serif',2,2)
    end
    for _,number in ipairs(moves.numbers or EMPTY) do
        if number.screenVisible then
            local dur=number.duration or .7
            local age=dur-(number.untilTime-now)
            local t=math.max(0,math.min(1,age/dur))
            local pop=age<.12 and (1+.6*(1-age/.12)) or 1
            local big=(number.value or 0)>=50
            local size=(big and 20 or 15)*k*pop
            local a=t<.7 and 1 or (1-(t-.7)/.3)
            Kit.OutlineText(vg,number.text,number.screenX*w,number.screenY*h-age*34*k,size,
                big and K.goldHi or K.ivory,K.ink,a,'latin',math.max(1,size*.08))
        end
    end
    if data.debug then
        local lines=debugLines
        Draw.Frame(vg,s.left+16,s.top+16,math.min(500,w-s.left-s.right-32),28+#lines*16,{118,140,156},.95)
        for i,line in ipairs(lines) do Draw.Text(vg,line,s.left+28,s.top+28+(i-1)*16,12,C.gold) end
        Draw.Text(vg,feedbackDebug,s.left+28,s.top+28+#lines*16,12,C.gold)
    end
end
return H
