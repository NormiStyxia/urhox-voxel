-- Shoreline, streams, bedrock, buttress roots and vegetation at ground level.
local Layout = require("ruins.TreeIslandLayout")
local Voxels = require("ruins.TreeIslandVoxels")
local clamp = Layout.clamp
local C = Voxels.C
local chunk = Voxels.chunk
local columns = Voxels.columns
local span = Voxels.span
local woodFace = Voxels.woodFace
local Meadow = require("ruins.TreeMeadow")
local Noise = require("ruins.Noise")
local checkpoint = require("ruins.BuildScheduler").Checkpoint
local abs, floor, ceil, sin, cos, sqrt, min, max, pi = math.abs, math.floor, math.ceil, math.sin, math.cos, math.sqrt, math.min, math.max, math.pi
local M = {}

-- The shoreline is a single positive polar radius for every angle. Both
-- streams change only the elevation of the surface and spill over its edge.
local function shore(x,z)
    local u,v=x/60,z/55
    local a=math.atan(v,u)
    return 55*(1+.019*sin(3*a+.4)+.014*cos(5*a)-.012*sin(9*a)-sqrt(u*u+v*v))
end
-- A shallow side channel joins the two streams below the arrival bridge.
local function channelAxis(x) return -34+1.25*sin(x*.23) end
local function waterCourse(x,z)
    if z>8 then return end
    local side=x<0 and -1 or 1
    local axis=side*(14.5-.13*z+2*sin(.13*z+side))
    local width=1.15+1.55*max(0,cos((z+side*2)*.39))^4
    local d=abs(x-axis)
    if abs(x)<abs(axis) then
        local cross=abs(z-channelAxis(x))
        if cross/1.25<d/width then d,width=cross,1.25 end
    end
    local level=1.5-.5*floor(max(0,-z+3+side)/8)
    if abs(z-channelAxis(x))<3 and abs(x)<abs(axis)-2 then level=-.5 end
    return level,d-width,d/width
end

local function surface(x,z)
    local edge=shore(x,z)
    if edge<0 then return end
    local n=Noise.Value2(x*.23,z*.23,91)
    local t=Noise.Value2(x*.063,z*.063,17)
    local y=1+2*t+.75*n+1.2*sin(.074*z+.8)*sin(.066*x)
    local nearBase=clamp((sqrt(x*x+z*z)-17)/10)
    y=y*nearBase
    local level,d,bank=waterCourse(x,z)
    if d then
        if d<=0 then y=level-.5-.5*floor(2.5*(1-bank*bank))
        else y=y+(level+.5-y)*clamp(1-d/4)^2; level=nil end
    end
    if not level then
        if x*x+(z-Layout.PERCH_Z)^2<(Layout.PERCH_RADIUS+.75)^2 then y=min(y,1) end
        if abs(x)<3.3 and z<0 and z>Layout.PERCH_Z then y=min(y,0) end
    end
    if z< -4 and z>=-29 then
        for _,p in ipairs(Layout.walks) do
            if p.a<=2.5 or p.b<=2.5 then
                local h=Layout.pathHeight(p,x,z)
                if h and not level then y=min(y,h-.5) end
            end
        end
        if abs(x-Layout.liftX)<2 and abs(z-Layout.liftZ)<2 then y=min(y,1.75) end
    end
    y=.5*floor(y*2)
    return y,level,n,edge
end

local function land(x,z)
    local y,level,n,edge=surface(x,z)
    if not y then return end
    -- An irregular, deep keel with shelves of broken basalt beneath the lip.
    local r=1-clamp(edge/55)
    local cliff=Noise.Value2(x*.16,z*.16,53)
    local tooth=max(0,(cliff-.54)*2.25)^2
    local under=-3.5-29*(1-r)^.82-3.5*cliff-5*tooth-1.6*n
    return y,.5*floor(under*2),level,n
end
-- Flat receivers and falling sheets use the HomeIsland vertex convention.
-- Keep the actual wet runs for choosing the reflected terrace from the bank.
function M.BuildStreamSurface(ctx,scene)
    local o=ctx.origin
    local node=scene:CreateChild("TreeSpring")
    node.position=o
    local g=node:CreateComponent("CustomGeometry")
    g.viewMask=0x10000000
    g:BeginGeometry(0,TRIANGLE_LIST)
    local rows={}
    for _,chunk in ipairs(ctx.chunks) do
        if chunk.shader=="HomeSpring" then
            local v=chunk.volume
            local pos=v:GetNode().position-o
            local grid=v:GetGrid()
            for k=0,chunk.nz-1 do
                checkpoint()
                local z=pos.z+k*.5
                for i=0,chunk.nx-1 do
                    local x=pos.x+i*.5
                    local bed,level=surface(x+.25,z+.25)
                    if level then
                        local j=floor((level-pos.y)*2)-1
                        if j>=0 and j<chunk.ny and grid:IsSolid(i,j,k) then
                            rows[z]=rows[z] or {}
                            rows[z][x]={bed=bed,h=level-.055}
                        end
                    end
                end
            end
        end
    end
    local function at(x,z)
        local row=rows[floor(z*2)*.5]
        return row and row[floor(x*2)*.5]
    end
    local runs,levels={},{}
    local function poolVertex(x,h,z,lip)
        local _,_,bank=waterCourse(x,min(z,8))
        local foam=.3*clamp((bank-.72)/.30)
        g:DefineVertex(Vector3(x,h,z));g:DefineNormal(Vector3.UP)
        g:DefineTexCoord(Vector2(x,z));g:DefineColor(Color(0,foam,0,lip and 0 or 1))
    end
    local function fallVertex(x,z,h,t,u,drop,lean)
        g:DefineVertex(Vector3(x,h-drop*t,z-lean*t*t))
        g:DefineNormal(Vector3(0,2*lean*t/drop,-1):Normalized())
        g:DefineTexCoord(Vector2(u,drop*t))
        g:DefineColor(Color(1,0,min(1,drop/12),1))
    end
    local outlets={}
    local function curtain(x0,x1,z,h,bottom)
        local drop=h-bottom
        -- 微小落差（缓坡、溪流小阶梯）不生成独立水帘面片，避免在水面上切出突兀的发光白色横杠
        if drop < 1.2 then return end
        local bands=max(1,ceil(drop))
        local lean=min(.55,drop*.12)
        for j=0,bands-1 do
            local t,b=j/bands,(j+1)/bands
            for x=x0,x1-.25,.5 do
                local u,v=(x-x0)/(x1-x0),(x+.5-x0)/(x1-x0)
                fallVertex(x,z,h,t,u,drop,lean);fallVertex(x+.5,z,h,t,v,drop,lean)
                fallVertex(x+.5,z,h,b,v,drop,lean);fallVertex(x,z,h,t,u,drop,lean)
                fallVertex(x+.5,z,h,b,v,drop,lean);fallVertex(x,z,h,b,u,drop,lean)
            end
        end
        if drop>3 then
            local side=x0<0 and 1 or 2
            local best=outlets[side]
            if not best or best.width<x1-x0 then
                outlets[side]={x=(x0+x1)*.5,z=z-lean,y=bottom,width=x1-x0}
            end
        end
    end
    for z=-58,8,.5 do
        local row=rows[z]
        if row then
            local run,lip
            for x=-29,29,.5 do
                local cell=row[x]
                local h=cell and cell.h
                if run and run.h~=h then run.x1=x;run=nil end
                if cell and not run then
                    run={x0=x,x1=x+.5,z=z,h=h}
                    runs[#runs+1]=run
                    levels[h]=true
                end
                local bottom
                if cell then
                    local nextCell=at(x+.25,z-.25)
                    if nextCell and nextCell.h<h then bottom=nextCell.h
                    elseif not nextCell and shore(x+.25,z-.25)<0 then bottom=-10.6 end
                    poolVertex(x,h,z,bottom);poolVertex(x,h,z+.5);poolVertex(x+.5,h,z+.5)
                    poolVertex(x,h,z,bottom);poolVertex(x+.5,h,z+.5);poolVertex(x+.5,h,z,bottom)
                end
                -- Terminate each spill at its own bank. East and west outlets
                -- can share a Z row with dry meadow or a bridge between them.
                if lip and (lip.h~=h or lip.bottom~=bottom) then
                    curtain(lip.x,x,z,lip.h,lip.bottom)
                    lip=nil
                end
                if bottom and not lip then lip={x=x,h=h,bottom=bottom} end
            end
        end
    end
    g:Commit();g.castShadows=false
    local cascade=rawget(_G,"CascadeParticle")
    if cascade and cascade.SpawnEmitterAttached then
        local splash=cache:GetResource("CascadeParticleSystem","Effects/Water/WaterfallSplash.effect")
        if splash then for _,outlet in pairs(outlets) do
            cascade.SpawnEmitterAttached(splash,node,Vector3(outlet.x,outlet.y+.15,outlet.z-.22),
                Quaternion(),Vector3.ONE,false)
        end end
    end
    local mat=require("ruins.HomeIsland").CreateSpringMaterial()
    g:SetMaterial(mat)
    ctx.water={spring=mat,x=o.x,z=o.z,base=o.y,planarReflectionEnabled=true,
        centreX=0,centreZ=-34,level=-.555,runs=runs,levels=levels,
        poolBounds=BoundingBox(o+Vector3(-30,-4,-58),o+Vector3(30,2,9))}
    function ctx.water.bed(x,z)
        local cell=at(x,z)
        if cell then return cell.bed,cell.h end
    end
end

local function bedrock(ctx)
    local springBed=require("ruins.HomeIsland").SpringBedMaterial
    for ix=-2,1 do for iz=-2,1 do
        local x,z=ix*32,iz*29
        chunk(ctx,"base","crag_"..ix.."_"..iz,.5,{x,-42,z},{x+32,8,z+29},false,function(b)
            columns(b,function(cx,cz,i,k)
                local y,foot,wet,n=land(cx,cz)
                if not y then return end
                local d=Noise.Value2(cx*.47,cz*.47,78)
                local seam=foot+1.5+floor(n*5)*.5
                span(b,i,k,foot,seam,n>.55 and C.shale or C.basalt)
                span(b,i,k,seam,y-2,d>.4 and C.shale or C.granite)
                local vein=y-4.5+floor(n*4)*.5
                if d>.32 then span(b,i,k,max(foot,vein-.75),vein,d>.55 and C.granite or C.basalt) end
                span(b,i,k,y-2,y-.5,d>.55 and C.sunstone or C.granite)
                local ground=n>.67 and C.moss or n<.31 and C.fern or C.grass
                if d>.68 and shore(cx,cz)<3+n*4 then ground=C.sunstone end
                span(b,i,k,y-.5,y,wet and springBed(cx,cz) or ground)
            end)
        end)
    end end
    for _,side in ipairs({-1,1}) do
        local x=side==-1 and -29 or 0
        chunk(ctx,"base","cascade_"..side,.5,{x,-15,-58},{x+29,2,9},true,function(b)
            columns(b,function(cx,cz,i,k)
                local bed,level=surface(cx,cz)
                if not level then return end
                local below,nextLevel=surface(cx,cz-.5)
                local bottom=not below and -10-3*Noise.Value2(cx,2,81) or nextLevel and min(bed,nextLevel-.25) or bed
                local _,_,bank=waterCourse(cx,cz)
                local foam=bottom<level-.55 or bank>.87
                span(b,i,k,bottom,level,foam and (i%3==0 and C.water or C.foam) or C.jade)
            end)
        end)
    end
end

-- A buttress is a wedge of wood rooted in every underlying terrain column.
-- Each blade fans out tangentially at its base and disappears below moss at its tip.
local ROOTS={{-148,37,5.4,9},{-42,35.5,6,8.5},{15,39,5,8},{76,36,5.8,9.5},{143,34.5,6.2,9}}
local function rootMoss(ctx,index,wood,dx,dz)
    local x,z=floor(17*dx+.5),floor(17*dz+.5)
    local s=1/16
    local low,high=100,-100
    for i=-4,4 do for k=-3,3 do
        local y=woodFace(wood,x+i*.5,z+k*.5)
        if y then low=min(low,y);high=max(high,y) end
    end end
    if high<low then return end
    chunk(ctx,"base","root_moss_"..index,s,{x-2.125,low-.5,z-1.625},{x+2.125,high+.25,z+1.625},true,function(b)
        columns(b,function(u,v,i,k)
            local h=woodFace(wood,u,v)
            if not h then return end
            local d=((u-x)/2)^2+((v-z)/1.5)^2
            local mottling=Noise.Value2(u*1.7,v*1.7,index)
            if d>mottling+.38 then return end
            local thickness=mottling>.58 and 2*s or s
            -- Wrap the edge down one riser wherever this seat faces open air.
            span(b,i,k,h,h+thickness,mottling>.54 and C.moss or C.fern)
            for _,delta in ipairs({{s,0},{-s,0},{0,s},{0,-s}}) do
                local a,c=u+delta[1],v+delta[2]
                local nextH=woodFace(wood,a,c)
                if nextH and nextH<h then
                    b:Box(a-s/2,h-.375,c-s/2,a+s/2,h+thickness,c+s/2,C.fern)
                end
            end
        end)
    end)
end

local function roots(ctx)
    for index,p in ipairs(ROOTS) do
        local a=math.rad(p[1])
        local dx,dz=cos(a),sin(a)
        local reach,width,height=p[2],p[3],p[4]
        local bx,bz=dx*reach,dz*reach
        chunk(ctx,"base","buttress_"..index,.5,{min(0,bx)-8,-5,min(0,bz)-8},
            {max(0,bx)+8,13,max(0,bz)+8},false,function(b)
            columns(b,function(x,z,i,k)
                local along=x*dx+z*dz
                local t=(along-6)/(reach-6)
                if t<0 or t>1 then return end
                local side=abs(-x*dz+z*dx-2*sin(t*pi)*(index%2==0 and 1 or -1))
                local half=width*(1-t)^.64+.3
                local r=sqrt(x*x+z*z)
                if r<6.5 or side>=half or (z<0 and abs(x)<3.25) then return end
                local terrain=surface(x,z)
                local rib=height*(1-t)^1.65*(1-(side/half)^.82)^.82
                if rib<.26 then return end
                local top=terrain+rib
                if r>=10 and r<=15.5 and z<0 then
                    local t=(math.atan(x,-z)+pi/2)/pi
                    local deck=6.5+.25*min(12,floor(clamp((t-.045)/.91)*13))
                    top=min(top,deck-.75)
                end
                if z< -4 then
                    for _,path in ipairs(Layout.walks) do
                        local deck=Layout.pathHeight(path,x,z)
                        if deck and deck<=2.5 then top=min(top,deck-.5) end
                    end
                end
                if top<=terrain then return end
                local grain=sin(side*3.8+t*9)
                span(b,i,k,terrain-.5,top,grain>.65 and C.ridge or grain<-.6 and C.furrow or C.bark)
                if rib<1.3 or side/half>.7 then
                    span(b,i,k,top-.45,top,Noise.Value2(x*.45,z*.45,3)>.48 and C.moss or C.ridge)
                end
            end)
        end)
        rootMoss(ctx,index,ctx.pending[#ctx.pending].brush,dx,dz)
    end
end
-- The orchard uses one solid voxel crown per tree.
function M.PlantGardens(ctx,scene)
    local trees=require("ruins.RuinsTrees")
    local plants={{-36,-18,4.4},{-40,9,5.2},{-28,30,3.6},{-8,36,4.3},
        {21,34,5},{38,15,4.2},{41,-11,3.8},{-16,-30,1.25},{18,-33,1.1},{-5.5,-15.625,.85,14.50},{5.5,-15.625,.85,14.50}}
    for i,p in ipairs(plants) do
        local x,z,h=p[1],p[2],p[3]
        local wx,wz=ctx.origin.x+x,ctx.origin.z+z
        local base=p[4] or (ctx.field.Height(wx,wz)-ctx.origin.y)
        if h>2 then
            trees.Tree(scene,nil,wx,ctx.origin.y+base-.13,wz,{h=h,r=.46*h,trunk=.19+.025*h,
                lean=.32,leanA=i*2.4,gold=i==3 or i==7,seed=729+i*37})
        else
            trees.Bush(scene,wx,ctx.origin.y+base,wz,h*.68,Noise.Rng(729+i*37))
        end
    end
end
-- 萤火虫锚点（世界坐标）：草地与溪岸，离开石径和断崖边缘。确定性取样。
function M.MeadowSpots(ctx,count)
    local o,field,list=ctx.origin,ctx.field,{}
    local tries=0
    while #list<count and tries<count*40 do
        tries=tries+1
        local a=Noise.Hash2(tries,7)*Layout.TAU
        local r=16+34*sqrt(Noise.Hash2(tries,19))
        local x,z=r*cos(a),r*sin(a)*.92
        local y,wet=surface(x,z)
        local _,bank=waterCourse(x,z)
        local nearWater=bank and bank<2.5
        if y and shore(x,z)>3 and not wet and (nearWater or field.GrassAt(o.x+x,o.z+z)>.3) then
            list[#list+1]=Vector3(o.x+x,o.y+y,o.z+z)
        end
    end
    return list
end

function M.ReflectionPool(ctx,eye,direction)
    local w=ctx.water
    local x,y,z=eye.x-w.x,eye.y-w.base,eye.z-w.z
    -- A bridge can overlook another terrace. Prefer the surface actually
    -- under the view ray, then the nearest wet run beside the observer.
    if direction and direction.y<-.001 then
        local nearest=math.huge
        for h in pairs(w.levels) do
            local t=(h-y)/direction.y
            if t>0 and t<nearest then
                local u,v=x+t*direction.x,z+t*direction.z
                local _,level=w.bed(u,v)
                if level==h then w.centreX,w.centreZ,w.level=u,v,h;nearest=t end
            end
        end
        if nearest<math.huge then return w end
    end
    local best=math.huge
    for _,run in ipairs(w.runs) do
        local u=max(run.x0+.125,min(x,run.x1-.125))
        local v=run.z+.25
        local distance=(u-x)^2+(v-z)^2
        if distance<best then best=distance;w.centreX,w.centreZ,w.level=u,v,run.h end
    end
    return w
end

M.land = land
M.shore = shore
M.surface = surface
M.waterCourse = waterCourse
function M.Build(ctx,scene)
    Meadow.Build(ctx,scene,surface,shore,waterCourse,Layout.PERCH_Z,Layout.PERCH_RADIUS)
    bedrock(ctx)
    roots(ctx)
end

return M
