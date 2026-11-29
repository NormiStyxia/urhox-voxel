-- Maker preview validate --validate-test ruins/tests/TreeIslandBurningTest.lua
-- Exercise native light, palette, particles and the real exposure / HP paths
-- without waiting for the unrelated ruins encounters to finish generating.
local V = _G['V']
V.atFrame(5,function()
    local tree=require('ruins.TreeIsland')
    local moves=require('combat.CombatMoves')
    local scene=Scene()
    scene:CreateComponent('Octree')
    local z=scene:CreateComponent('Zone')
    z.volumetricFogEnabled,z.volumetricFogDensity,z.volumetricFogViewDistance=false,.001,82
    local leaves=Material:new()
    V.assert(leaves:SetSurfaceShader('Shaders/BLGL/HomeTreeLeaves.shader'),'canopy shader loaded')
    local feet=tree.origin+Vector3(0,2,-28)
    local player={hp=100,o={position=function() return feet end},Sound=function() end}
    local heat,clues,line=0,0,''
    local ctx={origin=tree.origin,
        contains=tree.Contains,onHeat=function(a) heat=a end,
        onDamage=function(n) moves.ApplyHeat(player,n) end,onClue=function(text) clues,line=clues+1,text end}
    local fire=tree.Burning
    fire.Init(scene,ctx)
    local root=scene:GetChild('TreeIslandFire')
    local lights=root:GetComponents('Light',true)
    local names={'WestFork','EastFork','WestWing','SouthFan','EastWing','NorthFan','GoldShoulder','Summit','Terrace'}
    for _,name in ipairs(names) do
        local anchor=root:GetChild('Fire_'..name)
        local inst=anchor and anchor:GetComponent('CascadeParticleSystemInstance',true)
        V.assert(anchor and anchor.enabled and (inst~=nil or rawget(_G, 'graphics')==nil or not graphics:IsInitialized()),
            'active ForgeFire at '..name)
    end
    V.assert(tree.IsBurning() and #lights==5,'five local firelights')
    for _,light in ipairs(lights) do
        V.assert(light.enabled and light.lightType==LIGHT_POINT and light.range>=6 and light.range<=12
            and light.brightness<2 and not light.affectVolumetricFog,'short-range surface light')
    end
    fire.Update(2.5,feet); fire.Update(.125,feet); fire.Update(.125,feet+Vector3(.5,0,0))
    V.assert(player.hp==100,'no early damage')
    local bb=scene:GetChild('FlameEmbers',true):GetComponent('BillboardSet')
    local trailing=false
    for i=0,bb.numBillboards-1 do
        local b=bb:GetBillboard(i)
        if b.enabled and b.position.x<feet.x+.5 then trailing=true end
    end
    V.assert(bb.numBillboards==16 and trailing,'capped world-space ember trail')
    fire.Update(.25,feet); V.assert(player.hp==96 and heat>=.25 and heat<=.35,'3s / 4 HP and heat pulse')
    V.assert(not z.volumetricFogEnabled and math.abs(z.volumetricFogDensity-.001)<1e-6
        and z.volumetricFogViewDistance==82,'fire preserves scene atmosphere')
    local crown=root:GetChild('CrownFlameEmbers'):GetComponent('BillboardSet')
    local high=false
    for i=0,crown.numBillboards-1 do
        local spark=crown:GetBillboard(i)
        if spark.enabled and spark.position.y>tree.origin.y+38 then high=true end
    end
    V.assert(high,'embers above crown')
    fire.Update(1.9,feet); V.assert(clues==0,'no early clue')
    fire.Update(.11,feet); V.assert(clues==1 and ctx.fireClue and line:find('遗迹的另一侧',1,true)~=nil,'5s clue')
    fire.Update(20,Vector3.ZERO,nil,true)
    V.assert(heat==0 and not lights[1].enabled and not root:GetChild('Fire_Terrace').enabled,'off-island fire sleeps and clears heat')
    fire.Update(2,feet); V.assert(player.hp==96,'exit clears exposure, no catch-up')
    V.assert(lights[1].enabled and root:GetChild('Fire_Terrace').enabled and tree.IsBurning(),'return resumes the same fire')
    tree.SetBurning(false); fire.Update(12,feet)
    V.assert(not lights[1].enabled and not root:GetChild('Fire_Terrace').enabled and player.hp==96 and heat==0,'off clears heat and damage')
    for i=0,crown.numBillboards-1 do
        V.assert(not crown:GetBillboard(i).enabled,'crown embers clear when extinguished')
    end
    tree.SetBurning(true); fire.Update(5,feet)
    V.assert(clues==1 and #root:GetComponents('Light',true)==5 and root:GetChild('Fire_Terrace').enabled,'toggle reuses light and clue')
    fire.Dispose(); fire.Dispose()
    V.assert(not scene:GetChild('TreeIslandFire') and heat==0,'idempotent cleanup')
    scene:Dispose(); V.finish()
end)
