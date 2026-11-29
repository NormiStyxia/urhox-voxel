-- Exercise the real HUD selection and layout, recording its drawing bounds.
dofile('tests/combat/core_support.lua')
package.loaded['ui.PixelDraw']={colors={}}
local Touch=require('ui.TouchInput')
local Kit=require('ui.HudKit')
local HUD=require('ui.CombatHUD')
local noop=function() end
for _,key in ipairs({'nvgSave','nvgRestore','nvgIntersectScissor','nvgBeginPath','nvgMoveTo','nvgLineTo',
    'nvgStroke','nvgStrokeColor','nvgStrokeWidth'}) do _G[key]=noop end
Kit.Color,Kit.Band,Kit.Ornament,Kit.Gem=noop,noop,noop,noop
Kit.TextWidth=function(_,label,size) return utf8.len(label)*size end
local bars,labels
Kit.SlantBar=function(_,x,y,w,h,frac,trail,color,deep,alpha)
    bars[#bars+1]={x=x,y=y,w=w,h=h,frac=frac,alpha=alpha}
end
Kit.Text=function(_,label,x,y) labels[label]={x=x,y=y} end

local boss={kind='colossus_beast',name='石甲巨兽',boss=true,active=true,dormant=true,awakeDone=false,
    hp=60,maxHP=100,parts={foreleg_l={armor=3,maxArmor=5},foreleg_r={armor=0,maxArmor=5}},hint='攻击圣像封印'}
local data={moves={age=0,hp=100},enemies={boss}}
local safe={left=32,right=20,top=4}
local bounds={statusRight=252,clockLeft=600,statusBottom=70}
local function draw(w,h)
    HUD.Set(data)
    bars,labels={},{}
    HUD.Render({},w,h,safe,bounds)
end
Touch.SetEnabled(true)
draw(844,390)
assert(not HUD.HasBoss() and #bars==0 and HUD.Hint()==boss.hint)
boss.dormant,boss.aggro=false,true
draw(844,390)
assert(not HUD.HasBoss() and #bars==0,'awakening aggro cannot reveal the bar')
boss.awakeDone=true
draw(844,390)
assert(HUD.HasBoss() and bars[1].alpha==0)
data.moves.age=1
for _,case in ipairs({{844,390,600},{667,375,412},{568,320,315},{480,320,250}}) do
    local w,h,clockLeft=table.unpack(case)
    bounds.clockLeft=clockLeft
    draw(w,h)
    assert(#bars==4 and bars[1].frac==.6 and bars[1].alpha==1)
    assert(labels['石甲巨兽'] and labels['60%'] and labels['阶段 1'] and labels['左足'] and labels['右足'])
    for _,bar in ipairs(bars) do
        assert(bar.x>bounds.statusRight and bar.w>0 and bar.x+bar.w<=w-safe.right)
        assert(bar.y+bar.h<h*.5-25,'clear of reticle')
        local clockTop=safe.top+11.2*Kit.Scale(w,h,true)+5
        assert(bar.y+bar.h<clockTop or bar.y>=safe.top+44 or bar.x+bar.w<clockLeft,'clear of clock')
        assert(bar.x+bar.w<w-safe.right-112,'clear of navigation')
    end
    assert(bars[1].y<safe.top+25,'anchored to safe top')
end
boss.qte={active=true,window=true,progress=.6}
draw(844,390)
assert(labels['点回溯'] and #bars==3 and bars[3].frac==.6)
Touch.SetEnabled(false)
bounds.clockLeft=1080
draw(1280,720)
local k=Kit.Scale(1280,720,false)
assert(labels['RUIN GUARDIAN'] and labels['时隙回溯'])
assert(math.abs(bars[1].y-(safe.top+44*k))<1e-6 and math.abs(bars[1].w-520*k)<1e-6)
boss.awakeDone,boss.dormant=false,true
draw(1280,720)
assert(not HUD.HasBoss() and #bars==0)
local other={boss=true,aggro=true,hp=100,maxHP=100,name='守卫'}
data.enemies[2]=other
draw(1280,720)
assert(HUD.HasBoss() and labels['守卫'])
print('PASS Boss dormancy, awakening, reset, generic boss, four safe-area landscape layouts, QTE and desktop geometry')
