-- Clean "dark glass" drawing helpers for modern (non-pixel) panels.
-- Coordinates share ui.PixelDraw's logical space (Begin/Metrics/PixelToHUD), but
-- shapes are anti-aliased and text uses MiSans. Pixel icons still go through
-- PixelDraw.Image so the 2x NEAREST path is reused.
local Draw = require('ui.PixelDraw')
local M = {}
M.colors = {
    ink={20,28,50}, ivory={244,240,228}, sub={176,182,204}, dim={118,124,150}, line={170,176,204},
    gold={242,190,86}, goldDeep={176,128,46}, plate={28,38,66}, violet={140,166,216}, coral={238,128,112}, leaf={160,210,142}, black={0,0,0},
    -- ruins world palette (RuinsPalette.lua): marble / stone / gold / rune blue
    marble={232,232,224}, marbleShade={196,200,206}, stone={190,188,182}, stoneDark={150,150,150},
    blueMarble={140,168,214}, rune={92,140,250}, crystal={116,166,255}, grass={118,166,84},
    skyTop={112,166,232}, skyLow={236,230,208},
}
local SIZE_FALLBACK=function(size) return size>=20 and 24 or 12 end
local contexts=setmetatable({},{__mode='k'})
local colorCache={}
local function Color(c,alpha)
    local a=math.max(0,math.min(255,math.floor((alpha or 1)*(c[4] or 255)+.5)))
    local r,g,b=math.floor(c[1]),math.floor(c[2]),math.floor(c[3])
    local key=((r*256+g)*256+b)*256+a
    local value=colorCache[key]
    if not value then value=nvgRGBA(r,g,b,a);colorCache[key]=value end
    return value
end
M.Color=Color
function M.Begin(vg)
    Draw.Begin(vg,true)
    nvgShapeAntiAlias(vg,1)
end
function M.Finish(vg) Draw.Finish(vg) end
-- Font families. The Forge* files are OFL Noto Sans/Serif SC instances subset to the
-- glyphs this game uses; MiSans (engine built-in) is the fallback for each of them.
local FAMILIES={
    sans='Fonts/ForgeSans-Regular.ttf', medium='Fonts/ForgeSans-Medium.ttf', serif='Fonts/ForgeSerif-SemiBold.ttf',
}
local function Face(vg,family)
    local c=contexts[vg]
    if not c then c={faces={},retry={}};contexts[vg]=c end
    local id=c.faces[family]
    if id and id>=0 then return id end
    local now=time:GetElapsedTime()
    if now<(c.retry[family] or 0) then return c.faces.ui or -1 end
    c.retry[family]=now+.5
    id=nvgCreateFont(vg,'glass-'..family,FAMILIES[family] or 'Fonts/MiSans-Regular.ttf') or -1
    if id<0 then
        if not c.faces.ui or c.faces.ui<0 then c.faces.ui=nvgCreateFont(vg,'glass-ui','Fonts/MiSans-Regular.ttf') or -1 end
        return c.faces.ui
    end
    c.faces[family]=id
    return id
end
function M.Round(vg,x,y,w,h,r,color,alpha)
    nvgBeginPath(vg);nvgRoundedRect(vg,x,y,w,h,r);nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
-- Share the UI renderer's bounded backdrop treatment with custom-drawn panels.
local backdropShape={shape='rounded'}
function M.Backdrop(vg,layer,x,y,w,h,r)
    backdropShape.x,backdropShape.y=x,y
    backdropShape.w,backdropShape.h,backdropShape.radius=w,h,r or 0
    layer:RenderBackdropBlur(vg,backdropShape,12)
end
function M.Stroke(vg,x,y,w,h,r,color,alpha,width)
    nvgBeginPath(vg);nvgRoundedRect(vg,x+.5,y+.5,w-1,h-1,math.max(0,r-.5))
    nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
--- Two-stop linear gradient paints, memoised per geometry/colours so a steady
--- frame allocates nothing. Returns nil when the binding is unavailable.
local paints=setmetatable({},{__mode='k'})
local function Memo(vg,x1,y1,x2,y2,top,bottom,alpha)
    local cTop,cBottom=Color(top,alpha),Color(bottom,alpha)
    local byVg=paints[vg]
    if not byVg then byVg={};paints[vg]=byVg end
    local key=((x1*31+y1)*31+x2)*31+y2+top[1]*7+bottom[3]*13+(alpha or 1)
    local entry=byVg[key]
    if not entry or entry.x1~=x1 or entry.y1~=y1 or entry.x2~=x2 or entry.y2~=y2 or entry.top~=cTop or entry.bottom~=cBottom then
        local ok,paint=pcall(nvgLinearGradient,vg,x1,y1,x2,y2,cTop,cBottom)
        entry={x1=x1,y1=y1,x2=x2,y2=y2,top=cTop,bottom=cBottom,paint=ok and paint or false}
        byVg[key]=entry
    end
    return entry.paint or nil,cTop
end
function M.Paint(vg,x,y,h,top,bottom,alpha) return Memo(vg,x,y,x,y+h,top,bottom,alpha) end
function M.HPaint(vg,x,y,w,top,bottom,alpha) return Memo(vg,x,y,x+w,y,top,bottom,alpha) end
--- Vertical gradient rectangle (falls back to the top colour).
function M.Gradient(vg,x,y,w,h,r,top,bottom,alpha)
    local paint,cTop=M.Paint(vg,x,y,h,top,bottom,alpha)
    nvgBeginPath(vg);nvgRoundedRect(vg,x,y,w,h,r)
    if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,cTop) end
    nvgFill(vg)
end
--- Horizontal gradient rectangle (left colour -> right colour).
function M.HGradient(vg,x,y,w,h,left,right,alpha)
    local paint,cLeft=M.HPaint(vg,x,y,w,left,right,alpha)
    nvgBeginPath(vg);nvgRect(vg,x,y,w,h)
    if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,cLeft) end
    nvgFill(vg)
end
--- Axis-aligned rectangle with cut (chamfered) corners.
function M.Chamfer(vg,x,y,w,h,cut,color,alpha)
    nvgBeginPath(vg)
    nvgMoveTo(vg,x+cut,y);nvgLineTo(vg,x+w-cut,y);nvgLineTo(vg,x+w,y+cut);nvgLineTo(vg,x+w,y+h-cut)
    nvgLineTo(vg,x+w-cut,y+h);nvgLineTo(vg,x+cut,y+h);nvgLineTo(vg,x,y+h-cut);nvgLineTo(vg,x,y+cut)
    nvgClosePath(vg)
    nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
function M.ChamferGradient(vg,x,y,w,h,cut,top,bottom,alpha)
    local paint,cTop=M.Paint(vg,x,y,h,top,bottom,alpha)
    nvgBeginPath(vg)
    nvgMoveTo(vg,x+cut,y);nvgLineTo(vg,x+w-cut,y);nvgLineTo(vg,x+w,y+cut);nvgLineTo(vg,x+w,y+h-cut)
    nvgLineTo(vg,x+w-cut,y+h);nvgLineTo(vg,x+cut,y+h);nvgLineTo(vg,x,y+h-cut);nvgLineTo(vg,x,y+cut)
    nvgClosePath(vg)
    if paint then nvgFillPaint(vg,paint) else nvgFillColor(vg,cTop) end
    nvgFill(vg)
end
function M.ChamferStroke(vg,x,y,w,h,cut,color,alpha,width)
    nvgBeginPath(vg)
    nvgMoveTo(vg,x+cut,y+.5);nvgLineTo(vg,x+w-cut,y+.5);nvgLineTo(vg,x+w-.5,y+cut);nvgLineTo(vg,x+w-.5,y+h-cut)
    nvgLineTo(vg,x+w-cut,y+h-.5);nvgLineTo(vg,x+cut,y+h-.5);nvgLineTo(vg,x+.5,y+h-cut);nvgLineTo(vg,x+.5,y+cut)
    nvgClosePath(vg)
    nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
function M.Diamond(vg,x,y,r,color,alpha)
    nvgBeginPath(vg);nvgMoveTo(vg,x,y-r);nvgLineTo(vg,x+r,y);nvgLineTo(vg,x,y+r);nvgLineTo(vg,x-r,y);nvgClosePath(vg)
    nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
--- Viewfinder corner ticks around a rectangle.
function M.Corners(vg,x,y,w,h,len,color,alpha,width)
    nvgBeginPath(vg)
    nvgMoveTo(vg,x,y+len);nvgLineTo(vg,x,y);nvgLineTo(vg,x+len,y)
    nvgMoveTo(vg,x+w-len,y);nvgLineTo(vg,x+w,y);nvgLineTo(vg,x+w,y+len)
    nvgMoveTo(vg,x+w,y+h-len);nvgLineTo(vg,x+w,y+h);nvgLineTo(vg,x+w-len,y+h)
    nvgMoveTo(vg,x+len,y+h);nvgLineTo(vg,x,y+h);nvgLineTo(vg,x,y+h-len)
    nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1.5);nvgStroke(vg)
end
function M.Cross(vg,x,y,r,color,alpha,width)
    nvgBeginPath(vg);nvgMoveTo(vg,x-r,y);nvgLineTo(vg,x+r,y);nvgMoveTo(vg,x,y-r);nvgLineTo(vg,x,y+r)
    nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
function M.Dots(vg,x,y,cols,rows,gap,r,color,alpha)
    nvgBeginPath(vg)
    for i=0,cols-1 do for j=0,rows-1 do nvgRect(vg,x+i*gap-r,y+j*gap-r,r*2,r*2) end end
    nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
function M.Ellipse(vg,x,y,rx,ry,color,alpha)
    nvgBeginPath(vg);nvgEllipse(vg,x,y,rx,ry);nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
function M.EllipseStroke(vg,x,y,rx,ry,color,alpha,width)
    nvgBeginPath(vg);nvgEllipse(vg,x,y,rx,ry);nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
function M.Poly(vg,color,alpha,...)
    local n=select('#',...)
    nvgBeginPath(vg)
    local x1,y1=...
    nvgMoveTo(vg,x1,y1)
    for i=3,n,2 do local x,y=select(i,...);nvgLineTo(vg,x,y) end
    nvgClosePath(vg);nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
-- ---------------------------------------------------------------- image art
-- Hand-made / generated PNG art (linear filtered). Handles are cached per context;
-- paints are memoised per placement so a steady frame allocates nothing.
local images=setmetatable({},{__mode='k'})
local function Entry(vg,path)
    local c=images[vg]
    if not c then c={};images[vg]=c end
    local e=c[path]
    if e and e.h>0 then return e end
    local now=time:GetElapsedTime()
    if e and now<e.retry then return nil end
    local handle=nvgCreateImage(vg,path,0) or 0
    local w,h=0,0
    if handle>0 then w,h=nvgImageSize(vg,handle) end
    if handle<=0 or not w or w<=0 then c[path]={h=0,retry=now+.75};return nil end
    e={h=handle,w=w,ih=h,paints={}}
    c[path]=e
    return e
end
M.Img=Entry
local function Paint(vg,e,ox,oy,ex,ey,alpha)
    local key=((ox*31+oy)*31+ex)*31+ey+(alpha or 1)*7
    local p=e.paints[key]
    if not p or p.ox~=ox or p.oy~=oy or p.ex~=ex or p.ey~=ey or p.alpha~=alpha then
        p={ox=ox,oy=oy,ex=ex,ey=ey,alpha=alpha,paint=nvgImagePattern(vg,ox,oy,ex,ey,0,e.h,alpha or 1)}
        e.paints[key]=p
    end
    return p.paint
end
--- Stretch a picture over a rectangle (use nvgRotate/nvgTranslate around it for rotation).
function M.Picture(vg,path,x,y,w,h,alpha)
    local e=Entry(vg,path)
    if not e then return false end
    nvgBeginPath(vg);nvgRect(vg,x,y,w,h);nvgFillPaint(vg,Paint(vg,e,x,y,w,h,alpha));nvgFill(vg)
    return true
end
--- 9-slice with `border` source pixels drawn at `scale`; corners keep their proportions.
function M.NineSlice(vg,path,x,y,w,h,border,scale,alpha)
    local e=Entry(vg,path)
    if not e then return false end
    local iw,ih=e.w,e.ih
    local b=math.min(border,iw/2-1,ih/2-1)
    local db=math.min(b*scale,w/2,h/2)
    local sxs={0,b,iw-b,iw}
    local dxs={x,x+db,x+w-db,x+w}
    local sys={0,b,ih-b,ih}
    local dys={y,y+db,y+h-db,y+h}
    for j=1,3 do for i=1,3 do
        local sx,sy,sw,sh=sxs[i],sys[j],sxs[i+1]-sxs[i],sys[j+1]-sys[j]
        local dx,dy,dw,dh=dxs[i],dys[j],dxs[i+1]-dxs[i],dys[j+1]-dys[j]
        if dw>0 and dh>0 and sw>0 and sh>0 then
            local kx,ky=dw/sw,dh/sh
            nvgBeginPath(vg);nvgRect(vg,dx,dy,dw,dh)
            nvgFillPaint(vg,Paint(vg,e,dx-sx*kx,dy-sy*ky,iw*kx,ih*ky,alpha))
            nvgFill(vg)
        end
    end end
    return true
end
function M.Circle(vg,x,y,r,color,alpha)
    nvgBeginPath(vg);nvgCircle(vg,x,y,r);nvgFillColor(vg,Color(color,alpha));nvgFill(vg)
end
function M.Ring(vg,x,y,r,color,alpha,width)
    nvgBeginPath(vg);nvgCircle(vg,x,y,r);nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1.5);nvgStroke(vg)
end
function M.Line(vg,x1,y1,x2,y2,color,alpha,width)
    nvgBeginPath(vg);nvgMoveTo(vg,x1,y1);nvgLineTo(vg,x2,y2)
    nvgStrokeColor(vg,Color(color,alpha));nvgStrokeWidth(vg,width or 1);nvgStroke(vg)
end
--- Text with middle baseline. align is an NVG horizontal flag (default left);
--- family is 'sans' (default), 'medium' or 'serif'.
function M.Text(vg,text,x,y,size,color,align,alpha,spacing,family)
    if not text or text=='' then return end
    local font=Face(vg,family or 'sans')
    if font<0 then
        Draw.Text(vg,text,x,y,SIZE_FALLBACK(size),color or M.colors.ivory,align,alpha)
        return
    end
    nvgFontFaceId(vg,font);nvgFontSize(vg,size);nvgFontBlur(vg,0);nvgTextLetterSpacing(vg,spacing or 0)
    nvgTextAlign(vg,(align or NVG_ALIGN_LEFT)+NVG_ALIGN_MIDDLE)
    nvgFillColor(vg,Color(color or M.colors.ivory,alpha))
    nvgText(vg,x,y,text)
end
--- Heavier look for headings: the serif / medium instances, no smeared double-draw.
function M.Bold(vg,text,x,y,size,color,align,alpha,spacing)
    M.Text(vg,text,x,y,size,color,align,alpha,spacing,'medium')
end
--- Cheap width estimate for layout time (no vg): CJK = 1em, everything else .56em.
function M.EstimateWidth(text,size,spacing)
    local width=0
    for _,cp in utf8.codes(text or '') do width=width+(cp>=0x2E80 and size or size*.56)+(spacing or 0) end
    return width
end
--- Wrap by estimated width; returns lines.
function M.Wrap(text,size,maxWidth)
    local lines,line,width={},{},0
    for _,cp in utf8.codes(text or '') do
        local cw=cp>=0x2E80 and size or size*.56
        if width+cw>maxWidth and #line>0 then lines[#lines+1]=utf8.char(table.unpack(line));line,width={},0 end
        line[#line+1]=cp;width=width+cw
    end
    if #line>0 then lines[#lines+1]=utf8.char(table.unpack(line)) end
    return lines
end
function M.Fit(text,size,maxWidth)
    if M.EstimateWidth(text,size)<=maxWidth then return text end
    local out,width={},M.EstimateWidth('…',size)
    for _,cp in utf8.codes(text) do
        local cw=cp>=0x2E80 and size or size*.56
        if width+cw>maxWidth then break end
        out[#out+1]=cp;width=width+cw
    end
    return utf8.char(table.unpack(out))..'…'
end
return M
