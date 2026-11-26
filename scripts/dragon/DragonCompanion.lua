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
local Companion = {}
Companion.__index = Companion
local FOLLOW_START = 4.5
local FOLLOW_STOP = 2.5
local MOVE_SPEED = 7.8
local ROAM_SPEED = 3.4      -- 闲逛是小跑，不是赶路
local STRAFE_SPEED = 5.6    -- 战斗绕圈
local ROAM_MIN, ROAM_MAX = 1.8, 3.8   -- 闲逛目标离诺米的距离，始终小于起追距离
local RING_NEAR, RING_FAR, RING_MID = 5, 10, 7
local LEASH = 13            -- 战斗中离诺米超过这个距离先回防

local function flat(a,b)
    return Vector3(a.x-b.x,0,a.z-b.z)
end

local function active(enemy)
    return enemy and enemy.active and enemy.aggro and not enemy.dead
end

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
    self.GetFilter=function() return filterCopy(self.excluded) end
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
    self.drop,self.target,self.charge=nil,nil,nil
    self.shots={}
    self.scan,self.following=0,false
    self.roamState,self.strafe=nil,nil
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
-- Each wearer has two independent charges; the triggering blow spends one.
function Companion:Protect(who,info)
    if not self.position or self.mode~=3 or not info.dmg or info.dmg<=0 then return false end
    if self.wardCooldown<=0 then
        self.wardCooldown=18
        for _,wearer in ipairs({'player','companion'}) do
            self.wards[wearer]={charges=2,time=9,flash=0}
        end
    end
    local ward=self.wards[who]
    if not ward then
        if who=='companion' then self.recoil=.25; self.charge,self.target=nil,nil end
        return false
    end
    local p=who=='player' and self.ports.player() or self.position
    local from=info.pos and flat(info.pos,p)
    if not from or from:Length()<.01 then from=(info.dir or Vector3.FORWARD)*-1 end
    ward.angle=math.atan(from.x,from.z)
    ward.flash=.22
    ward.charges=ward.charges-1
    if ward.charges==0 then self.wards[who]=nil; self.ports.shatter(p,ward.angle) end
    return true
end

function Companion:Move(goal,dt,stopDistance,speed)
    local delta=flat(goal,self.position)
    local distance=delta:Length()
    local remaining=distance-(stopDistance or 0)
    if remaining<(stopDistance and .001 or .06) then return 0 end
    local step=math.min(remaining,(speed or MOVE_SPEED)*dt)
    local dir=delta/distance
    for _,angle in ipairs({0,.65,-.65}) do
        local c,s=math.cos(angle),math.sin(angle)
        local offset=Vector3(dir.x*c-dir.z*s,0,dir.z*c+dir.x*s)*step
        local q=self.ports.ground(self.position+offset,self.position)
        if q then
            self.position=q
            self.heading=math.deg(math.atan(offset.x,offset.z))
            return step/dt
        end
    end
    return 0
end

-- 闲逛：在诺米身边走走停停。目标是围着诺米的环形点，走到后停一会儿再换下一个；
-- 目标不可站立、或诺米走远时放弃当前目标，交给跟随接管。
function Companion:Roam(dt,player)
    local r=self.roamState
    if not r then r={wait=.3+rand(self)}; self.roamState=r end
    if r.goal and flat(r.goal,player):Length()>FOLLOW_START-.3 then r.goal=nil end
    if r.wait>0 then r.wait=r.wait-dt; return 0 end
    if not r.goal then
        for _=1,4 do
            local a,d=rand(self)*math.pi*2,ROAM_MIN+rand(self)*(ROAM_MAX-ROAM_MIN)
            local q=self.ports.ground(player+Vector3(math.sin(a)*d,0,math.cos(a)*d),player)
            if q and flat(q,self.position):Length()>1.2 then r.goal=q;break end
        end
        if not r.goal then r.wait=.5;return 0 end
    end
    local speed=self:Move(r.goal,dt,nil,ROAM_SPEED)
    if speed==0 then
        -- 到了就歇一歇；没到却走不动，说明被挡住，换个目标。
        r.wait=flat(r.goal,self.position):Length()<.2 and .8+rand(self)*1.8 or .4
        r.goal=nil
    end
    return speed
end

-- 战斗走位：在敌人外圈 5–10 米的环带里绕圈，隔一阵换方向；被挡住立刻反向。
function Companion:StrafePoint(enemy,away,dist,dt)
    local s=self.strafe
    if not s then s={dir=rand(self)<.5 and 1 or -1,time=1.6+rand(self)*1.8}; self.strafe=s end
    s.time=s.time-dt
    if s.time<=0 then
        s.dir=rand(self)<.35 and -s.dir or s.dir
        s.time=1.6+rand(self)*1.8
    end
    local u=away/dist
    local a=s.dir*.55
    local c,sn=math.cos(a),math.sin(a)
    return enemy.position+Vector3(u.x*c-u.z*sn,0,u.z*c+u.x*sn)*RING_MID
end

function Companion:Enemy()
    local p=self.ports.player()
    local best,range=nil,24
    for _,enemy in ipairs(self.ports.enemies()) do
        if active(enemy) then
            local d=(enemy.position-p):Length()
            if d<range then best,range=enemy,d end
        end
    end
    return best
end

function Companion:Fly(dt)
    for i=#self.shots,1,-1 do
        local shot=self.shots[i]
        local remove=true
        if active(shot.enemy) and shot.age<1.5 then
            local dest=center(shot.enemy)
            shot.age=shot.age+dt
            local to=dest-shot.position
            local distance=to:Length()
            local step=dt*15
            local direction=distance>.001 and to/distance or Vector3.FORWARD
            local nextPos=dest
            if distance>step then
                local sweep=math.cos(shot.age*8)*math.min(1,distance/2)*step*.34*shot.lane
                nextPos=shot.position+direction*step+Vector3(direction.z,.18,-direction.x)*sweep
            end
            local contact
            for _,shape in ipairs(shot.enemy.hurtShapes or {}) do
                if shape.enabled~=false and (shape.radius or 0)>0 then
                    local t=Hit.SegmentSphere(shot.position,nextPos,shape.center,shape.radius)
                    if t and (not contact or t<contact) then contact=t end
                end
            end
            if not contact and distance<=step then contact=1 end
            local endPoint=contact and shot.position+(nextPos-shot.position)*contact or nextPos
            if not self.ports.wall(shot.position,endPoint) then
                if contact then
                    local result=Hit.Apply(shot.enemy,{kind='butterfly',dmg=4,poise=1,pos=endPoint,dir=direction})
                    if result and result.hit then
                        if not result.killed and not shot.enemy.boss and shot.enemy.Stumble then shot.enemy:Stumble(.16) end
                        if not shot.volley.impact then
                            shot.volley.impact=true
                            self.ports.sound('hit_core',endPoint)
                            self.ports.impact(endPoint)
                        end
                    end
                else
                    shot.wakeTime=shot.wakeTime-dt
                    if shot.wakeTime<=0 then
                        shot.wake[#shot.wake+1]=shot.position
                        if #shot.wake>5 then table.remove(shot.wake,1) end
                        shot.wakeTime=.035
                    end
                    shot.previous,shot.position=shot.position,nextPos
                    remove=false
                end
            end
        end
        if remove then table.remove(self.shots,i) end
    end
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
        self.drop,self.target,self.charge=nil,nil,nil
        self.ports.pose(self.position,self.heading,0,false,dt)
        self.ports.wardFX(dt,self.wards,player,self.position)
        self:Fly(dt)
        return
    end
    local enemy=self.mode==3 and engaged and self:Enemy() or nil
    local goal,casting,goalSpeed,strafing
    if engaged then self.drop=nil end
    if enemy then
        local away=flat(self.position,enemy.position)
        local dist=away:Length()
        if dist<.01 then away=flat(player,enemy.position); dist=away:Length() end
        if dist<RING_NEAR or dist>RING_FAR then
            goal=enemy.position+(dist>.01 and away/dist or Vector3.FORWARD)*RING_MID
        elseif self.cooldown==0 and self.recoil==0 and not self.ports.wall(self.position+Vector3(0,1.2,0),center(enemy)) then
            if self.target~=enemy then self.charge=0 end
            self.target=enemy
            self.charge=(self.charge or 0)+dt
            casting=true
        elseif self.roam and flat(player,self.position):Length()>LEASH then
            goal,goalSpeed=player,MOVE_SPEED   -- 绕得离诺米太远，先回防
        elseif self.roam then
            goal,goalSpeed,strafing=self:StrafePoint(enemy,away,dist,dt),STRAFE_SPEED,true
        end
    elseif self.pickup and not engaged and grounded then
        if self.scan<=0 then
            self.drop=self.ports.drop(player,self.excluded)
            self.scan=.18
        end
        local drop=self.drop
        if drop and (drop.position-player):Length()<=6 then
            if (drop.position-self.position):Length()<=1 then
                if self.ports.claim(drop.id,self.position,player,self.excluded) then
                    if not next(self.notices) then self.noticeTime=.8 end
                    self.notices[drop.itemId]=(self.notices[drop.itemId] or 0)+drop.count
                end
                self.drop=nil
            else goal=drop.position end
        end
    else self.drop=nil end

    if not casting then self.charge,self.target=nil,nil end
    local stopDistance
    if goal or enemy then
        self.following=false
    else
        -- Hysteresis lets the companion catch up in one stretch and then wait.
        local distance=flat(player,self.position):Length()
        self.following=distance>(self.following and FOLLOW_STOP+.001 or FOLLOW_START)
        if self.following then goal,stopDistance=player,FOLLOW_STOP end
    end
    local speed=0
    if goal then
        self.roamState=nil
        speed=self:Move(goal,dt,stopDistance,goalSpeed)
        if strafing and speed==0 then self.strafe.time=0;self.strafe.dir=-self.strafe.dir end
    else
        if not enemy then self.strafe=nil end
        if self.roam and not enemy then speed=self:Roam(dt,player) end
    end
    if enemy then
        local face=flat(enemy.position,self.position)
        self.heading=math.deg(math.atan(face.x,face.z))
    end
    self.ports.pose(self.position,self.heading,speed,casting==true,dt)
    self.ports.wardFX(dt,self.wards,player,self.position)
    local palm=casting and self.ports.hand() or nil
    if casting and self.charge>=.48 then
        self.ports.sound('bow_fire',palm)
        local volley={}
        for lane=-1,1 do
            self.shots[#self.shots+1]={position=palm,previous=palm,age=0,enemy=enemy,lane=lane,volley=volley,
                wake={},wakeTime=0}
        end
        self.charge,self.target,self.cooldown=nil,nil,3.5
    end
    self:Fly(dt)
    self.ports.fx(dt,self.shots,palm,self.charge,self.heading)
end

return Companion
