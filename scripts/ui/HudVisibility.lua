-- The gameplay HUD has several independently rendered layers. The forge's visual
-- cover ends before its input release latch, so keep those two queries distinct.
local H={}
local forgeReader,companionReader
local logged={}

function H.SetForgeVisibility(reader) forgeReader=reader end
function H.SetCompanionVisibility(reader) companionReader=reader end

function H.CompanionOwnsHUD()
    return companionReader and companionReader() or false
end

function H.ForgeHidden(layer)
    local forge=package.loaded['ui.ForgePanel']
    local hidden=rawget(_G,'FORGE_HUD_HIDDEN')==true
        or (forgeReader and forgeReader()==true)
        or (type(forge)=='table' and forge.HudHidden and forge.HudHidden()==true)
    if hidden and not logged[layer] then
        print('HUD: hidden by forge (layer='..layer..')')
        logged[layer]=true
    elseif not hidden and not (type(forge)=='table' and forge.IsOpen and forge.IsOpen()) then
        logged[layer]=nil
    end
    return hidden
end

function H.Hidden(layer)
    return H.CompanionOwnsHUD() or H.ForgeHidden(layer)
end

return H
