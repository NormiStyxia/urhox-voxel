-- 实体树的外壳网格：按面合并同色格，不生成内部盒面，也不保留上万个临时几何对象。
local M = {}
local Checkpoint = require("ruins.BuildScheduler").Checkpoint
local floor = math.floor

---@class TreeSurfaceGrid
---@field size number
---@field cells table<string, HomeTreeCell?>
---@field order HomeTreeCell[]

---@param grid TreeSurfaceGrid
---@param parent Node
---@param name string
---@param palette Color[]
---@param material Material
---@return integer, integer
function M.Build(grid, parent, name, palette, material)
    Checkpoint()
    local cells, order, size = grid.cells, grid.order, grid.size
    if #order == 0 then return 0, 0 end
    local node = parent:CreateChild(name)
    local mesh = node:CreateComponent("CustomGeometry")
    mesh:BeginGeometry(0, TRIANGLE_LIST)
    local quads, covered = 0, 0
    local colors = {}
    local function key(x, y, z) return x .. ":" .. y .. ":" .. z end
    -- 循环坐标保证 U × V 指向对应轴正方向。
    local function coordinates(axis, p, u, v)
        if axis == 1 then return p, u, v end
        if axis == 2 then return v, p, u end
        return u, v, p
    end
    local function point(axis, p, u, v)
        local x, y, z = coordinates(axis, p, u, v)
        return Vector3(x * size, y * size, z * size)
    end
    for axis = 1, 3 do
        Checkpoint()
        for _, sign in ipairs({ -1, 1 }) do
            Checkpoint()
            local normal = axis == 1 and Vector3(sign, 0, 0)
                or (axis == 2 and Vector3(0, sign, 0) or Vector3(0, 0, sign))
            local indices = sign > 0 and {1,2,3,1,3,4} or {1,3,2,1,4,3}
            -- 每层只收集真正朝空气的面；相邻实心格即使不同色也不画内部面。
            ---@type table<number, table<number, table<number, integer>>>
            local planes = {}
            for index, cell in ipairs(order) do
                local p, u, v
                if axis == 1 then p, u, v = cell.x, cell.y, cell.z
                elseif axis == 2 then p, u, v = cell.y, cell.z, cell.x
                else p, u, v = cell.z, cell.x, cell.y end
                local x, y, z = coordinates(axis, p + sign, u, v)
                if not cells[key(x, y, z)] then
                    local layer = planes[p]
                    if not layer then layer = {}; planes[p] = layer end
                    local row = layer[v]
                    if not row then row = {}; layer[v] = row end
                    row[u] = cell.tone * 256 + cell.ao
                end
                if index % 128 == 0 then Checkpoint() end
            end
            local levels = {}
            local levelCount = 0
            for p in pairs(planes) do
                levels[#levels + 1] = p
                levelCount = levelCount + 1
                if levelCount % 128 == 0 then Checkpoint() end
            end
            Checkpoint()
            table.sort(levels)
            Checkpoint()
            for levelIndex, p in ipairs(levels) do
                local layer = assert(planes[p])
                local rows = {}
                local rowCount = 0
                for v in pairs(layer) do
                    rows[#rows + 1] = v
                    rowCount = rowCount + 1
                    if rowCount % 128 == 0 then Checkpoint() end
                end
                Checkpoint()
                table.sort(rows)
                Checkpoint()
                for _, v in ipairs(rows) do
                    local row = layer[v]
                    local columns = {}
                    local columnCount = 0
                    for u in pairs(row) do
                        columns[#columns + 1] = u
                        columnCount = columnCount + 1
                        if columnCount % 128 == 0 then Checkpoint() end
                    end
                    Checkpoint()
                    table.sort(columns)
                    Checkpoint()
                    for columnIndex, u in ipairs(columns) do
                        local code = row[u]
                        if code then
                            local width, height = 1, 1
                            while row[u + width] == code do
                                width = width + 1
                                if width % 128 == 0 then Checkpoint() end
                            end
                            local work = 0
                            while layer[v + height] do
                                local full = true
                                for j = 0, width - 1 do
                                    if layer[v + height][u + j] ~= code then full = false; break end
                                    work = work + 1
                                    if work % 128 == 0 then Checkpoint() end
                                end
                                if not full then break end
                                height = height + 1
                            end
                            for i = 0, height - 1 do
                                for j = 0, width - 1 do
                                    layer[v + i][u + j] = nil
                                    work = work + 1
                                    if work % 128 == 0 then Checkpoint() end
                                end
                            end
                            local at = p + (sign > 0 and 1 or 0)
                            local corners = { point(axis, at, u, v), point(axis, at, u + width, v),
                                point(axis, at, u + width, v + height), point(axis, at, u, v + height) }
                            local color = colors[code]
                            if not color then
                                local tint = assert(palette[floor(code / 256)])
                                color = Color(tint.r, tint.g, tint.b, (code % 256) / 255)
                                colors[code] = color
                            end
                            for _, index in ipairs(indices) do
                                mesh:DefineVertex(corners[index])
                                mesh:DefineNormal(normal)
                                mesh:DefineColor(color)
                            end
                            quads, covered = quads + 1, covered + width * height
                        end
                        if columnIndex % 128 == 0 then Checkpoint() end
                    end
                end
                planes[p] = nil
                if levelIndex % 16 == 0 then Checkpoint() end
            end
        end
    end
    Checkpoint()
    mesh:Commit()
    Checkpoint()
    mesh:SetMaterial(material)
    mesh.castShadows = true
    return quads, covered
end
-- Every sash operation is an axis-aligned box on the 1/32 m lattice.
-- Remember its snapped boundaries; between consecutive cuts the material is
-- constant. Island intersection trimming adds cuts for any individual removals.
function M.TrackSash(brush)
    local cuts = {{[0]=true, [brush.nx]=true}, {[0]=true, [brush.ny]=true}, {[0]=true, [brush.nz]=true}}
    brush.sashCuts = cuts
    local box = brush.Box
    function brush:Box(x0, y0, z0, x1, y1, z1, slot)
        local i, ii = self:Range(x0, x1, 1)
        local j, jj = self:Range(y0, y1, 2)
        local k, kk = self:Range(z0, z1, 3)
        if i <= ii and j <= jj and k <= kk then
            cuts[1][i], cuts[1][ii+1] = true, true
            cuts[2][j], cuts[2][jj+1] = true, true
            cuts[3][k], cuts[3][kk+1] = true, true
        end
        box(self, x0, y0, z0, x1, y1, z1, slot)
    end
end

-- Fine joinery has a wafer-thin paper core and solid bars on both sides.
-- A rectangle may cross a buried face between two solid cells, but never
-- a hole, a different exposed swatch, or an already drawn exposed face.
function M.BuildSash(brush, parent, name, material)
    local grid, size = brush.grid, brush.s
    local cuts, dims = {}, {}
    for axis, boundaries in ipairs(brush.sashCuts) do
        local sorted = {}
        for position in pairs(boundaries) do sorted[#sorted+1] = position end
        table.sort(sorted)
        cuts[axis], dims[axis] = sorted, #sorted-1
    end
    local nx, ny = dims[1], dims[2]
    local stride = {1, nx, nx * ny}
    local cells = {}
    for z = 0, dims[3] - 1 do
        for y = 0, ny - 1 do
            if y % 16 == 0 then Checkpoint() end
            for x = 0, nx - 1 do
                local i, j, k = cuts[1][x+1], cuts[2][y+1], cuts[3][z+1]
                if grid:IsSolid(i, j, k) then
                    cells[1 + x + nx * (y + ny * z)] = grid:GetVoxelMaterial(i, j, k)
                end
            end
        end
    end
    local node = parent:CreateChild(name)
    node.position, node.rotation = brush.volume:GetNode().position, brush.rot
    local mesh = node:CreateComponent("CustomGeometry")
    mesh:BeginGeometry(0, TRIANGLE_LIST)
    local colors = {}
    for axis = 1, 3 do
        local u, v = axis % 3 + 1, (axis + 1) % 3 + 1
        local width, height = dims[u], dims[v]
        local function point(at, col, row)
            at, col, row = cuts[axis][at+1], cuts[u][col+1], cuts[v][row+1]
            if axis == 1 then return Vector3(at * size, col * size, row * size) end
            if axis == 2 then return Vector3(row * size, at * size, col * size) end
            return Vector3(col * size, row * size, at * size)
        end
        for _, sign in ipairs({-1, 1}) do
            local normal = axis == 1 and Vector3(sign,0,0) or axis == 2 and Vector3(0,sign,0) or Vector3(0,0,sign)
            for plane = 0, dims[axis] - 1 do
                local mask = {}
                local neighbor = plane + sign
                local inside = neighbor >= 0 and neighbor < dims[axis]
                for row = 0, height - 1 do
                    local source = 1 + plane * stride[axis] + row * stride[v]
                    for col = 0, width - 1 do
                        local i = source + col * stride[u]
                        if cells[i] then
                            mask[row * width + col] = inside and cells[i + sign * stride[axis]] and -1 or cells[i]
                        end
                    end
                    if row % 8 == 0 then Checkpoint() end
                end
                for row = 0, height - 1 do
                    if row % 8 == 0 then Checkpoint() end
                    for col = 0, width - 1 do
                        local start = row * width + col
                        local slot = mask[start]
                        if slot and slot > 0 then
                            local lastCol, lastRow = col, row
                            for x = col + 1, width - 1 do
                                local nextSlot = mask[row * width + x]
                                if nextSlot == slot then lastCol = x
                                elseif nextSlot ~= -1 then break end
                            end
                            for y = row + 1, height - 1 do
                                local fits, exposed = true, false
                                for x = col, lastCol do
                                    local nextSlot = mask[y * width + x]
                                    if nextSlot == slot then exposed = true
                                    elseif nextSlot ~= -1 then fits = false; break end
                                end
                                if not fits then break end
                                if exposed then lastRow = y end
                            end
                            for y = row, lastRow do
                                for x = col, lastCol do
                                    local i = y * width + x
                                    if mask[i] == slot then mask[i] = nil end
                                end
                            end
                            local at = plane + (sign > 0 and 1 or 0)
                            local a, b = point(at, col, row), point(at, lastCol + 1, row)
                            local c, d = point(at, lastCol + 1, lastRow + 1), point(at, col, lastRow + 1)
                            if sign < 0 then b, d = d, b end
                            colors[slot] = colors[slot] or Color(slot / 255, 0, 0, 1)
                            for _, corner in ipairs({a, b, c, a, c, d}) do
                                mesh:DefineVertex(corner)
                                mesh:DefineNormal(normal)
                                mesh:DefineColor(colors[slot])
                            end
                        end
                    end
                end
            end
        end
    end
    mesh:Commit()
    mesh:SetMaterial(material)
    mesh.castShadows = true
    return mesh
end
return M
