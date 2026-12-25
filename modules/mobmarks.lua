--[[
* MeebUI: per-mob marks for the target panel, read from 0x028 (modules/action.lua) alone, so they work the same with or
* without MeebSwap.
*
* Treasure Hunter
*   tag ...... your melee, ranged, weapon skill or ability on the mob (cmd_no 1 2 3 6), or your spell, step or Effusion
*              that landed on it (4 14 15: first result not missed, its message not a resist / no effect / miss / out
*              of range one). MeebSwap's TH tag rule (gcruntime.lua TAGCAT / NOLAND).
*   level .... the value of a TH proc, anyone's (proc message 603, 'Treasure Hunter effectiveness against <mob>
*              increases to <n>'; AAEV reads it the same way). BG-Wiki: a mob's starting TH caps at 8; procs raise it
*              to 12, 14 with THF job point gifts.
* Skillchain
*   a result whose proc message is a skillchain (modules/aaev_data.lua: 288-301, 385-398, 767-770) opens a 10 s burst
*   window on that mob; another weapon skill with a skillchain property on it ends it (BG-Wiki Magic Burst). Ones with
*   none (Sanguine Blade, Spirits Within...) don't, nor do jumps, bashes and Steal, which share category 3.
*   A chain inside an open window counts as the next step (2, 3, ...). Burst elements: MeebSwap's MBELEM.
* Resonance (hotbar skillchain hints): the properties a mob is open to and its chain window, as tHotBar
*   state/skillchain.lua: a weapon skill that lands (messages 103 185 187 238) opens its own properties (depth 0), a
*   spell under Immanence / Chain Affinity / Azure Lore its own (depth 1);
*   a skillchain inside the window (open s 1 early - close s 1 late) goes one deeper, Light on Light = Light2,
*   else a fresh chain at depth 1. Window: opens 3.5 s after, closes 9.8 - depth s after. Kept for every mob.
* All clear on zone (0x00A) and when the mob dies or despawns (0x00E, as ring.lua reads it).
--]]

local parse_action = require('modules/action');
local dupes = require('modules/dupes');
local SC_MSG = require('modules/aaev_data').skillchain_messages;
local SCD = require('modules/scdata');   -- WS properties + skillchain table (tHotBar, MIT)

local M = {};

local TH_PROC, MB_WINDOW = 603, 10;
M.WINDOW = MB_WINDOW;
local TAGCAT = { [1] = 'any', [2] = 'any', [3] = 'any', [6] = 'any', [4] = 'landed', [14] = 'landed', [15] = 'landed' };
local NOLAND = {};
for _, m in ipairs({ 4, 75, 78, 85, 114, 154, 156, 158, 198, 217, 219, 283, 284, 313, 323, 324, 328, 423, 653, 654,
                     655, 656, 658, 659 }) do NOLAND[m] = true; end

-- 'uses <weapon skill>' (Windower Resources action_messages): hits, misses, resists. Job abilities in category 3 have others.
local WS_MSG = {};
for _, m in ipairs({ 101, 103, 135, 142, 159, 185, 186, 187, 188, 189, 194, 197, 224, 225, 226, 231, 238, 242, 243, 362,
                     369, 370, 405, 406 }) do WS_MSG[m] = true; end

M.ELEMENTS = {
    Liquefaction = { 'Fire' }, Induration = { 'Ice' }, Detonation = { 'Wind' }, Scission = { 'Earth' },
    Impaction = { 'Thunder' }, Reverberation = { 'Water' }, Transfixion = { 'Light' }, Compression = { 'Dark' },
    Fusion = { 'Fire', 'Light' }, Fragmentation = { 'Wind', 'Thunder' }, Distortion = { 'Ice', 'Water' },
    Gravitation = { 'Earth', 'Dark' },
    Light = { 'Fire', 'Wind', 'Thunder', 'Light' }, Darkness = { 'Ice', 'Earth', 'Water', 'Dark' },
    Radiance = { 'Fire', 'Wind', 'Thunder', 'Light' }, Umbra = { 'Ice', 'Earth', 'Water', 'Dark' },
};

local tag, lvl, procAt = {}, {}, {}; -- server id -> true / TH level / os.clock() of that proc
local win = {};                      -- server id -> { prop, step, t (os.clock() it opened) }
local reso = {};                     -- server id -> { props = { name, ... }, depth, open, close } (os.clock())
local WS_HIT = { [103] = true, [185] = true, [187] = true, [238] = true };
-- Spell chains (tHotBar state/skillchain.lua): a caster's Immanence (ability 317, 60 s), Chain Affinity (94, 30 s) or
-- Azure Lore (93, 30 s), seen in their 0x028; the spell they boost opens a chain (depth 1) and uses up Immanence /
-- Chain Affinity (kept 1 s more, as tHotBar). actor server id -> { imm, aff, lore } (os.clock() each runs out)
local boost = {};
local BOOST_JA = { [317] = { 'imm', 60 }, [94] = { 'aff', 30 }, [93] = { 'lore', 30 } };
-- Chainbound: Wild Flourish (ability 209, 10 s) and Konzen-ittai (320, 60 s: Windower job_abilities) ready a mob for a
-- skillchain. LandSandBoat battleutils.cpp GetSkillChainEffect: a weapon skill from 2 s on chains against
-- Liquefaction, Induration, Reverberation, Impaction, Compression; Konzen-ittai (power 2) adds Light, Darkness,
-- Gravitation, Fragmentation, Distortion, Fusion. Only on a mob with neither (job_utils dancer.lua / samurai.lua).
local CB1 = { 'Liquefaction', 'Induration', 'Reverberation', 'Impaction', 'Compression' };
local CB2 = { 'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion',
    'Liquefaction', 'Induration', 'Reverberation', 'Impaction', 'Compression' };
local BIND_JA = { [209] = { CB1, 10 }, [320] = { CB2, 60 } };
-- Weapon Bash (77) with DRK's Ignominy Gauntlets +2 / +3 / Ignominy Finger Gauntlets +4 (Windower item descriptions:
-- 'Augments "Weapon Bash"' / '"Weapon Bash": "Chain Bind"'): Chainbound too. Only yours (others' gear is not known);
-- the hands read as the result comes in (before the swap back lands). Its properties and time: taken as Wild
-- Flourish's (not found written anywhere).
local WBASH, BASH_HANDS = 77, { [23181] = true, [23516] = true, [23992] = true };
local function bash_hands()
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local eq = inv and inv:GetEquippedItem(6);   -- 6: hands
    if (eq == nil or (eq.Index or 0) == 0) then return false; end
    local it = inv:GetContainerItem(bit.rshift(bit.band(eq.Index, 0xFF00), 8), bit.band(eq.Index, 0xFF));
    return it ~= nil and BASH_HANDS[it.Id] == true;
end

function M.clear()
    tag, lvl, procAt, win, reso, boost = {}, {}, {}, {}, {}, {};
end

local function forget(id)
    tag[id], lvl[id], procAt[id], win[id], reso[id] = nil, nil, nil, nil, nil;
end

local function has(t, v) for _, x in ipairs(t) do if (x == v) then return true; end end return false; end

local function resonate(a, tg, r1, now)
    local sc = (r1 ~= nil and r1.proc ~= nil) and SC_MSG[r1.proc.message] or nil;
    if (sc ~= nil) then
        local r = reso[tg.id];
        local name = sc.name;
        if (r ~= nil and now + 1 > r.open and now - 1 < r.close) then
            local depth = r.depth + 1;
            local props = { name };
            if (not r.bound and name == 'Light' and has(r.props, 'Light')) then props = { 'Light2' };
            elseif (not r.bound and name == 'Darkness' and has(r.props, 'Darkness')) then props = { 'Darkness2' }; end
            reso[tg.id] = { props = props, depth = depth, open = now + 3.5, close = now + 9.8 - depth };
        else
            reso[tg.id] = { props = { name }, depth = 1, open = now + 3.5, close = now + 8.8 };
        end
    elseif (a.category == 3 and r1 ~= nil and WS_HIT[r1.message]) then
        local props = SCD.ws[a.param];
        if (props ~= nil) then reso[tg.id] = { props = props, depth = 0, open = now + 3.5, close = now + 9.8 }; end
    elseif (a.category == 4) then
        local b = boost[a.actor];
        if (b == nil) then return; end
        local props, use = SCD.immanence[a.param], 'imm';
        if (props == nil or (b.imm or 0) < now) then
            props, use = SCD.affinity[a.param], 'aff';
            if (props ~= nil and (b.aff or 0) < now) then use = ((b.lore or 0) >= now) and 'lore' or nil; end
        end
        if (props == nil or use == nil) then return; end
        reso[tg.id] = { props = props, depth = 1, open = now + 3.5, close = now + 8.8 };
        if (use ~= 'lore') then b[use] = math.min(b[use], now + 1); end
    end
end

-- An action with properties wp (a weapon skill's SCD.ws, a boosted spell's SCD.immanence / affinity) on mob sid: the
-- skillchain it would make, its level, s until the window opens (0: open), s until it closes. nil when none.
function M.chain_props(sid, wp)
    local r = reso[sid];
    if (r == nil or wp == nil) then return nil; end
    local now = os.clock();
    if (now > r.close) then reso[sid] = nil; return nil; end
    for _, c in ipairs(SCD.chains) do
        if (has(r.props, c[2]) and has(wp, c[3])) then
            local lv = SCD.level[c[1]] or 1;
            if (not r.bound and (c[2] == 'Light' or c[2] == 'Darkness')) then lv = 4; end   -- Light on Light / Darkness on Darkness
            return c[1], lv, math.max(0, r.open - now), r.close - now;
        end
    end
    return nil;
end

-- want_th / want_sc: the Target bar page's switches; off = nothing kept for it.
function M.packet_in(e, want_th, want_sc)
    local id = e.id;
    if (id == 0x00A) then M.clear(); return; end
    if (id == 0x00E) then -- HP / status only when the update mask has 0x04
        local d = e.data;
        if (bit.band(d:byte(11) or 0, 0x04) ~= 0) then
            local hpp, st = d:byte(31) or 0, d:byte(32) or 0;
            if (hpp == 0 or st == 2 or st == 3) then forget(struct.unpack('I4', d, 0x04 + 1)); end
        end
        return;
    end
    if (id ~= 0x028 or dupes.repeated(e)) then return; end
    local ok, a = pcall(parse_action, e);
    if (not ok or a == nil) then return; end
    local now = os.clock();
    local tagcat = want_th and TAGCAT[a.category] or nil;
    if (tagcat ~= nil and a.actor ~= AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0)) then tagcat = nil; end
    if (a.category == 6) then
        local j = BOOST_JA[a.param];
        if (j ~= nil) then
            local b = boost[a.actor];
            if (b == nil) then b = {}; boost[a.actor] = b; end
            b[j[1]] = now + j[2];
        end
        local cb = BIND_JA[a.param];
        if (cb == nil and a.param == WBASH and a.actor == AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0)
            and bash_hands()) then cb = BIND_JA[209]; end
        if (cb ~= nil) then
            for t = 1, #a.targets do
                local tg = a.targets[t];
                local r1, r = tg.results[1], reso[tg.id];
                if (r1 ~= nil and r1.miss == 0 and not NOLAND[r1.message] and (r == nil or now > r.close)) then
                    reso[tg.id] = { props = cb[1], depth = 0, open = now + 2, close = now + cb[2], bound = true };
                end
            end
        end
    end
    for t = 1, #a.targets do
        local tg = a.targets[t];
        local r1 = tg.results[1];
        if (a.category == 3 or a.category == 4) then resonate(a, tg, r1, now); end
        if (tagcat ~= nil and (tagcat == 'any' or (r1 ~= nil and r1.miss == 0 and not NOLAND[r1.message]))) then
            tag[tg.id] = true;
        end
        if (want_th) then
            for r = 1, #tg.results do
                local p = tg.results[r].proc;
                if (p ~= nil and p.message == TH_PROC) then lvl[tg.id], procAt[tg.id] = p.value, now; end
            end
        end
        if (want_sc) then
            local sc = (r1 ~= nil and r1.proc ~= nil) and SC_MSG[r1.proc.message] or nil;
            if (sc ~= nil) then
                local old = win[tg.id];
                local step = (old ~= nil and now - old.t <= MB_WINDOW) and (old.step + 1) or 2;
                win[tg.id] = { prop = sc.name, step = step, t = now };
            elseif (a.category == 3 and r1 ~= nil and WS_MSG[r1.message] and SCD.ws[a.param] ~= nil) then
                win[tg.id] = nil;
            end
        end
    end
end

-- Treasure Hunter on sid: tagged by you (bool), level from the last proc (nil: none seen), s since that proc.
function M.th(sid)
    local at = procAt[sid];
    return tag[sid] == true, lvl[sid], at and (os.clock() - at) or nil;
end

-- Open burst window on sid: property, step, s left; nil when none.
function M.sc(sid)
    local w = win[sid];
    if (w == nil) then return nil; end
    local left = MB_WINDOW - (os.clock() - w.t);
    if (left <= 0) then win[sid] = nil; return nil; end
    return w.prop, w.step, left;
end

return M;
