-- the +N's list on mouseover, and how often anything folds, comes back or moves in stacked play
local bad, ok = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
dofile('folds.lua'); require('modules/clock').now = function () return NOW; end; local ui = require('modules/ui'); local held, want = false, false; imgui.IsAnyMouseDown = function () return held; end; local G = imgui.GetIO; imgui.GetIO = function () return { DisplaySize = { x = W, y = H }, WantCaptureMouse = want }; end
local function look() REC, CMDS = true, {}; step(1); REC = false; local o = {}; for _, c in ipairs(CMDS) do if (c[1] == 'T') then o[c[6]] = c; end end return o; end
local function chip(mine) local best; for _, m in ipairs((look() and CMDS)) do if (m[1] == 'T' and m[4] == 0xFFFFFFFF and m[6]:match('^%+%d+$') and (best == nil or (mine and m[3] > best[3]) or (not mine and m[3] < best[3]))) then best = m; end end PICKED = best; return best[6]; end
local function point(t) local c = look()[t]; if (PICKED and PICKED[6] == t) then c = PICKED; end PICKED = nil; is(c ~= nil, 'chip ' .. t); if (c) then ui.mouse_x, ui.mouse_y = c[2] + 4, c[3] + 4; step(2); step(12); return look(); end return {}; end
local o = point(chip(true)); is(o['Faren'] and o['Jirachi'] and o['Colwin'] and o['Marigold'], 'the party list'); shot('l1'); step(1);
held = true; is(look()['Marigold'] == nil, 'button held'); held = false; ui.mouse_x = ui.mouse_x + 1; want = true; is(look()['Marigold'] == nil, 'over a window'); want = false;
ui.mouse_x, ui.mouse_y = 3, 3; step(40); is(look()['Marigold'] == nil, 'gone with the pointer');
o = point(chip(false)); local rows = 0; for t in pairs(o) do if (t:match('^%d+%%$')) then rows = rows + 1; end end is(rows > 6, 'the enemies'); shot('l2');
ui.mouse_x, ui.mouse_y = 3, 3; for k = 1, 14 do E[430 + k] = { name = 'Apollyon Imp', kind = 'mob', x = -1.6 + k * 0.03, z = 2.4, hp = 100, sid = 0x1000000 + 430 + k, type = 2, tall = 1.2, wide = 1.4, claim = 2024 }; end step(200); local n; for t in pairs(look()) do local v = tonumber(t:match('^%+(%d+)$')); if (v and v > (n or 5)) then n = v; end end print('big pile +' .. tostring(n)); o = point('+' .. n); is(o['+' .. (n - 7) .. ' more'] ~= nil, 'cut'); shot('l3');
print(ok .. ' checks passed, ' .. bad .. ' failed');
