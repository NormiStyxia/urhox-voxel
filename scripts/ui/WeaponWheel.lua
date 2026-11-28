-- Hand-anchored weapon selector. UI owns layout, dispatch and the NanoVG frame.
-- Public functions use dot calls. Anchors are normalized physical-screen points.
local UI = require('urhox-libs/UI')
local Kit = require('ui.HudKit')
local TouchInput = require('ui.TouchInput')
local M = {}
local C = Kit.C
local DEFAULT_ITEMS = {
    {id='sword', name='长剑', tag='近距离 / 削切'},
    {id='bow', name='长弓', tag='远距离 / 单点'},
}
-- 每把武器的识别色、图标（assets/ui/hud）与卡片里列出的操作（键位, 动作, 图标）。
local ACCENT = {sword={255,178,122}, bow={146,228,172}, time={172,188,255}}
local ICON = {sword='sword', bow='bow', time='hourglass'}
local VERBS = {
    sword={{'左键','攻击','sword'},{'Q','武技','skill'}},
    bow={{'左键','射箭','bow'},{'右键','强射','arrow_crystal'}},
    time={{'左键','碎时','shatter'},{'E','冻结','freeze'},{'R','回溯','rewind'}},
}
local NUMBER_KEYS = {KEY_1, KEY_2, KEY_3, KEY_4}
local session
local releaseGuard = false
local guardFrames = 0
local START, SPAN = math.rad(-104), math.rad(140)
local INNER, OUTER, SLOT_R, HUB_R = 100, 228, 46, 34
local CARD_W, CARD_H = 276, 102
local CLOSE_TIME = .12
-- Hub-relative extents at size 1 (names outside the band, card + hint).
-- PC keeps the card below the arc; touch puts it left of the hub to save height.
local EXTENT = {
    pc={l=104, r=OUTER+104, t=OUTER+46, b=OUTER*.62+CARD_H+52},
    touch={l=HUB_R+22+CARD_W+8, r=OUTER+104, t=OUTER+46, b=124},
}
M.GAIN = 1.0      -- virtual cursor px per mouse px (CSS)
M.DEADZONE = 24   -- CSS px of push before direction counts
local function Clamp(x,a,b) return math.max(a,math.min(b,x)) end
local function Consume(event)
    if event then event:StopPropagation(); event:PreventDefault() end
end
local function Released()
    return input.numTouches == 0 and not input:GetMouseButtonDown(MOUSEB_LEFT)
        and not input:GetMouseButtonDown(MOUSEB_RIGHT) and not input:GetKeyDown(KEY_TAB)
end

-- Pure geometry in CSS pixels; no graphics/input dependencies. Safe area is CSS.
-- Exposed for offline construction previews and future item counts.
function M.Layout(width,height,anchorX,anchorY,touch,count,safe)
    safe=safe or {left=0,right=0,top=0,bottom=0}
    local left,right=(safe.left or 0)+12,width-(safe.right or 0)-12
    local top,bottom=(safe.top or 0)+12,height-(safe.bottom or 0)-12
    local e=touch and EXTENT.touch or EXTENT.pc
    local base=touch and Clamp(math.min(width/844,height/390),.7,1.2) or Clamp(math.min(width/1280,height/720),.75,1.35)
    local size=math.min(base,(right-left)/(e.l+e.r),(bottom-top)/(e.t+e.b))
    size=math.max(.3,size)
    local inner,outer=INNER*size,OUTER*size
    local ax,ay=Clamp(anchorX or .52,0,1)*width,Clamp(anchorY or .5,0,1)*height
    -- Move the assembly only when necessary; the hub stays on the hand otherwise.
    local cx=Clamp(ax,left+e.l*size,math.max(left+e.l*size,right-e.r*size))
    local cy=Clamp(ay,top+e.t*size,math.max(top+e.t*size,bottom-e.b*size))
    local layout={width=width,height=height,ax=ax,ay=ay,cx=cx,cy=cy,touch=touch==true,
        inner=inner,outer=outer,size=size,start=START,span=SPAN,slots={}}
    if touch then
        layout.cardX,layout.cardY=cx-(HUB_R+22+CARD_W)*size,cy-14*size
    else
        layout.cardX,layout.cardY=cx-96*size,cy+OUTER*.62*size
    end
    count=count or #DEFAULT_ITEMS
    for i=1,count do
        local a=START+SPAN*(i-.5)/count
        local r=(inner+outer)*.5
        layout.slots[i]={angle=a,x=cx+math.cos(a)*r,y=cy+math.sin(a)*r,
            from=START+SPAN*(i-1)/count,to=START+SPAN*i/count}
    end
    return layout
end

-- strict=true: actual hollow band only; false: directional PC selection beyond it.
function M.HitTest(layout,x,y,strict)
    local dx,dy=x-layout.cx,y-layout.cy
    local radius=math.sqrt(dx*dx+dy*dy)
    if radius<layout.inner-(strict and 0 or 30*layout.size) then return nil end
    if strict and radius>layout.outer then return nil end
    local a=math.atan(dy,dx)
    if a<layout.start or a>layout.start+layout.span then return nil end
    local index=math.min(#layout.slots,math.floor((a-layout.start)/layout.span*#layout.slots)+1)
    return index>0 and index or nil
end
local function Metrics(s)
    local scale=UI.GetScale()
    local dpr=graphics:GetDPR()
    s.factor=dpr/scale -- CSS -> UI base pixels (UI applies base -> physical once).
    local safe=UI.GetSafeAreaInsets()
    s.layout=M.Layout(graphics:GetWidth()/dpr,graphics:GetHeight()/dpr,s.anchorX,s.anchorY,s.touch,#s.items,
        {left=safe.left/s.factor,right=safe.right/s.factor,top=safe.top/s.factor,bottom=safe.bottom/s.factor})
end

-- ---------------------------------------------------------------- drawing
local function Sector(vg,cx,cy,r0,r1,a0,a1)
    nvgBeginPath(vg)
    nvgArc(vg,cx,cy,r1,a0,a1,NVG_CW)
    nvgArc(vg,cx,cy,r0,a1,a0,NVG_CCW)
    nvgClosePath(vg)
end
local function ArcLine(vg,cx,cy,r,a0,a1,color,alpha,width)
    if a1<=a0 then return end
    nvgBeginPath(vg);nvgArc(vg,cx,cy,r,a0,a1,NVG_CW)
    nvgStrokeColor(vg,Kit.Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
local function Radial(vg,cx,cy,a,r0,r1,color,alpha,width)
    local c,s=math.cos(a),math.sin(a)
    nvgBeginPath(vg);nvgMoveTo(vg,cx+c*r0,cy+s*r0);nvgLineTo(vg,cx+c*r1,cy+s*r1)
    nvgStrokeColor(vg,Kit.Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
local function Mix(a,b,t)
    return {a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t,a[3]+(b[3]-a[3])*t}
end
local SILVER_HI, SILVER_LO = {226,232,244}, {104,116,140}
-- Octagonal gem medallion, the same family as the HUD skill slots, scaled up.
local function Slot(vg,x,y,r,icon,accent,hl,a,k)
    nvgBeginPath(vg);nvgCircle(vg,x,y+r*.16,r*1.32)
    nvgFillPaint(vg,nvgRadialGradient(vg,x,y+r*.16,r*.6,r*1.32,Kit.Color(C.ink,.55*a),Kit.Color(C.ink,0)));nvgFill(vg)
    if hl>0 then Kit.Glow(vg,x,y,r*1.7,accent,.42*hl*a) end
    -- rim: silver -> gold as the slot lights up
    local hi,lo=Mix(SILVER_HI,C.goldHi,hl),Mix(SILVER_LO,C.goldDeep,hl)
    Kit.OctPath(vg,x,y,r)
    nvgFillPaint(vg,nvgLinearGradient(vg,x,y-r,x,y+r,Kit.Color(hi,a),Kit.Color(lo,a)));nvgFill(vg)
    local inner=r*.9
    Kit.OctPath(vg,x,y,inner)
    nvgFillPaint(vg,nvgLinearGradient(vg,x,y-inner,x,y+inner,
        Kit.Color(Mix({30,44,76},{48,68,110},hl),.95*a),Kit.Color({8,14,30},.95*a)));nvgFill(vg)
    Kit.Glow(vg,x,y,inner,accent,(.16+.30*hl)*a)
    Kit.OctPath(vg,x,y,inner-3*k)
    nvgStrokeColor(vg,Kit.Color(accent,(.28+.42*hl)*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    nvgBeginPath(vg);nvgMoveTo(vg,x-inner*.36,y-inner+2*k);nvgLineTo(vg,x+inner*.36,y-inner+2*k)
    nvgStrokeColor(vg,Kit.Color(C.white,.3*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    Kit.Icon(vg,icon,x,y,inner*1.22,(.72+.28*hl)*a)
    local g=3.4*k
    for i=0,3 do
        local ang=i*math.pi*.5
        local gx,gy=x+math.cos(ang)*(r+.5),y+math.sin(ang)*(r+.5)
        if hl>.02 then Kit.Gem(vg,gx,gy,g,accent,hl*a) end
        if hl<.98 then Kit.Diamond(vg,gx,gy,g*.7,SILVER_HI,(1-hl)*.8*a) end
    end
end
-- Clock dial at the hand: the needle shows where the selection points.
local function Hub(vg,l,hand,accent,a,k,touch)
    local x,y,r=l.cx,l.cy,HUB_R*k
    Kit.Glow(vg,x,y,r*2.1,C.ink,.5*a)
    nvgBeginPath(vg);nvgCircle(vg,x,y,r)
    nvgFillPaint(vg,nvgLinearGradient(vg,x,y-r,x,y+r,Kit.Color(C.goldHi,a),Kit.Color(C.goldDeep,a)));nvgFill(vg)
    nvgBeginPath(vg);nvgCircle(vg,x,y,r-2.6*k)
    nvgFillPaint(vg,nvgRadialGradient(vg,x,y-r*.35,r*.1,r,Kit.Color({44,64,104},.96*a),Kit.Color({8,14,30},.96*a)));nvgFill(vg)
    Kit.Ring(vg,x,y,r-6*k,.8,C.gold,.35*a)
    nvgBeginPath(vg)
    for i=0,11 do
        local ang=i/12*math.pi*2
        local len=(i%3==0 and 5 or 2.5)*k
        local cs,sn=math.cos(ang),math.sin(ang)
        nvgMoveTo(vg,x+cs*(r-7*k),y+sn*(r-7*k));nvgLineTo(vg,x+cs*(r-7*k-len),y+sn*(r-7*k-len))
    end
    nvgStrokeColor(vg,Kit.Color(C.gold,.7*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    if touch then
        -- touch: the dial doubles as the cancel button
        local d=r*.32
        nvgBeginPath(vg);nvgMoveTo(vg,x-d,y-d);nvgLineTo(vg,x+d,y+d);nvgMoveTo(vg,x+d,y-d);nvgLineTo(vg,x-d,y+d)
        nvgStrokeColor(vg,Kit.Color(C.ivory,.92*a));nvgStrokeWidth(vg,2.2*k);nvgLineCap(vg,NVG_ROUND);nvgStroke(vg)
        nvgLineCap(vg,NVG_BUTT)
        Kit.Text(vg,'取消',x,y+r+12*k,11*k,C.ivory,NVG_ALIGN_CENTER,.9*a,'sans',2)
        return
    end
    -- needle: tapered gold hand + counterweight
    local cs,sn=math.cos(hand),math.sin(hand)
    local px,py=-sn,cs
    local tip,tail,w=r*.86,r*.34,3.2*k
    nvgBeginPath(vg)
    nvgMoveTo(vg,x+cs*tip,y+sn*tip)
    nvgLineTo(vg,x+px*w,y+py*w)
    nvgLineTo(vg,x-cs*tail,y-sn*tail)
    nvgLineTo(vg,x-px*w,y-py*w)
    nvgClosePath(vg)
    nvgFillPaint(vg,nvgLinearGradient(vg,x-cs*tail,y-sn*tail,x+cs*tip,y+sn*tip,Kit.Color(C.goldDeep,a),Kit.Color(C.goldHi,a)))
    nvgFill(vg)
    Kit.Gem(vg,x,y,4.2*k,accent,a)
end
local function Card(vg,l,item,equipped,a,k,touch)
    local x,y,w,h=l.cardX,l.cardY,CARD_W*k,CARD_H*k
    local accent=ACCENT[item.id] or C.gold
    Kit.Glass(vg,x,y,w,h,9*k,a,C.gold,.6)
    -- accent spine
    nvgBeginPath(vg);nvgRect(vg,x+1,y+9*k,2.5*k,h-18*k)
    nvgFillColor(vg,Kit.Color(accent,.9*a));nvgFill(vg)
    local px=x+18*k
    Kit.Text(vg,'ARMAMENT',px,y+16*k,9*k,C.gold,NVG_ALIGN_LEFT,.9*a,'latin',0,2*k)
    if equipped then
        Kit.Text(vg,'当前装备',x+w-16*k,y+16*k,10.5*k,C.goldHi,NVG_ALIGN_RIGHT,a,'sans')
        Kit.Diamond(vg,x+w-16*k-Kit.TextWidth(vg,'当前装备',10.5*k,'sans')-8*k,y+16*k,3*k,C.goldHi,a)
    end
    local nameSize=25*k
    Kit.Text(vg,item.name,px,y+41*k,nameSize,C.ivory,NVG_ALIGN_LEFT,a,'serif',1.5)
    local nw=Kit.TextWidth(vg,item.name,nameSize,'serif')
    Kit.Text(vg,item.tag,px+nw+12*k,y+44*k,11.5*k,C.muted,NVG_ALIGN_LEFT,a,'sans')
    Kit.Ornament(vg,x+w*.5,y+60*k,w*.5-14*k,.55*a,C.gold,0)
    local verbs=item.verbs or VERBS[item.id]
    if verbs then
        local vx,vy=px,y+80*k
        for _,v in ipairs(verbs) do
            if touch then
                Kit.Icon(vg,v[3],vx+9*k,vy,19*k,a)
                vx=vx+22*k
            else
                vx=vx+Kit.Keycap(vg,v[1],vx,vy,17*k,a)+6*k
            end
            Kit.Text(vg,v[2],vx,vy,12.5*k,C.ivory,NVG_ALIGN_LEFT,a,'sans')
            vx=vx+Kit.TextWidth(vg,v[2],12.5*k,'sans')+16*k
        end
    end
end
local HINT_PC='松开 Tab 确认 · 1/2/3 直选 · 滚轮 轮换 · 右键 取消'
local HINT_TOUCH='点选武器装备 · 点空白处取消'

--- Rendering entry for NanoVG recording; geometry is CSS pixels, no BeginFrame.
--- st (optional) carries animation: age, closing, closeT, hl[], hand, equipped, virtualX/Y, reason.
function M.Draw(vg,layout,selected,items,alpha,st)
    local l,k=layout,layout.size
    items=items or DEFAULT_ITEMS
    st=st or {}
    local a=alpha or 1
    local touch=l.touch
    local age=st.age or 1
    local open=Kit.EaseOut(age/.22)
    nvgSave(vg);nvgShapeAntiAlias(vg,1);nvgLineCap(vg,NVG_BUTT);nvgLineJoin(vg,NVG_MITER)
    local cx,cy,r0,r1=l.cx,l.cy,l.inner,l.outer
    -- focus vignette: the world recedes, the wheel stays bright
    nvgBeginPath(vg);nvgRect(vg,0,0,l.width,l.height)
    nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy,r1*.75,math.max(l.width,l.height)*.8,
        Kit.Color(C.ink,.12*a),Kit.Color(C.ink,.62*a)));nvgFill(vg)
    Kit.Glow(vg,cx,cy,r1*1.35,C.ink,.45*a)
    -- glass band, swept open from the first sector
    local sweep=START+SPAN*open
    Sector(vg,cx,cy,r0,r1,START,sweep)
    nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy,r0,r1,Kit.Color({30,44,78},.66*a),Kit.Color({8,14,30},.82*a)));nvgFill(vg)
    local accentSel=ACCENT[(items[selected or 0] or {}).id] or C.gold
    for i,slot in ipairs(l.slots) do
        local hl=st.hl and st.hl[i] or (selected==i and 1 or 0)
        if hl>.01 then
            local accent=ACCENT[items[i].id] or C.gold
            Sector(vg,cx,cy,r0,r1,slot.from,math.min(slot.to,sweep))
            nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy,r0,r1,Kit.Color(accent,.04*hl*a),Kit.Color(accent,.34*hl*a)))
            nvgFill(vg)
        end
    end
    ArcLine(vg,cx,cy,r0,START,sweep,C.gold,.55*a,1.2)
    ArcLine(vg,cx,cy,r1,START,sweep,C.gold,.7*a,1.4)
    ArcLine(vg,cx,cy,r1+7*k,START-.03,START+(SPAN+.06)*open,C.gold,.28*a,.8)
    -- bezel ticks, like the dial of a clock
    nvgBeginPath(vg)
    for i=0,28 do
        local ang=START+SPAN*i/28
        if ang<=sweep then
            local len=(i%7==0 and 7 or 3)*k
            local c,sn=math.cos(ang),math.sin(ang)
            nvgMoveTo(vg,cx+c*(r1+7*k),cy+sn*(r1+7*k));nvgLineTo(vg,cx+c*(r1+7*k+len),cy+sn*(r1+7*k+len))
        end
    end
    nvgStrokeColor(vg,Kit.Color(C.gold,.45*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    -- end caps and separators
    Radial(vg,cx,cy,START,r0,r1,C.gold,.7*a,1.2)
    if open>=1 then Radial(vg,cx,cy,START+SPAN,r0,r1,C.gold,.7*a,1.2) end
    for i=2,#l.slots do
        local f=l.slots[i].from
        if f<=sweep then
            Radial(vg,cx,cy,f,r0+12*k,r1-12*k,C.gold,.32*a,1)
            Kit.Diamond(vg,cx+math.cos(f)*r1,cy+math.sin(f)*r1,3.2*k,C.gold,.9*a)
            Kit.Diamond(vg,cx+math.cos(f)*r0,cy+math.sin(f)*r0,2.4*k,C.gold,.7*a)
        end
    end
    for _,ang in ipairs({START,START+SPAN}) do
        if ang<=sweep+1e-4 then Kit.Gem(vg,cx+math.cos(ang)*r1,cy+math.sin(ang)*r1,3.6*k,C.goldHi,a) end
    end
    -- selected sector: bright gilded arcs on both rims + outward pointer
    for i,slot in ipairs(l.slots) do
        local hl=st.hl and st.hl[i] or (selected==i and 1 or 0)
        if hl>.01 and slot.from<sweep then
            local to=math.min(slot.to,sweep)
            ArcLine(vg,cx,cy,r1-1.5*k,slot.from+.025,to-.025,C.goldHi,hl*a,3*k)
            ArcLine(vg,cx,cy,r0+1.5*k,slot.from+.04,to-.04,C.goldHi,.8*hl*a,2*k)
            local c,sn=math.cos(slot.angle),math.sin(slot.angle)
            local tx,ty=cx+c*(r1+5*k),cy+sn*(r1+5*k)
            local px,py=-sn,c
            nvgBeginPath(vg)
            nvgMoveTo(vg,tx+c*9*k,ty+sn*9*k);nvgLineTo(vg,tx+px*5*k,ty+py*5*k);nvgLineTo(vg,tx-px*5*k,ty-py*5*k)
            nvgClosePath(vg);nvgFillColor(vg,Kit.Color(C.goldHi,hl*a));nvgFill(vg)
        end
    end
    -- medallions + names
    for i,slot in ipairs(l.slots) do
        local item=items[i]
        local hl=st.hl and st.hl[i] or (selected==i and 1 or 0)
        local accent=ACCENT[item.id] or C.gold
        local t=Clamp((age-.05*(i-1))/.24,0,1)
        local pop=Kit.EaseBack(t)
        local sa=a*Clamp(t*2.2,0,1)
        if sa>0 then
            local flash=(st.closing and st.reason=='selected' and selected==i) and Clamp(1-(st.closeT or 0)/CLOSE_TIME,0,1) or 0
            local r=SLOT_R*k*(1+.12*hl+.1*flash)*(.55+.45*pop)
            local mid=(r0+r1)*.5-(1-pop)*26*k
            local x,y=cx+math.cos(slot.angle)*mid,cy+math.sin(slot.angle)*mid
            Slot(vg,x,y,r,ICON[item.id] or item.id,accent,math.min(1,hl+flash),sa,k)
            if not touch and NUMBER_KEYS[i] then
                Kit.Keycap(vg,tostring(i),x-r-3*k,y+r*.66,17*k,sa,hl>.5 and C.goldHi or nil)
            end
            -- name outside the bezel, aligned away from the hub
            local c,sn=math.cos(slot.angle),math.sin(slot.angle)
            local nr=r1+20*k
            local nx,ny=cx+c*nr,cy+sn*nr
            local align=NVG_ALIGN_CENTER
            if c>.38 then align=NVG_ALIGN_LEFT elseif c<-.38 then align=NVG_ALIGN_RIGHT else ny=ny-8*k end
            local size=(19+2*hl)*k
            Kit.Text(vg,item.name,nx,ny,size,Mix(C.ivory,C.goldHi,hl),align,sa*(.82+.18*hl),'serif',2.5)
            if st.equipped==i then
                Kit.Text(vg,'装备中',nx,ny+size*.5+9*k,10.5*k,C.gold,align,sa*.95,'sans',2)
            end
        end
    end
    Hub(vg,l,st.hand or (l.slots[selected or 1] or l.slots[1]).angle,accentSel,a*open,k,touch)
    -- PC virtual cursor: a small spark that follows the mouse push
    if not touch and not st.closing and st.virtualX then
        local vx,vy=st.virtualX,st.virtualY
        local rr=math.sqrt(vx*vx+vy*vy)
        if rr>M.DEADZONE*k then
            Kit.Glow(vg,cx+vx,cy+vy,12*k,C.goldHi,.55*a)
            Kit.Diamond(vg,cx+vx,cy+vy,4*k,C.goldHi,a)
        end
    end
    -- info card + hint
    local item=items[selected or 0]
    if item then Card(vg,l,item,st.equipped==selected,a*open,k,touch) end
    local hint=touch and HINT_TOUCH or HINT_PC
    local hs,hh=12*k,17*k
    local hx,hy=l.cardX+2*k,l.cardY+CARD_H*k+22*k
    local hw=Kit.RichWidth(vg,hint,hs,hh)
    Kit.Scrim(vg,hx-12*k,hy-15*k,hw+70*k,30*k,.55*a*open)
    Kit.RichText(vg,hint,hx,hy,hs,hh,C.ivory,a*open)
    nvgRestore(vg)
end
local function Alpha(s)
    if s.closing then return math.max(0,1-s.closeTime/CLOSE_TIME) end
    return math.min(1,s.age/.12)
end
-- Eases the per-slot highlight and the dial needle toward the current selection.
local function Animate(s,step)
    s.hl=s.hl or {}
    local rate=math.min(1,step*18)
    for i=1,#s.items do
        local target=s.selected==i and 1 or 0
        local v=s.hl[i] or target
        s.hl[i]=v+(target-v)*rate
    end
    local l=s.layout
    local target
    local vr=math.sqrt(s.virtualX*s.virtualX+s.virtualY*s.virtualY)
    if not s.touch and vr>M.DEADZONE*l.size then target=math.atan(s.virtualY,s.virtualX)
    else target=(l.slots[s.selected or 0] or l.slots[1]).angle end
    if not s.hand then s.hand=target end
    local d=(target-s.hand+math.pi)%(2*math.pi)-math.pi
    s.hand=s.hand+d*math.min(1,step*16)
end
local Layer=UI.Panel:Extend('WeaponWheelLayer')
function Layer:Render(vg)
    local s=session
    if not s or s.layer~=self then return end
    nvgSave(vg);nvgScale(vg,s.factor,s.factor)
    s.draw=s.draw or {}
    local st=s.draw
    st.age,st.closing,st.closeT,st.hl,st.hand=s.age,s.closing,s.closeTime,s.hl,s.hand
    st.equipped,st.virtualX,st.virtualY,st.reason=s.equipped,s.virtualX,s.virtualY,s.reason
    M.Draw(vg,s.layout,s.selected,s.items,Alpha(s),st)
    nvgRestore(vg)
end
local function Pick(s,event,strict)
    return M.HitTest(s.layout,event.x/s.factor,event.y/s.factor,strict)
end
local function Down(event)
    Consume(event)
    local s=session
    if not s or s.closing then return end
    if event:IsMouse() and event:IsSecondaryButton() then M.Cancel();return end
    if not s.touch then return end -- desktop selection is relative direction + Tab release
    if not event:IsPrimaryAction() then return end
    if s.pointer~=nil and s.pointer~=event.pointerId then return end
    s.pointer=event.pointerId
    s.down=Pick(s,event,true) or false
    if s.down then s.selected=s.down end
end
local function Move(event)
    Consume(event)
    local s=session
    if not s or s.closing then return end
    if s.touch then
        if s.pointer==event.pointerId then s.selected=Pick(s,event,true) end
    end -- absolute UI pointer coordinates must not override desktop gestures
end
local function Up(event)
    Consume(event)
    if not event:IsPrimaryAction() then return end
    local s=session
    if not s or s.closing or not s.touch or s.pointer~=event.pointerId then return end
    local choice=Pick(s,event,true)
    local down=s.down
    s.pointer,s.down=nil,nil
    if choice and choice==down then s.selected=choice;M.Confirm()
    elseif not choice and not down then M.Cancel() end
end
local function Retire(s)
    if session~=s then return end
    local layer=s.layer
    UI.PopOverlay(layer);s.root:RemoveChild(layer)
    -- UI dispatch may still own this pointer target until the physical release.
    layer.absoluteLayout={x=0,y=0,w=0,h=0}
    layer.props.onPointerDown=Consume;layer.props.onPointerUp=Consume
    layer.props.onPointerMove=Consume;layer.props.onPointerCancel=Consume
    layer:Destroy()
    if s.touch and input.mouseMode==MM_ABSOLUTE then input.mouseMode=s.mouseMode end
    session=nil
    TouchInput.Clear()
    if s.onClose then s.onClose(s.reason or 'closed') end
end
function M.Open(opts)
    if session or releaseGuard then return false end
    opts=opts or {}
    local root=UI.GetRoot()
    if not root or UI.GetTopOverlay() then return false end
    local items={}
    for _,item in ipairs(opts.items or DEFAULT_ITEMS) do
        if type(item.id)=='string' then items[#items+1]={id=item.id,name=item.name or item.id,tag=item.tag or item.id,verbs=item.verbs} end
    end
    if #items==0 then return false end
    local s={root=root,items=items,anchorX=opts.anchorX or .52,anchorY=opts.anchorY or .5,
        touch=opts.touch==true,selected=1,age=0,closeTime=0,virtualX=0,virtualY=0,
        onSelect=opts.onSelect,onClose=opts.onClose,mouseMode=input.mouseMode}
    for i,item in ipairs(items) do if item.id==opts.weapon then s.selected=i end end
    s.initialSelected,s.equipped=s.selected,s.selected
    s.wasLocked=input.mouseMode==MM_RELATIVE
    if GetPlatform()=='Web' then s.wasLocked=input:IsMouseLocked() end
    session=s
    Metrics(s)
    -- Start on the current item, not the invisible origin where tiny movement
    -- produces huge angular changes. Discard the camera delta on the opening frame.
    local slot=s.layout.slots[s.selected]
    s.virtualX,s.virtualY=slot.x-s.layout.cx,slot.y-s.layout.cy
    s.mouseFrame=GetTime():GetFrameNumber()
    s.layer=Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='auto',
        onPointerDown=Down,onPointerMove=Move,onPointerUp=Up,
        onPointerCancel=function(event)
            Consume(event)
            if session==s and not s.closing and s.pointer==event.pointerId then M.Cancel() end
        end,
        onClick=function(_,event) Consume(event) end}
    s.layer.focusable=false
    Animate(s,0)
    root:AddChild(s.layer);UI.PushOverlay(s.layer)
    if s.touch then input.mouseMode=MM_ABSOLUTE end
    TouchInput.Clear()
    return true
end
function M.Close(reason)
    local s=session
    if not s then return false end
    if not s.closing then
        s.closing,s.closeTime,s.reason=true,0,reason or 'closed'
        s.pointer,s.down=nil,nil
        releaseGuard,guardFrames=true,0
        TouchInput.Clear()
    end
    return true
end
function M.ForceClose(reason)
    local s=session
    if s then s.reason=reason or 'forced';Retire(s) end
    releaseGuard,guardFrames=false,0
end
-- GetMouseMove is this frame's relative IntVector2 (physical pixels), not an
-- absolute cursor and not a consuming read. Confirm can run before Update.
local function RelativeSelection(s)
    if s.touch or s.closing then return end
    local frame=GetTime():GetFrameNumber()
    if s.mouseFrame==frame then return end
    s.mouseFrame=frame
    local delta=input:GetMouseMove()
    local dpr=math.max(1,graphics:GetDPR())
    local gain=M.GAIN*s.layout.size
    local x,y=s.virtualX+delta.x/dpr*gain,s.virtualY+delta.y/dpr*gain
    local radius=math.sqrt(x*x+y*y)
    local limit=s.layout.outer
    if radius>limit then x,y=x*limit/radius,y*limit/radius;radius=limit end
    s.virtualX,s.virtualY=x,y
    -- Mouse wheel steps through the items like Genshin's wheel (no aiming needed).
    local steps=input.mouseMoveWheel or 0
    if steps~=0 then
        local count=#s.items
        s.selected=((((s.selected or s.initialSelected)-1)+(steps>0 and -1 or 1))%count)+1
        local slot=s.layout.slots[s.selected]
        s.virtualX,s.virtualY=slot.x-s.layout.cx,slot.y-s.layout.cy
        return
    end
    if radius<M.DEADZONE*s.layout.size then s.selected=s.initialSelected;return end
    -- Direction only: once past the dead zone the NEAREST sector by angle wins, so a loose push
    -- in any direction picks something sensible and the player never lands on "nothing".
    -- Cancel stays explicit (Esc / right click). 5 degrees of hysteresis each side of a shared edge stop flicker.
    local angle=math.atan(y,x)
    local function Away(slot)
        local d=math.abs(angle-slot.angle)
        return math.min(d,2*math.pi-d)
    end
    local best,bestAway=nil,math.huge
    for i,slot in ipairs(s.layout.slots) do
        local d=Away(slot)
        if d<bestAway then best,bestAway=i,d end
    end
    local previous=s.layout.slots[s.selected or 0]
    if previous and Away(previous)<=bestAway+math.rad(10) then return end
    s.selected=best
end
local function PointerLost(s)
    if s.touch or not s.wasLocked then return false end
    local locked=input.mouseMode==MM_RELATIVE
    if GetPlatform()=='Web' then locked=input:IsMouseLocked() end
    if locked then return false end
    if not s.lockLossLogged then
        print('WeaponWheel: pointer lock lost during Tab selection; cancel, no automatic relock')
        s.lockLossLogged=true
    end
    M.Close('pointer-unlocked')
    return true
end
function M.Confirm()
    local s=session
    if not s or s.closing then return false end
    if PointerLost(s) then return false end
    if input:GetKeyPress(KEY_ESCAPE) or input:GetMouseButtonPress(MOUSEB_RIGHT) then M.Cancel();return false end
    RelativeSelection(s)
    local item=s.items[s.selected or 0]
    if not item then M.Cancel();return false end
    if s.onSelect and s.onSelect(item.id)==false then return false end
    -- Selection may itself trigger a scene change / ForceClose.
    if session==s then M.Close('selected') end
    return true
end
function M.Cancel() return M.Close('cancelled') end
function M.IsOpen() return session~=nil end -- Includes visible fade, excludes guard.
function M.IsBlocked() return session~=nil or releaseGuard end
function M.SetAnchor(x,y)
    if session then session.anchorX,session.anchorY=x or session.anchorX,y or session.anchorY end
end
function M.Update(dt,anchor)
    local s=session
    if not s then
        if releaseGuard then
            guardFrames=guardFrames+1
            if guardFrames>=2 and Released() then releaseGuard=false end
        end
        return
    end
    if UI.GetRoot()~=s.root then M.ForceClose('root-changed');return end
    PointerLost(s) -- observe browser Escape loss even during the closing fade
    if input.focus==false then M.Close('focus-lost') end
    local step=math.max(0,math.min(.1,dt or 0))
    if s.closing then
        s.closeTime=s.closeTime+step
        Animate(s,step)
        if s.closeTime>=CLOSE_TIME then Retire(s) end
        return
    end
    if UI.GetTopOverlay()~=s.layer then M.ForceClose('covered');return end
    s.age=s.age+step
    if anchor then M.SetAnchor(anchor.anchorX,anchor.anchorY) end
    Metrics(s)
    if input:GetKeyPress(KEY_ESCAPE) or input:GetMouseButtonPress(MOUSEB_RIGHT) then M.Cancel();return end
    RelativeSelection(s)
    -- 1/2/3 pick and confirm directly (number keys are idle while the wheel owns input).
    if not s.touch then
        for i,key in ipairs(NUMBER_KEYS) do
            if s.items[i] and input:GetKeyPress(key) then s.selected=i;M.Confirm();return end
        end
    end
    Animate(s,step)
end
-- Read-only snapshots; callers must not mutate the returned layout.
function M.DebugLayout() return session and session.layout or nil end
-- Test-only: pin the highlighted slot (screenshots / acceptance).
function M.DebugSelect(i)
    local s=session
    if not s or not s.layout.slots[i] then return end
    s.selected,s.initialSelected=i,i
    local slot=s.layout.slots[i]
    s.virtualX,s.virtualY=slot.x-s.layout.cx,slot.y-s.layout.cy
end
function M.DebugState()
    local s=session
    return {open=s~=nil,closing=s and s.closing==true or false,blocked=M.IsBlocked(),
        selected=s and s.items[s.selected or 0] and s.items[s.selected].id or nil,
        touch=s and s.touch or false,reason=s and s.reason or nil,
        virtualX=s and s.virtualX or 0,virtualY=s and s.virtualY or 0}
end
return M
