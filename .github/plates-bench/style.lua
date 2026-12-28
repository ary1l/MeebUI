-- the dev's shot of 12-27 23:44 ("3 diff mob style"): a big one, two small ones, one far off with icons, one is the target
dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17;
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 40; SCENES.spot(); E[300] = nil; local function m(i, n, x, z, hp, w, t, c) E[i] = { name = n, kind = 'mob', x = x, z = z, hp = hp, sid = 0x1000000 + i, type = 2, tall = t, wide = w, claim = c or 2024 }; end
m(401, 'Apollyon Eft', 1.6, 0.6, 75, 1.2, 1); m(402, 'Apollyon Eft', -1.6, 1.2, 26, 1.2, 1); m(403, 'Apollyon Raptor', 0.2, 3.4, 84, 3, 2.6); m(404, 'Apollyon Shadow Dragon', -9, 14, 75, 6, 5, 77); m(405, 'Apollyon Lizard', 4.5, 2.5, 100, 1.6, 1.2, 0);
DEB[E[402].sid] = { { 164 }, { 120 } }; DEB[E[404].sid] = { { 15, 164 }, { 8, 120 } }; TARGET = 401; step(200); shot('st');
