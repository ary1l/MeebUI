dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17; CURCFG.cursor_style = os.getenv('CS') or 'crystal'; CURCFG.cursor_color = 'tp';
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
local function m(i, n, x, z, hp, w, t, k) E[i] = { name = n, kind = k or 'mob', x = x, z = z, hp = hp, sid = 0x1000000 + i, type = 2, tall = t, wide = w, claim = (not k) and 2024 or nil }; end
-- the dev's shot, 12-27 23:58
local function shot1() for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 40; SCENES.spot(); E[300] = nil; m(401, 'Apollyon Lizard', -2.6, 0.8, 53, 1.6, 1.2); m(402, 'Apollyon Lizard', -2.7, 3.4, 100, 1.6, 1.2); m(403, 'Apollyon Lizard', -0.4, 5, 100, 1.6, 1.2); m(404, 'Apollyon Raptor', 1, 4.4, 100, 2, 1.8); m(405, 'Apollyon Lizard', 0.2, 2.2, 11, 1.6, 1.2); m(406, 'Apollyon Eft', 1.6, 2.3, 30, 1.6, 1.2); m(407, 'Apollyon Eft', 4, 1, 80, 1.6, 1.2);
  for _, i in ipairs({ 402, 403, 404 }) do DEB[E[i].sid] = { { 2 }, { 56 } }; end TARGET = 401; end
shot1(); step(200); shot('f');
DEB[1000+1026] = { { 13, 4, 40 }, { 30, 60, 90 } }; DEB[1000+1024] = { { 33, 40, 13 }, { 30, 60, 90 } }; DEB[1000+1029] = { { 33, 40, 13 }, { 30, 60, 90 } }; TARGET = 1026; step(100); shot('p'); TARGET = 401; SUB = 404; step(100); shot('st'); SUB = nil;
-- a town
for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 40; cfg.players, cfg.npcs = 'all', 'all'; SCENES.loose(); for k = 1, 9 do m(500 + k, ({ 'Aredulf', 'Naiko-Paneiko', 'Goblin Moogle', 'Door: Auction' })[k % 4 + 1], (k * 2.3) % 12 - 6, 2 + (k * 1.7) % 6, 100, 1, 1.8, 'npc'); end
for k = 1, 8 do E[1100 + k] = { name = ({ 'Mimble', 'Oakster', 'Trillby', 'Quenten' })[k % 4 + 1], kind = 'pc', x = (k * 3.1) % 11 - 5, z = 1 + (k * 2.3) % 7, hp = 100, sid = 5000 + k }; end
TARGET = 502; step(200); shot('town'); TARGET = 1103; step(100); shot('town2'); TARGET = 0; step(100); shot('town3');
