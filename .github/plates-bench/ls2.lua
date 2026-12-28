-- the list of folded ones: beside its chip, never on you, your target or your party, on the screen, open while the pointer is on it
local bad, ok = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; if (bad < 12) then print('FAIL ' .. w); end end end
dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); th.set_panel('tinted', 0.5); BASE, FONT = 17, 17; CURCFG.cursor_style = 'crystal'; CURCFG.cursor_color = 'tp'; require('modules/clock').now = function () return NOW; end; imgui.IsAnyMouseDown = function () return false; end;
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
AshitaCore.GetResourceManager = function () return { GetString = function (_, _, id) return 'Status ' .. id; end, GetFilePath = function () return ''; end }; end; local ui = require('modules/ui'); local c = require('modules/platecrowd'); local pl, Qs, Qn = c.place; c.place = function (Q, n, ...) pl(Q, n, ...); Qs, Qn = Q, n; end; local R = math.random; math.randomseed(5);
local function rects() REC, CMDS = true, {}; step(1); REC = false; local o = {}; for _, m in ipairs(CMDS) do if (m[1] == 'RF' and m[7] == 5) then o[#o + 1] = m; end end return o; end
local opened, sides, far = 0, 0, 0;
for round = 1, 90 do DBG = (round == 31 or round == 38 or round == 79);
    for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 40; SCENES.spot(); E[300] = nil; TARGET = 0; local w = R() * 3; CAM.z = -9 - R(8); CAM.x = (round % 3 - 1) * (13 + R() * 2.4) * (-CAM.z / 14); ui.mouse_x, ui.mouse_y = 3, 3;
    for i = 1025, 1029 do E[i].x, E[i].z = (R() - 0.5) * w, (R() - 0.5) * w; end
    for j = 1, R(0, 12) do E[400 + j] = { name = 'Apollyon Raptor', kind = 'mob', x = (R() - 0.5) * 3, z = 1 + R() * 2, hp = R(100), sid = 0x1000000 + 400 + j, type = 2, tall = 1.5, wide = 1.4, claim = 2024 }; if (R() < 0.5) then DEB[E[400 + j].sid] = { { 2, 13 }, { 30, 60 } }; end end if (R() < 0.6 and E[401]) then TARGET = 401; end
    step(300); rects(); local chips = {}; for q, m in ipairs(CMDS) do if (m[1] == 'T' and m[6]:match('^%+%d+$') and m[4] == 0xFFFFFFFF) then chips[#chips + 1] = m; end end
    for _, ch in ipairs(chips) do
        ui.mouse_x, ui.mouse_y = ch[2] + 5, ch[3] + 6; step(1); local before = #rects(); step(20); local all = rects();
        -- the list's boxes are the last ones drawn, one under the other, all as wide
        local L = {}; for q = #all, 1, -1 do local m = all[q]; if (#L > 0 and (math.abs(m[2] - L[1][2]) > 0.6 or math.abs(m[4] - L[1][4]) > 0.6)) then break; end L[#L + 1] = m; end
        local n = tonumber(ch[6]:sub(2)); if (math.abs(#L - math.min(n, 8)) <= 1) then opened = opened + 1; else is(false, round .. ': list of ' .. n .. ', lines ' .. #L); end
        local x1, y1, x2, y2 = L[1][2], 1e9, L[1][4], -1e9; for _, m in ipairs(L) do y1, y2 = math.min(y1, m[3]), math.max(y2, m[5]); end
        is(x1 >= 0 and x2 <= W and y1 >= 0 and y2 <= H, round .. ': on the screen'); if (x1 > ch[2]) then sides = sides + 1; end
        for k = 1, Qn do local q = Qs[k]; if (q.tie and (q.own or q.fix or not q.spare) and (q.r.veil or 0) < 0.5) then is(not (x1 < q.g3 and x2 > q.g1 and y1 < q.g4 and y2 > q.g2), ('%d: on %d'):format(round, q.i)); end end
        ui.mouse_x, ui.mouse_y = x1 + 12, y1 + 6; local aa = {}; for z = 1, 60 do step(1); aa[z] = #rects(); end local again = rects(); if (DBG) then local me; for k = 1, Qn do if (Qs[k].i == SELF) then me = Qs[k]; end end print(round, ch[6], 'at', ch[2], ch[3], 'list', x1, y1, x2, y2, 'n', #all, table.concat(aa, ','), 'low', me.r.low, me.r.low_now, me.y); shot('d' .. round); end is(#again >= #all - 1, round .. ': stays while the pointer is on it');
        if (round == 4) then shot('a'); elseif (sides == 1 and x1 > ch[2]) then shot('b'); end
        ui.mouse_x, ui.mouse_y = 3, 3; step(40);
    end
end
print(('%d lists opened, %d of them to the right'):format(opened, sides)); print(ok .. ' checks passed, ' .. bad .. ' failed');
