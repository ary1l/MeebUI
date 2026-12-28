-- what a frame costs: draw calls (what the game pays for most) and Lua time, 12 plates
dofile('crowd.lua');
local names = { 'spot', 'diag', 'pack' };
local function run(tag) step(60); for k in pairs(CALLS) do CALLS[k] = 0; end local t = REAL(); step(600); t = REAL() - t; local n = 0; local s = ''; for k, v in pairs(CALLS) do n = n + v; end
 print(('%-34s %5.0f draw calls a frame (%4.0f text), %.3f ms Lua'):format(tag, n / 600, (CALLS.T or 0) / 600, t / 600 * 1000)); end
local function mobs(k, o) for i in pairs(E) do E[i] = nil; end TARGET = TG or 0; DEB = {}; PARTY = {}; NOW = NOW + 30; SCENES.spot(); for j = 1, k do E[400 + j] = { name = 'Apollyon Corse', kind = 'mob', x = (j % 5 - 2) * 1.7, z = 3 + math.floor(j / 5) * 1.6, hp = 70, sid = 0x1000000 + 400 + j, type = 2, tall = 2.3, wide = 1.6, claim = 2024 }; DEB[E[400 + j].sid] = { { 2, 13 }, { 57, 70 } }; end step(120); end
mobs(6); TARGET = 402; run('party of 6 + 7 enemies, cap 12');
cfg.max = 30; mobs(14); run('party of 6 + 15 enemies, all shown');
cfg.mob_bar = 'off'; run('  the same, no enemy HP bars'); cfg.mob_bar = 'target'; run('  the same, bar on the target only'); 
