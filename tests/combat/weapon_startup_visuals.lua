package.path='scripts/?.lua;tests/combat/?.lua;'..package.path
require('weapon_mock')
local Rig=require('combat.WeaponRig')

local timeline={}
local function Entry(name, uploadCount, completionKey)
    local visual={remaining=uploadCount}
    return {
        mesh={alpha=0},
        authoredVisual=visual,
        authored={
            Step=function(model)
                timeline[#timeline+1]=name
                model.remaining=model.remaining-1
                if model.remaining==0 then model[completionKey]=true end
                return model[completionKey] or false
            end,
            SetVisible=function(_, visible) assert(not visible) end,
        },
    }
end

local rig=setmetatable({
    entries={sword=Entry('sword',2,'ready'),bow=Entry('bow',3,'complete')},
    SyncEquipmentModels=function() timeline[#timeline+1]='equip' end,
},Rig)

local function Checkpoint(force)
    assert(force==true)
    timeline[#timeline+1]='checkpoint'
end

rig:PrepareInitialVisuals(Checkpoint)
assert(table.concat(timeline,',')=='equip,checkpoint,sword,checkpoint,sword,checkpoint,bow,checkpoint,bow,checkpoint,bow')
assert(rig.entries.sword.authoredVisual.ready and rig.entries.bow.authoredVisual.complete)
rig:PrepareInitialVisuals(Checkpoint)
assert(#timeline==12 and timeline[12]=='equip','completed geometry must not upload again')
print('PASS startup equipment uploads stay hidden and yield before each slice')
