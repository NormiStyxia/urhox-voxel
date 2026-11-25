-- 裂地：五段落在永久地面上的岩片，方向锁定时定位。伤害判定的八边形与时间不变，
-- 这里只管它长什么样：
--   预警  地面被撑开的裂缝逐段推进，缝底透地热，判定范围只描一圈断续的边；碎砂被顶得跳动。
--   破土  一簇带层理的岩片从地下冲出来（平移，不拉伸），略冲过头再坐回去；尘环 + 石屑。
--   冷却  伤害窗口一结束，裂缝和岩片根部的余光同时熄掉，剩下的只是普通石头。
--   崩碎  从尖端往下碎成石片落地，不缩回地里；地上的裂缝随后淡出。
local Fx=require('combat.enemies.actors.RockColossusFx')
---@class RockColossusFault
---@field sections table[]
---@field active boolean
---@field root Node|nil
---@field vfx RockColossusFx|nil
---@field rotation Quaternion
---@field x number
---@field z number
---@field fx number
---@field fz number
---@field yaw number
local Fault={}
Fault.__index=Fault
Fault.COUNT,Fault.FIRST,Fault.GAP=5,1.08,1.15
Fault.HALF_X,Fault.HALF_Z,Fault.CHAMFER=.88,.55,.15
-- RISE 是伤害窗口（玩法）。BURST / SETTLE / HOLD / END 只影响画面。
Fault.IMPACT,Fault.STEP,Fault.RISE,Fault.HOLD,Fault.END=.16,.15,.19,.38,.62
Fault.BURST,Fault.SETTLE,Fault.GONE=.08,.17,.60
local W,D,C=Fault.HALF_X,Fault.HALF_Z,Fault.CHAMFER
local outline={{-W+C,-D},{W-C,-D},{W,-D+C},{W,D-C},{W-C,D},{-W+C,D},{-W,D-C},{-W,-D+C}}
local CRACK_HALF=1.0   -- 裂缝面片的半宽；长度 = GAP，五段首尾相接成一条缝
local LIFT=.05         -- 裂缝面片离地的高度
local CELL=.25         -- 铺地面片的格子：和地表方块对齐，逐格取高度

function Fault.Contains(x,z)
    x,z=math.abs(x),math.abs(z)
    return x<=W and z<=D and x+z<=W+D-C
end

-- 一段 = 三片岩片：一片主刃、两片矮的斜插在两侧。都朝攻击方向前倾，交替偏向左右。
-- 每片是一根四棱的楔：根部埋进地里，往上收窄，顶上是一道斜的断口。
-- 返回三角形 {片号, a, b, c}，顶点 {x, y, z, v}，v = 片内相对高度（0 根部，1 尖端）。
function Fault.Mesh(index,peak)
    peak=peak or 1
    local side=index%2==0 and -1 or 1
    local slabs={
        {x=.05*side,z=0,hw=.52,ht=.20,h=1,lx=.10*side,lz=.15,yaw=12*side},
        {x=-.47*side,z=-.17,hw=.29,ht=.15,h=.62,lx=-.17*side,lz=.10,yaw=-24*side},
        {x=.50*side,z=.21,hw=.25,ht=.13,h=.46,lx=.14*side,lz=.17,yaw=31*side},
    }
    -- 高度比例, 宽, 厚, 沿倾斜方向走了多少, 断口的斜度
    -- 顶上不收成尖：留一道斜着劈开的断口
    local rings={{-.22,1.04,1.06,-.10,0},{.34,.94,.90,.34,0},{.72,.70,.72,.76,.08},{.90,.40,.50,1,.24}}
    local corners={{-1,-1},{1,-1},{1,1},{-1,1}}
    local triangles={}
    for k,s in ipairs(slabs) do
        local a=math.rad(s.yaw)
        local ca,sa=math.cos(a),math.sin(a)
        local h=s.h*peak
        local function ring(r)
            local out={}
            for j,c in ipairs(corners) do
                -- 四个角各错开一点，截面不是规整的矩形
                local jx=1+.14*math.sin(index*2.3+k*1.7+j*2.1)
                local lx,lz=c[1]*s.hw*r[2]*jx,c[2]*s.ht*r[3]
                local y=(r[1]+r[5]*c[1]*side)*h
                out[j]={s.x+lx*ca+lz*sa+s.lx*h*r[4],y,s.z-lx*sa+lz*ca+s.lz*h*r[4],math.max(0,math.min(1,y/h))}
            end
            return out
        end
        local prev=ring(rings[1])
        for i=2,#rings do
            local top=ring(rings[i])
            for j=1,4 do
                local n=j%4+1
                triangles[#triangles+1]={k,prev[j],top[j],top[n]}
                triangles[#triangles+1]={k,prev[j],top[n],prev[n]}
            end
            prev=top
        end
        triangles[#triangles+1]={k,prev[1],prev[3],prev[2]}
        triangles[#triangles+1]={k,prev[1],prev[4],prev[3]}
    end
    return triangles,slabs
end

local function stoneMaterial()
    local mat=Material:new()
    if mat.SetSurfaceShader and mat:SetSurfaceShader('Shaders/BLGL/RockFaultStone.shader') then return mat,true end
    mat:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTexture.xml'))
    mat:SetShaderParameter('MatDiffColor',Variant(Color(.25,.20,.18,1)))
    mat:SetShaderParameter('Roughness',Variant(.9));mat:SetShaderParameter('Metallic',Variant(0.0))
    mat:SetCullMode(CULL_NONE)
    return mat,false
end

-- mode 0：裂地带的一段；mode 1：横扫的扇面。着色器缺失时退回一块暗色的不受光面片。
---@return Material, boolean
function Fault.CrackMaterial(mode)
    local mat=Material:new()
    if mat.SetSurfaceShader and mat:SetSurfaceShader('Shaders/BLGL/RockFaultCrack.shader') then
        mat:SetShaderParameter('mode',Variant(mode+0.0))
        return mat,true
    end
    mat:SetTechnique(0,cache:GetResource('Technique','Techniques/NoTextureUnlit.xml'))
    mat:SetShaderParameter('MatDiffColor',Variant(Color(.20,.07,.05,1)))
    mat:SetCullMode(CULL_NONE)
    return mat,false
end

-- 贴地面片，UV 直接是米（x 横向，z 纵向）。
function Fault.GroundQuad(node,halfX,halfZ,mat)
    local geom=node:CreateComponent('CustomGeometry')
    geom.castShadows=false
    geom:BeginGeometry(0,TRIANGLE_LIST)
    for _,v in ipairs({{-1,-1},{-1,1},{1,1},{-1,-1},{1,1},{1,-1}}) do
        geom:DefineVertex(Vector3(v[1]*halfX,0,v[2]*halfZ));geom:DefineNormal(Vector3.UP)
        if Vector2 then geom:DefineTexCoord(Vector2(v[1]*halfX,v[2]*halfZ)) end
    end
    geom:Commit();geom:SetMaterial(mat)
    return geom
end

-- 把预警面片按地表起伏重新铺一遍：世界网格对齐的小格子，每格向下打一条射线取自己的高度，
-- 高低不平的地砖、台阶不会再把它挡住。顶点在 (fx,fz) 朝向的局部坐标里，UV 仍然是米。
-- radius 给了就只铺圆内（横扫）。
function Fault.Drape(geom,world,cx,cy,cz,fx,fz,halfX,halfZ,radius)
    local abs,floor=math.abs,math.floor
    local ex,ez=abs(fz)*halfX+abs(fx)*halfZ,abs(fx)*halfX+abs(fz)*halfZ
    local reach=radius and (radius+CELL)^2
    local down=Vector3(0,-1,0)
    geom:BeginGeometry(0,TRIANGLE_LIST)
    for i=floor((cx-ex)/CELL),floor((cx+ex)/CELL) do
        for k=floor((cz-ez)/CELL),floor((cz+ez)/CELL) do
            local wx,wz=(i+.5)*CELL,(k+.5)*CELL
            local dx,dz=wx-cx,wz-cz
            local lx,lz=dx*fz-dz*fx,dx*fx+dz*fz
            if abs(lx)<=halfX+CELL and abs(lz)<=halfZ+CELL and (not reach or dx*dx+dz*dz<=reach) then
                local h=0
                if world then
                    local hit=world:RaycastSingle(Ray(Vector3(wx,cy+1.0,wz),down),1.6)
                    if hit.hit and hit.distance>.05 then h=1.0-hit.distance end
                end
                for _,c in ipairs({{0,0},{0,1},{1,1},{0,0},{1,1},{1,0}}) do
                    local px,pz=(i+c[1])*CELL-cx,(k+c[2])*CELL-cz
                    local qx,qz=px*fz-pz*fx,px*fx+pz*fz
                    geom:DefineVertex(Vector3(qx,h+LIFT,qz));geom:DefineNormal(Vector3.UP)
                    if Vector2 then geom:DefineTexCoord(Vector2(qx,qz)) end
                end
            end
        end
    end
    geom:Commit()
end

-- 只在值变了才写 uniform。
local function param(s,mat,name,value)
    local key=mat..name
    if s[key]~=value then
        s[key]=value
        local target=s.mats and s.mats[mat]
        if target and s.shaded[mat] then target:SetShaderParameter(name,Variant(value+0.0)) end
    end
end

local function buildSection(root,i,s,vfx)
    local node=root:CreateChild('fault_'..i)
    local rock=node:CreateChild('shards')
    local marker=node:CreateChild('ground_crack')
    s.mats,s.shaded={},{}
    s.mats.stone,s.shaded.stone=stoneMaterial()
    s.mats.crack,s.shaded.crack=Fault.CrackMaterial(0)
    if s.shaded.crack then
        s.mats.crack:SetShaderParameter('offset',Variant(s.distance))
        s.mats.crack:SetShaderParameter('extent',Variant(Vector3(W,D,C)))
        if Vector2 then s.mats.crack:SetShaderParameter('bounds',Variant(Vector2(CRACK_HALF,Fault.GAP*.5))) end
    end
    s.crackGeom=Fault.GroundQuad(marker,CRACK_HALF,Fault.GAP*.5,s.mats.crack)
    local geom=rock:CreateComponent('CustomGeometry')
    geom.castShadows=true
    geom:BeginGeometry(0,TRIANGLE_LIST)
    local tris,slabs=Fault.Mesh(i,s.peak)
    for f,tri in ipairs(tris) do
        local a,b,c=tri[2],tri[3],tri[4]
        local ux,uy,uz,vx,vy,vz=b[1]-a[1],b[2]-a[2],b[3]-a[3],c[1]-a[1],c[2]-a[2],c[3]-a[3]
        local nx,ny,nz=uy*vz-uz*vy,uz*vx-ux*vz,ux*vy-uy*vx
        local len=math.sqrt(nx*nx+ny*ny+nz*nz)
        if len>1e-7 then
            nx,ny,nz=nx/len,ny/len,nz/len
            -- 法线朝外：背离这片岩片的中轴
            local slab=slabs[tri[1]]
            local mx,mz=(a[1]+b[1]+c[1])/3-slab.x,(a[3]+b[3]+c[3])/3-slab.z
            if nx*mx+nz*mz+ny*.35<0 then nx,ny,nz,b,c=-nx,-ny,-nz,c,b end
            local normal=Vector3(nx,ny,nz)
            local u=tri[1]*.31+f*.07
            for _,pt in ipairs({a,b,c}) do
                geom:DefineVertex(Vector3(pt[1],pt[2],pt[3]));geom:DefineNormal(normal)
                if Vector2 then geom:DefineTexCoord(Vector2(u,pt[4])) end
            end
        end
    end
    geom:Commit();geom:SetMaterial(s.mats.stone)
    s.node,s.rock,s.marker=node,rock,marker
    if vfx then s.grit=vfx:Loop('FaultWarn',node) end
end

function Fault.New(scene)
    local f=setmetatable({sections={},active=false},Fault) --[[@as RockColossusFault]]
    if scene then
        f.root=scene:CreateChild('quarry_fault');f.root.enabled=false
        f.vfx=Fx.Acquire(scene)
    end
    for i=1,Fault.COUNT do
        local s={distance=Fault.FIRST+(i-1)*Fault.GAP,peak=1.40+.15*i,start=Fault.IMPACT+(i-1)*Fault.STEP}
        if f.root then buildSection(f.root,i,s,f.vfx) end
        f.sections[i]=s
    end
    return f
end

local function quiet(s)
    if s.grit and s.gritOn then s.grit:Deactivate() end
    s.gritOn=false
end

function Fault:Lock(e)
    self.x,self.z,self.fx,self.fz=e.position.x,e.position.z,e.fx,e.fz
    self.active=true
    self.yaw=e.yaw
    if self.root then
        self.root.enabled=true
        self.rotation=Quaternion(e.yaw,Vector3.UP)
    end
    local ambient=self.vfx and self.vfx:Light() or 1
    local maxDistance=math.huge
    if e.world then
        local ray=Ray(Vector3(self.x,e.position.y+.5,self.z),Vector3(e.fx,0,e.fz))
        local hit=e.world:RaycastSingle(ray,self.sections[Fault.COUNT].distance+D)
        if hit.hit then maxDistance=hit.distance end
    end
    for _,s in ipairs(self.sections) do
        s.x,s.z=self.x+e.fx*s.distance,self.z+e.fz*s.distance
        local y=e.terrain.GroundHeight(s.x,s.z)
        local highest=y or e.position.y
        s.valid=s.distance+D<maxDistance and y~=nil and y~=e.terrain.VOID_Y
        if s.valid then
            for _,corner in ipairs(outline) do
                local cx=s.x+e.fz*corner[1]+e.fx*corner[2]
                local cz=s.z-e.fx*corner[1]+e.fz*corner[2]
                local cy=e.terrain.GroundHeight(cx,cz)
                if not cy or cy==e.terrain.VOID_Y or math.abs(cy-y)>.32 then s.valid=false;break end
                highest=math.max(highest,cy)
            end
        end
        if not s.valid then maxDistance=0 end -- no propagation through voids or obstacles
        s.y,s.height,s.warn,s.erupted,s.crumbled=y or e.position.y,0,s.valid,false,false
        quiet(s)
        param(s,'crack','reveal',-.1);param(s,'crack','heat',.42);param(s,'crack','danger',.62)
        param(s,'crack','flash',0);param(s,'crack','fade',1)
        param(s,'crack','ambient',ambient)
        param(s,'stone','heat',0);param(s,'stone','erode',0)
        -- 落在台阶边上时，露在低处的岩片根部不画
        param(s,'stone','ground_y',s.y-.45)
        s.surface=nil
        if s.node then
            s.node.enabled=s.valid;s.node.position=Vector3(s.x,s.y,s.z);s.node.rotation=self.rotation
            -- 地砖、镶边这类铺在地形上的薄层不在高度图里：往下打几条射线，裂缝贴在真正看得见的那一层上
            if s.valid and e.world then
                for k=0,#outline do
                    local c=outline[k]
                    local cx,cz=s.x,s.z
                    if c then cx,cz=s.x+e.fz*c[1]+e.fx*c[2],s.z-e.fx*c[1]+e.fz*c[2] end
                    local hit=e.world:RaycastSingle(Ray(Vector3(cx,s.y+.6,cz),Vector3(0,-1,0)),.6)
                    if hit.hit and hit.distance>.05 then highest=math.max(highest,s.y+.6-hit.distance) end
                end
            end
            s.surface=highest
            s.marker.position=Vector3(0,0,0)
            if s.valid then Fault.Drape(s.crackGeom,e.world,s.x,s.y,s.z,e.fx,e.fz,CRACK_HALF,Fault.GAP*.5) end
            s.marker.enabled=s.warn;s.rock.enabled=false
        end
    end
end

-- 预警：裂缝从拳头落点往前一段段撕开；地热随蓄力变亮；判定范围的描边在最后一拍亮起。
-- 整条缝带同时在红色里搏动：越接近出手幅度越大，远处也能看出"要来了"。
function Fault:Telegraph(progress)
    if not self.active then return end
    local late=math.max(0,math.min(1,(progress-.72)/.2))
    local flash=(.45+.55*progress)*(.5+.5*math.sin(progress*math.pi*6.6-1.57))
    for i,s in ipairs(self.sections) do
        if s.valid and not s.erupted then
            local reveal=math.max(-.1,math.min(1.6,progress*6.55-(i-1)))
            param(s,'crack','reveal',reveal)
            param(s,'crack','heat',.42+.83*progress)
            param(s,'crack','danger',.62+.38*late)
            param(s,'crack','flash',flash)
            if s.grit and not s.gritOn and reveal>=.6 then
                s.gritOn=true
                s.grit:SetFloatParameter('Light',self.vfx:Light())
                s.grit:Activate(true)
            end
        end
    end
end
Fault.Brush=Fault.Telegraph

-- 岩片露出地面的比例：BURST 内冲到略过头，SETTLE 前坐回原位。
local function emerge(age)
    if age<Fault.BURST then
        local u=1-age/Fault.BURST
        return 1.07*(1-u*u*u)
    elseif age<Fault.SETTLE then
        local u=(age-Fault.BURST)/(Fault.SETTLE-Fault.BURST)
        return 1+.07*math.cos(u*math.pi*1.5)*(1-u)
    end
    return 1
end

function Fault:Step(e,t,dt,target)
    if not self.active then return end
    local dx,dz=target.x-self.x,target.z-self.z
    local x,z=dx*self.fz-dz*self.fx,dx*self.fx+dz*self.fz
    for i,s in ipairs(self.sections) do
        local age=t-s.start
        if s.valid and age<0 then
            -- 还没轮到的段：越接近自己的破土时刻，描边和地热越亮
            local near=math.max(0,1+age/Fault.STEP)
            param(s,'crack','danger',1);param(s,'crack','heat',1+.6*near)
        elseif s.valid then
            if not s.erupted then
                s.erupted=true
                quiet(s)
                param(s,'crack','flash',0)
                if self.vfx then self.vfx:Erupt(s.x,s.surface or s.y,s.z,self.rotation)
                else
                    local side=i%2==0 and -1 or 1
                    local ax,az=self.fz*side,-self.fx*side
                    e.dust.pos=Vector3(s.x-ax*.79,s.y+.08,s.z-az*.79)
                    e.particles:Emit(e,e.dust)
                    e.chips.pos=Vector3(s.x+ax*.76,s.y+.16,s.z+az*.76)
                    e.chips.normal=Vector3(ax*.65,.76,az*.65)
                    e.particles:Emit(e,e.chips)
                end
            end
            s.warn=false
            local rise=math.min(1,math.max(.09,age/Fault.RISE))
            local up=age<Fault.GONE and emerge(age) or 0
            s.height=s.peak*math.min(1,up)
            -- 伤害窗口一过就不再是危险：描边立刻关，余光在 0.1 秒内熄掉
            local live=age<Fault.RISE
            local cool=math.max(0,1-math.max(0,age-Fault.RISE)/.10)
            param(s,'crack','danger',live and 1 or 0)
            param(s,'crack','heat',live and 1.6 or 1.2*cool)
            param(s,'stone','heat',live and 1 or cool*.8)
            param(s,'crack','fade',math.max(0,math.min(1,(Fault.END-age)/.22)))
            local erode=math.max(0,math.min(1,(age-Fault.HOLD)/(Fault.GONE-Fault.HOLD)))
            param(s,'stone','erode',erode)
            if not s.crumbled and age>=Fault.HOLD then
                s.crumbled=true
                if self.vfx then self.vfx:Crumble(s.x,s.surface or s.y,s.z,self.rotation) end
            end
            if s.node then
                s.marker.enabled=age<Fault.END
                -- 着色器缺失时没有逐像素崩碎，岩片到崩碎时刻直接换成碎屑
                s.rock.enabled=up>0 and (s.shaded.stone or not s.crumbled)
                if s.rock.enabled then s.rock.position=Vector3(0,(s.surface or s.y)-s.y+s.peak*(up-1),0) end
            end
            if not e.attackHit and age-dt<Fault.RISE and Fault.Contains(x,z-s.distance)
                and target.y+1.6>=s.y and target.y<=(s.surface or s.y)+s.peak*rise then
                e:DamagePlayer(target,e.attack.range+1,nil,false,true)
            end
            if age-dt<Fault.RISE and not e.companionHit and e.combat and e.combat.CompanionPos then
                local p=e.combat.CompanionPos()
                if p and p.y+1.6>=s.y and p.y<=(s.surface or s.y)+s.peak*rise then
                    local px,pz=p.x-self.x,p.z-self.z
                    if Fault.Contains(px*self.fz-pz*self.fx,px*self.fx+pz*self.fz-s.distance) then
                        e:DamageCompanion(p,e.attack.range+1,nil,false)
                    end
                end
            end
        end
    end
end

-- 被打断 / 结束：还立着的岩片当场崩掉，不留任何会被误读成危险的东西。
function Fault:Clear()
    for _,s in ipairs(self.sections) do
        if self.active and self.vfx and s.erupted and not s.crumbled and s.height>0 then
            self.vfx:Crumble(s.x,s.surface or s.y,s.z,self.rotation)
        end
        quiet(s)
        s.warn,s.erupted,s.crumbled,s.height=false,false,false,0
        if s.node then s.marker.enabled=false;s.rock.enabled=false end
    end
    self.active=false
    if self.root then self.root.enabled=false end
end
function Fault:Destroy()
    self:Clear()
    if self.root then self.root:Remove();self.root=nil end
end
return Fault
