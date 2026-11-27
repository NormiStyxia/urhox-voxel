-- Recipes are authored in 1/32 m. Frame boxes rasterize on 1/16 m;
-- relief, hardware, upholstery and other trim have their own 1/32 m grid.
local Brush=require('ruins.VoxelBrush')
local P=require('ruins.RuinsPalette').P
local metal=require('ruins.WarmLights').PALETTE
local F={items={},byId={}}
local oak,amber,cedar,post,oakZ=150,151,152,157,158
local iron,brass,coal=metal.IRON,metal.BRASS,metal.EMBER
local linen,navy=249,250
local ash,cap,base=P.HOME_ASHLAR,P.HOME_COPING,P.HOME_PLINTH

function F.Setup(world)
    for _,c in ipairs({{linen,.87,.81,.68},{navy,.18,.24,.34}}) do
        world:SetPaletteEntry(c[1],Color(c[2],c[3],c[4]),50)
        world:SetPaletteEntryPBR(c[1],.96,0,.20,Color(0,0,0,0))
    end
end

local function recipe(id,name,group,draw)
    local r={id=id,name=name,group=group,parts={},min={0,0,0},max={0,0,0}}
    local function part(step,kind,material,x,y,z,X,Y,Z,fn)
        local layer=r.parts[step]
        if not layer then
            layer={min={x,y,z},max={X,Y,Z},shapes={}}
            r.parts[step]=layer
        end
        for i,v in ipairs({x,y,z}) do
            local low=math.floor(v/step)*step
            layer.min[i]=math.min(layer.min[i],low)
            r.min[i]=math.min(r.min[i],low/32)
        end
        for i,v in ipairs({X,Y,Z}) do
            local high=math.ceil(v/step)*step
            layer.max[i]=math.max(layer.max[i],high)
            r.max[i]=math.max(r.max[i],high/32)
        end
        layer.shapes[#layer.shapes+1]={kind,material,x,y,z,X,Y,Z,fn}
    end
    local function box(mat,x,y,z,X,Y,Z) part(2,'box',mat,x,y,z,X,Y,Z) end
    local function trim(mat,x,y,z,X,Y,Z) part(1,'box',mat,x,y,z,X,Y,Z) end
    local function shape(step,mat,x,y,z,X,Y,Z,fn) part(step,'shape',mat,x,y,z,X,Y,Z,fn) end
    draw(box,trim,shape)
    F.items[#F.items+1]=r
    F.byId[id]=r
end

local function legs(box,x,z,h,w)
    for _,i in ipairs({-x,x-w}) do for _,k in ipairs({-z,z-w}) do
        box(post,i,0,k,i+w,h,k+w)
    end end
end
local function disc(shape,step,mat,x,z,r,y,h,inner)
    shape(step,mat,x-r,y,z-r,x+r,y+h,z+r,function(a,_,b)
        local d=(a-x)^2+(b-z)^2
        return d<=r*r and d>=(inner or 0)^2
    end)
end
local function planks(box,x,z,y,n,w,depth)
    for i=0,n-1 do
        box(i%3==1 and amber or oak,x,y,z+i*w,x+depth,y+2,z+(i+1)*w)
    end
end
local function course(box,x,X,z,Z,y,row)
    local start=x-(row%2)*6
    for a=start,X-1,14 do
        local left,right=math.max(x,a),math.min(X,a+14)
        local stone=(((a-start)//14+row)%3==0) and cap or ash
        box(stone,left,y,z,right,y+6,Z)
    end
end
local function rails(box,x,z,h)
    legs(box,x,z,h,4)
    box(cedar,-x,h-6,-z,x,h-2,-z+2)
    box(cedar,-x,h-6,z-2,x,h-2,z)
    box(oakZ,-x,h-6,-z,-x+2,h-2,z)
    box(oakZ,x-2,h-6,-z,x,h-2,z)
end
local function pull(trim,x,y,z)
    trim(brass,x-3,y-1,z,x-2,y+2,z+2)
    trim(brass,x+2,y-1,z,x+3,y+2,z+2)
    trim(brass,x-3,y-1,z-1,x+3,y,z)
end

recipe('bed_single','单人软垫木床','室内',function(box,trim)
    legs(box,16,32,12,4)
    box(cedar,-16,8,-32,16,12,32)
    box(oak,-12,12,28,12,26,32)
    -- Stepped arch across the board, framed by the two end posts.
    for _,p in ipairs({{-12,-8,26},{-8,-4,27},{-4,4,28},{4,8,27},{8,12,26}}) do
        if p[3]>26 then trim(oak,p[1],26,28,p[2],p[3],32) end
        trim(amber,p[1],p[3],27,p[2],p[3]+2,32)
    end
    for _,x in ipairs({-16,12}) do
        box(post,x,12,28,x+4,30,32)
        trim(cedar,x,30,27,x+4,31,32)
        trim(amber,x+1,31,28,x+3,32,31)
    end
    box(linen,-14,12,-30,14,18,28)
    trim(navy,-15,18,-29,15,20,8)
    trim(navy,-15,13,-29,-14,18,8)
    trim(navy,14,13,-29,15,18,8)
    for _,z in ipairs({-26,-23,3,6}) do trim(linen,-15,20,z,15,21,z+1) end
    box(linen,-10,18,14,10,22,24)
    trim(linen,-9,22,15,9,23,23)
end)
recipe('desk_study','雕花小书桌','室内',function(box,trim)
    rails(box,23,12,24)
    planks(box,-26,-14,24,4,7,52)
    for _,x in ipairs({-21,19}) do
        for _,z in ipairs({-11,9}) do trim(amber,x-2,3,z-2,x+3,5,z+3) end
    end
    box(cedar,-18,16,-12,18,24,8)
    for _,x in ipairs({-9,9}) do
        trim(oak,x-8,17,-13,x+8,23,-12)
        pull(trim,x,20,-15)
    end
    for x=-22,22,4 do trim(amber,x,23,-15,x+2,25,-14) end
    -- Folded leather cover under two separate parchment leaves.
    trim(navy,8,26,2,21,27,10)
    trim(linen,9,27,3,14,28,9)
    trim(linen,15,27,3,20,28,9)
    trim(linen,11,28,3,14,29,9)
    trim(linen,15,28,3,18,29,9)
    trim(P.HOME_CLAY,14,26,1,15,28,10)
end)
recipe('chair_wood','靠背木椅','室内',function(box,trim)
    rails(box,9,9,16)
    planks(box,-10,-10,16,4,5,20)
    for _,x in ipairs({-9,7}) do box(post,x,16,7,x+2,36,11) end
    box(oak,-10,32,8,10,36,10)
    for x=-5,5,5 do trim(amber,x-1,18,8,x+1,32,10) end
    trim(cedar,-10,36,8,10,37,10)
end)
recipe('bookshelf','多层木书架','室内',function(box,trim)
    box(cedar,-22,0,-8,22,4,8)
    for _,x in ipairs({-22,18}) do box(post,x,4,-8,x+4,60,8) end
    box(oak,-18,4,6,18,60,8)
    for _,y in ipairs({4,22,40,58}) do box(oak,-22,y,-8,22,y+2,8) end
    box(amber,-24,60,-10,24,64,10)
    local colors={navy,P.HOME_CLAY,cedar,P.LEAF_C,linen}
    for row=0,2 do for i=0,6 do
        local x,y=-17+i*5,6+row*18
        local height=9+(i*3+row)%6
        trim(colors[(i+row*2)%5+1],x,y,-6,x+4,y+height,5)
        trim(brass,x,y+height-3,-7,x+4,y+height-2,-6)
    end end
end)
local function hearth(box,trim,grill)
    -- The grill reserves its right-hand bay for the cantilevered worktop.
    local right=grill and 6 or 20
    box(base,-22,0,-14,right+2,4,14)
    for row=0,3 do
        local y=4+row*6
        course(box,-20,right,8,14,y,row)
        course(box,-20,-14,-10,8,y,row)
        course(box,right-6,right,-10,8,y,row)
    end
    if grill then
        trim(iron,-15,26,-9,1,27,-8)
        for x=-14,-2,3 do trim(iron,x,27,-9,x+1,28,9) end
        for _,x in ipairs({-20,0}) do box(cap,x,28,-12,x+6,30,14) end
        box(ash,-14,28,8,0,32,14)
        for _,z in ipairs({-6,6}) do
            box(cedar,6,24,z,12,26,z+2)
            box(oak,6,26,z,20,28,z+2)
        end
        for i=0,2 do box(i==1 and amber or oak,6,28,-10+i*6,22,30,-4+i*6) end
        for _,z in ipairs({-5,7}) do trim(brass,8,30,z,9,31,z+1) end
        trim(iron,-19,19,-12,-17,23,-10)
        trim(iron,-19,18,-14,-17,20,-11)
        trim(iron,-19,20,-14,-17,22,-13)
    else
        course(box,-20,20,-10,-4,22,1)
        box(cap,-22,28,-10,22,30,14)
        box(oak,-24,30,-14,24,32,16)
        -- Inset solid core shows through the one-cell mortar joints.
        for row=0,2 do
            local half=16-row*3
            local front=-2+row*2
            local y=32+row*5
            trim(base,1-half,y,front+1,half-1,y+5,12)
            local seam=row%2==0 and -3 or 5
            trim(ash,-half,y+1,front,seam,y+5,front+1)
            trim(cap,seam+1,y+1,front,half,y+5,front+1)
            for _,x in ipairs({-half,half-1}) do
                trim(ash,x,y+1,front+1,x+1,y+5,12)
            end
        end
        box(cap,-12,48,0,12,50,14)
        trim(base,-9,47,3,9,48,12)
        -- Little rolled chart with a brass clasp on the projecting mantel.
        trim(linen,-17,32,-10,-7,34,-6)
        trim(linen,-16,34,-9,-8,35,-7)
        trim(brass,-13,34,-10,-11,35,-6)
    end
    local fireRight=right-8
    for _,z in ipairs({-4,2}) do box(metal.LOG,-12,4,z,fireRight,7,z+4) end
    for i=0,(grill and 2 or 4) do
        local x,z=(grill and -13 or -10)+i*4,-3+(i*5)%7
        local tip=10+(i*3)%7
        trim(coal,x,7,z,x+4,8,z+3)
        trim(154,x,8,z,x+3,tip,z+2)
        trim(155,x+1,8,z-1,x+3,tip-1,z)
        trim(154,x+1,tip,z,x+2,tip+2,z+1)
    end
end
recipe('fireplace','室内暖火小壁炉','室内',function(b,t) hearth(b,t,false) end)
recipe('table_dining','原木长桌','室内',function(box,trim)
    rails(box,36,14,26)
    planks(box,-40,-16,26,4,8,80)
    box(cedar,-34,8,-2,34,12,2)
    for _,x in ipairs({-32,30}) do
        box(oakZ,x,6,-12,x+2,12,12)
        for _,z in ipairs({-14,13}) do trim(brass,x,20,z,x+2,22,z+1) end
    end
end)
recipe('stool_round','矮木圆凳','室内',function(box,trim,shape)
    for _,p in ipairs({{-4,-4},{4,-2},{-4,4}}) do box(post,p[1],0,p[2],p[1]+2,12,p[2]+2) end
    disc(shape,1,cedar,.5,.5,6,12,1)
    disc(shape,1,oak,.5,.5,6.5,13,1)
    disc(shape,1,linen,.5,.5,5.5,14,1)
end)
recipe('nightstand','烛台床头柜','室内',function(box,trim,shape)
    legs(box,10,8,6,4)
    box(cedar,-10,4,-8,10,23,8)
    box(oak,-12,22,-10,12,24,10)
    for _,y in ipairs({6,14}) do trim(amber,-8,y,-9,8,y+6,-8);pull(trim,0,y+3,-11) end
    disc(shape,1,brass,2,1,5,24,1)
    trim(brass,1,25,0,4,29,3)
    trim(metal.WAX,0,29,-1,5,36,4)
    trim(155,2,36,1,4,39,3)
end)
recipe('weapon_rack','墙面武器挂架','室内',function(box,trim)
    for _,y in ipairs({3,18}) do box(oak,-24,y,2,24,y+4,6) end
    for _,x in ipairs({-18,0,18}) do
        box(post,x-2,0,1,x+2,24,5)
        trim(iron,x-2,11,-5,x+2,13,1)
        trim(brass,x-2,13,-5,x+2,17,-3)
        trim(brass,x-1,20,0,x+1,22,1)
    end
end)
recipe('carpet_weave','编织流苏地毯','室内',function(_,trim,shape)
    trim(navy,-24,0,-36,24,1,36)
    shape(1,linen,-23,1,-35,23,2,35,function(x,_,z)
        return math.abs(x)>21 or math.abs(z)>33 or math.floor(math.abs(x)+math.abs(z))%12==5
    end)
    for x=-23,23,3 do
        trim(linen,x,0,-39,x+1,1,-36)
        trim(linen,x,0,36,x+1,1,39)
    end
end)
recipe('bench_garden','庭院靠背长椅','室外',function(box,trim)
    rails(box,27,9,14)
    planks(box,-30,-10,14,4,5,60)
    for _,x in ipairs({-26,22}) do
        box(post,x,14,8,x+4,36,12)
        box(post,x,14,-8,x+4,24,-4)
        box(oakZ,x-2,24,-10,x+6,26,10)
    end
    for _,y in ipairs({23,30}) do box(oak,-30,y,6,30,y+4,8) end
    for _,x in ipairs({-24,24}) do for _,y in ipairs({24,31}) do trim(brass,x,y,5,x+2,y+2,6) end end
end)
recipe('stone_well','辘轳石井','室外',function(box,trim,shape)
    for row=0,3 do
        shape(2,ash,-22,row*6,-22,22,row*6+6,22,function(x,y,z)
            local r=x*x+z*z
            if r<14^2 or r>22^2 then return false end
            local joint=math.atan(z,x)*6/math.pi+row*.5
            if r>20^2 and (joint%1<.09 or (y-row*6<2 and row>0)) then return false end
            return math.floor(joint)%3==0 and base or ash
        end)
    end
    disc(shape,2,cap,0,0,24,24,4,14)
    for _,x in ipairs({-20,16}) do box(post,x,28,-2,x+4,54,2) end
    box(oak,-22,50,-2,26,54,2)
    box(cedar,-8,48,-4,8,56,4)
    for x=-6,6,3 do trim(linen,x,48,-5,x+1,55,-4) end
    trim(linen,0,19,-4,1,49,-3)
    disc(shape,1,oak,0,-3,5,12,7,3)
    disc(shape,1,iron,0,-3,5,17,1,3)
    trim(iron,24,44,-1,26,52,1)
    trim(amber,26,44,-1,31,47,2)
end)
recipe('pergola','庭院藤架','室外',function(box,trim)
    legs(box,42,30,78,6)
    for _,z in ipairs({-32,26}) do box(oak,-48,76,z,48,82,z+6) end
    for x=-42,42,12 do box(oakZ,x-2,82,-38,x+2,86,38) end
    for _,z in ipairs({-26,0,26}) do trim(amber,-46,86,z,46,88,z+2) end
    for i=0,17 do
        local x,z=-43+i*5,-27+(i%3)*3
        trim(P.LEAF_C,x,84,z-6,x+6,86,z-4)
        trim(i%2==0 and P.LEAF_A or P.LEAF_B,x,77-i%5,-35,x+4,84,-32)
        if i%4==0 then trim(P.FLOWER_B,x+1,74-i%5,-35,x+3,77-i%5,-33) end
    end
    for i=0,11 do
        local x=-41+(i%4)*2
        trim(P.LEAF_C,x,8+i*6,-32,x+2,15+i*6,-30)
        trim(P.LEAF_A,x-3,11+i*6,-34,x+1,14+i*6,-31)
    end
end)
recipe('lamppost','铸铁暖光路灯','室外',function(box,trim,shape)
    disc(shape,2,base,0,0,9,0,4)
    disc(shape,2,iron,0,0,7,4,6)
    box(iron,-2,10,-2,2,65,2)
    for _,y in ipairs({13,54,60}) do disc(shape,1,brass,0,0,3,y,2) end
    box(iron,-7,64,-7,7,66,7)
    box(155,-4,66,-4,4,79,4)
    for _,x in ipairs({-6,5}) do for _,z in ipairs({-6,5}) do trim(iron,x,66,z,x+1,80,z+1) end end
    for _,y in ipairs({68,76}) do
        for _,z in ipairs({-6,5}) do trim(brass,-5,y,z,5,y+1,z+1) end
        for _,x in ipairs({-6,5}) do trim(brass,x,y,-5,x+1,y+1,5) end
    end
    for i=0,1 do box(iron,-8+3*i,80+2*i,-8+3*i,8-3*i,82+2*i,8-3*i) end
    -- Wrought loop stands clear of the roof, with daylight under the finial.
    trim(iron,-3,84,-1,3,85,1)
    for _,x in ipairs({-4,2}) do
        trim(iron,x,85,-1,x+2,86,1)
        trim(iron,x,90,-1,x+2,91,1)
    end
    for _,x in ipairs({-4,3}) do trim(iron,x,86,-1,x+1,90,1) end
    trim(iron,-3,91,-1,3,92,1)
    trim(brass,-1,92,-1,1,95,1)
end)
recipe('woodpile','柴垛与劈柴墩','室外',function(box,trim,shape)
    for _,z in ipairs({-10,8}) do box(cedar,-25,0,z,10,4,z+4) end
    for row=0,2 do for j=0,2-row do
        local x,y=-20+row*5+j*10,9+row*8
        shape(2,oakZ,x-5,y-5,-15,x+5,y+5,15,function(a,b) return (a-x)^2+(b-y)^2<25 end)
        shape(1,amber,x-4,y-4,-16,x+4,y+4,-15,function(a,b) return (a-x)^2+(b-y)^2<16 end)
    end end
    disc(shape,2,post,19,0,10,0,14)
    disc(shape,1,amber,19,0,9,14,1)
    trim(iron,17,15,-4,19,20,2);trim(cedar,18,19,0,20,21,12)
end)
recipe('planter_box','野花石槽','室外',function(box,trim)
    box(base,-22,0,-8,22,4,8)
    box(ash,-24,4,-8,24,14,10)
    box(P.DIRT_B,-22,14,-6,22,16,8)
    for _,z in ipairs({-9,8}) do trim(cap,-25,14,z,25,17,z+3) end
    for _,x in ipairs({-25,22}) do trim(cap,x,14,-6,x+3,17,8) end
    local flowers={
        {-18,1,24,P.FLOWER_B},{-13,4,28,P.FLOWER_W},{-12,-3,20,P.FLOWER_Y},
        {-4,-2,24,P.FLOWER_W},{-1,4,20,P.FLOWER_Y},
        {8,2,28,P.FLOWER_B},{13,-3,20,P.FLOWER_W},{17,4,24,P.FLOWER_Y},
    }
    for _,flower in ipairs(flowers) do
        local x,z,y,color=table.unpack(flower)
        trim(P.LEAF_C,x,16,z,x+1,y,z+1)
        trim(P.LEAF_A,x-2,y-4,z,x,y-2,z+2)
        trim(color,x-2,y,z,x+3,y+1,z+1);trim(color,x,y,z-2,x+1,y+1,z+3)
        trim(P.FLOWER_Y,x,y+1,z,x+1,y+2,z+1)
    end
    for _,vine in ipairs({{-16,7},{9,9}}) do
        local x,tip=vine[1],vine[2]
        trim(P.LEAF_C,x,16,-6,x+1,18,-4)
        trim(P.LEAF_C,x,17,-10,x+1,18,-6)
        trim(P.LEAF_C,x,tip,-10,x+1,17,-9)
        trim(P.LEAF_A,x-2,14,-11,x,16,-9)
        trim(P.LEAF_B,x+1,tip+2,-11,x+4,tip+4,-9)
        trim(P.LEAF_A,x-1,tip-1,-11,x+1,tip+1,-10)
    end
end)
recipe('table_parasol','庭院遮阳伞桌','室外',function(box,trim,shape)
    disc(shape,2,base,0,0,9,0,4)
    box(post,-2,4,-2,2,74,2)
    disc(shape,2,oak,0,0,22,24,4)
    for i=0,5 do
        local r=40-i*6
        shape(2,linen,-r,68+i*2,-r,r,70+i*2,r,function(x,_,z)
            local d=x*x+z*z
            if d>r*r or (i<5 and d<(r-6)^2) then return false end
            return math.floor(math.atan(z,x)*4/math.pi)%2==0 and linen or navy
        end)
    end
    trim(brass,-2,80,-2,2,84,2)
end)
recipe('pier_bollard','岸边跳板与系缆桩','室外',function(box,trim,shape)
    legs(box,18,24,6,6)
    planks(box,-20,-27,6,9,6,40)
    disc(shape,2,post,12,16,6,8,28)
    disc(shape,1,cedar,12,16,7,36,3)
    for y=22,30,3 do disc(shape,1,linen,12,16,7,y,2,5.8) end
    for _,x in ipairs({-16,14}) do for z=-22,23,12 do trim(iron,x,8,z,x+2,9,z+2) end end
end)
recipe('outdoor_grill','户外烹饪灶台','室外',function(b,t) hearth(b,t,true) end)
recipe('stone_lantern','遗迹符文石灯笼','室外',function(box,trim,shape)
    disc(shape,2,base,0,0,13,0,4)
    disc(shape,2,cap,0,0,9,4,4)
    box(ash,-4,8,-4,4,24,4);box(cap,-11,24,-11,11,28,11)
    for _,x in ipairs({-8,6}) do for _,z in ipairs({-8,6}) do box(ash,x,28,z,x+2,40,z+2) end end
    box(P.RUNE_BLUE,-4,28,-4,4,38,4)
    for i=0,3 do box(i%2==0 and base or ash,-14+3*i,40+2*i,-14+3*i,14-3*i,42+2*i,14-3*i) end
    trim(cap,-2,48,-2,2,52,2)
    trim(P.RUNE_BLUE,-1,14,-5,1,20,-4);trim(P.RUNE_BLUE,-3,18,-5,0,19,-4)
end)

-- Bounds are calculated from the actual recipes, including the projecting crank,
-- finials and fringe. Each object owns at most two tightly bounded volumes.
function F.Build(world,id,position,yaw,previewMaterial)
    local r=assert(F.byId[id])
    local volumes={}
    local ok,err=pcall(function()
        for _,step in ipairs({2,1}) do
            local layer=r.parts[step]
            if layer then
                local lo,hi={},{}
                for i=1,3 do lo[i],hi[i]=layer.min[i]/32,layer.max[i]/32 end
                local b=Brush.New(world,{origin=position,yaw=yaw,size=step/32,min=lo,max=hi,name=id})
                volumes[#volumes+1]=b.volume
                for _,s in ipairs(layer.shapes) do
                    local mat=s[2]
                    if yaw%180==90 then
                        mat=({[oak]=oakZ,[amber]=oakZ,[cedar]=159,[oakZ]=oak,[159]=cedar})[mat] or mat
                    end
                    if s[1]=='box' then b:Box(s[3]/32,s[4]/32,s[5]/32,s[6]/32,s[7]/32,s[8]/32,mat)
                    else
                        b:Shape(s[3]/32,s[4]/32,s[5]/32,s[6]/32,s[7]/32,s[8]/32,function(x,y,z)
                            local value=s[9](x*32,y*32,z*32)
                            if value then return type(value)=='number' and value or mat end
                        end)
                    end
                end
                assert(b:Finish({material=previewMaterial,masonry='homeMasonry',visual=previewMaterial~=nil}))
                local node=b.volume:GetNode()
                node.name='Furniture_'..id
                if previewMaterial then b.volume.collisionLayer=0 end
                for _,kind in ipairs({'StaticModel','CustomGeometry'}) do
                    for _,mesh in ipairs(node:GetComponents(kind,true)) do mesh.castShadows=not previewMaterial end
                end
            end
        end
    end)
    if not ok then F.Remove(world,volumes);error(err,0) end
    return volumes
end

function F.Remove(world,volumes)
    for _,v in ipairs(volumes) do world:RemoveVolume(v) end
end
return F
