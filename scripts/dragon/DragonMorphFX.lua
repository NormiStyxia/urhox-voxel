-- All three inputs share this clock. Crossing the handover even in one long
-- frame commits the form exactly once. Cancelling beforehand keeps the source.
local Voxel=require('dragon.VoxelFX')
local Butterfly=require('dragon.ButterflyFlight')
local FX={}
FX.__index=FX
local span,swap=1.2,.8
local tau=2*math.pi
local function smooth(x)
    x=math.min(1,math.max(0,x))
    return x*x*(3-2*x)
end

function FX.New(scene)
    return setmetatable({scene=scene,active=false},FX)
end

local function build(self)
    local rune=require('dragon.DragonBreath')
    local root=self.scene:CreateChild('DragonMorphFX')
    self.root=root
    self.rune=rune.MakeRune(root,'MorphSeal',1,
        {Color(.08,.035,.06),Color(.49,.045,.11),Color(.77,.49,.18),Color(1,.88,.65)},80,7)
    self.rune.node.rotation=Quaternion(90,Vector3.RIGHT)
    self.pixels=Voxel.Motes(root,'TimePixels',96,'square',false)
    self.glints=Voxel.Motes(root,'JointGlints',18,'star',true)
    self.inks={{Color(.67,.055,.13),Color(.48,.035,.09,.65)},
        {Color(1,.93,.81),Color(1,.90,.78,.60)},
        {Color(.105,.082,.105),Color(.12,.085,.11,.68)}}
    self.spark={Color(1,.94,.82),Color(1,.72,.42,.65)}
    local mesh=root:CreateChild('MorphButterflies'):CreateComponent('CustomGeometry')
    self.mesh=mesh
    mesh:SetNumGeometries(2)
    mesh:SetDynamic(true)
    mesh.castShadows=false
    self.wingMaterials={}
    for batch,color in ipairs({Color(.74,.045,.13),Color(1,.94,.84)}) do
        local mat=Material:new()
        mat:SetTechnique(0,cache:GetResource('Technique','Techniques/NoTextureUnlit.xml'))
        mat:SetCullMode(CULL_NONE)
        mat:SetShaderParameter('MatDiffColor',Variant(color))
        self.wingMaterials[batch]=mat
        mesh:BeginGeometry(batch-1,TRIANGLE_LIST)
        mesh:SetMaterial(batch-1,mat)
    end
    mesh:Commit()
end

local function release(self)
    for i=1,self.pixels.n+self.glints.n do
        local glint=i>self.pixels.n
        local lane=i%5
        local k=Voxel.Hash(i)
        local angle=lane*tau/5+k*.57
        local r=.58+1.35*Voxel.Hash(i+160)
        local lift=1.3+3.1*Voxel.Hash(i+400)
        local size=(glint and .14 or .065)+.063*k
        local origin=self.origin
        local function spiral(m,_,u)
            local v=math.max(0,(u-.25*k)/(1-.25*k))
            local spread=smooth((u-.49)/.51)
            local radius=r*(.68+.36*math.sin(v*math.pi))+1.7*spread
            local a=angle+self.sign*(v*4.7+.55*spread)
            m.pos=origin+Vector3(math.cos(a)*radius,.08+lift*v^.81,math.sin(a)*radius)
            m.size=size*smooth(v/.13)*(1-smooth((v-.63)/.37))
            if glint then m.size=m.size*(.25+.75*math.sin(11*v+i)^2) end
        end
        local pool=glint and self.glints or self.pixels
        pool:Spawn{pos=self.origin,size=0,life=.61+.19*k,fn=spiral,
            colors=glint and self.spark or self.inks[1+i%3]}
    end
end

local function butterflies(self,u)
    local mesh=self.mesh
    for batch=0,1 do
        mesh:BeginGeometry(batch,TRIANGLE_LIST)
        for i=1,10 do
            local v=(u-.016*(i%4))/.72
            if v>0 and v<1 then
                local a=i*2.4+self.sign*v*1.35
                local r=.15+v*(2.7+i%3*.4)
                local p=Vector3(math.cos(a)*r,.64+v*(2.4+i%4*.49)+.13*math.sin(v*10+i),math.sin(a)*r)
                local previous=p-Vector3(math.cos(a)-self.sign*v*math.sin(a),.75,math.sin(a)+self.sign*v*math.cos(a))*.1
                local size=1.45*smooth(v/.15)*(1-smooth((v-.67)/.33))
                Butterfly.DrawButterfly(mesh,{position=p,previous=previous,age=u,lane=i},batch==1,size)
            end
        end
    end
    mesh:Commit()
end

function FX:Start(origin,target,commit,present)
    if self.active then return false end
    if not self.root then build(self) end
    self.origin,self.time,self.commit,self.present=origin,0,commit,present
    self.sign=target=='dragon' and 1 or -1
    self.root.worldPosition=origin
    self.rune.node.position=Vector3(0,.075,0)
    self.root.enabled,self.active=true,true
    self:Update(0)
    return true
end

function FX:Update(dt)
    if not self.active then return end
    if self.prepare and dt>0 then
        local ready,err=self.prepare()
        if err then self:Cancel(); return end
        if ready then self.prepare=nil
        else
            -- Keep the source fully visible and the seal open until the target exists.
            if self.time>=.25 then return end
            dt=math.min(dt,.25-self.time)
        end
    end
    local old=self.time
    local t=math.min(span,old+dt)
    self.time=t
    local open,close=smooth(t/.4),1-smooth((t-swap)/.4)
    local diameter=6.6*(.22+.78*open)*(.49+.51*close)
    self.rune.node.scale=Vector3(diameter,diameter,diameter)
    require('dragon.DragonBreath').SetRune(self.rune,open*close,open,t*2.1*self.sign,-t*1.65*self.sign,
        .35+.4*math.sin(math.pi*t/span),0,.85+.42*open)
    if old<.4 and t>=.4 then release(self) end
    if t>=.4 then
        local elapsed=t-math.max(.4,old)
        self.pixels:Update(elapsed)
        self.glints:Update(elapsed)
        butterflies(self,t-.4)
    end
    if t>=swap and self.commit then
        local commit=self.commit
        self.commit=nil
        commit()
    end
    if self.present then
        local amount=t<swap and 1-smooth((t-.55)/.25) or smooth((t-swap)/.30)
        self.present(.18+.82*amount)
    end
    if t>=span then self:Cancel() end
end

function FX:Cancel()
    if self.present then self.present(1);self.present=nil end
    self.active,self.commit=false,nil
    if self.root then
        self.pixels:Clear()
        self.glints:Clear()
        butterflies(self,0)
        self.root.enabled=false
    end
end

function FX:Destroy()
    self:Cancel()
    if not self.root then return end
    local materials={self.rune.mat,self.pixels.bb:GetMaterial(),self.glints.bb:GetMaterial(),table.unpack(self.wingMaterials)}
    self.root:Remove()
    for _,m in ipairs(materials) do m:Dispose() end
    self.root=nil
end
return FX
