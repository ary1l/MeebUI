-- your own plate: at the bottom of your group, over nobody's name or bar; and no luopan but your own, with a bar when one shows
dofile('pull.lua'); local bad, ok = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; if (bad < 12) then print('FAIL ' .. w); end end end
local N = {}; local function look() REC, CMDS = true, {}; step(1); REC = false; local o = {}; for _, c in ipairs(CMDS) do if (c[1] == 'T') then local w = 0; o[c[6]] = { c[2], c[3], c[5] }; end end return o; end
local c = require('modules/platecrowd'); local pl = c.place; local LAST; c.place = function (Q, n, ...) pl(Q, n, ...); LAST = {}; for k = 1, n do local q = Q[k]; LAST[k] = { i = q.i, own = q.own, spare = q.spare, fix = q.fix, x1 = q.x + q.dx - q.half, x2 = q.x + q.dx + q.half, y1 = q.y - q.lift - q.up_full * (1 - q.slim) - q.up_slim * q.slim, y2 = q.y - q.lift, dy = math.abs(q.y - (LAST.oy or 0)) }; end end;
math.randomseed(11); local over, low, pairs_n = 0, 0, 0; cfg.max = 18;
for round = 1, 120 do
    CAM.z = -8 - (round % 5) * 5; pull((round % 3) * 5 + 1); if (round % 4 == 0) then TARGET = 0; end
    for i = 1024, 1029 do E[i].x, E[i].z = (math.random() - 0.5) * (round % 2 + 0.6), (math.random() - 0.5) * (1 + round % 4); end DEB[E[1024].sid] = { { 4, 128 }, { 30, 60 } }; step(150);
    local me; for _, q in ipairs(LAST) do if (q.own) then me = q; end end
    for _, q in ipairs(LAST) do if (not q.own and not q.spare and not q.fix) then pairs_n = pairs_n + 1;
        local w, h = math.min(me.x2, q.x2) - math.max(me.x1, q.x1), math.min(me.y2, q.y2) - math.max(me.y1, q.y1); if (w > 4 and h > 4) then over = over + 1; end
        if (w > 0 and q.y2 > me.y2 + 1) then low = low + 1; end end end
end
print(('%d party plates beside yours: yours lies on %d, %d are under it'):format(pairs_n, over, low)); is(over < pairs_n * 0.01, 'over');
CAM.z = -14; local L = 'Luopan'; local function lu(t) E[1800] = { name = L, kind = 'pal', x = t and E[t].x or 0.3, z = t and E[t].z or 1, hp = 80, sid = 0x1000000 + 1800, type = 2, tall = 2.6 }; E[1027].pet = 1800; end
pull(8); lu(401); step(120); is(look()[L] == nil, 'another\'s luopan on your target\'s plate: nothing'); pull(24); lu(401); step(120); is(look()[L] == nil, 'in a big pull: nothing');
cfg.luopans = true; step(60); is(look()[L] ~= nil, 'opted in: it shows'); shot('lu'); cfg.luopans = false; TARGET = 1800; step(60); is(look()[L] ~= nil and look()['80%'] ~= nil, 'as your target: name and bar'); TARGET = 401; step(60); is(look()[L] == nil, 'and gone again');
E[1027].pet = 0; E[SELF].pet = 1800; E[1800].x = 5; step(120); is(look()[L] ~= nil and look()['80%'] ~= nil, 'yours: name and bar');
print(ok .. ' checks passed, ' .. bad .. ' failed');
