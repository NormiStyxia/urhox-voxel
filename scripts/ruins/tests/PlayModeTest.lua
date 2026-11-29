-- Exercise the normal entry and a disposable arena against the same live host.
local Arena=require('debug.EnemyArena')
local UI=require('urhox-libs/UI')
local Menu=require('ui.SettingsMenu')
local models={'WoodSpirit','NestWeaver','RockColossus','RuinConstruct','TimeWraith','MossBeetle','StoneSentry','StoneBeast'}
local step,selected=0,0
local original,enemy
local function check()
    local g=RUINS
    if not g or step<0 then return end
    if step==0 then
        local p=g.nomiCtl:Position()
        V.assert(math.abs(p.z+64)<.5 and math.abs(p.x)<.5,'south gate spawn')
        V.assert(not g.scene:GetChild('TrainingStation',true),'no training station')
        local spawner=g.combat.enemies
        local expected={stone_beast=true,wood_spirit=true,nest_weaver=true,rock_colossus=true,ruin_construct=true,time_wraith=true}
        for _,actor in ipairs(spawner:GetEnemies()) do
            V.assert(expected[actor.kind]==true,'unexpected or repeated mainline enemy: '..tostring(actor.kind))
            expected[actor.kind]=nil
        end
        V.assert(next(expected)==nil,'mainline enemy missing: '..tostring(next(expected)))
        local boss=spawner.boss
        V.assert(boss and boss.kind=='stone_beast' and math.abs(boss.home.x-10)<.001
            and math.abs(boss.home.z-27.255)<.001,'stone beast retains its arena')
        V.assert(g.rig.root.enabled and not g.dragonAwake and g.ride.locked and not g.ride:Mount(),'sleeping dragon')
        V.assert(not g.companion.position and not g.companion.pending,'no early follower')
        original={viewport=renderer:GetViewport(0),root=UI.GetRoot(),p=p,hp=g.combat.moves.hp,
            roster=g.combat.enemies:GetEnemies(),ore=g.combat.moves.rig.config.progress.ore,sand=g.combat.moves.rig.config.progress.sand,
            imprints=g.combat.moves.rig.config.progress.imprintDrops}
        Menu.Open()
        local ok,err=Arena.Enter(g)
        if not ok and err=='开发模式已关闭' then
            V.assert(not Arena.IsActive() and g.scene.updateEnabled and renderer:GetViewport(0)==original.viewport,'release gate preserves exploration')
            Menu.Close()
            step=3
            return
        end
        V.assert(ok,'enter arena '..tostring(err))
        local view=renderer:GetViewport(0)
        V.assert(view.scene~=g.scene and view.camera~=original.viewport.camera and
            view.scene:GetComponent('VoxelPhysicsWorld')~=g.world and not g.scene.updateEnabled,'separate scene, camera and physics')
        V.assert(Arena.Enter(g) and renderer:GetViewport(0)==view,'repeat enter reuses session')
        V.assert(Menu.IsOpen() and g.settingsLayer.parent==UI.GetRoot(),'menu follows the arena')
        Menu.Close()
        -- A formal attack handler would try to read event data. During the arena
        -- it must return before reading even the first field.
        Ruins_HandleMouseDown(nil,nil)
        Ruins_HandleKeyDown(nil,nil)
        Ruins_HandleEnemyAttackCue(nil,nil)
        step=1
    elseif step==1 then
        if Menu.IsBlocked() then return end
        if enemy then V.assert(enemy.selected,'arena scheduler ticked '..models[selected]) end
        if selected<#models then
            selected=selected+1
            enemy=Arena.Spawn(models[selected])
            V.assert(enemy and enemy.active,'spawn '..models[selected])
        else
            local result=enemy:ApplyHit({dmg=99999,part='head',kind='arrow',dir=Vector3.FORWARD})
            V.assert(result.killed and enemy.dead,'test kill')
            V.assert(Arena.Clear() and Arena.Clear() and not enemy.particles,'clear releases actor')
            V.assert(Arena.Leave() and not Arena.IsActive(),'leave')
            step=2
        end
    elseif step==2 then
        V.assert(g.settingsLayer.parent==original.root and renderer:GetViewport(0)==original.viewport and UI.GetRoot()==original.root and g.scene.updateEnabled,'restore viewport, HUD and simulation')
        V.assert(g.combat.moves.hp==original.hp and g.combat.enemies:GetEnemies()==original.roster and
            (g.nomiCtl:Position()-original.p):Length()<.5 and g.combat.moves.rig.config.progress.ore==original.ore and
            g.combat.moves.rig.config.progress.sand==original.sand and g.combat.moves.rig.config.progress.imprintDrops==original.imprints,'explorer, encounters and rewards preserved')
        V.assert(Arena.Enter(g) and Arena.Spawn('wood_spirit') and Arena.Leave() and not Arena.Leave(),'second visit and idempotent exit')
        step=3
    else
        local puzzles=g.puzzles
        V.assert(not puzzles.steles[1]:Rewind(),'stele locked before key')
        puzzles.UpdateKey(0,puzzles.KEY_POS)
        V.assert(puzzles.steps.key,'time key collected')
        for _,stele in ipairs(puzzles.steles) do
            V.assert(stele:Rewind(),'stele rewind')
            stele:UpdateRewind(stele.rewindLen+1)
        end
        V.assert(puzzles.steps.awake and g.dragonAwake and not g.ride.locked,'four steles unlock riding')
        step=-1
        V.finish()
    end
end
local frameBudget=20000
for frame=10,frameBudget-10,10 do V.atFrame(frame,check) end
V.atFrame(frameBudget,function() V.assert(step==-1,'completed scene checks'); V.finish() end)
