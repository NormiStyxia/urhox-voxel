-- ====================================================================
-- TimeSpells.lua — 诺米的时间系法术（数据驱动，留好魔法构筑的扩展口）
--
-- 法术定义表 SPELLS：每个法术 = { id, name, key, color, cooldown, range, cast = function(ctx, aim) }
--   ctx  = 施法上下文（world、puzzles、fx、施法者位置 / 朝向）
--   aim  = 瞄准结果 { hit, pos, normal, volume, object(时之物件或 nil), dir }
-- 以后做「魔法构筑」：给法术加 modifiers（范围 / 强度 / 连锁 / 持续），或把多个法术串成组合，
-- 只需要往表里加条目 / 在 Cast 里套一层 modifier 处理，不用改 TimeObject。
--
-- 三个基础法术：
--   碎时 Shatter（法器左键）：按住扩大范围，松开施放；Q 瞬发最大范围。
--        普通可破坏体素（封门乱石等）→ 引擎弹坑 + 崩落碎块。
--   冻结 Freeze（E）：范围 3.5m 内正在运动的时之碎块定格 10 秒，可当平台踩。
--   回溯 Rewind（R）：被瞄准的时之物件（或它的任一碎块）沿轨迹倒放、重组为完整物件。
-- 配色：蓝为主（0.22, 0.46, 1.0），偏蓝紫（0.42, 0.34, 1.0），金色点缀（1.0, 0.74, 0.30）。
-- ====================================================================

local VoxelFX = require("dragon.VoxelFX")
local VoxelDamage = require("ruins.VoxelDamage")
local Hit = require("combat.Hit")
local Catalog = require("combat.WeaponCatalog")
local ImpactFX = require("combat.WeaponImpactFX")

local M = {}
M.CHARGE_SECONDS = 1.4
M.TAP_SECONDS = 0.12
function M.ShatterRadius(charge)
    local t=math.max(0,math.min(1,charge))
    return .9+2.3*t*t*(3-2*t)
end

M.BLUE = Color(0.25, 0.5, 1.0)
M.VIOLET = Color(0.45, 0.38, 1.0)
M.GOLD = Color(1.0, 0.76, 0.32)
M.WHITE = Color(0.9, 0.95, 1.0)
M.RED = Color(1.0, 0.30, 0.24)
-- 三个法术的主色：左键碎时 = 红，E 冻结 = 蓝，R 回溯 = 黄
M.SHATTER_COLOR, M.FREEZE_COLOR, M.REWIND_COLOR = M.RED, M.BLUE, M.GOLD

local function Clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function Rand(a, b) return a + (b - a) * math.random() end

local function SpellAOE(ctx,center,radius,info)
    local enemies=ctx.enemies and ctx.enemies() or {}
    local hits=Hit.QueryZone(enemies,{origin=center,source=center,forward=Vector3.FORWARD,
        radius=radius,angle=360,low=-1.2,high=2.6},ctx.hitPool,ctx.hitContactPool)
    local count=0
    for _,contact in ipairs(hits) do
        local key=Hit.TargetKey(contact.enemy,contact.shape.id)
        if not ctx.spellDamaged[key] then
            ctx.spellDamaged[key]=true
            info.pos,info.normal,info.part=contact.pos,contact.normal,contact.shape.id
            if ctx.spellHit and ctx.spellHit(contact.enemy,info) then count=count+1 end
        end
    end
    for key in pairs(ctx.spellDamaged) do ctx.spellDamaged[key]=nil end
    return count
end

-- ---------------------------------------------------------------- 法术定义
M.SPELLS = {
    {
        id = "shatter", name = "碎时", key = MOUSEB_LEFT, cooldown = 0.35, range = 40.0,
        color = M.RED, icon = "💥",
        desc = "轻点碎时，长按蓄力扩大范围，松开施放；Q 瞬发广域碎时",
        cast = function(ctx, aim, charge)
            if not aim.hit then return false, "没有目标" end
            local obj = aim.object
            local stats=ctx.catalystStats and ctx.catalystStats()
            local terrainRadius=M.ShatterRadius(charge)*(stats and stats.terrainRadius or 1)
            local level = (charge >= 1.0) and 3 or ((charge >= 0.5) and 2 or 1)
            if charge >= 1 then
                ImpactFX.Play(ctx.scene, 'shatter', aim.pos, aim.normal, terrainRadius)
            end
            local echo=ctx.rewindPrimed and stats and stats.rewindShatter or 0
            local hitCount=SpellAOE(ctx,aim.pos,M.ShatterRadius(charge),{
                dmg=(stats and stats.attack or 8)*(1+.5*charge)*(1+echo)*Catalog.Passive(stats and stats.passive,{shatter=true}),poise=stats and stats.poise or 3,armorBreak=0,pos=aim.pos,dir=aim.dir,
                material='core',tier='light',kind='time_shatter',clip='time_shatter',
                sealTarget=aim.part=='seal' and aim.enemy or nil,
                swingId='spell:shatter:'..tostring(ctx.castSerial or 0),combo=0,heavy=false})
            if hitCount>0 then
                if ctx.fx then ctx.fx:Burst(aim.pos,"shatter",1.0+charge) end
                if ctx.sigils then ctx.sigils:Pulse(aim.pos,aim.normal or Vector3.UP,M.SHATTER_COLOR,M.ShatterRadius(charge)) end
            end
            if obj ~= nil then
                if not obj.canShatter then return hitCount>0, obj.title .. "无法被打碎" end
                local ok = obj:Shatter({ level = level, point = aim.pos, dir = aim.dir, power = 1.0 + 0.6 * charge, radius = terrainRadius })
                if ok then
                    if ctx.sigils and ctx.sigils.MarkHit then ctx.sigils:MarkHit(aim.pos) end
                    if ctx.fx then ctx.fx:Burst(aim.pos, "shatter", 1.0 + charge) end
                    if ctx.sigils then ctx.sigils:Pulse(aim.pos,aim.normal or Vector3.UP,M.SHATTER_COLOR,terrainRadius) end
                    local radius=terrainRadius
                    for _,other in ipairs(ctx.puzzles.list) do
                        ---@type Vector3
                        local otherCenter = other.center
                        ---@type Vector3
                        local delta = otherCenter - aim.pos
                        if other~=obj and other.canShatter and delta:Length()<radius then
                            local rayOrigin = aim.pos + aim.normal * .1 --[[@as Vector3]]
                            local h=ctx.world:RaycastGridSingle(Ray(rayOrigin,delta:Normalized()),delta:Length())
                            if not h.hit or ctx.puzzles.FindByVolume(h.volume)==other then
                                other:Shatter({level=level,point=aim.pos,dir=aim.dir,power=1+charge*.6,radius=radius})
                            end
                        end
                    end
                end
                if ok then return true, nil end
                return false, "它已经碎得不能再碎了"
            end
            -- 普通可破坏体素：引擎伤害（power 3：碎石硬度 1 能碎，古石硬度 4 打不动）
            local vol = aim.volume
            if vol ~= nil and vol.destructible then
                local r = terrainRadius
                local removed = VoxelDamage.AtWorldPoint(ctx.world, aim.pos, r, 3.0)
                ctx.world:ApplyRadialImpulse(aim.pos, r * 1.8, 1200.0 * (1 + charge))
                if ctx.fx then ctx.fx:Burst(aim.pos, "shatter", 0.8 + charge) end
                if ctx.sigils then ctx.sigils:Pulse(aim.pos,aim.normal or Vector3.UP,M.SHATTER_COLOR,r) end
                if removed > 0 then
                    if ctx.sigils and ctx.sigils.MarkHit then ctx.sigils:MarkHit(aim.pos) end
                    return true, nil
                end
                return false, "太坚硬了"
            end
            if hitCount>0 then return true, nil end
            ctx.fx:Burst(aim.pos, "fizzle", 0.6)
            return false, "古石太坚硬，只有带时之印记的物件和碎石能被打碎"
        end,
    },
    {
        id = "freeze", name = "冻结", key = KEY_E, cooldown = 0.6, range = 40.0,
        color = M.BLUE, icon = "❄",
        desc = "E：定格范围内的时之碎块 10 秒（可以踩上去）",
        cast = function(ctx, aim)
            local center = aim.hit and aim.pos or aim.far
            local n = 0
            n=n+SpellAOE(ctx,center,3.5,{dmg=0,poise=0,armorBreak=0,pos=center,dir=aim.dir,
                material='core',tier='light',kind='time_freeze',clip='time_freeze',control=1.5,
                swingId='spell:freeze:'..tostring(ctx.castSerial or 0),combo=0,heavy=false})
            for _, obj in ipairs(ctx.puzzles.list) do
                if obj.state == "SHATTERED" then
                    local near = false
                    for _, c in ipairs(obj:PieceCenters()) do
                        if (c - center --[[@as Vector3]]):Length() < 4.0 then near = true; break end
                    end
                    if near or aim.object == obj then
                        if obj:Freeze(obj.freezeTime or 10.0) then n = n + 1 end
                    end
                end
            end
            ctx.fx:Burst(center, "freeze", 1.0)
            if n>0 and ctx.sigils then ctx.sigils:Pulse(center,aim.normal or Vector3.UP,M.FREEZE_COLOR,3.5) end
            if n == 0 then return true, "附近没有正在坠落的时之碎块" end
            return true, nil
        end,
    },
    {
        id = "rewind", name = "回溯", key = KEY_R, cooldown = 0.8, range = 60.0,
        color = M.GOLD, icon = "⏪",
        desc = "Q：让时之物件沿时间倒流，重组为原样",
        cast = function(ctx, aim)
            if aim.house and ctx.rewindHouse then return ctx.rewindHouse(aim.volume) end
            -- 回溯与准星保持同一个目标，不从前景碎石换射线去寻找后方物件。
            local obj = aim.hit and aim.object or nil
            if obj == nil then
                ctx.fx:Burst(aim.hit and aim.pos or aim.far, "fizzle", 0.6)
                return false, "回溯只对带「时之印记」的物件生效"
            end
            if not obj.canRewind then
                ctx.fx:Burst(aim.pos or obj.center, "fizzle", 0.8)
                return false, obj.lockedHint or "它无法回溯"
            end
            if obj:IsWhole() then return false, obj.title .. "完好无损" end
            if obj.state == "REWIND" then return false, nil end
            local ok = obj:Rewind()
            if ok then
                local stats=ctx.catalystStats and ctx.catalystStats()
                ctx.rewindPrimed=stats and stats.rewindShatter~=nil
                ctx.fx:StartRewind(obj)
            end
            return ok, nil
        end,
    },
}
M.BY_ID = {}
for _, s in ipairs(M.SPELLS) do M.BY_ID[s.id] = s end

-- ---------------------------------------------------------------- 施法器
---@class TimeCaster
local C = {}
C.__index = C

---@param ctx table { world, puzzles, scene, fx, canCast(id)? }
function M.NewCaster(ctx)
    local self = setmetatable({}, C)
    self.ctx = ctx
    self.ctx.spellDamaged=self.ctx.spellDamaged or {}
    self.ctx.hitPool=self.ctx.hitPool or {}
    self.ctx.hitContactPool=self.ctx.hitContactPool or {}
    self.castSerial=0
    self.cool = {}
    self.charge = 0
    self.tapRemaining = 0
    self.charging = false
    self.message = nil
    self.messageT = 0
    self.lastCast = nil
    self.castAnim = 0
    return self
end

function C:Ready(id) return (self.cool[id] or 0) <= 0 end

function C:BeginCharge()
    if self.charging or not self:Ready('shatter') then return end
    if self.ctx.canCast and not self.ctx.canCast('shatter') then return end
    self.charging,self.charge,self.tapRemaining=true,0,M.TAP_SECONDS
end

function C:Cast(id, aim, overrideCharge)
    ---@type table|nil
    local sp = M.BY_ID[id]
    local skill=id=='shatter' and overrideCharge==1
    if sp == nil or (not skill and not self:Ready(id)) then return false end
    -- Enforce equipment/lifecycle permission before damage, cooldown or any
    -- casting presentation. Input routing is not the authority for a spell.
    if self.ctx.canCast and not self.ctx.canCast(id) then return false end
    -- Resolve the input ray only for an accepted cast, before its callbacks mutate the world.
    if type(aim) == "function" then aim = aim(false) end
    self.castSerial=self.castSerial+1
    self.ctx.castSerial=self.castSerial
    if self.ctx.prepareCast then self.ctx.prepareCast(aim) end
    -- Q supplies an explicit full-power override. A fully charged primary still
    -- goes through the ordinary cooldown and uses the power stored on the caster.
    local charge=overrideCharge or (id=='shatter' and self.charge or 0)
    local ok, msg = sp.cast(self.ctx, aim, charge)
    if id=='shatter' and ok then self.ctx.rewindPrimed=false end
    if not skill then self.cool[id] = sp.cooldown end
    self.lastCast = id
    self.castAnim = 0.35
    if msg ~= nil then self:Say(msg) end
    -- 施法光束（手 → 目标）
    self.ctx.fx:Beam(self.ctx.handPos(), aim.hit and aim.pos or aim.far, sp.color)
    if self.ctx.sigils and aim.hit then
        self.ctx.sigils:Pulse(aim.pos,aim.normal or Vector3.UP,sp.color,id=="shatter" and M.ShatterRadius(charge) or 2.0)
    end
    return ok
end

function C:Say(msg, t)
    self.message = msg
    self.messageT = t or 2.5
end

function C:Update(dt)
    if self.charging then
        if self.ctx.canCast and not self.ctx.canCast('shatter') then
            self.charging,self.charge=false,0
        else
            local tapTime=math.min(dt,self.tapRemaining)
            self.tapRemaining=self.tapRemaining-tapTime
            self.charge=math.min(1,self.charge+(dt-tapTime)/(M.CHARGE_SECONDS-M.TAP_SECONDS))
        end
    end
    for k, v in pairs(self.cool) do self.cool[k] = math.max(0, v - dt) end
    self.messageT = math.max(0, self.messageT - dt)
    if self.messageT <= 0 then self.message = nil end
    self.castAnim = math.max(0, self.castAnim - dt)
end

-- ---------------------------------------------------------------- 法术特效
-- 全部基于 VoxelFX：像素公告板粒子（Motes）+ 小立方体碎块（Debris）+ 光束（拉长的立方体）
---@class TimeFX
local F = {}
F.__index = F

---@param scene Scene
---@param camera Node|nil
function M.NewFX(scene, camera)
    local self = setmetatable({}, F)
    local root = scene:CreateChild("TimeFX")
    self.root = root
    self.motesB = VoxelFX.WorldMotes(root, "MotesBlue", 900, "square", true, camera)
    self.motesG = VoxelFX.WorldMotes(root, "MotesGold", 500, "star", true, camera)
    -- No spell currently spawns cube debris. Keep the public pool/API, but
    -- avoid creating 80 unused nodes/models until an external Spawn needs it.
    self.debris = VoxelFX.Debris(root, 80, true)
    self.beams = {}
    for i = 1, 6 do
        local n = root:CreateChild("Beam" .. i)
        local sm = n:CreateComponent("StaticModel")
        sm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        sm.castShadows = false
        n.enabled = false
        self.beams[i] = { node = n, sm = sm, age = 1, life = 0.25 }
    end
    self.rewinds = {}
    -- 手上的法术光（跟随施法者的手）
    local hand = root:CreateChild("HandLight")
    local l = hand:CreateComponent("Light")
    l.lightType = LIGHT_POINT
    l.range = 4.0
    l.brightness = 0.0
    l.color = M.BLUE
    self.handLight = hand
    self.handL = l
    self.handGlow = 0
    self.handAcc = 0
    return self
end

-- 爆点：kind = shatter / freeze / fizzle / restore
function F:Burst(pos, kind, k)
    k = k or 1
    if kind == "shatter" then
        for i = 1, math.floor(40 * k) do
            local d = Vector3(Rand(-1, 1), Rand(-0.3, 1), Rand(-1, 1)):Normalized()
            self.motesG:Spawn({ pos = pos, vel = d * Rand(3, 8) * k, life = Rand(0.4, 0.9), size = Rand(0.12, 0.24),
                colors = { Color(1, 0.85, 0.75, 1), M.RED, Color(0.85, 0.18, 0.12, 1) }, grav = 6, drag = 3 })
        end
        for i = 1, math.floor(30 * k) do
            local d = Vector3(Rand(-1, 1), Rand(-1, 1), Rand(-1, 1)):Normalized()
            self.motesB:Spawn({ pos = pos + d * 0.3, vel = d * Rand(1.5, 4), life = Rand(0.5, 1.1), size = Rand(0.08, 0.16),
                colors = { Color(1, 0.9, 0.85, 1), M.RED, Color(0.6, 0.12, 0.1, 1) }, drag = 2.5 })
        end
        -- 时之裂纹：扩散的红色环
        for i = 0, 23 do
            local a = i / 24 * math.pi * 2
            local d = Vector3(math.cos(a), 0, math.sin(a))
            self.motesG:Spawn({ pos = pos, vel = d * 6.0 * k, life = 0.35, size = 0.14, colors = { M.RED, Color(1, 0.7, 0.6, 1) }, drag = 4 })
        end
    elseif kind == "freeze" then
        -- 蓝色冰环（3 层）+ 冰晶屑缓慢下沉
        for ring = 1, 3 do
            for i = 0, 31 do
                local a = i / 32 * math.pi * 2
                local d = Vector3(math.cos(a), (ring - 2) * 0.35, math.sin(a)):Normalized()
                self.motesB:Spawn({ pos = pos, vel = d * (2.5 + ring * 1.3), life = 0.7, size = 0.16,
                    colors = { M.WHITE, M.BLUE, M.VIOLET, M.BLUE }, drag = 3.5 })
            end
        end
        for i = 1, 50 do
            local p = pos + Vector3(Rand(-3.5, 3.5), Rand(-1.5, 2.5), Rand(-3.5, 3.5))
            self.motesB:Spawn({ pos = p, vel = Vector3(0, -0.3, 0), life = Rand(1.0, 2.0), size = Rand(0.06, 0.12),
                colors = { M.WHITE, M.BLUE, M.VIOLET } })
        end
    elseif kind == "fizzle" then
        for i = 1, 14 do
            local d = Vector3(Rand(-1, 1), Rand(0, 1), Rand(-1, 1)):Normalized()
            self.motesB:Spawn({ pos = pos, vel = d * Rand(1, 2.5), life = Rand(0.3, 0.6), size = 0.08,
                colors = { M.VIOLET, Color(0.3, 0.3, 0.5, 1) }, drag = 3 })
        end
    elseif kind == "restore" then
        -- 复原完成：金色闪光 + 向上飘的蓝色光点
        for i = 1, math.floor(60 * k) do
            local d = Vector3(Rand(-1, 1), Rand(-0.2, 1), Rand(-1, 1)):Normalized()
            self.motesG:Spawn({ pos = pos + d * Rand(0.2, 1.5 * k), vel = d * Rand(1, 3) + Vector3(0, 1.5, 0), life = Rand(0.6, 1.4),
                size = Rand(0.1, 0.22), colors = { Color(1, 0.97, 0.85, 1), M.GOLD, M.WHITE }, drag = 1.5 })
        end
        for i = 1, math.floor(50 * k) do
            local p = pos + Vector3(Rand(-2, 2), Rand(-1, 1), Rand(-2, 2)) * k
            self.motesB:Spawn({ pos = p, vel = Vector3(0, Rand(1.5, 3.5), 0), life = Rand(1.0, 2.0), size = Rand(0.06, 0.12),
                colors = { Color(1, 0.97, 0.85, 1), M.GOLD } })
        end
    end
end

-- 施法光束：一条拉长的发光立方体，0.25 秒淡出
---@param from Vector3
---@param to Vector3
function F:Beam(from, to, color)
    ---@type table|nil
    local b = nil
    ---@type table[]
    local beams = self.beams
    for _, it in ipairs(beams) do
        if it.age >= it.life then b = it; break end
    end
    if b == nil then return end
    local d = Vector3(to.x - from.x, to.y - from.y, to.z - from.z)
    local len = d:Length()
    if len < 0.1 then return end
    b.from, b.to, b.color, b.age, b.len = from, to, color, 0, len
    b.node.enabled = true
    b.node.worldPosition = Vector3((from.x + to.x) * 0.5, (from.y + to.y) * 0.5, (from.z + to.z) * 0.5)
    b.node.worldRotation = Quaternion(Vector3.FORWARD, d * (1.0 / len))
    b.sm:SetMaterial(VoxelFX.CubeMaterial(color, 3.0))
    -- 沿光束的像素点
    local n = math.min(40, math.floor(len * 2))
    for i = 1, n do
        local p = from + d * (i / n)
        self.motesB:Spawn({ pos = p + Vector3(Rand(-0.04, 0.04), Rand(-0.04, 0.04), Rand(-0.04, 0.04)), vel = Vector3(0, 0.7, 0),
            life = Rand(0.3, 0.55), size = Rand(0.08, 0.15), colors = { M.WHITE, color } })
    end
end

local REWIND_BLUE_RATE = 300 -- particles/second per object, not per fragment
local REWIND_GOLD_RATE = 72  -- refresh the 24 clock ticks three times/second
local HAND_RATE = 48        -- old 60fps full-glow density (0.8 * 60)
local MAX_EMIT_DT = 0.1     -- discard hitch debt; at most 30 blue / 8 gold per object
-- 回溯是黄色系：碎块沿途撒金白光点（池名沿用 blue，仅表示方块粒子池）
local REWIND_BLUE_COLORS = { Color(1, 0.97, 0.85, 1), M.GOLD, Color(1, 0.88, 0.5, 1) }
local REWIND_GOLD_COLORS = { Color(1, 0.95, 0.8, 1), M.GOLD }

local function RewindPieceCenter(r)
    local obj = r.obj
    local pieces = obj.pieces
    local n = #pieces
    -- Bound the search when fragments have already been disposed. Only compute
    -- transforms for the budgeted samples; no per-frame centers table needed.
    for _ = 1, n do
        r.pieceIndex = r.pieceIndex % n + 1
        local piece = pieces[r.pieceIndex] --[[@as TimePiece]]
        local node = piece.node
        if node ~= nil then
            local half = obj.size * 0.5
            return node.worldPosition + node.worldRotation * Vector3(piece.nx * half, piece.ny * half, piece.nz * half)
        end
    end
    return nil
end

local function ClockMote(m)
    local r = m.rewind
    local a = -r.t * 4.0 + m.tick * math.pi * 2 / 24
    local radius = math.max(1.2, r.obj.radius * 0.9)
    m.pos = r.obj.center + Vector3(math.cos(a) * radius,
        0.2 * math.sin(r.t * 3 + m.tick), math.sin(a) * radius)
end

-- 回溯特效：碎块回飞期间沿每块撒金白光点，物件中心一个旋转的金色时钟环
function F:StartRewind(obj)
    -- Repeated requests must not multiply a single object's emission budget.
    for _, r in ipairs(self.rewinds) do if r.obj == obj then return end end
    self.rewinds[#self.rewinds + 1] = { obj = obj, t = 0, blueAcc = 0, goldAcc = 0, pieceIndex = 0, tick = 0 }
end

function F:Update(dt, handPos, glowColor, glow)
    local emitDt = Clamp(dt, 0, MAX_EMIT_DT)
    for _, r in ipairs(self.rewinds) do r.t = r.t + dt end
    self.motesB:Update(dt)
    self.motesG:Update(dt)
    self.debris:Update(dt)
    for _, b in ipairs(self.beams) do
        if b.age < b.life then
            b.age = b.age + dt
            local k = 1 - b.age / b.life
            local w = 0.06 + 0.1 * k
            b.node.scale = Vector3(w, w, b.len)
            if b.age >= b.life then b.node.enabled = false end
        end
    end
    local rewinds = self.rewinds
    local count, liveCount = #rewinds, 0
    for i = 1, count do
        local r = rewinds[i]
        local obj = r.obj
        if obj.state == "REWIND" then
            local blueBudget = r.blueAcc + REWIND_BLUE_RATE * emitDt
            local blueCount = math.floor(blueBudget + 1e-9)
            r.blueAcc = math.max(0, blueBudget - blueCount)
            -- Round-robin just the budgeted samples, including pieces beyond
            -- the former first-40 limit. Drop unsatisfied budget, never backlog.
            for _ = 1, math.min(blueCount, #self.motesB.free) do
                local center = RewindPieceCenter(r)
                if center == nil then break end
                self.motesB:Spawn({ pos = center + Vector3(Rand(-0.3, 0.3), Rand(-0.3, 0.3), Rand(-0.3, 0.3)), vel = Vector3.ZERO,
                    life = Rand(0.3, 0.6), size = Rand(0.07, 0.14), colors = REWIND_BLUE_COLORS })
            end
            -- 24 angular clock ticks, refreshed in order at 72/s. Existing
            -- ticks follow the reverse rotation too, rather than static trails.
            local goldBudget = r.goldAcc + REWIND_GOLD_RATE * emitDt
            local goldCount = math.floor(goldBudget + 1e-9)
            r.goldAcc = math.max(0, goldBudget - goldCount)
            for _ = 1, math.min(goldCount, #self.motesG.free) do
                local m = { pos = obj.center, life = 0.5, size = 0.16, colors = REWIND_GOLD_COLORS,
                    rewind = r, tick = r.tick, fn = ClockMote }
                ClockMote(m)
                self.motesG:Spawn(m)
                r.tick = (r.tick + 1) % 24
            end
            liveCount = liveCount + 1
            rewinds[liveCount] = r
        elseif obj.state == "WHOLE" then
            self:Burst(obj.center, "restore", math.min(2.0, 0.6 + obj.radius * 0.25))
        end
    end
    for i = liveCount + 1, count do rewinds[i] = nil end
    -- 手光
    self.handGlow = self.handGlow + ((glow or 0) - self.handGlow) * (1 - math.exp(-10 * dt))
    if handPos ~= nil then
        self.handLight.position = handPos
        self.handL.brightness = 1.6 * self.handGlow
        if glowColor ~= nil then self.handL.color = glowColor end
        if self.handGlow > 0.1 then
            local budget = self.handAcc + HAND_RATE * Clamp(self.handGlow, 0, 1) * emitDt
            local n = math.floor(budget + 1e-9)
            self.handAcc = math.max(0, budget - n)
            for _ = 1, math.min(n, #self.motesB.free) do
                local d = Vector3(Rand(-1, 1), Rand(-1, 1), Rand(-1, 1)):Normalized()
                self.motesB:Spawn({ pos = handPos + d * 0.25, vel = -d * 0.6 + Vector3(0, 0.3, 0), life = 0.4, size = 0.06,
                    colors = { M.WHITE, glowColor or M.BLUE } })
            end
        else self.handAcc = 0 end
    else self.handAcc = 0 end
end

return M
