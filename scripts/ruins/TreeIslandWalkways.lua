-- Walkable surfaces from the arrival bridge to the summit, including their collision ramps.
local Layout = require("ruins.TreeIslandLayout")
local Voxels = require("ruins.TreeIslandVoxels")
local Ground = require("ruins.TreeIslandGround")
local clamp = Layout.clamp
local C = Voxels.C
local chunk = Voxels.chunk
local columns = Voxels.columns
local span = Voxels.span
local surface = Ground.surface
local Terrain = require("ruins.RuinsTerrain")
local Noise = require("ruins.Noise")
local StairAssist = require("ruins.StairAssist")
local StairRamp = require("ruins.StairRamp")
local abs, floor, sin, cos, sqrt, min, max, pi = math.abs, math.floor, math.sin, math.cos, math.sqrt, math.min, math.max, math.pi
local M = {}

local function inclined(p,t)
    local edge=(p.run-p.steps*p.tread)*.5
    return p.steps>=12 and t>=edge and t<edge+p.steps*p.tread
end
-- Test the outer face, so the exposed rim of a shared landing runs through
-- the corner while the side entered from the next flight stays open.
local function railHere(p,t,side,h)
    if not h then return false end
    local x=p.x+p.dx*t+p.dz*side*2.0625
    local z=p.z+p.dz*t-p.dx*side*2.0625
    if h<3 and abs(x)<5.75 and z>=-20.875 then return false end -- arrival hall
    if p.name=="guest_entry" and x>=-9 then return false end -- guest balcony
    if p.name=="tea_door" and z>-10 then return false end
    if p.name=="watch_balcony" and x>=-23 then return false end
    if p.name=="high_dock" and ((x<Layout.liftX+3 and abs(z-Layout.liftZ)<1.75) or z> -12) then return false end
    if p.name=="sky_join" and z>=-24.25 then return false end -- summit arc
    if p.name=="sky_bridge" and abs(x)<2.5 and z> -24 then return false end
    local innerX=x-p.dz*side*.25
    local innerZ=z+p.dx*side*.25
    for index,other in ipairs(Layout.walks) do
        if other~=p then
            local oh=Layout.pathHeight(other,x,z)
            if oh and abs(oh-h)<1 then return false end
            -- Collinear segments share the same edge across a landing.
            if index<p.index and p.dx*other.dz==p.dz*other.dx then
                oh=Layout.pathHeight(other,innerX,innerZ)
                if oh and abs(oh-h)<.001 then return false end
            end
        end
    end
    return true
end

function M.BuildExterior(ctx)
    ctx.railLamps={}
    for _,p in ipairs(Layout.walks) do
        if p.steps>=12 then
            for t=5,p.run-1.5,5 do
                local d=t+.25
                local side=1.8*p.rail
                local x,z=p.x+p.dx*d+p.dz*side,p.z+p.dz*d-p.dx*side
                local h=Layout.pathHeight(p,x,z)
                if h and railHere(p,d,p.rail,h) then
                    -- Just inside the luminous post so the timber receives light.
                    ctx.railLamps[#ctx.railLamps+1]=Vector3(x-.45*p.dz*p.rail,h+.66,z+.45*p.dx*p.rail)
                end
            end
            chunk(ctx,"walkways","stair_collision_"..p.name,.25,{p.x0,min(p.a,p.b)-.75,p.z0},
                {p.x1,max(p.a,p.b),p.z1},false,function(b)
                columns(b,function(x,z,i,k)
                    local h,_,t=Layout.pathHeight(p,x,z)
                    if h and inclined(p,t) then span(b,i,k,h-.5,h,C.board) end
                end)
            end)
        end
        chunk(ctx,"walkways","mountain_"..p.name,.25,{p.x0,min(p.a,p.b)-2,p.z0},
            {p.x1,max(p.a,p.b)+1.5,p.z1},false,function(b)
            columns(b,function(x,z,i,k)
                local h,side,t=Layout.pathHeight(p,x,z)
                if not h then return end
                if not inclined(p,t) then
                    span(b,i,k,h-.5,h-.25,C.beam)
                    span(b,i,k,h-.25,h,floor(t*2)%4==0 and C.boardLight or C.board)
                end
                if abs(side)>1.5 then span(b,i,k,h-.75,h-.5,C.heartwood) end
                if abs(side)<1.65 or not railHere(p,t,side<0 and -1 or 1,h) then return end
                if t%2.5<.5 then span(b,i,k,h,h+1,C.beam) end
                span(b,i,k,h+.5,h+.75,C.rail)
                if side*p.rail>0 and t%5<.5 then span(b,i,k,h+.25,h+.5,C.paper) end
            end)
        end)
    end
end
-- Collision follows the original quarter-metre walkable band. Each visible
-- tread is one full-width slab with straight radial ends, in island metres.
local function stairCollision(ctx)
    for tier=0,3 do
        local f=2+tier*6
        chunk(ctx,"trunk","stair_collision_"..tier,.25,{-6,f-.5,-6},{6,f+6,6},false,function(b)
            columns(b,function(x,z,i,k)
                local r=x*x+z*z
                if r>=2.25^2 and r<5.95^2 then
                    local y=f+Layout.stair(x,z)
                    span(b,i,k,y-.5,y,C.paver)
                end
            end)
        end)
    end
end

-- 旋梯的隐形斜板：每级台阶仍是看得见的一格，但碰撞改由几段同坡度的薄斜板接住胶囊，
-- 上楼变成连续螺旋而不是逐级猛提。一个十区（90°）拆四段：两段爬 6 级、两段平推 4 区，
-- 段与段首尾严格等高（平面整体抬高一级），所以接缝处没有台阶也没有缝。
-- 模型靠 StairAssist 沉回看得见的踏面。
local STAIR_R_IN, STAIR_R_OUT = 2.25, 5.95
local RAMP_LIFT = .25      -- 平面比踏面高一级
local RAMP_OVERLAP = .004   -- 段与段等高对接，只留 0.004 rad 的微量重叠封住接缝针孔
local function stairRamps(ctx)
    local out={}
    local midR=(STAIR_R_IN+STAIR_R_OUT)*.5
    -- 斜板梯形角会伸出圆环外沿；收窄一点，保证不会在看不见的踏面之外接住人。
    local halfW=(STAIR_R_OUT-STAIR_R_IN)*.5-.3
    local bay=Layout.TAU/40
    local function height(decade,k) return (6*decade+max(0,k-3))*.25 end
    for tier=0,3 do
        local f=2+tier*6
        local function at(a,h)
            return ctx.origin+Vector3(midR*sin(a),f+h+RAMP_LIFT,-midR*cos(a))
        end
        local function ramp(a0,h0,a1,h1)
            local v=StairRamp.Create(ctx.world,at(a0,h0),at(a1,h1),halfW,.3,0)
            if v then
                Voxels.trackVolume(ctx,v)
                v.material=Terrain.HiddenMaterial()
                out[#out+1]=v
            end
        end
        if tier==0 then
            -- At the entry level there is no preceding revolution to supply
            -- the south landing. Ease up to the first sloped segment.
            ramp(-2*bay-RAMP_OVERLAP,-RAMP_LIFT+.015,0,-RAMP_LIFT+.015)
            ramp(-RAMP_OVERLAP,-RAMP_LIFT+.015,2*bay+RAMP_OVERLAP,0)
        end
        for decade=0,3 do
            local base=decade*10
            -- 爬升 6 级（扇区 4..9）分两段，转角各 27°
            ramp((base+4-2)*bay-RAMP_OVERLAP,height(decade,3),(base+7-2)*bay+RAMP_OVERLAP,height(decade,6))
            ramp((base+7-2)*bay-RAMP_OVERLAP,height(decade,6),(base+10-2)*bay+RAMP_OVERLAP,height(decade,9))
            -- 平推 4 区（扇区 10..13）分两段，等高
            local flat=height(decade,9)
            ramp((base+10-2)*bay-RAMP_OVERLAP,flat,(base+12-2)*bay+RAMP_OVERLAP,flat)
            ramp((base+12-2)*bay-RAMP_OVERLAP,flat,(base+14-2)*bay+RAMP_OVERLAP,flat)
        end
    end
    return out
end

-- 旋梯踏面查询：同一 (x,z) 上下叠了四层，靠脚底高度分辨自己在哪一层。
local function stairTreadY(x,z,y)
    local r2=x*x+z*z
    if r2<STAIR_R_IN^2 or r2>=STAIR_R_OUT^2 then return nil end
    local tier=floor((y-2-Layout.stair(x,z))/6+.5)
    if tier<0 or tier>3 then return nil end
    return 2+tier*6+Layout.stair(x,z)
end

function M.FinishStairs(ctx,scene)
    local node=scene:CreateChild("TreeSpiralTreads")
    node.position=ctx.origin
    local g=node:CreateComponent("CustomGeometry")
    g:BeginGeometry(0,TRIANGLE_LIST)
    local boardX=false
    local function quad(a,b,c,d,slot)
        local n=(b-a):CrossProduct(c-a):Normalized()
        local color=Color(slot/255,0,boardX and 1 or 0,1)
        for _,v in ipairs({a,b,c,a,c,d}) do
            g:DefineVertex(v); g:DefineNormal(n); g:DefineColor(color)
        end
    end
    local function point(a,r,y) return Vector3(r*sin(a),y,-r*cos(a)) end
    -- A thin finish over the collision surface keeps the edge of the tread
    -- visible where the polygonal stair meets a voxel landing.
    local function tread(a,b,ri,ro,riEnd,roEnd,height,top,front,back,nosing)
        local y=height+.018
        local ia,oa=point(a,ri,y),point(a,ro,y)
        local ib,ob=point(b,riEnd,y),point(b,roEnd,y)
        local down=Vector3(0,.5,0)
        local ia0,oa0,ib0,ob0=ia-down,oa-down,ib-down,ob-down
        if nosing then
            local nose=(ia-ib):Normalized()*.04
            local lip=Vector3(0,1/16,0)
            quad(ia+nose,ia,oa,oa+nose,top)
            quad(ia+nose,oa+nose,oa+nose-lip,ia+nose-lip,C.boardLight)
            quad(ia+nose-lip,oa+nose-lip,oa-lip,ia-lip,C.board)
            quad(ia,ia+nose,ia+nose-lip,ia-lip,top)
            quad(oa+nose,oa,oa-lip,oa+nose-lip,top)
        end
        quad(ia,ib,ob,oa,top)
        quad(ia0,oa0,ob0,ib0,C.beam)
        quad(ia,ia0,ib0,ib,C.beam)
        quad(oa,ob,ob0,oa0,C.beam)
        if front>0 then
            local drop=Vector3(0,front,0)
            quad(ia,oa,oa-drop,ia-drop,top)
        end
        if back>0 then
            local rise=Vector3(0,back,0)
            quad(ib0,ob0,ob0+rise,ib0+rise,C.beam)
        end
    end
    for tier=0,3 do for bay=0,39 do
        local a,b=(bay-2)*Layout.TAU/40,(bay-1)*Layout.TAU/40
        local h=2+tier*6+(6*(bay//10)+max(0,bay%10-3))*.25
        local front=bay%10>=4 and .25 or 0
        local back=(bay+1)%10>=4 and .25 or 0
        if tier==0 and bay==0 then front=.5 end
        if tier==3 and bay==39 then back=.5 end
        tread(a,b,2.25,5.95,2.25,5.95,h,bay%5==0 and C.paverLight or C.paver,front,back)
    end end
    for step=0,24 do
        local a,b=.18+.60*step/25,.18+.60*(step+1)/25
        local r,s=Layout.summitRadius(a),Layout.summitRadius(b)
        tread(a*pi/2,b*pi/2,r-2.25,r+2.25,s-2.25,s+2.25,Layout.ARENA_Y-6+.25*step,
            step%4==0 and C.boardLight or C.board,step>0 and .25 or 0,step<24 and .25 or 0,true)
    end
    local function box(x0,y0,z0,x1,y1,z1,slot)
        local a,b,c,d=Vector3(x0,y1,z0),Vector3(x0,y1,z1),Vector3(x1,y1,z1),Vector3(x1,y1,z0)
        local drop=Vector3(0,y1-y0,0)
        local e,f,h,j=a-drop,b-drop,c-drop,d-drop
        quad(a,b,c,d,slot); quad(j,h,f,e,slot)
        quad(a,d,j,e,slot); quad(b,f,h,c,slot); quad(a,e,f,b,slot); quad(d,c,h,j,slot)
    end
    -- Trim over the quarter-metre structural frame gives the entrance its
    -- exact 2.40 x 2.80 opening, including its physics reveal.
    box(-1.25,2,-9.75,-1.20,4.80,-9.25,C.heartwood)
    box(1.20,2,-9.75,1.25,4.80,-9.25,C.heartwood)
    box(-1.25,4.80,-9.75,1.25,5,-9.25,C.heartwood)
    for _,p in ipairs(Layout.walks) do
        boardX=p.dx~=0
        local function timber(t0,t1,s0,s1,y0,y1,slot)
            local x=p.x+t0*p.dx+s0*p.dz
            local z=p.z+t0*p.dz-s0*p.dx
            local xx=p.x+t1*p.dx+s1*p.dz
            local zz=p.z+t1*p.dz-s1*p.dx
            box(min(x,xx),y0,min(z,zz),max(x,xx),y1,max(z,zz),slot)
        end
        if p.steps>=12 then
            local begin=(p.run-p.steps*p.tread)*.5
            for i=1,p.steps do
                local t=begin+(i-1)*p.tread
                local h=p.a+(p.b>=p.a and i or -i)*.25+.018
                local lead=p.b>=p.a and t or t+p.tread
                timber(t,t+p.tread,-2,2,h-.48,h-.0625,C.board)
                timber(min(t,lead-.04),max(t+p.tread,lead+.04),-2,2,h-.0625,h,
                    i%2==0 and C.boardLight or C.board)
            end
        end
        if p.steps>0 and p.steps<12 then
            local previous=p.a
            for i=0,p.run*4-1 do
                local t=(i+.5)*.25
                local h=Layout.pathHeight(p,p.x+p.dx*t,p.z+p.dz*t)
                if h and h~=previous then
                    local edge=i*.25
                    local extension=h>previous and -.04 or .04
                    timber(min(edge,edge+extension),max(edge,edge+extension),-2,2,
                        max(h,previous)-.0625,max(h,previous),i%2==0 and C.board or C.boardLight)
                    previous=h
                end
            end
        end
        -- The cap follows the stair pitch in one timber, with level returns
        -- at either end. Its opening mask is shared with the collidable rail.
        local runStart=(p.run-p.steps*p.tread)*.5-p.tread*.5
        local runEnd=runStart+p.steps*p.tread
        local profile={{1.625,1},{1.625,1.0625},{1.6875,1.125},
                       {1.9375,1.125},{2,1.0625},{2,1}}
        local function capSection(t,side)
            local h=p.a
            if p.steps>0 then h=h+(p.b-p.a)*clamp((t-runStart)/(runEnd-runStart)) end
            local ring={}
            for i,v in ipairs(profile) do
                local w=v[1]*side
                ring[i]=Vector3(p.x+p.dx*t+p.dz*w,h+v[2],p.z+p.dz*t-p.dx*w)
            end
            return ring
        end
        local function cap(first,last,side)
            local cuts={first}
            if p.steps>0 then
                for _,t in ipairs({runStart,runEnd}) do
                    if t>first and t<last then cuts[#cuts+1]=t end
                end
            end
            cuts[#cuts+1]=last
            local start=capSection(first,side)
            local prev=start
            for j=2,#cuts do
                local nextRing=capSection(cuts[j],side)
                local a,b=prev,nextRing
                if side<0 then a,b=b,a end
                for k=1,6 do local n=k%6+1;quad(a[k],b[k],b[n],a[n],C.rail) end
                prev=nextRing
            end
            local a,b=start,prev
            if side<0 then a,b=b,a end
            quad(a[1],a[2],a[3],a[6],C.rail);quad(a[6],a[3],a[4],a[5],C.rail)
            quad(b[6],b[3],b[2],b[1],C.rail);quad(b[5],b[4],b[3],b[6],C.rail)
        end
        for _,side in ipairs({-1,1}) do
            local first
            for i=-8,floor(p.run*4)+8 do
                local t=(i+.5)*.25
                local x,z=p.x+p.dx*t+p.dz*1.81*side,p.z+p.dz*t-p.dx*1.81*side
                local h=Layout.pathHeight(p,x,z)
                if railHere(p,t,side,h) then
                    first=first or i*.25
                elseif first then
                    cap(first,i*.25,side)
                    first=nil
                end
            end
        end
    end
    g:Commit(); g.castShadows=true
    -- Reuse the physical trunk material, already bound to this palette bank.
    local mat=Voxels.surfaceFor(ctx,"heartwood_0",.25)
    g:SetMaterial(mat)
end

local function terrace(ctx,upper)
    local f=upper and Layout.ARENA_Y-6 or Layout.PORCHES[1].door
    local start=upper and 0 or -pi/2
    if upper then
        chunk(ctx,"walkways","stair_collision_summit",.25,{-1,f-1,-24},{16,Layout.ARENA_Y,1},false,function(b)
            columns(b,function(x,z,i,k)
                local t=math.atan(x,-z)/(pi/2)
                if t<.18 or t>=.78 then return end
                if abs(sqrt(x*x+z*z)-Layout.summitRadius(t))<=2.25 then
                    local h=f+.25*min(24,floor((t-.18)/.60*25))
                    span(b,i,k,h-.5,h,C.board)
                end
            end)
        end)
    end
    chunk(ctx,"walkways",upper and "summit_stair" or "lodge_crescent",.25,
        {-16,f-1,-24},{16,f+8,4},false,function(b)
            columns(b,function(x,z,i,k)
                local t=(math.atan(x,-z)-start)/(pi/2)
                if t<-.09 or t>1.09 then return end
                local radius=upper and Layout.summitRadius(t) or 10.75
                local r=sqrt(x*x+z*z)
                if abs(r-radius)>2.25 then return end
                local steps=upper and 24 or 6
                local h=upper and f+.25*min(steps,floor(clamp((t-.18)/.60)*(steps+1))) or Layout.galleryHeight(x,z,t)
                if not upper or t<.18 or t>=.78 then
                    span(b,i,k,h-.5,h,floor(t*90)%4==0 and C.boardLight or C.board)
                end
                if abs(r-radius)>1.72 then
                    if not upper or t<.18 or t>=.78 then span(b,i,k,h-.9,h-.5,C.beam) end
                    local crossesWest=not upper and abs(z-Layout.approach(Layout.PORCHES[1],-x))<2.8
                    if t>.23 and t<.76 and not crossesWest then
                        span(b,i,k,h+1,h+1.25,C.rail)
                        span(b,i,k,h+.5,h+.75,C.rail)
                        if (t*13)%1<.2 then span(b,i,k,h,h+1.5,C.beam) end
                    end
                end
            end)
        end)
end

local function medallion(x,z,radius)
    local r=sqrt(x*x+z*z)
    if r>radius then return end
    local a=Layout.sector(x,z)
    if abs(r-radius+.6)<.16 or abs(r-radius*.47)<.14 or r<.5 then return C.inlay end
    if r>radius*.54 and r<radius*.76 and abs(sin(a*4+(r/radius-.55)*5))<.16 then return C.inlay end
    return C.paving
end
-- Each board spans the walking width. Keep its tread sampler with the collider:
-- several different landings lie above exactly the same patch of meadow.
local function exteriorRamps(ctx)
    local strips={}
    local function place(ax,az,ay,bx,bz,by,width,tread,lift)
        local dx,dz=bx-ax,bz-az
        local run=sqrt(dx*dx+dz*dz)
        local v=StairRamp.Create(ctx.world,ctx.origin+Vector3(ax,ay,az),
            ctx.origin+Vector3(bx,by,bz),width,.25,lift or .025)
        Voxels.trackVolume(ctx,v)
        ctx.stairRamps[#ctx.stairRamps+1]=v
        strips[#strips+1]={x=ax,z=az,dx=dx/run,dz=dz/run,run=run,w=width,
            low=min(ay,by)-.55,high=max(ay,by)+.55,tread=tread}
    end
    for _,p in ipairs(Layout.walks) do
        if p.steps>0 then
            local start=(p.run-p.steps*p.tread)*.5
            -- Ascending steps rise at the leading edge. On descending runs
            -- the highest edge of a tread is at its far end.
            if p.b>p.a then start=start-p.tread end
            local stop=start+p.steps*p.tread
            -- Bury both end faces in the level decks. The extended low end
            -- clears the snapped tread noses without a vertical collision lip.
            local lead=.07*p.tread/.25
            local y0,y1=p.a,p.b
            if p.b>p.a then start=start-lead;y1=y1+.07
            else stop=stop+lead;y0=y0+.07 end
            place(p.x+p.dx*start,p.z+p.dz*start,y0,p.x+p.dx*stop,p.z+p.dz*stop,y1,2,
                function(x,z)
                    if p.steps>=12 then return Layout.pathHeight(p,x,z)+.018 end
                    return Layout.pathHeight(p,(floor(x*4)+.5)/4,(floor(z*4)+.5)/4)
                end,.012)
        end
    end
    local function gate(_,z) return Layout.gateStep((floor(z*4)+.5)/4) end
    place(0,-26,0,0,-32,2,3.25,gate)
    place(0,-26,0,0,-20,2,3.25,gate)
    place(0,-7.5,Layout.TEA_ENTRY,0,-19.5,Layout.TEA_ENTRY+6,2.5,function(_,z) return Layout.bridgeHeight(z) end)
    for _,p in ipairs(Layout.PORCHES) do
        local function localXZ(depth,offset)
            if p.q==3 then return -depth,offset end
            if p.q==1 then return depth,offset end
            return 0,depth
        end
        local function tread(x,z)
            local _,depth=Layout.axial(p.q,x,z)
            return select(2,Layout.approach(p,(floor(depth*4)+.5)/4))
        end
        local count=(p.y-p.door)*4
        local run=6.5*count/(count+1)
        for k=0,7 do
            local a,b=k/8,(k+1)/8
            local d0,d1=7.25+run*a,7.25+run*b
            local side,_,width=Layout.approach(p,(d0+d1)*.5)
            local x,z=localXZ(d0,side)
            local xx,zz=localXZ(d1,side)
            place(x,z,p.door+(p.y-p.door)*a,xx,zz,p.door+(p.y-p.door)*b,width,tread,.075)
        end
    end
    -- Tangent segments keep the plane horizontal across each radial tread.
    -- A small angular overlap closes the wedge on the outside of each bend.
    local function arc(start,t0,t1,count,radius,height,tread)
        for k=0,count-1 do
            local a=t0+(t1-t0)*k/count
            local b=t0+(t1-t0)*(k+1)/count
            local mid=(a+b)*.5
            local angle=start+mid*pi/2
            local r=radius(mid)
            local half=(r+2.25)*math.tan((b-a)*pi/4)
            local x,z=r*sin(angle),-r*cos(angle)
            local dx,dz=half*cos(angle),half*sin(angle)
            local ext=(half/r)/ (pi/2)
            place(x-dx,z-dz,height(mid-ext),x+dx,z+dz,height(mid+ext),2.25,tread,.07)
        end
    end
    local function summitTread(x,z)
        local t=math.atan(x,-z)/(pi/2)
        return Layout.ARENA_Y-6+.25*min(24,floor(clamp((t-.18)/.60)*25))+.018
    end
    arc(0,.18,.18+.60*24/25,16,Layout.summitRadius,function(t)
        return Layout.ARENA_Y-6+6*clamp((t-.18)/(.60*24/25))
    end,summitTread)
    local function galleryTread(x,z) return Layout.galleryHeight(x,z,1+math.atan(x,-z)/(pi/2)) end
    -- Centre and edges of this crescent meet two transverse flights. Split
    -- the width into lanes so each ramp follows that lane's landing height.
    for band=-1,1 do
        local radius=10.75+1.5*band
        for k=0,19 do
            local function point(t)
                local angle=(t-1)*pi/2
                local x,z=radius*sin(angle),-radius*cos(angle)
                return x,z,Layout.galleryHeight(x,z,t)
            end
            local x,z,h=point(k/20)
            local xx,zz,h1=point((k+1)/20)
            place(x,z,h,xx,zz,h1,.78,galleryTread,.14)
        end
    end
    return function(x,z,y)
        local best,gap
        for _,s in ipairs(strips) do
            if y>=s.low and y<=s.high then
                local dx,dz=x-s.x,z-s.z
                local t=dx*s.dx+dz*s.dz
                if t>=-.001 and t<=s.run+.001 and abs(dx*s.dz-dz*s.dx)<=s.w then
                    local h=s.tread(x,z)
                    if h and abs(y-h)<(gap or .55) then best,gap=h,abs(y-h) end
                end
            end
        end
        return best
    end
end

function M.BuildLanding(ctx)
    chunk(ctx,"perch","carved_dais",.25,{-Layout.PERCH_RADIUS,-1,Layout.PERCH_Z-Layout.PERCH_RADIUS},{Layout.PERCH_RADIUS,Layout.PERCH_Y,Layout.PERCH_Z+Layout.PERCH_RADIUS},false,function(b)
        columns(b,function(x,z,i,k)
            local dz=z-Layout.PERCH_Z
            local r=sqrt(x*x+dz*dz)
            local m=medallion(x,dz,Layout.PERCH_RADIUS)
            if not m then return end
            span(b,i,k,min(surface(floor(x*2)*.5+.25,floor(z*2)*.5+.25),1),1.25,C.grout)
            span(b,i,k,1.25,1.75,(r>5 and floor(Layout.sector(x,dz)*18/pi)%3==0) and C.inlay or C.paver)
            span(b,i,k,1.75,Layout.PERCH_Y,m)
        end)
    end)
    chunk(ctx,"walkways","high_bridge",.25,{-2.5,Layout.TEA_ENTRY-1,-23},{2.5,Layout.ARENA_Y-4,-5.75},false,function(b)
        columns(b,function(x,z,i,k)
            local h=Layout.bridgeHeight(z)
            span(b,i,k,h-.75,h-.25,C.beam)
            span(b,i,k,h-.25,h,C.boardLight)
            if abs(x)>2 and z< -14 and z> -18 then
                span(b,i,k,h+1,h+1.25,C.rail)
                if (z+18)%2<.5 then span(b,i,k,h,h+1.5,C.beam) end
            end
        end)
    end)
    chunk(ctx,"walkways","crown_arena",.25,{-8,Layout.ARENA_Y-2,-8},{14,Layout.ARENA_Y,8},false,function(b)
        columns(b,function(x,z,i,k)
            local m=medallion(x,z,8)
            if m then
                local r=sqrt(x*x+z*z)
                span(b,i,k,Layout.ARENA_Y-2+floor(r/3)*.25,Layout.ARENA_Y-.5,C.heartwood)
                span(b,i,k,Layout.ARENA_Y-.5,Layout.ARENA_Y-.25,C.paver)
                span(b,i,k,Layout.ARENA_Y-.25,Layout.ARENA_Y,m)
            elseif x>0 and abs(z)<1.75 then
                span(b,i,k,Layout.ARENA_Y-.5,Layout.ARENA_Y,C.boardLight)
            end
        end)
    end)
    chunk(ctx,"perch","stream_bridge",.25,{-2.75,0,Layout.PERCH_Z+4},{2.75,3.5,-32},false,function(b)
        b:Box(-2.5,1.5,Layout.PERCH_Z+4,2.5,1.75,-32,C.heartwood)
        b:Box(-2.5,1.75,Layout.PERCH_Z+4,2.5,2,-32,C.paving)
        for _,x in ipairs({-2.5,2.25}) do
            b:Box(x,1.25,Layout.PERCH_Z+4,x+.25,1.5,-32,C.beam)
            b:Box(x,3,Layout.PERCH_Z+5,x+.25,3.25,-32,C.rail)
            for z=-37,-32,2 do b:Box(x,1.75,z,x+.25,3.5,z+.25,C.beam) end
        end
    end)
    chunk(ctx,"base","moss_gate_steps",.25,{-3.25,-1,-32},{3.25,2,-5.75},false,function(b)
        columns(b,function(x,z,i,k)
            local y=Layout.gateStep(z)
            local stone=C.paving
            if abs(x)>2.25 and Noise.Value2(x*.4,z*.6,52)>.47 then stone=C.moss end
            span(b,i,k,-.75,y,stone)
        end)
    end)
end

function M.BuildCollision(ctx)
    stairCollision(ctx)
    ctx.stairRamps=stairRamps(ctx)
    return exteriorRamps(ctx)
end

function M.BuildTerraces(ctx)
    terrace(ctx,false)
    terrace(ctx,true)
end

function M.RegisterTreads(ctx,exteriorTread)
    -- 注册踏面查询：图上四层旋梯靠脚底高度分辨，坐标按本次构建的原点换算。
    StairAssist.Register("tree", function(x, z, y)
        local lx,lz,ly=x-ctx.origin.x,z-ctx.origin.z,y-ctx.origin.y
        if abs(lx)>33 or lz< -34 or lz>16 then return nil end
        local h=exteriorTread(lx,lz,ly) or stairTreadY(lx,lz,ly)
        if h and abs(ly-h)<.55 then return ctx.origin.y+h end
        return nil
    end)
end

return M
