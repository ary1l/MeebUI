-- the calm look in a crowded town, with the other players' names as the game writes them; ZONEP=289 for the field, FIGHT=1 for a pull
local pn = require('modules/platename'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17;
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons = 'small', 'close', 'thin', 'meeb', 'beside';
for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; CAM.z = -14; ZONE = tonumber(os.getenv('ZONEP') or 230);
for k, v in ipairs({ { 0, 0, 'Aldine' }, { -2.4, 1.2, 'Bertrand' }, { 2.6, 0.8, 'Coriel' }, { -4.6, 4, 'Dovane' }, { 4.2, 5, 'Esmeline' }, { 1.2, 6, 'Farrow' } }) do E[1023 + k] = { name = v[3], kind = 'pc', x = v[1], z = v[2], hp = 100 - (k == 3 and 22 or 0), sid = 100 + k, status = 0 }; end
group({ 1024, 1025, 1026, 1027, 1028, 1029 });
local S = {}; for k, v in ipairs({ { -5.5, 1, 'Hallow' }, { 5.6, 2, 'Ivorine' }, { -1.4, 7, 'Jasper' }, { -7, 7, 'Kestrel' }, { 7.4, 7, 'Lorimer' }, { 3, 9, 'Maribel' }, { -3.6, 10, 'Norwin' } }) do E[1100 + k] = { name = v[3], kind = 'pc', x = v[1], z = v[2], hp = 100, sid = 500 + k, status = 0 }; S[k] = 1100 + k; end
local rd = plates.render; local LOOK = { letters = 'wide', outline = 'thick' };
plates.render = function (R) for _, i in ipairs(S) do if (i ~= TARGET) then local e = E[i]; local x, y, d, k = PROJ(e.x, 2.15, e.z); local px = 22 * math.max(0.15, math.min(1, 12 / d)); imgui.PushFont(nil, px); pn.draw(imgui.GetBackgroundDrawList(), LOOK, x, y + 0.22 * k + px * 0.45, 0xFFFFFFFF, e.name, 1, nil, px, false); imgui.PopFont(); end end rd(R); end
if (os.getenv('FIGHT')) then E[400] = { name = 'Robber Crab', kind = 'mob', x = 1.5, z = 3, hp = 64, sid = 0x1000400, claim = 101, status = 1 }; TARGET = 400; for _, i in ipairs(S) do E[i] = nil; end S = {}; end
step(300); shot('none'); if (not os.getenv('FIGHT')) then TARGET = 1105; step(120); shot('target'); TARGET = 1026; step(120); shot('party'); end
