local Furniture=require('ruins.HomeFurniture')
local Upper=require('ruins.HomeHouseUpper').Footprint
local Perch=require('ruins.DragonLandingPerch')
local Placement={STEP=.25,LIMIT=128}
Placement.__index=Placement
local savePath='home-furniture-v1.json'
local MAX_BYTES=65536
local function snap(n) return math.floor(n/Placement.STEP+.5)*Placement.STEP end
local function finite(x) return type(x)=='number' and x==x and math.abs(x)<math.huge end

---@class HomeFurnitureRecord
---@field id string
---@field x number island-local metres
---@field y number
---@field z number
---@field yaw integer
local function copy(r) return {id=r.id,x=r.x,y=r.y,z=r.z,yaw=r.yaw} end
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

local function valid(r)
    return type(r)=='table' and Furniture.byId[r.id] and finite(r.x) and finite(r.y) and finite(r.z)
        and finite(r.yaw) and r.yaw>=0 and r.yaw<360 and r.yaw%90==0
        and math.abs(r.x)<=35 and math.abs(r.z)<=28 and r.y>=-.5 and r.y<=14
        and r.x==snap(r.x) and r.z==snap(r.z)
end

function Placement.Decode(raw)
    if type(raw)~='string' or #raw>MAX_BYTES then return nil,'布局过大或格式错误' end
    local ok,doc=pcall(cjson.decode,raw)
    if not ok or type(doc)~='table' or doc.version~=1 or type(doc.items)~='table' then return nil,'不支持的布局格式' end
    local rows,boxes={},{}
    for k,r in pairs(doc.items) do
        if type(k)~='number' or k%1~=0 or k<1 or k>Placement.LIMIT or not valid(r) then return nil,'无效的家具记录' end
        rows[k]=copy(r)
    end
    local count=0
    for _ in pairs(rows) do count=count+1 end
    for i=1,count do
        if not rows[i] then return nil,'家具记录缺项' end
        local b=bounds(rows[i])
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
local function read(path,self)
    if not fileSystem:FileExists(path) then return end
    local f=File(path,FILE_READ)
    if not f or not f:IsOpen() then return end
    local raw=f:GetSize()<=MAX_BYTES and f:ReadLine()
    f:Close()
    if type(raw)=='string' then
        if not self.visiting and raw==self.savedLayout then return self.rows,raw end
        return Placement.Decode(raw),raw
    end
end
local function write(raw)
    local f=File(savePath..'.tmp',FILE_WRITE)
    if not f or not f:IsOpen() then return false end
    local ok=f:WriteLine(raw)
    f:Close()
    if not ok then return false end
    if fileSystem:FileExists(savePath) then
        if fileSystem:FileExists(savePath..'.bak') and not fileSystem:Delete(savePath..'.bak') then return false end
        if not fileSystem:Rename(savePath,savePath..'.bak') then return false end
    end
    return fileSystem:Rename(savePath..'.tmp',savePath)
end

function Placement.New(world,scene,home,ports)
    Furniture.Setup(world)
    return setmetatable({world=world,scene=scene,home=home,ports=ports,rows={},objects={},owned={},
        selected=1,yaw=0,clock=0},Placement)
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
    local rows,raw=read(savePath,self)
    if not rows then rows,raw=read(savePath..'.bak',self) end
    if rows==self.rows and self.stage==self.home.GetHouseStage() then
        self:Exit()
        return
    end
    self.savedLayout=rows and raw
    rows=rows or {}
    self.rows,self.visiting=rows,false
    self:Refresh()
end
-- Read-only visiting on a dedicated instance or on the live island. Restore()
-- returns to the owner's disk snapshot. Parsing completes before any mutation.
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
                return false,'请将挂架背面对准实体墙，R 调整方向'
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
function Placement:Enter()
    if self.visiting or not self.ports.available() then return false end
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
end
function Placement:Select(id)
    for i,item in ipairs(Furniture.items) do if item.id==id then self.selected=i;self.last=nil;return true end end
    return false
end
function Placement:Rotate()
    self.yaw=(self.yaw+90)%360
    self.last=nil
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
    local item=Furniture.items[self.selected]
    local label=('[%d/%d] %s · '):format(self.selected,#Furniture.items,item.name)
    local hanging=item.id=='weapon_rack'
    if self.target or not hit.hit or (hanging and math.abs(hit.normal.y)>.12) or (not hanging and hit.normal.y<.85) then
        if self.ghost then for _,v in ipairs(self.ghost) do v:GetNode():SetDeepEnabled(false) end end
        if self.gridNode then self.gridNode.enabled=false end
        self.last=nil
        local action=self.target and 'Delete 收回 '..Furniture.byId[self.rows[self.target].id].name
            or (hanging and '将准星对准墙面' or '请将准星对准地面')
        self.hint=label..action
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
    self.hint=label..(why or 'Enter 放置')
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
    self.clock=0
    self:Update(0)
    local r=self.candidate
    if not r then return false,'请瞄准空地' end
    if #self.rows>=Placement.LIMIT then return false,'家具数量已满' end
    local ok,why=self:Site(r,true)
    if not ok then return false,why end
    local i=#self.rows+1
    self.rows[i]=copy(r)
    local built,err=pcall(self.Spawn,self,i)
    if not built then self.rows[i]=nil;return false,tostring(err) end
    local raw=self:ExportLayout()
    local saved,result=pcall(write,raw)
    if not saved or not result then
        for _,v in ipairs(self.objects[i]) do self.owned[v]=nil end
        Furniture.Remove(self.world,self.objects[i]);self.objects[i],self.rows[i]=nil,nil
        return false,'存盘失败，请重试'
    end
    self.savedLayout=raw
    self.last=nil
    return true,'已放置 '..Furniture.byId[r.id].name
end
function Placement:RemoveTarget()
    if not self.active or self.visiting then return false end
    self.clock=0
    self:Update(0)
    local i=self.target
    local r=i and self.rows[i]
    if not r or (self.ports.player()-self:World(r)):Length()>7 then return false,'请靠近并瞄准家具' end
    table.remove(self.rows,i)
    local raw=self:ExportLayout()
    local ok,saved=pcall(write,raw)
    if not ok or not saved then table.insert(self.rows,i,r);return false,'存盘失败，请重试' end
    self.savedLayout=raw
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
    if key==KEY_U and (self.active or self.ports.available()) then
        if not repeated then
            if self.active then self:Exit() else self:Enter() end
        end
        return true
    end
    if not self.active then return false end
    if not repeated then
        local ok,message
        if key==KEY_ESCAPE then self:Exit()
        elseif key==KEY_LEFT or key==KEY_RIGHT then
            self.selected=(self.selected-1+(key==KEY_RIGHT and 1 or -1))%#Furniture.items+1
            self.last=nil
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
