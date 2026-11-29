-- Maker preview validate --validate-test ruins/tests/TreeIslandBurningTest.lua
-- Exercise native light, palette, particles and the real exposure / HP paths
-- without waiting for the unrelated ruins encounters to finish generating.
local V = _G['V']
V.atFrame(5,function()
    local tree=require('ruins.TreeIsland')
    local vox=require('ruins.TreeIslandVoxels')
    local moves=require('combat.CombatMoves')
    local scene=Scene()
    scene:CreateComponent('Octree')
    local world=scene:CreateComponent('VoxelPhysicsWorld')
    local z=scene:CreateComponent('Zone')
    z.volumetricFogEnabled,z.volumetricFogDensity,z.volumetricFogViewDistance=false,.001,82
    local leaves=Material:new()
    V.assert(leaves:SetSurfaceShader('Shaders/BLGL/HomeTreeLeaves.shader'),'canopy shader loaded')
    local feet=tree.origin+Vector3(0,2,-28)
    local player={hp=100,o={position=function() return feet end},Sound=function() end}
    local heat,clues,line=0,0,''
    local ctx={world=world,bank=vox.setupPalette(world),leaves=leaves,origin=tree.origin,
        contains=tree.Contains,setBurningWood=vox.SetBurningWood,onHeat=function(a) heat=a end,
        onDamage=function(n) moves.ApplyHeat(player,n) end,onClue=function(text) clues,line=clues+1,text end}
    local fire=tree.Burning
    fire.Init(scene,ctx)
    local lamp=scene:GetChild('InnRootFire',true)
    local light=lamp:GetComponent('Light')
    V.assert(tree.IsBurning() and light.enabled and #scene:GetComponents('Light',true)==1,'one root fire')
    V.assert((lamp.worldPosition-tree.origin-Vector3(0,12,-9)):Length()<.01 and lamp.worldDirection.y>.9,'uplight at roots')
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
    V.assert(z.volumetricFogEnabled and math.abs(z.volumetricFogDensity-.003)<1e-6 and z.volumetricFogViewDistance==300,'fire fog')
    fire.Update(1.9,feet); V.assert(clues==0,'no early clue')
    fire.Update(.11,feet); V.assert(clues==1 and ctx.fireClue and line:find('西南方',1,true)~=nil,'5s clue')
    fire.Update(20,Vector3.ZERO); V.assert(heat==0,'leave resets overlay')
    fire.Update(2,feet); V.assert(player.hp==96,'exit clears exposure, no catch-up')
    tree.SetBurning(false); fire.Update(12,feet)
    V.assert(not light.enabled and player.hp==96 and heat==0,'off clears heat and damage')
    V.assert(not z.volumetricFogEnabled and math.abs(z.volumetricFogDensity-.001)<1e-6 and z.volumetricFogViewDistance==82,'restore sky')
    tree.SetBurning(true); fire.Update(5,feet)
    V.assert(clues==1 and #scene:GetComponents('Light',true)==1,'toggle reuses light and clue')
    fire.Dispose(); fire.Dispose()
    V.assert(not scene:GetChild('InnRootFire',true) and heat==0,'idempotent cleanup')
    scene:Dispose(); V.finish()
end)
