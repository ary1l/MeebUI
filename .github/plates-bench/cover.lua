-- random crowds: you and your target always show, shown plates don't lie on each other, everybody in view has a plate or is counted in a chip;
-- then a minute each of stacked play: how often anything folds, comes back, moves
local bad, ok = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; if (bad < 14) then print('FAIL ' .. w); end end end
dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17;
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
local c = require('modules/platecrowd'); local pl, Qs, Qn = c.place; c.place = function (Q, n, ...) pl(Q, n, ...); Qs, Qn = Q, n; end;
local function mob(j, x, z) E[400 + j] = { name = 'Apollyon Eft', kind = 'mob', x = x, z = z, hp = 100 - j, sid = 0x1000000 + 400 + j, type = 2, tall = 1 + (j % 3) * 0.6, wide = 1.4, claim = (j % 4 == 0) and 0 or 2024 }; end
local R = math.random;
local function setup(np, nm, w) for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 40; SCENES.spot(); E[300] = nil; TARGET = 0;
    for i = 1025, 1029 do E[i].x, E[i].z = (R() - 0.5) * w, (R() - 0.5) * w; end for j = 1, nm do mob(j, (R() - 0.5) * w * 1.3, 1 + R() * w); if (R() < 0.4) then DEB[E[400 + j].sid] = { { 2 }, { 30 + R(40) } }; end end end
local function plates_now() REC, CMDS = true, {}; step(1); REC = false; local t, sum = {}, 0; for _, m in ipairs(CMDS) do if (m[1] == 'T' and m[6]:match('^%+%d+$')) then t[m[2] + m[3] * 1e4] = tonumber(m[6]:sub(2)); end end for _, v in pairs(t) do sum = sum + v; end return sum; end
math.randomseed(3); local worst = 0;
for round = 1, 150 do
    setup(6, R(14), R() * 6 + 0.2); local pick = R(3); if (pick == 1) then TARGET = 401; elseif (pick == 2) then TARGET = 1024 + R(5); end CAM.z = -10 - R(8); step(420);
    -- each chip number is drawn with an outline: every spot counts once
    REC, CMDS = true, {}; step(1); REC = false; local sum, seen = 0, {}; for q, m in ipairs(CMDS) do if (m[1] == 'T' and m[6]:match('^%+%d+$') and m[4] == 0xFFFFFFFF) then sum = sum + tonumber(m[6]:sub(2)); end end
    local last, same = nil, 0; for _ = 1, 900 do local v = ''; for k = 1, Qn do local r = Qs[k].r; v = v .. Qs[k].i .. (r.fold and 'f' or '') .. ('%.0f %.1f '):format(r.goal or 0, r.veil or 0); end same = (v == last) and same + 1 or 0; last = v; if (same > 160) then break; end step(1); end is(same > 160, 'comes to rest ' .. round); REC, CMDS = true, {}; step(1); REC = false; sum = 0; for q, m in ipairs(CMDS) do if (m[1] == 'T' and m[6]:match('^%+%d+$') and m[4] == 0xFFFFFFFF) then sum = sum + tonumber(m[6]:sub(2)); end end
    local shown, fix, own = 0, TARGET == 0, false; local L = {};
    for k = 1, Qn do local q = Qs[k]; if ((q.r.veil or 0) < 0.5) then shown = shown + 1; L[#L + 1] = q; if (q.i == TARGET) then fix = true; end if (q.i == 1024) then own = true; end end end
    is(fix and own, 'you and your target ' .. round);
    local view = 0; for i, e in pairs(E) do local x, y, d = PROJ(e.x, (e.tall or 1.9) + 0.25, e.z); if (x and x > 0 and x < W and y > 0 and y < H) then view = view + 1; end end
    is(shown + sum == view, ('round %d: %d plates and %d in chips, %d in view'):format(round, shown, sum, view));
    for a = 1, #L do for b = a + 1, #L do local p, q = L[a], L[b]; local pw, qw = p.hr, q.hr; local w = math.min(p.x + pw, q.x + qw) - math.max(p.x - p.half, q.x - q.half); local h = math.min(p.at, q.at) - math.max(p.at - p.up, q.at - q.up);
        if (w > 9 and h > 7) then worst = worst + 1; is(false, ('round %d: %d on %d, %.0f x %.0f'):format(round, p.i, q.i, w, h)); end end end
end
print(ok .. ' checks passed, ' .. bad .. ' failed; pairs on each other ' .. worst);
CAM.z = -14;
for _, s in ipairs({ { 'party stacked', 0, 0.6, 0.25 }, { 'party half stacked', 0, 4, 0.5 }, { 'party stacked, 8 enemies on them', 8, 1, 0.4 }, { 'party spread, 8 enemies', 8, 6, 0.8 } }) do
    math.randomseed(9); setup(6, s[2], s[3]); if (s[2] > 0) then TARGET = 401; end DEB = {}; step(200); local fold, unfold, mv, frames, was, V = 0, 0, 0, 0, {}, {}; local pf = 0;
    for f = 1, 3600 do
        for i, e in pairs(E) do if (i ~= 1024) then local v = V[i]; if (v == nil or R() < 0.008) then v = { (R() - 0.5) * s[3] * (i < 1000 and 1.3 or 1), (R() - 0.5) * s[3] + (i < 1000 and 1.5 or 0) }; V[i] = v; end e.x, e.z = e.x + (v[1] - e.x) * 0.02, e.z + (v[2] - e.z) * 0.02; end end
        CAM.yaw = math.sin(f / 300) * 0.3; if (f % 900 == 0 and s[2] > 0) then TARGET = 400 + R(s[2]); end
        step(1); local now = {}; for k = 1, Qn do local q = Qs[k]; now[q.i] = { q.r.fold == true, q.lift }; end
        for i, w in pairs(was) do local a = now[i]; local f0, f1 = w[1], (a == nil) or a[1]; if (f1 and not f0) then fold = fold + 1; if (i > 1000) then pf = pf + 1; end elseif (f0 and not f1) then unfold = unfold + 1; end if (a and not f0 and not f1) then frames = frames + 1; if (math.abs(a[2] - w[2]) > 0.6) then mv = mv + 1; end end end
        for i in pairs(E) do was[i] = now[i] or { true, 0 }; end
    end
    print(('%-34s in a minute: %d folds (%d of the party), %d back, plates in motion %.2f %% of the time'):format(s[1], fold, pf, unfold, 100 * mv / math.max(1, frames)));
end CAM.yaw = 0;
