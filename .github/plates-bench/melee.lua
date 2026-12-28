-- one, three and five party members round one target, one of them hidden behind it, small and big, the camera behind you
PIC = true; dofile('aside.lua'); PIC = OUTPIC; local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local NM = { 'Aldine', 'Bertrand', 'Coriel', 'Dovane', 'Esmeline', 'Farrow' };
ME2, ALL = nil, nil; local c = require('modules/platecrowd'); local pl = c.place; c.place = function (Q, n, ...) pl(Q, n, ...); ALL = {}; for k = 1, n do local q = Q[k]; ALL[k] = { i = q.i, r = q.r, own = q.own, spare = q.spare, x1 = q.x - (q.hl or 0) + 3, x2 = q.x + (q.hr or 0) - 3, y1 = q.y - q.lift - q.up, y2 = q.y - q.lift + q.down, fix = q.fix }; if (q.own) then ME2 = ALL[k]; end end end
local function box(i) local e = E[i]; local x, y, _, k = PROJ(e.x, 0, e.z); local _, t = PROJ(e.x, e.tall or 1.9, e.z); local h = (e.wide or 1) * k * 0.36; return x - h, t, x + h, y; end
local function hit(p, a, b, c1, d) return math.min(p.x2, c1) - math.max(p.x1, a) > 4 and math.min(p.y2, d) - math.max(p.y1, b) > 4; end
WHERE = { { -1.7, 1.2 }, { 0.15, 4.6 }, { 1.9, 1.7 }, { -1.5, 3.9 }, { 2.1, 4.3 } };   -- (the second: hidden behind it)
function melee(S, n, z, y, first) for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; ZONE = 289; MW, GW = {}, {}; CAM.z, CAM.y, CAM.yaw, CAM.pitch = -(z or 9), y or 3.2, 0, 0.14; NOW = NOW + 60; local g = { 1024 };
    E[1024] = { name = NM[1], kind = 'pc', x = 0, z = 0, hp = 82, sid = 101, status = 1, tall = 1.1 };
    for k = 1, n do local v = WHERE[(k + (first or 1) - 2) % 5 + 1]; E[1024 + k] = { name = NM[k + 1], kind = 'pc', x = v[1], z = v[2], hp = 90, sid = 101 + k, status = 1, tall = 1.8 }; g[k + 1] = 1024 + k; end group(g);
    E[401] = { name = 'Gatekeeper', kind = 'mob', x = 0.1, z = 2.6, hp = 73, sid = 0x1000191, type = 2, tall = S[1], wide = S[2], claim = 101, status = 1 }; TARGET = 401; step(400); end
local function shown(p) return (p.r.veil or 0) < 0.5 and (p.r.dim or 0) < 0.5; end
-- of n frames: a party plate on the target, on yours, how often one came or went or changed place
local function run(n, f) local on, own, moves, was = 0, 0, 0, {}; for k = 1, n do if (f) then f(k); end step(1); local a, b, c1, d = 0, 0, 0, 0; if (E[401]) then a, b, c1, d = box(401); end for _, p in ipairs(ALL) do if (not p.own and not p.spare and not p.fix) then
        if (shown(p)) then if (hit(p, a, b, c1, d)) then on = on + 1; end if (hit(p, ME2.x1, ME2.y1, ME2.x2, ME2.y2)) then own = own + 1; end end
        local s = p.r.fold and 'in' or tostring(p.r.mode_now or 0); if (was[p.i] and was[p.i] ~= s) then moves = moves + 1; end was[p.i] = s; end end end return on, own, moves; end
local function find(i) for _, p in ipairs(ALL) do if (p.i == i) then return p; end end end
if (not PIC) then
for _, S in ipairs({ { 3.4, 2.6 }, { 1.4, 1.2 }, { 6, 5 } }) do for _, n in ipairs({ 1, 3, 5 }) do for first = 1, 2 do for _, v in ipairs({ { 9, 3.2 }, { 6, 2 }, { 14, 5 } }) do local w = ('target %.1f high, %d members from %d, camera %d back'):format(S[1], n, first, v[1]);
    melee(S, n, v[1], v[2], first); local on, own, mv = run(400); is(on == 0, w .. ': on it in ' .. on); is(own == 0, w .. ': on yours in ' .. own); is(mv == 0, w .. ': still, ' .. mv .. ' changes');
    on, own, mv = run(1800, function (k) CAM.yaw = math.sin(k / 120) * 0.2; for j = 1, n do E[1024 + j].x = E[1024 + j].x + math.sin(k / 70 + j) * 0.006; end E[401].x = 0.1 + math.sin(k / 200) * 0.4; end); ONSUM, MVSUM, FR = (ONSUM or 0) + on, (MVSUM or 0) + mv, (FR or 0) + 1800 * n; is(own <= 30, w .. ': moving, on yours in ' .. own); is(mv <= n * 5, w .. ': moving, ' .. mv .. ' changes in 30 s'); CAM.yaw = 0;
end end end end
print(('moving about: a party plate on the target %.2f %% of the time, %.1f changes a minute for each member'):format(ONSUM / FR * 100, MVSUM / FR * 3600));
-- hidden behind it, the only member: beside it, on one side for good
melee({ 3.4, 2.6 }, 1, 9, 3.2, 2); local p = find(1025); is(p.r.mode_now == 2 and shown(p), 'hidden, alone: beside'); local side = p.r.side; local flips = 0; run(1800, function (k) E[1025].x = math.sin(k / 50) * 0.5; if (find(1025) and find(1025).r.side ~= side) then flips = flips + 1; end end); is(flips == 0, 'its side: ' .. flips);
-- somebody in the +N in trouble comes out at once, off the target; hurt or silenced shows on the +N
melee({ 3.4, 2.6 }, 3); local inn = {}; for k = 1025, 1027 do local e = find(k); if (e == nil or e.r.fold) then inn[#inn + 1] = k; end end is(#inn >= 2, 'in the +N: ' .. #inn);
local function texts() REC, CMDS = true, {}; step(1); REC = false; local t, im = {}, {}; for _, m in ipairs(CMDS) do if (m[1] == 'T') then t[m[6]] = true; elseif (m[1] == 'I') then im[m[6]] = true; end end return t, im; end
E[inn[1]].hp = 48; step(30); local t = texts(); is(t['48%'], 'hurt: its HP on the +N'); DEB[E[inn[2]].sid] = { { 6 }, { 60 } }; step(40); local _, im = texts(); is(im[6], 'silenced: on the +N'); if (OUTPIC) then shot('chip'); end
E[inn[1]].hp = 14; step(30); p = find(inn[1]); is(p and shown(p) and not p.r.fold, 'in trouble: out at once'); local on = run(200); is(on == 0, 'and off the target, ' .. on); E[inn[1]].hp = 100; step(400); p = find(inn[1]); is(p == nil or p.r.fold, 'well again: back in');
-- walks off to where nothing is behind it: back over its head, once
SAY = function (w) local rc = debug.getupvalue; io.write(w, ' '); for k = 1025, 1027 do local r = RECS and RECS()[k]; if (r) then io.write(('%d fold=%s mode=%s want=%s good=%s fx=%s,%s trouble=%s| '):format(k, tostring(r.fold), tostring(r.mode), tostring(r.md_want), tostring(r.good), tostring(r.fx), tostring(r.fy), tostring(r.trouble))); end end print(); end; if (DBG) then SAY('before'); end
for _, k in ipairs(inn) do E[k].x, E[k].z = (k - 1026) * 3.6 + 9, 6; end if (DBG) then for k = 1, 10 do step(60); SAY(k .. ''); end end local _, _, mv = run(600); p = find(inn[1]); is(p and shown(p) and (p.r.mode_now or 0) == 0, 'walked off: over the head ' .. tostring(p and p.r.fold) .. ' ' .. tostring(p and p.r.mode_now)  .. ' ' .. tostring(p and p.r.veil)); is(mv <= 3, 'once: ' .. mv); if (DBG) then SAY('after'); end
E[401] = nil; for k = 1024, 1027 do E[k].status, E[k].hp = 0, 100; end TARGET = 0; run(1000); for k = 1025, 1027 do p = find(k); is(p and (p.r.mode_now or 0) == 0, 'after the fight'); end
print(ok .. ' checks passed, ' .. bad .. ' failed');
end
