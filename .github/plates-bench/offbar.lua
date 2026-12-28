-- "Target bar only when the nameplate is out of view", with the real modules/bar.lua beside the real plates: kill, target switch, camera turn, zone
local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local function auto(t) return setmetatable(t or {}, { __index = function (s, k) local f = function () return 0 end; rawset(s, k, f); return f; end }); end
table.clear = function (t) for k in pairs(t) do t[k] = nil; end end; string.fmt = string.format;
setmetatable(_G, { __index = function (_, k) if (type(k) == 'string' and k:match('^ImGui')) then return 0; end end });
local OPEN, WNAME = {}, ''; local im = package.loaded.imgui; local none = setmetatable({}, { __index = function () return function () end; end });
for k, v in pairs({ Begin = function (n) OPEN[n] = true; return true; end, GetWindowDrawList = function () return none; end, GetIO = function () return { DisplaySize = { x = W, y = H }, MouseWheel = 0 }; end,
    GetStyle = function () return { WindowPadding = { x = 4, y = 4 }, ItemSpacing = { x = 4, y = 4 }, FramePadding = { x = 4, y = 4 }, FontSizeBase = BASE }; end, GetWindowPos = function () return 100, 100; end, GetWindowSize = function () return 300, 40; end,
    GetCursorScreenPos = function () return 100, 100; end, GetMousePos = function () return 0, 0; end }) do im[k] = v; end
for _, k in ipairs({ 'IsMouseDown', 'IsWindowHovered', 'IsMouseClicked', 'IsKeyDown', 'IsItemHovered', 'InvisibleButton', 'IsAnyMouseDown' }) do im[k] = function () return false; end end
ashita = { memory = auto(), events = auto(), interface_version = 4.3, time = auto(), fs = auto(), bits = auto() }; addon = { path = '/tmp/' };
local mm = AshitaCore:GetMemoryManager(); for _, k in ipairs({ 'GetEntity', 'GetParty' }) do auto(mm[k]()); end
local targ = auto({ GetIsSubTargetActive = function () return 0; end, GetTargetIndex = function (_, n) return (n == 0) and TARGET or 0; end, GetIsActive = function () return (TARGET ~= 0 or WNAME ~= '') and 1 or 0; end, GetWindowName = function () return WNAME; end }); mm.GetTarget = function () return targ; end;
local pl = mm.GetPlayer(); pl.GetLoginStatus = function () return 2; end; pl.GetBuffs = function () return {}; end; auto(pl); for _, k in ipairs({ "GetRecast", "GetInventory", "GetCastBar" }) do local a = auto(); mm[k] = function () return a; end; end mm.GetPlayer = function () return pl; end; auto(mm);
AshitaCore.GetResourceManager = function () return auto{ GetString = function () return ''; end, GetSpellById = function () end, GetAbilityById = function () end }; end; AshitaCore.GetChatManager = function () return auto(); end; auto(AshitaCore);
local SC = false; package.loaded['modules/mobmarks'] = auto{ sc = function () if (SC) then return 'Fusion', 2, 5; end end, ELEMENTS = {}, WINDOW = 8, th = function () end };
setmetatable(im, { __index = function () return function () return 0; end; end });
local req = require; local soft = {}; for _, m in ipairs({ 'crumb', 'snap', 'ui', 'party', 'timers', 'mobdebuff', 'statusicon', 'absorb', 'sheol', 'fontpick', 'actbar', 'hotbar', 'gui', 'widgets', 'chatlog', 'report', 'confirm', 'mobpick', 'textload', 'buffinfo', 'level', 'moblevel', 'focus', 'menulook' }) do soft['modules/' .. m] = true; end
local kept = {}; for _, m in ipairs({ 'crumb', 'snap', 'ui', 'party', 'mobdebuff', 'statusicon', 'widgets' }) do kept[m], package.loaded['modules/' .. m] = package.loaded['modules/' .. m], nil; end
require = function (m) if (m == 'modules/plates') then return plates; end if (package.loaded[m] == nil and (soft[m] or not pcall(req, m))) then package.loaded[m] = auto{ dragging = function () return false; end, pin = function () end, all = false }; end return package.loaded[m]; end
package.loaded['modules/party'] = auto{ hide_self = function () return false; end, raw_buffs = function () return {}; end };
package.loaded['modules/ui'] = auto{ menu = function () return ''; end, dragging = function () return false; end };
local bar = req('modules/bar'); package.loaded['modules/mobdebuff'].enemies = {}; local SN = package.loaded['modules/snap']; package.loaded['modules/timers'] = auto{ self_buffs = function () end, self_debuffs = function () end, self_recasts = function () end };
local d = bar.defaults or {}; d.show_sheol, d.show_absorb, d.timers_on, d.self_debuffs, d.bar_offplate = false, false, false, false, true; assert(pcall(bar.set_cfg, d)); pcall(bar.init);
plates.set_cfg(cfg); cfg.show, cfg.mob_bar, cfg.look = 'all', 'engaged', 'small';
local MARK, MB, MA = 0, plates.mark_box, nil; plates.mark_box = function (...) MARK = MARK + 1; MA = { ... }; return MB(...); end
local BARFIRST, DT = false, 1 / 60; local seen, sc, since, worst, live_worst = 0, 0, nil, 0, 0;
-- n frames; how many of them the target panel showed in, and how many the skillchain window
local function run(n, f) seen, sc, MARK = 0, 0, 0; local first;
    for k = 1, n do if (f) then f(k); end OPEN = {}; if (BARFIRST) then bar.render(false, false); step(1, DT); else step(1, DT); bar.render(false, false); end
        if (OPEN['##thud_main']) then seen = seen + 1; first = first or k; end for w in pairs(OPEN) do if (w:find('sc')) then sc = sc + 1; end end end
    return seen, first; end
local function mob(i, x, z, hp, nm) E[i] = { name = nm or 'Nostos Bat', kind = 'mob', x = x, z = z, hp = hp or 60, sid = 0x1000000 + i, type = 2, tall = 1.6, claim = 100, status = 1 }; end
for _, first in ipairs({ false, true }) do for _, dt in ipairs({ 1 / 60, 1 / 30, 1 / 8 }) do BARFIRST, DT = first, dt; local T = (first and 'bar first ' or 'plates first ') .. math.floor(1 / dt + 0.5) .. ' fps: '; local s = function (t) return math.ceil(t / dt); end
    for i in pairs(E) do E[i] = nil; end TARGET, WNAME = 0, ''; CAM.yaw, CAM.z = 0, -14; E[1024] = { name = 'Aldine', kind = 'pc', x = 0, z = 0, hp = 100, sid = 100, status = 1 }; group({ 1024 }); mob(401, 1, 3); mob(402, -3, 4); mob(403, 3, 6); NOW = NOW + 5; run(s(1));
    TARGET = 401; is(run(s(3)) == 0, T .. 'a new target: never, got ' .. seen);
    for k = 1, 30 do TARGET = 401 + k % 3; run(math.max(1, s(0.05 * (k % 7)))); if (seen > 0) then bad = bad + 1; print('FAIL ' .. T .. 'switching targets ' .. k); end end
    -- the kill: 0 %, the corpse stays the target for seconds, then the next one is
    TARGET = 402; run(s(1)); SC = true; run(3); is(sc > 0, T .. 'skillchain window while it lives'); E[402].hp = 0; is(run(s(0.4)) == 0, T .. 'just dead'); is(run(s(4)) == 0, T .. 'dead for 4 s: never, got ' .. seen); is(sc == 0, T .. 'no skillchain window for a dead one'); SC = false;
    WNAME = 'Nostos Bat'; TARGET = 0; is(run(s(2)) == 0, T .. 'only the game\'s window still has its name'); WNAME = ''; E[402].gone = true; TARGET = 403; is(run(s(2)) == 0, T .. 'then the next one');
    -- it dies out of view: the bar was there and goes with it
    CAM.yaw = 2.5; local n, at = run(s(2)); is(at ~= nil and at * dt >= 0.45 and at * dt < 1.2, T .. 'camera away: the bar after half a second, got ' .. tostring(at and at * dt)); E[403].hp = 0; run(s(0.35)); is(run(s(3)) == 0, T .. 'dies behind you: the bar goes, got ' .. seen);
    E[403].hp = 60; run(s(2)); is(seen > 0, T .. 'alive behind you'); CAM.yaw = 0; local _, _ = run(s(3)); is(seen <= 3, T .. 'camera back: gone at once, got ' .. seen);
    for k = 1, 8 do CAM.yaw = 2.5; run(s(0.3)); local a = seen; CAM.yaw = 0; run(s(0.3)); if (a + seen > 0) then bad = bad + 1; print('FAIL ' .. T .. 'a quick look round'); end end
    -- a frame that hangs (loading), zoning
    NOW = NOW + 2; is(run(s(1)) == 0, T .. 'a frame of two seconds'); plates.packet_in({ id = 0x00A }); TARGET = 0; for i = 401, 403 do E[i] = nil; end run(s(1)); is(seen == 0, T .. 'zoned'); mob(404, 2, 4); TARGET = 404; is(run(s(2)) == 0, T .. 'first target after the zone');
    -- not a mob: a dead player keeps the bar (Raise), an exit without an entity too
    E[1100] = { name = 'Bertrand', kind = 'pc', x = 2, z = 2, hp = 100, sid = 200, status = 0 }; TARGET = 1100; is(run(s(2)) == 0, T .. 'a player with a plate'); E[1100].hp = 0; run(s(2)); is(seen > 0, T .. 'a dead player: the bar'); TARGET, WNAME = 0, 'Select area'; run(s(2)); is(seen > 0, T .. 'an exit without a plate: the bar'); WNAME = '';
    cfg.on = false; TARGET = 404; run(s(0.5)); is(seen > s(0.5) - 3, T .. 'nameplates off: the bar'); E[404].hp = 0; run(s(1)); is(seen > s(0.5), T .. 'nameplates off: dead as ever'); cfg.on = true; E[404].hp = 60;
    d.bar_offplate = false; run(s(0.5)); is(seen > s(0.5) - 3, T .. 'option off: the bar'); d.bar_offplate = true; run(s(1));
end end
-- on the screen without a full plate (the dev, 12-28: yourself targeted in town): never the bar; off the screen still the bar
BARFIRST, DT = false, 1 / 60; local s = function (t) return math.ceil(t / DT); end
local function scene() for i in pairs(E) do E[i] = nil; end TARGET, WNAME, SUB, GW, MW = 0, '', nil, {}, {}; RING.ui_blocks = function () return false; end; CAM.yaw, CAM.z, CAM.y, CAM.pitch = 0, -14, 6, 0.32;
    for k = 0, 5 do E[1024 + k] = { name = 'Party' .. k, kind = 'pc', x = k * 1.6 - 4, z = k % 2 * 2, hp = 100, sid = 100 + k, status = 0 }; end
    E[1200] = { name = 'Stranger', kind = 'pc', x = 3, z = 5, hp = 100, sid = 900, status = 0 }; E[300] = { name = 'Shopkeeper', kind = 'npc', x = -4, z = 5, hp = 100, sid = 0x1000000 + 300 };
    mob(401, 2, 6, 60, 'Bat'); E[401].claim, E[401].status = 0, 0; E[0x710] = { name = 'Trust', kind = 'pal', x = 1, z = 4, hp = 100, sid = 0x1000000 + 0x710, status = 0 }; group({ 1024, 1025, 1026, 1027, 1028, 1029 }); NOW = NOW + 60; run(s(1)); end
local function on(w, i, n) TARGET = i; is(run(s(n or 2)) == 0, w .. ': never, got ' .. seen); end
for _, zone in ipairs({ 289, 230 }) do for _, you in ipairs({ true, false }) do for _, join in ipairs({ true, false }) do ZONE, cfg.you, cfg.name = zone, you, join; scene(); local T = (zone == 230 and 'town' or 'field') .. (you and '' or ', own plate off') .. (join and '' or ', the game\'s names') .. ': ';
    on(T .. 'yourself', 1024); on(T .. 'party', 1026); on(T .. 'stranger', 1200); on(T .. 'NPC', 300); on(T .. 'enemy', 401); on(T .. 'trust', 0x710);
    E[401].claim, E[401].status, E[1024].status = 100, 1, 1; on(T .. 'yourself in a fight', 1024); on(T .. 'enemy in a fight', 401);
    for k = 0, 5 do E[1024 + k].x, E[1024 + k].z = k * 0.05, 0; end run(s(1)); on(T .. 'yourself in a pile', 1024); on(T .. 'party in a pile', 1028);
    TARGET = 401; run(s(1)); SUB = 1024; is(run(s(3)) == 0, T .. 'a spell on yourself, the enemy stays the target'); SUB = nil; TARGET = 1024; run(s(1)); SUB = 401; is(run(s(3)) == 0, T .. 'picking an enemy from yourself'); SUB = nil;
    CAM.yaw = 2.5; TARGET = 401; run(s(2)); is(seen > 0, T .. 'enemy behind you: the bar'); TARGET = 300; run(s(2)); is(seen > 0, T .. 'NPC behind you: the bar'); CAM.yaw, CAM.z = 0, 1; TARGET = 1024; run(s(2)); is(seen > 0, T .. 'yourself, first person: the bar'); end end end
ZONE, cfg.you, cfg.name = 289, true, true; scene(); E[401].claim, E[401].status = 100, 1;
E[401].tall, E[401].x, E[401].z = 12, 0, -5; on('a tall one close by, its head over the screen', 401); E[401].tall, E[401].x, E[401].z = 1.6, 2, 6;
CAM.pitch = -0.02; on('its plate at the top edge', 401); CAM.pitch = 0.32; run(s(1)); local x, y = PROJ(2, 1.85, 6);
MW = { { x / W - 0.05, y / H - 0.06, 0.1, 0.055 } }; on('a window over its plate', 401); MW = {}; GW = { { 'x', x / W - 0.02, y / H - 0.05, x / W + 0.2, y / H + 0.002 } }; on('a game menu over its plate', 401); GW = {};
MW = { { x / W - 0.1, y / H - 0.1, 0.2, 0.4 } }; TARGET = 401; run(s(2)); is(seen > 0, 'all of it behind a window: the bar'); MW = {}; run(s(1));
RING.ui_blocks = function () return true; end; on('the map or the big log is open', 401); CAM.yaw = 2.5; run(s(2)); is(seen > 0, 'the same, behind you: the bar'); RING.ui_blocks = function () return false; end; CAM.yaw = 0; run(s(1));
cfg.npcs = 'off'; TARGET = 300; run(s(2)); is(seen > 0, 'NPC nameplates off: the bar'); cfg.npcs = 'target'; E[1026].hp = 0; TARGET = 1026; run(s(2)); is(seen > 0, 'a dead party member: the bar'); E[1026].hp = 100;
E[401].gone = true; TARGET = 401; run(s(2)); is(seen > 0, 'too far to be drawn: the bar');
for k = 1, 400 do NOW = NOW; CAM.yaw = 0.62 + math.sin(k / 9) * 0.02; TARGET = 1200; run(1); if (k == 1) then SW, LAST = 0, seen; elseif (seen ~= LAST) then SW, LAST = SW + 1, seen; end end is(SW <= 2, 'at the screen\'s edge: no blinking, got ' .. SW);
-- the mark in the cursor's look: only while the bar stands in for a target off the screen
scene(); cfg.on = true; E[401].claim, E[401].status = 100, 1; TARGET = 401; run(s(2)); is(MARK == 0, 'in view: no mark');
CAM.yaw = 2.5; run(s(2)); is(seen > 0 and MARK == seen, 'enemy behind you: marked, ' .. MARK .. ' of ' .. seen); TARGET = 300; run(s(2)); is(seen > 0 and MARK == seen, 'NPC behind you: marked');
d.bar_offplate = false; run(s(2)); is(seen > 0 and MARK == 0, 'the bar always on: never marked'); CAM.yaw = 0; run(s(2)); is(seen > 0 and MARK == 0, 'always on, in view: never marked'); d.bar_offplate = true;
CAM.yaw = 2.5; cfg.on = false; run(s(1)); is(seen > 0 and MARK == 0, 'nameplates off: never marked'); cfg.on = true; CAM.yaw = 0; run(s(1));
cfg.npcs = 'off'; TARGET = 300; run(s(2)); is(seen > 0 and MARK == 0, 'in view, its kind has no plates: no mark'); CAM.yaw = 2.5; run(s(2)); is(MARK > 0 or seen > 0, 'kind off, behind you'); CAM.yaw = 0; cfg.npcs = 'target'; run(s(1));
E[401].gone = true; TARGET = 401; run(s(2)); is(seen > 0 and MARK == seen, 'too far to be drawn: marked'); E[401].gone = nil;
CAM.yaw = 2.5; TARGET = 401; run(s(2)); SN.all = true; MARK = 0; for k = 1, 60 do step(1, DT); pcall(bar.render, false, false); end is(MARK == 0, 'the sample in move mode: no mark'); SN.all = false; run(s(1)); CAM.yaw = 0; run(3); is(MARK <= 3, 'back in view: gone');
print(ok .. ' checks passed, ' .. bad .. ' failed');
