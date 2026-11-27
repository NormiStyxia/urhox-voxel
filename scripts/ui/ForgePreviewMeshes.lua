-- Meshes and palettes exported from prototype/forge-panel/weapon-pixel-orbit.html.
-- Vertices use 1/10000 model units. Each face stores three vertex indices and a palette index.
local data = {
    ramps = {
        {{118,136,162},{164,182,206},{208,222,236},{242,248,255}},
        {{218,166,46},{244,198,74},{255,224,112},{255,244,180}},
        {{34,102,202},{54,142,242},{98,182,255},{172,222,255}},
        {{46,58,92},{68,86,128},{96,118,166},{136,158,202}},
        {{56,104,174},{86,144,212},{126,182,238},{176,216,248}},
        {{104,64,40},{146,92,54},{184,122,74},{218,158,104}},
        {{152,52,44},{204,78,56},{238,122,76},{255,184,112}},
        {{44,112,168},{66,152,212},{104,192,240},{168,228,255}},
        {{38,118,104},{56,158,136},{88,198,168},{152,234,206}},
        {{168,186,212},{202,218,238},{230,240,252},{250,253,255}},
        {{182,82,16},{228,122,28},{252,168,54},{255,214,116}},
        {{156,174,192},{192,208,222},{222,232,240},{246,248,244}},
        {{38,68,128},{58,98,172},{88,136,212},{132,178,242}},
        {{138,76,192},{178,108,232},{214,148,252},{244,198,255}},
        {{72,56,88},{102,80,122},{136,110,158},{174,146,196}},
        {{22,52,136},{38,94,212},{68,148,248},{116,204,255},{186,236,255},{248,252,255}},
        {{118,123,134},{156,160,170},{202,202,198},{234,230,218}},
        {{146,150,160},{172,175,184},{194,194,192},{214,212,204}},
        {{154,114,44},{188,144,58},{222,178,84},{244,214,128}},
        {{124,24,36},{182,42,54},{228,84,54},{248,148,74},{255,208,138},{255,246,216}},
        {{24,58,136},{44,104,202},{78,160,246},{136,214,255},{202,238,255},{248,253,255}},
        {{18,78,74},{32,128,118},{64,184,164},{120,226,204},{188,248,230},{245,255,250}},
        {{132,26,38},{186,44,54},{228,82,66},{248,142,102}},
        {{148,62,20},{204,102,28},{242,152,52},{255,208,112}},
        {{130,30,78},{186,52,114},{232,96,154},{252,168,204}},
        {{30,68,144},{50,114,206},{86,162,240},{146,210,255}},
        {{46,96,150},{78,148,204},{124,196,242},{186,232,255}},
        {{50,48,136},{82,84,194},{124,128,236},{176,184,252}},
        {{20,86,78},{34,136,120},{62,184,162},{118,224,200}},
        {{78,46,132},{118,74,184},{160,112,222},{204,164,248}},
        {{148,108,38},{188,144,56},{226,184,84},{248,220,136}},
        {{110,124,148},{152,168,192},{194,208,226},{232,240,248}},
        {{192,190,180},{218,216,206},{238,236,226},{250,248,240}},
        {{98,60,38},{138,88,52},{176,118,72},{208,150,98}},
        {{44,54,68},{44,54,68},{56,68,84},{56,68,84}},
    },
}

local weapons={
    iron = function() return require('ui.forgeMeshes.Iron') end,
    warden = function() return require('ui.forgeMeshes.Warden') end,
    wing = function() return require('ui.forgeMeshes.Wing') end,
    field = function() return require('ui.forgeMeshes.Field') end,
    silver = function() return require('ui.forgeMeshes.Silver') end,
    thorn = function() return require('ui.forgeMeshes.Thorn') end,
    clock = function() return require('ui.forgeMeshes.Clock') end,
}
local imprintIds={
    fengmang=true, ruishi=true, baiyu=true, manxian=true, xinghui=true, yuzhen=true, zhenren=true, changfeng=true, zaojia=true, zhenshi=true, liedi=true, zhenbo=true, jiying=true, ningshi=true, xunbu=true, liuxing=true, zhanshi=true, suzhou=true
}
data.meshes=setmetatable({},{
    __index=function(meshes,id)
        local load=weapons[id]
        local mesh
        if load then mesh=load()
        elseif imprintIds[id] then mesh=require('ui.forgeMeshes.Seals')[id] end
        if mesh then rawset(meshes,id,mesh) end
        return mesh
    end,
    __pairs=function(meshes)
        for id in pairs(weapons) do local _=meshes[id] end
        for id in pairs(imprintIds) do local _=meshes[id] end
        return next,meshes,nil
    end,
})
return data
