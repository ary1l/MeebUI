-- your plate and the models: camera behind you, big and small enemies in front, party round them, a pile; how often it changes place
local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17; cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons = 'small', 'close', 'thin', 'meeb', 'beside'; cfg.show, cfg.mob_bar = 'engaged', 'engaged';
local c = require('modules/platecrowd'); local pl = c.place; local ME, ALL; c.place = function (Q, n, ...) pl(Q, n, ...); ALL = {}; for k = 1, n do local q = Q[k]; local e = { i = q.i, r = q.r, x1 = q.x - q.half, x2 = q.x + q.half + q.iw, y1 = q.y - q.lift - q.up, y2 = q.y - q.lift + q.down }; ALL[k] = e; if (q.i == SELF) then ME = e; end end end
local function box(i) local e = E[i]; local x, y, _, k = PROJ(e.x, 0, e.z); local _, t = PROJ(e.x, e.tall or 1.9, e.z); local h = (e.wide or 1) * k * 0.42; return x - h, t, x + h, y; end
local function over(p, i) local a, b, c1, d = box(i); local w, h = math.min(p.x2, c1) - math.max(p.x1, a), math.min(p.y2, d) - math.max(p.y1, b); return (w > 0 and h > 0) and w * h / ((p.x2 - p.x1) * (p.y2 - p.y1)) or 0; end
local NM = { 'Aldine', 'Bertrand', 'Coriel', 'Dovane', 'Esmeline', 'Farrow' };
function scene(big, party, mobs, z, y) for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; ZONE = 289; MW, GW = {}, {}; CAM.z, CAM.y, CAM.yaw, CAM.pitch = -(z or 9), y or 3.2, 0, 0.14; NOW = NOW + 60;
    local g = {}; for k = 1, party do E[1023 + k] = { name = NM[k], kind = 'pc', x = (k == 1) and 0 or ({ -2.2, 2.4, -1.4, 1.8, 3.4 })[k - 1], z = (k == 1) and 0 or ({ 1.4, 1.8, 4.6, 5, 3 })[k - 1], hp = 82, sid = 100 + k, status = 1, tall = (k == 1) and 1.1 or 1.8 }; g[k] = 1023 + k; end group(g);
    local S = big and { 3.2, 3 } or { 1.1, 1.1 };
    for j = 1, mobs do E[400 + j] = { name = big and 'Snowfield Raaz' or 'Snow Rabbit', kind = 'mob', x = (j == 1) and 0.1 or ((j * 7) % 9 - 4) * 0.9, z = 2 + ((j - 1) * 5 % 7) * 0.7, hp = 73, sid = 0x1000000 + 400 + j, type = 2, tall = S[1], wide = S[2], claim = 101, status = 1 }; end
    TARGET = 401; step(200); end
-- frames of the last n in which your plate lay on an enemy; how often it changed between over and under you
local function run(n, f) local on, hops, jump, last = 0, 0, 0, nil; for k = 1, n do if (f) then f(k); end step(1); local worst = 0; for i = 401, 460 do if (E[i] and not E[i].gone) then worst = math.max(worst, over(ME, i)); end end if (worst > 0.03) then on = on + 1; end
        local _, y = PROJ(E[SELF].x, 0, E[SELF].z); local low = ME.y1 > y - 12; if (last ~= nil and low ~= last) then hops = hops + 1; end last = low; end return on, hops, last; end
if (not PIC) then
for _, big in ipairs({ true, false }) do for _, party in ipairs({ 1, 6 }) do for _, mobs in ipairs({ 1, 4, 12 }) do for _, v in ipairs({ { 9, 3.2 }, { 6, 2 }, { 14, 5 } }) do local w = ('%s x%d, party %d, camera %d back %.1f up'):format(big and 'big' or 'small', mobs, party, v[1], v[2]);
    scene(big, party, mobs, v[1], v[2]); local on, hops, low = run(300); if (big) then is(on == 0, w .. ': on a model in ' .. on .. ' of 300 frames'); end is(hops == 0, w .. ': still, ' .. hops .. ' changes');
    -- the fight moves, the camera sways
    local h2 = 0; on, h2 = run(1200, function (k) CAM.yaw = math.sin(k / 90) * 0.25; for j = 1, mobs do E[400 + j].x = E[400 + j].x + math.sin(k / 40 + j) * 0.012; end end); is(h2 <= 1, w .. ': moving, ' .. h2 .. ' changes in 20 s'); CAM.yaw = 0;
    -- the fight ends: back over you, once
    for j = 1, mobs do E[400 + j] = nil; end for k = 1, party do E[1023 + k].status, E[1023 + k].hp = 0, 100; end TARGET = 0; local _, h3, l3 = run(1000); is(h3 <= 1 and not l3, w .. ': over you after the fight, ' .. h3 .. ' changes');
end end end end
-- no room under your feet: it stays over you, its box see-through; a window that comes and goes does not make it jump about
scene(true, 1, 1); local x, y = PROJ(0, 0, 0); MW = { { 0, y / H - 0.01, 1, 0.4 } }; scene2 = nil; local on, hops, low = run(300); is(not low, 'a window at your feet: over you'); is((ME.r.ghost or 0) > 0.9, 'and see-through'); MW = {}; on, hops, low = run(400); is(low and hops == 1, 'window gone: under you, ' .. hops);
on, hops = run(1200, function (k) MW = (k % 60 < 20) and { { 0, y / H - 0.01, 1, 0.4 } } or {}; end); is(hops <= 1, 'a window that blinks: ' .. hops .. ' changes'); MW = {};
-- the target far off, alone in front, nothing behind your head: never moves
scene(false, 1, 1); E[401].z, E[401].x = 18, 6; NOW = NOW + 60; TARGET = 0; E[1024].status = 0; E[401].claim = 0; step(900); on, hops, low = run(600); is(hops == 0 and not low, 'nobody behind your head: over you');
print(ok .. ' checks passed, ' .. bad .. ' failed');
end
