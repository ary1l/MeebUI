dofile('crowd.lua');
local bad, ok = 0, 0;
local function is(v, what) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. what); end end
local function clean() for i in pairs(E) do E[i] = nil; end for i in pairs(FLAGS2) do FLAGS2[i] = nil; end TARGET = 0; DEB = {}; acts.list = {}; PARTY = {}; NOW = NOW + 30; step(1); NOW = NOW + 30; end
local function texts() REC, CMDS = true, {}; step(1); REC = false; local t = {}; for _, c in ipairs(CMDS) do if (c[1] == 'T') then t[#t + 1] = c[6]; end end return table.concat(t, ' '); end
local function bars() local n = 0; REC, CMDS = true, {}; step(1); REC = false; for _, c in ipairs(CMDS) do if (c[1] == 'PF') then end end return CMDS; end
cfg.letters = 'close';   -- whole names as one text
-- luopans
clean(); SCENES.diag(); step(60);
is(not texts():find('Luopan'), 'others\' luopan has no plate');
is((FLAGS2[1800] or 0) == 0, 'its name flag is left alone');
TARGET = 1800; step(20); is(texts():find('Luopan'), 'but as the target it has'); TARGET = 0;
cfg.luopans = true; step(30); is(texts():find('Luopan'), 'opt in shows it'); cfg.luopans = false; step(30);
is(not texts():find('Luopan'), 'off again'); is((FLAGS2[1800] or 0) == 0, 'flag given back');
E[1024].pet = 1800; E[1027].pet = nil; E[1800].x = 4; step(90); local t = texts();
is(t:find('Luopan'), 'your own shows'); E[1800].x, E[1800].z = 4, 2; E[1800].hp = 77; step(330); is(texts():find('77%%'), 'with its HP, not targeted');
cfg.pet_bar = 'off'; step(5); is(not texts():find('77%%'), 'pet bar off'); cfg.pet_bar = 'target';
-- a dead enemy
clean(); SCENES.pack(); step(90); is(FLAGS2[301] == 8, 'enemy name hidden'); E[301].hp = 0; step(60);
is(FLAGS2[301] == 8, 'still hidden dead'); E[301].gone = true; step(3); is(FLAGS2[301] == 0, 'given back when gone');
E[302].hp = 0; step(30); E[302].hp = 100; E[302].claim = 0; step(30); is(FLAGS2[302] == 0 or texts():find('Wight'), 'up again');
plates.restore(); for i, v in pairs(FLAGS2) do is(v == 0, 'restore ' .. i); end
-- a KO'd friend keeps the game's name
clean(); SCENES.loose(); step(60); is(FLAGS2[1026] == 8, 'friend'); E[1026].hp = 0; step(3); is(FLAGS2[1026] == 0, 'KO: the game\'s name');
-- actions
cfg.apart = false; clean(); SCENES.loose(); step(60);
local function act(i, kind, name, st, len) acts.list[E[i].sid] = { kind = kind, name = name, state = st, t0 = NOW, len = len, t_end = (st ~= 'go') and NOW or nil }; end
act(1025, 'ma', 'Cure IV', 'go', 2); act(1024, 'ma', 'Mine', 'go', 2); act(1026, 'ja', 'Attack', 'ok'); act(1027, 'ja', 'Majesty', 'ok');
t = texts(); is(t:find('Cure IV') and t:find('Majesty'), 'party action'); is(not t:find('Mine') and not t:find('Attack'), 'not yours, no plain attack');
acts.list[E[1025].sid].state, acts.list[E[1025].sid].t_end = 'ok', NOW; step(50); t = texts(); is(not t:find('Cure IV') and t:find('Majesty'), 'spell gone 0.8 s after'); step(60); is(not texts():find('Majesty'), 'ability gone after 1.6 s');
cfg.pc_act = false; act(1025, 'ma', 'Cure IV', 'go', 2); is(not texts():find('Cure IV'), 'switched off'); cfg.pc_act = true;
-- game windows: the whole name counts
clean(); party = nil; SCENES.pack(); step(60); GW = { { 'x', 0.62, 0.0, 0.70, 1 } }; step(20); GW = {}; step(5);
-- every setting, crowded, no errors
math.randomseed(1);
local OPT = { show = { 'target', 'engaged', 'all' }, players = { 'off', 'target', 'group', 'all' }, pals = { 'off', 'group', 'all' }, npcs = { 'off', 'target', 'all' }, mob_bar = { 'target', 'engaged', 'all', 'off' }, pc_bar = { 'always', 'hurt', 'off' },
  look = { 'game', 'small' }, letters = { 'wide', 'close' }, outline = { 'thin', 'thick' }, name_col = { 'game', 'meeb' }, icons = { 'beside', 'above', 'under' }, side = { 'above', 'under' }, size = { 50, 100, 200 }, width = { 50, 96, 240 }, max = { 1, 12, 30 }, rows = { 1, 3 }, per_row = { 1, 4, 8 } };
local BOOL = { 'bar_all', 'you', 'marks', 'apart', 'pct', 'debuffs', 'buffs', 'times', 'act', 'edge', 'dist', 'name', 'by_size', 'luopans', 'pc_act', 'bazaar', 'linkshell', 'stars' };
local theme = require('modules/theme');
for round = 1, 400 do
  for k, v in pairs(OPT) do cfg[k] = v[math.random(#v)]; end for _, k in ipairs(BOOL) do cfg[k] = math.random() < 0.6; end
  theme.set_ui_scale(({ 0.7, 1, 1.6 })[math.random(3)]);
  if (round % 10 == 1) then clean(); SCENES[({ 'spot', 'diag', 'loose', 'pack' })[math.random(4)]](); for j = 1, 14 do E[1100 + j] = { name = 'Stranger' .. j, kind = math.random() < 0.5 and 'pc' or 'npc', x = math.random() * 3 - 1.5, z = math.random() * 3, hp = math.random(0, 100), sid = 5000 + j }; end end
  if (math.random() < 0.3) then plates.command('demo'); end
  for i, e in pairs(E) do if (math.random() < 0.3) then act(i, ({ 'ma', 'ws', 'ja', 'item' })[math.random(4)], 'Some Action', ({ 'go', 'ok', 'stop' })[math.random(3)], 2); end end
  TARGET = ({ 0, 300, 1025, 1024, 1800, 301 })[math.random(6)]; if (E[TARGET] == nil) then TARGET = 0; end
  local s, err = pcall(step, 12, 1 / 30, function () for _, e in pairs(E) do e.x = e.x + math.random() * 0.2 - 0.1; end end);
  is(s, 'round ' .. round .. ': ' .. tostring(err)); is(#STACK == 0 and FONT == BASE, 'font stack'); STACK, FONT = {}, BASE; if (bad > 5) then break; end
end
print(ok .. ' checks passed, ' .. bad .. ' failed');
bad, ok = 0, 0;
-- the target bar only while the plate is out of view
for k, v in pairs(plates.defaults) do cfg[k] = v; end cfg.on = true; require('modules/theme').set_ui_scale(1);
if (plates.command('demo'):find('on every')) then plates.command('demo'); end
clean(); SCENES.spot(); TARGET = 300; local sid = E[300].sid; step(130);
local function ask(id, n) local v; for k = 1, n do step(1); v = plates.shows(id); end return v; end   -- (the bar asks each frame)
is(ask(sid, 5), 'in view'); is(ask(5, 5), 'someone else: not at once'); is(not ask(5, 40), 'someone else');
is(ask(sid, 5), 'your target again'); CAM.yaw = 2.5; is(ask(sid, 20), 'not at once'); is(not ask(sid, 20), 'behind you'); CAM.yaw = 0; is(ask(sid, 2), 'back at once');
local flips, was = 0, true; step(600, 1 / 60, function (k) CAM.yaw = 0.62 + math.sin(k / 6) * 0.02; local v = plates.shows(sid); if (v ~= was) then flips = flips + 1; was = v; end end); is(flips <= 2, 'edge: ' .. flips .. ' changes'); CAM.yaw = 0;
TARGET = 0; is(not ask(sid, 60), 'no target'); cfg.on = false; is(not plates.shows(sid), 'plates off'); cfg.on = true;
-- settings saved before
local old = { on = true, mob_bar = 'target', icons = 'above' }; plates.set_cfg(old); is(old.mob_bar == 'engaged' and old.icons == 'beside', 'old defaults move over'); old.mob_bar = 'target'; plates.set_cfg(old); is(old.mob_bar == 'target', 'a later pick stays');
print(ok .. ' checks passed, ' .. bad .. ' failed');

bad, ok = 0, 0;
-- marks and stars, from made-up packets (offsets: XiPackets 0x000D, 0x0037)
local ffi = require('ffi');
local function pkt(id, len, set) local b = ffi.new('uint8_t[?]', len); for o, v in pairs(set) do b[o] = v; end return { id = id, size = len, data = ffi.string(b, len), data_modified_raw = b }; end
local function pc_pkt(sid, ls, bag, stars) return pkt(0x00D, 0x60, { [4] = sid % 256, [5] = math.floor(sid / 256), [0x0A] = 4, [0x22] = ls and 2 or 0, [0x23] = bag and 0x80 or 0, [0x24] = 250, [0x25] = 90, [0x26] = 60, [0x33] = (stars and 0x40 or 0) + 1 }); end
local pn = require('modules/platename');
plates.set_cfg(cfg);
local e = pc_pkt(2001, true, false, true); plates.packet_in(e); local m = pn.look(cfg, AshitaCore:GetMemoryManager():GetEntity(), 0, 2001);
is(m and m.stars == true and not m.shop, 'stars read'); is(e.data_modified_raw[0x33] == 1, 'the game\'s stars off, the rest kept');
cfg.stars = true; e = pc_pkt(2002, false, true, true); plates.packet_in(e); is(pn.look(cfg, AshitaCore:GetMemoryManager():GetEntity(), 0, 2002).stars and e.data_modified_raw[0x33] == 0x41, 'bazaar read, stars kept'); cfg.stars = false;
e = pkt(0x037, 0x60, { [0x24] = 0xD1, [0x25] = 7, [0x2B] = 2, [0x2F] = 0x20, [0x58] = 0x80 + 3 }); plates.packet_in(e); is(pn.look(cfg, AshitaCore:GetMemoryManager():GetEntity(), 0, 2001).stars and e.data_modified_raw[0x58] == 3, 'yourself');
print(ok .. ' checks passed, ' .. bad .. ' failed');
bad, ok = 0, 0;
-- game names under a MeebUI window
cfg.x = 1; for k, v in pairs(plates.defaults) do cfg[k] = v; end cfg.on, cfg.letters = true, 'close'; clean(); SCENES.pack(); for k = 1, 6 do E[300 + k].claim = 0; end step(120);
is((FLAGS2[301] or 0) == 0, 'no plate: the game\'s name'); MW = { { 0.4, 0.2, 0.3, 0.6 } }; step(12); is(FLAGS2[301] == 8, 'hidden under a window');
E[303].hp = 0; step(12); is(FLAGS2[303] == 8, 'a dead one too'); MW = {}; step(12); is(FLAGS2[301] == 0, 'back when it closes');
E[301].claim = 2024; step(120); is(FLAGS2[301] == 8, 'plate'); MW = { { 0.4, 0.2, 0.3, 0.6 } }; step(12); is(FLAGS2[301] == 8 and not texts():find('Wight'), 'under a window: neither name'); MW = {}; step(20); is(texts():find('Wight'), 'plate back');
plates.command('off'); is(FLAGS2[301] == 0, 'off gives all back'); plates.command('on'); 
print(ok .. ' checks passed, ' .. bad .. ' failed');
old = { on = true, rev = 1, icons_ls = false, lift = 25, mob_bar = 'target' }; plates.set_cfg(old); is(old.bazaar == true and old.linkshell == false and old.icons_ls == nil and old.lift == 0 and old.mob_bar == 'target', 'bazaar on, linkshell off');
old.bazaar, old.lift = false, 5; plates.set_cfg(old); is(old.bazaar == false and old.lift == 5, 'later picks stay');
print(ok .. ' checks passed, ' .. bad .. ' failed');
