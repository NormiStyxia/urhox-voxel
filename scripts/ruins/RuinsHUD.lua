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
local Visibility=require('ui.HudVisibility')
M.SetForgeVisibility=Visibility.SetForgeVisibility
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
        :gsub('U 摆家具　 G 锻造　 M 地图','点右上【菜单】→【家园布置】摆家具')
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
    if not (M.inputBlocked and M.inputBlocked()) and not Visibility.CompanionOwnsHUD()
        and input:GetKeyPress(KEY_H) and not Touch.IsEnabled() then help=not help end
end
local function HelpMode()
    return CombatHUD.Active() and 'combat' or (CombatHUD.Mounted() and 'mounted'
        or (site=='家园小岛' and 'home' or site=='苍翠神木' and 'tree' or 'explore'))
end
local function RenderHUD(self,vg)
    local touch=Touch.IsEnabled()
    local wheel=require('ui.WeaponWheel')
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
    local actionHint,rarity=CombatHUD.Hint()
    S.hintInk=rarity and Draw.ImprintColor(rarity,true)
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
    if Visibility.Hidden('RuinsHUD') then return end
    local depth=Draw.Depth(vg)
    CombatState.Isolated('HUD.Render',CombatState.PerfCall,'hudRebuild',RenderHUD,self,vg)
    Draw.Unwind(vg,depth)
end
function M.Build(spells)
    if not ready then UI.Init({theme='default-dark',scale=UI.Scale.DEFAULT,
        fonts={{family='sans',weights={normal='Fonts/ArkPixel-12px-zh_hans.ttf',bold='Fonts/ArkPixel-12px-zh_hans.ttf'}}}})
        if UI.Inspector then UI.Inspector.Shutdown() end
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
    combat= {'WASD 移动 · Space 跳跃','左键五连/蓄力','剑 Q 重击 · 弓右键强射 · Shift 冲刺','Tab 切武器 / 长按轮盘 · 1/2/3 直选','E 冻结 · R 回溯 · Q 武技','G 锻造（脱战后）· H 隐藏说明'},
    home= {'WASD 移动 · Space 跳跃','U 家具制作目录','瞄准房屋施放回溯 · 逐层修复','G 锻造 · M 地图','Esc 释放鼠标 · H 隐藏说明'},
    tree= {'WASD 移动 · Space 跳跃','走到水车旁按 F 乘吊篮','吊篮可前往水榭 / 客房 / 茶楼','M 地图 · Esc 释放鼠标 · H 隐藏说明'},
    mounted= {'WASD 移动 · 左键/1 持续吐息','Space 起飞/上升 · C 下降','Shift 冲刺 · G 滑翔 · L 降落','B 大招 · F 下龙（着陆后）','Z 远景 · Esc 释放鼠标','H 隐藏说明'},
    explore= {'WASD 移动 · Space 跳跃','按住 Shift 冲刺（耗体力）','左键蓄力碎时 · E 冻结 · R 回溯','Tab 切换 / 长按轮盘 · Q 武技 · G 锻造 · B 背包 · F 上龙','Z 远景','Esc 释放鼠标 · H 隐藏说明'}
    }
    return M.helpLines[mode] or M.helpLines.explore
end
function M.SetHeat(alpha) S.heat=alpha end
function M.SetClock(t) clockText=t or '' end
function M.SetHelpVisible(v) help=v==true end
function M.SetInputBlocker(reader) M.inputBlocked=reader end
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
    site,title,sub='时之遗迹','',''
    displayMessage,message='',''
    Draw.Release(); Kit.Release(); UI.Shutdown(); ready=false
end
return M
