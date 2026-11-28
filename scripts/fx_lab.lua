-- 临时实验：把攻击特效里几种候选"金色"按 加色/不发光 两种材质各画一次，
-- 用来把渲染出来的像素值和使用者截图里的 (224,178,83) 对照，定位粒子来源。
local VoxelFX = require('dragon.VoxelFX')

local COLORS = {
    { 'heavy-cream', 1.0, 1.0, .88 },
    { 'heavy-gold', 1.0, .72, .28 },
    { 'spell-gold', 1.0, .76, .32 },
    { 'ramp-gold2', 1.0, .82, .38 },
    { 'fly-gold', 1.0, .74, .30 },
    { 'rewind-gold', 1.0, .94, .73 },
    { 'preset', 224 / 255, 178 / 255, 83 / 255 },
    { 'sigil-gold', 1.0, .80, .36 },
}

local scene_, pools_ = nil, {}

local function CellPosition(index, variant)
    local col = (index - 1) % 4
    local row = math.floor((index - 1) / 4)
    local x = -3.6 + col * 2.4
    local y = 2.4 - row * 2.2 - (variant == 1 and 0 or 1.0)
    return Vector3(x, y, 0)
end

function Start()
    scene_ = Scene()
    scene_:CreateComponent('Octree')

    local cameraNode = scene_:CreateChild('Camera')
    local camera = cameraNode:CreateComponent('Camera')
    camera.orthographic = true
    camera.orthoSize = 8.0
    camera.nearClip = .1
    camera.farClip = 60
    cameraNode.position = Vector3(0, 0, -10)

    local zoneNode = scene_:CreateChild('Zone')
    local zone = zoneNode:CreateComponent('Zone')
    zone.boundingBox = BoundingBox(Vector3(-100, -100, -100), Vector3(100, 100, 100))
    zone.ambientColor = Color(0, 0, 0)
    zone.fogColor = Color(0, 0, 0)
    zone.fogStart = 200
    zone.fogEnd = 400
    zone.tonemapMode = TONEMAP_MODE_ACES
    zone:SetBloomMode(BLOOM_MODE_LEGACY)
    zone.bloomThreshold = 1.15
    zone.bloomWeight = 0.18

    renderer:SetViewport(0, Viewport:new(scene_, camera))

    -- 纯黑背景板，避免清屏色干扰取样
    local back = scene_:CreateChild('Backdrop')
    local model = back:CreateComponent('StaticModel')
    model:SetModel(cache:GetResource('Model', 'Models/Box.mdl'))
    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource('Technique', 'Techniques/NoTextureUnlit.xml'))
    mat:SetShaderParameter('MatDiffColor', Variant(Color(0, 0, 0, 1)))
    model:SetMaterial(mat)
    model.castShadows = false
    back.position = Vector3(0, 0, 6)
    back.scale = Vector3(60, 60, .2)

    local addRoot = scene_:CreateChild('AdditiveRow')
    local opaqueRoot = scene_:CreateChild('OpaqueRow')
    for i, c in ipairs(COLORS) do
        local color = Color(c[2], c[3], c[4], 1)
        for variant = 1, 2 do
            local pool = VoxelFX.Motes(variant == 1 and addRoot or opaqueRoot,
                'Cell_' .. c[1] .. '_' .. variant, 1, 'square', variant == 1)
            local p = pool:Spawn {
                pos = CellPosition(i, variant),
                vel = Vector3.ZERO,
                life = 9999,
                size = .34,
                colors = { color },
            }
            if p ~= nil then p.age = 0 end
            pools_[#pools_ + 1] = pool
        end
    end
    print('FXLAB ready, cells=' .. #pools_)
end

function Update(eventType, eventData)
    local dt = eventData['TimeStep']:GetFloat()
    for _, pool in ipairs(pools_) do pool:Update(dt) end
end

SubscribeToEvent('Update', 'Update')

function Stop()
    pools_ = {}
    scene_ = nil
end
