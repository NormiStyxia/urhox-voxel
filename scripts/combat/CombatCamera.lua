-- Additive action camera, evaluated once per real-time PostUpdate. The ordinary
-- camera owns framing/collision; these offsets never feed its follow accumulator.
local Data=require('combat.AnimClips')
local A={}; A.__index=A
local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
local function ease(t) t=clamp(t,0,1);return t*t*(3-2*t) end
local function pulse(t,rise,fall)
    if t<0 or t>=rise+fall then return 0 end
    return t<rise and ease(t/rise) or 1-ease((t-rise)/fall)
end
-- Boss offsets are additive world-space metres; distance adds camera pullback,
-- roll is degrees, flash/blur are [0,1]. bossFov alone is an absolute FOV.
---@type table<string, {duration:number, trauma:number, vertical:boolean?, push:number?, flash:number?, blur:number?}>
local BOSS_CUES={
    break_seal={duration=1.2,trauma=.65,flash=.25,blur=.2},
    rumble={duration=.9,trauma=.35,vertical=true},
    stomp={duration=.55,trauma=.8,vertical=true},
    slam={duration=.75,trauma=1,vertical=true,flash=.15,blur=.2},
    charge_hit={duration=.3,trauma=.85,push=-.65,flash=.3,blur=.45},
    roar={duration=2,trauma=.5,blur=.25},
    slow={duration=.65,trauma=.1,blur=.4},
    parry={duration=.55,trauma=.55,push=.35,flash=.65,blur=.3},
}
local function clearBossOutput(out)
    out.bossOffset,out.bossDistance,out.bossFov=Vector3.ZERO,0,nil
    out.bossRoll,out.flash,out.blur=0,0,0
end
local function clearBoss(self)
    self.bossCue,self.bossCueAt=nil,nil
    self.trauma,self.bossBlend=0.0,0.0
    clearBossOutput(self.output)
end
function A.New()
    local self=setmetatable({time=0,bow=0,bowRelease=0,trauma=0.0,bossBlend=0.0,
        output={focus=Vector3.ZERO,distance=0,fov=0,look=1,cross=0,impact=Vector3.ZERO}},A)
    clearBossOutput(self.output)
    return self
end
-- Bind the live enemy; nil detaches it and immediately clears boss effects.
function A:SetBoss(boss)
    if boss~=nil and self.boss==boss then return end
    clearBoss(self)
    self.boss=boss
end
-- Accept short names and the matching colossus_* audio event names.
function A:BossCue(name)
    if type(name)~='string' then return false end
    name=name:gsub('^colossus_','')
    if not BOSS_CUES[name] then return false end
    self.bossCue,self.bossCueAt=name,self.time
    self.trauma=BOSS_CUES[name].trauma
    return true
end
local function updateBoss(self,dt,out,enabled,shakeEnabled,impactEnabled)
    if self.boss and self.boss.dead then self.boss=nil;clearBoss(self);return end
    local framing=enabled and self.boss and self.boss.aggro and 1 or 0
    self.bossBlend=self.bossBlend+(framing-self.bossBlend)*math.min(1,dt*5)
    local cue=self.bossCue and BOSS_CUES[self.bossCue]
    local age=cue and self.time-self.bossCueAt or 0
    if cue and age>=cue.duration then self.bossCue,self.bossCueAt=nil,nil;cue=nil end
    self.trauma=cue and cue.trauma*clamp(1-age/cue.duration,0,1) or 0
    if not enabled then return end
    out.bossOffset=Vector3(0,.6*self.bossBlend,0)
    out.bossDistance=2*self.bossBlend
    if not cue or impactEnabled==false then return end
    local fade=clamp(1-age/cue.duration,0,1)^2
    out.flash=(cue.flash or 0)*clamp(1-age/.16,0,1)^2
    out.blur=(cue.blur or 0)*fade
    out.bossDistance=out.bossDistance+(cue.push or 0)*pulse(age,.035,cue.duration-.035)
    if self.bossCue=='roar' then
        -- Absolute degrees at t=0/.5/1.2/2: 55 -> 47 -> 64 -> 55.
        if age<.5 then out.bossFov=55-8*ease(age/.5)
        elseif age<1.2 then out.bossFov=47+17*ease((age-.5)/.7)
        else out.bossFov=64-9*ease((age-1.2)/.8) end
    end
    if shakeEnabled~=false then
        local amplitude=self.trauma*self.trauma
        local y=math.sin(age*79)*.18*amplitude
        if cue.vertical then
            -- Stomp/slam shake is locked to Y; no lateral shake or roll.
            out.bossOffset=out.bossOffset+Vector3(0,y,0)
        else
            out.bossOffset=out.bossOffset+Vector3(math.sin(age*67)*.1*amplitude,y,math.sin(age*53)*.06*amplitude)
            out.bossRoll=math.sin(age*47)*1.4*amplitude
        end
    end
end
function A:Land() self.landAt,self.landFresh=self.time,true end
function A:Full() self.fullAt=self.time end
function A:Cancel()
    self.landAt,self.fullAt=nil,nil
    self.landFresh=false;self.sprint=0
    self.boss=nil;clearBoss(self)
    self.bow,self.bowRelease,self.bowReleasedAt,self.bowDrawing=0,0,nil,false
    local out=self.output
    out.focus,out.impact,out.distance,out.fov,out.look,out.cross=Vector3.ZERO,Vector3.ZERO,0,0,1,0
end
function A:Update(dt,moves,enabled,shakeEnabled,impactEnabled)
    dt=math.max(0,dt)
    self.time=self.time+dt
    if self.landFresh then self.landAt,self.landFresh=self.time,false end
    local out=self.output
    out.focus,out.distance,out.fov,out.cross,out.impact=Vector3.ZERO,0,0,0,Vector3.ZERO
    clearBossOutput(out)
    updateBoss(self,dt,out,enabled,shakeEnabled,impactEnabled)
    local drawing=moves.clip=='bow_draw' or moves.clip=='bow_hold'
    if drawing then
        self.bow=clamp(moves.charge or 0,0,1)^2
        self.bowRelease=self.bow
        self.bowReleasedAt=nil
    else
        self.bowReleasedAt=self.bowReleasedAt or self.time-dt
        self.bow=self.bowRelease*(1-ease((self.time-self.bowReleasedAt)/.12))
    end
    self.bowDrawing=drawing
    out.cross=math.sqrt(self.bow)
    out.look=enabled and math.tan(math.rad((55-8.25*self.bow)/2))/math.tan(math.rad(55/2)) or 1
    local sprint=enabled and impactEnabled~=false and not drawing and self.bow<=0 and (moves.sprintWeight or 0) or 0
    local oldSprint=self.sprint or 0
    self.sprint=sprint>oldSprint and math.min(sprint,oldSprint+dt/.22) or math.max(sprint,oldSprint-dt/.18)
    if not enabled then self.sprint=0;return out end
    -- Single source: 55*(1-.15*u^2), full 46.75 degrees.
    out.fov=-8.25*self.bow
    local id=moves.clip
    if impactEnabled~=false and id and (id:find('sword_light_',1,true) or id=='sword_heavy_release') then
        local clip=Data.Clips[id]
        local t=moves.whooshTime or 0 -- existing action clock, frozen by hitstop
        local start=clip.phases.active[1]
        if t<start and t>=start-.06 then
            out.distance=out.distance+.08*math.sin(math.pi*(t-start+.06)/.06)
        end
        if id=='sword_heavy_release' and t>=start then
            out.fov=math.max(out.fov,2*pulse(t-start,.02,.12))
        end
    end
    if self.bow<=0 and impactEnabled~=false and self.sprint>0 then
        out.distance=math.max(out.distance,.20*self.sprint)
        out.fov=math.max(out.fov,1.5*self.sprint)
    end
    if self.landAt and shakeEnabled~=false and impactEnabled~=false then
        out.impact=Vector3(0,-.03*(1-ease((self.time-self.landAt)/.12)),0)
    end
    return out
end
A.Pulse=pulse
return A
