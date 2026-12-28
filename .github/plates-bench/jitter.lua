-- the dev's fight of 12-27 23:31 ("icons be tweakin/fighting for space"): 6 to 9 enemies in a pile that shift about, sleeps landing and wearing off, the camera turning,
-- the party spread. A minute each: how often icons change side, move against their own bar, swap places, and how calm the plates are
dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); BASE, FONT = 17, 17;
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
local IS_DEBUFF, md = require('modules/debuffs'), require('modules/mobdebuff');
local function uid(j, b) return 1000 * j + b; end   -- (each enemy's icons are its own, so a picture tells whose it is)
for j = 1, 12 do for _, b in ipairs({ 2, 13, 3, 11, 33, 40 }) do if (b < 33) then IS_DEBUFF[uid(j, b)] = true; end if (b == 2) then md.IS_SLEEP[uid(j, b)] = true; end end end
local c = require('modules/platecrowd'); local pl = c.place; local Qs, Qn;
c.place = function (Q, n, ...) for k = 1, n do Q[k].ox, Q[k].oy = Q[k].x, Q[k].y; end pl(Q, n, ...); Qs, Qn = Q, n; end;
local tot = {}; local function add(k, v) tot[k] = (tot[k] or 0) + v; end
for _, set in ipairs({ { 6, 1 }, { 8, 2 }, { 9, 3 } }) do
    math.randomseed(set[2]); for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 40; SCENES.spot(); E[300] = nil; CAM.yaw, CAM.z = 0, -14;
    local spread = { [1025] = { -0.3, 0.6 }, [1026] = { 2.1, -0.4 }, [1027] = { 2.0, -0.9 }, [1028] = { 3.2, 0.6 }, [1029] = { 3.1, 0.2 } }; for i, p in pairs(spread) do E[i].x, E[i].z = p[1], p[2]; end
    local V, D = {}, {}; for j = 1, set[1] do local a = j * 2.4; E[400 + j] = { name = ({ 'Apollyon Spider', 'Apollyon Diremite' })[j % 2 + 1] .. ' ' .. j, kind = 'mob', x = math.cos(a) * 1.6 - 0.8, z = 1.6 + math.sin(a) * 1.4, hp = 100, sid = 0x1000000 + 400 + j, type = 2, tall = (j % 2 == 0) and 1.6 or 2.0, wide = 2, claim = 2024 }; V[j] = { E[400 + j].x, E[400 + j].z }; D[j] = {}; end
    TARGET = 401; step(120);
    local last = {}; local w = 0;
    local base = {}; for i, e in pairs(E) do base[i] = e.tall or 1.9; end RING.size_of = function (_, i) local e = E[i]; local h = base[i] or 1.9; return h * (1 + 0.18 * math.sin(NOW * 5 + i)), e.wide or 1, h, h; end;
    REC = true;
    for f = 1, 3600 do
        CAM.yaw = math.sin(f / 200) * 0.5; CAM.z = -14 + math.sin(f / 330) * 3;
        if (f % 45 == 0) then local j = math.random(set[1]); V[j] = { E[400 + j].x + (math.random() - 0.5) * 1.6, E[400 + j].z + (math.random() - 0.5) * 1.2 }; if (math.abs(V[j][1]) > 3 or V[j][2] > 3.5 or V[j][2] < 0.3) then V[j] = { -0.5, 1.5 }; end end
        for j = 1, set[1] do local e = E[400 + j]; e.x, e.z = e.x + (V[j][1] - e.x) * 0.03, e.z + (V[j][2] - e.z) * 0.03; end
        for i = 1025, 1029 do E[i].x = E[i].x + math.sin(f / 60 + i) * 0.004; end
        if (f % 700 == 100) then for j = 2, set[1] do D[j][2] = NOW + 8 + j * 0.4; end end   -- (the lullaby)
        if (f % 37 == 0) then local j = math.random(set[1]); D[j][({ 13, 3, 11, 33, 40 })[math.random(5)]] = NOW + 3 + math.random() * 12; end
        if (f % 90 == 0) then E[400 + math.random(set[1])].hp = 20 + math.random(80); end
        if (f % 900 == 0) then TARGET = 400 + math.random(set[1]); end
        for j = 1, set[1] do local ids, t = {}, {}; for b, at in pairs(D[j]) do if (at > NOW) then ids[#ids + 1] = uid(j, b); t[#t + 1] = at - NOW; else D[j][b] = nil; end end
            -- (as the tracker has them: in no order one can count on)
            if (f % 60 < 30) then for a = 1, math.floor(#ids / 2) do ids[a], ids[#ids + 1 - a] = ids[#ids + 1 - a], ids[a]; t[a], t[#t + 1 - a] = t[#t + 1 - a], t[a]; end end
            DEB[E[400 + j].sid] = (#ids > 0) and { ids, t } or nil; end
        for k = #CMDS, 1, -1 do CMDS[k] = nil; end step(1);
        local by = {}; for k = 1, Qn do by[Qs[k].i] = Qs[k]; end
        local me = by[1024]; if (me) then local cx, y = me.x + me.dx, me.y - me.lift; local hit = false; for _, m in ipairs(CMDS) do if (m[1] == 'T' and (m[6]:match('^%d+%%$') and m[6] ~= '97%' or m[6]:match('^%d+%.%d$'))) then local w = imgui.CalcTextSize(m[6]) * m[5] / FONT;
            if (math.min(m[2] + w, cx + me.w / 2) - math.max(m[2], cx - me.w / 2) > 3 and math.min(m[3] + m[5], y) - math.max(m[3], y - 26) > 4) then hit = true; end end end if (hit) then add('frames with a number on your plate', 1); end end
        local seen = {}; local first = {};
        for _, m in ipairs(CMDS) do if (m[1] == 'I' and m[6] >= 1000 and m[6] < 20000) then local j = math.floor(m[6] / 1000); first[j] = first[j] or {}; local l = first[j]; l[#l + 1] = { m[6] % 1000, m[2], m[3], m[4] }; end end
        for k = 1, Qn do local q = Qs[k]; local r = q.r; r.t_n = NOW; if (not q.back and not q.fix and (r.veil or 0) < 0.5) then local x, y = q.x + q.dx - q.ox, q.y - q.lift - q.oy; local party = q.i < 1030 and q.i > 1024;
            if (party and q.held) then x, y = q.x + q.dx - (me and me.x or 0), q.y - q.lift - (me and me.y or 0); end
            if (r.t_x and r.t_h == q.held and math.abs(x - r.t_x) + math.abs(y - r.t_y) > 0.6) then add(party and 'party plates in motion' or 'plates in motion against their owner', 1); end r.t_x, r.t_y, r.t_h = x, y, q.held; if (r.t_g) then add('px up or down from the model\'s box', math.abs(r.grown - r.t_g) * 80); end r.t_g = r.grown; else r.t_x = nil; end end
        for j = 1, set[1] do local q, l, i = by[400 + j], first[j], 400 + j; local was = last[i]; local now = {};
            if (q ~= nil) then
                add('plate frames', 1); local cx, y = q.x + q.dx, q.y - q.lift; now.mx, now.my, now.back, now.lane = cx - q.ox, y - q.oy, q.back, q.r.side or q.r.lane; now.t = i == TARGET;
                if (was and was.mx and not now.back and not was.back) then local d = math.sqrt((now.mx - was.mx) ^ 2 + (now.my - was.my) ^ 2); add('plate px against its owner', d); if (d > 4) then add('plate frames over 4 px', 1); add(now.t and 'of them your target' or ((by[i].r.veil or 0) > 0.5 and 'of them veiled' or 'of them others'), 1); end end if (was) then if (was.back ~= now.back) then add('plate left out or back', 1); end end
                if (l) then
                    local bar = cx + math.max(q.w / 2, q.nw or 0) ; local left = l[1][2] < cx; now.ids = {}; now.left = left;
                    now.gap = left and (cx - math.max(q.w / 2, q.nw or 0) - l[1][4]) or (l[1][2] - bar); local gap = now.gap; if (not now.t) then if (gap > 12 or gap < 0) then add('icon frames away from the bar', 1); end add('icon frames', 1); end
                    now.dy = l[1][3] - y; for k, v in ipairs(l) do now.ids[v[1]] = k; end now.n = #l;
                    if (was and was.ids and was.t == now.t) then
                        if (was.left ~= left) then add('icon side changes', 1); elseif (math.abs(now.gap - was.gap) > 1.6 or math.abs(now.dy - was.dy) > 1.6) then add('icon moves against its bar', 1); if (os.getenv('V')) then print(set[1], f, j, was.gap, now.gap, was.dy, now.dy, was.n, now.n); end end
                        for a, x in pairs(was.ids) do for b, z in pairs(was.ids) do if (now.ids[a] and now.ids[b] and x < z and now.ids[a] > now.ids[b]) then add('icons swap', 1); end end end end
                end
            end
            last[i] = now; end
        if (f == 1500) then shot('j' .. set[1]); REC = true; end
    end
    REC = false;
end
for _, k in ipairs({ 'icon side changes', 'icon moves against its bar', 'icons swap', 'icon frames away from the bar', 'icon frames', 'plate frames', 'plate px against its owner', 'plate frames over 4 px', 'of them your target', 'of them veiled', 'of them others', 'plate left out or back', 'plates in motion against their owner', 'party plates in motion', 'px up or down from the model\'s box', 'frames with a number on your plate' }) do print(('%-32s %.0f'):format(k, tot[k] or 0)); end
