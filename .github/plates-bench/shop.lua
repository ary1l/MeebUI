-- the word Bazaar: party, target, none at the game's own names (the game has its bag there), the folded list, small names, windows; no plate moves for it, no picture
local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local function look() REC, CMDS = true, {}; step(1); REC = false; local o = { w = {}, img = 0, pos = {} };
    for _, c in ipairs(CMDS) do if (c[1] == 'T' and c[6] == 'Bazaar' and c[4] % 0x1000000 ~= 0) then o.w[#o.w + 1] = c; elseif (c[1] == 'I') then o.img = o.img + 1; elseif (c[1] == 'RF' or c[1] == 'R') then o.pos[#o.pos + 1] = ('%.0f,%.0f'):format(c[2], c[3]); end end
    o.n, o.at = #o.w, table.concat(o.pos, ' '); return o; end
local NM = { 'Aldine', 'Bertrand', 'Coriel', 'Dovane', 'Esmeline', 'Farrow' };
for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; CAM.z = -14; cfg.look = 'small'; cfg.letters = 'close';
for k, v in ipairs({ { 0, 0 }, { -3, 1 }, { 3, 1 }, { -5, 4 }, { 5, 4 }, { 0, 6 } }) do E[1023 + k] = { name = NM[k], kind = 'pc', x = v[1], z = v[2], hp = 100, sid = 100 + k, status = 0 }; end
group({ 1024, 1025, 1026, 1027, 1028, 1029 });
for _, z in ipairs({ 289, 230 }) do ZONE = z; BAZ = {}; NOW = NOW + 30; step(200);
    local a = look(); is(a.n == 0, z .. ' none');
    BAZ[1026] = true; step(60); local b = look(); is(b.n == 1, z .. ' party, calm: ' .. b.n);
    TARGET = 1026; step(60); b = look(); is(b.n == 1, z .. ' targeted: ' .. b.n); is(b.img == 0, 'no picture'); shot('party' .. z);
    BAZ[1026] = nil; step(60); a = look(); is(a.n == 0, z .. ' gone at once'); is(a.at == b.at, z .. ' nothing moved'); TARGET = 0; step(60);
    if (z == 289) then E[400] = { name = 'Crab', kind = 'mob', x = 2, z = 9, hp = 60, sid = 0x1000190, claim = 102, status = 1 }; E[1024].status = 1; TARGET = 400; step(700); a = look();
        BAZ[1026], BAZ[1028] = true, true; step(60); b = look(); is(b.n == 2, 'in a fight: ' .. b.n); is(a.at == b.at, 'fight: nothing moved'); shot('fight'); E[400] = nil; E[1024].status = 0; TARGET = 0; BAZ = {}; step(700); end
end
-- strangers
for k = 1, 30 do E[1100 + k] = { name = 'Stranger' .. k, kind = 'pc', x = ((k * 7) % 19) - 9, z = 3 + (k * 5) % 17, hp = 100, sid = 500 + k, status = 0 }; if (k % 2 == 0) then BAZ[1100 + k] = true; end end
CALLS = {}; step(120); local s = look(); print('strangers with a bazaar 15, words ' .. s.n); is(s.n == 0, 'strangers: the game\'s names, no word'); is((FLAGS2[1102] or 0) == 0, 'the game keeps their names');
for a1 = 1, s.n do for b1 = a1 + 1, s.n do local p, q = s.w[a1], s.w[b1]; is(math.abs(p[2] - q[2]) > 25 or math.abs(p[3] - q[3]) > 9, 'words apart'); end end
TARGET = 1104; step(60); local t = look(); is(t.n >= 1, 'a stranger targeted (near ones have our small names then)'); TARGET = 0;
MW = { { 0, 0, 0.6, 1 }, { 0.6, 0, 0.4, 0.6 }, { 0.6, 0.6, 0.4, 0.4 } }; step(30); is(look().n == 0, 'under windows'); MW = {}; step(30);
cfg.players = 'off'; TARGET = 0; BAZ[1026] = true; step(120); is(look().n == 1, 'players off: only the party member with a plate: ' .. look().n);
cfg.party = 'hurt'; step(200); is(look().n == 0, 'party with the game\'s names: no word'); E[1026].hp = 50; step(120); is(look().n == 1, 'hurt, with a plate: the word'); E[1026].hp = 100; step(900); is(look().n == 0, 'cured: none again'); cfg.party = 'always'; step(200); cfg.players = 'group';
cfg.name = false; step(120); is(look().n == 0, 'all names the game\'s: no word'); cfg.name = true; step(60);
cfg.players = 'all'; step(200); s = look(); print('all with plates: words ' .. s.n .. ', small names and folds'); is(s.n >= 5, 'everybody a plate'); shot('all'); cfg.players = 'group'; step(200);
cfg.bazaar = false; step(60); is(look().n == 0, 'option off'); cfg.bazaar = true;
-- linkshell from memory
cfg.linkshell = true; LSH[1025] = 0x00FF5F0F; step(60); local pn = require('modules/platename'); local m = pn.look(cfg, AshitaCore:GetMemoryManager():GetEntity(), 1025, 102); is(m.ls and m.rgb == 0x0F5FFF, 'linkshell and its colour'); cfg.linkshell = false;
print(ok .. ' checks passed, ' .. bad .. ' failed');
