local UI = require('urhox-libs/UI')
local Draw = require('ui.PixelDraw')
local Touch = require('ui.TouchInput')
local Kit = require('ui.HudKit')
local Visibility=require('ui.HudVisibility')
local M = {}

local active, item, caption, point, action
local treePoint,treeCaption
local bounds={x=0,y=0,w=0,h=0}

function M.Clear()
    active,item,caption,point,action=nil,nil,nil,nil,nil
    treePoint,treeCaption=nil,nil
end

function M.Set(candidate,material,verb,anchor,camera,cameraNode)
    if not active or active.id~=candidate.id or active.count~=candidate.count then
        item=material
        caption=candidate.name and (candidate.source=='cache' or not candidate.count) and candidate.name or ('%s ×%d'):format(material.name,candidate.count)
    end
    active,action=candidate,verb
    if not anchor then point,treePoint=nil,nil;return end
    local delta=anchor-cameraNode.worldPosition
    point=delta:DotProduct(cameraNode.worldDirection)>.1 and camera:WorldToScreenPoint(anchor) or nil
end

function M.SetTree(anchor,remaining,cooldown,camera,cameraNode)
    treePoint=nil
    if not anchor or (anchor-cameraNode.worldPosition):DotProduct(cameraNode.worldDirection)<=.1 then return end
    local screen=camera:WorldToScreenPoint(anchor)
    if screen.x<0 or screen.x>1 or screen.y<0 or screen.y>1 then return end
    treePoint=screen
    if remaining>0 then
        treeCaption=('可采集 %d  ·  挥剑'):format(remaining)
    else
        treeCaption=('恢复中 %02d:%02d:%02d'):format(cooldown//3600,cooldown//60%60,cooldown%60)
    end
end

local function Layout()
    local width,height,safe=Draw.Metrics()
    local touch=Touch.IsEnabled()
    local w=math.min(touch and 224 or 212,width-safe.left-safe.right-12)
    local h=touch and 46 or 34
    if active and active.houseStage~=nil then
        w=math.min(238,width-safe.left-safe.right-12)
        h=touch and 52 or 42
    end
    local left,right=safe.left+6,width-safe.right-6-w
    local top,bottom=safe.top+6,height-safe.bottom-6-h
    if touch then
        -- Keep the interaction chip clear of the movement and attack controls.
        left,right=math.max(left,width*.29),math.min(right,width*.71-w)
        if right<left then left,right=(width-w)*.5,(width-w)*.5 end
        top,bottom=math.max(top,height*.24),math.min(bottom,height*.63-h)
    end
    local x=point and point.x*width or width*.5
    local y=point and point.y*height-h-12 or height*.57-h
    bounds.x=Draw.Snap(math.max(left,math.min(right,x-w*.5)))
    bounds.y=Draw.Snap(math.max(top,math.min(bottom,y)))
    bounds.w,bounds.h=w,h
    return bounds
end

function M.Hit(x,y)
    if not active or not Touch.IsEnabled() or Visibility.Hidden('MaterialPrompt') then return nil end
    local b=Layout()
    if x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h then return active end
end

local Layer=UI.Panel:Extend('RuinsMaterialPrompt')
function Layer:Render(vg)
    if not (active or treePoint) or Visibility.Hidden('MaterialPrompt') or not self.available() then return end
    local b=active and Layout()
    Kit.Begin(vg)
    local touch=Touch.IsEnabled()
    if b and b.w>=116 then
        local x,y,w,h=b.x,b.y,b.w,b.h
        -- 交互胶囊：玻璃底 + 左侧物品宝石框 + 右侧动作键帽
        Kit.Glass(vg,x,y,w,h,h*.5,1,active.houseStage~=nil and Kit.C.goldHi or Kit.C.gold,.6)
        local ir=h*.5-4
        local icx,icy=x+h*.5,y+h*.5
        Kit.Circle(vg,icx,icy,ir,Kit.C.ink,.75)
        Kit.Ring(vg,icx,icy,ir,1.2,Kit.C.gold,.8)
        Draw.ImagePixels(vg,item.icon,icx-10,icy-10)
        Kit.Text(vg,caption,x+h+4,y+h*.5,12.5,Kit.C.ivory,NVG_ALIGN_LEFT,1,'sans',1)
        if touch and active.houseStage~=nil then
            Kit.Round(vg,x+w-64,y+7,56,h-14,6,Kit.C.goldHi,.96)
            Kit.Text(vg,action,x+w-36,y+h*.5,15,Kit.C.ink,NVG_ALIGN_CENTER,1,'sans')
        elseif touch then
            Kit.Text(vg,action,x+w-14,y+h*.5,12.5,Kit.C.goldHi,NVG_ALIGN_RIGHT,1,'serif',1)
        else
            local kh=17
            local aw=Kit.TextWidth(vg,action,12,'sans')
            Kit.Text(vg,action,x+w-12,y+h*.5,12,Kit.C.goldHi,NVG_ALIGN_RIGHT,1,'sans',1)
            local kw=Kit.Keycap(vg,'F',0,0,kh,1,nil,true)
            Kit.Keycap(vg,'F',x+w-12-aw-6-kw,y+h*.5,kh,1,Kit.C.gold)
        end
    end
    if treePoint then
        local width,height,safe=Draw.Metrics()
        local w,h=150,24
        local x=math.max(safe.left+6,math.min(width-safe.right-w-6,treePoint.x*width-w*.5))
        local y=math.max(safe.top+6,math.min(height-safe.bottom-h-6,treePoint.y*height-h))
        if b and x<b.x+b.w and x+w>b.x and y<b.y+b.h and y+h>b.y then
            y=b.y-h-5
            if y<safe.top+6 then y=b.y+b.h+5 end
        end
        Kit.Glass(vg,x,y,w,h,h*.5,.95,Kit.C.gold,.45)
        Kit.Text(vg,treeCaption,x+w*.5,y+h*.5,11.5,Kit.C.ivory,NVG_ALIGN_CENTER,1,'sans',1)
    end
    Kit.Finish(vg)
end

function M.Attach(root,available)
    M.Clear()
    local layer=Layer{position='absolute',left=0,top=0,width='100%',height='100%',pointerEvents='none'}
    layer.available=available
    root:AddChild(layer)
end

return M
