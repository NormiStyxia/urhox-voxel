-- 关卡内 HUD 主层（徒步 / 战斗 / 骑龙共用）：状态、任务、时钟、技能栏、提示、横幅、准星、帮助。
-- 由 ruins.RuinsHUD 持有状态并每帧传入 S；本模块只负责布局与绘制，不改玩法。
-- 视觉：深海军蓝玻璃 + 鎏金细线 + 菱形宝石（ui.HudKit）。PC 与触屏共用一套语言，
-- 触屏的按钮/摇杆在 ui.TouchControls，这里在触屏下让出左下与右下区域。
local K=require('ui.HudKit')
local Draw=require('ui.PixelDraw')
local CombatHUD=require('ui.CombatHUD')
local DialogueBox=require('ui.DialogueBox')
local OpeningSequence=require('ui.OpeningSequence')
local C=K.C
local L={}

local SPELL_BUTTONS={
    {name='shatter',key='左键',main=true,accent=C.shatter,label='碎时'},
    {name='freeze',key='E',accent=C.freeze,label='冻结'},
    {name='rewind',key='R',accent=C.rewind,label='回溯'},
}
local COMBAT_BUTTONS={
    {name='attack',icon='sword',key='左键',main=true,accent=C.gold,label='攻击'},
    {name='heavy',icon='skill',key='Q',accent=C.skill,label='武技'},
    {name='run',icon='sprint',key='Shift',accent=C.freeze,label='冲刺'},
    {name='swap',icon='swap',key='Tab',accent=C.rewind,label='切换'},
}
local MOUNT_GROUND={
    {name='breath',key='左键',main=true,accent={255,150,90},label='龙息'},
    {name='ascend',key='Space',accent=C.freeze,label='起飞'},
    {name='breathSpecial',icon='dragon',key='B',accent={255,120,80},label='大招'},
    {name='dismount',key='F',accent=C.gold,label='下龙'},
}
local MOUNT_AIR={
    {name='breath',key='左键',main=true,accent={255,150,90},label='龙息'},
    {name='ascend',key='Space',accent=C.freeze,label='上升'},
    {name='descend',key='C',accent=C.freeze,label='下降'},
    {name='dash',key='Shift',accent=C.freeze,label='冲刺'},
    {name='glide',key='G',accent=C.goldHi,label='滑翔'},
    {name='land',key='L',accent=C.gold,label='降落'},
}
local PHASE_ICON={['黎明']='sun',['白昼']='sun',['黄昏']='sun',['夜晚']='moon'}
local PHASE_TINT={['黎明']={255,196,150},['白昼']={255,226,140},['黄昏']={255,160,100},['夜晚']={190,210,255}}

-- 动画状态（秒）
local anim={objectiveKey='',objectiveAt=-10,messageAt=-10,messageText='',hideAt=-10,
    hintText='',hintAt=-10,hp=nil,hurtAt=-10,lastHP=nil,bossShown=0.0,clockPhase='',clockFlip=-10}
local now=0.0
function L.Tick(dt)
    now=now+(dt or 0)
    DialogueBox.Update(dt)
    OpeningSequence.Update(dt)
end

-- ---------------------------------------------------------------- 状态：头像 + 生命 + 体力
local function Status(vg,S,x,y,k,touch)
    local moves=S.moves
    local r=math.floor(22*k+.5)
    local cx,cy=x+r+2,y+r+2
    local hp,maxHP=moves and moves.hp or 100,moves and moves.maxHP or 100
    local ratio=math.max(0,math.min(1,hp/math.max(1,maxHP)))
    if anim.lastHP and hp<anim.lastHP-.01 then anim.hurtAt=now end
    anim.lastHP=hp
    local hurt=math.max(0,1-(now-anim.hurtAt)/.45)
    local shake=hurt>0 and math.sin(now*70)*2.2*hurt or 0
    cx=cx+shake
    local bx=cx+r+10*k
    local bw=math.floor((touch and 150 or 190)*k)
    -- 状态底板：左实右虚的暗色渐变，保证亮天空下的可读性
    K.Scrim(vg,cx,cy-r-2,bw+r+70*k,(r+2)*2+4,.58)
    -- 头像：外环时钟刻度 + 宝石
    K.Glow(vg,cx,cy,r*1.7,C.ink,.5)
    K.Circle(vg,cx,cy,r+3,C.ink,.75)
    if not K.Portrait(vg,'ui/touch/nomi_avatar_128.png',cx,cy,r) then K.Circle(vg,cx,cy,r,C.navyHi,.9) end
    if hurt>0 then K.Circle(vg,cx,cy,r,C.hpLow,.45*hurt) end
    K.Ring(vg,cx,cy,r+1.5,2.2,C.gold,.95)
    K.Ring(vg,cx,cy,r+4.5,.8,C.gold,.5)
    nvgBeginPath(vg)
    for i=0,11 do
        local ang=i/12*math.pi*2
        local cs,sn=math.cos(ang),math.sin(ang)
        local l=i%3==0 and 3.5 or 2
        nvgMoveTo(vg,cx+cs*(r+4.5),cy+sn*(r+4.5));nvgLineTo(vg,cx+cs*(r+4.5+l),cy+sn*(r+4.5+l))
    end
    nvgStrokeColor(vg,K.Color(C.gold,.8));nvgStrokeWidth(vg,1);nvgStroke(vg)
    K.Gem(vg,cx,cy+r+5,3.2*k,C.freeze,1)
    -- 名字 + 数值
    local nameY=cy-r*.42
    K.Text(vg,'诺米',bx+2,nameY,13*k,C.ivory,NVG_ALIGN_LEFT,1,'serif',1.5)
    local nameW=K.TextWidth(vg,'诺米',13*k,'serif')
    K.Text(vg,'NOMI',bx+nameW+8*k,nameY+1,8.5*k,C.gold,NVG_ALIGN_LEFT,.8,'latin',0,1.5)
    local hpText=string.format('%d',math.max(0,math.ceil(hp)))
    local maxText=string.format(' / %d',math.floor(maxHP))
    local mw=K.TextWidth(vg,maxText,9*k,'latin')
    K.Text(vg,maxText,bx+bw+6*k,nameY+1,9*k,C.dim,NVG_ALIGN_RIGHT,1,'latin',1)
    K.Text(vg,hpText,bx+bw+6*k-mw,nameY,12*k,ratio>.25 and C.ivory or C.hpLow,NVG_ALIGN_RIGHT,1,'latin',1.5)
    -- 生命条
    local barY=cy-2*k
    local barH=math.floor(9*k+.5)
    local trail=S.trail or ratio
    local low=ratio<=.25
    local top=low and C.hpLow or C.hp
    local bottom=low and C.hpLowDeep or C.hpDeep
    if low then
        local pulse=.5+.5*math.sin(now*6)
        nvgBeginPath(vg);nvgRect(vg,bx-4,barY-4,bw+16,barH+8)
        nvgFillPaint(vg,nvgBoxGradient(vg,bx,barY,bw+6,barH,3,8,K.Color(C.hpLow,.35*pulse),K.Color(C.hpLow,0)));nvgFill(vg)
    end
    K.SlantBar(vg,bx,barY,bw,barH,ratio,trail,top,bottom,1,barH*.55)
    -- 分段刻度（每 10 点）
    nvgBeginPath(vg)
    local seg=math.max(1,math.floor(maxHP/10))
    for i=1,seg-1 do
        local sx=bx+bw*i/seg
        nvgMoveTo(vg,sx+barH*.55,barY+1);nvgLineTo(vg,sx,barY+barH-1)
    end
    nvgStrokeColor(vg,K.Color(C.ink,.35));nvgStrokeWidth(vg,1);nvgStroke(vg)
    -- 体力条
    local stamina=moves and moves.stamina
    local sy=barY+barH+5*k
    local sh=math.max(3,math.floor(4*k+.5))
    if stamina then
        local sr=stamina.value/math.max(1,stamina.max)
        local col=stamina.exhausted and C.staminaOut or C.stamina
        K.SlantBar(vg,bx-2,sy,bw*.72,sh,sr,nil,col,{(col[1]*.7),(col[2]*.55),(col[3]*.4)},.95,sh*.55)
        K.Icon(vg,'stamina',bx+bw*.72+8*k,sy+sh*.5,11*k,.9,col)
    end
    return x,y,(bx+bw+12*k)-x,(r+6)*2+2
end

-- ---------------------------------------------------------------- 任务追踪
local function QuestKey(S) return S.site..'|'..S.title..'|'..S.sub end
local function Objective(vg,S,x,y,maxW,k,touch)
    local key=QuestKey(S)
    if key~=anim.objectiveKey then anim.objectiveKey,anim.objectiveAt=key,now end
    if S.title=='' and S.sub=='' then S.layout.questTitle,S.layout.questSub=nil,nil;return 0 end
    local t=K.EaseOut((now-anim.objectiveAt)/.5)
    local slide=(1-t)*-18
    local a=t
    local titleSize=(touch and 13 or 15)*k
    local subSize=(touch and 10.5 or 12)*k
    local siteSize=(touch and 9 or 10)*k
    local pad=12*k
    local textW=maxW-pad-8*k
    local lines=K.Wrap(vg,S.sub,subSize,'sans',textW)
    local titleLines=K.Wrap(vg,S.title,titleSize,'serif',textW)
    local lineH=subSize*1.5
    local h=siteSize*1.6+#titleLines*titleSize*1.35+#lines*lineH+10*k
    local bx=x+slide
    S.layout.questTitle,S.layout.questSub,S.layout.questRight=titleLines,lines,x+maxW
    K.Scrim(vg,bx,y-6*k,maxW+60*k,h+12*k,.72*a)
    -- 金色竖线 + 菱形
    nvgBeginPath(vg);nvgRect(vg,bx,y,1.5,h)
    nvgFillColor(vg,K.Color(C.gold,.8*a));nvgFill(vg)
    K.Diamond(vg,bx+.75,y,3.2*k,C.gold,a)
    -- 新任务时竖线闪光
    if t<1 then K.Glow(vg,bx,y+h*.5,h*.8,C.goldHi,.25*(1-t)) end
    local cy=y+siteSize*.8
    K.Text(vg,S.site,bx+pad,cy,siteSize,C.gold,NVG_ALIGN_LEFT,.9*a,'sans',1,1.2)
    cy=cy+siteSize*.8+titleSize*.72
    for _,line in ipairs(titleLines) do
        K.Text(vg,line,bx+pad,cy,titleSize,C.ivory,NVG_ALIGN_LEFT,a,'serif',1.5)
        cy=cy+titleSize*1.35
    end
    cy=cy-titleSize*.35+lineH*.5+2*k
    for _,line in ipairs(lines) do
        K.Text(vg,line,bx+pad,cy,subSize,C.muted,NVG_ALIGN_LEFT,a,'sans',1.2)
        cy=cy+lineH
    end
    return h
end

-- ---------------------------------------------------------------- 时钟
local function Clock(vg,text,rx,y,k,alpha)
    if text=='' then return 0,0 end
    local phase,hm=text:match('^(%S+)%s+(%S+)$')
    phase=phase or '';hm=hm or text
    if phase~=anim.clockPhase then anim.clockPhase,anim.clockFlip=phase,now end
    local a=alpha or 1
    local size=13*k
    local tw=K.TextWidth(vg,hm,size,'latin')+K.TextWidth(vg,phase,size*.85,'sans')+8*k
    local r=13*k
    local w=tw+r*2+18*k
    local h=r*2
    local x=rx-w
    K.Glass(vg,x,y,w,h,h*.5,a,C.gold,.45)
    -- 日晷徽章
    local cx,cy=x+r,y+r
    K.Circle(vg,cx,cy,r-2,C.ink,.6*a)
    local tint=PHASE_TINT[phase] or C.goldHi
    local flip=K.EaseBack((now-anim.clockFlip)/.6)
    K.Glow(vg,cx,cy,r*1.4,tint,.25*a)
    K.Icon(vg,PHASE_ICON[phase] or 'sun',cx,cy,(r*1.25)*flip,a,tint)
    K.Ring(vg,cx,cy,r-1.5,1,C.gold,.7*a)
    local tx=x+r*2+8*k
    K.Text(vg,phase,tx,cy,size*.85,tint,NVG_ALIGN_LEFT,a,'sans',1)
    K.Text(vg,hm,tx+K.TextWidth(vg,phase,size*.85,'sans')+6*k,cy+1,size,C.ivory,NVG_ALIGN_LEFT,a,'latin',1)
    return w,h
end

-- ---------------------------------------------------------------- 底部技能栏（PC）
local function SkillBar(vg,S,w,h,s,k)
    local list,combat
    if S.mounted then
        list=S.airborne and MOUNT_AIR or MOUNT_GROUND
    elseif CombatHUD.Active() then
        list,combat=COMBAT_BUTTONS,true
        list[1].icon=CombatHUD.Weapon()
        local sword=CombatHUD.Weapon()~='bow'
        list[2].key=sword and 'Q' or '右键'
        list[2].icon=sword and 'skill' or 'arrow_crystal'
        list[2].label=sword and '武技' or '强射'
    else list=SPELL_BUTTONS end
    local n=#list
    local r=27*k
    local gap=r*2+16*k
    local cy=h-s.bottom-r-34*k
    local total=(n-1)*gap
    local x0=w*.5-total*.5
    -- 底栏衬底：中央实、两侧淡出，亮地面上也能看清标签与键帽
    K.Band(vg,w*.5,cy-r-24*k,total*.5+r+70*k,r*2+60*k,.42)
    K.Ornament(vg,w*.5,cy+r+22*k,total*.5+r+60*k,.55,C.gold,0)
    for i,b in ipairs(list) do
        local cx=x0+(i-1)*gap
        local o={main=b.main,accent=b.accent}
        if S.mounted then
            o.down=(b.name=='breath' and S.breathActive) or (b.name=='glide' and S.gliding)
        elseif combat then
            local skill=i==2 and CombatHUD.Weapon()~='bow'
            o.cool,o.total=skill and S.skillCool or 0,skill and S.skillTotal or 1
            o.charge=i==1 and CombatHUD.Charge() or 0
            o.flash=skill and S.skillFlash or 0
        else
            o.cool,o.total=S.cool[b.name] or 0,S.cd[b.name] or 1
            o.charge=b.name=='shatter' and S.charge or 0
        end
        local rr=b.main and r*1.12 or r
        K.SkillSlot(vg,cx,cy,rr,b.icon or b.name,.96,o)
        -- 键帽 + 名称
        local kh=15*k
        local kw=K.Keycap(vg,b.key,0,0,kh,1,nil,true)
        local ky=cy+rr+12*k
        K.Keycap(vg,b.key,cx-kw*.5,ky,kh,.95,b.main and C.gold or nil)
        K.Text(vg,b.label,cx,cy-rr-(b.main and 13 or 9)*k,10.5*k,b.main and C.goldHi or C.ivory,NVG_ALIGN_CENTER,1,'sans',2.5)
    end
    return cy-r*1.12-22*k
end

-- ---------------------------------------------------------------- 准星
local function Crosshair(vg,w,h,S)
    local x,y=math.floor(w*.5),math.floor(h*.5)
    local combat=CombatHUD.Active()
    local aimed=combat and CombatHUD.Aimed() or S.targetGold
    local col=aimed and C.goldHi or C.ivory
    local gap=combat and (CombatHUD.CrossGap()+3) or 7
    local len=7
    -- 用填充矩形而不是描边：描边在缩放变换下会出现中空的双线。
    local function Bars(th,color,alpha)
        local h2=th*.5
        nvgBeginPath(vg)
        nvgRect(vg,x-h2,y-gap-len,th,len);nvgRect(vg,x-h2,y+gap,th,len)
        nvgRect(vg,x-gap-len,y-h2,len,th);nvgRect(vg,x+gap,y-h2,len,th)
        nvgFillColor(vg,K.Color(color,alpha));nvgFill(vg)
    end
    nvgBeginPath(vg)
    nvgRect(vg,x-2,y-gap-len-1,4,len+2);nvgRect(vg,x-2,y+gap-1,4,len+2)
    nvgRect(vg,x-gap-len-1,y-2,len+2,4);nvgRect(vg,x+gap-1,y-2,len+2,4)
    nvgFillColor(vg,K.Color(C.ink,.6));nvgFill(vg)
    Bars(2,col,1)
    K.Circle(vg,x,y,2.4,C.ink,.6);K.Circle(vg,x,y,1.3,col,1)
    if aimed then
        -- 选中：四角括号外扩
        local b=gap+len+5
        nvgBeginPath(vg)
        for sx=-1,1,2 do for sy=-1,1,2 do
            nvgMoveTo(vg,x+sx*b,y+sy*(b-5));nvgLineTo(vg,x+sx*b,y+sy*b);nvgLineTo(vg,x+sx*(b-5),y+sy*b)
        end end
        nvgStrokeColor(vg,K.Color(C.gold,.9));nvgStrokeWidth(vg,1.4);nvgStroke(vg)
    end
    if S.charge>0 and not combat then
        K.Ring(vg,x,y,gap+len+9,2,C.ink,.4)
        K.Arc(vg,x,y,gap+len+9,2,S.charge,S.charge>=1 and C.goldHi or C.shatter,.95)
    end
    if combat then CombatHUD.RenderHit(vg,x,y) end
end

-- ---------------------------------------------------------------- 提示（准星目标 / 操作提示）
local function HintBar(vg,text,cx,y,k,touch,alpha,ink)
    if text=='' then return end
    if text~=anim.hintText then anim.hintText,anim.hintAt=text,now end
    local t=K.EaseOut((now-anim.hintAt)/.25)
    local a=(alpha or 1)*t
    local size=(touch and 11 or 12.5)*k
    local kh=size*1.45
    local shown=K.SpaceKeys(text)
    local tw=K.RichWidth(vg,shown,size,kh)
    local w=tw+34*k
    local h=kh+12*k
    local x=cx-w*.5
    y=y+(1-t)*6
    K.Band(vg,cx,y,w*.5+30*k,h,.62*a)
    K.Ornament(vg,cx,y,w*.5,.6*a,C.gold,0)
    K.Ornament(vg,cx,y+h,w*.5,.6*a,C.gold,0)
    K.RichText(vg,shown,x+17*k,y+h*.5,size,kh,ink or C.ivory,a)
end

-- ---------------------------------------------------------------- 横幅（解谜 / 剧情大提示）
local function Banner(vg,text,showAt,hideAt,w,y,k,touch)
    if text=='' then return end
    local appear=K.EaseOut((now-showAt)/.45)
    local fade=hideAt>showAt and math.max(0,1-(now-hideAt)/.35) or 1
    local a=appear*fade
    if a<=0 then return end
    local size=(touch and 18 or 26)*k
    local lines=K.Wrap(vg,text,size,'serif',math.min(w*.8,720*k))
    local lh=size*1.3
    local h=#lines*lh+26*k
    local half=0
    for _,l in ipairs(lines) do half=math.max(half,K.TextWidth(vg,l,size,'serif')*.5) end
    half=half+70*k
    local cx=w*.5
    K.Band(vg,cx,y,half*appear+20*k,h,.6*a)
    local lineHalf=(half)*appear
    K.Ornament(vg,cx,y,lineHalf,a,C.gold,0)
    K.Ornament(vg,cx,y+h,lineHalf,a,C.gold,0)
    K.Gem(vg,cx,y,4*k,C.freeze,a);K.Gem(vg,cx,y+h,4*k,C.freeze,a)
    -- 光扫
    if appear<1 then K.Glow(vg,cx,y+h*.5,half*.6,C.goldHi,.25*(1-appear)) end
    for i,l in ipairs(lines) do
        K.Text(vg,l,cx,y+13*k+(i-.5)*lh,size,C.goldHi,NVG_ALIGN_CENTER,a,'serif',2,size*.08)
    end
end

-- ---------------------------------------------------------------- 帮助（H）
local function Help(vg,lines,x,y,k)
    local size=11.5*k
    local kh=size*1.45
    local lh=kh+7*k
    local maxW=0
    for _,l in ipairs(lines) do maxW=math.max(maxW,K.RichWidth(vg,K.SpaceKeys(l),size,kh)) end
    local w=maxW+36*k
    local h=#lines*lh+44*k
    x=x-w
    K.Glass(vg,x,y,w,h,6,1,C.gold,.55)
    K.Text(vg,'操作说明',x+18*k,y+17*k,12*k,C.gold,NVG_ALIGN_LEFT,1,'serif',1)
    K.Text(vg,'CONTROLS',x+w-18*k,y+17*k,8.5*k,C.dim,NVG_ALIGN_RIGHT,1,'latin',0,1.5)
    K.Ornament(vg,x+w*.5,y+30*k,w*.5-14*k,.6,C.gold,0)
    for i,l in ipairs(lines) do
        K.RichText(vg,K.SpaceKeys(l),x+18*k,y+38*k+(i-.5)*lh,size,kh,C.ivory,1)
    end
end

-- ---------------------------------------------------------------- 主入口
function L.Render(vg,S)
    K.Begin(vg)
    local w,h,s=Draw.Metrics()
    local touch=S.touch
    local k=K.Scale(w,h,touch)
    local selecting=S.selecting
    local preview=S.preview
    if S.heat and S.heat>0 then
        local f=math.min(w,h)*.17
        nvgBeginPath(vg); nvgRect(vg,0,0,w,h)
        nvgFillPaint(vg,nvgBoxGradient(vg,f*.5,f*.5,w-f,h-f,f*.6,f,
            nvgRGBA(118,15,9,0),nvgRGBA(118,15,9,math.floor(255*S.heat))))
        nvgFill(vg)
    end
    local margin=(touch and 14 or 22)*k
    local left,top=s.left+margin,s.top+margin*.8
    -- 左上：状态（战斗中或受伤后显示；探索满血时也常驻，体现角色）
    local _,_,statusW,statusH=Status(vg,S,left,top,k,touch)
    S.layout.statusRight,S.layout.statusBottom=left+statusW,top+statusH
    S.layout.clockLeft=w-s.right
    -- 任务
    local qy=top+statusH+(touch and 8 or 14)*k
    local questW=math.min((touch and 230 or 300)*k,w*.34)
    local questH=0
    if not selecting then questH=Objective(vg,S,left,qy,questW,k,touch) end
    S.layout.questBottom=qy+questH
    -- 右上：时钟（触屏让出地图/菜单按钮）
    if not selecting then
        local rx=w-s.right-margin
        local cy=top
        if touch then rx=w-s.right-14-2*(44+10)-4 end
        local cw=Clock(vg,S.clock,rx,cy+(touch and 5 or 0),k*(touch and .92 or 1),1)
        S.layout.clockLeft=rx-cw
    end
    local hideHUD = DialogueBox.IsActive() or OpeningSequence.IsActive()
    if S.crossVisible and not selecting and not hideHUD then Crosshair(vg,w,h,S) end
    local hintY=h-s.bottom-150*k
    if not selecting and not preview and not touch and not hideHUD then
        local barTop=SkillBar(vg,S,w,h,s,k)
        hintY=barTop-38*k
    end
    if not selecting and not preview and not hideHUD then
        local shown=S.hint
        if touch then
            HintBar(vg,shown,w*.5,s.top+(CombatHUD.HasBoss() and 92 or 46)*k,k,true,1,S.hintInk)
        else
            HintBar(vg,shown,w*.5,hintY,k,false,1,S.hintInk)
        end
        Banner(vg,S.message,anim.messageAt,anim.hideAt,w,touch and h*.2 or h*.2,k,touch)
    end
    if S.help and not touch and not selecting and not preview then
        Help(vg,S.helpLines,w-s.right-margin,top+48*k,k)
    end
    -- 剧情对话栏渲染 (高层级)
    DialogueBox.Render(vg)
    -- 电影感开场标题幕与黑屏序幕 (绝对顶层全屏遮罩，遮蔽加载)
    OpeningSequence.Render(vg)
    K.Finish(vg)
end
--- 横幅动画时刻由 RuinsHUD.SetMessage 驱动。
function L.MessageShown(text) anim.messageText,anim.messageAt=text,now end
function L.MessageHidden() anim.hideAt=now end
function L.Now() return now end
return L
