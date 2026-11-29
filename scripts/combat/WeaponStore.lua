-- File/cjson persistence shared by combat, the forge and the backpack.
local Catalog = require("combat.WeaponCatalog")
local Materials = require("combat.MaterialCatalog")
local Furniture = require("ruins.HomeFurnitureData")
local Store = {}
local SAVE_PATH = "weapons-v1.json"
local MAX_SAVE_BYTES = 16384
local FURNITURE_SAVE_VERSION = 4
local MAX_COUNT = 999999
local REWARD_ORE, REWARD_SAND = 3, 2
local CLOUD_KEY = 'weapons_v1'
local webSave
local starters, dropOrder, imprintById, imprintClass = {}, {}, {}, {}
for _,class in ipairs(Catalog.Classes) do
    local byRole={}
    starters[class]=byRole
    for _,item in ipairs(Catalog.Imprints[class]) do
        imprintById[item.id]=item
        imprintClass[item.id]=class
        if byRole[item.role] then dropOrder[#dropOrder+1]={class=class,item=item}
        else byRole[item.role]=item.id end
    end
end
-- Give out the alternate imprints first, two per kill, then the starting types.
for _,class in ipairs(Catalog.Classes) do
    for _,role in ipairs(Catalog.ImprintRoles) do
        dropOrder[#dropOrder+1]={class=class,item=imprintById[starters[class][role]]}
    end
end

local cacheForImprint={}
for key,cache in pairs(Catalog.ImprintCaches) do
    local seal=assert(imprintById[cache.id],'unknown cache imprint: '..cache.id)
    assert(imprintClass[seal.id]==cache.class and not cacheForImprint[seal.id],'invalid imprint cache: '..key)
    cacheForImprint[seal.id]=key
end
for _,seal in pairs(imprintById) do
    assert(Catalog.Tiers[seal.rarity],'invalid imprint rarity: '..seal.id)
end

local function Progress(legacy)
    local progress={ore=legacy and 0 or 3,sand=1,imprintDrops=0,slots={},materials={},trainingClaims={},siteClaims={},treeHarvest={},imprintCaches={},discoveries={},furniture={}}
    for _,class in ipairs(Catalog.Classes) do
        local items=Catalog.Weapons[class]
        local id=items[legacy and #items or 1].id
        local slot={weapon=id,imprints={},levels={[id]=1},counts={},ranks={},failures={}}
        for _,role in ipairs(Catalog.ImprintRoles) do
            local seal=starters[class][role]
            slot.imprints[role]=seal
            slot.counts[seal]=seal=='edge' and 2 or 1
        end
        for _,imprint in ipairs(Catalog.Imprints[class]) do
            local seal=imprint.id
            slot.counts[seal]=slot.counts[seal] or 0
            slot.ranks[seal],slot.failures[seal]=1,0
        end
        progress.slots[class]=slot
    end
    return progress
end

function Store.Default()
    return {version=3,sword=Catalog.DefaultWeapon('sword'),bow=Catalog.DefaultWeapon('bow'),active='sword',progress=Progress(false)}
end

local function Integer(n,lo,hi)
    return type(n)=='number' and n%1==0 and n>=lo and n<=hi
end
local function NowSeconds()
    local ok,v=pcall(os.time)
    return ok and type(v)=='number' and v>=0 and math.floor(v) or 0
end
Store.NowSeconds=NowSeconds

local function TreeStock(saved,now)
    local capacity=Materials.TreeYield.capacity
    if not saved then return capacity,0,0 end
    if saved.readyAt>0 and now>=saved.readyAt then return capacity,0,saved.pending end
    return saved.remaining,saved.readyAt,saved.pending
end

function Store.TreeStock(progress,key)
    local now=NowSeconds()
    local remaining,readyAt,pending=TreeStock(progress.treeHarvest and progress.treeHarvest[key],now)
    return remaining,math.max(0,readyAt-now),pending
end

local function ReadProgress(source)
    if type(source)~='table' or type(source.slots)~='table' or not Integer(source.ore,0,MAX_COUNT)
        or not Integer(source.sand,0,MAX_COUNT) then return nil end
    local cursor=source.imprintDrops
    if cursor==nil then cursor=0 end
    if not Integer(cursor,0,#dropOrder-1) then return nil end
    local result={ore=source.ore,sand=source.sand,imprintDrops=cursor,slots={},materials={},trainingClaims={},siteClaims={},treeHarvest={},imprintCaches={},discoveries={},furniture={}}
    if source.furniture~=nil then
        if type(source.furniture)~='table' then return nil end
        for id,count in pairs(source.furniture) do
            if not Furniture.byId[id] or not Integer(count,0,MAX_COUNT) then return nil end
            if count>0 then result.furniture[id]=count end
        end
    end
    if source.furnitureLayout~=nil then
        result.furnitureLayout=Furniture.CopyLayout(source.furnitureLayout)
        if not result.furnitureLayout then return nil end
    end
    -- Existing v3 saves predate materials. Preserve the equipment even when
    -- an inventory field contains an obsolete or malformed entry.
    if source.discoveries~=nil then
        if type(source.discoveries)~='table' then return nil end
        for _,key in ipairs(Catalog.RuinsDiscoveries) do
            local seen=source.discoveries[key]
            if seen~=nil and type(seen)~='boolean' then return nil end
            if seen then result.discoveries[key]=true end
        end
    end
    if source.imprintCaches~=nil then
        if type(source.imprintCaches)~='table' then return nil end
        for key in pairs(Catalog.ImprintCaches) do
            local opened=source.imprintCaches[key]
            if opened~=nil and type(opened)~='boolean' then return nil end
            if opened then result.imprintCaches[key]=true end
        end
    end
    if type(source.materials)=='table' then
        for id,count in pairs(source.materials) do
            if Materials.IsGathered(id) and Integer(count,1,MAX_COUNT) then result.materials[id]=count end
        end
    end
    if type(source.trainingClaims)=='table' then
        for kind in pairs(Materials.EnemyDrops) do
            if source.trainingClaims[kind]==true then result.trainingClaims[kind]=true end
        end
    end
    if type(source.siteClaims)=='table' then
        local now=NowSeconds()
        local ttl=Materials.SiteRespawnSeconds or 180
        for key,stamp in pairs(source.siteClaims) do
            if Materials.SiteByKey[key]
                and type(stamp)=='number' and stamp%1==0 and stamp>0
                and (now<=0 or (now-stamp)<ttl) then
                result.siteClaims[key]=stamp
            end
        end
    end
    if type(source.treeHarvest)=='table' then
        local now=NowSeconds()
        local capacity=Materials.TreeYield.capacity
        for key,saved in pairs(source.treeHarvest) do
            if Materials.IsTreeSiteKey(key) and type(saved)=='table'
                and Integer(saved.remaining,0,capacity) and Integer(saved.pending,0,MAX_COUNT)
                and Integer(saved.readyAt,0,math.max(now+Materials.TreeYield.respawnSeconds,2147483647))
                and (saved.remaining==0)==(saved.readyAt>0) then
                local remaining,readyAt,pending=TreeStock(saved,now)
                if remaining<capacity or pending>0 then
                    result.treeHarvest[key]={remaining=remaining,readyAt=readyAt,pending=pending}
                end
            end
        end
    end
    for _,class in ipairs(Catalog.Classes) do
        local slot=source.slots[class]
        if type(slot)~='table' or type(slot.levels)~='table' or type(slot.ranks)~='table' or type(slot.failures)~='table' then return nil end
        local copy={weapon=slot.weapon,imprints={},levels={},counts={},ranks={},failures={}}
        for _,item in ipairs(Catalog.Weapons[class]) do
            local level=slot.levels[item.id]
            if level~=nil and not Integer(level,1,Catalog.LevelCap) then return nil end
            copy.levels[item.id]=level
        end
        if not copy.levels[copy.weapon] then return nil end
        local old=slot.imprints==nil and slot.counts==nil
        if not old and (type(slot.imprints)~='table' or type(slot.counts)~='table') then return nil end
        local equipped=old and {} or slot.imprints
        if old and slot.imprint~='' then
            local imprint=Catalog.Find(Catalog.Imprints[class],slot.imprint)
            if not imprint then return nil end
            equipped[imprint.role]=imprint.id
        end
        for _,item in ipairs(Catalog.Imprints[class]) do
            local id=item.id
            local rank,failures=slot.ranks[id],slot.failures[id]
            local count=old and ((rank~=nil) and 1 or 0) or slot.counts[id]
            if old and rank==nil and failures==nil then rank,failures=1,0 end
            if not Integer(count,0,MAX_COUNT) or not Integer(rank,1,3)
                or not Integer(failures,0,rank==3 and 0 or #Catalog.RefineChance[rank]-1) then return nil end
            copy.counts[id],copy.ranks[id],copy.failures[id]=count,rank,failures
        end
        for _,role in ipairs(Catalog.ImprintRoles) do
            local id=equipped[role]
            if old and id==nil then id='' end
            local item=imprintById[id]
            if id~='' and (not item or item.role~=role or (copy.counts[id] or 0)==0) then return nil end
            copy.imprints[role]=id
        end
        result.slots[class]=copy
    end
    return result
end

-- Both shipped formats used the same two legendary appearances. Preserve those
-- items and the approved colours when introducing the inventory.
function Store.Normalize(config,allowLegacy)
    if type(config)~='table' or (config.active~='sword' and config.active~='bow') then return nil end
    local legacy=allowLegacy and (config.version==1 or config.version==2)
    if config.version~=3 and not legacy then return nil end
    local progress=legacy and Progress(true) or ReadProgress(config.progress)
    if not progress then return nil end
    local result={version=3,active=config.active,progress=progress}
    for _,weapon in ipairs({'sword','bow'}) do
        local entry=config[weapon]
        if type(entry)~='table' then return nil end
        if config.version==1 then entry={appearance=Catalog.Definitions[weapon].appearance,colors=entry.colors} end
        result[weapon]=Catalog.CopyAppearance(weapon,entry)
        if not result[weapon] then return nil end
        -- The selected inventory item chooses the authored high-detail visual.
        -- Keep the legacy appearance field for voxel/fallback compilation.
        result[weapon].modelId=progress.slots[weapon].weapon
    end
    return result
end

-- Every collected type keeps one copy, including when it is unequipped.
function Store.FodderCount(slot,id)
    return math.max(0,(slot.counts[id] or 0)-1)
end

function Store.RefineChance(slot,id)
    local rank=slot.ranks[id]
    local odds=Catalog.RefineChance[rank]
    return odds and (slot.counts[id] or 0)>0 and odds[slot.failures[id]+1] or nil
end

-- A quote describes the ore cost and resulting level even when stock is short.
function Store.ForgeQuote(progress,class,action,id,sourceId)
    local weapons=Catalog.Weapons[class]
    if not weapons then return nil,'武器类型不符' end
    local item,tier=Catalog.Find(weapons,id)
    if not item then return nil,'图纸无效' end
    local slot=progress.slots[class]
    local owned=slot.levels[id]
    if action=='craft' then
        if owned then return nil,'已拥有这件武器' end
        local _,equippedTier=Catalog.Find(weapons,slot.weapon)
        local previous=weapons[tier-1]
        if tier>equippedTier+1 and not (previous and slot.levels[previous.id]) then return nil,'请先打造同类上一阶武器' end
        return {cost=Catalog.CraftCost[tier],level=1}
    end
    if action~='smelt' then return nil,'未知锻造方式' end
    local source=weapons[tier-1]
    local level=source and slot.levels[source.id]
    if not level or (sourceId and sourceId~=source.id) then return nil,'只能熔入同类下一阶，需要拥有上一阶武器' end
    if owned and owned>=level then return nil,'目标武器等级已达继承等级' end
    return {source=source,level=level,cost=owned and 0 or Catalog.CraftCost[tier]}
end

-- Operate on a private draft. The panel can stage several edits and save once.
function Store.Edit(config,class,action,id,option,random)
    config=Store.Normalize(config)
    if not config or not Catalog.Weapons[class] then return nil,'装备配置无效' end
    local progress=config.progress
    local slot=progress.slots[class]
    local message
    if action=='select' then
        if not slot.levels[id] then return nil,'尚未打造' end
        slot.weapon=id
    elseif action=='imprint' then
        local item=Catalog.Find(Catalog.Imprints[class],id)
        if not item then return nil,'时印类型不符' end
        if slot.counts[id]==0 then return nil,'尚未获得这枚时印' end
        slot.imprints[item.role]=id
    elseif action=='craft' or action=='smelt' then
        local quote,reason=Store.ForgeQuote(progress,class,action,id,option)
        if not quote then return nil,reason end
        if progress.ore<quote.cost then return nil,'强化矿不足' end
        progress.ore=progress.ore-quote.cost
        slot.levels[id]=quote.level
        if quote.source then
            local source=quote.source.id
            slot.levels[source]=nil
            if slot.weapon==source then slot.weapon=id end
        end
    elseif action=='level' then
        id=id or slot.weapon
        local level=slot.levels[id]
        if not level then return nil,'尚未打造' end
        if level>=Catalog.LevelCap then return nil,'武器已满级' end
        if progress.ore<level then return nil,'强化矿不足' end
        progress.ore=progress.ore-level
        slot.levels[id]=level+1
    elseif action=='refine' then
        local chance=Store.RefineChance(slot,id)
        if not chance then return nil,'请选择可强化的时印' end
        if progress.sand<1 then return nil,'淬炼砂不足' end
        local material=progress.slots[imprintClass[option]]
        if not material or Store.FodderCount(material,option)<1 then return nil,'请选择一枚闲置时印' end
        progress.sand=progress.sand-1
        material.counts[option]=material.counts[option]-1
        if chance==100 or (random or math.random)(100)<=chance then
            slot.ranks[id],slot.failures[id]=slot.ranks[id]+1,0
            message='强化成功'
        else
            slot.failures[id]=slot.failures[id]+1
            message=('强化未成，下次成功率 %d%%'):format(Store.RefineChance(slot,id))
        end
    else return nil,'未知锻造操作' end
    if config[class] then config[class].modelId=slot.weapon end
    return config,message or '已应用'
end

function Store.Commit(rig,draft)
    local config=Store.Normalize(draft)
    if not config or rig.disposed or config.active~=rig.config.active then return false,'装备配置无效' end
    if not Store.Save(config) then return false,'保存失败，材料已保留' end
    local previous=rig.config.progress.slots
    rig.config=config
    local current=config.progress.slots
    if rig.SyncEquipmentModels and (previous.sword.weapon~=current.sword.weapon or previous.bow.weapon~=current.bow.weapon) then
        local ok,err=pcall(rig.SyncEquipmentModels,rig)
        if not ok then print('WeaponStore: saved equipment model sync deferred: '..tostring(err)) end
    end
    return true
end

function Store.Forge(rig,class,action,id,option,random)
    local config,message=Store.Edit(rig.config,class,action,id,option,random)
    if not config then return false,message end
    local ok,reason=Store.Commit(rig,config)
    return ok,reason or message
end

local function FurnitureDraft(rig)
    if not rig or rig.disposed then return nil,'家具库存暂不可用' end
    if webSave and webSave.conflict then return nil,'云存档已变化，请重新进入后再操作' end
    local draft=Store.Normalize(rig.config)
    if not draft then return nil,'家具存档无效' end
    return draft
end

function Store.CraftFurniture(rig,id)
    local item=Furniture.byId[id]
    if not item then return false,'家具图纸无效' end
    local draft,why=FurnitureDraft(rig)
    if not draft then return false,why end
    local progress=draft.progress
    local count=progress.furniture[id] or 0
    if count>=MAX_COUNT then return false,'家具已达持有上限' end
    for _,cost in ipairs(item.cost) do
        local material=Materials.ById[cost.id]
        if not material or not Integer(cost.count,1,MAX_COUNT) then return false,'家具配方无效' end
        local stock=Materials.Count(progress,cost.id)
        if stock<cost.count then return false,material.name..'不足' end
        local remaining=stock-cost.count
        if Materials.IsGathered(cost.id) then
            progress.materials[cost.id]=remaining>0 and remaining or nil
        else
            progress[cost.id]=remaining
        end
    end
    progress.furniture[id]=count+1
    local ok,message=Store.Commit(rig,draft)
    return ok,message or ('已制作 '..item.name)
end

-- A present layout (including an empty one after reclaiming everything) is
-- the durable migration marker. Legacy pieces arrive already placed.
function Store.MigrateFurniture(rig,rows)
    local draft,why=FurnitureDraft(rig)
    if not draft then return false,why end
    if draft.progress.furnitureLayout then return true end
    if webSave and not webSave.remoteReady and not webSave.record.base then
        return false,'云存档尚未读取，请联网后重新进入'
    end
    local layout=Furniture.CopyLayout(rows)
    if not layout then return false,'旧家具布局无效' end
    draft.progress.furnitureLayout=layout
    return Store.Commit(rig,draft)
end

local function EditFurnitureLayout(rig,expected)
    local draft,why=FurnitureDraft(rig)
    if not draft then return nil,why end
    local progress=draft.progress
    local layout=progress.furnitureLayout or {}
    if not Furniture.SameLayout(layout,expected) then return nil,'家具布局已变化，请重新进入布置' end
    progress.furnitureLayout=layout
    return draft
end

function Store.PlaceFurniture(rig,record,expected)
    if not Furniture.Valid(record) then return false,'无效的家具位置' end
    local draft,why=EditFurnitureLayout(rig,expected)
    if not draft then return false,why end
    local progress=draft.progress
    local layout,id=progress.furnitureLayout,record.id
    local count=progress.furniture[id] or 0
    if count==0 then return false,'这件家具尚未制作' end
    if #layout>=Furniture.LIMIT then return false,'家具数量已满' end
    layout[#layout+1]=Furniture.Copy(record)
    progress.furniture[id]=count>1 and count-1 or nil
    return Store.Commit(rig,draft)
end

function Store.ReclaimFurniture(rig,index,expected)
    local draft,why=EditFurnitureLayout(rig,expected)
    if not draft then return false,why end
    local progress=draft.progress
    local layout=progress.furnitureLayout
    if not Integer(index,1,#layout) then return false,'这里没有可收回的家具' end
    local id=layout[index].id
    local count=progress.furniture[id] or 0
    if count>=MAX_COUNT then return false,'家具已达持有上限' end
    table.remove(layout,index)
    progress.furniture[id]=count+1
    return Store.Commit(rig,draft)
end

function Store.AddMaterial(rig,id,count,trainingKind,siteKey)
    if not Materials.IsGathered(id) or not Integer(count,1,MAX_COUNT) then
        return false,'材料无效'
    end
    local config=Store.Normalize(rig.config)
    if not config then return false,'装备配置无效' end
    local progress=config.progress
    if trainingKind then
        local drop=Materials.EnemyDrops[trainingKind]
        if not drop or drop.id~=id or drop.count~=count or progress.trainingClaims[trainingKind] then
            return false,'这份训练素材已领取'
        end
        progress.trainingClaims[trainingKind]=true
    elseif siteKey then
        local now=NowSeconds()
        if not Materials.ValidSite(siteKey,id,count) or Materials.IsSiteClaimed(progress.siteClaims,siteKey,now) then
            return false,'此处还在恢复中'
        end
        progress.siteClaims[siteKey]=now>0 and now or 1
    end
    if (progress.materials[id] or 0)+count>MAX_COUNT then return false,'材料已达堆叠上限' end
    progress.materials[id]=(progress.materials[id] or 0)+count
    return Store.Commit(rig,config)
end

-- Persist fallen timber with the spent stock. Picking it up uses a second
-- atomic save, so reloading between a strike and pickup cannot duplicate it.
function Store.CutTree(rig,key)
    if not Materials.IsTreeSiteKey(key) then return false end
    local config=Store.Normalize(rig.config)
    if not config then return false,'装备配置无效' end
    local now=NowSeconds()
    if now<=0 then return false,'暂时无法读取采集时间' end
    local harvest=config.progress.treeHarvest
    local remaining,_,pending=TreeStock(harvest[key],now)
    if remaining==0 then return false end
    if pending>=MAX_COUNT then return false,'请先拾取掉落的木材' end
    remaining=remaining-1
    harvest[key]={remaining=remaining,pending=pending+1,
        readyAt=remaining==0 and now+Materials.TreeYield.respawnSeconds or 0}
    return Store.Commit(rig,config)
end

function Store.CollectTree(rig,key,count)
    if not Materials.IsTreeSiteKey(key) or not Integer(count,1,MAX_COUNT) then return false end
    local config=Store.Normalize(rig.config)
    if not config then return false,'装备配置无效' end
    local progress=config.progress
    local saved=progress.treeHarvest[key]
    if not saved or saved.pending~=count then return false end
    local id=Materials.TreeYield.id
    local total=(progress.materials[id] or 0)+count
    if total>MAX_COUNT then return false,'材料已达堆叠上限' end
    saved.pending=0
    progress.materials[id]=total
    return Store.Commit(rig,config)
end

-- Only first discoveries persist. Replaying a puzzle never increments progress.
function Store.RecordDiscoveries(rig,steps)
    local seen=rig.config.progress.discoveries
    local draft
    for _,key in ipairs(Catalog.RuinsDiscoveries) do
        if steps[key] and not seen[key] then
            draft=draft or Store.Normalize(rig.config)
            if not draft then return false,'装备配置无效' end
            draft.progress.discoveries[key]=true
        end
    end
    if not draft then return true end
    return Store.Commit(rig,draft)
end

function Store.RuinsExploration(progress)
    local done,total=0,#Catalog.RuinsDiscoveries
    for _,key in ipairs(Catalog.RuinsDiscoveries) do
        if progress.discoveries[key] then done=done+1 end
    end
    for key in pairs(Catalog.ImprintCaches) do
        total=total+1
        if progress.imprintCaches[key] then done=done+1 end
    end
    return done,total
end

function Store.CacheReady(progress,key)
    local cache=Catalog.ImprintCaches[key]
    if not cache then return false end
    local seen=progress.discoveries
    if cache.step=='awake' then
        return seen.stele1 and seen.stele2 and seen.stele3 and seen.stele4 or false
    end
    return cache.step==nil or seen[cache.step]==true
end

function Store.OpenImprintCache(rig,key)
    local cache=Catalog.ImprintCaches[key]
    if not cache then return false,'未知宝箱' end
    local config=Store.Normalize(rig.config)
    if not config then return false,'装备配置无效' end
    local progress=config.progress
    if progress.imprintCaches[key] then return false,'宝箱已领取' end
    if not Store.CacheReady(progress,key) then return false,'宝箱尚未解锁' end
    local counts=progress.slots[cache.class].counts
    if counts[cache.id]>=MAX_COUNT then return false,'时印已达持有上限' end
    counts[cache.id]=counts[cache.id]+1
    progress.imprintCaches[key]=true
    return Store.Commit(rig,config)
end

function Store.RewardKill(rig)
    local config=Store.Normalize(rig.config)
    if not config then return false,'装备配置无效' end
    local progress=config.progress
    progress.ore=math.min(MAX_COUNT,progress.ore+REWARD_ORE)
    progress.sand=math.min(MAX_COUNT,progress.sand+REWARD_SAND)
    local drops={}
    for i=1,2 do
        -- Keep the existing cursor domain for old saves. First copies of cache
        -- rewards come from exploration; previously owned types stay eligible.
        local drop,cacheKey
        repeat
            drop=dropOrder[progress.imprintDrops+1]
            progress.imprintDrops=(progress.imprintDrops+1)%#dropOrder
            cacheKey=cacheForImprint[drop.item.id]
        until not cacheKey or progress.imprintCaches[cacheKey] or progress.slots[drop.class].counts[drop.item.id]>0
        local counts=progress.slots[drop.class].counts
        counts[drop.item.id]=math.min(MAX_COUNT,counts[drop.item.id]+1)
        drops[i]=Catalog.Tiers[drop.item.rarity]..'·'..drop.item.name
    end
    -- Enemy death cannot be retried. Keep earned loot in memory if the save fails.
    rig.config=config
    local saved=Store.Save(config)
    local message=('强化矿 +%d　淬炼砂 +%d　%s'):format(REWARD_ORE,REWARD_SAND,table.concat(drops,'、'))
    return saved,saved and message or (message..'（本次保存失败）')
end

---@param file File?
local function Close(file)
    if file then pcall(function() file:Close() end) end
end

local function Read(path,limit,decode)
    local file
    local ok,result=pcall(function()
        if not fileSystem:FileExists(path) then return end
        file=File(path,FILE_READ)
        if not file or not file:IsOpen() or file:GetSize()>limit then return end
        local raw=file:ReadString()
        if type(raw)=='string' and #raw<=limit then return decode(raw) end
    end)
    Close(file)
    if ok then return result end
end

local function ReadLocal(path,limit,decode)
    return Read(path,limit,decode) or Read(path..'.bak',limit,decode)
end

local function Publish(path,raw)
    local tmp,backup=path..'.tmp',path..'.bak'
    local file
    local ok,result=pcall(function()
        file=File(tmp,FILE_WRITE)
        if not file or not file:IsOpen() or not file:WriteString(raw) then return false end
        file:Close();file=nil
        if fileSystem:FileExists(path) then
            if fileSystem:FileExists(backup) and not fileSystem:Delete(backup) then return false end
            if not fileSystem:Rename(path,backup) then return false end
        end
        return fileSystem:Rename(tmp,path)
    end)
    Close(file)
    return ok and result==true
end

-- cjson numbers round-trip exactly in this range on Web and native Lua.
local MAX_REVISION=999999999999
local function Decode(raw)
    if type(raw)~='string' or #raw>MAX_SAVE_BYTES then return end
    local ok,config=pcall(function()
        local data=cjson.decode(raw)
        if type(data)~='table' then return end
        if data.syncRevision~=nil and not Integer(data.syncRevision,1,MAX_REVISION) then return end
        if data.version==FURNITURE_SAVE_VERSION then
            local progress=data.progress
            if type(progress)~='table' then return end
            if progress.furnitureLayout~=nil then
                progress.furnitureLayout=Furniture.UnpackLayout(progress.furnitureLayout)
                if not progress.furnitureLayout then return end
            end
            data.version=3
        end
        return Store.Normalize(data,true)
    end)
    if ok then return config end
end

-- Only the local journal has this wrapper. The cloud key and existing saves
-- are preserved. Compare the exact bytes read from the service:
-- clocks, inventory counts and the number of offline edits cannot order forks.
local JOURNAL_LIMIT=MAX_SAVE_BYTES*6+256
local function DecodeJournal(raw)
    local record=cjson.decode(raw)
    if type(record)~='table' or not Decode(record.raw) then return end
    for _,key in ipairs({'base','sending'}) do
        if record[key]~=nil and not Decode(record[key]) then return end
    end
    return record
end

local function SaveJournal(path,record)
    local ok,raw=pcall(cjson.encode,record)
    return ok and #raw<=JOURNAL_LIMIT and Publish(path,raw)
end

local function Confirm(state,raw)
    local record=state.record
    if record.base~=raw or record.sending then
        record.base,record.sending=raw,nil
        SaveJournal(state.path,record)
    end
    state.pending=record.raw~=raw
end

local function UserId()
    local ok,id=pcall(function() return clientCloud.userId end)
    if ok and id and tostring(id)~='' and tostring(id)~='0' then return tostring(id) end
end

local function Revision(raw)
    if not raw then return 0 end
    local value=cjson.decode(raw)
    return value.syncRevision or 0
end

local function CanPublish(record,remote)
    if not remote or record.base==remote or record.sending==remote then return true end
    -- An older, revisioned cloud snapshot can also be behind the last
    -- confirmed base by several uploads. Unversioned writers are unordered.
    local revision=Revision(remote)
    return revision>0 and revision<Revision(record.base)
end

-- The token belongs to one SDK operation. A timeout can be followed by a late
-- callback, even after the next attempt or an entirely new game has started.
local function Request(state,method,value,success,failure)
    local ticket={}
    state.ticket=ticket
    local function complete(fn,...)
        if webSave~=state or state.ticket~=ticket then return end
        state.ticket=nil
        if UserId()~=state.user then failure();return end
        fn(...)
    end
    local callbacks={
        ok=function(...) complete(success,...) end,
        error=function() complete(failure) end,
        timeout=function() complete(failure) end,
    }
    local ok
    if method=='Get' then ok=pcall(clientCloud.Get,clientCloud,CLOUD_KEY,callbacks)
    else ok=pcall(clientCloud.Set,clientCloud,CLOUD_KEY,value,callbacks) end
    if not ok then complete(failure) end
end

local function StartOffline(state)
    state.ticket=nil
    state.pending=state.record.raw~=nil
    state.retry=4
    local ready=state.ready
    state.ready=nil
    ready()
end

local function GetRemote(state,success,failure)
    Request(state,'Get',nil,function(values)
        if type(values)~='table' then failure();return end
        local raw=values[CLOUD_KEY]
        if raw~=nil and not Decode(raw) then failure();return end
        state.remoteReady=true
        success(raw)
    end,failure)
end

function Store.Prepare(onReady)
    webSave=nil
    if not GetPlatform or GetPlatform()~='Web' or not clientCloud then onReady();return end
    local hasFS,persistent=pcall(function() return fileSystem:HasPersistentFS() end)
    if hasFS and persistent then onReady();return end
    local user=UserId()
    if not user then onReady();return end
    -- Hex encodes arbitrary SDK ids without filename collisions or separators.
    local suffix=user:gsub('.',function(c) return ('%02x'):format(c:byte()) end)
    local path='weapons-v1-user-'..suffix..'.json'
    local state={user=user,path=path,record=ReadLocal(path,JOURNAL_LIMIT,DecodeJournal) or {},
        ready=onReady,readLeft=4,retry=0}
    webSave=state
    GetRemote(state,function(remote)
        local record=state.record
        if remote and (not record.raw or (remote~=record.raw and not CanPublish(record,remote))) then
            -- Another device advanced independently. Cache its confirmed save
            -- so an offline re-entry sees the same equipment.
            state.record={raw=remote,base=remote}
            SaveJournal(path,state.record)
        elseif record.raw and record.raw~=remote then
            state.pending=true
        else
            Confirm(state,remote)
        end
        state.ready=nil
        onReady()
    end,function()
        StartOffline(state)
    end)
end

function Store.Update(dt)
    local state=webSave
    if not state then return end
    if state.ready then
        state.readLeft=state.readLeft-dt
        if state.readLeft<=0 then
            StartOffline(state)
        end
        return
    end
    if not state.pending or state.ticket or state.conflict then return end
    state.retry=state.retry-dt
    if state.retry>0 or UserId()~=state.user then return end
    local function failed()
        state.retry=4
    end
    GetRemote(state,function(remote)
        local record=state.record
        if remote==record.raw then
            Confirm(state,remote)
        elseif CanPublish(record,remote) then
            -- A later local edit journals both possible outcomes of this Set.
            local raw=record.raw
            record.base,record.sending=remote,raw
            Request(state,'Set',raw,function()
                Confirm(state,raw)
            end,failed)
        else
            -- Gameplay already holds the local copy. Never publish this fork
            -- over another device. Prepare will load the cloud on re-entry.
            state.conflict=true
        end
    end,failed)
end

function Store.Stop()
    webSave=nil
end

function Store.Load()
    if webSave then
        if UserId()==webSave.user then return Decode(webSave.record.raw) or Store.Default() end
        return Store.Default()
    end
    return ReadLocal(SAVE_PATH,MAX_SAVE_BYTES,Decode) or Store.Default()
end

function Store.Save(config)
    local valid,normalized=pcall(Store.Normalize,config)
    if not valid or not normalized then return false end
    local state=webSave
    if state then
        if state.ready or UserId()~=state.user then return false end
        local record=state.record
        -- Offline edits share their publication generation. Local activity
        -- alone never outranks another device's confirmed divergent commit.
        normalized.syncRevision=math.max(Revision(record.raw),
            Revision(record.base)+1,Revision(record.sending)+1)
        if normalized.syncRevision>MAX_REVISION then return false end
    end
    local progress=normalized.progress
    -- Shipped readers reject this version rather than dropping its furniture
    -- fields and uploading the resulting incomplete progress.
    if progress.furnitureLayout or next(progress.furniture) then normalized.version=FURNITURE_SAVE_VERSION end
    if progress.furnitureLayout then progress.furnitureLayout=Furniture.PackLayout(progress.furnitureLayout) end
    if not next(progress.furniture) then progress.furniture=nil end
    local ok,raw=pcall(cjson.encode,normalized)
    if not ok or #raw>MAX_SAVE_BYTES then return false end
    if not state then return Publish(SAVE_PATH,raw) end
    local record={raw=raw,base=state.record.base,sending=state.record.sending}
    if not SaveJournal(state.path,record) then return false end
    state.record,state.pending=record,true
    return true
end
return Store
