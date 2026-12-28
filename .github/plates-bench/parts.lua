-- every shown plate has all its parts in its box (name, bar, %, distance), one size a kind; no chip and no cast on a shown plate; never a "+1"; one chip a
-- fight; casts always left. Read from what is drawn, every frame looked at. Scenes: a pull, stacked, half stacked, with casts, camera and people moving
local RN = tonumber(os.getenv("RN") or 25); local bad, ok, seen = 0, 0, {}; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; local k = w:match(': (%a+ %a+)') or w; seen[k] = (seen[k] or 0) + 1; if (seen[k] < 4) then print('FAIL ' .. w); end end end
dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); th.set_panel('tinted', 0.5); BASE, FONT = 17, 17; CURCFG.cursor_style = 'crystal'; CURCFG.cursor_color = 'tp';
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
local c = require('modules/platecrowd'); local pl, Qs, Qn = c.place; c.place = function (Q, n, ...) pl(Q, n, ...); Qs, Qn = Q, n; end; local R = math.random;
local SC, MK = {}, require('modules/mobmarks'); MK.sc = function (sid) local w = SC[sid]; if (w == nil) then return nil; end local l = 10 - (NOW - w[2]); if (l <= 0) then SC[sid] = nil; return nil; end return w[1], 2, l; end; local PR = { 'Fusion', 'Light', 'Darkness', 'Distortion', 'Scission' };
local NM = { 'Apollyon Raptor', 'Apollyon Bugard', 'Apollyon Peiste' };
local function setup(w, nm) for i in pairs(E) do E[i] = nil; end DEB = {}; SC = {}; acts.list = {}; NOW = NOW + 40; SCENES.spot(); E[300] = nil; TARGET = 0;
    for i = 1025, 1029 do E[i].x, E[i].z = (R() - 0.5) * w, (R() - 0.5) * w; end
    for j = 1, nm do E[400 + j] = { name = NM[j % 3 + 1], kind = 'mob', x = (R() - 0.5) * (w + 4), z = (R() - 0.3) * (w + 3), hp = R(100), sid = 0x1000000 + 400 + j, type = 2, tall = 1 + (j % 3) * 0.6, wide = 1.4, claim = 2024 }; if (R() < 0.4) then DEB[E[400 + j].sid] = { { 2, 13 }, { 30 + R(30), 60 } }; end end
    TARGET = (nm > 0) and 401 or 0; end
local function inside(m, x, y) return x >= m[2] and x <= m[4] and y >= m[3] and y <= m[5]; end
local st = { frames = 0, plates = 0, chips = 0, hop = 0, cast = 0, short = 0, on = 0 }; local was = {};
local function look(tag, still)
    REC, CMDS = true, {}; step(1); REC = false; st.frames = st.frames + 1; local T, box, casts = {}, {}, {};
    for _, m in ipairs(CMDS) do if (m[1] == 'T') then T[#T + 1] = m; elseif (m[1] == 'RF' and m[7] == 5) then box[#box + 1] = m; elseif (m[1] == 'RF' and m[7] == 4 and m[5] - m[3] > 15 and m[5] - m[3] < 26 and not (m[4] - m[2] > 60 and m[5] - m[3] < 17)) then casts[#casts + 1] = m; end end
    local shown, size = {}, {};
    for k = 1, Qn do local q = Qs[k]; if ((q.r.veil or 0) < 0.5 and not q.r.fold and not q.out and q.g1) then shown[#shown + 1] = q; end end
    for _, q in ipairs(shown) do st.plates = st.plates + 1;
        local r, name, pct, dist, bar = q.r, false, false, false, false;
        for _, m in ipairs(T) do if (m[2] > q.g1 - 2 and m[2] < q.g3 and m[3] > q.g2 - 4 and m[3] < q.g4) then name = name or m[6] == r.name; pct = pct or m[6] == r.hpp .. '%'; dist = dist or m[6]:match('^%d+%.%d$') ~= nil; end end
        for _, m in ipairs(CMDS) do if ((m[1] == 'RF') and m[2] >= q.g1 and m[4] <= q.g3 + 1 and m[3] >= q.g2 and m[5] <= q.g4 + 1 and m[4] - m[2] >= q.w - 1 and m[5] - m[3] < 20 and m[7] ~= 5) then bar = true; break; end end
        if (still or st.frames > 20) then is(name and pct and bar and (dist or q.own), ('%s: part missing at %s %s %s %s %s'):format(tag, r.name, tostring(name), tostring(pct), tostring(dist), tostring(bar))); end
        local kind = q.own and 'own' or (q.fix and 'target' or (r.kind == 'mob' and 'mob' or 'party')); local s = ('%d %.2f'):format(q.w, r.nm); size[kind] = size[kind] or s; is(size[kind] == s, tag .. ': one size for ' .. kind .. ' ' .. s .. ' / ' .. size[kind]);
    end
    for sid in pairs(SC) do local w = SC[sid]; if (NOW - w[2] > 0.3 and MK.sc(sid)) then local i = sid % 0x1000000; local on = false; for k = 1, Qn do if (Qs[k].i == i) then on = Qs[k]; end end
        if (on) then st.chain = (st.chain or 0) + 1; is(not on.r.fold, tag .. ': chain folded ' .. (on.r.veil or 0)); end
        for _, q in ipairs(shown) do if (q.i == i) then local s = ('%.1fs'):format(math.floor(select(3, MK.sc(sid)) * 10) / 10); local m = nil; for _, x in ipairs(T) do if (x[6]:match('^%d+%.%ds$') and math.abs(x[2] - q.g3) < 190 and math.abs(x[3] - q.g4) < 30) then m = x; end end is(m ~= nil, tag .. ': chain time');
            if (q.fix) then is(q.r3 >= q.g1 + 150 and (m == nil or m[3] >= q.g4 - 1), tag .. ': strip place'); elseif (q.t3) then is(q.t1 >= q.g3, tag .. ': tags place'); for _, o in ipairs(shown) do if (o ~= q and q.t1 < o.g3 - 1 and q.t3 > o.g1 + 1 and q.t2 < o.g4 - 1 and q.t4 > o.g2 + 1) then st.ton = (st.ton or 0) + 1; break; end end end end end end end
    for a = 1, #shown do local t = shown[a]; if (t.fix and still) then for _, o in ipairs(shown) do if (o ~= t) then is(not (t.g1 < o.g3 - 4 and t.r3 > o.g1 + 4 and t.g4 < o.g4 - 6 and t.r4 > o.g2 + 6), tag .. ': strip room ' .. o.r.name); end end end end
    local mobs, now = 0, {};
    for _, m in ipairs(T) do local n = m[6]:match('^%+(%d+)$'); if (n and m[4] == 0xFFFFFFFF) then
        is(tonumber(n) > 1, tag .. ': a one'); local b; for _, x in ipairs(box) do if (inside(x, m[2] + 1, m[3] + 6)) then b = x; end end is(b ~= nil, tag .. ': chip box');
        if (b) then st.chips = st.chips + 1; local own = nil; for _, q in ipairs(shown) do is(not (b[2] < q.g3 and b[4] > q.g1 and b[3] < q.g4 and b[5] > q.g2), tag .. ': chip on ' .. q.r.name); end
            local mob = b[6] % 0x1000000 == 20 * 65536 + 9 * 256 + 9; if (mob) then mobs = mobs + 1; end now[mob and 1 or 2] = b; end end end
    is(mobs <= 1, tag .. ': chips for one fight ' .. mobs);
    for k = 1, 2 do local a, b = was[k], now[k]; if (a and b and (math.abs(a[4] - b[4]) > 30 or math.abs(a[5] - b[5]) > 20)) then st.hop = st.hop + 1; end was[k] = b; end
    for k = 1, Qn do local q = Qs[k]; if (q.c3 and (q.r.veil or 0) < 0.5) then st.cast = st.cast + 1; is(math.abs(q.c1 - q.g1) < 1 and math.abs(q.c2 - q.g4) < 4 and q.c3 <= q.g3 + 1 and q.c3 - q.c1 >= q.w, tag .. ': cast place');
        local txt = false; for _, m in ipairs(T) do if (m[2] > q.c1 and m[2] < q.c3 and math.abs(m[3] - q.c2) < 4 and m[6] == acts.label(q.ce)) then txt = true; end end is(txt or q.cta < 0.1, tag .. ': cast words');
        for _, o in ipairs(shown) do if (o ~= q and q.c1 < o.g3 - 1 and q.c3 > o.g1 + 1 and q.c2 < o.g4 - 1 and q.c4 > o.g2 + 1) then st.on = st.on + 1; if (o.own and q.c4 > o.g2 + 4) then st.you = (st.you or 0) + 1; is(not still, tag .. ': cast on you'); end break; end end end end
    for k = 1, Qn do local q = Qs[k]; local a = q.r.kind == 'mob' and acts.list[q.r.sid]; if (a and a.state == 'go' and NOW - a.t0 > 0.1 and NOW - a.t0 < a.len) then is(not q.r.fold, tag .. ': caster folded'); end end
    if (still) then for a = 1, #shown do for b = a + 1, #shown do local p, q = shown[a], shown[b]; local w, h = math.min(p.g3, q.g3) - math.max(p.g1, q.g1), math.min(p.g4, q.g4) - math.max(p.g2, q.g2); is(not (w > 7 and h > 6), ('%s: plate on %s %s %d x %d'):format(tag, p.r.name, q.r.name, w, h)); if (w > 7 and h > 6) then for _, z in ipairs({ p, q }) do print(z.i, z.cls, z.fix, z.must, z.own, 'goal', z.r.goal, 'lift', z.r.lift, 'far', z.r.far, 'bad', z.r.bad and NOW - z.r.bad, 'since', z.r.goal_at and NOW - z.r.goal_at, 'act', z.act, z.g1, z.g2, z.g3, z.g4, z.hl, z.hr, z.up, z.down, z.x, z.y); end end end end end
    return #shown;
end
for _, s in ipairs({ { 'stacked', 0.6, 0 }, { 'half stacked', 4, 0 }, { 'pull', 3, 8 }, { 'pull stacked', 0.6, 10 }, { 'pull half', 5, 6 }, { 'big pull', 4, 16 } }) do
    math.randomseed(4); local sum, n = 0, 0; for k in pairs(st) do st[k] = 0; end
    for round = 1, RN do
        setup(s[2], s[3]); CAM.z = -9 - R(8); CAM.yaw, was = 0, {}; step(760); sum = sum + look(s[1], true); if (s[3] > 0) then local was = {}; for k = 1, Qn do was[Qs[k].i] = { Qs[k].r.goal, Qs[k].r.fold }; end SC[E[401].sid] = { 'Light', NOW }; for _ = 1, 90 do look(s[1]); end for k = 1, Qn do local q = Qs[k]; if (was[q.i] and not q.own and was[q.i][2] == false) then is(q.r.goal == was[q.i][1] and not q.r.fold, s[1] .. ': chain moves ' .. q.r.name); end end SC = {}; end n = n + 1; st.frames = 30; was = {};
        local V = {}; for f = 1, 200 do
            for i, e in pairs(E) do if (i ~= 1024) then local v = V[i]; if (v == nil or R() < 0.01) then v = { e.x + (R() - 0.5) * 2, e.z + (R() - 0.5) * 2 }; V[i] = v; end e.x, e.z = e.x + (v[1] - e.x) * 0.02, e.z + (v[2] - e.z) * 0.02; end
                if (i < 1000 and i > 400 and R() < 0.002) then SC[e.sid] = { PR[R(5)], NOW }; end if (R() < 0.002 and i ~= 1024) then acts.list[e.sid] = { kind = 'ma', name = ({ 'Haste II', 'Phalanx II', 'Protect V', 'Cure IV' })[R(4)], state = 'go', t0 = NOW, len = 2.5 }; end local a = acts.list[e.sid]; if (a and NOW - a.t0 > a.len) then acts.list[e.sid] = nil; end end
            CAM.yaw = math.sin(f / 90) * 0.2; if (f == 120 and s[3] > 0) then TARGET = 400 + R(s[3]); end look(s[1]);
        end
    end
    print(('%-13s %.1f plates shown on average of %d, chips moved %d times in %d s, casts %d, on another plate %d; chain frames %d, tags on another plate %d, casts at your plate %d'):format(s[1], sum / n, 6 + s[3], st.hop, RN * 200 / 60, st.cast, st.on, st.chain or 0, st.ton or 0, st.you or 0));
end
print(ok .. ' checks passed, ' .. bad .. ' failed'); for k, v in pairs(seen) do print(k, v); end
