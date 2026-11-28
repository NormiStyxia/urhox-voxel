-- Run through ruins_main.lua with each value of Development.trainingGround.
local training=require('ruins.Development').trainingGround
local HUD=require('ruins.RuinsHUD')
local ready=false
local pendingKeys
local debugKeys={KEY_F2,KEY_F3,KEY_F5,KEY_F6,KEY_F7,KEY_F8,KEY_F9,KEY_F11,KEY_5}
local function check()
    local game=RUINS
    if pendingKeys then
        for _,key in ipairs(debugKeys) do V.assert(game.fakePress[key], 'test key ignored '..key) end
        V.assert(not game.scene:GetChild('CombatTrainingDummy',true),'test keys cannot create a dummy')
        game.fake,game.fakePress=nil,nil
        pendingKeys=false
        V.finish()
        return
    end
    if ready or not game then return end
    ready=true
    local enemies=game.combat.enemies
    local p=game.nomiCtl:Position()
    local station=game.scene:GetChild('TrainingStation',true)
    V.assert(game.region=='ruins','player starts in ruins')
    if training then
        V.assert(math.abs(p.z+3.05)<.5,'player starts by the central altar')
        V.assert(station~=nil and game.trainingStation~=nil,'training post exists')
        V.assert(#enemies:GetEnemies()==0 and enemies.training,'empty training roster')
        V.assert(game.dragonAwake and not game.ride.locked and not game.rig.root.enabled,'training companion replaces the dragon')
        V.assert(game.companion.position~=nil or game.companion.pending,'companion appeared or scheduled')
        local post=game.trainingStation
        post:SetNear(true)
        V.assert(post:Interact(),'training selector opens')
        post:HandleKey(KEY_1,false)
        V.assert(#enemies:GetEnemies()==1,'selection creates one opponent')
        post.onClear()
        V.assert(#enemies:GetEnemies()==0,'clear returns to empty arena')
    else
        V.assert(math.abs(p.z+64)<.5 and math.abs(p.x)<.5,'player starts at the south gate')
        V.assert(not station and not game.trainingStation,'no training post or input owner')
        V.assert(not package.loaded['ruins.TrainingGround'] and not package.loaded['ruins.TrainingStation']
            and not package.loaded['combat.CombatTest'],'development modules unloaded')
        V.assert(not enemies.training and enemies.boss~=nil and enemies.modelEncounterEnabled and #enemies:GetEnemies()>5,'boss and ordinary encounters')
        V.assert(game.rig.root.enabled and not game.dragonAwake and game.ride.locked,'sleeping dragon visible at startup')
        V.assert(not game.companion.position and not game.companion.pending,'no early human companion')
        V.assert(game.ride:Mount()==false,'mount locked before puzzle')
        V.assert(not table.concat(HUD.HelpLines('explore')):find('木桩'),'exploration help has no training controls')
        local puzzles=game.puzzles
        V.assert(not puzzles.steles[1]:Rewind(),'stele locked before key')
        puzzles.UpdateKey(0,puzzles.KEY_POS)
        V.assert(puzzles.steps.key,'proximity collects the time key')
        for i,stele in ipairs(puzzles.steles) do
            V.assert(stele:Rewind(),'unlocked stele '..i)
            stele:UpdateRewind(stele.rewindLen+1)
        end
        V.assert(puzzles.steps.awake and game.dragonAwake and not game.ride.locked,'four restored steles awaken dragon')
        game.fake,game.fakePress={},{}
        for _,key in ipairs(debugKeys) do game.fakePress[key]=true end
        pendingKeys=true
        return
    end
    V.finish()
end
-- Allow for the sliced terrain build and Web shader warmup before the HUD binds input.
local frameBudget=20000
for frame=10,frameBudget-10,10 do V.atFrame(frame,check) end
V.atFrame(frameBudget,function() V.assert(ready and not pendingKeys,'mode checks finished within frame budget'); V.finish() end)
