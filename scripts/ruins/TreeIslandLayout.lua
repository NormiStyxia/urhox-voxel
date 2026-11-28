-- Island-local dimensions, routes and clearance shared by the scenery and its walking surfaces.
local abs, floor, sin, sqrt, min, max, pi = math.abs, math.floor, math.sin, math.sqrt, math.min, math.max, math.pi
local M = {}

local TAU = 2*pi
local PERCH_Z, PERCH_Y, PERCH_RADIUS = -42, 2, 5.75
local ARRIVAL_Z = PERCH_Z+4.25
local GUEST_Y, TEA_ENTRY, ARENA_Y = 14, 26, 38
local function clamp(t) return min(1, max(0, t)) end
local function sector(x,z) return math.atan(x,-z) % TAU end
-- Forty angular bays per revolution. Four flat bays straddle each cardinal
-- landing, followed by six .25 m risers. Each revolution climbs exactly 6 m.
local function stair(x,z)
    local bay = floor(sector(x,z)*40/TAU+2) % 40
    return (6*(bay//10) + max(0,bay%10-3))*.25, bay
end
-- Centre lines in island metres. Square landings extend two metres past each
-- corner, with a full flat bay before the first riser after a turn.
local liftX,liftZ=-21.5,-18.75
local railAlongX={}
local walks={}
local function lane(name,x0,z0,x1,z1,y0,y1,rail)
    local dx,dz=x1-x0,z1-z0
    local run=abs(dx)+abs(dz)
    railAlongX["mountain_"..name]=dx~=0
    local steps=math.floor(abs(y1-y0)*4+.5)
    local tread=steps>=12 and .45 or (steps>0 and min(.75,(run-2)/steps) or 1)
    assert(tread>=.45,name.." tread too short")
    walks[#walks+1]={name=name,index=#walks+1,x=x0,z=z0,dx=dx/run,dz=dz/run,run=run,
        a=y0,b=y1,tread=tread,steps=steps,rail=rail,
        x0=min(x0,x1)-2,x1=max(x0,x1)+2,z0=min(z0,z1)-2,z1=max(z0,z1)+2}
end
lane("gate_east",4,-17,15,-17,2,2.5,1)
lane("waterside",15,-17,15,-26,2.5,2.5,1)
lane("lower_flight",15,-26,-12,-26,2.5,14,1)
lane("lower_turn",-12,-26,-12,-18.75,14,14,1)
lane("guest_entry",-12,-13,-6,-13,14,14,1)
lane("guest_turn",-12,-18.75,-12,-13,14,14,-1)
lane("middle_dock",-17.75,-18.75,-12,-18.75,15,14,1)
lane("upper_flight",-12,-18.75,15,-18.75,14,26,-1)
lane("tea_turn",15,-18.75,15,-13,26,26,1)
lane("tea_south",15,-13,18,-13,26,26,1)
lane("tea_door",18,-13,18,-8,26,25,1)
lane("creek_dock",-17.75,-18.75,-12,-18.75,2.5,2.5,1)
lane("gate_west",-12,-18.75,-4,-18.75,2.5,2,1)
lane("high_dock",-17.5,-18.75,-17.5,-10.75,26,27.5,-1)

lane("watch_balcony",-20.75,-6.5,-25.5,-6.5,27.5,27.5,1)
lane("watch_stair",-25.5,-6.5,-25.5,-24,27.5,32,-1)
lane("sky_bridge",-25.5,-24,0,-24,32,32,-1)
lane("sky_join",0,-24,0,-21.5,32,32,1)

local function pathHeight(p,x,z)
    if x<p.x0 or x>=p.x1 or z<p.z0 or z>=p.z1 then return end
    local t=(x-p.x)*p.dx+(z-p.z)*p.dz
    local across=(x-p.x)*p.dz-(z-p.z)*p.dx
    local ramp=(p.run-p.steps*p.tread)*.5
    local rise=min(p.steps,max(0,floor((t-ramp)/p.tread)+1))
    return p.a+(p.b>=p.a and rise or -rise)*.25,across,t
end

local function exteriorClear(x,y,z)
    if x< -28 or x>21 or z< -28.5 or z> -4 then return false end
    for _,p in ipairs(walks) do
        local h=pathHeight(p,x,z)
        if h and y>=h-.5 and y<h+3.5 then return true end
    end
    return abs(x-liftX)<1.85 and abs(z-liftZ)<1.85 and y>=2 and y<30
end
-- Four directions in island coordinates; +depth is outwards from the sapwood.
-- Only inhabited levels break the outer bark. The rest of the stair is inside.
local PORCHES={
    {q=3,door=24.5,y=27.5,shift=-6.5,name="west_lodge"},
    {q=1,door=21.5,y=25,shift=-5.5,name="east_tea_house"},
    {q=2,door=23,y=25,shift=0,name="north_study"},
}
-- The access stair bends south as it climbs the back of its fork. All three
-- porches still meet a flat landing on the inner spiral at the original radius.
local function approach(p,depth)
    local t=clamp((depth-7.25)/6.5)
    local shift=p.shift*t*t*(3-2*t)
    local steps=(p.y-p.door)*4
    local slope=p.shift*6*t*(1-t)/6.5
    local halfWidth=max(2.25,2.10*sqrt(1+slope*slope)+.25*sin(pi*t))
    return shift,p.door+.25*min(steps,floor(t*(steps+1))),halfWidth
end

local function bridgeHeight(z)
    return TEA_ENTRY+.25*min(24,max(0,floor((-z-7.5)/.5)))
end

local function axial(q,x,z)
    if q==0 then return x,-z end
    if q==1 then return z,x end
    if q==2 then return -x,z end
    return -z,-x
end

local function threshold(x,z)
    if z<0 and abs(x)<2.5 then return TEA_ENTRY end
    for _,p in ipairs(PORCHES) do
        local side,depth=axial(p.q,x,z)
        if depth>0 and abs(side)<1.5 then return p.door end
    end
end

local function summitRadius(t)
    t=clamp(t)
    return 11.75+10.25*(1-t*t*(3-2*t))
end
-- A short west-to-south gallery and a separate summit stair off the head
-- of the landing limb. Landings are flat across the widths of the crossings.
local function galleryHeight(x,z,t)
    -- Where two routes cross they use the same transverse tread, including
    -- both edges of the crossing. The intervening arc climbs in quarter metres.
    if t<=.38 then return select(2,approach(PORCHES[1],-x)) end
    if t>=.80 then return bridgeHeight(z) end
    local blend=(t-.38)/.42
    local west=PORCHES[1].door+.25*clamp((-x-7.25)/6.5)*13
    local south=TEA_ENTRY+clamp((-z-7.5)/12)*6
    return .25*floor((west+(south-west)*blend)*4)
end

local function gateStep(z)
    return min(2,max(0,floor(abs(z+26)/.75)*.25))
end

local function joinery(x,y,z)
    if exteriorClear(x,y,z) then return true end
    if x*x+z*z<6.35^2 then return true end
    if x*x+z*z<8.6^2 and y>=ARENA_Y-.5 and y<ARENA_Y+5.5 then return true end
    local t=(math.atan(x,-z)+pi/2)/(pi/2)
    local radius=sqrt(x*x+z*z)
    if t>=-.115 and t<=1.115 and abs(radius-10.75)<2.65 then
        local h=galleryHeight(x,z,t)
        if y>=h-.55 and y<h+3.4 then return true end
    end
    local angle=math.atan(x,-z)/(pi/2)
    if angle>=-.115 and angle<=1.115 then
        local u=clamp(angle)
        local centre=11.75+10.25*(1-u*u*(3-2*u))
        if abs(radius-centre)<2.7 then
            local h=ARENA_Y-6+.25*min(24,floor(clamp((angle-.18)/.60)*25))
            if y>=h-.55 and y<h+3.4 then return true end
        end
    end
    if abs(x)<2.8 and z<0 and z>-24 then
        local h=bridgeHeight(z)
        if y>=h-.55 and y<h+3.5 then return true end
    end

    for _,p in ipairs(PORCHES) do
        local side,depth=axial(p.q,x,z)
        local lateral=p.q==2 and side or z
        if depth>5.75 and depth<22.5 then
            local shift,h,halfWidth=approach(p,depth)
            if abs(lateral-shift)<halfWidth+.4 and y>=h-.55 and y<h+3.5 then return true end
            if depth>=13.5 and abs(lateral-p.shift)<4.6 and y>=p.y-.125 and y<p.y+6.75 then return true end
        end
    end
    return false
end

M.ARENA_Y = ARENA_Y
M.ARRIVAL_Z = ARRIVAL_Z
M.GUEST_Y = GUEST_Y
M.PERCH_RADIUS = PERCH_RADIUS
M.PERCH_Y = PERCH_Y
M.PERCH_Z = PERCH_Z
M.PORCHES = PORCHES
M.TAU = TAU
M.TEA_ENTRY = TEA_ENTRY
M.approach = approach
M.axial = axial
M.bridgeHeight = bridgeHeight
M.clamp = clamp
M.exteriorClear = exteriorClear
M.galleryHeight = galleryHeight
M.gateStep = gateStep
M.joinery = joinery
M.liftX = liftX
M.liftZ = liftZ
M.pathHeight = pathHeight
M.railAlongX = railAlongX
M.sector = sector
M.stair = stair
M.summitRadius = summitRadius
M.threshold = threshold
M.walks = walks
return M
