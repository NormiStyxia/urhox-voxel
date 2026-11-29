-- Pure-Lua voxel sculpting for large models. No engine calls: the same module
-- runs inside the game and in the offline three-view preview.
-- Cells are integer coordinates; shapes are authored in metres at cell centres.
local Sculpt = {}
local G = {}
G.__index = G
local floor, ceil, abs, max, min, sqrt = math.floor, math.ceil, math.abs, math.max, math.min, math.sqrt

-- Column-major key keeps one column's cells adjacent after sorting.
local function key(x, y, z) return ((x + 256) * 512 + (z + 256)) * 512 + (y + 256) end
Sculpt.Key = key

---@param size number metres per cell
function Sculpt.New(size)
    return setmetatable({ size = size, cells = {} }, G)
end

function G:Set(x, y, z, m) self.cells[key(x, y, z)] = m end
function G:Get(x, y, z) return self.cells[key(x, y, z)] end
function G:Clear(x, y, z) self.cells[key(x, y, z)] = nil end
function G:Center(x, y, z)
    local s = self.size
    return (x + .5) * s, (y + .5) * s, (z + .5) * s
end
function G:Cell(v) return floor(v / self.size) end

-- fn(X, Y, Z, x, y, z, current) -> material | false (carve) | nil (keep)
function G:Shape(x0, y0, z0, x1, y1, z1, fn)
    local s, cells = self.size, self.cells
    local i0, i1 = floor(min(x0, x1) / s), ceil(max(x0, x1) / s) - 1
    local j0, j1 = floor(min(y0, y1) / s), ceil(max(y0, y1) / s) - 1
    local k0, k1 = floor(min(z0, z1) / s), ceil(max(z0, z1) / s) - 1
    for x = i0, i1 do
        local X = (x + .5) * s
        for z = k0, k1 do
            local Z = (z + .5) * s
            for y = j0, j1 do
                local k = key(x, y, z)
                local m = fn(X, (y + .5) * s, Z, x, y, z, cells[k])
                if m == false then cells[k] = nil elseif m ~= nil then cells[k] = m end
            end
        end
    end
end

local function resolve(mat, X, Y, Z, x, y, z)
    if type(mat) == 'function' then return mat(X, Y, Z, x, y, z) end
    return mat
end

function G:Box(x0, y0, z0, x1, y1, z1, mat)
    self:Shape(x0, y0, z0, x1, y1, z1, function(X, Y, Z, x, y, z) return resolve(mat, X, Y, Z, x, y, z) end)
end

function G:Ellipsoid(cx, cy, cz, rx, ry, rz, mat)
    self:Shape(cx - rx, cy - ry, cz - rz, cx + rx, cy + ry, cz + rz, function(X, Y, Z, x, y, z)
        local a, b, c = (X - cx) / rx, (Y - cy) / ry, (Z - cz) / rz
        if a * a + b * b + c * c <= 1 then return resolve(mat, X, Y, Z, x, y, z) end
    end)
end

-- Tapered capsule between two points. mat may read t (0 at a, 1 at b) as its 7th argument.
function G:Limb(ax, ay, az, bx, by, bz, ra, rb, mat)
    local r = max(ra, rb)
    local dx, dy, dz = bx - ax, by - ay, bz - az
    local len2 = max(1e-9, dx * dx + dy * dy + dz * dz)
    self:Shape(min(ax, bx) - r, min(ay, by) - r, min(az, bz) - r, max(ax, bx) + r, max(ay, by) + r, max(az, bz) + r,
        function(X, Y, Z, x, y, z)
            local t = max(0, min(1, ((X - ax) * dx + (Y - ay) * dy + (Z - az) * dz) / len2))
            local px, py, pz = X - ax - dx * t, Y - ay - dy * t, Z - az - dz * t
            local rr = ra + (rb - ra) * t
            if px * px + py * py + pz * pz <= rr * rr then
                if type(mat) == 'function' then return mat(X, Y, Z, x, y, z, t) end
                return mat
            end
        end)
end

-- Repaint existing cells only.
function G:Paint(x0, y0, z0, x1, y1, z1, fn)
    self:Shape(x0, y0, z0, x1, y1, z1, function(X, Y, Z, x, y, z, current)
        if current then return fn(X, Y, Z, x, y, z, current) end
    end)
end

-- Mirror the +X half onto -X (cell x -> -1-x), keeping existing -X cells.
function G:MirrorX()
    local add = {}
    for k, m in pairs(self.cells) do
        local y = k % 512 - 256
        local rest = k // 512
        local z = rest % 512 - 256
        local x = rest // 512 - 256
        if x >= 0 then add[key(-1 - x, y, z)] = m end
    end
    for k, m in pairs(add) do self.cells[k] = m end
end

function G:Merge(other, dx, dy, dz)
    dx, dy, dz = dx or 0, dy or 0, dz or 0
    for k, m in pairs(other.cells) do
        local y = k % 512 - 256
        local rest = k // 512
        self.cells[key(rest // 512 - 256 + dx, y + dy, rest % 512 - 256 + dz)] = m
    end
end

function G:Subtract(other)
    for k in pairs(other.cells) do self.cells[k] = nil end
end

-- Drop cells whose six neighbours are all solid. Rigid parts never expose them.
function G:Hollow()
    local cells, drop = self.cells, {}
    for k in pairs(cells) do
        if cells[k - 1] and cells[k + 1] and cells[k - 512] and cells[k + 512]
            and cells[k - 262144] and cells[k + 262144] then drop[#drop + 1] = k end
    end
    for _, k in ipairs(drop) do cells[k] = nil end
    return self
end

function G:Count()
    local n = 0
    for _ in pairs(self.cells) do n = n + 1 end
    return n
end

-- Flat runs {x, z, y0, y1, material, ...} in grid cells, shifted so min corner is 0,0,0.
-- Returns the part table consumed by the runtime builder and the preview.
---@param id string
---@param pivot number[] metres, model space
function G:Part(id, pivot)
    local keys = {}
    for k in pairs(self.cells) do keys[#keys + 1] = k end
    table.sort(keys)
    local loX, loY, loZ, hiX, hiY, hiZ = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
    for _, k in ipairs(keys) do
        local y = k % 512 - 256
        local rest = k // 512
        local z, x = rest % 512 - 256, rest // 512 - 256
        loX, loY, loZ = min(loX, x), min(loY, y), min(loZ, z)
        hiX, hiY, hiZ = max(hiX, x), max(hiY, y), max(hiZ, z)
    end
    local runs, n, count = {}, 0, #keys
    local i = 1
    while i <= count do
        local k = keys[i]
        local m = self.cells[k]
        local j = i
        while j < count and keys[j + 1] == keys[j] + 1 and self.cells[keys[j + 1]] == m do j = j + 1 end
        local y0 = k % 512 - 256
        local rest = k // 512
        runs[n + 1], runs[n + 2] = rest // 512 - 256 - loX, rest % 512 - 256 - loZ
        runs[n + 3], runs[n + 4], runs[n + 5] = y0 - loY, y0 + (j - i) - loY, m
        n = n + 5
        i = j + 1
    end
    return { id = id, pivot = pivot, runs = runs, count = count,
        min = { loX, loY, loZ }, dims = { hiX - loX + 1, hiY - loY + 1, hiZ - loZ + 1 } }
end

-- Deterministic 0..1 hash for masonry tone variation.
function Sculpt.Hash(x, y, z)
    local h = (x * 73856093 ~ y * 19349663 ~ z * 83492791) & 0x7fffffff
    h = (h ~ (h >> 13)) * 1274126177 & 0x7fffffff
    return (h % 1000) / 1000
end

function Sculpt.Smooth(t)
    t = max(0, min(1, t))
    return t * t * (3 - 2 * t)
end

return Sculpt
