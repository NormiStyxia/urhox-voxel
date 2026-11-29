-- 只由 -validate-test 加载：技术美术巡检用的固定机位截图与渲染统计。
-- 正常主循环继续运行（昼夜、天空捕获、云），只在 PostUpdate 之后覆盖相机，
-- 每个机位锁定时刻并等待环境捕获（分帧约 9 帧）完成，再由脚本读回后备缓冲。
-- -ta-set=ruins|home|all 选择机位组；-ta-out=<前缀> 指定输出文件名前缀（写入存档根目录）。
-- Web 不启用真实体积雾，这里同样关闭，让桌面软件渲染的画面接近 Web。
local V = _G["V"]
local set, out = "ruins", "ta_"
for _, a in ipairs(GetArguments()) do
    local s = a:match("^%-ta%-set=(.+)$"); if s then set = s end
    local o = a:match("^%-ta%-out=(.+)$"); if o then out = o end
end
local R = 6.1 -- RING_Y 附近
local HX, HB = 720, 6
---@type table<string, table[]>
local VIEWS = {
    ruins = {
        { name = "gate_noon", hour = 12, pos = Vector3(4, R + 2.2, -74), look = Vector3(0, R + 1, -40) },
        { name = "overview_noon", hour = 11, pos = Vector3(55, 42, -85), look = Vector3(0, 0, 0) },
        { name = "court_noon", hour = 12, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
        { name = "colonnade_dusk", hour = 17.6, pos = Vector3(18, R + 1.8, -18), look = Vector3(-5, R + 2, 12) },
        { name = "overview_dusk", hour = 17.9, pos = Vector3(-60, 30, -70), look = Vector3(0, 0, 0) },
        { name = "court_night", hour = 22, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
        { name = "cliff_noon", hour = 13, pos = Vector3(70, -4, -95), look = Vector3(0, -6, -20) },
        { name = "ground_close", hour = 15, pos = Vector3(3, R + 1.2, -66), look = Vector3(1.5, R, -61) },
        { name = "wall_foot", hour = 10, pos = Vector3(-14, R + 1.4, -58), look = Vector3(-9.5, R + 0.8, -50) },
    },
    rim = {
        { name = "overview_noon", hour = 11, pos = Vector3(55, 42, -85), look = Vector3(0, 0, 0) },
        { name = "rim_close", hour = 14, pos = Vector3(-62, R + 6, -48), look = Vector3(-48, R - 1, -30) },
        { name = "cliff_noon", hour = 13, pos = Vector3(70, -4, -95), look = Vector3(0, -6, -20) },
    },
    r3 = {
        { name = "overview_noon", hour = 11, pos = Vector3(55, 42, -85), look = Vector3(0, 0, 0) },
        { name = "court_night", hour = 22, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
        { name = "home_night", hour = 21.5, pos = Vector3(HX + 5, HB + 2.2, -13), look = Vector3(HX - 2, HB + 2, 6) },
    },
    detail = {
        { name = "wall_foot", hour = 10, pos = Vector3(-14, R + 1.4, -58), look = Vector3(-9.5, R + 0.8, -50) },
        { name = "ground_close", hour = 15, pos = Vector3(3, R + 1.2, -66), look = Vector3(1.5, R, -61) },
        { name = "gate_noon", hour = 12, pos = Vector3(4, R + 2.2, -74), look = Vector3(0, R + 1, -40) },
        { name = "overview_noon", hour = 11, pos = Vector3(55, 42, -85), look = Vector3(0, 0, 0) },
        { name = "court_noon", hour = 12, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
    },
    night = {
        { name = "n_court_night", hour = 22, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
        { name = "n_court_night2", hour = 22.01, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
        { name = "n_court_noon", hour = 12, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
    },
    home = {
        { name = "home_overview", hour = 11, pos = Vector3(HX + 28, HB + 20, -36), look = Vector3(HX, HB, 0) },
        { name = "home_house", hour = 15, pos = Vector3(HX + 5, HB + 2.2, -13), look = Vector3(HX - 2, HB + 2, 6) },
        { name = "home_pond_dusk", hour = 17.8, pos = Vector3(HX - 2, HB + 1.8, -16), look = Vector3(HX - 9, HB, -2) },
        { name = "home_night", hour = 21.5, pos = Vector3(HX + 5, HB + 2.2, -13), look = Vector3(HX - 2, HB + 2, 6) },
    },
    warm = {
        { name = "w_gate_night", hour = 22, pos = Vector3(-2, R + 2.6, -66), look = Vector3(-7, R + .3, -55) },
        { name = "w_east_night", hour = 22, pos = Vector3(50, R + 3.2, 2), look = Vector3(57, R + .3, 9) },
        { name = "w_overview_night", hour = 22, pos = Vector3(-60, 30, -70), look = Vector3(0, 0, 0) },
        { name = "w_court_night", hour = 22, pos = Vector3(-12, R + 3.5, -24), look = Vector3(0, 1.5, 4) },
        { name = "home_w_front", stage = 3, hour = 21.5, pos = Vector3(HX - 8.5, HB + 4, -12), look = Vector3(HX - 8.5, HB + 6, 10) },
        { name = "home_w_pond", stage = 3, hour = 21.5, pos = Vector3(HX + 3, HB + 2.4, -10), look = Vector3(HX - 8, HB + 1.5, 3) },
        { name = "home_w_inside", stage = 3, hour = 21.5, pos = Vector3(HX - 1.9, HB + 2.6, 14), look = Vector3(HX - 15, HB + 1.6, 8) },
        { name = "home_w_terrace", stage = 3, hour = 21.5, pos = Vector3(HX - 5.2, HB + 12.6, 8.4), look = Vector3(HX - 2.2, HB + 10.4, 12.2) },
        { name = "home_w_court", stage = 3, hour = 21.5, pos = Vector3(HX + 9, HB + 3.6, -3.5), look = Vector3(HX + 15, HB + 2.2, 4) },
        { name = "home_w_day", stage = 3, hour = 14, pos = Vector3(HX + 9, HB + 3.6, -3.5), look = Vector3(HX + 15, HB + 2.2, 4) },
    },
    warm2 = {
        { name = "w_gate_night", hour = 22, pos = Vector3(-2, R + 2.6, -66), look = Vector3(-7, R + .3, -55) },
        { name = "home_w_inside", stage = 3, hour = 21.5, pos = Vector3(HX - 1.9, HB + 2.6, 14), look = Vector3(HX - 15, HB + 1.6, 8) },
        { name = "home_w_terrace", stage = 3, hour = 21.5, pos = Vector3(HX - 5.2, HB + 12.6, 8.4), look = Vector3(HX - 2.2, HB + 10.4, 12.2) },
        { name = "nomi_day", hour = 13, nomi = true, pos = Vector3(1.6, R + 1.5, -61.6), look = Vector3(0, R + .9, -64) },
        { name = "nomi_night", hour = 22, nomi = true, pos = Vector3(1.6, R + 1.5, -61.6), look = Vector3(0, R + .9, -64) },
        { name = "nomi_fire", hour = 22, nomi = true, at = Vector3(-5.4, R + .1, -56.2), pos = Vector3(-3.2, R + 1.5, -57.8), look = Vector3(-5.4, R + .9, -56.2) },
    },
    warm3 = {
        { name = "w_gate_night", hour = 22, pos = Vector3(-2, R + 2.6, -66), look = Vector3(-7, R + .3, -55) },
        { name = "w_overview_night", hour = 22, pos = Vector3(-60, 30, -70), look = Vector3(0, 0, 0) },
        { name = "home_w_front", stage = 3, hour = 21.5, pos = Vector3(HX - 8.5, HB + 4, -12), look = Vector3(HX - 8.5, HB + 6, 10) },
        { name = "home_w_inside", stage = 3, hour = 21.5, pos = Vector3(HX - 1.9, HB + 2.6, 14), look = Vector3(HX - 15, HB + 1.6, 8) },
        { name = "home_w_terrace", stage = 3, hour = 21.5, pos = Vector3(HX - 5.2, HB + 12.6, 8.4), look = Vector3(HX - 2.2, HB + 10.4, 12.2) },
        { name = "home_w_court", stage = 3, hour = 21.5, pos = Vector3(HX + 9, HB + 3.6, -3.5), look = Vector3(HX + 15, HB + 2.2, 4) },
        { name = "home_w_day", stage = 3, hour = 14, pos = Vector3(HX - 8.5, HB + 4, -12), look = Vector3(HX - 8.5, HB + 6, 10) },
        { name = "nomi_night", hour = 22, nomi = true, pos = Vector3(1.6, R + 1.5, -61.6), look = Vector3(0, R + .9, -64) },
        { name = "nomi_fire", hour = 22, nomi = true, at = Vector3(-5.4, R + .1, -56.2), pos = Vector3(-3.2, R + 1.5, -57.8), look = Vector3(-5.4, R + .9, -56.2) },
    },
    warm4 = {
        { name = "home_w_terrace", stage = 3, hour = 21.5, pos = Vector3(HX - 5.2, HB + 12.6, 8.4), look = Vector3(HX - 2.2, HB + 10.4, 12.2) },
        { name = "nomi_fire", hour = 22, nomi = true, at = Vector3(-5.4, R + .1, -56.2), pos = Vector3(-3.2, R + 1.5, -57.8), look = Vector3(-5.4, R + .9, -56.2) },
    },
    nomi = {
        { name = "nomi_day", hour = 13, nomi = true, pos = Vector3(1.2, R + 1.4, -61.8), look = Vector3(0, R + .9, -64) },
        { name = "nomi_night", hour = 22, nomi = true, pos = Vector3(1.2, R + 1.4, -61.8), look = Vector3(0, R + .9, -64) },
        { name = "nomi_fire", hour = 22, nomi = true, at = Vector3(-5.6, R + .1, -56.4), pos = Vector3(-3.4, R + 1.4, -57.6), look = Vector3(-5.6, R + .9, -56.4) },
    },
    stone = {
        -- 白昼 12:19：同一视野覆盖东南池岸、木桥和锻炉后的旧拱门。
        { name = "home_stone_day", stage = 0, hour = 12 + 19 / 60, pos = Vector3(HX + 5.6, HB + 3.9, -10.5), look = Vector3(HX + 2, HB + 2.2, -8.1) },
        { name = "home_stone_night", stage = 0, hour = 21.5, pos = Vector3(HX + 5.6, HB + 3.9, -10.5), look = Vector3(HX + 2, HB + 2.2, -8.1) },
    },
    waterfall = {
        -- 水道南口的瀑布：正前方看上下对齐，侧下方看整条水帘，再回到唇口看落水衔接。
        { name = "home_waterfall_front", stage = 0, hour = 12 + 40 / 60, pos = Vector3(HX - 11.7, HB - 3.0, -31), look = Vector3(HX - 11.7, HB - 3.9, -17.5) },
        { name = "home_waterfall_side", stage = 0, hour = 13, pos = Vector3(HX - 22, HB - 3.5, -29), look = Vector3(HX - 11.7, HB - 3.8, -17.5) },
        { name = "home_waterfall_lip", stage = 0, hour = 12 + 19 / 60, pos = Vector3(HX - 13.6, HB + 1.5, -21.5), look = Vector3(HX - 11.7, HB - .4, -17.6) },
        { name = "home_waterfall_crest", stage = 0, hour = 12.5, pos = Vector3(HX - 11.7, HB - .05, -22.6), look = Vector3(HX - 11.7, HB - .55, -17.4) },
        { name = "home_waterfall_top", stage = 0, hour = 12.5, pos = Vector3(HX - 11.7, HB + 7.5, -16.2), look = Vector3(HX - 11.7, HB - .5, -17.4) },
        { name = "home_waterfall_night", stage = 0, hour = 21.5, pos = Vector3(HX - 22, HB - 3.5, -29), look = Vector3(HX - 11.7, HB - 3.8, -17.5) },
    },
    treefall = {
        -- 只看神木出岛落水：从悬崖外侧下方看整片水帘。
        { name = "tree_fall_close", nomi = true, at = Vector3(-702, 8, -40), anchor = "TreeSpring", offset = Vector3(34, -3, -70), lookOffset = Vector3(22, -6, -52), stage = 0, hour = 13 },
    },
    treewater = {
        -- 神木水体固定验收机位：河道台阶近景（昼/夜）+ 出岛水柱。
        { name = "tree_water_step", nomi = true, at = Vector3(-702, 8, -40), anchor = "TreeSpring", offset = Vector3(20, 4.5, -18), lookOffset = Vector3(15, .8, -10), stage = 0, hour = 13 },
        { name = "tree_water_step_night", nomi = true, at = Vector3(-702, 8, -40), anchor = "TreeSpring", offset = Vector3(20, 4.5, -18), lookOffset = Vector3(15, .8, -10), stage = 0, hour = 22 },
        { name = "tree_water_fall", nomi = true, at = Vector3(-702, 8, -40), anchor = "TreeSpring", offset = Vector3(34, -3, -70), lookOffset = Vector3(22, -6, -52), stage = 0, hour = 13 },
    },
    treenight = {
        -- 神木树屋夜景验收（岛原点 -720,6,0）：南面正对客房楼与树冠、远景全岛。
        { name = "tree_n_front", region = "tree", hour = 22, pos = Vector3(-718, 21, -42), look = Vector3(-720, 27, -6) },
        { name = "tree_n_wide", region = "tree", hour = 22, pos = Vector3(-680, 30, -78), look = Vector3(-720, 26, 0) },
        -- 叶冠底部仰视（用户反馈棋盘格斑块的位置）
        { name = "tree_n_under", region = "tree", hour = 22, pos = Vector3(-706, 31, -30), look = Vector3(-718, 40, -8) },
        -- 同机位白天：确认叶冠白天保持高饱和、高明度
        { name = "tree_d_wide", region = "tree", hour = 13, pos = Vector3(-680, 30, -78), look = Vector3(-720, 26, 0) },
    },
    innshadow = {
        -- 客栈二楼客房（开局出生点）夜里：诺米站在吊灯下，检查室内点光给角色投影。
        { name = "inn_room_n", region = "tree", nomi = true, at = Vector3(-719, 20.2, -8), hour = 22,
            pos = Vector3(-716.2, 22.2, -5.9), look = Vector3(-719.4, 20.3, -8.6) },
    },
    forge = {
        { name = "house_forge", stage = 3, hour = 15, pos = Vector3(HX - 14.5, HB + 2.6, -1.5), look = Vector3(HX - 19, HB + 1.4, 5.5) },
        { name = "house_forge_n", stage = 3, hour = 21.5, pos = Vector3(HX - 15.5, HB + 2.2, -0.5), look = Vector3(HX - 19, HB + 1.2, 5.5) },
        { name = "house_aerial", stage = 3, hour = 15, pos = Vector3(HX + 16, HB + 15, -24), look = Vector3(HX - 3, HB + 4, 6) },
        { name = "house_stair", stage = 3, hour = 15, pos = Vector3(HX + 9, HB + 7, 23), look = Vector3(HX - 3, HB + 5, 13) },
    },
    terrace = {
        { name = "house_terrace_deck", stage = 3, hour = 13, pos = Vector3(HX - 5.2, HB + 12.6, 8.4), look = Vector3(HX - 2.2, HB + 10.4, 12.2) },
        { name = "home_court_paving", stage = 3, hour = 13, pos = Vector3(HX + 9, HB + 3.6, -1.5), look = Vector3(HX + 12.5, HB + 1.75, 3.5) },
        { name = "house_terrace_door", stage = 3, hour = 14, pos = Vector3(HX - 2.2, HB + 11.6, 8.2), look = Vector3(HX - 7, HB + 11, 11) },
        { name = "house_stair_top", stage = 3, hour = 14, pos = Vector3(HX - 4, HB + 15, 22.5), look = Vector3(HX - 7.5, HB + 9.8, 16) },
        { name = "house_stair_corner", stage = 3, hour = 14, pos = Vector3(HX + 4, HB + 10, 21), look = Vector3(HX + 0.2, HB + 5.8, 16), hideTrees = true },
    },
    house = {
        { name = "house_aerial", stage = 3, hour = 15, pos = Vector3(HX + 16, HB + 15, -24), look = Vector3(HX - 3, HB + 4, 6) },
        { name = "house_front", stage = 3, hour = 15, pos = Vector3(HX - 8.5, HB + 4, -12), look = Vector3(HX - 8.5, HB + 6, 10) },
        { name = "house_front2", stage = 2, hour = 15, pos = Vector3(HX - 8.5, HB + 4, -12), look = Vector3(HX - 8.5, HB + 6, 10) },
        { name = "house_corner", stage = 3, hour = 10, pos = Vector3(HX + 7, HB + 3.5, -8), look = Vector3(HX - 8, HB + 6, 10) },
        { name = "house_back", stage = 3, hour = 15, pos = Vector3(HX + 4, HB + 9, 26), look = Vector3(HX - 8, HB + 5, 10) },
        { name = "house_forge", stage = 3, hour = 15, pos = Vector3(HX - 14.5, HB + 2.6, -1.5), look = Vector3(HX - 19, HB + 1.4, 5.5) },
        { name = "house_forge_n", stage = 3, hour = 21.5, pos = Vector3(HX - 15.5, HB + 2.2, -0.5), look = Vector3(HX - 19, HB + 1.2, 5.5) },
        { name = "house_stair", stage = 3, hour = 15, pos = Vector3(HX + 9, HB + 7, 23), look = Vector3(HX - 3, HB + 5, 13) },
        { name = "house_glass", stage = 3, hour = 16, pos = Vector3(HX - 11, HB + 2.2, 2.5), look = Vector3(HX - 13, HB + 2.4, 10) },
        { name = "house_night", stage = 3, hour = 21.5, pos = Vector3(HX - 8.5, HB + 4, -12), look = Vector3(HX - 8.5, HB + 6, 10) },
        { name = "house_front1", stage = 1, hour = 15, pos = Vector3(HX + 7, HB + 3.5, -8), look = Vector3(HX - 8, HB + 4, 10) },
        { name = "house_inside", stage = 3, hour = 15, pos = Vector3(HX - 1.9, HB + 2.6, 14), look = Vector3(HX - 15, HB + 1.6, 8) },
    },
}
local views = VIEWS[set]
if set == "all" then
    views = {}
    for _, v in ipairs(VIEWS.ruins) do views[#views + 1] = v end
    for _, v in ipairs(VIEWS.home) do views[#views + 1] = v end
end
views = views or VIEWS.ruins
local WAIT = 14
for _, a in ipairs(GetArguments()) do local w = a:match("^%-ta%-wait=(%d+)$"); if w then WAIT = math.tointeger(tonumber(w)) or 14 end end
local index, wait, pendingName = 0, 0, nil
local frame = 0
local homeBuilt = false
---@type { nomiCtl: NomiController, dayNight: DayNight, world: VoxelPhysicsWorld, scene: Scene, region: string }
local game

local function Apply(v)
    local cn = game.nomiCtl:CameraNode()
    -- 远端岛屿（神木）没有固定世界坐标可写死：锚到场景里的节点，再给相对偏移。
    if v.anchor then
        local n = game.scene:GetChild(v.anchor, true)
        if n then
            local p = n:GetWorldPosition()
            if not v._logged then
                v._logged = true
                print(string.format("TAViews: anchor %s at (%.1f, %.1f, %.1f)", v.anchor, p.x, p.y, p.z))
            end
            cn.worldPosition = p + v.offset
            cn:LookAt(p + v.lookOffset, Vector3.UP)
            return
        end
    end
    cn.worldPosition = v.pos
    cn:LookAt(v.look, Vector3.UP)
end

local function BuildHome()
    if homeBuilt then return end
    local Home = require("ruins.HomeIsland")
    local Terrain = require("ruins.RuinsTerrain")
    local job = Home.BeginBuild(game.world, game.scene, game.dayNight)
    local done, err = false, nil
    for _ = 1, 100000 do
        done, err = job:Step()
        if done or err then break end
    end
    print("TAViews: home built " .. tostring(done) .. " " .. tostring(err))
    Terrain.home = Home
    require("ruins.RenderBudget").Apply(game.scene)
    game.region = "home"
    homeBuilt = true
    -- 主循环用诺米位置驱动家园更新与云跟随；把隐藏的诺米放到家园中央。
    game.nomiCtl.cc:Teleport(Vector3(HX + 5, HB + 0.2, -12))
end

local treeBuilt = false
local function BuildTree()
    if treeBuilt then return end
    treeBuilt = true
    local Tree = require("ruins.TreeIsland")
    -- 神木岛平时靠玩家位置流式加载，验证环境里直接同步建一次，省得等流式。
    local ok, err = pcall(Tree.Build, game.world, game.scene, Tree.origin)
    print("TAViews: tree built " .. tostring(ok) .. " " .. tostring(err))
    game.nomiCtl.cc:Teleport(Vector3(-698, Tree.base + 2, -30))
end

function TAViews_PostUpdate(eventType, eventData)
    Ruins_HandlePostUpdate(eventType, eventData)
    frame = frame + 1
    if pendingName then
        local dn = game.dayNight
        local c = dn.sun.color
        local info = string.format("TAViews: light %s sun=(%.2f,%.2f,%.2f) x%.2f nightK=%.2f diff=%.2f capReady=%s batches=%d primitives=%d",
            pendingName, c.r, c.g, c.b, dn.sun.brightness, dn.nightK or -1, dn.zone.envTextureDiffIntensity,
            tostring(dn.capture.ready), renderer:GetNumBatches(), renderer:GetNumPrimitives())
        local image = Image()
        local ok = graphics:TakeScreenShot(image) and image:SavePNG(out .. pendingName .. ".png")
        print(info .. " saved=" .. tostring(ok))
        pendingName = nil
    end
    local v = views[index]
    if v == nil or wait <= 0 then
        index = index + 1
        v = views[index]
        if v == nil then return end
        if v.name:find("^home") or v.name:find("^house") then BuildHome() end
        if v.region == "tree" then
            -- 与 RuinsScene.TravelToRegion('tree') 相同的进岛装配：建岛、暖光、萤火虫、客栈环境光，
            -- 并切到 tree 区域让每帧的叶冠/暖灯更新照常运行（验证环境里诺米未落地，不能走旅行检查）。
            local R = _G["RUINS"]
            if R.region ~= "tree" then
                local Tree = require("ruins.TreeIsland")
                R.treeIsland = R.treeIsland or Tree.Build(game.world, game.scene, Tree.origin)
                Tree.field = R.treeIsland.field
                local TreeWarm = require("ruins.TreeWarmLayout")
                R.treeIsland.warm = R.treeIsland.warm or TreeWarm.Build(game.scene, game.world, R.treeIsland)
                require("ruins.RuinsTerrain").tree = Tree
                require("ruins.RenderBudget").Apply(game.scene)
                R.region = "tree"
                game.dayNight:SetInnAmbient(true)
                game.nomiCtl.cc:Teleport(Tree.EntrancePosition())
                print("TAViews: tree region ready, lamps=" .. #R.treeIsland.warm.lamps)
            end
            game.nomiCtl.node:SetDeepEnabled(false)
        elseif v.name:find("^tree") then BuildTree() end
        wait = WAIT
        game.dayNight.lockHour = v.hour
        game.dayNight:SetHour(v.hour)
        if v.stage then print("TAViews: stage", require("ruins.HomeIsland").SetHouseStage(v.stage)) end
        if v.nomi ~= nil then
            game.nomiCtl.node:SetDeepEnabled(true)
            game.nomiCtl.cc:Teleport(v.at or Vector3(0, R, -64))
        end
        for _, tree in ipairs(game.scene:GetChildrenWithName("Tree", true)) do tree.enabled = not v.hideTrees end
        print(string.format("TAViews: view %s hour %.1f frame %d", v.name, v.hour, frame))
    end
    Apply(v)
    wait = wait - 1
    if wait == 0 then pendingName = v.name end
end

local armed = false
local function Arm()
    if armed then return true end
    game = _G["RUINS"]
    if not game or not game.nomiCtl then return false end
    local Settings = require("ruins.GameSettings")
    Settings.Set("quality", "high")
    Settings.Set("volumetric", false)
    -- 隐藏诺米，避免挡住近景机位
    game.nomiCtl.node:SetDeepEnabled(false)
    local UI = require("urhox-libs/UI")
    local root = UI.GetRoot and UI.GetRoot()
    if root and root.SetVisible then root:SetVisible(false) end
    SubscribeToEvent("PostUpdate", "TAViews_PostUpdate")
    print("TAViews: armed set=" .. set .. " views=" .. #views)
    armed = true
    return true
end
-- 场景加载时长会随机器波动：用一个本地脚本节点Poll，等 RUINS 就绪再武装。
-- 不能用 V.atFrame 只赌某一帧，也不能用全局 Update 订阅（会顶掉游戏自己的处理函数）。
local bootstrap = Node()
local poller = bootstrap:CreateScriptObject('LuaScriptObject')
local waits = 0
poller:SubscribeToEvent('Update', function()
    waits = waits + 1
    if Arm() then
        bootstrap:Remove()
    elseif waits % 120 == 0 then
        print("TAViews: waiting for RUINS, updates=" .. waits)
    end
end)
