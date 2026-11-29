-- ====================================================================
-- BlockCharacter.lua - 方块拼装角色（Blockbench 数据 → CustomGeometry）
--
-- 每根骨骼一个 Node，骨骼上的方块合并成一个 CustomGeometry；动画直接旋转
-- 骨骼 Node（Minecraft 实体同款程序化动画），不需要 .mdl / .ani 转换。
--
-- 数据来自 scripts/game/NomiModelData.lua（art/nomi_ysm/build_nomi.py 生成）。
-- Blockbench 空间 → UrhoX：z 取反（右手系转左手系，正面 -Z → +Z），
-- 1 单位 = UNIT 米。
-- ====================================================================

---@class BlockCharacter
---@field root Node
---@field bones table<string, Node>
---@field basePos table<string, Vector3>
---@field time number
---@field phase number
---@field gait number
---@field air number
---@field crouch number
---@field armed number
---@field useTimer number
---@field handSocketPositions table<string, Vector3>|nil
---@field material Material|nil 方块版角色的独立材质（体素版为 nil）
---@field sceneLight number
local M = {}
---@type number|nil 截图验证用的强制移动速度
M.debugMoveSpeed = nil
M.__index = M
-- 调用方在创建角色前选择数据；不热替换已创建的角色，不隐式覆盖传入的 data。
M.USE_ELBOW_DATA = false

function M.LoadVoxelData()
    if M.USE_ELBOW_DATA then return require "game.NomiVoxelDataElbow" end
    return require "game.NomiVoxelData"
end

-- 主场景与骑龙场景只使用这一份修长体型配置。
M.SLENDER = {
    scale = { head = 0.82, hair_locks = 0.85, hair_back = 0.85 },
    stretch = { leg_right = 1.35, leg_left = 1.35 },
    widen = { x = 0.85, z = 0.92, skip = { "head" } },
}

local UNIT = 0.05            -- 头顶约 1.7m，与 config.PLAYER_HEIGHT 对齐
local MATERIAL = "Materials/Nomi.xml"
local UV_INSET = 0.01        -- UV 往面内缩一点，避免最近点采样串到相邻像素

---@param v number[]
---@param pivot number[]
---@return Vector3
local function ToLocal(v, pivot)
    local x, y, z = v[1] or 0, v[2] or 0, v[3] or 0
    local px, py, pz = pivot[1] or 0, pivot[2] or 0, pivot[3] or 0
    return Vector3((x - px) * UNIT, (y - py) * UNIT, -(z - pz) * UNIT)
end

-- Blockbench uses intrinsic ZYX (Rz * Ry * Rx), whereas Urho's three-angle
-- Quaternion constructor uses a different order. Reflecting Z negates X/Y
-- angles; compose the axis rotations explicitly for both bones and cubes.
local function BlockbenchRotation(rotation)
    if rotation == nil then return Quaternion() end
    return Quaternion(rotation[3] or 0, Vector3(0, 0, 1))
        * Quaternion(-(rotation[2] or 0), Vector3(0, 1, 0))
        * Quaternion(-(rotation[1] or 0), Vector3(1, 0, 0))
end

-- 与 Blockbench box UV 一致的六面 UV 矩形 {x1, y1, x2, y2}（UV 单位）
local function FaceUVs(u, v, w, h, d)
    return {
        north = { u + d, v + d, u + d + w, v + d + h },
        east = { u, v + d, u + d, v + d + h },
        south = { u + 2 * d + w, v + d, u + 2 * d + 2 * w, v + d + h },
        west = { u + d + w, v + d, u + 2 * d + w, v + d + h },
        up = { u + d + w, v + d, u + d, v },
        down = { u + d + 2 * w, v, u + d + w, v + d },
    }
end

-- 每个面按「从外面看过去」的 左上/右上/右下/左下 给出角点（UrhoX 空间），
-- 顺时针为正面（Urho 默认剔除逆时针）。lo/hi 为盒子最小/最大角。
local function FaceCorners(face, lo, hi)
    if face == "north" then -- 角色正面，+Z
        return Vector3(0, 0, 1), {
            Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z),
            Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z) }
    elseif face == "south" then -- 背面，-Z
        return Vector3(0, 0, -1), {
            Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z),
            Vector3(hi.x, lo.y, lo.z), Vector3(lo.x, lo.y, lo.z) }
    elseif face == "east" then -- 角色右侧，+X
        return Vector3(1, 0, 0), {
            Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z),
            Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, lo.y, lo.z) }
    elseif face == "west" then -- 角色左侧，-X
        return Vector3(-1, 0, 0), {
            Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, hi.y, lo.z),
            Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, lo.y, hi.z) }
    elseif face == "up" then
        return Vector3(0, 1, 0), {
            Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z),
            Vector3(lo.x, hi.y, hi.z), Vector3(hi.x, hi.y, hi.z) }
    else -- down
        return Vector3(0, -1, 0), {
            Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
            Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z) }
    end
end

local FACE_ORDER = { "north", "south", "east", "west", "up", "down" }

---@param geom CustomGeometry
local function EmitCube(geom, cube, pivot, uvW, uvH, faceUVInset)
    local inf = cube.inflate or 0
    local f, s = cube.from, cube.size
    -- Blockbench 空间的最小/最大角（含 inflate），换算后 z 翻转，所以要重新取 min/max
    local a = ToLocal({ f[1] - inf, f[2] - inf, f[3] - inf }, pivot)
    local b = ToLocal({ f[1] + s[1] + inf, f[2] + s[2] + inf, f[3] + s[3] + inf }, pivot)
    local lo = Vector3(math.min(a.x, b.x), math.min(a.y, b.y), math.min(a.z, b.z))
    local hi = Vector3(math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z))
    local rotation = BlockbenchRotation(cube.rotation)
    local origin = ToLocal(cube.origin or pivot, pivot)
    local uvs
    local perFaceUV = cube.uv.north ~= nil
    if perFaceUV then
        -- YSM/Bedrock cubes carry an independent UV rectangle per face.
        -- Keeping those rectangles is required for the original character
        -- texture. Older generated data still uses the compact {u, v} form.
        uvs = {}
        for _, face in ipairs(FACE_ORDER) do
            local fuv = cube.uv[face]
            if fuv ~= nil then
                uvs[face] = { fuv[1], fuv[2], fuv[3], fuv[4] }
            else
                uvs[face] = { 0, 0, 0, 0 }
            end
        end
    else
        uvs = FaceUVs(cube.uv[1], cube.uv[2], s[1], s[2], s[3])
    end
    local count = 0

    for _, face in ipairs(FACE_ORDER) do
        local r = uvs[face]
        if r[1] ~= r[3] and r[2] ~= r[4] then -- 零面积的面（薄片的侧面）跳过
            local normal, c = FaceCorners(face, lo, hi)
            -- The legacy box-UV helper starts horizontal faces at the opposite
            -- corner. Explicit BB face rectangles use BB's original corner order.
            if perFaceUV and (face == "up" or face == "down") then
                c = { c[3], c[4], c[1], c[2] }
            end
            normal = rotation * normal
            local inset = perFaceUV and faceUVInset or UV_INSET
            local xInset = math.min(inset, math.abs(r[3] - r[1]) * 0.25)
            local yInset = math.min(inset, math.abs(r[4] - r[2]) * 0.25)
            local sx = r[3] > r[1] and xInset or -xInset
            local sy = r[4] > r[2] and yInset or -yInset
            local u1, v1 = (r[1] + sx) / uvW, (r[2] + sy) / uvH
            local u2, v2 = (r[3] - sx) / uvW, (r[4] - sy) / uvH
            local t = {
                Vector2(u1, v1), Vector2(u2, v1), Vector2(u2, v2), Vector2(u1, v2),
            }
            local uvTurns = cube.uvRotation and (cube.uvRotation[face] or 0) / 90 or 0
            for _, k in ipairs({ 1, 2, 3, 1, 3, 4 }) do
                geom:DefineVertex(origin + rotation * (c[k] - origin))
                geom:DefineNormal(normal)
                geom:DefineTexCoord(t[(k - uvTurns - 1) % 4 + 1])
            end
            count = count + 1
        end
    end
    return count
end

--- 在 parent 下构建角色。返回带 Update 的角色对象。
---@param parent Node
---@param data table
---@param faceUVInset number|nil Per-face atlas inset in texels for tightly packed textures
---@return BlockCharacter
function M.Create(parent, data, faceUVInset)
    -- A trailing require() can return the module's loader path as a third value.
    local atlasInset = type(faceUVInset) == "number" and faceUVInset or 0
    ---@type BlockCharacter
    local self = setmetatable({}, M)
    self.root = parent:CreateChild("BlockCharacter")
    self.bones = {}      ---@type table<string, Node>
    self.basePos = {}    ---@type table<string, Vector3>
    self.baseRotation = {} ---@type table<string, Quaternion>
    self.time = 0.0
    self.phase = 0.0
    self.gait = 0.0
    self.air = 0.0
    self.crouch = 0.0
    self.armed = 0.0
    self.useTimer = 0.0
    -- Authored BB tracks live beside the geometry: no separate resource/UUID.
    self.animations = data.animations
    self.bindBones = data.bones
    self.bbCycle, self.bbMotion, self.bbRun = 0.0, 0.0, 0.0

    local material = cache:GetResource("Material", MATERIAL)
    if material == nil then
        print("BlockCharacter: material not found: " .. MATERIAL)
    else
        -- 每个角色一份材质：昼夜光照参数逐实例写入，不改共享资源
        local textureName = data.texture or "Textures/Characters/nomi.png"
        material = material:Clone(textureName .. ":Block")
        local texture = cache:GetResource("Texture2D", textureName)
        if texture ~= nil then material:SetSurfaceTexture("albedo_map", texture) end
    end
    self.material = material
    self.sceneLight = -1

    local pivots = {}
    for _, b in ipairs(data.bones) do
        pivots[b.name] = b.pivot
        local parentNode = b.parent and self.bones[b.parent] or self.root
        local parentPivot = b.parent and pivots[b.parent] or { 0, 0, 0 }
        local node = parentNode:CreateChild(b.name)
        -- BB origins are absolute coordinates in the unrotated model. Its scene
        -- graph subtracts the parent's origin without undoing the parent rotation;
        -- all ancestor bind rotations then affect the child and its geometry.
        node.position = ToLocal(b.pivot, parentPivot)
        node.rotation = BlockbenchRotation(b.rotation)
        self.bones[b.name] = node
        self.basePos[b.name] = node.position
        self.baseRotation[b.name] = node.rotation
    end

    local faces, cubes = 0, 0
    for _, b in ipairs(data.bones) do
        local list = {}
        for _, c in ipairs(data.cubes) do
            if c.bone == b.name then table.insert(list, c) end
        end
        if #list > 0 then
            local geom = self.bones[b.name]:CreateComponent("CustomGeometry")
            geom:BeginGeometry(0, TRIANGLE_LIST)
            for _, c in ipairs(list) do
                faces = faces + EmitCube(geom, c, b.pivot, data.uvWidth, data.uvHeight, atlasInset)
                cubes = cubes + 1
            end
            geom:Commit()
            if material ~= nil then geom:SetMaterial(0, material) end
            geom.castShadows = true
        end
    end
    print(string.format("BlockCharacter: built %d bones, %d cubes, %d faces", #data.bones, cubes, faces))
    return self
end

--- 昼夜对角色的影响：1 = 白天原样（Blockbench 视口色），0 = 深夜（自发光降到保底、
--- 冷色调，同时接受真实点光）。只在变化超过 1/64 时写材质参数。
---@param k number
function M:SetSceneLight(k)
    if not self.material then return end
    k = math.floor(math.max(0, math.min(1, k)) * 64 + .5) / 64
    if k == self.sceneLight then return end
    self.sceneLight = k
    self.material:SetShaderParameter("scene_light", Variant(k))
end

-- 体素 quad 方向 → FaceCorners 的面名（体素数据已是 UrhoX 坐标，不需要翻 z）
local VOXEL_FACE = { "east", "west", "up", "down", "north", "south" }
local VOXEL_NORMAL_AXIS = { 1, 1, 2, 2, 3, 3 }

--- 体素版：数据来自 scripts/game/NomiVoxelData.lua（art/nomi_voxel/voxelize.py 生成）。
--- 每根骨骼一个 CustomGeometry，颜色写在顶点上；骨骼节点和动画与方块版共用。
--- variant（可选）：同一份体素数据换一套比例，不另做模型。
---   scale   = { 骨骼名 = 统一缩放 }（绕骨骼轴心，如头缩小）
---   stretch = { 骨骼名 = Y 向拉长 }（腿用；整体会抬高，脚仍踩在地上）
---   widen   = { x =, z =, skip = {骨骼名...} }（身体往中线收窄，skip 里的骨骼不收）
---@param parent Node
---@param data table
---@param variant table|nil
---@return BlockCharacter
function M.CreateVoxel(parent, data, variant)
    ---@type BlockCharacter
    local self = setmetatable({}, M)
    self.root = parent:CreateChild("VoxelCharacter")
    self.bones = {}
    self.basePos = {}
    self.time, self.phase, self.gait = 0.0, 0.0, 0.0
    self.air, self.crouch, self.armed, self.useTimer = 0.0, 0.0, 0.0, 0.0

    local unit = data.unit
    local ox, oy, oz = data.origin[1], data.origin[2], data.origin[3]
    local material = cache:GetResource("Material", "Materials/NomiVoxel.xml")
    if material == nil then
        print("BlockCharacter: voxel material not found")
    end

    -- 体型收窄（修长版用）：直接改几何和骨骼轴心的位置，不用节点非等比缩放——
    -- 父节点非等比缩放时子节点一转（摆臂、外套飘）就会剪切变形
    local wx, wz, zc = 1.0, 1.0, -1.0
    local widenSkip = {}
    if variant ~= nil and variant.widen ~= nil then
        wx, wz = variant.widen.x or 1.0, variant.widen.z or 1.0
        for _, name in ipairs(variant.widen.skip or {}) do widenSkip[name] = true end
    end
    ---@return number, number, number
    local function Shape(bone, x, y, z)
        if widenSkip[bone] then return x, y, z end
        return x * wx, y, zc + (z - zc) * wz
    end

    local pivots = {}
    for _, b in ipairs(data.bones) do
        pivots[b.name] = b.pivot
        local parentNode = b.parent and self.bones[b.parent] or self.root
        local node = parentNode:CreateChild(b.name)
        -- 子骨骼挂点 = 父骨骼形变后的空间里，子骨骼轴心所在的位置
        local owner = b.parent or b.name
        local cx, cy, cz = Shape(owner, b.pivot[1], b.pivot[2], b.pivot[3])
        local px0, py0, pz0 = 0.0, 0.0, 0.0
        if b.parent then
            local pp = pivots[b.parent]
            px0, py0, pz0 = Shape(b.parent, pp[1], pp[2], pp[3])
        end
        node.position = Vector3((cx - px0) * unit, (cy - py0) * unit, (cz - pz0) * unit)
        self.bones[b.name] = node
        self.basePos[b.name] = node.position
    end

    if variant ~= nil then
        local lift = 0.0
        for name, sc in pairs(variant.scale or {}) do
            local node = self.bones[name]
            if node ~= nil then node.scale = Vector3(sc, sc, sc) end
        end
        for name, sy in pairs(variant.stretch or {}) do
            local node = self.bones[name]
            if node ~= nil then
                node.scale = Vector3(1.0, sy, 1.0)
                -- 腿绕髋部拉长会往下伸，整个角色抬高同样的量，脚还踩在地上
                lift = math.max(lift, pivots[name][2] * (sy - 1.0) * unit)
            end
        end
        local root = self.bones.root
        if root ~= nil then
            root.position = root.position + Vector3(0.0, lift, 0.0)
            self.basePos.root = root.position
        end
    end

    -- 沿用当前施法/武器掌心坐标，只有所属骨骼变化；零肘角时挂点世界位姿不变。
    -- 惰性创建挂点，旧调用方不调用 HandSocket 时节点树与旧版一致。
    self.handSocketPositions = {}
    for _, side in ipairs({ "right", "left" }) do
        local owner = self.bones["forearm_" .. side] and ("forearm_" .. side) or ("arm_" .. side)
        local pivot = pivots[owner]
        if pivot then
            local x = side == "right" and 19 or -19
            local hx, hy, hz = Shape(owner, x, 33, -0.75)
            local px, py, pz = Shape(owner, pivot[1], pivot[2], pivot[3])
            self.handSocketPositions[side] = Vector3(hx - px, hy - py, hz - pz) * unit
        end
    end

    local palette = {}
    for i, c in ipairs(data.palette) do
        palette[i] = Color(c[1], c[2], c[3], 1.0)
    end

    local total, totalTris = 0, 0
    for _, b in ipairs(data.bones) do
        local quads = data.quads[b.name] or {}
        local hasTris = data.tris ~= nil and data.tris[b.name] ~= nil
        if #quads > 0 or hasTris then
            local px, py, pz = Shape(b.name, b.pivot[1], b.pivot[2], b.pivot[3])
            local bone = b.name
            local geom = self.bones[b.name]:CreateComponent("CustomGeometry")
            geom:BeginGeometry(0, TRIANGLE_LIST)
            for _, q in ipairs(quads) do
                local dir, layer, u, v, w, h = q[1], q[2], q[3], q[4], q[5], q[6]
                local color = palette[q[7]] or Color.WHITE
                -- 体素索引 → 体素坐标：x = i + ox, y = j + oy, z = k + oz
                local lo, hi
                local axis = VOXEL_NORMAL_AXIS[dir]
                local plane = layer + ((dir % 2 == 1) and 1 or 0) -- 正方向的面在格子远端
                if axis == 1 then
                    lo = { plane + ox, v + oy, u + oz }
                    hi = { plane + ox, v + h + oy, u + w + oz }
                elseif axis == 2 then
                    lo = { u + ox, plane + oy, v + oz }
                    hi = { u + w + ox, plane + oy, v + h + oz }
                else
                    lo = { u + ox, v + oy, plane + oz }
                    hi = { u + w + ox, v + h + oy, plane + oz }
                end
                local lx, ly, lz = Shape(bone, lo[1], lo[2], lo[3])
                local hx, hy, hz = Shape(bone, hi[1], hi[2], hi[3])
                local vlo = Vector3((lx - px) * unit, (ly - py) * unit, (lz - pz) * unit)
                local vhi = Vector3((hx - px) * unit, (hy - py) * unit, (hz - pz) * unit)
                local normal, c = FaceCorners(VOXEL_FACE[dir], vlo, vhi)
                for _, k in ipairs({ 1, 2, 3, 1, 3, 4 }) do
                    geom:DefineVertex(c[k])
                    geom:DefineNormal(normal)
                    geom:DefineColor(color)
                end
            end
            -- 斜面三角形（台阶切成的 45° 楔形），顶点已按正面朝外排好
            local tris = data.tris and data.tris[b.name] or nil
            if tris ~= nil then
                for _, t in ipairs(tris) do
                    local color = palette[t[10]] or Color.WHITE
                    local p = {}
                    for n = 0, 2 do
                        local vx, vy, vz = Shape(bone, t[n * 3 + 1] + ox, t[n * 3 + 2] + oy, t[n * 3 + 3] + oz)
                        p[n + 1] = Vector3((vx - px) * unit, (vy - py) * unit, (vz - pz) * unit)
                    end
                    local normal = (p[2] - p[1]):CrossProduct(p[3] - p[1]):Normalized()
                    for n = 1, 3 do
                        geom:DefineVertex(p[n])
                        geom:DefineNormal(normal)
                        geom:DefineColor(color)
                    end
                end
                totalTris = totalTris + #tris
            end
            geom:Commit()
            if material ~= nil then geom:SetMaterial(0, material) end
            geom.castShadows = true
            total = total + #quads
        end
    end
    print(string.format("BlockCharacter: built voxel character, %d bones, %d quads, %d slope tris",
        #data.bones, total, totalTris))
    return self
end

--- 角色拥有的掌心节点；调用方只挂子节点，不删除/移动此节点。
--- 无肘时复用 arm 下已有 SpellPalm / hand_left；有肘时位于 forearm 末端掌心。
---@param side string 'right'|'left'
---@return Node|nil
function M:HandSocket(side)
    assert(side == "right" or side == "left", "HandSocket side must be right or left")
    local locator = self.bones[side == "right" and "RightHandLocator" or "LeftHandLocator"]
    if locator then return locator end
    local owner = self.bones["forearm_" .. side] or self.bones["arm_" .. side]
    if owner == nil then return nil end
    local name = side == "right" and "SpellPalm" or "hand_left"
    local socket = owner:GetChild(name, false)
    if socket ~= nil then return socket end
    local position = self.handSocketPositions and self.handSocketPositions[side]
    -- 历史 Blockbench 路径没有体素掌心标定，不猜测挂点。
    if position == nil then return nil end
    socket = owner:CreateChild(name)
    socket.position = position
    return socket
end

---@param name string
---@param pitch number 绕 X（正值：骨骼下端往后摆）
---@param yaw number 绕 Y
---@param roll number 绕 Z（正值：骨骼下端往 +X 摆）
function M:SetBone(name, pitch, yaw, roll)
    local node = self.bones[name]
    if node == nil then return end
    local bind = self.baseRotation and self.baseRotation[name]
    node.rotation = bind and (bind * Quaternion(pitch, yaw, roll)) or Quaternion(pitch, yaw, roll)
end

function M:TriggerUse()
    self.useTimer = 0.3
end

function M:IsUsing()
    return self.useTimer > 0.0
end

local function AnimationValue(value, headYaw)
    if type(value) == "table" then return value.headYaw * headYaw end
    return value
end

local ANIMATION_CHANNELS = { "rotation", "position", "scale" }
local ZERO_ROTATION = { 0, 0, 0 }
local ARM_SIDES = { "right", "left" }

-- The source clips use linear Euler channels (not quaternion interpolation).
-- Preserve sparse timestamps and constants, with endpoint holding like BB.
function M.SampleAnimationChannel(frames, time, fallback, headYaw)
    if frames == nil or #frames == 0 then return fallback, fallback, fallback end
    -- Constant tracks need no key search or interpolation.
    if #frames == 1 then
        local key = frames[1]
        return AnimationValue(key[2], headYaw or 0), AnimationValue(key[3], headYaw or 0), AnimationValue(key[4], headYaw or 0)
    end
    local first, last = frames[1], frames[#frames]
    local a, b = first, first
    if time >= last[1] then
        a, b = last, last
    elseif time > first[1] then
        local lo, hi = 1, #frames
        while hi - lo > 1 do
            local mid = math.floor((lo + hi) / 2)
            if frames[mid][1] <= time then lo = mid else hi = mid end
        end
        a, b = frames[lo], frames[hi]
    end
    local u = b[1] > a[1] and (time - a[1]) / (b[1] - a[1]) or 0
    local yaw = headYaw or 0
    local ax, ay, az = AnimationValue(a[2], yaw), AnimationValue(a[3], yaw), AnimationValue(a[4], yaw)
    return ax + (AnimationValue(b[2], yaw) - ax) * u,
        ay + (AnimationValue(b[3], yaw) - ay) * u,
        az + (AnimationValue(b[4], yaw) - az) * u
end

local function ClipChannel(clip, name, channel, time, fallback, yaw)
    local track = clip.tracks[name]
    return M.SampleAnimationChannel(track and track[channel], time, fallback, yaw)
end

-- One normalized foot cycle drives every body/cloth/hair channel. Moving is
-- always the run clip (no walk gait); idle blends into it by speed.
function M:UpdateImportedLocomotion(dt, s, speed, k)
    local clips = self.animations
    local moving = s.onGround and Clamp((speed - 0.12) / 0.68, 0.0, 1.0) or 0.0
    self.bbMotion = Lerp(self.bbMotion, moving, k)
    -- Distance-driven cadence: the source .6667s run covers 7.2m; slower
    -- (aiming) runs slow the cycle down instead of sliding the feet.
    local stride = 7.2 * clips.run.length
    if moving > 0 then self.bbCycle = (self.bbCycle + dt * speed / stride) % 1 end
    self.phase = self.bbCycle * math.pi * 2
    local idleT = self.time % clips.idle.length
    local runT = self.bbCycle * clips.run.length
    local idleW, runW = 1 - self.bbMotion, self.bbMotion
    local yaw = s.headYaw or 0
    for _, bone in ipairs(self.bindBones) do
        local name = bone.name
        local node = self.bones[name]
        -- Reset every imported transform each frame before later combat/seat
        -- overlays. Unkeyed limbs must not keep last frame's attack pose.
        for _, channel in ipairs(ANIMATION_CHANNELS) do
            local fallback = channel == "scale" and 1 or 0
            local x, y, z
            if runW == 0 then
                x, y, z = ClipChannel(clips.idle, name, channel, idleT, fallback, yaw)
            elseif idleW == 0 then
                x, y, z = ClipChannel(clips.run, name, channel, runT, fallback, yaw)
            else
                local ix, iy, iz = ClipChannel(clips.idle, name, channel, idleT, fallback, yaw)
                local rx, ry, rz = ClipChannel(clips.run, name, channel, runT, fallback, yaw)
                x, y, z = ix * idleW + rx * runW, iy * idleW + ry * runW, iz * idleW + rz * runW
            end
            if channel == "rotation" then
                -- BB adds animated Euler angles to bind Euler angles BEFORE
                -- composing ZYX. bindQuaternion * deltaQuaternion is different.
                local bind = bone.rotation or ZERO_ROTATION
                node.rotation = BlockbenchRotation({ bind[1] + x, bind[2] + y, bind[3] + z })
            elseif channel == "position" then
                node.position = self.basePos[name] + Vector3(x * UNIT, y * UNIT, -z * UNIT)
            else
                node.scale = Vector3(x, y, z)
            end
        end
    end
    local function AddPose(name, pitch, roll)
        local node = self.bones[name]
        if node then node.rotation = node.rotation * Quaternion(pitch, 0, roll or 0) end
    end
    AddPose("leg_right", -28 * self.air - 30 * self.crouch)
    AddPose("leg_left", 14 * self.air - 30 * self.crouch)
    AddPose("body", 14 * self.crouch)
    AddPose("head", -10 * self.crouch)
    AddPose("arm_right", 0, 30 * self.air)
    AddPose("arm_left", 0, -30 * self.air)
    local root = self.bones.root
    root.position = root.position + Vector3(0, -self.crouch * 0.12, 0)
    -- Preserve the existing spell/use base pose; CombatAnim still applies last.
    local use = self.useTimer > 0 and self.useTimer / 0.3 * 25 or 0
    for _, side in ipairs(ARM_SIDES) do
        if side == "right" or s.aiming then
            local name = "arm_" .. side
            local node = self.bones[name]
            local pitch = (side == "right" and -80 - use or -70) + (s.aimPitch or 0) * 0.6
            node.rotation = node.rotation:Slerp(self.baseRotation[name] * Quaternion(pitch, 0, 0), self.armed)
        end
    end
end

---@param timeStep number
---@param s table { moveSpeed, onGround, armed, aiming, crouching, aimPitch }
function M:Update(timeStep, s)
    if M.debugMoveSpeed ~= nil then
        -- 截图验证用：强制一个移动速度看跑步姿态；正常游戏为 nil
        s = { moveSpeed = M.debugMoveSpeed, onGround = true, armed = s.armed, aiming = s.aiming,
              crouching = s.crouching, aimPitch = s.aimPitch }
    end
    local dt = math.min(timeStep, 0.1)
    self.time = self.time + dt
    self.useTimer = math.max(0.0, self.useTimer - dt)
    local k = 1.0 - math.exp(-10.0 * dt)

    local speed = s.moveSpeed or 0.0
    local targetGait = s.onGround and Clamp(speed / 5.0, 0.0, 1.7) or 0.0
    self.gait = Lerp(self.gait, targetGait, k)
    self.air = Lerp(self.air, s.onGround and 0.0 or 1.0, k)
    self.crouch = Lerp(self.crouch, s.crouching and 1.0 or 0.0, k)
    self.armed = Lerp(self.armed, (s.armed or s.aiming) and 1.0 or 0.0, k)
    if self.animations then
        self:UpdateImportedLocomotion(dt, s, speed, k)
        return
    end
    self.phase = self.phase + dt * (3.0 + speed * 1.5)

    local t = self.time
    local g = math.min(self.gait, 1.3)
    local swing = math.sin(self.phase) * 38.0 * g
    local stride = math.sin(self.phase)
    local counterBody = math.sin(self.phase) * 3.5 * g
    local idle = 1.0 - math.min(self.gait, 1.0)
    local breath = math.sin(t * 2.2)

    -- 根节点：走路上下颠、蹲下降低、空中不动
    local bob = math.abs(math.sin(self.phase)) * 0.035 * g + breath * 0.004 * idle
    self.bones.root.position = self.basePos.root + Vector3(0.0, bob - self.crouch * 0.12, 0.0)

    -- 腿：前后交替；空中收腿；蹲下前屈
    local airLegR, airLegL = -28.0 * self.air, 14.0 * self.air
    self:SetBone("leg_right", -swing + airLegR - self.crouch * 30.0, 0, 0)
    self:SetBone("leg_left", swing + airLegL - self.crouch * 30.0, 0, 0)

    -- 身体：跑起来前倾，蹲下前倾
    self:SetBone("body", g * 6.0 + self.crouch * 14.0, counterBody, 0)

    -- 手臂：与腿反向摆；A 字外张；空中张开；持械时右手前举
    local spread = 6.0 + breath * 1.5 * idle + self.air * 30.0
    local armR = swing * 0.8
    local armL = -swing * 0.8
    local use = self.useTimer > 0.0 and (self.useTimer / 0.3) * 25.0 or 0.0
    armR = Lerp(armR, -80.0 + (s.aimPitch or 0.0) * 0.6 - use, self.armed)
    if s.aiming then
        armL = Lerp(armL, -70.0 + (s.aimPitch or 0.0) * 0.6, self.armed)
    end
    -- 绕 Z 正转把下端甩向 +X：右臂（+X 侧）取正值外张，左臂取负值
    self:SetBone("arm_right", armR, 0, spread)
    self:SetBone("arm_left", armL, 0, -spread)
    -- 基础层归零，CombatAnim / SeatPose 在 Update 之后覆盖；不叠旧整臂角。
    self:SetBone("forearm_right", 0, 0, 0)
    self:SetBone("forearm_left", 0, 0, 0)

    -- 头：抵消一点身体前倾，待机时轻微左右看
    local headYaw = math.sin(t * 0.7) * 6.0 * idle
    self:SetBone("head", -g * 4.0 - self.crouch * 10.0 + breath * 1.0 * idle, headYaw, 0)
    -- 肩前发束挂在身体上（不跟头点头，免得扫进肩膀），只跟一半的左右转头
    -- The two side tufts hang below the buns. They lag the head and swing
    -- sideways with the stride, instead of reading as one rear hair sheet.
    local tuftWind = stride * 4.5 * g + math.sin(t * 2.4 + .8) * 1.5 * idle
    self:SetBone("hair_locks", tuftWind * .25, headYaw * .25, tuftWind)
    -- 帽兜：挂在外套上半，跑起来稍微往后掀
    self:SetBone("hood", g * 5.0 + self.air * 8.0 + math.sin(t * 5.0 + 0.6) * 0.8 * g, 0, 0)
    -- 背后长发：跟一半转头，跑起来往后飘一点
    -- Keep the short nape close to the neck. This prevents the old rear-hair
    -- interpretation from swinging through the shoulders.
    self:SetBone("hair_back", 1.0 + g * 3.0 + self.air * 4.0 + math.sin(t * 4.0) * .7 * g, headYaw * .15, -tuftWind * .25)

    -- 裙摆、斗篷：随速度往后飘，带一点抖动
    local clothLag = math.sin(self.phase - .42)
    self:SetBone("skirt", g * 4.0 + self.air * 7.0 + clothLag * 2.0 * g, 0, -stride * 1.5 * g)
    self:SetBone("cloak", g * 6.0 + self.air * 10.0 + clothLag * 2.5 * g, 0, -stride * 2.0 * g)

    -- The YSM skirt is made from 24 narrow pleats. Keep the ring coherent while
    -- letting the leading side follow the thigh by a small amount. The previous
    -- single-bone sway left every pleat rigid in the game and made the baked
    -- cloth motion disappear at runtime.
    for name, node in pairs(self.bones) do
        local n = string.match(name, "^NomiPleatSwing(%d+)_(%d+)$")
        if n ~= nil then
            local section = tonumber(n) or 0
            local side = tonumber(string.match(name, "_(%d+)$")) or 0
            local phase = self.phase + section * 0.28 + side * 0.12
            local front = section >= 9 and section <= 11
            local back = section >= 3 and section <= 5
            local follow = front and 1.0 or (back and -0.72 or 0.15)
            local pleatPitch = follow * (8.0 * g) + math.sin(phase) * (2.0 + 2.0 * g)
            self:SetBone(name, pleatPitch, 0, math.sin(phase * 0.5) * 0.8 * g)
        end
    end
    -- 体素版外套：上半从肩部轻微后仰，下摆从腰部往后飘、左右荡（碎条挂在下摆上继续叠加）
    local wave = math.sin(t * 5.0 + 0.6)
    self:SetBone("coat_upper", 2.0 + g * 5.0 + self.air * 5.0 + wave * 0.8 * g, 0, 0)
    local coatBack = 3.0 + g * 12.0 + self.air * 15.0 + math.sin(self.phase - .5) * (1.5 + 4.0 * g)
    self:SetBone("coat_lower", coatBack, stride * 2.5 * g, math.sin(self.phase * 0.5 + 0.3) * 2.0 * g)
    -- Secondary coat panels lag the waist by a few degrees. This preserves the
    -- heavy-cloth silhouette and prevents the front and back panels from lifting
    -- like separate rigid strips when the character runs.
    for name, _ in pairs(self.bones) do
        local side, section, part = string.match(name, "^NomiCoat([LR])(%d+)(Hip|Hem)$")
        if section ~= nil then
            local i = tonumber(section) or 0
            local sign = side == "L" and 1.0 or -1.0
            local lag = math.sin(self.phase - 0.35 + i * 0.18) * (1.2 + 2.2 * g)
            local depth = part == "Hem" and 0.7 or 0.35
            self:SetBone(name, coatBack * depth + lag, sign * lag * 0.18, 0)
        end
    end
    -- 碎条：方块版是 cloak_strip_1..6，体素版是 cloak_strip_r / _l / _b
    local i = 0
    for name, _ in pairs(self.bones) do
        if string.sub(name, 1, 12) == "cloak_strip_" then
            i = i + 1
            local flutter = math.sin(t * (6.0 + i * 0.7) + i * 1.3) * (3.0 + 9.0 * g)
            -- 体素版碎条挂在外套下摆下面，角度会叠加，所以基础量小一些
            local onCoat = self.bones.coat_lower ~= nil
            local back = onCoat and (3.0 + 14.0 * g + 18.0 * self.air) or (6.0 + 26.0 * g + 30.0 * self.air)
            self:SetBone(name, back + flutter, 0, 0)
        end
    end

    -- 丸子头和丝带：跟着步子晃
    local sway = math.sin(self.phase * 2.0) * 5.0 * g + math.sin(t * 1.6) * 2.0 * idle
    self:SetBone("bun_right", sway, 0, 0)
    self:SetBone("bun_left", -sway, 0, 0)
end

return M
