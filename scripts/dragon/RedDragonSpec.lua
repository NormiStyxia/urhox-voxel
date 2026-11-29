-- 斯缇希娅真身与蓝龙共用骨骼层级，拥有独立的静止体型。20–39 为独立世界调色板槽位。
local Base = require("dragon.DragonSpec")
local Sculpt = require("dragon.DragonSculpt")
local Red = setmetatable({ id = "red_dragon", name = "伙伴 · 巨龙" }, { __index = Base })

-- Bone-local changes propagate through children, sockets and hit zones before voxelization.
Red.shape = {
    id=Red.id, name=Red.name, size=1, rideable=true, tags={}, wing={scale=1.07},
    voxel={
        body=.08, chest=.06, head=.035, jaw=.045, wing=.095, neck1=.060, neck2=.055, neck3=.055, neck4=.055,
        armU_R=.045, armU_L=.045, armL_R=.058, armL_L=.058,
        legU_R=.058, legU_L=.058, legL_R=.058, legL_L=.058, legM_R=.058, legM_L=.058,
        hand_R=.0475, hand_L=.0475, foot_R=.0475, foot_L=.0475,
        tail8=.04, tail2=.055, tail4=.055, tail6=.055,
    },
    bones={
        pelvis={len=1.16,thick=.99}, waist={len=1.17,thick=.93},
        chest={len=1.15,thick=1.13,rot={-6,0,0}},
        neck1={len=1.26,thick=1.03,rot={-23,0,0}}, neck2={len=1.28,thick=.95,rot={16,0,0}},
        neck3={len=1.30,thick=.95,rot={31,0,0}}, neck4={len=1.20,thick=.94,rot={12,0,0}},
        head={len=1.08,thick=1,rot={-22,0,0}},
        legU={len=1.18}, legL={len=1.13}, legM={len=1.14},
        armU={len=1.20}, armL={len=1.19},
        tail={len=1.30,thick=.92,rot={3,0,0}}, tail1={len=1.20,thick=.99,rot={6,0,0}},
        tail7={len=1.30,thick=.91,rot={12,0,0}}, tail8={rot={8,0,0}},
    },
    -- Positive camber at the shoulder, falling away past the wrist and finger joints.
    wingRest={wristDrop=32, tipDrop=17},
    forwardThroat=true,
}
Red.WING = setmetatable({
    elbow={1.28,0,.33}, wrist={2.77,0,.60}, scallop=.22,
    bones={
        humerus={r0=.24,arch=.075,offs={0,.06,.10,.06,0},rads={1,.93,.83,.80,.85}},
        forearm={r0=.21,arch=.075,offs={0,.07,.12,.08,0},rads={1.07,.91,.80,.88,1.08}},
    },
}, {__index=Base.WING})

-- Seat the rider on the flatter rear of the chest. This offset is expressed
-- in the base chest frame; the variant builder applies its rest deformation.
Red.SOCKETS={}
for i,socket in ipairs(Base.SOCKETS) do
    if socket.name=="saddle" then
        Red.SOCKETS[i]={name="saddle",bone="chest",offset={0,.47,-.54}}
    else
        Red.SOCKETS[i]=socket
    end
end

-- Keep the base anatomy's scale/plate roles, but write only our own palette entries.
local swatches = {
    BLUE_L={20,0x8C1628}, BLUE_L2={21,0x7A1224}, BLUE_M={22,0x651429}, BLUE_P={23,0xA72639},
    BLUE_D={24,0x211E24}, BLUE_X={25,0x141216}, WHITE={26,0xFFFFFF}, WHITE_S={27,0xCDBFAF},
    CLAW={28,0xDFB03E}, VERMILION={29,0xDD3937}, PUPIL={30,0x100F13}, MOUTH={31,0x4A1823},
    MEM={32,0x851528}, MEM2={33,0xA12637}, ANTHER={34,0xAD813B}, IVORY={35,0xFFF2DB},
    JADE={36,0xF7F2E8}, GOLD={37,0xC89B3C}, RIBBON={38,0xBB283D}, FOLD={39,0x631022},
}
local P, remap = {}, {}
Red.PAL, Red.PALETTE = P, {}
for role, swatch in pairs(swatches) do
    local slot,rgb = swatch[1],swatch[2]
    P[role] = slot
    if Base.PAL[role] then remap[Base.PAL[role]] = slot end
    Red.PALETTE[slot] = {((rgb >> 16) & 255)/255, ((rgb >> 8) & 255)/255, (rgb & 255)/255}
end
P.EYE=P.PUPIL
remap[Base.PAL.EYE]=P.PUPIL
-- The base white body plates keep their ivory tint; the sclera and teeth use neutral white.
remap[Base.PAL.WHITE] = P.IVORY
P.MEM_EDGE=P.WHITE_S
remap[Base.PAL.MEM_EDGE]=P.MEM_EDGE
P.WING_RIM = P.GOLD
Red.EMISSIVE = {
    [P.IVORY] = {1,.88,.72,.065},
    [P.MEM] = {.46,.065,.145,.035}, [P.MEM2] = {.59,.11,.19,.045},
}
Red.seamColor = P.FOLD

local function BodyColor(p)
    if p.tag == "eye" or p.tag == "tooth" then return P.WHITE end
    if p.tag == "nostril" then return P.BLUE_X end
    if p.tag == "digit" then return P.BLUE_D end
    if p.tag == "spike" or p.tag == "crest" then return P.BLUE_X end
    if p.joint then return P.FOLD end
    local color = p.color
    if type(color) == "function" then
        return function(x,y,z,prim)
            local slot=color(x,y,z,prim)
            if slot==Base.PAL.BLUE_D then return P.FOLD end
            return remap[slot]
        end
    end
    return remap[color]
end

-- Outline in metres (distance aft of the tail stalk, distance outboard).
-- The notch between the fore lobe and the longer streamer stays open when voxelized.
local outline = {
    {.10,.22}, {.32,.43}, {.58,.61}, {.82,.70}, {.68,.47},
    {.87,.45}, {1.10,.48}, {1.36,.51}, {1.15,.36}, {.94,.26},
    {.86,.17}, {.66,.10}, {.34,.04}, {.12,.012},
}
local ROOT_Z = -4.93
local CANT = math.rad(25)
local function TailColor(x,_,z)
    local back = math.max(.01,ROOT_Z-z)
    local span = math.abs(x)/math.cos(CANT)
    local ray = span/back
    local margin = math.min(1,back/.24)*math.min(1,math.max(0,(1.28-back)/.30))
    local upper=math.abs(ray-(.84+.09*back))-.105*margin
    local lower=math.abs(ray-(.32+.06*back))-.065*margin
    local stripe=math.min(upper,lower)
    if stripe<0 then return P.IVORY end
    if stripe<.075 or back>1.22 then return P.BLUE_X end
    return ray > .58 and P.MEM2 or P.MEM
end

-- Triangulate each thin, canted blade using the same finite-thickness fin primitives
-- as the dorsal spines. Both sides stay attached to tail8 throughout its existing animation.
local function AddTailFins(prims,sign)
    local function axis(back,span)
        return {sign*span*math.cos(CANT),span*math.sin(CANT),-back}
    end
    for i=1,#outline-1 do
        local a,b = outline[i],outline[i+1]
        local len = math.sqrt(a[1]^2+a[2]^2)
        local along = (a[1]*b[1]+a[2]*b[2])/len
        local height = (a[2]*b[1]-a[1]*b[2])/len
        local edge = axis(a[1],a[2])
        prims[#prims+1] = {
            type="fin", bone="tail8", tag="tailFin", color=TailColor,
            base={edge[1]/2,.5+edge[2]/2,ROOT_Z+edge[3]/2},
            u=edge, v=axis(a[2],-a[1]), len=len, h=height,
            sweep=along-len, thick=.085, tightBounds=true,
        }
    end
end

-- Replace three alternating dorsal spines with tied ribbons. Their outer hems
-- rise above the knot; the two loose ends drape along opposite sides of the tail.
local bowScale = {tail2=1,tail4=.91,tail6=.82}
local function AddBow(prims,spike,scale)
    local y,z=spike.base[2]+.15*scale,spike.base[3]
    local slope=spike.u[2]/spike.u[3]
    local function add(p)
        p.bone,p.tag=spike.bone,"bow"
        prims[#prims+1]=p
    end
    add({type="ellipsoid",c={0,y-.055*scale,z},r={.083*scale,.145*scale,.077*scale},
        color=function(_,py) return py>y+.035*scale and P.RIBBON or P.BLUE_X end})
    for _,side in ipairs({-1,1}) do
        local dx,dz=.55*side,.835*side
        local rise=(.085+dz*.30*slope)*scale
        add({type="fin",base={dx*.30*scale,y+rise,z+dz*.30*scale},
            u={0,1,0},v={-dx,0,-dz},len=.25*scale,h=.30*scale,sweep=-.125*scale-rise,thick=.12*scale,
            color=function(_,py,pz)
                if math.abs(py-y-slope*(pz-z)-.22*math.abs(pz-z))<.035*scale then return P.FOLD end
                return P.RIBBON
            end})
        add({type="fin",base={side*.17*scale,y-.10*scale,z-.12*scale},u={0,0,1},v={-side,.75,0},
            len=.13*scale,h=.20*scale,sweep=.06*scale,thick=.095*scale,color=P.RIBBON})
    end
end

-- An overlapping plate is a strip of transverse ribs in skull/body space.
-- Each triangle keeps its edge coordinates for the enamel and the narrow welt.
local function PlateTriangle(prims,bone,tag,a,b,c,side,thick,finish)
    local ux,uy,uz=b[1]-a[1],b[2]-a[2],b[3]-a[3]
    local len=math.sqrt(ux*ux+uy*uy+uz*uz)
    if len<.001 then return end
    ux,uy,uz=ux/len,uy/len,uz/len
    local vx,vy,vz=c[1]-a[1],c[2]-a[2],c[3]-a[3]
    local along=ux*vx+uy*vy+uz*vz
    vx,vy,vz=vx-ux*along,vy-uy*along,vz-uz*along
    local height=math.sqrt(vx*vx+vy*vy+vz*vz)
    if height<.001 then return end
    vx,vy,vz=vx/height,vy/height,vz/height
    prims[#prims+1]={type="fin",tag=tag,bone=bone,
        base={side*(a[1]+b[1])/2,(a[2]+b[2])/2,(a[3]+b[3])/2},
        u={side*ux,uy,uz},v={side*vx,vy,vz},len=len,h=height,sweep=along-len,
        tightBounds=true,thick=thick,prio=.11,
        color=function(x,y,z)
            local dx,dy,dz=x*side-a[1],y-a[2],z-a[3]
            local wc=(dx*vx+dy*vy+dz*vz)/height
            local wb=(dx*ux+dy*uy+dz*uz-wc*along)/len
            return finish(a[4]+wb*(b[4]-a[4])+wc*(c[4]-a[4]),
                a[5]+wb*(b[5]-a[5])+wc*(c[5]-a[5]),x*side,y,z)
        end}
end

local function AddStrip(prims,bone,tag,side,ribs,thick,finish)
    for i,rib in ipairs(ribs) do
        for j,pt in ipairs(rib) do pt[4],pt[5]=(i-1)/(#ribs-1),j-1 end
        if i>1 then
            local prev=ribs[i-1]
            PlateTriangle(prims,bone,tag,prev[1],prev[2],rib[1],side,thick,finish)
            PlateTriangle(prims,bone,tag,prev[2],rib[2],rib[1],side,thick,finish)
        end
    end
end

-- The coat's lycoris emblem: recurved petals, long radiating stamens and a fine stem.
-- The smaller repeat is drawn for the coarser grid of the wing spar.
local lily={
    "............g....",
    "...g.......r...r.",
    "....r...r..r..r..",
    ".rr..r.r..r..r..g",
    "r..r.r.r.r..r..r.",
    "...rr.rrrr.rr.r..",
    "g...rrrRrrr..r...",
    ".r..rRr.RR.rr..rr",
    "..rr..RRRr..rrr..",
    "....rr..Rr...rr..",
    "..rr..r.r.r....r.",
    ".r....r..r.......",
    "......r..........",
    ".....r...........",
}
local sparLily={"..g..r..g", "r.r..r.r.", ".r.rr.r.r", "..rrRrrr.", "rrrRRR.rr", "...r.r...", "..r......"}
local silk={r=P.RIBBON,R=P.VERMILION,g=P.ANTHER}
local function Embroidery(pattern,u,v)
    if u<0 or u>=1 or v<0 or v>=1 then return nil end
    local row=pattern[#pattern-math.floor(v*#pattern)]
    local column=1+math.floor(u*#row)
    return silk[row:sub(column,column)]
end

-- Discrete lacquer shades run from the scale-facing fold to the free black face.
local function Lacquer(v)
    if v>.88 then return P.BLUE_L2 end
    if v>.74 then return P.FOLD end
    if v>.57 then return P.MOUTH end
    if v>.39 then return P.BLUE_D end
    return P.BLUE_X
end

local function ChestSilk(t,v)
    if v<.19 or (t>.45 and v>.78) then return P.RIBBON end
    return P.VERMILION
end
local function AddChestBow(prims)
    local cy,cz=2.48,1.25
    for _,side in ipairs({-1,1}) do
        -- The strip returns to the knot at a different depth, leaving an open loop.
        local loop={{.045,.005,.04},{.21,.105,.095},{.40,.22,.035},{.51,.235,-.035},
            {.54,.085,-.055},{.51,-.075,-.035},{.39,-.12,.005},{.20,-.07,.04},{.045,0,0}}
        local ribs={}
        for i,r in ipairs(loop) do
            local a,b=loop[math.max(1,i-1)],loop[math.min(#loop,i+1)]
            local dx,dy=b[1]-a[1],b[2]-a[2]
            local w=.055/math.sqrt(dx*dx+dy*dy)
            ribs[i]={{r[1]-dy*w,cy+r[2]+dx*w,cz+r[3]+.025},
                {r[1]+dy*w,cy+r[2]-dx*w,cz+r[3]-.025}}
        end
        AddStrip(prims,"chest","chestBowLoop",side,ribs,.09,ChestSilk)
        local ends={}
        for i,r in ipairs({{.03,2.45,1.28,.042},{.07,2.25,1.31,.065},{.11,2.0,1.37,.069},
                {.13,1.73,1.40,.063},{.17,1.48,1.36,.062},{.21,1.24,1.31,.061},{.25,1.04,1.33,.057}}) do
            local t=(i-1)/6
            local x=r[1]+(side==1 and .065*t*t or 0)
            local y=r[2]+(side==1 and .11*t*t or 0)
            ends[i]={{x-r[4],y,r[3]+.035},{x+r[4],y+.065*t,r[3]-.025}}
        end
        AddStrip(prims,"chest","chestStreamer",side,ends,.10,ChestSilk)
    end
    prims[#prims+1]={type="box",bone="chest",tag="chestKnot",c={0,cy,cz+.06},
        h={.098,.095,.09},rot={0,0,9},round=.026,prio=.25,
        color=function(x,y) return math.abs(x+.35*(y-cy))<.045 and P.VERMILION or P.RIBBON end}
end

local function ArmorFinish(t,v)
    if v<.12 and t>.10 and t<.89 then return P.GOLD end
    return Lacquer(v)
end

-- Wrap from the anterior face over the outside of the joint. Each descending
-- lame has its own swept point and slides with the upper arm or thigh.
local function AddLamellae(prims,bone,tag,side,x,y,z,width,depth,layers)
    for n=0,layers-1 do
        local ribs={}
        local h=y-n*.155
        for _,r in ipairs({{-.60,1,-.12,.115},{.20,.91,-.05,.16},
                {.88,.38,.05,.17},{1,-.27,.14,.135},{.80,-.95,.26,.075},{.57,-1.36,.38,.005}}) do
            local px=x+width*r[1]-.025*n
            local pz=z+depth*r[2]-.05*n
            ribs[#ribs+1]={{px,h+r[3]-r[4],pz},{px-.035,h+r[3]+r[4],pz}}
        end
        AddStrip(prims,bone,tag,side,ribs,.145,ArmorFinish)
    end
end

-- The lower rail rounds the pectoral, dips at the front leg, then turns sharply
-- up toward the wing root. The upper rail sweeps back over the shoulder blade.
local shoulderRails={
    {{.56,2.04,1.25},{.55,2.06,1.24}},
    {{.60,1.91,1.36},{.63,2.14,1.22}},
    {{.67,1.69,1.41},{.69,2.19,1.11}},
    {{.74,1.49,1.35},{.76,2.21,.97}},
    {{.81,1.43,1.21},{.82,2.23,.80}},
    {{.89,1.46,1.00},{.86,2.25,.62}},
    {{.96,1.53,.76},{.89,2.28,.43}},
    {{.98,1.63,.59},{.92,2.30,.31}},
    {{.99,1.79,.43},{.93,2.36,.19}},
    {{.98,2.01,.30},{.94,2.43,.08}},
    {{.96,2.28,.14},{.94,2.52,-.012}},
    {{.93,2.65,-.085},{.93,2.65,-.085}},
}

-- Model the binding as a narrow raised strip with overlapping rounded ends.
-- Its width stays constant even where the blade tapers to the upturned point.
local function BindShoulderEdge(prims,bone,side,a,b,radius)
    local dx,dy,dz=side*(b[1]-a[1]),b[2]-a[2],b[3]-a[3]
    local len=math.sqrt(dx*dx+dy*dy+dz*dz)
    local flat=math.sqrt(dx*dx+dz*dz)
    local ux,uz=dz/flat,-dx/flat
    local vx,vy,vz=dy*uz/len,flat/len,-dy*ux/len
    prims[#prims+1]={type="box",bone=bone,tag="pauldronRim",color=P.GOLD,prio=.30,
        c={side*((a[1]+b[1])*.5+.037),(a[2]+b[2])*.5,(a[3]+b[3])*.5},
        m={ux,vx,dx/len,0,vy,dy/len,uz,vz,dz/len},
        h={radius,radius,len*.5+.021},round=.008}
end

local function AddPauldron(prims,bone,side)
    local shell,overlap={},{}
    for i,rib in ipairs(shoulderRails) do
        local low,high=rib[1],rib[2]
        shell[i]={ {table.unpack(low)}, {table.unpack(high)} }
        -- A second, shorter blade emerges from the top of the leading cup.
        if i>=3 and i<=10 then
            local t=(i-3)/7
            local width=.30*math.sin(math.pi*t)
            overlap[#overlap+1]={
                {high[1]+.065,high[2]-.12-width,high[3]+.09-.14*t},
                {high[1]+.042,high[2]-.12+width*.24+.13*t,high[3]+.09-.14*t}}
        end
        if i>1 then
            local radius=i==#shoulderRails and .034 or .030
            BindShoulderEdge(prims,bone,side,shoulderRails[i-1][1],low,radius)
        end
    end
    local function shoulderFinish(_,v,x,y,z)
        local u=(1.25-z+.28*(x-.85))/.85
        local h=(y-1.49)/.69
        return Embroidery(lily,u,h) or Lacquer(v)
    end
    AddStrip(prims,bone,"pauldron",side,shell,.14,shoulderFinish)
    AddStrip(prims,bone,"pauldron",side,overlap,.10,shoulderFinish)
end

-- The raised central ridge follows the front of the forearm/shin. Two folded
-- flanges wrap around it and terminate together at the ankle.
local function AddGreave(prims,bone,side,a,b,width)
    for _,flange in ipairs({-1,1}) do
        local ribs={}
        for _,r in ipairs({{0,.24},{.15,.88},{.39,1},{.76,.65},{1,.12}}) do
            local t=r[1]
            local x,y,z=a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t,a[3]+(b[3]-a[3])*t
            ribs[#ribs+1]={{x+flange*width*r[2],y+.07*r[2],z-.12*r[2]},
                {x,y,z+.045*r[2]}}
        end
        AddStrip(prims,bone,"greave",side,ribs,.125,ArmorFinish)
    end
end

local function FeatherFinish(t,v)
    if t>.32 and t<.72 and v<.085 then return P.GOLD end
    if t>.70 then return P.BLUE_L end
    return v>.63 and P.FOLD or P.BLUE_X
end

local function AddMane(prims,spike)
    local y,z=spike.base[2],spike.base[3]
    local level=tonumber(spike.bone:sub(-1))
    -- The saddle is directly behind neck1. Let the scales form a clean
    -- neckline there; restart the fan low on the flanks of the next segment.
    if level==1 then return end
    local span=level==2 and .45 or 1
    local flank=level==2 and .14 or 0
    for _,side in ipairs({-1,1}) do
        for rank=0,1 do
            local ribs={}
            for _,r in ipairs({{0,.09},{.28,.15},{.60,.12},{.83,.064},{1,.004}}) do
                local t,half=r[1],r[2]*span
                local x=.09+flank+.11*rank+t*(.21+.17*rank)*span
                local cy=y-.13*rank+((.24-.18*rank)*t+.08*t*t)*span
                if level==4 then cy=cy-.13-.22*t end
                local cz=z+.105+flank-(.59+.09*level-.13*rank)*t*span
                ribs[#ribs+1]={{x,cy-half,cz},{x-.035,cy+half,cz}}
            end
            AddStrip(prims,spike.bone,"mane",side,ribs,.105,FeatherFinish)
        end
    end
end

local function AddArmor(prims)
    for _,side in ipairs({-1,1}) do
        local suffix=side==1 and "_R" or "_L"
        AddPauldron(prims,"armU"..suffix,side)
        AddLamellae(prims,"legU"..suffix,"tasset",side,.76,1.81,-.93,.37,.53,2)
        AddGreave(prims,"armL"..suffix,side,{.51,1.03,1.01},{.48,.32,1.12},.24)
        AddGreave(prims,"legL"..suffix,side,{.975,1.05,-.38},{1.03,.49,-1.16},.23)
        AddGreave(prims,"legM"..suffix,side,{1.01,.54,-1.22},{.98,.13,-1.10},.18)
        -- Three narrow cheek vanes fan back below the antlers, following the reference mane.
        for n=0,2 do
            prims[#prims+1]={type="fin",bone="head",tag="cheek",
                base={side*(.29+.017*n),4.53-.12*n,1.26+.04*n},u={0,1,0},
                v={side*(.32+.045*n),0,-1},len=.27,h=.70-.06*n,sweep=.07-.13*n,
                thick=.14,color=n==1 and P.BLUE_X or P.BLUE_L}
        end
        for _,foot in ipairs({{"hand",.51,1.04},{"foot",.96,-1.15}}) do
            local z=foot[3]
            prims[#prims+1]={type="ellipsoid",bone=foot[1]..(side==1 and "_R" or "_L"),tag="sabatons",
                c={side*foot[2],.17,z},r={.215,.13,.215},prio=.06,
                color=P.BLUE_X}
        end
    end
end

-- Each curve starts on the skull. The upper horn levels off partway back,
-- then lifts and turns toward the midline. The lower horn hugs the temple.
local hornCurves={
    {
        {.20,4.61,1.24,.136}, {.29,4.73,1.14,.127}, {.37,4.80,.96,.113},
        {.46,4.90,.72,.097}, {.49,4.91,.46,.082}, {.47,4.92,.24,.067},
        {.39,4.97,.06,.054}, {.29,5.06,-.055,.039}, {.20,5.17,-.13,.019},
    },
    {
        {.29,4.40,1.24,.098}, {.35,4.46,1.13,.090}, {.41,4.49,.98,.078},
        {.46,4.51,.79,.066}, {.44,4.53,.62,.053}, {.36,4.57,.49,.040},
        {.25,4.66,.40,.022},
    },
}
local function AddHorns(prims,side)
    for _,curve in ipairs(hornCurves) do
        for i=2,#curve do
            local a,b=curve[i-1],curve[i]
            prims[#prims+1]={type="cone",bone="head",tag="horn",color=P.JADE,
                a={side*a[1],a[2],a[3]},b={side*b[1],b[2],b[3]},r={a[4],b[4]}}
        end
    end
end

-- Keep the medium dragon's original mirrored eye, pupil and eyelid boxes.
-- BodyColor only changes the sclera's base claw slot to pure white.
function Red.ExpandRaw()
    local raw,bones = Base.ExpandRaw()
    local prims = {}
    for _,p in ipairs(raw) do
        if p.tag=="spike" and p.bone:match("^neck%d$") then
            AddMane(prims,p)
        elseif p.tag=="spike" and bowScale[p.bone] then
            AddBow(prims,p,bowScale[p.bone])
        elseif p.tag=="claw" then
            -- Fan the keratin tips out from the existing toe joints, leaving air between nails.
            local mid=(p.bone:match("^hand") and .48 or .92)*(p.a[1]<0 and -1 or 1)
            p.b={mid+(p.b[1]-mid)*1.42,p.b[2],p.b[3]+.09}
            p.r={.049,.020}
            p.color=P.CLAW
            prims[#prims+1]=p
        elseif p.tag ~= "tailblade" and p.tag ~= "horn" and p.tag ~= "cheek"
            and not (p.bone=="chest" and p.tag=="spike") then
            p.color = BodyColor(p)
            prims[#prims+1] = p
        end
    end
    AddHorns(prims,-1)
    AddHorns(prims,1)
    AddArmor(prims)
    AddChestBow(prims)
    AddTailFins(prims,1)
    AddTailFins(prims,-1)
    return prims,bones
end

-- A tapering hook projects ahead of the web, then folds back under the wrist.
-- The hook segments and the membrane wrist weights share the same animated joint.
local function AddWristHook(prims,w)
    local u=w.unit or 1
    local W=w.wrist
    local points={{.02,0,.10,.14},{.035,-.10,.30,.125},{-.05,-.29,.40,.085},
        {-.20,-.49,.39,.072},{-.39,-.59,.35,.060},{-.55,-.56,.24,.047},{-.63,-.43,.11,.026}}
    for i=2,#points do
        local a,b=points[i-1],points[i]
        prims[#prims+1]=Sculpt.Prepare({type="cone",bone="whand",tag="wingHook",
            a={W[1]+a[1]*u,W[2]+a[2]*u,W[3]+a[3]*u},
            b={W[1]+b[1]*u,W[2]+b[2]*u,W[3]+b[3]*u},
            r={a[4]*u,b[4]*u},color=i==2 and P.BLUE_X or P.JADE})
    end
end

-- Trace the leading digit with one gold voxel in each transverse slice.
local function LeadingEdge(x,y,z,p)
    local step=Red.shape.voxel.wing
    local t=math.max(0,math.min(1,(x-p.ax)/p.dx))
    local r=p.ra+(p.rb-p.ra)*t
    local y0=math.floor((p.ay+p.dy*t+r*.44)/step+.5)*step
    local z0=math.floor((p.az+p.dz*t+r*.64)/step+.5)*step
    if math.abs(y-y0)<step*.25 and math.abs(z-z0)<step*.25 then return P.GOLD end
    return P.BLUE_X
end

function Red.WingBonePrims(w)
    local prims={}
    local function sparFinish(x,y,z,p)
        local trim=LeadingEdge(x,y,z,p)
        if trim==P.GOLD then return trim end
        local t=math.max(0,math.min(1,(x-p.ax)/p.dx))
        local yc,zc=p.ay+p.dy*t,p.az+p.dz*t
        local angle=math.atan(y-yc,z-zc)
        local u=(x/w.unit-1.48)/1.18
        local v=(angle+1.62)/4.45
        return Embroidery(sparLily,u,v) or P.BLUE_X
    end
    for _,p in ipairs(Base.WingBonePrims(w)) do
        if p.bone~="whand" or p.type~="cone" then
            p.color=P.BLUE_X
            if p.type=="cone" and (p.bone=="wing" or p.bone=="wfore" or p.bone=="wf1" or p.bone=="wf1m") then
                p.color=p.bone=="wfore" and sparFinish or LeadingEdge
            end
            prims[#prims+1]=p
        end
    end
    AddWristHook(prims,w)
    return prims
end

-- Digitize the embroidery once in panel coordinates (across the fan, wrist to hem).
-- Two opposing curls share a red stem; an ink hook leaves an ivory gap between strokes.
local strokes={}
local function Stitch(color,width,a,b,c)
    local x,y=a[1],a[2]
    for i=1,12 do
        local t=i/12; local u=1-t
        local nx=u*u*a[1]+2*t*u*b[1]+t*t*c[1]
        local ny=u*u*a[2]+2*t*u*b[2]+t*t*c[2]
        local dx,dy=nx-x,ny-y
        strokes[#strokes+1]={x=x,y=y,dx=dx,dy=dy,len2=dx*dx+dy*dy,width2=width*width,color=color}
        x,y=nx,ny
    end
end
Stitch(P.BLUE_X,.037,{.17,.29},{.64,.52},{.71,.81})
Stitch(P.BLUE_X,.034,{.71,.81},{.59,.72},{.52,.78})
Stitch(P.MEM,.056,{.11,.13},{.12,.52},{.42,.63})
Stitch(P.MEM,.046,{.42,.63},{.77,.75},{.84,.96})
Stitch(P.MEM2,.042,{.42,.63},{.62,.43},{.39,.46})
Stitch(P.MEM2,.035,{.39,.46},{.29,.50},{.39,.54})

function Red.MembraneColor(lay,x,z,reg)
    local lane, reach
    if reg.kind == "hand" then
        local a,b = lay.fans[reg.gap],lay.fans[reg.gap+1]
        lane,reach = (reg.a-a.a)/(b.a-a.a),reg.r/reg.R
    else
        local a = reg.kind == "fore" and lay.E or lay.O
        local b = reg.kind == "fore" and lay.W or lay.E
        -- Barycentric weight of the body attachment within the arm panel.
        local dx,dz,fx,fz = b[1]-a[1],b[3]-a[3],lay.B[1]-a[1],lay.B[3]-a[3]
        lane = (dx*(z-a[3])-dz*(x-a[1]))/(dx*fz-dz*fx)
        reach = 1-lane
    end
    if reach>.96 then return P.MEM end
    if lane<.075 or lane>.94 then return P.MEM end
    for _,s in ipairs(strokes) do
        local dx,dy=lane-s.x,reach-s.y
        local t=math.max(0,math.min(1,(dx*s.dx+dy*s.dy)/s.len2))
        if (dx-t*s.dx)^2+(dy-t*s.dy)^2<s.width2 then return s.color end
    end
    return P.IVORY
end

return Red
