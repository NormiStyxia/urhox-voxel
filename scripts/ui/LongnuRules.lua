-- The companion accepts an exclusion set. Preserve the player's editing intent
-- when two different combinations of category and item rules produce that same set.
local Catalog=require('combat.MaterialCatalog')
local Rules={}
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
    return rule=='deny' or (rule~='allow' and not inherited(s,id))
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
        s.stay=companion.GetMode()==4
        s.pickup,s.assist=companion.pickup,companion.assist
        s.groupSummary=s.groupSummary or {}
        s.groupSummary.basic,s.groupSummary.rare,s.groupSummary.monster=nil,nil,nil
        s.timberAllowed=not current.timber
        s.stoneAllowed=not current.stone
        local count,onlyMonster=0,true
        for _,item in ipairs(Catalog.Items) do
            local blocked=current[item.id]==true
            local category=group[item.id]
            if category then
                local decision=blocked and 'deny' or 'allow'
                local previous=s.groupSummary[category]
                s.groupSummary[category]=previous and previous~=decision and 'mixed' or decision
            end
            if blocked then count=count+1 end
            if blocked~=(group[item.id]~='monster') then onlyMonster=false end
        end
        if count==0 then s.summary='全部拾取'
        elseif count==1 and current.stone then s.summary='已排除普通石料'
        elseif onlyMonster then s.summary='仅怪物素材'
        else s.summary='已排除 '..count..' 项' end
        return s
    end
    return {
        config=read,
        mount=function() return companion.RequestForm('dragon',true) end,
        morphing=function() return companion.morph and companion.morph.active end,
        status=function()
            if companion.morph and companion.morph.active then return '变身中' end
            if companion.GetForm()=='dragon' or companion.GetMode()==4 then return '待命中' end
            if companion.target then return '协战中' end
            if companion.drop then return '拾取中' end
            if companion.pending then return '归队中' end
            return '随行中'
        end,
        cycle=function()
            return companion.SetBehavior(companion.GetMode()~=4,companion.pickup,companion.assist)
        end,
        toggle=function(key)
            if companion.GetMode()==4 then return false end
            if key=='pickup' then return companion.SetBehavior(false,not companion.pickup,companion.assist) end
            if key=='assist' then return companion.SetBehavior(false,companion.pickup,not companion.assist) end
            return false
        end,
        preset=function(key)
            if key=='paused' then
                return companion.SetBehavior(companion.GetMode()==4,false,companion.assist)
            end
            s=baseline(key)
            companion.SetFilter(effective(s))
        end,
        category=function(id,on)
            s.categories[id]=on
            s.preset='custom'
            companion.SetFilter(effective(s))
        end,
        item=function(id,rule)
            if rule=='inherit' then s.items[id]=nil else s.items[id]=rule end
            s.preset='custom'
            companion.SetFilter(effective(s))
        end,
        recall=companion.Recall,
    }
end
return Rules
