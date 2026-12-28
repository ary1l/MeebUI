-- how long two solid plates lie half on each other, in a pull that walks in and gets slept
dofile('pull.lua'); cfg.max = 18; math.randomseed(3); local c = require('modules/platecrowd'); local pl = c.place; local LAST; c.place = function (Q, n, ...) pl(Q, n, ...); LAST = { Q = Q, n = n }; end
local pairs_f, frames, folds = 0, 0, 0; local was = {};
for round = 1, 20 do pull(14); for j = 1, 14 do local e = E[400 + j]; e.x, e.z = e.x * 4, e.z * 4 + 6; end step(60); 
  for f = 1, 420 do for j = 1, 14 do local e = E[400 + j]; local tx, tz = math.cos(j * 2.4) * 1.5, math.sin(j * 2.4) * 1.2 + 1; if (f < 200) then e.x, e.z = e.x + (tx - e.x) * 0.03, e.z + (tz - e.z) * 0.03; end end
    if (f == 150) then for j = 2, 14 do DEB[E[400 + j].sid] = { { 2 }, { 56 } }; end end step(1); frames = frames + 1;
    local Q, n = LAST.Q, LAST.n; for a = 1, n do local q = Q[a]; local r = q.r; if (r.fold and not was[r]) then folds = folds + 1; end was[r] = r.fold; if ((r.veil or 0) < 0.5) then for b = a + 1, n do local o = Q[b]; if ((o.r.veil or 0) < 0.5) then
        local w = math.min(q.x + q.hr, o.x + o.hr) - math.max(q.x - q.hl, o.x - o.hl); local h = math.min(q.y - q.lift + q.down, o.y - o.lift + o.down) - math.max(q.y - q.lift - q.up, o.y - o.lift - o.up);
        if (w > (q.hl + q.hr) * 0.3 and h > (q.up + q.down) * 0.4) then pairs_f = pairs_f + 1; end end end end end end end
print(('%d frames, half covered pairs %.2f a frame, folds %.1f a pull'):format(frames, pairs_f / frames, folds / 20));
