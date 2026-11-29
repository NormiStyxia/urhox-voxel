-- Colossus runtime presentation. Geometry is built once from VoxelSculpt runs.
-- Visual volumes never enter physics. Only the separate dormant shrine proxy
-- is finalized; awakening removes it before any presentation updates.
local Beast = require('combat.enemies.models.ColossusBeast')
local Plinth = require('combat.enemies.models.ColossusPlinth')
local Statue = require('combat.enemies.models.TimeSeraphStatue')
local HitMaterial = require('combat.enemies.EnemyHitMaterial')

local Visual = {}
Visual.__index = Visual
---@type table|nil
local modelCache
---@type table|nil
local measured

local function models()
    if not modelCache then
        modelCache = { beast = Beast.BuildFullBoss(), plinth = Plinth.Build(), statue = Statue.Build() }
    end
    return modelCache
end

local function clamp(t) return math.max(0, math.min(1, t)) end
local function ease(t, a, b)
    local u = clamp((t - a) / (b - a))
    return u * u * (3 - 2 * u)
end

-- Upper bound on surface faces: removes within-run Y neighbours, but deliberately
-- keeps faces between adjacent runs. Includes hidden dormant/active parts.
function Visual.Measure(config)
    if not measured then
        local data = models()
        local count, faces, submissions = 0, 0, 0
        for _, model in ipairs({ data.beast, data.plinth, data.statue }) do
            for _, part in ipairs(model.parts) do
                submissions = submissions + 1
                for i = 1, #part.runs, 5 do
                    local n = part.runs[i + 3] - part.runs[i + 2] + 1
                    count, faces = count + n, faces + 4 * n + 2
                end
            end
        end
        measured = { voxelCount = count, surfaceFacesEstimate = faces,
            drawSubmissionsEstimate = submissions + #data.beast.crystalSockets * 6 + 1,
            volumeCount = submissions, crystalCount = #data.beast.crystalSockets }
    end
    -- Callers may keep/mutate their metrics without corrupting the shared cache.
    return { voxelCount = measured.voxelCount, surfaceFacesEstimate = measured.surfaceFacesEstimate,
        drawSubmissionsEstimate = measured.drawSubmissionsEstimate,
        volumeCount = measured.volumeCount, crystalCount = measured.crystalCount }
end

---@param world VoxelPhysicsWorld
---@param palette table[]
local function allocatePalette(world, palette)
    -- Query the world each time: other builders can have allocated banks since
    -- the previous colossus. Bank zero and all existing palettes stay untouched.
    local bank = world:GetPaletteBankCount()
    assert(bank < world:GetPaletteBankLimit(), 'ColossusVisual: palette banks exhausted')
    assert(#palette < 256, 'ColossusVisual: palette exceeds one bank')
    for slot, entry in ipairs(palette) do
        local rgb = entry.rgb
        local r, g, b = rgb[1] / 255, rgb[2] / 255, rgb[3] / 255
        local index = bank * 256 + slot
        world:SetPaletteEntry(index, Color(r, g, b), 100)
        world:SetPaletteEntryPBR(index, entry.roughness or .85, entry.metallic or 0,
            .5, Color(r, g, b, entry.emission or 0))
    end
    return bank
end

local function hitName(id)
    if id == 'shell' or id == 'armor' then return 'back_armor' end
    if id == 'torso' or id == 'belly' then return 'body' end
    return id
end

---@param self table
---@param parent Node
---@param data table
---@param part table
---@param domain string
local function buildPart(self, parent, data, part, domain)
    local dims, origin, rest = part.dims, part.min, part.pivot or { 0, 0, 0 }
    local volume = self.world:CreateVolume(dims[1], dims[2], dims[3], data.size,
        Vector3.ZERO, Quaternion())
    -- Register ownership immediately, so a partially failed constructor cleans up.
    self.volumes[#self.volumes + 1] = volume
    volume.destructible, volume.evictable = false, false
    volume.collisionLayer, volume.collisionMask = 0, 0
    volume:SetPaletteBank(self.bank)
    local grid = assert(volume:GetGrid(), 'ColossusVisual: missing voxel grid')
    local runs = part.runs
    for i = 1, #runs, 5 do
        local x, z, y0, y1, material = runs[i], runs[i + 1], runs[i + 2], runs[i + 3], runs[i + 4]
        for y = y0, y1 do
            grid:SetSolid(x, y, z, true)
            grid:SetVoxelMaterial(x, y, z, material)
        end
    end
    local pivot = parent:CreateChild(domain .. '_' .. part.id .. '_pivot')
    pivot.position = Vector3(rest[1], rest[2], rest[3])
    local node = volume:GetNode()
    node:SetParent(pivot)
    node.position = Vector3(origin[1] * data.size - rest[1], origin[2] * data.size - rest[2],
        origin[3] * data.size - rest[3])
    node.rotation = Quaternion()
    volume:RebuildGeometry()
    local entry = { id = part.id, domain = domain, data = part, volume = volume,
        node = node, pivot = pivot, restPivot = { rest[1], rest[2], rest[3] },
        pose = { x=0.0, y=0.0, z=0.0, pitch=0.0, yaw=0.0, roll=0.0, sx=1.0, sy=1.0, sz=1.0 },
        lit = false }
    self.parts[#self.parts + 1] = entry
    if domain == 'beast' then
        self.bones[part.id], self.byId[part.id] = pivot, entry
        entry.hitGroup, entry.originalMaterial = HitMaterial.Attach(self, volume, hitName(part.id))
        entry.material = entry.hitGroup.material
    end
    return entry
end

---@param scene Scene
---@param world VoxelPhysicsWorld
---@param config table
function Visual.New(scene, world, config)
    local started = os.clock()
    local self = setmetatable({}, Visual)
    self.scene, self.world, self.config = scene, world, config or {}
    self.parts, self.byId, self.bones, self.volumes, self.warnings = {}, {}, {}, {}, {}
    self.crystals, self.hitGroups = {}, {}
    self.removed, self.anchored = false, false
    self.elapsed, self.crystalFlash, self.lastUnfold, self.lastGlow = 0.0, 0.0, 0.0, -1.0
    self.crystalFlashDuration, self.crystalFlashPeak = .10, 1.0
    self.presentationGlow = 1.4
    self.metrics = Visual.Measure(config)
    self.voxelCount = self.metrics.voxelCount
    self.surfaceFacesEstimate = self.metrics.surfaceFacesEstimate
    self.drawSubmissionsEstimate = self.metrics.drawSubmissionsEstimate
    local data = models()
    self.data = data.beast
    self.root = scene:CreateChild('ColossusVisual')
    self.node = self.root
    -- A sibling, never a child of the moving boss or its body pose.
    self.plinthRoot = scene:CreateChild('ColossusPlinthAnchor')
    local ok, reason = pcall(function()
        self.bank = allocatePalette(world, data.beast.palette)
        self.body = self.root:CreateChild('body_pose')
        self.shellRoot = self.body:CreateChild('shell_space')
        self.shellRoot.position = Vector3(0, Beast.DORMANT_Y, 0)
        self.statueRoot = self.shellRoot:CreateChild('statue_seat')
        self.statueRoot.position = Vector3(0, Beast.SEAT_Y, 0)
        HitMaterial.Init(self)
        for _, part in ipairs(data.beast.parts) do
            local parent = part.space == 'ground' and self.body or self.shellRoot
            buildPart(self, parent, data.beast, part, 'beast')
        end
        -- Jaw shares the head motion, but retains its authored hinge in shell space.
        local jaw, head = self.byId.jaw, self.byId.head
        if jaw and head then
            jaw.pivot:SetParent(head.pivot)
            for i = 1, 3 do jaw.restPivot[i] = jaw.restPivot[i] - head.restPivot[i] end
            jaw.pivot.position = Vector3(table.unpack(jaw.restPivot))
        end
        for _, part in ipairs(data.plinth.parts) do buildPart(self, self.plinthRoot, data.plinth, part, 'plinth') end
        for _, part in ipairs(data.statue.parts) do buildPart(self, self.statueRoot, data.statue, part, 'statue') end
        self.crystals = Beast.AttachCrystals(self.shellRoot, data.beast)
        for _, entry in ipairs(self.parts) do
            if entry.domain == 'beast' and entry.id ~= 'shell' then entry.pivot:SetDeepEnabled(false) end
        end
        -- New() has no enemy position. Prevent a one-frame shrine at world origin.
        self.root:SetDeepEnabled(false)
        self.plinthRoot:SetDeepEnabled(false)
    end)
    if not ok then
        self:Destroy()
        error(reason, 0)
    end
    self.rebuildCpuMs = (os.clock() - started) * 1000
    print('ColossusVisual: built runs, bank=' .. self.bank .. ', voxels=' .. self.voxelCount
        .. ', volumes=' .. #self.volumes .. ', crystals=' .. #self.crystals .. ', collision=off')
    return self
end

function Visual:ApplyCrystalGlow()
    local level = self.crystalFlashDuration > 0 and self.crystalFlash / self.crystalFlashDuration or 0
    local glow = self.presentationGlow + self.crystalFlashPeak * level * level
    if math.abs(glow - self.lastGlow) < .01 then return end
    self.lastGlow = glow
    for _, crystal in ipairs(self.crystals) do crystal.material:SetShaderParameter('glow', Variant(glow)) end
end

function Visual:StartHit(part, heavy)
    if self.removed then return end
    local id = type(part) == 'table' and part.id or part
    id = type(id) == 'string' and id or self.config.defaultPart or 'shell'
    if id == 'crystal' or id == 'crystals' or id == 'core' or id == 'back_armor' or id == 'shell' then
        self.crystalFlashDuration = heavy and .13 or .10
        self.crystalFlash, self.crystalFlashPeak = self.crystalFlashDuration, heavy and 4 or 2.5
        self:ApplyCrystalGlow()
        if id == 'crystal' or id == 'crystals' or id == 'core' then id = 'shell' end
    end
    HitMaterial.Start(self, hitName(id), heavy == true)
end

function Visual:TickFlash(dt)
    if self.removed then return end
    dt = math.max(0, dt or 0)
    self.elapsed = self.elapsed + dt
    HitMaterial.Update(self, dt, false)
    self.crystalFlash = math.max(0, self.crystalFlash - dt)
    self:ApplyCrystalGlow()
end

function Visual:ClearFlash()
    HitMaterial.Update(self, 0, true)
    HitMaterial.Rage(self, false)
    self.crystalFlash = 0
    self:ApplyCrystalGlow()
    for _, entry in ipairs(self.parts) do entry.lit = false end
end

local function resetPose(p)
    p.x, p.y, p.z, p.pitch, p.yaw, p.roll = 0, 0, 0, 0, 0, 0
    p.sx, p.sy, p.sz = 1, 1, 1
end

-- One closed rectangular link. The four contours are its outer/inner rims
-- on the front and back. Each edge of the rectangle contributes four quads.
local function chainLink(mesh, center, axis, width, halfLength, tint)
    local depth = axis:CrossProduct(width) * .055
    local function rim(length, breadth, offset)
        local a, b, c = axis * length, width * breadth, center + offset
        return { c-a-b, c+a-b, c+a+b, c-a+b }
    end
    local front, back = rim(halfLength,.22,depth), rim(halfLength,.22,-depth)
    local inner, rear = rim(halfLength-.09,.13,depth), rim(halfLength-.09,.13,-depth)
    local function quad(a,b,c,d)
        local normal=(b-a):CrossProduct(c-a):Normalized()
        for _,v in ipairs({a,b,c,a,c,d}) do
            mesh:DefineVertex(v)
            mesh:DefineNormal(normal)
            mesh:DefineColor(tint)
        end
    end
    for i=1,4 do
        local j=i%4+1
        quad(front[i],front[j],inner[j],inner[i])
        quad(back[j],back[i],rear[i],rear[j])
        quad(back[i],back[j],front[j],front[i])
        quad(inner[i],inner[j],rear[j],rear[i])
    end
end

local function buildSealChains(shell)
    local node=shell:CreateChild('SealChains')
    node.position=Vector3(0,Beast.SEAT_Y,0)
    local mesh=node:CreateComponent('CustomGeometry')
    mesh:BeginGeometry(0,TRIANGLE_LIST)
    local gold,blue=Color(.96,.62,.14),Color(.12,.58,1)
    for side=-1,1,2 do
        for face=-1,1,2 do
            local shoulder=Vector3(side*.68,4.72,face*.18)
            local x,z=side*3.2,face*1.75
            local anchor=Vector3(x,Beast.DomeHeight(x,z)-Beast.SEAT_Y,z)
            local span=anchor-shoulder
            local count=9
            local function point(t)
                return shoulder+span*t-Vector3.UP*(.9*t*(1-t))
            end
            for i=1,count do
                local start,finish=point((i-1)/count),point(i/count)
                local segment=finish-start
                local axis=segment:Normalized()
                local tangent=axis:CrossProduct(Vector3.UP):Normalized()
                local width=Quaternion(i%2==0 and -40 or 40,axis)*tangent
                chainLink(mesh,(start+finish)*.5,axis,width,segment:Length()*.63,i%2==0 and blue or gold)
            end
        end
    end
    mesh:Commit()
    local material=Material:new()
    material:SetTechnique(0,cache:GetResource('Technique','Techniques/PBR/PBRNoTexture.xml'))
    material.vertexShaderDefines,material.pixelShaderDefines='VERTEXCOLOR','VERTEXCOLOR'
    material:SetShaderParameter('Metallic',Variant(.45))
    material:SetShaderParameter('Roughness',Variant(.34))
    mesh:SetMaterial(material)
    mesh.castShadows=false
    return node
end

-- Horizontal alpha-blended markers. Circle UVs use the existing shader's
-- fixed outer ring and angular progress; bands sample its opaque ring strip.
---@param parent Node
---@param name string
---@param color Color
---@param band boolean
local function groundMarker(parent, name, color, band)
    local material = Material:new()
    assert(material:SetSurfaceShader('Shaders/BLGL/TimeSigil.shader'), 'ColossusVisual: TimeSigil.shader unavailable')
    material:SetShaderParameter('tint', Variant(color))
    material:SetShaderParameter('fade', Variant(1.0))
    material:SetShaderParameter('progress', Variant(1.0))
    material:SetShaderParameter('use_tex', Variant(0.0))
    local node = parent:CreateChild(name)
    local geom = node:CreateComponent('CustomGeometry')
    geom:BeginGeometry(0, TRIANGLE_LIST)
    for _, p in ipairs({{-1,-1},{-1,1},{1,1},{-1,-1},{1,1},{1,-1}}) do
        geom:DefineVertex(Vector3(p[1], 0, band and (p[2] + 1) * .5 or p[2]))
        geom:DefineNormal(Vector3.UP)
        geom:DefineTexCoord(band and Vector2(.5, .99) or Vector2(p[1] * .5 + .5, p[2] * .5 + .5))
    end
    geom:Commit()
    geom:SetMaterial(material)
    geom.castShadows = false
    node:SetDeepEnabled(false)
    return {node=node, material=material}
end

function Visual:UpdateWarning(enemy)
    local warning, attack = enemy.warning or {}, enemy.attack or {}
    local name = attack.name
    local visible = warning.visible == true and not enemy.dead and not enemy.dormant
        and (name == 'charge' or name == 'stomp' or name == 'slam')
    if not visible and not self.warningRoot then return end
    if not self.warningRoot then
        self.warningRoot = self.scene:CreateChild('ColossusWarnings')
        self.warningRing = groundMarker(self.warningRoot, 'Range', Color(1, .12, .04, .85), false)
        self.warningBand = groundMarker(self.warningRoot, 'ChargeBand', Color(1, .06, .025, .28), true)
        self.warningLine = groundMarker(self.warningRoot, 'ChargeProgress', Color(1, .22, .08, .9), true)
    end
    self.warningRoot:SetDeepEnabled(visible)
    if not visible then return end
    local pos = enemy.position
    self.warningRoot.position = Vector3(pos.x, pos.y + .075, pos.z)
    local heading = enemy.yaw or 0
    if name == 'charge' and type(enemy.fx) == 'number' and type(enemy.fz) == 'number'
        and enemy.fx * enemy.fx + enemy.fz * enemy.fz > .0001 then
        heading = math.deg(math.atan(enemy.fx, enemy.fz))
    end
    self.warningRoot.rotation = Quaternion(heading, Vector3.UP)
    local progress = clamp(warning.progress or ((enemy.stateTime or 0) / math.max(.01, attack.telegraph or 1)))
    local radius = math.max(.01, warning.radius or attack.range or 1)
    local charge = name == 'charge'
    self.warningRing.node:SetDeepEnabled(not charge)
    self.warningBand.node:SetDeepEnabled(charge)
    self.warningLine.node:SetDeepEnabled(charge and progress > 0)
    if charge then
        local width = attack.width or 2 * (self.config.radius or 1)
        self.warningBand.node.scale = Vector3(width * .5, 1, radius)
        self.warningLine.node.position = Vector3(0, .012, 0)
        self.warningLine.node.scale = Vector3(.07, 1, radius * progress)
    else
        -- Outer boundary never shrinks with charge progress; shader fills angularly.
        self.warningRing.node.scale = Vector3(radius, 1, radius)
        self.warningRing.material:SetShaderParameter('progress', Variant(progress))
    end
end

local function removeHazard(self, handle)
    if handle.volume then self.world:RemoveVolume(handle.volume) end
    handle.root:Remove()
end

local function makeHazard(self, hazard)
    local root = self.scene:CreateChild('ColossusHazard_' .. tostring(hazard.id or hazard.kind))
    local handle = { root = root, kind = hazard.kind, reflected = false }
    local ok, reason = pcall(function()
        if hazard.kind == 'rock' then
            local volume = self.world:CreateVolume(9, 9, 9, .16, Vector3.ZERO, Quaternion())
            handle.volume = volume
            volume.destructible, volume.evictable = false, false
            volume.collisionLayer, volume.collisionMask = 0, 0
            volume:SetPaletteBank(self.bank)
            local grid = assert(volume:GetGrid(), 'ColossusVisual: missing rock grid')
            for x = 0, 8 do
                for y = 0, 8 do
                    for z = 0, 8 do
                        if (x - 4)^2 + (y - 4)^2 + (z - 4)^2 <= 19 then
                            grid:SetSolid(x, y, z, true)
                            grid:SetVoxelMaterial(x, y, z, (x + y + z) % 5 == 0 and Beast.MAT.GOLD_D or Beast.MAT.STONE)
                        end
                    end
                end
            end
            local node = volume:GetNode()
            node:SetParent(root)
            node.position = Vector3(-.72, -.72, -.72)
            volume:RebuildGeometry()
        elseif hazard.kind == 'wave' then
            local geom = root:CreateComponent('CustomGeometry')
            geom:BeginGeometry(0, TRIANGLE_LIST)
            for i = 0, 63 do
                local a, b = i * math.pi / 32, (i + 1) * math.pi / 32
                local outerA, outerB = Vector3(math.sin(a), 0, math.cos(a)), Vector3(math.sin(b), 0, math.cos(b))
                local innerA, innerB = outerA * .975, outerB * .975
                for _, vertex in ipairs({innerA, outerA, outerB, innerA, outerB, innerB}) do
                    geom:DefineVertex(vertex)
                    geom:DefineNormal(Vector3.UP)
                end
            end
            geom:Commit()
            handle.material = self.crystals[1].material:Clone()
            geom:SetMaterial(handle.material)
        else
            -- Reuse the authored six-sided crystal construction and shader.
            local crystal = Beast.AttachCrystals(root, {{x=0, y=0, z=0, yaw=0, tilt=0,
                length=hazard.kind == 'spear' and 3.4 or 1.6, radius=hazard.kind == 'spear' and .32 or .16}})[1]
            handle.material = crystal.material
            if hazard.kind == 'needle' then
                handle.slowField = groundMarker(root, 'NeedleSlowField', Color(.12, .48, 1, .65), false)
                handle.slowField.node.position = Vector3(0, .055, 0)
                handle.slowField.node.scale = Vector3(2, 1, 2)
            end
        end
    end)
    if not ok then removeHazard(self, handle); error(reason, 0) end
    return handle
end

function Visual:UpdateHazards(enemy)
    self.hazardVisuals = self.hazardVisuals or {}
    for _, handle in pairs(self.hazardVisuals) do handle.seen = false end
    for _, hazard in ipairs(enemy.hazards or {}) do
        local key = hazard.id or hazard
        local handle = self.hazardVisuals[key]
        local supported = hazard.kind == 'wave' or hazard.kind == 'rock' or hazard.kind == 'needle' or hazard.kind == 'spear'
        local visible = supported and hazard.active ~= false and not enemy.dead and hazard.position ~= nil
        if handle and handle.kind ~= hazard.kind then
            removeHazard(self, handle)
            self.hazardVisuals[key], handle = nil, nil
        end
        if visible and not handle then
            handle = makeHazard(self, hazard)
            self.hazardVisuals[key] = handle
        end
        if handle then
            handle.seen = true
            handle.root:SetDeepEnabled(visible)
            if handle.slowField then
                handle.slowField.node:SetDeepEnabled(visible and hazard.landed == true)
            end
            if visible then
                local pos = hazard.position
                handle.root.position = Vector3(pos.x, pos.y + (hazard.kind == 'wave' and .06 or 0), pos.z)
                handle.root.rotation = Quaternion()
                if hazard.kind == 'wave' then
                    -- Actor owns expansion and collision radius; never expand twice.
                    local radius = math.max(.01, hazard.radius or 1)
                    handle.root.scale = Vector3(radius, 1, radius)
                elseif hazard.kind == 'rock' then
                    local size = math.max(.1, hazard.radius or .72) / .72
                    handle.root.scale = Vector3(size, size, size)
                    if not hazard.landed then
                        local age = hazard.age or 0
                        handle.root.rotation = Quaternion(age * 90, age * 65, age * 30)
                    end
                elseif not hazard.landed and hazard.direction then
                    local direction = hazard.direction
                    if direction:LengthSquared() > .0001 then
                        local rotation = Quaternion()
                        rotation:FromRotationTo(Vector3.UP, direction:Normalized())
                        handle.root.rotation = rotation
                    end
                end
                if handle.material and handle.reflected ~= (hazard.reflected == true) then
                    handle.reflected = hazard.reflected == true
                    local base, glow = Beast.CRYSTAL_BASE, Beast.CRYSTAL_GLOW
                    handle.material:SetShaderParameter('base_color', Variant(handle.reflected and Vector3(.95, .6, .15)
                        or Vector3(base[1], base[2], base[3])))
                    handle.material:SetShaderParameter('glow_color', Variant(handle.reflected and Vector3(1, .65, .2)
                        or Vector3(glow[1], glow[2], glow[3])))
                    handle.material:SetShaderParameter('glow', Variant(handle.reflected and 3 or 1.4))
                end
            end
        end
    end
    for key, handle in pairs(self.hazardVisuals) do
        if not handle.seen then
            removeHazard(self, handle)
            self.hazardVisuals[key] = nil
        end
    end
end

function Visual:ClearHazards()
    for _, handle in pairs(self.hazardVisuals or {}) do removeHazard(self, handle) end
    self.hazardVisuals = {}
end

function Visual:RemoveDormantCollision()
    if not self.dormantCollision then return end
    self.world:RemoveVolume(self.dormantCollision)
    self.dormantCollision = nil
end

function Visual:UpdateDormantCollision(enemy)
    -- Dormant actors also initialize awakening to zero. Only dormant decides
    -- whether the shrine obstruction exists; death always removes it.
    if enemy.dormant ~= true or enemy.dead then
        self:RemoveDormantCollision()
        return
    end
    if self.dormantCollision then return end
    if not self.hiddenCollisionMaterial then
        local material = Material:new()
        assert(material:SetSurfaceShader('Shaders/BLGL/HiddenVoxel.shader'),
            'ColossusVisual: HiddenVoxel.shader unavailable')
        self.hiddenCollisionMaterial = material
    end
    local cell, nx, ny, nz = .3, 44, 18, 50
    local minX, minZ = -6.6, -8.7
    local rotation = Quaternion(enemy.yaw or 0, Vector3.UP)
    local offset = rotation * Vector3(minX, 0, minZ)
    local pos = enemy.position
    local volume = self.world:CreateVolume(nx, ny, nz, cell,
        Vector3(pos.x + offset.x, pos.y, pos.z + offset.z), rotation)
    self.dormantCollision = volume
    local ok, reason = pcall(function()
        volume.destructible, volume.evictable = false, false
        volume.collisionLayer, volume.collisionMask = 1, 0xffffffff
        volume:SetPaletteBank(self.bank)
        local grid = assert(volume:GetGrid(), 'ColossusVisual: missing dormant collision grid')
        for x = 0, nx - 1 do
            local X = minX + (x + .5) * cell
            for z = 0, nz - 1 do
                local Z = minZ + (z + .5) * cell
                local r = Plinth.Rho(X, Z)
                if r <= Plinth.OUTER then
                    local top = .3
                    if r <= 1 then
                        top = Beast.DORMANT_Y + Beast.DomeHeight(X, Z)
                        if X * X + Z * Z <= 1.8 * 1.8 then
                            top = Beast.DORMANT_Y + Beast.SHELL_HEIGHT
                        end
                    elseif r < 1.08 then top = Beast.DORMANT_Y
                    elseif r < 1.18 then top = .7
                    elseif r < 1.27 then top = .4 end
                    -- Solid columns, never a hollow shell: no character can enter
                    -- from the side/below. The highest voxel ends at local Y=5.4.
                    local height = math.min(ny, math.max(1, math.floor(top / cell + 1e-6)))
                    for y = 0, height - 1 do
                        grid:SetSolid(x, y, z, true)
                        grid:SetVoxelMaterial(x, y, z, Beast.MAT.STONE)
                    end
                end
            end
        end
        self.world:FinalizeVolume(volume)
        volume:RebuildGeometry()
        volume:SetMaterial(self.hiddenCollisionMaterial)
    end)
    if not ok then self:RemoveDormantCollision(); error(reason, 0) end
end

-- Targeting can ignore all geometry owned by this presentation, including the
-- dormant obstruction, while movement still collides with its layer-one body.
function Visual:OwnsVolume(volume)
    if not volume or self.removed then return false end
    if volume == self.dormantCollision then return true end
    for _, owned in ipairs(self.volumes) do if volume == owned then return true end end
    for _, handle in pairs(self.hazardVisuals or {}) do
        if volume == handle.volume then return true end
    end
    return false
end

-- For a living/reset encounter. A destroyed visual must be constructed again.
function Visual:Reset(enemy)
    if self.removed then return end
    self:RemoveDormantCollision()
    self:ClearHazards()
    self:ClearFlash()
    self.anchored, self.lastUnfold, self.elapsed = false, 0, 0
    if self.warningRoot then self.warningRoot:SetDeepEnabled(false) end
    if enemy then self:Update(enemy) end
end

function Visual:Update(enemy)
    if self.removed then return end
    self:UpdateDormantCollision(enemy)
    self:UpdateWarning(enemy)
    self:UpdateHazards(enemy)
    local pos = enemy.position
    local yaw = enemy.yaw or 0
    if not self.anchored then
        self.anchorPosition = Vector3(pos.x, pos.y, pos.z)
        self.plinthRoot.position = self.anchorPosition
        self.plinthRoot.rotation = Quaternion(yaw, Vector3.UP)
        self.root:SetDeepEnabled(true)
        self.anchored = true
    end
    self.root.position = Vector3(pos.x, pos.y, pos.z)
    self.root.rotation = Quaternion(yaw, Vector3.UP)

    -- Dormant is authoritative: awakening=0 is valid both before and at Wake.
    local dormant = enemy.dormant == true
    local hasWakeTime = type(enemy.awakening) == 'number'
    local wakeTime = dormant and 0 or (hasWakeTime and math.max(0, enemy.awakening) or 3.5)
    local waking = not dormant and hasWakeTime and wakeTime < 3.5
    local unfold = ease(wakeTime, .25, 3.5)
    local dead, deathTime = enemy.dead == true, math.max(0, enemy.deathTime or 0)
    local bound = dormant and not dead and enemy.sealUnlocked == false
    if bound and not self.sealChains then self.sealChains=buildSealChains(self.shellRoot) end
    if self.sealChains then self.sealChains.enabled=bound end
    if dead then unfold = self.lastUnfold else self.lastUnfold = unfold end
    local collapse = dead and ease(deathTime, .05, .85) or 0
    local down = enemy.down and 1 or 0
    local ready = unfold * (1 - collapse)
    local active = not dormant and not waking and not dead and down == 0
    local clock = enemy.poseAge or self.elapsed
    local state, attack = enemy.state, enemy.attack or {}
    local stateTime, name = math.max(0, enemy.stateTime or 0), attack.name or ''
    local walking = active and (state == 'PATROL' or state == 'CHASE' or state == 'MOVE')
    local beat = math.sin(clock * (walking and 3.0 or 1.3))
    local wind, strike = 0.0, 0.0
    if active then
        if state == 'TELEGRAPH' then wind = ease(stateTime, 0, math.max(.01, attack.telegraph or .8))
        elseif state == 'ATTACK' then
            strike = math.sin(math.pi * clamp(stateTime / math.max(.01, attack.duration or .6)))
        elseif state == 'RECOVER' then
            strike = .3 * (1 - ease(stateTime, 0, math.max(.01, attack.recover or .8)))
        end
    end
    local sweep = name:find('sweep', 1, true) ~= nil or name:find('tail', 1, true) ~= nil
    local stomp = name:find('stomp', 1, true) ~= nil or name:find('slam', 1, true) ~= nil
        or name:find('fault', 1, true) ~= nil
    local crystalAttack = name:find('crystal', 1, true) ~= nil or name:find('volley', 1, true) ~= nil
    self.body.position = Vector3(0, (enemy.poseY or 0) + (active and .025 * beat or 0), 0)
    self.body.rotation = Quaternion(enemy.posePitch or 0, 0, enemy.poseRoll or 0)

    -- Match Beast.ToGround exactly: negative engine X pitch raises +Z.
    local pitch = Beast.STANCE.pitch * ready
    local a = math.rad(pitch)
    local rise = Beast.RISE * ready - .55 * down * ready
    self.shellRoot.position = Vector3(0, Beast.DORMANT_Y + rise - Beast.STANCE.pivotZ * math.sin(a),
        Beast.STANCE.pivotZ * (1 - math.cos(a)))
    self.shellRoot.rotation = Quaternion(-pitch, 0, 0)
    -- Break the existing four statue parts apart; no geometry or particle rebuild.
    local shattering = waking and wakeTime < .7 and not dead
    self.statueRoot:SetDeepEnabled((dormant or shattering) and not dead)
    for _, entry in ipairs(self.parts) do
        if entry.domain == 'statue' then
            local rest, id = entry.restPivot, entry.id
            local t = shattering and wakeTime or 0
            local side = id == 'wing_l' and -1 or (id == 'wing_r' and 1 or 0)
            local vx = side ~= 0 and side * 5.5 or (id == 'halo' and 1.5 or -.8)
            local vz = side ~= 0 and -1.8 or (id == 'halo' and -3 or 2.8)
            local vy = id == 'halo' and 5 or (side ~= 0 and 2.8 or 1.4)
            entry.pivot.position = Vector3(rest[1] + vx * t,
                rest[2] + vy * t - 4.9 * t * t, rest[3] + vz * t)
            entry.pivot.rotation = Quaternion((id == 'figure' and 55 or -40) * t,
                vx * 18 * t, (side ~= 0 and side * 100 or 45) * t)
            local size = 1 - .85 * ease(t, .5, .7)
            entry.pivot.scale = Vector3(size, size, size)
        end
    end
    -- Anchor X/Z/yaw are latched once. Sink in place, never chase the boss.
    local sink = ease(wakeTime, .15, 2.2)
    local anchor = self.anchorPosition
    self.plinthRoot.position = Vector3(anchor.x, anchor.y - 2.1 * sink, anchor.z)
    self.plinthRoot:SetDeepEnabled(sink < 1 and not dead)

    for _, entry in ipairs(self.parts) do
        if entry.domain == 'beast' then
            local id, p, rest = entry.id, entry.pose, entry.restPivot
            resetPose(p)
            entry.pivot:SetDeepEnabled(id == 'shell' or (not dormant and wakeTime > .25))
            if entry.data.space == 'ground' then
                local hip, side = entry.data.hip, entry.data.side
                local hx, hy, hz = hip[1] * side, hip[2], hip[3]
                local dz = hz - Beast.STANCE.pivotZ
                -- Move the standing leg's hinge with the rising shell. Geometry
                -- remains the same; folded feet rotate inward about that hinge.
                p.x = hx - rest[1]
                p.y = Beast.DORMANT_Y + rise + hy * math.cos(a) + dz * math.sin(a) - rest[2]
                p.z = Beast.STANCE.pivotZ + dz * math.cos(a) - hy * math.sin(a) - rest[3]
                p.roll = side * (68 * (1 - unfold) + 24 * collapse + 18 * down)
                if walking then
                    local diagonal = id:find('foreleg', 1, true) and side or -side
                    local step = beat * diagonal
                    p.pitch, p.y, p.z = 9 * step, p.y + .14 * math.max(0, step), p.z + .13 * step
                elseif stomp and id:find('foreleg', 1, true) then
                    p.pitch, p.y = -22 * wind + 12 * strike, p.y + .35 * wind
                end
            elseif id == 'head' then
                p.pitch = -Beast.STANCE.headPitch * ready - 16 * wind + 13 * strike + 20 * collapse
                p.z = -1.0 * (1 - unfold)
                p.yaw = sweep and (18 * wind - 30 * strike) or 0
            elseif id == 'jaw' then
                p.pitch = Beast.STANCE.jawOpen * ready + 16 * wind + 10 * strike
            elseif id == 'tail' then
                p.yaw = sweep and (-36 * wind + 65 * strike) or (active and 4 * beat or 0)
                p.pitch = 12 * (1 - unfold) + 15 * collapse
            elseif id == 'body' then
                p.sy = 1 - .08 * collapse
            end
            -- Optional deltas use the same pose record as EnemyModelVisual.
            if active and self.config.posePart then self.config.posePart(enemy, id, p) end
            entry.pivot.position = Vector3(rest[1] + p.x, rest[2] + p.y, rest[3] + p.z)
            entry.pivot.rotation = Quaternion(p.pitch, p.yaw, p.roll)
            entry.pivot.scale = Vector3(p.sx, p.sy, p.sz)
            entry.lit = entry.hitGroup and entry.hitGroup.level > 0 or false
        end
    end
    for i, crystal in ipairs(self.crystals) do
        local rest = crystal.rest
        local launch = crystalAttack and (wind * .18 + strike * .65) or 0
        local sway = active and math.sin(clock * 1.5 + i * .7) * .6 or 0
        crystal.node.position = Vector3(rest.x, rest.y + launch - collapse * .35, rest.z)
        crystal.node.rotation = crystal.restRotation * Quaternion(sway + collapse * 18, Vector3.RIGHT)
        local size = 1 - .12 * collapse
        crystal.node.scale = Vector3(size, size, size)
        crystal.node:SetDeepEnabled(true)
    end
    local phase = type(enemy.phase) == 'number' and enemy.phase or 1
    self.presentationGlow = (dormant and 1.4 or (1.4 + unfold * .8 + math.max(0, phase - 1) * .6
        + wind * (crystalAttack and 2.2 or .6))) * (1 - .9 * collapse)
    self:ApplyCrystalGlow()
    HitMaterial.Rage(self, active and phase >= 2)
    if dead and deathTime + 1e-8 >= (self.config.visualDeathDuration or 1.1) then self:Destroy() end
end

function Visual:Destroy()
    if self.removed then return end
    self:RemoveDormantCollision()
    self:ClearFlash()
    self:ClearHazards()
    self.removed = true
    for _, volume in ipairs(self.volumes) do self.world:RemoveVolume(volume) end
    if self.plinthRoot then self.plinthRoot:Remove() end
    if self.warningRoot then self.warningRoot:Remove() end
    self.warningRoot, self.warningRing, self.warningBand, self.warningLine = nil, nil, nil, nil
    if self.root then self.root:Remove() end
    self.sealChains=nil
    self.parts, self.byId, self.bones, self.volumes, self.crystals, self.warnings = {}, {}, {}, {}, {}, {}
    self.hitGroups, self.hitTemplate, self.hiddenCollisionMaterial = {}, nil, nil
    self.root, self.node, self.body, self.shellRoot, self.statueRoot, self.plinthRoot = nil, nil, nil, nil, nil, nil
end

return Visual
