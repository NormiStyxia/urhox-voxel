-- 只由 -validate-test=ruins/tests/ThrustFxView.lua 加载：真实主循环下拔剑，固定方向连放 Q 突刺，
-- 分别从侧面 / 背后 / 正面 / 空中 / 命中木桩截图（thrustfx_<帧>.png，写入当前工作目录）。
-- headless 无输入焦点，故在固定帧直接调用 Action('heavy')。运行器读的是 dist，改完脚本要先构建。
local V = _G["V"]
local frame = 0
-- 每次突刺：释放帧、相机相对突进方向的偏航、俯仰、是否先起跳
local CASTS = {
    { at = 40, yaw = 90, pitch = 6 },     -- 侧面平视：锥形轮廓、尾巴从出发点尖起
    { at = 110, yaw = 160, pitch = 10 },  -- 斜后方：顺着突进方向看，应是一圈圈的环
    { at = 180, yaw = -20, pitch = 8 },   -- 迎面：头部朝镜头冲来
    { at = 262, yaw = 70, pitch = 4, jump = 250 }, -- 空中释放
    { at = 350, yaw = 80, pitch = 8, dummy = 336 }, -- 命中木桩
}
local SHOTS = {}
for _, c in ipairs(CASTS) do
    for f = c.at, c.at + 44, 2 do SHOTS[f] = true end
end
local pending = nil
local dir = nil
local armed = false
local function Arm()
    local game = rawget(_G, "RUINS")
    if armed or not game or not game.combat or not game.nomiCtl then return end
    armed = true
    local moves, state = game.combat.moves, game.combat.state
    state.SetBusy(false)
    state.FinishTransition()
    if state.GetWeapon() ~= "sword" then state.SetWeapon("sword"); state.FinishTransition() end
    state.Enter("thrust-fx-view")
    state.Activity(true)
    local update = moves.Update
    ---@param self any
    moves.Update = function(self, dt, controls)
        frame = frame + 1
        local nomi = game.nomiCtl
        if frame == 20 then
            local f = nomi.node.worldDirection
            dir = Vector3(f.x, 0, f.z):Normalized()
            self:Action('light', dir) -- 拔剑
        end
        if pending ~= nil then
            local image = Image()
            if graphics:TakeScreenShot(image) then image:SavePNG("thrustfx_" .. pending .. ".png") end
            pending = nil
        end
        if controls then
            controls.allowed = true
            controls.attack, controls.attackTap = false, false
        end
        for _, c in ipairs(CASTS) do
            if dir and c.dummy == frame then game.fakePress = { [KEY_F9] = true } end
            if dir and c.jump == frame and controls then controls.jump = true end
            if dir and frame == c.at - 4 then
                local yaw = math.deg(math.atan(dir.x, dir.z))
                nomi.camYaw, nomi.camPitch = yaw + c.yaw, c.pitch
            end
            if dir and frame == c.at then
                self.stamina.value, self.stamina.exhausted = self.stamina.max, false
                if self.clip then self:Cancel('thrust-fx-view') end
                local ok, why = self:Action('heavy', dir)
                print(string.format("ThrustFxView: cast frame %d ok=%s why=%s onGround=%s scale=%.2f",
                    frame, tostring(ok), tostring(why), tostring(self.onGround), self.motionScale or -1))
            end
        end
        local fx = self.rig.swordVfx
        if SHOTS[frame] then
            local p = self.o.position()
            print(string.format("ThrustFxView: frame %d clip=%s hover=%s pos=(%.2f,%.2f,%.2f) wake=%d head=%s items=%d vertices=%d",
                frame, tostring(self.clip), tostring(self:Hovering()), p.x, p.y, p.z,
                fx and fx:Count("wake") or -1, tostring(fx and fx:HeadAlive()), fx and #fx.items or -1, fx and fx.vertices or -1))
            pending = frame
        end
        return update(self, dt, controls)
    end
    print("ThrustFxView: armed")
end
-- 场景分帧搭建，就绪时间不固定：每 4 帧看一次
for f = 8, 1400, 4 do V.atFrame(f, Arm) end
