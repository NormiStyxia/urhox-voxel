-- 只由 -validate-test=ruins/tests/RockFxView.lua 加载：岩甲巨兽的两招、受击和死亡各截一组图。
-- 机位是独立相机，不动游戏相机。截图写入当前工作目录 rockfx_<阶段>_<帧>.png。读的是 dist，改完先构建。
local V = _G["V"]
local S = require('combat.enemies.EnemyBase').State
local frame, armedAt = 0, nil
local enemy, cam, camNode
local pending = nil
local target = Vector3(0, 0, 0)
local stage, stageAt = '', 0
-- 相对巨兽的机位：右、上、前（沿它的朝向），看向前方多远
local VIEWS = {
    slam = { 5.6, 4.8, 3.4, 3.4, .2 },       -- 侧上方俯看整条裂地带
    slam_low = { 1.6, 2.3, 10.2, 2.6, .9 },  -- 玩家视角：站在尽头往回看
    sweep = { 1.2, 5.2, 6.4, 1.2, .2 },
    hit = { 3.4, 2.4, 4.2, 0, 2.0 },
    death = { 5.0, 2.6, 4.4, 0, 1.0 },
}
local function view(name)
    local v = VIEWS[name]
    local p = enemy.position
    local fx, fz = enemy.fx, enemy.fz
    local rx, rz = fz, -fx
    camNode.worldPosition = Vector3(p.x + rx * v[1] + fx * v[3], p.y + v[2], p.z + rz * v[1] + fz * v[3])
    camNode:LookAt(Vector3(p.x + fx * v[4], p.y + v[5], p.z + fz * v[4]))
end
local function begin(name, attackIndex, viewName)
    stage, stageAt = name, frame
    enemy:Reset(); enemy:SetActive(true)
    enemy.aggro = true
    enemy:Face(target)
    if attackIndex then
        enemy.attackIndex = attackIndex - 1
        enemy:StartAttack()
    end
    view(viewName or name)
    if attackIndex == 2 then
        for i, sec in ipairs(enemy.fault.sections) do
            print(string.format("RockFxView: section %d valid=%s ground=%.3f surface=%.3f", i, tostring(sec.valid), sec.y, sec.surface or -99))
        end
    end
    print(string.format("RockFxView: stage %s at frame %d state=%s", name, frame, tostring(enemy.state)))
end
local function shoot(every)
    local f = frame - stageAt
    if f % every == 0 then pending = string.format("%s_%03d", stage, f) end
end
local function arm()
    local game = _G["RUINS"]
    if armedAt or not (game and game.combat and game.nomiCtl and game.combat.enemies) then return end
    armedAt = true
    local spawner = game.combat.enemies
    local p = game.nomiCtl.node.worldPosition
    target = Vector3(p.x, p.y, p.z)
    local x, z = 7, -2
    local y = require('ruins.RuinsTerrain').GroundHeight(x, z) or 0
    enemy = spawner:SpawnTraining('RockColossus', Vector3(x, y or 0, z))
    camNode = game.scene:CreateChild("RockFxCamera")
    cam = camNode:CreateComponent("Camera") --[[@as Camera]]
    cam.fov = 40
    local update = spawner.Update
    ---@param self any
    spawner.Update = function(self, dt, playerPos)
        frame = frame + 1
        if pending then
            local image = Image()
            if graphics:TakeScreenShot(image) then image:SavePNG("rockfx_" .. pending .. ".png") end
            pending = nil
        end
        if frame == 2 then
            renderer:GetViewport(0):SetCamera(cam)
            -- 站在第三段上，裂地一定命中；位置只用来给巨兽定朝向
            target = Vector3(enemy.position.x - 3.4, enemy.position.y, enemy.position.z)
            begin('slam', 2)
        end
        if stage == 'slam' then
            shoot(4)
            if frame - stageAt == 150 then begin('slam_low', 2) end
        elseif stage == 'slam_low' then
            shoot(4)
            if frame - stageAt == 150 then
                target = Vector3(enemy.position.x - 1.8, enemy.position.y, enemy.position.z)
                begin('sweep', 1)
            end
        elseif stage == 'sweep' then
            shoot(3)
            if frame - stageAt == 96 then begin('hit', nil) end
        elseif stage == 'hit' then
            local f = frame - stageAt
            local dir = Vector3(-enemy.fx, 0, -enemy.fz)
            if f == 6 then enemy:ApplyHit({ dmg = 4, part = 'torso', dir = dir, tier = 'light', weapon = 'sword' }) end
            if f == 30 then enemy:ApplyHit({ dmg = 6, part = 'fist_r', dir = dir, tier = 'heavy', heavy = true, weapon = 'sword' }) end
            if f == 54 then enemy:ApplyHit({ dmg = 4, part = 'crystal', dir = dir, kind = 'arrow', weapon = 'bow', full = true }) end
            if (f >= 6 and f <= 20) or (f >= 30 and f <= 44) or (f >= 54 and f <= 68) then shoot(2) end
            if f == 84 then
                stage, stageAt = 'death', frame
                view('death')
                enemy:ApplyHit({ dmg = 99999, part = 'torso', dir = dir, tier = 'heavy', heavy = true, weapon = 'sword' })
            end
        elseif stage == 'death' then
            shoot(6)
        end
        if enemy and frame % 6 == 0 then
            local f = enemy.fault
            print(string.format("ROCK %d %s t=%.2f state=%s fault=%s fx=%s dead=%s", frame, stage, enemy.stateTime,
                tostring(enemy.state), tostring(f and f.active), tostring(enemy.rockFx ~= nil), tostring(enemy.dead)))
        end
        return update(self, dt, stage == 'death' and playerPos or target)
    end
    print("RockFxView: armed, enemy at", x, y, z, "state", S.IDLE)
end
for f = 8, 60000, 10 do V.atFrame(f, arm) end
