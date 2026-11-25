-- Island-local metres. The paving sits one voxel above the level terrain shoulder.
local P = require('ruins.RuinsPalette').P
local Perch = { x=12, z=3, radius=8.55, foundation=1.5, surface=1.75 }
Perch.__index = Perch
local RUNE_RADIUS = 5.6
local TAU = 2 * math.pi

function Perch.Distance(x,z)
    return math.sqrt((x-Perch.x)^2+(z-Perch.z)^2)
end

function Perch.SurfacePosition(island)
    return Vector3(island.x+Perch.x,island.base+Perch.surface,island.z+Perch.z)
end

function Perch.Pave(b,material)
    b:Cylinder(Perch.x,Perch.z,Perch.radius,Perch.foundation,Perch.surface,material)
end

function Perch.New(world)
    return setmetatable({world=world,volumeIds={},time=0},Perch)
end

-- Build on the island's brush grid so the ramp, pond and pillar trims share cell edges.
function Perch.BuildStone(masonry)
    local x,z,y = Perch.x,Perch.z,Perch.foundation
    local rim = 8.3
    local b = masonry.brush({x-10,1,z-10},{x+10,6,z+10},.25)
    Perch.Pave(b,P.HOME_PAVING)
    local columns = {}
    for _,i in ipairs({0,1,8,10,11}) do
        local angle = i*math.pi/6
        masonry.column(b,columns,x+rim*math.cos(angle),z+rim*math.sin(angle),y,i%4==1 and 2.75 or 1.25)
    end
    b:Finish({masonry='homeMasonry'})
    masonry.trimColumns(b,columns)

    -- The rear arch occupies the 60 and 120 degree seats around the landing area.
    local rear = z+rim*math.sin(math.pi/3)
    local gate = masonry.brush({x-5.5,y,rear-.75},{x+5.5,11,rear+.75},.25)
    local piers = {}
    masonry.arch(gate,piers,x,rear,rim*math.cos(math.pi/3),3.75,4.25,y)
    masonry.trimCovered(gate,b)
    gate:Finish({masonry='ashlar'})
    masonry.trimColumns(gate,piers)
    masonry.entranceColumn(x-7.125,z+4.125,2.75)
    masonry.entranceColumn(x-7.125,z-4.125,1.25)
end

function Perch:BuildRune(parent,island)
    local mat = Material:new()
    self.material = mat
    assert(mat:SetSurfaceShader('Shaders/BLGL/DragonRune.shader'),'Could not load landing perch rune shader')
    mat:SetShaderParameter('dark_color',Variant(Color(.19,.052,.012,1)))
    mat:SetShaderParameter('main_color',Variant(Color(.76,.24,.035,1)))
    mat:SetShaderParameter('light_color',Variant(Color(1,.55,.095,1)))
    mat:SetShaderParameter('hot_color',Variant(Color(1,.82,.35,1)))
    mat:SetShaderParameter('style',Variant(1.0)) -- twin seven-point stars and the dragon eye
    mat:SetShaderParameter('grid',Variant(96.0))
    mat:SetShaderParameter('intensity',Variant(1.15))
    mat:SetShaderParameter('alpha_scale',Variant(.82))
    self:Update(0)

    local node = parent:CreateChild('DragonLandingPerchRune')
    self.node = node
    local center = Perch.SurfacePosition(island)
    node.position = Vector3(center.x,center.y+.04,center.z)
    local geometry = node:CreateComponent('CustomGeometry')
    geometry:BeginGeometry(0,TRIANGLE_LIST)
    for _,uv in ipairs({{0,0},{1,0},{1,1},{0,0},{1,1},{0,1}}) do
        local x,z = (2*uv[1]-1)*RUNE_RADIUS,(2*uv[2]-1)*RUNE_RADIUS
        geometry:DefineVertex(Vector3(x,0,z))
        geometry:DefineNormal(Vector3.UP)
        geometry:DefineTexCoord(Vector2(uv[1],uv[2]))
    end
    geometry:Commit()
    geometry:SetMaterial(mat)
    geometry.castShadows = false
end

function Perch:Update(dt)
    if not self.material then return end
    -- In 120 seconds all rings (including the shader's fractional turns) and the pulse repeat.
    self.time = (self.time+dt)%120
    local angle = TAU*self.time/120
    self.material:SetShaderParameter('spin',Variant(4*angle))
    self.material:SetShaderParameter('spin2',Variant(5*angle))
    self.material:SetShaderParameter('pulse',Variant(.24+.16*math.sin(30*angle)))
end

function Perch:Stop()
    if self.node then self.node:Remove(); self.node=nil end
    if self.material then self.material:Dispose(); self.material=nil end
    if self.world then
        for i=self.world:GetVolumeCount()-1,0,-1 do
            local volume=self.world:GetVolume(i)
            if volume and self.volumeIds[volume:GetVolumeId()] then
                local node=volume:GetNode()
                self.world:RemoveVolume(volume)
                volume:Dispose()
                if node then node:Dispose() end
            end
        end
        self.world,self.volumeIds=nil,nil
    end
end

return Perch
