--[[
* MeebUI: nameplates over enemies (alpha, off by default; /mui plates, Settings > Nameplates).
* A plate at each enemy's name: the name, its HP under it, its debuffs and buffs in short rows, and what it is casting
* or readying. The target bar stays as it is.
*
* The name (name, on): meeb draws it, and the game's own is hidden for the enemies that have a plate, one by one: bit
*   0x08 of Render.Flags2, as Ashita's noname addon does for you (XiPackets world/server/0x000E: "Hide the entity
*   name"). Set only from clear, given back as soon as the plate is gone, and when plates are turned off, fail or
*   MeebUI unloads. Everyone else's name stays the game's (or the Nameplate plugin's). An update from the server may
*   clear the bit, so it is set again as each scene begins. Off: the plate goes under or above the game's own name.
* Where: the head point the target cursor uses (ring.lua: the skeleton point the game puts the name on, through the
*   camera the device holds) times how big this one is next to its model (ring.size_of).
*   The game's name on screen, for a plate beside it: 11 px (about 11.4 on a 1080 high screen) times 12 / depth. With
*   the Nameplate plugin loaded: its FontSizeInPx in place of the 11 (config\nameplate\defaults.ini; its default is 22).
*   The plate stands on that point: bar at the bottom, then the name, action and icons, so nothing of it covers the
*   enemy; the target cursor moves up over it (ring.cursor_room).
* Size (by_size, on): about as wide as the enemy looks on screen, between a smallest readable width and Bar width,
*   which grows with the square root of a big enemy's width (2 yalms: as set).
* What: HP from the entity; debuffs and buffs from modules/mobdebuff.lua (kept for every mob seen, the times are
*   estimates); actions from modules/acts.lua (0x028, every actor).
* Others: players, trusts and pets, and NPCs have plates of their own (players, pals, npcs), with debuffs and no buffs,
*   and no HP bar on NPCs. You too, unless turned off.
*   What is known of their debuffs: your party's from the game's own list (0x076, no times); everyone else's (alliance,
*   trusts, strangers) only from what was seen to land and wear off near you (mobdebuff.lua), as on enemies.
* Plates that would lie on each other are pushed up apart (apart), your target's and the nearest first.
* Who (show): 'target'; 'engaged' = the target, mobs your party or alliance has claimed, and mobs that acted on one
*   of you or that one of you acted on in the last ENGAGED_S seconds; 'all' = every mob in range.
* Under everything: drawn on ImGui's background list (below every ImGui window). The game's own windows are drawn
*   before that, so a plate that would lie on one, or on a MeebUI window, is left out.
* Cost: the entity table is swept in slices (SWEEP a frame); only the plates shown are read and drawn each frame; icons
*   and times are gathered 4 times a second. /mui plates cost prints the measured time.
* Untested in game.
--]]

require('common');
local imgui     = require('imgui');
local settings  = require('settings');
local bit       = require('bit');
local theme     = require('modules/theme');
local ui        = require('modules/ui');
local snap      = require('modules/snap');
local acts      = require('modules/acts');
local mobdebuff = require('modules/mobdebuff');
local IS_DEBUFF = require('modules/debuffs');
local clock     = require('modules/clock');
local parse_action = require('modules/action');
local icon      = require('modules/statusicon').get;
local W         = require('modules/widgets');
local pname     = require('modules/platename');
local DL        = theme.DL;

local M = {};

M.defaults = T{
    on       = false,       -- the whole thing
    show     = 'engaged',   -- 'target' | 'engaged' | 'all'
    players  = 'group',     -- 'off' | 'target' | 'group' (party and alliance) | 'all'
    pals     = 'group',     -- trusts and pets: the same (group: your group's)
    npcs     = 'target',    -- 'off' | 'target' | 'all'
    -- the HP bar. Your target has one unless its kind says 'off'
    mob_bar  = 'target',    -- enemies: 'target' | 'all' | 'off'
    pc_bar   = 'always',    -- you, your party and its trusts: 'always' | 'hurt' (below 100 %) | 'target' | 'off'
    pet_bar  = 'target',    -- your group's pets: the same
    bar_all  = false,       -- everyone else with a plate: true: always, false: only as your target
    you      = true,        -- a plate for yourself too
    marks    = false,       -- players keep the game's name (linkshell, stars, bazaar), HP and debuffs over it
    apart    = true,        -- pushed up off each other
    max      = 12,          -- at most this many plates (nearest first; the target always)
    range    = 30,          -- yalms
    pct      = true,        -- HP % on it
    debuffs  = true,
    buffs    = true,
    times    = true,        -- time left under each icon
    per_row  = 4,           -- icons in a row
    rows     = 3,           -- rows at most; the rest is counted (+3)
    act      = true,        -- what it is casting or readying
    edge     = false,       -- a light border round your target's bar
    dist     = false,       -- distance beside the bar
    name     = true,        -- meeb draws the name, the game's own is hidden for enemies with a plate
    look     = 'game',      -- 'game': as big as the game's name is there; 'small': one small size
    name_size = 100,        -- % of that
    letters  = 'wide',      -- set apart as the game's, or 'close'
    outline  = 'thick',     -- 'thin' | 'thick'
    name_col = 'game',      -- 'game' | 'meeb': whose colours for the names
    by_size  = true,        -- as big as the enemy looks
    icons    = 'above',     -- name on: action and icons 'above' the name or 'under' the bar (over the enemy)
    side     = 'under',     -- name off: the plate 'under' or 'above' the game's name
    up       = 0,           -- px up (+) or down (-), name on
    lift     = 0,           -- px up (+) or down (-), name off
    width    = 96,          -- the bar's width, px at normal size
    size     = 100,         -- %
};

local cfg = nil;
local SWEEP, MAX_INDEX = 300, 0x8FF;
local ENGAGED_S = 20;
local floor, max, min, sqrt, band = math.floor, math.max, math.min, math.sqrt, bit.band;

local cand, ncand = {}, 0;          -- the last whole sweep: { i, d } (d: yalms squared), nearest first
local sweep = { i = 1, n = 0, list = {} };
local rec = {};                     -- entity index -> what its plate shows
local hit = {};                     -- mob server id -> os.clock() of the last action between it and your group
local group, group_low, group_at = {}, {}, -10;   -- (group_i, group_pet: their entity indexes, their pets')
local group_i, group_pet, in_party, self_i = {}, {}, {}, 0;
   -- group: server ids of party and alliance; group_low: their low 16 bits (claim ids)
local cut, ncut, cut_at = {}, 0, -10;             -- rects to keep clear, x1 y1 x2 y2 in px
local shown_n, cost = 0, { sum = 0, n = 0, worst = 0, avg = 0, top = 0, at = 0 };
local fails, demo = 0, false;
local plugin = { at = -100, font = nil };         -- the Nameplate plugin's letter height, nil: not loaded

function M.on() return cfg ~= nil and cfg.on == true; end
function M.want_debuffs() return M.on() and (cfg.debuffs ~= false or cfg.buffs ~= false); end
function M.want_acts() return M.on() and cfg.act ~= false; end

local function save() pcall(settings.save, 'plates'); end

------------------------------------------------------------
-- the game's own name, hidden for an enemy with a plate
------------------------------------------------------------
local NAME_BIT = 0x08;
local owned, mark, tick = {}, {}, 0;    -- entity index -> server id whose bit is ours; -> the frame it last had a plate

-- true when the name is meeb's to draw; false: the game hides this one's name by itself
local function take_name(ent, i, sid)
    local f = ent:GetRenderFlags2(i) or 0;
    if (band(f, NAME_BIT) == 0) then
        ent:SetRenderFlags2(i, bit.bor(f, NAME_BIT));
        owned[i] = sid;
    elseif (owned[i] == nil) then return false;
    else owned[i] = sid; end   -- (the slot's next mob: still our bit)
    mark[i] = tick;
    return true;
end
-- back to the game: those without a plate this frame, or all
local function release(all)
    if (next(owned) == nil) then return; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i in pairs(owned) do
        if (all or mark[i] ~= tick) then
            local f = ent:GetRenderFlags2(i) or 0;
            if (band(f, NAME_BIT) ~= 0) then ent:SetRenderFlags2(i, band(f, bit.bnot(NAME_BIT))); end
            owned[i], mark[i] = nil, nil;
        end
    end
end
function M.restore()
    pcall(release, true);
    local ring = package.loaded['modules/ring'];
    if (ring ~= nil) then ring.cursor_room(nil); end
    mobdebuff.follow, mobdebuff.others = false, {};
end
-- as a scene begins: an update since the last frame may have cleared the bit
function M.scene()
    if (next(owned) == nil) then return; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i, sid in pairs(owned) do
        if (ent:GetServerId(i) == sid) then
            local f = ent:GetRenderFlags2(i) or 0;
            if (band(f, NAME_BIT) == 0) then ent:SetRenderFlags2(i, bit.bor(f, NAME_BIT)); end
        end
    end
end

function M.set_cfg(t)
    M.restore(); cfg = t; rec = {};
    if (t ~= nil and t.hp == false) then t.mob_bar, t.hp = 'off', nil; end   -- the old on/off for the bar, turned off
end

------------------------------------------------------------
-- who is fighting whom
------------------------------------------------------------
local function read_group(now)
    if (now - group_at < 1 and now >= group_at) then return; end
    group_at = now;
    for k in pairs(group) do group[k] = nil; end
    for k in pairs(group_low) do group_low[k] = nil; end
    for k in pairs(group_i) do group_i[k] = nil; end
    for k in pairs(group_pet) do group_pet[k] = nil; end
    for k in pairs(in_party) do in_party[k] = nil; end
    local pt = AshitaCore:GetMemoryManager():GetParty();
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    self_i = pt:GetMemberTargetIndex(0) or 0;
    for m = 0, 17 do
        if (pt:GetMemberIsActive(m) ~= 0) then
            local at = pt:GetMemberTargetIndex(m) or 0;
            if (at ~= 0 and at <= MAX_INDEX and ent:GetServerId(at) == pt:GetMemberServerId(m)) then
                group_i[at] = true;
                local pet, fellow = ent:GetPetTargetIndex(at) or 0, ent:GetFellowTargetIndex(at) or 0;
                if (pet ~= 0) then group_pet[pet] = true; end
                if (fellow ~= 0) then group_pet[fellow] = true; end
            end
            local id = pt:GetMemberServerId(m);
            if (id ~= nil and id ~= 0) then
                group[id], group_low[band(id, 0xFFFF)] = true, true;
                if (m < 6) then in_party[id] = true; end
            end
        end
    end
end

-- 0x028: a group member acting on something, or something acting on one, marks it as engaged. Zone (0x00A): all over.
function M.packet_in(e)
    if (e.id == 0x00A) then hit, rec, cand, ncand, sweep.i, sweep.n, owned = {}, {}, {}, 0, 1, 0, {}; return; end
    if (e.id ~= 0x028 or not M.on()) then return; end
    local a = parse_action(e);
    if (a == nil) then return; end
    local now = os.clock();
    if (group[a.actor]) then
        for _, t in ipairs(a.targets) do if (not group[t.id]) then hit[t.id] = now; end end
    else
        for _, t in ipairs(a.targets) do if (group[t.id]) then hit[a.actor] = now; break; end end
    end
end

------------------------------------------------------------
-- which mobs
------------------------------------------------------------
-- enemies first, then your group, always in the same order (boxes on one spot would swap places all the time)
local function nearer(a, b)
    if (a.p ~= b.p) then return a.p < b.p; end
    if (a.p == 1) then return a.i < b.i; end
    return a.d < b.d;
end

-- 'mob', 'pc', 'pal' (a trust, or a pet of your group), 'npc'; nil: not drawn, or you
local function kind_of(ent, i)
    local rf = ent:GetRenderFlags0(i) or 0;   -- 0x200 drawn, 0x4000 hidden (mobpick.lua, minimap.lua)
    if (band(rf, 0x200) == 0 or band(rf, 0x4000) ~= 0 or (i == self_i and cfg.you ~= true)) then return nil; end
    local sf = ent:GetSpawnFlags(i) or 0;
    if (band(sf, 0x01) ~= 0) then return 'pc'; end
    if (group_pet[i] or (i >= 0x700 and (ent:GetTrustOwnerTargetIndex(i) or 0) ~= 0)) then return 'pal'; end
    return (band(sf, 0x10) ~= 0) and 'mob' or 'npc';
end
local function alive(ent, i, kind) return kind == 'npc' or (ent:GetHPPercent(i) or 0) > 0; end
-- has a plate when it isn't the target
local function wanted(ent, i, kind, now)
    if (kind == 'mob') then
        if (cfg.show == 'all') then return true; elseif (cfg.show == 'target') then return false; end
        local cl = band(ent:GetClaimStatus(i) or 0, 0xFFFF);
        if (cl ~= 0 and group_low[cl]) then return true; end
        local h = hit[ent:GetServerId(i) or 0];
        return h ~= nil and now - h <= ENGAGED_S;
    elseif (i == self_i) then return cfg.you == true;
    elseif (kind == 'pc') then return cfg.players == 'all' or (cfg.players == 'group' and group_i[i] == true);
    elseif (kind == 'pal') then
        return cfg.pals == 'all' or (cfg.pals == 'group' and (group_pet[i] or group_i[i] or group_i[ent:GetTrustOwnerTargetIndex(i) or 0]) == true);
    end
    return cfg.npcs == 'all' and (ent:GetName(i) or '') ~= '' and (owned[i] ~= nil or band(ent:GetRenderFlags2(i) or 0, NAME_BIT) == 0);
end
local function off(kind, i) return i ~= self_i and ((kind == 'pc' and cfg.players == 'off') or (kind == 'pal' and cfg.pals == 'off') or (kind == 'npc' and cfg.npcs == 'off')); end

-- One slice of the entity table a frame; a finished sweep becomes the list.
local function step_sweep(ent, now)
    local far = (tonumber(cfg.range) or 30) ^ 2;
    local s = sweep;
    local last = min(s.i + SWEEP - 1, MAX_INDEX);
    for i = s.i, last do
        local kind = kind_of(ent, i);
        if (kind ~= nil and alive(ent, i, kind)) then
            local d = ent:GetDistance(i) or 9999;
            if (d <= far and wanted(ent, i, kind, now)) then
                s.n = s.n + 1;
                local c = s.list[s.n];
                if (c == nil) then c = {}; s.list[s.n] = c; end
                c.i, c.d, c.p = i, d, (kind == 'mob') and 0 or ((group_i[i] or group_pet[i]) and 1 or 2);
            end
        end
    end
    s.i = last + 1;
    if (s.i <= MAX_INDEX) then return; end
    for k = #s.list, s.n + 1, -1 do s.list[k] = nil; end
    table.sort(s.list, nearer);
    cand, s.list, ncand = s.list, cand, s.n;
    s.i, s.n = 1, 0;
    for id, t in pairs(hit) do if (now - t > ENGAGED_S or now < t) then hit[id] = nil; end end
    for i, r in pairs(rec) do if (now - r.seen > 5 or now < r.seen) then rec[i] = nil; end end
end

------------------------------------------------------------
-- what stays clear: the game's windows (its window list) and MeebUI's, 10 times a second
------------------------------------------------------------
local ANY = setmetatable({}, { __index = function () return true; end });
local gw, mw = {}, {};
local function read_cuts(now, w, h)
    if (now - cut_at < 0.1 and now >= cut_at) then return; end
    cut_at, ncut = now, 0;
    local function add(x1, y1, x2, y2)
        if (x2 - x1 > 0.7 * w and y2 - y1 > 0.7 * h) then return; end   -- a frame round the whole screen covers nothing
        local o = ncut * 4;
        cut[o + 1], cut[o + 2], cut[o + 3], cut[o + 4] = x1, y1, x2, y2;
        ncut = ncut + 1;
    end
    local ok, n = pcall(ui.game_windows, ANY, gw);
    for k = 0, (ok and n or 0) - 1 do
        local o = k * 5;
        add(gw[o + 2] * w, gw[o + 3] * h, gw[o + 4] * w, gw[o + 5] * h);
    end
    ok, n = pcall(snap.cuts, mw);
    for k = 0, (ok and n or 0) - 1 do
        local o = k * 4;
        add(mw[o + 1] * w, mw[o + 2] * h, (mw[o + 1] + mw[o + 3]) * w, (mw[o + 2] + mw[o + 4]) * h);
    end
end

local function covered(x1, y1, x2, y2)
    for o = 0, (ncut - 1) * 4, 4 do
        if (x1 < cut[o + 3] and x2 > cut[o + 1] and y1 < cut[o + 4] and y2 > cut[o + 2]) then return true; end
    end
    return false;
end

------------------------------------------------------------
-- the name's height on screen
------------------------------------------------------------
local function read_plugin(now, force)
    if (not force and now - plugin.at < 15 and now >= plugin.at) then return; end
    plugin.at = now;
    local ok, on = pcall(function () return AshitaCore:GetPluginManager():IsLoaded('Nameplate'); end);
    if (not ok or on ~= true) then plugin.font = nil; return; end
    plugin.font = 22;   -- its default
    pcall(function ()
        local f = io.open(AshitaCore:GetInstallPath() .. '\\config\\nameplate\\defaults.ini', 'r');
        if (f == nil) then return; end
        for line in f:lines() do
            local v = tonumber(line:match('^%s*FontSizeInPx%s*=%s*([%d%.]+)'));
            if (v ~= nil and v >= 1 and v <= 256) then plugin.font = v; end
        end
        f:close();
    end);
end

------------------------------------------------------------
-- one mob's icons, gathered 4 times a second
------------------------------------------------------------
local TIMES = {};
local function time_text(s)
    s = max(0, floor(s));
    local t = TIMES[s];
    if (t == nil) then
        t = (s >= 3600) and ('%dh'):format(floor(s / 3600)) or ((s >= 60) and ('%dm'):format(floor(s / 60)) or tostring(s));
        TIMES[s] = t;
    end
    return t;
end
local LONG = {};      -- 97 -> 1:37 (under 10 minutes), where the icon is wide enough for it
local function long_text(s)
    s = max(0, floor(s));
    if (s < 60 or s >= 600) then return time_text(s); end
    local t = LONG[s];
    if (t == nil) then t = ('%d:%02d'):format(floor(s / 60), s % 60); LONG[s] = t; end
    return t;
end
-- a buff on a mob: not in debuffs.lua and not a step's daze (386-400, 448-452)
local function is_buff(id) return not IS_DEBUFF[id] and not ((id >= 386 and id <= 400) or (id >= 448 and id <= 452)); end

local DEMO_IDS = { { 13, 4, 134, 5, 6, 12, 194, 192, 33, 40 }, { 272, 95, 44, 178, 61, 130, 88, 32, 140, 900 } };
local function gather(r, now)
    if (now - r.at < 0.25 and now >= r.at) then return; end
    r.at, r.n = now, 0;
    local ids, times, unsure;
    local mob = r.kind == 'mob';
    if (demo) then ids, times = DEMO_IDS[1], DEMO_IDS[2];
    elseif (mob or r.kind == 'npc') then ids, times, unsure = mobdebuff.GetActiveDebuffs(r.sid);
    else
        ids = require('modules/party').raw_buffs(r.sid);   -- your party; nil or empty: a trust, your pet, the alliance, a stranger
        if (ids == nil or (r.kind == 'pal' and #ids == 0)) then
            ids, times, unsure = mobdebuff.GetActiveDebuffs(r.sid, mobdebuff.others);
            if (ids == nil) then ids, times, unsure = mobdebuff.GetActiveDebuffs(r.sid); end
        end
    end
    if (ids == nil) then return; end
    for pass = 1, mob and 2 or 1 do   -- debuffs, then buffs
        for k = 1, #ids do
            local id = ids[k];
            local buff = is_buff(id);
            if (buff == (pass == 2) and ((buff and cfg.buffs ~= false) or (not buff and cfg.debuffs ~= false))) then
                r.n = r.n + 1;
                local left = times ~= nil and times[k] or nil;   -- (none in the game's own list)
                r.id[r.n], r.txt[r.n], r.buff[r.n] = id, left and time_text(left) or '', buff;
                r.long[r.n] = left and long_text(left) or '';
                r.unsure[r.n] = unsure ~= nil and unsure[id] == true;
            end
        end
    end
end

------------------------------------------------------------
-- how big it is, read 4 times a second and evened out (the box moves with what the model does)
------------------------------------------------------------
local function measure(r, ring, ent, i, now)
    if (now - r.sized < 0.25 and now >= r.sized) then return; end
    r.sized, r.name = now, ent:GetName(i) or '';
    local h, w, idle, fight = ring.size_of(ent, i);
    if (h == nil) then return; end
    w = w or h * 0.5;
    if (r.kind ~= 'mob' and ent:GetType(i) ~= 2) then idle, fight = nil, nil; end   -- (people: a body and gear, no box of its own)
    local own = (ent:GetStatus(i) == 1 and fight) or idle;
    local g = (own ~= nil) and (h / own) or 1;
    if (g < 0.25 or g > 6 or math.abs(g - 1) < 0.02) then g = 1; end
    if (r.wide == nil) then r.wide, r.grown = w, g;
    else r.wide, r.grown = r.wide + (w - r.wide) * 0.15, r.grown + (g - r.grown) * 0.15; end
    -- how high it reaches standing (1.18: the box is lower than what shows, seen 12-27: a Wight 1.7 of 2.0)
    r.tall = (idle ~= nil) and idle * r.grown * 1.18 or nil;
end

-- the bar's width in px and the size of everything on it. ppy: px a yalm takes there
local function plate_size(r, ppy, depth, base)
    local set = theme.px(tonumber(cfg.width) or 96);
    if (cfg.by_size == false or r.wide == nil) then
        local k = base * max(0.7, min(1.1, 12 / max(depth, 1))) * (r.big and 1.15 or 1);
        return floor(set * k + 0.5), k;
    end
    local top = set * max(0.8, min(1.4, sqrt(r.wide / 2)));
    -- (0.7: the box is wider than what shows of the model. Seen 12-27: 110 px of box, 78 px of enemy)
    local w = min(top, max(theme.px(46), r.wide * ppy * 0.7));
    if (r.big) then w = max(theme.px(64), w * 1.15); end
    if (r.w == nil or math.abs(w - r.w) > r.w * 0.04) then r.w = w; end   -- (not a new size for every step of the camera)
    return floor(r.w * base + 0.5), base * max(r.big and 0.75 or 0.62, min(1.3, r.w / set));
end

------------------------------------------------------------
-- drawing one plate
------------------------------------------------------------
local PANEL  = theme.u32(14, 12, 6, 165);
local WHITE  = theme.u32(255, 255, 255);
local SURE   = theme.u32(240, 242, 248);
local UNSURE = theme.u32(255, 208, 64);
local GREY   = theme.u32(200, 205, 215);
local EDGE_T = theme.u32(255, 255, 255, 200);    -- round your target's bar
local BUFF_C = theme.u32(90, 190, 255, 255);     -- a line over a buff, so it isn't read as a debuff
-- the name: the target bar's colours (unclaimed, claimed by your group, by others)
local PARTY, ALLY, PLAYER, NPC = theme.u32(69, 199, 255), theme.u32(158, 227, 255), theme.u32(204, 230, 255), theme.u32(140, 227, 133);
local FREE, OURS, OTHERS = theme.u32(247, 237, 140), theme.u32(255, 77, 77), theme.u32(212, 107, 212);
local P1, P2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };

local pushed = false;   -- a font of ours is on ImGui's stack
local function font(m) pushed = theme.font_push(m); end
local function font_off() if (pushed) then pushed = false; theme.font_pop(true); end end

local function fit(s, w)
    if ((imgui.CalcTextSize(s) or 0) <= w) then return s; end
    local n = #s;
    while (n > 1 and (imgui.CalcTextSize(s:sub(1, n) .. '..') or 0) > w) do n = n - 1; end
    return s:sub(1, n) .. '..';
end

-- Spells, items and skills. Not abilities: a mob whose plain attacks come as one would say 'Attack' all fight (acts.lua).
local DEMO_E = { kind = 'ma', name = 'Sample Spell IV', state = 'go', t0 = 0, len = 3 };
local function doing(r, now)
    local sid = r.sid;
    if (cfg.act == false or r.kind ~= 'mob') then return nil; end
    if (demo) then DEMO_E.t0 = now - (now % 3); return DEMO_E; end
    local e = acts.state(sid, now);
    return (e ~= nil and e.kind ~= 'ja') and e or nil;
end

-- icons in a row: fewer when they would get too small to read
local function per_row(w)
    local per = max(1, floor(tonumber(cfg.per_row) or 4));
    while (per > 3 and (w - (per - 1) * 2) / per < theme.px(13)) do per = per - 1; end
    return per;
end
local function bar_on(r)
    local k, v = r.kind, nil;
    if (k == 'npc') then return false; end
    if (k == 'mob') then v = cfg.mob_bar;
    elseif (in_party[r.sid]) then v = cfg.pc_bar;
    elseif (group_pet[r.i]) then v = cfg.pet_bar;
    else return r.target or cfg.bar_all == true; end
    return v == 'always' or v == 'all' or (v == 'hurt' and r.hpp < 100) or (v ~= 'off' and r.target);
end
local function name_m(k) return 0.85 * max(0.8, k); end

-- cx: the middle; w: the bar's width; k: the size of the rest; dir 1 grows down from the name, -1 up.
-- name: y is the bar's bottom, the name stands on the bar and the rest goes on from there (dir -1) or under the bar.
-- No name: all of it from y. Returns its top.
local function draw_plate(dl, r, cx, y, dir, k, w, name, now)
    local x = floor(cx - w / 2 + 0.5);
    local on, foot = dir, y;
    if (name ~= nil) then dir = -1; end
    -- HP
    local bh = 0;
    if (bar_on(r)) then
        local pct = cfg.pct ~= false and (r.big or w >= theme.px(56));
        bh = max(5, floor(theme.px(pct and 11 or 8) * k + 0.5));
        local top = (dir > 0) and y or (y - bh);
        theme.plate(dl, x - 2, top - 2, x + w + 2, top + bh + 2, PANEL, 'bar');
        theme.bar(dl, x, top, w, bh, r.hpp / 100, theme.HP_U32[r.hpp] or WHITE);
        if (r.target and cfg.edge == true) then
            P1[1], P1[2], P2[1], P2[2] = x - 3, top - 3, x + w + 3, top + bh + 3;
            DL.AddRect(dl, P1, P2, EDGE_T, 4, 0, 1);
        end
        local side = cfg.dist == true and ('%.1f'):format(r.dist) or nil;
        if (pct or side ~= nil) then
            font(0.74 * max(0.85, k));
            local th = imgui.GetFontSize();
            local ty = top + floor((bh - th) / 2);
            if (pct) then
                local s = r.hpp .. '%';
                theme.text_outlined(dl, x + floor((w - (imgui.CalcTextSize(s) or 0)) / 2), ty, WHITE, s);
            end
            if (side ~= nil) then theme.text_outlined(dl, x + w + 6, ty, GREY, side); end
            font_off();
        end
        y = y + dir * (bh + 5);
    end
    local peak = y;
    if (name ~= nil) then
        if (name ~= '') then
            font(r.nm);
            y = pname.draw(dl, cfg, cx, y + 1, r.col, name);
            font_off();
            y = y - 3;
        end
        peak = y;
        if (on > 0) then dir, y = 1, foot + 5; end
    end
    -- what it is doing: right at the bar, the icons move along for it
    do
        local e = doing(r, now);
        if (e ~= nil) then
            local name, st = acts.label(e);
            local fl, ta = acts.tail(e, now);
            local c = (e.state == 'stop') and acts.COL.stop or (acts.COL[e.kind] or acts.COL.ws);
            if (name ~= nil and ta > 0.02) then
                font(0.82 * max(0.85, k));
                local th = imgui.GetFontSize();
                local fh = max(2, theme.px(3));
                local h = th + fh + 1;
                local top = (dir > 0) and y or (y - h);
                local s = fit(name, max(w, theme.px(80)) * 1.6);
                local tw = imgui.CalcTextSize(s) or 0;
                local col = (fl == 1) and WHITE or theme.u32(c[1], c[2], c[3]);
                if (ta < 1) then col = theme.scale_alpha(col, ta); end
                -- (faded: no outline, which stays black)
                if (ta > 0.6) then theme.text_outlined(dl, floor(cx - tw / 2), top, col, s);
                else P1[1], P1[2] = floor(cx - tw / 2), top; DL.AddText(dl, P1, col, s); end
                if (e.state == 'go') then theme.bar(dl, x, top + th + 1, w, fh, acts.frac(e, now), col); end
                font_off();
                y = y + dir * (h + 3);
                if (dir < 0) then peak = y; end
            end
        end
    end
    -- debuffs, then buffs: rows of per_row, each row in the middle, growing away from the name
    local n = r.n;
    if (n > 0) then
        local per = per_row(w);
        local room = per * max(1, floor(tonumber(cfg.rows) or 3));
        local more = 0;
        if (n > room) then more = n - (room - 1); n = room; end
        local gap = 2;
        local s = max(8, min(floor((w - (per - 1) * gap) / per), floor(theme.px(20) * k + 0.5)));
        local cell = max(s, floor((w - (per - 1) * gap) / per));
        local th = 0;
        local txt = r.txt;
        if (cfg.times ~= false) then
            font(0.66 * max(0.9, k)); th = imgui.GetFontSize();
            if ((imgui.CalcTextSize('8:88') or 0) <= cell - 1) then txt = r.long; end
        end
        local rh = s + th + 2;
        if (dir < 0) then peak = y - math.ceil(n / per) * rh; end
        for i = 1, n do
            local row, col = floor((i - 1) / per), (i - 1) % per;
            local inrow = min(per, n - row * per);
            local cw = inrow * cell + (inrow - 1) * gap;
            local ix = floor(cx - cw / 2 + col * (cell + gap) + (cell - s) / 2 + 0.5);
            local iy = (dir > 0) and (y + row * rh) or (y - (row + 1) * rh);
            if (more > 0 and i == n) then
                local t = '+' .. more;
                theme.text_outlined(dl, ix + floor((s - (imgui.CalcTextSize(t) or 0)) / 2), iy + floor((s - imgui.GetFontSize()) / 2), WHITE, t);
            else
                local ic = icon(r.id[i]);
                P1[1], P1[2], P2[1], P2[2] = ix, iy, ix + s, iy + s;
                if (ic ~= nil) then DL.AddImage(dl, ic.ptr, P1, P2, UV0, UV1, 0xFFFFFFFF); end
                if (r.buff[i]) then theme.frect(dl, ix, iy, ix + s, iy + 2, BUFF_C); end
                if (th > 0) then
                    local t = txt[i];
                    theme.text_outlined(dl, ix + floor((s - (imgui.CalcTextSize(t) or 0)) / 2), iy + s - 1, r.unsure[i] and UNSURE or SURE, t);
                end
            end
        end
        font_off();
    end
    return min(peak, foot);
end

-- its height with what it shows now, for the check against windows: name and bar, then the rest
local function height(r, k, w, fs, now, name)
    local top, h = bar_on(r) and theme.px(16) * k or 0, 0;
    if (name) then top = top + fs * r.nm + 3; end
    if (doing(r, now) ~= nil) then h = h + fs + theme.px(6); end
    if (r.n > 0) then
        local rows = min(math.ceil(r.n / per_row(w)), max(1, cfg.rows or 3));
        h = h + rows * (theme.px(20) * k + ((cfg.times ~= false) and fs * 0.66 or 0) + 2);
    end
    return top, h;
end

------------------------------------------------------------
-- a frame
------------------------------------------------------------
local order, place, moved_at = {}, {}, 0;
-- how far up a rect goes, at most `most`, so that it lies on the n placed ones as little as it can; 0 when it's clear.
-- What is left overlaps, nearest in front: each stays at its own head (a party on one spot made a ladder, seen 12-27).
local NUDGE = 30;     -- px at normal size: about one name and its bar
local TRY = {};
local function on_others(n, x1, y1, x2, y2)
    local sum = 0;
    for k = 1, n do
        local q = place[k];
        local w, h = min(x2, q.x2) - max(x1, q.x1), min(y2, q.y2) - max(y1, q.y1);
        -- (a little at the side is fine)
        if (w > theme.px(14) and h > 0) then sum = sum + w * h; end
    end
    return sum;
end
-- the biggest share of it that lies on one of them
local function hidden_by(n, x1, y1, x2, y2)
    local most = 0;
    for k = 1, n do
        local q = place[k];
        local w, h = min(x2, q.x2) - max(x1, q.x1), min(y2, q.y2) - max(y1, q.y1);
        if (w > 0 and h > 0) then most = max(most, w * h); end
    end
    return most / max(1, (x2 - x1) * (y2 - y1));
end
local function clear_of(n, x1, y1, x2, y2, most)
    local best = on_others(n, x1, y1, x2, y2);
    if (best == 0) then return 0; end
    local up, t = 0, 1;
    TRY[1] = most;
    for k = 1, n do
        local u = y2 - place[k].y1 + 1;
        if (u > 0 and u < most) then t = t + 1; TRY[t] = u; end
    end
    for k = 1, t do
        local a = on_others(n, x1, y1 - TRY[k], x2, y2 - TRY[k]);
        if (a < best or (a == best and TRY[k] < up)) then best, up = a, TRY[k]; end
    end
    return up;
end
-- your group in order[1..n]: you first, then the ones nearer to the camera keep their place, the ones behind move up. Two change places
-- only once one is 0.75 yalms nearer, so boxes on one spot don't hop.
local line, at_line = {}, {};
local function front_first(n, t1)
    local a, b = 0, 0;
    for o = 1, n do
        local i = order[o];
        if (i ~= t1 and (group_i[i] or group_pet[i])) then if (a == 0) then a = o; end b = o; at_line[i] = true; end
    end
    if (a == 0) then return; end
    local k = 0;
    for o = 1, #line do local i = line[o]; line[o] = nil; if (at_line[i]) then k = k + 1; line[k] = i; at_line[i] = nil; end end
    for o = a, b do local i = order[o]; if (at_line[i]) then k = k + 1; line[k] = i; at_line[i] = nil; end end
    for _ = 1, k do
        local moved = false;
        for o = 1, k - 1 do
            local p, q = rec[line[o]], rec[line[o + 1]];
            if (p ~= nil and q ~= nil and p.depth ~= nil and q.depth ~= nil and line[o] ~= self_i and (line[o + 1] == self_i or p.depth > q.depth + 0.75)) then
                line[o], line[o + 1], moved = line[o + 1], line[o], true;
            end
        end
        if (not moved) then break; end
    end
    for o = 1, k do order[a + o - 1] = line[o]; end
end
local function frame(ring)
    local mm = AshitaCore:GetMemoryManager();
    local player = mm:GetPlayer();
    if (player == nil or player:GetIsZoning() ~= 0) then return; end
    if (mm:GetParty():GetMemberTargetIndex(0) == 0) then return; end
    if (ring.ui_blocks() or ui.event()) then return; end   -- the interface hidden, a cutscene, the map or the big log

    local now = os.clock();
    local ent = mm:GetEntity();
    read_group(now);
    if (cfg.show ~= 'target' or (cfg.players ~= 'off' and cfg.players ~= 'target') or (cfg.pals ~= 'off' and cfg.pals ~= 'target') or cfg.npcs == 'all' or cfg.you == true) then
        step_sweep(ent, now);
    else ncand = 0; end

    local tg = mm:GetTarget();
    local t1 = tg:GetTargetIndex(tg:GetIsSubTargetActive() == 1 and 1 or 0) or 0;

    -- the target first, then the nearest
    local n, cap = 0, max(1, floor(tonumber(cfg.max) or 12));
    local tk = (t1 ~= 0 and t1 <= MAX_INDEX) and kind_of(ent, t1) or nil;
    if (tk ~= nil and not off(tk, t1) and alive(ent, t1, tk)) then n = 1; order[1] = t1; end
    for c = 1, ncand do
        if (n >= cap) then break; end
        local i = cand[c].i;
        if (i ~= t1) then n = n + 1; order[n] = i; end
    end
    if (n == 0) then return; end
    front_first(n, t1);

    local vw, vh = ring.head_begin();
    if (vw == nil) then return; end
    local ds = imgui.GetIO().DisplaySize;
    local sw, sh = ds.x, ds.y;
    local fx, fy = sw / vw, sh / vh;
    read_cuts(now, sw, sh);
    read_plugin(now);
    local dl = imgui.GetBackgroundDrawList();
    if (dl == nil) then return; end
    local fs = imgui.GetFontSize();
    local letters = plugin.font or (11.4 * sh / 1080);
    local base = max(0.5, min(2, (tonumber(cfg.size) or 100) / 100));

    local join = cfg.name ~= false;
    local dir = ((join and cfg.icons or cfg.side) == 'under') and 1 or -1;
    local step = min(1, max(0, now - moved_at) * 10);   -- the pushing apart is eased
    moved_at = now;
    local np, one_size = 0, nil;

    -- where each goes: your target first, then enemies, then the rest, nearest first
    for o = 1, n do
        local i = order[o];
        local sid = ent:GetServerId(i) or 0;
        local kind = kind_of(ent, i);
        if (sid ~= 0 and kind ~= nil and alive(ent, i, kind)) then
            local r = rec[i];
            if (r == nil or r.sid ~= sid) then
                r = { sid = sid, at = -10, sized = -10, n = 0, id = {}, txt = {}, long = {}, buff = {}, unsure = {}, name = ent:GetName(i) or '', push = 0 };
                rec[i] = r;
            end
            r.seen, r.hpp, r.target, r.kind = now, min(100, max(0, floor(ent:GetHPPercent(i) or 0))), i == t1, kind;
            r.big = r.target or in_party[sid] == true;   -- you and your party: as full as the target's
            measure(r, ring, ent, i, now);
            local sx, sy, depth, ppy = ring.head_at(ent, i, r.grown);
            r.depth = depth or r.depth;
            if (sx ~= nil and sx * fx > -60 and sx * fx < sw + 60 and sy * fy > -40 and sy * fy < sh + 40) then
                if (cfg.dist == true) then r.dist = sqrt(max(0, ent:GetDistance(i) or 0)); end
                if (cfg.debuffs ~= false or cfg.buffs ~= false) then gather(r, now); else r.n = 0; end

                local w, k = plate_size(r, ppy * fx, depth, base);
                local cx, y = sx * fx, sy * fy;
                local keep = join and kind == 'pc' and (cfg.marks == true or r.fought == true);
                -- how big the name is there: the plugin's never outgrow its font size (seen 12-27: 13 px capitals at 7 and 10 yalms)
                local lk = max(0.15, min((plugin.font ~= nil) and 1 or 3, 12 / max(depth, 1)));
                -- meeb's name: as big as the game's is there, never too small to read
                r.nm = name_m(k);
                if (cfg.look ~= 'small') then r.nm = max(r.nm, min(letters * lk, theme.px(26)) * base / fs); end
                r.nm = r.nm * (tonumber(cfg.name_size) or 100) / 100;
                -- your whole group at one size: yours (nearest to the camera when you have no plate)
                if (group_i[i] or group_pet[i]) then
                    if (one_size == nil) then one_size = r.nm; end
                    r.nm = one_size;
                end
                if (keep) then
                    -- over the game's name, which starts 0.22 yalms under the point, and its stars, 30 px at font size 22
                    -- (seen 12-27 at two distances); no stars: right over the letters
                    y = y + 0.22 * ppy * fy - letters * 1.36 * lk - 3 - (tonumber(cfg.up) or 0);
                elseif (join) then
                    -- people: down to where the game's name ends, right over the head
                    if (kind == 'pc' or (kind == 'pal' and ent:GetType(i) ~= 2)) then y = y + 0.22 * ppy * fy + letters * 0.45 * lk; else y = y + 3; end
                    -- clear of the head where the point lies close over it, at most a little (some models' boxes are far off)
                    local head = (r.tall ~= nil) and ring.top_at(ent, i, r.tall) or nil;
                    if (head ~= nil) then y = max(y - theme.px(24), min(y, head * fy - theme.px(14))); end
                    y = y - (tonumber(cfg.up) or 0);
                else
                    y = y - (tonumber(cfg.lift) or 0);
                    if (dir > 0) then y = y + 5.5 * sh / 1080 + letters * lk + 3;
                    else y = y - 4 - (r.target and ring.cursor_h() or 0); end
                end
                local a, h = height(r, k, w, fs, now, join and not keep);
                local y1, y2 = y, y + a + h;
                if (join) then y1, y2 = y - a - ((dir < 0) and h or 0), y + ((dir > 0) and h or 0);
                elseif (dir < 0) then y1, y2 = y - a - h, y; end
                local half = w / 2;
                if (join and not keep) then half = max(half, (pname.width(cfg, r.name) or 0) * r.nm / 2); end
                local want = 0;
                if (cfg.apart ~= false and i ~= self_i and not r.target) then want = clear_of(np, cx - half, y1, cx + half, y2, theme.px(NUDGE)); end
                r.push = (r.at_tick == tick - 1) and (r.push + (want - r.push) * step) or want;
                r.at_tick = tick;
                -- names on names can't be read: of enemies and strangers mostly behind another plate, only the front one shows
                local back = cfg.apart ~= false and not r.target and i ~= self_i and not group_i[i] and not group_pet[i]
                    and hidden_by(np, cx - half, y1 - want, cx + half, y2 - want) > (r.back and 0.2 or 0.35);
                r.back = back;
                np = np + 1;
                local q = place[np];
                if (q == nil) then q = {}; place[np] = q; end
                q.keep = keep;
                q.i, q.r, q.w, q.k, q.cx, q.y = i, r, w, k, cx, floor(y - r.push + 0.5);
                q.x1, q.y1, q.x2, q.y2 = cx - half, y1 - want, cx + half, y2 - want;
                if (back) then q.x1, q.x2 = -9999, -9999; end   -- (nothing makes room for it)
                q.back = back;
                q.out = covered(cx - w / 2, y1 - r.push, cx + w / 2, y2 - r.push);
            end
        end
    end

    for o = np, 1, -1 do   -- your target last: nearer ones on top
        local q = place[o];
        local i, r = q.i, q.r;
        if (not q.out) then
            local name = nil;
            if (q.keep) then name = '';
            elseif (join) then
                -- your own: if the game clears the bit again within its own frame, the name stays the game's
                if (i == self_i and owned[i] == r.sid) then
                    r.lost = (band(ent:GetRenderFlags2(i) or 0, NAME_BIT) == 0) and (r.lost or 0) + 1 or 0;
                    if (r.lost >= 10) then r.fought = true; end
                end
                name = take_name(ent, i, r.sid) and r.name or '';
                local game = cfg.name_col ~= 'meeb' and pname.COL or nil;
                if (game and i == self_i) then r.col = game.you;
                elseif (r.kind == 'mob') then
                    local cl = band(ent:GetClaimStatus(i) or 0, 0xFFFF);
                    r.col = (cl == 0) and (game and game.free or FREE) or (group_low[cl] and OURS or OTHERS);
                elseif (r.kind == 'npc') then r.col = game and game.npc or NPC;
                elseif (r.kind == 'pal') then r.col = game and game.party or PARTY;
                else r.col = in_party[r.sid] and (game and game.party or PARTY) or (group[r.sid] and ALLY or (game and game.pc or PLAYER)); end
            end
            if (not q.back) then
                local peak = draw_plate(dl, r, q.cx, q.y, dir, q.k, q.w, name, now);
                if (join and r.target) then   -- the target cursor on top of it, from the next frame on
                    local _, cy = ring.head_at(ent, i, 1);
                    if (cy ~= nil) then ring.cursor_room(i, cy - (peak - 2) / fy); end
                end
            end
            shown_n = shown_n + 1;
        end
    end
end

-- a bad frame is skipped; three in a row and the caller's guard turns nameplates off and says so
function M.render(ring)
    if (not M.on()) then shown_n = 0; return; end
    local t0 = clock.now();
    shown_n, tick = 0, tick + 1;
    mobdebuff.follow = cfg.debuffs ~= false and (cfg.players ~= 'off' or cfg.pals ~= 'off');
    ring.cursor_room(nil);
    local ok, err = pcall(frame, ring);
    font_off();
    if (ok) then release(false); end   -- the game's own name again where there is no plate now
    local ms = (clock.now() - t0) * 1000;
    cost.sum, cost.n, cost.worst = cost.sum + ms, cost.n + 1, max(cost.worst, ms);
    if (t0 - cost.at >= 2 or t0 < cost.at) then
        cost.avg, cost.top, cost.sum, cost.n, cost.worst, cost.at = cost.sum / cost.n, cost.worst, 0, 0, 0, t0;
    end
    if (ok) then fails = 0; return; end
    fails = fails + 1;
    if (fails >= 3) then M.restore(); error(err, 0); end
end

------------------------------------------------------------
-- the command and the settings page
------------------------------------------------------------
function M.cost_line()
    return ('Nameplates: %d shown, %.2f ms a frame (longest %.2f in the last 2 seconds).'):format(shown_n, cost.avg, cost.top);
end

-- what was read for the target, to send when a plate sits wrong
function M.probe()
    local tg = AshitaCore:GetMemoryManager():GetTarget();
    local i = tg:GetTargetIndex(tg:GetIsSubTargetActive() == 1 and 1 or 0) or 0;
    local ent, ring = AshitaCore:GetMemoryManager():GetEntity(), require('modules/ring');
    if (i == 0 or kind_of(ent, i) == nil or ring.head_begin() == nil) then return 'Nameplates: target something first, not yourself.'; end
    local r = rec[i] or {};
    local h, w, idle, fight = ring.size_of(ent, i);
    local sx, sy, depth, ppy = ring.head_at(ent, i, r.grown);
    local _, cy = ring.head_at(ent, i, 1);
    local function n(v) return (v ~= nil) and ('%.2f'):format(v) or '?'; end
    return ('Nameplates probe: %s box %s x %s, model %s / %s, size %s, depth %s, px a yalm %s, point %s (%s), bar %s, name flags %X%s.'):format(
        (ent:GetName(i) or '?') .. ' (' .. kind_of(ent, i) .. ')', n(h), n(w), n(idle), n(fight), n(r.grown), n(depth), n(ppy), n(sy), n(cy), n(r.w),
        ent:GetRenderFlags2(i) or 0, (owned[i] ~= nil) and ' (hidden by MeebUI)' or '');
end

local SHOW = { target = 'your target only', engaged = 'your target and enemies fighting your group', all = 'every enemy in range' };
local KINDS = { players = { 'players', 'Players' }, trusts = { 'pals', 'Trusts and pets' }, pets = { 'pals', 'Trusts and pets' }, npcs = { 'npcs', 'NPCs' } };
local KIND_SHOW = { off = 'no plates', target = 'only your target', group = 'your group\'s', all = 'all in range' };
local BARS = { hp = { 'mob_bar', 'enemies' }, partyhp = { 'pc_bar', 'you, party and trusts' }, pethp = { 'pet_bar', 'pets' } };
local BAR_SAY = { target = 'only your target', all = 'all with a plate', always = 'always', hurt = 'when hurt', off = 'off' };
-- a whole look at once: 'game', or 'small', plain in meeb's colours
local function set_look(v)
    local small = v == 'small';
    cfg.look, cfg.name_size = v, 100;
    cfg.letters, cfg.outline, cfg.name_col = small and 'close' or 'wide', small and 'thin' or 'thick', small and 'meeb' or 'game';
    save();
end
local NAMES = { wide = { 'letters', 'wide', 'wide letters' }, close = { 'letters', 'close', 'close letters' }, thin = { 'outline', 'thin', 'thin outline' },
    thick = { 'outline', 'thick', 'thick outline' }, game = { 'name_col', 'game', 'the game\'s colours' }, meeb = { 'name_col', 'meeb', 'meeb\'s colours' } };
local PARTS = { percent = { 'pct', 'HP %' }, debuffs = { 'debuffs', 'Debuffs' }, buffs = { 'buffs', 'Buffs' },
    times = { 'times', 'Time left' }, action = { 'act', 'Action bar' }, distance = { 'dist', 'Distance' }, border = { 'edge', 'Border round your target\'s bar' }, name = { 'name', 'meeb draws the name' },
    bysize = { 'by_size', 'Size by enemy' },
    apart = { 'apart', 'Pushed apart' }, me = { 'you', 'Over your own name' }, othershp = { 'bar_all', 'HP bar on everyone else with a plate' }, marks = { 'marks', 'The game\'s names on players' } };

-- /mui plates [on|off | target|engaged|all | up|down [px] | under|above | name|bysize|percent|debuffs|buffs|times|action|distance|border|apart|me|marks|othershp|names [...] |
--   players|trusts|npcs off|target|group|all | hp target|all|off | partyhp|pethp always|hurt|target|off | cost | probe | demo]
function M.command(a, b)
    if (cfg == nil) then return nil; end
    if (a == nil or a == 'on' or a == 'off') then
        if (a == nil) then cfg.on = not cfg.on; else cfg.on = (a == 'on'); end
        save();
        if (not cfg.on) then M.restore(); return 'Nameplates off.'; end
        read_plugin(os.clock(), true);
        return ('Nameplates on (alpha, untested): %s. Too high or low? /mui plates down 5 or up 5. More in Settings > Nameplates.')
            :format(SHOW[cfg.show] or SHOW.engaged);
    elseif (SHOW[a] ~= nil) then
        cfg.show = a; save();
        return 'Nameplates on ' .. SHOW[a] .. (cfg.on and '.' or '. They are off: /mui plates');
    elseif (a == 'up' or a == 'down') then
        local n = tonumber(b) or 5;
        local key = (cfg.name ~= false) and 'up' or 'lift';
        cfg[key] = max(-200, min(200, (tonumber(cfg[key]) or 0) + ((a == 'up') and n or -n)));
        save();
        return ('Nameplates moved %s. Now %+d px.'):format(a, cfg[key]);
    elseif (a == 'under' or a == 'above') then
        cfg[(cfg.name ~= false) and 'icons' or 'side'] = a; save();
        return ((cfg.name ~= false) and 'Icons and actions ' or 'Nameplates ') .. a .. ' the name.';
    elseif (BARS[a] ~= nil) then
        local p, v = BARS[a], b and tostring(b):lower() or nil;
        if (v == nil) then v = (cfg[p[1]] ~= 'off') and 'off' or M.defaults[p[1]]; end
        local say = BAR_SAY[v];
        if (say == nil or ((a == 'hp') and (v == 'always' or v == 'hurt')) or (a ~= 'hp' and v == 'all')) then
            return '/mui plates ' .. a .. ((a == 'hp') and ' target | all | off' or ' always | hurt | target | off');
        end
        cfg[p[1]] = v; save();
        return ('Nameplates: HP bar on %s, %s.'):format(p[2], say);
    elseif (KINDS[a] ~= nil) then
        local p, v = KINDS[a], b and tostring(b):lower() or nil;
        if (v == nil or v == 'on') then v = (v == nil and cfg[p[1]] ~= 'off') and 'off' or M.defaults[p[1]]; end
        if (KIND_SHOW[v] == nil or (p[1] == 'npcs' and v == 'group')) then return '/mui plates ' .. a .. ' off | target' .. ((p[1] == 'npcs') and '' or ' | group') .. ' | all'; end
        cfg[p[1]] = v; save();
        return ('Nameplates: %s, %s.'):format(p[2], KIND_SHOW[v]);
    elseif (a == 'names') then
        local v = b and tostring(b):lower() or '';
        if (tonumber(v)) then cfg.name_size = max(50, min(200, floor(tonumber(v)))); save(); return ('Nameplates: names at %d %% of the game\'s size.'):format(cfg.name_size); end
        if (v == 'big' or v == 'small') then set_look((v == 'big') and 'game' or 'small'); return 'Nameplates: names ' .. ((v == 'big') and 'close to the game\'s.' or 'small, in meeb\'s colours.'); end
        local q = NAMES[v];
        if (q == nil) then return '/mui plates names 100 (size) | wide | close | thin | thick | game | meeb | big | small'; end
        cfg[q[1]] = q[2]; save();
        return ('Nameplates: names, %s.'):format(q[3]);
    elseif (PARTS[a] ~= nil) then
        local p = PARTS[a];
        cfg[p[1]] = not cfg[p[1]]; save();
        return ('Nameplates: %s %s.'):format(p[2], cfg[p[1]] and 'on' or 'off');
    elseif (a == 'cost') then
        return M.cost_line() .. ((plugin.font ~= nil) and (' Nameplate plugin: letters %d px.'):format(plugin.font) or ' Nameplate plugin: not loaded.');
    elseif (a == 'probe') then
        return M.probe();
    elseif (a == 'demo') then
        demo = not demo;
        return 'Nameplates: sample icons and action ' .. (demo and 'on every plate shown. Again to stop.' or 'off.');
    end
    return '/mui plates: on | off | target | engaged | all | up 5 | down 5 | under | above | name | bysize | percent | debuffs | buffs | times | action | distance | border | apart | players off/target/group/all | trusts (the same) | npcs off/target/all | hp target/all/off | partyhp, pethp always/hurt/target/off | othershp | me | marks | names 100/wide/close/big/small/thin/thick/game/meeb | cost | probe | demo';
end

local function check(label, key)
    local v = { cfg[key] == true };
    if (imgui.Checkbox(label, v)) then cfg[key] = v[1]; save(); end
end
local function num(label, key, lo, hi, o)
    o = o or {}; o.int, o.def = true, M.defaults[key];
    local n = W.number(label, cfg[key], lo, hi, o);
    if (n ~= nil) then cfg[key] = n; save(); end
end
local SHOW_ITEMS = { { 'target', 'Target' }, { 'engaged', 'Fighting you' }, { 'all', 'All nearby' } };
local KIND_ITEMS = { { 'off', 'Off' }, { 'target', 'Target' }, { 'group', 'Your group' }, { 'all', 'All nearby' } };
local NPC_ITEMS = { KIND_ITEMS[1], KIND_ITEMS[2], KIND_ITEMS[4] };
local SIDE_ITEMS = { { 'under', 'Under the name' }, { 'above', 'Above the name' } };

local LOOK_ITEMS = { { 'game', 'Like the game\'s' }, { 'small', 'Small, plain' } };
local WIDE_ITEMS = { { 'wide', 'Wide' }, { 'close', 'Close' } };
local LINE_ITEMS = { { 'thin', 'Thin' }, { 'thick', 'Thick' } };
local COL_ITEMS = { { 'game', 'The game\'s' }, { 'meeb', 'meeb\'s' } };
local BAR_ITEMS = { { 'always', 'Always' }, { 'hurt', 'When hurt' }, { 'target', 'Target' }, { 'off', 'Off' } };
local MOB_BAR_ITEMS = { { 'target', 'Target' }, { 'all', 'Every plate' }, { 'off', 'Off' } };
local function pick(label, items, key, id, tip)
    local p = W.choice_row(label, items, cfg[key], id, imgui.GetFontSize() * 9);
    if (tip ~= nil) then W.hover(tip); end
    if (p ~= nil) then cfg[key] = p; save(); end
end
local function page()
    if (cfg == nil) then return; end
    W.section('Nameplates', 'Name, HP and debuffs over enemies, players, trusts and NPCs, beside the target bar.');
    local v = { cfg.on == true };
    if (imgui.Checkbox('Nameplates##plates_on', v)) then cfg.on = v[1]; if (not cfg.on) then M.restore(); end read_plugin(os.clock(), true); save(); end
    W.hover('Off by default. /mui plates');

    W.section('Enemies');
    pick('Show on', SHOW_ITEMS, 'show', 'plates_show', 'Fighting you: your target, enemies your party or alliance claimed, and any that hit one of you or were hit in the last 20 seconds.');
    pick('HP bar', MOB_BAR_ITEMS, 'mob_bar', 'plates_mobbar', 'The others show name, debuffs and buffs.');
    check('Buffs##plates_buffs', 'buffs');
    imgui.SameLine();
    check('Border on your target##plates_edge', 'edge');
    check('Action bar while it casts or readies a skill##plates_act', 'act');

    W.section('Party and players');
    pick('Players', KIND_ITEMS, 'players', 'plates_pc', 'Your group: party and alliance.');
    pick('Party HP bar', BAR_ITEMS, 'pc_bar', 'plates_pcbar', 'You, your party and its trusts. Always: at 100 % too.');
    check('HP bar on everyone else too##plates_barall', 'bar_all');
    W.hover('Alliance, other players and their trusts. Off: only on your target.');
    check('On yourself too##plates_me', 'you');
    check('Keep the game\'s names on players##plates_marks', 'marks');
    W.hover('HP and debuffs go over it. Off: meeb\'s, set under Names below.');

    W.section('Trusts, pets and NPCs');
    pick('Trusts, pets', KIND_ITEMS, 'pals', 'plates_pal');
    pick('Pet HP bar', BAR_ITEMS, 'pet_bar', 'plates_petbar', 'Your group\'s pets.');
    pick('NPCs', NPC_ITEMS, 'npcs', 'plates_npc', 'Name and debuffs, no HP bar.');

    W.section('On every plate');
    check('HP % on the bar##plates_pct', 'pct');
    imgui.SameLine();
    check('Distance##plates_dist', 'dist');
    check('Debuffs##plates_debuffs', 'debuffs');
    W.hover('Your party\'s come from the game. On everyone else, only those seen to land near you.');
    imgui.SameLine();
    check('Time left##plates_times', 'times');
    W.hover('Estimates. Yellow: it may have been resisted. The game gives no times for your party\'s.');
    num('Icons in a row##plates_row', 'per_row', 1, 8);
    num('Rows##plates_rows', 'rows', 1, 6);
    W.hover('What doesn\'t fit is counted, like +3.');

    W.section('Names');
    check('meeb draws the name##plates_name', 'name');
    W.hover('The game\'s own name is hidden for those that have a plate, everyone else keeps theirs. Off: the plate goes beside the game\'s name.');
    local lk = W.choice_row('Look', LOOK_ITEMS, cfg.look, 'plates_look', imgui.GetFontSize() * 9);
    W.hover('Sets the choices below in one go.');
    if (lk ~= nil) then set_look(lk); end
    num('Name size %##plates_nsize', 'name_size', 50, 200, { step = 5 });
    pick('Letters', WIDE_ITEMS, 'letters', 'plates_letters');
    pick('Outline', LINE_ITEMS, 'outline', 'plates_outline');
    pick('Name colours', COL_ITEMS, 'name_col', 'plates_ncol');
    require('modules/fontpick').setting('Font', 'plates', theme.px(13), 'The nameplates\' text. No pick: the target bar\'s font.');

    W.section('Place and size');
    local side = (cfg.name ~= false) and 'icons' or 'side';
    pick((cfg.name ~= false) and 'Icons go' or 'Place', SIDE_ITEMS, side, 'plates_side');
    num('Move up or down##plates_lift', (cfg.name ~= false) and 'up' or 'lift', -200, 200);
    W.hover('Pixels. More: higher.');
    check('Keep plates apart##plates_apart', 'apart');
    W.hover('Plates that would lie on each other move up a little, never far from the head. Yours and your target\'s keep their place.');
    check('Size by how big they look##plates_bysize', 'by_size');
    W.hover('Small ones far away get a small plate, big ones a wider one. Off: all the same.');
    num('Size %##plates_size', 'size', 50, 200, { step = 5 });
    num('Bar width##plates_width', 'width', 50, 240, { step = 2 });
    num('At most##plates_max', 'max', 1, 30);
    W.hover('Your target always has one, then enemies, then your group, then the rest, nearest first.');
    num('Range##plates_range', 'range', 5, 50);
    W.hover('Yalms.');

    W.section('Reset');
    if (W.confirm('Reset nameplates', 'plates_reset')) then
        for k, d in pairs(M.defaults) do if (k ~= 'on') then cfg[k] = d; end end
        save();
    end
    if (cfg.on) then imgui.TextDisabled(M.cost_line()); end
end
M.page = page;

return M;
