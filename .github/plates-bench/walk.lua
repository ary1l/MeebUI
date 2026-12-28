dofile('crowd.lua');
-- people walking: how much plates move against their owners, how often choices flip
math.randomseed(4);
local function run(tag, setup, mover, secs)
  for i in pairs(E) do E[i] = nil; end TARGET = 0; DEB = {}; NOW = NOW + 30; setup();
  step(60);
  local last, worst, over3, flips, sides, frames, sum, liftmax = {}, 0, 0, 0, 0, 0, 0, 0;
  local slim, side = {}, {};
  local CR = require('modules/platecrowd');
  local orig = CR.place;
  CR.place = function (Q, n, ...) orig(Q, n, ...);
    for k = 1, n do local q = Q[k]; local l = last[q.i];
      if (l) then local d = math.sqrt((q.lift - l[1]) ^ 2 + (q.dx - l[2]) ^ 2); worst = math.max(worst, d); sum = sum + d; frames = frames + 1; if (d > 3) then over3 = over3 + 1; end end
      last[q.i] = { q.lift, q.dx }; liftmax = math.max(liftmax, q.lift);
      local s = q.slim > 0.5; if (slim[q.i] ~= nil and slim[q.i] ~= s) then flips = flips + 1; end slim[q.i] = s;
      if ((side[q.i] or 0) ~= (q.r.side or 0)) then sides = sides + 1; end side[q.i] = q.r.side;
    end end
  step(secs * 60, 1 / 60, mover);
  CR.place = orig;
  print(('%-12s per plate-second: slim flips %.2f, column changes %.2f | px/frame avg %.2f worst %.1f, >3px %.2f%% | highest lift %.0f'):format(tag, flips / (frames / 60), sides / (frames / 60), sum / frames, worst, 100 * over3 / frames, liftmax));
end
local V = {};
run('still pile', SCENES.spot, function (k) for i, e in pairs(E) do e.x = e.x + math.sin(k / 9 + i) * 0.002; end end, 20);
run('camera turn', SCENES.diag, function (k) CAM.yaw = math.sin(k / 120) * 0.5; end, 20); CAM.yaw = 0;
run('milling', SCENES.loose, function (k)
  for i, e in pairs(E) do local v = V[i] or { 0, 0 }; if (math.random() < 0.02) then local a = math.random() * 6.28; local s = math.random() < 0.4 and 0 or 5; v = { math.cos(a) * s, math.sin(a) * s }; end
    v[1], v[2] = v[1] - e.x * 0.02, v[2] - e.z * 0.02; V[i] = v; e.x, e.z = e.x + v[1] / 60, e.z + v[2] / 60; end end, 60);
run('follow run', SCENES.spot, function (k) local n = 0; for j = 0, 5 do local e = E[1024 + j]; local t = k / 60 - j * 0.12; e.x, e.z = math.sin(t * 0.9) * 5, math.sin(t * 1.7) * 3; end end, 30);
