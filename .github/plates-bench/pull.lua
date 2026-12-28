-- the dev's big pull (12-27, 13:37): party of 6 on one spot, up to 18 enemies on top of them, most of them slept at once. What a frame costs, average and longest, and pictures
local ent = AshitaCore:GetMemoryManager():GetEntity(); local n, on = 0, false;
CMDS = {}; local GAMEN = true;
dofile('crowd.lua');
cfg.look, cfg.letters, cfg.outline, cfg.name_col = 'small', 'close', 'thin', 'meeb'; cfg.show, cfg.mob_bar = 'all', 'all'; cfg.icons = 'beside';
for k, f in pairs(ent) do ent[k] = function (...) n = n + 1; return f(...); end end
for k, f in pairs({ head_at = 14, size_of = 28, top_at = 6 }) do local g = RING[k]; RING[k] = function (...) n = n + f; return g(...); end end
for _, k in ipairs({ 'CalcTextSize', 'GetFontSize', 'PushFont', 'PopFont', 'GetIO', 'GetFont', 'GetStyle' }) do local f = imgui[k]; imgui[k] = function (...) n = n + 1; return f(...); end end
local NM = { 'Apollyon Demon', 'Apollyon Imp', 'Apollyon Cyhiraeth', "Demon's Elemental" };
function pull(k)
    for i in pairs(E) do E[i] = nil; end DEB = {}; NOW = NOW + 30; SCENES.spot(); E[300] = nil;
    math.randomseed(5);
    for j = 1, k do local far = j > 12; local a = j * 2.4; local d = far and 5 + j % 4 or 1 + (j % 5) * 0.45;
        E[400 + j] = { name = NM[j % 4 + 1], kind = 'mob', x = math.cos(a) * d, z = math.sin(a) * d * 0.7 + 0.8, hp = 100 - j % 3, sid = 0x1000000 + 400 + j, type = 2, tall = (j % 4 == 1) and 1.6 or 2.3, wide = 1.4, claim = (j % 3 == 0) and 0 or 2024 }; end
    for i = 500, 1000, 5 do E[i] = { name = 'Far', kind = 'mob', x = 200, z = 200, hp = 100, sid = 0x1000000 + i, type = 2 }; end
    TARGET = 401; step(150);
end
local function calls() local d = 0; for _, v in pairs(CALLS) do d = d + v; end return d; end
function run(tag, k, most, sleepers)
    cfg.max = most; pull(k); collectgarbage(); collectgarbage();
    local sum, top, frames, all = 0, 0, 0, {};
    local function part(t, f) for x = 1, t do if (f) then f(x); end for q in pairs(CALLS) do CALLS[q] = 0; end n = 0; step(1); local c = n + calls(); sum, frames = sum + c, frames + 1; if (c > top) then top = c; end all[frames] = c; end end
    part(120);
    if (sleepers ~= false) then for j = 2, k do DEB[0x1000000 + 400 + j] = { { 2 }, { 56 } }; end end   -- (the lullaby lands on all of them in one frame)
    part(240);
    table.sort(all);
    print(('%-26s average %4.0f calls, longest %4.0f, 99%% under %4.0f | Lua %s'):format(tag, sum / frames, top, all[math.floor(frames * 0.99)], plates.cost_line():match(', ([%d%.]+ ms.-)%.$')));
end
