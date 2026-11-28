-- Damage can leave a single connected island in its original static body.
-- Only ordinary destructible scenery participates. Physics still decides whether
-- the exposed lower faces touch another collidable grid.
local M = {}
local CELL_BUDGET, FACE_BUDGET, RAY_BUDGET = 2048, 512, 32
local pending, queue = {}, {}
local first, last = 1, 0

function M.Queue(volume)
    if not volume or pending[volume] then return end
    pending[volume] = true
    last = last + 1
    queue[last] = {volume = volume, cursor = 0, faces = {}}
end

-- Never call methods on a queued component until the live world returns it.
-- Severing, eviction or scene teardown can remove it before the next slice.
local function FindLive(world, key)
    for i = 0, world:GetVolumeCount() - 1 do
        local v = world:GetVolume(i)
        if v == key then return v end
    end
end

local function Bounds(volume, dims)
    local size = volume.voxelSize
    return BoundingBox(Vector3.ZERO, Vector3(dims.x * size, dims.y * size, dims.z * size))
        :Transformed(volume:GetNode().worldTransform)
end

-- face + .015 m
--      | downward .075 m, ignoring the damaged volume
-- face - .060 m
-- Compute the possible supports from live grid extents at decision time. A
-- collider hull, rendered mesh bound or cached terrain height can miss a ledge.
local function SupportBounds(world, volume, job, previous)
    local size = volume.voxelSize
    local box = BoundingBox(Vector3(job.minX+.5,job.minY,job.minZ+.5)*size,
        Vector3(job.maxX+.5,job.maxY,job.maxZ+.5)*size):Transformed(volume:GetNode().worldTransform)
    local nearby, unchanged, canSupport = {}, previous ~= nil, false
    for i = 0, world:GetVolumeCount() - 1 do
        local v = world:GetVolume(i)
        if v and v ~= volume and (v.collisionLayer & volume.collisionMask) ~= 0 then
            local node, grid = v:GetNode(), v:GetGrid()
            local vd = grid:GetDimensions()
            local b = Bounds(v, vd)
            b.min = b.min - Vector3(.001, .016, .001)
            b.max = b.max + Vector3(.001, .061, .001)
            if box:IsInsideFast(b) ~= OUTSIDE then
                -- Include non-supporting foreground grids too: the native
                -- single ray can select one instead of a supporting grid.
                local k = #nearby + 1
                local c = {volume=v, box=b, transform=node.worldTransform, dims=vd,
                    size=v.voxelSize, mask=v.collisionMask, enabled=v:IsEnabledEffective(),
                    collidable=v:IsCollidable(), model=v.voxelModelName}
                canSupport = canSupport or (c.collidable and c.mask ~= 0)
                local old = previous and previous[k]
                if unchanged then
                    c.occupancy = v:GetAttribute("Voxel Data")
                    unchanged = old and old.volume == v and old.transform == c.transform
                        and old.dims == vd and old.size == c.size and old.mask == c.mask
                        and old.enabled == c.enabled and old.collidable == c.collidable
                        and old.model == c.model and old.occupancy == c.occupancy
                end
                nearby[k] = c
            end
        end
    end
    return nearby, unchanged and #previous == #nearby, canSupport
end

local function HasSupport(world, volume, face)
    local hit = world:RaycastGridSingle(Ray(face + Vector3(0,.015,0), Vector3.DOWN), .075, volume.collisionMask, volume)
    return hit.hit and hit.volume.collisionMask ~= 0 and hit.volume:IsCollidable() and hit.normal.y > .3
end

local function Supported(world, volume, dims, job)
    local node, size = volume:GetNode(), volume.voxelSize
    local nearby, unchanged, canSupport = SupportBounds(world, volume, job, job.nearby)
    if not canSupport then return false end
    local same = unchanged and job.transform == node.worldTransform and job.size == size and job.mask == volume.collisionMask
    local firstFace = same and job.nextFace or 1
    local rays = 0
    for i = firstFace, math.min(#job.faces, firstFace + FACE_BUDGET - 1) do
        local cell = job.faces[i]
        local y, column = cell % dims.y, cell // dims.y
        local face = node:LocalToWorld(Vector3((column // dims.z + .5) * size, y * size, (column % dims.z + .5) * size))
        for _, c in ipairs(nearby) do
            if c.mask ~= 0 and c.collidable and c.box:IsInside(face) ~= OUTSIDE then
                if HasSupport(world, volume, face) then return true end
                rays = rays + 1
                break
            end
        end
        if i == #job.faces then return false end
        job.nextFace = i + 1
        if rays == RAY_BUDGET then break end
    end
    -- Only bind snapshots on a yield. Buffer equality compares real occupancy
    -- bytes, including edits preserving solid count. Re-read poses and registry
    -- order on resume before trusting negative probes from an earlier frame.
    for _, c in ipairs(nearby) do c.occupancy = c.occupancy or c.volume:GetAttribute("Voxel Data") end
    job.nearby, job.transform, job.size, job.mask = nearby, node.worldTransform, size, volume.collisionMask
    return nil
end

-- No grid pointer, partially filled world volume or support verdict survives a
-- yield. Voxel Data is the engine's occupancy buffer (Variant value equality).
-- It also catches edits preserving solid count and edits outside damage events.
local function CollectFaces(world, job, volume, grid, dims)
    local total = dims.x * dims.y * dims.z
    local occupancy = volume:GetAttribute("Voxel Data")
    if job.occupancy ~= occupancy or job.dims ~= dims then
        job.cursor, job.faces, job.below, job.nearby = 0, {}, false, nil
        job.occupancy, job.dims = occupancy, dims
        job.minX, job.minY, job.minZ = dims.x, dims.y, dims.z
        job.maxX, job.maxY, job.maxZ = 0, 0, 0
    end
    local stop = math.min(total, job.cursor + CELL_BUDGET)
    for cell = job.cursor, stop - 1 do
        local y, column = cell % dims.y, cell // dims.y
        local x, z = column // dims.z, column % dims.z
        local solid = grid:IsSolid(x, y, z)
        if solid and (y == 0 or not job.below) then
            -- Cheap common case: one real contact can finish a grounded large
            -- structure without walking the rest of its grid.
            if #job.faces == 0 and stop < total then
                local face = volume:GetNode():LocalToWorld(Vector3(x+.5, y, z+.5)*volume.voxelSize)
                if HasSupport(world, volume, face) then return true, true end
            end
            job.faces[#job.faces + 1] = cell
            job.minX, job.minY, job.minZ = math.min(job.minX,x), math.min(job.minY,y), math.min(job.minZ,z)
            job.maxX, job.maxY, job.maxZ = math.max(job.maxX,x), math.max(job.maxY,y), math.max(job.maxZ,z)
        end
        job.below = solid
    end
    job.cursor = stop
    return stop == total
end

local function PrepareFragment(piece, volume)
    local node = volume:GetNode()
    -- The scene serializer exposes all three grids as native buffers. Copy the
    -- live values together, including palette indices and baked interior flags.
    for _, attr in ipairs({"Voxel Data", "Material Data", "Interior Data"}) do
        local data = volume:GetAttribute(attr)
        piece:SetAttribute(attr, data)
    end
    piece:SetPaletteBank(volume:GetPaletteBank())
    piece.material = volume.material
    piece.destructible, piece.evictable = volume.destructible, volume.evictable
    piece.density, piece.friction, piece.restitution = volume.density, volume.friction, volume.restitution
    piece.collisionLayer, piece.collisionMask = volume.collisionLayer, 0
    piece.collisionGroup = volume.collisionGroup
    piece.gravityFactor, piece.useGravity, piece.ccdEnabled = 1.0, true, true
    local pieceNode = piece:GetNode()
    pieceNode.name, pieceNode.worldScale = node.name .. "_Fallen", node.worldScale
end

local function Release(world, volume, dims)
    local node = volume:GetNode()
    local count, mask = volume:GetGrid():GetSolidCount(), volume.collisionMask
    local piece = world:CreateVolume(dims.x, dims.y, dims.z, volume.voxelSize, node.worldPosition, node.worldRotation)
    local pieceNode = piece:GetNode()
    local ok, err = pcall(function()
        PrepareFragment(piece, volume)
        assert(piece:GetGrid():GetSolidCount() == count, "incomplete structural voxel copy")
        world:FinalizeVolumeAsDynamic(piece)
        piece:RebuildGeometry()
    end)
    if not ok then
        world:RemoveVolume(piece)
        piece:Dispose()
        pieceNode:Dispose()
        error(err, 0)
    end
    local record = {volumeId = volume.volumeId, fragmentId = piece.volumeId,
        voxels = count, anchored = false, position = node.worldPosition}
    -- The new body is complete but masked. Swap ownership between solver steps.
    volume.collisionMask = 0
    world:RemoveVolume(volume)
    volume:Dispose()
    node:Dispose()
    piece.collisionMask = mask
    piece:Activate()
    return record
end

local function Step(world, job)
    local volume = FindLive(world, job.volume)
    if volume and volume.destructible and volume:IsStatic() and volume:IsCollidable()
        and volume.collisionMask ~= 0 and volume:IsEnabledEffective() then
        local grid = volume:GetGrid()
        if grid:GetSolidCount() > 0 then
            local dims = grid:GetDimensions()
            local ready, grounded = CollectFaces(world, job, volume, grid, dims)
            if grounded then return true end
            if not ready then return false end
            local supported = Supported(world, volume, dims, job)
            if supported == nil then return false end
            if not supported then return true, Release(world, volume, dims) end
        end
    end
    return true
end

function M.Update(world)
    local job = queue[first]
    if not job then return end
    local done, record = Step(world, job)
    if done then
        pending[job.volume] = nil
    else
        last = last + 1
        queue[last] = job
    end
    queue[first] = nil
    first = first + 1
    if first > last then first, last = 1, 0 end
    return record, record and job.volume
end

function M.Reset()
    pending, queue, first, last = {}, {}, 1, 0
end
return M
