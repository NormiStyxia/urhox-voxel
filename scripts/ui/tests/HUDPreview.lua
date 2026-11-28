-- HUD 快速预览入口（不跑玩法）：以实机截图作背景，依次摆出关卡 HUD 的各状态并截图。
-- 运行：UrhoXRuntime ui/tests/HUDPreview.lua -tapcode_dir=<项目根> -hud-bg=<目录> -hud-out=<前缀> [-hud-touch=1]
-- 背景目录需含 bg.png（从 screenshots/hud 复制），用 AddResourceDir 挂载，不进构建包。
-- -hud-dpr=2：用代理 graphics 模拟手机像素比（物理分辨率不变，逻辑尺寸 = 物理 / DPR）。
for _,a in ipairs(GetArguments()) do
    local d=tonumber(a:match('^%-hud%-dpr=([%d%.]+)$') or '')
    if d then
        local real=graphics
        graphics=setmetatable({GetDPR=function() return d end},{__index=function(_,key)
            local value=real[key]
            if type(value)=='function' then return function(_,...) return value(real,...) end end
            return value
        end})
    end
end
-- 无窗口渲染时 input.focus 恒为 false，武器轮会按 focus-lost 立即关闭：预览里代理成有焦点。
do
    local real=input
    input=setmetatable({},{__index=function(_,key)
        if key=='focus' then return true end
        if key=='minimized' then return false end
        local value=real[key]
        if type(value)=='function' then return function(_,...) return value(real,...) end end
        return value
    end,__newindex=function(_,key,value) real[key]=value end})
end
local HUD=require('ruins.RuinsHUD')
local CombatHUD=require('ui.CombatHUD')
local CombatState=require('combat.CombatState')
local Controls=require('ui.TouchControls')
local Input=require('ui.TouchInput')
local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Wheel=require('ui.WeaponWheel')
local WHEEL_ITEMS={{id='sword',name='长剑',tag='近距离 / 削切'},{id='bow',name='长弓',tag='远距离 / 单点'},
    {id='time',name='时间法器',tag='中距离 / 碎时 · 冻结 · 回溯'}}
---@type Scene
local scene
local out,touch,bgDir='screenshots/hud/pv_',false,nil
local wheelOnly=false
local wheelPick
local function OpenWheel(i)
    if not Wheel.IsOpen() then Wheel.Open({items=WHEEL_ITEMS,weapon='sword',touch=touch,anchorX=.6,anchorY=.56}) end
    wheelPick=i
end
for _,a in ipairs(GetArguments()) do
    local o=a:match('^%-hud%-out=(.+)$'); if o then out=o end
    local b=a:match('^%-hud%-bg=(.+)$'); if b then bgDir=b end
    if a=='-hud-touch=1' then touch=true end
    if a=='-hud-wheel=1' then wheelOnly=true end
end
local touchState={cool={},cooldown={shatter=.35,freeze=5,rewind=3},canMount=false,weapon='sword'}
local moves={hp=100,maxHP=100,age=0,invuln=0,numbers={},
    stamina={value=72,max=100,clock=0,shownAt=0,denyAt=-10,exhausted=false}}
local hud={moves=moves,combat=false,weapon='sword',charge=0,enemies={}}
local boss={boss=true,aggro=true,dead=false,active=true,hp=620,maxHP=1000,poise=64,maxPoise=100,
    config={name='石甲兽'},parts={}}
local frame=0
local rideState={mounted=false}
local step=0
local STEPS
local function Combat(on,weapon)
    hud.combat=on;hud.weapon=weapon or 'sword'
    touchState.combat=on;touchState.weapon=weapon or 'sword'
end
STEPS={
    {name='wheel_sword',wheel=true,fn=function() OpenWheel(1) end},
    {name='wheel_bow',wheel=true,fn=function() OpenWheel(2) end},
    {name='wheel_time',wheel=true,fn=function() OpenWheel(3) end},
    {name='wheel_end',wheel=true,fn=function() wheelPick=nil;Wheel.ForceClose('preview') end},
    {name='explore',fn=function()
        HUD.SetObjective('打通被封的城门','南门被碎石堵住了。准星对准碎石，按左键施放「碎时」把它打碎。')
        HUD.SetHint('点击画面锁定鼠标 · Esc 释放  ·  M 地图 · F10 设置 · H 隐藏说明')
    end},
    {name='aim_charge',fn=function()
        HUD.SetHint('')
        HUD.SetTarget('◇ 碎石堆 · 左键碎时',true)
        HUD.UpdateSlots({freeze=3.2},.62)
        touchState.charge,touchState.charging=.62,true
        touchState.cool={freeze=3.2}
    end},
    {name='banner',fn=function()
        HUD.SetTarget('')
        HUD.UpdateSlots({},0)
        touchState.charge,touchState.charging=0,false
        HUD.SetObjective('修复断桥','桥体残片悬在裂隙中。站在岸边，瞄准带金色符脉的悬空桥片，按 R 施放「回溯」。')
        HUD.SetMessage('城门已打通')
    end},
    {name='combat_sword',fn=function()
        HUD.SetMessage('')
        Combat(true,'sword')
        moves.hp=64
        HUD.SetWeaponSkillCooldown(2.4,4,0)
        touchState.skillLeft=2.4
    end},
    {name='combat_boss',fn=function()
        hud.enemies={boss}
        moves.hp=22
        moves.stamina.value=18
        moves.stamina.exhausted=true
    end},
    {name='combat_bow',fn=function()
        hud.enemies={}
        Combat(true,'bow')
        moves.hp=100
        moves.stamina.value=100;moves.stamina.exhausted=false
        HUD.SetWeaponSkillCooldown(0,4,0)
        touchState.skillLeft=0
    end},
    {name='help',pcOnly=true,fn=function()
        Combat(false)
        HUD.SetHelpVisible(true)
    end},
    {name='mounted_ground',fn=function()
        HUD.SetHelpVisible(false)
        Combat(false)
        touchState.mounted,touchState.airborne=true,false
        rideState.mounted,rideState.airborne=true,false
        HUD.SetObjective('遗迹看守者已苏醒','巨龙认可了你。走近它按 F 骑乘，Space 起飞。')
    end},
    {name='mounted_air',fn=function()
        touchState.airborne,touchState.gliding=true,true
        rideState.airborne,rideState.gliding,rideState.breath=true,true,true
    end},
    {name='mount_prompt',touchOnly=true,fn=function()
        touchState.mounted,touchState.airborne,touchState.gliding=false,false,false
        rideState.mounted=false
        touchState.canMount=true
    end},
}
local BgLayer=UI.Panel:Extend('HUDPreviewBG')
function BgLayer:Render(vg)
    local w,h=Draw.Metrics()
    Draw.Begin(vg,true)
    if not self.img or self.img<=0 then self.img=nvgCreateImage(vg,'bg.png',0) end
    if self.img and self.img>0 then
        nvgBeginPath(vg);nvgRect(vg,0,0,w,h)
        nvgFillPaint(vg,nvgImagePattern(vg,0,0,w,h,0,self.img,1));nvgFill(vg)
    end
    Draw.Finish(vg)
end
function Start()
    if bgDir then cache:AddResourceDir(bgDir) end
    scene=Scene()
    scene:CreateComponent('Octree')
    local camera=scene:CreateChild('Camera'):CreateComponent('Camera')
    renderer:SetViewport(0,Viewport:new(scene,camera))
    HUD.Build({{id='shatter',cooldown=.35},{id='freeze',cooldown=5},{id='rewind',cooldown=3}})
    HUD.root:InsertChild(BgLayer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'},1)
    HUD.SetRideState(function() return rideState end)
    HUD.SetSite('时之遗迹')
    HUD.SetClock('白昼 12:18')
    if touch~=Input.IsEnabled() then Input.Toggle() end
    Controls.Attach(HUD.root,function() return touchState end)
    CombatState.Configure({})
    SubscribeToEvent('Update','HUDPreview_Update')
end
local WAIT=30
function HUDPreview_Update(_,data)
    local dt=data:GetFloat('TimeStep')
    frame=frame+1
    moves.age=moves.age+dt
    moves.stamina.clock=moves.age
    if hud.combat then CombatState.Enter('preview') else CombatState.Exit('stop') end
    CombatHUD.Set(hud)
    Controls.Update(dt)
    Wheel.Update(dt)
    if wheelPick then Wheel.DebugSelect(wheelPick) end
    if frame%WAIT==WAIT-1 and step>0 then
        local image=Image()
        if graphics:TakeScreenShot(image) then image:SavePNG(out..STEPS[step].name..'.png') end
        print('HUDPreview: saved '..STEPS[step].name)
    end
    if frame%WAIT==0 then
        step=step+1
        while STEPS[step] and ((STEPS[step].touchOnly and not touch) or (STEPS[step].pcOnly and touch) or (wheelOnly~=(STEPS[step].wheel==true))) do step=step+1 end
        if not STEPS[step] then print('HUDPreview: done');engine:Exit();return end
        STEPS[step].fn()
    end
end
function Stop() Controls.Stop();HUD.Stop() end
