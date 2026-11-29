-- Lua 5.4 offline File/cjson contract doubles; no local Runtime.
package.path = "scripts/?.lua;" .. package.path
local Store = require("combat.WeaponStore")
local Parts = require("combat.WeaponCatalog")
local function Copy(value)
    if type(value)~="table" then return value end
    local result={}
    for k,v in pairs(value) do result[k]=Copy(v) end
    return result
end
local disk, payloads, serial = {}, {}, 0
local closed, opened, fault = 0, 0, ""
_G.FILE_READ, _G.FILE_WRITE = 0, 1
_G.fileSystem={
    FileExists=function(_,path) return disk[path]~=nil end,
    Delete=function(_,path) disk[path]=nil;return true end,
    Rename=function(_,src,dst)
        if not disk[src] or disk[dst] or (fault=='publish' and src:match('%.tmp$')) then return false end
        disk[dst],disk[src]=disk[src],nil
        return true
    end,
}
_G.cjson = {
    encode=function(data)
        if fault=="encode" then error("encode failed") end
        serial=serial+1
        local key="json:"..serial
        payloads[key]=Copy(data)
        return key
    end,
    decode=function(raw)
        if not payloads[raw] then error("bad JSON") end
        return Copy(payloads[raw])
    end,
}
_G.File=function(path,mode)
    if fault=="constructor" then error("no filesystem") end
    if fault=="nil" then return nil end
    opened=opened+1
    return {
        IsOpen=function() return fault~="open" and (mode==FILE_WRITE or disk[path]~=nil) end,
        GetSize=function() return fault=="oversize" and 20000 or #(disk[path] or "") end,
        ReadString=function() if fault=="read" then error("read failed") end; return disk[path] end,
        WriteString=function(_,raw)
            if fault=="write" then return false end
            disk[path]=raw
            return true
        end,
        Close=function() closed=closed+1 end,
    }
end
local function Default(config)
    assert(config.active=="sword" and config.version==3)
    assert(config.sword.appearance=="wing" and config.sword.parts==nil)
    assert(Parts.ValidateWeapon("sword",config.sword) and Parts.ValidateWeapon("bow",config.bow))
end
Default(Store.Load())
local config=Store.Default()
config.active="bow"
config.sword.colors.primary=4
config.bow.colors.accent=6
assert(Store.Save(config))
config.sword.colors.primary=6
local loaded=Store.Load()
assert(loaded.active=="bow" and loaded.sword.colors.primary==4 and loaded.bow.colors.accent==2)
loaded.bow.colors.accent=1
assert(Store.Load().bow.colors.accent==2,"load must not share tables")
local validRaw=disk["weapons-v1.json"]
for _, kind in ipairs({"nil","constructor","open","read","oversize"}) do
    fault=kind; Default(Store.Load())
end
for _, kind in ipairs({"nil","constructor","open","write","encode"}) do
    fault=kind; assert(not Store.Save(config))
end
fault=""
assert(disk["weapons-v1.json"]==validRaw)
for _, change in ipairs({
    function(c) c.version=4 end,
    function(c) c.active="axe" end,
    function(c) c.sword.appearance="removed_id" end,
    function(c) c.bow.appearance="wing" end,
    function(c) c.sword.colors.primary=1.5 end,
    function(c) c.bow.colors=false end,
    function(c) c.sword=nil end,
}) do
    local bad=Store.Default(); change(bad)
    assert(not Store.Save(bad))
    disk["weapons-v1.json"]=cjson.encode(bad)
    Default(Store.Load())
end
for _, malformed in ipairs({false,17,"text"}) do
    disk["weapons-v1.json"]=cjson.encode(malformed); Default(Store.Load())
end
disk["weapons-v1.json"]="broken"; Default(Store.Load())
local defaults=Store.Default(); defaults.sword.colors.primary=6
assert(Store.Default().sword.colors.primary==3)
local legacy=Store.Default();legacy.version=1;legacy.active='bow'
legacy.sword.appearance=nil;legacy.sword.parts={blade='blade_broad'};legacy.sword.colors.primary=6
legacy.bow.appearance=nil;legacy.bow.parts={tip='tip_crystal'};legacy.bow.colors.accent=6
disk['weapons-v1.json']=cjson.encode(legacy)
local migrated=Store.Load()
assert(migrated.version==3 and migrated.active=='bow' and migrated.sword.colors.primary==6)
assert(migrated.sword.parts==nil and migrated.bow.parts==nil and migrated.bow.colors.accent==2)
assert(Store.Save(migrated))
assert(payloads[disk['weapons-v1.json']].version==3)
assert(opened==closed,"file handles must close on every exit")
print("weapon_store: PASS (round trip, isolation, 7 invalid schemas, I/O failures, closed handles)")

local v2={version=2,active='bow',sword=Parts.DefaultWeapon('sword'),bow=Parts.DefaultWeapon('bow')}
v2.sword.colors.primary=6
disk['weapons-v1.json']=cjson.encode(v2)
local old=Store.Load()
assert(old.active=='bow' and old.sword.colors.primary==6)
assert(old.progress.slots.sword.weapon=='wing' and old.progress.slots.bow.weapon=='thorn')
local rig={config=Store.Default()}
local function Slot(class) return rig.config.progress.slots[class or 'sword'] end
local function Forge(action,id,option,roll)
    return Store.Forge(rig,'sword',action,id,option,roll and function() return roll end)
end
local imprintTotal=0
for _,class in ipairs(Parts.Classes) do
    local slot=Slot(class)
    for i,item in ipairs(Parts.Weapons[class]) do assert(slot.levels[item.id]==(i==1 and 1 or nil)) end
    for _,role in ipairs(Parts.ImprintRoles) do
        assert(Parts.Find(Parts.Imprints[class],slot.imprints[role]).role==role)
        local variants=0
        for _,item in ipairs(Parts.Imprints[class]) do if item.role==role then variants=variants+1 end end
        assert(variants==2)
        imprintTotal=imprintTotal+variants
    end
end
assert(imprintTotal==18 and rig.config.progress.ore==3 and rig.config.progress.sand==1)
local newQuote=assert(Store.ForgeQuote(rig.config.progress,'sword','craft','warden'))
assert(newQuote.cost==6 and newQuote.level==1 and newQuote.source==nil)
local inheritQuote=assert(Store.ForgeQuote(rig.config.progress,'sword','smelt','warden'))
assert(inheritQuote.cost==6 and inheritQuote.level==1 and inheritQuote.source.id=='iron')
assert(not Store.ForgeQuote(rig.config.progress,'sword','craft','iron'))
assert(not Store.ForgeQuote(rig.config.progress,'sword','craft','wing'))
assert(not Store.ForgeQuote(rig.config.progress,'sword','smelt','iron','iron'))
assert(not Store.ForgeQuote(rig.config.progress,'sword','smelt','wing','iron'))
assert(Store.FodderCount(Slot(),'edge')==1)
assert(Store.FodderCount(Slot(),'reach')==0)
assert(not Forge('craft','warden') and not Forge('imprint','impact') and not Forge('imprint','feather'))
assert(not Forge('select','wing') and not Forge('refine','edge','reach'))

local draft=assert(Store.Edit(rig.config,'sword','level','iron'))
assert(Slot().levels.iron==1 and draft.progress.slots.sword.levels.iron==2)
assert(draft.progress.ore==2 and rig.config.progress.ore==3)
local before=Slot()
assert(Forge('refine','edge','edge',100) and Slot().ranks.edge==1 and Slot().failures.edge==1)
assert(before.counts.edge==2 and Slot().counts.edge==1 and Slot().imprints.edge=='edge')
assert(rig.config.progress.sand==0 and Store.RefineChance(Slot(),'edge')==100)
assert(Store.FodderCount(Slot(),'edge')==0)
assert(not Forge('refine','edge','edge') and not Forge('guarantee','edge','edge'))

-- Cache rewards are one-time, prerequisites survive reload and a failed save can be retried.
local fresh={config=Store.Default()}
local oldInventory=Store.Default()
oldInventory.progress.discoveries,oldInventory.progress.imprintCaches=nil,nil
oldInventory.progress.imprintDrops=17
assert(Store.Normalize(oldInventory).progress.imprintDrops==17)
for _=1,10 do assert(Store.RewardKill(fresh)) end
for _,cache in pairs(Parts.ImprintCaches) do assert(fresh.config.progress.slots[cache.class].counts[cache.id]==0) end
assert(Store.OpenImprintCache(rig,'old_bridge'))
assert(Slot().counts.ruishi==1 and rig.config.progress.imprintCaches.old_bridge)
assert(not Store.OpenImprintCache(rig,'four_steles'))
assert(not Store.OpenImprintCache(rig,'missing'))
fault='write'
assert(not Store.OpenImprintCache(rig,'courtyard'))
assert(not rig.config.progress.imprintCaches.courtyard and Slot().counts.impact==0)
fault=''
assert(Store.OpenImprintCache(rig,'courtyard'))
rig.config=Store.Load()
assert(not Store.OpenImprintCache(rig,'courtyard') and Slot().counts.impact==1)
local steps={gate=true,bridge=true,key=true,stele1=true,stele2=true,stele3=true}
assert(Store.RecordDiscoveries(rig,steps))
assert(not Store.OpenImprintCache(rig,'old_bridge') and Slot().counts.ruishi==1)
assert(not Store.OpenImprintCache(rig,'four_steles'))
steps.stele4=true
assert(Store.RecordDiscoveries(rig,steps))
rig.config=Store.Load()
assert(Store.OpenImprintCache(rig,'four_steles'))
local complete,total=Store.RuinsExploration(rig.config.progress)
assert(complete==10 and total==10)
-- Once acquired, all cache imprints participate in the usual duplicate rotation.
for _=1,6 do assert(Store.RewardKill(rig)) end
for _,class in ipairs(Parts.Classes) do
    for _,item in ipairs(Parts.Imprints[class]) do assert(Slot(class).counts[item.id]>0,item.id) end
end
assert(rig.config.progress.ore==21 and rig.config.progress.sand==12)
assert(Forge('level','iron') and Forge('craft','warden'))
assert(Slot().weapon=='iron' and rig.config.sword.modelId=='iron' and Slot().levels.warden==1)
assert(Forge('level','warden') and Slot().weapon=='iron' and Slot().levels.warden==2)
assert(not Store.ForgeQuote(rig.config.progress,'sword','smelt','warden','iron'))
assert(Forge('imprint','ruishi') and Slot().imprints.edge=='ruishi' and Slot().imprints['break']=='reach')
assert(Slot().imprints.time=='jiying' and Store.FodderCount(Slot(),'edge')==1)
assert(Forge('refine','edge','impact') and Slot().ranks.edge==2 and Slot().counts.impact==1)
assert(Forge('refine','edge','edge',51) and Store.RefineChance(Slot(),'edge')==75)
assert(not Forge('refine','edge','impact',76),'last copy is protected even when unequipped')
assert(Forge('imprint','edge') and Forge('refine','edge','ruishi',76) and Store.RefineChance(Slot(),'edge')==100)
rig.config=Store.Load()
assert(Slot().failures.edge==2 and Slot().imprints.edge=='edge')
assert(Store.RewardKill(rig) and Store.RefineChance(Slot(),'edge')==100)
assert(Forge('refine','edge','reach') and Slot().ranks.edge==3 and Store.RefineChance(Slot(),'edge')==nil)
assert(not Forge('refine','edge','reach'))

local ore=rig.config.progress.ore
assert(Forge('level','iron'))
local upgradeQuote=assert(Store.ForgeQuote(rig.config.progress,'sword','smelt','warden','iron'))
assert(upgradeQuote.cost==0 and upgradeQuote.level==3 and upgradeQuote.source.id=='iron')
assert(Forge('smelt','warden','iron'))
assert(Slot().weapon=='warden' and Slot().levels.warden==3 and not Slot().levels.iron)
assert(rig.config.progress.ore==ore-2 and Slot().ranks.edge==3)
assert(Forge('craft','iron') and Slot().weapon=='warden')
assert(Forge('select','iron') and Slot().weapon=='iron' and rig.config.active=='sword')
assert(not Forge('smelt','wing','iron'))
rig.config.progress.ore=30
assert(Forge('smelt','wing','warden') and Slot().levels.wing==3 and Slot().weapon=='iron')
assert(not Forge('smelt','iron','wing') and not Forge('smelt','warden','wing'))
assert(Forge('select','wing'))
for _,failure in ipairs({'write','publish'}) do
    local configBefore=rig.config
    fault=failure;assert(not Forge('level','wing'));fault=''
    assert(rig.config==configBefore)
    local restored=Store.Load().progress
    assert(restored.slots.sword.levels.wing==3 and restored.ore==configBefore.progress.ore)
end
assert(Forge('level','wing') and Store.Load().progress.slots.sword.levels.wing==4)
assert(opened==closed)
print('weapon_store: real unlocks, three slots, 18 drops, draft isolation, fodder, pity, smelt and interrupted publish PASS')

local Materials=require('combat.MaterialCatalog')
local preMaterials=Store.Default()
preMaterials.progress.materials,preMaterials.progress.trainingClaims,preMaterials.progress.siteClaims=nil,nil,nil
preMaterials.progress.treeHarvest=nil
preMaterials.progress.ore,preMaterials.progress.sand=47,26
disk['weapons-v1.json']=cjson.encode(preMaterials)
rig.config=Store.Load()
assert(Materials.Count(rig.config.progress,'wood_resin')==0 and Materials.Count(rig.config.progress,'ore')==47)
local imprintCursor=rig.config.progress.imprintDrops
fault='publish'
assert(not Store.AddMaterial(rig,'wood_resin',1,'wood_spirit'))
assert(not next(rig.config.progress.materials) and not next(rig.config.progress.trainingClaims))
fault=''
assert(Store.AddMaterial(rig,'wood_resin',1,'wood_spirit'))
local tree='site:east_ancient'
local realTime=os.time
local fakeTime=realTime()
os.time=function() return fakeTime end
fault='publish'
assert(not Store.CutTree(rig,tree) and Store.TreeStock(rig.config.progress,tree)==5)
fault=''
for i=1,5 do
    assert(Store.CutTree(rig,tree))
    rig.config=Store.Load()
    local remaining,cooldown,pending=Store.TreeStock(rig.config.progress,tree)
    assert(remaining==5-i and pending==i)
    assert(cooldown==(i==5 and 86400 or 0))
end
assert(Store.TreeStock(rig.config.progress,'site:tree_3')==5,'each tree owns its stock')
assert(not Store.CutTree(rig,tree) and not Store.CollectTree(rig,tree,4))
fault='publish'
assert(not Store.CollectTree(rig,tree,5),'failed pickup leaves timber on the ground')
fault=''
assert(Store.CollectTree(rig,tree,5) and not Store.CollectTree(rig,tree,5))
fakeTime=fakeTime+86399
local remaining,cooldown,pending=Store.TreeStock(Store.Load().progress,tree)
assert(remaining==0 and cooldown==1 and pending==0)
fakeTime=fakeTime+1
rig.config=Store.Load()
assert(Store.TreeStock(rig.config.progress,tree)==5)
os.time=realTime
assert(Store.AddMaterial(rig,'crystal_ore',1,nil,'site:court_vein'))
assert(not Store.AddMaterial(rig,'crystal_ore',2,nil,'site:south_vein'))
assert(not Store.AddMaterial(rig,'ore',1))
rig.config=Store.Load()
assert(rig.config.progress.imprintDrops==imprintCursor and Materials.Count(rig.config.progress,'sand')==26)
assert(not Store.AddMaterial(rig,'wood_resin',1,'wood_spirit'))
assert(not Store.AddMaterial(rig,'timber',2,nil,'site:east_ancient'))
-- Legacy boolean siteClaims in older saves are automatically refreshed on load, while inventory stays intact.
local legacyBool=Store.Normalize(rig.config)
legacyBool.progress.siteClaims['site:court_quarry']=true
legacyBool.progress.siteClaims[tree]=os.time()
disk['weapons-v1.json']=cjson.encode(legacyBool)
rig.config=Store.Load()
assert(rig.config.progress.siteClaims['site:court_quarry']==nil,'legacy boolean siteClaim refreshed')
assert(rig.config.progress.siteClaims['site:court_vein']~=nil,'numeric timestamp preserved')
assert(rig.config.progress.siteClaims[tree]==nil and Materials.Count(rig.config.progress,'timber')==5)
-- Respawn expiry: advancing clock past SiteRespawnSeconds lets the site be claimed again.
fakeTime=realTime()+Materials.SiteRespawnSeconds+5
os.time=function() return fakeTime end
rig.config=Store.Load()
assert(rig.config.progress.siteClaims['site:court_vein']==nil,'expired siteClaim refreshed')
assert(Store.AddMaterial(rig,'crystal_ore',1,nil,'site:court_vein'))
os.time=realTime
assert(Store.AddMaterial(rig,'wood_resin',1))
assert(Forge('level','iron'))
assert(Store.RewardKill(rig))
rig.config=Store.Load()
assert(Materials.Count(rig.config.progress,'ore')==49 and Materials.Count(rig.config.progress,'sand')==28)
assert(Materials.Count(rig.config.progress,'wood_resin')==2 and Materials.Count(rig.config.progress,'timber')==5)
assert(Materials.Count(rig.config.progress,'crystal_ore')==2)
assert(rig.config.progress.siteClaims['site:court_vein'] and rig.config.progress.trainingClaims.wood_spirit)
print('weapon_store: materials migration, inventory and source receipts, retry, and forge integration PASS')

-- Each Store instance can be stopped with outstanding SDK callbacks. Keep
-- cloud data, local files and callback delivery independently controllable.
local cloud,reads,writes={},{},{}
GetPlatform=function() return 'Web' end
fileSystem.HasPersistentFS=function() return false end
clientCloud={userId='A'}
function clientCloud:Get(key,cb)
    assert(key=='weapons_v1')
    reads[#reads+1]={user=self.userId,cb=cb}
end
function clientCloud:Set(key,raw,cb)
    assert(key=='weapons_v1')
    writes[#writes+1]={user=self.userId,raw=raw,cb=cb}
end
local function read()
    local r=assert(table.remove(reads,1),'expected a cloud read')
    r.cb.ok({weapons_v1=cloud[r.user]})
end
local function write()
    local w=assert(table.remove(writes,1),'expected a cloud write')
    cloud[w.user]=w.raw
    w.cb.ok()
end
local boots=0
local function ready() boots=boots+1;rig.config=Store.Load() end
local function boot()
    Store.Stop();Store.Prepare(ready);read()
end
local function count() return rig.config.progress.materials.timber or 0 end
local function pickup() assert(Store.AddMaterial(rig,'timber',1)) end

-- The shared legacy file has no account ID. It remains usable for guests.
local shared=disk['weapons-v1.json']
local oldCloud=Store.Default()
oldCloud.progress.materials.timber=6
cloud.A=cjson.encode(oldCloud)
boot();assert(count()==6)
pickup();Store.Update(0);read()
local failedUpload=table.remove(writes,1)
failedUpload.cb.error()
Store.Update(3);assert(#reads==0,'respect retry delay')
boot();assert(count()==7,'re-entry lost the successfully saved pickup')
pickup();assert(count()==8)
Store.Update(0);read();write()
assert(cjson.decode(cloud.A).progress.materials.timber==8)

-- A later edit made while Set is in flight descends from either outcome.
-- Simulate server success with the acknowledgement delayed until after boot.
pickup();Store.Update(0);read()
local delayed=table.remove(writes,1)
pickup()
cloud.A=delayed.raw
boot();assert(count()==10)
Store.Update(0);read()
delayed.cb.ok();delayed.cb.error();failedUpload.cb.timeout()
Store.Update(0);assert(#writes==1 and #reads==0)
write()
assert(cjson.decode(cloud.A).progress.materials.timber==10)

-- A timeout may also mean the write never reached the service. Retry the
-- newest local state, then ignore duplicate callbacks from the older attempt.
pickup();Store.Update(0);read()
local lost=table.remove(writes,1)
pickup();lost.cb.timeout()
Store.Update(2);assert(#reads==0)
Store.Update(2);read()
lost.cb.ok();Store.Update(0);assert(#reads==0 and #writes==1)
write();assert(cjson.decode(cloud.A).progress.materials.timber==12)

-- Separate local files simulate another device for the same account.
-- Its independent cloud commit wins at the next check.
local firstDevice=disk
pickup();Store.Stop();disk={}
boot();pickup();pickup()
Store.Update(0);read();write()
local advanced=cloud.A
Store.Stop();disk=firstDevice
boot();assert(count()==14 and Store.Load().progress.materials.timber==14)
Store.Update(0);assert(#reads==0 and #writes==0)
pickup()
local newer=Store.Default();newer.progress.materials.timber=42
cloud.A=cjson.encode(newer)
Store.Update(0);read()
assert(#writes==0,'preflight must reject an independently advanced cloud')
boot();assert(count()==42 and cloud.A~=advanced)

-- Disconnected startup uses the scoped cache. A late Get after the local
-- deadline cannot overwrite a pickup or call ready twice.
Store.Stop();Store.Prepare(ready)
local lateRead=table.remove(reads,1)
local previousBoots=boots
Store.Update(5);assert(boots==previousBoots+1 and count()==42)
pickup()
lateRead.cb.ok({weapons_v1=advanced})
assert(boots==previousBoots+1 and count()==43)
Store.Update(4)
local getFailed=table.remove(reads,1);getFailed.cb.error()
Store.Update(3);assert(#reads==0)
Store.Update(1);read();write()
assert(cjson.decode(cloud.A).progress.materials.timber==43)

-- A broken cloud value is not an empty slot. Nor may a request from a
-- stopped account invoke ready or dispatch a Set under the next identity.
pickup();Store.Update(0)
local broken=table.remove(reads,1)
broken.cb.ok({weapons_v1='broken'})
assert(#writes==0)
Store.Update(4)
local previousUser=table.remove(reads,1)
clientCloud.userId='B'
previousUser.cb.ok({weapons_v1=cloud.A})
assert(#writes==0 and not Store.Save(rig.config))
boot();assert(count()==0,'B must not inherit A or the unowned shared file')
Store.Update(0);assert(#reads==0 and #writes==0)
pickup();Store.Update(0);read();write()
assert(cjson.decode(cloud.B).progress.materials.timber==1)
clientCloud.userId='A';boot();assert(count()==44)
Store.Update(0);read();write()

-- A stale service snapshot can be older than the immediate parent. Restart
-- with a fresh module and repair from the confirmed account journal alone.
local confirmed=cloud.A
assert(cjson.decode(advanced).syncRevision>0)
-- The previous conflict used an unversioned snapshot, so first build a
-- revision history from that branch.
local earlier=confirmed
for i=1,3 do pickup();Store.Update(0);read();write() end
local latest=cloud.A
assert(cjson.decode(latest).syncRevision>cjson.decode(earlier).syncRevision+1)
cloud.A=earlier
Store.Stop();package.loaded['combat.WeaponStore']=nil
Store=require('combat.WeaponStore')
boot();assert(count()==47)
Store.Update(0);read();write()
assert(cloud.A==latest,'repair the rolled-back remote from the confirmed local revision')

-- A local publication failure must leave the previous journal recoverable.
fault='publish';assert(not Store.AddMaterial(rig,'timber',1));fault=''
boot();assert(count()==47 and #writes==0)
-- A pending request stopped before the first callback cannot open a new scene.
Store.Stop();Store.Prepare(ready)
local abandoned=table.remove(reads,1)
local bootCount=boots
Store.Stop();abandoned.cb.ok({weapons_v1=earlier});abandoned.cb.timeout()
assert(boots==bootCount)

-- Verify both historical signed-in cloud formats and the shared guest file.
for version=1,2 do
    clientCloud.userId='legacy-'..version
    local legacyCloud=Copy(v2);legacyCloud.version=version
    cloud[clientCloud.userId]=cjson.encode(legacyCloud)
    boot()
    assert(rig.config.version==3 and rig.config.active=='bow')
    assert(rig.config.progress.slots.sword.weapon=='wing' and rig.config.sword.colors.primary==6)
    pickup();Store.Update(0);read();write()
    assert(cjson.decode(cloud[clientCloud.userId]).version==3)
end
assert(disk['weapons-v1.json']==shared)
clientCloud.userId='0';Store.Stop();Store.Prepare(ready)
assert(count()==5 and #reads==0 and #writes==0)
assert(opened==closed)
print('weapon_store: Web offline re-entry, cloud ancestry, cross-account isolation, late callbacks and legacy migration PASS')
