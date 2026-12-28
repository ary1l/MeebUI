-- the first second after load, a pull there at once; and a zone's worth of new enemies. Longest frames
pcall(jit.opt.start, 'maxtrace=16000', 'maxmcode=16384');
local yield = coroutine.yield; local function C(f) return coroutine.wrap(function (...) local function go(...) return go(yield(f(...))); end return go(...); end); end
local step0 = step; step = function () end; dofile('pull.lua'); step = step0;
local ent = AshitaCore:GetMemoryManager():GetEntity(); for k, f in pairs(ent) do ent[k] = C(f); end local dl = imgui.GetBackgroundDrawList(); for k, f in pairs(dl) do dl[k] = C(f); end
for k, f in pairs(imgui) do if (type(f) == 'function' and k ~= 'GetColorU32' and k ~= 'ColorConvertFloat4ToU32') then imgui[k] = C(f); end end
cfg.max = 18;
local function why() print("   " .. tostring(plates.slow_line and plates.slow_line())); end
local function lap(tag, n) local t, s = {}, 0; for f = 1, n do local a = REAL(); step(1); t[f] = (REAL() - a) * 1000; s = s + t[f]; end table.sort(t); print(('%-22s average %.2f, 5 longest %.2f %.2f %.2f %.2f %.2f'):format(tag, s / n, t[n], t[n - 1], t[n - 2], t[n - 3], t[n - 4])); if (plates.slow_line) then why(); plates.command("cost"); end end
step = function () end; pull(18); step = step0;
lap('first 120 frames', 120); lap('next 600', 600);
step = function () end; pull(24); step = step0; for j = 1, 24 do E[400 + j].sid = E[400 + j].sid + 999; end lap('all new enemies', 120); for j = 2, 24 do DEB[E[400 + j].sid] = { { 2 }, { 56 } }; end lap('all slept', 120);
