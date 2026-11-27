-- Island-local metres. Geometry groups are committed by the same owner as the ground floor.
--
-- Massing (after the Dawn-Winery style brief): a stone ground hall, a timber-framed
-- plaster storey over the whole footprint, then an asymmetric top: the west wing
-- rises one more storey under a steep front-facing gable, the east wing is a flat
-- terrace with a stone balustrade, reached by a glazed door from the west attic.
-- Build stage 2 shows only the full-width second storey under one long roof.
local P = require('ruins.RuinsPalette').P
local Upper = { Windows = {}, Planters = {} }

-- Shared footprint. The ground floor (HomeIsland) builds its walls on the same box.
local X0, X1, Z0, Z1 = -16, -1, 7, 15
local SPLIT = -7              -- west wing X0..SPLIT, east terrace SPLIT..X1
-- The ground hall is 5 m floor to ceiling, the second storey 4 m.
local F2, F3 = 5.75, 9.75     -- second-storey base, third-storey / terrace base
local CZ = (Z0+Z1)/2
local WEST_CX = (X0+SPLIT)/2
local KNEE = F3+3.25           -- west attic wall top; the upper door keeps a full head above the player
local GABLE_HALF, GABLE_EAVE, GABLE_RISE = 5, KNEE-.375, 4.5
-- Outer stair: 0.375 m risers and treads; the terrace's back rail opens west of STAIR_GAP.
local RISE, TREAD = .375, .5
local STAIR_GAP = X1+.5-math.floor((F3-12*RISE)/RISE)*TREAD+.25
Upper.Footprint = { x0=X0, x1=X1, z0=Z0, z1=Z1, split=SPLIT, second=F2, third=F3 }

local windowLamps={second={},third={}}
local step = .125
-- The shell stays on a 0.125 m grid. Local detail brushes below use smaller
-- cells for exposed frames without fine-subdividing the whole house.
local detailStep, trimStep = .0625, .03125
local woodX, woodY, woodZ, oakX, oakZ = 152,157,159,150,158
local abs, floor, ceil, min, max, sqrt = math.abs, math.floor, math.ceil, math.min, math.max, math.sqrt
local function clamp(v, a, b) return max(a, min(b, v)) end

-- Upper wall fill is deliberately a small, shared surface vocabulary: mostly
-- plaster, with sparse exposed blocks only on the outer wall skin. Interior
-- cells remain plaster so this never changes collision or window carving.
local function upperWallMaterial(x,y,z)
    local front = z <= Z0+.125
    local skin = front or x <= X0+.125 or x >= X1-.125 or z >= Z1-.125
        or (y >= F3 and abs(x-SPLIT) < .25)
    if not skin then return P.HOME_PLASTER end
    local along = (front or z >= Z1-.125) and x or z
    local row = floor((y-F2)/.75)
    local col = floor((along+16.0)/1.5)
    if row>=0 and ((col+row*(front and 5 or 3))%(front and 23 or 17))==4 then return P.HOME_EXPOSED end
    return P.HOME_PLASTER
end

local function window(group, faceX, faceZ, nx, nz, bottom, width, height, flowers)
    local w = { group=group, x=faceX-nx*.3125, z=faceZ-nz*.3125, y=bottom+height/2,
        nx=nx, nz=nz, width=width, height=height, flowers=flowers }
    Upper.Windows[#Upper.Windows+1] = w
    return w
end
-- Second storey: the bay rhythm of the timber frame, three bays per side.
local secondEntry={x0=-2.5,x1=-1.0,bottom=F2+.25,top=F2+3.125}
local secondSill, secondHeight = F2+1.0, 2.25
for _,x in ipairs({-14.5,-11.5,-8.5,-5.5,-2.5}) do
    local w=window('second',x,Z0,0,-1,secondSill,1.875,secondHeight,true)
    if x==-8.5 then windowLamps.second[1]={x=x,y=secondSill+.5,z=Z0,nx=0,nz=-1} end
    -- The eastern rear bay is the stair entrance, never a glazed window.
    if x~=-2.5 then window('second',x,Z1,0,1,secondSill,1.625,secondHeight) end
end
for _,z in ipairs({9,11,13}) do
    window('second',X0,z,-1,0,secondSill,1.375,secondHeight)
    window('second',X1,z,1,0,secondSill,1.375,secondHeight)
end
-- West attic: a tall gable window over a timber balcony, a small apex light,
-- and side lights in both knee walls.
window('third',WEST_CX,Z0,0,-1,F3+.75,2.5,2.25,true)
windowLamps.third[1]={x=WEST_CX,y=F3+1.25,z=Z0,nx=0,nz=-1}
window('third',WEST_CX,Z0,0,-1,F3+3.75,1.0,.875)
window('third',WEST_CX,Z1,0,1,F3+.75,1.875,1.75)
for _,z in ipairs({9.5,12.5}) do window('third',X0,z,-1,0,F3+.5,1.25,1.5) end
for _,z in ipairs({8.75,13.25}) do window('third',SPLIT,z,1,0,F3+.5,1.25,1.5) end
-- The east knee wall occupies 0.375 m of the corner; leave 1.25 m of
-- clear floor width beside it for the player's capsule and turning room.
local terraceDoor={x0=SPLIT-1.625,x1=SPLIT-.125,z=Z1,bottom=F3+.25,top=F3+3.0}
-- The terrace is entered from the attic through its east knee wall, between the two side lights.
local sideDoor={z0=CZ-.75,z1=CZ+.75,bottom=F3+.25,top=F3+2.75}

-- 外梯尺寸岛屿局部米：渲染的台阶、隐形斜坡和控制器报的踏面必须是同一组数字。
-- A 段沿东墙 +Z 往上，转角平台后 B 段沿北墙 -X 再上一段到露台门口。
local S = {
    lane0 = X1 + .5, lane1 = X1 + 1.875,
    back0 = Z1 + .5, back1 = Z1 + 1.875,
    startZ = Z0 + .5,
    rise = RISE, tread = TREAD, nA = 15, nB = 11,
}
S.landA = S.nA * RISE
S.landB = S.landA + S.nB * RISE
S.endX = S.lane0 - S.nB * TREAD
S.landingX0 = min(S.endX - 1.625, terraceDoor.x0 - .25)
S.z1 = Z1
S.turnLand = Z1 - TREAD   -- A 段斜板结束、平台开始的 z
S.endLand = S.endX + TREAD -- B 段斜板结束、终平台开始的 x
S.middleDoor,S.atticDoor=secondEntry,terraceDoor
Upper.Stair = S

-- 该点的可见踏面顶面（岛屿局部 Y）；不在外梯范围返回 nil。
-- 控制器靠这个值把模型沉到真台阶上，所以这里是唯一权威。
---@param x number
---@param z number
---@return number?
function Upper.StairTreadY(x, z)
    local eps = 1 / 64
    local function within(v, a, b) return v >= a - eps and v <= b + eps end
    -- B 段先判：它和转角平台在 z 上重叠。
    if within(z, S.back0, S.back1) and within(x, S.endX, S.lane0) then
        local i = clamp(math.ceil((S.lane0 - x) / S.tread), 1, S.nB)
        return S.landA + i * S.rise
    end
    if within(z, Z1, S.back1) and within(x, S.landingX0, S.endX) then
        return S.landB
    end
    if within(z, S.startZ, Z1) and within(x, S.lane0, S.lane1) then
        local i = clamp(math.ceil((z - S.startZ) / S.tread), 1, S.nA)
        return i * S.rise
    end
    if within(z, Z1, S.back1) and within(x, S.lane0, S.lane1) then
        return S.landA
    end
    return nil
end

-- All window details are written in a local tangent/outward basis. The opening is
-- recessed two cells behind the wall, with a clear reveal and glazing bars.
local function drawWindow(b,w)
    local tx,tz = abs(w.nz),abs(w.nx)
    local function box(a,y0,d,c,y1,e,mat)
        b:Box(w.x+tx*a+w.nx*d,y0,w.z+tz*a+w.nz*d,
              w.x+tx*c+w.nx*e,y1,w.z+tz*c+w.nz*e,mat)
    end
    local h=w.width/2
    local sill,head=w.y-w.height/2,w.y+w.height/2
    -- The opening stays clear: HomeIsland hangs a transparent pane at d=0.
    box(-h,sill,-.0625,h,head,.4375,false)
    box(-h,sill,.0625,h,sill+step,.1875,P.HOME_WINDOW_REVEAL)
    box(-h,head-step,.0625,h,head,.1875,P.HOME_WINDOW_REVEAL)
end

-- Window frames live outside the parent wall. The glass/opening remains in the
-- coarse floor brush, so a fine detail volume never hides the recessed glazing.
local function drawWindowFrame(b,w,withMullions)
    local tx,tz = abs(w.nz),abs(w.nx)
    local function box(a,y0,d,c,y1,e,mat)
        b:Box(w.x+tx*a+w.nx*d,y0,w.z+tz*a+w.nz*d,
              w.x+tx*c+w.nx*e,y1,w.z+tz*c+w.nz*e,mat)
    end
    local h=w.width/2
    local sill,head=w.y-w.height/2,w.y+w.height/2
    local rail=tx==1 and woodX or woodZ
    local d0,d1=.375,.4375
    for _,sign in ipairs({-1,1}) do
        box(sign*h,sill,d0,sign*(h+detailStep),head,d1,woodY)
    end
    box(-h,sill,d0,h,sill+detailStep,d1,rail)
    box(-h,head-detailStep,d0,h,head,d1,rail)
    if w.flowers then
        box(-h-detailStep,sill-.375,d0,h+detailStep,sill-.3125,d1,rail)
        box(-h-.125,sill-.3125,d0,h+.125,sill-.1875,d1,oakX)
        for i=0,floor(w.width/.25)-1 do
            local a=-h+i*.25
            box(a,sill-.1875,d0,a+.125,sill-.0625,d1,i%3==1 and P.LEAF_A or P.LEAF_C)
            if i%3~=2 then
                box(a,sill-.0625,d0,a+detailStep,sill,d1,i%3==1 and P.FLOWER_W or P.FLOWER_Y)
            end
        end
    end
    if not withMullions then return end
    if w.width>=1.75 then
        for _,at in ipairs({-h*.5,h*.5}) do
            box(at-trimStep/2,sill,d0,at+trimStep/2,head,d1,woodY)
        end
    end
    box(-trimStep/2,sill,d0,trimStep/2,head,d1,woodY)
    local transom=sill+floor(w.height*.56/detailStep)*detailStep
    box(-h,transom-trimStep/2,d0,h,transom+trimStep/2,d1,rail)
end

-- Exposed timber on a gable face: raking rafters under the verge, a collar
-- tie at knee height and two posts that frame (never cross) the gable window.
local function gableTimber(b,z,front,opening)
    local z0,z1
    if front then z0,z1=z-.125,z-.0625 else z0,z1=z+.0625,z+.125 end
    local beam=.0625
    local half=GABLE_HALF-.625
    local function roofAt(u) return GABLE_EAVE+GABLE_RISE*(1-u/GABLE_HALF)-.25 end
    for i=0,floor(half/detailStep) do
        local u=i*detailStep
        local y=roofAt(u)
        for _,x in ipairs({WEST_CX-u,WEST_CX+u}) do b:Box(x-beam/2,y-beam,z0,x+beam/2,y,z1,woodX) end
    end
    for _,sign in ipairs({-1,1}) do
        local inner,outer=WEST_CX+sign*opening,WEST_CX+sign*half
        b:Box(math.min(inner,outer),KNEE-beam,z0,math.max(inner,outer),KNEE,z1,woodX)
        b:Box(inner-beam/2,F3+.125,z0,inner+beam/2,roofAt(opening),z1,woodY)
        -- Raking brace from the knee post foot up to the collar.
        local foot=WEST_CX+sign*(half-.25)
        local count=floor(abs(foot-inner)/detailStep)
        for i=0,count do
            local t=i/count
            local x=foot+(inner-foot)*t*.6
            local y=F3+.25+t*(KNEE-F3-.5)
            b:Box(x-beam/2,y-beam/2,z0,x+beam/2,y+beam/2,z1,woodY)
        end
    end
end

local function makeDetails(brush,finish,group,lo,hi,extra)
    local frame=brush(lo,hi,detailStep)
    for _,w in ipairs(Upper.Windows) do
        if w.group==group then drawWindowFrame(frame,w,false) end
    end
    if extra then extra(frame) end
    finish(group,frame,{masonry='homeWindows',visual=true,nodeName='HomeHouseDetail-'..group..'-frames'})
    -- Every front window has its own plane.
    for i,w in ipairs(Upper.Windows) do
        if w.group==group and w.nz==-1 then
            local half=w.width/2+.125
            local sill=w.y-w.height/2
            local front=brush({w.x-half,sill-.375,w.z-.4375},{w.x+half,sill+w.height,w.z-.375},trimStep)
            drawWindowFrame(front,w,true)
            finish(group,front,{masonry='homeWindows',visual=true,nodeName='HomeHouseDetail-'..group..'-mullions-'..i})
        end
    end
end

-- Six wall bays carry medieval knee brackets under the long second-storey eave.
-- Anchor, seat, diagonal knee, beam head and rafter tail occupy distinct depth
-- bands so the support relationship reads from front, low underside and side.
local function makeEaves(brush,finish,name)
    local oy=F3-6.75
    for i,z in ipairs({Z0-.75,Z1+.6875}) do
        local loZ,hiZ=z-.1875,z+.1875
        local front=i==1
        if front then loZ,hiZ=Z0-1,Z0+.25 end
        local eave=brush({X0-.5,F3-.75,loZ},{X1+.5,F3+.5,hiZ},detailStep)
        eave:Box(X0-.5,F3,z,X1+.5,F3+.0625,z+detailStep,woodX)
        if front then
            local beam=.125
            for x=X0,X1,3 do
                eave:Box(x-beam/2,6.125+oy,6.9375,x+beam/2,6.625+oy,7.125,woodY)
                eave:Box(x-.1875,6.4375+oy,6.875,x+.1875,6.5625+oy,7.125,oakZ)
                eave:Box(x-.125,6.625+oy,6.25,x+.125,6.8125+oy,7.0,woodX)
                eave:Box(x-.1875,6.5625+oy,6.125,x+.1875,6.75+oy,6.3125,oakX)
                local y0,z0=6.125+oy,6.9375
                local dy,dz=.625,-.625
                local len2=dy*dy+dz*dz
                eave:Shape(x-.0625,y0,6.25,x+.0625,y0+dy,z0,function(_,y,pz)
                    local t=((y-y0)*dy+(pz-z0)*dz)/len2
                    if t<0 or t>1 then return end
                    local py,zz=y0+t*dy,z0+t*dz
                    if (y-py)^2+(pz-zz)^2<=.0625*.0625 then return woodY end
                end)
                eave:Box(x-.0625,6.75+oy,6.0625,x+.0625,6.875+oy,6.6875,woodX)
                eave:Box(x-.125,6.6875+oy,6.0625,x+.125,6.8125+oy,6.25,oakX)
                eave:Box(x-.0625,6.8125+oy,6.21875,x+.0625,6.875+oy,6.28125,oakZ)
            end
        end
        finish(name,eave,{masonry='homeWindows',visual=true,nodeName='HomeHouseDetail-'..name..'-eaves-'..i})
    end
end

local function ring(b,y,height,x0,x1)
    for _,z in ipairs({Z0,Z1}) do b:Box(x0-.0625,y,z-.0625,x1+.0625,y+height,z+.0625,woodX) end
    for _,x in ipairs({x0,x1}) do b:Box(x-.0625,y,Z0+.0625,x+.0625,y+height,Z1-.0625,woodZ) end
end
local function secondFloor(b)
    b:Shape(X0,F2,Z0,X1,F3,Z1,upperWallMaterial)
    b:Carve(X0+.375,F2+.25,Z0+.375,X1-.375,F3,Z1-.375)
    b:Box(X0+.375,F2+.125,Z0+.375,X1-.375,F2+.25,Z1-.375,oakZ)
    ring(b,F2,.125,X0,X1); ring(b,F3-.25,.125,X0,X1)
    for _,z in ipairs({Z0,Z1}) do
        for x=X0,X1,3 do
            b:Box(x-.0625,F2+.125,z-.0625,x+.0625,F3-.25,z+.0625,woodY)
        end
    end
    for _,x in ipairs({X0,X1}) do
        for _,z in ipairs({CZ-2,CZ+2}) do b:Box(x-.0625,F2+.125,z-.0625,x+.0625,F3-.25,z+.0625,woodY) end
    end
    for _,w in ipairs(Upper.Windows) do if w.group=='second' then drawWindow(b,w) end end
    -- Cut through the rear wall and its outside timber ring, down to the floor.
    b:Carve(secondEntry.x0,secondEntry.bottom,Z1-.5,secondEntry.x1,secondEntry.top,Z1+.25)
    b:Box(secondEntry.x0-.125,secondEntry.top,Z1-.375,secondEntry.x1,secondEntry.top+.125,Z1+.0625,woodX)
end

-- u runs along the ridge, v across it. Each overlapping course has a dark
-- underside, offset end joints, raised roll at each tile edge, and a capped ridge.
local function tileRoof(b,acrossX,center,depth,u0,u1,eave,rise)
    local function box(u,y,v,uu,yy,vv,mat)
        if acrossX then b:Box(v,y,u,vv,yy,uu,mat) else b:Box(u,y,v,uu,yy,vv,mat) end
    end
    local rows=ceil(depth/.375)
    local ridgeMat=acrossX and woodZ or woodX
    for row=0,rows-1 do
        local v0=row*.375
        local v1=min(depth,v0+.375)
        local y=eave+floor((1-v1/depth)*rise/step+.5)*step
        for _,sign in ipairs({-1,1}) do
            -- A deep carrier overlaps the adjacent course and reaches under the tile
            -- roll. Every outside edge is consequently backed by solid roof material.
            local outer=center+sign*(v1+.1875)
            local inner=center+sign*max(0,v0-.25)
            box(u0,y-.125,outer,u1,y+.3125,inner,ridgeMat)
            local index=0
            local start=u0-(row%2)*.25
            while start<u1 do
                local lo,hi=max(u0,start),min(u1,start+.625)
                local mat=(index+row*3)%5==1 and P.HOME_CLAY_LIGHT or P.HOME_CLAY
                if hi>lo then
                    box(lo,y+.1875,outer,hi,y+.3125,inner,mat)
                    if hi-lo>=.25 then box(lo,y+.3125,outer,lo+step,y+.4375,inner,mat) end
                end
                index=index+1;start=start+.625
            end
        end
    end
    box(u0-.125,eave+rise,center-.125,u1+.125,eave+rise+.125,center+.125,P.HOME_CLAY)
    for i=0,ceil((u1-u0)/.625)-1 do
        local lo=u0+i*.625;box(lo,eave+rise+.125,center-.0625,min(lo+.5,u1),eave+rise+.1875,center+.0625,P.HOME_CLAY_LIGHT)
    end
end

Upper.TileRoof=tileRoof

local function stack(b,x,z,base,cap)
    b:Box(x-.5,base,z-.5,x+.5,cap,z+.5,P.HOME_ASHLAR)
    b:Box(x-.625,base,z-.625,x+.625,base+.25,z+.625,P.HOME_PLINTH)
    for y=base+.75,cap-.375,.75 do b:Box(x-.5,y,z-.5,x+.5,y+.125,z+.5,P.STONE_C) end
    b:Box(x-.625,cap-.375,z-.625,x+.625,cap-.25,z+.625,P.HOME_COPING)
    b:Box(x-.75,cap-.125,z-.75,x+.75,cap+.125,z+.75,P.HOME_COPING)
    b:Carve(x-.25,cap-.625,z-.25,x+.25,cap+.125,z+.25)
end

-- Stage 2 only: one long roof over the full second storey, closed by two side gables.
local function longRoof(b)
    local depth,rise=(Z1-Z0)/2+.625,2.375
    local eave=F3+.125
    for _,x in ipairs({X0,X1-.375}) do
        b:Shape(x,F3,Z0,x+.375,eave+rise,Z1,function(_,y,z)
            local top=eave+.125+rise*(1-abs(z-CZ)/depth)
            if y<top then
                if top-y<.25 then return woodZ end
                if abs(z-CZ)<.125 then return woodY end
                return upperWallMaterial(x,y,z)
            end
        end)
    end
    for _,z in ipairs({Z0,Z1-.375}) do b:Box(X0,F3,z,X1,F3+.5,z+.375,woodX) end
    for x=X0+.25,X1-.25,.75 do
        for _,z in ipairs({Z0-.5,Z1}) do b:Box(x,F3,z,x+.125,F3+.25,z+.5,woodZ) end
    end
    tileRoof(b,false,CZ,depth,X0-.5,X1+.5,eave,rise)
end

-- The west wing's attic storey: knee walls, a steep front-facing gable roof,
-- a chimney through the rear slope and the glazed door onto the terrace.
local function westAttic(b)
    local x0,x1=X0,SPLIT
    b:Box(x0+.375,F3+.125,Z0+.375,x1-.375,F3+.25,Z1-.375,oakZ)
    local function gableTop(x) return GABLE_EAVE+GABLE_RISE*(1-abs(x-WEST_CX)/GABLE_HALF) end
    -- Knee walls run up into the roof line so no gap opens under the tiles.
    for _,x in ipairs({x0,x1-.375}) do
        b:Shape(x,F3,Z0,x+.375,KNEE+.5,Z1,function(px,y,z)
            if y<gableTop(px)-.125 then return upperWallMaterial(px,y,z) end
        end)
    end
    for _,z in ipairs({Z0,Z1-.375}) do
        b:Shape(x0,F3,z,x1,GABLE_EAVE+GABLE_RISE,z+.375,function(x,y)
            if y<gableTop(x)-.125 then return upperWallMaterial(x,y,z) end
        end)
        b:Box(x0,F3,z,x1,F3+.25,z+.375,woodX)
        b:Box(x0,KNEE-.125,z,x1,KNEE,z+.375,woodX)
    end
    for _,x in ipairs({x0,x1}) do
        b:Box(x-.0625,F3,Z0+.0625,x+.0625,F3+.125,Z1-.0625,woodZ)
        -- The east wall's middle post becomes the terrace door frame instead.
        for _,z in ipairs(x==x1 and {Z0+.0625,Z1-.0625} or {Z0+.0625,CZ,Z1-.0625}) do
            b:Box(x-.0625,F3,z-.0625,x+.0625,KNEE,z+.0625,woodY)
        end
    end
    for _,w in ipairs(Upper.Windows) do if w.group=='third' then drawWindow(b,w) end end
    -- Terrace door: the attic floor and terrace paving both finish at F3+.25, so the
    -- threshold is flush; the frame stands proud of the wall on the terrace side.
    local d=sideDoor
    b:Carve(x1-.375,d.bottom,d.z0,x1,d.top,d.z1)
    for _,z in ipairs({d.z0-.125,d.z1}) do b:Box(x1-.375,F3,z,x1+.0625,d.top+.125,z+.125,woodY) end
    b:Box(x1-.375,d.top,d.z0-.125,x1+.0625,d.top+.125,d.z1+.125,woodX)
    -- Rear gable entry: the upper landing arrives directly at this tall door.
    b:Carve(terraceDoor.x0,terraceDoor.bottom,Z1-.375,terraceDoor.x1,terraceDoor.top,Z1)
    b:Box(terraceDoor.x0-.125,terraceDoor.bottom,Z1-.375,terraceDoor.x0,terraceDoor.top+.125,Z1+.0625,woodY)
    b:Box(terraceDoor.x1,terraceDoor.bottom,Z1-.375,terraceDoor.x1+.125,terraceDoor.top+.125,Z1+.0625,woodY)
    b:Box(terraceDoor.x0-.125,terraceDoor.top,Z1-.375,terraceDoor.x1+.125,terraceDoor.top+.125,Z1+.0625,woodZ)
    -- Keep the rear entrance open; no solid or glazed leaf crosses the doorway.
    tileRoof(b,true,WEST_CX,GABLE_HALF,Z0-.75,Z1+.75,GABLE_EAVE,GABLE_RISE)
    stack(b,X0+1.75,Z1-1.75,F3,gableTop(X0+1.75)+1.75)
end

-- Timber balcony under the big gable window, on two raking brackets.
local function westBalcony(b)
    local w0,w1,floorY=WEST_CX-1.75,WEST_CX+1.75,F3+.5
    b:Box(w0,floorY-.125,Z0-.875,w1,floorY,Z0,oakX)
    b:Box(w0,floorY-.25,Z0-.9375,w1,floorY-.125,Z0-.8125,woodX)
    for _,x in ipairs({w0+.25,w1-.25}) do
        for i=0,9 do
            local t=i/9
            b:Box(x-.0625,floorY-.875+t*.6875,Z0-.0625-t*.75,x+.0625,floorY-.8125+t*.6875,Z0-t*.75,woodY)
        end
    end
    local railY=floorY+.875
    for x=w0,w1-.01,.25 do b:Box(x,floorY,Z0-.875,x+.0625,railY,Z0-.8125,woodY) end
    for _,x in ipairs({w0,w1-.0625}) do
        for z=Z0-.875,Z0-.1,.25 do b:Box(x,floorY,z,x+.0625,railY,z+.0625,woodY) end
    end
    b:Box(w0-.0625,railY,Z0-.9375,w1+.0625,railY+.0625,Z0-.75,woodX)
    for _,x in ipairs({w0-.0625,w1-.125}) do b:Box(x,railY,Z0-.9375,x+.1875,railY+.0625,Z0,woodZ) end
    -- Flower troughs on the rail.
    for i=0,13 do
        local x=w0+.125+i*.25
        b:Box(x-.0625,railY+.0625,Z0-.9375,x+.125,railY+.1875,Z0-.8125,i%3==1 and P.LEAF_A or P.LEAF_C)
        if i%3~=2 then b:Box(x,railY+.1875,Z0-.9375,x+.0625,railY+.25,Z0-.875,i%2==0 and P.FLOWER_W or P.FLOWER_Y) end
    end
end

-- East terrace on the second storey: stone deck, pots and a planter box.
-- Foliage is not voxels here: Upper.Planters lists the shrubs HomeIsland grows with HomeTrees.
local function terrace(b)
    local x0,x1=SPLIT,X1
    b:Box(x0,F3,Z0-.25,x1+.25,F3+.125,Z1+.25,P.HOME_COPING)
    b:Box(x0,F3+.125,Z0,x1,F3+.25,Z1,P.HOME_PAVING)
    -- Potted bay trees and a planter keep clear of the path from the stair to the door.
    for i,c in ipairs({{x0+.875,Z0+.875},{x1-.875,Z1-.875}}) do
        local x,z=c[1],c[2]
        b:Box(x-.3125,F3+.25,z-.3125,x+.3125,F3+.75,z+.3125,P.HOME_PLINTH)
        b:Box(x-.1875,F3+.625,z-.1875,x+.1875,F3+.75,z+.1875,P.DIRT_B)
        b:Box(x-.0625,F3+.75,z-.0625,x+.0625,F3+1.25,z+.0625,P.BARK)
        Upper.Planters[#Upper.Planters+1]={kind='ball',x=x,y=F3+1.05,z=z,r=.42,seed=411+i*29}
    end
    b:Box(x1-.75,F3+.25,CZ-1.0,x1-.25,F3+.625,CZ+1.0,oakX)
    b:Box(x1-.6875,F3+.5,CZ-.9375,x1-.3125,F3+.625,CZ+.9375,P.DIRT_B)
    Upper.Planters[#Upper.Planters+1]={kind='hedge',x=x1-.5,y=F3+.6,z=CZ,r=.27,length=1.7,seed=503}
end

-- Stone balustrade on a 1/16 m grid (side view of one bay, heights above the deck):
--   1.31  _#_        finial        pedestal: 9-cell base, 7-cell shaft with a
--   1.25 #####  ===========  cap   sunk panel on each face, stepped cap
--   1.00 |###|  -=========-  bed
--        |# #|   # # # # #         baluster rows (cells wide), foot to head:
--        |# #|   # # # # #         3 1 3 3 3 1 1 1 1 3 1 3  = vase, shaft, collar
--   0.12 #####  -=========-  foot
-- Everything is centred half a cell off the old rail line so odd widths stay symmetric.
local function terraceRails(b)
    local u=detailStep
    local base,top=F3+.25,F3+1.25
    local c=u/2
    local profile={3,1,3,3,3,1,1,1,1,3,1,3}
    local function rail(a0,a1,fixed,alongX,ends)
        local function box(u0,y0,u1,y1,d0,d1,mat)
            if alongX then b:Box(u0,y0,fixed+d0,u1,y1,fixed+d1,mat) else b:Box(fixed+d0,y0,u0,fixed+d1,y1,u1,mat) end
        end
        box(a0,base,a1,base+u,c-.21875,c+.21875,P.HOME_PLINTH)
        box(a0,base+u,a1,base+.125,c-.15625,c+.15625,P.HOME_PLINTH)
        for s=a0+.25,a1-.25,.375 do
            for row,w in ipairs(profile) do
                local y=base+.125+(row-1)*u
                local half=w==3 and .09375 or .03125
                box(s+.09375-half,y,s+.09375+half,y+u,c-half,c+half,P.HOME_COPING)
            end
        end
        box(a0,top-.125,a1,top-u,c-.15625,c+.15625,P.HOME_COPING)
        box(a0,top-u,a1,top,c-.21875,c+.21875,P.HOME_COPING)
        local n=math.max(1,floor((a1-a0)/2+.5))
        for i=(ends and 0 or 1),(ends and n or n-1) do
            local m=floor((a0+(a1-a0)*i/n)/u)*u+c
            local function sq(half,y0,y1,mat) box(m-half,y0,m+half,y1,c-half,c+half,mat) end
            sq(.28125,base,base+.125,P.HOME_PLINTH)
            sq(.21875,base+.125,top+u,P.HOME_PLINTH)
            box(m-.09375,base+.25,m+.09375,top-.125,c-.21875,c-.15625,false)
            box(m-.09375,base+.25,m+.09375,top-.125,c+.15625,c+.21875,false)
            box(m-.21875,base+.25,m-.15625,top-.125,c-.09375,c+.09375,false)
            box(m+.15625,base+.25,m+.21875,top-.125,c-.09375,c+.09375,false)
            sq(.28125,top+u,top+.1875,P.HOME_COPING)
            sq(.21875,top+.1875,top+.25,P.HOME_COPING)
            sq(.09375,top+.25,top+.3125,P.HOME_COPING)
        end
    end
    rail(SPLIT+.25,X1-.0625,Z0+.0625,true,true)
    -- The rear rail stops short of the attic wall: the outer stair lands there.
    rail(STAIR_GAP,X1-.0625,Z1-.0625,true,true)
    -- The east rail dies into the two corner pedestals of the rails above.
    rail(Z0+.0625,Z1-.0625,X1-.0625,false,false)
end

-- Hoist on the east gable, hanging just under the terrace deck.
local HOIST_Y=F3-7.75
local function eastHoist(b)
    local oy=HOIST_Y
    local cx,cy,z=1,6.375+oy,7.75
    for _,at in ipairs({8,9}) do
        b:Box(-1.25,7.5+oy,at,1.5,7.75+oy,at+.25,woodX)
        for i=0,12 do
            local x=-1+i*.125;local y=6.875+oy+i*.0625
            b:Box(x,y,at,x+.25,y+.25,at+.25,woodX)
        end
    end
    b:Box(.875,cy,8,1.125,7.625+oy,8.25,woodY)
    b:Box(cx-.125,cy-.125,z-.25,cx+.125,cy+.125,8.5,oakZ)
    b:Shape(cx-1,cy-1,z,cx+1,cy+1,z+.25,function(x,y)
        local dx,dy=x-cx,y-cy
        local r=math.sqrt(dx*dx+dy*dy)
        if r>1 then return end
        if r>.75 then return r>.91 and woodX or oakX end
        if r<.25 then return woodZ end
        if abs(dx)<.07 then return woodY end
        if abs(dy)<.07 or abs(abs(dx)-abs(dy))<=step then return oakX end
    end)
end

-- Outer stair hung on the house: one flight up the east wall, a stone pier landing
-- at the rear corner, a second flight west along the back wall to a pier landing
-- that bridges onto the terrace. Treads are slabs on wall brackets, open beneath,
-- so the hall windows behind stay clear. Risers 0.375 m fit the 0.55 m step height.
local function outerStair(b)
    local lane0,lane1=X1+.5,X1+1.875            -- flight A, along the east wall
    local back0,back1=Z1+.5,Z1+1.875            -- flight B, along the back wall
    local nA,nB=15,11
    local startZ=Z0+.5
    local landA=nA*RISE
    local endX=lane0-nB*TREAD
    local landB=landA+nB*RISE
    local stone,slab=P.HOME_ASHLAR,P.HOME_COPING
    -- Solid, flush risers share their edges. Filling to the ground prevents
    -- the controller from catching on the old floating tread lips.
    for i=1,nA do
        local z0=startZ+(i-1)*TREAD
        local z1=z0+TREAD
        local y=i*RISE
        b:Box(lane0,0,z0,lane1,y,z1,stone)
        b:Box(lane0,y-.125,z0,lane1,y,z1,slab)
    end
    for i=1,nB do
        local x1=lane0-(i-1)*TREAD
        local x0=x1-TREAD
        local y=landA+i*RISE
        b:Box(x0,0,back0,x1,y,back1,stone)
        b:Box(x0,y-.125,back0,x1,y,back1,slab)
    end
    b:Box(lane0,0,Z1,lane1,landA,back1,stone)
    b:Box(lane0-.125,landA-.125,Z1-.125,lane1+.125,landA,back1+.125,slab)
    -- Filled 0.125 m risers avoid catching the capsule under a floating slab
    -- and ease the return climb where adjacent rear-flight treads overlap it.
    for i=1,6 do
        local z=Z1-1.0+(i-1)*.25
        b:Box(secondEntry.x0,secondEntry.bottom,z,secondEntry.x1,secondEntry.bottom+i*.125,z+.25,slab)
    end
    -- Cover the rear attic doorway across its full width. Fill the wall/stair
    -- gap beneath the deck too, then meet the attic floor with two small risers.
    local landingX0=min(endX-1.625,terraceDoor.x0-.25)
    b:Box(landingX0,0,Z1,endX,landB,back1,stone)
    b:Box(landingX0,landB-.125,Z1,endX+.125,landB,back1+.125,slab)
    b:Box(terraceDoor.x0,landB,Z1,terraceDoor.x1,landB+.125,Z1+.5,slab)
    b:Box(terraceDoor.x0,landB+.125,Z1,terraceDoor.x1,terraceDoor.bottom,Z1+.25,slab)

    -- Continuous sloped rails follow each flight; short vertical balusters keep
    -- the handrail joined to the stair instead of producing broken stair-step caps.
    local function dist(px,py,ax,ay,bx,by)
        local dx,dy=bx-ax,by-ay
        local q=((px-ax)*dx+(py-ay)*dy)/(dx*dx+dy*dy)
        q=max(0,min(1,q))
        local rx,ry=px-(ax+q*dx),py-(ay+q*dy)
        return sqrt(rx*rx+ry*ry)
    end
    local rail=.10
    b:Shape(lane1+.0,.55,startZ-.1,lane1+.2,landA+1.35,Z1+.1,function(_,y,z)
        if dist(z,y,startZ-.05,.95,Z1+.05,landA+1.0)<=rail then return woodX end
    end)
    b:Shape(endX-1.65,.55,back1-.1,lane0+.1,landB+1.35,back1+.1,function(x,y)
        if dist(x,y,endX-.05,landB+1.0,lane0+.05,landA+1.0)<=rail then return woodX end
    end)
    -- Landings are guarded on every open edge: a posted rail at the same height as
    -- the flight rails, so the corner turn and the top landing are fully enclosed.
    local function guard(ax,az,bx,bz,y)
        -- Two full 0.125 m cells tall: a thinner bar falls between voxel centres and vanishes.
        b:Box(min(ax,bx)-.1,y+.875,min(az,bz)-.1,max(ax,bx)+.1,y+1.125,max(az,bz)+.1,woodX)
        local n=max(1,ceil(max(abs(bx-ax),abs(bz-az))/.5))
        for i=0,n do
            local x,z=ax+(bx-ax)*i/n,az+(bz-az)*i/n
            b:Box(x-.0625,y,z-.0625,x+.0625,y+.875,z+.0625,woodY)
        end
    end
    guard(lane1+.1,Z1+.0625,lane1+.1,back1,landA)
    guard(lane0,back1,lane1+.1,back1,landA)
    guard(landingX0+.125,back1,endX,back1,landB)
    guard(landingX0+.125,Z1+.0625,landingX0+.125,back1,landB)
    for i=0,nA,2 do
        local z=startZ+i*TREAD
        b:Box(lane1-.0625,i*RISE+.35,z-.0625,lane1+.0625,i*RISE+1.0,z+.0625,woodY)
    end
    for i=0,nB,2 do
        local x=lane0-i*TREAD
        b:Box(x-.0625,landA+i*RISE+.35,back1-.0625,x+.0625,landA+i*RISE+1.0,back1+.0625,woodY)
    end
end
function Upper.Build(brush,finish)
    local second=brush({X0-.25,F2,Z0-1},{X1+.25,F3,Z1+.5},step)
    secondFloor(second)
    finish('second',second,{masonry='homeWindows',windowLamps=windowLamps.second})
    makeDetails(brush,finish,'second',{X0-.5,F2+.25,Z0-.2},{X1+.5,F3-.25,Z1+.45})

    local roof=brush({X0-.75,F3,Z0-.875},{X1+.75,F3+3.25,Z1+.875},step)
    longRoof(roof)
    stack(roof,-7.5,CZ+1,F3+.5,F3+3.0)
    finish('secondRoof',roof,{masonry='homeWindows'})
    makeEaves(brush,finish,'secondRoof')

    local attic=brush({X0-.75,F3,Z0-.875},{SPLIT+.75,GABLE_EAVE+GABLE_RISE+.5,Z1+.875},step)
    westAttic(attic)
    finish('third',attic,{masonry='homeWindows',windowLamps=windowLamps.third})
    local deck=brush({SPLIT,F3,Z0-.5},{X1+.5,F3+2.25,Z1+.5},step)
    Upper.Planters={}
    terrace(deck)
    finish('terrace',deck,{masonry='homeWindows'})
    local rails=brush({SPLIT,F3+.125,Z0-.5},{X1+.5,F3+1.75,Z1+.5},detailStep)
    terraceRails(rails)
    finish('terrace',rails,{masonry='homeWindows'})
    local hoist=brush({-1.5,5.25+HOIST_Y,7.5},{2.25,F3,9.5},step)
    eastHoist(hoist)
    finish('terrace',hoist,{masonry='homeWindows'})
    local stair=brush({min(SPLIT-1.5,terraceDoor.x0-.25),0,Z0-.5},{X1+2.0,F3+1.25,Z1+2.0},step)
    outerStair(stair)
    finish('terrace',stair,{masonry='homeWindows'})
    makeDetails(brush,finish,'third',{X0-.5,F3-.5,Z0-1.0},{SPLIT+.5,GABLE_EAVE+GABLE_RISE-.5,Z1+.45},function(frame)
        gableTimber(frame,Z0,true,1.5)
        gableTimber(frame,Z1,false,1.125)
        westBalcony(frame)
    end)
end
return Upper
