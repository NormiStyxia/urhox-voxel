-- 关卡内 HUD 的矢量绘制件：深海军蓝玻璃 + 鎏金细线 + 菱形宝石的「时之遗迹」视觉语言。
-- 坐标与 ui.PixelDraw 相同（Draw.Begin / Draw.Metrics / Draw.PixelToHUD），触控命中无需换算；
-- 形状开抗锯齿，文字用矢量字体（HudSans / HudSerif / HudCinzel，缺字回退 MiSans），
-- 图标是 assets/ui/hud/*.png 的 128px 线性过滤图。所有 paint / 颜色 / 字宽按值缓存，稳定帧不分配。
local Draw=require('ui.PixelDraw')
local Glass=require('ui.Glass')
local K={}
K.C={
    navy={12,20,38}, navyHi={30,46,78}, ink={8,12,24},
    gold={232,192,112}, goldHi={255,230,168}, goldDeep={168,124,58},
    ivory={246,240,226}, muted={178,192,212}, dim={128,142,164},
    hp={96,222,146}, hpDeep={34,150,98}, hpLow={240,86,72}, hpLowDeep={168,40,40}, trail={255,214,170},
    boss={236,78,64}, bossDeep={150,28,30}, poise={120,190,255}, poiseDeep={52,104,200},
    stamina={255,214,96}, staminaOut={236,86,70},
    shatter={255,124,104}, freeze={136,208,255}, rewind={255,208,112}, skill={190,170,255},
    shadow={0,0,0}, white={255,255,255},
}
local C=K.C
local colorCache={}
local function Color(c,a)
    local al=math.max(0,math.min(255,math.floor((a or 1)*(c[4] or 255)+.5)))
    local r,g,b=math.floor(c[1]),math.floor(c[2]),math.floor(c[3])
    local key=((r*256+g)*256+b)*256+al
    local v=colorCache[key]
    if not v then v=nvgRGBA(r,g,b,al);colorCache[key]=v end
    return v
end
K.Color=Color

-- ---------------------------------------------------------------- 帧与比例
function K.Begin(vg)
    Draw.Begin(vg,true)
    nvgShapeAntiAlias(vg,1)
    nvgLineCap(vg,NVG_BUTT);nvgLineJoin(vg,NVG_MITER)
end
function K.Finish(vg) Draw.Finish(vg) end
--- PC 以 1280×720 为 1，按短边等比；触屏以 844×390 为 1。
function K.Scale(w,h,touch)
    if touch then return math.max(.9,math.min(1.25,math.min(w/844,h/390))) end
    return math.max(.75,math.min(1.4,math.min(w/1280,h/720)))
end

-- ---------------------------------------------------------------- 字体
local FONT_FILES={
    sans='Fonts/HudSans-Medium.ttf', serif='Fonts/HudSerif-Bold.ttf', latin='Fonts/HudCinzel-Bold.ttf',
}
local contexts=setmetatable({},{__mode='k'})
local function Ctx(vg)
    local c=contexts[vg]
    if not c then c={fonts={},retry={},images={},imageRetry={},widths={}};contexts[vg]=c end
    return c
end
local function Face(vg,family)
    local c=Ctx(vg)
    local id=c.fonts[family]
    if id and id>=0 then return id end
    local now=time:GetElapsedTime()
    if now<(c.retry[family] or 0) then return c.fonts.fallback or -1 end
    c.retry[family]=now+.5
    if not c.fonts.fallback or c.fonts.fallback<0 then c.fonts.fallback=nvgCreateFont(vg,'hud-fallback','Fonts/MiSans-Regular.ttf') or -1 end
    id=nvgCreateFont(vg,'hud-'..family,FONT_FILES[family] or FONT_FILES.sans) or -1
    if id>=0 then
        if c.fonts.fallback>=0 and nvgAddFallbackFontId then nvgAddFallbackFontId(vg,id,c.fonts.fallback) end
        -- Cinzel 只有拉丁字形：中文回退到衬线体再到 MiSans。
        if family=='latin' and nvgAddFallbackFontId then
            local serif=Face(vg,'serif')
            if serif>=0 then nvgAddFallbackFontId(vg,id,serif) end
        end
        c.fonts[family]=id
        return id
    end
    return c.fonts.fallback
end
local function SetFont(vg,size,family,spacing,blur)
    local id=Face(vg,family or 'sans')
    if id<0 then return false end
    nvgFontFaceId(vg,id);nvgFontSize(vg,size);nvgTextLetterSpacing(vg,spacing or 0);nvgFontBlur(vg,blur or 0)
    return true
end
--- 字宽按 (文本, 字号, 字体, 字距) 缓存；同一 HUD 每帧反复测量同几段文字。
function K.TextWidth(vg,text,size,family,spacing)
    if not text or text=='' then return 0 end
    local c=Ctx(vg)
    local key=text..'\0'..size..(family or 'sans')..(spacing or 0)
    local w=c.widths[key]
    if w then return w end
    if not SetFont(vg,size,family,spacing) then return #text*size*.5 end
    nvgTextAlign(vg,NVG_ALIGN_LEFT+NVG_ALIGN_MIDDLE)
    w=nvgTextBounds(vg,0,0,text) or 0
    if c.fonts[family or 'sans'] then
        c.widthCount=(c.widthCount or 0)+1
        if c.widthCount>4000 then c.widths,c.widthCount={},0 end
        c.widths[key]=w
    end
    return w
end
--- 文本：竖直居中。shadow>0 时先画一层柔和暗影（亮场景里的可读性）。
function K.Text(vg,text,x,y,size,color,align,alpha,family,shadow,spacing)
    if not text or text=='' then return end
    local a=alpha or 1
    align=(align or NVG_ALIGN_LEFT)+NVG_ALIGN_MIDDLE
    if (shadow or 0)>0 then
        if SetFont(vg,size,family,spacing,shadow) then
            nvgTextAlign(vg,align)
            nvgFillColor(vg,Color(C.ink,.85*a))
            nvgText(vg,x,y+size*.08,text)
        end
    end
    if not SetFont(vg,size,family,spacing,0) then return end
    nvgTextAlign(vg,align)
    nvgFillColor(vg,Color(color or C.ivory,a))
    nvgText(vg,x,y,text)
end
--- 描边数字/标题：8 向细描边 + 正文，适合伤害数字。
function K.OutlineText(vg,text,x,y,size,color,outline,alpha,family,width)
    if not text or text=='' then return end
    local a=alpha or 1
    if not SetFont(vg,size,family or 'latin',0,0) then return end
    nvgTextAlign(vg,NVG_ALIGN_CENTER+NVG_ALIGN_MIDDLE)
    local d=width or math.max(1,size*.07)
    nvgFillColor(vg,Color(outline or C.ink,.9*a))
    nvgText(vg,x-d,y,text);nvgText(vg,x+d,y,text);nvgText(vg,x,y-d,text);nvgText(vg,x,y+d,text)
    nvgText(vg,x-d*.7,y-d*.7,text);nvgText(vg,x+d*.7,y-d*.7,text);nvgText(vg,x-d*.7,y+d*.7,text);nvgText(vg,x+d*.7,y+d*.7,text)
    nvgFillColor(vg,Color(color or C.ivory,a))
    nvgText(vg,x,y,text)
end

-- ---------------------------------------------------------------- 图片
local function Image(vg,path)
    local c=Ctx(vg)
    local e=c.images[path]
    if e then return e end
    local now=time:GetElapsedTime()
    if now<(c.imageRetry[path] or 0) then return nil end
    c.imageRetry[path]=now+.5
    local h=nvgCreateImage(vg,path,NVG_IMAGE_GENERATE_MIPMAPS) or 0
    if h<=0 then return nil end
    local w,ih=nvgImageSize(vg,h)
    if not w or w<=0 then nvgDeleteImage(vg,h);return nil end
    e={h=h,w=w,ih=ih}
    c.images[path]=e
    return e
end
--- HUD 图标（assets/ui/hud/<name>.png），以 (cx,cy) 为中心、边长 size。
function K.Icon(vg,name,cx,cy,size,alpha,tint)
    local e=Image(vg,'ui/hud/'..name..'.png')
    if not e then return false end
    local x,y=cx-size*.5,cy-size*.5
    nvgBeginPath(vg);nvgRect(vg,x,y,size,size)
    if tint then nvgFillPaint(vg,nvgImagePatternTinted(vg,x,y,size,size,0,e.h,Color(tint,alpha)))
    else nvgFillPaint(vg,nvgImagePattern(vg,x,y,size,size,0,e.h,alpha or 1)) end
    nvgFill(vg)
    return true
end
--- 圆形裁切的头像。
function K.Portrait(vg,path,cx,cy,r,alpha)
    local e=Image(vg,path)
    if not e then return false end
    nvgBeginPath(vg);nvgCircle(vg,cx,cy,r)
    nvgFillPaint(vg,nvgImagePattern(vg,cx-r,cy-r,r*2,r*2,0,e.h,alpha or 1));nvgFill(vg)
    return true
end

-- ---------------------------------------------------------------- 形状
function K.Rect(vg,x,y,w,h,color,alpha)
    nvgBeginPath(vg);nvgRect(vg,x,y,w,h);nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
function K.Round(vg,x,y,w,h,r,color,alpha)
    nvgBeginPath(vg);nvgRoundedRect(vg,x,y,w,h,r);nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
--- 柔和高斯投影（不画本体）。
function K.Shadow(vg,x,y,w,h,r,feather,alpha)
    local f=feather or 10
    nvgBeginPath(vg);nvgRect(vg,x-f*2,y-f*2,w+f*4,h+f*4)
    nvgFillPaint(vg,nvgBoxGradient(vg,x,y+f*.25,w,h,r,f,Color(C.ink,alpha or .45),Color(C.ink,0)))
    nvgFill(vg)
end
--- 横向渐变底（任务栏等左对齐信息的压暗底，向右淡出）。
function K.Scrim(vg,x,y,w,h,alpha,color)
    local paint=Glass.HPaint(vg,x,y,w,color or C.ink,{(color or C.ink)[1],(color or C.ink)[2],(color or C.ink)[3],0},alpha or .5)
    nvgBeginPath(vg);nvgRect(vg,x,y,w,h)
    if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,Color(color or C.ink,(alpha or .5)*.5)) end
    nvgFill(vg)
end
--- 中心向两侧淡出的横带（横幅底）。
function K.Band(vg,cx,y,half,h,alpha)
    K.Scrim(vg,cx,y,half,h,alpha)
    local paint=Glass.HPaint(vg,cx-half,y,half,{8,12,24,0},C.ink,alpha or .5)
    nvgBeginPath(vg);nvgRect(vg,cx-half,y,half,h)
    if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,Color(C.ink,(alpha or .5)*.5)) end
    nvgFill(vg)
end
local function ChamferPath(vg,x,y,w,h,cut)
    nvgBeginPath(vg)
    nvgMoveTo(vg,x+cut,y);nvgLineTo(vg,x+w-cut,y);nvgLineTo(vg,x+w,y+cut);nvgLineTo(vg,x+w,y+h-cut)
    nvgLineTo(vg,x+w-cut,y+h);nvgLineTo(vg,x+cut,y+h);nvgLineTo(vg,x,y+h-cut);nvgLineTo(vg,x,y+cut)
    nvgClosePath(vg)
end
K.ChamferPath=ChamferPath
--- 玻璃面板：投影 + 竖向渐变海军蓝 + 顶部微高光 + 鎏金发丝边。cut>0 为切角，否则圆角 r。
function K.Glass(vg,x,y,w,h,cut,alpha,border,borderAlpha)
    local a=alpha or 1
    K.Shadow(vg,x,y,w,h,math.max(2,cut or 4),8,.35*a)
    local paint=Glass.Paint(vg,x,y,h,{26,38,66},{10,16,32},.78*a)
    ChamferPath(vg,x,y,w,h,cut or 4)
    if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,Color(C.navy,.75*a)) end
    nvgFill(vg)
    -- 顶部内高光
    nvgBeginPath(vg);nvgMoveTo(vg,x+(cut or 4)+1,y+1.5);nvgLineTo(vg,x+w-(cut or 4)-1,y+1.5)
    nvgStrokeColor(vg,Color(C.white,.10*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    ChamferPath(vg,x+.5,y+.5,w-1,h-1,math.max(0,(cut or 4)-.3))
    nvgStrokeColor(vg,Color(border or C.gold,(borderAlpha or .55)*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
end
function K.Diamond(vg,cx,cy,r,color,alpha)
    nvgBeginPath(vg);nvgMoveTo(vg,cx,cy-r);nvgLineTo(vg,cx+r,cy);nvgLineTo(vg,cx,cy+r);nvgLineTo(vg,cx-r,cy);nvgClosePath(vg)
    nvgFillColor(vg,Color(color or C.gold,alpha));nvgFill(vg)
end
--- 宝石：金托 + 彩色晶面 + 左上高光。
function K.Gem(vg,cx,cy,r,color,alpha)
    local a=alpha or 1
    K.Diamond(vg,cx,cy,r+1.2,C.goldDeep,a)
    K.Diamond(vg,cx,cy,r,color or C.freeze,a)
    nvgBeginPath(vg);nvgMoveTo(vg,cx,cy-r);nvgLineTo(vg,cx+r*.5,cy-r*.5);nvgLineTo(vg,cx,cy);nvgLineTo(vg,cx-r*.5,cy-r*.5);nvgClosePath(vg)
    nvgFillColor(vg,Color(C.white,.55*a));nvgFill(vg)
end
--- 鎏金饰线：中点向两侧的细线 + 末端菱形，用于标题上下。
function K.Ornament(vg,cx,cy,half,alpha,color,gap)
    local a=alpha or 1
    local g=gap or 0
    local col=color or C.gold
    for side=-1,1,2 do
        local x0,x1=cx+side*g,cx+side*half
        local paint=Glass.HPaint(vg,math.min(x0,x1),cy,math.abs(x1-x0),
            side<0 and {col[1],col[2],col[3],0} or col, side<0 and col or {col[1],col[2],col[3],0},.9*a)
        nvgBeginPath(vg);nvgRect(vg,math.min(x0,x1),cy-.5,math.abs(x1-x0),1)
        if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,Color(col,.6*a)) end
        nvgFill(vg)
        if g>0 then K.Diamond(vg,x0+side*4,cy,2.5,col,a) end
    end
end
function K.Ring(vg,cx,cy,r,width,color,alpha)
    nvgBeginPath(vg);nvgCircle(vg,cx,cy,r)
    nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
function K.Circle(vg,cx,cy,r,color,alpha)
    nvgBeginPath(vg);nvgCircle(vg,cx,cy,r);nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
--- 顺时针进度弧，12 点起。
function K.Arc(vg,cx,cy,r,width,frac,color,alpha,start)
    frac=math.max(0,math.min(1,frac or 0))
    if frac<=0 then return end
    local a0=(start or -math.pi*.5)
    nvgBeginPath(vg)
    nvgArc(vg,cx,cy,r,a0,a0+frac*math.pi*2,NVG_CW)
    nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 2);nvgLineCap(vg,NVG_ROUND);nvgStroke(vg)
    nvgLineCap(vg,NVG_BUTT)
end
--- 冷却扇形遮罩：剩余比例 frac，从 12 点顺时针退去。
function K.Pie(vg,cx,cy,r,frac,color,alpha)
    frac=math.max(0,math.min(1,frac or 0))
    if frac<=0 then return end
    local a0=-math.pi*.5+(1-frac)*math.pi*2
    nvgBeginPath(vg);nvgMoveTo(vg,cx,cy)
    nvgArc(vg,cx,cy,r,a0,math.pi*1.5,NVG_CW);nvgClosePath(vg)
    nvgFillColor(vg,Color(color or C.ink,alpha or .6));nvgFill(vg)
end
--- 柔光晕。
function K.Glow(vg,cx,cy,r,color,alpha)
    nvgBeginPath(vg);nvgCircle(vg,cx,cy,r)
    nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy,r*.15,r,Color(color,alpha),Color(color,0)));nvgFill(vg)
end
local function OctPath(vg,cx,cy,r)
    local c=r*.4142
    nvgBeginPath(vg)
    nvgMoveTo(vg,cx-c,cy-r);nvgLineTo(vg,cx+c,cy-r);nvgLineTo(vg,cx+r,cy-c);nvgLineTo(vg,cx+r,cy+c)
    nvgLineTo(vg,cx+c,cy+r);nvgLineTo(vg,cx-c,cy+r);nvgLineTo(vg,cx-r,cy+c);nvgLineTo(vg,cx-r,cy-c);nvgClosePath(vg)
end
K.OctPath=OctPath
--- 平行四边形进度条：槽 + 拖尾 + 渐变填充 + 顶部高光。
function K.SlantBar(vg,x,y,w,h,frac,trail,top,bottom,alpha,slant)
    local a=alpha or 1
    local s=slant or h*.6
    local function Path(x0,x1)
        nvgBeginPath(vg)
        nvgMoveTo(vg,x0+s,y);nvgLineTo(vg,x1+s,y);nvgLineTo(vg,x1,y+h);nvgLineTo(vg,x0,y+h);nvgClosePath(vg)
    end
    -- 槽
    Path(x-1.5,x+w+1.5);nvgFillColor(vg,Color(C.ink,.62*a));nvgFill(vg)
    nvgStrokeColor(vg,Color(C.white,.12*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    if trail and trail>frac then
        Path(x+w*frac,x+w*math.min(1,trail));nvgFillColor(vg,Color(C.trail,.85*a));nvgFill(vg)
    end
    frac=math.max(0,math.min(1,frac))
    if frac>0 then
        local paint=Glass.Paint(vg,x,y,h,top,bottom,a)
        Path(x,x+w*frac)
        if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,Color(top,a)) end
        nvgFill(vg)
        nvgBeginPath(vg);nvgMoveTo(vg,x+s*.85,y+1);nvgLineTo(vg,x+w*frac+s*.85,y+1)
        nvgStrokeColor(vg,Color(C.white,.45*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    end
end

-- ---------------------------------------------------------------- 键帽与富文本提示
--- 键帽：圆角胶囊 + 底部厚边，返回宽度。
function K.Keycap(vg,label,x,cy,h,alpha,accent,measureOnly)
    local size=math.floor(h*.62+.5)
    local family=label:match('^[%w]+$') and 'latin' or 'sans'
    if family=='latin' and #label>1 then size=math.floor(h*.5+.5) end
    local tw=K.TextWidth(vg,label,size,family)
    local w=math.max(h,tw+h*.62)
    if measureOnly then return w end
    local a=alpha or 1
    local y=cy-h*.5
    K.Round(vg,x,y+1.5,w,h,h*.28,C.ink,.6*a)
    local paint=Glass.Paint(vg,x,y,h,{248,242,226},{208,196,170},a)
    nvgBeginPath(vg);nvgRoundedRect(vg,x,y,w,h,h*.28)
    if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,Color(C.ivory,a)) end
    nvgFill(vg)
    if accent then
        nvgBeginPath(vg);nvgRoundedRect(vg,x+.5,y+.5,w-1,h-1,h*.28)
        nvgStrokeColor(vg,Color(accent,a));nvgStrokeWidth(vg,1.2);nvgStroke(vg)
    end
    K.Text(vg,label,x+w*.5,cy+(family=='latin' and h*.04 or 0),size,{34,30,40},NVG_ALIGN_CENTER,a,family)
    return w
end
local KEY_WORDS={Esc=true,Shift=true,Tab=true,Space=true,Ctrl=true,Alt=true,Enter=true,WASD=true,
    ['左键']=true,['右键']=true,['中键']=true,['←']=true,['→']=true,['↑']=true,['↓']=true}
local function IsKey(token)
    if KEY_WORDS[token] then return true end
    if token:match('^F%d%d?$') then return true end
    if token:match('^[A-Z]$') or token:match('^%d$') then return true end
    if token:match('^[A-Z]/[A-Z]$') or token:match('^%d/%d$') or token:match('^%d/%d/%d$') or token:match('^%d%-%d$') then return true end
    if token:match('^%a+%+%a+%d*$') then return true end
    return false
end
K.IsKey=IsKey
--- 把紧贴中文的键名（左键碎时 / 按E冻结）拆出空格，便于渲染成键帽。
function K.SpaceKeys(text)
    if not text or text=='' then return '' end
    text=text:gsub('([左右中]键)',' %1 ')
    return (text:gsub('%s+',' '):gsub('^ ',''):gsub(' $',''))
end
--- 把「点击画面锁定鼠标 · Esc 释放 · M 地图」这类提示拆成文字段与键帽段（按空白分词，
--- 独立的键名渲染成键帽）。结果按文本缓存，返回 segments 与总宽度。
local richCache={}
local richCount=0
local function Segments(vg,text,size,h)
    local key=text..'\0'..size..'\0'..h
    local r=richCache[key]
    if r then return r end
    r={width=0}
    local gap=size*.32
    -- 按空白分词：相邻文字词合成一段（中间补一个空格），键名单独成键帽，段间留 gap。
    local words={}
    for token in text:gmatch('%S+') do words[#words+1]=token end
    local pending
    local function Push(seg)
        if #r>0 then seg.lead=gap;r.width=r.width+gap else seg.lead=0 end
        r[#r+1]=seg;r.width=r.width+seg.w
    end
    local function Flush()
        if pending then Push({text=pending,w=K.TextWidth(vg,pending,size,'sans')});pending=nil end
    end
    for _,token in ipairs(words) do
        if IsKey(token) then
            Flush()
            Push({key=token,w=K.Keycap(vg,token,0,0,h,1,nil,true)})
        else
            pending=pending and (pending..' '..token) or token
        end
    end
    Flush()
    richCount=richCount+1
    if richCount>200 then richCache,richCount={},0 end
    richCache[key]=r
    return r
end
function K.RichWidth(vg,text,size,h) return Segments(vg,text,size,h).width end
function K.RichText(vg,text,x,cy,size,h,color,alpha)
    local r=Segments(vg,text,size,h)
    local cx=x
    for _,s in ipairs(r) do
        cx=cx+s.lead
        if s.key then K.Keycap(vg,s.key,cx,cy,h,alpha)
        else K.Text(vg,s.text,cx,cy,size,color,NVG_ALIGN_LEFT,alpha,'sans') end
        cx=cx+s.w
    end
    return r.width
end
--- 按真实字宽断行（逐字累加，CJK 友好；显式 \n 保留）。结果按参数缓存。
local wrapCache={}
local wrapCount=0
function K.Wrap(vg,text,size,family,maxW)
    text=text or ''
    local key=text..'\0'..size..(family or 'sans')..'\0'..math.floor(maxW)
    local r=wrapCache[key]
    if r then return r end
    r={}
    local ready=K.TextWidth(vg,'M',size,family)>0 and Ctx(vg).fonts[family or 'sans']~=nil
    text=text:gsub('\r\n','\n'):gsub('\r','\n')
    for para in (text..'\n'):gmatch('(.-)\n') do
        local line,lineW='',0
        for _,code in utf8.codes(para) do
            local ch=utf8.char(code)
            local cw=K.TextWidth(vg,ch,size,family)
            if line~='' and lineW+cw>maxW then
                r[#r+1]=line;line,lineW=ch,cw
            else line,lineW=line..ch,lineW+cw end
        end
        r[#r+1]=line
    end
    while #r>1 and r[#r]=='' do r[#r]=nil end
    if text=='' then r={} end
    if ready then
        wrapCount=wrapCount+1
        if wrapCount>120 then wrapCache,wrapCount={},0 end
        wrapCache[key]=r
    end
    return r
end

-- ---------------------------------------------------------------- 缓动
function K.EaseOut(t) t=math.max(0,math.min(1,t));return 1-(1-t)^3 end
function K.EaseBack(t)
    t=math.max(0,math.min(1,t))
    local c1=1.70158;local c3=c1+1
    return 1+c3*(t-1)^3+c1*(t-1)^2
end

function K.Release()
    for vg,c in pairs(contexts) do
        for _,e in pairs(c.images) do if e.h>0 then pcall(nvgDeleteImage,vg,e.h) end end
    end
    contexts=setmetatable({},{__mode='k'})
    richCache,richCount={},0
end
return K
