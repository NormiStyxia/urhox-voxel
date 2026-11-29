local UI=require('urhox-libs/UI')
local Draw=require('ui.PixelDraw')
local Model=require('ui.WorldMapModel')
local Map={}
local layer,root,onTravel,onClose,view
local current,selected,notice,touchMode,opened,closing,closeFrom,pointed
local ruinsProgress
local pointers={}
local touchCount,touchPan=0,nil
local ink={49,62,68}; local muted={86,100,98};local edge={137,151,143}
local paper={226,226,207};local light={250,244,222};local line={183,192,180}
local green={46,82,75};local gold={215,177,102};local red={134,69,52}
local names={ruins='时之遗迹',home='家园小岛',tree='苍翠神木'}
local ids={'ruins','home','tree'}
-- The Maker 1920px preview scales the logical map several times. 5px keeps
-- the labels at the same visual density as the 6px single-file reference.
local mapFontSize=5
local function round(n) return math.floor(n+.5) end
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local function metrics() return Draw.ScrollMetrics() end
local function frame(W,H,k)
    local top,bottom=34,H-54
    local u=Draw.PixelToHUD()
    local nominal=math.min((W-40)/346,(bottom-top-6)/112)
    local step=math.max(u/k,math.ceil(nominal*k/u)*u/k)
    Model.Update(view,(W-46)/step,(bottom-top-15)/step)
    local ax,ay=Model.Anchor(view,current)
    local iconSize=48*math.max(1,round(k/u*.57))*u/k
    local ox=round(clamp(W*.5-view.centerX*step+view.panX,26+iconSize*.5-ax*step,W-23-ax*step))
    local oy=round(clamp((top+bottom)*.5-view.centerY*step+view.panY,top+20+iconSize-ay*step,bottom-5-ay*step))
    return ox,oy,step,top,bottom
end
local function screenPoint(x,y)
    local left,top,k,W,H=metrics()
    return (x-left)/k,(y-top)/k,W,H,k
end
local function clock() return GetTime():GetElapsedTime() end
local function progress()
    return Draw.ScrollProgress(clock()-(closing or opened),closing~=nil,closeFrom)
end
-- Draw the map ornaments at native resolution from their atlas.
local function stamp(vg,x,y,sx,sy,w,h)
    Draw.ImagePixels(vg,'ui/touch/map_scroll.png',x,y,sx,sy,w,h)
end
local surveyInk={201,208,192}
local function chartBorder(vg,W,H)
    local l,r,t,b=17,W-17,31,H-53
    local midX,midY=round(W*.5),round((t+b)*.5)
    Draw.Rect(vg,l+4,midY,r-l-8,1,surveyInk)
    Draw.Rect(vg,midX,t+4,1,b-t-8,surveyInk)
    for inset=0,3,3 do
        local color=inset==0 and edge or line
        local x,y=l+inset,t+inset
        local w,h=r-l-inset*2,b-t-inset*2
        Draw.Rect(vg,x,y,w+1,1,color);Draw.Rect(vg,x,y+h,w+1,1,color)
        Draw.Rect(vg,x,y,1,h,color);Draw.Rect(vg,x+w,y,1,h,color)
    end
    -- Keep the illustrated cloud and curl motifs from the reference scroll.
    -- They sit on the clean paper surface and do not restore the paper grain.
    stamp(vg,l+4,t+4,0,171,91,40);stamp(vg,r-95,t+4,94,171,91,40)
    stamp(vg,l+4,b-43,0,214,91,40);stamp(vg,r-95,b-43,94,214,91,40)
    stamp(vg,r-108,t-8,0,128,85,30)
    stamp(vg,l+1,b-34,90,128,58,37)
    stamp(vg,r-24,b-round((b-t)*.32),152,128,27,8)
end
local function compass(vg,x,y)
    -- Its dark needle follows geographical north in screen space.
    for i=-5,5 do
        local a=math.abs(i)
        if a>=2 then Draw.Rect(vg,x+i,y,1,1,edge);Draw.Rect(vg,x,y+i,1,1,edge) end
    end
    for i=0,7 do Draw.Rect(vg,x-round(view.sy*i),y-round(view.cy*i),2,2,i<2 and gold or green) end
end
local palette={}
local function islands(vg,ox,oy,step)
    Draw.Save(vg);nvgTranslate(vg,ox,oy);nvgScale(vg,step,step)
    for id,rects in pairs(view.groups) do
        local rgb=Model.colours[id]
        palette[id]=palette[id] or nvgRGBA(rgb[1],rgb[2],rgb[3],255)
        nvgBeginPath(vg)
        for _,r in ipairs(rects) do nvgRect(vg,r[1],r[2],r[3],r[4]) end
        nvgFillColor(vg,palette[id]);nvgFill(vg)
    end
    Draw.Restore(vg)
end
local function button(vg,x,y,w,h,text,active)
    Draw.Rect(vg,x,y,w,h,active and green or edge)
    Draw.Rect(vg,x+1,y+1,w-2,h-2,active and green or paper)
    Draw.Text(vg,text,x+w*.5,y+h*.5,mapFontSize,active and light or ink,NVG_ALIGN_CENTER)
end
local function pan(dx,dy,W,H)
    view.panX=clamp(view.panX+dx,-W*.32,W*.32)
    view.panY=clamp(view.panY+dy,-H*.28,H*.28)
end
local function hasActiveDrag()
    if touchPan and touchPan.drag then return true end
    for _,p in pairs(pointers) do
        if p.drag then return true end
    end
    return false
end
local function followTargetYaw()
    if hasActiveDrag() then return end
    if view.targetYaw then
        local diff=((view.targetYaw-view.yaw+math.pi)%(math.pi*2))-math.pi
        if math.abs(diff)<.004 then
            view.yaw=view.targetYaw
            view.targetYaw=nil
        else
            view.yaw=view.yaw+diff*.18
        end
    end
    if view.targetPanX then
        local diff=view.targetPanX-view.panX
        if math.abs(diff)<.5 then
            view.panX=view.targetPanX
            view.targetPanX=nil
        else
            view.panX=view.panX+diff*.18
        end
    end
end
function Map.TouchMoved(dx,dy)
    local slop=6/Draw.Zoom()
    return dx*dx+dy*dy>=slop*slop
end
local function touchCenter()
    if touchCount~=2 then return end
    local x,y=0,0
    for _,p in pairs(pointers) do
        if p.target~='chart' then return end
        x,y=x+p.x,y+p.y
    end
    return x*.5,y*.5
end
-- Some backends report one event per finger for the same touch frame.
-- Read the pair together before drawing to avoid panning on a symmetric pinch.
local function applyTouchPan()
    if not touchPan then return end
    local x,y=touchCenter()
    local dx,dy=x-touchPan.x,y-touchPan.y
    if dx==0 and dy==0 then return end
    if not touchPan.drag and not Map.TouchMoved(dx,dy) then return end
    local _,_,k,W,H=metrics()
    view.targetYaw=nil
    pan(dx/k,dy/k,W,H)
    touchPan.x,touchPan.y,touchPan.drag=x,y,true
end
local Layer=UI.Panel:Extend('RuinsWorldMap')
function Layer:Render(vg)
    applyTouchPan()
    followTargetYaw()
    local x,y,k,W,H=metrics()
    local ox,oy,step,top,bottom=frame(W,H,k)
    local left,right=Draw.ScrollBounds(W,progress())
    Draw.Begin(vg,true)
    Draw.Save(vg);nvgTranslate(vg,x,y);nvgScale(vg,k,k)
    Draw.ScrollPaper(vg,W,H,left,right)
    Draw.Save(vg);nvgIntersectScissor(vg,left+12,0,math.max(0,right-left-24),H)
    chartBorder(vg,W,H)
    compass(vg,23,21)
    Draw.Text(vg,'群岛航图',35,21,mapFontSize,ink)
    if selected=='ruins' and ruinsProgress then Draw.Text(vg,ruinsProgress,W*.5,21,mapFontSize,muted,NVG_ALIGN_CENTER) end
    Draw.Text(vg,'关闭 ×',W-19,21,mapFontSize,ink,NVG_ALIGN_RIGHT)
    Draw.Save(vg);nvgIntersectScissor(vg,13,top,W-26,bottom-top)
    islands(vg,ox,oy,step)
    -- The destination reticle and upright portrait have independent anchors.
    -- Keep it on the selected destination, even when the pointer is elsewhere;
    -- the current island is already identified by its tab underline and avatar.
    local targetId
    if selected~=current then
        targetId=selected
    elseif pointed and pointed~=current then
        targetId=pointed
    end
    if targetId then
        local a,b=Model.Anchor(view,targetId);local dx,dy=round(ox+a*step),round(oy+b*step)
        for _,side in ipairs({-1,1}) do
            local ex=dx+side*8
            local hx=side==-1 and ex or ex-6
            -- Dark underlay plus a gold L-bracket stays legible over every island.
            Draw.Rect(vg,ex,dy-6,2,13,ink)
            Draw.Rect(vg,hx,dy-6,7,2,ink);Draw.Rect(vg,hx,dy+5,7,2,ink)
            Draw.Rect(vg,ex,dy-5,1,11,gold)
            Draw.Rect(vg,hx,dy-5,6,1,gold);Draw.Rect(vg,hx,dy+5,6,1,gold)
        end
    end
    local a,b=Model.Anchor(view,current);local ax,ay=round(ox+a*step),round(oy+b*step)
    local density=k/Draw.PixelToHUD();local iconK=math.max(1,round(density*.57))/density
    local iconSize=48*iconK
    -- Nest the red and ochre silhouettes on the same texel grid as the landing.
    local px,py=ax,ay-13
    local shadow,rim,fill={82,49,53},{247,200,98},{199,60,62}
    Draw.Rect(vg,ax-3,ay-14,7,8,shadow)
    Draw.Rect(vg,ax-2,ay-13,5,8,rim)
    Draw.Rect(vg,ax-1,ay-12,3,8,fill)
    for row=0,6 do
        local half=6-row
        Draw.Rect(vg,ax-half,ay-6+row,half*2+1,1,shadow)
        if half>=1 then Draw.Rect(vg,ax-half+1,ay-6+row,half*2-1,1,rim) end
        if half>=3 then Draw.Rect(vg,ax-half+2,ay-6+row,half*2-3,1,fill) end
    end
    Draw.Save(vg);nvgTranslate(vg,px-iconSize*.5,py-iconSize);nvgScale(vg,iconK*.5,iconK*.5)
    Draw.Image(vg,'map_nomi',0,0);Draw.Restore(vg)
    Draw.Restore(vg)
    for i,id in ipairs(ids) do
        local bx=18+(i-1)*62
        button(vg,bx,H-48,58,20,names[id],selected==id)
        if current==id then Draw.Rect(vg,bx+26,H-29,6,2,gold) end
    end
    local travelReady=selected~=current
    local buttonX,buttonY=W-90,H-50
    -- A compact primary action shares the bottom baseline with the island tabs.
    -- Its dark silhouette keeps the 1px pixel border legible on pale paper.
    Draw.Rect(vg,buttonX,buttonY,72,22,travelReady and ink or edge)
    Draw.Rect(vg,buttonX+1,buttonY+1,70,20,travelReady and green or paper)
    if travelReady then
        Draw.Rect(vg,buttonX+1,buttonY+1,70,1,gold)
        Draw.Rect(vg,buttonX+1,buttonY+1,1,20,gold)
    end
    Draw.Text(vg,travelReady and '前往' or '当前所在',W-54,H-39,mapFontSize,travelReady and light or muted,NVG_ALIGN_CENTER)
    local help=touchMode and '单指滑动转向 · 双指平移 · 选中后点击前往' or '左键滑动转向 · 右键平移 · 选中后点击前往'
    Draw.Text(vg,notice or help,18,H-20,mapFontSize,notice and red or ink)
    Draw.Restore(vg);Draw.Restore(vg);Draw.Finish(vg)
end
function Map.SetNotice(text) notice=text end
function Map.IsOpen() return layer~=nil end
function Map.CancelPointers()
    pointers={};touchCount,touchPan=0,nil;pointed=nil
end
function Map.Close()
    if not layer then return end
    root:RemoveChild(layer);root,layer,view=nil,nil,nil;Map.CancelPointers()
    local f=onClose;onClose,onTravel=nil,nil
    if f then f() end
end
function Map.Open(parent,area,travel,close,touch,exploration,destination)
    if layer then return end
    current,selected,notice,touchMode=area,destination or area,nil,touch==true
    ruinsProgress=exploration
    opened,closing=clock(),nil
    root,onTravel,onClose=parent,travel,close
    view=Model.New()
    if destination=='home' then view.targetYaw=-2.094 end
    layer=Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    root:AddChild(layer)
end
local function dismiss()
    if closing then return end
    closeFrom=progress();closing=clock();Map.CancelPointers()
end
function Map.StepClosing()
    if not closing or not layer then return false end
    if progress()<=0 then Map.Close() end
    return true
end
local function selectIsland(id)
    if not id then return end
    selected,notice,pointed=id,nil,nil
    if id=='tree' then
        view.targetYaw=0
    elseif id=='ruins' then
        view.targetYaw=2.094
    elseif id=='home' then
        view.targetYaw=-2.094
    end
end
local function selectNext(delta)
    local idx=1
    for i,id in ipairs(ids) do if selected==id then idx=i end end
    local nextIdx=math.max(1,math.min(#ids,idx+delta))
    selectIsland(ids[nextIdx])
end
local function travel()
    if selected==current then return end
    local ok,why=onTravel(selected)
    if ok then Map.Close() else notice=why end
end
function Map.Key(key)
    if key==KEY_M or key==KEY_ESCAPE then dismiss()
    elseif progress()<1 or closing then return
    elseif key==KEY_LEFT or key==KEY_A then selectNext(-1)
    elseif key==KEY_RIGHT or key==KEY_D then selectNext(1)
    elseif key==KEY_RETURN or key==KEY_SPACE then travel() end
end
local function target(x,y,W,H)
    if y>=0 and y<33 and x>W-66 and x<W then return 'close' end
    if y>=H-52 and y<=H-26 then
        if x>=W-90 and x<=W-18 and y>=H-50 and y<=H-28 then return 'travel' end
        for i,id in ipairs(ids) do
            local bx=16+(i-1)*62
            if x>=bx and x<=bx+58 then return id end
        end
    end
    if x>=13 and x<W-13 and y>=34 and y<H-54 then return 'chart' end
end
local function rebaseTouches()
    local x,y=touchCenter()
    touchPan=x and {x=x,y=y}
    for _,p in pairs(pointers) do
        p.startX,p.startY=p.x,p.y
        p.drag=false
        p.noTap=true
    end
    pointed=nil
end
function Map.Down(id,x,y,mode)
    if pointers[id] or closing or progress()<1 or (mode~='touch' and touchCount>0) then return end
    local u,v,W,H,density=screenPoint(x,y)
    local t=target(u,v,W,H)
    if mode=='touch' then
        applyTouchPan()
        if touchCount==0 then Map.CancelPointers() end
        touchMode=true
        touchCount=touchCount+1
    elseif not t then return end
    local p={x=x,y=y,startX=x,startY=y,target=t,mode=mode}
    pointers[id]=p
    if mode=='touch' and touchCount>1 then
        rebaseTouches()
    elseif t=='chart' then
        local ox,oy,k=frame(W,H,density)
        p.island=Model.Pick(view,(u-ox)/k,(v-oy)/k)
        pointed=p.island
    end
end
function Map.Move(id,x,y)
    local p=pointers[id];if not p then return end
    local dx,dy=x-p.x,y-p.y
    p.x,p.y=x,y
    if p.mode=='touch' and touchCount>1 then return end
    if not p.drag then
        dx,dy=x-p.startX,y-p.startY
        if p.mode=='touch' then
            if not Map.TouchMoved(dx,dy) then return end
        elseif dx*dx+dy*dy<25 then return end
        p.drag=true
        view.targetYaw=nil
        view.targetPanX=nil
    end
    pointed=nil
    if p.target~='chart' then return end
    local _,_,k,W,H=metrics()
    if p.mode=='pan' then
        view.targetYaw=nil
        pan(dx/k,dy/k,W,H)
    else
        view.yaw=(view.yaw+dx/k*.018)%(math.pi*2)
        view.pitch=clamp(view.pitch+dy/k*.012,.24,.96)
    end
end
function Map.Up(id,x,y)
    local p=pointers[id];if not p then return end
    if x then Map.Move(id,x,y) else x,y=p.x,p.y end
    if p.mode=='touch' then applyTouchPan() end
    pointers[id]=nil
    if p.mode=='touch' then
        touchCount=touchCount-1
        rebaseTouches()
    end
    pointed=nil
    if p.drag or p.noTap or p.mode=='pan' then return end
    local u,v,W,H,density=screenPoint(x,y)
    local t=target(u,v,W,H);if t~=p.target then return end
    if t=='close' then dismiss()
    elseif t=='chart' then
        local ox,oy,k=frame(W,H,density)
        local hit=Model.Pick(view,(u-ox)/k,(v-oy)/k)
        if hit and hit==p.island then selectIsland(hit) end
    elseif t=='travel' then travel()
    else selectIsland(t) end
end
return Map
