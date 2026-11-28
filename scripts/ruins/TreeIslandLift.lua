-- Waterwheel, lift car, station controls and moving collision bodies.
local Layout = require("ruins.TreeIslandLayout")
local Voxels = require("ruins.TreeIslandVoxels")
local Ground = require("ruins.TreeIslandGround")
local C = Voxels.C
local chunk = Voxels.chunk
local surface = Ground.surface
local Terrain = require("ruins.RuinsTerrain")
local abs, sin, cos, sqrt, min, max, pi = math.abs, math.sin, math.cos, math.sqrt, math.min, math.max, math.pi
local M = {}

local floors={2.5,15,26}
-- The moving car and wheel have independent, pivoted visual grids. The car
-- keeps one analytic floor in the solver. No mesh is baked again on a trip.
local wheelX,wheelY,wheelZ=-21.5,6.25,-14.5
function M.BuildFrame(ctx)
    chunk(ctx,"walkways","lift_trestle",.25,{Layout.liftX-3.5,-2,Layout.liftZ-2.5},{Layout.liftX+3,31,Layout.liftZ+6},false,function(b)
        for _,dx in ipairs({-2,2}) do for _,dz in ipairs({-2,2}) do
            local x,z=Layout.liftX+dx,Layout.liftZ+dz
            b:Box(x-.25,surface(x,z)-.5,z-.25,x+.25,29.5,z+.25,C.beam)
            b:Box(x-.5,.5,z-.5,x+.5,1.5,z+.5,C.grout)
        end end
        for _,h in ipairs(floors) do
            b:Box(Layout.liftX+1.5,h-.5,Layout.liftZ-1.75,Layout.liftX+3,h,Layout.liftZ+1.75,C.board)
            for _,dz in ipairs({-2,2}) do
                b:Box(Layout.liftX-2.25,h-.75,Layout.liftZ+dz-.125,Layout.liftX+2.25,h-.25,Layout.liftZ+dz+.125,C.heartwood)
            end
        end
        for h=3,25,4 do
            for j=0,15 do
                local z=Layout.liftZ-2+j*.25
                b:Box(Layout.liftX-2.25,h+j*.25,z,Layout.liftX-2,h+j*.25+.5,z+.25,C.ridge)
            end
        end
        b:Box(Layout.liftX-2.5,29.5,Layout.liftZ-2.25,Layout.liftX+2.5,30,Layout.liftZ+2.25,C.beam)
        b:Box(Layout.liftX-.875,30,Layout.liftZ-.5,Layout.liftX+.875,30.75,Layout.liftZ+.5,C.tileEdge)
        -- The bearings stand outboard of the swept wheel and geared drum.
        -- Keep the spokes and all sixteen scoops clear of the sloping bank.
        for _,x in ipairs({Layout.liftX-3.25,Layout.liftX+1.5}) do
            b:Box(x-.25,surface(x,wheelZ)-.25,wheelZ-.375,x+.25,wheelY,wheelZ+.375,C.beam)
            b:Box(x-.25,wheelY-.375,wheelZ-.5,x+.25,wheelY+.375,wheelZ+.5,C.heartwood)
        end
        b:Box(Layout.liftX-3.5,wheelY-.25,wheelZ-.25,Layout.liftX+1.75,wheelY+.25,wheelZ+.25,C.heartwood)
        b:Box(Layout.liftX-3.25,wheelY,Layout.liftZ+.5,Layout.liftX-3,30.5,Layout.liftZ+.75,C.furrow)
        b:Box(Layout.liftX-3.25,wheelY-.25,Layout.liftZ+.5,Layout.liftX-3,wheelY+.25,wheelZ+.25,C.beam)
        b:Box(Layout.liftX-3.25,29.5,Layout.liftZ+.25,Layout.liftX-2,30,Layout.liftZ+1,C.heartwood)
    end)
    -- Model the moving parts in their own metre coordinates. Their original
    -- node names and pivots drive both rotation and the moving floor.
    local q=1/16
    chunk(ctx,"walkways","waterwheel",q,{-1.125,-3.5,-3.5},{1.125,3.5,3.5},true,function(b)
        b:Shape(-1.125,-3.5,-3.5,1.125,3.5,3.5,function(x,y,z)
            local r=sqrt(y*y+z*z)
            local face=abs(x)
            if r<.375 then return end -- clearance around the fixed axle
            local a=math.atan(z,y)
            if face>=.75 then
                if r<=.65 and face<.9375 then return C.rail end
                if r<=.5 and face<1 then return C.heartwood end
                if abs(r-.52)<.075 and abs(sin(a*3))<.32 then return C.inlay end
            elseif r<.875 then return C.heartwood
            elseif r<2.75 and face<.375 and r*abs(sin(a*4))<.49 then return C.beam
            elseif r>=2.42 and r<2.81 and face>=.50 then return C.heartwood
            end
            -- Sixteen open scoops: a radial plank, outer lip and two side cheeks.
            local sectorWidth=Layout.TAU/16
            local localAngle=(a+sectorWidth*.5)%sectorWidth-sectorWidth*.5
            local radial,tangent=r*cos(localAngle),r*sin(localAngle)
            if radial<2.69 or radial>3.44 or face>.8125 then return end
            if abs(tangent)<.085 then return C.boardLight end
            if tangent<0 or tangent>.37 then return end
            if radial>3.30 or face>.68 then return C.rail end
        end)
    end,Vector3(wheelX,wheelY,wheelZ))
    chunk(ctx,"walkways","winch_gear",q,{-.4375,-1.5,-1.5},{.4375,1.5,1.5},true,function(b)
        b:Shape(-.4375,-1.5,-1.5,.4375,1.5,1.5,function(x,y,z)
            local r=sqrt(y*y+z*z)
            if r<.375 then return end
            local a=math.atan(z,y)
            if abs(x)>.25 then
                if r<.55 then return C.rail end
                if abs(y)<.10 and abs(z)<.76 then return C.boardLight end
            elseif r<.56 or (r<1 and r*abs(sin(a*3))<.30) then return C.beam
            elseif r>=.86 and r<1.14 then return C.heartwood
            else
                local angle=(a+pi/12)%(Layout.TAU/12)-pi/12
                local depth,side=r*cos(angle),abs(r*sin(angle))
                if depth>=1.08 and depth<1.44 and side<.165-(depth-1.08)*.14 then return C.beam end
            end
        end)
    end,Vector3(Layout.liftX-2.5,wheelY,wheelZ))
    local h=floors[1]
    chunk(ctx,"walkways","lift_cage",q,{-1.5,-.5,-1.5},{1.5,2.875,1.5},true,function(b)
        b:Box(-1.5,-.5,-1.5,1.5,-.125,1.5,C.heartwood)
        for i=0,7 do
            b:Box(-1.5+i*.375,-.125,-1.5,-1.5+(i+1)*.375,0,1.5,i%3==0 and C.boardLight or C.board)
        end
        for _,x in ipairs({-1.3125,1.3125}) do for _,z in ipairs({-1.3125,1.3125}) do
            b:Box(x-.125,0,z-.125,x+.125,2.75,z+.125,C.beam)
            for _,y in ipairs({0,.25,1,2.375,2.625}) do
                b:Box(x-.1875,y,z-.1875,x+.1875,y+.125,z+.1875,C.rail)
            end
        end end
        -- Three openwork sides. The +X face stays open onto all three docks.
        for face=1,3 do
            local function rail(a,y,c,yy,r,slot)
                if face==3 then b:Box(-1.3125-r,y,a,-1.3125+r,yy,c,slot)
                else
                    local z=face==1 and -1.3125 or 1.3125
                    b:Box(a,y,z-r,c,yy,z+r,slot)
                end
            end
            for _,y in ipairs({.25,.5,.9375,2.625}) do rail(-1.4375,y,1.4375,y+.125,.09375,C.rail) end
            for i=-4,4 do
                local x=i*.25
                rail(x,.25,x+q,.9375,.03125,C.beam)
                if i%2==0 then rail(x-.125,.6875,x+.1875,.75,.03125,C.boardLight) end
            end
        end
        b:Box(-.125,2.6875,-1.375,.125,2.875,1.375,C.heartwood)
        -- Small hanging lantern inside each rear corner, clear of the rider.
        for _,z in ipairs({-1,1}) do
            local x=-1.0625
            b:Box(-1.3125,2.625,z-q,x+q,2.75,z+q,C.beam)
            b:Box(x-q,2.4375,z-q,x+q,2.625,z+q,C.rail)
            b:Box(x-.125,2.0625,z-.125,x+.125,2.4375,z+.125,C.paper)
            for _,y in ipairs({2,2.375}) do
                b:Box(x-.1875,y,z-.1875,x+.1875,y+q,z+.1875,C.heartwood)
            end
            for _,dx in ipairs({-.125,.0625}) do for _,dz in ipairs({-.125,.0625}) do
                b:Box(x+dx,2.0625,z+dz,x+dx+q,2.375,z+dz+q,C.beam)
            end end
        end
    end,Vector3(Layout.liftX,h,Layout.liftZ))
    chunk(ctx,"walkways","lift_rope",.25,{Layout.liftX-.25,h+2.75,Layout.liftZ-.25},{Layout.liftX+.25,29.5,Layout.liftZ+.25},true,function(b)
        b:Box(Layout.liftX-.125,h+2.75,Layout.liftZ-.125,Layout.liftX+.125,29.5,Layout.liftZ+.125,C.heartwood)
    end)
end

function M.Activate(ctx)
    local o=ctx.origin
    local lift={y=floors[1],stop=1,angle=0,stations=floors}
    lift.x,lift.z=o.x+Layout.liftX,o.z+Layout.liftZ
    for _,c in ipairs(ctx.chunks) do
        if c.name=="lift_cage" or c.name=="waterwheel" or c.name=="winch_gear" or c.name=="lift_rope" then
            local n=c.volume:GetNode()
            lift[c.name]={node=n,base=n.position}
        end
    end
    lift.waterwheel.pivot=o+Vector3(wheelX,wheelY,wheelZ)
    lift.winch_gear.pivot=o+Vector3(Layout.liftX-2.5,wheelY,wheelZ)
    local at=o+Vector3(Layout.liftX,floors[1]-.125,Layout.liftZ)
    local proxy=ctx.world:CreateVolume(1,1,1,.25,at-Vector3(.125,.125,.125))
    Voxels.trackVolume(ctx,proxy)
    proxy:GetGrid():FillBox(0,0,0,0,0,0,true)
    proxy.destructible=false; proxy.evictable=false; proxy.material=Terrain.HiddenMaterial()
    ctx.world:FinalizeVolume(proxy)
    lift.size=Vector3(3,.25,3)
    proxy:SetCollisionBox(lift.size,Vector3.ZERO)
    lift.floor=proxy
    -- 吊篮笼体是 visual 体素（SetCollidable(false)），只有地板代理盒随升降移动，
    -- 栏杆完全没有物理体，玩家会直接穿过栏杆掉出吊篮。三面实体栏杆各补一个
    -- 隐形碰撞盒，随吊篮高度平移；+X 面是上下客开口，保持贯通。
    lift.walls={}
    local wallH=2.6
    local function railWall(x,z,w,d)
        local v=Voxels.CollisionBox(ctx,x,floors[1]+wallH*.5,z,w,wallH,d)
        lift.walls[#lift.walls+1]={volume=v,size=Vector3(w,wallH,d)}
    end
    railWall(Layout.liftX-1.3125,Layout.liftZ,.19,2.875) -- -X 面
    railWall(Layout.liftX,Layout.liftZ-1.3125,2.875,.19) -- -Z 面
    railWall(Layout.liftX,Layout.liftZ+1.3125,2.875,.19) -- +Z 面
    ctx.lift=lift
end

local stationNames={"水榭","客房","茶楼"}
function M.LiftAction(ctx,feet)
    local l=ctx.lift
    if l.dest then return end
    local x,z=feet.x-ctx.origin.x-Layout.liftX,feet.z-ctx.origin.z-Layout.liftZ
    local y=feet.y-ctx.origin.y
    if abs(z)>1.55 or x< -1.48 or x>3.4 then return end
    for i,h in ipairs(floors) do if abs(y-h)<.55 then
        local dest,verb
        if x>=1.50 then
            if l.stop==i then return end
            dest,verb=i,"呼叫吊篮"
        elseif l.stop==i then
            -- The two pull cords select the other landings. At the centre
            -- use the express cord: ground to tea house and back in one press.
            dest=z<-.35 and (i==1 and 2 or i==2 and 1 or 2) or (i==3 and 1 or 3)
            verb="前往"..stationNames[dest]
        end
        if dest then return {id="tree-lift-"..dest,dest=dest,verb=verb,name="水车吊篮",
            position=ctx.origin+Vector3(Layout.liftX,h+1.75,Layout.liftZ)} end
    end end
end

function M.UseLift(ctx,feet,id)
    local a=M.LiftAction(ctx,feet)
    if not a or a.id~=id then return false end
    local l=ctx.lift
    l.from,l.dest,l.elapsed=l.y,a.dest,0
    l.duration=max(1,abs(floors[a.dest]-l.y)/2.75)
    return true
end

function M.UpdateLift(ctx,dt,player)
    local l=ctx.lift
    if dt<=0 then return end
    l.angle=(l.angle+dt*9)%360
    local function spin(part,mult)
        local centre=part.pivot
        local rot=Quaternion(l.angle*mult,Vector3(1,0,0))
        part.node.rotation=rot
        part.node.position=centre+rot*(part.base-centre)
    end
    spin(l.waterwheel,1)
    spin(l.winch_gear,-2)
    if not l.dest then return end
    local old=l.y
    l.elapsed=min(l.duration,l.elapsed+dt)
    local t=l.elapsed/l.duration
    l.y=l.from+(floors[l.dest]-l.from)*t*t*(3-2*t)
    local travel=l.y-floors[1]
    l.lift_cage.node.position=l.lift_cage.base+Vector3(0,travel,0)
    l.lift_rope.node.position=l.lift_rope.base+Vector3(0,travel,0)
    l.lift_rope.node.scale=Vector3(1,(29.5-l.y-2.75)/(29.5-floors[1]-2.75),1)
    l.floor:SetCollisionBox(l.size,Vector3(0,travel,0))
    for _,w in ipairs(l.walls) do w.volume:SetCollisionBox(w.size,Vector3(0,travel,0)) end
    if player then
        local p=player:Position()
        local cx,cz=l.x,l.z
        local dx,dz=p.x-cx,p.z-cz
        if abs(dx)<1.48 and abs(dz)<1.48 and abs(p.y-ctx.origin.y-old)<.4 then
            -- 行驶中把乘客收进栏杆内侧：+X 面是上下客开口，没有栏杆挡，
            -- 不夹住的话玩家会直接从开口走出去掉下吊篮。
            dx=max(-1.34,min(1.34,dx)); dz=max(-1.34,min(1.34,dz))
            player.cc:Teleport(Vector3(cx+dx,ctx.origin.y+l.y+.015,cz+dz))
            local v=player.cc:GetLinearVelocity()
            player.cc:SetLinearVelocity(Vector3(v.x,0,v.z))
        end
    end
    if t==1 then l.stop,l.dest=l.dest,nil end
end

return M
