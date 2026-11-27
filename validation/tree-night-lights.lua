-- 神木夜灯：进入苍翠神木、锁定 22 点，检查灯具、点光预算与草坪萤火虫。
local V = _G['V']
local function game() return rawget(_G, 'RUINS') end
V.atFrame(8300, function()
    local g = game()
    V.assert(g ~= nil, 'RUINS ready')
    if not g then return end
    local ok, why = g.TravelToRegion('tree')
    V.assert(ok, 'travel tree: ' .. tostring(why))
    g.dayNight.lockHour = 22
    g.dayNight:SetHour(22)
end)
V.atFrame(8700, function()
    local g = game()
    if not g then return end
    local island = g.treeIsland
    V.assert(island ~= nil and island.warm ~= nil, 'tree warm lights built')
    if not island or not island.warm then return end
    local w = island.warm
    local lit, on, permanent = 0, 0, 0
    for _, l in ipairs(w.lamps) do
        if l.permanent then
            permanent = permanent + 1
            V.assert(l.light.enabled and l.light.brightness > 0, "permanent light on")
        end
        if l.lit then lit = lit + 1 end
        if l.light.enabled and l.light.brightness > 0 then on = on + 1 end
    end
    print(('[TreeNight] lamps=%d lit=%d on=%d budget=%d amber=%d hooks=%d flies=%s'):format(#w.lamps, lit, on, w.lightBudget,
        #island.amber, #island.canopyHooks, tostring(island.flies and island.flies.count)))
    V.assert(#w.lamps >= 40, 'lamp count')
    V.assert(permanent == 8 and lit == permanent + w.lightBudget, 'core and exterior budget assigned')
    V.assert(on > 0 and on <= permanent + w.lightBudget, 'lights on within budget')
    V.assert(island.flies == nil or (island.flies.node ~= nil and island.flies.node.enabled), 'fireflies visible')
end)
