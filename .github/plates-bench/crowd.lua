-- scenes: same spot; a diagonal line; wights in a pack; a loose party
local N = { 'Bastien', 'Colwin', 'Tamsin', 'Marigold', 'Faren', 'Jirachi' };
local function pc(i, x, z, hp) E[i] = { name = N[i - 1024 + 1], kind = 'pc', x = x, z = z, hp = hp or 90, sid = 1000 + i }; end
local function reset() for i in pairs(E) do E[i] = nil; end; TARGET = 0; end
local function party(pos)
    local t = {}; for k = 1, #pos do pc(1023 + k, pos[k][1], pos[k][2], 100 - k * 3); t[k] = 1023 + k; end
    group(t);
end
local function mob(i, name, x, z, o) E[i] = { name = name, kind = 'mob', x = x, z = z, hp = 64, sid = 0x1000000 + i, type = 2, tall = 2.3, wide = 1.4, claim = 2024 }; for k, v in pairs(o or {}) do E[i][k] = v; end end
SCENES = {
 spot = function () party({ {0,0},{0.2,0.1},{-0.15,0.2},{0.1,-0.1},{0.05,0.3},{-0.1,0.05} }); mob(300, 'Apollyon Skeleton', 0.2, 1.8); TARGET = 300; DEB[E[300].sid] = { { 134 }, { 173 } }; end,
 diag = function () party({ {-0.9,-0.6},{0.55,0.65},{0.5,1.3},{0.1,0.6},{0.7,2.0},{0,0.1} }); E[1800] = { name = 'Luopan', kind = 'pal', x = 1.2, z = 2.5, hp = 80, sid = 0x1000000 + 1800, type = 2, tall = 2.6 }; E[1027].pet = 1800; end,
 loose = function () party({ {-2,0},{-1.2,0.1},{0.6,0.2},{-1,0.9},{0.8,1.4},{2.2,-0.3} }); end,
 pack = function () party({ {-4,-2},{-4.5,-2.4} }); for k = 1, 6 do mob(300 + k, 'Apollyon Wight', (k * 0.77) % 1.6 - 0.5, (k * 1.31) % 1.8); DEB[E[300 + k].sid] = { { 2, 13 }, { 53 + k, 97 } }; end end,
};
for _, s in ipairs({ 'spot', 'diag', 'loose', 'pack' }) do
    reset(); DEB = {}; NOW = NOW + 30; SCENES[s](); step(90); shot(s);
end
