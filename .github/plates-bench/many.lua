-- game calls a frame with few plates, by step and by function; M = enemies of the area in reach of the table but without a plate
dofile('crowd.lua'); cfg.look, cfg.letters, cfg.outline, cfg.name_col, cfg.icons = 'small', 'close', 'thin', 'meeb', 'beside'; cfg.show, cfg.mob_bar, cfg.max = os.getenv('SHOW') or 'engaged', 'engaged', 18;
for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0;
for k = 1, 6 do E[1023 + k] = { name = 'Memb' .. k, kind = 'pc', x = (k <= 3) and k * 3 - 6 or 300, z = (k <= 3) and 1 or 300, hp = 90, sid = 100 + k, status = 1 }; end group({ 1024, 1025, 1026, 1027, 1028, 1029 });
for j = 1, tonumber(os.getenv('M') or 60) do E[300 + j] = { name = 'Nostos', kind = 'mob', x = (j % 10) * 2 - 10, z = 12 + j / 3, hp = 100, sid = 0x1000000 + 300 + j, type = 2, tall = 1.6 }; end
for j = 1, 18 do E[300 + j].claim = 101; E[300 + j].z = 4 + j / 3; end local by, st, S = {}, {}, 'the start'; local function n(k, c) by[k] = (by[k] or 0) + (c or 1); st[S] = (st[S] or 0) + (c or 1); end
for k = 1, 60 do local nm, v = debug.getupvalue(plates.render, k); if (nm == 'turns') then v.E = nil; end end
local ent = AshitaCore:GetMemoryManager():GetEntity(); for k, f in pairs(ent) do ent[k] = function (...) n('ent:' .. k); return f(...); end end
for k, c in pairs({ head_at = 14, size_of = 28, top_at = 6, head_begin = 4 }) do local g = RING[k]; RING[k] = function (...) n('ring.' .. k, c); return g(...); end end
for _, k in ipairs({ 'CalcTextSize', 'GetFontSize', 'PushFont', 'PopFont', 'GetIO', 'GetFont', 'GetStyle' }) do local f = imgui[k]; imgui[k] = function (...) n('imgui.' .. k); return f(...); end end
local fn = plates.render; local slow; for k = 1, 60 do local nm, v = debug.getupvalue(fn, k); if (nm == 'slow') then slow = v; end end local go = slow.go; slow.go = function (x) S = x or 'the start'; return go(x); end
step(300); for k in pairs(by) do by[k] = nil; end for k in pairs(st) do st[k] = nil; end for k in pairs(CALLS) do CALLS[k] = 0; end local F = 600; step(F); local d = 0; for k, v in pairs(CALLS) do d = d + v; by['draw ' .. k] = v; end
local function out(t, m) local a, s = {}, 0; for k, v in pairs(t) do a[#a + 1] = { k, v / F }; s = s + v / F; end table.sort(a, function (x, y) return x[2] > y[2]; end); for k = 1, math.min(m, #a) do io.write(('%s %.1f, '):format(a[k][1], a[k][2])); end print(('all %.0f'):format(s)); end
print(plates.cost_line()); out(st, 12); out(by, 24);
