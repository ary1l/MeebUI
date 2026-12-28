-- names past the limit: every enemy has a plate or a small name, none lies on the target's plate, and the choice is steady
dofile('pull.lua'); local bad, ok = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
for _, k in ipairs({ 14, 18, 24, 30 }) do cfg.max = 12; pull(k); for j = 2, k do DEB[0x1000000 + 400 + j] = { { 2 }, { 56 } }; end step(60);
    local hid = 0; for j = 1, k do if (FLAGS2[400 + j] == 8) then hid = hid + 1; end end is(hid == k, k .. ': the game still draws ' .. (k - hid));
    
    local last, moves = {}, 0; for f = 1, 120 do REC, CMDS = true, {}; step(1); REC = false; local at = #CMDS; for q, c in ipairs(CMDS) do if (c[1] == 'T' and c[6] == 'Apollyon Imp' ) then at = q; end end is(at > #CMDS - 95, 'the target last'); end end
-- one that casts gets a plate, one out of range of settings only a small name when it lies on the target's plate
cfg.show = 'engaged'; cfg.max = 12; pull(4); for j = 2, 4 do E[400 + j].claim = 0; end E[401].x = 5; E[402].x, E[402].z = E[401].x, E[401].z; E[403].x = 14; step(60); is(FLAGS2[402] == 8, 'the name on your target is taken'); is((FLAGS2[403] or 0) == 0, 'the one far off is the game\'s'); 
TARGET = 0; step(90); is(FLAGS2[402] == 0, 'and it is the game\'s again'); print(ok .. ' checks passed, ' .. bad .. ' failed');
-- a chest: the game shows no name over it (its bit is set and not ours); as the target it has one with its distance, and the target bar stays away only then
bad, ok = 0, 0; cfg.max = 18; pull(2); E[401], E[402] = nil, nil; E[600] = { name = 'Treasure Chest', kind = 'npc', x = 1, z = 4, hp = 100, sid = 0x1000600, type = 2, tall = 1 }; FLAGS2[600] = 8; TARGET = 600; step(60);
local function said(w) REC, CMDS = true, {}; step(1); REC = false; for _, c in ipairs(CMDS) do if (c[1] == 'T' and c[6] == w) then return true; end end return false; end
is(said('Treasure Chest'), 'the chest has a name'); is(said(('%.1f'):format(math.sqrt(ent and 0 or (E[600].x - E[SELF].x) ^ 2 + (E[600].z - E[SELF].z) ^ 2))), 'and its distance'); local function ask(id, n) local v; for k = 1, n do step(1); v = plates.shows(id); end return v; end is(ask(0x1000600, 3), 'in view'); is(FLAGS2[600] == 8, 'its bit is left alone');
E[600].name = ''; is(not ask(0x1000600, 200), 'nothing drawn: the target bar comes'); shot('chest'); E[600].name = 'Treasure Chest'; is(ask(0x1000600, 200), 'back'); cfg.npcs = 'off'; is(not ask(0x1000600, 40), 'no plates for NPCs: the bar'); cfg.npcs = 'target'; step(30); shot('chest');
TARGET = 401; E[401] = { name = 'Apollyon Imp', kind = 'mob', x = 1, z = 3, hp = 50, sid = 0x1000401, type = 2, tall = 1.6, claim = 2024 }; is(ask(0x1000401, 60), 'an enemy'); E[401].hp = 0; is(not ask(0x1000401, 60), 'dead: no plate');
print(ok .. ' checks passed, ' .. bad .. ' failed');
