-- Airborne groups use the clipped shot's frame, with XY measured in danger radii.
-- The sight has a level frame. Impact groups use local +Z out of the struck surface.
local Silk={}
local sin,cos,pi=math.sin,math.cos,math.pi
local batches={}
local function batch(group,color,cut,rate,backing)
    local b={group=group,color=color,cut=cut,rate=rate,backing=backing,quads={},uvs={}}
    batches[#batches+1]=b
    return b
end
local gold={.99,.70,.31,1}; local copper={.72,.37,.15,1}; local ivory={1,.965,.83,1}
local function normalized(x,y,z)
    local l=math.sqrt(x*x+y*y+z*z)
    return x/l,y/l,z/l
end
-- Sweep joined rings through the path. Transport the transverse axis to avoid
-- twists at near-vertical sections. Each ring carries continuous atlas UVs.
local function cord(b,path,sides)
    sides=sides or 4
    local ax,ay,az=1,0,0
    local previous
    local function face(q,u0,u1,v0,v1)
        b.quads[#b.quads+1]=q
        b.uvs[#b.uvs+1]={{u0,v0},{u0,v1},{u1,v1},{u1,v0}}
    end
    for i,p in ipairs(path) do
        local before,after=path[math.max(1,i-1)],path[math.min(#path,i+1)]
        local x,y,z=normalized(after[1]-before[1],after[2]-before[2],after[3]-before[3])
        local dot=ax*x+ay*y+az*z
        if math.abs(dot)>.98 then
            if math.abs(y)<.9 then ax,ay,az=0,1,0; dot=y else ax,ay,az=0,0,1; dot=z end
        end
        ax,ay,az=normalized(ax-dot*x,ay-dot*y,az-dot*z)
        local bx,by,bz=y*az-z*ay,z*ax-x*az,x*ay-y*ax
        local ring={}
        for k=1,sides do
            local a=2*pi*(k-1)/sides
            local u,v=cos(a)*p[4],sin(a)*p[4]
            ring[k]={p[1]+u*ax+v*bx,p[2]+u*ay+v*by,p[3]+u*az+v*bz}
        end
        for k=1,sides do
            local j=k%sides+1
            if previous then
                face({previous[k],previous[j],ring[j],ring[k]},(i-2)/(#path-1),(i-1)/(#path-1),(k-1)/sides,k/sides)
            end
        end
        if i==1 or i==#path then
            -- A quadrilateral fan closes four- and six-sided rings without slivers.
            for k=2,sides-2,2 do
                local q={ring[1],ring[k],ring[k+1],ring[k+2]}
                if i==1 then q={q[4],q[3],q[2],q[1]} end
                face(q,0,1,0,1)
            end
        end
        previous=ring
    end
end
local function polar(a,r,z,w) return {cos(a)*r,sin(a)*r,z,w} end

-- Two broken hems bound the aerial warning. Traveling knots draw attention
-- back toward the mouth, before the shot travels in the opposite direction.
local warn=batch('warn',{.98,.68,.33,.62},0,1.2,.52)
local flow=batch('flow',ivory,1,2.5,.8)
local sight=batch('sight',{1,.64,.24,.86},2,1.1,.9)
for i=0,7 do
    local z=-.47+i*.124
    for _,s in ipairs({-1,1}) do
        cord(warn,{{s*.68,.07*sin(i),z,.025},{s*.78,.11*cos(i),z+.051,.031},{s*.64,.04,z+.080,.014}})
        cord(sight,{{s*.96,0,z-.025,.04},{s*.96,0,z+.053,.04}})
        if i%2==0 then cord(sight,{{s*.96,0,z+.054,.034},{s*.56,0,z+.068,.022}}) end
        local a=i*1.37+(s+1)*pi*.5
        cord(flow,{polar(a,.68,z+.016,.021),polar(a+.10,.62,z+.035,.066),polar(a+.24,.48,z+.059,.018)})
    end
end
local mouth=batch('gather',gold,1,2.1,.78)
local glints=batch('gather',ivory,1,3.4,.82)
for i=1,6 do
    local a=2*pi*i/6
    cord(mouth,{polar(a,.10,.02,.035),polar(a+.38,.36,.21,.095),polar(a+.79,.61,.50,.075),polar(a+1.13,.84,.89,.02)})
    cord(glints,{polar(a+.86,.61,.55,.038),polar(a+.98,.72,.67,.052),polar(a+1.10,.79,.77,.014)})
end
local core=batch('bolt',ivory,2,3.1,1)
cord(core,{{0,0,-.484,.023},{0,0,-.29,.091},{0,0,.26,.114},{0,0,.43,.085},{0,0,.498,.008}},6)
local strandA=batch('bolt',gold,2,2.3,.98)
local strandB=batch('bolt',copper,2,1.35,.98)
for j,b in ipairs({strandA,strandB}) do
    local points={}
    for i=0,25 do
        local u=i/25; local a=(j-1)*pi+u*2.9*pi
        local swell=sin(pi*u)^.72
        points[#points+1]=polar(a,.13+.27*swell+.12*(1-u),-.47+.92*u,.016+.113*swell)
    end
    cord(b,points,6)
end
local lint=batch('shed',{.95,.81,.56,.86},3,1.4,.70)
for i=0,7 do
    local a=i*2.4; local z=-.45+.64*i/8
    cord(lint,{polar(a,.69,z,.025),polar(a+.05,.72,z+.036,.046),polar(a+.12,.68,z+.066,.012)})
end
local fray=batch('fray',gold,3,.8,.78)
for i=1,6 do
    local a=i*2.4
    cord(fray,{polar(a,.13,.04,.04),polar(a+.18,.48,.18,.033),polar(a+.06,.71,.14,.012)})
end
-- The two broken rings meet the spokes at shared knots. The middle rises off
-- the surface while the torn outer ends catch on it, leaving a shallow canopy.
local web=batch('web',{1,.83,.56,1},3,.8,.90)
local function knot(i,ring)
    i=i%8
    local a=i*pi/4+.12*sin(3*i)
    local r=(.46+.075*sin(i*2.4))*(ring==1 and .65 or 1.43)
    return polar(a,r,ring==1 and .24+.06*sin(i) or .08+.04*cos(i),ring==1 and .023 or .021)
end
for i=0,7 do
    local a=i*pi/4+.12*sin(3*i)
    local inner,outer=knot(i,1),knot(i,2)
    cord(web,{{.018,-.01,.30,.033},inner,outer,polar(a+.08,.84+.06*cos(i),.067,.012)})
    for ring=1,2 do
        if (ring==1 and i~=5) or (ring==2 and i%3~=1) then
            local p,q=knot(i,ring),knot(i+1,ring)
            cord(web,{p,{(p[1]+q[1])*.45,(p[2]+q[2])*.45,(p[3]+q[3])*.5+.035,.016},q})
        end
    end
end
local sparks=batch('sparks',{1,.86,.54,1},2,3.5,1)
for i=0,12 do
    local a=i*2.399; local r=.39+.49*(i%4)/3; local z=.18+.55*(i%5)/4
    cord(sparks,{polar(a,r*.72,z*.65,.012),polar(a,r*.94,z*.93,.044),polar(a,r,z,.009)})
end
Silk.batches=batches
local indices={1,2,3,1,3,4}
local function mesh(node,b)
    local geo=node:CreateComponent('CustomGeometry')
    geo:BeginGeometry(0,TRIANGLE_LIST)
    for face,q in ipairs(b.quads) do
        local uvs=b.uvs[face]
        local a,bp,c=q[1],q[2],q[3]
        local ux,uy,uz=bp[1]-a[1],bp[2]-a[2],bp[3]-a[3]
        local vx,vy,vz=c[1]-a[1],c[2]-a[2],c[3]-a[3]
        local nx,ny,nz=uy*vz-uz*vy,uz*vx-ux*vz,ux*vy-uy*vx
        local length=math.sqrt(nx*nx+ny*ny+nz*nz)
        local n=Vector3(nx/length,ny/length,nz/length)
        for _,k in ipairs(indices) do
            local v=q[k]; geo:DefineVertex(Vector3(v[1],v[2],v[3])); geo:DefineNormal(n)
            if geo.DefineTexCoord and Vector2 then geo:DefineTexCoord(Vector2(uvs[k][1],uvs[k][2])) end
        end
    end
    geo:Commit()
    return geo
end
local function inkMaterial(b,texture)
    local mat=Material:new()
    if not mat:SetSurfaceShader('Shaders/BLGL/NestWeaverSilk.shader') or not mat:SetSurfaceTexture('fibre_ink',texture) then return end
    local c=b.color
    mat:SetShaderParameter('silk_tint',Variant(Color(c[1],c[2],c[3],c[4])))
    mat:SetShaderParameter('cut',Variant(b.cut+0.0))
    mat:SetShaderParameter('rate',Variant(b.rate))
    mat:SetShaderParameter('backing',Variant(b.backing))
    return mat
end
local function fallback(c)
    local mat=Material:new()
    local technique=c[4]<1 and 'Techniques/PBR/PBRNoTextureAlpha.xml' or 'Techniques/PBR/PBRNoTexture.xml'
    mat:SetTechnique(0,cache:GetResource('Technique',technique))
    mat:SetShaderParameter('MatDiffColor',Variant(Color(c[1],c[2],c[3],c[4])))
    mat:SetShaderParameter('Roughness',Variant(.89)); mat:SetShaderParameter('Metallic',Variant(0))
    mat:SetShaderParameter('MatEmissiveColor',Variant(Color(c[1]*.22,c[2]*.22,c[3]*.22)))
    return mat
end
function Silk.New(root,endRoot,guideRoot)
    local fx={groups={},visible=false}
    local texture
    if root then
        local ok,value=pcall(function() return cache:GetResource('Texture2D','Textures/fx/NestWeaverSilk.png') end)
        if ok then texture=value end
    end
    for _,b in ipairs(batches) do
        local owner=root
        if b.group=='web' or b.group=='sparks' or b.group=='fray' then owner=endRoot end
        if b.group=='sight' then owner=guideRoot end
        local group=fx.groups[b.group]
        if not group then
            group={enabled=false,radial=1,depth=1,z=0,roll=0,meshes={},inks={}}
            fx.groups[b.group]=group
            if owner then group.node=owner:CreateChild(b.group) end
        end
        if owner then
            local mat
            if texture then
                local ok,ink=pcall(inkMaterial,b,texture)
                if ok and ink then mat=ink; group.inks[#group.inks+1]=ink end
            end
            local geo=mesh(group.node:CreateChild('fibres'),b)
            geo:SetMaterial(mat or fallback(b.color)); geo.castShadows=false; geo.enabled=false
            group.meshes[#group.meshes+1]=geo
        end
    end
    return fx
end
local function visible(g,on)
    if g.enabled==on then return end
    g.enabled=on
    for _,geo in ipairs(g.meshes) do geo.enabled=on end
end
local function transform(g,radial,depth,z,roll)
    g.radial,g.depth,g.z,g.roll=radial,depth,z,roll
    if g.node then
        g.node.position=Vector3(0,0,z); g.node.scale=Vector3(radial,radial,depth)
        g.node.rotation=Quaternion(roll,Vector3.FORWARD)
    end
end
local function clock(g,age)
    g.age=age
    for _,mat in ipairs(g.inks) do mat:SetShaderParameter('brush_age',Variant(age)) end
end
function Silk.EndFrame(fx,age,surface)
    local g=fx.groups
    visible(g.fray,not surface and age<1)
    visible(g.web,surface and age<1)
    visible(g.sparks,surface and age<.42)
    if g.web.enabled then
        local spread=math.min(1,age/.22)
        transform(g.web,.28+.72*spread,.72+.28*(1-spread),.018,0)
        clock(g.web,math.max(0,(age-.57)/.43))
    end
    if g.sparks.enabled then
        local burst=age/.42
        transform(g.sparks,.16+1.26*burst,.14+1.13*burst,.025,0)
        clock(g.sparks,burst)
    end
    if g.fray.enabled then
        transform(g.fray,.28+.50*age,.60-.24*age,.02,20*age); clock(g.fray,age)
    end
end
function Silk.Update(fx,aim,progress,length)
    local g=fx.groups
    fx.visible=true
    visible(g.warn,aim); visible(g.flow,aim); visible(g.sight,aim); visible(g.gather,aim)
    visible(g.bolt,not aim); visible(g.shed,not aim)
    if aim then
        clock(g.warn,progress); clock(g.gather,progress); clock(g.sight,progress); clock(g.flow,progress)
        local pulse=(progress*3)%1
        transform(g.flow,1-.43*pulse,.91,-.046*pulse,18*pulse)
        transform(g.gather,1-.35*pulse,math.min(1,.52/length)*(1-.30*pulse),-.5,110*progress)
    else
        clock(g.bolt,progress); clock(g.shed,progress*.55)
        transform(g.bolt,1,1,0,120*progress)
        transform(g.shed,.48+.50*math.min(1,progress*3),1,0,-63*progress)
    end
end
function Silk.Hide(fx)
    fx.visible=false
    for _,g in pairs(fx.groups) do visible(g,false) end
end
return Silk
