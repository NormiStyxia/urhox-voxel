package.path='scripts/?.lua;tests/?.lua;'..package.path
local support=require('combat.enemy_support')
local Spawner=require('combat.enemies.Spawner')
local Beast=require('combat.enemies.StoneBeast')
local WoodSpirit=require('combat.enemies.actors.WoodSpirit')
local terrain,combat=support.Fixture()
local sp=setmetatable({},Spawner)
sp:Init(nil,nil,terrain,combat,'training')

local function add(class,x,id)
    local enemy=class.New(nil,nil,terrain,combat,Vector3(x,0,0),id)
    enemy.attackGroup=sp.attackGroup
    enemy:SetActive(false)
    sp.enemies[#sp.enemies+1]=enemy
    return enemy
end

local boss=add(Beast,0,'boss')
sp.boss=boss
local pack={add(WoodSpirit,19,'left'),add(WoodSpirit,20.5,'center'),add(WoodSpirit,21,'right')}
local extra=add(WoodSpirit,32,'reserve')
local function tick(x)
    combat.pos=Vector3(x,0,0)
    sp:Update(.02,combat.pos)
    assert(sp.activeCount<=4 and sp.aiUpdates<=4,'four living AI slots including boss')
    assert(sp.attackGroup.count<=2,'at most two concurrent melee attacks')
end

tick(1)
assert(boss.aggro)
for _,enemy in ipairs(pack) do assert(not enemy.aggro,'outside individual aggro radius') end
tick(20)
assert(boss.active and boss.aggro,'boss keeps pursuing beyond its arena, within its leash')
for _,enemy in ipairs(pack) do assert(enemy.active and enemy.state=='ALERT','nearby minor must independently alert') end
assert(not extra.active and sp.aiUpdates==4,'nearest three minors share the remaining slots')

local attacked={}
local sawWaiting=false
for frame=1,200 do
    tick(20)
    for _,enemy in ipairs(pack) do
        assert(enemy.aggro,'waiting for an attack slot must not drop aggro')
        if enemy.state=='ATTACK' then attacked[enemy.id]=true end
        if sp.attackGroup.count==2 and enemy.state=='CHASE' and not enemy.attackToken then sawWaiting=true end
    end
end
assert(sawWaiting,'a third melee actor waits while the attack slots are occupied')
for _,enemy in ipairs(pack) do assert(attacked[enemy.id],'waiting attacker eventually attacks: '..enemy.id) end
assert(boss.aggro and not extra.aggro)
tick(-45)
assert(not boss.active and not boss.aggro and sp.attackGroup.count==0,'distance still releases AI and attack slots')
sp:Destroy()
print('PASS independent minor aggro with pursuing StoneBeast, four AI slots, melee contention and distance reset')
