-- Create after Terrain/Build/Puzzles and tear down before the voxel world.
-- options.training selects first-pickup receipts per kind. wasClaimed(key,trainingKind)
-- reads the saved receipt. cast(a,b) may be the scene's exact CombatCast.
-- Nearest returns {id,itemId,count,name,prompt,key,position,distance,source,trainingKind}.
-- Claim(id,feet,grant) calls grant(target) synchronously. Return true only after
-- the inventory grant commits. Pass target.trainingKind to WeaponStore.AddMaterial.
-- A site receipt can optionally be restored via wasClaimed on a later visit.
local Catalog=require('combat.MaterialCatalog')
local Weapons=require('combat.WeaponCatalog')
local Terrain=require('ruins.RuinsTerrain')
local Models=require('ruins.RuinsResourceModels')
local R={}
R.__index=R

local verbs={crystal_ore='采矿',stone='采石'}
local mask=0xffffffff & ~2 -- same environment mask as the walking controller
local down=Vector3(0,-1,0)
local up=Vector3(0,1,0)
local directions={{1,0},{.707,.707},{0,1},{-.707,.707},{-1,0},{-.707,-.707},{0,-1},{.707,-.707}}

local function castWorld(world,origin,direction,distance)
    local nearest
    for _,hit in ipairs(world:Raycast(Ray(origin,direction),distance,mask)) do
        if hit.hit and hit.volume and (hit.volume.collisionMask & 1)~=0
            and (not nearest or hit.distance<nearest.distance) then nearest=hit end
    end
    return nearest
end

local function obstruction(self,a,b)
    local delta=b-a
    local length=delta:Length()
    if length<.001 then return end
    if self.cast then
        local fraction,hit=self.cast(a,b)
        if fraction then return hit or true end
    else
        return castWorld(self.world,a,delta/length,length)
    end
end

-- The terrain map restricts drops to permanent island surfaces. Actual voxel
-- support rejects broken floors, wall tops and ledges above the walking plane.
local function footing(world,x,z)
    if not Terrain.HasGround(x,z,1.15) then return end
    local ground=Terrain.GroundHeight(x,z)
    if not ground then return end
    local hit=castWorld(world,Vector3(x,ground+2.1,z),down,2.65)
    if hit and hit.normal.y>.65 and math.abs(hit.position.y-ground)<=.65 then
        return hit.position.y
    end
end

local function clearFloor(world,x,z,width)
    local y=footing(world,x,z)
    if not y then return end
    for i=1,8,2 do
        local d=directions[i]
        local h=footing(world,x+d[1]*width,z+d[2]*width)
        if not h or math.abs(h-y)>.40 then return end
    end
    return Vector3(x,y+.012,z)
end

local function squareDistance(a,b)
    local dx,dy,dz=a.x-b.x,a.y-b.y,a.z-b.z
    return dx*dx+dy*dy+dz*dz
end

local function hasRoom(self,pos,spacing)
    for _,item in pairs(self.entries) do
        local limit=item.source=='site' and spacing+.68 or spacing
        if squareDistance(pos,item.position)<limit*limit then return false end
    end
    return true
end

local function island(x,z)
    local main=Terrain.Edges(math.atan(z,x))
    return x*x+z*z<=main*main and 'court' or 'rim'
end

local function landing(self,anchor,reference,width,spacing)
    if not anchor then return end
    local function sample(x,z)
        if reference and island(x,z)~=reference then return end
        local pos=clearFloor(self.world,x,z,width)
        if pos and hasRoom(self,pos,spacing) then return pos end
    end
    local pos=sample(anchor.x,anchor.z)
    if pos then return pos end
    for _,radius in ipairs({1,2.3,4.3}) do
        for _,d in ipairs(directions) do
            pos=sample(anchor.x+d[1]*radius,anchor.z+d[2]*radius)
            if pos then return pos end
        end
    end
end

-- Short voxel cores keep the controller outside the resource. After harvest
-- the remaining base still supports feet, while the upper collider goes away.
local function collider(world,pos,w,h,bottom,depth)
    local size=.25
    depth=depth or w
    local v=world:CreateVolume(w,h,depth,size,Vector3(pos.x-w*size*.5,pos.y+bottom,pos.z-depth*size*.5))
    v:GetGrid():FillBox(0,0,0,w-1,h-1,depth-1,true)
    v.destructible,v.evictable=false,false
    v.material=Terrain.HiddenMaterial()
    world:FinalizeVolume(v)
    v:RebuildGeometry()
    return v
end

local function claimed(self,key,trainingKind)
    return key and (self.receipts[key] or (self.wasClaimed and self.wasClaimed(key,trainingKind)))
end

local function orient(node,dx,dz)
    if not Quaternion or (dx*dx+dz*dz)<1e-6 then return end
    node.rotation=Quaternion(math.deg(math.atan(dx,dz)),up)
end

local function registerSite(self,site,itemId,count,pos,faceDx,faceDz)
    local key='site:'..site
    local spent=claimed(self,key)
    local node=self.root:CreateChild(site)
    node.position=pos
    if faceDx and faceDz then orient(node,faceDx,faceDz) end
    local item={id=key,key=key,source='site',itemId=itemId,count=count,position=pos,node=node,spent=spent}
    item.stock,item.pulse=Models.Site(node,itemId,self.materials,spent)
    item.baseCollider=collider(self.world,pos,4,1,0)
    if not spent then item.upperCollider=collider(self.world,pos,3,2,.25) end
    self.entries[item.id]=item
end

local function addSite(self,def)
    local site,itemId,count,x,z,mode,faceX,faceZ=table.unpack(def)
    local wall=mode=='wall'
    local anchor,width=Vector3(x,0,z),wall and .35 or .8
    local pos=landing(self,anchor,nil,width,.9)
    if not pos then
        print('RuinsResources: no walkable ground for '..site)
        return
    end
    local fdx,fdz
    if faceX and faceZ then fdx,fdz=faceX-pos.x,faceZ-pos.z end
    registerSite(self,site,itemId,count,pos,fdx,fdz)
end

local function addCache(self,key,def)
    local pos=landing(self,Vector3(def.x,0,def.z),island(def.x,def.z),.65,.85)
    if not pos then
        print('RuinsResources: no walkable ground for imprint cache '..key)
        return
    end
    local seal=assert(Weapons.Find(Weapons.Imprints[def.class],def.id))
    local node=self.root:CreateChild('ImprintCache_'..key)
    node.position=pos
    local lid=Models.ImprintCache(node,self.materials,seal.rarity)
    local open,available=self.cacheState(key)
    if open then lid.rotation=Quaternion(105,Vector3.RIGHT) end
    node.enabled=open or available
    local id='cache:'..key
    self.entries[id]={id=id,cacheKey=key,source='cache',itemId=seal.id,seal=seal,count=1,
        node=node,lid=lid,position=pos,spent=open,locked=not available}
    if open or available then self.entries[id].baseCollider=collider(self.world,pos,5,2,0,3) end
end

local function treeDrop(self,tree,count,pos,impact)
    local drop=self.entries[tree.dropId]
    if not drop then
        local node=self.root:CreateChild(tree.dropId)
        Models.Drop(node,Catalog.TreeYield.id,self.materials)
        drop={id=tree.dropId,treeKey=tree.key,itemId=Catalog.TreeYield.id,source='drop',node=node,position=pos}
        self.entries[drop.id]=drop
    end
    drop.count=count
    drop.node.position=impact or drop.position
    drop.flight=impact and {origin=impact,elapsed=0} or nil
end

local function restoreTreeDrop(self,tree,count,standoff)
    local x,z=tree.position.x,tree.position.z
    for _,d in ipairs(directions) do
        local ground=clearFloor(self.world,x+d[1]*standoff,z+d[2]*standoff,.25)
        if ground and hasRoom(self,ground,.22) then
            treeDrop(self,tree,count,ground)
            return
        end
    end
end

function R.New(scene,world,options)
    options=options or {}
    local self=setmetatable({root=scene:CreateChild('RuinsResources'),world=world,
        training=options.training==true,cast=options.cast,wasClaimed=options.wasClaimed,
        materials=Models.Materials(),entries={},trees={},receipts={},nextId=0,pulseClock=0},R)
    self.fx=options.fx
    self.treeState,self.cutTree=options.treeState,options.cutTree
    for _,def in ipairs(Catalog.Sites) do addSite(self,def) end
    self.cacheState=options.cacheState
    if self.cacheState then
        for key,def in pairs(Weapons.ImprintCaches) do addCache(self,key,def) end
    end
    if self.treeState and self.cutTree then
        for _,tree in ipairs(options.trees or {}) do
            local key='site:'..tree.id
            if tree.volume and Catalog.IsTreeSiteKey(key) then
                local pos=Vector3(tree.x,tree.y,tree.z)
                local entry={key=key,dropId='timber:'..tree.id,position=pos,volume=tree.volume}
                self.trees[#self.trees+1]=entry
                local _,_,pending=self.treeState(key)
                if pending>0 then restoreTreeDrop(self,entry,pending,(tree.trunk or .45)+.85) end
            end
        end
    end
    return self
end

local TREE_RANGE=3.0

function R:NearestTree(feet)
    local best,distance
    for _,tree in ipairs(self.trees) do
        local d=squareDistance(tree.position,feet)
        if d<=TREE_RANGE^2 and (not best or d<distance) then
            best,distance=tree,d
        end
    end
    if not best then return end
    local anchor=best.position+Vector3(0,1.65,0)
    local hit=obstruction(self,feet+Vector3(0,.95,0),anchor)
    if hit and (hit==true or hit.volume~=best.volume) then return end
    local remaining,cooldown=self.treeState(best.key)
    return anchor,remaining,cooldown
end

-- Only the actual sword sweep against the existing trunk can start a drop.
function R:HitTree(hit,feet,serial)
    if not self.root then return false end
    for _,tree in ipairs(self.trees) do
        if tree.volume==hit.volume then
            if tree.lastSwing==serial or squareDistance(tree.position,feet)>TREE_RANGE^2
                or hit.position.y<feet.y+.2 or hit.normal.y>.55 then return true end
            local sight=obstruction(self,feet+Vector3(0,.95,0),hit.position)
            if sight and (sight==true or sight.volume~=tree.volume) then return true end
            tree.lastSwing=serial
            local previous=self.entries[tree.dropId]
            local pos=previous and previous.position
            if not pos then
                local dx,dz=hit.position.x-feet.x,hit.position.z-feet.z
                local l=math.max(.1,math.sqrt(dx*dx+dz*dz))
                -- Land beside the player, where the third-person camera can see the log.
                pos=clearFloor(self.world,feet.x+dx*.25-dz/l*.65,feet.z+dz*.25+dx/l*.65,.25)
                    or clearFloor(self.world,feet.x,feet.z,.25)
            end
            if not pos then return true end
            local ok,message=self.cutTree(tree.key)
            if ok then
                local _,_,pending=self.treeState(tree.key)
                treeDrop(self,tree,pending,pos,hit.position)
            end
            return true,message
        end
    end
    return false
end

-- safePosition is the player's last walkable ruins position. Use its island
-- when an airborne enemy dies over the gap, with an authored training fallback.
function R:SpawnDrop(kind,position,safePosition)
    local drop=Catalog.EnemyDrops[kind]
    if not self.root or not drop then return nil end
    local trainingKind=self.training and kind or nil
    local key=trainingKind and 'training:'..kind or nil
    if claimed(self,key,trainingKind) then return nil end
    if key and self.entries[key] then return key end -- a previous kill is still on the ground
    local fallback=safePosition or (self.training and Vector3(3,-.01,-5.4) or nil)
    local reference=fallback and Terrain.HasGround(fallback.x,fallback.z) and island(fallback.x,fallback.z) or nil
    local pos=landing(self,position,reference,.32,.55)
    -- A flyer can die behind the still-sealed gate on the very same ring.
    -- An obstructed approach from the last walking position settles on its side.
    if pos and fallback and position and position.y>pos.y+1.0 then
        local lift=Vector3(0,.95,0)
        if obstruction(self,fallback+lift,pos+lift) then pos=nil end
    end
    pos=pos or landing(self,fallback,reference,.32,.55)
    if not pos then
        local rim=reference=='rim' or (not reference and position and island(position.x,position.z)=='rim')
        pos=landing(self,rim and Vector3(0,6,-62) or Vector3(-3,0,-6),reference,.32,.22)
    end
    if not pos then return nil end
    self.nextId=self.nextId+1
    local id=key or 'drop:'..self.nextId
    local node=self.root:CreateChild(id)
    node.position=pos
    Models.Drop(node,drop.id,self.materials)
    self.entries[id]={id=id,itemId=drop.id,count=drop.count,key=key,trainingKind=trainingKind,source='drop',position=pos,node=node}
    return id
end

local function visible(self,feet,item)
    local a=feet+Vector3(0,.95,0)
    local b=item.position+Vector3(0,item.source=='site' and .65 or .27,0)
    local hit=obstruction(self,a,b)
    if not hit then return true end
    -- The target's own trunk/rock shell can be the first surface seen.
    return hit~=true and hit.volume and (hit.volume==item.baseCollider or hit.volume==item.upperCollider)
end

local function target(item,dist)
    if item.source=='cache' then
        return {id=item.id,cacheKey=item.cacheKey,itemId=item.itemId,count=1,source='cache',seal=item.seal,
            name=Weapons.Tiers[item.seal.rarity]..'宝箱',verb='开启',position=item.position,distance=math.sqrt(dist)}
    end
    local name=Catalog.ById[item.itemId].name
    local verb=item.source=='site' and verbs[item.itemId] or '拾取'
    return {id=item.id,key=item.key,treeKey=item.treeKey,itemId=item.itemId,count=item.count,source=item.source,trainingKind=item.trainingKind,
        position=item.position,name=name,verb=verb,distance=math.sqrt(dist)}
end

local function inRange(item,feet)
    if item.spent or item.locked or item.busy or item.flight or math.abs(feet.y-item.position.y)>1.25 then return end
    local dist=squareDistance(item.position,feet)
    local radius=item.source=='site' and (item.itemId=='crystal_ore' and 3.5 or 2.55) or 2.25
    if dist<=radius*radius then return dist end
end

function R:Nearest(feet)
    local best,distance
    for _,item in pairs(self.entries) do
        local d=inRange(item,feet)
        if d and (not best or d<distance or (d==distance and item.id<best.id)) and visible(self,feet,item) then
            best,distance=item,d
        end
    end
    if best then return target(best,distance) end
end

function R:NearestDrop(player,excluded)
    local best,distance
    for _,item in pairs(self.entries) do
        if item.source=='drop' and not item.busy and not item.flight and not excluded[item.itemId] then
            local d=squareDistance(item.position,player)
            if d<=36 and (not best or d<distance or (d==distance and item.id<best.id))
                and visible(self,player,item) then
                best,distance=item,d
            end
        end
    end
    if best then return target(best,distance) end
end

function R:ClaimDrop(id,feet,player,excluded,grant)
    local item=self.entries[id]
    if not item or item.source~='drop' or excluded[item.itemId] or squareDistance(item.position,player)>36
        or squareDistance(item.position,feet)>1 then return false end
    return self:Claim(id,feet,grant)
end

-- Use the same visible, reachable target as the F prompt.
function R:Update(dt,focus)
    if self.fx then self.fx:Update(dt) end
    for _,drop in pairs(self.entries) do
        local flight=drop.flight
        if flight then
            flight.elapsed=flight.elapsed+dt
            local t=math.min(1,flight.elapsed/.32)
            drop.node.position=flight.origin:Lerp(drop.position,t)+Vector3(0,1.2*t*(1-t),0)
            if t==1 then drop.flight=nil end
        end
    end
    local item=focus and self.entries[focus.id]
    local pulse=item and item.pulse
    if pulse~=self.activePulse then
        if self.activePulse then self.activePulse.enabled=false end
        self.activePulse=pulse
        self.pulseClock=0
    end
    if pulse then
        self.pulseClock=self.pulseClock+dt
        local phase=.5-.5*math.cos(self.pulseClock*3.2)
        local alpha=(.10+.18*phase)*math.min(1,self.pulseClock/.16)
        self.materials.veinGlow:SetShaderParameter('MatDiffColor',Variant(Color(.64,.86,1,alpha)))
        pulse.enabled=true
    end
end

function R:Claim(id,feet,grant)
    local item=self.entries[id]
    local d=item and inRange(item,feet)
    if not d or not visible(self,feet,item) then return false end
    item.busy=true
    local data=target(item,d)
    local ok,accepted,message=pcall(grant,data)
    item.busy=false
    if not ok then error(accepted,0) end
    if accepted~=true then return false,message end
    if item.key then self.receipts[item.key]=true end
    if item.source=='cache' then
        item.spent=true
        item.lid.rotation=Quaternion(105,Vector3.RIGHT)
    elseif item.source=='drop' then
        self.entries[id]=nil
        item.node:Remove()
    else
        item.spent=true
        if item.pulse==self.activePulse then self.activePulse=nil end
        item.stock:Remove()
        item.stock=nil
        item.pulse=nil
        if item.upperCollider then self.world:RemoveVolume(item.upperCollider) end
        item.upperCollider=nil
        if item.itemId=='crystal_ore' and self.fx then
            self.fx:Break(item.position+Vector3(0,1.15,0))
        end
    end
    return true,message
end

function R:Refresh()
    if not self.root then return 0 end
    local ruins=rawget(_G,'RUINS')
    if ruins and ruins.world==self.world and ruins.dayNight then
        Models.SetNight(self.materials,ruins.dayNight.nightK)
    end
    local restored=0
    for _,item in pairs(self.entries) do
        if item.source=='cache' and not item.spent then
            local open,available=self.cacheState(item.cacheKey)
            if open then
                item.spent=true
                item.lid.rotation=Quaternion(105,Vector3.RIGHT)
            end
            item.locked=not available
            item.node.enabled=open or available
            if (open or available) and not item.baseCollider then
                item.baseCollider=collider(self.world,item.position,5,2,0,3)
            end
        elseif item.source=='site' and item.spent and self.wasClaimed and not self.wasClaimed(item.key,nil) then
            self.receipts[item.key]=nil
            item.spent=false
            item.stock,item.pulse=Models.Restock(item.node,item.itemId,self.materials)
            if not item.upperCollider then
                item.upperCollider=collider(self.world,item.position,3,2,.25)
            end
            restored=restored+1
        end
    end
    return restored
end

function R:Destroy()
    if self.fx then self.fx:Destroy(); self.fx=nil end
    for _,item in pairs(self.entries) do
        if item.upperCollider then self.world:RemoveVolume(item.upperCollider) end
        if item.baseCollider then self.world:RemoveVolume(item.baseCollider) end
    end
    if self.root then self.root:Remove() end
    self.root,self.world,self.materials,self.activePulse=nil,nil,nil,nil
    self.entries,self.trees,self.receipts={},{},{}
end
return R
