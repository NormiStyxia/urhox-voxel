-- The companion accepts an exclusion set. Preserve the player's editing intent
-- when two different combinations of category and item rules produce that same set.
local Catalog=require('combat.MaterialCatalog')
local Rules={}
local modeIds={'follow','pickup','assist','stay'}
local group={timber='basic',stone='basic',crystal_ore='rare'}
for _,drop in pairs(Catalog.EnemyDrops) do group[drop.id]='monster' end

local function baseline(key)
    return {base=key,preset=key,categories={basic=key~='monster_only',rare=key~='monster_only',monster=true},items={}}
end
local function inherited(s,id)
    if s.base=='exclude_stone' and id=='stone' then return false end
    if group[id] then return s.categories[group[id]] end
    return s.base~='monster_only'
end
local function excluded(s,id)
    local rule=s.items[id]
    return s.base=='paused' or rule=='deny' or (rule~='allow' and not inherited(s,id))
end
local function effective(s)
    local result={}
    for _,item in ipairs(Catalog.Items) do if excluded(s,item.id) then result[item.id]=true end end
    return result
end

function Rules.Bind(companion)
    local s=baseline('all')
    local function read()
        local current=companion.GetFilter()
        for _,item in ipairs(Catalog.Items) do
            local id=item.id
            if excluded(s,id)~=(current[id]==true) then
                -- An external writer replaced the flat set. Rebuild recognizable
                -- presets, or represent its exact contents as single-item rules.
                local first=next(current)
                if not first then s=baseline('all')
                elseif first=='stone' and not next(current,first) then s=baseline('exclude_stone')
                else
                    s=baseline('all')
                    s.preset='custom'
                    for k in pairs(current) do s.items[k]='deny' end
                end
                break
            end
        end
        s.mode=modeIds[companion.GetMode()]
        return s
    end
    return {
        config=read,
        form=companion.GetForm,
        morph=companion.RequestForm,
        status=function()
            if companion.GetForm()=='dragon' then return '真身驻留' end
            if companion.mode==4 then return '原地待命' end
            if companion.target then return '协助中' end
            if companion.drop then return '拾取中' end
            return '待命'
        end,
        mode=function(id)
            for i,key in ipairs(modeIds) do if key==id then return companion.SetMode(i) end end
        end,
        preset=function(key)
            s=baseline(key)
            companion.SetFilter(effective(s))
        end,
        category=function(id,on)
            s.categories[id]=on
            if s.base~='paused' then s.preset='custom' end
            companion.SetFilter(effective(s))
        end,
        item=function(id,rule)
            if rule=='inherit' then s.items[id]=nil else s.items[id]=rule end
            if s.base~='paused' then s.preset='custom' end
            companion.SetFilter(effective(s))
        end,
        recall=companion.Recall,
    }
end
return Rules
