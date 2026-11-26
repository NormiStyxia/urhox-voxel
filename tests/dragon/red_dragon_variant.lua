-- Exercise the production rig builder, recording its final voxel grids and skinned membrane meshes.
package.path='scripts/?.lua;'..package.path
local Mock=require('tests.combat.weapon_mock')
Vector3.RIGHT=Vector3(1,0,0)
local euler=Quaternion
Quaternion=function(a,b,c,d)
    if type(a)=='table' then local q=euler();q:FromAxes(a,b,c);return q end
    if type(a)=='number' and type(b)=='table' then
        local angle=math.rad(a)/2
        return Quaternion(math.cos(angle),b.x*math.sin(angle),b.y*math.sin(angle),b.z*math.sin(angle))
    end
    if d then local q=euler();q.w,q.x,q.y,q.z=a,b,c,d;return q end
    return euler(a,b,c)
end
local newGeometry=Mock.CustomGeometry
Mock.CustomGeometry=function(...)
    local geom=newGeometry(...)
    local assign=geom.SetMaterial
    function geom:SetMaterial(mat) return assign(self,0,mat) end
    return geom
end
local newMaterial=Material.new
function Material:new()
    local m=newMaterial()
    function m:SetSurfaceShader(path) return path=='Shaders/BLGL/DragonMembrane.shader' end
    return m
end
local world={palette={}}
function world:GetPaletteMaterial() return {Clone=function()return {}end,GetTechnique=function()end} end
function world:SetPaletteEntry(slot,col) self.palette[slot]=col end
function world:SetPaletteEntryPBR(slot) assert(self.palette[slot]) end
function world:CreateVolume(w,h,d,size)
    local node=Mock.Node('volume')
    local grid={cells={},colors={}}
    function grid:SetSolid(i,j,k,on)
        assert(on and i>=0 and i<w and j>=0 and j<h and k>=0 and k<d)
    end
    function grid:SetVoxelMaterial(i,j,k,slot)
        assert(world.palette[slot],'unmapped voxel')
        self.cells[#self.cells+1]={i,j,k,slot}
        self.colors[slot]=(self.colors[slot] or 0)+1
    end
    return {size=size,GetNode=function()return node end,GetGrid=function()return grid end,
        RebuildGeometry=function()assert(#grid.cells>0)end,Dispose=function()node:Remove()end}
end
local Rig=require('dragon.DragonRig')
local Variants=require('dragon.DragonVariants')
local scene=Mock.Node('scene')
local function build(id)
    return Rig.Build(scene,world,nil,Variants.Get(id))
end
local function count(rig)
    local n=0
    for _,p in pairs(rig.parts) do n=n+p.voxels end
    return n
end

local expected={small=19016,medium=21833,large=52465,red_dragon=65409}
local medium=build('medium')
local old={}
for slot,c in pairs(world.palette) do old[slot]=c end
local red=build('red_dragon')
assert(count(red)==expected.red_dragon and count(medium)==expected.medium, tostring(count(red)))
local spec=red.spec
local P=spec.PAL
assert(spec.id=='red_dragon' and Variants.ORDER[4]==spec.id and Variants.Name(spec.id)==spec.name)
for slot,c in pairs(old) do assert(world.palette[slot]==c,'red rig modified blue palette') end
assert(#red.order==#medium.order)
for i,name in ipairs(medium.order) do
    assert(red.order[i]==name and red.parents[name]==medium.parents[name])

end
local function chainLength(rig,names)
    local total=0
    for i=2,#names do
        local a,b=rig.pivots[names[i-1]],rig.pivots[names[i]]
        total=total+math.sqrt((b[1]-a[1])^2+(b[2]-a[2])^2+(b[3]-a[3])^2)
    end
    return total
end
local neck={'neck1','neck2','neck3','neck4','head'}
local tail={'tail1','tail2','tail3','tail4','tail5','tail6','tail7','tail8'}
local pv=red.pivots
assert(chainLength(red,neck)>1.22*chainLength(medium,neck))
assert(chainLength(red,tail)>1.24*chainLength(medium,tail))
assert(pv.neck2[3]<pv.neck1[3] and pv.head[3]>pv.neck3[3] and pv.tail8[2]>pv.tail6[2])
assert(pv.chest[2]>medium.pivots.chest[2] and spec.footRest.F[2]==0 and spec.footRest.H[2]==0)
assert(red.sockets.mouth and red.sockets.saddle and spec.WING.wrist[1]>medium.spec.WING.wrist[1])
local white=spec.PALETTE[P.WHITE]
assert(white[1]==1 and white[2]==1 and white[3]==1)
for slot,rgb in pairs({[P.JADE]=0xF7F2E8,[P.BLUE_X]=0x141216,[P.GOLD]=0xC89B3C,[P.PUPIL]=0x100F13,[P.CLAW]=0xDFB03E,
    [P.IVORY]=0xFFF2DB,[P.BLUE_L]=0x8C1628,[P.BLUE_L2]=0x7A1224}) do
    local c=spec.PALETTE[slot]
    assert(math.floor(c[1]*255+.5)*65536+math.floor(c[2]*255+.5)*256+math.floor(c[3]*255+.5)==rgb)
end
assert(P.EYE==P.PUPIL)
local eyeSlots={eye=P.WHITE,pupil=P.PUPIL}
-- Compare the undeformed eye definitions, including both mirrored copies.
local function classicEyes(source)
    local boxes={}
    for _,p in ipairs(source.ExpandRaw()) do
        if eyeSlots[p.tag] or p.tag=='eyelid' then
            local key=p.tag..(p.c[1]>0 and '_R' or '_L')
            assert(not boxes[key] and p.type=='box' and not p.mask and not p.paint)
            boxes[key]=p
        end
    end
    return boxes
end
local originals=classicEyes(medium.spec)
local variant=classicEyes(require('dragon.RedDragonSpec'))
for key,p in pairs(originals) do
    local q=assert(variant[key])
    assert(q.prio==p.prio and q.worldSpace==p.worldSpace and q.sym==p.sym)
    for i=1,3 do assert(q.c[i]==p.c[i] and q.h[i]==p.h[i]) end
end
local eyes,segments,ends={},{},{}
local keyedParts={}
local chestKnot,loops,streamers=nil,{},{}
local toothCount,claws,brows=0,0,0
for _,prim in ipairs(spec.Expand()) do
    assert(prim.tag~='iris','the black-and-white eye must have no iris overlay')
    if prim.tag=='chestKnot' then
        assert(prim.bone=='chest' and not prim.paint)
        chestKnot=prim.c
    elseif prim.tag=='chestBowLoop' or prim.tag=='chestStreamer' then
        assert(prim.bone=='chest' and not prim.paint)
        local dst=prim.tag=='chestBowLoop' and loops or streamers
        local side=prim.base[1]<0 and 'L' or 'R'
        dst[side]=dst[side] and math.min(dst[side],prim.bmin[2]) or prim.bmin[2]
    end
    if prim.tag=='mane' or prim.tag=='pauldron' or prim.tag=='tasset' or prim.tag=='greave' then
        assert(prim.type=='fin' and type(prim.color)=='function')
        keyedParts[prim.bone]=prim.tag
    end
    if prim.tag=='horn' then
        assert(prim.color==P.JADE)
        local start,finish=table.concat(prim.a,','),table.concat(prim.b,',')
        assert(not segments[start] and not ends[finish],'horns must never fork or merge')
        segments[start],ends[finish]=prim,true
    elseif eyeSlots[prim.tag] then
        local slot=eyeSlots[prim.tag]
        assert(prim.type=="box" and prim.color==slot and not prim.paint and not prim.mask)
        eyes[#eyes+1]={slot=slot,center=Vector3(table.unpack(prim.c))}
    elseif prim.tag=='claw' then
        assert(prim.color==P.CLAW)
        claws=claws+1
    elseif prim.tag=='eyelid' then
        assert(prim.type=='box' and prim.color==P.BLUE_X and prim.prio==.2)
        brows=brows+1
    elseif prim.tag=='tooth' then
        assert(prim.color==P.WHITE)
        toothCount=toothCount+1
    end
end
local horns={left={},right={}}
for start,root in pairs(segments) do
    if not ends[start] then
        local length,span,segment=0,0,root
        local tip
        repeat
            tip=segment.b
            assert(tip[3]<segment.a[3] and segment.r[2]<segment.r[1])
            length=length+(Vector3(table.unpack(tip))-Vector3(table.unpack(segment.a))):Length()
            span=math.max(span,math.abs(tip[1]))
            segment=segments[table.concat(tip,',')]
        until not segment
        assert(tip[2]>root.a[2] and math.abs(tip[1])<span-.10,'horn must sweep up and inward')
        local side=root.a[1]<0 and horns.left or horns.right
        side[#side+1]={height=root.a[2],length=length,tip=tip}
    end
end
local hornRatio
for _,side in pairs(horns) do
    assert(#side==2,'each temple must have two independent roots')
    table.sort(side,function(a,b) return a.height<b.height end)
    assert(side[2].height-side[1].height>.15)
    hornRatio=side[1].length/side[2].length
    assert(hornRatio>=.55 and hornRatio<=.60)
    assert(side[2].tip[3]<side[1].tip[3] and side[2].tip[2]>side[1].tip[2])
end
assert(#eyes==4 and brows==2 and claws==16 and toothCount>0)

-- Only count the outermost voxel along each side-view ray, so buried eye paint cannot pass.
local head=red.parts.head
local surface={left={},right={}}
for _,v in ipairs(head.volume:GetGrid().cells) do
    local center=head.node:LocalToWorld(Vector3((v[1]+.5)*head.size,(v[2]+.5)*head.size,(v[3]+.5)*head.size))
    local side=center.x<0 and surface.left or surface.right
    local key=v[2]..','..v[3]
    if not side[key] or math.abs(center.x)>math.abs(side[key].center.x) then
        side[key]={slot=v[4],center=center}
    end
end
for _,eye in ipairs(eyes) do
    local seen=0
    local side=eye.center.x<0 and surface.left or surface.right
    for _,v in pairs(side) do
        if v.slot==eye.slot and (v.center-eye.center):Length()<.22 then
            seen=seen+1
        end
    end
    assert(seen>=3,'missing exposed white or black in the final eye')
end

-- Trace the finished binding on the voxel grid. Missing stitches, a separate
-- stripe, or a horizontal band would fail either connectivity or the side profile.
local function checkShoulderBinding(part)
    local points,stack={},{}
    local front,back,lowest
    for _,v in ipairs(part.volume:GetGrid().cells) do
        if v[4]==P.GOLD then
            local pos=part.node:LocalToWorld(Vector3((v[1]+.5)*part.size,(v[2]+.5)*part.size,(v[3]+.5)*part.size))
            points[table.concat({v[1],v[2],v[3]},',')]=v
            stack[1]=v
            if not front or pos.z>front.z then front=pos end
            if not back or pos.z<back.z then back=pos end
            if not lowest or pos.y<lowest.y then lowest=pos end
        end
    end
    assert(front and front.y>lowest.y+.18 and back.y>lowest.y+1 and front.z-back.z>1.25)
    local checked=0
    while #stack>0 do
        local v=table.remove(stack)
        local k=table.concat({v[1],v[2],v[3]},',')
        if points[k] then
            points[k]=nil
            checked=checked+1
            for axis=1,3 do
                for _,sign in ipairs({-1,1}) do
                    local q={v[1],v[2],v[3]}
                    q[axis]=q[axis]+sign
                    local neighbour=points[table.concat(q,',')]
                    if neighbour then stack[#stack+1]=neighbour end
                end
            end
        end
    end
    assert(next(points)==nil,'shoulder binding must be a single face-connected curve')
    return checked
end
local rightRim=checkShoulderBinding(red.parts.armU_R)
assert(checkShoulderBinding(red.parts.armU_L)==rightRim)
print(('swept pauldrons: one connected lower rim of %d voxels per shoulder'):format(rightRim))

assert(chestKnot[1]==0 and loops.L and loops.R)
for _,side in ipairs({'L','R'}) do
    assert(streamers[side]<chestKnot[2]-1.25)
    local shoulder=red.parts['armU_'..side].volume:GetGrid().colors
    local beam=red.parts['wfore_'..side].volume:GetGrid().colors
    for _,slot in ipairs({P.RIBBON,P.VERMILION,P.ANTHER}) do
        assert(shoulder[slot] and beam[slot],'missing silk or stamen on '..side)
    end
    assert(shoulder[P.ANTHER]<shoulder[P.RIBBON],'anthers should only be small accents')
    for _,bone in ipairs({'armU_','legU_'}) do
        local enamel=red.parts[bone..side].volume:GetGrid().colors
        for _,slot in ipairs({P.FOLD,P.MOUTH,P.BLUE_D,P.BLUE_X}) do assert(enamel[slot],'missing armor gradient') end
    end
end
local chestColors=red.parts.chest.volume:GetGrid().colors
assert(chestColors[P.VERMILION] and chestColors[P.RIBBON] and chestColors[P.IVORY])
for slot in pairs(head.volume:GetGrid().colors) do
    local c=spec.PALETTE[slot]
    assert(c[3]-c[1]<.2,'blue left on final head')
end
print('black-and-white eyes, two chest streamers, both lacquer gradients and bilateral embroidered pauldrons/spars verified')
assert(not keyedParts.neck1)
for i=2,4 do assert(keyedParts['neck'..i]=='mane') end
for _,prim in ipairs(spec.Expand()) do
    if prim.bone=='neck1' or prim.bone=='chest' then
        assert(prim.tag~='spike' and prim.tag~='mane','spine inside saddle area')
    end
end
for _,side in ipairs({'_R','_L'}) do
    assert(keyedParts['armU'..side]=='pauldron' and keyedParts['legU'..side]=='tasset')
    for _,limb in ipairs({'armL','legL','legM'}) do assert(keyedParts[limb..side]=='greave') end
end
for bone in pairs(keyedParts) do
    local colors=red.parts[bone].volume:GetGrid().colors
    assert(colors[P.BLUE_X] and colors[P.GOLD],bone..' must have voxelized black plates and gold edging')
    if keyedParts[bone]=='mane' then assert(colors[P.BLUE_L]) end
end
for _,bone in ipairs({'chest','waist','pelvis'}) do
    local colors=red.parts[bone].volume:GetGrid().colors
    assert(not colors[P.BLUE_D] and not colors[P.GOLD],'joint armor spilled onto the belly')
end
print(('paired horns: short/long %.1f%%; classic inset eye boxes; upper cervical fans and a clear saddle and bilateral joint armor'):format(hornRatio*100))
local hooks=spec.WingBonePrims(spec.WING)
local firstHook,lastHook
for _,p in ipairs(hooks) do
    if p.tag=='wingHook' then
        assert(p.bone=='whand' and p.r[1]>=p.r[2])
        if lastHook then
            for k=1,3 do assert(lastHook.b[k]==p.a[k]) end
        else firstHook=p end
        lastHook=p
    end
end
assert(firstHook and lastHook.b[2]<firstHook.a[2]-.4 and lastHook.b[1]<firstHook.a[1]-.5
    and lastHook.b[2]>lastHook.a[2] and lastHook.b[3]<lastHook.a[3])
local nails,wingGold,wingCells=0,0,0
for bone,p in pairs(red.parts) do
    if p.volume then
        local grid=p.volume:GetGrid()
        for slot in pairs(grid.colors) do assert(spec.PALETTE[slot] and not medium.spec.PALETTE[slot]) end
        if p.wing then
            wingCells=wingCells+p.voxels
            wingGold=wingGold+(grid.colors[P.GOLD] or 0)
            if bone:match('^whand_') then assert(grid.colors[P.JADE],'missing voxelized wrist hook') end
        end
        if bone:match('^hand_') or bone:match('^foot_') then
            assert(grid.colors[P.CLAW] and grid.colors[P.BLUE_X])
            nails=nails+grid.colors[P.CLAW]
        else assert(not grid.colors[P.CLAW],'nail gold outside foot') end
        if grid.colors[P.GOLD] then
            assert((p.wing or keyedParts[bone] or bone=="head") and grid.colors[P.BLUE_X] and grid.colors[P.GOLD]<grid.colors[P.BLUE_X])
        end
    end
end
assert(wingGold>0 and wingGold/wingCells<.12)
assert(head.volume:GetGrid().colors[P.JADE]>100)
for _,bone in ipairs({'tail2','tail4','tail6'}) do
    local colors=red.parts[bone].volume:GetGrid().colors
    assert(colors[P.RIBBON] and colors[P.FOLD],'missing tied ribbon on '..bone)
end
local inkPanel,redPanel,ivoryPanel,rimPanel=0,0,0,0
for i,side in ipairs(red.membranes) do
    local blue=medium.membranes[i]
    assert(side.cells==red.membranes[1].cells and side.verts>0 and #side.tris==#blue.tris)
    for k,tri in ipairs(side.tris) do
        for n=1,3 do assert(tri[n]==blue.tris[k][n]) end
    end
    local cells={}
    local step=spec.VOXEL_WING
    local function key(x,z) return x..','..z end
    -- Each face is two triangles; its first vertex is the same grid corner for every top quad.
    for k=1,side.verts,6 do
        local v=side.geom.vertices[k]
        for n=k,k+5 do
            local uv=side.geom.vertices[n].uv
            assert(uv.x>=side.triBase and uv.x<side.triBase+#side.tris)
        end
        if v.normal.y==1 then
            local x,z=math.floor(v.position.x/step+.5),math.floor(v.position.z/step+.5)
            local rim=v.color.r==spec.PALETTE[P.GOLD][1]
            cells[key(x,z)]={x=x,z=z,rim=rim}
            if rim then rimPanel=rimPanel+1
            elseif v.color.r==spec.PALETTE[P.IVORY][1] then ivoryPanel=ivoryPanel+1
            elseif v.color.r==spec.PALETTE[P.BLUE_X][1] then inkPanel=inkPanel+1
            else redPanel=redPanel+1 end
        end
    end
    for _,c in pairs(cells) do
        local x,z=c.x,c.z
        local edge=not (cells[key(x-1,z)] and cells[key(x+1,z)] and cells[key(x,z-1)] and cells[key(x,z+1)])
        assert(c.rim==edge,'wing rim must trace exactly the single outermost row')
    end
end
assert(inkPanel+redPanel+ivoryPanel+rimPanel==red.membranes[1].cells*2 and rimPanel>0)
local whiteShare=ivoryPanel/(inkPanel+redPanel+ivoryPanel+rimPanel)
assert(whiteShare>.50 and whiteShare<.80 and redPanel>inkPanel and inkPanel>0,'ivory ground and two embroidery colors')

local tip=red.parts.tail8
local s=tip.size
local rotation=tip.node.rotation
local origin=Quaternion(rotation.w,-rotation.x,-rotation.y,-rotation.z)*tip.node.position
local columns,mirror,white,ink,crimson,left,right={}, {},0,0,0,0,0
local maxSpan,maxBack,maxLayers=0,0,0
for _,v in ipairs(tip.volume:GetGrid().cells) do
    local center=origin+Vector3((v[1]+.5)*s,(v[2]+.5)*s,(v[3]+.5)*s)
    local back=center.z-.08
    if back>.20 then
        local x,y,z=math.floor(center.x/s+.5),v[2],v[3]
        local key=x..','..z
        columns[key]=(columns[key] or 0)+1
        maxLayers=math.max(maxLayers,columns[key])
        mirror[x..','..y..','..z]=v[4]
        if x<0 then left=left+1 else right=right+1 end
        maxSpan,maxBack=math.max(maxSpan,math.abs(center.x)),math.max(maxBack,back)
        assert(x~=0,'tail fins must part behind the stalk')
        if v[4]==P.IVORY then white=white+1
        elseif v[4]==P.BLUE_X then ink=ink+1
        else assert(v[4]==P.MEM or v[4]==P.MEM2);crimson=crimson+1 end
    end
end
for key,slot in pairs(mirror) do
    local x,yz=key:match('^(%-?%d+),(.+)$')
    assert(mirror[(-tonumber(x))..','..yz]==slot,'asymmetric fin')
end
assert(ink>0 and crimson>0)
assert(left==right and left>100 and white>left*.30 and white<left*1.6)
assert(maxBack>1.18 and maxSpan>.53 and maxLayers<=3,'swallowtail span, sweep or thickness')
print(('16 gold nails (%d voxels), 2 wrist hooks; membrane rim %d cells, leading bones %d/%d gold'):format(nails,rimPanel,wingGold,wingCells))
print(('red dragon: %d bones, %d voxels/cells, ivory wing area %.1f%%; paired fins %d/%d distal voxels, max %d layers')
    :format(#red.order,count(red),100*whiteShare,left,right,maxLayers))

-- The rest arch follows the same animated joints on each wing and does not accumulate.
local Pose=require('dragon.DragonPose')
local Poses=require('dragon.DragonPoses')
-- Saddle-space envelopes from the seated YSM hips/knees, torso and hair.
-- Inflate by the voxel's half-diagonal so even a touching corner is caught.
local seated={
    {x=.34,y0=-.32,y1=.10,z0=-.09,z1=.43},
    {x=.26,y0=.10,y1=.44,z0=-.20,z1=.21},
    {x=.31,y0=.44,y1=1.04,z0=-.22,z1=.25},
}
local seat=red.sockets.saddle
for _,motion in ipairs({{}, {pitch=2,curve=2}, {pitch=9,curve=1,yaw=3}, {pitch=58,curve=-4}}) do
    local pose=Pose.New()
    Poses.Neck(pose,motion)
    Pose.Apply(red,pose)
    local origin,q=seat.worldPosition,seat.worldRotation
    local inverse=Quaternion(q.w,-q.x,-q.y,-q.z)
    for n=1,4 do
        local part=red.parts['neck'..n]
        local offset=inverse*(part.node.worldPosition-origin)
        local rotation=inverse*part.node.worldRotation
        local pad=part.size*math.sqrt(3)*.5
        for _,c in ipairs(part.volume:GetGrid().cells) do
            local p=offset+rotation*Vector3((c[1]+.5)*part.size,(c[2]+.5)*part.size,(c[3]+.5)*part.size)
            for _,box in ipairs(seated) do
                assert(math.abs(p.x)>box.x+pad or p.y<box.y0-pad or p.y>box.y1+pad
                    or p.z<box.z0-pad or p.z>box.z1+pad,'neck'..n..' enters seated rider envelope')
            end
        end
    end
end
print('all four neck grids clear seated legs, torso and head in four sampled poses')
for _,wing in ipairs({Poses.WING_FOLD,Poses.WING_DISPLAY,Poses.WING_SPREAD}) do
    local pose=Pose.New()
    Poses.Wings(pose,wing)
    Pose.Apply(red,pose)
    local wrist=red.bones.whand_R
    local direction=wrist.worldRotation*Vector3.RIGHT
    Pose.Apply(red,pose)
    assert((wrist.worldRotation*Vector3.RIGHT-direction):Length()<1e-7)
    local other=red.bones.whand_L.worldRotation*Vector3(-1,0,0)
    assert((other-Vector3(-direction.x,direction.y,direction.z)):Length()<1e-7)
end
red:ResetPose()
assert((red.bones.whand_R.rotation*Vector3.RIGHT).y<-.4)

for _,id in ipairs({'small','large','medium'}) do
    local rig=build(id)
    assert(rig.spec.id==id and not rig.spec.MembraneColor and count(rig)==expected[id])
    for slot in pairs(spec.PALETTE) do assert(world.palette[slot].r==spec.PALETTE[slot][1]) end
    rig:Destroy()
end
red:Destroy()
medium:Destroy()
