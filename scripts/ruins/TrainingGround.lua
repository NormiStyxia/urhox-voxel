-- Development-only court. RuinsScene supplies the player's combat and interaction
-- ports after startup. All station callbacks expire when the scene stops.
local Station = require('ruins.TrainingStation')
local Terrain = require('ruins.RuinsTerrain')
local HUD = require('ui.CombatHUD')
local Ground = {spawn=Vector3(0,.35,-3.05)}
local altar = Vector3(0,.5,0)
local host, station, releasing

function Ground.objective(stage)
    if stage=='gate' or stage=='awake' then
        return stage=='awake' and '四座时之碑已复原' or '遗迹训练场',
            '靠近中央木桩选择训练对手，或前往南门探索遗迹。'
    end
end

function Ground.prepareDragon(scene)
    scene.rig.root:SetDeepEnabled(false)
    scene.ride.locked=false
    scene.dragonAwake,scene.roared,scene.spread,scene.settled=true,true,true,true
    scene.wakeT,scene.sleepK=11,0
end

function Ground.startCompanion(companion,yaw)
    local floor=companion:FollowPoint()
    -- Physics can publish the first floor hit one frame after the court appears.
    companion:Appear(floor or Vector3(Ground.spawn.x+.5,0,Ground.spawn.z-2),yaw)
    companion.pending=floor==nil
end

function Ground.blocked()
    return releasing or (station and station:IsOpen()) or false
end

function Ground.near()
    if not station or not host.available() then return false end
    local p=host.position()
    local dx,dz=p.x-altar.x,p.z-altar.z
    return dx*dx+dz*dz<=3.2^2 and math.abs(p.y-altar.y)<1.3
end

local function selectOpponent(model)
    if not Ground.near() then return end
    -- Side clearings avoid the raised altar and the colossus footprint.
    local x,z=host.position().x>0 and -7 or 7,-2
    local y=Terrain.GroundHeight(x,z)
    if not y or not Terrain.HasGround(x,z,2) or not Terrain.IsSafeGround(x,y,z) then
        HUD.Say('训练落点不可用',1.5)
        return
    end
    host.clearAttacks()
    host.enemies:SpawnTraining(model,Vector3(x,y,z))
end

local function clear()
    host.clearAttacks()
    host.enemies:ClearTraining()
end

function Ground.attach(scene,ports)
    host=ports
    station=Station.New(scene,altar,selectOpponent,clear)
    station.onOpenChanged=function(open)
        releasing=not open
        host.modalChanged(open)
    end
    station:SetNear(Ground.near())
    return station
end

function Ground.leave()
    if station then station:SetNear(false); clear() end
end

function Ground.completed(drop)
    HUD.Say(drop and '训练完成，靠近拾取素材' or '训练完成，可回木桩再选对手',1.6)
end

function Ground.update()
    if not station then return false end
    station:SetNear(Ground.near() and not host.followerHasPriority()
        and (station:IsOpen() or not host.nearestResource()))
    if station:IsOpen() then return true end
    if not releasing then return false end
    -- Consume the dismissal gesture through its last key/button release.
    if input.numTouches==0 and not input:GetMouseButtonDown(MOUSEB_LEFT) and not input:GetMouseButtonDown(MOUSEB_RIGHT)
        and not input:GetKeyDown(KEY_F) and not input:GetKeyDown(KEY_E) and not input:GetKeyDown(KEY_ESCAPE) then
        local held=false
        for key=KEY_1,KEY_5 do if input:GetKeyDown(key) then held=true end end
        if not held then releasing=false end
    end
    return true
end

function Ground.stop()
    if station then station:Destroy() end
    station,host,releasing=nil,nil,false
end

return Ground
