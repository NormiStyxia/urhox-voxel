-- Local forward axis +Z. The locked cylinder, including its amber preview, ends
-- at exactly the same clipped cross-section used by the attack sweep.
local FX={}
FX.__index=FX
FX.radius=.34
local segments=16
local function material(r,g,b,a)
    local m=Material:new()
    local transparent=a and a<1
    local path=transparent and 'Techniques/PBR/PBRNoTextureAlpha.xml' or 'Techniques/NoTextureUnlit.xml'
    m:SetTechnique(0,cache:GetResource('Technique',path))
    m:SetShaderParameter('MatDiffColor',Variant(Color(r,g,b,a or 1)))
    if transparent then m:SetShaderParameter('MatEmissiveColor',Variant(Color(r*.55,g*.55,b*.55))) end
    m:SetCullMode(CULL_NONE)
    return m
end
local function surface(parent,name,mat,build)
    local n=parent:CreateChild(name)
    local g=n:CreateComponent('CustomGeometry')
    g:BeginGeometry(0,TRIANGLE_LIST)
    local function quad(a,b,c,d,normal)
        for _,v in ipairs({a,b,c,a,c,d}) do g:DefineVertex(v);g:DefineNormal(normal) end
    end
    build(quad);g:Commit();g:SetMaterial(mat);g.castShadows=false
    return n
end
local function polar(a,r,z) return Vector3(math.cos(a)*r,math.sin(a)*r,z) end
local function collar(parent,name,mat,teeth)
    return surface(parent,name,mat,function(quad)
        for i=0,segments-1 do
            local a,b=i*2*math.pi/segments,(i+.9)*2*math.pi/segments
            local inner=teeth and i%4==0 and .61 or .86
            local p,q,r,s=polar(a,inner,0),polar(a,1,0),polar(b,1,0),polar(b,inner,0)
            local dz=Vector3(0,0,.06)
            quad(p,q,r,s,Vector3.FORWARD);quad(p+dz,s+dz,r+dz,q+dz,Vector3.FORWARD)
            quad(q,q+dz,r+dz,r,polar((a+b)/2,1,0))
        end
    end)
end
local function tube(parent,name,mat)
    return surface(parent,name,mat,function(quad)
        for i=0,segments-1 do
            local a,b=i*2*math.pi/segments,(i+1)*2*math.pi/segments
            quad(polar(a,1,0),polar(b,1,0),polar(b,1,1),polar(a,1,1),polar((a+b)/2,1,0))
        end
    end)
end
local function box(parent,name,mat)
    local n=parent:CreateChild(name)
    local sm=n:CreateComponent('StaticModel');sm:SetModel(cache:GetResource('Model','Models/Box.mdl'));sm:SetMaterial(mat)
    sm.castShadows=false
    return n
end
local atlasPath='Textures/fx/RuinConstructOptics.png'
local shaderPath='Shaders/BLGL/RuinConstructOptics.shader'

-- Build a face for the etched plates or two crossed longitudinal ribbons for
-- the discharges. The sampler repeats along metres, never across the width.
local function texturedMesh(parent,name,mat,ribbon)
    local node=parent:CreateChild(name)
    local g=node:CreateComponent('CustomGeometry')
    g:BeginGeometry(0,TRIANGLE_LIST)
    local function face(a,b,c,d)
        local points={a,b,c,d};local uv={{0,0},{1,0},{1,1},{0,1}}
        for _,i in ipairs({1,2,3,1,3,4}) do
            g:DefineVertex(points[i]);g:DefineNormal(Vector3.FORWARD);g:DefineTexCoord(Vector2(uv[i][1],uv[i][2]))
        end
    end
    if ribbon then
        for i=0,1 do
            local t=.48+i*math.pi*.5;local x,y=math.cos(t),math.sin(t)
            face(Vector3(-x,-y,0),Vector3(-x,-y,1),Vector3(x,y,1),Vector3(x,y,0))
        end
    else face(Vector3(-.5,.5,0),Vector3(.5,.5,0),Vector3(.5,-.5,0),Vector3(-.5,-.5,0)) end
    g:Commit();g:SetMaterial(mat);g.castShadows=false;node.enabled=false
    return {node=node,mat=mat}
end

local function paintedOptics(self,scene)
    local texture=cache:GetResource('Texture2D',atlasPath)
    if not texture or not Vector2 then return end
    local materials={}
    for i=1,6 do
        local mat=Material:new()
        if not mat.SetSurfaceShader or not mat.SetSurfaceTexture or not mat:SetSurfaceShader(shaderPath)
            or not mat:SetSurfaceTexture('optics_tex',texture) then return end
        mat:SetShaderParameter('stamp',Variant(i-1));materials[i]=mat
    end
    local names={'SealShell','SealFiligree','ChargeTrain','CoronaArcs','OverloadImprint','CoreVent'}
    local marks={}
    for i,name in ipairs(names) do
        marks[i]=texturedMesh(i>=5 and scene or self.root,name,materials[i],i==3 or i==4)
    end
    return marks
end

local function expose(mark,frame,coverage,runs)
    mark.node.enabled=coverage>0
    if not mark.node.enabled then return end
    frame=math.min(7,math.max(0,math.floor(frame)))
    coverage=math.ceil(math.min(1,coverage)*16)/16
    if frame~=mark.frame then mark.mat:SetShaderParameter('exposure',Variant(frame));mark.frame=frame end
    if coverage~=mark.coverage then mark.mat:SetShaderParameter('coverage',Variant(coverage));mark.coverage=coverage end
    if runs and runs~=mark.runs then mark.mat:SetShaderParameter('runs',Variant(runs));mark.runs=runs end
end

-- Static meshes for one cast. Animate their transforms, with no per-frame
-- geometry commits or particle creation.
local function toothWheel(parent,name,metal)
    return surface(parent,name,metal,function(quad)
        for i=0,23 do
            local a,b=i*math.pi/12,(i+1)*math.pi/12
            local radius=i%4<2 and .185 or .15
            local front,back=.055,-.055
            local p,q=polar(a,.076,front),polar(b,.076,front)
            local r,t=polar(a,radius,front),polar(b,radius,front)
            quad(p,r,t,q,Vector3.FORWARD)
            quad(r,polar(a,radius,back),polar(b,radius,back),t,polar((a+b)*.5,1,0))
            quad(polar(a,.076,back),polar(b,.076,back),polar(b,radius,back),polar(a,radius,back),Vector3(0,0,-1))
            if i%2==0 then
                quad(polar(a,.15,back),polar(a,.185,back),polar(a,.185,front),polar(a,.15,front),polar(a+math.pi/2,1,0))
            end
        end
    end)
end

local function arcMesh(parent,name,mat)
    return surface(parent,name,mat,function(quad)
        local path={{.13,.01},{.23,-.05},{.28,.038},{.36,-.018},{.44,.024},{.51,0}}
        for i=2,#path do
            local a,b=path[i-1],path[i]
            quad(Vector3(a[1],a[2]-.008,0),Vector3(b[1],b[2]-.008,0),
                Vector3(b[1],b[2]+.008,0),Vector3(a[1],a[2]+.008,0),Vector3.FORWARD)
        end
    end)
end

local function buildEmitter(self,scene,aqua,white,gold)
    local metal=Material:new()
    metal:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTexture.xml'))
    metal:SetShaderParameter('MatDiffColor',Variant(Color(.83,.55,.22,1)))
    metal:SetShaderParameter('Metallic',Variant(.74));metal:SetShaderParameter('Roughness',Variant(.32))
    metal:SetCullMode(CULL_NONE)
    self.stars,self.wheels,self.bursts,self.streams={},{},{},{}
    for lane=0,3 do
        self.streams[lane+1]=surface(self.root,'InfallTrace_'..lane,lane%2==0 and aqua or gold,function(quad)
            local function edge(s,w)
                local r=(1.4+.18*(lane%2))*math.exp(-3.1*s)
                return polar(5.7*s,r+w,(1.05+.35*(lane%3))*(1-s))
            end
            for j=0,19 do
                local s=j/20
                local nextS=(j+.78)/20
                local w=.011+.009*(1-s)
                quad(edge(s,-w),edge(s,w),edge(nextS,w*.45),edge(nextS,-w*.45),Vector3.FORWARD)
            end
        end)
    end
    for i=1,28 do self.stars[i]=box(self.root,'Infall_'..i,i%7<2 and gold or i%4==1 and white or aqua) end
    for i=1,4 do
        self.wheels[i]={rim=toothWheel(self.root,'FocusPinion_'..i,metal),gem=box(self.root,'InlaidCrystal_'..i,aqua),
            arc=arcMesh(self.root,'ContactArc_'..i,i%2==0 and gold or white)}
    end
    for i=1,7 do self.bursts[i]=box(scene,'ContactSpark_'..i,i%3==0 and aqua or gold) end
    self.seedMaterial=material(.06,.48,.49)
    self.seed=box(self.root,'ChargingPrism',self.seedMaterial)
    self.seed.rotation=Quaternion(45,Vector3.FORWARD)
    if LIGHT_POINT~=nil then
        self.lampNode=self.root:CreateChild('EmitterLight')
        self.lamp=self.lampNode:CreateComponent('Light')
        self.lamp.lightType=LIGHT_POINT;self.lamp.color=Color(.45,.91,1);self.lamp.range=6
        self.lamp.castShadows=false
    end
    self.audio={}
    if SOUND_EFFECT~=nil then
        for _,id in ipairs({'charge','beam','impact'}) do
            local snd=cache:GetResource('Sound','audio/sfx/breath_astral_'..id..'.mp3')
            if snd then
                local node=scene:CreateChild('ConstructSound_'..id)
                local src=node:CreateComponent('SoundSource3D')
                src:SetDistanceAttenuation(2,34,1);src.soundType=SOUND_EFFECT
                self.audio[id]={node=node,src=src,sound=snd}
            end
        end
    end
end

local function sound(self,id,pos,gain)
    local voice=self.audio[id]
    if voice then
        voice.node.position=pos;voice.node.enabled=true
        voice.src:Play(voice.sound,voice.sound.frequency,gain)
    end
end
local function silence(voice)
    if voice then voice.src:Stop();voice.node.enabled=false end
end
function FX:ChargeSound(pos)
    self.soundPhase='charge'
    sound(self,'charge',pos,.68)
end
local function coreLight(self,level)
    if level~=self.coreLevel then
        self.coreLevel=level
        self.seedMaterial:SetShaderParameter('MatDiffColor',Variant(Color(.05+.94*level,.42+.58*level,.48+.52*level,1)))
        local group=self.coreGroup
        if group and group.material then group.material:SetShaderParameter('rage_glow',Variant(level*2)) end
    end
end

local function drawEmitter(self,origin,length,progress,fire,fireProgress,wall)
    -- Four winding streams. phase accelerates along a logarithmic spiral.
    -- The last charge beat collapses every stream into the projector.
    local close=math.max(0,(progress-.72)/.28)
    for i,n in ipairs(self.streams) do
        local depth=1.05+.35*((i-1)%3)
        n.enabled=not fire and close<.99 and depth*(1-close)<length
        if n.enabled then
            n.scale=Vector3(1-close,1-close,1-close)
            n.rotation=Quaternion((i-1)*90+math.deg(.68*progress),Vector3.FORWARD)
        end
    end
    for i,n in ipairs(self.stars) do
        n.enabled=not fire
        if n.enabled then
            local lane=(i-1)%4
            local u=(math.floor((i-1)/4)/7+progress*.92)%1
            u=u+(1-u)*close
            local s=u^3.4
            local a=lane*math.pi*.5+5.7*s+.68*progress
            local r=(1.4+.18*(lane%2))*math.exp(-3.1*s)*(1-close)
            local z=(1.05+.35*(lane%3))*(1-s)*(1-close)-.025
            n.enabled=z+.08<length
            n.position=polar(a,r,z)
            local w=.032+.026*(i%4)/3
            n.scale=Vector3(w,.10+.12*s,w)
            n.rotation=Quaternion(math.deg(a)+27,Vector3.FORWARD)
        end
    end
    local hot=fire and .94 or (progress>=.85 and 1 or .12+.12*math.floor(progress*6))
    coreLight(self,hot)
    self.seed.enabled=true; self.seed.position=Vector3(0,0,-.024)
    self.seed.scale=Vector3(.11+.15*hot,.14+.16*hot,.10)
    if self.lamp then
        self.lampNode.position=Vector3(0,0,.04); self.lampNode.enabled=true;self.lamp.enabled=true
        self.lamp.brightness=fire and 1.8 or hot*1.15
    end
    local step=math.floor(fireProgress*.75*14+1e-8)
    for i,w in ipairs(self.wheels) do
        local track=i%2==0 and -1 or 1
        local a=(i-1)*math.pi*.5+track*step*math.pi/9
        local z=track>0 and .10 or .54
        local r=track>0 and .63 or .46
        local show=fire and length>z+.09
        w.rim.enabled,w.gem.enabled,w.arc.enabled=show,show,show and (step+i)%3~=0
        if show then
            w.rim.position=polar(a,r,z);w.rim.rotation=Quaternion(-track*step*29+i*30,Vector3.FORWARD)
            w.gem.position=polar(a,r,z+.034);w.gem.scale=Vector3(.105,.105,.09)
            w.gem.rotation=Quaternion(45-track*step*29+i*30,Vector3.FORWARD)
            w.arc.position=Vector3(0,0,z);w.arc.rotation=Quaternion(math.deg(a),Vector3.FORWARD)
            w.arc.scale=Vector3(r/.51,track*(.7+(step%3)*.22),1)
        end
    end
    if fire and self.soundPhase~='beam' then
        silence(self.audio.charge);sound(self,'beam',origin,.70);self.soundPhase='beam'
    end
    local contact=fire and wall and wall.position and wall.normal
    if contact and not self.contactPlayed then sound(self,'impact',wall.position,.60);self.contactPlayed=true end
    for i,n in ipairs(self.bursts) do
        n.enabled=contact~=nil and contact~=false
        if n.enabled then
            local u=(fireProgress*2.6+i/7)%1
            local normal=wall.normal
            local side=math.abs(normal.y)>.9 and Vector3.RIGHT or Vector3.UP
            local tangent=normal:CrossProduct(side):Normalized()
            local up=normal:CrossProduct(tangent)
            local a=i*2.4+math.floor(fireProgress*2.6+i/7)*.95
            n.position=wall.position+normal*(.035+.30*u)+(tangent*math.cos(a)+up*math.sin(a))*(.12+.64*u)
            local w=.06*(1-u)+.014;n.scale=Vector3(w,w*1.45,w)
        end
    end
end

function FX.New(scene)
    local self=setmetatable({},FX)
    self.root=scene:CreateChild('ConstructOptics')
    local brass=material(1,.57,.17);local aqua=material(.18,.92,.88);local ice=material(.86,1,.95)
    self.rings={collar(self.root,'GiltAperture',brass,true),collar(self.root,'InductionRing',aqua,false),collar(self.root,'FocusRing',ice,true)}
    self.guide=tube(self.root,'AmberBoundary',material(1,.52,.12,.17))
    self.halo=tube(self.root,'IonSheath',material(.1,.76,.88,.24))
    self.axis=box(self.root,'LockedAxis',brass)
    local spineMat=material(.86,1,.95)
    self.spine=box(self.root,'CrystalSpine',spineMat)
    self.spine.rotation=Quaternion(90,Vector3.RIGHT) -- DragonBeam scrolls along local +Y.
    if spineMat.SetSurfaceShader and spineMat:SetSurfaceShader('Shaders/BLGL/DragonBeam.shader') then
        self.flow=spineMat
        spineMat:SetShaderParameter('core_color',Variant(Color(.82,1,.96)))
        spineMat:SetShaderParameter('edge_color',Variant(Color(.12,.89,.93)))
        spineMat:SetShaderParameter('dark_color',Variant(Color(.06,.49,.61)))
        spineMat:SetShaderParameter('intensity',Variant(1.1))
    end
    self.tip=collar(self.root,'TerminalFocus',aqua,true)
    self.sparks={}
    for i=1,8 do self.sparks[i]=box(self.root,'FlowPixel'..i,aqua) end
    buildEmitter(self,scene,aqua,ice,brass)
    self.marks=paintedOptics(self,scene)
    self:Hide()
    return self
end
function FX:Hide()
    -- World renderables keep their own enabled flag when their parent is disabled.
    self.root.enabled=false
    for _,n in ipairs(self.stars) do n.enabled=false end
    for _,n in ipairs(self.streams) do n.enabled=false end
    for _,w in ipairs(self.wheels) do w.rim.enabled=false;w.gem.enabled=false;w.arc.enabled=false end
    for _,n in ipairs(self.bursts) do n.enabled=false end
    self.seed.enabled=false;coreLight(self,0)
    if self.lamp then self.lamp.brightness=0;self.lamp.enabled=false;self.lampNode.enabled=false end
    for _,voice in pairs(self.audio) do silence(voice) end
    self.soundPhase,self.contactPlayed=nil,false
    self.guide.enabled=false
    self.axis.enabled=false
    self.halo.enabled=false
    self.spine.enabled=false
    self.tip.enabled=false
    for _,node in ipairs(self.rings) do node.enabled=false end
    for _,node in ipairs(self.sparks) do node.enabled=false end
    if self.marks then for _,m in ipairs(self.marks) do m.node.enabled=false end end
end

function FX:Vent(center,dir,opening,time)
    if not self.marks then return end
    local v=self.marks[6]
    expose(v,math.min(7,time*14),opening)
    if v.node.enabled then
        v.node.position=center;v.node:LookAt(center+dir)
        local size=.66+.26*opening;v.node.scale=Vector3(size,size,1)
    end
end
function FX:Draw(origin,dir,length,age,progress,locked,fire,wall,fireProgress)
    self.root.enabled=length>.01
    if not self.root.enabled then self:Hide();return end
    self.root.position=origin;self.root:LookAt(origin+dir)
    for i,n in ipairs(self.rings) do
        local k=math.max(0,math.min(1,progress*3.1-i+1))
        local z=.05+(i-1)*.19
        n.enabled=k>0 and z+.06<length
        if n.enabled then
            local r=(.66-i*.09)*(.65+.35*k)
            n.scale=Vector3(r,r,.7);n.position=Vector3(0,0,z)
            n.rotation=Quaternion((i%2==0 and -1 or 1)*math.floor(age*12)*6,Vector3.FORWARD)
        end
    end
    self.guide.enabled=locked and not fire;self.axis.enabled=self.guide.enabled
    self.halo.enabled=fire;self.spine.enabled=fire;self.tip.enabled=fire
    local hull=fire and self.halo or self.guide
    hull.scale=Vector3(FX.radius,FX.radius,length)
    if self.axis.enabled then self.axis.position=Vector3(0,0,length*.5);self.axis.scale=Vector3(.035,.035,length) end
    if fire then
        self.spine.position=Vector3(0,0,length*.5);self.spine.scale=Vector3(.23,length,.23)
        if self.flow then
            self.flow:SetShaderParameter('beam_len',Variant(length));self.flow:SetShaderParameter('scroll',Variant(age))
        end
        local r=FX.radius*(.68+.32*math.abs(math.sin(age*22)))
        self.tip.position=Vector3(0,0,math.max(0,length-.04));self.tip.scale=Vector3(r,r,math.min(.6,length/.06))
    end
    for i,n in ipairs(self.sparks) do
        n.enabled=fire and length>.24
        if n.enabled then
            local u=(i/8+age*1.7)%1;local angle=i*2.4+age*4
            local r=FX.radius*.72*math.min(1,(1-u)*6)
            n.position=polar(angle,r,.10+u*(length-.20));n.scale=Vector3(.047,.047,.14)
        end
    end
    drawEmitter(self,origin,length,progress,fire,fireProgress,wall)
    if not self.marks then return end
    for i=1,2 do
        local mark,ring=self.marks[i],self.rings[i]
        local k=math.min(1,math.max(0,progress*1.8-(i-1)*.65))
        local active=k>0 and (i==1 and .07 or .29)+.025<length
        expose(mark,k*8,active and (fire and math.min(1,(1-fireProgress)*4) or k) or 0)
        if mark.node.enabled then
            mark.node.position=Vector3(0,0,i==1 and .07 or .29)
            local diameter=(i==1 and 1.54 or 1.01)*(.72+.28*k)
            mark.node.scale=Vector3(diameter,diameter,1)
            mark.node.rotation=Quaternion((i==1 and -1 or 1)*math.floor(age*9)*4,Vector3.FORWARD)
        end
        ring.enabled=false
    end
    -- Keep the geometric shell at exactly the damage boundary and a thin pilot
    -- light beneath the discontinuous charge packets, even between bright pixels.
    local runs=math.max(1,math.floor(length/.85+.5))
    for i=3,4 do
        local mark=self.marks[i]
        local radius=i==3 and .25 or FX.radius
        expose(mark,(math.floor(age*(i==3 and 20 or 11))+(i==3 and 0 or 3))%8,fire and 1 or 0,runs)
        if mark.node.enabled then mark.node.scale=Vector3(radius,radius,length) end
    end
    if fire then self.spine.scale=Vector3(.055,length,.055) end
    local stamp=self.marks[5]
    local onWall=fire and wall and wall.position and wall.normal and wall.normal:LengthSquared()>.01
    expose(stamp,fireProgress*8,onWall and math.min(1,(1-fireProgress)*6) or 0)
    if stamp.node.enabled then
        local pos=wall.position+wall.normal*.018
        stamp.node.position=pos;stamp.node:LookAt(pos+wall.normal)
        local size=.42+.78*math.min(1,fireProgress*3);stamp.node.scale=Vector3(size,size,1)
    end
end
function FX:Destroy()
    self:Hide()
    if self.marks then self.marks[5].node:Remove();self.marks[6].node:Remove() end
    for _,n in ipairs(self.bursts) do n:Remove() end
    for _,voice in pairs(self.audio) do voice.node:Remove() end
    self.root:Remove()
end
return FX
