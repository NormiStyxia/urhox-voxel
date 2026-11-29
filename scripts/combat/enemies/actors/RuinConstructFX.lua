-- Local +Z is the firing direction. Floor projection and beam share the clipped segment.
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
            g:DefineVertex(points[i]);g:DefineNormal(Vector3.FORWARD);if Vector2 then g:DefineTexCoord(Vector2(uv[i][1],uv[i][2])) end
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

-- One extruded, stepped casting and a smaller inset. Real side faces remain visible
-- when the camera looks across the projector rather than into its mouth.
local function casting(parent,name,mat)
    local outline={{-.225,-.08},{-.15,-.08},{-.15,-.14},{.11,-.14},{.11,-.10},
        {.19,-.10},{.225,-.055},{.225,.075},{.135,.14},{-.13,.14},{-.225,.065}}
    return surface(parent,name,mat,function(quad)
        for i,a in ipairs(outline) do
            local b=outline[i%#outline+1]
            local af,bf=Vector3(a[1],a[2],.07),Vector3(b[1],b[2],.07)
            local ab,bb=Vector3(a[1],a[2],-.07),Vector3(b[1],b[2],-.07)
            quad(Vector3(0,0,.07),af,bf,bf,Vector3.FORWARD)
            quad(Vector3(0,0,-.07),bb,ab,ab,Vector3(0,0,-1))
            local dx,dy=b[1]-a[1],b[2]-a[2]
            local edge=math.sqrt(dx*dx+dy*dy)
            quad(af,ab,bb,bf,Vector3(dy/edge,-dx/edge,0))
        end
    end)
end

local function arcMesh(parent,name,mat)
    return surface(parent,name,mat,function(quad)
        local path={{0,0},{.20,-.040},{.32,.058},{.43,-.012},{.52,.033},{.72,-.046},{1,0}}
        for i=2,#path do
            local a,b=path[i-1],path[i]
            quad(Vector3(a[1],a[2]-.012,a[1]),Vector3(b[1],b[2]-.012,b[1]),
                Vector3(b[1],b[2]+.012,b[1]),Vector3(a[1],a[2]+.012,a[1]),Vector3.FORWARD)
        end
    end)
end

local function muzzleStar(parent,name,mat)
    return surface(parent,name,mat,function(quad)
        for i=0,7 do
            local a=i*math.pi/4
            local tip=polar(a,i%2==0 and 1 or .58,0)
            quad(polar(a-.39,.27,0),tip,polar(a+.39,.27,0),Vector3.ZERO,Vector3.FORWARD)
        end
    end)
end

local function alloy(r,g,b,metal,rough)
    local m=Material:new()
    m:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTexture.xml'))
    m:SetShaderParameter('MatDiffColor',Variant(Color(r,g,b,1)))
    m:SetShaderParameter('Metallic',Variant(metal));m:SetShaderParameter('Roughness',Variant(rough))
    m:SetCullMode(CULL_NONE)
    return m
end

local function buildEmitter(self,scene,aqua,white,gold)
    local brass=alloy(.70,.46,.19,.76,.38)
    local iron=alloy(.11,.15,.18,.82,.55)
    local crystal=alloy(.09,.86,.88,.24,.23)
    crystal:SetShaderParameter('MatEmissiveColor',Variant(Color(.02,.27,.30)))
    self.starEdge=muzzleStar(self.root,'IgnitionCorona',material(.025,.38,1))
    self.starburst=muzzleStar(self.root,'IgnitionStar',material(2.4,2.4,2.4))
    self.shock=collar(self.root,'IgnitionShock',aqua,false)
    self.stars,self.wheels,self.bursts,self.streams={},{},{},{}
    for lane=0,3 do
        self.streams[lane+1]=surface(self.root,'InfallTrace_'..lane,lane%2==0 and aqua or gold,function(quad)
            local function edge(s,w)
                local r=(1.72+.18*(lane%2))*math.exp(-3.1*s)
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
        self.wheels[i]={rim=casting(self.root,'BrassFocusPlate_'..i,brass),liner=casting(self.root,'IronInset_'..i,iron),
            gem=box(self.root,'InlaidCrystal_'..i,crystal),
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
    local close=math.max(0,(progress-.83)/.17)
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
            local u=(math.floor((i-1)/4)/7+.25*progress+.95*progress^2)%1
            u=u+(1-u)*close
            local s=u^3.4
            local a=lane*math.pi*.5+5.7*s+.68*progress
            local r=(1.72+.18*(lane%2))*math.exp(-3.1*s)*(1-close)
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
    local burst=fire and fireProgress*3.0<.22 and length>.25
    self.starEdge.enabled,self.starburst.enabled,self.shock.enabled=burst,burst,burst
    if burst then
        local t=math.min(1,fireProgress*3.0/.22)
        local radius=1.46*(1-t)^1.1
        self.starburst.position=Vector3(0,0,math.min(.57,length-.035))
        self.starburst.scale=Vector3(radius,radius,1)
        self.starburst.rotation=Quaternion(19,Vector3.FORWARD)
        self.starEdge.rotation=self.starburst.rotation
        self.starEdge.position=self.starburst.position-Vector3(0,0,.02)
        self.starEdge.scale=Vector3(radius*1.12,radius*1.12,1)
        radius=.37+.83*t
        self.shock.position=Vector3(0,0,math.min(length-.04,.23+.38*t))
        self.shock.scale=Vector3(radius,radius,.42)
    end
    local step=math.floor(fireProgress*3.0*13+1e-8)
    for i,w in ipairs(self.wheels) do
        local track=i%2==0 and -1 or 1
        local a=(i-1)*math.pi*.5+track*step*math.pi/9
        local z=track>0 and .16 or .45
        local r=track>0 and .68 or .82
        local show=fire and length>z+.10
        w.rim.enabled,w.liner.enabled,w.gem.enabled=show,show,show
        w.arc.enabled=show and length>.55 and (step+i)%4~=0
        if show then
            local pos=polar(a,r,z)
            local rot=Quaternion(math.deg(a)+90,Vector3.FORWARD)
            w.rim.position,w.rim.rotation=pos,rot
            w.liner.position,w.liner.rotation=pos+Vector3(0,0,.045),rot
            w.liner.scale=Vector3(.83,.68,.48)
            w.gem.position,w.gem.rotation=pos+Vector3(0,0,.078),rot
            w.gem.scale=Vector3(.19,.060,.040)
            -- Link actual plate terminals across the two counter-rotating orbits.
            if w.arc.enabled then
                local b=(i%4)*math.pi*.5-track*step*math.pi/9
                local dest=polar(b,track>0 and .82 or .68,track>0 and .45 or .16)
                local delta=dest-pos
                w.arc.position=pos
                w.arc.rotation=Quaternion(math.deg(math.atan(delta.y,delta.x)),Vector3.FORWARD)
                w.arc.scale=Vector3(math.sqrt(delta.x^2+delta.y^2),track,delta.z)
            end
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

local function pass(mat,id)
    if Vector2 and mat.SetSurfaceShader and mat:SetSurfaceShader(shaderPath) then
        mat:SetShaderParameter('pass_id',Variant(id))
        return mat
    end
end

-- Double rails and floor fill follow sampled walkable surfaces independently of
-- the chest-high beam. Only direction/length/height changes rebuild the mesh.
local function warningMesh(root,name,mat)
    local node=root:CreateChild(name)
    local mesh=node:CreateComponent('CustomGeometry')
    mesh.castShadows=false
    return node,mesh
end

local function floorBand(mesh,x1,x2,y,z0,z1)
    local function vert(x,z,v)
        mesh:DefineVertex(Vector3(x,y,z))
        mesh:DefineNormal(Vector3.UP)
        if Vector2 then mesh:DefineTexCoord(Vector2(z,v)) end
    end
    vert(x1,z0,0);vert(x1,z1,0);vert(x2,z1,1)
    vert(x1,z0,0);vert(x2,z1,1);vert(x2,z0,1)
end

local function projectFloor(self,origin,dir,length)
    local last=self.floorOrigin
    if last and math.abs(origin.x-last.x)+math.abs(origin.z-last.z)<.015 and math.abs(origin.y-last.y)<.01
        and math.abs(dir.x-self.floorDir.x)+math.abs(dir.z-self.floorDir.z)<.003
        and math.abs(length-self.floorLength)<.012 then return end
    self.floorOrigin,self.floorDir,self.floorLength=origin,dir,length
    local fill,rail=self.floorFill,self.floorRail
    fill:BeginGeometry(0,TRIANGLE_LIST);rail:BeginGeometry(0,TRIANGLE_LIST)
    local n=math.max(1,math.ceil(length/.35))
    local function segment(z0,z1,height)
        local y=height-origin.y+.036
        floorBand(fill,-FX.radius+.045,FX.radius-.045,y,z0,z1)
        for _,side in ipairs({-1,1}) do
            floorBand(rail,side*FX.radius,side*(FX.radius-.046),y+.002,z0,z1)
        end
    end
    for i=1,n do
        local z0,z1=length*(i-1)/n,length*i/n
        local probe=origin+dir*((z0+z1)*.5)
        local y=self.terrain and self.terrain.GroundHeight(probe.x,probe.z)
        if self.world then
            local start=probe+Vector3(0,.1,0)
            local hit=self.world:RaycastSingle(Ray(start,Vector3(0,-1,0)),5)
            if hit.hit and hit.normal and hit.normal.y>.5 then y=start.y-hit.distance end
        end
        if y or not self.terrain then segment(z0,z1,y or origin.y-1.4) end
    end
    fill:Commit();rail:Commit()
    fill:SetMaterial(self.fillMat);rail:SetMaterial(self.railMat)
end

function FX.New(scene,world,terrain)
    local self=setmetatable({},FX)
    self.root=scene:CreateChild('ConstructOptics')
    local brass=material(1,.57,.17);local aqua=material(.18,.92,.88);local ice=material(.86,1,.95)
    self.rings={collar(self.root,'GiltAperture',brass,true),collar(self.root,'InductionRing',aqua,false),collar(self.root,'FocusRing',ice,true)}
    self.world,self.terrain=world,terrain
    self.fillMat=material(.87,.015,.06,.75)
    self.floorPass=pass(self.fillMat,2)
    self.railMat=material(.51,.005,.035)
    self.guide,self.floorFill=warningMesh(self.root,'RedChevronChannel',self.fillMat)
    self.axis,self.floorRail=warningMesh(self.root,'DangerRails',self.railMat)
    local streamMat=material(.015,.34,.90)
    self.beamPass=pass(streamMat,1)
    self.halo=texturedMesh(self.root,'TornIonSheets',streamMat,true).node
    self.spine=box(self.root,'PilotDischarge',ice)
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
    for _,w in ipairs(self.wheels) do w.rim.enabled=false;w.liner.enabled=false;w.gem.enabled=false;w.arc.enabled=false end
    for _,n in ipairs(self.bursts) do n.enabled=false end
    self.seed.enabled=false;coreLight(self,0)
    if self.lamp then self.lamp.brightness=0;self.lamp.enabled=false;self.lampNode.enabled=false end
    for _,voice in pairs(self.audio) do silence(voice) end
    self.soundPhase,self.contactPlayed=nil,false
    self.floorOrigin=nil;self.flash=nil
    self.starEdge.enabled=false;self.starburst.enabled=false;self.shock.enabled=false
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
    self.guide.enabled=not fire;self.axis.enabled=not fire
    self.halo.enabled=fire;self.spine.enabled=fire and (fireProgress*3.0)<2.65;self.tip.enabled=fire
    local tear=math.min(1,math.max(0,(fireProgress*3.0-2.65)/.35))
    if not fire then
        projectFloor(self,origin,dir,length)
        local lockPhase=math.max(0,(progress-.85)/.15)
        local flash=locked and lockPhase<1 and math.floor(lockPhase*4)%2==0 and 1 or 0
        if self.floorPass then
            self.floorPass:SetShaderParameter('clock_s',Variant(progress*1.20))
            self.floorPass:SetShaderParameter('flash',Variant(flash))
        end
        if self.flash~=flash then
            if not self.floorPass then
                self.fillMat:SetShaderParameter('MatDiffColor',
                    Variant(flash==1 and Color(1.7,1.4,1.4,.95) or Color(.87,.015,.06,.75)))
            end
            self.railMat:SetShaderParameter('MatDiffColor',Variant(flash==1 and Color(1.15,.012,.045,1) or Color(.50,.003,.024,1)))
            self.flash=flash
        end
    end
    if fire then
        self.halo.scale=Vector3(FX.radius,FX.radius,length)
        self.spine.position=Vector3(0,0,length*.5);self.spine.scale=Vector3(.065,.065,length)
        if self.beamPass then
            self.beamPass:SetShaderParameter('span_m',Variant(length))
            self.beamPass:SetShaderParameter('clock_s',Variant(fireProgress*3.0))
            self.beamPass:SetShaderParameter('tear',Variant(tear))
        else
            self.halo.enabled=tear<.78
        end
        local r=FX.radius*(.68+.32*math.abs(math.sin(age*22)))*(1-.65*tear)
        self.tip.position=Vector3(0,0,math.max(0,length-.04));self.tip.scale=Vector3(r,r,math.min(.6,length/.06))
    end
    for i,n in ipairs(self.sparks) do
        n.enabled=fire and length>.24 and (i%4)/4>=tear*.70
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
    -- Overlay sparse painted charges without filling the late central tear.
    local runs=math.max(1,math.floor(length/.85+.5))
    for i=3,4 do
        local mark=self.marks[i]
        local radius=i==3 and .25 or FX.radius
        expose(mark,(math.floor(age*(i==3 and 20 or 11))+(i==3 and 0 or 3))%8,fire and .46*(1-tear) or 0,runs)
        if mark.node.enabled then mark.node.scale=Vector3(radius,radius,length) end
    end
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
