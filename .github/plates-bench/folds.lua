-- who shows and who folds: spread out, half stacked, stacked, with a target, in trouble; a pile of enemies, asleep and waking
dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17; CURCFG.cursor_style = 'crystal'; CURCFG.cursor_color = 'tp';
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
local function m(i, n, x, z, hp, w, t, k) E[i] = { name = n, kind = k or 'mob', x = x, z = z, hp = hp, sid = 0x1000000 + i, type = 2, tall = t, wide = w, claim = (not k) and 2024 or nil }; end
local function party(p) for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; NOW = NOW + 40; SCENES.spot(); E[300] = nil; TARGET = 0; for k, v in ipairs(p) do E[1023 + k].x, E[1023 + k].z = v[1], v[2]; end end
local SP, HALF, ST = { {0,0},{-4,1},{3.5,0},{-2,5},{5,6},{1.5,3.5} }, { {0,0},{0.3,0.2},{3.5,0},{3.7,0.4},{-3,2},{0.2,-0.2} }, { {0,0},{0.2,0.1},{-0.15,0.2},{0.1,-0.1},{0.05,0.3},{-0.1,0.05} };
party(SP); step(200); shot('spread'); party(HALF); step(200); shot('half'); party(ST); step(200); shot('stack');
party(ST); m(401, 'Apollyon Lizard', 0.3, 1.2, 53, 1.6, 1.2); TARGET = 401; step(200); shot('target');
E[1026].hp = 14; step(30); shot('trouble'); E[1026].hp = 90; TARGET = 1027; step(60); shot('ptarget');
party(ST); for k = 1, 9 do m(400 + k, ({ 'Apollyon Lizard', 'Apollyon Raptor', 'Apollyon Eft' })[k % 3 + 1], -2.5 + (k * 0.7) % 2.2, 2 + (k * 0.9) % 2.6, 100 - k * 4, 1.6, 1.2); end TARGET = 401; step(200); shot('pile');
for k = 2, 9 do DEB[E[400 + k].sid] = { { 2 }, { 56 } }; end step(150); shot('slept'); DEB[E[407].sid] = nil; DEB[E[405].sid] = nil; step(60); shot('woke');
