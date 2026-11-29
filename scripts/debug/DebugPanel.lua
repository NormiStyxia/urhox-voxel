-- A page inside SettingsMenu: the menu keeps ownership of focus, input and the
-- closing release latch. Only load an arena/scene adapter when its page is used.
local Panel={}
Panel.__index=Panel
local sections={'家园','时钟','怪物','场景','诊断'}
local stages={'废墟','一层','两层','三层'}
local opponents={{'WoodSpirit','木灵'},{'NestWeaver','织巢虫'},{'RockColossus','岩甲巨兽'},
    {'RuinConstruct','遗迹构装体'},{'TimeWraith','时蚀灵体'},
    {'MossBeetle','苔壳虫'},{'StoneSentry','碎石哨灵'},{'ColossusBeast','石甲巨兽'}}

function Panel.New(game)
    return setmetatable({game=game,section='家园',page=1},Panel)
end

local function action(label,run,enabled,active)
    return {label=label,run=run,enabled=enabled,active=active}
end

function Panel:Actions()
    local game=self.game
    if self.section=='家园' then
        local home=require('ruins.HomeIsland')
        local function available()
            return game~=nil and not game.leaveArena and game.region=='home' and (not game.ride or game.ride.mode=='free')
                and not (game.placement and game.placement.active)
                and not (game.combat and game.combat.moves and game.combat.moves.dead)
        end
        local actions={}
        for i,label in ipairs(stages) do
            actions[i]=action(label,function()
                if not available() then return false,'请在家园步行时预览' end
                return home.SetHouseStage(i-1)
            end,available(),home.GetHouseStage()==i-1)
        end
        return actions,available() and '房屋层数预览' or '请在家园步行时预览'
    elseif self.section=='时钟' then
        local clock=game and not game.leaveArena and game.dayNight
        local actions={}
        for i,hour in ipairs({6,12,18,0}) do
            actions[i]=action(('%02d:00'):format(hour),function()
                if not clock or game.leaveArena then return false end
                clock:SetHour(hour)
                if clock.lockHour~=nil then clock.lockHour=hour end
            end,clock~=nil)
        end
        actions[#actions+1]=action(clock and clock.fast and '恢复正常流速' or '快进 ×30',function()
            if not clock or game.leaveArena then return false end
            clock.fast=not clock.fast
            if clock.fast then clock.lockHour=nil end
        end,clock~=nil,clock and clock.fast)
        return actions,clock and clock:ClockText() or '等待昼夜系统'
    elseif self.section=='怪物' then
        local loaded,arena=pcall(require,'debug.EnemyArena')
        if not loaded then return {},'试怪场模块未就绪' end
        local active=arena.IsActive()
        local actions={action(active and '离开试怪场' or '进入试怪场',function()
            if arena.IsActive() then return arena.Leave() end
            return arena.Enter(game)
        end)}
        for _,opponent in ipairs(opponents) do
            actions[#actions+1]=action(opponent[2],function()
                if arena.IsActive() then return arena.Spawn(opponent[1]) end
            end,active)
        end
        actions[#actions+1]=action('清除怪物',function() if arena.IsActive() then return arena.Clear() end end,active)
        return actions,active and '试怪场' or '进入试怪场后可选择怪物'
    elseif self.section=='场景' then
        local loaded,commands=pcall(require,'debug.SceneCommands')
        if not loaded then return {},'场景指令模块未就绪' end
        if game and game.BindSceneCommands then game.BindSceneCommands(commands) end
        return commands.Actions(game),'场景指令'
    end
    local settings=require('ruins.GameSettings')
    local actions={}
    for _,item in ipairs({{'debugLog','性能诊断'},{'perfHud','性能小字'}}) do
        local key,label=item[1],item[2]
        local on=settings.Get(key)
        actions[#actions+1]=action(label..(on and ' · 开' or ' · 关'),function() settings.Set(key,not settings.Get(key)) end,true,on)
    end
    actions[#actions+1]=action('打印最近日志',function()
        for _,line in ipairs(require('ruins.DebugLog').GetRecent(40)) do print(line) end
    end)
    return actions,'性能与日志'
end

function Panel:Caption()
    if self.section=='时钟' and self.game and self.game.dayNight then return self.game.dayNight:ClockText() end
    return self.caption
end

function Panel:Layout(box,add,refresh,back,close)
    local x,y,w=box.x+16,box.y+44,box.w-32
    local tab=w/#sections
    for i,name in ipairs(sections) do
        add(name,x+(i-1)*tab,y,tab-3,32,function()
            if self.section=='时钟' and name~='时钟' then self:Close() end
            self.section,self.page,self.message=name,1,nil
            refresh()
        end,self.section==name)
    end
    local actions,caption=self:Actions()
    self.caption=self.message or caption
    y=y+58
    local footer=box.y+box.h-46
    local rows=math.max(1,math.floor((footer-y-4)/40))
    local capacity=2*rows
    local pages=math.max(1,math.ceil(#actions/capacity))
    self.page=math.min(self.page,pages)
    local start=(self.page-1)*capacity
    for i=start+1,math.min(#actions,start+capacity) do
        local item=actions[i]
        local col,row=(i-start-1)%2,(i-start-1)//2
        add(item.label,x+col*w/2,y+row*40,w/2-4,38,function()
            local ok,msg=item.run()
            self.message=type(msg)=='string' and msg or (ok==false and '当前无法执行' or nil)
            refresh()
        end,item.active,item.enabled==false)
    end
    local slots=pages>1 and 4 or 2
    local width=w/slots
    add('返回设置',x,footer,width-4,38,back)
    if pages>1 then
        add('上一页',x+width,footer,width-4,38,function() self.page=self.page-1;refresh() end,false,self.page==1)
        add('下一页',x+width*2,footer,width-4,38,function() self.page=self.page+1;refresh() end,false,self.page==pages)
    end
    add('返回游戏',x+(slots-1)*width,footer,width,38,close)
end

function Panel:Close()
    if self.game and self.game.dayNight then self.game.dayNight.fast=false end
end

return Panel
