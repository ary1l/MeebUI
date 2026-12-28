-- KB a frame that plates.lua makes, by step, with the collector stopped (JIT off, as the game's calls keep most of it uncompiled); then a long run
-- with it on: pauses. PLATES=n enemies
jit.off(); local ok = pcall(function () jit.flush(); end);
dofile('crowd.lua'); local th = require('modules/theme'); th.set_ui_scale(1.04); th.set_panel('tinted', 0.5); BASE, FONT = 17, 17; CURCFG.cursor_style = 'crystal'; CURCFG.cursor_color = 'tp';
cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons, cfg.width = 'small', 'close', 'thin', 'meeb', 'beside', 96; cfg.show, cfg.mob_bar, cfg.max = 'all', 'engaged', 18;
local dl = imgui.GetBackgroundDrawList(); for k in pairs(dl) do dl[k] = function () end; end   -- (the bench's own recording not counted)
local PROF = os.getenv('PROF'); local N = tonumber(os.getenv('PLATES') or 9);
for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 40; SCENES.spot(); E[300] = nil; CAM.z = -13;
for k, v in ipairs({ {0,0},{-2.2,0.6},{1.5,-1.4},{0.3,1.2},{0.2,0.2},{0.1,-0.1} }) do E[1023 + k].x, E[1023 + k].z = v[1], v[2]; end
for j = 1, N do E[400 + j] = { name = 'Apollyon Bugard', kind = 'mob', x = -5 + (j * 3.7) % 10, z = 1 + (j * 1.3) % 6, hp = 90 - j, sid = 0x1000000 + 400 + j, type = 2, tall = 1.9, wide = 1.4, claim = 2024 }; if (j % 3 == 0) then DEB[E[400 + j].sid] = { { 2, 13 }, { 57, 90 } }; end end TARGET = 401;
local MK = require('modules/mobmarks'); local t0 = NOW; MK.sc = function (sid) if (sid == E[401].sid or sid == E[402].sid) then return 'Fusion', 2, 10 - (NOW - t0) % 10; end end;
local function casts() for _, i in ipairs({ 1025, 401, 403 }) do local s = E[i].sid; local a = acts.list[s]; if (a == nil or NOW - a.t0 > 3) then acts.list[s] = a or { kind = 'ma', name = 'Haste II', state = 'go', len = 3 }; acts.list[s].t0 = NOW; end end end
step(400, 1 / 60, casts);
local function frame() FRAME, NOW = FRAME + 1, NOW + 1 / 60; casts(); local a = collectgarbage('count'); plates.scene(); plates.render(RING); return collectgarbage('count') - a; end
collectgarbage(); collectgarbage('stop'); local sum = 0; for _ = 1, 600 do sum = sum + frame(); end collectgarbage('restart'); print(('%d enemies: %.2f KB a frame'):format(N, sum / 600));
if (PROF) then   -- by line: what grows between two lines
    collectgarbage(); collectgarbage('stop'); local by, last, lk = {}, collectgarbage('count'), nil;
    debug.sethook(function (_, line) local c = collectgarbage('count'); if (lk ~= nil and c > last) then by[lk] = (by[lk] or 0) + c - last; end local s = debug.getinfo(2, 'S').short_src:match('[^/]+$'); lk = s .. ':' .. line; last = collectgarbage('count'); end, 'l');
    for _ = 1, 200 do frame(); lk = nil; end debug.sethook(); collectgarbage('restart');
    local L = {}; for k, v in pairs(by) do L[#L + 1] = { k, v / 200 }; end table.sort(L, function (a, b) return a[2] > b[2]; end); for k = 1, 45 do if (L[k]) then print(('%-28s %.3f KB'):format(L[k][1], L[k][2])); end end
end
