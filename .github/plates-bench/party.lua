-- who of your group has a plate: always, hurt or targeted, only the target, off; everyone else keeps the game's own name, untouched
local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local P = require('modules/plates'); local c = require('modules/platecrowd'); local pl, HAS = c.place, {}; c.place = function (Q, n, ...) pl(Q, n, ...); HAS = {}; for k = 1, n do HAS[Q[k].i] = Q[k].r; end end
local function touched(i) return bit.band(FLAGS2[i] or 0, 8) ~= 0; end
local NM = { 'Aldine', 'Bertrand', 'Coriel', 'Dovane', 'Esmeline', 'Farrow', 'Gorm', 'Hild' };
MW, GW = {}, {};
local function scene(mode, kind) for i in pairs(E) do E[i] = nil; end DEB = {}; TARGET = 0; ZONE = 289; CAM.z, CAM.y, CAM.yaw = -14, 5, 0; HAS = {}; NOW = NOW + 60; cfg.party = mode; cfg.players, cfg.pals = 'target', 'target';
    IX = {}; for k = 1, 6 do local ix = (kind == 'pal' and k > 1) and 1800 + k or 1023 + k; IX[k] = ix; E[ix] = { owner = ix > 1800 and 1024 or 0, name = NM[k], kind = (kind == 'pal' and k > 1) and 'pal' or 'pc', x = (k == 1) and 0 or ({ 0, -9, -5, 5, 9, 12 })[k], z = (k == 1) and 0 or 6, hp = 100, sid = 100 + k, status = 1 }; end
    group({ IX[1], IX[2], IX[3], IX[4], IX[5], IX[6] }); E[1050] = { name = 'Stranger', kind = 'pc', x = 2, z = 3, hp = 40, sid = 700, status = 0 };
    E[401] = { name = 'Crab', kind = 'mob', x = 0, z = 12, hp = 73, sid = 0x1000191, claim = 101, status = 1 }; TARGET = 401; step(400); end
local function who() step(1); local t = {}; for n = 2, 6 do local k = IX[n]; if (HAS[k]) then t[#t + 1] = 1023 + n; is(touched(k), k .. ' has a plate: its game name is off'); else is(not touched(k), k .. ' has none: its game name is on'); end end return table.concat(t, ' '); end
for _, kind in ipairs({ 'pc', 'pal' }) do local w = kind .. ': ';
    scene('always', kind); is(who() == '1025 1026 1027 1028 1029', w .. 'always: ' .. who());
    scene('target', kind); is(who() == '', w .. 'target, none: ' .. who()); is(HAS[1024] and HAS[401], w .. 'you and the enemy have one'); is(not HAS[1050] and not touched(1050), 'the stranger');
    TARGET = IX[5]; step(3); is(who() == '1028', w .. 'targeted, at once: ' .. who()); is(HAS[IX[5]].hpp == 100, 'with its HP'); TARGET = 401; step(3); is(who() == '', w .. 'gone at once: ' .. who());
    E[IX[4]].hp = 20; step(120); is(who() == '', w .. 'target only: hurt has none');
    scene('hurt', kind); is(who() == '', w .. 'hurt, nobody is: ' .. who()); TARGET = IX[3]; step(3); is(who() == '1026', w .. 'hurt, targeted: ' .. who()); TARGET = 401; step(60);
    E[IX[4]].hp = 80; step(90); is(who() == '', w .. '80 % isn\'t hurt'); E[IX[4]].hp = 74; step(60); is(who() == '1027', w .. '74 %: ' .. who());
    local ch, was = 0, true; for k = 1, 900 do if (k % 45 == 0) then E[IX[4]].hp = (E[IX[4]].hp < 76) and 83 or 70; end step(1); local h = HAS[IX[4]] ~= nil; if (h ~= was) then ch = ch + 1; end was = h; end is(ch == 0, w .. 'cured and hit, no blinking: ' .. ch);
    E[IX[4]].hp = 85; step(60); is(who() == '', w .. '85 %: gone'); E[IX[4]].hp = 76; step(60); is(who() == '', w .. '76 % after that: none');
    E[IX[4]].hp = 30; step(60); E[IX[4]].hp = 0; step(60); is(who() == '', w .. 'dead: the game\'s name'); E[IX[4]].hp = 100;
    E[IX[5]].hp = 50; step(60); ZONE = 230; step(700); print(w .. 'hurt in town: plates ' .. who()); ZONE = 289;
    scene('off', kind); TARGET = IX[5]; step(60); is(who() == '', w .. 'off, even targeted: ' .. who());
end
scene('target', 'pc'); cfg.players = 'all'; step(100); is(HAS[1050] and who() == '', 'others all, party on target'); cfg.players = 'target';
-- switching the choice while it runs
scene('always', 'pc'); cfg.party = 'target'; step(60); is(who() == '', 'switched over: ' .. who()); cfg.party = 'always'; step(60); is(who() == '1025 1026 1027 1028 1029', 'and back');
-- saved settings from before
local function saved(t) local v = {}; for k, d in pairs(P.defaults) do v[k] = d; end for k, d in pairs(t) do v[k] = d; end P.set_cfg(v); return v.party .. ' ' .. v.players .. ' ' .. v.pals .. ' ' .. v.rev; end
for _, v in ipairs({ { { rev = 3, players = 'group', pals = 'group' }, 'hurt target target 4' }, { { rev = 3, players = 'off', pals = 'group' }, 'off off target 4' }, { { rev = 3, players = 'target', pals = 'off' }, 'target target off 4' }, { { rev = 3, players = 'all', pals = 'all' }, 'always all all 4' },
    { { rev = 4, party = 'always', players = 'off' }, 'always off target 4' }, { {}, 'hurt target target 4' }, { { rev = 1, players = 'group', pals = 'group' }, 'hurt target target 4' } }) do local g = saved(v[1]); is(g == v[2], 'saved: ' .. g .. ' for ' .. v[2]); end
P.set_cfg(cfg); for _, a in ipairs({ 'always', 'hurt', 'target', 'off' }) do is(P.command('party', a):find('party plates', 1, true) and cfg.party == a, 'command ' .. a); end is(P.command('party'):find('always | hurt', 1, true), 'command alone');
print(ok .. ' checks passed, ' .. bad .. ' failed');
