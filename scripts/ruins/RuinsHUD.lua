-- 关卡内 HUD：UI.Panel 子类持有渲染事件与生命周期，整棵显示树 pointerEvents="none"。
-- 本模块保存 HUD 状态（任务/提示/横幅/冷却…）并提供对外 API；绘制在 ui.LevelHUD（矢量玻璃风），
-- 战斗专属层（敌人血条、首领条、伤害数字）在 ui.CombatHUD。
local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Touch=require('ui.TouchInput')
local Controls=require('ui.TouchControls')
local CombatHUD=require('ui.CombatHUD')
local CombatState=require('combat.CombatState')
local Level=require('ui.LevelHUD')
local Kit=require('ui.HudKit')
local M={}
-- Forge owns the visibility signal; the global survives module-cache key differences.
local forgeHiddenLogged=false
local forgeRead
function M.SetForgeVisibility(reader) forgeRead=reader end
local function ForgeHidden()
    local forge=package.loaded['ui.ForgePanel']
    local hidden=rawget(_G,'FORGE_HUD_HIDDEN')==true
        or (forgeRead and forgeRead()==true)
        or (type(forge)=='table' and forge.HudHidden and forge.HudHidden()==true)
    if hidden then
        if not forgeHiddenLogged then print('HUD: hidden by forge (layer=RuinsHUD)');forgeHiddenLogged=true end
    elseif not (type(forge)=='table' and forge.IsOpen and forge.IsOpen()) then forgeHiddenLogged=false end
    return hidden
end
local ready=false
local EMPTY={}
local combatObjective={x=0,y=0,h=0}
local mobileLast,mobileResult
local site,title,sub,hint,message,target,clockText='时之遗迹','','','','','',''
local displayMessage=''
local cool,cd={},{}
local charge,crossVisible,targetGold=0,true,false
local SKILL_FLASH=.35
local skillCool,skillTotal,skillFlash=0.0,1.0,0.0
local help=false
local C=Draw.colors
local Layer=UI.Panel:Extend('RuinsLevelHUD')
local function MobileText(text)
    if not Touch.IsEnabled() then return text end
    if mobileLast==text then return mobileResult end
    local t=text:gsub('按左键施放','按住【碎时】蓄力，松手施放'):gsub('按 R 施放','点【回溯】施放')
        :gsub('按 E','点【冻结】'):gsub('按 F 骑乘，Space 起飞','点【上龙】骑乘，再点【起飞】')
        :gsub('%[R 回溯%]','【回溯】'):gsub('按 R','点【回溯】')
        :gsub('%[左键 碎时%]','【碎时】'):gsub('左键碎时','【碎时】')
        :gsub('U 摆家具　 J 家园房屋　 G 锻造　 M 地图','点右上【菜单】摆家具与家园房屋 · 地图')
        :gsub('走到水车旁乘吊篮，前往水榭、客房与茶楼　 M 地图','走到水车旁点吊篮，前往水榭、客房与茶楼')
    mobileLast,mobileResult=text,t
    return t
end
M.MobileText=MobileText
-- 每帧复用的渲染快照，避免 Render 里分配。
local S={layout={},cool=EMPTY,cd=EMPTY,helpLines=EMPTY}
local trailShown,trailFrom,trailAt,trailHP=nil,1.0,nil,nil
local function HealthTrail(moves)
    if not moves then return nil end
    local ratio=moves.hp/math.max(1,moves.maxHP)
    local now=Level.Now()
    if trailHP==nil or ratio>trailHP then trailShown,trailFrom,trailAt=ratio,ratio,nil
    elseif ratio<trailHP and not trailAt then trailFrom,trailAt=trailShown or trailHP,now end
    trailHP=ratio
    if trailAt then
        local t=math.max(0,math.min(1,(now-trailAt-.35)/.45))
        trailShown=trailFrom+(ratio-trailFrom)*t
        if t>=1 then trailAt=nil end
    end
    return trailShown
end
function Layer:Update(dt)
    Level.Tick(dt)
    if input:GetKeyPress(KEY_H) and not Touch.IsEnabled() then help=not help end
end
local function HelpMode()
    return CombatHUD.Active() and 'combat' or (CombatHUD.Mounted() and 'mounted'
        or (site=='家园小岛' and 'home' or site=='苍翠神木' and 'tree' or 'explore'))
end
local function RenderHUD(self,vg)
    if ForgeHidden() or (M.house and M.house.open) then return end
    local touch=Touch.IsEnabled()
    local wheel=package.loaded['ui.WeaponWheel']
    S.touch=touch
    S.selecting=wheel and wheel.IsOpen and wheel.IsOpen() or false
    S.preview=not touch and CombatHUD.Preview()
    S.site,S.title,S.sub=site,MobileText(title),MobileText(sub)
    S.clock=clockText
    S.cool,S.cd,S.charge=cool,cd,charge
    S.skillCool,S.skillTotal,S.skillFlash=skillCool,skillTotal,skillFlash/SKILL_FLASH
    S.crossVisible,S.targetGold=crossVisible,targetGold
    S.moves=CombatHUD.Moves()
    local ride=M.rideState and M.rideState() or EMPTY
    S.mounted,S.airborne,S.gliding,S.breathActive=CombatHUD.Mounted() or ride.mounted==true,ride.airborne==true,ride.gliding==true,ride.breath==true
    S.trail=HealthTrail(S.moves)
    local actionHint=CombatHUD.Hint()
    if not actionHint and charge>0 then actionHint=touch and '碎时蓄力 · 松开【碎时】释放' or '碎时蓄力 · 松开 左键 释放' end
    S.hint=M.SelectHint(actionHint,MobileText(target),touch and Controls.Hint() or hint)
    S.message=displayMessage
    S.help=help
    if help then S.helpLines=M.HelpLines(HelpMode()) end
    Level.Render(vg,S)
    local w,h,s=Draw.Metrics()
    combatObjective.x,combatObjective.y,combatObjective.h=s.left+16,S.layout.questBottom or 0,0
    combatObjective.statusRight,combatObjective.statusBottom=S.layout.statusRight or 0,S.layout.statusBottom or 0
    combatObjective.clockLeft=S.layout.clockLeft or w
    Draw.Begin(vg,true)
    nvgShapeAntiAlias(vg,1)
    CombatHUD.Render(vg,w,h,s,combatObjective)
    Draw.Finish(vg)
end
function Layer:Render(vg)
    if (M.companionPanel and M.companionPanel.open) or ForgeHidden() then return end
    local depth=Draw.Depth(vg)
    CombatState.Isolated('HUD.Render',CombatState.PerfCall,'hudRebuild',RenderHUD,self,vg)
    Draw.Unwind(vg,depth)
end
-- The panel shares the HUD coordinate system with raw mouse and touch events.
local HouseLayer=UI.Panel:Extend('HomeHouseControls')
local stages={[0]='废墟','一层','两层','三层'}
local panelInk={37,55,56};local panelPaper={236,226,197};local brass={181,148,88}
local function houseLayout()
    local w,h,s=Draw.Metrics()
    local safeW,safeH=w-s.left-s.right,h-s.top-s.bottom
    local width,height=math.min(264,safeW-20),math.min(222,safeH-12)
    return s.left+16,Draw.Snap(s.top+safeH*.47),Draw.Snap(w-s.right-width-10),
        Draw.Snap(s.top+(safeH-height)*.5),width,height
end
local function inBox(x,y,l,t,w,h) return x>=l and x<l+w and y>=t and y<t+h end
local function houseTarget(self,x,y)
    local lx,ly,l,t,w,h=houseLayout()
    if not self.open then
        if inBox(x,y,lx,ly,108,42) then return 'open' end
        return
    end
    if inBox(x,y,l+w-66,t+4,62,40) then return 'close' end
    local bw=math.floor((w-32)/2);local bh=math.floor((h-99)/2)
    for n=0,3 do
        if inBox(x,y,l+12+n%2*(bw+8),t+61+n//2*(bh+6),bw,bh) then return n end
    end
end
function HouseLayer:Close()
    self.contact=nil
    if self.open then self.open=false;self.port.changed(false) end
end
function HouseLayer:Activate(action)
    if action=='close' then self:Close();return end
    if not self.port.available() then self:Close();return end
    if action=='open' then self.open=true;self.message=nil;self.port.changed(true);return end
    if stages[action]==nil then return end
    if self.port.get()==action then self.message='已是'..stages[action];return end
    local ok,why=self.port.set(action)
    if ok then
        self.message='已切换至'..stages[self.port.get()]
    else
        -- The HUD font subset contains 将要. Use it for the occupancy response.
        self.message=type(why)=='string' and why~='' and why:gsub('即将','将要') or '暂不可切换，请稍后再试'
    end
end
function HouseLayer:Key(key,repeatKey)
    if not self.open and (key~=KEY_J or not self.port.available()) then return false end
    if repeatKey then return true end
    if key==KEY_J then self:Activate(self.open and 'close' or 'open')
    elseif key==KEY_ESCAPE then self:Close()
    elseif key>=KEY_0 and key<=KEY_3 then self:Activate(key-KEY_0) end
    return true
end
function HouseLayer:Down(id,x,y)
    if not self.open and not self.port.available() then return false end
    local action=houseTarget(self,x,y)
    if not action and not self.open then return false end
    if not self.contact then self.contact={id=id,x=x,y=y,action=action} end
    return true
end
function HouseLayer:Move(id,x,y)
    local p=self.contact
    if p and p.id==id and (x-p.x)^2+(y-p.y)^2>36 then p.action=nil end
end
function HouseLayer:Up(id,x,y)
    local p=self.contact
    if not p or p.id~=id then return self.open end
    self.contact=nil
    if p.action~=nil and (x-p.x)^2+(y-p.y)^2<=36 and p.action==houseTarget(self,x,y) then self:Activate(p.action) end
    return true
end
function HouseLayer:Render(vg)
    if not self.port.available() then return end
    local lx,ly,l,t,w,h=houseLayout()
    Draw.Begin(vg,true)
    if not self.open then
        Draw.Rect(vg,lx,ly,108,42,panelInk,.94);Draw.Rect(vg,lx,ly,3,42,brass)
        Draw.Text(vg,Touch.IsEnabled() and '家园房屋' or '家园房屋  J',lx+54,ly+21,12,C.paper,NVG_ALIGN_CENTER)
    else
        local current=self.port.get()
        Draw.Rect(vg,l+3,t+4,w,h,C.deep,.55);Draw.Rect(vg,l,t,w,h,brass)
        Draw.Rect(vg,l+2,t+2,w-4,h-4,panelPaper);Draw.Rect(vg,l+2,t+2,w-4,39,panelInk)
        Draw.Text(vg,'家园房屋',l+14,t+21,24,C.paper);Draw.Text(vg,'返回 ×',l+w-12,t+21,12,C.paper,NVG_ALIGN_RIGHT)
        Draw.Text(vg,'当前 · '..(stages[current] or '等待中'),l+14,t+50,12,C.brown)
        local bw=math.floor((w-32)/2);local bh=math.floor((h-99)/2)
        for n=0,3 do
            local x,y=l+12+n%2*(bw+8),t+61+n//2*(bh+6)
            Draw.Rect(vg,x,y,bw,bh,n==current and panelInk or brass)
            Draw.Rect(vg,x+1,y+1,bw-2,bh-2,n==current and panelInk or panelPaper)
            Draw.Text(vg,stages[n],x+bw*.5,y+bh*.5,24,n==current and C.paper or C.brown,NVG_ALIGN_CENTER)
            if not Touch.IsEnabled() then Draw.Text(vg,tostring(n),x+6,y+9,12,n==current and C.gold or C.brown) end
        end
        Draw.Text(vg,self.message or (Touch.IsEnabled() and '点选房屋状态' or '按 0-3 切换 · Esc 返回'),l+14,t+h-15,12,C.brown)
    end
    Draw.Finish(vg)
end
function M.AttachHouse(port)
    local panel=HouseLayer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    panel.port=port;M.root:AddChild(panel);M.house=panel;return panel
end

function M.Build(spells)
    if not ready then UI.Init({theme='default-dark',scale=UI.Scale.DEFAULT,
        fonts={{family='sans',weights={normal='Fonts/ArkPixel-12px-zh_hans.ttf',bold='Fonts/ArkPixel-12px-zh_hans.ttf'}}}})
        if UI.Inspector and UI.Inspector.Init then UI.Inspector.Init(UI,{hotkey=KEY_F4}) end
        ready=true
    end
    cd={}
    for _,sp in ipairs(spells) do cd[sp.id]=sp.cooldown end
    M.root=UI.Panel{width='100%',height='100%',pointerEvents='none',children={Layer{width='100%',height='100%',pointerEvents='none'}}}
    UI.SetRoot(M.root,true)
end
function M.SetSite(name) site=name or '时之遗迹' end
function M.SetObjective(t,s) title,sub=t or '',s or '' end
function M.SelectHint(action,aim,pointerHint)
    if action and action~='' then return action end
    if aim and aim~='' then return aim end
    return pointerHint or ''
end
function M.HelpLines(mode)
    if M.helpLines then return M.helpLines[mode] or M.helpLines.explore end
    M.helpLines={
    combat= {'WASD 移动 · Space 跳跃','左键五连/蓄力','剑 Q 重击 · 弓右键强射 · Shift 冲刺','Tab 切武器 / 长按轮盘 · 1/2/3 直选','E 冻结 · R 回溯 · Q 武技','G 锻造（脱战后）· F7 动画预览','F5 伤害数字 · F6 辅助瞄准','F8 传送 · F9 木桩 · F4 UI检查','Shift+F9 触屏开关 · H 隐藏说明'},
    home= {'WASD 移动 · Space 跳跃','U 摆放家具 · R 旋转 · ← → 选家具','J 家园房屋 · G 锻造 · M 地图','Esc 释放鼠标 · H 隐藏说明'},
    tree= {'WASD 移动 · Space 跳跃','走到水车旁按 F 乘吊篮','吊篮可前往水榭 / 客房 / 茶楼','M 地图 · Esc 释放鼠标 · H 隐藏说明'},
    mounted= {'WASD 移动 · 左键/1 持续吐息','Space 起飞/上升 · C 下降','Shift 冲刺 · G 滑翔 · L 降落','B 大招 · F 下龙（着陆后）','Z 远景 · Esc 释放鼠标','H 隐藏说明'},
    explore= {'WASD 移动 · Space 跳跃','按住 Shift 冲刺（耗体力）','左键蓄力碎时 · E 冻结 · R 回溯','Tab 切换 / 长按轮盘 · Q 武技 · G 锻造 · B 背包 · F 上龙','F7 动画预览 · F8 传送 · F9 木桩','F4 UI检查 · Shift+F9 触屏开关','Z 远景 · 按住 T 快进时间','Esc 释放鼠标 · H 隐藏说明'}
    }
    return M.helpLines[mode] or M.helpLines.explore
end
function M.SetClock(t) clockText=t or '' end
function M.SetHelpVisible(v) help=v==true end
--- 本帧布局快照（验收测试读取）：statusRight/statusBottom/questBottom/clockLeft，及 questLines。
function M.Layout() return S.layout end
--- 骑乘状态读取器（PC 底栏切换为骑龙技能）：返回 {mounted,airborne,gliding,breath}。
function M.SetRideState(reader) M.rideState=reader end
function M.SetHint(t) hint=t or '' end
function M.SetMessage(t)
    t=t or ''
    if t==message then return end
    message=t
    if t=='' then Level.MessageHidden() else displayMessage=t; Level.MessageShown(t) end
end
function M.SetTarget(t,obj) target,targetGold=t or '',obj~=nil end
function M.SetCrossVisible(v) crossVisible=v==true end
function M.IsCrossVisible() return crossVisible end
function M.UpdateSlots(c,q) cool,charge=c or EMPTY,q or 0 end
-- Sword Q cooldown for the bottom bar; dt drives the ready pulse.
function M.SetWeaponSkillCooldown(left,total,dt)
    if skillCool>0 and left<=0 then skillFlash=SKILL_FLASH end
    skillCool,skillTotal=math.max(0,left),math.max(.001,total)
    skillFlash=math.max(0,skillFlash-(dt or 0))
end
function M.IsPointerOverUI() return UI.IsPointerOverUI() end
function M.Stop()
    M.house=nil
    site,title,sub='时之遗迹','',''
    displayMessage,message='',''
    Draw.Release(); Kit.Release(); UI.Shutdown(); ready=false
end
return M
