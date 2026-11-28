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
    if touch then return math.max(.95,math.min(1.3,math.min(w/844,h/390))) end
    return math.max(.9,math.min(1.6,math.min(w/1280,h/720)*1.18))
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
    -- 注意：Lua 模式的 [] 是字节集，中文要逐个替换。
    text=text:gsub('左键',' 左键 '):gsub('右键',' 右键 '):gsub('中键',' 中键 ')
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
        if token=='·' or token=='|' then
            Flush()
            Push({sep=true,w=size*.3})
        elseif IsKey(token) then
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
        elseif s.sep then K.Diamond(vg,cx+s.w*.5,cy,size*.16,C.gold,.85*(alpha or 1))
        else K.Text(vg,s.text,cx,cy,size,color,NVG_ALIGN_LEFT,alpha,'sans') end
        cx=cx+s.w
    end
    return r.width
end
--- 按真实字宽断行（逐字累加，CJK 友好；显式 \n 保留）。结果按参数缓存。
local wrapCache={}
local wrapCount=0
local NO_START={}
for _,c in utf8.codes('，。、：；！？」』】）》〉…—·,.;:!?)%') do NO_START[utf8.char(c)]=true end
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
                -- 避头：收尾标点不放行首，把上一字一起带到下一行（标点允许略超宽）。
                if NO_START[ch] then
                    line,lineW=line..ch,lineW+cw
                else
                    r[#r+1]=line;line,lineW=ch,cw
                end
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

-- ---------------------------------------------------------------- 技能槽与触屏按钮
-- 图标名：沿用旧 TouchControls/RuinsHUD 的命名，映射到 assets/ui/hud 的新图标。
local ICONS={heavy='arrow_crystal',map='map',worldMap='map',breathSpecial='dragon',attack='sword',run='sprint'}
function K.IconName(name) return ICONS[name] or name end
--- PC 技能槽：八边形玻璃宝石框。opts: main, accent, cool, total, charge, key, down, disabled, flash
function K.SkillSlot(vg,cx,cy,r,icon,alpha,o)
    local a=alpha or 1
    local accent=o.accent or C.gold
    if o.disabled then a=a*.55 end
    local dy=o.down and 1.5 or 0
    cy=cy+dy
    -- 投影
    nvgBeginPath(vg);nvgCircle(vg,cx,cy+r*.18,r*1.25)
    nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy+r*.18,r*.6,r*1.25,Color(C.ink,.45*a),Color(C.ink,0)));nvgFill(vg)
    -- 外框：鎏金
    OctPath(vg,cx,cy,r)
    local rim=Glass.Paint(vg,cx,cy-r,r*2,o.main and C.goldHi or {214,222,236},o.main and C.goldDeep or {110,122,146},a)
    if rim then nvgFillPaint(vg,rim) else nvgFillColor(vg,Color(C.gold,a)) end
    nvgFill(vg)
    -- 玻璃面
    local inner=r-(o.main and 3 or 2.2)
    OctPath(vg,cx,cy,inner)
    local face=Glass.Paint(vg,cx,cy-inner,inner*2,o.down and {44,62,100} or {30,44,76},{8,14,30},.92*a)
    if face then nvgFillPaint(vg,face) else nvgFillColor(vg,Color(C.navy,.9*a)) end
    nvgFill(vg)
    -- 中央色光
    K.Glow(vg,cx,cy,inner*.95,accent,(o.down and .45 or .22)*a)
    -- 内描边
    OctPath(vg,cx,cy,inner-2)
    nvgStrokeColor(vg,Color(accent,.38*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    -- 顶部高光弧
    nvgBeginPath(vg);nvgMoveTo(vg,cx-inner*.38,cy-inner+1.6);nvgLineTo(vg,cx+inner*.38,cy-inner+1.6)
    nvgStrokeColor(vg,Color(C.white,.28*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    K.Icon(vg,K.IconName(icon),cx,cy,inner*1.18,a,o.disabled and {150,156,170} or nil)
    if (o.cool or 0)>0 then
        local frac=math.max(0,math.min(1,o.cool/math.max(.001,o.total or 1)))
        OctPath(vg,cx,cy,inner)
        nvgFillColor(vg,Color(C.ink,.35*a));nvgFill(vg)
        K.Pie(vg,cx,cy,inner*.92,frac,C.ink,.55*a)
        local t=o.cool>=10 and string.format('%d',math.ceil(o.cool)) or string.format('%.1f',o.cool)
        K.OutlineText(vg,t,cx,cy+r*.02,r*.5,C.ivory,C.ink,a,'latin',1)
    end
    if (o.charge or 0)>0 then
        local frac=math.max(0,math.min(1,o.charge))
        K.Ring(vg,cx,cy,r+4.5,2.5,C.ink,.5*a)
        K.Arc(vg,cx,cy,r+4.5,2.5,frac,frac>=1 and C.goldHi or C.gold,a)
        if frac>=1 then K.Glow(vg,cx,cy,r*1.6,C.goldHi,.35*a) end
    end
    if (o.flash or 0)>0 then
        OctPath(vg,cx,cy,r+1.5)
        nvgStrokeColor(vg,Color(C.goldHi,o.flash*a));nvgStrokeWidth(vg,2);nvgStroke(vg)
        K.Glow(vg,cx,cy,r*1.5,accent,.4*o.flash*a)
    end
    if o.main then
        K.Gem(vg,cx,cy-r,2.8,accent,a);K.Gem(vg,cx,cy+r,2.8,accent,a)
        K.Gem(vg,cx-r,cy,2.8,accent,a);K.Gem(vg,cx+r,cy,2.8,accent,a)
    end
end
--- 触屏圆按钮：深玻璃 + 双环（主键鎏金、次键银）+ 图标 + 环内下缘标签。
--- o: main, active, down, disabled, cool, total, charge, label, accent
function K.RoundButton(vg,cx,cy,r,icon,alpha,o)
    local a=alpha or 1
    -- 冷却导致的禁用只压暗图标，倒计时数字保持清晰；其他禁用整体变淡。
    local cooling=(o.cool or 0)>0
    if o.disabled and not cooling then a=a*.55 end
    local main=o.main
    local scale=o.down and .94 or 1
    r=r*scale
    local accent=o.accent or (main and C.gold or {206,218,236})
    -- 外投影
    nvgBeginPath(vg);nvgCircle(vg,cx,cy+r*.12,r*1.3)
    nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy+r*.12,r*.75,r*1.3,Color(C.ink,.5*a),Color(C.ink,0)));nvgFill(vg)
    -- 外环（金属渐变）
    nvgBeginPath(vg);nvgCircle(vg,cx,cy,r)
    local rim=Glass.Paint(vg,cx,cy-r,r*2,main and C.goldHi or {236,242,250},main and C.goldDeep or {104,118,142},a)
    if rim then nvgFillPaint(vg,rim) else nvgFillColor(vg,Color(accent,a)) end
    nvgFill(vg)
    -- 玻璃面
    local inner=r-(main and 3.2 or 2.2)
    nvgBeginPath(vg);nvgCircle(vg,cx,cy,inner)
    local top=o.down and {58,80,124} or (o.active and {52,74,116} or {32,48,82})
    nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy-inner*.35,inner*.1,inner*1.1,Color(top,.92*a),Color({8,14,30},.92*a)))
    nvgFill(vg)
    if o.down or o.active then K.Glow(vg,cx,cy,inner,o.active and C.goldHi or accent,.32*a) end
    -- 内细环
    K.Ring(vg,cx,cy,inner-2.5,1,accent,(main and .55 or .3)*a)
    if main then K.Ring(vg,cx,cy,inner-5.5,.8,accent,.22*a) end
    -- 顶部玻璃高光
    nvgBeginPath(vg);nvgArc(vg,cx,cy,inner-1.2,math.pi*1.18,math.pi*1.82,NVG_CW)
    nvgStrokeColor(vg,Color(C.white,.32*a));nvgStrokeWidth(vg,1.2);nvgStroke(vg)
    local iconSize=inner*(main and 1.06 or 1.02)
    local iy=cy-(o.label and inner*.12 or 0)
    K.Icon(vg,K.IconName(icon),cx,iy,iconSize,cooling and a*.45 or a,o.disabled and {150,156,170} or nil)
    if o.label then
        local fs=math.max(8.5,math.min(11,inner*.36))
        K.Text(vg,o.label,cx,cy+inner*.58,fs,main and C.goldHi or C.ivory,NVG_ALIGN_CENTER,a,'sans',1.2)
    end
    if (o.cool or 0)>0 then
        local frac=math.max(0,math.min(1,o.cool/math.max(.001,o.total or 1)))
        K.Circle(vg,cx,cy,inner,C.ink,.42*a)
        K.Pie(vg,cx,cy,inner,frac,C.ink,.45*a)
        K.Ring(vg,cx,cy,r-1,2,C.ink,.4*a)
        K.Arc(vg,cx,cy,r-1,2,1-frac,accent,.9*a)
        local t=o.cool>=10 and string.format('%d',math.ceil(o.cool)) or string.format('%.1f',o.cool)
        K.OutlineText(vg,t,cx,cy,math.max(12,inner*.5),C.ivory,C.ink,a,'latin',1)
    end
    if (o.charge or 0)>0 then
        local frac=math.max(0,math.min(1,o.charge))
        K.Ring(vg,cx,cy,r+5,3,C.ink,.45*a)
        K.Arc(vg,cx,cy,r+5,3,frac,frac>=1 and C.goldHi or C.gold,a)
        if frac>=1 then K.Glow(vg,cx,cy,r*1.55,C.goldHi,.35*a) end
    end
    if main then
        local g=r+.5
        K.Gem(vg,cx,cy-g,3,o.gem or C.freeze,a);K.Gem(vg,cx,cy+g,3,o.gem or C.freeze,a)
        K.Gem(vg,cx-g,cy,3,o.gem or C.freeze,a);K.Gem(vg,cx+g,cy,3,o.gem or C.freeze,a)
    end
end
--- 虚拟摇杆：玻璃底盘 + 罗盘刻度 + 宝石摇杆帽。active=手指按住；run=外推奔跑。
function K.Joystick(vg,cx,cy,r,tx,ty,alpha,active,run)
    local a=alpha or 1
    nvgBeginPath(vg);nvgCircle(vg,cx,cy,r)
    nvgFillPaint(vg,nvgRadialGradient(vg,cx,cy,r*.2,r,Color({20,32,58},.42*a),Color({8,12,24},.62*a)));nvgFill(vg)
    K.Ring(vg,cx,cy,r-.5,1.2,run and C.goldHi or {206,218,236},(run and .9 or .5)*a)
    K.Ring(vg,cx,cy,r-6,.8,C.gold,.35*a)
    -- 罗盘刻度
    nvgBeginPath(vg)
    for i=0,23 do
        local ang=i/24*math.pi*2
        local l=i%6==0 and 6 or 3
        local cs,sn=math.cos(ang),math.sin(ang)
        nvgMoveTo(vg,cx+cs*(r-7),cy+sn*(r-7));nvgLineTo(vg,cx+cs*(r-7-l),cy+sn*(r-7-l))
    end
    nvgStrokeColor(vg,Color(C.gold,.45*a));nvgStrokeWidth(vg,1);nvgStroke(vg)
    for i=0,3 do
        local ang=i*math.pi*.5-math.pi*.5
        K.Gem(vg,cx+math.cos(ang)*r,cy+math.sin(ang)*r,2.6,run and C.goldHi or C.freeze,a)
    end
    if active and (tx~=cx or ty~=cy) then
        -- 推动方向光弧
        local ang=math.atan(ty-cy,tx-cx)
        nvgBeginPath(vg);nvgArc(vg,cx,cy,r-2,ang-.55,ang+.55,NVG_CW)
        nvgStrokeColor(vg,Color(run and C.goldHi or C.freeze,.85*a));nvgStrokeWidth(vg,3);nvgLineCap(vg,NVG_ROUND);nvgStroke(vg)
        nvgLineCap(vg,NVG_BUTT)
    end
    -- 摇杆帽
    local tr=r*.42
    nvgBeginPath(vg);nvgCircle(vg,tx,ty+2,tr+2);nvgFillColor(vg,Color(C.ink,.35*a));nvgFill(vg)
    nvgBeginPath(vg);nvgCircle(vg,tx,ty,tr)
    local rim=Glass.Paint(vg,tx,ty-tr,tr*2,C.goldHi,C.goldDeep,a)
    if rim then nvgFillPaint(vg,rim) else nvgFillColor(vg,Color(C.gold,a)) end
    nvgFill(vg)
    nvgBeginPath(vg);nvgCircle(vg,tx,ty,tr-2.5)
    nvgFillPaint(vg,nvgRadialGradient(vg,tx,ty-tr*.3,tr*.1,tr,Color({60,86,132},.95*a),Color({14,22,44},.95*a)));nvgFill(vg)
    K.Gem(vg,tx,ty,tr*.34,run and C.goldHi or C.freeze,a)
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
