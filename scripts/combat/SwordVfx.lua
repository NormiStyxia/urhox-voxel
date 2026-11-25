-- 剑攻击面片特效：全部是扁平的卡通面片（SwordSheet.shader），没有方块，也没有随机飞散。
-- 因果顺序：
--   * 挥动：刀光带只出现在剑刃已经扫过的地方，是一道两头尖、中间宽的完整月牙，尖端贴着当前剑刃
--   * 消失：先完整停留一会儿，再按各段的年龄从内侧向外缘撕开，最老的尾部先没，最后只剩外缘一线
--   * 打击点：命中那一帧在接触点出尖刺爆闪 + 一道沿挥砍方向的切线，薄片顺着剑的去向甩出
--   * 终结落地：落点一记贴地爆闪，月牙形波前从落点向前推出去
--   * 突刺（破风锥）：剑尖推出一个绕突进轴的空心锥壳，头部圆钝、后缘两道倒刺，
--     身后拖一条从出发点尖起的细尾。尾巴按采样年龄从出发点开始撕开，一路追向头部；
--     突进结束时头部脱离剑尖继续前冲一小段并向外散开。命中沿突进轴贯穿、向前锥形迸射。
-- 所有面片写进同一个动态几何体；顶点色是给 shader 的数据（寿命 / 形状 / 种子 / 亮度）。
---@class SwordVfxSample
---@field rx number
---@field ry number
---@field rz number
---@field dx number
---@field dy number
---@field dz number
---@field len number
---@field age number
---@field life number
---@field s number 沿剑尖轨迹的累计米数
---@field w number 宽度比例（起手渐宽）
---@field reach number
---@field width number
---@field seed number
---@field power number
---@field stroke boolean 一笔的第一条采样，不与前一条相连
---@field head number 所在这一笔当前最前端的累计米数

---@class SwordVfxItem
---@field kind string burst | spindle | shard | wave | crown | blade | flare | gather
---@field tag string
---@field age number
---@field life number
---@field px number
---@field py number
---@field pz number
---@field ax number
---@field ay number
---@field az number
---@field size number
---@field width number
---@field speed number
---@field from number
---@field to number
---@field seed number
---@field power number
---@field delay number|nil 出生后多久才开始显示 / 计寿命
---@field striped boolean|nil 冲击环用条纹色

---@class SwordVfxWake 突刺尾迹的一个截面（剑尖经过的点）
---@field x number
---@field y number
---@field z number
---@field s number 沿路径的累计米数
---@field age number

---@class SwordVfxThrust
---@field live boolean 突进中：头部贴着剑尖
---@field released boolean 突进结束：头部脱离后继续前冲并散开
---@field has boolean 已经拿到第一个剑尖位置
---@field dx number
---@field dy number
---@field dz number
---@field hx number
---@field hy number
---@field hz number
---@field s number 头部走过的米数
---@field age number 脱离后的秒数
---@field nextLine number 下一组速度线（贯穿箭：下一圈环）出现的路程
---@field nextHelix number 贯穿箭下一节螺旋出现的路程
---@field seed number

---@class SwordVfx
---@field node Node
---@field geometry CustomGeometry
---@field material Material
---@field samples SwordVfxSample[]
---@field items SwordVfxItem[]
---@field camera Node|nil
---@field wake SwordVfxWake[]
---@field thrust SwordVfxThrust
local V={};V.__index=V

V.MAX_SAMPLES=120
V.MAX_ITEMS=64
local SHAPE_BAND,SHAPE_WAKE,SHAPE_BURST,SHAPE_SPINDLE=0,.25,.5,1
-- 条纹版本（shader 按 UV.x 米数每 stripe_len 换一档颜色）
local SHAPE_BAND_STRIPED,SHAPE_WAKE_STRIPED=.06,.31
-- 所有刀光共用同一个节奏，对齐第五段落地的前扫波（GroundWave，全程 .65 秒）：
-- 挥砍本身约 .1 秒 + 每段 .5 秒，其中前四成完整停留，之后从内向外撕开。
local LINGER=.5
-- life：一段刀光从出现到完全撕掉的秒数；width：从剑尖向内覆盖剑身的比例；reach：甩出剑尖之外的比例。
---@type table<string, {life: number, width: number, reach: number, power: number}>
local STYLES={
    light={life=LINGER,width=.78,reach=.14,power=.7},
    heavy={life=LINGER,width=.86,reach=.20,power=.85},
    moon={life=LINGER,width=.92,reach=.26,power=1},
    cross={life=LINGER,width=.88,reach=.20,power=1},
}
local TAPER=1.0 -- 月牙两端收尖的弧长（米）
-- 破风锥（陨石）：角色整个人包在陨石头里，身后拖一条收尖的燃烧尾迹。
-- 节奏与普攻刀光同一套（前四成完整，之后撕开）：每个尾迹截面活 .34 秒，突进约 .2 秒走完全程，
-- 所以尾巴在头部还没停下时就已经从出发点开始消散。
local WAKE_LIFE=.34
local WAKE_STEP=.10     -- 尾迹截面间距（米）
local HEAD_LIFE=.24     -- 撞击后头部炸开到消失
local CRASH_SLIDE=.35   -- 撞击后头部惯性前冲
local WAKE_SIDES=14
-- 外壳侧面轮廓：d = 离锥尖（最前端）的米数，r = 半径（CONE_RADIUS 的倍数）。
-- 钝圆的弓形前缘领先剑尖 NOSE_LEAD 米 → 最宽处罩住胸口 → 两道向后翘的倒刺 → 收尖的锥身 → 细线尾。
local CONE_RADIUS=1.05
local NOSE_LEAD=.55
local BODY=5.2          -- 锥尖到锥身收尽的长度（满速时）；之后只剩一条细线连到出发点
local LINE_RADIUS=.035
---@type number[][]
local HEAD_PROFILE={{0,0},{.06,.36},{.16,.60},{.30,.79},{.48,.92},{.70,1},{.95,.98},{1.15,.92},
    {1.18,1.12},{1.38,.86},{1.41,1.03},{1.62,.80}}
local HEAD_BACK=1.62
-- 白芯：同一条路径上更细、更短、更亮的内壳
local CORE_SCALE,CORE_LENGTH=.52,.55
---@class SwordVfxCone 突进锥的几何：陨石（剑 Q）或贯穿箭（弓 Q）
---@field radius number
---@field nose number
---@field body number
---@field line number
---@field life number
---@field step number
---@field headLife number
---@field slide number
---@field sides integer
---@field profile number[][]
---@field back number
---@field coreScale number
---@field coreLength number
---@field shape number
---@field swell number
---@field taper number|nil 锥身收细的指数（越小越晚收细）
---@field trim string lines = 锥外速度线；helix = 环绕路径的圈 + 双股螺旋
---@field flat boolean 方向压到水平面（角色突进）；false = 保留俯仰（飞行物）
---@type SwordVfxCone
local METEOR={radius=CONE_RADIUS,nose=NOSE_LEAD,body=BODY,line=LINE_RADIUS,life=WAKE_LIFE,step=WAKE_STEP,
    headLife=HEAD_LIFE,slide=CRASH_SLIDE,sides=WAKE_SIDES,profile=HEAD_PROFILE,back=HEAD_BACK,
    coreScale=CORE_SCALE,coreLength=CORE_LENGTH,shape=SHAPE_WAKE,swell=.35,trim='lines',flat=true}
-- 贯穿箭：细长的箭头形外壳领在箭尖前，身后一条比陨石长得多的条纹尾迹（紫 / 淡紫 / 白相间），
-- 沿路径留下几圈环和两股缠绕的螺旋。尾迹活得更久，箭飞远了才从出发点开始撕开。
---@type SwordVfxCone
local BOLT={radius=.34,nose=.30,body=16.0,line=.05,taper=.40,life=.55,step=.30,headLife=.20,slide=.60,sides=10,
    profile={{0,0},{.10,.40},{.26,.74},{.44,.94},{.58,1},{.62,.70},{.78,.90},{.84,.62},{1.02,.74},{1.20,.55}},
    back=1.20,coreScale=.45,coreLength=.70,shape=SHAPE_WAKE_STRIPED,swell=.60,trim='helix',flat=false}
V.METEOR,V.BOLT=METEOR,BOLT
-- 调色板：deep / mid / light 是色阶，stripe 是条纹三档。默认（nil）= 近战冰蓝。
V.PURPLE={deep={.16,.03,.42},mid={.50,.20,1.0},light={.84,.66,1.0},
    stripe={{.52,.20,1.0},{.82,.66,1.0},{1.0,.96,1.0}},stripeLen=.55,cone=BOLT,maxItems=220}
-- 法器：角色外套的藏蓝 + 遗迹金饰的暗金，芯是淡金而不是纯白
-- （线性空间的值，对应 sRGB 描边 22,28,56 / 藏蓝 52,64,120 / 暗金 200,140,50 / 亮金 240,196,104）
V.CATALYST={deep={.008,.012,.040},mid={.034,.051,.188},light={.578,.262,.032},core={.870,.552,.138},
    stripe={{.034,.051,.188},{.578,.262,.032},{.870,.552,.138}},stripeLen=.40,maxItems=96,glow=1.2}
-- 视角扭转的最大强度（1 = 侧看时完全转到正对镜头）；0 = 关掉扭转，用于 A/B 对比
local TWIST_MAX=.72
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local function easeOut(u) return 1-(1-u)^3 end
---@param c SwordVfxCone
local function coneRadius(d,body,c)
    if d>=body then return c.line end
    local u=clamp((d-c.back)/(body-c.back),0,1)
    return math.max(c.line,.80*c.radius*(1-u)^(c.taper or .85))
end
---@param material Material
---@param name string
---@param rgb number[]
local function setColor(material,name,rgb)
    material:SetShaderParameter(name,Variant(Vector3(rgb[1] or 0,rgb[2] or 0,rgb[3] or 0)))
end

---@param scene Node
---@param camera Node|nil 不传则每帧取 0 号视口的相机
---@param palette table|nil V.PURPLE / V.CATALYST；nil = 近战冰蓝
---@return SwordVfx
function V.New(scene,camera,palette)
    local self=setmetatable({},V)
    local material=Material:new()
    assert(material:SetSurfaceShader('Shaders/BLGL/SwordSheet.shader'),'SwordSheet.shader unavailable')
    local ok,lowFx=pcall(function()
        local platform=require('urhox-libs.Platform.PlatformUtils')
        return platform.IsWebPlatform() or platform.IsMobilePlatform()
    end)
    -- 移动端 / Web 的泛光没有色调映射兜底，白芯的发光倍数压低。
    material:SetShaderParameter('glow',Variant((ok and lowFx==true) and 1.3 or 1.9))
    if palette then
        setColor(material,'deep_col',palette.deep);setColor(material,'mid_col',palette.mid)
        setColor(material,'light_col',palette.light)
        for i=1,3 do setColor(material,'stripe'..(i-1),palette.stripe[i]) end
        material:SetShaderParameter('stripe_len',Variant(palette.stripeLen))
        if palette.core then setColor(material,'core_col',palette.core) end
        if palette.glow then material:SetShaderParameter('glow',Variant(palette.glow)) end
    end
    self.cone=palette and palette.cone or METEOR
    self.maxItems=palette and palette.maxItems or V.MAX_ITEMS
    self.gatherClock,self.glowClock=0.0,0.0
    self.material=material
    self.node=scene:CreateChild('SwordVfx');self.node.temporary=true;self.node.enabled=false
    local geometry=self.node:CreateComponent('CustomGeometry') --[[@as CustomGeometry]]
    geometry:SetNumGeometries(1);geometry:SetDynamic(true)
    geometry.castShadows=false
    geometry:BeginGeometry(0,TRIANGLE_LIST);geometry:Commit()
    geometry:SetMaterial(0,material)
    self.geometry=geometry
    self.camera=camera
    self.samples,self.items,self.spare={},{},{}
    -- 每个采样扭转后的宽度方向（每帧重算），按下标复用避免每帧新建
    self.bwx,self.bwy,self.bwz={},{},{}
    self.style=STYLES.light
    self.twist=TWIST_MAX
    self.stroke,self.has,self.first=false,false,false
    self.travel,self.origin,self.idle,self.serial,self.vertices=0.0,0.0,0.0,0,0
    self.nx,self.ny,self.nz=0.0,0.0,0.0
    self.swept,self.peak=0.0,0.0
    self.lrx,self.lry,self.lrz,self.ldx,self.ldy,self.ldz,self.llen=0.0,0.0,0.0,0.0,1.0,0.0,0.0
    self.tx,self.ty,self.tz=0.0,0.0,0.0
    self.brx,self.bry,self.brz,self.bdx,self.bdy,self.bdz,self.blen=0.0,0.0,0.0,0.0,1.0,0.0,0.0
    self.chargeClock=0.0
    self.wake,self.wakeSpare={},{}
    self.thrust={live=false,released=false,has=false,dx=0.0,dy=0.0,dz=1.0,hx=0.0,hy=0.0,hz=0.0,
        s=0.0,age=0.0,nextLine=0.0,nextHelix=0.0,seed=0.0}
    self.vrx,self.vry,self.vrz,self.vux,self.vuy,self.vuz,self.vfx,self.vfy,self.vfz=1.0,0.0,0.0,0.0,1.0,0.0,0.0,0.0,1.0
    return self
end

--- 开始一次挥砍：新的一笔，从上一帧的剑位接起。上一刀还没撕完的刀光按自己的年龄继续消失，不会被掐掉。
---@param kind string light | heavy | moon | cross | thrust
---@param dir Vector3|nil 突刺方向（只有 thrust 用）
function V:Begin(kind,dir)
    if kind=='thrust' then
        self:BeginThrust(dir)
        return
    end
    local th=self.thrust
    if th.live then
        -- 突刺被新的挥砍接上（理应先收到 End）：头部按撞击处理，不再贴着剑尖
        th.live,th.released,th.age=false,th.has,0.0
    end
    self.style=STYLES[kind] or STYLES.light
    self.kind=kind
    self.stroke,self.first=true,true
    self.swept,self.peak=0.0,0.0
    self.serial=self.serial+1
    for i=#self.items,1,-1 do if self.items[i].tag=='charge' then table.remove(self.items,i) end end
end

function V:End()
    self.stroke=false
    local th=self.thrust
    if th.live then
        -- 突进结束 = 撞击：头部从这一刻起脱离剑尖，惯性前冲一小段并向外炸开
        th.live=false
        th.released=th.has
        th.age=0.0
    end
end

--- 突刺开始：上一次的尾迹（冷却远长于寿命，理应已散尽）直接收掉，重新从剑尖起笔。
---@param dir Vector3|nil
function V:BeginThrust(dir)
    self.kind='thrust'
    self.stroke,self.first=false,true
    self.serial=self.serial+1
    -- 蓄势的剑身闪光不掐断：它按自己的寿命在起步后一瞬间退掉
    for i=#self.wake,1,-1 do self.wakeSpare[#self.wakeSpare+1]=table.remove(self.wake,i) end
    local th=self.thrust
    local dx,dy,dz=dir and dir.x or 0,dir and dir.y or 0,dir and dir.z or 1
    if self.cone.flat then dy=0 end
    local l=math.sqrt(dx*dx+dy*dy+dz*dz)
    if l<1e-4 then dx,dy,dz,l=0,0,1,1 end
    th.dx,th.dy,th.dz=dx/l,dy/l,dz/l
    th.live,th.released,th.has=true,false,false
    th.s,th.age,th.nextLine,th.nextHelix=0.0,0.0,.35,.2
    th.seed=(self.serial*.37)%1
end

function V:PushWake(x,y,z)
    local w=table.remove(self.wakeSpare)
    if w==nil then w={x=0.0,y=0.0,z=0.0,s=0.0,age=0.0} end
    w.x,w.y,w.z,w.s,w.age=x,y,z,self.thrust.s,0.0
    local wake=self.wake
    if #wake>=V.MAX_SAMPLES then self.wakeSpare[#self.wakeSpare+1]=table.remove(wake,1) end
    wake[#wake+1]=w
end

--- 突进中每帧：剑尖走过的路按 WAKE_STEP 补出截面；第一帧在出发点留一圈向后张开的反冲环。
---@param tip Vector3
function V:ThrustSample(tip)
    local th=self.thrust
    local x,y,z=tip.x,tip.y,tip.z
    if not th.has then
        th.has=true
        th.hx,th.hy,th.hz=x,y,z
        self:PushWake(x,y,z)
        -- 起步：剑尖一记小爆闪 + 向后张开的反冲环，交代“从这里蹬出去”
        local big=self.cone.radius/CONE_RADIUS
        local pop=self:Add('burst','thrust',.16,x,y,z,1.6*math.max(.5,big))
        if pop then pop.power=.9 end
        local kick=self:Add('flare','thrust',.20,x-th.dx*.6,y-th.dy*.6,z-th.dz*.6,.35*math.max(.5,big))
        if kick then kick.ax,kick.ay,kick.az,kick.from,kick.to,kick.width,kick.power=-th.dx,-th.dy,-th.dz,.30*big,1.10*math.max(.6,big),.12,.7 end
        self:Draw()
        return
    end
    local mx,my,mz=x-th.hx,y-th.hy,z-th.hz
    local moved=math.sqrt(mx*mx+my*my+mz*mz)
    if moved>(self.cone.flat and 3.5 or 6.0) then
        -- 瞬移（不该发生）：只记位置，不拉出一条穿过世界的尾巴
        th.hx,th.hy,th.hz=x,y,z
        return
    end
    if moved>=.02 then
        local n=math.ceil(moved/self.cone.step)
        for i=1,n do
            local u=i/n
            th.s=th.s+moved/n
            self:PushWake(th.hx+mx*u,th.hy+my*u,th.hz+mz*u)
        end
        th.hx,th.hy,th.hz=x,y,z
        if self.cone.trim=='helix' then self:HelixTrim(x,y,z) end
        -- 速度线：静止在世界里的细梭，绕着锥壳外侧，尾部先消失
        while self.cone.trim=='lines' and th.s>=th.nextLine do
            th.nextLine=th.nextLine+.55
            local rx,rz=th.dz,-th.dx
            for k=0,2 do
                local a=(th.nextLine*2.7+k*2.09+th.seed*6.283)%(math.pi*2)
                local c,sn=math.cos(a),math.sin(a)
                local r=1.25+.15*k
                local line=self:Add('spindle','thrust',.18,x-th.dx*1.4+rx*c*r,y+sn*r,z-th.dz*1.4+rz*c*r,1.8)
                if line then line.ax,line.ay,line.az,line.width,line.power=th.dx,0,th.dz,.07,.6 end
            end
        end
    end
    self:Draw()
end

function V:Push(rx,ry,rz,dx,dy,dz,len)
    local samples=self.samples
    local sample=table.remove(self.spare)
    if sample==nil then
        sample={rx=0.0,ry=0.0,rz=0.0,dx=0.0,dy=0.0,dz=0.0,len=0.0,age=0.0,life=0.0,s=0.0,w=0.0,
            reach=0.0,width=0.0,seed=0.0,power=0.0,stroke=false,head=0.0}
    end
    local style=self.style
    sample.rx,sample.ry,sample.rz,sample.dx,sample.dy,sample.dz,sample.len=rx,ry,rz,dx,dy,dz,len
    sample.age,sample.life,sample.s=0.0,style.life,self.travel
    -- 起手端收尖：刀光是被剑“拉”出来的，不是凭空整片出现
    sample.w=math.sqrt(math.min(1,.004+(self.travel-self.origin)/TAPER))
    sample.reach,sample.width,sample.power=style.reach,style.width,style.power
    sample.seed=(self.serial*.37)%1
    sample.stroke=self.first
    self.first=false
    if #samples>=V.MAX_SAMPLES then
        self.spare[#self.spare+1]=table.remove(samples,1)
        if samples[1] then samples[1].stroke=true end
    end
    samples[#samples+1]=sample
end

--- 每帧都送入剑刃根部 / 尖端的世界坐标（不在挥砍中也送，用来记住上一帧的剑位和转向）。
--- 挥砍中，上一帧到这一帧之间按“绕手臂支点旋转”补出整段圆弧：一帧转过一百多度也是完整的弧。
---@param root Vector3
---@param tip Vector3
function V:Sample(root,tip)
    local rx,ry,rz=root.x,root.y,root.z
    local dx,dy,dz=tip.x-rx,tip.y-ry,tip.z-rz
    local len=math.sqrt(dx*dx+dy*dy+dz*dz)
    if not (len>=1e-4 and len<1e4) then return end -- 也挡掉 NaN / 无穷大的骨骼坐标
    dx,dy,dz=dx/len,dy/len,dz/len
    if self.thrust.live then
        -- 突刺不画月牙；记住剑位，之后的普攻照常从这一帧接起
        self:ThrustSample(tip)
        self.idle=0.0
        self.lrx,self.lry,self.lrz,self.ldx,self.ldy,self.ldz,self.llen=rx,ry,rz,dx,dy,dz,len
        self.has,self.first=true,true
        self.nx,self.ny,self.nz=0.0,0.0,0.0
        return
    end
    local fresh=self.has and self.idle<.25
    self.idle=0.0
    local px,py,pz,ex,ey,ez,plen=self.lrx,self.lry,self.lrz,self.ldx,self.ldy,self.ldz,self.llen
    local mx,my,mz=tip.x-(px+ex*plen),tip.y-(py+ey*plen),tip.z-(pz+ez*plen)
    local moved=math.sqrt(mx*mx+my*my+mz*mz)
    if not fresh or moved>3.5 then
        -- 没有上一帧可接（刚拿到手 / 瞬移）：只记位置，从下一帧开始接
        self.lrx,self.lry,self.lrz,self.ldx,self.ldy,self.ldz,self.llen=rx,ry,rz,dx,dy,dz,len
        self.has,self.first=true,true
        self.nx,self.ny,self.nz=0.0,0.0,0.0
        return
    end
    if moved<.03 then return end
    -- 转轴与转角。超过 100° 时最短弧可能是反方向，用上一帧的转向来判定走哪一边。
    local kx,ky,kz=ey*dz-ez*dy,ez*dx-ex*dz,ex*dy-ey*dx
    local kl=math.sqrt(kx*kx+ky*ky+kz*kz)
    local angle=math.atan(kl,ex*dx+ey*dy+ez*dz)
    local known=self.nx*self.nx+self.ny*self.ny+self.nz*self.nz>.5
    if kl>1e-4 then kx,ky,kz=kx/kl,ky/kl,kz/kl
    elseif known and angle>1 then kx,ky,kz=self.nx,self.ny,self.nz
    else kx,ky,kz,angle=0.0,0.0,0.0,0.0 end
    if known and angle>math.rad(100) and kx*self.nx+ky*self.ny+kz*self.nz<0 then
        angle=math.pi*2-angle
        kx,ky,kz=-kx,-ky,-kz
    end
    if self.stroke then
        -- 月牙只由“挥”这一下画出来。转速掉到这一刀峰值的一小部分（收势、剑被带回架势、
        -- 身体带着剑平移），或转向反了，这一笔就结束；否则收剑的路线会接在月牙后面折出一段。
        local reversed=known and self.swept>math.rad(20) and kx*self.nx+ky*self.ny+kz*self.nz<.3
        if reversed or (self.swept>math.rad(40) and angle<self.peak*.15) then
            self.stroke=false
        elseif angle<math.rad(1.5) then
            return
        end
    end
    if self.stroke then
        self.swept=self.swept+angle
        self.peak=math.max(self.peak,angle)
        -- 支点：root = P + dir·r，两帧共用同一个 r，解出来就是手臂绕着转的那个点
        local ddx,ddy,ddz=dx-ex,dy-ey,dz-ez
        local dd=ddx*ddx+ddy*ddy+ddz*ddz
        local r=0.0
        if dd>1e-4 then r=clamp(((rx-px)*ddx+(ry-py)*ddy+(rz-pz)*ddz)/dd,0,1.5) end
        local ax,ay,az=px-ex*r,py-ey*r,pz-ez*r
        local bx,by,bz=rx-dx*r,ry-dy*r,rz-dz*r
        if self.first then
            self.origin=self.travel
            self:Push(px,py,pz,ex,ey,ez,plen)
        end
        local arc=math.max(moved,angle*(r+(plen+len)*.5))
        local n=math.min(34,math.max(1,math.ceil(math.max(angle/math.rad(6),arc/.14))))
        for i=1,n do
            local u=i/n
            local c,sn=math.cos(angle*u),math.sin(angle*u)
            local ix=ex*c+(ky*ez-kz*ey)*sn
            local iy=ey*c+(kz*ex-kx*ez)*sn
            local iz=ez*c+(kx*ey-ky*ex)*sn
            if i==n then ix,iy,iz=dx,dy,dz end
            self.travel=self.travel+arc/n
            self:Push(ax+(bx-ax)*u+ix*r,ay+(by-ay)*u+iy*r,az+(bz-az)*u+iz*r,ix,iy,iz,plen+(len-plen)*u)
        end
        -- 剑尖此刻的去向：命中特效沿它展开
        if angle>.05 then self.tx,self.ty,self.tz=ky*dz-kz*dy,kz*dx-kx*dz,kx*dy-ky*dx
        else self.tx,self.ty,self.tz=mx/moved,my/moved,mz/moved end
    end
    if angle>.03 then self.nx,self.ny,self.nz=kx,ky,kz end
    self.lrx,self.lry,self.lrz,self.ldx,self.ldy,self.ldz,self.llen=rx,ry,rz,dx,dy,dz,len
    if self.stroke then self:Draw() end
end

---@param kind string
---@param tag string
---@param life number
---@return SwordVfxItem|nil
function V:Add(kind,tag,life,px,py,pz,size)
    if #self.items>=(self.maxItems or V.MAX_ITEMS) then return nil end
    ---@type SwordVfxItem
    local item={kind=kind,tag=tag,age=0.0,life=life,px=px,py=py,pz=pz,ax=0.0,ay=0.0,az=0.0,
        size=size,width=0.0,speed=0.0,from=0.0,to=0.0,seed=(#self.items*.31+self.serial*.17)%1,power=1.0}
    self.items[#self.items+1]=item
    return item
end

--- 命中：接触点爆闪；切线沿最近一次挥砍方向穿过接触点；薄片顺着剑的去向扇形甩出。
---@param pos Vector3|nil
---@param strong boolean|nil
---@param axis Vector3|nil 突刺方向：命中沿它贯穿、向前锥形迸射
function V:Contact(pos,strong,axis)
    if not pos then return end
    local x,y,z=pos.x,pos.y,pos.z
    self:Basis()
    if axis then
        self:Pierce(x,y,z,axis.x,axis.y,axis.z,strong)
        return
    end
    local tx,ty,tz=self.tx,self.ty,self.tz
    local swung=tx*tx+ty*ty+tz*tz>.5
    if not swung then tx,ty,tz=self.vrx,self.vry,self.vrz end
    local burst=self:Add('burst','hit',strong and .32 or .26,x,y,z,strong and 1.5 or 1.0)
    if burst then burst.power=strong and 1 or .8 end
    local cut=self:Add('spindle','hit',strong and .30 or .24,x,y,z,strong and 3.0 or 2.0)
    if cut then cut.ax,cut.ay,cut.az,cut.width=tx,ty,tz,strong and .26 or .18 end
    if not swung then self:Draw();return end
    -- 扇面在挥砍平面内：以剑的去向为轴，向剑尖外侧 / 内侧各偏开，角度和速度都是固定表
    local bx,by,bz=self.ldx,self.ldy,self.ldz
    local dot=bx*tx+by*ty+bz*tz
    bx,by,bz=bx-tx*dot,by-ty*dot,bz-tz*dot
    local bl=math.sqrt(bx*bx+by*by+bz*bz)
    if bl<1e-3 then self:Draw();return end
    bx,by,bz=bx/bl,by/bl,bz/bl
    -- 甩片散成锥形：交替向挥砍平面两侧偏出，不再是一把平面扇子
    local nX,nY,nZ=self.nx,self.ny,self.nz
    if nX*nX+nY*nY+nZ*nZ<.5 then nX,nY,nZ=ty*bz-tz*by,tz*bx-tx*bz,tx*by-ty*bx end
    local count=strong and 5 or 3
    for i=1,count do
        local a=math.rad((i-(count+1)*.5)*24)
        local c,s=math.cos(a),math.sin(a)
        local tilt=math.rad(((i%3)-1)*22)
        local ct,stt=math.cos(tilt),math.sin(tilt)
        local dx,dy,dz=tx*c+bx*s,ty*c+by*s,tz*c+bz*s
        local ox,oy,oz=nX*(s*stt),nY*(s*stt),nZ*(s*stt)
        local shard=self:Add('shard','hit',.34+(i%2)*.08,x,y,z,.46-(i%2)*.10)
        if shard then
            shard.ax,shard.ay,shard.az=dx*ct+ox,dy*ct+oy,dz*ct+oz
            shard.width,shard.speed,shard.power=.11,(strong and 5.5 or 4.2)-(i%2)*1.2,.75
        end
    end
    self:Draw()
end

--- 突刺命中。先后顺序：接触点爆闪（最先出现、最先没）→ 贯穿线沿突进轴穿过接触点 →
--- 一圈向前张开的冲击环向外扩散 → 薄片绕突进轴锥形向前甩出（最后消失）。
function V:Pierce(x,y,z,ax,ay,az,strong)
    local l=math.sqrt(ax*ax+ay*ay+az*az)
    if l<1e-4 then ax,ay,az,l=self.vfx,self.vfy,self.vfz,1 end
    ax,ay,az=ax/l,ay/l,az/l
    local burst=self:Add('burst','hit',strong and .30 or .26,x,y,z,strong and 2.6 or 2.1)
    if burst then burst.power=1 end
    local line=self:Add('spindle','hit',.30,x+ax*.4,y+ay*.4,z+az*.4,strong and 3.6 or 3.0)
    if line then line.ax,line.ay,line.az,line.width=ax,ay,az,strong and .26 or .2 end
    local ring=self:Add('flare','hit',.24,x,y,z,.40)
    if ring then ring.ax,ring.ay,ring.az,ring.from,ring.to,ring.width,ring.power=ax,ay,az,.25,1.40,.15,1 end
    -- 绕突进轴的一圈薄片，与轴成 35°：正面看是放射，侧面看是向前的锥
    local ux,uy,uz=0.0,1.0,0.0
    if math.abs(ay)>.9 then ux,uy,uz=1.0,0.0,0.0 end
    local rx,ry,rz=uy*az-uz*ay,uz*ax-ux*az,ux*ay-uy*ax
    local rl=math.sqrt(rx*rx+ry*ry+rz*rz)
    rx,ry,rz=rx/rl,ry/rl,rz/rl
    local qx,qy,qz=ay*rz-az*ry,az*rx-ax*rz,ax*ry-ay*rx
    local count=strong and 7 or 5
    local spread=math.rad(35)
    local cs,ss=math.cos(spread),math.sin(spread)
    for i=1,count do
        local a=(i-1)/count*math.pi*2+self.serial*.9
        local c,sn=math.cos(a),math.sin(a)
        local ox,oy,oz=rx*c+qx*sn,ry*c+qy*sn,rz*c+qz*sn
        local shard=self:Add('shard','hit',.34+(i%2)*.08,x,y,z,.48-(i%2)*.10)
        if shard then
            shard.ax,shard.ay,shard.az=ax*cs+ox*ss,ay*cs+oy*ss,az*cs+oz*ss
            shard.width,shard.speed,shard.power=.11,(strong and 6 or 5)-(i%2)*1.2,.8
        end
    end
    self:Draw()
end

--- 陨石撞击（每次突进结束都有，不论是否命中）。顺序：头部中心爆闪（最先没）→
--- 迎面一圈大冲击环向外扩散 → 在地面时贴地一圈冠状冲击波扬起 → 薄片向前锥形甩出（最后消失）。
---@param feetY number|nil 脚底高度；nil = 空中，不画贴地冲击波
function V:Crash(feetY)
    local th=self.thrust
    if not th.has then return end
    local dx,dz=th.dx,th.dz
    local cx,cy,cz=th.hx-dx*.3,th.hy,th.hz-dz*.3
    local flash=self:Add('burst','crash',.24,cx,cy,cz,3.2)
    if flash then flash.power=1 end
    local front=self:Add('flare','crash',.22,th.hx+dx*.4,cy,th.hz+dz*.4,.22)
    if front then front.ax,front.ay,front.az,front.from,front.to,front.width,front.power=dx,0,dz,.7,2.2,.08,1 end
    if feetY then
        -- 贴地一圈：内缘贴地、外缘向外向上翻起的冠状冲击波
        local quake=self:Add('flare','crash',.32,th.hx,feetY+.04,th.hz,.32)
        if quake then quake.ax,quake.ay,quake.az,quake.from,quake.to,quake.width,quake.power=0,1,0,.6,3.0,.10,.85 end
    end
    local rx,rz=dz,-dx
    for i=1,8 do
        local a=(i-1)/8*math.pi*2+self.serial*.7
        local c,sn=math.cos(a),math.sin(a)
        local spread=math.rad(40)
        local cs,ss=math.cos(spread),math.sin(spread)
        local shard=self:Add('shard','crash',.36+(i%2)*.08,cx+dx*.5,cy,cz+dz*.5,.75-(i%2)*.15)
        if shard then
            shard.ax,shard.ay,shard.az=dx*cs+rx*c*ss,sn*ss,dz*cs+rz*c*ss
            shard.width,shard.speed,shard.power=.16,7.5-(i%2)*1.5,.85
        end
    end
    self:Draw()
end

--- 终结技落地：落点爆闪，一圈向外翻起的月牙波前只朝前方推出去。
---@param pos Vector3 脚下地面点
---@param forward Vector3
function V:GroundWave(pos,forward)
    local fx,fz=forward and forward.x or 0,forward and forward.z or 1
    local l=math.sqrt(fx*fx+fz*fz)
    if l<1e-4 then fx,fz,l=0,1,1 end
    fx,fz=fx/l,fz/l
    local cx,cy,cz=pos.x+fx*.65,pos.y+.05,pos.z+fz*.65
    local flash=self:Add('burst','wave',.30,cx,cy+.3,cz,1.7)
    if flash then flash.ax,flash.az=fx,fz end
    local wave=self:Add('wave','wave',.65,cx,cy,cz,2.6)
    if wave then wave.ax,wave.az=fx,fz end
    self:Draw()
end

--- 贯穿箭沿路径留下几圈向后翻的条纹环：离弦处密、越远越疏（几圈，而不是一串）。
--- 静止在世界里，按出现顺序消失，所以从出发点开始先散。两股螺旋带由 DrawHelix 沿尾迹画。
function V:HelixTrim(x,y,z)
    local th=self.thrust
    local dx,dy,dz=th.dx,th.dy,th.dz
    while th.s>=th.nextLine do
        local back=th.s-th.nextLine
        local near=math.max(0,1-th.nextLine/12)
        local ring=self:Add('flare','thrust',.40,x-dx*back,y-dy*back,z-dz*back,.08+.05*near)
        if ring then
            ring.ax,ring.ay,ring.az=-dx,-dy,-dz
            ring.from,ring.to,ring.width,ring.power,ring.striped=.26,.50+.25*near,.12,.85,true
        end
        th.nextLine=th.nextLine+1.6+th.nextLine*.45
    end
end

--- 弓蓄力中每帧调用：细梭从箭身外一圈被吸向箭尖附近（弓的发射位置），越蓄越密、越亮；
--- 箭尖一团光随蓄力变大。nock / tip 为箭尾 / 箭尖世界坐标。
---@param nock Vector3
---@param tip Vector3
---@param charge number 0..1
---@param dt number
function V:Gather(nock,tip,charge,dt)
    if self:PlaceBlade(nock,tip)<=0 then return end
    charge=clamp(charge,0,1)
    local bx,by,bz=self.bdx,self.bdy,self.bdz
    self.gatherClock=self.gatherClock-dt
    if self.gatherClock<=0 then
        self.gatherClock=.055-.025*charge
        local ex,ez=bz,-bx
        local el=math.sqrt(ex*ex+ez*ez)
        if el<1e-4 then ex,ez,el=1.0,0.0,1.0 end
        ex,ez=ex/el,ez/el
        local ux,uy,uz=by*ez,bz*ex-bx*ez,-by*ex
        for k=1,3 do
            self.gatherSeed=(self.gatherSeed or 0)+1
            local a=self.gatherSeed*2.39996
            local c,sn=math.cos(a),math.sin(a)
            -- 略偏向弦一侧：像被箭吸过去，而不是从正侧面撞上来
            local ox,oy,oz=(ex*c+ux*sn)*.86-bx*.5,uy*sn*.86-by*.5,(ez*c+uz*sn)*.86-bz*.5
            local ol=math.sqrt(ox*ox+oy*oy+oz*oz)
            local item=self:Add('gather','charge',.22,0,0,0,.36+.26*charge+.08*(k-1))
            if item then
                item.ax,item.ay,item.az=ox/ol,oy/ol,oz/ol
                item.to=.80+.18*((self.gatherSeed*.37)%1)
                item.width,item.power=.05+.03*charge,.55+.4*charge
            end
        end
    end
    self.glowClock=self.glowClock-dt
    if self.glowClock<=0 then
        self.glowClock=.10
        local glow=self:Add('blade','charge',.16,0,0,0,.22+.40*charge)
        if glow then glow.from,glow.to,glow.width,glow.power=.95,.95,-1,.5+.5*charge end
    end
end

--- 弓拉满：整支箭亮一下，箭尖爆闪，一圈环绕箭尖张开。
---@param nock Vector3
---@param tip Vector3
function V:FullFlash(nock,tip)
    local len=self:PlaceBlade(nock,tip)
    if len<=0 then return end
    local flash=self:Add('blade','charge',.20,0,0,0,len*1.2)
    if flash then flash.from,flash.to,flash.width=.5,.5,.16 end
    local burst=self:Add('blade','charge',.22,0,0,0,.9)
    if burst then burst.from,burst.to,burst.width=.96,.96,-1 end
    local ring=self:Add('flare','charge',.24,tip.x,tip.y,tip.z,.10)
    if ring then
        ring.ax,ring.ay,ring.az=-self.bdx,-self.bdy,-self.bdz
        ring.from,ring.to,ring.width,ring.power=.08,.50,.30,1
    end
end

--- 箭离弦：蓄力的面片撤掉，箭尖一记小爆闪，沿射向一串由近到远、一道比一道大的
--- 冲击环（音爆），近的先出现先消失，外加一条贯穿的速度线。
---@param tip Vector3
---@param dir Vector3
---@param strong boolean|nil 拉满 / 技能箭：环更大
function V:Release(tip,dir,strong)
    for i=#self.items,1,-1 do if self.items[i].tag=='charge' then table.remove(self.items,i) end end
    local dx,dy,dz=dir.x,dir.y,dir.z
    local l=math.sqrt(dx*dx+dy*dy+dz*dz)
    if l<1e-4 then return end
    dx,dy,dz=dx/l,dy/l,dz/l
    local x,y,z=tip.x,tip.y,tip.z
    local k=strong and 1.25 or 1.0
    local pop=self:Add('burst','release',.14,x,y,z,.8*k)
    if pop then pop.power=1 end
    -- {离箭尖米数, 起始半径, 终止半径, 寿命, 延迟}
    local rings={{.25,.06,.30,.14,0},{1.05,.09,.46,.18,.03},{2.10,.12,.62,.22,.06}}
    for _,r in ipairs(rings) do
        local it=self:Add('flare','release',r[4],x+dx*r[1]*k,y+dy*r[1]*k,z+dz*r[1]*k,.07*k)
        if it then
            it.ax,it.ay,it.az=-dx,-dy,-dz
            it.from,it.to,it.width,it.power,it.delay=r[2]*k,r[3]*k,.12,.9,r[5]
        end
    end
    local line=self:Add('spindle','release',.16,x+dx*1.7*k,y+dy*1.7*k,z+dz*1.7*k,3.2*k)
    if line then line.ax,line.ay,line.az,line.width,line.power=dx,dy,dz,.07,.8 end
    self:Draw()
end

--- 记录当前剑刃的位置，挂在剑身上的面片跟着剑走。
---@param root Vector3
---@param tip Vector3
---@return number length
function V:PlaceBlade(root,tip)
    local dx,dy,dz=tip.x-root.x,tip.y-root.y,tip.z-root.z
    local len=math.sqrt(dx*dx+dy*dy+dz*dz)
    if len<1e-4 then return 0 end
    self.brx,self.bry,self.brz=root.x,root.y,root.z
    self.bdx,self.bdy,self.bdz,self.blen=dx/len,dy/len,dz/len,len
    return len
end

--- 蓄力中每帧调用：薄片从剑根沿剑身滑到蓄力进度对应的高度，越蓄越靠近剑尖。
---@param root Vector3
---@param tip Vector3
---@param charge number 0..1
---@param dt number
function V:Charge(root,tip,charge,dt)
    if self:PlaceBlade(root,tip)<=0 then return end
    self.chargeClock=self.chargeClock-dt
    if self.chargeClock>0 then return end
    self.chargeClock=.11
    local item=self:Add('blade','charge',.24,0,0,0,.30)
    if item then item.from,item.to,item.width,item.power=0,.15+.8*clamp(charge,0,1),.10,.6 end
end

--- 蓄满：整条剑身亮一下，剑尖爆闪。
---@param root Vector3
---@param tip Vector3
function V:ChargeBurst(root,tip)
    local len=self:PlaceBlade(root,tip)
    if len<=0 then return end
    for i=#self.items,1,-1 do if self.items[i].tag=='charge' then table.remove(self.items,i) end end
    local flash=self:Add('blade','charge',.22,0,0,0,len*1.25)
    if flash then flash.from,flash.to,flash.width=.5,.5,.24 end
    local burst=self:Add('blade','charge',.20,0,0,0,.75)
    if burst then burst.from,burst.to,burst.width=1,1,-1 end
    self:Draw()
end

-- 取相机的右 / 上 / 前方向；拿不到相机时退回世界坐标轴。
function V:Basis()
    local node=self.camera
    if node==nil then
        local r=rawget(_G,'renderer') --[[@as Renderer|nil]]
        local viewport=r and r:GetViewport(0)
        local camera=viewport and viewport.camera
        node=camera and camera.node or nil
    end
    if node==nil then return end
    local right,up,forward=node.worldRight,node.worldUp,node.worldDirection
    self.vrx,self.vry,self.vrz=right.x,right.y,right.z
    self.vux,self.vuy,self.vuz=up.x,up.y,up.z
    self.vfx,self.vfy,self.vfz=forward.x,forward.y,forward.z
end

local NORMAL=Vector3(0,1,0)
---@param g CustomGeometry
---@param color Color
local function vertex(g,x,y,z,u,v,color)
    g:DefineVertex(Vector3(x,y,z));g:DefineNormal(NORMAL)
    g:DefineColor(color);g:DefineTexCoord(Vector2(u,v))
end
-- 锥壳顶点：法线是壳面真实朝向，shader 用它算掠射角（轮廓处最亮）。
---@param g CustomGeometry
---@param color Color
local function shellVertex(g,x,y,z,nx,ny,nz,u,v,color)
    g:DefineVertex(Vector3(x,y,z));g:DefineNormal(Vector3(nx,ny,nz))
    g:DefineColor(color);g:DefineTexCoord(Vector2(u,v))
end
-- 以 c 为中心、a / b 为两条半轴的四边形。
---@param g CustomGeometry
---@param color Color
local function quad(g,cx,cy,cz,ax,ay,az,bx,by,bz,color)
    vertex(g,cx-ax-bx,cy-ay-by,cz-az-bz,0,0,color)
    vertex(g,cx+ax-bx,cy+ay-by,cz+az-bz,1,0,color)
    vertex(g,cx+ax+bx,cy+ay+by,cz+az+bz,1,1,color)
    vertex(g,cx-ax-bx,cy-ay-by,cz-az-bz,0,0,color)
    vertex(g,cx+ax+bx,cy+ay+by,cz+az+bz,1,1,color)
    vertex(g,cx-ax+bx,cy-ay+by,cz-az+bz,0,1,color)
    return 6
end

-- 沿 axis 的梭形面片，绕自身轴转到正对相机。
---@param g CustomGeometry
---@param color Color
function V:Spindle(g,cx,cy,cz,ax,ay,az,half,width,color)
    local sx,sy,sz=ay*self.vfz-az*self.vfy,az*self.vfx-ax*self.vfz,ax*self.vfy-ay*self.vfx
    local sl=math.sqrt(sx*sx+sy*sy+sz*sz)
    if sl<1e-3 then sx,sy,sz,sl=self.vux,self.vuy,self.vuz,1 end
    local w=width*.5/sl
    return quad(g,cx,cy,cz,ax*half,ay*half,az*half,sx*w,sy*w,sz*w,color)
end

-- 交叉双面片：沿轴再补一片与其垂直的，各自按正对视线的程度保留宽度。
-- 单片在正对轴的方向会被压成一条线，交叉后从任何角度都能看到实体，不会是一片纸。
---@param g CustomGeometry
---@param color Color
function V:Cross(g,cx,cy,cz,ax,ay,az,half,width,color)
    local vx,vy,vz=self.vfx,self.vfy,self.vfz
    local sx,sy,sz=ay*vz-az*vy,az*vx-ax*vz,ax*vy-ay*vx
    local sl=math.sqrt(sx*sx+sy*sy+sz*sz)
    if sl<1e-3 then sx,sy,sz,sl=self.vux,self.vuy,self.vuz,1 end
    sx,sy,sz=sx/sl,sy/sl,sz/sl
    -- 两片的宽度方向：s 与 a×s；法线分别是 a×s 与 -s
    local qx,qy,qz=ay*sz-az*sy,az*sx-ax*sz,ax*sy-ay*sx
    local f1=math.abs(qx*vx+qy*vy+qz*vz)
    local f2=math.abs(sx*vx+sy*vy+sz*vz)
    local w1=width*.5*(.45+.55*f1)
    local w2=width*.5*(.45+.55*f2)
    local n=quad(g,cx,cy,cz,ax*half,ay*half,az*half,sx*w1,sy*w1,sz*w1,color)
    return n+quad(g,cx,cy,cz,ax*half,ay*half,az*half,qx*w2,qy*w2,qz*w2,color)
end

--- 视角扭转：刀光原本只铺在挥砍平面里，视线顺着这个平面看过去时，面片被压成一条线。
--- 整一笔只用一个倾斜方向（这一笔的平均平面法线），所有横截面一起斜过去：
--- 正对平面看时不动，越接近侧看斜得越多。横截面始终平行，不会被拧成麻花或折出棱角。
function V:TwistWidths()
    local samples=self.samples
    local n=#samples
    local bwx,bwy,bwz=self.bwx,self.bwy,self.bwz
    local vx,vy,vz=self.vfx,self.vfy,self.vfz
    local twist=self.twist or 0
    local i=1
    while i<=n do
        -- 一笔的范围 [i,j]
        local j=i
        while j<n and not samples[j+1].stroke do j=j+1 end
        -- 平均平面法线：相邻采样 d×弦 累加，先按第一项对齐符号
        local nx,ny,nz=0.0,0.0,0.0
        for q=i,j-1 do
            local a,b=samples[q],samples[q+1]
            local cx,cy,cz=b.rx-a.rx,b.ry-a.ry,b.rz-a.rz
            local kx,ky,kz=a.dy*cz-a.dz*cy,a.dz*cx-a.dx*cz,a.dx*cy-a.dy*cx
            local kl=math.sqrt(kx*kx+ky*ky+kz*kz)
            if kl>1e-6 then
                kx,ky,kz=kx/kl,ky/kl,kz/kl
                if nx*kx+ny*ky+nz*kz<0 then kx,ky,kz=-kx,-ky,-kz end
                nx,ny,nz=nx+kx,ny+ky,nz+kz
            end
        end
        local nl=math.sqrt(nx*nx+ny*ny+nz*nz)
        local k=0.0
        if nl>1e-3 then
            nx,ny,nz=nx/nl,ny/nl,nz/nl
            -- 法线与视线越接近垂直（侧看），横截面斜得越多
            k=twist*(1-clamp(math.abs(nx*vx+ny*vy+nz*vz),0,1))
        end
        for q=i,j do
            local s=samples[q]
            local dx,dy,dz=s.dx,s.dy,s.dz
            -- 剑越接近平行于法线，能斜的余地越小；用渐变而不是开关，否则会折出一道棱
            local align=math.abs(dx*nx+dy*ny+dz*nz)
            local kk=k*clamp((.92-align)/.32,0,1)
            if kk>1e-3 then
                local wx,wy,wz=dx+(nx-dx)*kk,dy+(ny-dy)*kk,dz+(nz-dz)*kk
                local wl=math.sqrt(wx*wx+wy*wy+wz*wz)
                if wl>1e-4 then dx,dy,dz=wx/wl,wy/wl,wz/wl end
            end
            bwx[q],bwy[q],bwz[q]=dx,dy,dz
        end
        i=j+1
    end
end

function V:HeadAlive()
    local th=self.thrust
    return th.has and (th.live or (th.released and th.age<self.cone.headLife))
end

-- 锥壳的截面环：圆心、半径、离头部的米数、年龄进度、热度（头部最亮）。
local ringX,ringY,ringZ,ringR,ringD,ringU,ringHeat,ringS={},{},{},{},{},{},{},{}
local ringCount=0
local function ring(x,y,z,r,d,u,heat,s)
    ringCount=ringCount+1
    local i=ringCount
    ringX[i],ringY[i],ringZ[i],ringR[i],ringD[i],ringU[i],ringHeat[i],ringS[i]=x,y,z,r,d,u,heat,s
end

--- 把 [first,last] 这一段截面环连成一圈壳。半径乘 scale，热度加 heat。
---@param g CustomGeometry
---@return integer
function V:EmitShell(g,first,last,scale,heat)
    if last-first<1 then return 0 end
    local th=self.thrust
    local dx,dy,dz=th.dx,th.dy,th.dz
    -- 截面基：right = up×d，up' = d×right（水平突进时就是 (dz,0,-dx) 与世界上方）
    local ex,ey,ez=dz,0.0,-dx
    local el=math.sqrt(ex*ex+ez*ez)
    if el<1e-4 then ex,ez,el=1.0,0.0,1.0 end
    ex,ez=ex/el,ez/el
    local ux,uy,uz=dy*ez-dz*ey,dz*ex-dx*ez,dx*ey-dy*ex
    local sides=self.cone.sides
    local shape=self.cone.shape
    local seed=th.seed
    local count=0
    local prev=self.shellPrev
    local cur=self.shellCur
    ---@type Color|nil
    local colorPrev=nil
    for j=first,last do
        local a,b=math.max(first,j-1),math.min(last,j+1)
        local dd=ringD[b]-ringD[a]
        -- 轮廓斜率给法线：前缘朝前、倒刺的陡边朝后，shader 据此找轮廓
        local slope=math.abs(dd)>1e-4 and clamp((ringR[b]-ringR[a])/dd,-6,6) or 0
        local color=Color(ringU[j],shape,seed,math.min(1,ringHeat[j]+heat))
        local cx,cy,cz,r=ringX[j],ringY[j],ringZ[j],ringR[j]*scale
        for k=0,sides do
            local kk=k%sides
            local ang=kk/sides*math.pi*2
            -- 每条带的半径略有起伏，倒刺不会是完美的旋转体
            local rr=r*(1+.08*math.cos(kk*2.39+seed*6.28))
            local c,sn=math.cos(ang),math.sin(ang)
            local qx,qy,qz=ex*c+ux*sn,ey*c+uy*sn,ez*c+uz*sn
            local nx,ny,nz=qx+dx*slope,qy+dy*slope,qz+dz*slope
            local nl=math.sqrt(nx*nx+ny*ny+nz*nz)
            local v=cur[k]
            if v==nil then v={0.0,0.0,0.0,0.0,0.0,0.0};cur[k]=v end
            v[1],v[2],v[3]=cx+qx*rr,cy+qy*rr,cz+qz*rr
            v[4],v[5],v[6]=nx/nl,ny/nl,nz/nl
        end
        if colorPrev then
            local sPrev,sCur=ringS[j-1],ringS[j]
            for k=0,sides-1 do
                local p0,p1,c0,c1=prev[k],prev[k+1],cur[k],cur[k+1]
                local v0,v1=k/sides,(k+1)/sides
                shellVertex(g,p0[1],p0[2],p0[3],p0[4],p0[5],p0[6],sPrev,v0,colorPrev)
                shellVertex(g,p1[1],p1[2],p1[3],p1[4],p1[5],p1[6],sPrev,v1,colorPrev)
                shellVertex(g,c1[1],c1[2],c1[3],c1[4],c1[5],c1[6],sCur,v1,color)
                shellVertex(g,p0[1],p0[2],p0[3],p0[4],p0[5],p0[6],sPrev,v0,colorPrev)
                shellVertex(g,c1[1],c1[2],c1[3],c1[4],c1[5],c1[6],sCur,v1,color)
                shellVertex(g,c0[1],c0[2],c0[3],c0[4],c0[5],c0[6],sCur,v0,color)
                count=count+6
            end
        end
        prev,cur=cur,prev
        colorPrev=color
    end
    self.shellPrev,self.shellCur=prev,cur
    return count
end

--- 两股缠绕尾迹的螺旋带：沿尾迹截面取点，宽度方向转向镜头；颜色用尾迹截面的年龄，
--- 所以和尾迹一起从出发点开始撕开。半径随年龄外扩，像被箭带起的气旋慢慢散开。
---@param g CustomGeometry
---@return integer
function V:DrawHelix(g)
    local wake=self.wake
    if #wake<2 then return 0 end
    local th=self.thrust
    local C=self.cone
    local dx,dy,dz=th.dx,th.dy,th.dz
    local ex,ez=dz,-dx
    local el=math.sqrt(ex*ex+ez*ez)
    if el<1e-4 then ex,ez,el=1.0,0.0,1.0 end
    ex,ez=ex/el,ez/el
    local ux,uy,uz=dy*ez,dz*ex-dx*ez,-dy*ex
    local vx,vy,vz=self.vfx,self.vfy,self.vfz
    local turn,width=2.1,.085
    local count=0
    for k=0,1 do
        local px,py,pz,pox,poy,poz,ps=0.0,0.0,0.0,0.0,0.0,0.0,0.0
        ---@type Color|nil
        local pc=nil
        for i=1,#wake do
            local w=wake[i]
            local u=clamp(w.age/C.life,0,1)
            -- 头部附近收紧到箭身，往后张开
            local d=th.s-w.s
            local radius=(.12+.30*clamp(d/2.5,0,1))*(1+.8*u)
            local a=w.s*turn+th.seed*6.283+k*math.pi
            local c,sn=math.cos(a),math.sin(a)
            local x,y,z=w.x+(ex*c+ux*sn)*radius,w.y+uy*sn*radius,w.z+(ez*c+uz*sn)*radius
            -- 带的宽度方向：切线 × 视线
            local tx,ty,tz=dx+(-ex*sn+ux*c)*radius*turn,dy+uy*c*radius*turn,dz+(-ez*sn+uz*c)*radius*turn
            local sx,sy,sz=ty*vz-tz*vy,tz*vx-tx*vz,tx*vy-ty*vx
            local sl=math.sqrt(sx*sx+sy*sy+sz*sz)
            if sl<1e-4 then sx,sy,sz,sl=ux,uy,uz,1 end
            local hw=width*.5*(1-.5*u)/sl
            local ox,oy,oz=x+sx*hw,y+sy*hw,z+sz*hw
            local ix,iy,iz=x-sx*hw,y-sy*hw,z-sz*hw
            local color=Color(u,SHAPE_BAND_STRIPED,(th.seed+k*.5)%1,.8)
            if pc then
                vertex(g,px,py,pz,ps,0,pc);vertex(g,pox,poy,poz,ps,1,pc);vertex(g,ox,oy,oz,w.s,1,color)
                vertex(g,px,py,pz,ps,0,pc);vertex(g,ox,oy,oz,w.s,1,color);vertex(g,ix,iy,iz,w.s,0,color)
                count=count+6
            end
            px,py,pz,pox,poy,poz,ps,pc=ix,iy,iz,ox,oy,oz,w.s,color
        end
    end
    return count
end

--- 陨石：头部按固定轮廓沿突进轴摆放（罩住整个人），锥身和细线尾沿剑尖的真实路径。
--- 外壳 + 白芯两层；锥身越老越向外胀（被推开的空气）同时撕开；撞击后头部前冲并向外炸开。
---@param g CustomGeometry
---@return integer
function V:DrawThrust(g)
    local th=self.thrust
    local wake=self.wake
    local headAlive=self:HeadAlive()
    if #wake<2 and not headAlive then return 0 end
    local dx,dy,dz=th.dx,th.dy,th.dz
    local C=self.cone
    local back=C.back
    ringCount=0
    -- 飞行中头部停在“刚亮过”的阶段（.22，远在撕开之前）；撞击后从这里接着老化
    local crash=th.released and clamp(th.age/C.headLife,0,1) or 0.0
    local headU=.22+.78*crash
    local slide=C.slide*easeOut(crash)
    -- 起步一瞬间成形：头部在前 .5 米里长满，锥身随走过的路拉长
    local grow=math.min(1,.4+th.s/.8)
    local body=math.max(back+.4,math.min(C.body,th.s*.9+back))
    local lead=C.nose+slide
    local fx,fy,fz=th.hx+dx*lead,th.hy+dy*lead,th.hz+dz*lead
    local sTip=th.s+lead
    if headAlive then
        -- 撞击：整颗头向外炸开，越靠后的截面胀得越多
        local burst=1+.55*easeOut(crash)
        for _,p in ipairs(C.profile) do
            local d=p[1]*grow
            local r=p[2]*C.radius*grow*burst*(1+.3*crash*d/back)
            ring(fx-dx*d,fy-dy*d,fz-dz*d,r,d,headU,1-.35*d/back,sTip-d)
        end
    end
    -- 锥身与细线尾：只取头部之后的截面，从新到老
    for i=#wake,1,-1 do
        local w=wake[i]
        local d=sTip-w.s
        if d>back*grow+.02 or not headAlive then
            local u=clamp(w.age/C.life,0,1)
            local r=coneRadius(d,body,C)*grow*(1+C.swell*u)
            local heat=.2+.55*clamp(1-(d-back)/(body-back),0,1)
            ring(w.x,w.y,w.z,r,d,u,heat,w.s)
        end
    end
    if ringCount<2 then return 0 end
    self.shellPrev=self.shellPrev or {}
    self.shellCur=self.shellCur or {}
    local count=self:EmitShell(g,1,ringCount,1,0)
    -- 白芯只到锥身前半段
    local coreLast=1
    while coreLast<ringCount and ringD[coreLast+1]<=body*C.coreLength do coreLast=coreLast+1 end
    return count+self:EmitShell(g,1,coreLast,C.coreScale,.45)
end

--- 把当前所有刀光和面片重建进几何体。
function V:Draw()
    local samples,items=self.samples,self.items
    if #samples<2 and #items==0 and #self.wake<2 and not self:HeadAlive() then
        self.vertices=0
        if self.node.enabled then self.node.enabled=false end
        return
    end
    self:Basis()
    local g=self.geometry
    g:BeginGeometry(0,TRIANGLE_LIST)
    local count=0
    self:TwistWidths()
    local bwx,bwy,bwz=self.bwx,self.bwy,self.bwz
    ---@type SwordVfxSample|nil
    local p=nil
    local pox,poy,poz,pix,piy,piz=0.0,0.0,0.0,0.0,0.0,0.0
    ---@type Color
    local pc=nil
    -- 每一笔当前的最前端：月牙朝剑的那一头也收尖
    local head=nil
    for i=#samples,1,-1 do
        local s=samples[i]
        if head==nil then head=s.s end
        s.head=head
        if s.stroke then head=nil end
    end
    for i=1,#samples do
        local s=samples[i]
        local w=math.min(s.w,math.sqrt(math.min(1,.004+(s.head-s.s)/TAPER)))
        local outer=s.len*(1+s.reach*w)
        local inner=s.len*(1-s.width*w)
        -- 宽度方向可能已被扭转出挥砍平面：绕剑身中段转，中段始终压在剑上
        local wx,wy,wz=bwx[i],bwy[i],bwz[i]
        local mid=(inner+outer)*.5
        local bx,by,bz=s.rx+s.dx*mid,s.ry+s.dy*mid,s.rz+s.dz*mid
        local ox,oy,oz=bx+wx*(outer-mid),by+wy*(outer-mid),bz+wz*(outer-mid)
        local ix,iy,iz=bx+wx*(inner-mid),by+wy*(inner-mid),bz+wz*(inner-mid)
        local c=Color(clamp(s.age/s.life,0,1),SHAPE_BAND,s.seed,s.power)
        if p and not s.stroke then
            vertex(g,pix,piy,piz,p.s,0,pc);vertex(g,pox,poy,poz,p.s,1,pc);vertex(g,ox,oy,oz,s.s,1,c)
            vertex(g,pix,piy,piz,p.s,0,pc);vertex(g,ox,oy,oz,s.s,1,c);vertex(g,ix,iy,iz,s.s,0,c)
            count=count+6
        end
        p,pc=s,c
        pox,poy,poz,pix,piy,piz=ox,oy,oz,ix,iy,iz
    end
    count=count+self:DrawThrust(g)
    if self.cone.trim=='helix' then count=count+self:DrawHelix(g) end
    for i=1,#items do
        local it=items[i]
        -- delay：同一组里后出现的元素（发射的第二、三道环）晚一点才出现
        local age=it.age-(it.delay or 0)
        if age<0 then goto continue end
        local u=clamp(age/it.life,0,1)
        if it.kind=='flare' then
            -- 冲击环：一圈沿 a 方向张开的短喇叭，半径随时间外推、带宽变窄。
            -- 正面看是扩散的圆环，侧面看是一道朝外翻的 “<”
            local grow=easeOut(u)
            local r=it.from+(it.to-it.from)*grow
            local len=it.size*(1-.5*u)
            local flareOut=it.width>0 and it.width or .35
            local ax,ay,az=it.ax,it.ay,it.az
            local ux,uy,uz=0.0,1.0,0.0
            if math.abs(ay)>.9 then ux,uy,uz=1.0,0.0,0.0 end
            local rx,ry,rz=uy*az-uz*ay,uz*ax-ux*az,ux*ay-uy*ax
            local rl=math.sqrt(rx*rx+ry*ry+rz*rz)
            rx,ry,rz=rx/rl,ry/rl,rz/rl
            local qx,qy,qz=ay*rz-az*ry,az*rx-ax*rz,ax*ry-ay*rx
            local c=Color(clamp(u*.9,0,1),it.striped and SHAPE_BAND_STRIPED or SHAPE_BAND,it.seed,it.power)
            local segments=18
            local lix,liy,liz,lox,loy,loz,ls=0.0,0.0,0.0,0.0,0.0,0.0,0.0
            for k=0,segments do
                local a=math.pi*2*k/segments
                local cs,sn=math.cos(a),math.sin(a)
                local ox,oy,oz=rx*cs+qx*sn,ry*cs+qy*sn,rz*cs+qz*sn
                local ix,iy,iz=it.px+ox*r,it.py+oy*r,it.pz+oz*r
                local fx,fy,fz=ix+ax*len+ox*r*flareOut,iy+ay*len+oy*r*flareOut,iz+az*len+oz*r*flareOut
                local arc=r*a
                if k>0 then
                    vertex(g,lix,liy,liz,ls,0,c);vertex(g,lox,loy,loz,ls,1,c);vertex(g,fx,fy,fz,arc,1,c)
                    vertex(g,lix,liy,liz,ls,0,c);vertex(g,fx,fy,fz,arc,1,c);vertex(g,ix,iy,iz,arc,0,c)
                    count=count+6
                end
                lix,liy,liz,lox,loy,loz,ls=ix,iy,iz,fx,fy,fz,arc
            end
        elseif it.kind=='burst' then
            local h=it.size*.5*(.5+.5*easeOut(u))
            count=count+quad(g,it.px,it.py,it.pz,self.vrx*h,self.vry*h,self.vrz*h,self.vux*h,self.vuy*h,self.vuz*h,
                Color(u,SHAPE_BURST,it.seed,it.power))
        elseif it.kind=='spindle' then
            -- 切线一出现就是全长，然后变细、从尾部收掉
            count=count+self:Cross(g,it.px,it.py,it.pz,it.ax,it.ay,it.az,it.size*.5,it.width,
                Color(u,SHAPE_SPINDLE,it.seed,it.power))
        elseif it.kind=='shard' then
            -- 减速飞出：位移 = v·t·(1 - t/2T)
            local d=.18+it.speed*age*(1-u*.5)
            count=count+self:Cross(g,it.px+it.ax*d,it.py+it.ay*d,it.pz+it.az*d,it.ax,it.ay,it.az,it.size*.5,it.width,
                Color(u,SHAPE_SPINDLE,it.seed,it.power))
        elseif it.kind=='gather' then
            -- 汇聚：从箭身外一圈飞向箭身上的落点（跟着箭走），越近越快，
            -- 拉长成指向落点的细梭；外侧的尾巴先消失
            local t=it.to
            local tx,ty,tz=self.brx+self.bdx*self.blen*t,self.bry+self.bdy*self.blen*t,self.brz+self.bdz*self.blen*t
            local k=(1-u)*(1-u)
            local r=it.size*k
            local half=.04+.14*(1-u)
            local cx,cy,cz=tx+it.ax*(r+half),ty+it.ay*(r+half),tz+it.az*(r+half)
            count=count+self:Cross(g,cx,cy,cz,-it.ax,-it.ay,-it.az,half,it.width,
                Color(u,SHAPE_SPINDLE,it.seed,it.power))
        elseif it.kind=='blade' then
            local t=it.from+(it.to-it.from)*easeOut(u)
            local x,y,z=self.brx+self.bdx*self.blen*t,self.bry+self.bdy*self.blen*t,self.brz+self.bdz*self.blen*t
            if it.width<0 then
                local h=it.size*.5*(.5+.5*easeOut(u))
                count=count+quad(g,x,y,z,self.vrx*h,self.vry*h,self.vrz*h,self.vux*h,self.vuy*h,self.vuz*h,
                    Color(u,SHAPE_BURST,it.seed,it.power))
            else
                count=count+self:Spindle(g,x,y,z,self.bdx,self.bdy,self.bdz,it.size*.5,it.width,
                    Color(u,SHAPE_SPINDLE,it.seed,it.power))
            end
        elseif it.kind=='crown' then
            -- 冠状冲击波：第五段落地波前（wave）的整圈版，可以贴在任意朝向的表面上。
            -- 从中心一点展开，半径外推、带宽收窄；内缘贴着表面、外缘沿法线翻起。
            -- 消失和波前同一套：前四成完整，之后从内缘（先出现的一侧）向外缘撕开。
            local grow=easeOut(u)
            local radius=it.from+(it.size-it.from)*grow
            local band=math.min(radius,it.width*(1-.45*u))
            local lift=it.speed*(1-u*.7)
            local ax,ay,az=it.ax,it.ay,it.az
            local ux,uy,uz=0.0,1.0,0.0
            if math.abs(ay)>.9 then ux,uy,uz=1.0,0.0,0.0 end
            local rx,ry,rz=uy*az-uz*ay,uz*ax-ux*az,ux*ay-uy*ax
            local rl=math.sqrt(rx*rx+ry*ry+rz*rz)
            rx,ry,rz=rx/rl,ry/rl,rz/rl
            local qx,qy,qz=ay*rz-az*ry,az*rx-ax*rz,ax*ry-ay*rx
            local c=Color(clamp(u*.9,0,1),SHAPE_BAND,it.seed,it.power)
            local segments=28
            local ri=radius-band
            local lix,liy,liz,lox,loy,loz,ls=0.0,0.0,0.0,0.0,0.0,0.0,0.0
            for k=0,segments do
                local a=math.pi*2*k/segments
                local cs,sn=math.cos(a),math.sin(a)
                local ox,oy,oz=rx*cs+qx*sn,ry*cs+qy*sn,rz*cs+qz*sn
                local ix,iy,iz=it.px+ox*ri,it.py+oy*ri,it.pz+oz*ri
                local fx,fy,fz=it.px+ox*radius+ax*lift,it.py+oy*radius+ay*lift,it.pz+oz*radius+az*lift
                local arc=radius*a
                if k>0 then
                    vertex(g,lix,liy,liz,ls,0,c);vertex(g,lox,loy,loz,ls,1,c);vertex(g,fx,fy,fz,arc,1,c)
                    vertex(g,lix,liy,liz,ls,0,c);vertex(g,fx,fy,fz,arc,1,c);vertex(g,ix,iy,iz,arc,0,c)
                    count=count+6
                end
                lix,liy,liz,lox,loy,loz,ls=ix,iy,iz,fx,fy,fz,arc
            end
        elseif it.kind=='wave' then
            -- 月牙波前：半径随时间外推，只铺前方 ±78°。内缘贴地、外缘翻起，
            -- 镜头贴着地面看过去也是一道立起来的浪，不会被压成一条线
            local grow=easeOut(u)
            local radius=.45+(it.size-.45)*grow
            local band=.85*(1-.45*u)
            local c=Color(clamp(u*.9,0,1),SHAPE_BAND,it.seed,it.power)
            local base=math.atan(it.ax,it.az)
            local segments=18
            local lx,lz,lix,liz,ls,ltop=0.0,0.0,0.0,0.0,0.0,0.0
            for k=0,segments do
                local a=base+math.rad(-78+156*k/segments)
                local sx,sz=math.sin(a),math.cos(a)
                -- 两端收尖成月牙
                local taper=math.sin(math.pi*k/segments)^.6
                local ro,ri=radius,radius-band*taper
                local x,z,jx,jz=it.px+sx*ro,it.pz+sz*ro,it.px+sx*ri,it.pz+sz*ri
                local top=it.py+.75*taper*(1-u*.7)
                local arc=radius*math.rad(156)*k/segments
                if k>0 then
                    vertex(g,lix,it.py,liz,ls,0,c);vertex(g,lx,ltop,lz,ls,1,c);vertex(g,x,top,z,arc,1,c)
                    vertex(g,lix,it.py,liz,ls,0,c);vertex(g,x,top,z,arc,1,c);vertex(g,jx,it.py,jz,arc,0,c)
                    count=count+6
                end
                lx,lz,lix,liz,ls,ltop=x,z,jx,jz,arc,top
            end
        end
        ::continue::
    end
    g:Commit()
    self.vertices=count
    self.node.enabled=count>0
end

---@param dt number
function V:Update(dt)
    self.idle=self.idle+dt
    local samples,items=self.samples,self.items
    local wake,th=self.wake,self.thrust
    if th.released then
        th.age=th.age+dt
        if th.age>=self.cone.headLife then th.released=false end
    end
    for i=1,#wake do wake[i].age=wake[i].age+dt end
    while wake[1] and wake[1].age>=self.cone.life do self.wakeSpare[#self.wakeSpare+1]=table.remove(wake,1) end
    if #samples==0 and #items==0 and #wake==0 and not self:HeadAlive() then
        if self.node.enabled then self.node.enabled=false end
        self.vertices=0
        return
    end
    for i=1,#samples do samples[i].age=samples[i].age+dt end
    -- 采样按时间顺序排列，过期的一定在最前面
    while samples[1] and samples[1].age>=samples[1].life do
        self.spare[#self.spare+1]=table.remove(samples,1)
        if samples[1] then samples[1].stroke=true end
    end
    for i=#items,1,-1 do
        local it=items[i]
        it.age=it.age+dt
        if it.age>=it.life+(it.delay or 0) then table.remove(items,i) end
    end
    self:Draw()
end

---@param tag string|nil arc | hit | wave | charge；nil 为全部
---@return integer
function V:Count(tag)
    if tag=='arc' then return #self.samples end
    if tag=='wake' then return #self.wake end
    local n=0
    for _,it in ipairs(self.items) do if tag==nil or it.tag==tag then n=n+1 end end
    return tag==nil and n+#self.samples or n
end

local function drop(self,tag)
    for i=#self.items,1,-1 do
        if tag==nil or self.items[i].tag==tag then table.remove(self.items,i) end
    end
end

--- 动作被打断（移动取消、收剑、受击）：不再继续画，蓄力薄片撤掉；
--- 已经留在空中的月牙、命中和落地波前按自己的节奏消失，不会被一下抹掉。
function V:Stop()
    self:End()
    drop(self,'charge')
end

--- 只清刀光与蓄力，命中和落地波前照常播完。
local function dropWake(self)
    for i=#self.wake,1,-1 do self.wakeSpare[#self.wakeSpare+1]=table.remove(self.wake,i) end
    self.thrust.live,self.thrust.released,self.thrust.has=false,false,false
end

--- 只撤掉蓄力面片（弓收弦 / 取消），已经射出的箭的尾迹照常。
function V:DropCharge()
    drop(self,'charge')
end

function V:ClearSword()
    self:End()
    for i=#self.samples,1,-1 do self.spare[#self.spare+1]=table.remove(self.samples,i) end
    dropWake(self)
    drop(self,'charge')
    self:Draw()
end

function V:Clear()
    self:End()
    for i=#self.samples,1,-1 do self.spare[#self.spare+1]=table.remove(self.samples,i) end
    dropWake(self)
    drop(self,nil)
    self:Draw()
end

function V:Dispose()
    self.node:Remove()
end

return V
