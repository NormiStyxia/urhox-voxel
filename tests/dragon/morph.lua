-- Drive the production shader parameters, vertex emission, billboard trajectories
-- and both directions with engine draw calls recorded in memory.
local mock=require('tests.combat.weapon_mock')
package.loaded['urhox-libs.Platform.PlatformUtils']={IsWebPlatform=function()return false end,IsMobilePlatform=function()return false end}
local noop=function() end
Vector3.RIGHT=Vector3(1,0,0)
Quaternion=function() return {} end
local function mat()
    return {params={},SetCullMode=noop,SetTechnique=noop,SetSurfaceShader=function()return true end,
        SetShaderParameter=function(s,k,v)s.params[k]=v end,Dispose=function(s)assert(not s.disposed);s.disposed=true end}
end
Material={new=mat};cache={GetResource=noop}
require('dragon.VoxelFX').Material=mat
local node={}
node.__index=node
function node:CreateChild()return setmetatable({},node)end
function node:Remove()assert(not self.removed);self.removed=true end
function node:CreateComponent(kind)
    if kind=='BillboardSet' then
        return {items={},SetMaterial=function(s,m)s.mat=m end,GetMaterial=function(s)return s.mat end,
            SetNumBillboards=function(s,n) for i=0,n-1 do s.items[i]={} end end,
            GetBillboard=function(s,i)return s.items[i] end,Commit=noop,SetRelative=noop,SetSorted=noop}
    end
    assert(kind=='CustomGeometry')
    local g=mock.CustomGeometry(self)
    function g:SetMaterial()end
    return g
end
local fx=require('dragon.DragonMorphFX').New(node)
local origin=Vector3(720,7.75,3)
local count,scale=0,1
local function commit()count=count+1 end
local function show(s)scale=s end
for _,target in ipairs({'dragon','human'}) do
    local start=count
    assert(fx:Start(origin,target,commit,show))
    assert(not fx:Start(origin,target,commit))
    fx:Update(.32)
    local rune=fx.rune.mat.params
    assert(rune.spin*rune.spin2<0 and rune.fade>0 and fx.pixels:Count()==0)
    assert((rune.spin>0)==(target=='dragon'))
    fx:Update(.38)
    assert(fx.pixels:Count()==96 and fx.glints:Count()==18 and #fx.mesh.vertices>=300)
    local mote=fx.pixels.list[1]
    local before=mote.pos
    fx:Update(.09)
    assert(count==start and scale<.25 and mote.pos.y>before.y and mote.pos.x~=before.x)
    assert((mote.pos-origin):Length()<5 and mote.pos.x>715)
    fx:Update(.02);assert(count==start+1)
    fx:Update(1);assert(count==start+1 and not fx.active and not fx.root.enabled and scale==1)
    assert(fx.pixels:Count()==0 and fx.glints:Count()==0)
end
assert(fx:Start(origin,'human',commit,show));fx:Update(.69);fx:Cancel()
assert(count==2 and scale==1 and not fx.commit)
assert(fx:Start(origin,'dragon',commit));fx:Update(2);assert(count==3 and not fx.active)
local root,material=fx.root,fx.rune.mat
fx:Destroy();fx:Destroy();assert(root.removed and material.disposed)
print('PASS both morph clocks, 96 pixels, 18 glints, 10 paired butterflies, single handover, cancellation, long frame, pool cleanup')

-- First use advances the build once per update, including a long frame at
-- handover. A cancelled request keeps its source and can resume the same build.
local pending=require('dragon.DragonMorphFX').New(node)
local steps,commits=0,0
pending.prepare=function()
    steps=steps+1
    return steps>=4
end
local function countCommit() commits=commits+1 end
assert(pending:Start(origin,'dragon',countCommit) and steps==0)
pending:Update(2)
assert(pending.active and pending.time==.25 and commits==0)
pending:Cancel()
assert(pending:Start(origin,'dragon',countCommit))
pending:Update(2); pending:Update(2)
assert(commits==0 and steps==3)
pending:Update(2)
assert(commits==1 and steps==4 and not pending.active)
assert(pending:Start(origin,'human',countCommit))
pending:Update(2)
assert(commits==2 and steps==4)
pending:Destroy()
print('PASS deferred first morph, cancellation, resumption and warm reverse morph')
