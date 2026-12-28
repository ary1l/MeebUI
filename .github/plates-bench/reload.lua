-- names after a reload, a login, a zone change: never blank for you or your party
local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local pn, PR = require('modules/platename'), {}; local pd = pn.draw; pn.draw = function (dl, c, cx, y, col, n, a, ...) if ((a or 1) > 0.5) then PR[n] = FRAME; end return pd(dl, c, cx, y, col, n, a, ...); end
local function has(n) step(1); return PR[n] == FRAME; end
cfg.look, cfg.letters = 'small', 'close'; for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; CAM.z = -14;
local function man(i, n, x, z) E[i] = { name = n, kind = 'pc', x = x, z = z, hp = 100, sid = 100 + i, status = 0 }; end
E[300] = { name = 'Shopkeeper', kind = 'npc', x = 7, z = 5, hp = 100, sid = 0x1000000 + 300 };
for _, z in ipairs({ 230, 289 }) do for _, solo in ipairs({ true, false }) do for _, how in ipairs({ 'stale bit', 'no name yet', 'both' }) do
    local w = ('%s %s %s'):format(z == 230 and 'town' or 'field', solo and 'alone' or 'party', how); ZONE = z;
    plates.set_cfg(cfg); for i in pairs(FLAGS2) do FLAGS2[i] = nil; end NOW = NOW + 30;
    man(1030, 'Aldine', 0, 0); if (not solo) then man(1031, 'Bertrand', 3, 1); else E[1031] = nil; end group(solo and { 1030 } or { 1030, 1031 });
    if (how ~= 'no name yet') then FLAGS2[1030], FLAGS2[1031] = 8, 8; end
    if (how ~= 'stale bit') then E[1030].name = ''; if (E[1031]) then E[1031].name = ''; end end
    step(90); E[1030].name = 'Aldine'; if (E[1031]) then E[1031].name = 'Bertrand'; end step(40);
    is(has('Aldine'), w .. ': plain name'); if (not solo) then is(has('Bertrand'), w .. ': party name'); end
    TARGET = 1030; step(30); is(has('Aldine'), w .. ': yourself targeted'); TARGET = 300; step(30); is(has('Aldine') and has('Shopkeeper'), w .. ': an NPC targeted'); TARGET = 0; step(30);
end end end
-- another zone: other index, the name comes late
local was = E[1030]; E[1030] = nil; man(1100, '', 0, 0); group({ 1100 }); step(60); E[1100].name = 'Aldine'; step(40); is(has('Aldine'), 'zoned'); is((FLAGS2[1030] or 0) == 0, 'the old place given back');
-- an NPC the game leaves nameless stays so
FLAGS2[300] = 8; plates.set_cfg(cfg); cfg.npcs = 'all'; step(200); is(not has('Shopkeeper'), 'a hidden NPC stays hidden'); cfg.npcs = 'target'; FLAGS2[300] = 0;
-- MeebUI ends: a frame drawn after it takes nothing
if (plates.close) then plates.close(); step(5); is((FLAGS2[1100] or 0) == 0, 'given back at the end, for good'); end
print(ok .. ' checks passed, ' .. bad .. ' failed');
