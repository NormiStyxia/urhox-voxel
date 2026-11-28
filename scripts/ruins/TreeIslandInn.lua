-- Guest rooms, fork lodges, lattice windows, furniture and load-bearing timberwork.
local Layout = require("ruins.TreeIslandLayout")
local Voxels = require("ruins.TreeIslandVoxels")
local Ground = require("ruins.TreeIslandGround")
local C = Voxels.C
local chunk = Voxels.chunk
local columns = Voxels.columns
local span = Voxels.span
local surface = Ground.surface
local TreeSurface = require("ruins.TreeSurfaceMesh")
local GroundContact = require("ruins.GroundContact")
local abs, floor, sqrt, min, max = math.abs, math.floor, math.sqrt, math.min, math.max
local M = {}

-- Hipped tile courses sweep upward at the four corners. The ridge is continuous
-- along the long axis and each projecting course has a visible timber underside.
local function tiledRoof(b,cx,cz,halfX,halfZ,eave,rise)
    columns(b,function(x,z,i,k)
        local u,v=abs(x-cx)/halfX,abs(z-cz)/halfZ
        local slope=max(v,1-(1-u)*halfX/halfZ)
        if slope>1 then return end
        local h=eave+rise*(1-slope)^1.3+1.05*(u*v)^3
        span(b,i,k,h-.25,h,C.heartwood)
        span(b,i,k,h,h+.25,slope>.91 and C.tileEdge or C.tile)
        if abs((x-cx)%1-.5)<.14 or slope<.10 then span(b,i,k,h+.25,h+.5,C.tileEdge) end
    end)
end

-- South elevation. The arrival gate straddles the stone approach. The floor
-- behind the guest screens continues into the excavated room and stair landing.
function M.BuildFront(ctx)
    chunk(ctx,"walkways","welcome_gate",.25,{-7.75,-1,-18.75},{7.75,10.5,-9},false,function(b)
        b:Box(-5.5,1.5,-17.5,5.5,2,-6,C.paver)
        -- Inner gate in the bark reveal; an open two-storey hall behind it.
        for _,x in ipairs({-1.75,1.25}) do b:Box(x,2,-9.75,x+.5,5.25,-9.25,C.beam) end
        b:Box(-2,5,-10,2,5.5,-9,C.furrow)
        for _,x in ipairs({-5.25,4.5}) do
            b:Box(x,2,-9,x+.75,2.5,-6.75,C.board)
            b:Box(x,3.75,-8.25,x+.75,4.5,-7.75,C.paper)
        end
        for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do
            for _,z in ipairs({-16.75,-11.5}) do
                b:Box(x-.5,surface(x,z)-.25,z-.5,x+.5,2.75,z+.5,C.homeAshlar)
                b:Box(x-.25,2.75,z-.25,x+.25,7,z+.25,C.beam)
                b:Box(x-.75,6.25,z-.5,x+.75,6.75,z+.5,C.heartwood)
                b:Box(x-.50,6.25,z-.50,x+.5,6.5,z-.25,C.litTimber)
            end
        end
        b:Box(-6.5,6.75,-17.25,6.5,7.25,-16.25,C.heartwood)
        b:Box(-2,6.25,-17.5,2,7,-17.25,C.beam)
        for _,x in ipairs({-4.5,4.5}) do
            b:Box(x-.125,5.5,-17,x+.125,6.75,-16.75,C.beam)
            b:Box(x-.5,4.5,-17.25,x+.5,5.5,-16.5,C.paper)
            b:Box(x-.625,5.5,-17.5,x+.625,5.75,-16.25,C.tile)
        end
        tiledRoof(b,0,-14,7.75,4.5,7.25,2.25)
    end)
    chunk(ctx,"walkways","waterside_pavilion",.25,{11.75,-1,-25.25},{18.25,9,-18},false,function(b)
        for _,x in ipairs({12.75,17.25}) do for _,z in ipairs({-24,-19}) do
            b:Box(x-.25,surface(x,z)-.25,z-.25,x+.25,6.25,z+.25,C.beam)
            b:Box(x-.5,5.75,z-.5,x+.5,6.25,z+.5,C.heartwood)
            b:Box(x-.25,5.25,z-.25,x+.25,5.75,z+.25,C.paper)
        end end
        tiledRoof(b,15,-21.5,3.25,3.75,6.25,1.75)
    end)
    chunk(ctx,"walkways","observatory",.25,{-29,25.5,-9.5},{-23,29.5,-3.5},false,function(b)
        b:Box(-29,27,-9.5,-25.5,27.5,-3.5,C.board)
        b:Box(-29,28.25,-9.5,-28.75,28.5,-3.5,C.rail)
        for _,z in ipairs({-9.375,-3.625}) do
            b:Box(-29,28.25,z-.125,-27.5,28.5,z+.125,C.rail)
            for _,x in ipairs({-28.75,-27.75}) do
                b:Box(x-.125,26.75,z-.125,x+.125,28.5,z+.125,C.beam)
            end
        end
        b:Cylinder(-28,-6.5,.5,27.5,28,C.heartwood)
        b:Cylinder(-28,-6.5,.75,28,28.25,C.inlay)
    end)
    local f=Layout.GUEST_Y
    chunk(ctx,"walkways","balcony_planters",.25,{-6,f-.5,-16.25},{6,f+.5,-14.75},false,function(b)
        for _,x in ipairs({-5.5,5.5}) do
            b:Box(x-.5,f-.5,-16.25,x+.5,f,-14.75,C.heartwood)
            b:Box(x-.5,f,-16.25,x+.5,f+.5,-15,C.homeAshlar)
            b:Box(x-.25,f+.25,-16,x+.25,f+.5,-15.25,C.soil)
        end
    end)
    chunk(ctx,"walkways","guest_rooms",.25,{-10,f-3,-15.75},{10,f+6.5,-5.5},false,function(b)
        b:Box(-9,f-.5,-15,9,f,-6,C.board)
        b:Box(-1.25,f-.5,-6.25,1.25,f,-5.75,C.board)
        for x=-8,8,2 do
            b:Box(x-.25,f-.75,-15.25,x+.25,f-.5,-6,C.heartwood)
            for j=0,17 do
                local z=-14.5+j*.25
                local h=f-.75-j*.25
                b:Box(x-.375,h-.5,z,x+.375,h,z+.25,C.heartwood)
            end
        end
        for _,x in ipairs({-8.5,8.25}) do
            b:Box(x,f,-11.25,x+.25,f+3.75,-6,C.board)
            b:Carve(x,f+.75,-10.75,x+.25,f+3.25,-7)
            if x>0 then b:Box(x,f+1,-14.75,x+.25,f+1.25,-11,C.rail) end
        end
        -- Crossbeam under the south roof carries the two guest-room pendants.
        b:Box(-8.5,f+3.75,-9.5,8.5,f+4,-9.0,C.rail)
        for _,side in ipairs({-1,1}) do
            local x0,x1=side<0 and -8.5 or 1,side<0 and -1 or 8.5
            b:Box(x0,f,-11.25,x1,f+.75,-10.75,C.heartwood)
        end
        for _,x in ipairs({-1.25,1}) do b:Box(x,f,-11.25,x+.25,f+2.5,-10.75,C.beam) end
        b:Box(-1.25,f+2.5,-11.25,1.25,f+3.75,-10.75,C.heartwood)
        b:Box(-9,f+3.75,-11.5,9,f+4,-10.5,C.beam)
        for x=-8,8,4 do
            if x~= -8 then b:Box(x-.25,f,-15,x+.25,f+3.75,-14.5,C.beam) end
            b:Box(x-.625,f+3.25,-15.25,x+.625,f+3.75,-14.25,C.heartwood)
            b:Box(x-.5,f+3,-14.75,x+.5,f+3.25,-14.5,C.litTimber)
        end
        for _,h in ipairs({.5,1}) do b:Box(-7.75,f+h,-15,9,f+h+.25,-14.75,C.rail) end
        tiledRoof(b,0,-11,10,4.75,f+4,2)
    end)
end

-- The local +Z axis runs outwards from the trunk to the tip of the porch.
local function pavilion(ctx,p)
    local q,f=p.q,p.y
    -- Local +X points toward world +Z on the west porch, -Z on the east.
    local handed=q==1 and -1 or 1
    local offset=Vector3(0,0,p.shift)
    chunk(ctx,"walkways",p.name,.25,{-10,p.door-3,5.75},{10,f+15,23.75},false,function(b)
        columns(b,function(x,z,i,k)
            if z>15 then return end
            local center,h,halfWidth=Layout.approach(p,z)
            local across=x-handed*(center-p.shift)
            if abs(across)<=halfWidth then
                span(b,i,k,h-.75,h-.25,C.beam)
                span(b,i,k,h-.25,h,floor(z*2)%3==0 and C.boardLight or C.board)
            end
        end)
        b:Box(-4.25,f-.5,14,4.25,f,21.25,C.boardLight)
        for _,x in ipairs({-3.5,3.5}) do
            b:Box(x-.25,f-1,14,x+.25,f-.5,21.25,C.beam)
            for _,z in ipairs({14.75,20.25}) do
                b:Box(x-.375,f-1.25,z-.375,x+.375,f+.25,z+.375,C.grout)
                b:Box(x-.25,f-2,z-.25,x+.25,f+3.75,z+.25,C.beam)
                b:Box(x-.625,f+3.25,z-.5,x+.625,f+3.75,z+.5,C.heartwood)
                b:Box(x-.25,f+2.25,z+.375,x+.25,f+3,z+.875,C.honey)
                b:Box(x-.375,f+3,z+.25,x+.375,f+3.25,z+1,C.tile)
            end
            for _,h in ipairs({.5,1}) do b:Box(x,f+h,15,x+.25,f+h+.25,20,C.rail) end
        end
        for _,z in ipairs({14.75,20.25}) do
            b:Box(-4.75,f-1,z-.375,4.75,f-.5,z+.375,C.heartwood)
            for _,x in ipairs({-4.75,4.5}) do b:Box(x,f-1,z-.375,x+.25,f-.5,z+.375,C.rail) end
        end
        for i=0,12 do
            local z=12+i*.5
            for _,x in ipairs({-1.75,1.75}) do
                local h=f-1.75+i*.1
                b:Box(x-.25,h-.25,z,x+.25,h+.25,z+.5,C.beam)
            end
        end
        -- One enclosed sleeping lodge, one open tea pavilion and a rear study.
        -- Side screens face sideways into the landscape, outside the walking lane.
        for _,x in ipairs({-3.5,3.25}) do
            local sideDoor=(q==3 and x<0) or (q==1 and x>0)
            b:Box(x,f,15,x+.25,f+3.75,20.25,C.beam)
            if not sideDoor then
                for _,z in ipairs({15.25,17.75}) do
                    b:Box(x,f+.75,z,x+.25,f+3.25,z+2,C.paper)
                    b:Box(x,f+2,z,x+.25,f+2.25,z+2,C.rail)
                    b:Box(x,f+.75,z+.875,x+.25,f+3.25,z+1.125,C.heartwood)
                end
            end
        end
        b:Box(-3.5,f+3.75,18.25,3.5,f+4,18.75,C.rail)
        -- Rear wall, luminous paper screens and a timber transom above the entry.
        b:Box(-3.5,f,20.25,3.5,f+3.75,20.75,C.heartwood)
        for _,x in ipairs({-3.25,2}) do
            b:Box(x,f+.75,20.25,x+1.25,f+3.25,20.75,C.paper)
            b:Box(x,f+2,20.25,x+1.25,f+2.25,20.75,C.rail)
        end
        for _,x in ipairs({-1.25,1}) do b:Box(x,f,14.5,x+.25,f+2.75,15,C.heartwood) end
        b:Box(-1.5,f+2.5,14.5,1.5,f+2.75,15,C.rail)
        if q==3 or q==1 then
            -- Glazed side doors lead to the lift/gallery and keep the hearth lane open.
            local side=q==3 and -3.5 or 3.5
            b:Carve(side-.5,f,16,side+.5,f+2.75,20)
            if q==3 then
                b:Carve(-2,f,19.75,2,f+2.75,21)
                -- Exposed living crotch passes through a floor collar in one side bay.
                b:Cylinder(2.75,18,.75,f-.6,f+.8,C.ridge)
                b:Cylinder(2.75,18,.5,f+.8,f+1.25,C.bark)
            end
        end
        if q==1 then
            for _,z in ipairs({15.25,17.75}) do b:Carve(-3.5,f+.75,z,-3.25,f+3.25,z+2) end
            for _,x in ipairs({-3.25,2}) do b:Carve(x,f+.75,20.25,x+1.25,f+3.25,20.75) end
        end
        if q==3 then
            tiledRoof(b,0,17.5,5.75,5.25,f+4,1.75)
            b:Box(-2.75,f+4.75,15,2.75,f+6.75,20,C.beam)
            for _,x in ipairs({-2.75,2.5}) do
                b:Box(x,f+5.5,15.25,x+.25,f+6.5,19.75,C.paper)
                b:Box(x-.125,f+5.5,17.25,x+.375,f+6.5,17.75,C.beam)
            end
            tiledRoof(b,0,17.5,4.5,4,f+6.75,2)
            b:Box(-2,f+7.5,15.75,2,f+10.5,19.25,C.heartwood)
            for _,x in ipairs({-2,1.75}) do
                b:Box(x,f+8.5,16,x+.25,f+10,19,C.paper)
                b:Box(x-.125,f+8.5,17.25,x+.375,f+10,17.75,C.beam)
            end
            tiledRoof(b,0,17.5,3.5,3.25,f+10.5,2.25)
        else
            tiledRoof(b,0,17.5,5,4.5,f+4,2.5)
        end
        for _,x in ipairs({-3.75,3.5}) do
            b:Box(x,f+3.5,15,x+.25,f+3.75,20,C.litTimber)
        end
    end,offset,180-q*90)
end

-- The strips of paper sit four lattice cells behind the face of each sash.
-- Model one leaf in its own plane, then rotate it onto the building.
local function fineJoinery(ctx)
    local q=1/32
    local function sash(name,room,o,yaw,w,h,bays,door)
        ctx.detailRooms[name]=room
        chunk(ctx,"walkways",name,q,{0,0,-2*q},{w,h,7*q},true,function(b)
            TreeSurface.TrackSash(b)
            local function frame(x0,y0,x1,y1,z,d,t,slot)
                b:Box(x0,y0,z,x1,y0+t,z+d,slot)
                b:Box(x0,y1-t,z,x1,y1,z+d,slot)
                b:Box(x0,y0+t,z,x0+t,y1-t,z+d,slot)
                b:Box(x1-t,y0+t,z,x1,y1-t,z+d,slot)
            end
            for i=0,bays-1 do
                local a=w*i/bays
                local e=w*(i+1)/bays
                local foot=door and .625 or .125
                b:Box(a,0,0,e,foot,6*q,door and C.board or C.sill)
                frame(a,foot,e,h,0,6*q,2*q,C.beam)
                frame(a+2*q,foot+2*q,e-2*q,h-2*q,3*q,3*q,q,C.boardLight)
                b:Box(a+3*q,foot+3*q,4*q,e-3*q,h-3*q,5*q,C.paper)
                -- Both sides of the paper have actual bars, including the
                -- square returns in the upper panel of the sliding leaves.
                local strips=max(2,floor((e-a)/.34+.5))
                for j=1,strips-1 do
                    local x=q*floor((a+(e-a)*j/strips)/q)
                    b:Box(x,foot+2*q,2*q,x+q,h-2*q,6*q,C.rail)
                end
                for j=1,floor((h-foot)/.375)-1 do
                    local y=foot+j*.375
                    b:Box(a+2*q,y,2*q,e-2*q,y+q,6*q,C.rail)
                end
                frame(a+4*q,h-.65625,e-4*q,h-4*q,q,2*q,q,C.heartwood)
                if door then
                    b:Box(a+2*q,.25,-q,e-2*q,.4375,q,C.heartwood)
                    b:Box(e-4*q,.9375,-q,e-2*q,1.1875,q,C.inlay)
                end
            end
            if not door then b:Box(0,0,-2*q,w,2*q,7*q,C.sill) end
        end,o,yaw)
        local rot=Quaternion(yaw,Vector3.UP)
        local centre=o+rot*Vector3(w*.5,h*.5,4.5*q)
        local size=(yaw%180==0) and Vector3(w,h,3*q) or Vector3(3*q,h,w)
        ctx.sashBoxes[#ctx.sashBoxes+1]={centre,size}
    end
    local f=Layout.GUEST_Y
    for _,side in ipairs({-1,1}) do
        local x=side<0 and -8.5 or 1
        sash("guest_sash_"..side,"guest_rooms",Vector3(x,f+.75,-11.25),0,7.5,3,7)
        sash("guest_side_"..side,"guest_rooms",
            Vector3(side*8.5,f+.75,side<0 and -7 or -10.75),-side*90,3.75,2.5,3)
        -- The two sliding door leaves are parked outside the clear doorway.
        sash("guest_slider_"..side,"guest_rooms",Vector3(side<0 and -2 or 1,f,-11.53125),0,1,2.5,1,true)
    end
    local tea=Layout.PORCHES[2]
    local function teaAt(x,y,z) return Vector3(z,tea.y+y,tea.shift-x) end
    for _,x in ipairs({-3.25,2}) do
        sash("tea_back_"..x,"east_tea_house",teaAt(x+1.25,.75,20.75),-90,1.25,2.5,1)
    end
    for _,z in ipairs({15.25,17.75}) do
        sash("tea_side_"..z,"east_tea_house",teaAt(-3.5,.75,z+2),180,2,2.5,2)
    end
    for _,x in ipairs({-2.125,1.25}) do
        sash("tea_slider_"..x,"east_tea_house",teaAt(x,0,14.3125),90,.875,2.5,1,true)
    end

    for _,side in ipairs({-1,1}) do
        local name="guest_daybed_"..side
        ctx.detailRooms[name]="guest_rooms"
        chunk(ctx,"walkways",name,1/16,{-1.375,0,-.9375},{1.375,2,.9375},false,function(b)
            -- Four feet, framed apron, slatted bed, bound mat, head bolster.
            for _,x in ipairs({-1.1875,1.0625}) do for _,z in ipairs({-.75,.625}) do
                b:Box(x,0,z,x+.125,.5,z+.125,C.beam)
            end end
            b:Box(-1.25,.3125,-.8125,1.25,.5,.8125,C.heartwood)
            b:Box(-1.375,.5,-.875,1.375,.5625,.875,C.boardLight)
            b:Box(-1.25,.5625,-.75,1.25,.6875,.75,C.mat)
            for _,z in ipairs({-.6875,.5625}) do b:Box(-1.25,.6875,z,1.25,.75,z+.0625,C.weave) end
            local endX=side<0 and -1.1875 or .8125
            b:Box(endX,.6875,-.625,endX+.375,.875,.625,C.cushion)
            b:Box(endX+.0625,.875,-.5625,endX+.3125,.9375,.5625,C.cushion)
            -- Timber niche and an open screen at the head, outside the aisle.
            local x=side<0 and -1.3125 or 1.1875
            for _,z in ipairs({-.8125,.75}) do b:Box(x,.5,z,x+.125,2,z+.0625,C.beam) end
            for _,y in ipairs({1.0625,1.5,1.9375}) do b:Box(x,y,-.8125,x+.125,y+.0625,.8125,C.rail) end
            for z=-.625,.625,.25 do b:Box(x,1.5,z,x+.0625,2,z+.0625,C.boardLight) end
            -- A recessed cubby built into the head screen, open toward the bed.
            local front=x+(side<0 and .25 or -.1875)
            local back=front+side*.25
            local lo,hi=min(front,back),max(front,back)
            b:Box(lo,1.0625,.1875,hi,1.125,.75,C.boardLight)
            b:Box(lo,1.5,.1875,hi,1.5625,.75,C.heartwood)
            for _,z in ipairs({.1875,.6875}) do b:Box(lo,1.125,z,hi,1.5,z+.0625,C.beam) end
            b:Box(back,1.125,.1875,back-side*.0625,1.5,.75,C.board)
        end,Vector3(side*5.5,f,-8.625))
        name="tea_table_"..side
        ctx.detailRooms[name]="east_tea_house"
        chunk(ctx,"walkways",name,1/16, {-.625,0,-.9375},{.625,1.25,.9375},false,function(b)
            for _,x in ipairs({-.5,.375}) do for _,z in ipairs({-.8125,.6875}) do
                b:Box(x,0,z,x+.125,.75,z+.125,C.beam)
            end end
            b:Box(-.5,.625,-.8125,.5,.75,.8125,C.heartwood)
            b:Box(-.625,.75,-.9375,.625,.875,.9375,C.board)
            b:Box(-.5625,.875,-.875,.5625,.9375,.875,C.boardLight)
            b:Box(-.3125,.9375,-.5625,.3125,1,.625,C.mat)
            for _,z in ipairs({-.3125,.3125}) do
                b:Cylinder(0,z,.125,1,1.125,C.tileEdge)
                b:Cylinder(0,z,.0625,1.125,1.1875,C.sill)
            end
        end,teaAt(side*2.625,0,17.5),90)
    end

    local function moulding(name,x,y,z,capital)
        local half=capital and .875 or .625
        chunk(ctx,"walkways",name,1/16,{-half,0,-.625},{half,capital and .5625 or .375,.625},true,function(b)
            if capital then
                b:Box(-.375,0,-.375,.375,.125,.375,C.heartwood)
                b:Box(-.5625,.125,-.375,.5625,.3125,.375,C.rail)
                b:Box(-.375,.1875,-.5625,.375,.375,.5625,C.beam)
                b:Box(-.8125,.3125,-.3125,.8125,.5,.3125,C.heartwood)
                for _,s in ipairs({-1,1}) do
                    b:Box(s*.8125-.0625,.375,-.1875,s*.8125+.0625,.4375,.1875,C.boardLight)
                end
            else
                b:Box(-.625,0,-.625,.625,.125,.625,C.homeAshlar)
                b:Box(-.5625,.125,-.5625,.5625,.25,.5625,C.homeAshlar)
                b:Box(-.4375,.25,-.4375,.4375,.375,.4375,C.homeAshlar)
            end
            if name:match("^guest_post") then b:Carve(-half,0,.25,half,.625,.625) end
        end,Vector3(x,y,z))
    end
    local function column(name,x,z,base,top)
        moulding(name.."_shoe",x,base,z,false)
        moulding(name.."_capital",x,top,z,true)
    end
    for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do for _,z in ipairs({-16.75,-11.5}) do
        column("gate_"..x.."_"..z,x,z,2.6875,5.875)
    end end
    for _,x in ipairs({-4,0,4,8}) do column("guest_post_"..x,x,-14.75,f,f+2.875) end
    for _,p in ipairs(Layout.PORCHES) do
        local rot=Quaternion(180-p.q*90,Vector3.UP)
        for _,x in ipairs({-3.5,3.5}) do for _,z in ipairs({14.75,20.25}) do
            local a=Vector3(0,0,p.shift)+rot*Vector3(x,0,z)
            column(p.name.."_"..x.."_"..z,a.x,a.z,p.y+.1875,p.y+2.875)
        end end
    end
end

-- Hand-scale groups use the same island lattice as the surrounding joinery.
-- Each vignette is clipped against the building before its mesh is finalized.
local function innFurnishings(ctx)
    local q=1/16
    local function prop(name,x,y,z,lo,hi,paint)
        chunk(ctx,"walkways","inn_"..name,q,lo,hi,true,paint,Vector3(x,y,z))
    end
    local function tableFrame(b,x,y,z,w,d,h)
        for _,sx in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
            local a,c=x+sx*(w-.125),z+sz*(d-.125)
            b:Box(a-q,y,c-q,a+q,y+h,c+q,C.beam)
        end end
        b:Box(x-w+q,y+h-.1875,z-d+q,x+w-q,y+h-q,z+d-q,C.heartwood)
        b:Box(x-w,y+h-q,z-d,x+w,y+h,z+d,C.boardLight)
    end
    local function jar(b,x,y,z,r,h,body,lid)
        b:Cylinder(x,z,r*.62,y,y+q,body)
        b:Ellipsoid(x,y+h*.46,z,r,h*.45,r,body)
        b:Cylinder(x,z,r*.53,y+h*.72,y+h-q,body)
        b:Cylinder(x,z,r*.66,y+h-q,y+h,lid)
    end
    local function ledger(b,x,y,z)
        b:Box(x-.25,y,z-.1875,x+.25,y+q,z+.1875,C.heartwood)
        b:Box(x-.25,y+q,z-.1875,x+.25,y+.125,z+.1875,C.sand)
        b:Box(x-.25,y+.125,z-.1875,x+.25,y+.1875,z+.1875,C.weave)
        b:Box(x-.1875,y+.1875,z-.1875,x-.125,y+.25,z+.1875,C.mat)
    end
    local function crate(b,x,y,z)
        b:Box(x,y,z,x+.875,y+.6875,z+.75,C.board)
        for _,a in ipairs({x,x+.75}) do
            b:Box(a,y,z-q,a+.125,y+.75,z+.8125,C.heartwood)
        end
        for i=0,7 do
            b:Box(x+i*.09375,y+.0625+i*.0625,z-q,x+.1875+i*.09375,y+.1875+i*.0625,z,C.rail)
        end
    end
    prop("reception",-3.875,2,-10.5,{-1.125,0,-.625},{1.125,2.625,1.5},function(b)
        tableFrame(b,0,0,0,1.0625,.5,1)
        ledger(b,-.375,1,0)
        b:Box(.125,1,-.25,.375,1.0625,.0625,C.tile)
        b:Box(.25,1.0625,-.125,.3125,1.4375,-.0625,C.rail)
        jar(b,.6875,1,.125,.1875,.3125,C.inlay,C.tile)
        for _,x in ipairs({-1,.875}) do b:Box(x,0,.875,x+.125,2.5,1.375,C.beam) end
        for _,h in ipairs({.5,1.1875,1.875,2.5}) do
            b:Box(-1.0625,h-q,.8125,1.0625,h,1.4375,C.heartwood)
            if h<2.5 then
                jar(b,-.625,h,1.125,.1875,.4375,C.cushion,C.tile)
                jar(b,0,h,1.125,.25,.5,C.furrow,C.weave)
                jar(b,.625,h,1.125,.1875,.375,C.tileEdge,C.inlay)
            end
        end
    end)
    prop("arrival_sign",4.5,2,-15,{-1,0,-.5},{1.25,1.875,.5},function(b)
        for _,x in ipairs({-.875,-.1875}) do
            b:Box(x,0,-.3125,x+.125,q,.375,C.heartwood)
            b:Box(x,0,-q,x+.125,1.75,q,C.beam)
        end
        b:Box(-.9375,.625,-.125,0,1.5625,.125,C.sill)
        b:Box(-1,1.5625,-.1875,.0625,1.6875,.1875,C.rail)
        for _,x in ipairs({-.75,-.5,-.3125}) do
            b:Box(x,.8125,-.1875,x+q,1.375,-.125,C.sand)
        end
        crate(b,.25,0,-.375)
    end)
    -- Level loading pallet sits into the sloping bank beside the pier.
    prop("dock_freight",-17,1.5625,-22,{-1.625,-1.5,-.8125},{1.625,1.625,.75},function(b)
        for _,x in ipairs({-1.375,0,1.375}) do for _,z in ipairs({-.5,.5}) do
            b:Box(x-.125,-1.5,z-.125,x+.125,.125,z+.125,C.beam)
        end end
        b:Box(-1.625,.0625,-.8125,1.625,.1875,.75,C.boardLight)
        crate(b,-1.4375,.1875,-.625)
        crate(b,-1.375,.9375,-.5625)
        for _,y in ipairs({.25,.875}) do b:Cylinder(.0625,-.1875,.4375,y,y+.125,C.tile) end
        b:Ellipsoid(.0625,.625,-.1875,.4375,.4375,.4375,C.board)
        b:Cylinder(.0625,-.1875,.375,.9375,1.0625,C.heartwood)
        for i=0,2 do
            local x=i==2 and 1 or .875+i*.25
            local y=i==2 and .6875 or .4375
            local z=i==1 and .3125 or -.25
            b:Ellipsoid(x,y,z,.4375,.25,.3125,C.sand)
            b:Cylinder(x+.1875,z,.09375,y+.1875,y+.3125,C.weave)
        end
    end)
    prop("tea_service",17.5,26,-8.125,{-.53125,0,-.3125},{.5625,.4375,.3125},function(b)
        jar(b,-.0625,0,0,.1875,.3125,C.cushion,C.tileEdge)
        b:Box(-.3125,.1875,-q,-.1875,.25,q,C.cushion)
        b:Box(.0625,.125,-q,.25,.1875,q,C.cushion)
        b:Box(.1875,.1875,-q,.25,.3125,q,C.cushion)
        b:Box(.0625,.25,-q,.25,.3125,q,C.cushion)
        b:Cylinder(.375,0,.1875,0,q,C.tileEdge)
        b:Ellipsoid(.375,.09375,0,.125,q,.125,C.sand)
    end)
    prop("study_desk",2.25,25,18.375,{-.625,0,-1.125},{.625,1.625,1.125},function(b)
        tableFrame(b,0,0,0,.5,1,.875)
        ledger(b,0,.875,-.5)
        b:Box(-.25,.875,.125,0,.9375,.5,C.tile)
        for i=0,3 do
            local z=.5625+i*.125
            b:Box(.1875,.875,z,.4375,1.375,z+q,i%2==0 and C.mat or C.sill)
        end
    end)
    prop("washstand",7.25,14,-8.5,{-.5,0,-.5},{.5,1.125,.5},function(b)
        tableFrame(b,0,0,0,.4375,.4375,.8125)
        b:Cylinder(0,0,.25,.8125,.875,C.inlay)
        b:Cylinder(0,0,.375,.875,1.0625,C.inlay)
        b:Cylinder(0,0,.3125,.9375,1.0625,false)
    end)
    prop("balcony_bench",8.125,14,-13,{-.4375,0,-1.375},{.4375,.875,1.375},function(b)
        tableFrame(b,0,0,0,.375,1.3125,.5)
        for _,z in ipairs({-.75,.375}) do b:Box(-.3125,.5,z,.3125,.625,z+.625,C.cushion) end
    end)
    prop("terrace_pine",5.5,14.5,-15.5,{-.75,0,-.5625},{.75,1.6875,.5625},function(b)
        b:Box(-.4375,0,-.3125,.4375,.125,.3125,C.homeAshlar)
        b:Box(-.5,.125,-.375,.5,.4375,.375,C.tile)
        b:Box(-.5625,.375,-.4375,.5625,.5,.4375,C.tileEdge)
        b:Box(-.4375,.5,-.3125,.4375,.5625,.3125,C.bedMoss)
        for i=0,6 do
            local x=i<4 and -.1875+i*q or (6-i)*q
            b:Box(x,.5625+i*.125,-q,x+.1875,.75+i*.125,q,C.bark)
        end
        b:Ellipsoid(-.25,.9375,0,.4375,.1875,.3125,C.leafDeep)
        b:Ellipsoid(.3125,1.1875,0,.375,.1875,.25,C.fern)
        b:Ellipsoid(0,1.5,0,.375,.1875,.25,C.leafFern)
    end)
    for _,x in ipairs({-2.75,2.75}) do
        prop("bell_"..x,x,6.75,-16.75,{-.1875,-.875,-.1875},{.1875,0,.1875},function(b)
            b:Box(0,-.25,0,q,0,q,C.sill)
            b:Cylinder(0,0,.125,-.375,-.25,C.inlay)
            b:Cylinder(0,0,.1875,-.4375,-.375,C.inlay)
            b:Box(0,-.6875,0,q,-.4375,q,C.inlay)
            b:Box(-q,-.875,0,q,-.6875,q,C.mat)
        end)
    end
end

-- The eaves follow the original hipped roof's cubic corner rise. Each strip
-- has its own shallow allocation; even the gate fascia is split at midspan.
local function roofTrim(ctx,name,centre,yaw,rx,rz,rise,showRidge)
    local q=1/16
    local rot=Quaternion(yaw,Vector3.UP)
    for edge=0,3 do
        local edgeYaw=edge*90
        local width=edge%2==0 and rx or rz
        local depth=edge%2==0 and rz or rx
        local face=Quaternion(edgeYaw,Vector3.UP)
        local o=centre+rot*(face*Vector3(0,0,depth))
        local reach=width+.5625
        local splits=reach>8 and 2 or 1
        for part=1,splits do
            local lo=-reach+(part-1)*2*reach/splits
            local hi=-reach+part*2*reach/splits
            chunk(ctx,"walkways",name.."_eave_"..edge.."_"..part,q,{lo,-.25,-.375},{hi,2.375,.8125},true,function(b)
                columns(b,function(x,z,i,k)
                    local tip=max(0,abs(x)-width)
                    local u=min(1,abs(x)/width)
                    local lift=1.05*u^3+tip*(1+tip)
                    local sweep=max(0,u-.72)^2*2.8+tip*.65
                    local dz=z-sweep
                    if dz<-.3125 or dz>.375 then return end
                    local rib=abs((x+.1875)%.375-.1875)
                    if dz<.125 then
                        span(b,i,k,lift-.1875,lift+.0625,tip>.01 and C.rail or C.beam)
                        span(b,i,k,lift+.0625,lift+.25,C.tile)
                    end
                    -- Curved tile caps project past the continuous drip edge.
                    if rib<.15625 and dz>=-.25 and dz<.3125 then
                        local arch=sqrt(max(0,.15625^2-rib^2))
                        span(b,i,k,lift+.1875+arch-.0625,lift+.1875+arch,C.tileEdge)
                        if dz>.1875 and rib>.09375 then span(b,i,k,lift+.125,lift+.25,C.tileEdge) end
                    end
                    if tip>.375 and dz>-.0625 and dz<.1875 then
                        span(b,i,k,lift+.25,lift+.4375,C.tileEdge)
                    end
                end)
            end,o,(yaw+edgeYaw)%360)
        end
    end
    if showRidge then
        -- The hip lines meet near the centre of these nearly square roofs.
        local length=max(.875,rx-rz+.625)
        chunk(ctx,"walkways",name.."_ridge",q,{-length,rise-.1875,-.3125},{length,rise+1.125,.3125},true,function(b)
            columns(b,function(x,z,i,k)
                local endLift=max(0,abs(x)-length+.5625)^2*1.8
                local cap=sqrt(max(0,.3125^2-z*z))
                local collar=floor((x+length)*16)%6==0
                span(b,i,k,rise-.1875,rise+.375+endLift,C.tile)
                span(b,i,k,rise+.375+endLift,rise+.375+endLift+cap+(collar and q or 0),
                    collar and C.tileEdge or C.tile)
            end)
        end,centre,yaw)
    end
end

local function arrivalCarpentry(ctx)
    local q=1/16
    roofTrim(ctx,"gate",Vector3(0,7.25,-14),0,7.75,4.5,2.25,true)
    chunk(ctx,"walkways","gate_tablet",q,{-2.625,5.375,-18},{2.625,7,-17.25},true,function(b)
        b:Box(-2.5625,5.4375,-17.75,2.5625,6.6875,-17.5,C.furrow)
        for _,h in ipairs({5.4375,6.625}) do
            b:Box(-2.5625,h,-17.8125,2.5625,h+q,-17.6875,C.rail)
        end
        for _,x in ipairs({-2.5625,2.5}) do b:Box(x,5.5,-17.8125,x+q,6.625,-17.6875,C.rail) end
        for _,x in ipairs({-1.875,1.875}) do
            b:Box(x-q,6.6875,-17.6875,x+q,6.9375,-17.5625,C.beam)
            b:Box(x-.125,6.875,-17.6875,x+.125,7,-17.25,C.beam)
        end
        -- Raised lettering, read left to right from the southern bridge.
        local glyphs={
            {0,0x0618,0x0418,0x3f80,0x24be,0x24b0,0x2498,0x3f98,0x24bc,0x24be,0x3f9a,0x2498,0x0418,0x0418,0x0418,0},
            {0,0x0080,0x0080,0x0080,0x3ffe,0x01c0,0x03e0,0x02b0,0x06b0,0x0c98,0x188c,0x388e,0x0086,0x0080,0x0080,0},
            {0x0180,0x3ffe,0x3006,0x3066,0x07f0,0x0638,0x03e8,0x03e0,0x3e3c,0x0ffc,0x0c10,0x0c10,0x0ff8,0x0c18,0,0},
            {0,0x0318,0x0b08,0x0b08,0x3f3e,0x0fc8,0x231c,0x3e3c,0x07fc,0x1a4e,0x0e0a,0x0e08,0x2f18,0x39d8,0x3000,0},
        }
        for g,rows in ipairs(glyphs) do for row,mask in ipairs(rows) do for col=0,15 do
            if mask & (1<<col)~=0 then
                local x=-2.1875+(g-1)*1.125+col*q
                local y=6.5625-row*q
                b:Box(x,y,-17.8125,x+q,y+q,-17.75,C.inlay)
            end
        end end end
    end)
    for _,z in ipairs({-16.75,-11.5}) do for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do
        chunk(ctx,"walkways","gate_stone_toe_"..x.."_"..z,q,{-.75,0,-.75},{.75,.25,.75},true,function(b)
            columns(b,function(u,v,i,k)
                if abs(u)+abs(v)<1.3125 then
                    span(b,i,k,0,.125,C.homeAshlar)
                    if max(abs(u),abs(v))<.6875 then span(b,i,k,.125,.25,C.homeAshlar) end
                end
            end)
        end,Vector3(x,2.4375,z))
    end end
    for _,x in ipairs({-5.5,-3.5,3.5,5.5}) do
        chunk(ctx,"walkways","gate_eave_bracket_"..x,q,{-.75,0,-1.375},{.75,.8125,.125},true,function(b)
            for j=0,3 do
                local y=j*.1875
                local tip=-.3125-j*.3125
                b:Box(-.1875,y,tip,.1875,y+.1875,.125,C.beam)
                b:Box(-.375-j*.125,y,tip,.375+j*.125,y+.125,tip+.25,C.rail)
                b:Box(-q,y,tip-q,q,y+.125,tip,C.heartwood)
            end
        end,Vector3(x,6.3125,-17))
    end
    for _,side in ipairs({-1,1}) do
        chunk(ctx,"perch","stream_balustrade_"..side,q,{-.3125,0,0},{.3125,1.875,5.375},true,function(b)
            b:Box(-q,.25,.0625,q,.375,5,C.heartwood)
            b:Box(-q,.8125,.0625,q,.9375,5,C.rail)
            for i=0,18 do
                local z=.1875+i*.25
                b:Box(-q,.3125,z,q,.875,z+q,C.beam)
                local h=i%2==0 and .4375 or .625
                b:Box(-q,h,z,q,h+q,z+.3125,C.boardLight)
            end
            for i=0,2 do
                local z=i*2+.125
                b:Box(-.1875,.8125,z-.1875,.1875,.9375,z+.1875,C.rail)
                for tier=0,2 do
                    local r=.25-tier*q
                    b:Cylinder(0,z,r,1.5+tier*q,1.5625+tier*q,C.beam)
                end
                b:Box(-.1875,1.1875,z-q,.1875,1.3125,z+q,C.heartwood)
            end
        end,Vector3(side*2.375,2,-37))
    end
end

local function porchTrim(ctx)
    for _,p in ipairs(Layout.PORCHES) do
        local yaw=(180-p.q*90)%360
        local centre=Vector3(0,p.y,p.shift)
        local rot=Quaternion(yaw,Vector3.UP)
        local function trim(tier,height,rx,rz,rise,top)
            roofTrim(ctx,p.name.."_"..tier,centre+rot*Vector3(0,height,17.5),yaw,rx,rz,rise,top)
        end
        if p.q==3 then
            trim("lower",4,5.75,5.25,1.75,false)
            trim("middle",6.75,4.5,4,2,false)
            trim("tower",10.5,3.5,3.25,2.25,true)
        else
            trim("roof",4,5,4.5,2.5,true)
        end
        -- The outer rim projects beyond the branch saddle. Pegged knees sit
        -- between the three existing beam brackets on this face.
        for _,lateral in ipairs({-1.25,1.25}) do
            local o=centre+rot*Vector3(lateral,-.5,21.625)
            chunk(ctx,"walkways",p.name.."_balcony_knee_"..lateral,1/16,
                {-1.375,-1.5625,-.3125},{.375,0,.3125},true,function(b)
                    b:Shape(-1.375,-1.5625,-.3125,.375,0,.3125,function(x,y,w)
                        local edge=max(0,x-.1875)+max(0,abs(w)-.125)
                        local pin=abs(x+.1875)<.125 and abs(y+.25)<.125
                        if pin and abs(w)<.25 then
                            if abs(w)<.1875 then return C.boardLight end
                            return
                        end
                        if y>=-.375 and y< -edge and abs(w)<.25 then return C.rail end
                        if x<=0 and abs(y-x+.25)<.1875 and abs(w)<.1875 then return C.beam end
                    end)
                end,o,(yaw-90)%360)
        end
    end
end
-- Octagonal cross-sections shave the four timber arrises. One static draw
-- contains all braces and their through-pegs; the running surfaces stay clear.
function M.BuildCorbels(ctx,scene)
    local node=scene:CreateChild("TreeCorbels")
    node.position=ctx.origin
    local g=node:CreateComponent("CustomGeometry")
    g:BeginGeometry(0,TRIANGLE_LIST)
    local section={{-1,-.68},{-.68,-1},{.68,-1},{1,-.68},{1,.68},{.68,1},{-.68,1},{-1,.68}}
    local function beam(a,b,width,height,slot,socket,bevelEnd)
        local axis=(b-a):Normalized()
        local side=abs(axis.y)>.98 and Vector3(1,0,0) or axis:CrossProduct(Vector3.UP):Normalized()
        local up=axis:CrossProduct(side):Normalized()
        local start,finish={},{}
        local color=Color(slot/255,0,0,1)
        for i,p in ipairs(section) do
            local offset=side*(p[1]*width*.5)+up*(p[2]*height*.5)
            start[i],finish[i]=a+offset,b+offset
        end
        local function triangle(p,q,r)
            local n=(q-p):CrossProduct(r-p):Normalized()
            for _,v in ipairs({p,q,r}) do
                g:DefineVertex(v);g:DefineNormal(n);g:DefineColor(color)
                -- Grain axis of this particular member; the material is shared.
                g:DefineTexCoord(Vector2(math.atan(axis.z,axis.x),math.asin(axis.y)))
            end
        end
        local shoulder=finish
        if bevelEnd then
            shoulder={}
            for i=1,8 do
                shoulder[i]=finish[i]-axis*.0625
                finish[i]=b+(finish[i]-b)*.72
            end
        end
        for i=1,8 do
            local j=i%8+1
            triangle(start[i],start[j],shoulder[j]);triangle(start[i],shoulder[j],shoulder[i])
            if bevelEnd then
                triangle(shoulder[i],shoulder[j],finish[j]);triangle(shoulder[i],finish[j],finish[i])
            end
            if socket then
                -- Octagonal mortise lip, chamfer and recessed peg end.
                for _,endFace in ipairs({false,true}) do
                    local centre=endFace and b or a
                    local ring=endFace and finish or start
                    local outerI,outerJ=ring[i],ring[j]
                    local innerI=centre+(outerI-centre)*.65
                    local innerJ=centre+(outerJ-centre)*.65
                    local depth=axis*(endFace and -.0625 or .0625)
                    if not endFace then outerI,outerJ=outerJ,outerI;innerI,innerJ=innerJ,innerI end
                    triangle(outerI,outerJ,innerJ);triangle(outerI,innerJ,innerI)
                    triangle(innerI,innerJ,innerJ+depth);triangle(innerI,innerJ+depth,innerI+depth)
                    triangle(centre+depth,innerI+depth,innerJ+depth)
                end
            else
                triangle(a,start[j],start[i]);triangle(b,finish[i],finish[j])
            end
        end
    end
    local count=0
    local function bracket(x,y,z,dx,dz,reach)
        local top=Vector3(x,y-.52,z)
        local out=Vector3(dx,0,dz)
        local pin=Vector3(-dz,0,dx)*.3125
        local heel=top-out*reach-Vector3.UP*reach
        beam(heel,top,.34,.40,C.rail)
        beam(heel-Vector3.UP*.14,top-out*reach+Vector3.UP*.25,.37,.39,C.beam)
        beam(top-out*(reach+.22),top+out*.32,.42,.28,C.rail,false,true)
        for _,point in ipairs({heel+Vector3.UP*.10,top-out*.20}) do beam(point-pin,point+pin,.25,.25,C.heartwood,true) end
        count=count+1
    end
    for x=-7.5,7.5,2.5 do bracket(x,Layout.GUEST_Y,-15,0,-1,2) end
    for _,p in ipairs(Layout.PORCHES) do
        local x,z=p.q==3 and -1 or p.q==1 and 1 or 0,p.q==2 and 1 or 0
        for i=-2.5,2.5,2.5 do bracket(21*x+i*z,p.y,p.shift+21*z+i*x,x,z,1.8) end
    end
    for _,p in ipairs(Layout.walks) do
        if p.name=="sky_bridge" or p.name=="lower_flight" or p.name=="upper_flight" or p.name=="watch_stair" then
            for t=1.25,p.run-1,2.5 do
                local x,z=p.x+p.dx*t,p.z+p.dz*t
                local dx,dz=p.dz*p.rail,-p.dx*p.rail
                bracket(x+dx*1.72,Layout.pathHeight(p,x,z),z+dz*1.72,dx,dz,1.25)
            end
        end
    end
    for z=-21.25,-8.75,2.5 do bracket(2,Layout.bridgeHeight(z),z,1,0,1.4) end
    for z=-8.875,-3.875,2.5 do bracket(-28.75,27.5,z,-1,0,1.45) end
    for _,x in ipairs({12.75,17.25}) do for z=-24,-19,2.5 do
        bracket(x,6.25,z,x<15 and -1 or 1,0,.85)
    end end
    g:Commit();g.castShadows=true
    -- Clone an already-bound volume material so the custom mesh inherits
    -- the engine-assigned palette atlas coordinates, including virtual banks.
    local source=Voxels.surfaceFor(ctx,"heartwood_0",.25)
    local material=source:Clone()
    material:SetShaderParameter("tree_surface",Variant(6.0))
    GroundContact.Register(material,"c")
    ctx.materials["RuinsVoxel/corbels"]=material
    g:SetMaterial(material)
    ctx.corbelCount=count
end

function M.BuildDetails(ctx)
    fineJoinery(ctx)
    innFurnishings(ctx)
    arrivalCarpentry(ctx)
    porchTrim(ctx)
end

function M.BuildLodges(ctx)
    for _,p in ipairs(Layout.PORCHES) do pavilion(ctx,p) end
end

function M.FitCollision(ctx)
    ctx.gateTrim={}
    ctx.windowCollision={}
    for _,box in ipairs(ctx.sashBoxes) do
        local p,size=box[1],box[2]
        ctx.windowCollision[#ctx.windowCollision+1]=Voxels.CollisionBox(ctx,p.x,p.y,p.z,size.x,size.y,size.z)
    end
    local function jamb(...) ctx.gateTrim[#ctx.gateTrim+1]=Voxels.CollisionBox(ctx,...) end
    jamb(-1.225,3.4,-9.5,.05,2.8,.5)
    jamb(1.225,3.4,-9.5,.05,2.8,.5)
    jamb(0,4.9,-9.5,2.5,.2,.5)
end

return M
