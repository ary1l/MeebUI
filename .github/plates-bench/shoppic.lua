local pn = require('modules/platename'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17;
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons = 'small', 'close', 'thin', 'meeb', 'beside';
for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; CAM.z = -14; ZONE = 230;
for k, v in ipairs({ { 0, 0, 'Aldine' }, { -2.4, 1.2, 'Bertrand' }, { 2.6, 0.8, 'Coriel' }, { -4.6, 4, 'Dovane' }, { 4.2, 5, 'Esmeline' }, { 1.2, 6, 'Farrow' } }) do E[1023 + k] = { name = v[3], kind = 'pc', x = v[1], z = v[2], hp = 100, sid = 100 + k, status = 0 }; end
group({ 1024, 1025, 1026, 1027, 1028, 1029 });
local S = {}; local W1 = { 'Hallow', 'Ivorine', 'Jasper', 'Kestrel', 'Lorimer', 'Maribel', 'Norwin', 'Orsolya', 'Perrin', 'Quillan', 'Rosalind', 'Stellan', 'Tamsin', 'Ulric', 'Vesper', 'Wilmot', 'Xanthe', 'Yorick', 'Zephyra', 'Ambrose', 'Briony', 'Cassius' };
math.randomseed(5); for k, n in ipairs(W1) do E[1100 + k] = { name = n, kind = 'pc', x = math.random() * 18 - 9, z = 1 + math.random() * 15, hp = 100, sid = 500 + k, status = 0 }; S[k] = 1100 + k; if (k % 2 == 1) then BAZ[1100 + k] = true; end end
BAZ[1026], BAZ[1027] = true, true;
local rd = plates.render; local LOOK = { letters = 'wide', outline = 'thick' };
plates.render = function (R) for _, i in ipairs(S) do if (i ~= TARGET and E[i]) then local e = E[i]; local x, y, d, k = PROJ(e.x, 2.15, e.z); local px = 22 * math.max(0.15, math.min(1, 12 / d)); imgui.PushFont(nil, px); pn.draw(imgui.GetBackgroundDrawList(), LOOK, x, y + 0.22 * k + px * 0.45, 0xFFFFFFFF, e.name, 1, nil, px, false); imgui.PopFont(); end end rd(R); end
step(300); shot('town'); TARGET = 1026; step(120); shot('party'); TARGET = 1105; step(120); shot('stranger');
for _, i in ipairs(S) do E[i] = nil; end ZONE = 289; BAZ[1025] = true;
E[400] = { name = 'Robber Crab', kind = 'mob', x = 1.5, z = 3, hp = 64, sid = 0x1000400, claim = 101, status = 1 }; TARGET = 400; E[1024].status = 1; step(300); shot('fight');
