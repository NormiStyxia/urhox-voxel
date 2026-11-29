-- Ground form of the ridden dragon. The five panel methods are bound to this
-- scene instance. A true material id in the filter excludes that drop.
local Catalog = require('combat.MaterialCatalog')
local Hit = require('combat.Hit')
---@alias DragonCompanionMode 1|2|3|4
---@class DragonCompanion
---@field mode DragonCompanionMode
---@field position Vector3|nil
---@field pending boolean|nil
---@field GetMode fun():DragonCompanionMode
---@field SetMode fun(mode:DragonCompanionMode):boolean
---@field GetFilter fun():table<string,boolean>
---@field SetFilter fun(exclusions:table<string,boolean>):boolean
---@field Recall fun():boolean
---@field ports table<string,function>
---@field pickup boolean
---@field assist boolean
---@field excluded table<string,boolean>
---@class CompanionShot
---@field position Vector3
---@field previous Vector3
---@field vel Vector3
---@field age number
---@field delay number
---@field lane number
---@field enemy table
---@field volley { hits: integer }
---@field carry number|nil
---@field grain integer|nil
---@field flared boolean|nil
local Companion = {}
Companion.__index = Companion
-- 平时：站一会儿、看看周围、偶尔走两步，始终在诺米身边 IDLE_RADIUS 以内；
-- 诺米走远就跑过去。战斗：不主动招惹，只打诺米正在打的、或逼近诺米的敌人；
-- 选一个诺米侧后方的施法点走过去站定，站着出手，敌人贴脸才换位置。
local IDLE_RADIUS = 5.5     -- 闲逛目标点离诺米的最大距离
local CATCH_START = 6.5     -- 超过这个距离开始跑步追
local CATCH_STOP = 2.6
local WALK_SPEED = 1.8
local RUN_SPEED = 7.8
local SPRINT_SPEED = 10.5   -- 落后很多时冲刺
local TURN_RATE = 540       -- 度/秒
local THREAT_RADIUS = 7     -- 敌人逼近诺米到这个距离内就算威胁
local ASSIST_MEMORY = 6     -- 诺米打过的目标记多久（秒）
local ENGAGE_RANGE = 18     -- 离诺米超过这个距离的敌人不管
local CAST_MIN, CAST_MAX = 4.5, 10
local PANIC = 3.2           -- 敌人贴到这个距离就换位置
local COMBAT_LEASH = 9      -- 施法点离诺米的最大距离
local REPOSITION_SPEED = 6.2
-- 施法：脚下展开像素法阵（起手），法阵边缘持续涌出蝴蝶扑向目标（引导），最后法阵爆开收尾。
local CAST_WINDUP = .6
local CAST_CHANNEL = 2.2
local CAST_SPAWN = .12      -- 引导期每隔多久从法阵里飞出一只
local CAST_RELEASE = .35
local CIRCLE_R = 2.1        -- 与 ButterflyFlight 的法阵半径一致

---@param a Vector3
---@param b Vector3
---@return Vector3
local function flat(a,b)
    return Vector3(a.x-b.x,0,a.z-b.z)
end

local function active(enemy)
    return enemy and enemy.active and enemy.aggro and not enemy.dead
end

---@return Vector3
local function center(enemy)
    for _,shape in ipairs(enemy.hurtShapes or {}) do
        if shape.enabled~=false and shape.center then return shape.center end
    end
    return enemy.position+Vector3(0,1,0)
end

-- 确定性伪随机：同一实例同一序列，便于离线回归复现。
local function rand(self)
    self.seed=(self.seed*1103515245+12345)%2147483648
    return self.seed/2147483648
end

local function filterCopy(filter)
    local copy={}
    for id,excluded in pairs(filter) do
        if not Catalog.ById[id] or type(excluded)~='boolean' then return nil end
        if excluded then copy[id]=true end
    end
    return copy
end

function Companion.New(ports)
    local self=setmetatable({ports=ports,mode=4,pickup=true,assist=true,excluded={stone=true},shots={},notices={},cooldown=0,
        scan=0,noticeTime=0,following=false,wardCooldown=0,wards={},recoil=0,roam=true,seed=20261126},Companion)
    self.GetMode=function() return self.mode end
    -- Keep the legacy mode projection for callers that target a combat companion.
    self.SetBehavior=function(stay,pickup,assist)
        local mode=stay and 4 or assist and 3 or pickup and 2 or 1
        if self.mode~=mode then
            self:ClearWards()
            self:CancelAction()
        elseif self.pickup~=pickup then
            self.drop,self.scan=nil,0
        end
        self.mode,self.pickup,self.assist=mode,pickup,assist
        return true
    end
    self.SetMode=function(mode)
        if mode==4 then return self.SetBehavior(true,self.pickup,self.assist) end
        if mode~=1 and mode~=2 and mode~=3 then return false end
        return self.SetBehavior(false,mode==2,mode==3)
    end
    self.GetFilter=function() return filterCopy(self.excluded) or {} end
    self.SetFilter=function(filter)
        local checked=type(filter)=='table' and filterCopy(filter)
        if not checked then return false end
        self.excluded,self.drop,self.scan=checked,nil,0
        return true
    end
    self.Recall=function()
        if not self.position then return false end
        local p=self:FollowPoint()
        if not p then return false end
        self:CancelAction()
        self.position=p
        self.heading=self.ports.yaw()
        self.ports.pose(p,self.heading,0,false,0)
        return true
    end
    return self
end

function Companion:CancelAction()
    self.drop,self.target,self.cast=nil,nil,nil
    self.shots={}
    self.scan,self.following=0,false
    self.idle,self.spot=nil,nil
    self.ports.clearFX()
end

function Companion:FollowPoint()
    local p,yaw=self.ports.player(),math.rad(self.ports.yaw())
    for _,offset in ipairs({{-2,.5},{-2,-.5},{-1.5,0},{-.5,1.45},{-.5,-1.45},{0,0}}) do
        local dx=math.sin(yaw)*offset[1]+math.cos(yaw)*offset[2]
        local dz=math.cos(yaw)*offset[1]-math.sin(yaw)*offset[2]
        local q=self.ports.ground(p+Vector3(dx,0,dz),p)
        if q then return q end
    end
end

function Companion:FlushNotice()
    if next(self.notices) then
        local lines={}
        for _,item in ipairs(Catalog.Items) do
            if self.notices[item.id] then lines[#lines+1]=item.name..' +'..self.notices[item.id] end
        end
        self.ports.say('伙伴拾取 '..table.concat(lines,'、'))
        self.notices={}
    end
end

function Companion:Appear(p,yaw)
    self.ports.show(true)
    self.pending,self.position,self.heading=false,p,yaw
    self.ports.pose(p,yaw,0,false,0)
end

function Companion:Withdraw()
    self.pending=false
    if self.position then
        self:FlushNotice()
        self:ClearWards()
        self:CancelAction()
        self.position=nil
        self.ports.show(false)
    end
end

function Companion:ClearWards()
    self.wards={}
    if self.ports.clearWards then self.ports.clearWards() end
end

-- Called on confirmed enemy contact, after player dodge/invulnerability checks.
-- Each wearer gets WARD_CHARGES butterflies; the triggering blow spends one.
-- An empty ward lingers briefly so the last butterfly can fly out and block.
local WARD_CHARGES=3
function Companion:Protect(who,info)
    if not self.position or self.mode==4 or not self.assist or not info.dmg or info.dmg<=0 then return false end
    if self.wardCooldown<=0 then
        self.wardCooldown=18
        for _,wearer in ipairs({'player','companion'}) do
            self.wards[wearer]={charges=WARD_CHARGES,time=9,flash=0}
        end
    end
    local ward=self.wards[who]
    if not ward or ward.charges<=0 then
        if who=='companion' then self.recoil=.25; self:StopCast() end
        return false
    end
    local p=who=='player' and self.ports.player() or self.position
    local from=info.pos and flat(info.pos,p)
    if not from or from:Length()<.01 then from=((info.dir or Vector3.FORWARD) --[[@as Vector3]])*-1 end
    ward.angle=math.atan(from.x,from.z)
    ward.flash=.22
    ward.charges=ward.charges-1
    if ward.charges==0 then ward.time=math.min(ward.time,.3) end
    return true
end

local function wrap(a) return (a+180)%360-180 end
---@param v Vector3
local function yawOf(v) return math.deg(math.atan(v.x,v.z)) end

-- 身体只朝一个方向平滑转：移动时朝前进方向，站定时才转向目标。
function Companion:Turn(yaw,dt,rate)
    local d=wrap(yaw-(self.heading or 0))
    local step=(rate or TURN_RATE)*dt
    self.heading=(self.heading or 0)+math.max(-step,math.min(step,d))
    return math.abs(d)
end

function Companion:Move(goal,dt,stopDistance,speed)
    local delta=flat(goal,self.position)
    local distance=delta:Length()
    local remaining=distance-(stopDistance or 0)
    if remaining<(stopDistance and .001 or .06) then return 0 end
    local dir=delta/distance
    -- 需要大转身时先原地转过去再迈步，避免倒着走或侧着滑。
    local off=self:Turn(yawOf(dir),dt)
    local pace=off>100 and .2 or (off>45 and .6 or 1)
    local step=math.min(remaining,(speed or RUN_SPEED)*pace*dt)
    for _,angle in ipairs({0,.65,-.65}) do
        local c,s=math.cos(angle),math.sin(angle)
        local offset=Vector3(dir.x*c-dir.z*s,0,dir.z*c+dir.x*s)*step
        local q=self.ports.ground(self.position+offset,self.position)
        if q then
            self.position=q
            if angle~=0 then self:Turn(yawOf(offset),dt) end
            return step/dt
        end
    end
    return 0
end

-- 跟上诺米时的落脚点：诺米身后偏左或偏右，取离自己近的那一侧。
function Companion:CatchPoint(player)
    local yaw=math.rad(self.ports.yaw())
    local back=Vector3(-math.sin(yaw),0,-math.cos(yaw))
    local side=Vector3(math.cos(yaw),0,-math.sin(yaw))
    local s=flat(self.position,player):DotProduct(side)>=0 and 1 or -1
    for _,o in ipairs({{1.6,1.1*s},{1.6,-1.1*s},{2.2,0}}) do
        local q=self.ports.ground(player+back*o[1]+side*o[2],player)
        if q then return q end
    end
    return player
end

-- 非战斗：站着发呆、四处看看、偶尔走两步，走出范围就跑回来。
function Companion:Idle(dt,player)
    local i=self.idle
    if not i then i={mode='stand',time=.8+rand(self)*1.5}; self.idle=i end
    local dist=flat(player,self.position):Length()
    if i.mode~='catch' and dist>CATCH_START then i.mode,i.goal,i.refresh='catch',nil,0 end
    if i.mode=='catch' then
        i.refresh=i.refresh-dt
        if not i.goal or i.refresh<=0 then i.goal,i.refresh=self:CatchPoint(player),.3 end
        local speed=self:Move(i.goal,dt,nil,dist>10 and SPRINT_SPEED or RUN_SPEED)
        if speed==0 then speed=self:Move(player,dt,CATCH_STOP,RUN_SPEED) end
        if dist<CATCH_STOP+.4 or speed==0 then
            i.mode,i.time,i.look='stand',.4+rand(self)*1.2,self.ports.yaw()+(rand(self)-.5)*60
        end
        return speed
    end
    if i.mode=='stroll' then
        if flat(i.goal,player):Length()>IDLE_RADIUS+.8 then i.mode,i.time='stand',.3; return 0 end
        local speed=self:Move(i.goal,dt,nil,WALK_SPEED)
        if speed==0 then i.mode,i.time,i.look='stand',1.5+rand(self)*3.5,nil end
        return speed
    end
    i.time=i.time-dt
    if i.look then self:Turn(i.look,dt,140) end
    if i.time<=0 then
        local r=rand(self)
        if r<.45 then
            for _=1,4 do
                local a,d=rand(self)*math.pi*2,1.8+rand(self)*(IDLE_RADIUS-1.8)
                local q=self.ports.ground(player+Vector3(math.sin(a)*d,0,math.cos(a)*d),player)
                local hop=q and flat(q,self.position):Length() or 0
                if q and hop>1.4 and hop<5 then i.mode,i.goal='stroll',q;break end
            end
            i.time=.6
        elseif r<.75 then
            -- 看向诺米，或者跟诺米看同一个方向
            i.look=rand(self)<.5 and yawOf(flat(player,self.position)) or self.ports.yaw()+(rand(self)-.5)*50
            i.time=1.8+rand(self)*2.6
        else
            i.look=(self.heading or 0)+(rand(self)-.5)*150
            i.time=1.2+rand(self)*2
        end
    end
    return 0
end

local function threat(enemy)
    return active(enemy) and (enemy.state=='TELEGRAPH' or enemy.state=='ATTACK' or enemy.state=='CHASE')
end

-- 只打两类：诺米最近打过的目标；已经在追打诺米、并逼近到身边的敌人。
-- 斯缇希娅自己从不先手，所以只认 aggro 已经被拉起来的敌人。
function Companion:PickTarget(player)
    local function valid(e) return active(e) and flat(e.position,player):Length()<ENGAGE_RANGE end
    if self.ports.focus then
        local focus,since=self.ports.focus()
        if focus and since and since<=ASSIST_MEMORY and valid(focus) then return focus end
    end
    local current=self.target
    if current and valid(current) and flat(current.position,player):Length()<THREAT_RADIUS+3 then return current end
    local best,range=nil,math.huge
    for _,enemy in ipairs(self.ports.enemies()) do
        if valid(enemy) then
            local d=flat(enemy.position,player):Length()
            local mine=flat(enemy.position,self.position):Length()
            if (d<THREAT_RADIUS and threat(enemy)) or mine<PANIC+.8 then
                if d<range then best,range=enemy,d end
            end
        end
    end
    return best
end

-- 在诺米侧后方撒一圈候选点打分：射程合适、看得见目标、离自己近、尽量保持同一侧。
function Companion:FindSpot(enemy,player)
    local toEnemy=flat(enemy.position,player)
    local base=toEnemy:Length()>.01 and math.atan(toEnemy.x,toEnemy.z) or math.rad(self.ports.yaw())
    local side=self.spotSide or (rand(self)<.5 and 1 or -1)
    local aim=center(enemy)
    local best,score,bestSide
    for _,a in ipairs({125,100,150,75,45}) do
        for _,s in ipairs({side,-side}) do
            for _,r in ipairs({2.8,4.2}) do
                local ang=base+math.rad(a*s)
                local q=player+Vector3(math.sin(ang)*r,0,math.cos(ang)*r)
                local range=flat(enemy.position,q):Length()
                if range>=CAST_MIN and range<=CAST_MAX then
                    local sc=-math.abs(range-7)*.35-flat(q,self.position):Length()*.3
                        +(s==side and .8 or 0)-(a<70 and 1.2 or 0)+rand(self)*.4
                    if not score or sc>score then
                        local g=self.ports.ground(q,player)
                        if g and not self.ports.wall(g+Vector3(0,1.2,0),aim) then best,score,bestSide=g,sc,s end
                    end
                end
            end
        end
    end
    if bestSide then self.spotSide=bestSide end
    return best
end

-- 从法阵边缘放出一只：先沿切线螺旋上升，再越来越用力地拐向目标。
function Companion:SpawnFromCircle(cast,enemy)
    local i=cast.spawned
    cast.spawned=i+1
    local a=i*2.39996+cast.spin
    local radial=Vector3(math.sin(a),0,math.cos(a))
    local tangent=Vector3(radial.z,0,-radial.x)*(i%2==0 and 1 or -1)
    local p=cast.feet+radial*(CIRCLE_R*.96)+Vector3(0,.15,0)
    self.shots[#self.shots+1]={position=p,previous=p-Vector3.UP*.05,age=0,enemy=enemy,lane=i%5-2,volley=cast.volley,
        delay=0,vel=Vector3.UP*(4+i%3*.6)+tangent*2.6+radial*.8}
    if i%4==0 then self.ports.sound('bow_fire',p) end
end

function Companion:Fly(dt)
    for i=#self.shots,1,-1 do
        local shot=self.shots[i] --[[@as CompanionShot]]
        local remove=true
        if shot.delay>0 then
            shot.delay=shot.delay-dt
            if self.palm then shot.position,shot.previous=self.palm,self.palm end
            remove=not active(shot.enemy)
        elseif active(shot.enemy) and shot.age<1.8 then
            local dest=center(shot.enemy) --[[@as Vector3]]
            shot.age=shot.age+dt
            -- 先按出手方向散开，再越来越用力地拐向目标：一串弧线追踪。
            local to=dest-shot.position
            local distance=to:Length()
            local direction=distance>.001 and to/distance or Vector3.FORWARD
            local steer=math.min(1,(2+shot.age*14)*dt)
            shot.vel=shot.vel+(direction*16-shot.vel)*steer
            local nextPos=shot.position+shot.vel*dt
            local contact
            for _,shape in ipairs(shot.enemy.hurtShapes or {}) do
                if shape.enabled~=false and (shape.radius or 0)>0 then
                    local t=Hit.SegmentSphere(shot.position,nextPos,shape.center,shape.radius)
                    if t and (not contact or t<contact) then contact=t end
                end
            end
            if not contact and distance<=(shot.vel:Length()*dt) then contact=1 end
            local endPoint=contact and shot.position+(nextPos-shot.position)*contact or nextPos
            if not self.ports.wall(shot.position,endPoint) then
                if contact then
                    local result=Hit.Apply(shot.enemy,{kind='butterfly',dmg=1.2,poise=1,pos=endPoint,dir=direction})
                    if result and result.hit then
                        local volley=shot.volley
                        volley.hits=volley.hits+1
                        if volley.hits%6==1 then
                            if not result.killed and not shot.enemy.boss and shot.enemy.Stumble then shot.enemy:Stumble(.16) end
                            self.ports.sound('hit_core',endPoint)
                        end
                        self.ports.impact(endPoint,direction,volley.hits)
                    end
                else
                    shot.previous,shot.position=shot.position,nextPos
                    remove=false
                end
            elseif self.ports.impact then
                self.ports.impact(endPoint,direction,0)
            end
        end
        if remove then table.remove(self.shots,i) end
    end
end

function Companion:Combat(dt,enemy,player)
    local here=self.position
    local aim=center(enemy)
    local range=flat(enemy.position,here):Length()
    self.repath=math.max(0,(self.repath or 0)-dt)
    self.spotTimer=(self.spotTimer or 0)-dt
    self.sightCheck=(self.sightCheck or 0)-dt
    local spot=self.spot
    local need=not spot or range<PANIC or flat(spot,player):Length()>COMBAT_LEASH+1
        or (self.spotTimer<=0 and not self.cast)
    if spot and not need then
        local spotRange=flat(enemy.position,spot):Length()
        need=spotRange<CAST_MIN-1.5 or spotRange>CAST_MAX+2.5
    end
    if not need and spot and self.sightCheck<=0 then
        self.sightCheck=.4
        need=self.ports.wall(spot+Vector3(0,1.2,0),aim)
    end
    if need and self.repath==0 then
        self.repath=.6
        self.spotTimer=5+rand(self)*4
        local found=self:FindSpot(enemy,player)
        if not found and range>=CAST_MIN and range<=CAST_MAX+2 and flat(here,player):Length()<COMBAT_LEASH then found=here end
        if found and (not spot or flat(found,spot):Length()>.8) then self:StopCast() end
        self.spot=found
        spot=found
    end
    if not spot then
        -- 找不到好位置就先贴着诺米。
        self:StopCast()
        local dist=flat(player,here):Length()
        if dist>CATCH_STOP+.5 then return self:Move(self:CatchPoint(player),dt,nil,RUN_SPEED),false end
        self:Turn(yawOf(flat(enemy.position,here)),dt)
        return 0,false
    end
    if flat(spot,here):Length()>.35 then
        self:StopCast()
        local speed=self:Move(spot,dt,nil,range<PANIC and RUN_SPEED or REPOSITION_SPEED)
        if speed==0 then self.spot=nil end
        return speed,false
    end
    if self.cast then
        -- 引导中只慢慢转身跟住目标；敌人贴脸就中断，下一帧换位置。
        if range<PANIC then self:StopCast(); return 0,false end
        self:Turn(yawOf(flat(enemy.position,here)),dt,200)
        return 0,true
    end
    local off=self:Turn(yawOf(flat(enemy.position,here)),dt)
    if self.cooldown>0 or self.recoil>0 or off>25 then return 0,false end
    self.cast={t=0,spawned=0,feet=here,spin=rand(self)*math.pi*2,volley={hits=0},windup=CAST_WINDUP,channel=CAST_CHANNEL}
    print(('Companion: cast start target=%s range=%.1f'):format(tostring(enemy.id),range))
    return 0,true
end

function Companion:StopCast()
    if not self.cast then return end
    -- 打断也要冷却一下，免得刚换完位置马上又开阵。
    self.cooldown=math.max(self.cooldown,self.cast.t>=CAST_WINDUP and 2.6 or 1.2)
    self.cast=nil
end

function Companion:Update(dt,grounded,paused,engaged)
    if self.pending and grounded and not paused then
        local p=self:FollowPoint()
        if p then
            self:Appear(p,self.ports.yaw())
        end
    end
    if not self.position or paused or dt<=0 then return end
    dt=math.min(dt,.1)
    self.wardCooldown=math.max(0,self.wardCooldown-dt)
    self.recoil=math.max(0,self.recoil-dt)
    for wearer,ward in pairs(self.wards) do
        ward.time,ward.flash=ward.time-dt,math.max(0,ward.flash-dt)
        if ward.time<=0 then
            self.wards[wearer]=nil
            self.ports.shatter(wearer=='player' and self.ports.player() or self.position,ward.angle)
        end
    end
    self.noticeTime=self.noticeTime-dt
    if self.noticeTime<=0 then self:FlushNotice() end
    self.cooldown=math.max(0,self.cooldown-dt)
    self.scan=self.scan-dt
    local player=self.ports.player()
    if self.mode==4 then
        self.drop,self.target,self.cast=nil,nil,nil
        self.ports.pose(self.position,self.heading,0,false,dt)
        self.ports.wardFX(dt,self.wards,player,self.position)
        self:Fly(dt)
        self.ports.fx(dt,self.shots,nil)
        return
    end
    local enemy=self.assist and engaged and self:PickTarget(player) or nil
    if enemy~=self.target then self:StopCast(); self.spot=nil end
    self.target=enemy
    local speed,casting=0,false
    if enemy then
        self.drop,self.idle=nil,nil
        speed,casting=self:Combat(dt,enemy,player)
    else
        self.spot=nil
        self:StopCast()
        local goal
        if self.pickup and not engaged and grounded then
            if self.scan<=0 then
                self.drop=self.ports.drop(player,self.excluded)
                self.scan=.18
            end
            local drop=self.drop
            if drop and ((drop.position-player) --[[@as Vector3]]):Length()<=6 then
                if (drop.position-self.position):Length()<=1 then
                    if self.ports.claim(drop.id,self.position,player,self.excluded) then
                        if not next(self.notices) then self.noticeTime=.8 end
                        self.notices[drop.itemId]=(self.notices[drop.itemId] or 0)+drop.count
                    end
                    self.drop=nil
                else goal=drop.position end
            end
        else self.drop=nil end
        if goal then
            self.idle=nil
            speed=self:Move(goal,dt,nil,RUN_SPEED)
        else
            speed=self:Idle(dt,player)
        end
    end
    self.ports.pose(self.position,self.heading,speed,casting,dt)
    self.ports.wardFX(dt,self.wards,player,self.position)
    local palm=self.ports.hand()
    self.palm=palm
    local cast=self.cast
    if cast and casting and enemy then
        cast.t=cast.t+dt
        cast.palm,cast.yaw=palm,self.heading
        if cast.t>=CAST_WINDUP and cast.t<CAST_WINDUP+CAST_CHANNEL then
            local due=math.floor((cast.t-CAST_WINDUP)/CAST_SPAWN)+1
            while cast.spawned<due do self:SpawnFromCircle(cast,enemy) end
        end
        if cast.t>=CAST_WINDUP+CAST_CHANNEL+CAST_RELEASE then
            -- 交给特效做收尾爆开；逻辑上这一轮结束。
            cast.done=true
            self.cast,self.cooldown=nil,2.4+rand(self)*.8
        end
    elseif cast then
        self:StopCast()
        cast.broken=true
    end
    self:Fly(dt)
    self.ports.fx(dt,self.shots,cast)
end

return Companion
