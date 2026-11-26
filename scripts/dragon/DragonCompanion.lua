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

local function filterCopy(filter)
    local copy={}
    for id,excluded in pairs(filter) do
        if not Catalog.ById[id] or type(excluded)~='boolean' then return nil end
        if excluded then copy[id]=true end
    end
    return copy
end

function Companion.New(ports)
    local self=setmetatable({ports=ports,mode=4,excluded={},shots={},notices={},cooldown=0,
        scan=0,noticeTime=0,following=false,wardCooldown=0,wards={},recoil=0},Companion)
    self.GetMode=function() return self.mode end
    self.SetMode=function(mode)
        if mode~=1 and mode~=2 and mode~=3 and mode~=4 then return false end
        if self.mode~=mode then
            self:ClearWards()
            self.mode=mode
            self:CancelAction()
        end
        return true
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
        self.ports.say('龙娘拾取 '..table.concat(lines,'、'))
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

function Companion:Move(goal,dt,stopDistance)
    local delta=flat(goal,self.position)
    local distance=delta:Length()
    local remaining=distance-(stopDistance or 0)
    if remaining<(stopDistance and .001 or .06) then return 0 end
    local step=math.min(remaining,MOVE_SPEED*dt)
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
    local goal,casting
    if enemy then
        local away=flat(self.position,enemy.position)
        local dist=away:Length()
        if dist<5 or dist>10 then
            if dist<.01 then away=flat(player,enemy.position); dist=away:Length() end
            goal=enemy.position+(dist>.01 and away/dist or Vector3.FORWARD)*7
        elseif self.cooldown==0 and self.recoil==0 and not self.ports.wall(self.position+Vector3(0,1.2,0),center(enemy)) then
            if self.target~=enemy then self.charge=0 end
            self.target=enemy
            self.charge=(self.charge or 0)+dt
            casting=true
        end
    elseif self.mode==2 and not engaged and grounded then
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
    local speed=goal and self:Move(goal,dt,stopDistance) or 0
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
