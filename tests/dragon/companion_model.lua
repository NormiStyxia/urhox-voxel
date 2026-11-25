-- Construct the real BB mesh and move the real palm locator with offline engine doubles.
dofile('tests/combat/core_support.lua')
local baseQuaternion=Quaternion
Quaternion=function(a,b,c)
    if type(b)=='table' then
        local h=math.rad(a)*.5
        return baseQuaternion(math.cos(h),b.x*math.sin(h),b.y*math.sin(h),b.z*math.sin(h))
    end
    return baseQuaternion(a,b,c)
end
Clamp=function(v,lo,hi) return math.max(lo,math.min(v,hi)) end
Lerp=function(a,b,t) return a+(b-a)*t end
Vector2=function(x,y) return {x=x,y=y} end
local function noop() end
local vertices,uvs,geometries=0,0,0
local atlas
local material={SetSurfaceTexture=function(_,slot,texture) assert(slot=='albedo_map');atlas=texture end}
cache={GetResource=function(_,kind,path)
    if kind=='Material' then assert(path=='Materials/Nomi.xml');return {Clone=function()return material end} end
    assert(kind=='Texture2D')
    return path
end}
local Node={}
Node.__index=Node
function Node:CreateChild(name)
    return setmetatable({parent=self,name=name,position=Vector3.ZERO,rotation=Quaternion()},Node)
end
function Node:CreateComponent(kind)
    assert(kind=='CustomGeometry')
    geometries=geometries+1
    return {BeginGeometry=noop,Commit=noop,DefineNormal=noop,
        DefineVertex=function(_,v) assert(v.x==v.x);vertices=vertices+1 end,
        DefineTexCoord=function(_,uv) assert(uv.x>=0 and uv.x<=1 and uv.y>=0 and uv.y<=1);uvs=uvs+1 end,
        SetMaterial=function(_,_,m) assert(m==material) end}
end
local function world(node,p)
    if not node.parent then return p end
    return world(node.parent,node.position+node.rotation*p)
end
local character=require('game.BlockCharacter').Create(Node,require('game.LongnuYSMData'))
assert(atlas=='Textures/Characters/longnu.png' and uvs==vertices and vertices%3==0 and geometries>50)
local palm=assert(character:HandSocket('right'))
local function pose(armed)
    for _=1,30 do character:Update(1/60,{onGround=true,armed=armed,moveSpeed=0}) end
    return world(palm,Vector3.ZERO)
end
local rest=pose(false)
local cast=pose(true)
assert(cast.z>rest.z+.12 and cast.y>rest.y+.08,'palm moves forward and up while charging')
print(('PASS %d character batches, %d vertices, atlas and posed palm; cast delta Y=%.3f Z=%.3f m'):format(geometries,vertices,cast.y-rest.y,cast.z-rest.z))
