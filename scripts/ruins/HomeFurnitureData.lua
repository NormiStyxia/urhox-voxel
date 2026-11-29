-- This catalog is shared by the scene and the weapon save without loading voxel code.
local M={items={},byId={},STEP=.25,LIMIT=128}

local function recipe(id,name,group,cost)
    local item={id=id,name=name,group=group,cost=cost}
    M.items[#M.items+1]=item
    M.byId[id]=item
end

-- The order is also used in saved layouts. Append new entries at the end.
local indoor,outdoor='室内','室外'
recipe('bed_single','单人软垫木床',indoor,{{id='timber',count=3},{id='amber_silk',count=1}})
recipe('desk_study','雕花小书桌',indoor,{{id='timber',count=3},{id='wood_resin',count=1}})
recipe('chair_wood','靠背木椅',indoor,{{id='timber',count=2}})
recipe('bookshelf','多层木书架',indoor,{{id='timber',count=4}})
recipe('fireplace','室内暖火小壁炉',indoor,{{id='stone',count=3},{id='timber',count=1}})
recipe('table_dining','原木长桌',indoor,{{id='timber',count=4}})
recipe('stool_round','矮木圆凳',indoor,{{id='timber',count=1}})
recipe('nightstand','烛台床头柜',indoor,{{id='timber',count=2},{id='wood_resin',count=1}})
recipe('weapon_rack','墙面武器挂架',indoor,{{id='timber',count=2},{id='ore',count=1}})
recipe('carpet_weave','编织流苏地毯',indoor,{{id='amber_silk',count=1}})
recipe('bench_garden','庭院靠背长椅',outdoor,{{id='timber',count=3}})
recipe('stone_well','辘轳石井',outdoor,{{id='stone',count=4},{id='timber',count=2}})
recipe('pergola','庭院藤架',outdoor,{{id='timber',count=5},{id='wood_resin',count=1}})
recipe('lamppost','铸铁暖光路灯',outdoor,{{id='ore',count=1},{id='crystal_ore',count=1}})
recipe('woodpile','柴垛与劈柴墩',outdoor,{{id='timber',count=2}})
recipe('planter_box','野花石槽',outdoor,{{id='stone',count=2}})
recipe('table_parasol','庭院遮阳伞桌',outdoor,{{id='timber',count=3},{id='amber_silk',count=1}})
recipe('pier_bollard','岸边跳板与系缆桩',outdoor,{{id='timber',count=4}})
recipe('outdoor_grill','户外烹饪灶台',outdoor,{{id='stone',count=3},{id='timber',count=1},{id='ore',count=1}})
recipe('stone_lantern','遗迹符文石灯笼',outdoor,{{id='stone',count=2},{id='crystal_ore',count=1}})

local index={}
for i,item in ipairs(M.items) do index[item.id]=i end

function M.Snap(n) return math.floor(n/M.STEP+.5)*M.STEP end

local function finite(x) return type(x)=='number' and x==x and math.abs(x)<math.huge end
function M.Valid(r)
    return type(r)=='table' and M.byId[r.id] and finite(r.x) and finite(r.y) and finite(r.z)
        and finite(r.yaw) and r.yaw>=0 and r.yaw<360 and r.yaw%90==0
        and math.abs(r.x)<=35 and math.abs(r.z)<=28 and r.y>=-.5 and r.y<=14
        and r.x==M.Snap(r.x) and r.z==M.Snap(r.z)
end

function M.Copy(r) return {id=r.id,x=r.x,y=r.y,z=r.z,yaw=r.yaw} end

local function arraySize(rows,limit)
    if type(rows)~='table' then return end
    local count,last=0,0
    for k in pairs(rows) do
        if type(k)~='number' or k%1~=0 or k<1 or k>limit then return end
        count,last=count+1,math.max(last,k)
    end
    if count==last then return count end
end

function M.CopyLayout(rows)
    local count=arraySize(rows,M.LIMIT)
    if not count then return end
    local result={}
    for i=1,count do
        local r=rows[i]
        if not M.Valid(r) then return end
        result[i]=M.Copy(r)
    end
    return result
end

function M.SameLayout(a,b)
    if type(b)~='table' or #a~=#b then return false end
    for i,r in ipairs(a) do
        local other=b[i]
        if type(other)~='table' or r.id~=other.id or r.x~=other.x or r.y~=other.y or r.z~=other.z or r.yaw~=other.yaw then
            return false
        end
    end
    return true
end

-- Persist five values per row to leave room for the other progress fields.
-- Keep y in metres so legacy layouts retain their exact elevations.
function M.PackLayout(rows)
    local packed={}
    for i,r in ipairs(rows) do
        packed[i]={index[r.id],r.x/M.STEP,r.y,r.z/M.STEP,r.yaw/90}
    end
    return packed
end

function M.UnpackLayout(packed)
    local count=arraySize(packed,M.LIMIT)
    if not count then return end
    local rows={}
    for i=1,count do
        local tuple=packed[i]
        if arraySize(tuple,5)~=5 then return end
        local item=M.items[tuple[1]]
        if not item or not finite(tuple[2]) or not finite(tuple[4]) or not finite(tuple[5]) then return end
        local r={id=item.id,x=tuple[2]*M.STEP,y=tuple[3],z=tuple[4]*M.STEP,yaw=tuple[5]*90}
        if not M.Valid(r) then return end
        rows[i]=r
    end
    return rows
end

return M
