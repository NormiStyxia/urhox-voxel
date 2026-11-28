-- Low-resolution orthographic mesh renderer. The colour and island ID at each
-- texel come from the same depth test, including overlapping islands.
local Model = {}
local sin, cos, pi = math.sin, math.cos, math.pi
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local width, height, scale = 372, 300, 8.5
Model.width, Model.height = width, height
local centers = {tree={0.0,-6.8}, ruins={-9.2,5.2}, home={9.2,5.2}}
local anchors = {ruins={0,.38,-5.1}, tree={0,.22,-3.75}, home={1.2,.18,-3.25}}
local vertices, faces, colours = {}, {}, {}
local island, offsetX, offsetZ
local function vertex(x,y,z)
    vertices[#vertices+1] = {x+(offsetX or 0),y,z+(offsetZ or 0)}
    return #vertices
end
local ramps = {
    grass={'294e44','527a40','83a64d','a9c567'}, grass2={'344e42','648143','92af54','b6c96b'},
    moss={'484e40','696e4c','8f916c','b3ab7a'}, rock={'333648','535366','777889','a49996'},
    shale={'2a2f42','47495d','646578','858293'}, ochre={'574a45','776456','96816a','b59d79'},
    stone={'444d64','758298','a6abb1','d2cfbd'}, chalk={'526178','8a96a4','d6d4be','f3ead1'},
    bronze={'5a493a','8b6943','b39157','e0be7d'}, wood={'443c39','665040','866447','ab8256'},
    plaster={'6a6251','9c9277','c8ba92','e6d6aa'}, tile={'533b3c','804a41','a85e49','cf8058'},
    pine={'2b4541','395c4d','517259','789363'}, leaf={'405642','617849','839858','a8b96f'},
    pool={'27546c','367f92','60a9af','92c8c2'}, foam={'638c8c','7fb4ac','a4cfc1','c6dbbe'},
    dark={'323939','454c49','59605a','73796b'}, lamp={'9c6841','c68a4c','e1ad64','ffe1a2'},
    honey={'714622','ae7028','dfa038','f8c654'},
    sunleaf={'9a6026','ce8b32','f4bd47','ffe17d'},
    weathered={'514c59','77676a','a59283','c2af92'},
    turf={'345342','49683c','739947','98ae53'},
    masonryJoint={'677487','89949d','a2aaab','b4b8b1'},
    lichen={'384e44','5f8545','8eb75d','c8cf80'},
    teal={'22496e','386d9b','62a0cd','96cbe4'},
}
local materials={}
for name,ramp in pairs(ramps) do
    local shades={}
    for i,hex in ipairs(ramp) do
        colours[#colours+1]={tonumber(hex:sub(1,2),16),tonumber(hex:sub(3,4),16),tonumber(hex:sub(5,6),16)}
        shades[i]=#colours
    end
    materials[name]=shades
end
local outline=#colours+1
colours[outline]={48,55,73}
Model.colours=colours
-- Winding points outward. Face lighting is fixed to the model's world space.
local function face(a,b,c,mat)
    local p,q,r=vertices[a],vertices[b],vertices[c]
    local x,y,z=q[1]-p[1],q[2]-p[2],q[3]-p[3]
    local u,v,w=r[1]-p[1],r[2]-p[2],r[3]-p[3]
    local nx,ny,nz=y*w-z*v,z*u-x*w,x*v-y*u
    local length=math.sqrt(nx*nx+ny*ny+nz*nz)
    if length<.00001 then return end
    local light=(-.53*nx+.79*ny-.32*nz)/length
    local shade=light<-.48 and 1 or light<.14 and 2 or light<.68 and 3 or 4
    faces[#faces+1]={a,b,c,materials[mat][shade],island}
end
local function quad(a,b,c,d,mat) face(a,b,c,mat); face(a,c,d,mat) end
local function box(x,y,z,w,h,d,mat,angle)
    local ca,sa=cos(angle or 0),sin(angle or 0)
    local function corner(dx,dy,dz) return vertex(x+dx*ca-dz*sa,y+dy,z+dx*sa+dz*ca) end
    w,d=w*.5,d*.5
    local a,b,c,e=corner(-w,0,-d),corner(w,0,-d),corner(w,0,d),corner(-w,0,d)
    local f,g,i,j=corner(-w,h,-d),corner(w,h,-d),corner(w,h,d),corner(-w,h,d)
    quad(a,f,g,b,mat);quad(b,g,i,c,mat);quad(c,i,j,e,mat);quad(e,j,f,a,mat);quad(f,j,i,g,mat)
end
local function rim(x,y,z,rx,rz,count,variation,phase)
    local ring={}
    for i=1,count do
        local a=(i-1)*2*pi/count
        local k=1+variation*(.55*sin(3*a+phase)+.35*cos(7*a-phase)+.2*sin(11*a+phase))
        ring[i]=vertex(x+rx*k*cos(a),y,z+rz*k*sin(a))
    end
    return ring
end
local function join(lower,upper,mat,alternate)
    for i=1,#lower do
        local j=i%#lower+1
        quad(lower[i],upper[i],upper[j],lower[j],alternate and i%5==1 and alternate or mat)
    end
end
local function disc(x,y,z,rx,rz,h,n,mat,top)
    local a,b=rim(x,y,z,rx,rz,n,0,0),rim(x,y+h,z,rx,rz,n,0,0)
    join(a,b,mat)
    local center=vertex(x,y+h,z)
    for i=1,n do face(center,b[i%n+1],b[i],top or mat) end
end
-- Build individual fault blocks around a recessed core. Consecutive crowns share
-- the coastline; their angled shoulders and broken toes part below the soil lip.
local function cliffBlocks(rx,rz,seed)
    local count=15
    for i=1,count do
        local a=(i-1)*2*pi/count
        local delta=2*pi/count
        local function shelf(y,k,spread,lean)
            local front,back={},{}
            for j=1,3 do
                local angle=a+(j-2)*delta*spread+lean
                local shore=1+.06*sin(3*angle+seed)+.035*cos(7*angle-seed)
                local r=k*shore+(j==2 and .04 or 0)
                local dy=(sin(3*a+.7*j)*.20+cos(7*a)*.13)
                front[j]=vertex(rx*r*cos(angle),y+dy,rz*r*sin(angle))
                back[j]=vertex(rx*(r-.16)*cos(angle),y+dy+.12,rz*(r-.16)*sin(angle))
            end
            return {front[1],front[2],front[3],back[3],back[2],back[1]}
        end
        local drop=.55+.45*sin(a*5+.9)
        local top=shelf(-.64,.98,.48,0)
        local ledge=shelf(-1.45-.50*drop,1.0,.48,.015)
        local knee=shelf(-1.95-.46*drop,.87,.44,-.035)
        local toe=shelf(-2.55-.73*drop,.76,.29,-.065)
        local seam=shelf(-1.64-.50*drop,.965,.47,.01)
        join(ledge,top,i%5==0 and 'rock' or 'weathered')
        join(seam,ledge,'shale')
        join(knee,seam,'rock');join(toe,knee,'shale')
        quad(top[1],top[6],top[5],top[2],'ochre');quad(top[2],top[5],top[4],top[3],'ochre')
    end
end
local function rockIsland(rx,rz,seed,brokenCliffs)
    local n=30
    -- The wide shelves fracture at the edge; their deeper beds converge on
    -- a single stone keel. Home has a softer, slightly offset foundation.
    local levels=brokenCliffs and {
        {-5.55,.23,'shale'},{-4.5,.47,'rock'},{-3.22,.70,'shale'},
        {-1.85,.83,'rock'},{-.90,.95,'ochre'},{-.36,.995,'ochre'},{0,1,'turf'}
    } or {
        {-4.95,.22,'shale'},{-3.9,.48,'shale'},{-2.64,.73,'rock'},
        {-2.34,.79,'ochre'},{-1.45,.90,'rock'},{-.81,.98,'weathered'},
        {-.39,.99,'ochre'},{0,1,'turf'}
    }
    local keelX=brokenCliffs and .10 or .56
    local keelZ=brokenCliffs and -.55 or -.31
    local tip=vertex(keelX,brokenCliffs and -7.22 or -6.13,keelZ)
    local prev
    for j,level in ipairs(levels) do
        local y,k,mat=table.unpack(level)
        local ring=rim(keelX*(1-k),y,keelZ*(1-k),rx*k,rz*k,n,.11,seed+.15*(j-1))
        for i,id in ipairs(ring) do
            local a=(i-1)*2*pi/n
            if j<#levels then
                vertices[id][2]=y+(.38*sin(3*a+seed)+.19*cos(7*a))*min(1,k*2)
            end
            local nextId=ring[i%n+1]
            if not prev then face(tip,id,nextId,'shale') end
        end
        if prev then join(prev,ring,mat) end
        prev=ring
    end
    local inner=rim(0,.03,0,rx*.78,rz*.78,n,.08,seed)
    local center=vertex(0,.03,0)
    for i=1,n do
        local j=i%n+1
        quad(prev[i],inner[i],inner[j],prev[j],i%5==1 and 'grass2' or 'grass')
        face(center,inner[j],inner[i],'grass')
    end
    if brokenCliffs then cliffBlocks(rx,rz,seed);return end
    -- Outcrops follow the dipping beds, with moss only along the damp cap.
    for i=1,10 do
        local a=i*2*pi/10+.14
        local x,z=rx*cos(a),rz*sin(a)
        local foot=-3.27-.45*sin(i*2.1+seed)
        local lower=rim(x*.64,foot,z*.64,.32,.28,5,.14,i)
        local middle=rim(x*.87,-1.77,z*.87,.70,.57,5,.14,i)
        local upper=rim(x*.93,-.53-.21*sin(i*1.3),z*.93,.46,.40,5,.14,i)
        join(lower,middle,'shale');join(middle,upper,i%4==1 and 'moss' or 'weathered')
    end
end
local function pine(x,z,h)
    local foot=rim(x,.01,z,h*.105,h*.09,5,.08,0)
    local stem=rim(x+h*.025,h*.68,z,h*.033,h*.033,5,.08,0)
    join(foot,stem,'wood')
    for j=0,2 do
        local r=h*(.31-j*.077)
        local cx=x+h*.026*j
        local bottom=h*(.28+j*.24)
        local lower=rim(cx,bottom,z,r*.71,r*.66,7,.14,j)
        local skirt=rim(cx,bottom+h*.07,z,r,r*.93,7,.14,j)
        local tip=vertex(cx+h*.033,bottom+h*(.41-j*.035),z)
        join(lower,skirt,'pine')
        for i=1,#skirt do face(skirt[i],tip,skirt[i%#skirt+1],j==2 and 'leaf' or 'pine') end
    end
end
local function crown(x,y,z,r,mat,seed)
    local low=rim(x,y,z,r*.75,r*.71,8,.17,seed)
    local mid=rim(x,y+r*.48,z,r,r*.92,8,.13,seed)
    local cap=rim(x-r*.12,y+r,z,r*.56,r*.53,8,.13,seed)
    join(low,mid,mat);join(mid,cap,mat)
    local apex=vertex(x-r*.18,y+r*1.18,z)
    for i=1,8 do face(apex,cap[i%8+1],cap[i],mat) end
end
-- Crown groups grow from the tips of the same forked trunk in every view.
local function oldTree(x,z,h)
    local function section(dx,y,dz,r)
        return rim(x+h*dx,h*y,z+h*dz,h*r,h*r*.87,6,.11,1.2)
    end
    local root=section(0,.01,0,.108)
    local crook=section(-.065,.26,.008,.089)
    local fork=section(-.025,.48,.016,.067)
    local leader=section(.072,.66,-.02,.044)
    join(root,crook,'wood');join(crook,fork,'wood');join(fork,leader,'wood')
    for i=1,4 do
        local a=i*pi*.5+.36
        local base=section(.16*cos(a),.012,.16*sin(a),.050)
        join(base,crook,'wood')
    end
    for _,limb in ipairs({{crook,-.36,.65,-.10,.23},{fork,.33,.65,-.08,.21},
        {crook,.08,.72,.31,.22},{fork,-.24,.89,.14,.20},{leader,.27,.92,.12,.22},
        {leader,-.045,1.03,-.05,.28}}) do
        local start,dx,y,dz,r=table.unpack(limb)
        local elbow=section(dx*.78,y-.19,dz*.72,.040)
        join(start,elbow,'wood');join(elbow,section(dx,y+.09,dz,.025),'wood')
        local lx,ly,lz=x+h*dx,h*y,z+h*dz
        -- A shaded skirt below each crown, with offsets at the lit shoulder.
        crown(lx,ly,lz,h*r,'honey',y*11)
        crown(lx-h*r*.48,ly+h*r*.37,lz-h*r*.18,h*r*.69,'sunleaf',dx*12)
        crown(lx+h*r*.56,ly+h*r*.18,lz-h*r*.45,h*r*.56,'honey',dz*9)
        crown(lx+h*r*.13,ly+h*r*.68,lz-h*r*.43,h*r*.45,'sunleaf',y*8)
    end
    for i=1,7 do
        local a=i*2.4
        box(x+cos(a)*h*.16,.045,z+sin(a)*h*.17,.18,.045,.12,i%3==0 and 'sunleaf' or 'honey',a)
    end
end
-- Stagger the flagstones and leave a breach through both courses.
local function flagRing(inner,outer,y,segments,stagger)
    local function point(radius,a) return vertex(radius*cos(a),y,radius*.90*sin(a)) end
    for i=0,segments-1 do
        local a=(i+stagger)*2*pi/segments
        if a<5.65 or a>5.91 then
            local b=a+2*pi/segments-.050
            quad(point(inner,a),point(inner,b),point(outer,b),point(outer,a),'chalk')
        end
    end
end
-- Continuous stone faces give the portal one legible light plane and one reveal.
local function portal(x,z,angle)
    local ca,sa=cos(angle),sin(angle)
    local function point(u,y,d) return vertex(x+u*ca-d*sa,y,z+u*sa+d*ca) end
    local inner,outer=1.04,1.54
    local spring=1.7
    local previous
    for step=-1,13 do
        local a=min(12,max(0,step))*pi/12
        local base=(step==-1 or step==13) and .04 or spring
        local function ringPoint(radius,d) return point(radius*cos(a),base+radius*sin(a),d) end
        local row={ringPoint(outer,-.33),ringPoint(inner,-.33),ringPoint(inner,.33),ringPoint(outer,.33)}
        if previous then
            for i=1,4 do
                local j=i%4+1
                quad(previous[i],previous[j],row[j],row[i],i==2 and 'stone' or 'chalk')
            end
        end
        previous=row
    end
end
local function ruins()
    rockIsland(7.35,6.05,1.3,true)
    -- Follow the curved gallery with continuous coping stones and a southern gate.
    for i=0,27 do
        local a=i*2*pi/28
        if i~=20 and i~=21 and (i<9 or i>13) then
            local x,z=4.75*cos(a),4.20*sin(a)
            local high=i>=2 and i<=9
            local h=high and 1.20 or .67
            box(x,.04,z,1.12,h,.56,'stone',pi/2-a)
            box(x,h+.04,z,1.12,.22,.68,'chalk',pi/2-a)
            if i%7==0 then box(x,.04,z,.55,h+.55,.78,'chalk',pi/2-a) end
        end
    end
    portal(-4.08,1.89,1.0)
    disc(0,.04,0,3.98,3.59,.21,40,'stone','masonryJoint')
    flagRing(2.88,3.95,.27,16,0);flagRing(1.95,2.77,.28,12,.5)
    disc(0,.28,0,1.92,1.74,.08,32,'stone','teal')
    for i,r in ipairs({1.86,1.43,.96}) do
        box(0,.36+i*.03,0,r,.03,r,i==2 and 'teal' or 'chalk',pi/4)
    end
    box(0,.49,0,.57,.03,.57,'teal',pi/4)
    -- Separate cantilevers, exposed snapped ends and masonry piers.
    for i=0,6 do
        if i~=4 then box(0,.09,-2.8-i*.56,1.4,.28,.54,'chalk') end
    end
    for _,x in ipairs({-.8,.8}) do
        box(x,-1.65,-5.92,.43,2.05,.65,'stone');box(x,.37,-4.04,.24,.67,1.98,'moss')
        box(x,.37,-6.03,.33,.68,.56,'stone')
    end
    for _,p in ipairs({{-5,1.3,2.6},{-4.5,3,2},{-5.6,-1.1,1.5}}) do pine(table.unpack(p)) end
    -- Celestial floating time monoliths and glowing rune stones (tree removed per user instruction)
    for _,m in ipairs({
        {2.4, 3.2, 2.6, .75, 1.4, .7, .28},
        {4.2, 2.8, 1.4, .65, 1.2, .65, -.18},
        {3.2, 4.2, -1.2, .8, .6, .75, .32},
        {-3.2, 3.5, 2.2, .7, 1.3, .7, -.25},
        {0, 4.4, 2.8, .85, .55, .8, .15},
    }) do
        local x,y,z,w,h,d,yaw=table.unpack(m)
        box(x,y,z,w,h,d,'chalk',yaw)
        box(x,y+h*.35,z,w*.68,h*.35,d*.68,'teal',yaw)
    end
    for _,pt in ipairs({{2.8, 4.8, 1.8}, {3.8, 3.6, -.6}, {-2.4, 4.4, 1.2}, {0, 5.1, 2.2}}) do
        box(pt[1],pt[2],pt[3],.32,.32,.32,'teal',pt[1])
    end
    for _,p in ipairs({{-5,-2,.68},{-4.3,-3.2,.47},{2.4,-4.55,.55},{5.5,.6,.70}}) do crown(p[1],.04,p[2],p[3],'lichen',p[1]) end
end
local function roof(x,y,z,w,d,h)
    local a,b,c,e=vertex(x-w,y,z-d),vertex(x+w,y,z-d),vertex(x+w,y,z+d),vertex(x-w,y,z+d)
    local f,g=vertex(x-w,y+h,z),vertex(x+w,y+h,z)
    quad(a,f,g,b,'tile');quad(e,c,g,f,'tile');face(a,e,f,'wood');face(b,g,c,'wood')
    box(x,y-.14,z-d,2*w,.16,.16,'wood');box(x,y-.14,z+d,2*w,.16,.16,'wood')
    box(x,y+h-.04,z,2*w+.12,.16,.21,'bronze')
    for _,side in ipairs({-1,1}) do
        for row=1,3 do
            local f=row/4
            box(x,y+h*(1-f),z+side*d*f,2*w,.07,.10,'tile')
        end
    end
end
-- A vertical timber brace is a small sloped prism rather than a texture mark.
-- Keeping all six faces here makes the porch and gable read correctly in the
-- raster depth pass from either side of the island.
local function brace(x,y,z,w,h,d,mat,flip)
    local shift=(flip and -1 or 1)*w*.72
    local a=vertex(x-w*.5,y,z-d*.5);local b=vertex(x+w*.5,y,z-d*.5)
    local c=vertex(x+w*.5,y,z+d*.5);local e=vertex(x-w*.5,y,z+d*.5)
    local f=vertex(x+shift-w*.5,y+h,z-d*.5);local g=vertex(x+shift+w*.5,y+h,z-d*.5)
    local i=vertex(x+shift+w*.5,y+h,z+d*.5);local j=vertex(x+shift-w*.5,y+h,z+d*.5)
    quad(a,f,g,b,mat);quad(b,g,i,c,mat);quad(c,i,j,e,mat);quad(e,j,f,a,mat);quad(f,j,i,g,mat)
end
local function storey(x,y,z,w,h,d,wall)
    wall=wall or 'plaster'
    box(x,y,z,w,h,d,wall)
    for _,s in ipairs({-1,1}) do
        local front=z+s*(d*.5+.024)
        box(x,y+h-.2,front,w,.2,.13,'wood')
        for _,f in ipairs({-.5,0,.5}) do box(x+w*f,y,front,.16,h,.15,'wood') end
        brace(x-w*.24,y+.20,front,.14,h*.57,.16,'wood',s<0)
        brace(x+w*.24,y+.20,front,.14,h*.57,.16,'wood',s>0)
    end
    for _,s in ipairs({-1,1}) do
        local side=x+s*(w*.5+.024)
        box(side,y+h-.2,z,.14,.2,d,'wood')
        box(side,y,z,.14,h,.15,'wood')
    end
end
local function windowBay(x,y,z,w,h,d)
    -- The front is the negative-Z side of the home. Three warm panes sit
    -- inside a projecting plaster box, with timber corbels underneath.
    box(x,y,z,w,h,d,'plaster')
    local front=z-d*.5-.035
    box(x,y-.09,front,.16,.18,.22,'wood');box(x,y-.09,front+w*.5-.08,.16,.18,.22,'wood')
    box(x,y+h-.16,front,w,.16,.18,'wood')
    for _,f in ipairs({-.34,0,.34}) do
        -- Pull the warm panes ahead of the plaster face so the bay reads at night.
        box(x+w*f,y+.16,front-.10,w*.25,h-.40,.08,'lamp')
        box(x+w*f,y+.12,front-.16,.08,h-.30,.10,'wood')
    end
    box(x-w*.5,y+.12,front-.16,.10,h-.24,.10,'wood');box(x+w*.5,y+.12,front-.16,.10,h-.24,.10,'wood')
    box(x-w*.31,y-.22,z,.18,.20,.28,'wood');box(x+w*.31,y-.22,z,.18,.20,.28,'wood')
end
local function door(x,y,z)
    local front=z-.08
    box(x,y,front,.88,1.12,.16,'wood')
    box(x,y+.58,front-.09,.28,.37,.04,'bronze')
    box(x-.31,y+.56,front-.11,.05,.95,.05,'lamp')
    box(x+.31,y+.56,front-.11,.05,.95,.05,'lamp')
    box(x,y+.06,front-.12,.10,.10,.04,'bronze')
end
local function chimney(x,z)
    -- Offset courses and a broad cap give the chimney a readable stone mass.
    box(x,.44,z,.70,.42,.74,'stone')
    box(x,.86,z,.58,.78,.62,'masonryJoint')
    box(x,1.64,z,.51,1.00,.56,'stone')
    box(x,2.64,z,.43,1.02,.48,'masonryJoint')
    box(x,3.66,z,.37,.72,.43,'stone')
    -- Split the rain cap into two pale stone posts and a broad top slab.
    box(x-.24,4.38,z,.20,.34,.58,'chalk');box(x+.24,4.38,z,.20,.34,.58,'chalk')
    box(x,4.58,z,.78,.16,.74,'stone')
    box(x,4.49,z,.62,.06,.64,'masonryJoint')
end
local function forgeShed(x,y,z)
    -- Open eastern lean-to: posts, roof frame, masonry furnace and quench trough.
    for _,px in ipairs({x-1.0,x+1.0}) do
        for _,pz in ipairs({z-.75,z+.75}) do box(px,y,pz,.16,1.65,.16,'wood') end
    end
    box(x,y+1.52,z,2.25,.18,.16,'wood');box(x,y+1.66,z,2.34,.14,.18,'bronze')
    roof(x,y+1.62,z,1.22,.92,.48)
    box(x-.28,y+.40,z-.15,.92,.90,.82,'masonryJoint')
    -- Block-built arch around a dark opening; the lit grille remains forward.
    local front=z-.59
    box(x,y+.62,front-.07,.54,.48,.06,'dark')
    box(x-.38,y+.38,front,.18,.92,.12,'stone');box(x+.38,y+.38,front,.18,.92,.12,'stone')
    box(x,y+1.02,front,.76,.18,.12,'stone')
    for _,px in ipairs({x-.25,x,x+.25}) do box(px,y+.68,front-.08,.15,.38,.05,'lamp') end
    box(x,y+.67,front-.12,.25,.24,.05,'honey')
    box(x+1.03,y+.22,z-.05,.72,.25,.58,'stone')
    box(x+1.03,y+.36,z-.36,.54,.06,.34,'teal')
    box(x+1.03,y+.43,z-.36,.38,.04,.24,'pool')
    box(x-1.00,y+.58,z+.63,.18,.18,.18,'bronze')
end
local function home()
    rockIsland(7.45,5.75,4.2)
    disc(-2.25,.04,-1.6,2.64,1.63,.09,20,'moss','stone');disc(-2.25,.13,-1.6,2.39,1.40,.045,20,'pool','pool')
    for i=0,4 do box(-3.5+i*.48,.18,-1.6+.6*sin(i*1.8),.52,.02,.11,'foam') end
    box(-3.17,.045,-3.74,.85,.035,2.65,'pool');box(-3.17,-1.83,-4.98,.85,1.9,.14,'pool')
    box(-3.3,-1.32,-5.07,.16,1.4,.06,'foam')
    disc(3.15,.04,.8,2.24,2.21,.22,20,'stone','chalk');disc(3.15,.26,.8,1.97,1.94,.06,20,'bronze','wood')
    disc(3.15,.32,.8,1.72,1.69,.04,20,'stone','stone');box(3.15,.36,.8,1.18,.04,1.18,'chalk',pi/4)
    box(3.15,.40,.8,.65,.03,.65,'teal',pi/4)
    local x,z=-2.15,1.96
    -- Three raised courses and a broken flagstone approach.
    box(x,.04,z,4.32,.34,3.12,'stone');box(x,.38,z,4.08,.16,2.88,'masonryJoint')
    box(x,.54,z-.18,3.92,.12,2.70,'chalk')
    for i=0,2 do box(x,.14+i*.13,z-1.66-i*.18,1.42-i*.12,.12,.38,'stone') end
    for i=-2,2 do box(x+i*.45,.69,z-.76+.10*(i%2),.36,.04,.28,'chalk',i*.08) end

    -- Ground floor, framed entry and lit bay window.
    storey(x,.66,z,3.86,1.28,2.54)
    door(x-.42,.72,z-.30)
    windowBay(x+1.10,.88,z-.72,1.08,.80,.28)
    roof(x,1.94,z,2.24,1.54,.88)
    for _,px in ipairs({x-.98,x+.98}) do
        box(px,.70,z-1.22,.18,1.35,.18,'wood')
        box(px,.70,z-1.72,.24,1.45,.24,'wood')
    end
    box(x,1.96,z-1.25,2.32,.16,.18,'wood')
    roof(x,1.98,z-1.38,2.34,.58,.42)
    box(x-.98,1.10,z-1.70,.26,.18,.26,'bronze');box(x+.98,1.10,z-1.70,.26,.18,.26,'bronze')

    -- Offset upper bedroom, dormer, and layered eaves.
    storey(x-.28,2.18,z+.18,2.64,1.42,1.78,'chalk')
    roof(x-.28,3.60,z+.18,1.68,1.16,1.00)
    box(x-.28,3.08,z-.78,.86,.58,.18,'plaster')
    box(x-.28,3.16,z-.90,.64,.34,.06,'lamp')
    box(x-.72,3.02,z-.90,.10,.72,.10,'wood');box(x+.16,3.02,z-.90,.10,.72,.10,'wood')
    roof(x-.28,3.64,z-1.00,.62,.38,.34)
    box(x-.28,4.56,z+.18,1.88,.16,.20,'bronze')

    -- Tall east-side chimney with broad base, tapered courses and twin cap posts.
    chimney(x+1.98,z+.56)
    forgeShed(x+2.30,.68,z+.35)

    for _,p in ipairs({{-5.3,1,2.8},{-4.9,2.75,3.5},{.14,3.97,1.96},{5.26,2.1,2.3},{5.73,-.9,1.6},{-5.8,-1.1,1.8}}) do pine(table.unpack(p)) end
    oldTree(1.30,3.59,3.55)
    for j=0,4 do box(-1.96,.24,-.82-j*.23,.81,.10,.20,'wood') end
    for i=1,8 do box(-1.35+i*.46,.055,-.08-.34*i,.46,.06,.25,'moss',.22) end
end

local function tree()
    rockIsland(5.8, 5.0, 3.0, true)

    -- Ground variation: dark moss, rich soil, and rocky outcrops under the canopy
    disc(0, .04, 0, 2.8, 2.4, .08, 16, 'moss', 'dark')
    disc(0, .08, 0, 2.1, 1.7, .06, 16, 'ochre', 'moss')
    box(-2.3, .04, 1.0, 1.7, .04, 1.3, 'dark')
    box(2.2, .04, -1.2, 1.6, .04, 1.2, 'turf')
    box(-1.1, .04, 2.1, 1.4, .04, 1.1, 'dark')
    box(1.7, .04, 1.9, 1.5, .04, 1.2, 'moss')

    -- Stepped stone path leading from south perch through the roots
    for i=0,5 do
        box(0, .055, -2.6 + i*.45, .72, .03, .38, i%2==0 and 'stone' or 'chalk')
    end
    for i=0,5 do
        box(-.42, .05, -2.6 + i*.45, .12, .02, .38, 'moss')
        box(.42, .05, -2.6 + i*.45, .12, .02, .38, 'moss')
    end

    -- Cascading clear water streams with white foam edges
    box(-1.6, .05, -2.6, .55, .03, 1.6, 'pool')
    box(-1.6, -1.4, -3.35, .55, 1.5, .12, 'pool')
    box(-1.6, -1.1, -3.4, .18, 1.2, .06, 'foam')
    box(1.6, .05, -2.3, .5, .03, 1.3, 'pool')
    box(1.6, -1.3, -2.9, .5, 1.4, .12, 'pool')

    -- Flaring root spurs gripping the mossy ground
    for _,angle in ipairs({.42, 1.32, 2.82, 3.82, 5.12}) do
        local rx, rz = cos(angle), sin(angle)
        box(1.7*rx, .14, 1.6*rz, .7, .3, 1.2, 'wood', pi/2-angle)
        box(2.4*rx, .07, 2.2*rz, .52, .16, .95, 'wood', pi/2-angle)
    end

    -- Massive ancient tree trunk rising taller
    disc(0, .02, 0, 1.75, 1.55, 1.2, 14, 'wood', 'dark')
    disc(-.08, 1.1, .05, 1.55, 1.4, 1.1, 14, 'wood', 'wood')
    disc(.05, 2.1, -.06, 1.10, 1.0, 1.8, 14, 'wood', 'wood')

    -- 5 Spreading massive boughs (lifted higher for clear visibility)
    box(-2.1, 2.3, -.9, 2.3, .6, .65, 'wood', -.38)
    box(2.1, 2.2, -.85, 2.2, .56, .62, 'wood', .36)
    box(-1.8, 2.7, 1.2, 2.2, .58, .62, 'wood', .48)
    box(1.8, 2.8, 1.3, 2.2, .55, .58, 'wood', -.42)

    -- The southern fork carries a skywalk. The dragon lands at the foot of the inn.
    box(0, 2.85, -1.65, .52, .40, 1.55, 'wood')
    disc(0, .06, -4.15, .62, .54, .16, 16, 'stone', 'dark')
    box(0, .22, -4.15, .40, .035, .4, 'bronze', pi/4)
    box(0, .14, -3.39, .42, .08, 1.16, 'wood')

    -- Gatehouse, recessed guest windows and the southern balcony.
    roof(0,.65,-1.43,.78,.43,.28)
    for _,x in ipairs({-.43,.43}) do box(x,.16,-1.55,.11,.50,.14,'wood') end
    box(0,1.30,-1.18,1.72,.13,.90,'wood')
    box(0,1.42,-.86,1.65,.41,.38,'wood')
    for i=-3,3 do
        if i~=0 then box(i*.21,1.52,-1.07,.14,.21,.06,'lamp') end
    end
    roof(0,1.85,-1.0,1.02,.50,.30)

    -- Treehouses with flared tile roofs and warm glowing windows nestled in forks
    roof(-2.1, 3.05, -.95, .72, .6, .5)
    box(-2.1, 2.65, -.95, 1.1, .45, .9, 'wood')
    box(-2.1, 2.75, -.5, .55, .25, .10, 'lamp') -- warm glowing window

    roof(2.1, 2.95, -.9, .68, .56, .46)
    box(2.1, 2.6, -.9, 1.05, .42, .85, 'wood')
    box(2.1, 2.68, -.44, .5, .22, .10, 'lamp') -- warm glowing window

    roof(-2.1,3.4,-.95,.49,.4,.32)

    -- Connecting wooden walkways
    box(-1.0, 1.9, -1.4, 1.5, .12, .45, 'wood', -.3)
    box(1.0, 1.85, -1.3, 1.5, .12, .45, 'wood', .3)

    -- Hanging amber lanterns under boughs
    box(-1.7, 1.6, -1.15, .24, .36, .24, 'honey')
    box(1.7, 1.55, -1.1, .24, .36, .24, 'honey')
    box(0, 1.45, -1.6, .26, .4, .26, 'honey')

    -- Top arena platform nestled in canopy
    disc(0, 3.8, 0, .84, .84, .14, 16, 'stone', 'chalk')
    box(0, 3.94, 0, .85, .03, .85, 'bronze', pi/4)

    -- Lower & Outer Foliage Tiers: Deep green, moss & pine (lush, sprawling canopy skirt)
    local function greenClump(cx, cy, cz, r, seed)
        crown(cx, cy - r*.15, cz, r*.8, 'pine', seed)
        crown(cx, cy, cz, r, 'leaf', seed+2)
        crown(cx - r*.2, cy + r*.3, cz - r*.12, r*.65, 'moss', seed+5)
        for i=1,4 do
            local a = i*1.57 + seed*.3
            box(cx + cos(a)*r*.55, cy + r*.25, cz + sin(a)*r*.5, .34, .26, .34, i%2==0 and 'moss' or 'leaf', a)
        end
    end

    -- Upper & Dome Foliage Tiers: Brilliant golden sunleaf & warm honey (sunlit crown)
    local function goldClump(cx, cy, cz, r, seed)
        crown(cx, cy - r*.18, cz, r*.85, 'honey', seed)
        crown(cx, cy + r*.1, cz, r, 'sunleaf', seed+2)
        crown(cx - r*.22, cy + r*.45, cz - r*.15, r*.72, 'sunleaf', seed+5)
        for i=1,5 do
            local a = i*1.25 + seed*.3
            box(cx + cos(a)*r*.58, cy + r*.38, cz + sin(a)*r*.55, .36, .28, .36, i%2==0 and 'sunleaf' or 'honey', a)
        end
    end

    -- LOWER TIER: Sprawling green canopy wings (covering island width)
    greenClump(-3.2, 3.70, -.9, 1.9, 11)
    greenClump(3.2, 3.60, -.8, 1.85, 12)
    greenClump(-2.8, 4.00, 1.4, 1.9, 13)
    greenClump(2.8, 3.90, 1.5, 1.85, 14)
    greenClump(-4.0, 3.20, .1, 1.6, 15)
    greenClump(4.0, 3.10, .1, 1.55, 16)
    greenClump(0, 3.50, 2.8, 1.7, 17)
    greenClump(0, 3.40, -2.5, 1.6, 18)

    -- MID TIER: Transition amber & golden leaf terraces
    goldClump(-2.1, 4.50, -.7, 1.8, 21)
    goldClump(2.1, 4.40, -.6, 1.75, 22)
    goldClump(-1.7, 4.80, 1.1, 1.8, 23)
    goldClump(1.7, 4.70, 1.2, 1.75, 24)

    -- TOP TIER: Grand towering golden-yellow sunlit crown domes
    goldClump(0, 5.20, .1, 2.3, 31)
    goldClump(0, 5.80, 0, 1.9, 32)
    goldClump(-.8, 5.50, -.6, 1.6, 33)
    goldClump(.8, 5.40, -.5, 1.55, 34)

    -- Hanging moss/vine tendrils under the outer leaf fringes
    for _,v in ipairs({{-3.8, 1.5, -.6}, {-2.9, 1.7, -1.8}, {3.8, 1.4, -.5}, {2.9, 1.6, -1.7}, {0, 1.6, 3.4}}) do
        box(v[1], v[2]+1, v[3], .28, .9, .28, 'pine')
        box(v[1], v[2]-.48, v[3], .2, .7, .2, 'moss')
    end
end

function Model.New()
    if #faces==0 then
        island,offsetX,offsetZ='tree',centers.tree[1],centers.tree[2];tree()
        island,offsetX,offsetZ='ruins',centers.ruins[1],centers.ruins[2];ruins()
        island,offsetX,offsetZ='home',centers.home[1],centers.home[2];home()
    end
    return {yaw=-.12,targetYaw=nil,pitch=.46,panX=0,panY=0,groups={},surface={},depth={},screen={}}
end
local function project(v,x,y,z)
    local side=x*v.cy-z*v.sy
    local forward=x*v.sy+z*v.cy
    return width*.5+side*v.scale,height*.5-(y*v.cp+forward*v.sp)*v.scale,y*v.sp-forward*v.cp
end
function Model.Anchor(v,id)
    local c=centers[id]
    local a=anchors[id]
    return project(v,c[1]+a[1],a[2],c[2]+a[3])
end
local function fitMesh(v,limitW,limitH,cellSize,cols,rows)
    v.cy,v.sy,v.cp,v.sp=cos(v.yaw),sin(v.yaw),cos(v.pitch),sin(v.pitch)
    local points=v.screen
    local cy,sy,cp,sp=v.cy,v.sy,v.cp,v.sp
    local x0,x1,y0,y1=width,0,height,0
    for i=1,#vertices do
        local p=vertices[i]
        local x,y,z=p[1],p[2],p[3]
        local forward=x*sy+z*cy
        local screenX=width*.5+(x*cy-z*sy)*scale
        local screenY=height*.5-(y*cp+forward*sp)*scale
        local pt=points[i]
        if not pt then pt={};points[i]=pt end
        pt[1],pt[2],pt[3]=screenX,screenY,y*sp-forward*cp
        if screenX<x0 then x0=screenX end
        if screenX>x1 then x1=screenX end
        if screenY<y0 then y0=screenY end
        if screenY>y1 then y1=screenY end
    end
    local zoom=limitW and min(1,limitW/(x1-x0),limitH/(y1-y0)) or 1
    v.scale=scale*zoom
    v.centerX=width*.5+((x0+x1-width)*.5)*zoom
    v.centerY=height*.5+((y0+y1-height)*.5)*zoom
    -- Keep the camera, anchors and output rectangles in full map coordinates.
    if zoom<1 or cellSize>1 then
        for _,p in ipairs(points) do
            p[1]=(width*.5+(p[1]-width*.5)*zoom)/cellSize
            p[2]=(height*.5+(p[2]-height*.5)*zoom)/cellSize
        end
    end
    -- The post-processing passes only need the projection's clipped bounds.
    local loX=max(0,ceil((width*.5+(x0-width*.5)*zoom)/cellSize-.5))
    local hiX=min(cols-1,floor((width*.5+(x1-width*.5)*zoom)/cellSize-.5))
    local loY=max(0,ceil((height*.5+(y0-height*.5)*zoom)/cellSize-.5))
    local hiY=min(rows-1,floor((height*.5+(y1-height*.5)*zoom)/cellSize-.5))
    v.loX,v.hiX,v.loY,v.hiY=loX,hiX,loY,hiY
end

local empty=-math.huge
local function rasterize(v,cols,rows,targetIsland)
    local points,depth,surface=v.screen,v.depth,v.surface
    local loX,hiX,loY,hiY=v.loX,v.hiX,v.loY,v.hiY
    -- A one-texel empty border makes all four neighbour reads valid. Packing
    -- the fitted region also keeps the depth buffer in Lua's dense array part.
    local stride=hiX-loX+3
    local offset=(1-loY)*stride+2-loX
    v.stride,v.offset=stride,offset
    for k=1,(hiY-loY+3)*stride do depth[k]=empty end

    for i=1,#faces do
        local f=faces[i]
        local owner=f[5]
        if targetIsland and owner~=targetIsland then goto nextFace end
        local a,b,c=points[f[1]],points[f[2]],points[f[3]]
        local ax,ay=a[1],a[2]
        local dx,dy,bx,by=b[1]-ax,b[2]-ay,c[1]-ax,c[2]-ay
        local det=dx*by-dy*bx
        if det<=.00001 then goto nextFace end

        local high,mid,low=a,b,c
        if high[2]>mid[2] then high,mid=mid,high end
        if mid[2]>low[2] then mid,low=low,mid end
        if high[2]>mid[2] then high,mid=mid,high end
        local hx,hy,mx,my,lx,ly=high[1],high[2],mid[1],mid[2],low[1],low[2]
        local top,bottom=ceil(hy-.5),floor(ly-.5)
        if top<0 then top=0 end
        if bottom>=rows then bottom=rows-1 end
        if top>bottom then goto nextFace end
        local left,right=ceil(min(hx,mx,lx)-.5),floor(max(hx,mx,lx)-.5)
        if left<0 then left=0 end
        if right>=cols then right=cols-1 end
        if left>right then goto nextFace end

        local long=(lx-hx)/(ly-hy)
        local upper=my>hy and (mx-hx)/(my-hy) or 0
        local lower=ly>my and (lx-mx)/(ly-my) or 0
        local az=a[3]
        local dz,ez=b[3]-az,c[3]-az
        local dzdx=(dz*by-ez*dy)/det
        local dzdy=(ez*dx-dz*bx)/det
        for y=top,bottom do
            local sample=y+.5
            local xA=hx+(sample-hy)*long
            local xB=sample<my and hx+(sample-hy)*upper or mx+(sample-my)*lower
            if xA>xB then xA,xB=xB,xA end
            local first,last=ceil(xA-.5000001),floor(xB-.4999999)
            if first<left then first=left end
            if last>right then last=right end
            if first<=last then
                local z=az+(first+.5-ax)*dzdx+(sample-ay)*dzdy
                local row=y*stride+offset
                for key=row+first,row+last do
                    if z>depth[key] then depth[key],surface[key]=z,f end
                    z=z+dzdx
                end
            end
        end
        ::nextFace::
    end
end

local function groupSpans(v,cellSize)
    local depth,surface=v.depth,v.surface
    local stride,offset=v.stride,v.offset
    local loX,hiX=v.loX,v.hiX
    -- Ink and picking read the same winning face. Merge runs as soon as
    -- their final (outlined) colour is known, tracking vertical joins by x.
    local gap=1.35*cellSize
    local groups,previousRect,previousInk={},{},{}
    for y=v.loY,v.hiY do
        local row=y*stride+offset
        local top=y*cellSize
        local start,active=loX,nil
        for x=loX,hiX+1 do
            local k=row+x
            local z=depth[k]
            local ink
            if z~=empty then
                local right,below=depth[k+1],depth[k+stride]
                if depth[k-1]==empty or depth[k-stride]==empty or z-right>gap or z-below>gap then
                    ink=outline
                else
                    ink=surface[k][4]
                end
            end
            if ink~=active then
                if active then
                    local w=(x-start)*cellSize
                    local rect=previousRect[start]
                    if previousInk[start]==active and rect[3]==w and rect[2]+rect[4]==top then
                        rect[4]=rect[4]+cellSize
                    else
                        rect={start*cellSize,top,w,cellSize}
                        local group=groups[active]
                        if not group then group={};groups[active]=group end
                        group[#group+1]=rect
                        previousRect[start],previousInk[start]=rect,active
                    end
                end
                start,active=x,ink
            end
        end
    end
    v.groups=groups
end

function Model.Update(v,limitW,limitH,cellSize,targetIsland)
    cellSize=cellSize or 1
    if v.lastYaw==v.yaw and v.lastPitch==v.pitch and v.limitW==limitW and v.limitH==limitH and v.cellSize==cellSize and v.lastIsland==targetIsland then return end
    v.cellSize=cellSize
    v.lastIsland=targetIsland
    local cols,rows=width//cellSize,height//cellSize
    v.limitW,v.limitH=limitW,limitH
    v.lastYaw,v.lastPitch=v.yaw,v.pitch
    fitMesh(v,limitW,limitH,cellSize,cols,rows)
    rasterize(v,cols,rows,targetIsland)
    groupSpans(v,cellSize)
end
function Model.Pick(v,x,y)
    x,y=floor(x),floor(y)
    if x>=0 and x<width and y>=0 and y<height and v.cellSize then
        local col,row=x//v.cellSize,y//v.cellSize
        if col>=v.loX and col<=v.hiX and row>=v.loY and row<=v.hiY then
            local k=row*v.stride+v.offset+col
            if v.depth[k]~=empty then return v.surface[k][5] end
        end
    end
end
return Model
