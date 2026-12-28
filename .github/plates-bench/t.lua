dofile('crowd.lua'); for i in pairs(E) do E[i]=nil end NOW=NOW+30; step(1); NOW=NOW+30
cfg.name=false; SCENES.diag(); E[302] = { name = 'Apollyon Eft', kind = 'mob', x = 0.4, z = 0.2, hp = 64, sid = 0x1000000 + 302, type = 2, tall = 2.3, wide = 1.4, claim = 2024 }; TARGET=302;
local dl=imgui.GetBackgroundDrawList()
step(90); shot('t');
local pcallo=pcall; pcall=function(f,...) local r={pcallo(f,...)}; if not r[1] then print('ERR',r[2]) end return unpack(r) end
step(3)
DBG=true step(1)
