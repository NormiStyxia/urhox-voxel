-- Reusable geometry: procedural pixel sigils (hand seal, ground range, target reticle,
-- bounded impact pool) plus the shock rings from the sword's sheet effects in blue/gold.
local M = {}
local S = {}; S.__index = S
-- 全部由 SigilSheet.shader 程序化画出（像素格量化的硬边图案，蓝色主体 + 金色刻度），
-- 不再用生图的罗马表盘贴图。variant：0 手印 / 1 地面范围圈 / 2 命中冲击 / 3 选中目标。
local SHADER='Shaders/BLGL/SigilSheet.shader'
local function Shape(parent, name, variant)
    local node = parent:CreateChild(name)
    local mat = Material:new()
    assert(mat:SetSurfaceShader(SHADER), 'sigil sheet shader unavailable')
    mat:SetShaderParameter('variant', Variant(variant))
    local g = node:CreateComponent('CustomGeometry')
    g:BeginGeometry(0, TRIANGLE_LIST)
    local quad={{-1,-1},{1,1},{1,-1},{-1,-1},{-1,1},{1,1}}
    for _,p in ipairs(quad) do
        g:DefineVertex(Vector3(p[1],p[2],0)); g:DefineNormal(Vector3(0,0,-1))
        g:DefineTexCoord(Vector2(p[1]*.5+.5,.5-p[2]*.5))
    end
    g:Commit(); g:SetMaterial(mat); g.castShadows=false
    node.enabled=false
    return {node=node,mat=mat,variant=variant}
end
-- reveal 0→1：从圆心向外展开；fade 1→0：从圆心向外撕开（先出现的先消失）。
-- tint 只给准星用（区分可碎 / 可回溯），其余法阵一律藏蓝 + 暗金。
local function Show(s,pos,rot,r,color,fade,reveal,spin)
    s.node.enabled=fade>.01
    s.node.worldPosition=pos; s.node.worldRotation=rot; s.node.scale=Vector3(r,r,r)
    s.mat:SetShaderParameter('tint',Variant(color))
    s.mat:SetShaderParameter('tint_mix',Variant(s.variant==3 and .7 or 0.0))
    s.mat:SetShaderParameter('fade',Variant(fade))
    s.mat:SetShaderParameter('reveal',Variant(reveal or 1.0))
    s.mat:SetShaderParameter('spin',Variant(spin or 0.0))
end
-- 冲击波与命中法阵共用的节奏，对齐第五段落地波前（SwordVfx:GroundWave，全程 .65 秒）
local WAVE_LIFE=.65
local SIGIL_HOLD,SIGIL_LIFE=.40,.85
local function EaseOut(u) return 1-(1-u)^3 end
function M.New(scene)
    local self=setmetatable({age=0,next=0,impacts={},handReveal=0.0,rangeReveal=0.0,targetReveal=0.0},S)
    local root=scene:CreateChild('TimeSigils')
    self.target=Shape(root,'SelectedClock',3)
    self.hand=Shape(root,'CastingSeal',0)
    self.range=Shape(root,'ChargeRadius',1)
    for i=1,4 do self.impacts[i]=Shape(root,'Impact'..i,2) end
    -- 冲击波：剑 Q 的冲击环，蓝金条纹
    local ok,vfx=pcall(function()
        local SwordVfx=require('combat.SwordVfx')
        return SwordVfx.New(scene,nil,SwordVfx.CATALYST)
    end)
    if ok then self.vfx=vfx else print('TimeSigil: shock rings unavailable: '..tostring(vfx)) end
    return self
end
---@param pos Vector3
---@param normal Vector3
---@param color Color
---@param radius number
function S:Pulse(pos,normal,color,radius)
    -- 同一次施法会从法术和施法者各报一次：同一点、同一瞬间只留一个（取大的半径）
    local last=self.lastPulse
    if last and last.age and last.age<.08 and (last.pos-pos):LengthSquared()<1 then
        last.radius=math.max(last.radius,radius)
        return
    end
    self.next=self.next%#self.impacts+1
    local p=self.impacts[self.next]
    p.pos=pos+normal*.07; p.rot=Quaternion(Vector3.FORWARD,normal)
    p.color=color; p.radius=radius; p.age=0
    self.lastPulse=p
    if self.vfx then self:Shock(pos+normal*.05,normal,radius) end
end
--- 冲击波：照第五段落地波前做的整圈版。中心一记爆闪（最先出现、最先没）→ 一道冠状波前
--- 从中心向外推到法阵外沿，内缘贴着表面、外缘翻起；波前扫过的地方法阵才显出来。
--- 波前前四成寿命完整，之后从内缘向外缘撕开。
---@param pos Vector3
---@param normal Vector3
---@param radius number
function S:Shock(pos,normal,radius)
    local v=self.vfx
    local nx,ny,nz=normal.x,normal.y,normal.z
    local x,y,z=pos.x,pos.y,pos.z
    local flash=v:Add('burst','wave',.30,x+nx*.3,y+ny*.3,z+nz*.3,math.min(2.4,1.0+radius*.45))
    if flash then flash.power=1 end
    local wave=v:Add('crown','wave',WAVE_LIFE,x,y,z,radius*1.12)
    if wave then
        wave.ax,wave.ay,wave.az=nx,ny,nz
        wave.from,wave.width,wave.speed,wave.power=.25,math.min(.85,.35+radius*.2),math.min(.75,.30+radius*.18),1
    end
    v:Draw()
end
-- Store only a world position: the impact can remove its voxel volume immediately.
function S:MarkHit(pos)
    self.hitPos=pos
    self.hitUntil=self.age+.32
end

---@param aim table
---@param hand Vector3
---@param camera Node
---@param caster table
---@param timeSelected boolean? Whether the time catalyst owns charge presentation.
---@param targetVisible boolean? Whether the on-foot player can see world interaction cues.
function S:Update(dt,aim,hand,camera,caster,radius,enabled,timeSelected,targetVisible)
    self.age=self.age+dt
    if self.vfx then self.vfx:Update(dt) end
    local face=camera.worldRotation
    local catalyst=enabled and timeSelected~=false
    local charging=catalyst and caster.charging
    local charge=charging and caster.charge or 0
    if targetVisible==nil then targetVisible=enabled end
    if self.hitPos and (self.age>=self.hitUntil or not targetVisible) then self.hitPos=nil end
    local actionable=aim.hit and (aim.object~=nil or aim.breakable or aim.part=='seal')
    local selected=targetVisible and (self.hitPos~=nil or actionable) or false
    self.target.node.enabled=selected
    if selected then
        local hitPos = self.hitPos or aim.pos --[[@as Vector3]]
        local pos=hitPos+(camera.worldPosition-hitPos):Normalized()*.16
        -- 目标钟面颜色跟随可施放的法术：蓄力/只能碎 = 红，可回溯 = 黄
        local obj=aim.object
        local rewindable=not self.hitPos and obj~=nil and obj.canRewind and (obj.state=='SHATTERED' or obj.state=='FROZEN')
        local col=(charging or not rewindable) and Color(.46,.045,.03,1) or Color(.578,.262,.032,1)
        -- 准星按时间缓慢逆转，像在倒拨时间；选中时从中心展开
        self.targetReveal=math.min(1,self.targetReveal+dt/.14)
        local fade=self.hitPos and not actionable and math.min(1,(self.hitUntil-self.age)/.10) or 1
        Show(self.target,pos,face*Quaternion(self.age*12,Vector3.FORWARD),.65,col,fade,EaseOut(self.targetReveal),self.age)
    else
        self.targetReveal=0.0
    end
    local casting=enabled and caster.castAnim>0
        and (catalyst or caster.lastCast=='freeze' or caster.lastCast=='rewind')
    local active=charging or casting
    self.hand.node.enabled=active
    if active then
        local spell=caster.lastCast
        local col=(charging or spell=='shatter') and Color(.74,.91,1,1)
            or (spell=='freeze' and Color(.42,.66,1,1) or Color(1,.8,.36,1))
        -- 蓄力手印：属于施法空间，不是始终朝镜头的屏幕标记。从掌心一点展开；
        -- 施法动作收尾时从中心向外撕开。
        local target = aim.hit and aim.pos or aim.far --[[@as Vector3?]]
        ---@type Vector3
        local delta = target and (target-hand) or aim.dir
        local direction = delta:LengthSquared()>.0001 and delta:Normalized() or Vector3.FORWARD
        local rotation = Quaternion(Vector3.FORWARD,direction)
        self.handReveal=math.min(1,self.handReveal+dt/.12)
        local fade=charging and 1 or math.min(1,caster.castAnim/.15)
        Show(self.hand,hand+direction*.12,rotation*Quaternion(-self.age*35,Vector3.FORWARD),.18+.08*charge,col,
            math.max(.02,fade),EaseOut(self.handReveal),self.age)
    else
        self.handReveal=0.0
    end
    self.range.node.enabled=charging and aim.hit
    if self.range.node.enabled then
        self.rangeReveal=math.min(1,self.rangeReveal+dt/.18)
        Show(self.range,aim.pos+aim.normal*.08,Quaternion(Vector3.FORWARD,aim.normal)*Quaternion(self.age*-18,Vector3.FORWARD),radius,Color(.578,.262,.032,1),1,EaseOut(self.rangeReveal),self.age)
    else
        self.rangeReveal=0.0
    end
    for _,p in ipairs(self.impacts) do
        if p.age then
            p.age=p.age+dt
            if p.age>=SIGIL_LIFE then p.age=nil; p.node.enabled=false
            else
                -- 波前扫到哪里法阵显到哪里（同一条外推曲线）；完整停一会儿，
                -- 再从圆心向外撕开——先显出来的中心先消失
                local front=.25+(p.radius*1.12-.25)*EaseOut(math.min(1,p.age/WAVE_LIFE))
                local reveal=math.min(1,front/p.radius)
                local fade=1-math.max(0,(p.age-SIGIL_HOLD)/(SIGIL_LIFE-SIGIL_HOLD))
                Show(p,p.pos,p.rot,p.radius,p.color,math.max(.02,fade),reveal,self.age)
            end
        end
    end
end
return M
