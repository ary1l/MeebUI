-- Lua time a frame in the big pull, avg / 99% / longest. The game's functions are C calls there (never compiled), so the stand-ins are too (coroutine.wrap). JIT set as meebui.lua does
pcall(jit.opt.start, 'maxtrace=16000', 'maxmcode=16384');
dofile('pull.lua');
local yield = coroutine.yield;
local function C(f) return coroutine.wrap(function (...) local function go(...) return go(yield(f(...))); end return go(...); end); end
if (os.getenv('PLAIN') == nil) then local ent = AshitaCore:GetMemoryManager():GetEntity(); for k, f in pairs(ent) do ent[k] = C(f); end local dl = imgui.GetBackgroundDrawList(); for k, f in pairs(dl) do dl[k] = C(f); end
for k, f in pairs(imgui) do if (type(f) == 'function' and k ~= 'GetColorU32' and k ~= 'ColorConvertFloat4ToU32') then imgui[k] = C(f); end end end
local k, most = tonumber(os.getenv('N') or 18), tonumber(os.getenv('MOST') or 12);
cfg.max = most; pull(k); for j = 2, k do DEB[0x1000000 + 400 + j] = { { 2 }, { 56 } }; end
step(1500); collectgarbage(); collectgarbage("stop"); local g0 = collectgarbage("count");
local t = {}; for f = 1, 1500 do if (f % 200 == 0) then for j = 2, k do DEB[0x1000000 + 400 + j] = (f % 400 == 0) and { { 2 }, { 56 } } or nil; end end local a = REAL(); step(1); t[f] = (REAL() - a) * 1000; end
local o = {}; for f = 1, 1500 do o[f] = { t[f], f }; end table.sort(o, function (a, b) return a[1] > b[1]; end); local x = ''; for q = 1, 24 do x = x .. ('%d:%.2f '):format(o[q][2], o[q][1]); end print(x); local s = 0; for _, v in ipairs(t) do s = s + v; end table.sort(t); print(('%d enemies, at most %d: %.3f ms, 99%% under %.3f, longest %.3f'):format(k, most, s / #t, t[1485], t[1500]));
print("KB a frame", (collectgarbage("count") - g0) / 1500)
