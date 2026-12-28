dofile('shoppic.lua'); 
local by = 0; local ent = AshitaCore:GetMemoryManager():GetEntity(); for k, f in pairs(ent) do ent[k] = function (...) by = by + 1; return f(...); end end
for k, c in pairs({ head_at = 14, size_of = 28, top_at = 6, head_begin = 4 }) do local g = RING[k]; RING[k] = function (...) by = by + c; return g(...); end end
for _, k in ipairs({ 'CalcTextSize', 'GetFontSize', 'PushFont', 'PopFont' }) do local f = imgui[k]; imgui[k] = function (...) by = by + 1; return f(...); end end
for _, w in ipairs({ 'fight', 'town' }) do if (w == 'town') then E[400] = nil; TARGET = 0; E[1024].status = 0; ZONE = 230; math.randomseed(5); for k = 1, 22 do E[1100 + k] = { name = 'Stranger', kind = 'pc', x = math.random() * 18 - 9, z = 1 + math.random() * 15, hp = 100, sid = 500 + k, status = 0 }; end end
step(400); by = 0; for k in pairs(CALLS) do CALLS[k] = 0; end local t = REAL(); step(1200); t = REAL() - t; local d = 0; for _, v in pairs(CALLS) do d = d + v; end
print(('%s: %.0f calls a frame, %.3f ms of Lua here'):format(w, (by + d) / 1200, t / 1.2)); end
