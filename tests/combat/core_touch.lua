-- Module-level ownership test; NOT a browser/native TouchCancel propagation test.
package.path='./scripts/?.lua;'..package.path
local callbacks={}
local panel={Extend=function() return setmetatable({}, {__call=function(_,p) return p end}) end}
package.loaded['urhox-libs/UI']={Panel=panel}
package.loaded['ui.PixelDraw']={Metrics=function() return 844,390,{left=0,right=0,top=0,bottom=0} end,
    Snap=function(x) return math.floor(x/2+.5)*2 end,colors={}}
local menu=false
package.loaded['ui.SettingsMenu']={IsBlocked=function() return menu end,IsOpen=function() return menu end,
    Open=function() menu=true; return true end,Click=function() end}
package.loaded['ruins.GameSettings']={TouchDetected=function() end}
GetPlatform=function() return 'Web' end
Node=function() return {CreateScriptObject=function() return {SubscribeToEvent=function(_,name,fn) callbacks[name]=fn end,
    UnsubscribeFromAllEvents=function() end} end,Remove=function() end} end
for i,name in ipairs({'SPACE','SHIFT','F','E','R','Q','C','G','L','B','TAB','T'}) do _G['KEY_'..name]=i end
local Input=require('ui.TouchInput')
local Controls=require('ui.TouchControls')
local state={combat=false}
local cancelled=0
Controls.Attach({AddChild=function() end},function() return state end,nil,function() cancelled=cancelled+1 end)
for _,weapon in ipairs({'time','sword','bow'}) do
    state.weapon,state.combat=weapon,weapon~='time'
    Controls.Sync()
    Controls.BeginTouch(30,694,244)
    assert(Input.KeyPress(KEY_Q) and not Input.KeyPress(KEY_Q),weapon..' skill has one Q edge')
    Controls.EndTouch(30)
    Controls.BeginTouch(31,706,174);assert(Input.KeyPress(KEY_E));Controls.EndTouch(31)
    Controls.BeginTouch(32,626,258);assert(Input.KeyPress(KEY_R));Controls.EndTouch(32)
end
state.weapon,state.combat='time',false;Controls.Sync()
Controls.BeginTouch(1,100,290); Controls.MoveTouch(1,100,250)
Controls.BeginTouch(2,776,322); assert(Input.Down('attack'))
Controls.BeginTouch(3,500,210); Controls.MoveTouch(3,510,220)
local f=Input.MoveAxis(); local x,y=Input.ConsumeLook()
assert(f>0 and x==10 and y==10,'three independent finger owners')
state.combat=true; Controls.Sync()
assert(not Input.Down('attack') and not Input.Press('attack'))
assert(Input.MoveAxis()>0,'mode change keeps stick owner')
Controls.CancelActions(); assert(Input.MoveAxis()>0,'State transition also preserves joystick')
Controls.EndTouch(2); Controls.BeginTouch(4,776,322); assert(Input.Down('attack'))
state.weapon='bow'
Controls.BeginTouch(8,676,338)
assert(Input.Press('run') and Input.Down('run'),'run button is held from pointer down')
assert(not Input.Press('run'),'held run does not duplicate press edges')
Controls.EndTouch(8);assert(not Input.Press('run'),'release has no press edge')
Controls.MoveTouch(4,710,280)
x,y=Input.ConsumeLook()
assert(x==-66 and y==-42 and Input.Down('attack'),'bow drag retains button ownership outside hit area')
Controls.MoveTouch(3,520,225)
x,y=Input.ConsumeLook(); assert(x==10 and y==5,'third finger remains independent while bow aims')
Controls.MoveTouch(1,100,250); assert(not Input.Down('sprint'))
callbacks.TouchCancel()
assert(not Input.Down('attack') and not Input.Press('attack') and Input.MoveAxis()==0)
Controls.BeginTouch(12,776,322)
Controls.MoveTouch(12,776.7,322);Controls.MoveTouch(12,777.4,322)
x,y=Input.ConsumeLook();assert(x==0 and y==0,'under 2dp stays below drag threshold')
Controls.MoveTouch(12,778.1,322);x,y=Input.ConsumeLook()
assert(math.abs(x-2.1)<1e-8 and y==0,'crossing threshold delivers all accumulated movement')
Controls.MoveTouch(12,777.1,322);x,y=Input.ConsumeLook();assert(math.abs(x+1)<1e-8)
Controls.Cancel()
Controls.BeginTouch(5,776,222) -- jump, not attack
assert(not Input.Down('attack'))
Controls.Cancel()
Controls.BeginTouch(6,776,322); assert(Input.Down('attack'))
Controls.BeginTouch(7,808,22) -- menu
assert(not Input.Down('attack') and Controls.menuOpen)
assert(cancelled>=3)
-- Forge IsOpen feeds the existing state.blocked port for the entire modal and
-- release latch, independently of the visual fade's narrower HudHidden window.
Controls.menuOpen=false;menu=false;state.blocked=true;Controls.Sync()
Controls.BeginTouch(20,776,322);Controls.BeginTouch(21,100,290);Controls.MoveTouch(21,100,250)
assert(Controls.IsBlocked() and not Input.Down('attack') and Input.MoveAxis()==0,'forge blocks buttons and joystick')
state.blocked=false;Controls.Sync();Controls.BeginTouch(22,776,322)
assert(Input.Down('attack'),'fresh touch restores after forge closes');Controls.Cancel()
local sf=assert(io.open('scripts/ruins/RuinsScene.lua'));local scene=sf:read('*a');sf:close()
assert(scene:find('or ForgePanel.IsOpen() or WeaponWheel.IsBlocked()',1,true),'scene preserves the forge modal input gate')
assert(not callbacks.KeyDown,'touch emulation has no keyboard listener')
Controls.Stop()
local file=assert(io.open('scripts/ruins/RuinsHUD.lua'));local hudSource=file:read('*a');file:close()
local hud={}
for _,name in ipairs({'SelectHint','HelpLines'}) do
 local body=assert(hudSource:match('(function M:'..name..'.-)\nend') or hudSource:match('(function M%.'..name..'.-)\nend'))..'\nend'
 assert(load(body,'HUD hint priority','t',setmetatable({M=hud},{__index=_G})))()
end
assert(hud.SelectHint('满蓄','目标','Pointer')=='满蓄')
assert(hud.SelectHint(nil,'目标','Pointer')=='目标')
assert(hud.SelectHint('','','Pointer')=='Pointer')
local helpCombat=table.concat(hud.HelpLines('combat'),' ')
assert(helpCombat:find('Shift 冲刺',1,true) and not helpCombat:find('碎时',1,true) and not helpCombat:find('滑翔',1,true))
assert(table.concat(hud.HelpLines('mounted'),' '):find('持续吐息',1,true))
assert(table.concat(hud.HelpLines('explore'),' '):find('E 冻结',1,true))
print('PASS one hint slot priority, mode-specific help, no independent touch shortcut')
print('PASS module ownership: stick+attack+look, group retirement, no combat sprint, TouchCancel/menu clear held and edge')

-- Record the live desktop bar for each selection, including separate Q feedback.
local file=assert(io.open('scripts/ui/LevelHUD.lua'))
local level=file:read('*a');file:close()
local definitions=assert(level:match('(local SPELL_BUTTONS=.-)local MOUNT_GROUND'))
local bar=assert(level:match('(local function SkillBar.-\nend)'))
for _,weapon in ipairs({'time','sword','bow'}) do
    local keys,slots={},{}
    local noop=function()end
    local kit={Band=noop,Ornament=noop,Text=noop,
        Keycap=function(_,key,_,_,_,_,_,measure)
            if measure then keys[#keys+1]=key end
            return 10
        end,
        SkillSlot=function(_,_,_,_,_,_,slot) slots[#slots+1]=slot end}
    local env=setmetatable({K=kit,C={},CombatHUD={Active=function()return weapon~='time' end,
        Weapon=function()return weapon end,Charge=function()return .6 end}},{__index=_G})
    local draw=assert(load(definitions..bar..'\nreturn SkillBar','HUD weapon bar','t',env))()
    local state={skillCool=2,skillTotal=4,skillFlash=0,cool={shatter=.35},cd={shatter=.35}}
    draw(nil,state,1280,720,{bottom=0},1)
    assert(table.concat(keys,',')=='左键,Q,E,R' and slots[2].cool==2 and slots[2].total==4)
    assert(slots[1].charge==(weapon=='bow' and .6 or 0))
    state.skillCool,state.skillFlash=0,1
    draw(nil,state,1280,720,{bottom=0},1)
    assert(slots[6].cool==0 and slots[6].flash==1)
end
