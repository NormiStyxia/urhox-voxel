-- Record the actual rune mesh and material writes in an offline scene.
dofile('validation/night-fx/fixture.lua')
local Home=require('ruins.HomeIsland')
local Perch=require('ruins.DragonLandingPerch')
local root=Node()
local geometry
local createChild=root.CreateChild
function root:CreateChild(name)
    local child=createChild(self,name)
    local createComponent=child.CreateComponent
    function child:CreateComponent(kind)
        assert(kind=='CustomGeometry')
        geometry=createComponent(self,kind)
        return geometry
    end
    return child
end

local function volume(id)
    local node=Node()
    return {GetVolumeId=function() return id end,GetNode=function() return node end,
        Dispose=function(v) assert(not v.disposed); v.disposed=true end}
end
local foreign,owned=volume(10),volume(11)
local world={volumes={foreign,owned}}
function world:GetVolumeCount() return #self.volumes end
function world:GetVolume(i) return self.volumes[i+1] end
function world:RemoveVolume(v) assert(v==owned); table.remove(self.volumes,2) end

local perch=Perch.New(world)
perch.volumeIds[owned:GetVolumeId()]=true
perch:BuildRune(root,Home)
local node,mat=perch.node,geometry.material
local feet=Home.DragonLandingPosition()
assert(feet.x==Home.x+12 and feet.z==Home.z+3 and feet.y==Home.base+1.75)
assert(node.position.x==feet.x and node.position.z==feet.z and math.abs(node.position.y-feet.y-.04)<1e-6)
assert(#geometry.verts==6 and geometry.commits==1 and geometry.castShadows==false)
local radius=geometry.verts[2].x
assert(radius>=5 and radius<=6)
for _,v in ipairs(geometry.verts) do
    assert(v.y==0 and v.normal.y==1)
    assert(math.abs(v.x)==radius and math.abs(v.z)==radius)
    assert(v.uv.x==(v.x/radius+1)/2 and v.uv.y==(v.z/radius+1)/2)
end
local p=mat.params
for _,key in ipairs({'dark_color','main_color','light_color','hot_color'}) do
    local c=p[key]; assert(c.r>c.g and c.g>c.b and c.a==1,key)
end
local start=p.pulse
perch:Update(1)
assert(p.spin~=0 and p.spin2~=0 and p.spin~=p.spin2 and p.pulse>start)
perch:Update(2)
assert(p.pulse<start and geometry.commits==1)
perch:Update(117)
assert(p.spin==0 and p.spin2==0 and p.pulse==start)
perch:Stop()
perch:Stop()
perch:Update(1)
assert(node.disposed and mat.disposed and owned.disposed and owned:GetNode().disposed)
assert(#world.volumes==1 and world.volumes[1]==foreign and not foreign.disposed)
print('PASS horizontal rune mesh, landing point, four warm colors, two rotations, breathing, loop and repeated teardown')
