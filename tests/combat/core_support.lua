-- Offline Vector3 math (no engine or Runtime). Anim tests supply quaternion math.
package.path='./scripts/?.lua;./tests/combat/?.lua;'..package.path
local AnimMock=require('anim_mock')
local V={}; V.__index=V
local function New(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},V) end
function V.__add(a,b) return New(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return New(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__unm(a) return New(-a.x,-a.y,-a.z) end
function V.__mul(a,b) if type(a)=='number' then a,b=b,a end; return New(a.x*b,a.y*b,a.z*b) end
function V.__div(a,b) return a*(1/b) end
function V:LengthSquared() return self.x^2+self.y^2+self.z^2 end
function V:Length() return math.sqrt(self:LengthSquared()) end
function V:Normalized() local n=self:Length(); return n>0 and self/n or New() end
function V:DotProduct(b) return self.x*b.x+self.y*b.y+self.z*b.z end
function V:Lerp(b,t) return self+(b-self)*t end
_G.Vector3=setmetatable({ZERO=New(),UP=New(0,1,0),RIGHT=New(1,0,0),FORWARD=New(0,0,1)}, {__call=function(_,...) return New(...) end})
local function NewTrainingDummy(position,node)
    local dummy={id='training_dummy',training=true,position=position,node=node,hp=9999,maxHP=9999,
        active=true,dead=false,aggro=false,config={height=1.8},parts={}}
    local shapes={{id='body',center=position+Vector3(0,1,0),radius=.6,weak=false,enabled=true}}
    function dummy:GetHurtShapes() return shapes end
    function dummy:ApplyHit(info)
        self.hp=math.max(0,self.hp-info.dmg)
        local weapon=info.kind=='sword' and 'sword' or 'bow'
        if self.debugHits then print(string.format('Dummy hit: %s %s dmg=%.2f part=%s',weapon,info.tier or info.clip or 'unknown',info.dmg,info.part or 'body')) end
        return {hit=true,killed=false}
    end
    function dummy:Update() self.hp=9999 end
    function dummy:Destroy() self.active=false; if self.node then self.node:Remove() end end
    return dummy
end

return {NewTrainingDummy=NewTrainingDummy,anim=AnimMock,near=function(a,b) assert(math.abs(a-b)<1e-6,tostring(a)..' ~= '..tostring(b)) end}
