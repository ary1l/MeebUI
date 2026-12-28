-- the calm look: plain names while nothing goes on, everything at once in a fight or for who needs it, only the target's plate in towns
local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local NM = { 'Aldine', 'Bertrand', 'Coriel', 'Dovane', 'Esmeline', 'Farrow' };
for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; CAM.z = -14;
for k, v in ipairs({ { 0, 0 }, { -3, 1 }, { 3, 1 }, { -5, 4 }, { 5, 4 }, { 0, 6 } }) do E[1023 + k] = { name = NM[k], kind = 'pc', x = v[1], z = v[2], hp = 100, sid = 100 + k, status = 0 }; end
group({ 1024, 1025, 1026, 1027, 1028, 1029 });
for k = 1, 12 do E[1100 + k] = { name = 'Stranger' .. k, kind = 'pc', x = (k % 6) * 2.4 - 6, z = 3 + math.floor(k / 6) * 3, hp = 100, sid = 500 + k, status = 0 }; end
E[300] = { name = 'Shopkeeper', kind = 'npc', x = 7, z = 5, hp = 100, sid = 0x1000000 + 300 };
local function look() REC, CMDS = true, {}; step(1); REC = false; local o = { T = {}, n = 0, box = 0, pct = 0, yal = 0, chip = 0 };
    for _, c in ipairs(CMDS) do
        if (c[1] == 'T' and c[4] % 0x1000000 ~= 0) then o.T[#o.T + 1] = c[6]; if (c[6]:match('^%d+%%$')) then o.pct = o.pct + 1; end if (c[6]:match('^%d+%.%d$')) then o.yal = o.yal + 1; end if (c[6]:match('^%+%d')) then o.chip = o.chip + 1; end
        elseif (c[1] == 'R' or c[1] == 'RF') then o.box = o.box + 1; end end
    return o; end
local PR = {}; local pn = require('modules/platename'); local pd = pn.draw; pn.draw = function (dl, c, cx, y, col, s, a, ...) PR[s] = { col = col, a = a, cx = cx, y = y, f = FRAME }; return pd(dl, c, cx, y, col, s, a, ...); end
local function names() local n = 0; for k = 1, 6 do local p = PR[NM[k]]; if (p and p.f >= FRAME - 1) then n = n + 1; end end return n; end
local function calm(w) local o = look(); is(o.box == 0 and o.pct == 0 and o.yal == 0 and o.chip == 0, w .. ': calm, got ' .. ('box %d pct %d yalms %d chip %d'):format(o.box, o.pct, o.yal, o.chip)); is(names() == 6, w .. ': six names, got ' .. names()); return o; end
local function full(w, n) local o = look(); is(o.pct == n, w .. ': ' .. n .. ' full, got ' .. o.pct); return o; end
local function quiet() DEB = {}; TARGET = 0; for k = 1, 6 do E[1023 + k].hp, E[1023 + k].status = 100, 0; end for s in pairs(acts.list) do acts.list[s] = nil; end E[400] = nil; end
local function cast(k) acts.list[100 + k] = { kind = 'ma', name = 'Cure IV', state = 'go', t0 = NOW, len = 3 }; end
for _, z in ipairs({ 289, 230 }) do ZONE = z; local T = (z == 230) and 'town' or 'field'; local town = z == 230; quiet(); NOW = NOW + 30; step(130);
    calm(T);
    local up = 0; for k = 1, 600 do local o = look(); if (o.box > 0) then up = up + 1; end end is(up == 0, T .. ': no flicker in 600 frames');
    is(PR[NM[2]].col == pn.COL.party and PR[NM[1]].col == pn.COL.party, T .. ': the game\'s party colour');
    E[1025].hp = 80; step(2); if (town) then calm(T .. ' hurt'); else full(T .. ' hurt', 1); end E[1025].hp = 100; step(590); if (not town) then full(T .. ' healed 10 s ago', 1); end step(60); calm(T .. ' healed');
    cast(3); step(2); if (town) then calm(T .. ' cast'); else full(T .. ' cast', 1); end acts.list[103] = nil; step(660); calm(T .. ' after the cast');
    cast(1); step(2); if (town) then calm(T .. ' own cast'); else full(T .. ' own cast', 1); end acts.list[101] = nil; step(660);
    DEB[104] = { { 4 }, { 60 } }; step(20); if (town) then calm(T .. ' debuff'); else full(T .. ' debuff', 1); end DEB = {}; step(680); calm(T .. ' debuff gone');
    DEB[104] = { { 40 }, { 600 } }; step(20); calm(T .. ' only a buff'); DEB = {};
    TARGET = 1026; step(2); full(T .. ' party member targeted', 1); shot('t_' .. T); TARGET = 0; step(town and 30 or 660); calm(T .. ' target dropped');
    TARGET = 1024; step(2); full(T .. ' yourself targeted', 1); TARGET = 0; step(town and 30 or 660); calm(T .. ' yourself dropped');
    TARGET = 1103; step(20); local o = full(T .. ' a stranger targeted', 1); is(o.yal == 1, T .. ' a stranger\'s distance'); TARGET = 0; step(30); calm(T .. ' stranger dropped');
    TARGET = 300; step(20); o = look(); local got = false; for _, s in ipairs(o.T) do if (s == 'Shopkeeper') then got = true; end end is(o.box > 0 and o.yal == 1 and o.pct == 0 and PR.Shopkeeper ~= nil, T .. ' an NPC targeted'); TARGET = 0; step(30); calm(T .. ' NPC dropped');
    if (town) then shot('town'); end
end
ZONE = 289; quiet(); step(700); calm('before the pull');
-- a pull: claimed by the party
E[400] = { name = 'Crab', kind = 'mob', x = 2, z = 9, hp = 100, sid = 0x1000000 + 400, claim = 102, status = 1 }; local n = 0; repeat step(1); n = n + 1; until (look().pct >= 6 or n > 120); print('frames from claim to full: ' .. n * 2); is(n < 40, 'full soon after the claim');
step(300); E[400] = nil; step(400); full('6 s after the pull', 6); E[400] = { name = 'Crab', kind = 'mob', x = 2, z = 9, hp = 100, sid = 0x1000000 + 401, claim = 102, status = 1 }; local least = 9; for k = 1, 400 do least = math.min(least, look().pct); end is(least >= 6, 'stays full between pulls, least ' .. least);
E[400] = nil; step(700); calm('10 s after the last pull');
-- one of the party draws a weapon
E[1027].status = 1; step(2); full('one engaged', 6); E[1027].status = 0; step(560); full('9 s after', 6); step(80); calm('then calm');
-- all on one spot: names cover each other, no box ever
for k = 1, 6 do E[1023 + k].x, E[1023 + k].z = k * 0.05, k * 0.05; end step(300); local o = look(); print(('all on one spot: %d names, %d chips, boxes %d'):format(names(), o.chip, o.box)); is(o.pct == 0, 'stacked: no bars'); shot('stack');
-- in a town with a fight (Besieged)
for k, v in ipairs({ { 0, 0 }, { -3, 1 }, { 3, 1 }, { -5, 4 }, { 5, 4 }, { 0, 6 } }) do E[1023 + k].x, E[1023 + k].z = v[1], v[2]; end
ZONE = 48; step(200); E[1025].hp = 50; calm('Al Zahbi'); E[1024].status = 1; step(5); full('Besieged', 6);
-- alone: your name is white as the game has it
quiet(); ZONE = 230; group({ 1024 }); step(800); look(); is(PR[NM[1]].col == pn.COL.pc, 'alone: white');
-- the distance's colour
package.loaded['modules/bar'] = { range_color = function (_, s, i, d) RC = { s, i, d }; return (d > 22) and { 1, 0.2, 0.2, 1 } or { 0.2, 1, 0.2, 1 }; end };
group({ 1024, 1025, 1026, 1027, 1028, 1029 }); TARGET = 300; step(10); REC, CMDS = true, {}; step(1); REC = false; local c = nil; for _, m in ipairs(CMDS) do if (m[1] == 'T' and m[6]:match('^%d+%.%d$') and m[4] ~= 0xFF000000) then c = m[4]; end end
is(c == 0xFF33FF33 and RC[1] == 1024 and RC[2] == 300, 'distance colour near ' .. string.format('%x', c or 0)); E[300].z = 26; step(10); REC, CMDS = true, {}; step(1); REC = false; c = nil; for _, m in ipairs(CMDS) do if (m[1] == 'T' and m[6]:match('^%d+%.%d$')) then c = c or 0; if (m[4] % 0x1000000 == 0x3333FF) then c = 1; end end end is(c == 1, 'distance colour far');
print(ok .. ' checks passed, ' .. bad .. ' failed');
