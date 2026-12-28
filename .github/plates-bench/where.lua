dofile('pull.lua'); cfg.max = 12; pull(18); for j = 2, 18 do DEB[0x1000000 + 400 + j] = { { 2 }, { 56 } }; end step(60);
local by, F = {}, 300; local dbg = debug;
local ent = AshitaCore:GetMemoryManager():GetEntity();
local function wrap(t, k, w) local f = t[k]; t[k] = function (...) by[k] = (by[k] or 0) + w; local fn = dbg.getinfo(2, 'Sl'); local key = '  ' .. k .. ' ' .. (fn and (fn.short_src:match('[^/]+$') .. ':' .. fn.currentline) or '?'); by[key] = (by[key] or 0) + w; return f(...); end end
for k in pairs(ent) do wrap(ent, k, 1); end for k, w in pairs({ head_at = 14, size_of = 28, top_at = 6 }) do wrap(RING, k, w); end
for _, k in ipairs({ 'CalcTextSize', 'GetFontSize', 'PushFont', 'PopFont', 'GetIO' }) do wrap(imgui, k, 1); end
for k in pairs(CALLS) do CALLS[k] = 0; end
step(F); local l = {}; for k, v in pairs(CALLS) do by['draw ' .. k] = v; end for k, v in pairs(by) do l[#l + 1] = { k, v / F }; end table.sort(l, function (a, b) return a[2] > b[2]; end); for k = 1, 38 do if l[k] then print(('%7.1f %s'):format(l[k][2], l[k][1])); end end
-- the slowest frame against the middle one
local fr = {}; for k = 1, 600 do for q in pairs(by) do by[q] = nil; end for q in pairs(CALLS) do CALLS[q] = 0; end step(1); local c, s = {}, 0; for q, v in pairs(by) do c[q] = v; if (q:sub(1, 1) ~= ' ') then s = s + v; end end for q, v in pairs(CALLS) do c['draw ' .. q] = v; s = s + v; end fr[k] = { s, c }; end
table.sort(fr, function (a, b) return a[1] < b[1]; end); local m, t = fr[300], fr[600]; print('middle', m[1], 'slowest', t[1]); for q, v in pairs(t[2]) do local d = v - (m[2][q] or 0); if (math.abs(d) >= 12) then print(d, q); end end
