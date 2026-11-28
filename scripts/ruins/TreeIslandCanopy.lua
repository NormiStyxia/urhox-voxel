-- Carved trunk, living forks, pendant lantern sockets and the hollow crown.
local Layout = require("ruins.TreeIslandLayout")
local Voxels = require("ruins.TreeIslandVoxels")
local clamp = Layout.clamp
local joinery = Layout.joinery
local C = Voxels.C
local chunk = Voxels.chunk
local columns = Voxels.columns
local woodFace = Voxels.woodFace
local Noise = require("ruins.Noise")
local abs, floor, ceil, sin, cos, sqrt, min, max, pi = math.abs, math.floor, math.ceil, math.sin, math.cos, math.sqrt, math.min, math.max, math.pi
local M = {}

function M.BuildTrunk(ctx)
    for tier=0,5 do
        local f=2+6*tier
        local extent=tier==0 and 18 or 11.5
        chunk(ctx,"trunk","heartwood_"..tier,.25,{-extent,tier==0 and -1 or f-.5,-extent},
            {extent,f+6,extent},false,function(b)
            -- Precompute the leaning spine and root flare by height.
            local slices={}
            for j=0,b.ny-1 do
                local y=b.lmin[2]+(j+.5)*b.s
                local flare=7.4*clamp(1-max(0,y)/9)^1.8
                slices[j]={y=y,x=.9*sin(.16*y)-.42*cos(.29*y),z=.65*sin(.18*y-.6),
                    radius=9.28+.20*sin(.29*y)+flare-2*clamp((y-32)/6)}
            end
            columns(b,function(x,z,i,k)
                local r=sqrt(x*x+z*z)
                if r>extent+.3 then return end
                local rise=Layout.stair(x,z)
                local portal=Layout.threshold(x,z)
                for j=0,b.ny-1 do
                    local s=slices[j]
                    local y=s.y
                    local u,v=x-s.x,z-s.z
                    local a=math.atan(u,-v)
                    local grain=sin(12*a+.16*y+1.2*sin(3*a-.1*y))
                    local burr=clamp(1-abs(y-14)/4)*max(0,cos(2*a-.5))^8+
                        clamp(1-abs(y-22)/4)*max(0,cos(3*a+1.4))^8
                    local outer=s.radius+.32*grain+.58*burr
                    local hall=z< -5.75 and abs(x)<5.5 and y>=2 and y<7.75
                    local arch=z<0 and abs(x)<3 and y>=2 and y<5+1.65*sqrt(max(0,1-(x/3)^2))
                    local room=z< -5.5 and abs(x)<7.5 and y>=Layout.GUEST_Y and y<Layout.GUEST_Y+4.25
                    local door=portal and y>=portal and y<portal+2.75
                    local recess=r<6.05 and (y-f-rise+.625)%6<4.125
                    local m
                    if (tier==0 or y>=f) and u*u+v*v<outer^2 and r>=3.875 and not (arch or hall or door or recess or room) then
                        m=grain<-.56 and C.furrow or grain>.35 and C.ridge or C.bark
                    end
                    if y<f and r<2.25 then m=C.heartwood end
                    if tier==4 and r<5.95 and y<f and (rise<=2.25 or rise==6) then m=C.board end
                    if m and r>=6 and y>=20 and joinery(x,y,z) then m=nil end
                    if portal and r>=5.75 and r<9.75 and y<portal and y>=portal-.5 then m=C.board end
                    if y<2 and y>=1.5 and abs(x)<3 and r>=5.95 and z<0 and z>=-15 then m=C.paver end
                    if m then b:Set(i,j,k,m) end
                end
            end)
        end)
    end
end
-- Cubic centreline and radii in metres. Side shoots start on their parent's
-- actual curve; their tip positions also place the corresponding foliage.
local function at(curve,t)
    local u=1-t
    local p={}
    for axis=1,3 do
        p[axis]=u^3*curve[1][axis]+3*u*u*t*curve[2][axis]+3*u*t*t*curve[3][axis]+t^3*curve[4][axis]
    end
    return p
end

local function addShoot(branch,t,b,c,d,r0,r1)
    local curve={at(branch.spine,t),b,c,d,r0,r1}
    branch.wood[#branch.wood+1]=curve
    return curve
end
-- Voxelize a 3D sweep in short overlapping capsules. An angular flute twists
-- down the grain and a local burl swells one flank midway along each member.
local function grow(b,curve)
    local a=curve[1]
    local path=0
    for n=1,3 do
        local u,v=curve[n],curve[n+1]
        path=path+sqrt((v[1]-u[1])^2+(v[2]-u[2])^2+(v[3]-u[3])^2)
    end
    local steps=max(1,ceil(path/1.25))
    for n=1,steps do
        local e=at(curve,n/steps)
        local dx,dy,dz=e[1]-a[1],e[2]-a[2],e[3]-a[3]
        local len2=dx*dx+dy*dy+dz*dz
        local flat=max(.01,sqrt(dx*dx+dz*dz))
        local pad=max(curve[5],curve[6])+.5
        b:Shape(min(a[1],e[1])-pad,min(a[2],e[2])-pad,min(a[3],e[3])-pad,
            max(a[1],e[1])+pad,max(a[2],e[2])+pad,max(a[3],e[3])+pad,function(x,y,z)
                local u,v,w=x-a[1],y-a[2],z-a[3]
                local h=clamp((u*dx+v*dy+w*dz)/max(.0001,len2))
                u,v,w=u-h*dx,v-h*dy,w-h*dz
                local t=(n-1+h)/steps
                local angle=math.atan(v,(-u*dz+w*dx)/flat)
                local grain=sin(8*angle+4*t+sin(3*angle-5*t))
                local bulge=.31*max(0,1-abs(t-.46)*7)*max(0,cos(angle-.8))^2
                local radius=curve[5]+(curve[6]-curve[5])*t+.075*grain+bulge
                if u*u+v*v+w*w<=radius*radius and not joinery(x,y,z) then
                    local crossgrain=((x-curve[1][1])*(curve[4][3]-curve[1][3])-
                        (z-curve[1][3])*(curve[4][1]-curve[1][1]))/max(1,path)
                    local stripe=sin(2.45*crossgrain+.40*y+.75*sin(.22*y+x*.1))
                    return stripe>.54 and C.ridge or stripe<-.80 and C.furrow or C.bark
                end
            end)
        a=e
    end
end

local function scaffold()
    local branches,clouds={},{}
    local function main(name,group,a,b,c,d,r0,r1,lantern)
        local spine={a,b,c,d,r0,r1}
        local branch={name=name,group=group,spine=spine,wood={spine},lantern=lantern}
        branches[#branches+1]=branch
        return branch
    end
    local function leafy(branch,t,b,c,tip,rx,ry,rz,warm)
        addShoot(branch,t,b,c,tip,1.6,.85)
        -- The shoot enters through the lower skin of its own fan. Smaller
        -- lobes overlap the shoulder instead of repeating one level ellipsoid.
        local summit=ry>12
        local cy=summit and 47.5 or tip[2]+ry*.52
        local seed=#clouds+11
        clouds[#clouds+1]={tip[1],cy,tip[3],rx,ry,rz,warm}
        for bud=1,9 do
            local a=seed+bud*Layout.TAU/9
            local w=.28+.17*Noise.Hash2(seed,bud)
            local lift=summit and (-.07+.22*sin(a*2+seed)) or .25+.42*sin(a*2+seed)
            clouds[#clouds+1]={tip[1]+.78*rx*cos(a),cy+ry*lift,
                tip[3]+.78*rz*sin(a),rx*w,ry*(w+.14),rz*w,warm and bud%6~=0}
        end
    end
    local sw=main("southwest_bough","trunk",{-5.5,22.5,-2.75},{-8,23,-5.5},
        {-14.5,27.5,-12.75},{-19.25,33.5,-13.75},2.4,1.85,.45)
    local se=main("southeast_bough","trunk",{5.75,22.75,-6},{10,23,-11},
        {17,29,-11.5},{22.75,32.5,-13.75},2.3,1.8,.93)
    local nw=main("northwest_bough","trunk",{-5,24.5,3.75},{-8,25.25,7.75},
        {-12.25,32,13.5},{-18,37.25,15},2.4,1.8,.76)
    local ne=main("northeast_bough","trunk",{5,25.5,4.75},{8,25.75,9.5},
        {13.5,33.5,11},{18,37.75,15.5},2.3,1.8,.67)
    local south=main("south_bough","trunk",{-3,25,-6.75},{-4.75,25.5,-12},
        {-7.5,30,-18},{-6.75,36.25,-23.75},2.25,2.15,.72)

    -- Split each southern limb into two continuous timber saddles. Each
    -- saddle passes through the inner and outer column foot on its side.
    for i,p in ipairs(Layout.PORCHES) do
        for _,side in ipairs({-1,1}) do
            local branch=i==1 and sw or i==2 and se or side==-1 and nw or ne
            local sx=p.q==3 and -1 or 1
            local function seat(depth,y,lateral)
                if p.q==2 then return {lateral,y,depth} end
                return {sx*depth,y,p.shift+lateral}
            end
            local fork=seat(14.75,p.y-1.65,side*3.5)
            addShoot(branch,i==3 and .29 or .33,seat(10,p.y-3.8,side*.8),
                seat(12.25,p.y-2.3,side*3.1),fork,1.95,1.65)
            branch.wood[#branch.wood+1]={fork,seat(16.5,p.y-1.8,side*3.85),
                seat(18.25,p.y-1.9,side*4),seat(20.75,p.y-1.6,side*3.5),1.65,1.55}
        end
    end
    -- A living ridge underneath each winding access stair. Its top follows
    -- the stepped deck where the stair crosses the fork.
    for i,p in ipairs(Layout.PORCHES) do
        local parent=i==1 and sw or i==2 and se or nw
        local function point(depth)
            local shift,h=Layout.approach(p,depth)
            if p.q==2 then return {0,h-1.4,depth} end
            return {p.q==3 and -depth or depth,h-1.4,shift}
        end
        local ridge={point(6),point(9),point(12),point(14.75),1.5,1.5}
        parent.wood[#parent.wood+1]=ridge
    end

    -- A separate living tip enters every wing, including the low, green drip line.
    leafy(sw,.86,{-27,34,-11},{-34,35,-7},{-39,35.5,-8},11.5,4.1,10,false)
    leafy(sw,1,{-23,36,-18},{-26,40,-19},{-27,38.75,-20},12,7.1,10,true)
    leafy(sw,.90,{-16,34,-10},{-16,35,-6},{-18,36,-4},7,4.7,6,true)
    leafy(se,1,{26,32,-14},{33,36,-9},{39,37,-7},12,4.5,10,false)
    leafy(se,.92,{22,34,-14},{26,39,-18},{25,38.25,-19},12,7.4,11,true)
    leafy(nw,.82,{-22,35,17},{-31,38,15},{-37.5,36.5,14},11,4.2,11,false)
    leafy(nw,1,{-20,38,21},{-23,39,22},{-22,39.5,21},13,6.9,11,true)
    leafy(nw,.86,{-16,36,23},{-9,36,30},{-7,36,32.5},12,4.7,11,false)
    leafy(ne,.84,{25,36,16},{33,39,18},{38,37.5,17},11,4.5,11,false)
    leafy(ne,1,{20,39,20},{23,40,22},{24,39.25,20},12,7.0,12,true)
    leafy(ne,.9,{17,38,22},{12,36,29},{10,35.5,32.5},10,4,10,false)
    leafy(south,1,{-8,38,-26},{-12,36,-30},{-13,34.5,-32},12,4.3,10,false)
    leafy(south,1,{-2,38,-26},{6,37,-29},{10,36.5,-32.5},10.5,4.1,10,false)
    -- Rounded central summit and two shoulders, above the fighting floor.
    leafy(ne,.71,{10,40,13},{3,44,8},{0,46,3},15.75,14,13.5,true)
    leafy(nw,.79,{-10,40,14},{-7,43,10},{-9,44,8},10,6.6,9,true)
    leafy(ne,.94,{15,46,13},{12,48,-2},{7,44,-4},9,6.9,9,true)
    return branches,clouds
end

local function forkVines(ctx,branch,wood)
    local a=at(branch.spine,.54)
    local strands={}
    local lo,hi=100,-100
    for i=-1,1 do
        local x=floor(a[1]*2)*.5+i*.625
        local z=floor(a[3]*2)*.5+i*.3125
        local h=woodFace(wood,x+.03125,z+.03125,true)
        if h then
            strands[#strands+1]={x,z,h,22+(i+1)*8}
            lo=min(lo,h-2.625);hi=max(hi,h)
        end
    end
    if #strands==0 then return end
    local q=1/16
    chunk(ctx,"trunk","fork_vines_"..branch.name.."_ivy",q,{a[1]-1.5,lo,a[3]-1.25},
        {a[1]+1.375,hi,a[3]+1.25},true,function(b)
        for _,strand in ipairs(strands) do
            local x,z,h,len=table.unpack(strand)
            for i=1,len do
                local y=h-i*q
                local bend=i%5==0 and (i%20<10 and q or -q) or 0
                b:Box(min(x,x+bend),y,z,max(x,x+bend)+q,y+q,z+q,C.fern)
                x=x+bend
                if i%6==2 then
                    local side=i%12==2 and -1 or 1
                    b:Box(x+side*q,y,z,x+side*q+q,y+2*q,z+q,C.moss)
                    b:Box(x+side*2*q,y-q,z,x+side*2*q+q,y+q,z+q,C.fern)
                end
            end
        end
    end)
end

local function boughs(ctx)
    local branches,clouds=scaffold()
    -- 每个 leafy() 的主叶团（每 10 个里的第 1 个）：夜间叶冠用它们的椭球算「叶簇法线」，
    -- 整团共用一个明暗过渡，而不是每个方块各算各的。
    ctx.lobes={}
    for i=1,#clouds,10 do ctx.lobes[#ctx.lobes+1]=clouds[i] end
    -- 主叶团（每 6 个里的第 1 个）底面中心：吊挂小灯笼的挂点
    for i=1,#clouds,6 do
        local p=clouds[i]
        local bottom=max(29.5,p[2]-p[5])
        if p[1]*p[1]+p[3]*p[3]>14^2 then ctx.canopyHooks[#ctx.canopyHooks+1]=Vector3(p[1],bottom+.35,p[3]) end
    end
    for _,branch in ipairs(branches) do
        local lo,hi={100,100,100},{-100,-100,-100}
        for _,curve in ipairs(branch.wood) do
            local pad=max(curve[5],curve[6])+.55
            for n=1,4 do for axis=1,3 do
                lo[axis]=min(lo[axis],curve[n][axis]-pad)
                hi[axis]=max(hi[axis],curve[n][axis]+pad)
            end end
        end
        chunk(ctx,branch.group,branch.name,.5,lo,hi,false,function(b)
            for _,curve in ipairs(branch.wood) do grow(b,curve) end
            -- Recess a warm timber into the underside of each living socket.
            local socket=at(branch.spine,.36)
            for dx=-1.5,1.5,.5 do for dz=-.5,.5,.5 do
                local i=floor((socket[1]+dx-b.lmin[1])/b.s)
                local k=floor((socket[3]+dz-b.lmin[3])/b.s)
                if i>=0 and i<b.nx and k>=0 and k<b.nz then
                    for j=0,b.ny-1 do
                        if b.grid:IsSolid(i,j,k) then b:Set(i,j,k,C.litTimber);break end
                    end
                end
            end end
        end)
        forkVines(ctx,branch,ctx.pending[#ctx.pending].brush)
        local hook=at(branch.spine,branch.lantern)
        local x,y,z=hook[1],hook[2],hook[3]
        -- 琥珀灯笼体中心（六圈灯环 y-5.75..y-3.59），夜灯在这里补点光
        ctx.amber[#ctx.amber+1]=Vector3(x,y-4.67,z)
        chunk(ctx,"canopy","amber_"..branch.name,.25,{x-1.5,y-6,z-1.5},{x+1.5,y,z+1.5},true,function(b)
            b:Cylinder(x,z,.50,y-2,y-.75,C.litTimber)
            b:Box(x-.14,y-3.5,z-.14,x+.14,y,z+.14,C.beam)
            b:Cylinder(x,z,1.1,y-3.75,y-3.5,C.tile)
            for ring=0,5 do
                local r=.30+.15*ring
                b:Cylinder(x,z,r,y-5.75+ring*.36,y-5.39+ring*.36,ring%2==0 and C.honey or C.gold)
            end
        end)
    end
    return clouds
end

-- Union of overlapping ellipsoids, sampled at 0.5 m. Subtract the union
-- of their inset interiors too, so buried lobes do not leave internal sheets.
local function crown(ctx,clouds)
    local tile=18
    for ix=-3,2 do for iz=-3,2 do
        local x0,z0=ix*tile,iz*tile
        local near={}
        for _,p in ipairs(clouds) do
            if p[1]+p[4]+2>x0 and p[1]-p[4]-2<x0+tile and
               p[3]+p[6]+2>z0 and p[3]-p[6]-2<z0+tile then near[#near+1]=p end
        end
        if #near>0 then
            chunk(ctx,"canopy","leaf_cloud_"..ix.."_"..iz,.5,{x0,29,z0},{x0+tile,63,z0+tile},true,function(b)
                columns(b,function(x,z,i,k)
                    local detail=Noise.Value2(x*.70,z*.70,76)-.5
                    local patch=Noise.Value2(x*.21,z*.21,44)
                    local lower,upper=math.huge,0
                    local hits={}
                    -- The upper battle floor and the open side of the tea-house ridge get daylight.
                    local inArena=x*x+z*z<8.6^2
                    local ridgePocket=((x+17.5)/4.8)^2+((z+7.8)/3.6)^2
                    local wave=1.25*sin(x*.64+sin(z*.35))+.8*cos(z*.83+x*.18)
                    local floorY=inArena and 44+.3*wave or -math.huge
                    -- Lift the lower leaf surface over the last curved flight and
                    -- its landing. The half-metre leaves straddle finer stair cells.
                    local turn=math.atan(x,-z)/(pi/2)
                    if turn>=-.09 and turn<=1.09 and abs(sqrt(x*x+z*z)-Layout.summitRadius(turn))<=2.75 then
                        local deck=Layout.ARENA_Y-6+6*clamp((turn-.18)/.60)
                        floorY=max(floorY,deck+3.75)
                    end
                    for _,p in ipairs(near) do
                        local u,v=(x-p[1])/p[4],(z-p[3])/p[6]
                        local q=u*u+v*v
                        local chord=1-q+.10*detail
                        if chord>0 then
                            local center=p[2]+1.3*(patch-.5)+.55*wave
                            if p[2]<40 then center=center+.6 end
                            local dy=p[5]*sqrt(chord)
                            local bottom,top=max(floorY,center-dy),center+dy
                            if ridgePocket<1 and center<45 then
                                top=min(top,34+4*ridgePocket)
                            end
                            if top>bottom then
                                local inner=1-(u*p[4]/(p[4]-1.35))^2-(v*p[6]/(p[6]-1.35))^2+.10*detail
                                hits[#hits+1]={bottom,top,center,inner>0 and (p[5]-1.35)*sqrt(inner) or 0,p[7]}
                                lower,upper=min(lower,bottom),max(upper,top)
                            end
                        end
                    end
                    if #hits==0 then return end
                    local j0,j1=b:Range(lower,upper,2)
                    for j=j0,j1 do
                        local y=b.lmin[2]+(j+.5)*b.s
                        local dominant,depth
                        for _,h in ipairs(hits) do
                            if y>=h[1] and y<=h[2] then
                                if y>floorY+.5 and abs(y-h[3])<h[4] then dominant=nil; break end
                                local d=min(y-h[1],h[2]-y)
                                if not depth or d>depth then dominant,depth=h,d end
                            end
                        end
                        if dominant and not Layout.exteriorClear(x,y,z) then
                            local shade=patch+.45*detail+.19*(y-dominant[3])
                            local m
                            if dominant[5] then
                                m=shade<-.05 and C.ochre or shade>.94 and C.lemon or C.gold
                            else
                                m=shade<-.25 and C.leafDeep or shade<.25 and C.leafFern or
                                    shade>1 and C.leafLime or C.leafGreen
                            end
                            b:Set(i,j,k,m)
                        end
                    end
                end)
            end)
        end
    end end
end

function M.BuildCrown(ctx)
    crown(ctx,boughs(ctx))
end

return M
