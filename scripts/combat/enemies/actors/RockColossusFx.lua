-- 岩甲巨兽的粒子：全部走 CascadeParticle（Effects/Rock/*.effect），一次性特效用对象池。
-- 石屑 / 尘是不受光的面片，所以每次生成时按主光亮度给一个 Light 倍率，夜里不会发亮。
-- 没有场景、没有粒子系统或资源缺失时 Acquire 返回 nil，调用方退回旧的 EnemyParticles。
---@class RockColossusFx
---@field scene Scene
---@field effects table<string, CascadeParticleSystem>
---@field sun Light|nil
---@field push Vector3
local Fx={}
Fx.__index=Fx
local NAMES={'FaultWarn','FaultErupt','FaultCrumble','GroundPuff','StoneHit','SweepWake'}
---@type table<string, Color>
local SPARK
---@type Quaternion
local UP

---@return RockColossusFx|nil
function Fx.Acquire(scene)
    if not scene or not CascadeParticle or not CASCADE_POOL_AUTO_RELEASE then return nil end
    local self=setmetatable({scene=scene,effects={},push=Vector3(0,1,0)},Fx)
    SPARK=SPARK or {armor=Color(1,.62,.25,1),core=Color(.35,.95,.90,1),stone=Color(1,.70,.38,1)}
    UP=UP or Quaternion()
    for _,name in ipairs(NAMES) do
        local path='Effects/Rock/'..name..'.effect'
        local effect=cache:GetResource('CascadeParticleSystem',path) --[[@as CascadeParticleSystem|nil]]
        if not effect then print('RockColossusFx: missing '..path..', pooled chips kept');return nil end
        self.effects[name]=effect
    end
    local node=scene.GetChild and scene:GetChild('Directional Light',true)
    self.sun=node and node:GetComponent('Light') --[[@as Light]] or nil
    return self
end

-- 1 = 白天直射，夜里约 0.4。
---@return number
function Fx:Light()
    local b=self.sun and self.sun.brightness or 2.2
    return math.max(.4,math.min(1,.4+.6*b/2.2))
end

---@return CascadeParticleSystemInstance|nil
function Fx:Spawn(name,x,y,z,rotation,floor)
    local inst=CascadeParticle.SpawnEmitterAtLocation(self.scene,self.effects[name],Vector3(x,y,z),rotation or UP,
        Vector3.ONE,true,CASCADE_POOL_AUTO_RELEASE,false)
    if not inst then return nil end
    inst:SetFloatParameter('Light',self:Light())
    inst:SetFloatParameter('Floor',floor or -1000)
    return inst
end

function Fx:Erupt(x,y,z,rotation)
    local inst=self:Spawn('FaultErupt',x,y,z,rotation,y-.05)
    if inst then inst:Activate() end
end
function Fx:Crumble(x,y,z,rotation)
    local inst=self:Spawn('FaultCrumble',x,y,z,rotation,y-.05)
    if inst then inst:Activate() end
end
function Fx:Puff(x,y,z,power)
    local inst=self:Spawn('GroundPuff',x,y+.03,z,nil,y-.05)
    if not inst then return end
    inst:SetFloatParameter('Power',power or 1)
    inst:Activate()
end

-- info 是 EnemyBase 的命中快照（pos / normal / impactDir / material / tier / weapon ...）。
function Fx:Hit(info)
    local p=info.pos
    local inst=self:Spawn('StoneHit',p.x,p.y,p.z,nil,(info.floor or p.y-4))
    if not inst then return end
    local heavy=info.tier=='heavy' or info.tier=='third'
    local ranged=info.weapon=='bow' or info.weapon=='crystal' or info.weapon=='arrow'
    local power=info.kind=='death' and 2.6 or (info.broke and 2.2 or (info.tier=='heavy' and 1.9 or (heavy and 1.5 or 1)))
    if ranged and info.kind~='death' then power=power*.7 end
    local material=info.kind~='death' and SPARK[info.material] and info.material or 'stone'
    local sparks=material=='core' and 1.5 or (material=='armor' and 1.1 or (heavy and .5 or .25))
    if info.kind=='death' then sparks=0 end
    local n,d=info.normal,info.impactDir or info.dir
    -- 石屑顺着被打的那一面崩出去，再带一点挥砍方向
    self.push.x,self.push.y,self.push.z=n.x*1.5+d.x*1.1,n.y*1.5+d.y*1.1+.7,n.z*1.5+d.z*1.1
    inst:SetFloatParameter('Power',power)
    inst:SetFloatParameter('Sparks',sparks)
    inst:SetFloatParameter('Flash',(material~='stone' or info.tier=='heavy') and 1 or 0)
    inst:SetVectorParameter('Push',self.push)
    inst:SetColorParameter('Spark',SPARK[material])
    inst:Activate()
end

-- 常驻的循环特效（预警碎砂、横扫尾迹）：挂在节点下，由调用方 Activate / Deactivate。
---@return CascadeParticleSystemInstance|nil
function Fx:Loop(name,parent)
    local inst=CascadeParticle.SpawnEmitterAttached(self.effects[name],parent,Vector3.ZERO,UP,Vector3.ONE,
        false,CASCADE_POOL_NONE,false)
    if inst then inst:SetFloatParameter('Light',self:Light()) end
    return inst
end

-- EnemyBase 只认 self.particles 这一个出口。有粒子系统时，岩甲的受击 / 落地 / 死亡碎屑
-- 改由这里出面片粒子，不再出池里的方块；池的其它用途（统计、清理、共享）原样转发。
---@class RockColossusParticles
---@field pool EnemyParticles
---@field fx RockColossusFx
local Port={}
Port.__index=function(t,k)
    local v=Port[k]
    if v~=nil then return v end
    return rawget(t,'pool')[k]
end
---@return RockColossusParticles
function Fx.Port(pool,fx) return setmetatable({pool=pool,fx=fx},Port) end
function Port:Emit(owner,info)
    if type(info)~='table' or not info.pos or not info.dir then return 0 end
    if info.kind=='dust' then self.fx:Puff(info.pos.x,info.pos.y,info.pos.z,1.3)
    elseif info.kind~='phase' then
        info.floor=owner.position.y-.05
        self.fx:Hit(info)
    end
    return 0
end
function Port:UpdateOwner(owner,dt) return self.pool:UpdateOwner(owner,dt) end
function Port:ClearOwner(owner) return self.pool:ClearOwner(owner) end
function Port:CountOwner(owner) return self.pool:CountOwner(owner) end
function Port:Release(owner) return self.pool:Release(owner) end
function Port:GetStats() return self.pool:GetStats() end
function Port:SetLimit(limit) return self.pool:SetLimit(limit) end

return Fx
