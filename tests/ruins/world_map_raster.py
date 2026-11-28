"""Compare with the pre-optimization mesh using python3 tests/ruins/world_map_raster.py.

Run from the repository root. An optional Git revision selects another baseline.
"""
import subprocess
import sys

from lupa.lua54 import LuaRuntime

model_path = "scripts/ui/WorldMapModel.lua"
revision = sys.argv[1] if len(sys.argv) > 1 else "baccb9d"
source = subprocess.check_output(["git", "show", f"{revision}:{model_path}"])
lua = LuaRuntime()
lua.globals().baseline = lua.execute(source)
lua.execute(r"""
local current=dofile('scripts/ui/WorldMapModel.lua')
local frames=120
-- WorldMap.frame on a 380 x 214 scroll at one logical unit per model texel.
local limitW,limitH=334,111

local function pose(view,i)
    local angle=(i-1)*2*math.pi/frames
    view.yaw=-.12+angle
    view.pitch=.60+.36*math.sin(angle)
end

local function benchmark(label,model)
    local view=model.New()
    for i=-6,0 do
        pose(view,i)
        model.Update(view,limitW,limitH)
    end
    collectgarbage('collect')
    local ms,sum={},0
    for i=1,frames do
        pose(view,i)
        local start=os.clock()
        model.Update(view,limitW,limitH)
        ms[i]=(os.clock()-start)*1000
        sum=sum+ms[i]
    end
    table.sort(ms)
    print(('%s: %d frames, %.1f ms CPU total, mean %.2f, p95 %.2f, max %.2f ms'):format(
        label,frames,sum,sum/frames,ms[math.ceil(frames*.95)],ms[frames]))
end

local function image(model,view)
    local pixels={}
    for ink,rects in pairs(view.groups) do
        -- Palette indices may differ because materials are enumerated with pairs().
        local rgb=model.colours[ink]
        local colour=(rgb[1]*256+rgb[2])*256+rgb[3]
        for _,r in ipairs(rects) do
            for y=r[2],r[2]+r[4]-1 do
                local first=y*model.width+r[1]
                for k=first,first+r[3]-1 do pixels[k]=colour end
            end
        end
    end
    return pixels
end

local old,new=baseline.New(),current.New()
local function compare(label,w,h,cell,island)
    baseline.Update(old,w,h,cell,island)
    current.Update(new,w,h,cell,island)
    assert(new.scale==old.scale and new.centerX==old.centerX and new.centerY==old.centerY,label)
    for _,id in ipairs({'tree','ruins','home'}) do
        local x,y=baseline.Anchor(old,id)
        local u,v=current.Anchor(new,id)
        assert(x==u and y==v,label)
    end
    local expected,actual=image(baseline,old),image(current,new)
    for y=0,current.height-1 do
        for x=0,current.width-1 do
            local k=y*current.width+x
            if actual[k]~=expected[k] or current.Pick(new,x,y)~=baseline.Pick(old,x,y) then
                error(('colour or pick mismatch at (%d,%d), case %s'):format(x,y,label))
            end
        end
    end
end

benchmark('baseline',baseline)
benchmark('current',current)
for i=1,frames do
    pose(old,i)
    pose(new,i)
    compare(i,limitW,limitH,1)
end
-- Change fit, sampling and target on the same view, including the transition
-- screen's single-island mode and the return to the complete chart.
for _,id in ipairs({'tree','ruins','home'}) do compare(id,140,100,1,id) end
compare('coarse',220,140,2)
compare('unconstrained',nil,nil,1)
compare('scroll',limitW,limitH,1)
print('PASS every scroll texel, pick and landing anchor matched the reference across 120 poses and 6 resize/filter cases')
""")
