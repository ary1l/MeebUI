dofile('crowd.lua');
local function clean() for i in pairs(E) do E[i] = nil; end TARGET = 0; DEB = {}; acts.list = {}; PARTY = {}; NOW = NOW + 30; end
local function party(pos) local N = { 'Bastien', 'Colwin', 'Tamsin', 'Marigold', 'Faren', 'Jirachi' }; local t = {}; for k = 1, #pos do E[1023 + k] = { name = N[k], kind = 'pc', x = pos[k][1], z = pos[k][2], hp = 100 - k * 3, sid = 2000 + k }; t[k] = 1023 + k; end group(t); end
local function mob(i, name, x, z, hp, o) E[i] = { name = 'Apollyon ' .. name, kind = 'mob', x = x, z = z, hp = hp, sid = 0x1000000 + i, type = 2, tall = 2.3, wide = 1.6, claim = 2001 }; for k, v in pairs(o or {}) do E[i][k] = v; end end
clean(); party({ {0,0},{0.4,0.3},{-0.5,-0.2},{-0.3,0.4},{-0.1,0.8},{0.2,0.5} });
mob(301, 'Slime', 1.2, 1.6, 85); mob(302, 'Slime', 0.1, 2.4, 60); mob(303, 'Hound', -2.4, 0.6, 90); mob(304, 'Hound', -2.6, 0.9, 40, { claim = 0 }); mob(305, 'Skeleton', 1.5, 0.4, 70); mob(306, 'Hecteyes', 0.7, 2.7, 100);
DEB[E[301].sid] = { { 134 }, { 90 } }; DEB[E[302].sid] = { { 2, 13 }, { 57, 70 } }; TARGET = 301; step(130); shot('mix'); TARGET = 0; step(60); shot('notarget');
clean(); party({ {-3,-1},{-3.6,-1.2} }); for k = 1, 6 do mob(300 + k, 'Corse', (k * 0.9) % 2.3 - 0.4, (k * 1.3) % 2.0, 100 - k * 9); DEB[E[300 + k].sid] = (k % 2 == 0) and { { 2, 13 }, { 57, 70 } } or nil; end TARGET = 303; step(130); shot('same');
for k = 1, 6 do E[300 + k].x = (k - 3.5) * 1.1; end acts.list[E[305].sid] = { kind = 'ma', name = 'Stonega III', state = 'go', t0 = NOW, len = 4 }; step(60); shot('row');
