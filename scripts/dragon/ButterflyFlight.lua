-- Three shared unlit palettes keep the ink readable in daylight and the red
-- edges luminous after dark. No particle nodes or lights are created per cast.
local FX={}
FX.__index=FX

local function material(color)
    local m=Material:new()
    m:SetTechnique(0,cache:GetResource('Technique','Techniques/NoTextureUnlit.xml'))
    m:SetCullMode(CULL_NONE)
    m:SetShaderParameter('MatDiffColor',Variant(color))
    return m
end

function FX.New(parent)
    local node=parent:CreateChild('LongnuButterflies')
    local geometry=node:CreateComponent('CustomGeometry')
    geometry:SetNumGeometries(4)
    geometry:SetDynamic(true)
    geometry.castShadows=false
    for i=0,3 do
        geometry:BeginGeometry(i,TRIANGLE_LIST)
    end
    geometry:Commit()
    geometry:SetMaterial(0,material(Color(.06,.012,.035,1)))
    geometry:SetMaterial(1,material(Color(1,.045,.14,1)))
    geometry:SetMaterial(2,material(Color(.48,.012,.064,1)))
    geometry:SetMaterial(3,material(Color(.72,.36,.14,1)))
    node.enabled=false
    return setmetatable({node=node,mesh=geometry,bursts={},time=0},FX)
end

-- Recurved narrow tepals surround longer, upward-swept stamens. The same
-- outline unfurls in the seal, blooms on impact and flows across the glass.
local function spiderLily(mesh,emit,origin,u,v,r,phase,stamens)
    for j=1,6 do
        local a=phase+j*math.pi/3
        local axis=u*math.cos(a)+v*math.sin(a)
        local cross=v*math.cos(a)-u*math.sin(a)
        local lastLeft,lastRight
        for k=0,6 do
            local t=k/6
            local reach=stamens and t*1.08 or math.sin(t*1.99)*.94
            local bend=stamens and .32*t*t or .32*math.sin(t*3.8)-.45*t*t
            local p=origin+(axis*reach+cross*bend)*r
            local width=r*(stamens and .009 or (.012+.044*math.sin(t*math.pi)))
            local l,h=p-cross*width,p+cross*width
            if lastLeft then
                emit(mesh,lastLeft,lastRight,l)
                emit(mesh,lastRight,h,l)
            end
            if k==6 and stamens then emit(mesh,l,h,p+cross*(r*.045)+axis*(r*.047)) end
            lastLeft,lastRight=l,h
        end
    end
end

local function tri(mesh,a,b,c)
    mesh:DefineVertex(a)
    mesh:DefineVertex(b)
    mesh:DefineVertex(c)
end

local function ring(mesh,p,u,v,r,width,segments)
    local a,b=p+u*r,p+u*(r-width)
    for i=1,segments do
        local t=i*2*math.pi/segments
        local radial=u*math.cos(t)+v*math.sin(t)
        local c,d=p+radial*r,p+radial*(r-width)
        tri(mesh,a,b,c)
        tri(mesh,b,d,c)
        a,b=c,d
    end
end

local function butterfly(mesh,shot,red,scale)
    local size=scale or 1
    local p=shot.position
    local direction=(p-shot.previous):Normalized()
    local right=Vector3(direction.z,0,-direction.x)
    if right:Length()<.001 then right=Vector3.RIGHT else right=right:Normalized() end
    local flap=.28+.60*math.sin(shot.age*33+shot.lane)
    for _,side in ipairs({-1,1}) do
        local span=right*side+Vector3.UP*flap
        local function wing(x,z)
            -- Raise the inner crimson facets off the ink face along its normal.
            return p+(span*x+direction*z+(red and Vector3.UP*.012 or Vector3.ZERO))*size
        end
        if red then
            tri(mesh,wing(.025,.01),wing(.19,.092),wing(.14,-.012))
            tri(mesh,wing(.025,-.023),wing(.105,-.053),wing(.085,-.092))
        else
            tri(mesh,wing(0,.025),wing(.23,.125),wing(.18,-.025))
            tri(mesh,wing(0,.025),wing(.18,-.025),wing(0,-.05))
            tri(mesh,wing(0,-.025),wing(.15,-.03),wing(.11,-.135))
        end
    end
    if scale then return end -- morph butterflies have detached wings without projectile trails
    local w=red and .013 or .031
    tri(mesh,p+right*w,p-right*w,shot.previous-direction*(red and .36 or .48))
end

FX.DrawButterfly=butterfly

local function sigil(mesh,p,right,time,charge,batch)
    local open=math.min(1,charge/.36)
    local r=.09+.28*open
    local up=Vector3.UP
    if batch==3 then
        spiderLily(mesh,tri,p,right,up,.60*r,time*.9+.18,true)
        return
    end
    if batch==2 then spiderLily(mesh,tri,p,right,up,.65*r,time*.9,false) end
    local radius=({1,.91,.68})[batch+1]*r
    ring(mesh,p,right,up,radius,r*(batch==0 and .09 or .028),24)
    local spin=time*(batch==2 and -2.3 or 2.6)
    for i=1,6 do
        local a=spin+i*math.pi/3
        local radial=right*math.cos(a)+up*math.sin(a)
        local tangent=up*math.cos(a)-right*math.sin(a)
        local at=p+radial*(r*.79)
        if batch==0 then
            tri(mesh,at-tangent*r*.10,at+tangent*r*.13,at+radial*r*.23)
        elseif batch==1 then
            -- Notched runes rotate with the outer ring. Leave ink between strokes.
            tri(mesh,at,at+tangent*r*.07,at+radial*r*.13)
            tri(mesh,at,at-radial*r*.07,at-tangent*r*.07)
            local mote=p+radial*(r*(1.38-.31*open))
            tri(mesh,mote,mote+tangent*.018,mote+radial*.045)
        else
            local ember=p+radial*(r*.14)
            tri(mesh,p,ember+tangent*r*.07,ember-tangent*r*.07)
        end
    end
end

function FX:Impact(position)
    self.bursts[#self.bursts+1]={p=position,age=0}
end

function FX:Clear()
    self.bursts={}
    self.node.enabled=false
end

function FX:Update(dt,shots,palm,charge,yaw)
    self.time=self.time+dt
    for i=#self.bursts,1,-1 do
        local b=self.bursts[i]
        b.age=b.age+dt
        if b.age>.32 then table.remove(self.bursts,i) end
    end
    self.node.enabled=#shots>0 or #self.bursts>0 or (palm~=nil and charge~=nil)
    if not self.node.enabled then return end
    local mesh=self.mesh
    for batch=0,3 do
        local red=batch==1
        mesh:BeginGeometry(batch,TRIANGLE_LIST)
        for _,shot in ipairs(shots) do
            if batch<2 then butterfly(mesh,shot,red)
            elseif batch==2 then
                local d=(shot.position-shot.previous):Normalized()
                local side=Vector3(d.z,0,-d.x)
                local tail=shot.position-d*.23
                tri(mesh,tail,tail+side*.035+Vector3.UP*.025,tail-d*.32+side*.06*shot.lane)
                for j,stem in ipairs(shot.wake) do
                    local t=j/#shot.wake
                    local drift=side*math.sin(shot.age*18+j)*.08+Vector3.UP*(.12*t)
                    local at=stem+drift
                    tri(mesh,at,at+Vector3.UP*(.009+.008*t),at-d*(.09+.13*t)+drift*.4)
                end
            end
        end
        if palm and charge then
            local a=math.rad(yaw)
            sigil(mesh,palm,Vector3(math.cos(a),0,-math.sin(a)),self.time,charge,batch)
        end
        for _,b in ipairs(self.bursts) do
            local t=b.age/.32
            local r=.10+.59*t
            if batch==2 then
                ring(mesh,b.p,Vector3.RIGHT,Vector3(0,.45,.89),r,.07*(1-t),20)
                spiderLily(mesh,tri,b.p,Vector3.RIGHT,Vector3(0,.87,.49),r*1.18,.45*t,false)
            elseif batch==3 then
                spiderLily(mesh,tri,b.p,Vector3.RIGHT,Vector3(0,.87,.49),r*1.18,.45*t+.16,true)
            else
                for i=1,6 do
                    local theta=i*2.4
                    local dir=Vector3(math.sin(theta),.35+.28*math.sin(i*3),math.cos(theta))
                    local tip=b.p+dir*(r+(red and .08 or .17))
                    local base=tip-dir*(1-t)*.24
                    local width=Vector3.UP*((1-t)*(red and .014 or .035))
                    tri(mesh,tip,base+width,base-width)
                    if red then tri(mesh,tip,base-width,base+Vector3(math.cos(theta),0,-math.sin(theta))*.11*(1-t)) end
                end
            end
        end
    end
    mesh:Commit()
end
-- The translucent crystal plates have waist ridges and pointed ends. The small
-- gaps keep the silhouette open; highlights use the actual face normals.
local function glass(r,g,b,a,roughness)
    local m=Material:new()
    m:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTextureAlpha.xml'))
    m:SetCullMode(CULL_NONE)
    m:SetShaderParameter('MatDiffColor',Variant(Color(r,g,b,a)))
    m:SetShaderParameter('Roughness',Variant(roughness))
    m:SetShaderParameter('Metallic',Variant(.16))
    m:SetShaderParameter('MatEmissiveColor',Variant(Color(r*.32,g*.14,b*.22)))
    return m
end

function FX:InitWards(scene)
    self.wardNode=scene:CreateChild('LongnuCrystalWards')
    self.wardMesh=self.wardNode:CreateComponent('CustomGeometry')
    local mesh=self.wardMesh
    mesh:SetDynamic(true)
    mesh:SetNumGeometries(4)
    mesh.castShadows=false
    for k=0,3 do mesh:BeginGeometry(k,TRIANGLE_LIST) end
    mesh:Commit()
    mesh:SetMaterial(0,glass(.44,.032,.11,.23,.16))
    mesh:SetMaterial(1,glass(.08,.02,.045,.39,.23))
    mesh:SetMaterial(2,glass(.91,.17,.29,.56,.09))
    mesh:SetMaterial(3,glass(1,.034,.072,.82,.11))
    self:ClearWards()
end

function FX:ClearWards()
    self.crystals={}
    self.wardNode.enabled=false
end

function FX:Shatter(p,angle)
    self.crystals[#self.crystals+1]={p=p,angle=angle or 0,age=0}
end

local function facet(mesh,a,b,c)
    local normal=(b-a):CrossProduct(c-a):Normalized()
    mesh:DefineVertex(a); mesh:DefineNormal(normal)
    mesh:DefineVertex(b); mesh:DefineNormal(normal)
    mesh:DefineVertex(c); mesh:DefineNormal(normal)
end

local function shell(mesh,feet,ward,spin,k)
    if k==0 and ward.time>8.2 then
        spiderLily(mesh,facet,feet+Vector3.UP*.045,Vector3.RIGHT,Vector3.FORWARD,
            .45+.25*math.min(1,(9-ward.time)*3),spin,false)
    end
    for i=1,7 do
        local theta=spin+i*2*math.pi/7
        local radial=Vector3(math.sin(theta),0,math.cos(theta))
        local tangent=Vector3(radial.z,0,-radial.x)
        local waist=feet+radial*.63+Vector3.UP*.94
        local top=waist-radial*.26+Vector3.UP*.97+tangent*.08
        local bottom=waist-radial*.29-Vector3.UP*.80-tangent*.07
        local left,right=waist-tangent*.21,waist+tangent*.21
        local ridge=waist+radial*.12
        if k==0 then
            facet(mesh,top,left,ridge); facet(mesh,bottom,ridge,right)
        elseif k==1 then
            facet(mesh,top,ridge,right); facet(mesh,bottom,left,ridge)
        elseif k==2 then
            facet(mesh,top,ridge,ridge+tangent*.024)
            facet(mesh,bottom,ridge-tangent*.015,ridge)
        elseif ward.flash>0 and math.cos(theta-ward.angle)>.84 then
            local spot=ridge+radial*.008
            local size=ward.flash/.22
            facet(mesh,spot+Vector3.UP*.45*size,spot-tangent*.13*size,spot+tangent*.13*size)
            facet(mesh,spot-Vector3.UP*.25*size,spot+tangent*.13*size,spot-tangent*.13*size)
            spiderLily(mesh,facet,spot+radial*.008,tangent,Vector3.UP,.16+.14*(1-size),theta,true)
        end
    end
end

function FX:Wards(dt,wards,player,companion)
    for i=#self.crystals,1,-1 do
        local shard=self.crystals[i]
        shard.age=shard.age+dt
        if shard.age>=.38 then table.remove(self.crystals,i) end
    end
    self.wardNode.enabled=next(wards)~=nil or #self.crystals>0
    if not self.wardNode.enabled then return end
    local mesh=self.wardMesh
    for k=0,3 do
        mesh:BeginGeometry(k,TRIANGLE_LIST)
        for wearer,ward in pairs(wards) do
            shell(mesh,wearer=='player' and player or companion,ward,self.time*.65,k)
        end
        if k==1 or k==3 then
            for _,burst in ipairs(self.crystals) do
                for i=(k==1 and 1 or 2),17,2 do
                    local a=i*2.4+burst.angle
                    local radial=Vector3(math.sin(a),.72*math.cos(i*3.1),math.cos(a))
                    local t=burst.age/.38
                    local at=burst.p+Vector3.UP*.97+radial*(.55+.74*t)
                    local width=Vector3.UP*(.042*(1-t))
                    facet(mesh,at+radial*.20*(1-t),at+width,at-width)
                end
            end
        end
    end
    mesh:Commit()
end

return FX
