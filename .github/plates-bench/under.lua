dofile('crowd.lua'); require('modules/theme').set_ui_scale(1.25); BASE = 17; FONT = 17;
local function clean() for i in pairs(E) do E[i] = nil; end TARGET = 0; DEB = {}; PARTY = {}; NOW = NOW + 30; step(1); NOW = NOW + 30; end
cfg.look, cfg.letters, cfg.outline, cfg.name_col = 'small', 'close', 'thin', 'meeb';
for _, v in ipairs({ 'under', 'beside', 'above' }) do cfg.icons = v; clean(); SCENES.loose(); DEB[2026] = { { 15 } }; DEB[2025] = { { 15 } }; DEB[2027] = { { 15, 4 } }; DEB[2029] = { { 15 } }; step(120); shot(v .. '1');
clean(); SCENES.spot(); DEB[2026] = { { 15 } }; DEB[2028] = { { 15 } }; step(120); shot(v .. '2'); E[300].x = 5; TARGET = 0; step(200); shot(v .. '3'); cfg.look, cfg.letters, cfg.outline, cfg.name_col = 'game', 'wide', 'thick', 'game'; step(60); shot(v .. '4'); cfg.look, cfg.letters, cfg.outline, cfg.name_col = 'small', 'close', 'thin', 'meeb'; end
