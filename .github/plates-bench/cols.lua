dofile('crowd.lua');
require('modules/theme').set_ui_scale(1.25); BASE = 17; FONT = 17;
local ffi = require('ffi');
local function p(sid, ls, bag, r, g, b) local d = ffi.new('uint8_t[96]'); d[4], d[5] = sid % 256, math.floor(sid / 256); d[0x0A] = 4; d[0x22] = ls and 2 or 0; d[0x23] = bag and 128 or 0; d[0x24], d[0x25], d[0x26] = r or 0, g or 0, b or 0; plates.packet_in({ id = 0x00D, size = 96, data = ffi.string(d, 96), data_modified_raw = d }); end
local function marks() for i = 1024, 1029 do p(1000 + i, true, i == 1026 or i == 1029, 58, 72, 70); end end
local function clean() for i in pairs(E) do E[i] = nil; end TARGET = 0; DEB = {}; OURS = {}; PARTY = {}; NOW = NOW + 30; step(1); NOW = NOW + 30; end
local function look(v) cfg.look, cfg.letters, cfg.outline, cfg.name_col = v, v == 'small' and 'close' or 'wide', v == 'small' and 'thin' or 'thick', v == 'small' and 'meeb' or 'game'; end
local function mob(i, name, x, z, o) E[i] = { name = name, kind = 'mob', x = x, z = z, hp = 64, sid = 0x1000000 + i, type = 2, tall = 2.3, wide = 1.4, claim = 2024 }; for k, v in pairs(o or {}) do E[i][k] = v; end end
local function fight()
    SCENES.spot(); DEB = {}; mob(300, 'Apollyon Lizard', 0.3, 1.2); TARGET = 300;
    mob(301, 'Apollyon Eft', -0.4, 0.9); mob(302, 'Apollyon Lizard', 0.5, 0.4); mob(303, 'Apollyon Eft', 0.1, 1.6); mob(304, 'Apollyon Lizard', 1.9, 0.6);
    DEB[E[300].sid] = { { 134 }, { 173 } }; DEB[E[302].sid] = { { 13, 2 }, { 80, -1 }, { [2] = true } }; DEB[E[304].sid] = { { 2 }, { 49 } }; marks();
end
for _, v in ipairs({ 'small', 'game' }) do
    clean(); look(v); SCENES.spot(); E[300] = nil; TARGET = 0; DEB = {}; marks(); step(120); shot('cols_' .. v);
    cfg.linkshell = true; DEB[2026] = { { 13, 5 } }; DEB[2024] = { { 4 } }; step(60); shot('colsls_' .. v); cfg.linkshell = false;
    clean(); fight(); step(120); shot('fight_' .. v);
end
clean(); look('game'); fight(); cfg.name = false; step(120); shot('own');
clean(); SCENES.spot(); E[300] = nil; TARGET = 0; step(120); shot('ownparty');
cfg.name = true; clean(); look('small'); PARTY = {}; SCENES.loose(); for k = 1, 6 do mob(300 + k, 'Apollyon ' .. ((k % 2 == 0) and 'Raptor' or 'Shadow Dragon'), (k * 0.77) % 2.6 - 0.5, 1 + (k * 1.31) % 2.4, { claim = (k > 4) and 0 or 2024 }); DEB[E[300 + k].sid] = { { 2 }, { (k == 3) and -1 or 49 }, { [2] = k == 3 } }; OURS[E[300 + k].sid] = true; end
marks(); step(1500); shot('slept'); TARGET = 301; step(60); shot('sleptt'); cfg.name = false; step(60); shot('sleptown'); 
clean(); SCENES.diag(); mob(300, 'Apollyon Lizard', 0.9, 1.5); mob(301, 'Apollyon Lizard', -1.9, -0.6); mob(302, 'Apollyon Eft', 0.4, 0.2); TARGET = 302; step(90); shot('own2'); cfg.name = true;
step(90); shot('pile2');
cfg.name = false; clean(); look('game'); party = nil; SCENES.loose(); local X = { {-2,0},{-1.1,0.3},{-0.2,-0.2},{0.9,0.5},{0.1,1.0},{1.6,-0.3} }; for k = 0, 5 do E[1024 + k].x, E[1024 + k].z = X[k + 1][1], X[k + 1][2]; end
mob(300, 'Apollyon Lizard', 0.2, 2.2); mob(301, 'Apollyon Lizard', -3.2, 0.6); mob(302, 'Apollyon Eft', 0.9, 1.3); TARGET = 302; step(90); shot('own3');
cfg.name = true; clean(); look('small'); SCENES.spot(); mob(300, 'Apollyon Demon', 0.2, 2.2); TARGET = 300; DEB[E[300].sid] = { { 134, 13, 37 }, { 173, 90, 60 } }; mob(301, 'Apollyon Ahriman', 1.6, 2); DEB[E[301].sid] = { { 2, 33 }, { 49, 70 } };
DEB[2024] = { { 40, 128, 130 }, { 300, 45, 80 } }; DEB[2027] = { { 15 } }; step(120); shot('edges'); TARGET = 0; step(60); look('game'); step(60); shot('edgesbig');
