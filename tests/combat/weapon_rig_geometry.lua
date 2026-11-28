package.path = "scripts/?.lua;tests/combat/?.lua;" .. package.path
local Mock = require("weapon_mock")
local Geometry = require("combat.WeaponRigGeometry")
local Builder = require("combat.WeaponBuilder")
local Catalog = require("combat.WeaponCatalog")
assert(not package.loaded["combat.WeaponRig"], "geometry must load independently of the rig")

local scene = Mock.Node("scene")
local world = Mock.World(scene)
local pivot = scene:CreateChild("bow")
local config = Catalog.DefaultWeapon("bow")
config.weapon = "bow"
local blueprint = assert(Builder.Compile(config))
local layers = Geometry.BuildRevealLayers(world, pivot, blueprint, "bow")
local nocked, tip, cells = Geometry.BuildNockedArrow(world, pivot, blueprint)
local strings, flights = {}, {}
Geometry.BuildBowStrings(world, pivot, blueprint, strings)
Geometry.BuildFlightArrows(scene, world, blueprint, cells, tip, flights)

assert(#layers == 6 and #strings == 2 and #flights == 12)
for _, pool in ipairs({layers, strings, {nocked}}) do
    for _, mesh in ipairs(pool) do
        assert(mesh.node.parent == pivot and not mesh.node.enabled)
    end
end
assert(tip > 0)
for _, mesh in ipairs(flights) do
    assert(mesh.root.parent == scene and not mesh.root.enabled)
    assert(mesh.node.parent == mesh.root and mesh.node.enabled)
    Mock.Near(mesh.tip, tip)
    Mock.Near(mesh.node.position.z, nocked.minimum.z - tip)
end

Geometry.DisposeFlights(world, flights)
for _, mesh in ipairs(flights) do assert(mesh.root.removed) end
assert(not pivot.removed and not nocked.node.removed)
Geometry.Dispose(world, nocked)
Geometry.DisposePool(world, layers)
Geometry.DisposePool(world, strings)
assert(world.created == 21 and world.removed == world.created)
for _, volume in ipairs(world.volumes) do
    assert(volume.collisionLayer == 0 and volume.collisionMask == 0)
    assert(volume.node.removed and volume.material.disposed)
end
print("PASS independent weapon geometry, flight roots and pool disposal")
