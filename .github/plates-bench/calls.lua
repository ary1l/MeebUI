-- calls into the game and ImGui a frame (each costs about the same there), the dev's fight: party of 6, 5 enemies, debuffs, small names
dofile('crowd.lua'); local n = {}; local on = false;
local ent = AshitaCore:GetMemoryManager():GetEntity(); for k, f in pairs(ent) do ent[k] = function (...) if (on) then n.game = (n.game or 0) + 1; end return f(...); end end
for _, k in ipairs({ 'CalcTextSize', 'GetFontSize', 'PushFont', 'PopFont', 'GetIO', 'GetFont', 'GetStyle' }) do local f = imgui[k]; imgui[k] = function (...) if (on) then n.imgui = (n.imgui or 0) + 1; if (k == 'CalcTextSize') then n.calc = (n.calc or 0) + 1; end end return f(...); end end
cfg.look, cfg.letters, cfg.outline, cfg.name_col = 'small', 'close', 'thin', 'meeb'; cfg.show, cfg.mob_bar = 'all', 'all';
SCENES.spot(); for k = 1, 4 do E[300 + k] = { name = 'Apollyon Ahriman', kind = 'mob', x = k * 0.9 - 2.8, z = 2 + k % 3, hp = 100, sid = 0x1000000 + 300 + k, type = 2, tall = 2.3, wide = 1.4, claim = 0 }; DEB[E[300 + k].sid] = { { 2 }, { 44 } }; end DEB[2024] = { { 128, 130 } };
for i = 500, 1000, 5 do E[i] = { name = 'Far', kind = 'mob', x = 200, z = 200, hp = 100, sid = 0x1000000 + i, type = 2 }; end
step(200); on = true; for k in pairs(CALLS) do CALLS[k] = 0; end collectgarbage(); collectgarbage('stop'); local g = collectgarbage('count'); step(400); on = false; g = collectgarbage('count') - g;
local d = 0; for _, v in pairs(CALLS) do d = d + v; end
print(('a frame: %.0f reads of the game, %.0f ImGui (%.0f text widths), %.0f drawn (%.0f text), %.1f KB garbage'):format(n.game / 400, n.imgui / 400, (n.calc or 0) / 400, d / 400, CALLS.T / 400, g / 400));
