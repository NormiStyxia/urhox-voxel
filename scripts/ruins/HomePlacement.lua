local Furniture=require('ruins.HomeFurniture')
local Data=require('ruins.HomeFurnitureData')
local Store=require('combat.WeaponStore')
local Upper=require('ruins.HomeHouseUpper').Footprint
local Perch=require('ruins.DragonLandingPerch')
local Placement={STEP=Data.STEP,LIMIT=Data.LIMIT}
Placement.__index=Placement
local savePath='home-furniture-v1.json'
local MAX_BYTES=65536
local snap,valid=Data.Snap,Data.Valid

---@class HomeFurnitureRecord
---@field id string
---@field x number island-local metres
---@field y number
---@field z number
---@field yaw integer
local function bounds(r)
    local item=Furniture.byId[r.id]
    local lx,hx=item.min[1],item.max[1]
    local lz,hz=item.min[3],item.max[3]
    if r.yaw==90 then lx,hx,lz,hz=lz,hz,-hx,-lx
    elseif r.yaw==180 then lx,hx,lz,hz=-hx,-lx,-hz,-lz
    elseif r.yaw==270 then lx,hx,lz,hz=-hz,-lz,lx,hx end
    return {x=r.x+lx,X=r.x+hx,z=r.z+lz,Z=r.z+hz,y=r.y,Y=r.y+item.max[2]}
end
Placement.Bounds=bounds
local function intersects(a,b)
    return a.x<b.X-.001 and a.X>b.x+.001 and a.z<b.Z-.001 and a.Z>b.z+.001
        and a.y<b.Y-.001 and a.Y>b.y+.001
end

function Placement.Decode(raw)
    if type(raw)~='string' or #raw>MAX_BYTES then return nil,'布局过大或格式错误' end
    local ok,doc=pcall(cjson.decode,raw)
    if not ok or type(doc)~='table' or doc.version~=1 or type(doc.items)~='table' then return nil,'不支持的布局格式' end
    local rows=Data.CopyLayout(doc.items)
    if not rows then return nil,'无效的家具记录' end
    local boxes={}
    for i,r in ipairs(rows) do
        local b=bounds(r)
        for _,other in ipairs(boxes) do if intersects(b,other) then return nil,'家具有重叠' end end
        boxes[i]=b
    end
    return rows
end

local function encode(rows)
    -- Lua cjson encodes an empty table as {}; keep the wire shape an array.
    if #rows==0 then return '{"version":1,"items":[]}' end
    return cjson.encode({version=1,items=rows})
end
local function readLegacy(path)
    local f
    local ok,rows=pcall(function()
        if not fileSystem:FileExists(path) then return end
        f=File(path,FILE_READ)
        if f and f:IsOpen() and f:GetSize()<=MAX_BYTES then return Placement.Decode(f:ReadLine()) end
    end)
    if f then pcall(function() f:Close() end) end
    if ok then return rows end
end

function Placement.New(world,scene,home,ports)
    Furniture.Setup(world)
    return setmetatable({world=world,scene=scene,home=home,ports=ports,rows={},objects={},owned={},
        yaw=0,clock=0},Placement)
end
function Placement:Rig()
    return self.ports.rig and self.ports.rig()
end
function Placement:IsTouch()
    return self.ports.touch and self.ports.touch()
end
function Placement:Stock(id)
    local rig=self:Rig()
    local progress=rig and rig.config and rig.config.progress
    return progress and progress.furniture and progress.furniture[id] or 0
end
function Placement:World(r)
    local h=self.home
    return Vector3(h.x+r.x,h.base+r.y,h.z+r.z)
end
function Placement:ExportLayout() return encode(self.rows) end
function Placement:Forget()
    for _,object in pairs(self.objects) do Furniture.Remove(self.world,object) end
    self.objects,self.owned={},{}
end
function Placement:Spawn(i)
    local r=self.rows[i]
    local object=Furniture.Build(self.world,r.id,self:World(r),r.yaw)
    self:Track(i,object)
end
function Placement:Track(i,object)
    self.objects[i]=object
    for _,v in ipairs(object) do self.owned[v]=i end
end

-- A record remains in the layout when a floor is currently rewound or obstructed.
-- Recheck after a stage change, so it can return on its original floor.
function Placement:Refresh()
    self:Exit()
    self:Forget()
    self.stage=self.home.GetHouseStage()
    for i,r in ipairs(self.rows) do
        if self:Site(r,false) then self:Spawn(i) end
    end
end
function Placement:Restore()
    local rig=self:Rig()
    local progress=rig and rig.config and rig.config.progress
    local rows=progress and progress.furnitureLayout
    self.legacyPending=nil
    if not rows then
        rows=readLegacy(savePath) or readLegacy(savePath..'.bak')
        if rows then
            local ok,why=Store.MigrateFurniture(rig,rows)
            if not ok then self.legacyPending=why end
        end
    end
    rows=rows or {}
    if not self.visiting and self.stage==self.home.GetHouseStage() and Data.SameLayout(rows,self.rows) then
        self:Exit()
        return
    end
    self.rows,self.visiting=Data.CopyLayout(rows),false
    self:Refresh()
end
-- Read-only visiting on a dedicated instance or on the live island. Restore()
-- returns to the owner's progress. Parsing completes before any mutation.
function Placement:LoadLayout(raw)
    local rows,why=Placement.Decode(raw)
    if not rows then return false,why end
    local previous,wasVisiting=self.rows,self.visiting
    self.rows,self.visiting=rows,true
    local ok,err=pcall(self.Refresh,self)
    if not ok then
        self.rows,self.visiting=previous,wasVisiting
        self:Refresh()
        return false,tostring(err)
    end
    return true
end

local function onFloor(self,x,y,z)
    local h=self.home
    if h.Safe(h.x+x,h.base+y,h.z+z) then return true end
    if x>Upper.x0 and x<Upper.x1 and z>Upper.z0 and z<Upper.z1 then
        local stage=h.GetHouseStage()
        return math.abs(y-.75)<.08 or (stage>=2 and math.abs(y-Upper.second-.25)<.08)
            or (stage>=3 and math.abs(y-Upper.third-.25)<.08)
    end
    return false
end

-- Conservative occupied-cell test in each collider's own voxel grid. The
-- rotated world box can overestimate at diagonals, permitting contact at floors
-- and rejecting thin walls that spaced ray samples would miss.
function Placement:Clear(b)
    local h=self.home
    local center=self:World({x=(b.x+b.X)/2,y=(b.y+b.Y)/2,z=(b.z+b.Z)/2})
    local radius=math.sqrt((b.X-b.x)^2+(b.Y-b.y)^2+(b.Z-b.z)^2)*.5
    for i=0,self.world:GetVolumeCount()-1 do
        local v=self.world:GetVolume(i)
        if v and v.collisionMask~=0 and (v.collisionLayer & 1)~=0 and v:IsCollidable() and not self.owned[v] then
            local n,g=v:GetNode(),v:GetGrid()
            local size,d=v.voxelSize,g:GetDimensions()
            local p=n:WorldToLocal(center)
            local scale=n.worldScale
            local function nearAxis(a,length,s)
                return a>=-radius/s and a<=length*size+radius/s
            end
            if nearAxis(p.x,d.x,math.abs(scale.x)) and nearAxis(p.y,d.y,math.abs(scale.y))
                and nearAxis(p.z,d.z,math.abs(scale.z)) then
                local lo,hi={math.huge,math.huge,math.huge},{-math.huge,-math.huge,-math.huge}
                for _,x in ipairs({b.x+.003,b.X-.003}) do for _,y in ipairs({b.y+.009,b.Y-.003}) do
                    for _,z in ipairs({b.z+.003,b.Z-.003}) do
                        local q=n:WorldToLocal(Vector3(x+h.x,y+h.base,z+h.z))
                        for k,val in ipairs({q.x,q.y,q.z}) do
                            lo[k]=math.min(lo[k],math.floor(val/size))
                            hi[k]=math.max(hi[k],math.floor(val/size))
                        end
                    end
                end end
                for x=math.max(0,lo[1]),math.min(d.x-1,hi[1]) do
                    for y=math.max(0,lo[2]),math.min(d.y-1,hi[2]) do
                        for z=math.max(0,lo[3]),math.min(d.z-1,hi[3]) do if g:IsSolid(x,y,z) then return false end end
                    end
                end
            end
        end
    end
    return true
end

function Placement:Site(r,live)
    if not valid(r) then return false,'位置超出家园网格' end
    local b=bounds(r)
    local h=self.home
    -- Leave the player's fast-travel landing clear on subsequent visits.
    if intersects(b,{x=4.5,X=5.5,z=-12.5,Z=-11.5,y=0,Y=1.9}) then return false,'请为家园落点留出通道' end
    local hanging=r.id=='weapon_rack'
    if hanging then
        local at=self:World(r)
        local rot=Quaternion(r.yaw,Vector3.UP)
        local back=rot*Vector3.FORWARD
        for _,x in ipairs({-.51,.51}) do
            local mount=at+rot*Vector3(x,.42,.16)
            local wall=self.world:RaycastSingle(Ray(mount,back),.16,1)
            if not wall.hit or wall.normal:DotProduct(back)>-.9 or self.owned[wall.volume] then
                return false,self:IsTouch() and '请将挂架背面对准实体墙，点击「旋转」调整方向'
                    or '请将挂架背面对准实体墙，R 调整方向'
            end
        end
    end
    for _,x in ipairs({b.x+.012,(b.x+b.X)/2,b.X-.012}) do
        for _,z in ipairs({b.z+.012,(b.z+b.Z)/2,b.Z-.012}) do
            local pos=Vector3(h.x+x,h.base+r.y+.12,h.z+z)
            local hit=self.world:RaycastSingle(Ray(pos,Vector3.DOWN),hanging and 2.6 or .24,1)
            if not hit.hit or hit.normal.y<.85 or self.owned[hit.volume]
                or (not hanging and math.abs(hit.position.y-h.base-r.y)>.035) then return false,'家具底部缺少平整支撑' end
            if not onFloor(self,x,hit.position.y-h.base,z) or Perch.Distance(x,z)<Perch.radius+.25 then
                return false,'请选平整的安全地面或室内楼板'
            end
        end
    end
    if not self:Clear(b) then return false,'此处有建筑或设施' end
    if not live then return true end
    for _,other in ipairs(self.rows) do if intersects(b,bounds(other)) then return false,'此处已有家具' end end
    local player,others=self.ports.occupants()
    local function blocked(p,radius,height)
        local x,y,z=p.x-h.x,p.y-h.base,p.z-h.z
        return intersects(b,{x=x-radius,X=x+radius,y=y-.02,Y=y+height,z=z-radius,Z=z+radius})
    end
    if blocked(player,.36,1.7) then return false,'请让开家具占地' end
    for _,o in ipairs(others or {}) do if blocked(o.base,o.radius,o.height) then return false,'搭档占用了这块地面' end end
    if (player-self:World(r)):Length()>7 then return false,'请靠近摆放位置' end
    return true
end

function Placement:Tint(ok)
    local c=ok and Color(.36,.84,.65,1) or Color(.92,.31,.23,1)
    if self.ghostShader then self.material:SetShaderParameter('tint_color',Variant(c))
    else self.material:SetShaderParameter('MatDiffColor',Variant(Color(c.r,c.g,c.b,.49))) end
    self.gridMaterial:SetShaderParameter('MatDiffColor',Variant(Color(c.r,c.g,c.b,.55)))
end
function Placement:Enter(id)
    if self.visiting or not self.ports.available() then return false,'暂时无法布置家具' end
    id=id or self.selected
    if self.legacyPending then
        self:Restore()
        if self.legacyPending then return false,self.legacyPending end
    end
    if id~=nil then
        local ok,why=self:Select(id)
        if not ok then return false,why end
    end
    if self.active then return true end
    self.active=true
    if not self.material then
        -- Voxel vertex colours carry palette indices, so the ghost must look up the palette.
        local m=Material:new()
        if m:SetSurfaceShader('Shaders/BLGL/HomeGhostVoxel.shader') then
            m:SetSurfaceTexture('palette_tex',self.world:GetPaletteTexture())
            self.ghostShader=true
        else
            print('HomePlacement: HomeGhostVoxel.shader failed, using flat ghost')
            m:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTextureAlpha.xml'))
        end
        self.material=m
        local g=Material:new()
        g:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTextureAlpha.xml'))
        self.gridMaterial=g
    end
    self:Update(1)
    return true
end
function Placement:Exit()
    self.active=false
    if self.ghost then Furniture.Remove(self.world,self.ghost) end
    if self.gridNode then self.gridNode:Remove() end
    self.ghost,self.gridNode,self.candidate,self.target,self.last=nil,nil,nil,nil,nil
    self.selected=nil
end
function Placement:Select(id)
    if id~=nil then
        if not Furniture.byId[id] then return false,'家具图纸无效' end
        if self:Stock(id)<=0 then return false,'这件家具尚未制作' end
    end
    self.selected,self.last,self.clock=id,nil,0
    return true
end
function Placement:Rotate()
    if not self.selected then return end
    self.yaw=(self.yaw+90)%360
    self.last,self.clock=nil,0
end
function Placement:Cycle(direction)
    local current=direction>0 and 0 or 1
    for i,item in ipairs(Furniture.items) do
        if item.id==self.selected then current=i;break end
    end
    local count=#Furniture.items
    for step=1,count do
        local item=Furniture.items[(current-1+direction*step)%count+1]
        if self:Stock(item.id)>0 then self:Select(item.id);return end
    end
end
function Placement:Grid()
    if self.gridNode then return end
    self.gridNode=self.scene:CreateChild('HomePlacementGrid')
    local g=self.gridNode:CreateComponent('CustomGeometry')
    g:BeginGeometry(0,LINE_LIST)
    for i=-8,8 do
        local at=i*Placement.STEP
        g:DefineVertex(Vector3(at,0,-2));g:DefineVertex(Vector3(at,0,2))
        g:DefineVertex(Vector3(-2,0,at));g:DefineVertex(Vector3(2,0,at))
    end
    g:Commit()
    g:SetMaterial(0,self.gridMaterial)
    g.castShadows=false
end
function Placement:Update(dt)
    if self.stage~=self.home.GetHouseStage() then self:Refresh() end
    if not self.active then return end
    if not self.ports.available() then self:Exit();return end
    self.clock=self.clock-dt
    if self.clock>0 then return end
    self.clock=.10
    local hit=self.ports.aim()
    self.target=hit.hit and self.owned[hit.volume] or nil
    self.candidate=nil
    local item=Furniture.byId[self.selected]
    local stock=item and self:Stock(item.id) or 0
    local label=item and ('%s ×%d · '):format(item.name,stock) or ''
    local hanging=item and item.id=='weapon_rack'
    local touch=self:IsTouch()
    if self.target or stock==0 or not hit.hit
        or (hanging and math.abs(hit.normal.y)>.12) or (not hanging and hit.normal.y<.85) then
        if self.ghost then for _,v in ipairs(self.ghost) do v:GetNode():SetDeepEnabled(false) end end
        if self.gridNode then self.gridNode.enabled=false end
        self.last=nil
        if self.target then
            local action=touch and '点击「收回」' or 'Delete 收回'
            self.hint=action..' '..Furniture.byId[self.rows[self.target].id].name
        elseif stock==0 then
            self.hint=label..'将准星对准要收回的家具'
        else
            self.hint=label..(hanging and '将准星对准墙面' or '请将准星对准地面')
        end
        return
    end
    local p=hanging and hit.position+hit.normal*.25 or hit.position
    local r={id=item.id,x=snap(p.x-self.home.x),y=math.floor((p.y-self.home.base)*1024+.5)/1024,
        z=snap(p.z-self.home.z),yaw=self.yaw}
    if hanging then r.y=snap(r.y) end
    local last=self.last
    local changed=not last or last.x~=r.x or last.y~=r.y or last.z~=r.z or last.yaw~=r.yaw or last.id~=r.id
    if not changed then self.candidate=last;return end
    self.last,self.candidate=r,r
    local ok,why=self:Site(r,true)
    self.hint=label..(why or (touch and '点击「放置」' or 'Enter 放置'))
    self:Tint(ok)
    local q=self:World(r)
    if self.ghost and (self.ghostId~=r.id or self.ghostYaw~=r.yaw) then
        Furniture.Remove(self.world,self.ghost);self.ghost=nil
    end
    if not self.ghost then
        self.ghost=Furniture.Build(self.world,r.id,q,r.yaw,self.material)
        self.ghostId,self.ghostYaw,self.ghostPos=r.id,r.yaw,q
    else
        for _,v in ipairs(self.ghost) do
            local n=v:GetNode()
            n:SetDeepEnabled(true)
            n.worldPosition=n.worldPosition+(q-self.ghostPos)
        end
        self.ghostPos=q
    end
    self:Grid()
    self.gridNode.enabled=true
    self.gridNode.worldPosition=q+Vector3(0,.012,0)
end
function Placement:Place()
    if not self.active or self.visiting then return false end
    if self.legacyPending then return false,self.legacyPending end
    if not self.selected then return false,'请先选择要放置的家具' end
    if self:Stock(self.selected)<=0 then return false,'这件家具尚未制作' end
    self.clock=0
    self:Update(0)
    local r=self.candidate
    if not r then return false,'请瞄准空地' end
    if #self.rows>=Placement.LIMIT then return false,'家具数量已满' end
    local ok,why=self:Site(r,true)
    if not ok then return false,why end
    -- Build before charging. The scene only adopts the volumes after the
    -- progress commit; a failed commit discards the staged volumes.
    local built,object=pcall(Furniture.Build,self.world,r.id,self:World(r),r.yaw)
    if not built then
        print('HomePlacement: could not build furniture: '..tostring(object))
        return false,'家具暂时无法放置'
    end
    local saved,message=Store.PlaceFurniture(self:Rig(),r,self.rows)
    if not saved then
        Furniture.Remove(self.world,object)
        return false,message
    end
    local i=#self.rows+1
    self.rows[i]=Data.Copy(r)
    self:Track(i,object)
    self.last,self.clock=nil,0
    return true,'已放置 '..Furniture.byId[r.id].name
end
function Placement:RemoveTarget()
    if not self.active or self.visiting then return false end
    if self.legacyPending then return false,self.legacyPending end
    self.clock=0
    self:Update(0)
    local i=self.target
    local r=i and self.rows[i]
    if not r or (self.ports.player()-self:World(r)):Length()>7 then return false,'请靠近并瞄准家具' end
    local saved,message=Store.ReclaimFurniture(self:Rig(),i,self.rows)
    if not saved then return false,message end
    table.remove(self.rows,i)
    for _,v in ipairs(self.objects[i]) do self.owned[v]=nil end
    Furniture.Remove(self.world,self.objects[i])
    for j=i,#self.rows do
        self.objects[j]=self.objects[j+1]
        for _,v in ipairs(self.objects[j] or {}) do self.owned[v]=j end
    end
    self.objects[#self.rows+1],self.target,self.last=nil,nil,nil
    return true,'已收回 '..Furniture.byId[r.id].name
end
function Placement:Key(key,repeated)
    if key==KEY_U and self.active then
        if not repeated then self:Exit() end
        return true
    end
    if not self.active then return false end
    if not repeated then
        local ok,message
        if key==KEY_ESCAPE then self:Exit()
        elseif key==KEY_LEFT or key==KEY_RIGHT then
            self:Cycle(key==KEY_RIGHT and 1 or -1)
        elseif key==KEY_R then self:Rotate()
        elseif key==KEY_RETURN then ok,message=self:Place()
        elseif key==KEY_DELETE or key==KEY_BACKSPACE then ok,message=self:RemoveTarget() end
        if message then self.ports.say(message) end
    end
    return true
end
function Placement:Destroy()
    self:Exit();self:Forget()
    self.material=nil
end
return Placement
