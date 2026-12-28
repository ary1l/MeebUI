-- three looks for icons that belong to their plate: now, a (one dark ground), b (on the bar's own ground). The dev's settings
local S1, S2 = { [13] = 1, [5] = 1 }, 1;
dofile('pull.lua'); local th = require('modules/theme'); th.set_ui_scale(1.25); BASE, FONT = 17, 17;
cfg.show, cfg.mob_bar = 'all', 'engaged'; cfg.width = 96;

local function clean() for i in pairs(E) do E[i] = nil; end DEB = {}; OURS = {}; NOW = NOW + 30; end
local function party(z) for i = 1024, 1029 do E[i].z = E[i].z + z; end end
-- one alone, someone else's
clean(); pull(1); E[401] = nil; TARGET = 0; E[410] = { name = 'Apollyon Demon', kind = 'mob', x = -7, z = 9, hp = 88, sid = 0x1000000 + 410, type = 2, tall = 2.3, wide = 1.4, claim = 77 }; DEB[E[410].sid] = { { 13, 5 }, { 88, 70 } }; step(150); shot('lone');
-- a fight: target with three, one asleep, one with nothing
clean(); pull(3); party(-1.2); E[401].hp, E[401].x, E[401].z = 64, 0.3, 2; E[402].x, E[402].z, E[403].x, E[403].z = 3.4, 3, -3.2, 3.2; DEB[E[401].sid] = { { 13, 5, 33 }, { 88, 70, 120 } }; DEB[E[402].sid] = { { 2 }, { 47 } }; DEB[E[1027].sid] = { { 4 }, { 20 } }; DEB[E[1024].sid] = { { 128, 13 }, { 40, 70 } }; step(200); shot('fight');
-- the pull
for _, l in ipairs({ { 18, 'pull' } }) do cfg.max = 18; pull(l[1]); for j = 2, l[1] do DEB[0x1000000 + 400 + j] = { { 2 }, { 56 } }; end DEB[E[401].sid] = { { 13, 5 }, { 88, 70 } }; DEB[E[1024].sid] = { { 128 }, { 40 } }; step(240); shot(l[2]); end
-- the dev's shot of 12-27: five of the party with the same short debuff, two mobs in front of them, some further off
clean(); cfg.max = 18; pull(4); E[402].x, E[402].z, E[403].x, E[403].z, E[404].x, E[404].z = 1.2, 3.1, 0.3, 3.0, 6, 13;
DEB[E[404].sid] = { { 33 }, { 120 } };
for i = 1025, 1029 do if E[i] then DEB[E[i].sid] = { { 10 }, { 4 } }; end end DEB[E[1024].sid] = { { 10 }, { 4 } }; step(200); shot('stun');
-- the same with the party a little apart, as in the shot whose icons were hard to give to somebody
clean(); pull(4); for i, p in pairs({ [1025] = { -0.9, 0.6 }, [1026] = { -0.7, 0.9 }, [1027] = { 0.9, 0.5 }, [1028] = { 0.45, 0.25 }, [1029] = { -0.6, 0.1 } }) do E[i].x, E[i].z = p[1], p[2]; end
for i = 1024, 1029 do DEB[E[i].sid] = { { 10 }, { 4 } }; end step(200); shot('apart');
-- and that in a big pull
pull(18); for j = 2, 18 do DEB[0x1000000 + 400 + j] = { { 2 }, { 56 } }; end for i = 1024, 1029 do DEB[E[i].sid] = { { 10 }, { 4 } }; end DEB[E[401].sid] = { { 13, 5 }, { 88, 70 } }; step(240); shot('both');
