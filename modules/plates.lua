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
*   The plate stands on that point: bar at the bottom, then the name and action, so nothing of it covers the
*   enemy; the target cursor stands on it (ring.cursor_ui).
* Size (by_size, on): about as wide as the enemy looks on screen, between a smallest readable width and Bar width,
*   which grows with the square root of a big enemy's width (2 yalms: as set).
* What: HP from the entity; debuffs and buffs from modules/mobdebuff.lua (kept for every mob seen, the times are
*   estimates); actions from modules/acts.lua (0x028, every actor).
* Others: players, trusts and pets, and NPCs have plates of their own (players, pals, npcs), with debuffs and no buffs,
*   and no HP bar on NPCs. You too, unless turned off.
*   What is known of their debuffs: your party's from the game's own list (0x076, no times); everyone else's (alliance,
*   trusts, strangers) only from what was seen to land and wear off near you (mobdebuff.lua), as on enemies.
* In a crowd (apart): who fits at a normal place shows, the rest fold into a "+4" chip at the left of your plate (your party) or at the pile
*   (enemies, with how many sleep): platecrowd.lua, tidy.fold. Point at one for the list. A folded one costs a few reads a second.
* Boxes (tidy.colour): one behind each plate, in the target bar's colours by kind (theme.KIND); enemies' dark. All enemies' bars and icons are
*   drawn before their names; everybody else whole, the near ones over the far ones; you; then your target's.
* A party member you target is marked where it is (tidy.marked), with a frame and a crystal at its side.
* Luopans: only your own has a plate (luopans: everyone's). The game shows no name on one (GordianXI issue 825, from retail;
*   LandSandBoat petutils.cpp gives it the hide-name flag 0x08). It starts with a set HP that drains every tick (bg-wiki Luopan), so its
*   bar always shows unless pets have none.
* Your group's casts (pc_act): the spell and its bar in the plate's box, under the HP bar; abilities and weapon skills flash.
* Skillchains (chain): what the target bar's skillchain window shows, from the same modules/mobmarks.lua.
* Icons (icons): beside name and bar, one row level with them. Libra has them close under its bar,
*   with the time beside each (Draylo's addon, looked at 12-27).
* Your target among many (fade): full size and strength, in front; other enemies smaller and fainter.
* A dead enemy's name stays hidden when it had a plate: the game's grey one only adds to the pile.
* Who (show): 'target'; 'engaged' = the target, mobs your party or alliance has claimed, and mobs that acted on one
*   of you or that one of you acted on in the last ENGAGED_S seconds; 'all' = every mob in range.
* Under everything: drawn on ImGui's background list (below every ImGui window). The game's own windows are drawn
*   before that, so a plate that would lie on one, or on a MeebUI window, is left out.
* Cost: who is drawn is looked at 4 times a second, the whole entity table in slices for who is new (step_sweep); only the plates shown are read and drawn each frame; icons
*   and times are gathered 4 times a second. /mui plates cost prints the measured time.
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
local sicon     = require('modules/statusicon');
local W         = require('modules/widgets');
local pname     = require('modules/platename');
local nicon     = require('modules/nameicon');
local crowd     = require('modules/platecrowd');
local DL        = theme.DL;

-- Compiling this only costs: most of it is calls into the game and ImGui, which LuaJIT can't compile through, so it kept making pieces until its store was
-- full, threw all of them away and began again (outside the game, 18 enemies: 35 new pieces and 2.4 ms a frame, 6 to 7 ms the longest; without 0.35
-- and 0.6). That was the slow frame with "memory being freed" (12-28)
if (jit ~= nil and jit.off ~= nil) then jit.off(true, true); end
local M = {};

M.defaults = T{
    on       = false,       -- the whole thing
    show     = 'engaged',   -- 'target' | 'engaged' | 'all'
    party    = 'hurt',      -- your party and alliance, their trusts and pets: 'always' | 'hurt' (low on HP, or your target) | 'target' | 'off'
    players  = 'target',    -- everyone else: 'off' | 'target' | 'all'
    pals     = 'target',    -- their trusts and pets: the same ('off': your group's too)
    luopans  = false,       -- everyone's luopan too (else only your own)
    npcs     = 'target',    -- 'off' | 'target' | 'all'
    -- the HP bar. Your target has one unless its kind says 'off'
    mob_bar  = 'engaged',   -- enemies: 'target' | 'engaged' (as show) | 'all' | 'off'
    rev      = 4,           -- which defaults these settings have seen (set_cfg)
    pc_bar   = 'always',    -- you, your party and its trusts: 'always' | 'hurt' (below 100 %) | 'target' | 'off'
    pet_bar  = 'target',    -- your group's pets: the same
    bar_all  = false,       -- everyone else with a plate: true: always, false: only as your target
    you      = true,        -- a plate for yourself too
    bazaar   = true,        -- the word Bazaar at players who have one, on plates, small names and the game's own names (tidy.shops)
    linkshell = false,      -- the game's linkshell pearl there, in the shell's colour
    stars    = false,       -- the three stars over a player whose job is mastered; off: the game's names have none either
    apart    = true,        -- a crowd: who fits shows, the rest fold into a +N
    max      = 18,          -- at most this many plates, yours, your party's and your target's not counted (nearer); the rest: a small name
    range    = 30,          -- yalms
    pct      = true,        -- HP % on it
    debuffs  = true,
    buffs    = true,
    times    = true,        -- time left under each icon
    per_row  = 4,           -- icons in a row
    rows     = 3,           -- rows at most; the rest is counted (+3)
    act      = true,        -- what an enemy is casting or readying
    pc_act   = true,        -- what your group casts or uses (not you)
    th       = true,        -- Treasure Hunter on your target's plate, as the target bar has it
    chain    = true,        -- skillchain and burst window: a strip under your target's plate, small tags at others'
    edge     = false,       -- a light border round your target's bar
    fade     = true,        -- with an enemy targeted, the other enemies' plates smaller and half as strong
    dist     = false,       -- distance beside the bar
    name     = true,        -- meeb draws the name, the game's own is hidden for enemies with a plate
    look     = 'game',      -- 'game': as big as the game's name is there; 'small': one small size
    name_size = 100,        -- % of that
    letters  = 'wide',      -- set apart as the game's, or 'close'
    outline  = 'thick',     -- 'thin' | 'thick'
    name_col = 'game',      -- 'game' | 'meeb': whose colours for the names
    by_size  = true,        -- as big as the enemy looks
    icons    = 'beside',    -- name on: the icons 'beside' name and bar, or, with the action, 'above' the name or 'under' the bar
    side     = 'under',     -- name off: the plate 'under' or 'above' the game's name
    up       = 0,           -- px up (+) or down (-), name on
    lift     = 0,           -- px up (+) or down (-), name off
    width    = 96,          -- the bar's width, px at normal size
    size     = 100,         -- %
};

local cfg = nil;
local NEAR = 20 ^ 2;   -- yalms: a name of the game's can lie on your target's plate from here
local ROUND, MAX_INDEX = 0.8, 0x8FF;   -- (seconds for one look at every place in the entity table)
local ENGAGED_S = 20;
local floor, max, min, sqrt, band = math.floor, math.max, math.min, math.sqrt, bit.band;

local cand, ncand = {}, 0;          -- the last whole sweep: { i, d } (d: yalms squared), nearest first
local sweep = { bn = 0, bm = 0, blist = {}, bnew = {}, i = 1, n = 0, list = {}, known = {}, has = {}, nk = 0, at = 1, t = 0, began = 0, per = 1 };
function sweep.know(i) if (i ~= nil and i > 0 and i <= MAX_INDEX and not sweep.has[i]) then sweep.has[i] = true; sweep.nk = sweep.nk + 1; sweep.known[sweep.nk] = i; end end
local bare = { n = 0, m = 0, list = {}, new = {}, under = {}, seen = {}, at = -10, k = 0, cuts = 0 };   -- near you without a plate: their game names (hide_under)
local rec = {};                     -- entity index -> what its plate shows
local hit = {};                     -- mob server id -> os.clock() of the last action between it and your group
local group, group_low, group_at = {}, {}, -10;   -- (group_i, group_pet: their entity indexes, their pets')
local group_i, group_pet, in_party, self_i, my_pet = {}, {}, {}, 0, 0;
   -- group: server ids of party and alliance; group_low: their low 16 bits (claim ids)
local cut, ncut, cut_at = {}, 0, -10;             -- rects to keep clear, x1 y1 x2 y2 in px
local shown_n, cost = 0, { sum = 0, n = 0, worst = 0, avg = 0, top = 0, at = 0 };
-- The slowest frame since loading and what it was at, for one line on the page (the dev, 12-27: 9 ms once, in a pull). go(name): the
-- work from here on counts as that
local slow = { ms = 0, at = 0, step = nil, t = 0, long = 0, name = '', worst = nil };
slow.rec = require('modules/perf');   -- (the recorder: /mui perf)
function slow.go(name)
    if (slow.rec.on) then slow.rec.step(name); end
    local t = clock.now();
    if (slow.step ~= nil and t - slow.t > slow.long) then slow.long, slow.name = t - slow.t, slow.step; end
    slow.step, slow.t = name, t;
end
-- how many plates are looked at again in this frame: a few, or those due at the same time make a slow frame. A new one always is. new: pictures
-- made, ink: letters drawn for the first time at a size (ImGui draws each into its font picture then, which is what makes a new pull slow)
local turns = { icons = 0, size = 0, new = 0, ink = 0, fresh = 0 };
local ready;                -- (below, at the fonts)
-- the icon the pointer is on (its name, time and a bigger picture)
local hov = { x = 0, y = 0, moved = -10, near = false, now = 0, r = nil, k = 0, seen = -10, names = {}, ix = 0, iy = 0, is = 0, ax = 0, ay = 0, on = nil, kid = 0 };
-- how bad it is to have, worst first: doom, petrified, asleep, charmed, terror, stunned, paralyzed, silenced, amnesia, mute, curse, plague,
-- bound, slowed, heavy, weak, blind, disease, poison. The rest after them
local BAD = {}; for k, id in ipairs({ 15, 7, 18, 2, 19, 193, 14, 17, 28, 10, 4, 6, 16, 29, 9, 20, 30, 31, 11, 13, 12, 1, 5, 8, 3 }) do BAD[id] = k; end
local fails, demo = 0, false;
local plugin = { at = -100, font = nil };         -- the Nameplate plugin's letter height, nil: not loaded

function M.on() return cfg ~= nil and cfg.on == true; end
-- Your target and the target bar (bar.lua's bar_offplate). view.on: your target is on the screen, whatever its plate does (a plain name, folded, your
-- own switched off, its head over the screen's top: the dev, 12-28, saw the bar with the target in plain sight), or its plate is. It counts as back
-- a little further in than where it left (view.edge), so the bar doesn't blink at the screen's edge.
-- M.shows, asked each frame by the bar: true, and it stays away: while the target is in view, and until it has been out of view for OUT seconds
-- since this target came. Counted in frames of 0.1 s at most: a frame that hangs is not time out of view.
local view = { sid = 0, on = false, n = 0, key = nil, asked = -10, out = 0, OUT = 0.5, edge = 0 };   -- (n: frames the last look holds for)
function M.shows(sid)
    if (not M.on()) then return false; end
    local now = os.clock();
    local dt = now - view.asked;
    if (sid ~= view.key or dt > 0.3 or dt < 0) then view.key, view.out, dt = sid, 0, 0; end
    view.asked = now;
    if (view.on and view.sid == sid and view.n > 0) then view.n, view.out = view.n - 1, 0; else view.out = view.out + min(dt, 0.1); end
    return view.out < view.OUT;
end
local function set_view(sid, seen) view.sid, view.on, view.n = sid, seen, 2; end
-- it is off the screen or behind something, not only without a plate: the target bar then stands in for the plate (M.mark_box)
function M.away(sid) return M.on() and view.sid == sid and view.away == true and not view.on; end
function M.want_debuffs() return M.on() and (cfg.debuffs ~= false or cfg.buffs ~= false); end
function M.want_chain() return M.on() and cfg.chain ~= false; end
function M.want_th() return M.on() and cfg.th ~= false; end
function M.want_acts() return M.on() and (cfg.act ~= false or cfg.pc_act ~= false); end

local function save() pcall(settings.save, 'plates'); end

------------------------------------------------------------
-- the game's own name, hidden for an enemy with a plate
------------------------------------------------------------
local NAME_BIT = 0x08;
local owned, mark, tick = {}, {}, 0;    -- entity index -> server id whose bit is ours; -> the frame it last had a plate

-- true when the name is meeb's to draw; false: the game hides this one's name by itself. It does so for NPCs and enemies (XiPackets 0x000E), never
-- for players (0x000D): one of those with the bit on has it from an addon, as from a MeebUI that ended without giving it back, and yours is only
-- cleared with your next update (the dev, 12-28, after a reload in town: neither the game's name nor ours over yourself)
local function take_name(ent, i, sid)
    if (bare.closed) then return false; end
    local f = ent:GetRenderFlags2(i) or 0;
    if (band(f, NAME_BIT) == 0) then
        ent:SetRenderFlags2(i, bit.bor(f, NAME_BIT));
        owned[i] = sid;
    elseif (owned[i] == nil and (i < 0x400 or i > 0x6FF)) then return false;
    else owned[i] = sid; end   -- (the slot's next mob: still our bit)
    mark[i] = tick;
    return true;
end
-- back to the game: those without a plate this frame, or all
local function release(all)
    if (next(owned) == nil) then return; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i in pairs(owned) do
        -- (a dead enemy's stays hidden until it is gone or up again)
        if (all or (mark[i] ~= tick and not ((ent:GetHPPercent(i) or 0) == 0 and ent:GetServerId(i) == owned[i]
            and band(ent:GetSpawnFlags(i) or 0, 0x11) == 0x10 and band(ent:GetRenderFlags0(i) or 0, 0x200) ~= 0))) then
            local f = ent:GetRenderFlags2(i) or 0;
            if (band(f, NAME_BIT) ~= 0) then ent:SetRenderFlags2(i, band(f, bit.bnot(NAME_BIT))); end
            owned[i], mark[i] = nil, nil;
        end
    end
end
function M.close() M.restore(); bare.closed = true; end   -- MeebUI ends: a frame drawn after this takes no name any more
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
    -- (12-27: new defaults, the bar on every enemy fighting you and the icons beside the name; the old ones saved before that move over)
    if (t ~= nil and (tonumber(t.rev) or 0) < 1) then
        t.rev = 1;
        if (t.mob_bar == 'target') then t.mob_bar = 'engaged'; end
        if (t.icons == 'above') then t.icons = 'beside'; end
        if (t.marks == true) then t.name = false; end   -- (the game's names on players: now one choice for all)
        t.marks = nil;
    end
    -- (12-27, later: bazaar and linkshell each their own, the dev wants only the bazaar; the bar on the game's names sits under its name now, so
    -- a move saved from before would put it on someone else's)
    if (t ~= nil and (tonumber(t.rev) or 0) < 2) then t.rev = 2; t.icons_ls = nil; t.bazaar, t.linkshell, t.lift = true, false, 0; end
    if (t ~= nil and (tonumber(t.rev) or 0) < 3) then t.rev = 3; if (t.max == 12) then t.max = 18; end end   -- (12-27: they cost less, and the names past it stood over the plates)
    -- (12-28: your group has a choice of its own, "party only on target": 'group' there is no more. Who had players off, only as target or all keeps that)
    if (t ~= nil and (tonumber(t.rev) or 0) < 4) then
        t.rev = 4;
        if (t.players == 'off' or t.players == 'target') then t.party = t.players; elseif (t.players == 'all') then t.party = 'always'; end
    end
    if (t ~= nil and t.players == 'group') then t.players = 'target'; end
    if (t ~= nil and t.pals == 'group') then t.pals = 'target'; end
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
    turns.many = 0;
    local pt = AshitaCore:GetMemoryManager():GetParty();
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    self_i = pt:GetMemberTargetIndex(0) or 0;
    my_pet = (self_i ~= 0) and ent:GetPetTargetIndex(self_i) or 0;
    for m = 0, 17 do
        if (pt:GetMemberIsActive(m) ~= 0) then
            local at = pt:GetMemberTargetIndex(m) or 0;
            if (at ~= 0 and at <= MAX_INDEX and ent:GetServerId(at) == pt:GetMemberServerId(m)) then
                group_i[at] = true; sweep.know(at);
                local pet, fellow = ent:GetPetTargetIndex(at) or 0, ent:GetFellowTargetIndex(at) or 0;
                if (pet ~= 0) then group_pet[pet] = true; sweep.know(pet); end
                if (fellow ~= 0) then group_pet[fellow] = true; sweep.know(fellow); end
            end
            local id = pt:GetMemberServerId(m);
            if (id ~= nil and id ~= 0) then
                group[id], group_low[band(id, 0xFFFF)] = true, true;
                if (m < 6) then in_party[id] = m; turns.many = turns.many + 1; end   -- (its place in the list; you: 0)
            end
        end
    end
end

-- 0x028: a group member acting on something, or something acting on one, marks it as engaged. Zone (0x00A): all over.
function M.packet_in(e)
    if (e.id == 0x00A) then turns.fight = nil; hit, rec, cand, ncand, sweep.i, sweep.n, owned = {}, {}, {}, 0, 1, 0, {}; sweep.known, sweep.has, sweep.nk, sweep.at, sweep.began = {}, {}, 0, 1, 0; bare.n, bare.m, bare.under = 0, 0, {}; return; end
    if (e.id == 0x00D or e.id == 0x037) then if (M.on()) then pname.packet(e, cfg.stars ~= true); end return; end
    if (e.id ~= 0x028 or not M.on()) then return; end
    local a = parse_action(e);
    if (a == nil) then return; end
    local now = os.clock();
    if (group[a.actor]) then
        for _, t in ipairs(a.targets) do if (not group[t.id]) then hit[t.id] = now; if (t.id >= 0x1000000) then turns.fight = now; sweep.know(band(t.id, 0xFFF)); end end end
    else
        for _, t in ipairs(a.targets) do if (group[t.id]) then hit[a.actor] = now; if (a.actor >= 0x1000000) then turns.fight = now; sweep.know(band(a.actor, 0xFFF)); end break; end end
    end
end

------------------------------------------------------------
-- which mobs
------------------------------------------------------------
-- who gets a plate first: your party (0; always, also over the limit), enemies fighting you or casting (1), the alliance (2), other enemies (3),
-- everyone else (4), nearest first. Your party always in the same order: boxes on one spot would swap places all the time
local function nearer(a, b)
    if (a.p ~= b.p) then return a.p < b.p; end
    if (a.p == 0) then return a.i < b.i; end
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
local function luopan(ent, i) return ent:GetName(i) == 'Luopan'; end
local function no_luopan(ent, i, kind) return kind ~= 'pc' and i ~= my_pet and cfg.luopans ~= true and luopan(ent, i); end
local function alive(ent, i, kind) return kind == 'npc' or (ent:GetHPPercent(i) or 0) > 0; end
-- fighting your group: claimed by one of you, one of your debuffs on it, or it hit one of you or was hit in the last ENGAGED_S seconds
local function engaged(ent, i, now)
    local cl = band(ent:GetClaimStatus(i) or 0, 0xFFFF);
    if (cl ~= 0 and group_low[cl]) then turns.fight = now; return true; end
    if (mobdebuff.ours(ent:GetServerId(i) or 0)) then return true; end   -- (slept or weakened by one of you, claimed or not)
    local h = hit[ent:GetServerId(i) or 0];
    return h ~= nil and now - h <= ENGAGED_S;
end
-- one of your group (your own luopan has a rule of its own), and low on HP: under 75 %, until 85 % again, so nothing blinks while it is cured
function sweep.mate(ent, i, kind)
    if (kind == 'pc') then return i ~= self_i and (group_i[i] == true or in_party[ent:GetServerId(i) or 0] ~= nil); end
    return kind == 'pal' and (group_pet[i] == true or group_i[i] == true or in_party[ent:GetServerId(i) or 0] ~= nil or group_i[ent:GetTrustOwnerTargetIndex(i) or 0] == true);
end
sweep.hurt = {};
function sweep.low(ent, i)
    local hp = ent:GetHPPercent(i) or 0;
    if (hp <= 0 or hp >= 85) then sweep.hurt[i] = nil; elseif (hp < 75) then sweep.hurt[i] = ent:GetServerId(i); end
    return sweep.hurt[i] ~= nil and sweep.hurt[i] == ent:GetServerId(i);
end
-- has a plate when it isn't the target
local function wanted(ent, i, kind, now)
    if (kind == 'mob') then
        if (cfg.show == 'all') then return true; elseif (cfg.show == 'target') then return false; end
        return engaged(ent, i, now);
    elseif (i == self_i) then return cfg.you == true;
    elseif (sweep.mate(ent, i, kind)) then
        if (kind == 'pal' and cfg.pals == 'off') then return false; end
        if (i == my_pet and luopan(ent, i)) then return cfg.party ~= 'off'; end
        return cfg.party == 'always' or (cfg.party == 'hurt' and sweep.low(ent, i));
    elseif (kind == 'pc') then return cfg.players == 'all';
    elseif (kind == 'pal') then return cfg.pals == 'all';
    end
    return cfg.npcs == 'all' and (ent:GetName(i) or '') ~= '' and (owned[i] ~= nil or band(ent:GetRenderFlags2(i) or 0, NAME_BIT) == 0);
end
local function off(ent, kind, i)
    if (i == self_i or kind == 'mob') then return false; elseif (kind == 'npc') then return cfg.npcs == 'off'; elseif (kind == 'pal' and cfg.pals == 'off') then return true; end
    if (sweep.mate(ent, i, kind)) then return cfg.party == 'off'; end
    return kind == 'pc' and cfg.players == 'off';
end

-- Most of the table's 2304 places are empty, and each look is a call into the game, which was over half of what a few plates cost (0.77 ms a frame
-- in the dev's game, 12-28). So who is drawn is kept in a list and gone through 4 times a second; the whole table takes ROUND seconds, for who is new.
-- One of your group, and an enemy in a fight with it, goes into the list at once (sweep.know).
function sweep.scan(ent, now)
    local s = sweep;
    local n = min(400, max(24, math.ceil((MAX_INDEX + 1) * min(0.2, max(0, now - s.t)) / ROUND)));
    s.t = now;
    for i = s.at, min(s.at + n - 1, MAX_INDEX) do
        if (not s.has[i] and band(ent:GetRenderFlags0(i) or 0, 0x200) ~= 0) then s.know(i); end
        s.at = i + 1;
    end
    if (s.at > MAX_INDEX) then s.at = 1; end
end
local function step_sweep(ent, now)
    sweep.scan(ent, now);
    local far = (tonumber(cfg.range) or 30) ^ 2;
    local s = sweep;
    if (s.i == 1) then   -- (about 4 rounds a second; not all of a big area in one frame)
        if (now - s.began < 0.25 and now >= s.began) then return; end
        s.began, s.per = now, min(8, math.ceil(s.nk / 15));
    end
    local last = min(s.i + s.per - 1, s.nk);
    for k = s.i, last do
        local i = s.known[k];
        local kind = kind_of(ent, i);
        if (kind == nil) then s.known[k] = 0; s.has[i] = nil; end
        if (kind == 'mob' and cfg.show == 'target' and alive(ent, i, kind)) then engaged(ent, i, now); end   -- (for tidy.calm)
        if (kind == 'mob' and not alive(ent, i, kind) and bare.m < 60) then bare.m = bare.m + 1; bare.new[bare.m] = i; end
        if (kind ~= nil and alive(ent, i, kind)) then
            local d = ent:GetDistance(i) or 9999;
            if (d <= 2500 and bare.m < 60) then bare.m = bare.m + 1; bare.new[bare.m] = i; end
            local want = d <= far and wanted(ent, i, kind, now) and not no_luopan(ent, i, kind);
            if (kind == 'pc' and not want and d <= far and i ~= self_i and cfg.bazaar ~= false and pname.shop(ent, i)) then   -- (the game's name stays, with the word over it)
                s.bm = s.bm + 1;
                local c = s.bnew[s.bm];
                if (c == nil) then c = {}; s.bnew[s.bm] = c; end
                c.i, c.d = i, d;
            end
            if (d <= far and (want or (d <= NEAR and view.at_i ~= nil and cfg.name ~= false and i ~= self_i and kind ~= 'npc' and not luopan(ent, i) and not s.mate(ent, i, kind)))) then   -- (your group without a plate: always the game's name)
                s.n = s.n + 1;
                local c = s.list[s.n];
                if (c == nil) then c = {}; s.list[s.n] = c; end
                -- (one that has a plate counts as a little nearer, so two at the limit don't take turns, each time with the other look of name)
                local r = rec[i];
                if (r ~= nil and r.at_tick ~= nil and tick - r.at_tick < 60) then d = d * 0.75; end
                local sid = ent:GetServerId(i) or 0;
                -- your party, then who casts, who fights you, the alliance, other enemies, the rest; 6: no plate, only looked at beside your target's
                local p = 5;
                if (not want) then p = 6;
                elseif (i == self_i or in_party[sid] or group_pet[i]) then p = 0;
                elseif (kind == 'mob') then
                    local e = acts.state(sid, now);
                    p = (e ~= nil and e.state == 'go') and 1 or (engaged(ent, i, now) and 2 or 4);
                elseif (group_i[i]) then p = 3; end
                c.i, c.d, c.p = i, d, p;
            end
        end
    end
    s.i = last + 1;
    if (s.i <= s.nk) then return; end
    local m = 0;   -- (who is gone leaves the list)
    for k = 1, s.nk do local i = s.known[k]; s.known[k] = nil; if (i ~= 0) then m = m + 1; s.known[m] = i; end end
    s.nk = m;
    for k = #s.list, s.n + 1, -1 do s.list[k] = nil; end
    table.sort(s.list, nearer);
    cand, s.list, ncand = s.list, cand, s.n;
    for k = #s.bnew, s.bm + 1, -1 do s.bnew[k] = nil; end
    table.sort(s.bnew, function (a, b) return a.d < b.d; end);
    s.blist, s.bnew, s.bn, s.bm = s.bnew, s.blist, s.bm, 0;
    s.i, s.n = 1, 0;
    bare.list, bare.new, bare.n, bare.m = bare.new, bare.list, bare.m, 0;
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

-- The game writes its names into the scene, so they show through MeebUI's see-through windows and sit on their rows (the dev,
-- 12-27, meeb Inventory). While the middle of one is under such a window it is hidden the way a plate's is; 10 looks a second.
local function hide_under(ent, ring, now)
    local u, seen = bare.under, bare.seen;
    if (now - bare.at >= 0.1 or now < bare.at) then
        bare.at = now;
        local ok, n = pcall(snap.cuts, mw);
        bare.cuts = ok and n or 0;
    end
    local n = bare.cuts;
    if (n == 0 or bare.n == 0) then if (next(u) ~= nil) then for i in pairs(u) do u[i] = nil; end end return; end
    -- (each one costs a dozen reads of the game: a few a frame, all of them within six)
    local vw, vh = ring.head_begin();
    for _ = 1, (vw ~= nil) and math.ceil(bare.n / 6) or 0 do
        bare.k = bare.k % bare.n + 1;
        local i = bare.list[bare.k];
        local x, y, _, ppy = ring.head_at(ent, i, 1);
        u[i], seen[i] = nil, now;
        if (x ~= nil) then
            x, y = x / vw, (y + 0.22 * ppy) / vh;
            for o = 0, (n - 1) * 4, 4 do
                if (x > mw[o + 1] and x < mw[o + 1] + mw[o + 3] and y > mw[o + 2] and y < mw[o + 2] + mw[o + 4] and (mw[o + 3] < 0.7 or mw[o + 4] < 0.7)) then
                    u[i] = ent:GetServerId(i); break;
                end
            end
        end
    end
    for i in pairs(u) do if (now - seen[i] > 1 or now < seen[i]) then u[i] = nil; end end   -- (not in the list any more)
    for i, sid in pairs(u) do if (ent:GetServerId(i) == sid) then take_name(ent, i, sid); end end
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
    if (not ok or on ~= true) then plugin.font, plugin.no_stars = nil, false; return; end
    if (plugin.font ~= nil and not force) then return; end   -- (its file only when it is new here, or plates are turned on)
    plugin.font, plugin.no_stars = 22, false;   -- its default
    pcall(function ()
        local f = io.open(AshitaCore:GetInstallPath() .. '\\config\\nameplate\\defaults.ini', 'r');
        if (f == nil) then return; end
        for line in f:lines() do
            local v = tonumber(line:match('^%s*FontSizeInPx%s*=%s*([%d%.]+)'));
            if (v ~= nil and v >= 1 and v <= 256) then plugin.font = v; end
            if (line:match('^%s*HideStars%s*=%s*[1-9]')) then plugin.no_stars = true; end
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
-- nor one that only an enemy has, from one of you: the samba dazes, Sepulcher to Dragon Breaker, Intervene, Odyllic Subterfuge, Rayke (mobdebuff_data.lua)
local ON_ENEMY = { [378] = true, [379] = true, [380] = true, [463] = true, [464] = true, [465] = true, [466] = true, [496] = true, [509] = true, [571] = true };
local function is_buff(id) return not IS_DEBUFF[id] and not ON_ENEMY[id] and not ((id >= 386 and id <= 400) or (id >= 448 and id <= 452)); end

local DEMO_IDS = { { 13, 4, 134, 5, 6, 12, 194, 192, 33, 40 }, { 272, 95, 44, 178, 61, 130, 88, 32, 140, 900 } };
local LISTS = { 'id', 'txt', 'long', 'buff', 'unsure', 'secs' };
local mine = { ids = {}, secs = {}, read = require('modules/bufftimers').readSelf };
function turns.rank(id) return (mobdebuff.IS_SLEEP[id] and 0 or (BAD[id] or 99) * 100000) + id; end
local function gather(r, now)
    if (now - r.at < 0.21 + (r.i % 9) * 0.01 and now >= r.at) then return; end   -- (not all of them in the same frame)
    if (r.at > 0 and turns.icons >= 4 and now - r.at < 0.5 and now >= r.at) then return; end
    turns.icons = turns.icons + 1;
    r.at, r.n, r.timed, r.asleep = now, 0, false, false;
    local ids, times, unsure;
    local mob = r.kind == 'mob';
    if (demo) then ids, times = DEMO_IDS[1], DEMO_IDS[2];
    elseif (mob or r.kind == 'npc') then ids, times, unsure = mobdebuff.GetActiveDebuffs(r.sid);
    else
        -- your own: the game's list with its times, whatever the party list and your debuff box are set to
        if (r.i == self_i) then
            local n = mine.read(mine.ids, mine.secs);
            for k = 1, n do if (mine.secs[k] < 0) then mine.secs[k] = false; end end
            if (n > 0) then ids, times = mine.ids, mine.secs; end
        end
        ids = ids or require('modules/party').raw_buffs(r.sid);   -- your party; nil or empty: a trust, your pet, the alliance, a stranger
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
                local open = left ~= nil and left < 0;   -- (a sleep past its counted time, not seen to end)
                r.id[r.n], r.txt[r.n], r.buff[r.n] = id, open and '?' or (left and time_text(left) or ''), buff;
                r.long[r.n] = open and '?' or (left and long_text(left) or '');
                r.timed = r.timed or left ~= nil;
                r.unsure[r.n] = unsure ~= nil and unsure[id] == true;
                r.secs[r.n] = left or false;
                if (mob and mobdebuff.IS_SLEEP[id]) then r.asleep = true; end
                -- asleep first (don't hit this one), then the worst, then by number: always the same order, whatever the list's is, so none swap places
                local j, mine_at = r.n, turns.rank(id);
                while (j > 1 and r.buff[j - 1] == buff and mine_at < turns.rank(r.id[j - 1])) do
                    for _, l in ipairs(LISTS) do local t = r[l]; t[j], t[j - 1] = t[j - 1], t[j]; end
                    j = j - 1;
                end
            end
        end
    end
end

------------------------------------------------------------
-- how big it is, read 4 times a second and evened out (the box moves with what the model does)
------------------------------------------------------------
turns.mid = {};
local function measure(r, ring, ent, i, now)
    if (now - r.sized < 0.3 - (r.i % 11) * 0.01 and now >= r.sized) then return; end
    if (r.sized > 0 and turns.size >= 2 and now - r.sized < 0.8 and now >= r.sized) then return; end
    turns.size = turns.size + 1;
    r.sized, r.name = now, ent:GetName(i) or '';
    r.who, r.seat = false, 0;
    if (r.kind ~= 'mob') then
        -- people, and trusts built like them: where the head ends (ring.lua M.person; the dev, 12-28: "nameplates sit on elvaan face too")
        local s, top, seat, box = ring.person(ent, i);
        if (s ~= nil and (top ~= nil or ent:GetType(i) ~= 2)) then
            r.grown, r.seat, r.who, r.tall = s, seat, top ~= nil, top or (box ~= nil and box * 1.18 or nil);
            local h, w = ring.size_of(ent, i);
            if (h ~= nil) then w = w or h * 0.5; if (r.wide == nil or math.abs(w - r.wide) > r.wide * 0.25) then r.wide = (r.wide == nil) and w or r.wide + (w - r.wide) * 0.15; end end
            return;
        end
    end
    local h, w, idle, fight = ring.size_of(ent, i);
    if (h == nil) then return; end
    w = w or h * 0.5;
    local own = (ent:GetStatus(i) == 1 and fight) or idle;
    local g = (own ~= nil) and (h / own) or 1;
    if (g < 0.25 or g > 6 or math.abs(g - 1) < 0.02) then g = 1; end
    -- The box is round the model as it moves: every swing changes it, and the plate went up and down with that (the dev, 12-27: "bars ... dance
    -- around"). So the middle one of the last looks counts, and only when it is clearly another size
    local seen = r.boxes;
    if (seen == nil) then seen = { n = 0 }; r.boxes = seen; end
    seen.n = seen.n + 1;
    seen[(seen.n - 1) % 9 + 1] = g;
    local c = min(seen.n, 9);
    local MID = turns.mid;
    for k = 1, c do MID[k] = seen[k]; end
    for k = c + 1, 9 do MID[k] = nil; end
    table.sort(MID);
    local mid = MID[floor((c + 1) / 2)];
    if (r.grown == nil) then r.grown = g; elseif (math.abs(mid - r.grown) > ((c < 9) and 0.04 or 0.1)) then r.grown = r.grown + (mid - r.grown) * 0.5; end
    if (r.wide == nil or math.abs(w - r.wide) > r.wide * 0.25) then r.wide = (r.wide == nil) and w or r.wide + (w - r.wide) * 0.15; end
    -- how high it reaches standing (1.18: the box is lower than what shows, seen 12-27: a Wight 1.7 of 2.0)
    r.tall = (idle ~= nil) and idle * r.grown * 1.18 or nil;
end

-- the bar's width in px and the size of everything on it. ppy: px a yalm takes there
local OWN = 1.2;   -- your own plate: that much bigger than your party's
local function plate_size(r, ppy, depth, base)
    local set = theme.px(tonumber(cfg.width) or 96);
    if (r.i == self_i) then return floor(set * 0.82 * base + 0.5), 0.82 * base; end   -- (yours: one size, however far the camera is)
    -- small names: every one the same plate, whatever its size and how far off, your target a little bigger (the dev, 12-27: "3 diff mob style")
    if (cfg.look == 'small') then
        local k = r.target and 0.9 or 0.75;
        return floor(set * (r.target and 0.9 or 0.72) * base + 0.5), k * base;
    end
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
-- a debuff's edge, the party list's red, and a buff's, blue: what it is, not what its icon looks like (Burn to Drown all show a blue HP)
local BAD_C, GOOD_C, APART = theme.u32(255, 40, 40), theme.u32(70, 170, 255), 4;   -- (APART: px between debuffs and buffs in one row)
-- the name: the target bar's colours (unclaimed, claimed by your group, by others)
local PARTY, ALLY, PLAYER, NPC = theme.u32(120, 222, 255), theme.u32(158, 227, 255), theme.u32(204, 230, 255), theme.u32(140, 227, 133);
local FREE, OURS, OTHERS = theme.u32(247, 237, 140), theme.u32(255, 77, 77), theme.u32(212, 107, 212);
local P1, P2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };

local FADED, SMALLER = 0.6, 0.18;   -- how strong a faded plate is, how much smaller
-- (veil: how far it is taken out because it lies under other plates)
local function strength(r) local a = (1 - (1 - FADED) * (r.fade or 0)) * (1 - (r.veil or 0)) * (1 - (r.dim or 0)); return (a > 0.97) and 1 or a; end
-- its icons: hardly faded, what is on an enemy matters most on the ones you aren't hitting
local function icon_strength(r) local a = (r.asleep and 1 or 1 - 0.1 * (r.fade or 0)) * (1 - (r.veil or 0)) * (1 - (r.dim or 0)); return (a > 0.97) and 1 or a; end
local A = 1;            -- how strong what is drawn now is
local BDL = nil;        -- the draw list of this frame
local OUTL, BLACK = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }, theme.u32(0, 0, 0);
local TP = { 0, 0 };
local function words_at(dl, x, y, col, s)
    if (not ready(s)) then return; end
    if (A >= 1) then return theme.text_outlined(dl, x, y, col, s); end
    local b = theme.scale_alpha(BLACK, A);
    for k = 1, 4 do TP[1], TP[2] = x + OUTL[k][1], y + OUTL[k][2]; DL.AddText(dl, TP, b, s); end
    TP[1], TP[2] = x, y; DL.AddText(dl, TP, theme.scale_alpha(col, A), s);
end
-- (faded: the track and the fill only, no shine)
local function bar_at(dl, x, y, w, h, frac, col)
    if (A >= 1) then return theme.bar(dl, x, y, w, h, frac, col); end
    theme.frect(dl, x, y, x + w, y + h, theme.scale_alpha(theme.U.TRACK, A), 2);
    local fw = floor(w * max(0, min(1, frac)) + 0.5);
    if (fw >= 1) then theme.frect(dl, x, y, x + fw, y + h, theme.scale_alpha(col, A), 2); end
end

-- the size a text pushed at m has
local function px_of(fs, m) return (m == 1) and fs or max(6, floor(fs * m + 0.5)); end
-- Text sizes. Each push and each measured text is a call into ImGui, so the size stays on until another is asked for, and widths are kept
local pushed = false;      -- a font of ours is on ImGui's stack
local FS, cur = 15, 15;    -- the size without it, the size now
local function font_end() if (pushed) then pushed = false; theme.font_pop(true); end cur = FS; end
local function font(m)
    local px = px_of(FS, m);
    if (px == cur) then return; end
    font_end();
    if (px ~= FS) then pushed = theme.font_push(m, FS); if (pushed) then cur = px; end end
end
local widths, kept, face = {}, 0, nil;   -- size -> text -> its width
local INK = 14;            -- new letters a frame; a text past that waits for the next one
local inked = {};          -- size -> letter or text -> true
function ready(s)
    local t = inked[cur];
    if (t == nil) then t = {}; inked[cur] = t; end
    if (t[s]) then return true; end
    local n = 0;
    for i = 1, #s do if (not t[s:sub(i, i)]) then n = n + 1; end end
    if (n > 0 and turns.ink > 0 and turns.ink + n > INK) then return false; end
    for i = 1, #s do t[s:sub(i, i)] = true; end
    turns.ink = turns.ink + n;
    t[s] = true;
    return true;
end
local function wide(s)   -- at the size now
    local t = widths[cur];
    if (t == nil) then t = {}; widths[cur] = t; end
    local w = t[s];
    if (w == nil) then w = imgui.CalcTextSize(s) or 0; t[s] = w; kept = kept + 1; end
    return w;
end
local function wide1(s)   -- without a font of ours: known ones need no change of size
    local t = widths[FS];
    local w = t and t[s];
    if (w == nil) then font(1); w = wide(s); end
    return w;
end
local function frame_fonts()
    font_end();
    FS = imgui.GetFontSize(); cur = FS;
    if (theme.face ~= face or kept > 4000) then widths, inked, kept, face = {}, {}, 0, theme.face; end
end
local PCT, YALMS = {}, {};
for i = 0, 100 do PCT[i] = i .. '%'; end
local function yalms(d)
    local k = floor((d or 0) * 10 + 0.5);
    local t = YALMS[k];
    if (t == nil) then t = ('%.1f'):format(k / 10); YALMS[k] = t; end
    return t;
end

local function fit(s, w)
    if (wide(s) <= w) then return s; end
    local n = #s;
    while (n > 1 and (imgui.CalcTextSize(s:sub(1, n) .. '..') or 0) > w) do n = n - 1; end
    return s:sub(1, n) .. '..';
end

-- Spells, items and skills. Not abilities: a mob whose plain attacks come as one would say 'Attack' all fight (acts.lua).
local DEMO_E = { kind = 'ma', name = 'Sample Spell IV', state = 'go', t0 = 0, len = 3 };
local GROUP_S = { ma = 0.7, item = 0.7, ws = 1.6, ja = 1.6 };   -- your group's: how long a finished one stays
-- second: how much of it still shows (nil: as acts.tail has it)
local function doing(r, now)
    if (r.quiet or r.plain) then return nil; end   -- (a line in the list of who is folded; a plain name)
    if (r.kind == 'mob') then
        if (cfg.act == false) then return nil; end
        if (demo) then DEMO_E.t0 = now - (now % 3); return DEMO_E; end
        local e = acts.state(r.sid, now);
        return (e ~= nil and e.kind ~= 'ja') and e or nil;
    end
    if (cfg.pc_act == false or r.i == self_i or not group[r.sid]) then return nil; end
    if (demo) then DEMO_E.t0 = now - (now % 3); return DEMO_E, 1; end
    local e = acts.state(r.sid, now);
    if (e == nil or e.name == 'Attack') then return nil; end   -- (a trust's plain attacks: acts.lua)
    if (e.state == 'go') then return e, 1; end
    local left = (GROUP_S[e.kind] or 1.6) - (now - e.t_end);
    if (left <= 0) then return nil; end
    return e, min(1, left / 0.4);
end
-- where an action goes. With meeb's names: always in the plate's box under the HP bar (tidy.cast). Else picked as it starts (sides_for): over the
-- plate (nil), or beside it in a crowd, 1 right, -1 left
local function beside(r, e)
    if (turns.join) then return -1; end
    if (r.target or r.act_t ~= e.t0) then return nil; end
    return r.act_by;
end

-- an icon's size: with meeb's names no bigger than fits their letters, so small names get small icons, but never too small to read. A faded
-- plate is smaller, its icons aren't
local READ = 16;         -- px: a status picture smaller than this can't be told apart (the dev, 12-27); with no room there are fewer, the worst first, and +N
local function icon_px(r, k, fs, slim)
    if (r.i == self_i) then return max(20, theme.px(22)); end   -- (yours: as in the debuff box, however far the camera is)
    local least = max(theme.px(13), READ);
    if (r.kind == 'mob') then   -- (the dev, 12-27: "huge". Your target's: with its time no higher than its name and bar; the rest as small as reads)
        if (not r.target) then return least; end
        local th = (cfg.times ~= false and r.timed) and px_of(fs, turns.time(r, k)) or 0;
        return max(least, floor(min(theme.px(13.5) * k, px_of(fs, r.nm or 1) + theme.px(11) * k + 5 - th) + 0.5));
    end
    local f = 1 - SMALLER * (r.fade or 0);
    local s = theme.px(slim and 17 or 20) * k / f;
    if (cfg.name ~= false and r.nm ~= nil) then s = min(s, px_of(fs, r.nm) / f * (slim and 1.3 or 1.5)); end
    return max(least, floor(s + 0.5));
end
-- icons in a row: fewer when they would get too small to read
local function per_row(w)
    local per = max(1, floor(tonumber(cfg.per_row) or 4));
    while (per > 2 and (w - (per - 1) * 5) / per < max(theme.px(13), READ)) do per = per - 1; end
    return per;
end
local tidy = { how = {}, GROUND = theme.u32(9, 9, 20, 180) };   -- what changes about plates in a crowd, besides their places
local function bar_on(r)
    local k, v = r.kind, nil;
    if (k == 'npc' or r.plain) then return false; end
    if (k == 'mob') then
        if (cfg.mob_bar == 'engaged') then return r.target or r.engaged == true or r.n > 0; end   -- (icons always with the bar they belong to)
        v = cfg.mob_bar;
    elseif (in_party[r.sid]) then v = cfg.pc_bar;
    elseif (r.luopan) then v = (cfg.pet_bar == 'target') and 'always' or cfg.pet_bar;
    elseif (group_pet[r.i]) then v = cfg.pet_bar;
    else return r.target or cfg.bar_all == true; end
    return v == 'always' or v == 'all' or (v == 'hurt' and r.hpp < 100) or (v ~= 'off' and (r.target or r.lit ~= nil));
end
-- The calm look (the dev, 12-28: "not look out of place in town among other pcs"): while nothing goes on, you and your group are a plain name as
-- the game writes the other players', no box, bar, numbers or icons. Everything at once again for whom it concerns: under 100 % HP, casting,
-- a debuff, targeted; and for all of them with one of you fighting, or an enemy claimed by you or at you. Back CALM seconds after the last of that.
-- In towns (modules/towns.lua) only your target has more than its name, and it goes with the target (the dev, 12-28); a fight there (Besieged) still counts
tidy.CALM = 10;
tidy.towns = require('modules/towns');
tidy.game_look = { letters = 'wide', outline = 'thick' };
function tidy.names(r) return r.plain and tidy.game_look or cfg; end
function tidy.calm(r, now)
    if (demo or r.kind == 'mob' or r.kind == 'npc' or r.target or not (in_party[r.sid] or group_i[r.i] or group_pet[r.i])) then return false; end
    local f, w = turns.fight or -99, r.woke or -99;
    if (now >= f and now - f <= tidy.CALM) then return false; end
    if (tidy.towns.now()) then return r.lit == nil; end
    return now - w > tidy.CALM or now < w;
end
function tidy.look_up(r, ent, now)   -- is there a reason to show all of it?
    if (r.kind == 'mob' or r.kind == 'npc') then return; end
    if (in_party[r.sid] and ent:GetStatus(r.i) == 1) then turns.fight = now; end   -- (1: its weapon is out)
    local busy = r.hpp < 100 or r.target or r.lit ~= nil;
    if (not busy) then for k = 1, r.n do if (not r.buff[k]) then busy = true; break; end end end
    if (not busy) then
        local e = acts.state(r.sid, now); busy = e ~= nil and e.state == 'go' and e.name ~= 'Attack';
    end
    if (busy) then r.woke = now; end
end
function tidy.dress(r, now, dt)   -- the change: out at once, back with a short fade over the middle
    if (tidy.calm(r, now)) then r.ca = (r.ca == nil) and 1 or min(1, r.ca + dt * 3); else r.ca = 0; end
    local plain = r.ca >= 0.5;
    if (plain ~= (r.plain == true)) then r.seen_crowd = nil; end   -- (another size: where that belongs)
    r.plain, r.dim = plain, plain and (1 - r.ca) * 2 or r.ca * 2;
    if (plain) then r.n, r.bold = 0, false; end
end
function tidy.thin(r) return (r.target and turns.join) and max(6, theme.px(6)) or max(4, theme.px(4)); end   -- (the thin bar's height)
local function name_m(k) return 0.85 * max(0.8, k); end

local order, place, moved_at = {}, {}, 0;
-- the action's: its letters, its bar, all of it
local function act_px(fs, k)
    local th, fh = px_of(fs, 0.82 * max(0.85, k)), max(2, theme.px(3));
    return th, fh, th + fh + 1;
end

-- one icon, its time `over` px onto it; more: that many more in its place
local function icon_at(dl, r, i, more, ix, iy, s, th, over, txt)
    if (more ~= nil) then
        local t = '+' .. more;
        words_at(dl, ix + floor((s - wide(t)) / 2), iy + floor((s - cur) / 2), WHITE, t);
        return;
    end
    if (hov.near and math.abs(ix + s / 2 - hov.x) < s / 2 + 5 and math.abs(iy + s / 2 - hov.y) < s / 2 + 5) then hov.r, hov.k, hov.seen, hov.ix, hov.iy, hov.is = r, i, hov.now, ix, iy, s; end
    local id, ic = r.id[i], nil;
    if (sicon.have(id)) then ic = sicon.get(id); elseif (turns.new < 1) then turns.new = 1; ic = sicon.get(id); end   -- (one new picture a frame)
    local t = (s >= 14) and 2 or 1;
    if (ic ~= nil) then
        P1[1], P1[2], P2[1], P2[2] = ix, iy, ix + s, iy + s;
        DL.AddImage(dl, ic.ptr, P1, P2, UV0, UV1, 0xFFFFFF + floor(255 * A + 0.5) * 0x1000000);
    end
    local edge = r.buff[i] and GOOD_C or BAD_C;
    local o = t / 2 + 0.5;   -- (round the picture, not on it)
    P1[1], P1[2], P2[1], P2[2] = ix - o, iy - o, ix + s + o, iy + s + o;
    DL.AddRect(dl, P1, P2, (A < 1) and theme.scale_alpha(edge, A) or edge, 2, 0, t);
    if (th > 0) then
        local t = txt[i];
        words_at(dl, ix + floor((s - wide(t)) / 2), iy + s - over, r.unsure[i] and UNSURE or SURE, t);
    end
end

-- the icons beside the plate: how many, how many more, in a row, icon, cell, letters, row height, how far the times lie on the icons;
-- then the whole block's width and height. One row when slim; your target's times are long (1:37)
-- the letters of the times under them
function turns.time(r, k) return (r.i == self_i) and 0.8 or 0.66 * max(0.9, k); end
local function wing(r, k, fs, slim)
    local per, rows = max(1, floor(tonumber(cfg.per_row) or 4)) + ((r.i == self_i) and 2 or 0), (slim and not r.target) and 1 or max(1, floor(tonumber(cfg.rows) or 3));
    local n, more = r.n, 0;
    if (n > per * rows) then more = n - (per * rows - 1); n = per * rows; end
    local s = icon_px(r, k, fs, slim);
    local th = (cfg.times ~= false and r.timed) and px_of(fs, turns.time(r, k)) or 0;
    local cell = s;
    if (th > 0) then cell = max(s, math.ceil(wide1(r.target and '8:88' or '59m') * th / fs)); end
    local over = slim and floor(th * 0.35) or 0;
    local rh = s + th - over + 3;
    local both = r.buff[1] == false and r.buff[n] == true;   -- (debuffs, a little room, buffs)
    return n, more, per, s, cell + 5, th, rh, over, min(n, per) * (cell + 5) + (both and APART or 0), math.ceil(n / per) * rh;
end
local function besides() return cfg.icons ~= 'above' and cfg.icons ~= 'under'; end

-- HP % and distance that go beside the bar: the distance always, the % when the bar is slim or too small for it. How wide they are together,
-- each one's room (always the same, so they stand in line under each other in a column) and their size. 0: nothing there
-- a number that has to be read at a glance: the four corners dark, which covers the sides too. Faded: two of them
local CORNER = { { -1, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 } };
local function words_bold(dl, x, y, col, s)
    if (not ready(s)) then return; end
    local b = (A < 1) and theme.scale_alpha(BLACK, A) or BLACK;
    for k = 1, (A < 1) and 2 or 4 do TP[1], TP[2] = x + CORNER[k][1], y + CORNER[k][2]; DL.AddText(dl, TP, b, s); end
    TP[1], TP[2] = x, y; DL.AddText(dl, TP, (A < 1) and theme.scale_alpha(col, A) or col, s);
end
-- the %'s color: white, then the bar's own color as it drops, made light enough to read (the dev, 12-27: "a telescope to see the hp%")
local PCT_COL = {};
local function pct_col(p)
    if (p > 75) then return WHITE; end
    local c = theme.HP_U32[p] or WHITE;
    local e = PCT_COL[p];
    if (e == nil) then e = {}; PCT_COL[p] = e; end
    if (e.of ~= c) then
        local g = band(bit.rshift(c, 8), 0xFF);
        local t = 0.25;
        e.of, e.col = c, theme.u32(floor(band(c, 0xFF) * (1 - t) + 255 * t), floor(g * (1 - t) + 255 * t), floor(band(bit.rshift(c, 16), 0xFF) * (1 - t) + 255 * t));
    end
    return e.col;
end
local function beside_bar(r, w, k, fs, slim)
    local p = cfg.pct ~= false and (slim or not (r.big or w >= theme.px(56)));
    local d = cfg.dist == true and r.i ~= self_i;   -- (your own: always 0)
    if (not (p or d) or not bar_on(r)) then return 0, 0, 0, 1, 1; end
    -- both the same size; your party's nearly as big as its names. Only your target's distance is bigger
    local m = max(slim and 0.74 * max(0.9, k) or 0.8 * max(0.85, k), 10 / fs);
    if (r.bold) then m = max(m, r.nm * 0.92); end
    local md = m * (r.target and 1.18 or 1);
    local pw = p and wide1('100%') * px_of(fs, m) / fs or 0;
    local dw = d and wide1('88.8') * px_of(fs, md) / fs or 0;
    return pw + dw + ((p and d) and theme.px(7) or 0), pw, dw, m, md;
end
-- part 3: the %, 4: the distance, always the same way from the bar, whatever the % says
local function draw_beside(r, x, mid, side, pw, dw, m, md, part)
    if (part ~= 4 and pw > 0) then
        font(m);
        local t = PCT[r.hpp];
        words_bold(BDL, floor((side > 0) and x or (x - wide(t))), floor(mid - cur / 2 + 0.5), pct_col(r.hpp), t);
    end
    if (part ~= 3 and dw > 0) then
        if (pw > 0) then x = x + side * (pw + theme.px(7)); end
        font(md);
        local t = yalms(r.dist);
        words_at(BDL, floor((side > 0) and x or (x - wide(t))), floor(mid - cur / 2 + 0.5), r.dcol or WHITE, t);
    end
end

-- cx: the middle; w: the bar's width; k: the size of the rest; dir 1 grows down from the name, -1 up.
-- name: y is the bar's bottom, the name stands on the bar and the rest goes on from there (dir -1) or under the bar.
-- No name: all of it from y. slim: 0..1, a thin bar, no %, one row of icons. part 1: bars and icons, 2: name and action, 3: %, 4: distance, nil: all.
-- Returns its top.
local function draw_plate(dl, q, dir, name, now, slim, part)
    local r, cx, y, k, w = q.r, q.cx, q.at, q.k, q.w;
    local x, fs = floor(cx - w / 2 + 0.5), FS;
    local tie = r.tie and name ~= nil;
    local boxes, words, nums = part == nil or part == 1, part == nil or part == 2, part == nil or part >= 3;
    A = strength(r);
    local on, foot = dir, y;
    if (name ~= nil) then dir = -1; end
    -- HP
    local bh = 0;
    if (bar_on(r)) then
        local pct = cfg.pct ~= false and (r.big or w >= theme.px(56));
        bh = max(5, floor(theme.px(pct and 11 or 8) * k + 0.5));
        bh = floor(bh + (tidy.thin(r) - bh) * slim + 0.5);
        if (boxes and not q.nobar) then
            local top = (dir > 0) and y or (y - bh);
            theme.plate(dl, x - 2, top - 2, x + w + 2, top + bh + 2, PANEL, 'bar', A);
            bar_at(dl, x, top, w, bh, r.hpp / 100, theme.HP_U32[r.hpp] or WHITE);
            if ((r.target and cfg.edge == true) or r.i == self_i) then   -- (yours a quiet one: a bright one is what a target has)
                P1[1], P1[2], P2[1], P2[2] = x - 3, top - 3, x + w + 3, top + bh + 3;
                DL.AddRect(dl, P1, P2, (r.i == self_i) and tidy.MINE or EDGE_T, 4, 0, 1);
            end
        end
        if (nums and slim < 0.3 and not q.nobar) then
            local mid = (dir > 0) and y + bh / 2 or y - bh / 2;
            if (pct and part ~= 4) then
                font(0.74 * max(0.85, k));
                local s = PCT[r.hpp];
                words_at(dl, x + floor((w - wide(s)) / 2), floor(mid - cur / 2), WHITE, s);
            end
            local room, pw, dw, m, md = beside_bar(r, w, k, fs, false);
            local sh = 0;
            if (tie and r.n > 0 and r.i ~= self_i) then local _, _, _, _, _, _, _, _, ww = wing(r, k, fs, false); sh = max(w / 2, q.nw) - w / 2 + ww + 5; end   -- (after the icons)
            if (room > 0) then draw_beside(r, x + w + 6 + sh, mid, 1, pw, dw, m, md, part); end
        end
        -- slim: beside name and bar, on the outer side in two columns, after its debuffs: those stand right at the name they belong to
        if (nums and slim > 0.5 and not q.nobar and not q.notext) then
            local room, pw, dw, m, md = beside_bar(r, w, k, fs, true);
            local mid = (name == nil) and ((dir > 0) and y + bh / 2 or y - bh / 2) or (y - (bh + 2 + px_of(fs, r.nm)) / 2);
            if (room > 0) then draw_beside(r, cx + q.half + 6 + q.iw - q.tw, mid, 1, pw, dw, m, md, part); end
        end
        y = y + dir * (bh + ((slim > 0.5) and 3 or 5));
    end
    local peak = y;
    local base = y;   -- (the name's bottom)
    if (name ~= nil) then
        if (name ~= '') then
            if (words) then
                font(r.nm * ((r.lit and r.bold) and tidy.LIT or 1));
                if (ready(name)) then pname.draw(dl, tidy.names(r), cx, y + 1, r.lit and tidy.bright(r.col) or r.col, name, A, r.marks, cur, r.bold); end
                if (r.target and cfg.dist == true and not bar_on(r)) then   -- (no bar for it to stand at)
                    local half = max(q.nw, wide(name) / 2) + 8;
                    font(0.95 * max(0.85, k));
                    words_at(dl, floor(cx + half), floor(y + 1 - px_of(fs, r.nm) / 2 - cur / 2), r.dcol or WHITE, yalms(r.dist));
                end
            end
            y = y + 1 - floor(px_of(fs, r.nm) * pname.tall(cfg, r.marks)) + ((slim > 0.5) and 0 or -3);
        end
        peak = y;
        if (on > 0) then dir, y = 1, foot + 3; end   -- (right under the bar's frame)
    end
    -- what it is doing: right at the bar, the icons move along for it; in a crowd beside the name
    do
        local e, left = doing(r, now);
        if (e ~= nil and not turns.join) then
            local by = beside(r, e);
            local text = acts.label(e);
            local fl, ta = acts.tail(e, now);
            ta = left or ta;
            local th, fh, h = act_px(fs, k);
            if (text ~= nil and ta > 0.02) then
                if (words) then
                    local c = (e.state == 'stop') and acts.COL.stop or (acts.COL[e.kind] or acts.COL.ws);
                    font(0.82 * max(0.85, k));
                    local s = fit(text, max(w, theme.px(80)) * 1.6);
                    local tw = wide(s);
                    local tx, top, bx, bw = floor(cx - tw / 2), (dir > 0) and y or (y - h), x, w;
                    if (by) then
                        local far = floor((by < 0) and q.hl or q.half + q.iw + 3) + 4;
                        tx, top = (by < 0) and floor(cx - far - tw) or floor(cx + far), base - h + 1;
                        bx, bw = tx, tw;
                    end
                    local col = (fl == 1) and WHITE or tidy.rgb(c[1], c[2], c[3]);
                    if (by) then   -- (a box of its own: whatever lies under it doesn't run into the letters)
                        P1[1], P1[2], P2[1], P2[2] = tx - 3, top - 1, tx + tw + 3, top + th + fh + 3;
                        DL.AddRectFilled(dl, P1, P2, theme.scale_alpha(tidy.colour(r), A * ta), 4);
                    end
                    if (ta < 1) then col = theme.scale_alpha(col, ta); end
                    -- (faded: no outline, which stays black)
                    if (ta > 0.6) then words_at(dl, tx, top, col, s);
                    else P1[1], P1[2] = tx, top; DL.AddText(dl, P1, (A < 1) and theme.scale_alpha(col, A) or col, s); end
                    if (e.state == 'go') then bar_at(dl, bx, top + th + 1, bw, fh, acts.frac(e, now), col); end
                end
                if (not by) then
                    y = y + dir * (h + 3);
                    if (dir < 0) then peak = y; end
                end
            end
        end
    end
    -- debuffs, then buffs: beside name and bar, level with them, so whose they are is plain
    local n = r.n;
    if (n > 0 and (besides() or q.aside)) then
        local more, per, s, cell, th, rh, over, ww, hh;
        n, more, per, s, cell, th, rh, over, ww, hh = wing(r, k, fs, slim > 0.5);
        local low = (name == nil and on > 0) and (foot + bh) or foot;   -- (the bar's bottom)
        if (r.i == self_i) then low = low + max(0, hh + 2 - (foot - peak)); end   -- (yours start level with the name: the free room is under it)
        if (tie and r.i ~= self_i) then low = low + floor(max(0, rh - 2 - q.blkh) / 2 + 0.5); end   -- (the first row level with the middle of name and bar, others over it: it stays where it is)
        local far = q.aside and q.tw or 0;
        local x0 = floor(cx + q.half + 4 + far);
        if (tie and r.i ~= self_i) then x0 = floor(cx + max(w / 2, q.nw) + 5); end   -- (right at its end, slim or not; the numbers after them)
        if (boxes) then
            A = icon_strength(r);
            font((th > 0) and turns.time(r, k) or 1);
            for i = 1, n do
                local row, col = floor((i - 1) / per), (i - 1) % per;
                local at = x0 + col * cell;
                if (r.buff[i] and r.buff[row * per + 1] == false) then at = at + APART; end
                icon_at(dl, r, i, (more > 0 and i == n) and more or nil, floor(at + (cell - s) / 2), low + 2 - (row + 1) * rh, s, th, over, r.target and r.long or r.txt);
            end
        end
        peak = min(peak, low + 2 - hh);
    -- or rows of per_row, each row in the middle, growing away from the name
    elseif (n > 0) then
        A = icon_strength(r);
        local per = per_row(w);
        local room = per * ((slim > 0.5) and 1 or max(1, floor(tonumber(cfg.rows) or 3)));
        local more = 0;
        if (n > room) then more = n - (room - 1); n = room; end
        local gap = 5;
        local s = icon_px(r, k, fs, slim > 0.5);
        local cell = max(s, floor((w - (per - 1) * gap) / per));
        local th = (cfg.times ~= false and r.timed) and px_of(fs, turns.time(r, k)) or 0;
        local rh = s + th + 1;
        if (dir < 0) then peak = y - math.ceil(n / per) * rh; end
        if (boxes) then
            local txt = r.txt;
            if (th > 0) then
                font(turns.time(r, k));
                if (wide('8:88') <= cell - 1) then txt = r.long; end
            else font(1); end
            for i = 1, n do
                local row, col = floor((i - 1) / per), (i - 1) % per;
                local inrow = min(per, n - row * per);
                local cw = inrow * cell + (inrow - 1) * gap;
                local ix = floor(cx - cw / 2 + col * (cell + gap) + (cell - s) / 2 + 0.5);
                local iy = (dir > 0) and (y + row * rh) or (y - (row + 1) * rh);
                icon_at(dl, r, i, (more > 0 and i == n) and more or nil, ix, iy, s, th, 1, txt);
            end
        end
    end
    return min(peak, foot);
end

do
-- how much of a (x1 y1 x2 y2) lies under b, 0..1
local function share(x1, y1, x2, y2, u1, v1, u2, v2)
    local w, h = min(x2, u2) - max(x1, u1), min(y2, v2) - max(y1, v1);
    return (w <= 0 or h <= 0) and 0 or w * h / max(1, (x2 - x1) * (y2 - y1));
end
-- a choice kept for a moment, so nothing blinks: key's value changes only when `want` has differed for `wait` seconds
local AT = { ghostly = 'ghostly_at', plain = 'plain_at', aside = 'aside_at', barred = 'barred_at', texted = 'texted_at' };
function tidy.steady(r, key, want, now, wait)
    local at = AT[key];
    if (r[key] == nil or r[at] == nil or now < r[at]) then r[key], r[at] = want, now;
    elseif (want == r[key]) then r[at] = now;
    elseif (now - r[at] > wait) then r[key], r[at] = want, now; end
    return r[key];
end
-- icons over a name or under a bar in a crowd: where they'd lie on another plate, they go beside their own
function tidy.icons_fit(n, now, fs)
    if (besides()) then return; end
    for k = 1, n do
        local q = place[k];
        local r = q.r;
        if (r.n > 0 and q.slim > 0.5 and not r.target) then
            local s = icon_px(r, q.k, fs, true);
            local half, x, y = min(r.n, per_row(q.w)) * (s + 2) / 2, q.x + q.dx, q.y - q.lift + 3;
            if (cfg.icons ~= 'under') then y = q.y - q.lift - q.core - s; end
            local free = true;
            for j = 1, n do
                local o = place[j];
                if (j ~= k and (o.r.veil or 0) < 0.5) then
                    local ox, oy = o.x + o.dx, o.y - o.lift;   -- (name, bar and what stands beside them)
                    if (share(x - half, y, x + half, y + s, ox - o.hl, oy - o.core, ox + o.hr, oy + 2) > (r.aside and 0.02 or 0.15)) then free = false; break; end
                end
            end
            q.aside = tidy.steady(r, 'aside', not free, now, 0.25);
        end
    end
end
local LOW = 50;
-- the game's names can't make room, so in a pile there are fewer bars: a bar that would cross another bar or someone else's name is left
-- out, and its % and distance where only those would. Your target first, then you and who in your party is low, your group, enemies, front to back
local line = {};
local function first(a, b)
    if (a.rank ~= b.rank) then return a.rank < b.rank; end
    if (a.y ~= b.y) then return a.y > b.y; end
    return a.i < b.i;
end
function tidy.fewer(n, now, fs)
    for k = 1, n do local q = place[k]; line[k] = q; q.rank = q.r.target and 0 or ((q.i == self_i or (q.r.hpp < LOW and in_party[q.r.sid])) and 1 or (q.spare and 3 or 2)); end
    for k = #line, n + 1, -1 do line[k] = nil; end
    table.sort(line, first);
    for k = 1, n do
        local q = line[k];
        local r = q.r;
        q.b1, q.t1, q.nobar, q.notext, r.veil, r.veiled = nil, nil, false, false, 0, nil;
        if (bar_on(r) and q.slim > 0.5) then
            local h = max(4, theme.px(4)) + 4;
            local x1, x2, y1 = q.x - q.w / 2 - 2, q.x + q.w / 2 + 2, q.y - ((cfg.side == 'above') and h or 0);
            local tw = (q.tw > 0) and q.tw or 0;
            local function free(a1, a2, pad)
                for j = 1, n do
                    local o = line[j];
                    if (o ~= q and share(a1, y1 - pad, a2, y1 + h + pad, o.x - o.r.nw / 2, o.r.ny - o.r.nh, o.x + o.r.nw / 2, o.r.ny) > ((pad > 1) and 0.12 or 0.22)) then return false; end
                    if (j < k and ((o.b1 and share(a1, y1 - pad, a2, y1 + h + pad, o.b1, o.b2, o.b3, o.b4) > 0) or (o.t1 and share(a1, y1 - pad, a2, y1 + h + pad, o.t1, o.b2, o.t2, o.b4) > 0))) then return false; end
                end
                return true;
            end
            q.nobar = not tidy.steady(r, 'barred', free(x1, x2, r.barred and 0 or 2), now, 0.3);
            if (not q.nobar) then
                q.b1, q.b2, q.b3, q.b4 = x1, y1, x2, y1 + h;
                local t1 = q.x + q.half + 3;
                q.notext = tw == 0 or not tidy.steady(r, 'texted', free(t1, t1 + tw, r.texted and 0 or 2), now, 0.3);
                if (not q.notext) then q.t1, q.t2 = t1, t1 + tw; end
            else q.notext = true; end
            if (q.notext) then q.iw, q.hr, q.tw = q.iw - q.tw, q.hr - q.tw, 0; end
        elseif (bar_on(r)) then
            q.b1, q.b2, q.b3, q.b4 = q.x - q.w / 2 - 2, q.y - q.up_full, q.x + q.w / 2 + 2, q.y + q.down;
        end
    end
end
-- what ties the icons and numbers to their plate: one box under all of it
tidy.LIT = 1.14;                                 -- how much bigger a targeted name of your party is; the room for it is always there
tidy.DARK = theme.u32(0, 0, 0, 200);
tidy.MINE = theme.u32(255, 255, 255, 110);       -- round your own bar
tidy.rgbs = {};
function tidy.rgb(r, g, b)   -- (theme.u32 makes a table each time: kept, there are only a few dozen)
    local k = r * 65536 + g * 256 + b;
    local c = tidy.rgbs[k];
    if (c == nil) then c = theme.u32(r, g, b); tidy.rgbs[k] = c; end
    return c;
end
-- your target's distance: the target bar's colour and rule (bar.lua)
function tidy.range(ent, r, i)
    local bar = package.loaded['modules/bar'];
    local f = type(bar) == 'table' and bar.range_color or nil;
    local c = f and f(ent, self_i, i, r.dist) or nil;
    return c and tidy.rgb(floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5)) or nil;
end
function tidy.bright(c)   -- half way to white
    local r, g, b = band(c, 0xFF), band(bit.rshift(c, 8), 0xFF), band(bit.rshift(c, 16), 0xFF);
    return tidy.rgb(floor((r + 255) / 2), floor((g + 255) / 2), floor((b + 255) / 2));
end
-- a targeted plate of your party, and the one you are picking (<st>): a bright frame in the target cursor's colour (or gold, where that is
-- too pale to tell from white), and a crystal at its side that points at it, in place of the cursor over the head
local T1, T2, T3 = { 0, 0 }, { 0, 0 }, { 0, 0 };
local tri;
function tidy.tri(dl, x1, y1, x2, y2, x3, y3, c) T1[1], T1[2], T2[1], T2[2], T3[1], T3[2] = x1, y1, x2, y2, x3, y3; DL.AddTriangleFilled(dl, T1, T2, T3, c); end
tri = tidy.tri;
-- c: the cursor's colour or nil; point: with the crystal, 1 from its left, -1 from its right; gap: what stands between
function tidy.mark(dl, x1, y1, x2, y2, c, pick, point, gap)
    if (c == nil or max(c[1], c[2], c[3]) - min(c[1], c[2], c[3]) < 70) then c = pick and tidy.PICK or tidy.GOLD; end
    local col, dark = tidy.rgb(c[1], c[2], c[3]), tidy.DARK;
    P1[1], P1[2], P2[1], P2[2] = x1 - 1, y1 - 1, x2 + 1, y2 + 1;
    DL.AddRect(dl, P1, P2, dark, 5, 0, 1);
    P1[1], P1[2], P2[1], P2[2] = x1 + 1, y1 + 1, x2 - 1, y2 - 1;
    DL.AddRect(dl, P1, P2, col, 4, 0, 2);
    if (point == nil) then return; end
    local d = point;   -- (which way it points)
    local x, y, s = ((d > 0) and x1 or x2) - d * (2 + gap), floor((y1 + y2) / 2 + 0.5), max(9, theme.px(9));
    local h, m, e = floor(s * 0.55 + 0.5), x - d * floor(s * 0.6), x - d * s;
    tri(dl, x + d * 2, y, m, y - h - 2, m, y + h + 2, dark); tri(dl, e - d * 2, y, m, y - h - 2, m, y + h + 2, dark);
    tri(dl, x, y, m, y - h, m, y, tidy.bright(col)); tri(dl, x, y, m, y, m, y + h, col);
    tri(dl, e, y, m, y - h, m, y, col); tri(dl, e, y, m, y, m, y + h, tidy.rgb(floor(c[1] * 0.6), floor(c[2] * 0.6), floor(c[3] * 0.6)));
end
function tidy.marked(dl, n, ring)
    for k = 1, n do
        local q = place[k];
        local r = q.r;
        if (r.lit and not q.out and (q.r.veil or 0) < 1) then
            tidy.mark(dl, q.g1, q.g2, q.g3, q.g4, ring.cursor_rgb and ring.cursor_rgb(r.lit == 2) or nil, r.lit == 2, r.bold and 1 or nil, r.chip_w or 0);
            if (r.bold and ring.cursor_hide) then ring.cursor_hide(q.i, r.lit); end
        end
    end
end
-- the same on the target bar while your target is off the screen (the dev, 12-28: "offscreen targets should prob get cursor (or
-- same-color-as-cursor-framing) like self target in nameplate to make it more obvious"). On its left, or its right at the screen's left edge
function M.mark_box(dl, x1, y1, x2, y2)
    local ring = require('modules/ring');
    tidy.mark(dl, x1, y1, x2, y2, ring.cursor_rgb(false, view.i), false, (x1 - 6 - max(9, theme.px(9)) < 0) and -1 or 1, 0);
end
tidy.GOLD, tidy.PICK = { 255, 206, 56 }, { 255, 120, 220 };
function tidy.block(q)
    local r, cx, y, slim = q.r, q.cx, q.at, q.slim;
    if (r.plain) then return floor(cx - q.nw - 2), floor(y - px_of(FS, r.nm) - 1), floor(cx + q.nw + 2), floor(y + 2); end
    local _, ww, hh, rh = nil, -5, 0, 0;
    if (r.tie and r.n > 0) then _, _, _, _, _, _, rh, _, ww, hh = wing(r, q.k, FS, slim > 0.5); end
    local more, own = max(0, rh - 2 - q.blkh) / 2, r.i == self_i;
    local over = max(0, hh - 2 - more - q.blkh);   -- (rows of icons over the name's top)
    if (own) then more = max(0, hh + 2 - q.blkh); end
    local near = max(q.w / 2, q.nw);   -- (half of name and bar; the icons begin at `at`)
    local at, half = own and q.half + 4 or near + 5, near + 5;
    local x1, x2 = cx - half, cx + max(half, at + ww + 1);
    local pad = (slim > 0.5) and 1 or 3;   -- (one under the other: a little light between two)
    local top = y - q.blkh - pad - (own and 0 or over);
    if (r.acth ~= nil and besides() and not beside(r, r.act_e)) then top = min(top, y - q.blkh - pad - r.acth); end   -- (what it casts, over its name)
    -- how far it goes with the % and the distance in it
    local out = 0;
    if (slim > 0.5) then
        if (q.tw > 0) then out = q.half + q.iw + 3; elseif (r.target and cfg.dist == true and not bar_on(r)) then out = q.nw + 8 + wide1('88.8') * px_of(FS, 0.95 * max(0.85, q.k)) / FS + 3; end
    elseif (slim < 0.3) then
        if (bar_on(r)) then
            local room = beside_bar(r, q.w, q.k, FS, false);
            if (room > 0) then out = ((r.tie and r.n > 0 and not own) and near + ww + 5 or q.w / 2) + 6 + room + 3; end
        end
    end
    return floor(x1), floor(top), floor(max(x2, cx + out)), floor(y + max(2, pad) + more);
end
-- Whose box has which colour: people, NPCs and pets as the target bar's panels have them (theme.kind_plate), a little lighter and more solid:
-- it is small, and lies on spells and pale ground (the dev, 12-27: "same rules as targetbar"). Enemies keep their dark one
tidy.KINDS = {};
function tidy.colour(r)
    if (r.kind == 'mob') then return tidy.GROUND; end
    local k = (r.kind == 'pc') and 'pc' or ((group_pet[r.i] and not in_party[r.sid]) and 'pet' or 'npc');
    local e = tidy.KINDS[k];
    if (e == nil) then e = {}; tidy.KINDS[k] = e; end
    if (e.at ~= tick) then
        e.at = tick;
        local c, stripe = theme.kind_plate(k);
        e.stripe = stripe;
        if (e.of ~= c) then
            e.of = c;
            local x, y, z = band(c, 0xFF), band(bit.rshift(c, 8), 0xFF), band(bit.rshift(c, 16), 0xFF);
            if (max(x, y, z) < 64) then x, y, z = x * tidy.LIGHT, y * tidy.LIGHT, z * tidy.LIGHT; end
            e.col = theme.u32(floor(x), floor(y), floor(z), min(235, max(tidy.LEAST, floor(band(bit.rshift(c, 24), 0xFF) * tidy.SOLID))));
        end
    end
    return e.col, e.stripe;
end
tidy.LIGHT, tidy.SOLID, tidy.LEAST = 1.7, 1.3, 170;   -- (LEAST: whatever the Panels opacity is, or names and numbers lie bare on spells and snow: the dev's shot of 12-28)
function tidy.grounds(n, now)
    tidy.np = n;
    for k = 1, n do
        local q = place[k];
        q.g1 = nil;
        q.tie = (q.r.tie or q.r.lit or q.r.boxed) and not q.out and (q.r.veil or 0) < 1;
        if (not q.out) then
            q.g1, q.g2, q.g3, q.g4 = tidy.block(q);
            q.r3, q.r4 = q.g3, q.g4;   -- (with the chain's place)
            if (q.wide ~= nil) then local w, h = tidy.strip_size(FS); q.r3, q.r4 = max(q.g3, q.g1 + w), q.g4 + h + ((cfg.act ~= false) and tidy.cast_h(FS) or 0); end
        end
        tidy.cast_look(q, now);
    end
end
-- What someone casts or readies: in the plate's own box, right under the HP bar, as wide as name and bar, the words on a bar that fills; the box's edge has
-- the same colour meanwhile (the dev, 12-28: "need to be better tied to the mob that is using that"). It moves no plate: it grows over what is under it,
-- its plate drawn over its neighbours'; over yours that room is always kept, and under your target's
tidy.ACT = 0.72;
function tidy.cast_h(fs) return px_of(fs, tidy.ACT) + 4; end
function tidy.cast_look(q, now)   -- what there is to draw of it: q.ce the action, nil: none
    local r = q.r;
    q.ce, q.c3 = nil, nil;
    if (q.out or r.fold or (r.veil or 0) > 0.5 or q.g1 == nil) then return; end
    local e, left = doing(r, now);
    if (e == nil) then return; end
    local fl, ta = acts.tail(e, now);
    ta = left or ta;
    if (acts.label(e) == nil or ta <= 0.02) then return; end
    q.ce, q.cfl, q.cta = e, fl, ta;
end
function tidy.cast(dl, q, now)
    local e, r = q.ce, q.r;
    if (e == nil or tidy.fold.under(q)) then return; end
    A = strength(r) * q.cta;
    font(tidy.ACT);
    local near, h = max(q.w / 2, q.nw), tidy.cast_h(FS);
    local x1, x2 = q.g1, floor(q.cx + near + 5);
    x2 = max(x2, min(q.g3, x1 + wide(acts.label(e)) + 14));   -- (a long name: wider, up to the box's own width)
    local y1 = q.g4 - 2;
    local c = (e.state == 'stop') and acts.COL.stop or (acts.COL[e.kind] or acts.COL.ws);
    local col = (q.cfl == 1) and WHITE or tidy.rgb(c[1], c[2], c[3]);
    q.c1, q.c2, q.c3, q.c4 = x1, y1, x2, y1 + h + 2;
    P1[1], P1[2], P2[1], P2[2] = x1, y1, x2, q.c4;
    DL.AddRectFilled(dl, P1, P2, theme.scale_alpha((tidy.colour(r)), A), 5);
    local bx, bw = x1 + 4, x2 - x1 - 8;
    local f = (e.state == 'go') and max(0, min(1, acts.frac(e, now))) or 1;
    theme.frect(dl, bx, y1 + 1, bx + bw, y1 + h - 1, theme.scale_alpha(theme.U.TRACK, A * 0.8), 2);
    if (f * bw >= 1) then theme.frect(dl, bx, y1 + 1, bx + floor(bw * f), y1 + h - 1, theme.scale_alpha(col, A * 0.5), 2); end
    local s = fit(acts.label(e), bw - 4);
    words_at(dl, floor(bx + (bw - wide(s)) / 2), y1 + 1, WHITE, s);
    -- the edge: round the plate, and round this part of it
    local edge = theme.scale_alpha(col, A);
    P1[1], P1[2], P2[1], P2[2] = q.g1, q.g2, q.g3, q.g4;
    DL.AddRect(dl, P1, P2, edge, 5, 0, 1.5);
    P1[1], P1[2], P2[1], P2[2] = x1, y1, x2, q.c4;
    DL.AddRect(dl, P1, P2, edge, 5, 0, 1.5);
end
-- Treasure Hunter on your target, as the target bar has it (bar.lua th_pill): a small tag over the plate, right of the cursor, in room that is always kept
function tidy.th(dl, q)
    if (cfg.th == false or not q.r.target or q.r.kind ~= 'mob' or q.out or q.g1 == nil) then return; end
    local bar = package.loaded['modules/bar'];
    local get = type(bar) == 'table' and bar.th_pill or nil;
    if (get == nil) then return; end
    local text, known = get(q.r.sid);
    if (demo and text == nil) then text, known = 'TH 9', true; end
    if (text == nil) then return; end
    A = 1;
    font(tidy.ACT);
    if (not ready(text)) then return; end
    local x1, y2 = floor(q.cx + max(theme.px(12), q.cap * 0.45) + 3), q.g2 - 2;
    local y1, x2 = y2 - cur - 1, x1 + wide(text) + 6;
    P1[1], P1[2], P2[1], P2[2] = x1, y1, x2, y2;
    if (known) then DL.AddRectFilled(dl, P1, P2, theme.U.TP_MAX, 3); else DL.AddRectFilled(dl, P1, P2, tidy.GROUND, 3); DL.AddRect(dl, P1, P2, theme.U.TP_MAX, 3, 0, 1); end
    TP[1], TP[2] = x1 + 3, y1;
    DL.AddText(dl, TP, known and tidy.INK or theme.U.TP_MAX, text);
end
-- The skillchain open for bursts on an enemy, as the target bar's window has it (modules/mobmarks.lua, same time): under your target's plate a strip in
-- the same box (its name, the elements to burst, seconds, a line that runs out), whose room is always kept, so nothing moves when a chain starts;
-- at another enemy only elements and seconds, in a small box right of its plate. Such an enemy never folds
tidy.marks, tidy.el, tidy.INK = require('modules/mobmarks'), {}, theme.u32(20, 18, 10);
for name, c in pairs(theme.ELEMENT_RGB) do tidy.el[name] = theme.u32(c[1], c[2], c[3]); end
tidy.URGENT, tidy.SHORT = theme.u32(240, 138, 60), { Fire = 'Fir', Ice = 'Ice', Wind = 'Wnd', Earth = 'Ear', Thunder = 'Thu', Water = 'Wat', Light = 'Lgt', Dark = 'Drk' };   -- (as in bar.lua)
tidy.SECS = {}; for k = 0, 100 do tidy.SECS[k] = ('%.1fs'):format(k / 10); end
function tidy.acting(r, now) if (r.kind ~= 'mob') then return false; end local e = doing(r, now); return e ~= nil and e.state == 'go'; end   -- (such an enemy never folds)
function tidy.chain(sid, kind)
    if (cfg.chain == false or kind ~= 'mob') then return nil; end
    if (demo) then return 'Fusion', 2, 10 - os.clock() % 10; end
    return tidy.marks.sc(sid);
end
tidy.CM = 0.72;                                  -- the size of its letters
function tidy.strip_size(fs) return theme.px(176), px_of(fs, tidy.CM) + theme.px(4) + 7; end
function tidy.tags_width(els, how)               -- how: 1 whole names, 2 short ones, 3 only their colour
    local w = 0;
    for k = 1, #els do w = w + 2 + ((how == 3) and theme.px(9) or wide((how == 1) and els[k] or tidy.SHORT[els[k]]) + 6); end
    return w;
end
function tidy.tags(dl, x, y, els, how)
    for k = 1, #els do
        local t = (how == 1) and els[k] or tidy.SHORT[els[k]];
        local w = (how == 3) and theme.px(9) or wide(t) + 6;
        P1[1], P1[2], P2[1], P2[2] = x, y, x + w, y + cur + 1;
        DL.AddRectFilled(dl, P1, P2, tidy.el[els[k]], 3);
        if (how < 3 and ready(t)) then TP[1], TP[2] = x + 3, y; DL.AddText(dl, TP, tidy.INK, t); end
        x = x + w + 2;
    end
    return x;
end
function tidy.tag_room(r, fs)
    if (r.sc == nil or (r.target and turns.join)) then return 0; end
    local w = wide1('8.8s') * px_of(fs, tidy.CM) / fs + 9;
    local els = tidy.marks.ELEMENTS[r.sc] or {};
    for k = 1, #els do w = w + 8 + wide1(tidy.SHORT[els[k]]) * px_of(fs, tidy.CM) / fs; end
    return w + 3;
end
function tidy.chains(dl, q, dt)
    q.t3 = nil;
    local r = q.r;
    if (r.sc == nil or q.out or r.fold or (r.veil or 0) > 0.5) then r.strip = nil; return; end
    local els, left = tidy.marks.ELEMENTS[r.sc] or {}, r.sc_left;
    local soon = left < 3;
    local secs = tidy.SECS[floor(max(0, min(10, left)) * 10)];
    A = 1;
    font(tidy.CM);
    if (r.target and turns.join) then
        local w, h = tidy.strip_size(FS);
        -- (under what it casts while it casts: both in the kept room)
        local low = (q.ce ~= nil) and tidy.cast_h(FS) or 0;
        r.strip = (r.strip == nil) and low or r.strip + (low - r.strip) * min(1, dt * 16);
        w = q.r3 - q.g1;
        local x1, y1, x2, y2 = q.g1, floor(q.g4 + r.strip + 0.5), q.r3, floor(q.g4 + r.strip + 0.5) + h;
        P1[1], P1[2], P2[1], P2[2] = x1, y1, x2, y2;
        DL.AddRectFilled(dl, P1, P2, (tidy.colour(r)), 5);
        local x, y, sw = x1 + 5, y1 + 1, wide(secs);
        words_at(dl, x, y, tidy.el[els[1]] or WHITE, r.sc);
        x = x + wide(r.sc) + 6;
        local room = x2 - 6 - wide('10.0s') - 3 - x;
        tidy.tags(dl, x, y, els, (tidy.tags_width(els, 1) <= room) and 1 or ((tidy.tags_width(els, 2) <= room) and 2 or 3));
        words_at(dl, x2 - 5 - sw, y, soon and tidy.URGENT or WHITE, secs);
        theme.bar(dl, x1 + 5, y2 - 3 - theme.px(4), w - 10, theme.px(4), max(0, min(1, left / tidy.marks.WINDOW)), soon and tidy.URGENT or tidy.el[els[1]] or WHITE);
        return;
    end
    if (tidy.fold.under(q)) then return; end
    local x1, mid = (q.g3 or (q.cx + q.half + q.iw)) + 3, q.g2 and (q.g2 + q.g4) / 2 or q.at - cur / 2;
    local top, sw, room = floor(mid - (cur + 4) / 2), wide('8.8s') + 9, 1e9;
    for k = 1, tidy.np do   -- (up to the next plate)
        local o = place[k];
        if (o ~= q and o.g1 ~= nil and tidy.fold.shown(o) and o.g1 > (q.g1 or q.cx) and o.r3 > x1 and o.r4 > top and o.g2 < top + cur + 4) then room = min(room, o.g1 - 3 - x1); end
    end
    local how = (tidy.tags_width(els, 2) + sw <= room) and 2 or 3;
    q.t1, q.t2, q.t3, q.t4 = x1, top, x1 + tidy.tags_width(els, how) + sw, top + cur + 5;
    P1[1], P1[2], P2[1], P2[2] = q.t1, q.t2, q.t3, q.t4;
    DL.AddRectFilled(dl, P1, P2, (tidy.colour(r)), 4);
    local x = tidy.tags(dl, x1 + 3, top + 2, els, how);
    words_at(dl, x + 2, top + 2, soon and tidy.URGENT or WHITE, secs);
end
-- one plate's, before its words
function tidy.ground(dl, q)
    if (not q.tie) then return; end
    local r = q.r;
    local a = strength(r) * (1 - 0.6 * (r.ghost or 0));
    local c, stripe = tidy.colour(r);
    P1[1], P1[2], P2[1], P2[2] = q.g1, q.g2, q.g3, q.g4;
    DL.AddRectFilled(dl, P1, P2, theme.scale_alpha(c, a), 5);
    if (stripe ~= nil) then
        P1[1], P1[2], P2[1], P2[2] = q.g1, q.g2 + 2, q.g1 + 2, q.g4 - 2;
        DL.AddRectFilled(dl, P1, P2, theme.scale_alpha(stripe, a), 0);
    end
end
end

-- Who a plate belongs to, for who shows and who folds in a crowd (platecrowd.lua): its class, whether it comes back at once, its place in it
tidy.fold = { n = 0, m = 0, list = {}, look = {}, OUT = { [15] = true, [7] = true, [2] = true, [19] = true, [193] = true, [14] = true, [17] = true, [28] = true }, SOON = 10, hits = 0, hit = {} };
do
local fold = tidy.fold;
-- in trouble: few HP (where the bar turns red), doom, petrified, asleep, charmed, terror
function fold.trouble(r)
    if (r.hpp <= (r.bad_hp and 35 or 25)) then r.bad_hp = true; return true; end
    r.bad_hp = false;
    for k = 1, r.n do if (fold.OUT[r.id[k]] and not r.buff[k]) then return true; end end
    return false;
end
-- an enemy that counts for less than before (asleep, or no longer about to wake) keeps its place in the order a moment, so plates don't change hands
-- each time a sleep lands or drops
function fold.held(r, c, now)
    if (r.cls_was == nil or c <= r.cls_was or r.cls_at == nil or now - r.cls_at > 2.5 or now < r.cls_at) then r.cls_was, r.cls_at = c, now; elseif (c > r.cls_was) then return r.cls_was; end
    return c;
end
function fold.class(r, i, now)
    local e = doing(r, now);
    if (e ~= nil and e.state == 'go') then r.busy_at = now; end
    local at = in_party[r.sid];
    if (at ~= nil or group_pet[i]) then
        r.trouble = at ~= nil and fold.trouble(r);
        if (r.trouble) then return 1, true, at; end
        return (at == nil) and ((r.luopan and i == my_pet) and 2.5 or 3.5) or ((r.busy_at ~= nil and now - r.busy_at < 5) and 2 or 3), false, at or i;
    end
    r.trouble = false;
    local far = r.fold and (r.dist2 or 0) or (r.on_at or 0);   -- (who shows keeps its place: the one that has it longest first)
    if (r.kind == 'mob') then
        if (r.busy_at ~= nil and now - r.busy_at < 1.5) then return 4, true, far; end
        local wakes = false;
        if (r.asleep) then
            for k = 1, r.n do if (mobdebuff.IS_SLEEP[r.id[k]]) then local left = r.secs[k]; wakes = left ~= false and left >= 0 and left - (now - r.at) < fold.SOON; break; end end
            if (not wakes) then r.slept = true; return fold.held(r, 7, now), false, far; end
        end
        local woke = r.slept and not r.asleep;   -- (it was asleep when it folded)
        if (woke and not r.fold) then r.slept = false; end
        return fold.held(r, wakes and 5.5 or (r.engaged and 5 or 6), now), woke == true, far;
    end
    return (r.kind == 'npc') and 9 or (group_i[i] and 7.5 or 8), false, far;
end
-- a folded one: true, nothing else to do for it this frame. Its name stays hidden, and a few times a second it is looked at again: where it
-- stands, how it is, and whether there is room (platecrowd.lua)
function fold.skip(ent, i, sid, kind, now, ring, fx, fy, sw, sh)
    local r = rec[i];
    if (r == nil or r.sid ~= sid or r.fold ~= true or tidy.chain(sid, kind) ~= nil or tidy.acting(r, now) or tidy.calm(r, now) ~= (r.plain == true) or (r.veil or 0) < 1 or r.fw == nil or r.at_tick ~= tick - 1) then return false; end
    if (owned[i] == sid) then mark[i] = tick; else take_name(ent, i, sid); end
    r.seen, r.at_tick, r.kind, r.target, r.lit, r.pick = now, tick, kind, false, nil, false;
    fold.n = fold.n + 1; fold.list[fold.n] = r;
    if (r.look_at ~= nil and now < r.look_at and r.look_at - now < 1 and not (r.g ~= nil and r.g.out == 1)) then   -- (the only one of its fight: it gets a place at once)
        if (r.fx ~= nil) then local g = fold.pile(r, r.fx, r.fy); g.rest = g.rest + 1; end
        return true;
    end
    r.look_at = now + 0.12 + (i % 7) * 0.01;
    local sx, sy = ring.head_at(ent, i, r.grown, r.seat);
    if (sx == nil or sx * fx < 0 or sx * fx > sw or sy * fy < 0 or sy * fy > sh) then r.fx = nil; return true; end   -- (out of view: not in a chip either)
    r.fx, r.fy = sx * fx, sy * fy + (r.foff or 0);
    r.hpp, r.dist2 = min(100, max(0, floor(ent:GetHPPercent(i) or 0))), ent:GetDistance(i) or 0;
    if (kind == 'mob') then r.engaged = engaged(ent, i, now); end
    if (cfg.debuffs ~= false or cfg.buffs ~= false) then gather(r, now); end
    tidy.look_up(r, ent, now);
    if (r.plain) then r.n = 0; end
    fold.m = fold.m + 1;
    local q = fold.look[fold.m];
    if (q == nil) then q = {}; fold.look[fold.m] = q; end
    q.i, q.r, q.x, q.y, q.hl, q.hr, q.up, q.down, q.spare, q.g = i, r, r.fx, r.fy, r.fw, r.fr, r.fup, r.fdown, in_party[sid] == nil and group_pet[i] ~= true, fold.pile(r, r.fx, r.fy);
    q.reach = r.plain and theme.px(16) or nil;
    q.cls, q.now, q.far = fold.class(r, i, now);
    q.soon = q.cls == 2;
    return true;
end
-- Who belongs together: your party with its pets; everybody else by the fight they stand in, whose middle goes along with them. A fight has one chip
fold.REACH = 420;
fold.mine, fold.piles, fold.np1 = { n = 0, out = 0, rest = 0, t = 0, mine = true }, {}, 0;
local function far(g, x, y) return math.abs(g.x - x) + math.abs(g.y - y) * 1.5; end
function fold.pile(r, x, y)
    if (in_party[r.sid] ~= nil or group_pet[r.i] == true) then r.g = fold.mine; return fold.mine; end
    local reach, g = theme.px(fold.REACH), r.g;
    if (g == nil or g.mine or g.t < tick - 1 or far(g, x, y) > reach * 1.5) then
        g = nil;
        local spare, best = nil, reach;
        for k = 1, #fold.piles do
            local o = fold.piles[k];
            if (o.t < tick - 1) then spare = spare or o; elseif (far(o, x, y) < best) then g, best = o, far(o, x, y); end
        end
        if (g == nil) then
            g = spare or {};
            if (spare == nil) then fold.piles[#fold.piles + 1] = g; end
            g.x, g.y, g.sx, g.sy, g.c, g.t, g.out, g.rest, g.n, g.host = x, y, 0, 0, 0, tick, 0, 0, 0, nil;
        end
        r.g = g;
    end
    g.t, g.sx, g.sy, g.c = tick, g.sx + x, g.sy + y, g.c + 1;
    return g;
end
-- before a frame's plates: where each fight is now; two that came together are one
function fold.begin()
    fold.n, fold.m, fold.mine.rest = 0, 0, 0;
    for k = 1, #fold.piles do local g = fold.piles[k]; if (g.c > 0) then g.x, g.y = g.sx / g.c, g.sy / g.c; end g.sx, g.sy, g.c, g.rest = 0, 0, 0, 0; end
    for k = 1, #fold.piles do
        local a = fold.piles[k];
        for j = k + 1, #fold.piles do
            local b = fold.piles[j];
            if (a.t >= tick - 1 and b.t >= tick - 1 and math.abs(a.x - b.x) + math.abs(a.y - b.y) * 1.5 < theme.px(fold.REACH) * 0.7) then b.t = -9; end   -- (its people look for the nearest, which is a)
        end
    end
end
function fold.count(r)
    local g = r.g;
    if (r.fx == nil or g == nil) then return; end
    g.n = g.n + 1;
    if (g.mine) then
        g.bad = g.bad or r.trouble;
        -- (what the +N says of them: the lowest HP, under 75 %, and the worst there is to take off)
        if (r.hpp < ((r.chip_hp and 80) or 75)) then r.chip_hp = true; g.low = min(g.low or 100, r.hpp); else r.chip_hp = false; end
        for k = 1, r.n do local b = not r.buff[k] and BAD[r.id[k]] or nil; if (b ~= nil and b < (g.ill_n or 99)) then g.ill, g.ill_n = r.id[k], b; end end
    else if (r.asleep) then g.zz = g.zz + 1; end g.kind = g.kind or r; end
end
fold.PLUS = {}; for k = 1, 99 do fold.PLUS[k] = '+' .. k; end
fold.RED = theme.u32(110, 20, 20, 225);
-- Nothing but free ground for a chip: no plate, no cast, no other chip, and on the screen
fold.taken, fold.tn = {}, 0;
function fold.take(x1, y1, x2, y2) local t, o = fold.taken, fold.tn * 4; t[o + 1], t[o + 2], t[o + 3], t[o + 4] = x1, y1, x2, y2; fold.tn = fold.tn + 1; end
function fold.free(x1, y1, x2, y2)   -- (else the top and bottom of what is there)
    local t = fold.taken;
    for o = 0, (fold.tn - 1) * 4, 4 do if (x1 < t[o + 3] and x2 > t[o + 1] and y1 < t[o + 4] and y2 > t[o + 2]) then return false, t[o + 2], t[o + 4]; end end
    return x1 >= 2 and x2 <= fold.sw - 2 and y1 >= 2 and y2 <= fold.sh - 2;
end
local function at_side(g, q, side)   -- the place left (-1) or right (1) of that plate
    local x = (side < 0) and q.g1 - 3 - g.w or q.r3 + 3;
    local y = max(q.g2, q.g4 - g.h);
    if (fold.free(x, y, x + g.w, y + g.h)) then g.x1, g.y1 = x, y; return true; end
    return false;
end
-- A chip keeps its place at its plate while that is free. Your party's: at your own plate. A fight's: at its edge, the leftmost plate with room
-- on its left, then the rightmost with room on its right; else over all of it, or under it
local edge = {};
local function leftmost(a, b) if (a.g1 ~= b.g1) then return a.g1 < b.g1; end return a.i < b.i; end
function fold.place_chip(g, np, now)
    local own = nil;
    for k = 1, np do if (place[k].own) then own = place[k]; end end
    local home = not g.mine or own == nil or g.host == own.i or (g.home ~= nil and now - g.home < 2);   -- (your party's looks for your plate again after a while)
    if (home) then for k = 1, np do local q = place[k]; if (g.host == q.i and fold.shown(q) and at_side(g, q, g.side)) then g.q = q; return true; end end end
    g.home = now;
    local n = 0;
    if (g.mine and own ~= nil and fold.shown(own)) then
        for side = -1, 1, 2 do if (at_side(g, own, side)) then g.host, g.side, g.q = own.i, side, own; return true; end end
    end
    for all = 0, 1 do   -- (its own plates; then anybody's)
        n = 0;
        for k = 1, np do local q = place[k]; if (fold.shown(q) and (all == 1 or q.r.g == g)) then n = n + 1; edge[n] = q; end end
        for k = #edge, n + 1, -1 do edge[k] = nil; end
        table.sort(edge, leftmost);
        for k = 1, n do if (at_side(g, edge[k], -1)) then g.host, g.side, g.q = edge[k].i, -1, edge[k]; return true; end end
        for k = n, 1, -1 do if (at_side(g, edge[k], 1)) then g.host, g.side, g.q = edge[k].i, 1, edge[k]; return true; end end
        if (n > 0) then
            for way = -1, 1, 2 do
                local x, y = floor(max(2, edge[1].g1)), edge[1].g2;
                for _ = 1, 40 do
                    local ok, top, low = fold.free(x, y, x + g.w, y + g.h);
                    if (ok) then g.x1, g.y1, g.host, g.side, g.q = x, y, nil, -1, edge[1]; return true; end
                    if (top == nil) then break; end
                    y = (way < 0) and top - g.h - 1 or low + 1;
                end
            end
        end
    end
    g.host = nil;
    return false;
end
function fold.shown(q) return q.g1 ~= nil and not q.out and not q.r.fold and (q.r.veil or 0) < 0.5; end
function fold.chip(dl, g, np, now)
    A = 1;
    local n, zz = g.n, g.mine and 0 or g.zz;
    local text = fold.PLUS[min(n, 99)];
    font(0.86);
    local pad, tri_w, w = theme.px(5), theme.px(5), wide(text);
    local s = (zz > 0) and max(14, theme.px(14)) or 0;
    local ill = g.mine and g.ill and sicon.get(g.ill) or nil;
    local hp, is = g.mine and g.low and PCT[g.low] or nil, max(16, theme.px(17));
    local zt = (zz > 0 and zz < n) and tostring(zz) or nil;   -- (all of them: only the picture)
    g.w, g.h = pad * 2 + tri_w + 4 + w + ((zz > 0) and s + pad + (zt and wide(zt) + 2 or 0) or 0) + (ill and is + pad or 0) + (hp and wide('88%') + pad or 0), theme.px(24);
    if (not fold.place_chip(g, np, now)) then return; end
    local x1, y1, x2, y2 = floor(g.x1), floor(g.y1), floor(g.x1) + g.w, floor(g.y1) + g.h;
    if (g.side < 0 and g.host ~= nil) then g.q.r.chip_w = g.w + 3; end
    fold.take(x1 - 2, y1, x2 + 2, y2);
    local K, o = crowd.K, crowd.kn * 4;
    K[o + 1], K[o + 2], K[o + 3], K[o + 4], crowd.kn = x1, y1, x2, y2, crowd.kn + 1;
    if (fold.lx1 ~= nil and fold.open ~= g and x1 < fold.lx2 and x2 > fold.lx1 and y1 < fold.ly2 and y2 > fold.ly1) then return; end   -- (under the open list)
    local col, stripe;
    if (g.mine) then col, stripe = tidy.colour(fold.MATE); if (g.bad) then col = fold.RED; end else col, stripe = tidy.colour(g.kind); end
    P1[1], P1[2], P2[1], P2[2] = x1, y1, x2, y2;
    DL.AddRectFilled(dl, P1, P2, col, 5);
    if (stripe ~= nil) then P1[1], P1[2], P2[1], P2[2] = x1, y1 + 2, x1 + 2, y2 - 2; DL.AddRectFilled(dl, P1, P2, stripe, 0); end
    local mid = (y1 + y2) / 2;
    local tx, th = x1 + pad, theme.px(4);
    local turn = x1 < theme.px(200) or (g.side > 0 and x2 < fold.sw - theme.px(200));   -- (the side the list opens on: away from the plate, where the screen has room)
    if (fold.open == g) then turn = fold.side == 1; end
    if (turn) then tidy.tri(dl, tx + tri_w, mid, tx, mid - th, tx, mid + th, WHITE); else tidy.tri(dl, tx, mid, tx + tri_w, mid - th, tx + tri_w, mid + th, WHITE); end
    words_at(dl, floor(tx + tri_w + 4), floor(mid - cur / 2), WHITE, text);
    if (zz > 0) then
        local ix, iy = floor(tx + tri_w + 4 + w + pad), floor(mid - s / 2);
        local ic = sicon.get(2);   -- (the game's sleep)
        if (ic ~= nil) then P1[1], P1[2], P2[1], P2[2] = ix, iy, ix + s, iy + s; DL.AddImage(dl, ic.ptr, P1, P2, UV0, UV1, 0xFFFFFFFF); end
        if (zt) then words_at(dl, ix + s + 2, floor(mid - cur / 2), WHITE, zt); end
    end
    local ex = floor(tx + tri_w + 4 + w + pad);
    if (ill ~= nil) then
        P1[1], P1[2] = ex, floor(mid - is / 2); P2[1], P2[2] = ex + is, P1[2] + is;
        DL.AddImage(dl, ill.ptr, P1, P2, UV0, UV1, 0xFFFFFFFF); DL.AddRect(dl, P1, P2, BAD_C, 2, 0, 1);
        ex = ex + is + pad;
    end
    if (hp ~= nil) then words_at(dl, ex, floor(mid - cur / 2), theme.HP_U32[g.low] or WHITE, hp); end
    local o = fold.hit[fold.hits + 1];
    if (o == nil) then o = {}; fold.hit[fold.hits + 1] = o; end
    fold.hits = fold.hits + 1;
    o.x1, o.y1, o.x2, o.y2, o.g, o.turn, o.past = x1, y1, x2, y2, g, turn, (g.side < 0) and g.q.r3 or x2;
end
function fold.chips(dl, np, sw, sh, now)
    fold.hits, fold.np, fold.sw, fold.sh, fold.tn = 0, np, sw, sh, 0;
    crowd.kn = 0;
    local mine = fold.mine;
    mine.n, mine.bad, mine.low, mine.ill, mine.ill_n = 0, false, nil, nil, nil;
    for k = 1, #fold.piles do local g = fold.piles[k]; g.n, g.zz, g.kind = 0, 0, nil; end
    for k = 1, fold.n do fold.count(fold.list[k]); end
    for k = 1, np do
        local q = place[k];
        q.r.chip_w = 0;
        if (q.r.fold and (q.r.veil or 0) > 0.3) then q.r.fx, q.r.fy = q.cx, q.at; fold.n = fold.n + 1; fold.list[fold.n] = q.r; fold.count(q.r); end
        if (fold.shown(q)) then fold.take(q.g1, q.g2 - (q.head or 0), q.r3, q.r4); if (q.c3 ~= nil) then fold.take(q.c1, q.c2, q.c3, q.c4); end if (q.t3 ~= nil) then fold.take(q.t1, q.t2, q.t3, q.t4); end end
    end
    -- (never a "+1": that one has a place of its own, platecrowd.lua)
    if (mine.n > 1) then fold.chip(dl, mine, np, now); end
    for k = 1, #fold.piles do local g = fold.piles[k]; if (g.t == tick and g.n > 1) then fold.chip(dl, g, np, now); end end
end
fold.MATE = { kind = 'pc', i = 0, sid = 0 };
-- who the open list never lies on: you, your target, who you are picking, your party
function fold.safe(q) return q.own or q.fix or q.r.lit ~= nil or not q.spare; end
-- true: the open list lies on it, so it isn't drawn meanwhile
function fold.under(q)
    if (fold.open == nil or fold.lx1 == nil or fold.safe(q)) then return false; end
    return q.cx - q.half < fold.lx2 and q.cx + q.half + q.iw > fold.lx1 and q.at - q.up < fold.ly2 and q.at + q.down > fold.ly1;
end
end

local function sides_for(n, fs, now)
    for k = 1, n do
        local q = place[k];
        q.tx1, q.tx2 = nil, nil;
        local r = q.r;
        if (not r.target and not q.keep) then
            local e = doing(r, now);
            if (e ~= nil and (r.act_t ~= e.t0 or r.act_by)) then
                local th, _, h = act_px(fs, q.k);
                local text = acts.label(e) or '';
                local w = min(wide1(text) * th / fs, max(q.w, theme.px(80)) * 1.6);
                if (r.act_t ~= e.t0) then
                    r.act_t, r.act_by = e.t0, nil;
                    if (q.slim > 0.5) then
                        -- (two columns: on its outer side)
                        local s = crowd.side(place, n, q, w, h, theme.px(4) + 3, 1);
                        if (s ~= 0) then r.act_by = s; end
                    end
                else   -- (where it is, for the next one that starts)
                    local x = q.x + q.dx + ((r.act_by > 0) and (q.half + q.iw + 7 + w / 2) or -(q.hl + 4 + w / 2));
                    q.tx1, q.tx2 = x - w / 2, x + w / 2;
                end
            end
        end
    end
end

-- its height with what it shows now, for the check against windows and other plates: name and bar, then the rest; the same slim
local function height(r, k, w, fs, now, name)
    local top, h, stop, sh = 0, 0, 0, 0;
    if (bar_on(r)) then
        local pct = cfg.pct ~= false and (r.big or w >= theme.px(56));
        top, stop = max(5, floor(theme.px(pct and 11 or 8) * k + 0.5)) + 5, tidy.thin(r) + 3;
    end
    if (name) then local nh = px_of(fs, r.nm * (r.bold and tidy.LIT or 1)) * pname.tall(cfg, r.marks);   -- (your party: as high as a targeted one, so nothing moves for it)
        top, stop = top + nh + 2, stop + nh - 1; end
    local e = doing(r, now);
    r.act_e, r.acth = e, nil;
    if (e ~= nil and not beside(r, e)) then
        local _, _, ah = act_px(fs, k);
        r.acth = ah + 3;
        h, sh = h + ah + 3, sh + ah + 3;
    end
    if (r.n > 0 and besides()) then
        local _, _, _, _, _, _, rh, _, _, hh = wing(r, k, fs, false);
        local _, _, _, _, _, _, rl, _, _, sl = wing(r, k, fs, true);
        if (r.i == self_i) then return top, h, stop, sh, max(0, hh + 2 - top - h); end
        if (r.tie) then
            local e, es = max(0, rh - 2 - top) / 2, max(0, rl - 2 - stop) / 2;   -- (as in draw_plate: the first row's half of it goes under the bar, the rest over the name)
            return top, max(h, hh - 2 - e - top + 3, 3), stop, max(sh, sl - 2 - es - stop + 3, 3), e + (es - e) * (r.slim or 0) + 3;
        end
        h, sh = max(h, hh - 2 - top), max(sh, sl - 2 - stop);
    elseif (r.n > 0) then
        local th = (cfg.times ~= false and r.timed) and px_of(fs, turns.time(r, k)) or 0;
        h, sh = h + min(math.ceil(r.n / per_row(w)), max(1, cfg.rows or 3)) * (icon_px(r, k, fs, false) + th + 1) + 2, sh + icon_px(r, k, fs, true) + th + 5;   -- (some room beyond: they belong to this plate, not the next)
    end
    return top, h, stop, sh;
end

------------------------------------------------------------
-- a frame
------------------------------------------------------------
local function record(ent, i, sid, kind)
    local r = rec[i];
    if (r == nil or r.sid ~= sid) then
        r = { i = i, luopan = kind ~= 'pc' and luopan(ent, i), sid = sid, at = -10, sized = -10, n = 0, id = {}, txt = {}, long = {}, buff = {}, unsure = {}, secs = {}, name = ent:GetName(i) or '' };
        rec[i] = r;
    end
    return r;
end
local function name_colour(ent, i, r)
    local game = cfg.name_col ~= 'meeb' and pname.COL or nil;
    if (i == self_i) then r.col = WHITE;   -- (yours: nobody else of your group has it)
    elseif (r.kind == 'mob') then
        local cl = band(ent:GetClaimStatus(i) or 0, 0xFFFF);
        r.col = (cl == 0) and (game and game.free or FREE) or (group_low[cl] and OURS or OTHERS);
    elseif (r.kind == 'npc') then r.col = game and game.npc or NPC;
    elseif (r.kind == 'pal') then r.col = game and game.party or PARTY;
    else r.col = in_party[r.sid] and (game and game.party or PARTY) or (group[r.sid] and ALLY or (game and game.pc or PLAYER)); end
    if (r.plain and in_party[r.sid]) then r.col = ((turns.many or 0) > 1) and pname.COL.party or pname.COL.pc; end   -- (as the game writes them)
end

-- Who is over the limit: a small name and nothing else, in place of the game's big one, which lies over the plates (the dev, 12-27: a
-- pull of a dozen and more). It stays at its owner's head, or goes to the nearest free place over or under it; with none, it is faint and
-- under the plates. The same for a name that would lie on your target's plate, of someone who gets no plate by your settings.
local mini = { n = 0, shown = 0, MOST = 28 };   -- [1..n]: entity indexes (under 0: only over your target's plate), MOST: at most
do
local tags, ntags = {}, 0;                     -- x1, y1, x2, y2 of the names placed this frame
local function in_way(x1, y1, x2, y2, np)      -- the top and the bottom of what lies there; nil: free
    for k = 1, np do
        local q = place[k];
        if ((q.r.veil or 0) < 0.5 and not q.out) then
            local x, y = q.x + q.dx, q.y - q.lift;
            local up = q.up_full + (q.up_slim - q.up_full) * q.slim;
            if (x1 < x + q.hr and x2 > x - q.hl and y1 < y + q.down and y2 > y - up) then return y - up, y + q.down; end
        end
    end
    for o = 0, (ntags - 1) * 4, 4 do
        if (x1 < tags[o + 3] and x2 > tags[o + 1] and y1 < tags[o + 4] - 1 and y2 > tags[o + 2] + 1) then return tags[o + 2], tags[o + 4]; end
    end
    return nil;
end
function mini.draw(ent, dl, np, now, dt, ring, fx, fy, sw, sh, base)
    ntags, mini.shown = 0, 0;
    if (mini.n == 0) then return; end
    local m = max(9 / FS, 0.6 * base * (tonumber(cfg.name_size) or 100) / 100);
    font(m);
    local h = cur;
    local t = (np > 0 and place[1].r.target) and place[1] or nil;
    for e = 1, mini.n do
        local i, free_one = mini[e], false;
        if (i < 0) then i, free_one = -i, true; end
        local sid = ent:GetServerId(i) or 0;
        local kind = kind_of(ent, i);
        if (sid ~= 0 and kind ~= nil and alive(ent, i, kind)) then
            local r = record(ent, i, sid, kind);
            r.seen, r.kind = now, kind;
            local sx, sy, _, ppy = ring.head_at(ent, i, r.grown or 1, r.seat);
            if (sx ~= nil and sx * fx > -60 and sx * fx < sw + 60 and sy * fy > -40 and sy * fy < sh + 40 and r.name ~= '') then
                local x, y = sx * fx, sy * fy + ((kind == 'pc') and 0.22 * ppy * fy or 0) + h * 0.5;
                local hw = wide(r.name) / 2 + 2;
                local mine = true;
                if (free_one) then   -- (the game's name there is about twice this one)
                    if (t == nil or t.out) then mine = false;
                    else
                        local tx, ty = t.x + t.dx, t.y - t.lift;
                        mine = x - hw * 2 < tx + t.hr and x + hw * 2 > tx - t.hl and y - h * 1.6 < ty + t.down and y + h * 0.8 > ty - t.up_full;
                    end
                    mine = tidy.steady(r, 'plain', mine, now, 0.4);
                end
                if (mine and take_name(ent, i, sid)) then
                    if (r.tag_at == nil or now - r.tag_at > 0.2 + (i % 7) * 0.02 or now < r.tag_at) then
                        local fresh = r.tag_at == nil or now - r.tag_at > 1 or now < r.tag_at;
                        r.tag_at = now;
                        local at, ok = 0, false;
                        -- where it is now is good enough while it is free; then up, then down
                        if (not fresh and in_way(x - hw, y + r.tag_y - h, x + hw, y + r.tag_y, np) == nil and (r.tag_y == 0 or in_way(x - hw, y - h, x + hw, y, np) ~= nil)) then at, ok = r.tag_y, true; end
                        for way = -1, 1, 2 do
                            if (ok) then break; end
                            at = 0;
                            for _ = 1, 9 do
                                local top, low = in_way(x - hw, y + at - h, x + hw, y + at, np);
                                if (top == nil) then ok = true; break; end
                                at = (way < 0) and (top - 1 - y) or (low + 1 + h - y);
                                if (at < -theme.px(80) or at > theme.px(46)) then break; end
                            end
                        end
                        r.tag_y, r.tag_ok = ok and at or 0, ok;
                        if (fresh) then r.tag = r.tag_y; end
                    end
                    r.tag = r.tag + (r.tag_y - r.tag) * min(1, dt * 10);
                    local b = y + r.tag;
                    if (not covered(x - hw, b - h, x + hw, b)) then
                        local o = ntags * 4;
                        tags[o + 1], tags[o + 2], tags[o + 3], tags[o + 4] = x - hw, y + r.tag_y - h, x + hw, y + r.tag_y;
                        ntags = ntags + 1;
                        name_colour(ent, i, r);
                        if (ready(r.name)) then pname.draw(dl, cfg, x, b, r.col, r.name, r.tag_ok and 0.7 or 0.35, nil, cur); end
                        if (kind == 'pc' and cfg.bazaar ~= false) then
                            if (r.marks == nil or now - r.marks_at > 0.5 or now < r.marks_at) then r.marks, r.marks_at = pname.look(cfg, ent, i, sid), now; end
                            if (r.marks.shop) then A = r.tag_ok and 1 or 0.6; words_at(dl, floor(x + hw + 2), floor(b - h), tidy.shop.COL, tidy.shop.WORD); end
                        end
                        mini.shown = mini.shown + 1;
                    end
                end
            end
        end
    end
end
end

-- Who has a bazaar: the word, small, in the color the target bar writes your menu's line in, never the game's bag (the dev, 12-28: "still no
-- indicator there is a bazaar til i check someone", "do not send that cursed bazaar icon again"). It takes no room of its own, so no plate moves for
-- it: over the plate or the name, else right, left or under it, wherever nothing else is; right of the cursor on your target. Someone whose name the
-- game writes has it over that name, the nearest MOST of them; the names themselves stay the game's
do
local shop = { WORD = 'Bazaar', COL = theme.u32(140, 204, 255), MOST = 12, n = 0 };
tidy.shop = shop;
local rects = {};
local function clash(x1, y1, x2, y2, np, own)
    for k = 1, np do
        local q = place[k];
        if (q ~= own and not q.out and (q.r.veil or 0) < 0.5) then
            local a, b, c, d = q.g1, q.g2, q.g3, q.g4;
            if (not turns.join or a == nil) then a, b, c, d = q.cx - q.hl, q.at - q.up, q.cx + q.hr, q.at + q.down; end
            if (x1 < c and x2 > a and y1 < d and y2 > b) then return true; end
        end
    end
    for o = 0, (shop.n - 1) * 4, 4 do
        if (x1 < rects[o + 3] and x2 > rects[o + 1] and y1 < rects[o + 4] and y2 > rects[o + 2]) then return true; end
    end
    for k = 1, tidy.fold.hits do
        local o = tidy.fold.hit[k];
        if (x1 < o.x2 and x2 > o.x1 and y1 < o.y2 and y2 > o.y1) then return true; end
    end
    return covered(x1, y1, x2, y2);
end
local function put(dl, x, y, w, h)
    local o = shop.n * 4;
    rects[o + 1], rects[o + 2], rects[o + 3], rects[o + 4] = x, y, x + w, y + h;
    shop.n = shop.n + 1;
    words_at(dl, x, y, shop.COL, shop.WORD);
end
function shop.size() font(max(0.72, 12 / FS)); return wide(shop.WORD), cur; end
function shop.draw(dl, ent, np, now, ring, fx, fy, sw, sh)
    shop.n = 0;
    if (cfg.bazaar == false) then return; end
    local w, h = nil, nil;
    for o = 1, np do
        local q = place[o];
        local r = q.r;
        if (r.marks ~= nil and r.marks.shop and not q.out and (r.veil or 0) < 0.5 and (r.target or q.own or r.lit ~= nil or not tidy.fold.under(q))) then
            if (w == nil) then w, h = shop.size(); end
            A = strength(r);
            local x1, y1, x2, y2 = q.g1, q.g2, q.g3, q.g4;
            if (not turns.join or x1 == nil) then x1, y1, x2, y2 = q.cx - q.hl, q.at - q.up, q.cx + q.hr, q.at + q.down; end
            if (q.cap > 0) then put(dl, floor(q.cx + max(theme.px(12), q.cap * 0.45) + 3), floor(y1 - 1 - h), w, h);   -- (right of its cursor, in room that is always kept)
            elseif (r.target or r.lit ~= nil) then put(dl, floor(q.cx - w / 2), floor(y1 - 1 - h), w, h);
            else
                local found, sx, sy = nil, 0, 0;
                for t = 0, 4 do   -- (0: where it was)
                    local at = (t == 0) and (now - (r.shop_t or now) < 1 and r.shop_at or 1) or t;
                    if (at == 1) then sx, sy = q.cx - w / 2, y1 - h + (r.plain and 1 or -1);
                    elseif (at == 2) then sx, sy = x2 + 3, (y1 + y2 - h) / 2;
                    elseif (at == 3) then sx, sy = x1 - 3 - w, (y1 + y2 - h) / 2;
                    else sx, sy = q.cx - w / 2, y2 + 1; end
                    sx, sy = floor(sx), floor(sy);
                    if (not (at == 1 and (q.ce ~= nil or r.act_e ~= nil)) and not clash(sx, sy, sx + w, sy + h, np, q)) then found = at; break; end
                end
                if (found ~= r.shop_at or now - (r.shop_t or 0) >= 1 or now < r.shop_t) then r.shop_t = now; end   -- (over it again after a second, where that is free)
                r.shop_at = found;
                if (found ~= nil) then put(dl, sx, sy, w, h); end
            end
        end
    end
    A = 1;
    local letters, shown = turns.letters, 0;
    for k = 1, sweep.bn do
        if (shown >= shop.MOST) then break; end
        local i = sweep.blist[k].i;
        if (owned[i] == nil and band(ent:GetRenderFlags0(i) or 0, 0x200) ~= 0) then   -- (owned: it has a plate or a small name)
            local x, y, depth, ppy = ring.head_at(ent, i, 1);
            if (x ~= nil) then
                if (w == nil) then w, h = shop.size(); end
                -- over the game's name, as a bar would stand there (frame, r.keep)
                local lk = max(0.15, min((plugin.font ~= nil) and 1 or 3, 12 / max(depth, 1)));
                x = floor(x * fx - w / 2);
                y = floor((y + 0.22 * ppy) * fy - letters * ((cfg.stars == true and not plugin.no_stars) and 1.36 or 0.2) * lk - 1 - h);
                if (x + w > 0 and x < sw and y + h > 0 and y < sh) then
                    shown = shown + 1;
                    if (not clash(x, y, x + w, y + h, np, nil)) then put(dl, x, y, w, h); end
                end
            end
        end
    end
end
end

function tidy.shows(q) return not q.out and not q.r.target and not q.r.pick and not q.own and (q.r.veil or 0) < 1 and q.ce == nil and not tidy.fold.under(q); end
-- Plates and the enemies you look at (the dev, 12-28: "prob shouldnt cover models", their own plate on the face of the one they fought, the camera
-- behind them). The body of your target, and of each enemy that fights you: from its head point down, by the size its plate goes by (measure)
do
local B, N, nb, nn = {}, {}, 0, 0;   -- x1, y1, x2, y2, whether your target's, whose: last frame's, and this one's as they come
function tidy.body(r, x, y, ppy, fx, fy)
    local tall = r.tall or 1.7;
    local half = 0.42 * min(r.wide or tall, tall * 1.6) * ppy * fx;
    local o = nn * 6;
    N[o + 1], N[o + 2], N[o + 3], N[o + 4], N[o + 5], N[o + 6] = x - half, y + 0.15 * ppy * fy, x + half, y + tall * ppy * fy, r.target == true, r.i;
    nn = nn + 1;
end
function tidy.on_body(x1, y1, x2, y2, only)   -- (only: the main one, below)
    for o = 0, (nb - 1) * 6, 6 do
        if ((o == tidy.main or not only) and min(x2, B[o + 3]) - max(x1, B[o + 1]) > 6 and min(y2, B[o + 4]) - max(y1, B[o + 2]) > 4) then return true; end
    end
    return false;
end
-- Yours: over your head it lies on whoever stands past you. So it goes under your feet once it does, and stays there until the fight is over: one
-- change a fight, faded and not slid. Not where a window or the screen's end is in the way: then it stays over you, see-through
local function since(r, key, is, now) if (not is) then r[key] = nil; return 0; end if (r[key] == nil or now < r[key]) then r[key] = now; end return now - r[key]; end
-- Your party's (and its trusts' and pets'): one that would lie on the main body, your target's or else the biggest of those that fight you, goes into
-- the +N at your own plate (q.tuck; the dev's shots of 12-28), and is back over its owner's head once that has been clear for a while.
-- Who has to show has a place off the body: in trouble, targeted, or the only one ("never a +1"). r.mode: 1 under the feet, 2 beside the body, where
-- the feet are behind it too (somebody hidden behind the target); the side is the nearer one and stays. Each change waits a moment and is faded
local PAD = 8;
local function member(q, hl, hr, up, down, ent, now, ring, fx, fy, sw)
    local r, o = q.r, tidy.main;
    local mode, want = r.mode or 0, nil;
    local m = (mode > 0) and theme.px(8) or 0;
    local on = o ~= nil and not r.plain and tidy.on_body(q.x - hl - m, q.y - up - m, q.x + hr + m, q.y + down + m, true);
    q.mode, q.off, q.tuck = 0, false, mode > 0;
    if (mode == 0 and not on) then r.md_want = nil; q.off = o ~= nil; return; end
    if (r.plain) then r.mode, r.mode_now, r.md_want, r.side, q.tuck = 0, 0, nil, nil, false; return; end
    -- where the feet are (beside the body: a few times a second, only for whether they are clear of it)
    local x, y = r.ft_x, r.ft_y;
    if (mode ~= 2 or r.mode_now ~= 2 or r.ft_at == nil or now - r.ft_at > 0.2 or now < r.ft_at) then
        x, y = ring.body_at(ent, q.i, r.tall or 1.7);
        if (x ~= nil) then x, y = x * fx, y * fy + theme.px(4) + up; end
        r.ft_x, r.ft_y, r.ft_at = x, y, now;
    end
    local low = x ~= nil and (o == nil or not tidy.on_body(x - hl, y - up, x + hr, y + down, true));
    if (mode == 0) then want = low and 1 or 2;
    elseif (not on) then want = 0;
    else want = low and 1 or 2; end
    if (want == mode) then r.md_want = nil;
    else
        if (r.md_want ~= want or now < r.md_at) then r.md_want, r.md_at = want, now; end
        if (now - r.md_at > ((mode == 0) and 0.3 or (want == 0) and (r.fold and 2 or 5) or (want == 2) and 0.8 or 2.5)) then
            r.mode, r.md_want, r.hop_at = want, nil, now;
            if (r.seen_crowd == nil or r.fold) then r.hop_at = -9; end   -- (nothing of it to fade)
        end
    end
    local t = now - (r.hop_at or -9);
    if (t > 0.12 or t < 0) then
        if (r.mode_now ~= r.mode) then r.mode_now = r.mode; if (not r.fold) then r.seen_crowd = nil; end end
    end
    if (t >= 0 and t < 0.3) then r.dim = max(r.dim or 0, (t < 0.12) and t / 0.12 or (0.3 - t) / 0.18); end
    local m = r.mode_now or 0;
    if (m == 1 and x ~= nil) then q.x, q.y, q.mode, q.off = x, y, 1, low;
    elseif (m == 2 and o ~= nil) then
        local x1, x2 = B[o + 1], B[o + 3];
        local l, w = x1 - PAD - hr, x2 + PAD + hl;
        if (r.side == nil or r.side_of ~= tidy.main_i) then r.side, r.side_of = (q.x < (x1 + x2) / 2) and -1 or 1, tidy.main_i; end
        if (r.side < 0 and l - hl < 2 and w + hr < sw - 2) then r.side = 1; elseif (r.side > 0 and w + hr > sw - 2 and l - hl > 2) then r.side = -1; end
        q.x, q.y, q.mode, q.off = (r.side < 0) and l or w, max(B[o + 2] + up, min(q.y, B[o + 4] - down)), 2, true;
    end
end
function tidy.aside(ent, np, now, ring, fx, fy, sw, sh)
    B, N, nb, nn = N, B, nn, 0;
    local most = 0;
    tidy.main = nil;
    for o = 0, (nb - 1) * 6, 6 do
        local a = (B[o + 5] and 1e9 or 0) + (B[o + 3] - B[o + 1]) * (B[o + 4] - B[o + 2]) * ((B[o + 6] == tidy.main_i) and 1.5 or 1);
        if (a > most) then most, tidy.main = a, o; end
    end
    if (tidy.main ~= nil) then tidy.main_i = B[tidy.main + 6]; end
    local own = nil;
    for k = 1, tidy.fold.m do
        local q = tidy.fold.look[k];
        q.mode, q.off, q.tuck = 0, false, false;
        if (not q.spare and q.r.kind ~= 'mob') then member(q, q.hl, q.hr, q.up, q.down, ent, now, ring, fx, fy, sw); end
    end
    for k = 1, np do
        local q = place[k];
        local r = q.r;
        q.mode, q.off, q.tuck = 0, false, false;
        if (q.i ~= self_i and not q.spare and not q.fix and r.kind ~= 'mob' and not q.keep) then
            member(q, q.half + 3, q.half + q.iw + 3, q.up_slim, q.down, ent, now, ring, fx, fy, sw);
        end
        if (q.i == self_i) then own = q; own.hx, own.hy = q.x, q.y; end
        if (q.i == self_i and not q.keep) then
            local on = not r.plain and tidy.on_body(q.x - q.half, q.y - q.up_full, q.x + q.half, q.y + q.down);
            local x, y, ok = nil, nil, false;
            if (on or r.low or r.low_now) then
                x, y = ring.body_at(ent, q.i, r.tall or 1.7);
                if (x ~= nil) then
                    x, y = x * fx, y * fy + theme.px(5) + q.up_full;
                    ok = y + q.down + tidy.cast_h(FS) < sh - 2 and not covered(x - q.half, y - q.up_full, x + q.half, y + q.down);
                end
            end
            local hit, clear, fits, not_ = since(r, 'low_hit', on, now), since(r, 'low_clear', not on, now), since(r, 'low_fits', ok, now), since(r, 'low_not', not ok, now);
            if (r.plain) then r.low, r.low_now = false, false;   -- (the calm look comes back over your head: it fades in anyway)
            elseif (not r.low) then if (hit > 0.3 and fits > (r.low_back and 3 or 0.3)) then r.low, r.low_at, r.low_back = true, now, nil; end
            elseif (not_ > 0.5) then r.low, r.low_at, r.low_back = false, now, true;
            elseif (clear > 3 and now - (turns.fight or -99) > tidy.CALM) then r.low, r.low_at = false, now; end
            local t = now - (r.low_at or -9);
            if (t > 0.12 or t < 0) then r.low_now = r.low; end
            if (t >= 0 and t < 0.3) then r.dim = max(r.dim or 0, (t < 0.12) and t / 0.12 or (0.3 - t) / 0.18); end
            if (r.low_now and y ~= nil) then q.x, q.y = x, y; end
        end
    end
    -- what the crowd keeps your party's plates off: that body, and your own for those that aren't over a head
    local o, K = tidy.main, crowd.B;
    crowd.bn = 0;
    if (o ~= nil) then K[1], K[2], K[3], K[4], crowd.bn = B[o + 1], B[o + 2], B[o + 3], B[o + 4], 1; end
    if (own ~= nil and own.r.low_now and own.r.tall ~= nil) then
        local h = own.y - own.up_full - own.hy;
        if (h > 4) then K[5], K[6], K[7], K[8], crowd.bn = own.x - h * 0.22, own.hy, own.x + h * 0.22, own.hy + h, 2; if (o == nil) then K[1], K[2], K[3], K[4] = 0, 0, 0, 0; end end
    end
end
-- everybody else's, your target's own apart: where one lies on your target its box is see-through (not gone: names lay bare on spells and snow, the dev, 12-28)
function tidy.see_through(np, now, dt)
    for k = 1, np do
        local q = place[k];
        local r = q.r;
        local x, y = q.x + q.dx, q.y - q.lift;
        local on = not r.target and not r.plain and not r.pick and (r.veil or 0) < 1 and tidy.on_body(x - q.half, y - q.up, x + q.half + q.iw, y + q.down, r.kind == 'mob');
        on = tidy.steady(r, 'ghostly', on, now, 0.3);
        r.ghost = (r.ghost == nil) and (on and 1 or 0) or max(0, min(1, r.ghost + (on and dt or -dt) * 5));
    end
end
end
-- the np plates in place[], where they were put
local PARTS_IN = { 1, 3, 4, 2 };
local function draw_all(ent, np, dir, join, now, ring, fy, sw, sh, dt, fx, base, picked)
    local dl = imgui.GetBackgroundDrawList();
    if (dl == nil) then return; end
    BDL = dl;
    for o = np, 1, -1 do
        local q = place[o];
        local i, r = q.i, q.r;
        q.peak, q.name, q.cx, q.at = nil, nil, q.x + q.dx, floor(q.y - q.lift + 0.5);
        local up = q.up_full + (q.up_slim - q.up_full) * q.slim;
        q.out = covered(q.cx - q.hl, q.at - up, q.cx + q.hr, q.at + q.down);
        if (q.out and join and not q.keep) then take_name(ent, i, r.sid); end   -- (under a window: neither name)
        if (not q.out) then
            local name = nil;
            if (q.keep) then name = '';
            elseif (join) then
                -- your own: if the game clears the bit again within its own frame, the name stays the game's
                if (i == self_i and owned[i] == r.sid) then
                    r.lost = (band(ent:GetRenderFlags2(i) or 0, NAME_BIT) == 0) and (r.lost or 0) + 1 or 0;
                    if (r.lost >= 10) then r.fought = true; end
                end
                -- (the game shows no name of its own over a chest or a door: as your target it has one)
                name = (take_name(ent, i, r.sid) or (r.target and i ~= self_i)) and r.name or '';
                name_colour(ent, i, r);
            end
            q.name = name;
            shown_n = shown_n + 1;
        end
    end
    if (join) then mini.draw(ent, dl, np, now, dt, ring, fx, fy, sw, sh, base); end
    if (join) then tidy.grounds(np, now); end
    -- enemies: all boxes, all bars, all numbers, all names, so each of them reads; everybody else one plate after the other, the near ones over the
    -- far ones: their boxes are solid; first strangers, then your group; you; who you are picking; then your target
    local shown = tidy.shows;
    if (join) then
        for o = np, 1, -1 do local q = place[o]; if (q.r.kind == 'mob' and shown(q)) then tidy.ground(dl, q); end end
    end
    for step = 1, #PARTS_IN do
        for o = np, 1, -1 do
            local q = place[o];
            if ((q.r.kind == 'mob' or not join) and shown(q)) then draw_plate(dl, q, dir, q.name, now, q.slim, PARTS_IN[step]); end
        end
    end
    if (join) then
        for who = 1, 2 do
            for o = np, 1, -1 do
                local q = place[o];
                if (q.r.kind ~= 'mob' and who == (q.spare and 1 or 2) and shown(q)) then tidy.ground(dl, q); draw_plate(dl, q, dir, q.name, now, q.slim); end
            end
        end
    end
    if (join) then   -- who casts: over the others
        for o = np, 1, -1 do
            local q = place[o];
            if (q.ce ~= nil and not q.own and not q.r.target and not q.r.pick and not tidy.fold.under(q)) then
                tidy.ground(dl, q); draw_plate(dl, q, dir, q.name, now, q.slim); tidy.cast(dl, q, now);
            end
        end
    end
    for step = 1, 2 do
        for o = 1, np do
            local q = place[o];
            if (not q.out and not q.r.target and ((step == 1) and q.own or (step == 2 and q.r.pick and not q.own))) then
                if (join) then tidy.ground(dl, q); end
                q.peak = draw_plate(dl, q, dir, q.name, now, q.slim);
                if (join) then tidy.cast(dl, q, now); end
            end
        end
    end
    local q = place[1];
    if (np > 0 and (q.r.target or q.r.lit == 1)) then
        local edge = view.edge;
        -- (only when there is something of it to see)
        if (not q.out and (bar_on(q.r) or q.keep or not join or (q.name or '') ~= '') and q.cx > edge and q.cx < sw - edge and q.at > edge and q.at - q.up_full < sh - edge) then set_view(q.r.sid, true); end
    end
    if (np > 0 and q.r.target and not q.out) then
        if (join) then tidy.ground(dl, q); end
        q.peak = draw_plate(dl, q, dir, q.name, now, join and q.slim or 0);
        if (join) then tidy.cast(dl, q, now); tidy.th(dl, q); end
    end
    for o = np, 1, -1 do tidy.chains(dl, place[o], dt); end
    if (join) then tidy.fold.chips(dl, np, sw, sh, now); end
    tidy.shop.draw(dl, ent, np, now, ring, fx, fy, sw, sh);
    if (join) then
        tidy.marked(dl, np, ring);
        -- the target cursor stands on its plate and goes where that goes, over everything (the dev, 12-27: "integration w cursor is kinda poor")
        for o = np, 1, -1 do
            q = place[o];
            if (q.cap > 0 and not q.out and q.peak ~= nil) then ring.cursor_ui(dl, q.cx, min(q.peak, q.tie and q.g2 or q.peak) - 2, (picked == q.i or q.r.pick) and 2 or 1, ent, q.i); end
        end
    end
    font_end();
end

-- who has a plate this frame, in order[1..n], and who only a name; also the target's kind
function mini.choose(ent, t1, now)
    -- the target first, then your party, none of them counted, then up to the limit of the others (nearer)
    local n, cap = 0, max(1, floor(tonumber(cfg.max) or 18));
    local tk = (t1 ~= 0 and t1 <= MAX_INDEX) and kind_of(ent, t1) or nil;
    if (tk ~= nil and not off(ent, tk, t1) and alive(ent, t1, tk)) then n, cap = 1, cap + 1; order[1] = t1; end
    view.at_i = (n == 1) and t1 or nil;
    mini.n = 0;
    for c = 1, ncand do
        local i, p = cand[c].i, cand[c].p;
        if (i ~= t1) then
            local r = rec[i];
            if (p == 0 or (r ~= nil and (r.fold == true or tidy.chain(r.sid, r.kind) ~= nil or tidy.acting(r, now)))) then cap = cap + 1; end   -- (a folded one takes nobody's place)
            if (p < 6 and n < cap) then n = n + 1; order[n] = i;
            elseif (cfg.name == false or mini.n >= mini.MOST) then break;
            elseif ((p < 6 or view.at_i ~= nil) and (p > 5 or not luopan(ent, i))) then mini.n = mini.n + 1; mini[mini.n] = (p < 6) and i or -i; end
        end
    end
    return n, tk;
end
function mini.known(i, sid)   -- (new ones a few a frame)
    local r = rec[i];
    if (r ~= nil and r.sid == sid) then return true; end
    turns.fresh = turns.fresh + 1;
    return turns.fresh <= 5;
end

-- is your target on the screen: a part of it, from its feet to its head, that no window lies over. Not for a kind whose nameplates are off (nothing
-- else would show it), nor for a dead player (Raise). Your own character counts with its plate off too: you are on the party list and the self bar.
function view.look(ent, ring)
    view.away = false;
    local tg = AshitaCore:GetMemoryManager():GetTarget();
    local i = tg:GetTargetIndex(tg:GetIsSubTargetActive() == 1 and 1 or 0) or 0;
    view.i = i;
    if (i == 0 or i > MAX_INDEX) then return; end
    local sid, k = ent:GetServerId(i) or 0, (i == self_i) and 'pc' or kind_of(ent, i);
    view.edge = (view.on or view.sid ~= sid) and 0 or theme.px(50);
    if (sid ~= 0 and k == nil and band(ent:GetRenderFlags0(i) or 0, 0x200) == 0) then set_view(sid, false); view.away = true; return; end   -- (too far, not drawn)
    if (sid == 0 or k == nil or off(ent, k, i) or not alive(ent, i, k) or (k == 'npc' and (ent:GetName(i) or '') == '')) then set_view(sid, false); return; end
    local r, vw, vh = rec[i], ring.head_begin();
    if (vw == nil) then return; end
    local ds = imgui.GetIO().DisplaySize;
    local sw, sh = ds.x, ds.y;
    read_cuts(os.clock(), sw, sh);
    local x1, y1, x2, y2 = ring.body_at(ent, i, r ~= nil and r.sid == sid and r.tall or 1.7);
    local seen, e = false, view.edge;
    if (x1 ~= nil or x2 ~= nil) then
        if (x1 == nil) then x1, y1 = x2, y2; elseif (x2 == nil) then x2, y2 = x1, y1; end
        x1, y1, x2, y2 = x1 * sw / vw, y1 * sh / vh, x2 * sw / vw, y2 * sh / vh;
        for part = 0, 8 do
            local x, y = x1 + (x2 - x1) * part / 8, y1 + (y2 - y1) * part / 8;
            if (x > e and x < sw - e and y > e and y < sh - e and not covered(x, y, x, y)) then seen = true; break; end
        end
    end
    set_view(sid, seen);
    view.away = not seen;
end

local function frame(ring)
    local mm = AshitaCore:GetMemoryManager();
    local player = mm:GetPlayer();
    if (player == nil or player:GetIsZoning() ~= 0) then return; end
    if (mm:GetParty():GetMemberTargetIndex(0) == 0) then return; end
    local now = os.clock();
    local ent = mm:GetEntity();
    view.look(ent, ring);
    if (ring.ui_blocks() or ui.event()) then return; end   -- the interface hidden, a cutscene, the map or the big log

    slow.go('your group');
    read_group(now);
    slow.go('who is near');
    if (cfg.show ~= 'target' or cfg.party == 'always' or cfg.party == 'hurt' or (cfg.players ~= 'off' and cfg.players ~= 'target') or (cfg.pals ~= 'off' and cfg.pals ~= 'target') or cfg.npcs == 'all' or cfg.you == true or cfg.bazaar ~= false) then
        step_sweep(ent, now);
    else ncand = 0; end

    slow.go('names under windows');
    if (cfg.name ~= false) then hide_under(ent, ring, now); end

    local tg = mm:GetTarget();
    local two = tg:GetIsSubTargetActive() == 1;
    local t1 = tg:GetTargetIndex(two and 1 or 0) or 0;
    -- the one you are picking (<st>), or your target while an item or <stpc> picks (the flags: ring.lua)
    local sub, picking = two and (tg:GetTargetIndex(0) or 0) or 0, false;
    if (sub == t1 or sub == 0) then sub, picking = -1, sub ~= 0; end
    if (not two) then local f = tg:GetSubTargetFlags(); picking = f == 512 or f == 18 or f == 525; end

    local n, tk = mini.choose(ent, t1, now);
    if (n == 0 and (sweep.bn == 0 or cfg.bazaar == false)) then return; end

    local vw, vh = ring.head_begin();
    if (vw == nil) then return; end
    local ds = imgui.GetIO().DisplaySize;
    local sw, sh = ds.x, ds.y;
    local fx, fy = sw / vw, sh / vh;
    read_cuts(now, sw, sh);
    slow.go('the Nameplate plugin');
    read_plugin(now);
    frame_fonts();
    slow.go('reading each one');
    local fs = FS;
    local letters = plugin.font or (11.4 * sh / 1080);
    turns.letters = letters;
    local base = max(0.5, min(2, (tonumber(cfg.size) or 100) / 100));

    local join = cfg.name ~= false;
    local cap = ring.cursor_size();   -- the target cursor's height, for the plate it stands on
    if (cap > 0) then cap = cap + 4; end
    local dir = ((join and cfg.icons or cfg.side) == 'under') and 1 or -1;
    local dt = min(0.25, max(0, now - moved_at));
    moved_at = now;
    local np, one_at, one_size = 0, 99, nil;
    local folds, fold = join and cfg.apart ~= false, tidy.fold;
    fold.begin();
    turns.join = join;
    tidy.game_look.linkshell, tidy.game_look.stars = cfg.linkshell, cfg.stars;
    local foe = cfg.fade ~= false and tk == 'mob' and n > 0 and order[1] == t1;   -- an enemy is your target

    -- where each goes: your target first, then enemies, then the rest, nearest first
    for o = 1, n do
        local i = order[o];
        local sid = ent:GetServerId(i) or 0;
        local kind = kind_of(ent, i);
        if (sid ~= 0 and kind ~= nil and alive(ent, i, kind) and mini.known(i, sid)   -- (new ones a few a frame)
            and (i == t1 or i == sub or not folds or not fold.skip(ent, i, sid, kind, now, ring, fx, fy, sw, sh))) then
            local r = record(ent, i, sid, kind);
            r.seen, r.hpp, r.target, r.kind = now, min(100, max(0, floor(ent:GetHPPercent(i) or 0))), i == t1, kind;
            local _; r.sc, _, r.sc_left = tidy.chain(sid, kind);
            -- one of your party, or you: the plate stays as and where it is, and is marked (tidy.marked)
            r.bold, r.lit = join and in_party[sid] ~= nil, nil;
            if (r.bold and r.target) then r.target, r.lit = false, picking and 2 or 1; elseif (join and i == sub) then r.lit = 2; end
            r.pick = r.lit == 2 and not r.bold;   -- (an enemy, an NPC or a stranger: its cursor stands on its plate)
            r.big = r.target or in_party[sid] ~= nil or (r.luopan and i == my_pet);   -- you, your party and your luopan: as full as the target's
            if (kind == 'mob') then
                if (now - (r.eng_at or -9) > 0.25) then r.eng_at, r.engaged = now, engaged(ent, i, now); end
                -- (one that casts or readies something isn't faded)
                local e = foe and not r.target and doing(r, now) or nil;
                local want = (foe and not r.target and not r.pick and r.sc == nil and not (e ~= nil and e.state == 'go')) and 1 or 0;
                r.fade = (r.fade == nil) and want or (r.fade + (want - r.fade) * min(1, dt * 8));
            else r.fade = 0; end
            measure(r, ring, ent, i, now);
            local sx, sy, depth, ppy = ring.head_at(ent, i, r.grown, r.seat);
            r.depth = depth or r.depth;
            if (sx ~= nil and sx * fx > -60 and sx * fx < sw + 60 and sy * fy > -40 and sy * fy < sh + 40) then
                if (cfg.dist == true) then r.dist = sqrt(max(0, ent:GetDistance(i) or 0)); r.dcol = (i == t1 and i ~= self_i) and tidy.range(ent, r, i) or nil; end
                if (cfg.debuffs ~= false or cfg.buffs ~= false) then gather(r, now); else r.n = 0; end
                tidy.look_up(r, ent, now); tidy.dress(r, now, dt);

                local w, k = plate_size(r, ppy * fx, depth, base);
                local small = (cfg.look == 'small') and 1 or 1 - SMALLER * r.fade;
                if (i == self_i) then small = OWN; elseif (in_party[sid] ~= nil) then w, k = floor(theme.px(tonumber(cfg.width) or 96) * 0.72 * base + 0.5), 0.75 * base; end   -- (your party all alike)
                w, k = floor(w * small + 0.5), k * small;
                local cx, y = sx * fx, sy * fy;
                local keep = join and kind == 'pc' and r.fought == true;
                if (kind == 'pc' and (r.marks == nil or now - r.marks_at > 0.5 or now < r.marks_at)) then r.marks, r.marks_at = pname.look(cfg, ent, i, sid), now; end
                local starry = cfg.stars == true and not plugin.no_stars and not (r.marks ~= nil and r.marks.stars == false);   -- the game draws stars there
                -- how big the name is there: the plugin's never outgrow its font size (seen 12-27: 13 px capitals at 7 and 10 yalms)
                local lk = max(0.15, min((plugin.font ~= nil) and 1 or 3, 12 / max(depth, 1)));
                -- meeb's name: as big as the game's is there, never too small to read
                r.nm = name_m(k);
                if (cfg.look ~= 'small') then r.nm = max(r.nm, min(letters * lk, theme.px(26)) * base / fs); end
                r.nm = r.nm * ((i == self_i) and 1 or small) * (tonumber(cfg.name_size) or 100) / 100;
                -- your whole group at one size, whoever is your target: by yours (by the first in the list when you have no plate)
                if (group_i[i] or group_pet[i]) then
                    if (cfg.look == 'small') then r.nm = max(r.nm, 0.84 * base * (tonumber(cfg.name_size) or 100) / 100); end
                    local at = in_party[sid] or 9;
                    if (at < one_at and not r.plain) then one_at, one_size = at, r.nm; end
                    r.nm = tidy.size or r.nm;
                    if (i == self_i) then r.nm = r.nm * OWN; end
                end
                if (r.plain) then r.nm = max(letters * lk, 7) / fs; end   -- (as big as the game writes it there)
                if (keep) then
                    -- over the game's name, which starts 0.22 yalms under the point, and its stars, 30 px at font size 22
                    -- (seen 12-27 at two distances); no stars: right over the letters
                    y = y + 0.22 * ppy * fy - letters * (starry and 1.36 or 0.2) * lk - 3 - (tonumber(cfg.up) or 0);
                elseif (join) then
                    -- people: down to where the game's name ends, right over the head
                    if ((r.who and kind ~= 'npc') or kind == 'pc' or (kind == 'pal' and ent:GetType(i) ~= 2)) then y = y + 0.22 * ppy * fy + letters * 0.45 * lk; else y = y + 3; end
                    -- clear of the head where the point lies close over it, at most a little (some models' boxes are far off)
                    local head = (r.tall ~= nil) and ring.top_at(ent, i, r.tall + (r.seat or 0)) or nil;
                    if (r.who and kind ~= 'npc') then if (head ~= nil) then y = min(y, head * fy - theme.px(5)); end   -- (somebody of a playable race: never on the face)
                    elseif (head ~= nil and not r.plain) then y = max(y - theme.px(24), min(y, head * fy - theme.px(14))); end
                    if (not r.plain) then y = y - (tonumber(cfg.up) or 0); end
                else
                    y = y - (tonumber(cfg.lift) or 0);
                    -- people: the game's name from 0.22 yalms under the point (as above)
                    if (kind == 'pc') then
                        if (dir > 0) then y = y + 0.22 * ppy * fy + letters * 0.45 * lk + 4; else y = y + 0.22 * ppy * fy - letters * (starry and 1.36 or 0.2) * lk - 3; end
                    else
                    if (dir > 0) then y = y + 5.5 * sh / 1080 + letters * lk + 3;
                    else y = y - 4 - (r.target and ring.cursor_h() or 0); end
                    end
                end
                np = np + 1;
                local q = place[np];
                if (q == nil) then q = {}; place[np] = q; end
                if (kind == 'mob' and (r.target or r.engaged)) then tidy.body(r, sx * fx, sy * fy, ppy, fx, fy); end
                -- up from y and down from it, full size and slim
                r.boxed = join and not keep and kind ~= 'mob' and not r.plain;   -- (everybody else always has their box, icons or not: the dev, 12-27)
                r.tie = join and besides() and (r.n > 0 or (kind == 'mob' and bar_on(r)));   -- (its icons and its name and bar are one block; every enemy with a bar has it)
                if (join and r.slim == nil) then r.slim = (i ~= self_i) and 1 or 0; end   -- (its real size from the first frame: one that folds at once is remembered with it)
                local a, h, sa, sh, below = height(r, k, w, fs, now, join and not keep);
                if (join and dir > 0) then q.up_full, q.up_slim, q.down = a, sa, h + (sh - h) * (r.slim or 0);
                elseif (dir > 0) then q.up_full, q.up_slim, q.down = 0, 0, a + h;
                else q.up_full, q.up_slim, q.down = a + h, sa + sh, 0; end
                q.nw = (join and not keep) and (pname.width(tidy.names(r), r.name, strength(r), r.marks, FS) or 0) * r.nm / 2 or 0;
                q.blkh = a + (sa - a) * (r.slim or 0);
                if (below ~= nil) then q.down = q.down + below; end
                if (r.boxed or r.tie) then q.up_full, q.up_slim = q.up_full + 3, q.up_slim + 3; end   -- (the box round it)
                q.cap = (join and (r.target or r.pick)) and cap or 0;
                q.head = (join and r.target and kind == 'mob' and cfg.th ~= false) and max(q.cap, tidy.cast_h(fs)) or q.cap;   -- (the cursor's, and the TH tag's)
                q.up_full, q.up_slim = q.up_full + q.head, q.up_slim + q.head;
                if (join and i == self_i and not r.plain) then q.head = tidy.cast_h(fs) + 4; end
                if (not join) then   -- (the game's name is in the way too)
                    if (dir > 0) then q.up_full, q.up_slim = letters * lk, letters * lk; else q.down = letters * lk; end
                end
                local half = r.plain and 0 or w / 2 + 2;
                if (join and not keep) then half = max(half, (pname.width(tidy.names(r), r.name, strength(r), r.marks, FS) or 0) * r.nm * (r.bold and tidy.LIT or 1) / 2 + 1); end
                if (not join) then
                    -- the game's name: about how wide it is written, where its letters end; a slim bar is no wider than its name
                    local nw = #r.name * letters * lk * 0.48;
                    w = floor(w + (max(theme.px(40), min(w, nw)) - w) * (r.slim or 0) + 0.5);
                    half = max(w / 2 + 2, nw / 2);
                    r.nw, r.nh = nw, letters * lk;
                    r.ny = (kind == 'pc') and (sy * fy + 0.22 * ppy * fy + letters * 0.45 * lk) or (sy * fy + 5.5 * sh / 1080 + letters * lk);
                end
                q.keep, q.i, q.r, q.w, q.k, q.x, q.y, q.half, q.iw, q.tw = keep, i, r, w, k, cx, y, half, 0, 0;
                q.nobar, q.notext, q.aside = false, false, false;
                q.reach = r.plain and theme.px(16) or nil;
                if (r.plain and join and not keep) then   -- (plain names may touch, as the game's do)
                    half = q.nw * 0.85; q.half = half;
                    q.up_full, q.up_slim = q.up_full * 0.75, q.up_slim * 0.75;
                end
                -- name and bar alone, slim; what the icons add over or under them
                q.core, q.row = sa, (r.n > 0 and not besides() and not r.target) and icon_px(r, k, fs, true) + 3 or 0;
                local room = beside_bar(r, w, k, fs, false);
                q.half1, q.iw1 = half, 0;   -- (full size, for whether it would touch another)
                if (r.n > 0 and besides()) then
                    local _, _, _, _, _, _, _, _, ww = wing(r, k, fs, false);
                    q.iw1 = ww + (r.tie and 7 or 4);
                    if (room > 0) then q.half1 = max(half, w / 2 + 6 + room); end   -- (between bar and icons)
                elseif (room > 0) then q.iw1 = max(0, w / 2 + 6 + room - half) + (r.target and 4 or 0); end
                if ((r.slim or 0) > 0.5 and i ~= self_i and (join or not r.target)) then
                    room = beside_bar(r, w, k, fs, true);
                    if (room > 0) then q.tw = room + 6; q.iw = q.tw; end
                    if (r.n > 0 and besides()) then
                        local _, _, _, _, _, _, _, _, ww = wing(r, k, fs, true);
                        q.iw = q.iw + ww + (r.tie and 7 or 4);
                    end
                else q.half, q.iw = q.half1, q.iw1; end
                q.own = i == self_i and not r.target;
                q.fix, q.spare = r.target, not r.target and i ~= self_i and not in_party[sid] and group_pet[i] ~= true;
                q.boxed = r.boxed or r.tie;
                q.thin = join and i ~= self_i;   -- (one look for all)
                q.act = tidy.acting(r, now) and not r.target and join and tidy.cast_h(fs) or 0;
                q.must = (r.lit ~= nil or r.sc ~= nil or q.act > 0 or tidy.acting(r, now)) and not q.own;
                q.tag = tidy.tag_room(r, fs);
                q.wide = nil;
                if (join and r.target and kind == 'mob' and cfg.chain ~= false) then   -- (the chain's place under your target's plate is always kept)
                    local w, h = tidy.strip_size(fs);
                    q.wide, q.down = w - max(q.w / 2, q.nw) - 5, q.down + h + ((cfg.act ~= false) and tidy.cast_h(fs) or 0);
                end
                q.chip = q.own and r.chip_w or 0;
                q.g = i ~= self_i and join and fold.pile(r, cx, y) or nil;
                r.dist2 = ent:GetDistance(i) or 0;
                if (q.fix) then q.cls, q.now, q.far = 0.1, true, 0; elseif (q.own) then q.cls, q.now, q.far = 0, true, 0; elseif (r.lit ~= nil) then q.cls, q.now, q.far = 0.2, true, 0;
                elseif (r.sc ~= nil) then q.cls, q.now, q.far = 3.9, true, 0;   -- (after your party, before the other enemies)
                else q.cls, q.now, q.far = fold.class(r, i, now); end
                r.foff = y - sy * fy;   -- (what a folded one is looked at with: how it was when it last showed)
                if (r.at_tick ~= tick - 1) then r.seen_crowd = nil; end   -- (new, or back: where it belongs at once)
                r.at_tick = tick;
            end
        end
    end
    tidy.size = one_size or tidy.size;   -- (for the next frame)
    slow.go('making room');
    if (cfg.apart ~= false) then
        if (join) then tidy.aside(ent, np, now, ring, fx, fy, sw, sh); end
        crowd.place(place, np, now, dt, theme.px, not join, fold.look, fold.m, sh); if (not join) then sides_for(np, fs, now); end
        if (join) then tidy.see_through(np, now, dt); end
        for o = 1, np do local q = place[o]; local r = q.r; if (join) then r.lw, r.lk = q.w, q.k; r.fw, r.fr, r.fup, r.fdown = q.hl - q.chip, q.hr, q.up, q.down; end end
        if (join) then tidy.icons_fit(np, now, fs); else tidy.fewer(np, now, fs); end
    else for o = 1, np do local q = place[o]; q.lift, q.dx, q.slim, q.r.slim, q.r.fold, q.r.veil, q.tw = 0, 0, 0, 0, nil, 0, 0; q.half, q.iw = q.half1, q.iw1; q.hl, q.hr = q.half, q.half + q.iw; end end

    slow.go('drawing');
    draw_all(ent, np, dir, join, now, ring, fy, sw, sh, dt, fx, base, picking and t1 or nil);
    slow.go('the game\'s names back');
end

-- a bad frame is skipped; three in a row and the caller's guard turns nameplates off and says so
function M.render(ring)
    if (not M.on()) then shown_n = 0; return; end
    if (tick == 1 and cfg.linkshell == true) then pcall(nicon.ready); end   -- (the game's pearl, read from its file now and not in the first fight)
    local t0, kb = clock.now(), collectgarbage('count');
    slow.step, slow.t, slow.long = 'the start', t0, 0;
    if (slow.rec.on) then slow.rec.step('the start'); end
    shown_n, mini.shown, tick = 0, 0, tick + 1;
    nicon.left = 1;
    hov.look(t0);
    turns.icons, turns.size, turns.new, turns.ink, turns.fresh = 0, 0, 0, 0, 0;
    tidy.fold.hits = 0;
    mobdebuff.follow = cfg.debuffs ~= false and (cfg.players ~= 'off' or cfg.pals ~= 'off' or cfg.party ~= 'off');
    ring.cursor_room(nil);
    local ok, err = pcall(frame, ring);
    font_end();
    if (ok) then tidy.fold.show(t0); if (hov.r ~= nil) then hov.show(); end end
    if (ok) then release(false); end   -- the game's own name again where there is no plate now
    slow.go(nil);
    local ms = (slow.t - t0) * 1000;
    if (tick > 120 and ms > slow.ms) then   -- (not the first two seconds, when all of it is new)
        slow.ms, slow.at = ms, t0;
        slow.worst = { ms = ms, part = slow.name, took = slow.long * 1000, shown = shown_n, small = mini.shown, letters = turns.ink, pics = turns.new, swept = collectgarbage('count') < kb };
    end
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
    return ('Nameplates: %d shown%s, %.2f ms a frame (longest %.2f in the last 2 seconds).'):format(shown_n, (mini.shown > 0) and (', %d as a small name'):format(mini.shown) or '', cost.avg, cost.top);
end

-- Is the pointer in use? It only looks: no window takes the mouse, so clicks and the camera work as ever. Not with a button held, over a
-- window, or left lying (a controller)
function hov.look(now)
    local x, y = ui.mouse_x or 0, ui.mouse_y or 0;
    if (x ~= hov.x or y ~= hov.y) then hov.x, hov.y, hov.moved = x, y, now; end
    hov.now, hov.near = now, x > 0 and now - hov.moved < 8;
    if (not hov.near or now - hov.seen > 0.3) then hov.r = nil; end   -- (plates move: it stays a moment after the icon has slipped away)
end
function hov.box(dl, x, y, w, h)   -- the look of the party list's hover box (hoverbox.lua)
    local okL, ML = pcall(require, 'modules/menulook');
    local round = min(((theme.panel_fx.cmd ~= false) and theme.panel_round or 4) * max(1, theme.ui_scale), h / 2);
    P1[1], P1[2], P2[1], P2[2] = x, y, x + w, y + h;
    local c = okL and ML.bg() or nil;
    if (type(c) ~= 'number') then c = theme.u32(14, 12, 6, 204); end
    DL.AddRectFilled(dl, P1, P2, c % 0x1000000 + 0xF8000000, round);   -- (solid: plates lie under it)
    if (theme.menu_border ~= nil) then
        local bw = theme.panel_border_w or 1;
        local e = (bw - 1) / 2;
        P1[1], P1[2], P2[1], P2[2] = x + e, y + e, x + w - e, y + h - e;
        DL.AddRect(dl, P1, P2, theme.menu_border, round, 0, bw);
    end
end
-- The pointer on a "+4": who is folded there, each as the small plate they would have, one on the other, beside the chip on the side its arrow
-- points to (the dev, 12-28: "doesnt really fit and covers bunch of shit", of a box over the plates). It never lies on you, your target or your
-- party (fold.safe); enemies' plates under it aren't drawn meanwhile (fold.under). It only looks, clicks go to the game; nothing of it is made
-- while nobody points
do
local fold = tidy.fold;
local rows, lines, MOST = {}, {}, 8;
local function calm(a, b)   -- (nobody changes lines while you look: your party in its order; the awake before the sleeping)
    if (a.lp ~= b.lp) then return a.lp < b.lp; end
    return a.i < b.i;
end
local function hits(x1, y1, x2, y2)   -- what it would lie on: that plate's left and right end; nil: nothing
    for k = 1, fold.np or 0 do
        local q = place[k];
        if (fold.safe(q) and q.tie and x1 < q.r3 + 2 and x2 > q.g1 - 2 and y1 < q.r4 + 1 and y2 > q.g2 - 1 - (q.head or 0)) then return q.g1, q.r3; end
    end
    return nil;
end
-- where a list of w x h goes for chip o: x, y of its top left, the side (1 right, -1 left)
local function spot(o, w, h, sw, sh)
    local first = o.turn and 1 or -1;
    for up = 1, 0, -1 do
        local y = (up == 1) and o.y2 - h or o.y1;
        if (y >= 2 and y + h <= sh - 2) then
            for t = 0, 1 do
                local side = (t == 0) and first or -first;
                local x = (side < 0) and o.x1 - 3 - w or o.past + 3;
                for _ = 1, 9 do
                    if (x < 2 or x + w > sw - 2 or math.abs(x - ((side < 0) and o.x1 - w or o.past)) > theme.px(420)) then break; end
                    local a, b = hits(x, y, x + w, y + h);
                    if (a == nil) then return x, y, side; end
                    x = (side < 0) and a - 3 - w or b + 3;
                end
            end
        end
    end
    return (first < 0) and max(2, o.x1 - 3 - w) or min(sw - w - 2, o.past + 3), max(2, o.y2 - h), first;
end
local function closed() fold.open, fold.lx1 = nil, nil; end
function fold.show(now)
    if (fold.hits == 0 or not hov.near or imgui.IsAnyMouseDown() or imgui.GetIO().WantCaptureMouse) then closed(); return; end
    local on, room = nil, theme.px(5);
    local lx1, lx2 = fold.lx1, fold.lx2;
    if (fold.open ~= nil and lx1 ~= nil and ((hov.x > lx1 - room and hov.x < lx2 + room and hov.y > fold.ly1 - room and hov.y < fold.ly2 + room)
        or (hov.x > min(lx1, fold.cx1) and hov.x < max(lx2, fold.cx2) and hov.y > fold.cy1 - room and hov.y < fold.cy2 + room))) then fold.seen = now;   -- (on the list, or on the way there from the chip)
    else
        for k = 1, fold.hits do
            local o = fold.hit[k];
            if (hov.x > o.x1 - 1 and hov.x < o.x2 + 1 and hov.y > o.y1 - 2 and hov.y < o.y2 + 2) then
                on = o;
                if (fold.open ~= o.g) then fold.a, fold.from, fold.lx1, fold.ox = 0, now, nil, nil; end
                fold.open, fold.seen = o.g, now;
                break;
            end
        end
    end
    if (on == nil) then
        if (fold.open == nil or now - fold.seen > 0.3 or now < fold.seen) then closed(); return; end
        for k = 1, fold.hits do local o = fold.hit[k]; if (o.g == fold.open) then on = o; end end
        if (on == nil) then closed(); return; end
    end
    local n = 0;
    for k = 1, fold.n do
        local r = fold.list[k];
        local at = in_party[r.sid];
        if (r.g == on.g and r.lw ~= nil and r.nm ~= nil) then
            n = n + 1; rows[n] = r;
            r.lp = at or (r.asleep and 9 or 8);
        end
    end
    if (n == 0) then closed(); return; end
    for k = #rows, n + 1, -1 do rows[k] = nil; end
    table.sort(rows, calm);
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local show, fs = (n > MOST) and MOST - 1 or n, FS;
    fold.a = min(1, max(0, (now - fold.from) / 0.12));
    -- each as its own plate would be, all as wide, so names, bars and numbers stand under each other
    local w, k0, nw, ww, tw = 0, rows[1].lk, 0, -7, 0;
    for k = 1, show do
        local r = rows[k];
        r.was_veil, r.was_fade, r.was_tie, r.was_nm, r.was_plain, r.was_dim = r.veil, r.fade, r.tie, r.nm, r.plain, r.dim;
        r.plain, r.dim, r.dcol = false, 0, nil;
        r.veil, r.fade, r.tie, r.quiet, r.dist = 1 - fold.a, 0, true, true, sqrt(max(0, r.dist2 or 0));
        if (in_party[r.sid] ~= nil) then r.nm = tidy.size or (r.was_plain and 0.84 or r.nm); end
        name_colour(ent, r.i, r);
        w, nw = max(w, r.lw), max(nw, (pname.width(cfg, r.name, 1, r.marks, FS) or 0) * r.nm / 2);
    end
    for k = 1, show do
        local r = rows[k];
        if (r.n > 0) then local _, _, _, _, _, _, _, _, iw = wing(r, k0, fs, true); ww = max(ww, iw); end
        local t = beside_bar(r, w, k0, fs, true);
        if (t > 0) then tw = max(tw, t + 6); end
    end
    local L, R, U, D, shops = 0, 0, 0, 0, false;
    for k = 1, show do
        local q = lines[k];
        if (q == nil) then q = {}; lines[k] = q; end
        local r = rows[k];
        q.r, q.i, q.w, q.k, q.nw, q.half, q.tw, q.iw, q.slim = r, r.i, w, k0, nw, max(w / 2 + 2, nw + 1), tw, tw + ww + 7, 1;
        q.cx, q.at, q.hl, q.hr, q.own, q.tie, q.nobar, q.notext, q.aside, q.head = 0, 0, q.half, q.half + q.iw, false, true, false, false, false, 0;
        local _, _, high = height(r, k0, w, fs, now, true);
        q.blkh = high;
        q.g1, q.g2, q.g3, q.g4 = tidy.block(q);
        L, R, U, D = max(L, -q.g1), max(R, q.g3), max(U, -q.g2), max(D, q.g4);
        if (r.kind == 'pc') then r.marks = pname.look(cfg, ent, r.i, r.sid); shops = shops or r.marks.shop; end
    end
    local tail = R;
    if (shops) then R = R + 4 + tidy.shop.size(); end   -- (the word at the end of the row)
    local pitch, many = U + D + 2, show + ((show < n) and 1 or 0);
    local lw, lh = L + R, pitch * many - 2;
    local ds = imgui.GetIO().DisplaySize;
    -- it keeps its place at the chip while that is free
    local x, y = nil, nil;
    if (fold.ox ~= nil and fold.lw == lw and fold.lh == lh) then
        x, y = floor(on.x1 + fold.ox + 0.5), floor(on.y2 + fold.oy + 0.5);
        if (x < 2 or y < 2 or x + lw > ds.x - 2 or y + lh > ds.y - 2 or hits(x, y, x + lw, y + lh) ~= nil) then x = nil; end
    end
    if (x == nil) then x, y, fold.side = spot(on, lw, lh, ds.x, ds.y); x, y = floor(x), floor(y); fold.ox, fold.oy, fold.lw, fold.lh = x - on.x1, y - on.y2, lw, lh; end
    fold.lx1, fold.ly1, fold.lx2, fold.ly2 = x, y, x + lw, y + lh;
    fold.cx1, fold.cy1, fold.cx2, fold.cy2 = on.x1, on.y1, on.x2, on.y2;
    local dl, slide = BDL, floor((1 - fold.a) * theme.px(8)) * -fold.side;
    for k = 1, show do
        local q = lines[k];
        q.cx, q.at = floor(x + L + slide), floor(y + U + (k - 1) * pitch);
        q.g1, q.g2, q.g3, q.g4 = q.cx - L, q.at - U, q.cx + R, q.at + D;
        tidy.ground(dl, q);
        draw_plate(dl, q, -1, q.r.name, now, 1);
        if (q.r.kind == 'pc' and q.r.marks.shop) then
            tidy.shop.size(); A = fold.a;
            words_at(dl, floor(q.cx + tail), floor(q.at - U + (U + D - cur) / 2), tidy.shop.COL, tidy.shop.WORD);
        end
    end
    if (show < n) then
        local r = rows[show + 1];
        local top = floor(y + show * pitch);
        A = fold.a;
        P1[1], P1[2], P2[1], P2[2] = x + slide, top, x + lw + slide, top + U + D;
        DL.AddRectFilled(dl, P1, P2, theme.scale_alpha((tidy.colour(r)), A), 5);
        font(rows[1].nm);
        local t = fold.PLUS[min(99, n - show)] .. ' more';
        words_at(dl, floor(x + slide + (lw - wide(t)) / 2), floor(top + (U + D - cur) / 2), WHITE, t);
    end
    for k = 1, show do local r = rows[k]; r.veil, r.fade, r.tie, r.nm, r.quiet, r.plain, r.dim = r.was_veil, r.was_fade, r.was_tie, r.was_nm, nil, r.was_plain, r.was_dim; end
    font_end();
end
end
function hov.show()
    local r, k = hov.r, hov.k;
    local id = r.id[k];
    if (id == nil or k > r.n or imgui.IsAnyMouseDown() or imgui.GetIO().WantCaptureMouse) then hov.r = nil; return; end
    local left, line = r.secs[k], nil;
    if (r.i ~= self_i and r.kind == 'pc') then   -- (known or learned from your group's own, as in the party list)
        local s, kind = require('modules/bufftimers').info(r.sid, id, 1, ashita.time.get_tick64() / 1000);
        if (kind == 'exact' or kind == 'same' or kind == 'learned') then left = s; end
        if (kind == 'same' or kind == 'learned') then line = 'about '; end
    end
    local text = 'time unknown';
    if (left and left >= 0) then
        left = floor(max(0, left));
        text = ((line or r.kind == 'mob') and '~' or '') .. ((left >= 3600) and ('%d:%02d:%02d'):format(left / 3600, left % 3600 / 60, left % 60) or ('%d:%02d'):format(left / 60, left % 60));
    elseif (left and r.asleep) then text = 'still asleep';
    elseif (r.i == self_i) then text = 'no timer'; end
    -- one line in the look of the party list's hover box (hoverbox.lua): its fill and border, the picture at its own 32 px, so it stays sharp
    local name = hov.names[id];
    if (name == nil) then
        name = AshitaCore:GetResourceManager():GetString('buffs.names', id) or ('Status ' .. id);
        name = name:gsub("(%a)([%w']*)", function (a, b) local w = (a .. b):upper(); return (w == 'HP' or w == 'MP' or w == 'TP') and w or (a:upper() .. b); end);
        hov.names[id] = name;
    end
    local dl, pad, pic = imgui.GetForegroundDrawList(), max(4, theme.px(4)), 32;
    local nw = wide(name);
    local w, h = pad * 7 + pic + nw + wide(text), pic + pad * 2;
    -- over the icon, never on it; it stays put while the plate only trembles
    if (hov.on ~= r or hov.kid ~= id or math.abs(hov.ix - hov.ax) > 8 or math.abs(hov.iy - hov.ay) > 8) then hov.on, hov.kid, hov.ax, hov.ay = r, id, hov.ix, hov.iy; end
    local ds = imgui.GetIO().DisplaySize;
    local x, y = max(2, min(floor(hov.ax - 2), ds.x - w - 2)), floor(hov.ay - h - 11);
    if (y < 2 or (r.i == self_i and hov.ay + hov.is + 26 + h < ds.y)) then y = floor(hov.ay + hov.is + 24); end   -- (yours: under it, over it are your party's names)
    hov.box(dl, x, y, w, h);
    local ic = sicon.get(id);
    P1[1], P1[2], P2[1], P2[2] = x + pad, y + pad, x + pad + pic, y + pad + pic;
    if (ic ~= nil) then DL.AddImage(dl, ic.ptr, P1, P2, UV0, UV1, 0xFFFFFFFF); end
    P1[1], P1[2], P2[1], P2[2] = x + pad - 1, y + pad - 1, x + pad + pic + 1, y + pad + pic + 1;
    DL.AddRect(dl, P1, P2, r.buff[k] and GOOD_C or BAD_C, 2, 0, 1);
    local ty = y + floor((h - cur) / 2);
    theme.text_outlined(dl, x + pad * 3 + pic, ty, WHITE, name);
    theme.text_outlined(dl, x + pad * 5 + pic + nw, ty, (left and left >= 0 and left <= 10) and UNSURE or GREY, text);
end

function M.counts() return shown_n, mini.shown, tidy.fold.m or 0; end   -- (for the recorder)
function M.slow_line()
    local w = slow.worst;
    if (w == nil) then return nil; end
    return ('Slowest since loading: %.2f ms, %.2f of it %s%s (%d plates, %d small names, %d new letters, %d new pictures).'):format(w.ms, w.took, w.part,
        w.swept and ', memory being freed' or '', w.shown, w.small, w.letters, w.pics);
end

-- what was read for the target, to send when a plate sits wrong
function M.probe()
    local tg = AshitaCore:GetMemoryManager():GetTarget();
    local i = tg:GetTargetIndex(tg:GetIsSubTargetActive() == 1 and 1 or 0) or 0;
    local ent, ring = AshitaCore:GetMemoryManager():GetEntity(), require('modules/ring');
    if (i == 0 or kind_of(ent, i) == nil or ring.head_begin() == nil) then return 'Nameplates: target something first, not yourself.'; end
    local r = rec[i] or {};
    local h, w, idle, fight = ring.size_of(ent, i);
    local sx, sy, depth, ppy = ring.head_at(ent, i, r.grown, r.seat);
    local _, cy = ring.head_at(ent, i, 1);
    local function n(v) return (v ~= nil) and ('%.2f'):format(v) or '?'; end
    return ('Nameplates probe: %s box %s x %s, model %s / %s, size %s, depth %s, px a yalm %s, point %s (%s), bar %s, name flags %X%s.'):format(
        (ent:GetName(i) or '?') .. ' (' .. kind_of(ent, i) .. ')', n(h), n(w), n(idle), n(fight), n(r.grown), n(depth), n(ppy), n(sy), n(cy), n(r.w),
        ent:GetRenderFlags2(i) or 0, (owned[i] ~= nil) and ' (hidden by MeebUI)' or '');
end

local SHOW = { target = 'your target only', engaged = 'your target and enemies fighting your group', all = 'every enemy in range' };
local KINDS = { players = { 'players', 'Other players' }, trusts = { 'pals', 'Other players\' trusts and pets' }, pets = { 'pals', 'Other players\' trusts and pets' }, npcs = { 'npcs', 'NPCs' } };
local KIND_SHOW = { off = 'no plates', target = 'only your target', all = 'all in range' };
M.PARTY_SAY = { always = 'always', hurt = 'when hurt or targeted', target = 'only your target', off = 'off' };
local BARS = { hp = { 'mob_bar', 'enemies' }, partyhp = { 'pc_bar', 'you, party and trusts' }, pethp = { 'pet_bar', 'pets' } };
local BAR_SAY = { target = 'only your target', engaged = 'your target and those fighting your group', all = 'all with a plate', always = 'always', hurt = 'when hurt', off = 'off' };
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
    times = { 'times', 'Time left' }, action = { 'act', 'Action bar' }, th = { 'th', 'Treasure Hunter on your target' }, chain = { 'chain', 'Skillchain and burst window' }, distance = { 'dist', 'Distance' }, border = { 'edge', 'Border round your target\'s bar' }, name = { 'name', 'meeb draws the name' },
    bysize = { 'by_size', 'Size by enemy' },
    apart = { 'apart', 'Tidy crowds' }, fade = { 'fade', 'Other enemies faded' }, crowds = { 'apart', 'Tidy crowds' }, luopans = { 'luopans', 'Other players\' luopans' }, partyaction = { 'pc_act', 'What your party casts or uses' }, me = { 'you', 'Over your own name' }, othershp = { 'bar_all', 'HP bar on everyone else with a plate' }, bazaar = { 'bazaar', 'The word Bazaar at players who have one' }, linkshell = { 'linkshell', 'Linkshell pearl' }, stars = { 'stars', 'Stars of a mastered job' } };

-- /mui plates [on|off | target|engaged|all | up|down [px] | beside|above|under | name|bysize|percent|debuffs|buffs|times|action|chain|th|distance|border|fade|crowds|partyaction|luopans|me|bazaar|linkshell|stars|othershp|names [...] |
--   party always|hurt|target|off | players|trusts|npcs off|target|all | hp target|engaged|all|off | partyhp|pethp always|hurt|target|off | cost | probe | demo]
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
    elseif (a == 'under' or a == 'above' or a == 'beside') then
        cfg[(cfg.name ~= false or a == 'beside') and 'icons' or 'side'] = a; save();
        return ((cfg.name ~= false) and 'Icons and actions ' or 'Nameplates ') .. a .. ' the name.';
    elseif (BARS[a] ~= nil) then
        local p, v = BARS[a], b and tostring(b):lower() or nil;
        if (v == nil) then v = (cfg[p[1]] ~= 'off') and 'off' or M.defaults[p[1]]; end
        local say = BAR_SAY[v];
        if (say == nil or ((a == 'hp') and (v == 'always' or v == 'hurt')) or (a ~= 'hp' and (v == 'all' or v == 'engaged'))) then
            return '/mui plates ' .. a .. ((a == 'hp') and ' target | engaged | all | off' or ' always | hurt | target | off');
        end
        cfg[p[1]] = v; save();
        return ('Nameplates: HP bar on %s, %s.'):format(p[2], say);
    elseif (a == 'party') then
        local v = b and tostring(b):lower() or '';
        if (M.PARTY_SAY[v] == nil) then return ('/mui plates party always | hurt | target | off (now: %s)'):format(M.PARTY_SAY[cfg.party] or cfg.party); end
        cfg.party = v; save();
        return ('Nameplates: party plates %s.'):format(M.PARTY_SAY[v]);
    elseif (KINDS[a] ~= nil) then
        local p, v = KINDS[a], b and tostring(b):lower() or nil;
        if (v == nil or v == 'on') then v = (v == nil and cfg[p[1]] ~= 'off') and 'off' or M.defaults[p[1]]; end
        if (KIND_SHOW[v] == nil) then return '/mui plates ' .. a .. ' off | target | all'; end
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
        local was = M.slow_line();
        slow.ms, slow.worst = 0, nil;   -- (the next one starts from here)
        return M.cost_line() .. (was and (' ' .. was) or '') .. ((plugin.font ~= nil) and (' Nameplate plugin: letters %d px.'):format(plugin.font) or ' Nameplate plugin: not loaded.') .. ' Name icons: ' .. nicon.info() .. '.';
    elseif (a == 'probe') then
        return M.probe();
    elseif (a == 'demo') then
        demo = not demo;
        return 'Nameplates: sample icons and action ' .. (demo and 'on every plate shown. Again to stop.' or 'off.');
    end
    return '/mui plates: on | off | target | engaged | all | up 5 | down 5 | beside | above | under | name | bysize | percent | debuffs | buffs | times | action | chain | th | distance | border | fade | crowds | partyaction | luopans | party always/hurt/target/off | players off/target/all | trusts (the same) | npcs off/target/all | hp target/engaged/all/off | partyhp, pethp always/hurt/target/off | othershp | me | bazaar | linkshell | stars | names 100/wide/close/big/small/thin/thick/game/meeb | cost | probe | demo';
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
local WHOSE_ITEMS = { { 'meeb', 'meeb\'s' }, { 'game', 'The game\'s' } };
local SHOW_ITEMS = { { 'target', 'Target' }, { 'engaged', 'Fighting you' }, { 'all', 'All nearby' } };
local KIND_ITEMS = { { 'off', 'Off' }, { 'target', 'Target' }, { 'all', 'All nearby' } };
M.PARTY_ITEMS = { { 'always', 'Always' }, { 'hurt', 'Hurt or targeted' }, { 'target', 'Only your target' }, { 'off', 'Off' } };
local ICON_ITEMS = { { 'beside', 'Beside it' }, { 'above', 'Above the name' }, { 'under', 'Under the bar' } };
local SIDE_ITEMS = { { 'under', 'Under the name' }, { 'above', 'Above the name' } };

local LOOK_ITEMS = { { 'game', 'Like the game\'s' }, { 'small', 'Small, plain' } };
local WIDE_ITEMS = { { 'wide', 'Wide' }, { 'close', 'Close' } };
local LINE_ITEMS = { { 'thin', 'Thin' }, { 'thick', 'Thick' } };
local COL_ITEMS = { { 'game', 'The game\'s' }, { 'meeb', 'meeb\'s' } };
local BAR_ITEMS = { { 'always', 'Always' }, { 'hurt', 'When hurt' }, { 'target', 'Target' }, { 'off', 'Off' } };
local MOB_BAR_ITEMS = { { 'target', 'Target' }, { 'engaged', 'Fighting you' }, { 'all', 'Every plate' }, { 'off', 'Off' } };
local function pick(label, items, key, id, tip)
    local p = W.choice_row(label, items, cfg[key], id, W.col());
    if (tip ~= nil) then W.hover(tip); end
    if (p ~= nil) then cfg[key] = p; save(); end
end
-- the page's rarely changed options, under More
local function page_more(names)
    W.section('Enemies');
    pick('Show on', SHOW_ITEMS, 'show', 'plates_show', 'Fighting you: your target, enemies your party or alliance claimed, and any that hit one of you or were hit in the last 20 seconds.');
    check('Fade the others##plates_fade', 'fade');
    W.hover('With an enemy targeted, the other enemies\' plates are smaller and half as bright, but for one that is casting.');
    check('Buffs##plates_buffs', 'buffs');
    check('Border on your target##plates_edge', 'edge');
    check('Action bar while it casts or readies a skill##plates_act', 'act');
    check('Treasure Hunter on your target##plates_th', 'th');
    W.hover('The level once a proc has shown it. Just TH: tagged by you, on THF or with MeebSwap\'s /th on. The same as on the target bar.');
    check('Skillchain and burst window##plates_chain', 'chain');
    W.hover('Under your target\'s plate: the skillchain, the elements to burst and the time left. At other enemies: elements and time. The target bar\'s own window stays as set there.');
    require('modules/gui').SH.offplate('np');

    W.section('Party and players');
    pick('Party HP bar', BAR_ITEMS, 'pc_bar', 'plates_pcbar', 'On the plates of your party and its trusts, and your own. Always: at 100 % too.');
    pick('Other players', KIND_ITEMS, 'players', 'plates_pc', 'Not in your party or alliance.');
    check('HP bar on everyone else too##plates_barall', 'bar_all');
    W.hover('Alliance, other players and their trusts. Off: only on your target.');
    check('On yourself too##plates_me', 'you');
    check('What your party casts or uses##plates_pcact', 'pc_act');
    W.hover('Spells with a bar, a short flash for abilities and weapon skills. In the plate\'s box, under the HP bar. Alliance too, not on yourself.');

    W.section('Trusts, pets and NPCs');
    pick('Trusts, pets', KIND_ITEMS, 'pals', 'plates_pal', 'Other players\'. Your group\'s go with Party plates; Off: none of them has one either.');
    pick('Pet HP bar', BAR_ITEMS, 'pet_bar', 'plates_petbar', 'Your group\'s pets. A luopan\'s always shows, unless this is Off.');
    pick('NPCs', KIND_ITEMS, 'npcs', 'plates_npc', 'Name and debuffs, no HP bar.');
    check('Other players\' luopans too##plates_luopans', 'luopans');
    W.hover('Your own has a plate on GEO, with its HP.');

    W.section('On every plate');
    check('HP %##plates_pct', 'pct');
    W.hover('On the bar, or beside it where the bar is thin or small.');
    check('Distance##plates_dist', 'dist');
    check('Debuffs##plates_debuffs', 'debuffs');
    W.hover('Your party\'s come from the game. On everyone else, only those seen to land near you.');
    check('Time left##plates_times', 'times');
    W.hover('Estimates. Yellow: it may have been resisted. The game gives no times for your party\'s.');
    num('Icons in a row##plates_row', 'per_row', 1, 8);
    num('Rows##plates_rows', 'rows', 1, 6);
    W.hover('What doesn\'t fit is counted, like +3.');

    W.section('Names');
    local whose = W.choice_row('Whose names', WHOSE_ITEMS, names and 'meeb' or 'game', 'plates_whose', W.col());
    W.hover('meeb\'s: drawn with the plate, the game\'s hidden for those that have one. The game\'s: its own names, or the Nameplate plugin\'s, with meeb\'s bar, icons and casts at them. '
        .. 'In a crowd only meeb\'s names can make room.');
    if (whose ~= nil) then cfg.name = whose == 'meeb'; if (not cfg.name) then M.restore(); end save(); end
    if (names) then
        num('Name size %##plates_nsize', 'name_size', 50, 200, { step = 5 });
        pick('Letters', WIDE_ITEMS, 'letters', 'plates_letters');
        pick('Outline', LINE_ITEMS, 'outline', 'plates_outline');
        pick('Name colours', COL_ITEMS, 'name_col', 'plates_ncol');
    end
    require('modules/fontpick').setting('Font', 'plates', theme.px(13), 'The nameplates\' text. No pick: the target bar\'s font.');
    if (names) then
        check('Linkshell##plates_shell', 'linkshell');
        W.hover('The game\'s pearl in the linkshell\'s colour.');
    end
    check('Stars of a mastered job##plates_stars', 'stars');
    W.hover('The three stars over a player whose job is mastered. Off: the game\'s names lose them too, each with that player\'s next update.');

    W.section('Place and size');
    num('Move up or down##plates_lift', names and 'up' or 'lift', -200, 200);
    W.hover('Pixels. More: higher.');
    num('Bar width##plates_width', 'width', 50, 240, { step = 2 });
    num('At most##plates_max', 'max', 1, 30);
    W.hover('Your target and your party always have one and your party doesn\'t count. Then enemies fighting you, your alliance, other enemies and the rest, nearest first.');
    num('Range##plates_range', 'range', 5, 50);
    W.hover('Yalms.');
    check('Tidy up crowds##plates_apart', 'apart');
    W.hover('Who doesn\'t fit folds into a +4 beside your plate, or at the pile for enemies. Point at it for the list. You and your target always show.');
    check('Size by how big they look##plates_bysize', 'by_size');
    W.hover('Small ones far away get a small plate, big ones a wider one. Off: all the same.');
    if (cfg.on) then
        imgui.TextDisabled(M.cost_line());
        local was = M.slow_line();
        if (was ~= nil) then W.warn(was, true); end
    end
end
local function page()
    if (cfg == nil) then return; end
    local names = cfg.name ~= false;
    W.section('Nameplates', 'Name, HP and debuffs over enemies, players, trusts and NPCs, beside the target bar.');
    local v = { cfg.on == true };
    if (imgui.Checkbox('Use nameplates##plates_on', v)) then cfg.on = v[1]; if (not cfg.on) then M.restore(); end read_plugin(os.clock(), true); save(); end
    W.hover('Off by default. /mui plates');
    if (names) then
        local lk = W.choice_row('Look', LOOK_ITEMS, cfg.look, 'plates_look', W.col());
        W.hover('Sets the size, letters, outline and colours of the names (More > Names) in one go.');
        if (lk ~= nil) then set_look(lk); end
    end
    num('Size %##plates_size', 'size', 50, 200, { step = 5 });
    if (names) then pick('Icons go', ICON_ITEMS, 'icons', 'plates_side'); else pick('Bar goes', SIDE_ITEMS, 'side', 'plates_side'); end
    pick('Party plates', M.PARTY_ITEMS, 'party', 'plates_party', 'Your party and alliance, with trusts and pets. Everyone without a plate keeps the game\'s own name.\n'
        .. 'Hurt or targeted: under 75 % HP, until it is back over 85 %, and the one you target.\nYour own plate has its own switch: More > On yourself too.');
    pick('Enemy HP bar', MOB_BAR_ITEMS, 'mob_bar', 'plates_mobbar', 'Your target always has one, unless this is Off.');
    check('Bazaar##plates_bazaar', 'bazaar');
    W.hover('The word at every player who has a bazaar, as soon as you see them. No need to check them first.');
    if (W.more('plates')) then page_more(names); end

    W.section('Reset');
    if (W.confirm('Reset nameplates', 'plates_reset')) then
        for k, d in pairs(M.defaults) do if (k ~= 'on' and k ~= 'rev') then cfg[k] = d; end end
        save();
    end
end
M.page = page;

return M;
