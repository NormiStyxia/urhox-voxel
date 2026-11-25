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
local function Show(s,pos,rot,r,color,fade,progress,spin)
    s.node.enabled=fade>.01
    s.node.worldPosition=pos; s.node.worldRotation=rot; s.node.scale=Vector3(r,r,r)
    s.mat:SetShaderParameter('tint',Variant(color))
    s.mat:SetShaderParameter('fade',Variant(fade))
    s.mat:SetShaderParameter('progress',Variant(progress or 1.0))
    s.mat:SetShaderParameter('spin',Variant(spin or 0.0))
end
function M.New(scene)
    local self=setmetatable({age=0,next=0,impacts={}},S)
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
    self.next=self.next%#self.impacts+1
    local p=self.impacts[self.next]
    p.pos=pos+normal*.07; p.rot=Quaternion(Vector3.FORWARD,normal)
    p.color=color; p.radius=radius; p.age=0
    if self.vfx then self:Shock(pos+normal*.05,normal,radius) end
end
--- 冲击波：中心爆闪（最先没）→ 一道蓝金条纹冲击环贴着表面向外推 → 第二道稍晚、稍小 →
--- 一圈薄片沿表面向外甩出（最后消失）。环的喇叭口朝法线翻起，贴地看也是立起来的一道浪。
---@param pos Vector3
---@param normal Vector3
---@param radius number
function S:Shock(pos,normal,radius)
    local v=self.vfx
    local nx,ny,nz=normal.x,normal.y,normal.z
    local x,y,z=pos.x,pos.y,pos.z
    local flash=v:Add('burst','hit',.26,x+nx*.25,y+ny*.25,z+nz*.25,math.min(2.6,.9+radius*.5))
    if flash then flash.power=1 end
    local first=v:Add('flare','hit',.40,x,y,z,.20+radius*.05)
    if first then
        first.ax,first.ay,first.az=nx,ny,nz
        first.from,first.to,first.width,first.power,first.striped=radius*.18,radius*1.15,.30,1,true
    end
    local second=v:Add('flare','hit',.34,x,y,z,.14+radius*.04)
    if second then
        second.ax,second.ay,second.az=nx,ny,nz
        second.from,second.to,second.width,second.power,second.striped,second.delay=radius*.10,radius*.80,.22,.8,true,.07
    end
    local ux,uy,uz=0.0,1.0,0.0
    if math.abs(ny)>.9 then ux,uy,uz=1.0,0.0,0.0 end
    local rx,ry,rz=uy*nz-uz*ny,uz*nx-ux*nz,ux*ny-uy*nx
    local rl=math.sqrt(rx*rx+ry*ry+rz*rz)
    rx,ry,rz=rx/rl,ry/rl,rz/rl
    local qx,qy,qz=ny*rz-nz*ry,nz*rx-nx*rz,nx*ry-ny*rx
    for i=1,8 do
        local a=(i-1)/8*math.pi*2+self.age*1.7
        local c,sn=math.cos(a),math.sin(a)
        -- 与表面成 20°，向外略翘
        local dx,dy,dz=(rx*c+qx*sn)*.94+nx*.34,(ry*c+qy*sn)*.94+ny*.34,(rz*c+qz*sn)*.94+nz*.34
        local shard=v:Add('shard','hit',.38+(i%2)*.08,x,y,z,(.40-(i%2)*.10)*math.max(1,radius*.5))
        if shard then
            shard.ax,shard.ay,shard.az=dx,dy,dz
            shard.width,shard.speed,shard.power=.11,(4.5+radius*1.2)-(i%2)*1.2,.8
        end
    end
    v:Draw()
end
---@param aim table
---@param hand Vector3
---@param camera Node
---@param caster table
---@param timeSelected boolean? Whether the time catalyst owns targeting/charge presentation.
function S:Update(dt,aim,hand,camera,caster,radius,enabled,timeSelected)
    self.age=self.age+dt
    if self.vfx then self.vfx:Update(dt) end
    local face=camera.worldRotation
    -- E/R remain portable with sword/bow; their permission must not enable
    -- the catalyst's passive target clock or resurrect a stale shatter charge.
    local catalyst=enabled and timeSelected~=false
    local charging=catalyst and caster.charging
    local charge=charging and caster.charge or 0
    local selected=catalyst and aim.hit and (aim.object~=nil or aim.breakable==true)
    self.target.node.enabled=selected
    if selected then
        local hitPos = aim.pos --[[@as Vector3]]
        local pos=hitPos+(camera.worldPosition-hitPos):Normalized()*.16
        -- 目标钟面颜色跟随可施放的法术：蓄力/只能碎 = 红，可回溯 = 黄
        local obj=aim.object
        local rewindable=obj~=nil and obj.canRewind and (obj.state=='SHATTERED' or obj.state=='FROZEN')
        local col=(charging or not rewindable) and Color(1,.36,.3,1) or Color(1,.8,.36,1)
        -- 准星按时间缓慢逆转，像在倒拨时间
        Show(self.target,pos,face*Quaternion(self.age*12,Vector3.FORWARD),.65,col,.9,1,self.age)
    end
    local casting=enabled and caster.castAnim>0
        and (catalyst or caster.lastCast=='freeze' or caster.lastCast=='rewind')
    local active=charging or casting
    self.hand.node.enabled=active
    if active then
        local spell=caster.lastCast
        local col=(charging or spell=='shatter') and Color(.74,.91,1,1)
            or (spell=='freeze' and Color(.42,.66,1,1) or Color(1,.8,.36,1))
        -- 蓄力手印：属于施法空间，不是始终朝镜头的屏幕标记；起手时按角度画出来。
        local target = aim.hit and aim.pos or aim.far --[[@as Vector3?]]
        ---@type Vector3
        local delta = target and (target-hand) or aim.dir
        local direction = delta:LengthSquared()>.0001 and delta:Normalized() or Vector3.FORWARD
        local rotation = Quaternion(Vector3.FORWARD,direction)
        local drawIn=charging and math.min(1,.35+charge*1.3) or 1
        Show(self.hand,hand+direction*.12,rotation*Quaternion(-self.age*35,Vector3.FORWARD),.18+.08*charge,col,.95,drawIn,self.age)
    end
    self.range.node.enabled=charging and aim.hit
    if self.range.node.enabled then
        Show(self.range,aim.pos+aim.normal*.08,Quaternion(Vector3.FORWARD,aim.normal)*Quaternion(self.age*-18,Vector3.FORWARD),radius,Color(1,.76,.3,1),.9,1,self.age)
    end
    for _,p in ipairs(self.impacts) do
        if p.age then
            p.age=p.age+dt
            local t=p.age/.70
            if t>=1 then p.age=nil; p.node.enabled=false
            else
                -- 前四成完整停留（与刀光同一节奏），之后从内向外撕开
                local fade=1-math.max(0,(t-.4)/.6)
                Show(p,p.pos,p.rot,p.radius*(.80+.25*(1-(1-t)^3)),p.color,fade,1,self.age*3)
            end
        end
    end
end
return M
