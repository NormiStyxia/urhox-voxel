-- Ground contact envelope and short-lived chips for the wood spirit. All positions
-- in the chip pool are world space, so landed splinters stay put as the actor moves.
local FX = {}
local min,max,sqrt = math.min,math.max,math.sqrt

-- Union of the frontal hit sector translated from zero to attack.travel.
-- Base:CanDamage includes .32m for the player's capsule.
function FX.HalfWidth(a, z)
    local radius = a.hitRange + .32
    if z <= 0 or z >= a.travel + radius then return 0 end
    local peak = radius*a.cosine
    local sample = max(z-a.travel, min(z,peak))
    return min(sample*sqrt(1-a.cosine^2)/a.cosine, sqrt(max(0,radius^2-sample^2)))
end

-- The swept sector widens to a straight middle section and ends in a round cap.
FX.SoilTint = {.75,.19,.10,.47}
FX.RimColors = {{.44,.075,.065},{1,.71,.34}}
function FX.SoilSections(a)
    local r = a.hitRange+.32
    local shoulder = r*a.cosine
    local width = FX.HalfWidth(a,shoulder)
    local sections = {{0,0},{shoulder,width},{shoulder+a.travel,width}}
    local angle = math.acos(a.cosine)
    for i=1,12 do
        local phi = angle*(1-i/12)
        sections[#sections+1] = {a.travel+r*math.cos(phi), r*math.sin(phi)}
    end
    return sections
end

local function warningMaterial(lane)
    local m=Material:new()
    if not m.SetSurfaceShader or not m:SetSurfaceShader('Shaders/BLGL/WoodSpiritBrush.shader') then return nil end
    m:SetShaderParameter('lane',Variant(lane and 1.0 or 0.0))
    m:SetShaderParameter('phase',Variant(0.0))
    return m
end

local function soilSurface(node,a,material,textured)
    local soil = node:CreateChild('soil')
    soil.position = Vector3(0,-.014,0)
    soil.enabled = false
    local geom = soil:CreateComponent('CustomGeometry')
    geom.castShadows = false
    geom:BeginGeometry(0,TRIANGLE_LIST)
    local function vertex(x,z)
        geom:DefineVertex(Vector3(x/a.range,0,z/a.range))
        geom:DefineNormal(Vector3.UP)
        if textured then
            geom:DefineTexCoord(Vector2(.5+x/(2*(a.hitRange+.32)),z/a.range))
        end
    end
    local sections = FX.SoilSections(a)
    for i=2,#sections do
        local z0,w0 = table.unpack(sections[i-1])
        local z1,w1 = table.unpack(sections[i])
        if w1>0 then vertex(-w0,z0); vertex(-w1,z1); vertex(w1,z1) end
        if w0>0 then vertex(-w0,z0); vertex(w1,z1); vertex(w0,z0) end
    end
    geom:Commit(); geom:SetMaterial(material)
end

-- Inset both colours from the true sweep contour. In particular the light
-- ticks never advertise extra range past the nose. The uninterrupted inner lip
-- remains visible between the ticks on pale terrain.
function FX.RimQuads(a)
    local sections=FX.SoilSections(a)
    local border={}
    for _,s in ipairs(sections) do border[#border+1]={s[2],s[1]} end
    for i=#sections-1,2,-1 do border[#border+1]={-sections[i][2],sections[i][1]} end
    local middle=a.range*.5
    local bands={{},{}}
    for i,left in ipairs(border) do
        local right=border[i % #border+1]
        local dx,dz=right[1]-left[1],right[2]-left[2]
        local steps=math.ceil(sqrt(dx*dx+dz*dz)/.26)
        local function point(t,inset)
            return {(left[1]+dx*t)*(1-.19*inset), middle+(left[2]+dz*t-middle)*(1-.14*inset)}
        end
        local function strip(layer,start,finish,outer,inner)
            local quads=bands[layer]
            quads[#quads+1]={point(start,outer),point(finish,outer),point(finish,inner),point(start,inner)}
        end
        strip(1,0,1,.42,1)
        for j=1,steps do
            local start,finish=(j-1)/steps,j/steps
            local cut=finish-.22/steps
            strip(2,start,cut,0,.42)
            strip(1,cut,finish,0,.42)
        end
    end
    return bands
end

local function markWarning(visual, a, inks, soil, textured)
    local old = visual.warnings[a.warning]
    old:Remove()
    local node = visual.root:CreateChild('wood_contact_'..a.warning)
    visual.warnings[a.warning] = node
    node.enabled = false
    node.position = Vector3(0,.055,0)
    soilSurface(node,a,soil,textured)
    for layer,quads in ipairs(FX.RimQuads(a)) do
        local edge=node:CreateChild('rim_'..layer)
        edge.enabled = false
        local geom=edge:CreateComponent('CustomGeometry')
        geom.castShadows=false
        geom:BeginGeometry(0,TRIANGLE_LIST)
        for _,quad in ipairs(quads) do
            for _,i in ipairs({1,2,3,1,3,4}) do
                geom:DefineVertex(Vector3(quad[i][1]/a.range,0,quad[i][2]/a.range))
                geom:DefineNormal(Vector3.UP)
            end
        end
        geom:Commit(); geom:SetMaterial(inks[layer])
    end
end

-- All Cascade instances are owned by this actor (never borrowed from the global
-- auto-release pool). Removing their child node cancels live particles on freeze.
local layers={
    {name='Flash',count=1,life=.095,size={.39,.39,.39},tint={2.8,1.9,.75}},
    {name='Dust',count=5,life=.34,size={.15,.12,.15},tint={.62,.47,.30}},
    {name='Chips',count=4,life=.39,size={.054,.026,.09},tint={.64,.39,.20}},
}

local function removeBursts(pool)
    for i=#pool.bursts,1,-1 do
        pool.bursts[i].node:Remove()
        pool.bursts[i]=nil
    end
end

local function burst(enemy,forehead)
    local pool=enemy.woodFX
    if not pool.root then return end
    local forward=forehead and .69 or .28
    local x,z=enemy.position.x+enemy.fx*forward,enemy.position.z+enemy.fz*forward
    local floor=enemy.terrain.GroundHeight(x,z) or enemy.position.y
    local contactY=forehead and enemy.position.y+.77 or floor+.065
    if pool.coreMaterial then pool.coreMaterial:SetShaderParameter('rage_glow',Variant(2.0)) end
    pool.corePulse=.14
    for i,layer in ipairs(layers) do
        local effect=pool.effects[i]
        if effect then
            local y=layer.name=='Dust' and floor+.045 or contactY
            local inst=CascadeParticle.SpawnEmitterAttached(effect,pool.root,Vector3(x,y,z),Quaternion(),
                Vector3.ONE,false,CASCADE_POOL_NONE,false)
            if inst then
                inst:SetFloatParameter('Count',layer.count)
                inst:SetFloatParameter('Life',layer.life)
                inst:SetVectorParameter('Size',Vector3(table.unpack(layer.size)))
                inst:SetVectorParameter('Tint',Vector3(table.unpack(layer.tint)))
                inst:Activate(true)
                pool.bursts[#pool.bursts+1]={node=inst.node,left=layer.life+.10}
            end
        end
    end
end

function FX.New(enemy)
    local pool={slots={}, next=1, phase=0, warnings={}, bursts={}, effects={},corePulse=0}
    local materials = {}
    if enemy.visual then
        pool.root = enemy.scene:CreateChild('WoodSpiritChips_'..enemy.id)
        for _,index in ipairs({1,2,6}) do
            local entry = enemy.visual.data.palette[index]
            local r,g,b = table.unpack(entry.rgb)
            local mat = Material:new()
            mat:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTexture.xml'))
            mat:SetShaderParameter('MatDiffColor',Variant(Color(r/255,g/255,b/255,1)))
            mat:SetShaderParameter('Roughness',Variant(entry.roughness))
            mat:SetShaderParameter('Metallic',Variant(entry.metallic))
            mat:SetShaderParameter('MatEmissiveColor',Variant(Color(r/255*entry.emission,g/255*entry.emission,b/255*entry.emission)))
            materials[index]=mat
        end
        local inks={}
        for i,c in ipairs(FX.RimColors) do
            local m=Material:new()
            m:SetTechnique(0,cache:GetResource('Technique','Techniques/NoTextureUnlit.xml'))
            m:SetCullMode(CULL_NONE); m:SetShaderParameter('MatDiffColor',Variant(Color(c[1],c[2],c[3],1)))
            inks[i]=m
        end
        local soil=Material:new()
        soil:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTextureAlpha.xml'))
        soil:SetShaderParameter('MatDiffColor',Variant(Color(table.unpack(FX.SoilTint))))
        soil:SetShaderParameter('Roughness',Variant(.96))
        soil:SetShaderParameter('Metallic',Variant(0))
        soil:SetCullMode(CULL_NONE)
        for _,a in ipairs(enemy.config.attacks) do
            local m=warningMaterial(a.warning=='line')
            pool.warnings[a.warning]=m
            markWarning(enemy.visual,a,inks,m or soil,m~=nil)
        end
        if CascadeParticle and CascadeParticle.SpawnEmitterAttached and CASCADE_POOL_NONE~=nil then
            for i,l in ipairs(layers) do pool.effects[i]=cache:GetResource('CascadeParticleSystem','Effects/WeaponImpact/'..l.name..'.effect') end
        end
        for _,part in ipairs(enemy.visual.parts) do
            if part.id=='core' then pool.coreMaterial=part.material end
        end
    end
    pool.materials = materials
    for i=1,10 do pool.slots[i]={alive=false} end
    return pool
end

local function present(slot)
    if not slot.node then return end
    slot.node.position=Vector3(slot.x,slot.y,slot.z)
    slot.node.rotation=Quaternion(slot.angle,slot.yaw,slot.angle*.4)
    slot.node.scale=Vector3(slot.width,slot.height,slot.depth)
    slot.node.enabled=true
end

-- Four root-tip chips under load, five at landing, three at forehead contact.
function FX.Emit(enemy,event)
    local pool=enemy.woodFX
    local forehead=event=='contact'
    local landing=event=='land'
    local count=forehead and 3 or (landing and 5 or 4)
    if forehead or landing then burst(enemy,forehead) end
    for i=1,count do
        local slot=pool.slots[pool.next]
        pool.next=pool.next % #pool.slots+1
        local side=i%2==0 and -1 or 1
        local lateral=side*(forehead and .18 or .39)
        local forward=forehead and .65 or ((landing or i<3) and .28 or -.26)
        slot.x=enemy.position.x+enemy.fz*lateral+enemy.fx*forward
        slot.z=enemy.position.z-enemy.fx*lateral+enemy.fz*forward
        slot.y=enemy.position.y+(forehead and .77 or .06)
        local outward=side*(.39+.10*i)
        local push=forehead and .96 or (landing and .55 or -.25)
        slot.vx,slot.vz=enemy.fz*outward+enemy.fx*push,-enemy.fx*outward+enemy.fz*push
        slot.vy=.70+.16*i+(landing and .36 or 0)
        slot.palette=(forehead and i==2 or landing and i==5) and 6 or (i%2+1)
        slot.size=(slot.palette==6 and .055 or .065)+.004*i
        slot.age,slot.life,slot.angle,slot.yaw,slot.alive=0,.26+.024*i,i*22,enemy.yaw+side*25,true
        slot.width,slot.height,slot.depth=slot.size,slot.size*.53,slot.size*(slot.palette==6 and .8 or 1.55)
        if pool.root then
            if not slot.node then
                slot.node=pool.root:CreateChild('WoodChip')
                slot.mesh=slot.node:CreateComponent('StaticModel')
                slot.mesh:SetModel(cache:GetResource('Model','Models/Box.mdl'))
                slot.mesh.castShadows=false
            end
            slot.mesh:SetMaterial(pool.materials[slot.palette])
            present(slot)
        end
    end
end

function FX.Tick(enemy,dt)
    local pool=enemy.woodFX
    local phase=enemy.warning.visible and min(1,(enemy.stateTime+dt)/enemy.attack.telegraph) or 0
    pool.phase=phase
    local m=pool.warnings[enemy.warning.kind]
    if m then m:SetShaderParameter('phase',Variant(phase)) end
    if pool.corePulse>0 then
        pool.corePulse=max(0,pool.corePulse-dt)
        if pool.coreMaterial then pool.coreMaterial:SetShaderParameter('rage_glow',Variant(2*(pool.corePulse/.14)^2)) end
    end
    for i=#pool.bursts,1,-1 do
        local b=pool.bursts[i]
        b.left=b.left-dt
        if b.left<=0 then b.node:Remove(); table.remove(pool.bursts,i) end
    end
    for _,s in ipairs(pool.slots) do
        if s.alive then
            s.age=s.age+dt
            if s.age>=s.life then
                s.alive=false
                if s.node then s.node.enabled=false end
            else
                s.x,s.z=s.x+s.vx*dt,s.z+s.vz*dt
                s.vy=s.vy-9.8*dt
                s.y=s.y+s.vy*dt
                local ground=enemy.terrain.GroundHeight(s.x,s.z)
                if ground and s.y<ground+.025 then s.y,s.vy=ground+.025,0 end
                s.angle=s.angle+dt*145
                local scale=s.age>s.life*.72 and .55 or 1
                s.width,s.height,s.depth=s.size*scale,s.size*scale*.53,s.size*scale*(s.palette==6 and .8 or 1.55)
                present(s)
            end
        end
    end
end

function FX.Clear(pool)
    pool.phase=0
    for _,m in pairs(pool.warnings) do m:SetShaderParameter('phase',Variant(0.0)) end
    if pool.coreMaterial then pool.coreMaterial:SetShaderParameter('rage_glow',Variant(0.0)) end
    pool.corePulse=0
    removeBursts(pool)
    for _,s in ipairs(pool.slots) do
        s.alive=false
        if s.node then s.node.enabled=false end
    end
end

function FX.Destroy(pool)
    FX.Clear(pool)
    if pool.root then
        pool.root:Remove()
        pool.root=nil
        for _,s in ipairs(pool.slots) do s.node,s.mesh=nil,nil end
        pool.materials={}
        pool.warnings,pool.effects,pool.coreMaterial={},{},nil
    end
end

return FX
