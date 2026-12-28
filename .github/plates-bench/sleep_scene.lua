local ffi = require('ffi'); local bad, ok = 0, 0;
local function is(v, what) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. what); end end
package.loaded['modules/mobdebuff'], package.loaded['modules/action'], package.loaded['modules/plates'], package.loaded['modules/acts'] = nil, nil, nil, nil;
package.preload['modules/mobdebuff'], package.preload['modules/action'] = nil, nil;
ostime = 1000; os.time = function () return ostime + math.floor(NOW); end
local mm = AshitaCore:GetMemoryManager(); local gp = mm.GetPlayer;
mm.GetPlayer = function () local p = gp(); p.GetBuffs = function () return {}; end; p.GetJobPointsSpent = function () return 0; end; return p; end
local pt = mm:GetParty(); pt.GetMemberTP = function () return 0; end
local mob = require('modules/mobdebuff'); plates = require('modules/plates');
cfg = {}; for k, v in pairs(plates.defaults) do cfg[k] = v; end cfg.on, cfg.letters, cfg.apart = true, 'close', false; plates.set_cfg(cfg);
local seq = 0;
local function act(actor, cat, param, targets)
    local bits = {}; local function put(v, n) for i = 0, n - 1 do bits[#bits + 1] = math.floor(v / 2 ^ i) % 2; end end
    put(0, 40); put(actor, 32); put(#targets, 6); put(0, 4); put(cat, 4); put(param, 32); put(0, 32);
    for _, t in ipairs(targets) do put(t[1], 32); put(1, 4); put(0, 3); put(0, 2); put(0, 12); put(0, 10); put(t[3] or 0, 17); put(t[2], 10); put(0, 31); put(0, 1); put(0, 1); end
    seq = seq + 1; put(seq, 16);
    local n = math.ceil(#bits / 8); local b = ffi.new('uint8_t[?]', n); for i, v in ipairs(bits) do if (v == 1) then local o = math.floor((i - 1) / 8); b[o] = b[o] + 2 ^ ((i - 1) % 8); end end
    local e = { id = 0x028, size = n, data = ffi.string(b, n), data_raw = b }; mob.packet_in(e); plates.packet_in(e);
end
local function msg(target, param, m) local b = ffi.new('uint8_t[32]'); for i = 0, 3 do b[8 + i] = math.floor(target / 256 ^ i) % 256; end b[12] = param % 256; b[13] = math.floor(param / 256); b[24] = m % 256; b[25] = math.floor(m / 256); local e = { id = 0x029, size = 32, data = ffi.string(b, 32) }; mob.packet_in(e); end
local function look() REC, CMDS = true, {}; step(1); REC = false; local ic, tx = {}, {}; for _, c in ipairs(CMDS) do if (c[1] == 'I') then ic[c[6]] = (ic[c[6]] or 0) + 1; elseif (c[1] == 'T') then tx[c[6]] = (tx[c[6]] or 0) + 1; end end return ic, tx; end
local BRD, N = 2027, {};
local function scene()
    for i in pairs(E) do E[i] = nil; end mob.clear(); TARGET = 0; NOW = NOW + 60;
    for k = 0, 5 do E[1024 + k] = { name = 'Friend' .. k, kind = 'pc', x = -6 + k, z = -1, hp = 100, sid = 2024 + k }; end
    group({ 1024, 1025, 1026, 1027, 1028, 1029 });
    for k = 1, 6 do N[k] = 0x1000000 + 300 + k; E[300 + k] = { name = 'Apollyon ' .. ((k % 2 == 0) and 'Raptor' or 'Shadow Dragon'), kind = 'mob', x = (k - 3) * 1.7, z = 2 + k % 2, hp = 100, sid = N[k], type = 2, tall = 2.3, wide = 1.4, claim = (k > 4) and 0 or BRD }; end
    step(60);
end
-- Horde Lullaby II (377) on six, two of them claimed by nobody: "is asleep" for the first (236), 277 for the others
local function lullaby(all) local t = {}; for k = 1, all or 6 do t[k] = { N[k], (k == 1) and 236 or 277, 2 }; end act(BRD, 4, 377, t); end
scene(); lullaby(); step(60); local ic, tx = look();
is(ic[2] == 6, 'six icons: ' .. tostring(ic[2])); for k = 1, 6 do is(mob.has(N[k]) and mob.ours(N[k]), 'mob ' .. k); end shot('six');
step(40, 1); ic, tx = look(); is(ic[2] == 6, 'after 40 s, past the 20 s of a hit: ' .. tostring(ic[2]));
step(40, 1); ic, tx = look(); is(ic[2] == 6 and (tx['?'] or 0) >= 6, 'past the counted minute: still asleep, no time ' .. tostring(ic[2])); shot('late');
-- hit: awake; acts: awake; the game says so: awake; dies: gone
act(2024, 1, 0, { { N[1], 1, 500 } }); step(20); is(look()[2] == 5, 'hit');
act(N[2], 1, 0, { { 2024, 1, 50 } }); step(20); is(look()[2] == 4, 'it attacks');
msg(N[5], 2, 204); step(20); is(look()[2] == 3, 'no longer asleep'); msg(N[3], 0, 6); is(not mob.has(N[3]), 'dead');
act(2024, 1, 0, { { N[4], 1, 0 } }); step(20); is(mob.has(N[4]), 'a hit for 0 doesn\'t wake it');
step(400, 1); is(not mob.has(N[6]), 'not for ever');
-- its cast ends as it falls asleep, an attack already on its way
scene(); lullaby(); act(N[1], 8, 0x7073, { { 2024, 0, 0 } }); act(N[2], 1, 0, { { 2024, 1, 50 } }); is(mob.has(N[1]) and mob.has(N[2]), 'interrupted, or in the first second: still asleep');
-- resisted, completely resisted, no effect (asleep already)
scene(); act(BRD, 4, 377, { { N[1], 85, 2 }, { N[2], 284, 2 }, { N[3], 656, 2 }, { N[4], 283, 2 }, { N[5], 277, 2 } }); step(30);
is(not mob.has(N[1]) and not mob.has(N[2]) and not mob.has(N[3]), 'resisted'); is(mob.has(N[4]), 'no effect: asleep already'); is(mob.has(N[5]), 'landed');
act(BRD, 4, 377, { { N[5], 656, 2 } }); is(not mob.has(N[5]), 'completely resists: none on it');
-- Light Shot (131), damage and sleep in one breath
scene(); act(2026, 6, 131, { { N[1], 127, 2 } }); is(mob.has(N[1]), 'Light Shot'); act(2025, 3, 42, { { N[1], 185, 35590 } }); is(not mob.has(N[1]), 'a weapon skill wakes it');
-- a stranger's sleep: shown on a plate, not your fight
scene(); act(9999, 4, 377, { { N[5], 236, 2 } }); is(mob.has(N[5]) and not mob.ours(N[5]), 'a stranger\'s');
-- steps, Violent Flourish, a buff of the mob's own on one that isn't your target
scene(); act(2024, 14, 202, { { N[5], 520, 1 } }); local ids, t = mob.GetActiveDebuffs(N[5]); is(ids[1] == 391 and t[1] == 60, 'Box Step 1');
act(2024, 14, 202, { { N[5], 520, 7 } }); ids, t = mob.GetActiveDebuffs(N[5]); is(#ids == 1 and ids[1] == 395 and t[1] == 90, 'Box Step 7: the highest icon, 30 s more'); msg(N[5], 391, 206); is(not mob.has(N[5]), 'worn off');
act(2024, 14, 207, { { N[1], 522, 90 } }); ids = mob.GetActiveDebuffs(N[1]); is(ids[1] == 10, 'Violent Flourish');
act(N[2], 11, 500, { { N[2], 186, 37 } }); step(30); is(look()[37] == 1, 'Stoneskin on a mob that isn\'t targeted');
act(2028, 4, 25, { { N[6], 252, 20 } }); step(60); ic = look(); TARGET = 302; step(60); is(look()[37] == 1, 'dimmed or not');
TARGET = 301; lullaby(); step(60); ic = look(); is(ic[2] == 6, 'all six with one targeted: ' .. tostring(ic[2])); shot('dim');
print(ok .. ' checks passed, ' .. bad .. ' failed');
