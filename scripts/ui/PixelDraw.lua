-- Pixel primitives for UI.Panel subclasses. Coordinates are system logical dp.
-- UI owns the NanoVG frame; Begin/Finish compensate UI.Scale.DEFAULT density.
local UI = require('urhox-libs/UI')
local M = {}
M.colors = { ink={22,34,48}, deep={14,18,30}, gold={224,178,83}, bright={255,229,150},
    paper={236,218,172}, muted={157,179,194}, brown={58,42,24}, white={242,235,214} }
local contexts = setmetatable({}, {__mode='k'})
local cells = {}
local WHITE,DISABLED={255,255,255},{110,110,120}
local safeMetrics={left=0,right=0,top=0,bottom=0}
local metricsFrame,metricsW,metricsH,metricsScale,metricsDPR,metricsZoom
local colorCache={}
local keyBadgeBounds={}
local numbers={}
local BTN_BORDER_IDLE={94,118,136}
local BTN_TOP_HIGHLIGHT={42,64,86}
local BTN_ACTIVE_FILL={34,54,74}
local BTN_DOWN_FILL={30,46,66}
function M.Number(n)
    local text=numbers[n]
    if not text then text=tostring(n); if n>=0 and n<=9999 and n%1==0 then numbers[n]=text end end
    return text
end
function M.Snap(n) return math.floor(n / 2 + .5) * 2 end
-- 大屏整数放大：逻辑短边每满 540dp 放大一倍，像素字体保持整数倍不糊。
function M.Zoom()
    local dpr = graphics:GetDPR()
    local w, h = graphics:GetWidth()/dpr, graphics:GetHeight()/dpr
    return math.max(1, math.min(3, math.floor(math.min(w/960, h/540))))
end
-- 换算物理像素到 HUD 坐标（触控命中与绘制共用）
function M.PixelToHUD()
    return 1/(graphics:GetDPR()*M.Zoom())
end
-- Borrowed read-only result; refresh once per engine frame so callers do not
-- repeatedly allocate UI.GetSafeAreaInsets' table/Rect wrappers.
function M.Metrics()
    local dpr,z=graphics:GetDPR(),M.Zoom()
    local w,h,scale=graphics:GetWidth(),graphics:GetHeight(),UI.GetScale()
    local timer=GetTime()
    local frame=timer.GetFrameNumber and timer:GetFrameNumber() or nil
    if frame==nil or frame~=metricsFrame or w~=metricsW or h~=metricsH or scale~=metricsScale or dpr~=metricsDPR or z~=metricsZoom then
        local factor=scale/dpr/z
        local s=UI.GetSafeAreaInsets()
        safeMetrics.left,safeMetrics.right,safeMetrics.top,safeMetrics.bottom=s.left*factor,s.right*factor,s.top*factor,s.bottom*factor
        metricsFrame,metricsW,metricsH,metricsScale,metricsDPR,metricsZoom=frame,w,h,scale,dpr,z
    end
    return w/dpr/z,h/dpr/z,safeMetrics
end

M.ScrollWidth,M.ScrollHeight=380,214
M.ScrollOpenTime,M.ScrollCloseTime=.26,.16
-- 地图和锻造共用纸张尺寸、安全区与物理像素对齐。
function M.ScrollMetrics()
    local w,h,inset=M.Metrics()
    local pixel=M.PixelToHUD()
    local width,height=w-inset.left-inset.right,h-inset.top-inset.bottom
    local scale=math.min(width/M.ScrollWidth,height/M.ScrollHeight)
    if scale>=pixel then scale=math.floor(scale/pixel)*pixel end
    scale=math.max(scale,.01)
    local x=inset.left+(width-M.ScrollWidth*scale)*.5
    local y=inset.top+(height-M.ScrollHeight*scale)*.5
    return math.floor(x/pixel+.5)*pixel,math.floor(y/pixel+.5)*pixel,scale,M.ScrollWidth,M.ScrollHeight,w,h
end
function M.ScrollProgress(elapsed,closing,from)
    if closing then return (from or 1)*(1-math.min(1,math.max(0,elapsed/M.ScrollCloseTime))) end
    local t=math.min(1,math.max(0,elapsed/M.ScrollOpenTime))
    return t*t*(3-2*t)
end
function M.ScrollBounds(width,openness)
    local left=math.floor((width-26)*(1-openness)*.5+.5)
    return left,width-left
end

-- Track only this renderer's saves; unwind them after a protected HUD failure
-- without touching the parent UI widget's NanoVG transform/scissor stack.
local saveDepth={}
function M.Depth(vg) return saveDepth[vg] or 0 end
function M.Save(vg) nvgSave(vg);saveDepth[vg]=(saveDepth[vg] or 0)+1 end
function M.Restore(vg) nvgRestore(vg);saveDepth[vg]=math.max(0,(saveDepth[vg] or 0)-1) end
function M.Unwind(vg,depth) while M.Depth(vg)>depth do M.Restore(vg) end end
function M.Begin(vg, screenSpace)
    M.Save(vg)
    if screenSpace then nvgResetTransform(vg) end
    local k = graphics:GetDPR()*M.Zoom()/UI.GetScale()
    nvgScale(vg,k,k)
    nvgShapeAntiAlias(vg,0)
    nvgTextScaleMode(vg,NVG_TEXT_SCALE_FULL)
    nvgFontSizeMethod(vg,NVG_SIZE_PIXEL)
end
function M.Finish(vg) M.Restore(vg) end
local function CreatePixelFont(vg)
    local font=nvgCreateFont(vg,'ruins-pixel','Fonts/ArkPixel-12px-zh_hans.ttf')
    if font>=0 and nvgAddFallbackFontId then
        local fallback=nvgCreateFont(vg,'ruins-pixel-fallback','Fonts/MiSans-Regular.ttf')
        if fallback>=0 then nvgAddFallbackFontId(vg,font,fallback) end
    end
    return font
end
local function Context(vg)
    local c = contexts[vg]
    if not c then c = {images={}, retry={}, paints={}, font=CreatePixelFont(vg)}; contexts[vg]=c end
    return c
end
local function Image(vg,name,path)
    local c = Context(vg)
    local handle = c.images[name] or 0
    local w,h=0,0
    if handle>0 then w,h=nvgImageSize(vg,handle) end
    if w and h and w>0 and h>0 then return handle,w,h end
    if handle>0 then nvgDeleteImage(vg,handle); c.paints[handle]=nil; c.images[name]=0 end
    local now=GetTime():GetElapsedTime()
    if now<(c.retry[name] or 0) then return nil end
    c.retry[name]=now+.25
    handle=nvgCreateImage(vg,path or 'ui/touch/'..name..'.png',NVG_IMAGE_NEAREST) or 0
    c.images[name]=handle
    if handle<=0 then return nil end
    w,h=nvgImageSize(vg,handle)
    if not w or not h or w<=0 or h<=0 then return nil end
    return handle,w,h
end
-- Source texels are drawn at one unit in the caller's pixel grid.
function M.ImagePixels(vg,path,x,y,sx,sy,w,h)
    local img,iw,ih=Image(vg,path,path)
    if not img then return false end
    nvgBeginPath(vg); nvgRect(vg,x,y,w or iw,h or ih)
    nvgFillPaint(vg,nvgImagePattern(vg,x-(sx or 0),y-(sy or 0),iw,ih,0,img,1)); nvgFill(vg)
    return true
end
local function Color(c,alpha)
    local a=math.max(0,math.min(255,math.floor((alpha or 1)*(c[4] or 255)+.5)))
    -- Key by value: other panels may pass a fresh RGB table every draw.
    -- Identity keys would retain a new paint/color for every such call.
    local r,g,b=math.floor(c[1]),math.floor(c[2]),math.floor(c[3])
    local key=((r*256+g)*256+b)*256+a
    local value=colorCache[key]
    if not value then value=nvgRGBA(r,g,b,a); colorCache[key]=value end
    return value
end
function M.Rect(vg,x,y,w,h,c,alpha)
    nvgBeginPath(vg); nvgRect(vg,x,y,w,h); nvgFillColor(vg,Color(c,alpha)); nvgFill(vg)
end
local scrollTexture='ui/forge/panel.png'
local scrollPaper={234,231,216}
function M.ScrollPaper(vg,w,h,left,right,printed)
    -- Full texture includes the fixed weapon panel's printed artwork.
    if left==nil then
        if not M.ImagePixels(vg,scrollTexture,0,0) then M.Rect(vg,0,0,w,h,scrollPaper) end
        return
    end
    -- The map exposes a moving window onto the paper. Tile only the unprinted
    -- edge and roller strips so the native texels retain their shape.
    local roller,rim,inner=12,10,356
    M.Save(vg)
    nvgIntersectScissor(vg,left+roller,0,right-left-2*roller,h)
    if printed then
        -- 锻造保留原底图，只裁开纸面，不压缩印刷图案。
        if not M.ImagePixels(vg,scrollTexture,0,0) then M.Rect(vg,roller,0,w-2*roller,h,scrollPaper) end
    else
        for x=roller,w-roller-1,inner do
            local span=math.min(inner,w-roller-x)
            M.ImagePixels(vg,scrollTexture,x,0,roller,0,span,rim)
            M.ImagePixels(vg,scrollTexture,x,h-rim,roller,204,span,rim)
        end
        M.Rect(vg,roller,rim,w-2*roller,h-2*rim,scrollPaper)
    end
    M.Restore(vg)
    for side=1,2 do
        local x,sx=left,0
        if side==2 then x,sx=right-roller,368 end
        M.ImagePixels(vg,scrollTexture,x,0,sx,0,roller,rim)
        for y=rim,h-rim-1,194 do
            M.ImagePixels(vg,scrollTexture,x,y,sx,rim,roller,math.min(194,h-rim-y))
        end
        M.ImagePixels(vg,scrollTexture,x,h-rim,sx,204,roller,rim)
    end
end
-- Paints are source-local, so moving/resizing a panel never creates another
-- paint. Integer alpha is also the color path's existing 8-bit precision.
local function Paint(vg,img,iw,ih,sx,sy,tint,alpha)
    local c=Context(vg)
    local byImage=c.paints[img]
    if not byImage or byImage.width~=iw or byImage.height~=ih then
        byImage={width=iw,height=ih};c.paints[img]=byImage
    end
    local key=sx+sy*iw
    local patch=byImage[key]
    if not patch then patch={};byImage[key]=patch end
    local color=Color(tint or WHITE,alpha)
    local paint=patch[color]
    if not paint then
        paint=nvgImagePatternTinted(vg,-sx*2,-sy*2,iw*2,ih*2,0,img,color)
        patch[color]=paint
    end
    return paint
end
function M.Image(vg,name,x,y,alpha,tint)
    local img,w,h=Image(vg,name)
    if not img then return end
    x,y=M.Snap(x),M.Snap(y)
    M.Save(vg); nvgTranslate(vg,x,y)
    nvgBeginPath(vg); nvgRect(vg,0,0,w*2,h*2)
    nvgFillPaint(vg,Paint(vg,img,w,h,0,0,tint,alpha)); nvgFill(vg)
    M.Restore(vg)
end
-- Preserve exact 2x source tiling (stretching would blur/distort pixel borders).
local function Tile(vg,img,iw,ih,sx,sy,sw,sh,x,y,w,h,alpha)
    if w<=0 or h<=0 or sw<=0 or sh<=0 then return end
    local paint=Paint(vg,img,iw,ih,sx,sy,nil,alpha)
    M.Save(vg); nvgIntersectScissor(vg,x,y,w,h)
    for yy=y,y+h-1,sh*2 do
        for xx=x,x+w-1,sw*2 do
            M.Save(vg);nvgTranslate(vg,xx,yy)
            nvgBeginPath(vg); nvgRect(vg,0,0,math.min(sw*2,x+w-xx),math.min(sh*2,y+h-yy))
            nvgFillPaint(vg,paint); nvgFill(vg);M.Restore(vg)
        end
    end
    M.Restore(vg)
end
function M.NineSlice(vg,name,x,y,w,h,border,alpha)
    local img,iw,ih=Image(vg,name)
    if not img then return end
    x,y,w,h=M.Snap(x),M.Snap(y),M.Snap(w),M.Snap(h)
    local b=border*2
    w,h=math.max(w,b*2),math.max(h,b*2)
    for j=1,3 do
        local sy=j==1 and 0 or (j==2 and border or ih-border)
        local sh=j==2 and ih-2*border or border
        local dy=j==1 and y or (j==2 and y+b or y+h-b)
        local dh=j==2 and h-2*b or b
        for i=1,3 do
            local sx=i==1 and 0 or (i==2 and border or iw-border)
            local sw=i==2 and iw-2*border or border
            local dx=i==1 and x or (i==2 and x+b or x+w-b)
            local dw=i==2 and w-2*b or b
            Tile(vg,img,iw,ih,sx,sy,sw,sh,dx,dy,dw,dh,alpha)
        end
    end
end
function M.Scroll(vg,x,y,w,alpha)
    local img,iw,ih=Image(vg,'banner_scroll')
    if not img then return end
    x,y,w=M.Snap(x),M.Snap(y),math.max(88,M.Snap(w))
    Tile(vg,img,iw,ih,0,0,16,ih,x,y,32,96,alpha)
    Tile(vg,img,iw,ih,16,0,iw-32,ih,x+32,y,w-64,96,alpha)
    Tile(vg,img,iw,ih,iw-16,0,16,ih,x+w-32,y,32,96,alpha)
end
local function Font(vg,size)
    local c=Context(vg)
    if c.font<0 then
        local now=GetTime():GetElapsedTime()
        if now<(c.fontRetry or 0) then return false end
        c.fontRetry=now+.25
        c.font=CreatePixelFont(vg)
        if c.font<0 then return false end
    end
    nvgFontFaceId(vg,c.font)
    -- Keep the map's small ArkPixel labels crisp while preserving the
    -- existing large HUD call sites that pass 24.
    nvgFontSize(vg,size or 12)
    nvgFontBlur(vg,0); nvgTextLetterSpacing(vg,0)
    return true
end
-- Rarity belongs to the imprint type. Rank and slot each have their own marks.
local rarityInk={{81,91,94},{103,56,143},{151,65,17}}
local rarityLight={{218,223,222},{232,197,255},{255,199,139}}
function M.ImprintColor(rarity,onDark)
    return (onDark and rarityLight or rarityInk)[rarity]
end

-- right is the exclusive right edge, y is the centre scanline on the art grid.
function M.ImprintDiamonds(vg,rarity,right,y,onDark)
    local color=M.ImprintColor(rarity,onDark)
    for i=1,rarity do
        local x=right-3-(i-1)*7
        M.Rect(vg,x,y-2,1,5,color)
        M.Rect(vg,x-1,y-1,3,3,color)
        M.Rect(vg,x-2,y,5,1,color)
    end
end

function M.Text(vg,text,x,y,size,color,align,alpha)
    if not text or text=='' or not Font(vg,size) then return end
    nvgTextAlign(vg,(align or NVG_ALIGN_LEFT)+NVG_ALIGN_MIDDLE)
    nvgFillColor(vg,Color(color or M.colors.paper,alpha))
    nvgText(vg,math.floor(x+.5),math.floor(y+.5),text)
end
-- 可选的调用方边界数组由 NanoVG 复用，原有只取字宽的调用保持兼容。
-- 按 Text 的左对齐/垂直居中坐标测量，不继承前一段居中文本的对齐状态。
function M.TextWidth(vg,text,size,bounds)
    if not Font(vg,size) then return 0 end
    nvgTextAlign(vg,NVG_ALIGN_LEFT+NVG_ALIGN_MIDDLE)
    return nvgTextBounds(vg,0,0,text or '',bounds)
end
-- Clockwise pixel-grid sweep: 24 cooldown sectors, 32 charge sectors.
function M.Arc(vg,x,y,r,inner,fraction,segments,color,alpha)
    local byRadius=cells[r]
    if not byRadius then byRadius={}; cells[r]=byRadius end
    local byInner=byRadius[inner]
    if not byInner then byInner={};byRadius[inner]=byInner end
    local list=byInner[segments]
    if not list then
        list={}
        for yy=-r,r-2,2 do for xx=-r,r-2,2 do
            local dx,dy=xx+1,yy+1
            local d=dx*dx+dy*dy
            if d<=r*r and d>=inner*inner then
                local angle=(math.atan(dx,-dy)+math.pi*2)%(math.pi*2)
                list[#list+1]={xx,yy,math.floor(angle/(math.pi*2)*segments)}
            end
        end end
        byInner[segments]=list
    end
    local steps=math.ceil(math.max(0,math.min(1,fraction))*segments)
    x,y=M.Snap(x),M.Snap(y)
    nvgBeginPath(vg)
    for _,p in ipairs(list) do if p[3]<steps then nvgRect(vg,x+p[1],y+p[2],2,2) end end
    nvgFillColor(vg,Color(color,alpha)); nvgFill(vg)
end
function M.Frame(vg,x,y,w,h,border,alpha,accent)
    x,y,w,h=M.Snap(x),M.Snap(y),M.Snap(w),M.Snap(h)
    local a=alpha or 1
    M.Rect(vg,x+2,y+3,w,h,M.colors.deep,.74*a)
    M.Rect(vg,x,y,w,h,border or M.colors.gold,.95*a)
    M.Rect(vg,x+1,y+1,w-2,h-2,M.colors.ink,.96*a)
    if accent then M.Rect(vg,x+1,y+1,2,h-2,accent,.95*a) end
end
function M.KeyBadge(vg,text,cx,cy,border,textColor,alpha)
    if not text or text=='' then return end
    local a=alpha or 1
    local w=M.TextWidth(vg,text,12,keyBadgeBounds)
    if w<=0 then w=(utf8.len(text) or 1)*10 end
    local bw=math.max(36,math.ceil((w+14)/2)*2)
    local bh=20
    local bx,by=M.Snap(cx-bw*.5),M.Snap(cy-bh*.5)
    M.Rect(vg,bx+1,by+2,bw,bh,M.colors.deep,.78*a)
    M.Rect(vg,bx,by,bw,bh,border or BTN_BORDER_IDLE,.95*a)
    M.Rect(vg,bx+1,by+1,bw-2,bh-2,M.colors.ink,.96*a)
    M.Text(vg,text,cx,cy,12,textColor or M.colors.white,NVG_ALIGN_CENTER,a)
end
-- 圆形按键专用绘制：通透半透明磨砂玻璃质感，单色 SVG 扁平矢量图标，绝不挡视野
function M.CircleButton(vg,b,x,y,alpha,down,active,disabled,cool,total,charge)
    local size=b.size or 64
    local r=size*0.5
    local main=b.main or active
    local shade=disabled and DISABLED or nil
    if disabled then alpha=alpha*0.5 end

    local dy=down and 2 or 0
    local cx,cy=M.Snap(x),M.Snap(y)+dy

    -- 1. 极其轻盈的微弱阴影（仅 1px 微暗线，保持悬浮感）
    if not down then
        nvgBeginPath(vg)
        nvgCircle(vg,cx,cy+1.5,r)
        nvgStrokeColor(vg,Color(M.colors.deep,0.25*alpha))
        nvgStrokeWidth(vg,1)
        nvgStroke(vg)
    end

    -- 2. 通透半透明底色（未按下时 0.38，既透出场景，又在亮景下给白色图标提供扎实暗底）
    local baseFill = down and {52,64,84} or (active and {40,54,70} or {18,24,34})
    local fillAlpha = (down and 0.62 or (active and 0.48 or 0.38)) * alpha
    nvgBeginPath(vg)
    nvgCircle(vg,cx,cy,r-1)
    nvgFillColor(vg,Color(baseFill,fillAlpha))
    nvgFill(vg)

    -- 3. 按下态高光内圈
    if down then
        nvgBeginPath(vg)
        nvgCircle(vg,cx,cy,r-2)
        nvgFillColor(vg,Color(M.colors.bright,0.25*alpha))
        nvgFill(vg)
    end

    -- 4. 纤细精致单色圆环描边（双层描边：1px 深色墨线防亮景冲淡 + 1.5px 鎏金/银白高光环）
    local borderColor=down and M.colors.bright or (main and M.colors.gold or {210,222,232})
    nvgBeginPath(vg)
    nvgCircle(vg,cx,cy,r)
    nvgStrokeColor(vg,Color(M.colors.deep,0.85*alpha))
    nvgStrokeWidth(vg,1)
    nvgStroke(vg)

    nvgBeginPath(vg)
    nvgCircle(vg,cx,cy,r-1)
    nvgStrokeColor(vg,Color(borderColor,0.95*alpha))
    nvgStrokeWidth(vg,main and 2 or 1.5)
    nvgStroke(vg)

    -- 主按键（普攻）内衬纤细金环
    if main and r>=32 then
        nvgBeginPath(vg)
        nvgCircle(vg,cx,cy,r-4)
        nvgStrokeColor(vg,Color(down and M.colors.bright or M.colors.gold,0.45*alpha))
        nvgStrokeWidth(vg,0.8)
        nvgStroke(vg)
    end

    -- 5. 单色 SVG 扁平矢量图标绘制（居中对齐，干净利落）
    local icon=b.icon or b.name
    local isLarge = size >= 72
    local iconName = isLarge and icon or (icon .. '_s')
    local iconDim = isLarge and 32 or 20

    -- 绘制单色矢量图标
    M.Image(vg,iconName,cx-iconDim,cy-iconDim,alpha,shade)

    -- 6. 冷却遮罩（顺时针扇形半透明遮罩 + 正中心清晰倒计时数字）
    if (cool or 0)>0 then
        local frac=math.max(0,math.min(1,cool/math.max(0.001,total or 1)))
        M.Arc(vg,cx,cy,r-2,0,frac,32,M.colors.deep,0.65*alpha)
        if cool>=0.1 then
            local secText = cool>=10 and M.Number(math.ceil(cool)) or string.format('%.1f',cool)
            if cool>=1 and cool%1==0 then secText=M.Number(math.floor(cool)) end
            M.Text(vg,secText,cx+1,cy+1,12,M.colors.deep,NVG_ALIGN_CENTER,alpha)
            M.Text(vg,secText,cx,cy,12,M.colors.bright,NVG_ALIGN_CENTER,alpha)
        end
    end

    -- 7. 蓄力圆弧（Charge Arc）
    if (charge or 0)>0 then
        local frac=math.max(0,math.min(1,charge))
        M.Arc(vg,cx,cy,r+4,r+1,frac,32,frac>=1 and M.colors.bright or M.colors.gold,alpha)
        if frac>=1 then
            nvgBeginPath(vg)
            nvgCircle(vg,cx,cy,r+3)
            nvgStrokeColor(vg,Color(M.colors.bright,alpha))
            nvgStrokeWidth(vg,1.5)
            nvgStroke(vg)
        end
    end

    -- 8. 按键内嵌微型文字（如“冲”、“上龙”、“武技”）
    if b.label then
        local badgeY = cy + r - 8
        if size >= 80 then badgeY = cy + r - 12 end
        local tw = M.TextWidth(vg,b.label,10)
        local bw = math.max(22, M.Snap(tw + 6))
        local bh = 13
        local bx = M.Snap(cx - bw * 0.5)
        local by = M.Snap(badgeY - bh * 0.5)
        M.Rect(vg,bx,by,bw,bh,{14,18,30},0.60*alpha)
        M.Rect(vg,bx,by,bw,1,main and M.colors.gold or borderColor,0.75*alpha)
        M.Rect(vg,bx,by+bh-1,bw,1,main and M.colors.gold or borderColor,0.75*alpha)
        M.Text(vg,b.label,cx,badgeY,10,M.colors.white,NVG_ALIGN_CENTER,alpha)
    end
end
-- 右上角功能按键：八角多边形切角悬浮晶石标（Faceted Crystal Gem Tag），彻底抛弃死板矩形框
function M.TopNavButton(vg,b,x,y,w,h,alpha,down,disabled)
    w = w or 52
    h = h or 26
    local cut = 5 -- 45度多边形切角大小
    local dy = down and 1 or 0
    local bx = M.Snap(x - w * 0.5)
    local by = M.Snap(y - h * 0.5) + dy

    if disabled then alpha = alpha * 0.5 end

    -- 1. 八角切面多边形路径定义
    local function PolyPath()
        nvgBeginPath(vg)
        nvgMoveTo(vg, bx + cut, by)
        nvgLineTo(vg, bx + w - cut, by)
        nvgLineTo(vg, bx + w, by + cut)
        nvgLineTo(vg, bx + w, by + h - cut)
        nvgLineTo(vg, bx + w - cut, by + h)
        nvgLineTo(vg, bx + cut, by + h)
        nvgLineTo(vg, bx, by + h - cut)
        nvgLineTo(vg, bx, by + cut)
        nvgClosePath(vg)
    end

    -- 2. 通透半透明底色（0.45，轻盈悬浮于天空，对比度扎实清晰）
    local baseFill = down and {52,66,88} or {18,24,34}
    PolyPath()
    nvgFillColor(vg, Color(baseFill, (down and 0.65 or 0.45) * alpha))
    nvgFill(vg)

    -- 3. 晶石 1px 细线描边（八角刻面高光）
    local border = down and M.colors.bright or (b.name=='worldMap' and M.colors.gold or {210,222,232})
    PolyPath()
    nvgStrokeColor(vg, Color(border, 0.95 * alpha))
    nvgStrokeWidth(vg, 1.4)
    nvgStroke(vg)

    -- 4. 左侧单色 SVG 扁平图标
    local icon = b.icon or b.name
    local iconName = icon .. '_s'
    local ix = bx + 5
    local iy = by + math.floor((h - 20) * 0.5)
    M.Image(vg, iconName, ix, iy, alpha)

    -- 5. 右侧悬浮文字（单色象牙白/金，极简现代）
    local textColor = down and M.colors.bright or (b.name=='worldMap' and M.colors.gold or M.colors.white)
    local tx = bx + 25 + math.floor((w - 25) * 0.5)
    local ty = by + math.floor(h * 0.5)
    M.Text(vg, b.label or '', tx, ty, 11, textColor, NVG_ALIGN_CENTER, alpha)
end
function M.Button(vg,b,x,y,alpha,down,active,disabled,cool,total,charge)
    local size=b.size or 64
    local main=b.main or active
    local shade=disabled and DISABLED or nil
    if disabled then alpha=alpha*.5 end
    local bx=M.Snap(x-size*.5)
    local by=M.Snap(y-size*.5)+(down and 2 or 0)
    local border=down and M.colors.bright or (main and M.colors.gold or BTN_BORDER_IDLE)
    local fill=down and BTN_DOWN_FILL or (active and BTN_ACTIVE_FILL or M.colors.ink)
    local sx,sy=down and 1 or 2,down and 1 or 3
    M.Rect(vg,bx+2+sx,by+sy,size-4,2,M.colors.deep,.70*alpha)
    M.Rect(vg,bx+sx,by+2+sy,size,size-4,M.colors.deep,.70*alpha)
    M.Rect(vg,bx+2+sx,by+size-2+sy,size-4,2,M.colors.deep,.70*alpha)
    M.Rect(vg,bx+2,by,size-4,1,border,.95*alpha)
    M.Rect(vg,bx+1,by+1,1,1,border,.95*alpha)
    M.Rect(vg,bx+size-2,by+1,1,1,border,.95*alpha)
    M.Rect(vg,bx,by+2,1,size-4,border,.95*alpha)
    M.Rect(vg,bx+size-1,by+2,1,size-4,border,.95*alpha)
    M.Rect(vg,bx+1,by+size-2,1,1,border,.95*alpha)
    M.Rect(vg,bx+size-2,by+size-2,1,1,border,.95*alpha)
    M.Rect(vg,bx+2,by+size-1,size-4,1,border,.95*alpha)
    M.Rect(vg,bx+2,by+1,size-4,1,not down and BTN_TOP_HIGHLIGHT or fill,.96*alpha)
    M.Rect(vg,bx+1,by+2,size-2,size-4,fill,.96*alpha)
    M.Rect(vg,bx+2,by+size-2,size-4,1,not down and M.colors.deep or fill,(not down and .70 or .96)*alpha)
    local icon=b.icon or b.name
    if b.cachedIcon~=icon or b.cachedSize~=size then
        b.cachedIcon,b.cachedSize,b.imageName=icon,size,icon..(size==80 and '' or '_s')
    end
    M.Image(vg,b.imageName,x-(size==80 and 32 or 20),y-(size==80 and 32 or 20)+(down and 2 or 0),alpha,shade)
    if (cool or 0)>0 then
        local frac=math.max(0,math.min(1,cool/math.max(.001,total or 1)))
        local ch=math.max(2,M.Snap((size-4)*frac))
        M.Rect(vg,bx+2,by+size-2-ch,size-4,ch,M.colors.deep,.78*alpha)
        if cool>=1 then M.Text(vg,M.Number(math.ceil(cool)),x,y,12,M.colors.bright,NVG_ALIGN_CENTER,alpha) end
    end
    if (charge or 0)>0 then
        local frac=math.max(0,math.min(1,charge))
        local bw=math.max(2,M.Snap((size-8)*frac))
        M.Rect(vg,bx+4,by+size-6,size-8,3,M.colors.deep,.85*alpha)
        M.Rect(vg,bx+4,by+size-6,bw,3,frac>=1 and M.colors.bright or M.colors.gold,alpha)
        if frac>=1 then
            M.Rect(vg,bx+2,by,size-4,1,M.colors.bright,alpha)
            M.Rect(vg,bx+2,by+size-1,size-4,1,M.colors.bright,alpha)
        end
    end
end
-- 绘制精确指定宽高的图片，直接通过 nvgImagePattern 铺满矩形，绝对不经过 w*2 的放大假设
function M.DrawImageFit(vg,name,x,y,w,h,alpha)
    local img,iw,ih=Image(vg,name)
    if not img then return end
    x,y,w,h=M.Snap(x),M.Snap(y),M.Snap(w),M.Snap(h)
    M.Save(vg)
    nvgBeginPath(vg); nvgRect(vg,x,y,w,h)
    nvgFillPaint(vg,nvgImagePattern(vg,x,y,w,h,0,img,alpha or 1))
    nvgFill(vg)
    M.Restore(vg)
end
function M.Release()
    local live=require('urhox-libs/UI/Core/ImageCache').GetContext()
    for vg,c in pairs(contexts) do
        if vg==live then for _,h in pairs(c.images) do if h>0 then nvgDeleteImage(vg,h) end end end
    end
    contexts=setmetatable({},{__mode='k'})
    metricsFrame=nil
end
return M
