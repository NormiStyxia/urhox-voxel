-- Combat actor (not models.ColossusBeast). All hazard simulation lives here.
-- Update(dt, playerPos[, realDt]): omit realDt when dt is unscaled; otherwise dt
-- is already world-scaled. QTE uses realDt, never the slowed simulation clock.
-- Presentation: ColossusVisual.New(scene, world, config), :Update(actor).
-- HUD/audio: combat.BossCue(name, actor); actor.hint, actor.qte, actor.hazards.
local Base = require('combat.enemies.EnemyBase')
local S = Base.State
local min, max, sqrt, abs = math.min, math.max, math.sqrt, math.abs

---@class ColossusBeast: EnemyBase
---@field dormant boolean
---@field awakening number
---@field awakeningStage string
---@field awakeDone boolean
---@field roaring boolean
---@field roarTime number
---@field hint string
---@field hazards table[]
---@field hazardSerial integer
---@field bodyShapes EnemyHurtShape[]
---@field court Vector3
---@field courtRadius number
---@field qte table
---@field brokenObstacles table[]
---@field playerSlow number
---@field spearPending boolean
---@field spearCooldown number
---@field destroyed boolean
---@field cooldown number
---@field hitSerial integer
---@field cueName string
---@field spinTick number
---@field spearHazard table?
---@field blockObstacle table?
---@field slamLanded boolean
local Beast = setmetatable({}, { __index = Base })
Beast.__index = Beast

local stomp = { name='stomp', telegraph=1.1, duration=.28, recover=1.3,
    range=34, warning='ring', damage=20, poise=20, jumpable=true }
local charge = { name='charge', telegraph=.8, duration=1.4, recover=1.35,
    range=20, warning='line', damage=25, poise=24, travel=20 }
local slam = { name='slam', telegraph=1.35, duration=.55, recover=1.5,
    range=34, warning='ring', damage=20, poise=22, jumpable=true }
local needles = { name='needles', telegraph=.95, duration=.45, recover=1.15,
    range=28, warning='fan', damage=12, poise=8 }
local spin = { name='spin', telegraph=1.15, duration=3.2, recover=1.5,
    range=7.5, warning='ring', damage=16, poise=14 }
local spear = { name='spear', telegraph=.8, duration=2.6, recover=1.8,
    range=34, warning='line', damage=40, poise=35 }

Beast.Config = {
    kind='colossus_beast', name='圣像石甲巨兽', enemy='beast', boss=true,
    hp=900, radius=4, height=10, speed=2.4, aggro=0, leash=36,
    sculpt={}, voxelSize=.2, attackDistance=9, defaultPart='torso',
    attacks={stomp, charge, slam, needles, spin, spear},
    parts={
        {id='torso', x=0,y=3.4,z=-.3,radius=3.3,material='stone'},
        {id='foreleg_l', x=-3.2,y=1.2,z=3.1,radius=1.25,armor=40,material='armor'},
        {id='foreleg_r', x=3.2,y=1.2,z=3.1,radius=1.25,armor=40,material='armor'},
        {id='core', x=0,y=4.6,z=3.2,radius=.85,weak=true,weakMultiplier=2,material='core'},
        -- DORMANT_Y(1) + SEAT_Y(4) + Statue.CRYSTAL(0,4.3,.9).
        {id='seal', x=0,y=9.3,z=.9,radius=1.15,weak=true,material='core'},
    },
}

---@param p Vector3
---@return Vector3
local function copy(p) return Vector3(p.x,p.y,p.z) end
---@param a Vector3
---@param b Vector3
local function distanceXZ(a,b) return sqrt((a.x-b.x)^2+(a.z-b.z)^2) end
---@param a Vector3
---@param b Vector3
---@return Vector3
local function direction(a,b)
    local x,y,z=b.x-a.x,b.y-a.y,b.z-a.z
    local n=max(.0001,sqrt(x*x+y*y+z*z))
    return Vector3(x/n,y/n,z/n)
end
-- Swept sphere versus the player's vertical capsule; no endpoint tunnelling.
---@param a Vector3
---@param b Vector3
---@param p Vector3
local function hitsCapsule(a,b,p,r)
    local dx,dy,dz=b.x-a.x,b.y-a.y,b.z-a.z
    local n=dx*dx+dz*dz
    local u=n>.00001 and max(0,min(1,((p.x-a.x)*dx+(p.z-a.z)*dz)/n)) or 0
    local x,y,z=a.x+dx*u,a.y+dy*u,a.z+dz*u
    local cy=max(p.y+.25,min(p.y+1.5,y))
    return (x-p.x)^2+(z-p.z)^2+(y-cy)^2<=(r+.32)^2
end

---@return ColossusBeast
function Beast.New(scene,world,terrain,combat,position,id)
    -- Do not construct EnemyVisual's legacy sculpt or a giant physics body.
    local self=setmetatable(Base.Create(nil,nil,terrain,combat,Beast.Config,position,id),Beast)
    self.scene,self.world=scene,world
    self.bodyShapes=self.hurtShapes
    self.hurtShapes={}
    self.footprint={{x=0,z=0}}
    self.court=copy(position)
    self.courtRadius=11
    self.hazards,self.brokenObstacles={},{}
    self.hazardSerial,self.hitSerial=0,0
    self.destroyed=false
    self.sealUnlocked=not self.combat.CanBreakSeal or self.combat.CanBreakSeal()==true
    self:_ResetState()
    if scene then
        self.visual=require('combat.enemies.ColossusVisual').New(scene,world,self.config)
        self.node=self.visual.root
        self.metrics=self.visual.metrics or self.metrics
    end
    self:Present(0)
    print('[ColossusBeast] dormant id='..tostring(self.id))
    return self
end

function Beast:_ResetState()
    self.dormant,self.awakeDone,self.roaring=true,false,false
    self.awakening,self.roarTime=0,0
    self.awakeningStage='T0'
    self.hint='用碎时击中圣像封印，唤醒石甲巨兽'
    self.qte={active=false,progress=0.0,window=false,success=false,
        elapsed=0.0,duration=2.6,windowStart=.60,windowEnd=.80,attempted=false}
    self.spearPending,self.spearCooldown=false,0
    self.cooldown,self.playerSlow,self.spinTick=.8,1,0
    self.attackIndex,self.attackTravel,self.attackHit=0,0,false
    self.attack=stomp
    self.lastTarget=nil
    self.warning.visible=false
end

function Beast:Cue(name,hint)
    if hint then self.hint=hint end
    self.cueName=name
    self.cue.sequence=self.cue.sequence+1
    self.cue.name,self.cue.phase,self.cue.attack=name,name,self.attack.name
    self.cue.position,self.cue.pos=self.position,self.position
    self.cue.duration=self.state==S.TELEGRAPH and self.attack.telegraph or 0
    if self.combat.BossCue then self.combat.BossCue(name,self) end
    if self.onEvent then self.onEvent(name,self.cue) end
    if self.visual and self.visual.OnCue then self.visual:OnCue(name,self) end
end

function Beast:Wake()
    if not self.sealUnlocked or self.destroyed or not self.active or self.dead or not self.dormant then return false end
    self.dormant,self.aggro=false,true
    self.awakening,self.awakeningStage=0,'T0'
    self:SetState(S.ALERT)
    self:Cue('T0','封印破碎——巨兽正在苏醒')
    if self.visual and self.visual.Wake then self.visual:Wake(self) end
    if self.combat.OnEnemyAggro then self.combat.OnEnemyAggro(self.id) end
    print('[ColossusBeast] wake id='..tostring(self.id))
    return true
end

function Beast:GetWorldTimeScale()
    return self.active and not self.dead and self.qte.active and .2 or 1
end

function Beast:SetState(state)
    if self.dead and state~=S.DEAD then return false end
    self:ReleaseAttackToken()
    self.state,self.stateTime=state,0
    self.warning.visible=state==S.TELEGRAPH
    self.warning.progress,self.warning.step=0,0
    self.warning.kind,self.warning.radius=self.attack.warning,self.attack.range
    self.directionLocked=false
    return true
end

function Beast:PartEnabled(spec)
    if not self.active or self.dead then return false end
    if self.dormant then return self.sealUnlocked and spec.id=='seal' end
    if not self.awakeDone or self.roaring or self.qte.active or self.spearPending then return false end
    if spec.id=='seal' then return false end
    if spec.id=='core' then return self.down or (self.attack==spin and self.state==S.ATTACK) end
    return true
end

function Beast:SyncShapes()
    if not self.bodyShapes then return end
    local out={}
    for _,h in ipairs(self.bodyShapes) do
        local p=self.parts[h.id].spec
        local y=p.y+(self.down and h.id~='seal' and -min(1.4,p.y*.4) or 0)
        h.center=Vector3(self.position.x+p.x*self.fz+p.z*self.fx,
            self.position.y+y+self.poseY,self.position.z-p.x*self.fx+p.z*self.fz)
        h.enabled=self:PartEnabled(p)
        h.radius=h.enabled and p.radius or 0
        h.weak=h.enabled and (p.weak or false)
        h.material=self.parts[h.id].broken and 'stone' or p.material
        if h.enabled then out[#out+1]=h end
    end
    if self.active and not self.dead and not self.dormant then
        for _,h in ipairs(self.hazards) do
            if h.active and not h.reflected and (h.kind=='needle' or h.kind=='rock') then
                h.shape.center,h.shape.radius=copy(h.position),h.radius
                h.shape.enabled=true
                out[#out+1]=h.shape
            end
        end
    end
    self.hurtShapes=out
end

function Beast:GetHurtShapes() self:SyncShapes(); return self.hurtShapes end

-- Bounded court movement with an analytical segment/circle sweep. A large actor
-- never calls Base.SafeHeight's thousands of footprint probes per substep.
function Beast:SafeHeight(x,z)
    if (x-self.court.x)^2+(z-self.court.z)^2>self.courtRadius^2+.001 then return nil end
    local t=self.terrain
    if t and t.GroundHeight then
        local y=t.GroundHeight(x,z)
        if y==nil or y==t.VOID_Y or abs(y-self.court.y)>.75 then return nil end
        return y
    end
    return self.court.y
end

function Beast:Move(dx,dz)
    self.moveBlocked,self.blockReason,self.blockObstacle=false,'',nil
    local a=dx*dx+dz*dz
    if a<.0000001 then return true end
    local x,z=self.position.x,self.position.z
    local limit,reason,obstacle=1,'',nil
    local ox,oz=x-self.court.x,z-self.court.z
    local b=ox*dx+oz*dz
    local c=ox*ox+oz*oz-self.courtRadius^2
    if (ox+dx)^2+(oz+dz)^2>self.courtRadius^2 then
        limit=max(0,min(1,(-b+sqrt(max(0,b*b-a*c)))/a))
        reason='edge'
    end
    for _,p in ipairs(self.obstacles) do
        if not p.broken and (not p.y or p.y+(p.height or 10)>self.position.y+.2) then
            local px,pz=x-p.x,z-p.z
            local r=self.radius+(p.radius or 0)
            local dot=px*dx+pz*dz
            local outside=px*px+pz*pz-r*r
            local disc=dot*dot-a*outside
            local hit
            if outside<=0 then
                if dot<0 then hit=0 end -- can escape an initial overlap
            elseif dot<0 and disc>=0 then hit=(-dot-sqrt(disc))/a end
            if hit and hit>=0 and hit<=limit then limit,reason,obstacle=hit,'pillar',p end
        end
    end
    local fraction=reason~='' and max(0,limit-.02/sqrt(a)) or 1
    local nx,nz=x+dx*fraction,z+dz*fraction
    local y=self:SafeHeight(nx,nz)
    if y==nil then
        self.moveBlocked,self.blockReason=true,'ground'
        return false
    end
    self.position=Vector3(nx,y,nz)
    if reason~='' then
        self.moveBlocked,self.blockReason,self.blockObstacle=true,reason,obstacle
        return false
    end
    return true
end

-- Spawner owns these volumes; retain them so a reset can restore the arena.
function Beast:BreakObstacle(p)
    if not p or p.broken then return end
    p.broken=true
    self.brokenObstacles[#self.brokenObstacles+1]=p
    if p.volume then
        local node=p.volume:GetNode()
        if node then node:SetDeepEnabled(false) end
    end
    self:Cue('pillar_break','石柱崩塌，巨兽失衡！攻击暴露部位')
end

function Beast:RestoreObstacles()
    for _,p in ipairs(self.brokenObstacles) do
        p.broken=false
        if p.volume then
            local node=p.volume:GetNode()
            if node then node:SetDeepEnabled(true) end
        end
    end
    self.brokenObstacles={}
end

function Beast:Knockback(_,_) end -- boss position is exclusively owned by Move
function Beast:TickKnock(_) return false end

function Beast:Stagger(seconds,down)
    if self.dead or self.dormant or not self.awakeDone or self.roaring or self.qte.active or self.spearPending then return false end
    self.down,self.stumble=down~=false,false
    self.staggerDuration=max(seconds,self.state==S.STAGGER and self.staggerDuration-self.stateTime or 0)
    self.poise=0
    self:SetState(S.STAGGER)
    self:Cue('kneel','巨兽跪倒，趁机攻击核心')
    return true
end

function Beast:OnBreak(part)
    if part=='foreleg_l' or part=='foreleg_r' then
        self:Stagger(5,true)
        self:Cue('armor_break','前足石甲破裂，巨兽跪倒 5 秒')
    end
end

function Beast:BeginRoar()
    if self.dead or self.phase~=1 or self.roaring then return end
    self:ClearExtras()
    self.roaring,self.roarTime,self.down=true,0,false
    self:SetState(S.ALERT)
    self:Cue('roar','巨兽怒吼：晶刺与旋身攻击即将到来')
end

function Beast:BeginSpear()
    if self.dead or self.qte.active or self.spearPending then return end
    self:ClearExtras()
    self.down=false
    self.attack=spear
    self.qte={active=false,progress=0.0,window=false,success=false,
        elapsed=0.0,duration=2.6,windowStart=.60,windowEnd=.80,attempted=false}
    self:SetState(S.ATTACK)
    local target=self.lastTarget or self.position
    local origin=Vector3(self.position.x,self.position.y+8,self.position.z)
    local h=self:NewHazard('spear',origin,Vector3(target.x,target.y+.8,target.z),8)
    h.radius,h.qteControlled,h.damage=.55,false,40
    h.approaching,h.speed,h.chargeTime=true,18,spear.telegraph
    self.spearHazard,self.spearPending=h,true
    self:Cue('spear_charge','晶矛正在凝聚——接近时准备回溯')
end

-- Approach at normal world speed. Clamp the crossing step to exactly 3m so
-- even a long frame cannot fly through the real-time parry window.
function Beast:UpdateSpearApproach(h,dt,target)
    if target then h.target=Vector3(target.x,target.y+.8,target.z) end
    local flightDt=min(dt,max(0,h.age-h.chargeTime))
    if flightDt>0 then
        local dx,dy,dz=h.target.x-h.position.x,h.target.y-h.position.y,h.target.z-h.position.z
        local distance=sqrt(dx*dx+dy*dy+dz*dz)
        local travel=min(max(0,distance-3),h.speed*flightDt)
        h.direction=direction(h.position,h.target)
        h.position=Vector3(h.position.x+h.direction.x*travel,
            h.position.y+h.direction.y*travel,h.position.z+h.direction.z*travel)
        if distance-travel<=3.0001 then
            h.origin=copy(h.position)
            h.approaching,h.qteControlled=false,true
            h.age,h.duration=0,self.qte.duration
            self.spearPending=false
            self.qte.active=true
            self:Cue('spear','晶矛逼近——等待金色窗口，按回溯弹反')
            return
        end
    end
    if h.age>=h.duration then
        h.active,self.spearPending=false,false
        self.spearCooldown=6
        self:SetState(S.RECOVER)
        self:Cue('spear_miss','晶矛失去目标，等待下一次机会')
    end
end

-- Clamp at each mandatory transition; a large hit cannot skip roar or the QTE.
function Beast:DamageHP(damage,finisher)
    if self.dead then return false end
    local nextHP=max(0,self.hp-max(0,damage))
    if finisher then self.hp=0
    elseif self.phase==1 and nextHP<=self.maxHP*.5 then
        self.hp=self.maxHP*.5
        self:BeginRoar()
    elseif nextHP<=self.maxHP*.1 then
        self.hp=self.maxHP*.1
        if self.spearCooldown<=0 then self:BeginSpear() end
    else self.hp=nextHP end
    if self.hp<=0 then self:Die(); return true end
    return false
end

function Beast:Die()
    if self.dead then return end
    self.dead,self.defeated,self.aggro=true,true,false
    self.down,self.roaring=false,false
    self.state,self.stateTime,self.deathTime=S.DEAD,0,0
    self.deathRealTime,self.deathFinished=0,false
    self:ClearExtras()
    self:ReleaseAttackToken()
    self:Cue('defeated','晶矛贯穿核心，石甲巨兽倒下了')
    if self.combat.OnEnemyDead then self.combat.OnEnemyDead(self) end
    print('[ColossusBeast] defeated id='..tostring(self.id))
end

-- Keep Base's deferred hit-event handshake while optional visual effects remain
-- optional. In particular, never rewrite a sword hit as an arrow to break armor.
function Beast:ConsumeHitPresentation()
    local fx,r=self.impact,self.reaction
    self.presentedHits=self.presentedHits+1
    self.hitStop=max(self.hitStop,fx.stop or (fx.broke and .1 or .04))
    r.part,r.age,r.recoilAge,r.flashAge=fx.part,0,0,0
    r.peak,r.flash=fx.weak and 1 or .85,.08
    if self.visual and self.visual.StartHit then
        self.visual:StartHit(fx.part,fx.broke or fx.tier=='heavy')
    end
    if self.particles then self.particles:Emit(self,fx) end
    if self.visual then self.visual:Update(self) end
end

function Beast:ApplyHit(info)
    local result=self:ClearHitResult()
    if self.destroyed or self.dead or not self.active then return result end
    local partId=info.part or self.config.defaultPart
    if self.dormant then
        if not self.sealUnlocked or partId~='seal' or info.kind~='time_shatter' then return result end
        if self.combat.CanBreakSeal and info.sealTarget~=self then return result end
        self:PrepareImpact(info,self.parts.seal)
        if not self:Wake() then return result end
        result.hit,result.part,result.material,result.weak=true,'seal','core',true
        self:StageHitPresentation(info,result)
        return result
    end
    if type(partId)=='string' and partId:sub(1,6)=='stone_' then
        return self:HitHazard(info,partId,result)
    end
    if not self.awakeDone or self.roaring or self.qte.active or (self.spearPending and not info.finisher) then return result end
    local part=self.parts[partId]
    if not part or (not info.finisher and not self:PartEnabled(part.spec)) then return result end
    local damage=max(0,info.dmg or 0)
    if damage<=0 then return result end
    self:PrepareImpact(info,part)
    local arrow=info.kind=='arrow' or info.kind=='crystal' or info.weapon=='bow'
    local weak=arrow and partId=='core'
    local armored=part.maxArmor>0 and not part.broken
    local scaled=damage*(armored and .3 or 1)*(weak and 2 or 1)*(self.down and 1.5 or 1)
    result.hit,result.part,result.material,result.weak=true,partId,armored and 'armor' or part.spec.material,weak
    self.impact.weak,self.impact.material=weak,result.material
    if armored and (info.kind=='sword' or info.kind=='melee' or arrow) then
        part.armor=max(0,part.armor-damage*max(0,info.armorBreak or 1))
        if part.armor==0 then
            part.broken=true
            result.broke,result.partBroken=true,partId
            self:OnBreak(partId)
            result.staggered=true
        end
    end
    if weak and self.attack==spin and self.state==S.ATTACK then
        result.staggered=self:Stagger(3,true)
        self:Cue('core_break','箭矢命中旋身核心，巨兽失衡')
    end
    result.killed=self:DamageHP(scaled,info.finisher==true)
    self:SyncShapes()
    self:StageHitPresentation(info,result)
    return result
end

function Beast:NewHazard(kind,origin,target,duration)
    self.hazardSerial=self.hazardSerial+1
    local id='stone_'..tostring(self.id)..'_'..tostring(self.hazardSerial)
    local h={id=id,kind=kind,position=copy(origin),origin=copy(origin),target=copy(target),
        direction=direction(origin,target),radius=.5,age=0.0,duration=duration,
        active=true,landed=false,reflected=false,hits=0,damage=12,
        flight=.85,landAge=0.0,slowRadius=0,arc=2.0,hitPlayer=false,hitCompanion=false}
    h.shape={id=id,center=copy(origin),radius=.5,enabled=true,weak=false,material='stone'}
    self.hazards[#self.hazards+1]=h
    return h
end

function Beast:SpawnWave(origin,damage,radius,jumpable)
    local h=self:NewHazard('wave',origin,origin,radius/14)
    h.radius,h.maxRadius,h.speed=0,radius,14
    h.damage,h.jumpable=damage,jumpable~=false
    return h
end

function Beast:SpawnVolley(kind,target,count)
    for i=1,count do
        local angle=(i-1)*math.pi*2/count
        local spread=kind=='needle' and 1.55 or 2.3
        local x,z=target.x+math.cos(angle)*spread,target.z+math.sin(angle)*spread
        local t=self.terrain
        local y=t and t.GroundHeight and t.GroundHeight(x,z) or self.court.y
        if y==nil or (t and y==t.VOID_Y) then y=self.court.y end
        local origin=Vector3(self.position.x+self.fz*(i-(count+1)/2)*.8,
            self.position.y+5.8,self.position.z-self.fx*(i-(count+1)/2)*.8)
        local h=self:NewHazard(kind,origin,Vector3(x,y+(kind=='needle' and .65 or .8),z),10)
        h.flight=.65+i*.10
        h.radius=kind=='needle' and .42 or .85
        h.arc=kind=='needle' and .7 or 3
        h.damage=kind=='needle' and 12 or 18
        h.slowRadius=kind=='needle' and 2 or 0
        h.shape.material=kind=='needle' and 'core' or 'stone'
    end
end

function Beast:HitPlayerFrom(h,position,damage)
    if h.hitPlayer then return false end
    h.hitPlayer=true
    local target=self.lastTarget or position
    if self.combat.DamagePlayer then
        self.combat.DamagePlayer({dmg=damage,poise=12,kind='enemy',source=self.id,
            jumpOnly=h.jumpable==true,pos=copy(position),dir=direction(position,target)})
    end
    return true
end

function Beast:HitCompanionFrom(h,position,damage,target)
    if h.hitCompanion then return end
    h.hitCompanion=true
    if self.combat.DamageCompanion then
        self.combat.DamageCompanion({dmg=damage,poise=12,pos=copy(position),dir=direction(position,target)})
    end
end

function Beast:GetPlayerSlowFactor(position)
    if not self.active or self.dead or self.dormant then return 1 end
    local target=position or self.lastTarget
    if not target then return 1 end
    for _,h in ipairs(self.hazards) do
        if h.active and h.landed and not h.reflected and h.kind=='needle'
            and abs(target.y-(h.position.y-.65))<1.1 and distanceXZ(target,h.position)<=2 then return .5 end
    end
    return 1
end

-- Existing scene/controller slow-field integration (same port as TimeWraith).
function Beast:GetPlayerTimeScale(feet) return self:GetPlayerSlowFactor(feet) end

function Beast:ReflectHazard(h)
    if not h.active or h.reflected then return false end
    h.reflected,h.landed,h.qteControlled=true,false,false
    h.origin=copy(h.position)
    h.target=Vector3(self.position.x,self.position.y+3.3,self.position.z)
    h.direction=direction(h.origin,h.target)
    h.age,h.duration,h.flight,h.arc=0,.65,.65,2.5
    h.shape.enabled=false
    self:Cue(h.kind=='rock' and 'rock_rewind' or 'needle_reflect','回溯反击，碎片正飞向巨兽')
    return true
end

function Beast:HitHazard(info,id,result)
    for _,h in ipairs(self.hazards) do
        if h.id==id and h.active and not h.reflected and (h.kind=='needle' or h.kind=='rock') then
            if info.swingId~=nil and h.lastSwingId==info.swingId then return result end
            if info.kind~='sword' and info.kind~='melee' and info.kind~='time_shatter' then return result end
            h.lastSwingId=info.swingId
            local part={spec={id=h.id,radius=h.radius,material=h.shape.material}}
            self:PrepareImpact(info,part)
            result.hit,result.part,result.material=true,h.id,h.shape.material
            if info.kind=='time_shatter' then
                self:ReflectHazard(h)
                result.broke=true
            else
                h.hits=h.hits+1
                if h.hits>=2 then
                    h.active,h.shape.enabled=false,false
                    result.broke,result.partBroken=true,h.id
                    if h.kind=='rock' then
                        self:SpawnWave(h.position,14,2.8,false)
                        self:Cue('rock_break','碎岩爆裂，小心爆炸冲击')
                    else self:Cue('needle_break','晶刺击碎，减速区域消散') end
                end
            end
            self:SyncShapes()
            self:StageHitPresentation(info,result)
            return result
        end
    end
    return result
end

function Beast:TryRewind(origin)
    if self.destroyed or not self.active or self.dead or self.dormant then return false end
    local q=self.qte
    if q.active then
        if q.attempted then return false end
        q.attempted=true
        if q.window then
            q.active,q.window,q.success=false,false,true
            self.spearPending=true
            if self.spearHazard then self:ReflectHazard(self.spearHazard) end
            self:Cue('spear_parry','完美回溯！晶矛反贯核心')
            return true
        end
        self:Cue('spear_early','回溯过早，晶矛弹反失败')
        return false
    end
    local p=origin or self.lastTarget
    if p and p.pos then p=p.pos end
    if not p then return false end
    local closest,nearest=nil,8
    for _,h in ipairs(self.hazards) do
        if h.active and not h.reflected and (h.kind=='rock' or h.kind=='needle') then
            local d=distanceXZ(p,h.position)
            if d<=nearest then closest,nearest=h,d end
        end
    end
    return closest~=nil and self:ReflectHazard(closest) or false
end

function Beast:UpdateQTE(realDt)
    local q=self.qte
    if not q.active then return end
    local wasWindow=q.window
    q.elapsed=q.elapsed+realDt
    q.progress=min(1,q.elapsed/q.duration)
    q.window=not q.attempted and q.progress>=q.windowStart and q.progress<=q.windowEnd
    if q.window and not wasWindow then self:Cue('spear_window','金色窗口：现在按回溯！') end
    local h=self.spearHazard
    if h and h.active then
        local u=min(.92,q.progress)
        h.position=Vector3(h.origin.x+(h.target.x-h.origin.x)*u,
            h.origin.y+(h.target.y-h.origin.y)*u,h.origin.z+(h.target.z-h.origin.z)*u)
        h.age=q.elapsed
    end
    if q.progress>=1 then
        q.active,q.window=false,false
        if h then
            local target=self.lastTarget
            if target and hitsCapsule(h.position,h.target,target,h.radius) then self:HitPlayerFrom(h,h.target,40) end
            h.active=false
        end
        self.spearCooldown=6
        self:Cue('spear_miss','弹反失败，避开晶矛，等待下一次机会')
        self:SetState(S.RECOVER)
    end
end

function Beast:UpdateHazards(dt,target)
    local companion=self.combat.CompanionPos and self.combat.CompanionPos()
    local count=#self.hazards
    for i=1,count do
        local h=self.hazards[i]
        if h and h.active and not h.qteControlled then
            local previous=copy(h.position)
            h.age=h.age+dt
            if h.kind=='wave' then
                local oldRadius=h.radius
                h.radius=min(h.maxRadius,h.age*h.speed)
                local function touched(p)
                    local d=distanceXZ(h.position,p)
                    local floorY=h.position.y
                    return d+.34>=oldRadius and d-.34<=h.radius
                        and p.y+1.6>=floorY-.5 and (not h.jumpable or p.y<=floorY+.8)
                end
                if target and touched(target) then self:HitPlayerFrom(h,h.position,h.damage) end
                if companion and touched(companion) then self:HitCompanionFrom(h,h.position,h.damage,companion) end
            elseif h.reflected then
                local u=min(1,h.age/h.flight)
                h.position=Vector3(h.origin.x+(h.target.x-h.origin.x)*u,
                    h.origin.y+(h.target.y-h.origin.y)*u+math.sin(u*math.pi)*h.arc,
                    h.origin.z+(h.target.z-h.origin.z)*u)
                if u>=1 then
                    h.active=false
                    if h.kind=='spear' then
                        self.spearPending=false
                        self:DamageHP(self.hp,true)
                    elseif not self.roaring and not self.qte.active and not self.spearPending then
                        self:DamageHP(h.kind=='rock' and 55 or 28,false)
                        self:Cue('rewind_impact','回溯碎片命中巨兽')
                    end
                end
            elseif h.kind=='spear' and h.approaching then
                self:UpdateSpearApproach(h,dt,target)
            elseif not h.landed then
                local u=min(1,h.age/h.flight)
                h.position=Vector3(h.origin.x+(h.target.x-h.origin.x)*u,
                    h.origin.y+(h.target.y-h.origin.y)*u+math.sin(u*math.pi)*h.arc,
                    h.origin.z+(h.target.z-h.origin.z)*u)
                if target and hitsCapsule(previous,h.position,target,h.radius) then self:HitPlayerFrom(h,h.position,h.damage) end
                if companion and hitsCapsule(previous,h.position,companion,h.radius) then self:HitCompanionFrom(h,h.position,h.damage,companion) end
                if u>=1 then
                    h.landed,h.landAge=true,0
                    h.direction=Vector3(0,1,0)
                end
            else h.landAge=h.landAge+dt end
            if h.age>=h.duration then h.active=false end
        end
        if self.dead then break end
    end
    for i=#self.hazards,1,-1 do
        if not self.hazards[i].active then table.remove(self.hazards,i) end
    end
    self.playerSlow=self:GetPlayerSlowFactor(target)
    -- A controller can also query GetPlayerSlowFactor directly each frame.
    if self.combat.BossSlow then self.combat.BossSlow(self.playerSlow,self) end
end

local hints={
    stomp='震地将至——跳跃躲过向外扩散的冲击波',
    charge='冲锋蓄力——引导巨兽撞向石柱，再横向闪避',
    slam='巨兽抬身——准备跳过震波，碎岩可砍碎或回溯',
    needles='四枚晶刺来袭——两刀击碎，或用时碎反弹',
    spin='巨兽旋身——远离身体，用弓瞄准暴露核心',
}

function Beast:SelectAttack()
    local sequence=self.phase==1 and {stomp,charge,slam} or {needles,spin,slam,charge,stomp}
    self.attackIndex=self.attackIndex%#sequence+1
    self.attack=sequence[self.attackIndex]
end

function Beast:StartAttack()
    if self.dormant or not self.awakeDone or self.roaring or self.qte.active or self.dead then return false end
    self:SelectAttack()
    self.attackHit,self.attackTravel,self.spinTick=false,0,0
    self.companionHit=false
    self:SetState(S.TELEGRAPH)
    self:Cue(self.attack.name,hints[self.attack.name])
    return true
end

function Beast:BeginAttack()
    self:SetState(S.ATTACK)
    self:Cue(self.attack.name..'_active')
    if self.attack==stomp then self:SpawnWave(copy(self.position),20,34,true)
    elseif self.attack==needles then self:SpawnVolley('needle',self.lastTarget or self.position,4)
    elseif self.attack==slam then self.slamLanded=false end
end

function Beast:AttackStep(dt,target,_)
    if self.attack==charge then
        local step=min(20-self.attackTravel,20/charge.duration*dt)
        local previous=copy(self.position)
        local clear=self:Move(self.fx*step,self.fz*step)
        self.attackTravel=self.attackTravel+distanceXZ(previous,self.position)
        local a=Vector3(previous.x,previous.y+1.2,previous.z)
        local b=Vector3(self.position.x,self.position.y+1.2,self.position.z)
        if not self.attackHit and hitsCapsule(a,b,target,self.radius) then
            self.attackHit=true
            self:HitPlayerFrom({hitPlayer=false},self.position,25)
        end
        if not clear then
            self:BreakObstacle(self.blockObstacle)
            self:Stagger(4,true)
            self:Cue('charge_crash','冲撞失衡！巨兽倒地 4 秒')
        end
    elseif self.attack==slam and not self.slamLanded and self.stateTime>=.20 then
        self.slamLanded=true
        self:SpawnWave(copy(self.position),20,34,true)
        self:SpawnVolley('rock',target,2)
        self:Cue('slam_impact','震波扩散，跳跃躲避；碎岩可回溯反砸')
    elseif self.attack==spin then
        self.spinTick=self.spinTick+dt
        local angle=math.rad(220*dt)
        local fx,fz=self.fx,self.fz
        self.fx,self.fz=fx*math.cos(angle)+fz*math.sin(angle),fz*math.cos(angle)-fx*math.sin(angle)
        self.yaw=math.deg(math.atan(self.fx,self.fz))
        if self.spinTick>=.65 then
            self.spinTick=self.spinTick-.65
            -- Three short-lived rocks fan outward with each rotation pulse.
            -- Rock kind + slowRadius=0 never creates a needle slow field.
            for i=1,3 do
                local a=math.rad(self.yaw)+(i-1)*math.pi*2/3
                local dx,dz=math.sin(a),math.cos(a)
                local origin=Vector3(self.position.x+dx*4,self.position.y+1.8,self.position.z+dz*4)
                local destination=Vector3(self.position.x+dx*20,self.position.y+.65,self.position.z+dz*20)
                local h=self:NewHazard('rock',origin,destination,1.25)
                h.radius,h.damage,h.flight,h.arc=.5,12,1.2,.5
                h.slowRadius,h.spinDebris=0,true
            end
            if distanceXZ(self.position,target)<=spin.range+.32 and abs(target.y-self.position.y)<5 then
                self:HitPlayerFrom({hitPlayer=false},self.position,16)
            end
        end
    end
end

function Beast:FinishAttack()
    self:SetState(S.RECOVER)
    self:Cue(self.attack.name..'_recover','攻击间隙：靠近前足破甲，或瞄准核心')
end
function Beast:AfterRecover()
    self.cooldown=self.phase==2 and .55 or .8
    self:SetState(S.CHASE)
end

function Beast:UpdatePose()
    self.poseY,self.posePitch,self.poseRoll=0,0,0
    if self.down then
        local t=min(1,self.stateTime/.3,min(1,(self.staggerDuration-self.stateTime)/.5))
        self.poseY,self.posePitch=-.6*max(0,t),9*max(0,t)
    elseif self.attack==slam and self.state==S.TELEGRAPH then
        self.posePitch=-13*min(1,self.stateTime/slam.telegraph)
    elseif self.roaring then self.posePitch=-5*math.sin(self.roarTime/1.5*math.pi) end
end

function Beast:Present(realDt)
    self:UpdatePose()
    self:SyncShapes()
    if self.visual then
        if self.visual.TickFlash then self.visual:TickFlash(realDt) end
        self.visual:Update(self)
        if self.visual.removed then self.node=nil end
    end
end

function Beast:Update(dt,playerPos,realDt)
    if self.destroyed then return end
    local real=max(0,realDt or dt)
    local scaled=realDt~=nil and max(0,dt) or real*self:GetWorldTimeScale()
    local held=min(scaled,self.hitStop)
    self.hitStop=max(0,self.hitStop-held)
    local step=min(.25,max(0,scaled-held))
    self.realDt,self.poseDt=real,step
    self.age,self.poseAge=self.age+real,self.poseAge+step
    self.reaction.flashAge=self.reaction.flashAge+real
    self.reaction.recoilAge=self.reaction.recoilAge+step
    self.reaction.age=self.reaction.recoilAge
    if self.particles then self.particles:UpdateOwner(self,real) end
    if not self.active then return end
    if self.dead then
        self.deathTime,self.deathRealTime=self.deathTime+step,self.deathRealTime+real
        if not self.deathFinished and self.deathRealTime>=2 then
            self.deathFinished=true
            self:Cue('victory','圣像的封印已经解除')
        end
        self:Present(real)
        return
    end
    self.lastTarget=playerPos or (self.combat.PlayerPos and self.combat.PlayerPos()) or self.lastTarget
    if self.dormant then self:Present(real); return end
    if not self.awakeDone then
        self.awakening=min(3.5,self.awakening+step)
        if self.awakening>=.35 and self.awakeningStage=='T0' then
            self.awakeningStage='rumble'; self:Cue('rumble','石台震动，远离巨兽前足')
        end
        if self.awakening>=1.2 and self.awakeningStage=='rumble' then
            self.awakeningStage='rise'; self:Cue('rise','巨兽起身——战斗开始')
        end
        if self.awakening>=3.5 then
            self.awakeDone=true
            self:SetState(S.CHASE)
            self:Cue('awake','攻击前足破甲；震地冲击波可以跳过')
        end
        self:Present(real)
        return
    end
    local target=self.lastTarget
    if target and distanceXZ(target,self.court)>self.config.leash then self:Reset(); return end
    self.aggroClock=self.aggroClock+step
    if self.aggroClock>=1 then
        self.aggroClock=0
        if self.combat.OnEnemyAggro then self.combat.OnEnemyAggro(self.id) end
    end
    if self.roaring then
        self.roarTime=self.roarTime+step
        if self.roarTime>=1.5 then
            self.roaring,self.phase,self.phasePulse=false,2,1
            self.attackIndex=0
            self:SetState(S.CHASE)
            self:Cue('phase2','第二阶段：晶刺、旋身核心与终结晶矛')
        end
        self:Present(real)
        return
    end
    self.phasePulse=max(0,self.phasePulse-step)
    self.spearCooldown=max(0,self.spearCooldown-step)
    self:UpdateQTE(real)
    self:UpdateHazards(step,target)
    if self.dead or self.qte.active or self.spearPending or self.roaring then self:Present(real); return end
    if self.phase==2 and self.hp<=self.maxHP*.1 and self.spearCooldown<=0 then
        self:BeginSpear(); self:Present(real); return
    end
    self.stateTime=self.stateTime+step
    if self.state==S.STAGGER then
        if self.stateTime>=self.staggerDuration then
            self.down=false
            self:SetState(S.RECOVER)
        end
    elseif self.state==S.RECOVER then
        if self.stateTime>=self.attack.recover then self:AfterRecover() end
    elseif target and self.state==S.TELEGRAPH then
        if not self.directionLocked then
            self:Face(target)
            self.aimPoint=copy(target)
            if self.stateTime>=self.attack.telegraph-.18 then self.directionLocked=true end
        end
        self.warning.progress=min(1,self.stateTime/self.attack.telegraph)
        self.warning.step=min(6,1+math.floor(self.warning.progress*6))
        if self.stateTime>=self.attack.telegraph then self:BeginAttack() end
    elseif target and self.state==S.ATTACK then
        self:AttackStep(step,target,false)
        if self.state==S.ATTACK and self.stateTime>=self.attack.duration then self:FinishAttack() end
    elseif target then
        local d=self:Face(target)
        self.cooldown=max(0,self.cooldown-step)
        if self.cooldown<=0 then self:StartAttack()
        elseif d>8 then self:Move(self.fx*self.config.speed*step,self.fz*self.config.speed*step) end
    end
    self:Present(real)
end

function Beast:ClearExtras()
    for _,h in ipairs(self.hazards or {}) do
        h.active=false
        if h.shape then h.shape.enabled=false end
    end
    self.hazards={}
    self.spearHazard=nil
    self.spearPending=false
    if self.qte then self.qte.active,self.qte.window=false,false end
    self.playerSlow=1
    self.warning.visible=false
    if self.combat.BossSlow then self.combat.BossSlow(1,self) end
    if self.visual and self.visual.ClearHazards then self.visual:ClearHazards() end
end

function Beast:SetActive(active)
    if self.destroyed then return end
    self.active=active==true
    if not active then
        self:ClearExtras()
        self:ReleaseAttackToken()
        self.presentationPending=false
        self.hitStop=0
        if self.particles then self.particles:ClearOwner(self) end
        if self.visual and self.visual.ClearFlash then self.visual:ClearFlash() end
        if not self.dead then self.down=false; self:SetState(S.CHASE) end
    end
    if self.node then self.node:SetDeepEnabled(self.active) end
    self:SyncShapes()
end

function Beast:Reset(force)
    if self.destroyed or (self.defeated and not force) then return false end
    self:ClearExtras()
    self:RestoreObstacles()
    self:ReleaseAttackToken()
    self.hp,self.maxHp,self.poise,self.phase=self.maxHP,self.maxHP,0,1
    self.dead,self.defeated,self.aggro,self.down=false,false,false,false
    self.state,self.stateTime,self.deathTime=S.IDLE,0,0
    self.deathRealTime,self.deathFinished,self.phasePulse=0,false,0
    self.position=copy(self.home)
    self.fx,self.fz,self.yaw=0,1,0
    self.hitStop,self.poseY,self.posePitch,self.poseRoll=0,0,0,0
    self.presentationPending,self.knock.active=false,false
    self.reaction.age,self.reaction.recoilAge,self.reaction.flashAge=1,1,1
    for _,part in pairs(self.parts) do part.armor,part.broken=part.maxArmor,false end
    if self.particles then self.particles:ClearOwner(self) end
    self:_ResetState()
    if self.visual and self.visual.removed and self.scene then
        self.visual:Destroy()
        self.visual=require('combat.enemies.ColossusVisual').New(self.scene,self.world,self.config)
        self.node=self.visual.root
        self.metrics=self.visual.metrics or self.metrics
    end
    if self.visual and self.visual.ClearFlash then self.visual:ClearFlash() end
    if self.visual and self.visual.Reset then self.visual:Reset(self) end
    self:Present(0)
    if self.node then self.node:SetDeepEnabled(self.active) end
    self:Cue('reset',self.hint)
    return true
end

function Beast:Destroy()
    if self.destroyed then return end
    self:RestoreObstacles()
    Base.Destroy(self)
    self.destroyed,self.active=true,false
    self.hurtShapes={}
end

return Beast
