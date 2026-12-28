dofile('crowd.lua'); require('modules/theme').set_ui_scale(1.25); BASE = 17; FONT = 17;
local bad, ok = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local function clean() for i in pairs(E) do E[i] = nil; end for i in pairs(FLAGS2) do FLAGS2[i] = nil; end TARGET = 0; DEB = {}; PARTY = {}; NOW = NOW + 30; step(1); NOW = NOW + 30; end
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons = 'small', 'close', 'thin', 'meeb', arg[4] or 'beside';
math.randomseed(7); local N = { 'Bastien', 'Colwin', 'Tamsin', 'Marigold', 'Faren', 'Jirachi' }; local IS = {}; for k, n in ipairs(N) do IS[n] = 1023 + k; end
local onother, icons, near = 0, 0, 0;
for round = 1, 150 do
    clean(); SCENES.loose(); for i = 1024, 1029 do E[i].x, E[i].z = math.random() * 3 - 1.5, math.random() * 2; end
    local a = 1024 + math.random(0, 5); local b = 1024 + (a - 1024 + math.random(1, 5)) % 6; DEB[E[a].sid], DEB[E[b].sid] = { { 15 } }, { { 15 } };
    step(150); REC, CMDS = true, {}; step(1); REC = false; local nm, ic = {}, {};
    for _, c in ipairs(CMDS) do if (c[1] == 'T' and IS[c[6]]) then local tw = imgui.CalcTextSize(c[6]) * c[5] / FONT; local m = c[2] + tw / 2; nm[IS[c[6]]] = { m - 40, c[3], m + 40, c[3] + c[5] + 7 }; elseif (c[1] == 'I' and c[6] == 15) then ic[#ic + 1] = { c[2], c[3], c[4], c[5] }; end end
    for _, p in ipairs(ic) do icons = icons + 1; local best, who = 1e9, nil;
        for i, q in pairs(nm) do local dx, dy = math.max(0, q[1] - p[3], p[1] - q[3]), math.max(0, q[2] - p[4], p[2] - q[4]); local d = math.sqrt(dx * dx + dy * dy * 4) + math.abs((p[2] + p[4]) / 2 - (q[2] + q[4]) / 2) * 0.5; if (d < best) then best, who = d, i; end
            if (math.min(p[3], q[3]) - math.max(p[1], q[1]) > 3 and math.min(p[4], q[4]) - math.max(p[2], q[2]) > 4) then onother = onother + 1; end end
        if (who ~= a and who ~= b) then near = near + 1; end end
    if (round <= 3) then shot('r' .. round); end
end
print(('icons %d, on a name or bar %d, nearest to someone without doom %d'):format(icons, onother, near));
-- the shot's place: Faren left, Marigold right of and a little above, Tamsin under
clean(); SCENES.loose(); local X = { {0.9,1.3},{-0.2,1.0},{0.45,-0.6},{0.5,0.35},{-0.75,0.1},{-0.15,1.5} }; for k = 1, 6 do E[1023 + k].x, E[1023 + k].z = X[k][1], X[k][2]; end DEB[E[1028].sid], DEB[E[1026].sid] = { { 15 } }, { { 15 } }; step(150); shot('real');
-- eleven enemies nearby, the limit at 12: the whole party keeps its plates
clean(); cfg.max = 12; cfg.show, cfg.mob_bar = 'all', 'all'; SCENES.loose(); for k = 1, 16 do E[300 + k] = { name = 'Apollyon Raptor', kind = 'mob', x = (k % 8) * 1.5 - 5, z = 2 + math.floor(k / 8) * 2, hp = 100, sid = 0x1000000 + 300 + k, type = 2, tall = 2.3, wide = 1.4, claim = (k > 13) and 2024 or 0 }; end TARGET = 301; step(120);
local all = true; for i = 1024, 1029 do all = all and FLAGS2[i] == 8; end is(all, 'the party keeps its plates'); is(FLAGS2[314] == 8 and FLAGS2[315] == 8 and FLAGS2[316] == 8, 'those fighting you first'); shot('many');
print(ok .. ' checks passed, ' .. bad .. ' failed');
