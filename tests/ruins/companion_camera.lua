local support = dofile('tests/combat/core_support.lua')
local near = support.near
local controller = assert(io.open('scripts/ruins/NomiController.lua'))
local source = controller:read('*a')
controller:close()
local focus = assert(source:match('(function N:UpdateCompanionCamera%b().-\nend)'))
local methods = {}
local width, height = 1280, 720
local env = setmetatable({
    N = methods,
    WrapDeg = function(a) return (a + 180) % 360 - 180 end,
    Quaternion = function(angle, axis) return Quaternion(angle * axis.x, angle * axis.y, angle * axis.z) end,
    Sphere = function(center, radius) return {center = center, radius = radius} end,
    graphics = {GetWidth = function() return width end, GetHeight = function() return height end},
}, {__index = _G})
assert(load(focus, 'production companion camera', 't', env))()

local node, camera, hides, restores = {}, {}, 0, 0
local obstruction
local companion = {position = Vector3(3, 1, 5), heading = -24}
local player = setmetatable({
    nomi = {root = {
        SetDeepEnabled = function(_, enabled) assert(not enabled); hides = hides + 1 end,
        ResetDeepEnabled = function() restores = restores + 1 end,
    }},
    CameraNode = function() return node end,
    Camera = function() return camera end,
    aimMask = 9,
    world = {SphereCast = function(_, sphere, direction, length, mask)
        near(sphere.radius, .10)
        near(direction:Length(), 1)
        assert(mask == 9 and length > 0)
        return {hit = obstruction ~= nil, distance = obstruction}
    end},
}, {__index = methods})
local base = Vector3(5, 4, 1)
local rotation = Quaternion(10, 30, 0)
local function frame(dt, target, worldFraction)
    node.worldPosition, node.worldRotation, camera.fov = base, rotation, 55
    player:UpdateCompanionCamera(dt, target, worldFraction)
end
frame(.125, companion)
near(camera.fov, 52.5)
frame(.0625, nil)
assert(camera.fov > 52.5 and camera.fov < 55)
frame(.1875, companion)
near(camera.fov, 50)
assert(hides == 1 and restores == 0)
local center = player.companionShot.center
local fromCenter = node.worldPosition - center
near(math.sqrt(fromCenter.x ^ 2 + fromCenter.z ^ 2), 2.75)
for _, aspect in ipairs({390 / 844, 16 / 9, 4 / 3}) do
    local worldFraction=aspect<1 and .283 or .592
    width = height * aspect
    frame(.016, companion, worldFraction)
    local q = node.worldRotation
    local view = Quaternion(q.w, -q.x, -q.y, -q.z) * (center - node.worldPosition)
    local projectedX = .5 + .5 * view.x / (view.z * math.tan(math.rad(camera.fov / 2)) * aspect)
    assert(view.z > 0 and math.abs(projectedX - worldFraction*.52) < .003)
end
obstruction = 1.1
frame(.016, companion)
near((node.worldPosition - center):Length(), 1.06)
obstruction = nil
base = Vector3(2, 2, 8)
frame(.125, nil)
near(camera.fov, 52.5)
frame(.125, nil)
near(camera.fov, 55)
assert(node.worldPosition == base and node.worldRotation == rotation)
assert(restores == 1 and hides == 1 and not player.companionShot)
frame(.016, nil)
assert(restores == 1 and hides == 1)
print('PASS companion camera framing, obstruction, reversible 250ms focus and gameplay restore')
