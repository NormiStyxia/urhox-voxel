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
local VoxelFX=require('dragon.VoxelFX')
local SlashRibbon=require('combat.SlashRibbon')

-- Cell coordinates describe a point-up hex. Boundary cells interlock while
-- smaller interior pixels are separated by real holes even at grazing angles.
local cell=.034
local function hexDistance(x,y)
    return math.max(math.abs(x)/10, (math.abs(x)*.5+math.abs(y)*.8660254)/10)
end

local function lattice(mesh)
    local function block(x,y,size,kind,r)
        local p=Vector3(x*cell,y*cell,0)
        local dx,dy,dz=Vector3.RIGHT*size,Vector3.UP*size,Vector3.FORWARD*(size*.55)
        local uv=Vector2(kind,r)
        local function face(center,u,v,normal)
            local a,b,c,d=center-u-v,center+u-v,center+u+v,center-u+v
            for _,q in ipairs({a,b,c,a,c,d}) do
                mesh:DefineVertex(q);mesh:DefineNormal(normal);mesh:DefineTexCoord(uv)
            end
        end
        face(p+dz,dx,dy,Vector3.FORWARD)
        face(p-dz,dy,dx,Vector3.FORWARD*-1)
        face(p+dx,dy,dz,Vector3.RIGHT)
        face(p-dx,dz,dy,Vector3.RIGHT*-1)
        face(p+dy,dz,dx,Vector3.UP)
        face(p-dy,dx,dz,Vector3.UP*-1)
    end
    for x=-10,10 do
        for y=-12,12 do
            local ax,ay=math.abs(x),math.abs(y)
            local r=hexDistance(ax,ay)
            if r<=1 then
                local edge=hexDistance(ax+1,ay)>1 or hexDistance(ax,ay+1)>1
                if edge then
                    local accent=(ax+ay)%7<3
                    block(x,y,cell*.49,accent and 2 or 1,r)
                elseif x%3==0 and (y+x//3)%3==0 then
                    block(x,y,cell*.29,0,r)
                end
            end
        end
    end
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
        lattice(mesh)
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

local wakeLife,sampleStep=.35,1/30
local pigment

local function newPixelWake(parent,name)
    local pool=VoxelFX.Motes(parent,name,128,'square',true)
    local colors={}
    for i,c in ipairs(pigment) do
        colors[i]={c,c,Color(c.r*.91,c.g*.84,c.b*.83,.80),Color(c.r*.82,c.g*.76,c.b*.76,.48)}
    end
    local streams={}
    for i=1,4 do
        local seq=i
        streams[i]=SlashRibbon.NewSampler(function(stream,rx,ry,rz,tx,ty,tz)
            seq=seq+1
            local tail=Vector3(tx,ty,tz)
            local radial=(tail-Vector3(rx,ry,rz)):Normalized()
            local spark=seq%4
            local tone=spark==0 and 3 or (spark==2 and 2 or 1)
            local mote=pool:Spawn{pos=tail,size=.038,life=wakeLife,colors=colors[tone]}
            if mote then mote.age=stream.age end
            local stray=pool:Spawn{pos=tail+radial*.039+Vector3.UP*(.034*math.sin(seq*2.4)),
                vel=Vector3.UP*.09,size=.018,life=.27,colors=colors[seq%3+1]}
            if stray then stray.age=stream.age end
        end)
    end
    return pool,streams
end

function FX:InitWards(scene)
    pigment=pigment or {Color(.78,.09,.19,1),Color(1,.70,.27,1),Color(1,.95,.81,1)}
    self.wardNode=scene:CreateChild('LongnuCrystalWards')
    self.wardMesh=self.wardNode:CreateComponent('CustomGeometry')
    local mesh=self.wardMesh
    mesh:SetDynamic(true)
    mesh.castShadows=false
    mesh:BeginGeometry(0,TRIANGLE_LIST)
    mesh:Commit()
    local wings=Material:new()
    assert(wings:SetSurfaceShader('Shaders/BLGL/WardSpirit.shader'),'Missing ward spirit shader')
    wings:SetSurfaceTexture('wing_tex',assert(cache:GetResource('Texture2D','Textures/fx/WardButterfly.png')))
    mesh:SetMaterial(wings)
    self.barriers={player=crystalBarrier(self.wardNode,'NomiWard'),companion=crystalBarrier(self.wardNode,'LongnuWard')}
    for name,barrier in pairs(self.barriers) do
        barrier.motes,barrier.streams=newPixelWake(self.wardNode,name..'WardPixels')
    end
    self.debris=VoxelFX.Debris(self.wardNode,72,true)
    self:ClearWards()
end

function FX:ClearWards()
    self.wardTime=0
    self.debris:Clear()
    for _,barrier in pairs(self.barriers) do
        barrier.last,barrier.lastFlash=nil,0
        barrier.motes:Clear()
        barrier.node:SetDeepEnabled(false)
    end
    self.wardNode.enabled=false
end

-- Fan physical cubes away from the point of contact; the shared debris pool
-- supplies gravity, tumbling, and the combat effect's last two shrinking steps.
local function splinters(pool,origin,angle)
    local outward=Vector3(math.sin(angle),0,math.cos(angle))
    local side=Vector3(outward.z,0,-outward.x)
    for k=1,18 do
        local a=k*2.39996
        local fan=side*math.cos(a)+Vector3.UP*math.sin(a)
        pool:Spawn{pos=origin+fan*(.07+.037*(k%4)),vel=outward*(.55+.25*(k%5))+fan*(.88+.24*(k%6))+Vector3.UP*.46,
            size=.026+.009*(k%4),grav=5.5,spin=200+19*k,life=.32+.024*(k%6),color=pigment[k%3+1],glow=.52}
    end
end

function FX:Shatter(p,angle)
    angle=angle or 0
    splinters(self.debris,p+Vector3(math.sin(angle)*orbitRadius,.95,math.cos(angle)*orbitRadius),angle)
end

local inclinations={25,-30,38,-21}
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
        s.orbit[i]=at
        s.flight[i]={forward=forward,right=right,up=up,tail=at-forward*.072}
    end
    return s
end

local function advanceWake(barrier,center,now,dt)
    local pool,last=barrier.motes,barrier.last
    pool:Update(dt)
    if not center then barrier.last=nil;return end
    if not last or now-last.time>wakeLife or (center-last.center):Length()>1.5 then
        if last then pool:Clear() end
        barrier.nextSample=now
        for _,stream in ipairs(barrier.streams) do stream.lastValid=false end
    end
    local current=sample(center,now)
    while barrier.nextSample<=now do
        local t=barrier.nextSample
        local s=current
        if last and t<now and now>last.time then
            s=sample(last.center+(center-last.center)*((t-last.time)/(now-last.time)),t)
        end
        for i,stream in ipairs(barrier.streams) do
            stream.age=now-t
            stream:Sample(s.center,s.flight[i].tail)
        end
        barrier.nextSample=t+sampleStep
    end
    barrier.last=current
    pool:Update(0)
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

function FX:Wards(dt,wards,player,companion)
    self.wardTime=self.wardTime+dt
    local now=self.wardTime
    local active=next(wards)~=nil
    for wearer,barrier in pairs(self.barriers) do
        local ward=wards[wearer]
        if barrier.node.enabled~=(ward~=nil) then barrier.node:SetDeepEnabled(ward~=nil) end
        local feet=wearer=='player' and player or companion
        local center=ward and feet+Vector3.UP*.95
        advanceWake(barrier,center,now,dt)
        if ward then
            movePlates(barrier,center,ward,now)
            if ward.flash>barrier.lastFlash then
                local hitYaw=(now-(.22-ward.flash))*orbitSpeed
                local nearest,best=nil,-2
                for _,plate in ipairs(barrier.plates) do
                    local facing=math.cos(hitYaw+plate.phase-(ward.angle or 0))
                    if facing>best then best,nearest=facing,plate end
                end
                local a=hitYaw+nearest.phase
                splinters(self.debris,center+Vector3(math.sin(a)*orbitRadius,nearest.node.position.y,math.cos(a)*orbitRadius),a)
            end
        end
        barrier.lastFlash=ward and ward.flash or 0
    end
    self.debris:Update(dt)
    self.wardNode.enabled=active
    if not active then return end
    local mesh=self.wardMesh
    mesh:BeginGeometry(0,TRIANGLE_LIST)
    for _,barrier in pairs(self.barriers) do
        if barrier.last then
            for i=1,4 do spirit(mesh,barrier.last,i) end
        end
    end
    mesh:Commit()
end

return FX
