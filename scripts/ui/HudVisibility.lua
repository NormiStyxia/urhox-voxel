-- HUD 可见性的共享判断（伙伴抽屉等浮层使用）。只读 package.loaded，不 require 其他面板，避免循环依赖。
local M={}
local logged={}
--- 锻造库打开时隐藏 HUD 层；与 RuinsHUD / CombatHUD / TouchControls 的判断一致。
---@param layer string 仅用于首次隐藏时的日志
function M.ForgeHidden(layer)
    local forge=package.loaded['ui.ForgePanel']
    local hidden=rawget(_G,'FORGE_HUD_HIDDEN')==true
        or (type(forge)=='table' and forge.HudHidden and forge.HudHidden()==true)
    local key=layer or 'HUD'
    if hidden then
        if not logged[key] then print('HUD: hidden by forge (layer='..key..')');logged[key]=true end
    elseif not (type(forge)=='table' and forge.IsOpen and forge.IsOpen()) then logged[key]=false end
    return hidden
end
--- 有其他全屏界面接管画面时（地图、设置/背包、武器轮盘、锻造），伙伴入口提示不再显示。
function M.CompanionOwnsHUD()
    if M.ForgeHidden('CompanionEntry') then return true end
    local map=package.loaded['ui.WorldMap']
    if type(map)=='table' and map.IsOpen and map.IsOpen() then return true end
    local settings=package.loaded['ui.SettingsMenu']
    if type(settings)=='table' and settings.IsBlocked and settings.IsBlocked() then return true end
    local wheel=package.loaded['ui.WeaponWheel']
    if type(wheel)=='table' and wheel.IsOpen and wheel.IsOpen() then return true end
    local hud=package.loaded['ruins.RuinsHUD']
    if type(hud)=='table' and hud.house and hud.house.open then return true end
    return false
end
return M
