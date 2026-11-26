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
local plateCount,orbitRadius,orbitSpeed=5,1.02,.78
local hitArc=math.cos(math.rad(45))

local function crystalBarrier(parent,name)
    local node=parent:CreateChild(name)
    local plates={}
    for i=1,plateCount do
        local phase=(i-1)*2*math.pi/plateCount
        local plate=node:CreateChild('HexWard'..i)
        local mesh=plate:CreateComponent('CustomGeometry')
        mesh:BeginGeometry(0,TRIANGLE_LIST)
        local function vertex(p,edge)
            mesh:DefineVertex(p)
            mesh:DefineNormal(Vector3.FORWARD)
            mesh:DefineTexCoord(Vector2(edge,p.y/.41))
        end
        local function corner(k)
            local angle=k*math.pi/3+math.pi*.5
            return Vector3(.41*math.cos(angle),.41*math.sin(angle),0)
        end
        for k=0,5 do
            vertex(Vector3.ZERO,0)
            vertex(corner(k),1)
            vertex(corner(k+1),1)
        end
        mesh:Commit()
        local glass=Material:new()
        assert(glass:SetSurfaceShader('Shaders/BLGL/CrystalWard.shader'),'Crystal ward shader missing')
        mesh:SetMaterial(glass)
        mesh.castShadows=false
        plate.rotation=Quaternion(-7,math.deg(phase),0)
        plates[i]={node=plate,material=glass,phase=phase,
            offset=Vector3(math.sin(phase)*orbitRadius,0,math.cos(phase)*orbitRadius)}
    end
    return {node=node,plates=plates}
end

local function movePlates(barrier,center,ward,now)
    local yaw=now*orbitSpeed
    barrier.node.position=center
    barrier.node.rotation=Quaternion(math.deg(yaw),Vector3.UP)
    -- Evaluate the attack sector at contact time so a plate keeps the same
    -- pulse throughout the 220 ms impact, even as it moves past the attacker.
    local elapsed=.22-ward.flash
    local hitAngle=(ward.angle or 0)-(yaw-orbitSpeed*elapsed)
    for _,plate in ipairs(barrier.plates) do
        local lift=.055*math.sin(2.25*now+plate.phase)
        plate.node.position=plate.offset+Vector3.UP*lift
        local facing=math.cos(plate.phase-hitAngle)
        local hit=ward.flash>0 and facing>hitArc
        if hit or plate.lit then
            local strength=hit and math.min(1,(facing-hitArc)/.15) or 0
            plate.material:SetShaderParameter('impact',Variant(Vector2(elapsed/.22,strength)))
        end
        plate.lit=hit
    end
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
    local silk=Material:new()
    assert(silk:SetSurfaceShader('Shaders/BLGL/WardSpirit.shader'),'Missing ward spirit shader')
    silk:SetSurfaceTexture('wing_tex',assert(cache:GetResource('Texture2D','Textures/fx/WardButterfly.png')))
    mesh:SetMaterial(0,silk)
    mesh:SetMaterial(1,material(Color(1,.95,.83,1)))
    mesh:SetMaterial(2,silk)
    mesh:SetMaterial(3,material(Color(1,.91,.72,1)))
    self.barriers={player=crystalBarrier(self.wardNode,'NomiWard'),companion=crystalBarrier(self.wardNode,'LongnuWard')}
    self:ClearWards()
end

function FX:ClearWards()
    self.crystals={}
    self.wardTime=0
    for _,barrier in pairs(self.barriers) do
        barrier.samples,barrier.last={},nil
        barrier.node:SetDeepEnabled(false)
    end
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

local inclinations={25,-30,38,-21}
local wakeLife,sampleStep=.40,1/30
local function sample(center,t)
    local s={center=center,time=t,orbit={},flight={}}
    for i,tilt in ipairs(inclinations) do
        local speed=i%2==0 and -1.70 or 1.85
        local a=t*speed+i*math.pi*.5
        local yaw=i*.78
        local tiltAngle=math.rad(tilt)
        local x=Vector3(math.cos(yaw),0,math.sin(yaw))
        local z=Vector3(-math.sin(yaw)*math.cos(tiltAngle),math.sin(tiltAngle),math.cos(yaw)*math.cos(tiltAngle))
        local radial=x*math.cos(a)+z*math.sin(a)
        local at=center+radial*(1.16+.02*i)
        local forward=(z*math.cos(a)-x*math.sin(a))*(speed>0 and 1 or -1)
        local right=Vector3(forward.z,0,-forward.x):Normalized()
        local up=forward:CrossProduct(right)
        local twist=.58+.64*math.sin(2*a+i)
        s.orbit[i]=at
        s.flight[i]={forward=forward,right=right,up=up,tail=at-forward*.072,
            across=right*math.cos(twist)+up*math.sin(twist),
            fold=up*math.cos(twist)-right*math.sin(twist)}
    end
    return s
end

-- Keep the world-space path at 30 Hz plus a live endpoint at the butterfly.
-- Sampling interpolated owner positions keeps old silk behind a moving wearer.
local function advanceWake(barrier,center,now)
    local samples=barrier.samples
    while samples[1] and now-samples[1].time>=wakeLife do table.remove(samples,1) end
    local last=barrier.last
    if not center then
        if last and now-last.time<wakeLife and (not samples[#samples] or last.time>samples[#samples].time) then
            samples[#samples+1]=last
        end
        barrier.last=nil
        return
    end
    if not last or now-last.time>wakeLife or (center-last.center):Length()>1.5 then
        samples={sample(center,now)}
        barrier.samples=samples
    elseif now>last.time then
        local t=samples[#samples] and samples[#samples].time+sampleStep or now
        while t<=now do
            local u=(t-last.time)/(now-last.time)
            samples[#samples+1]=sample(last.center+(center-last.center)*u,t)
            t=t+sampleStep
        end
    end
    barrier.last=sample(center,now)
end

-- Bridge two successive cross-sections with one textured quad.
local function stripQuad(mesh,a,b,c,d,u0,u1,v0,v1)
    local normal=(b-a):CrossProduct(d-a)
    if normal:Length()<.000001 then normal=Vector3.UP else normal=normal:Normalized() end
    local function vertex(p,u,v)
        mesh:DefineVertex(p)
        mesh:DefineNormal(normal)
        mesh:DefineTexCoord(Vector2(u,v))
    end
    vertex(a,u0,v0);vertex(b,u1,v0);vertex(c,u1,v1)
    vertex(a,u0,v0);vertex(c,u1,v1);vertex(d,u0,v1)
end

local function spirit(mesh,s,i)
    local f=s.flight[i]
    local phase=s.time*16+i*1.8
    for side=-1,1,2 do
        local root=s.orbit[i]
        local front,back=root+f.forward*.146,root-f.forward*.177
        -- The tip lags the wing root on each beat. Flex the hindwing upwards
        -- independently; the painted veins remain continuous across the bend.
        for k=1,4 do
            local u=k/4
            local bend=.44+.65*math.sin(phase-.78*u)-.42*u
            local rib=f.right*(side*.05625*math.cos(bend))+f.up*(.05625*math.sin(bend))
            local tip=front+rib
            local hind=back+rib+f.up*(.011*u)+f.forward*(.009*u)
            stripQuad(mesh,front,tip,hind,back,(k-1)/4,k/4,0,1)
            front,back=tip,hind
        end
    end
end

local function wake(mesh,barrier,i,now)
    local samples=barrier.samples
    local left,crest,right,previousLife
    local count=#samples
    if barrier.last and (count==0 or barrier.last.time>samples[count].time) then count=count+1 end
    for j=1,count do
        local s=samples[j] or barrier.last
        local life=math.max(0,1-(now-s.time)/wakeLife)
        local width=.143*life^.80
        local f=s.flight[i]
        local l=f.tail-f.across*width
        local m=f.tail+f.fold*(width*.30)
        local r=f.tail+f.across*width
        if left then
            stripQuad(mesh,left,crest,m,l,2,2.5,previousLife,life)
            stripQuad(mesh,crest,right,r,m,2.5,3,previousLife,life)
        end
        left,crest,right,previousLife=l,m,r,life
    end
end

function FX:Wards(dt,wards,player,companion)
    for i=#self.crystals,1,-1 do
        local shard=self.crystals[i]
        shard.age=shard.age+dt
        if shard.age>=.38 then table.remove(self.crystals,i) end
    end
    self.wardTime=self.wardTime+dt
    local now=self.wardTime
    local visible=next(wards)~=nil or #self.crystals>0
    local mesh=self.wardMesh
    for wearer,barrier in pairs(self.barriers) do
        local ward=wards[wearer]
        local active=ward~=nil
        if barrier.node.enabled~=active then barrier.node:SetDeepEnabled(active) end
        if ward then
            local feet=wearer=='player' and player or companion
            local center=feet+Vector3.UP*.95
            advanceWake(barrier,center,now)
            movePlates(barrier,center,ward,now)
        else
            advanceWake(barrier,nil,now)
            visible=visible or #barrier.samples>0
        end
    end
    self.wardNode.enabled=visible
    if not visible then return end
    for k=0,3 do
        mesh:BeginGeometry(k,TRIANGLE_LIST)
        if k==0 or k==2 then
            for _,barrier in pairs(self.barriers) do
                for i=1,4 do
                    if k==2 then wake(mesh,barrier,i,now)
                    elseif barrier.last then spirit(mesh,barrier.last,i) end
                end
            end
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
