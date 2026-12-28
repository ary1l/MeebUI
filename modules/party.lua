--[[
    MeebUI: party + alliance list (formerly the meebUI addon). Bars use theme.lua.
    Based on XivParty (MIT): Tylas (Windower original), Tirem (Ashita port).
    Debuff ids: debuffs.lua (from XIUI bufftable.lua + 5 corrections). Buffs shown in game order.

    Render: one ID3DXSprite pass: bars, icons, borders, then text = Thorny's gdifonts objects (manual, not
    auto-rendered; Ashita font objects stalled frames on each creation batch). Text textures are built white and
    tinted by the sprite Draw colour, so colour/fade changes never rebuild them.

    Sources:
      0x0076 layout ................... atom0s XiPackets world/server/0x0076
      0x00DD GP_GROUP_ATTR bits ....... atom0s XiPackets (leader 0x04, a.leader 0x08, QM 0x10, a.QM 0x20, sync 0x100)
      0x000A / 0x000B ................. atom0s XiPackets (0x000B LogoutState 4 = cancelled, stays in zone)
      IParty / statusiconsentry_t ..... Ashita v4 SDK ffxi/party.h
      recast loop / names ............. Ashita 'recast' addon (atom0s)
      hide-UI sigs, mouse position .... modules/ui.lua (Tirem statushelpers / Velyn; atom0s crosshair)
      ManualRender + get_text_size .... Ashita 'equipmon' addon (atom0s)
      sprite Draw colour .............. alpha scaling as Ashita 'equipmon' (atom0s); RGB tint as this addon's bar fills
      gdifonts destroy_interface ...... libs/gdifonts/readme.md (Thorny): required on unload
      Distance squared ................ Ashita 'distance' addon; XIUI partylist
      <stpt> cursor / t / st .......... XIUI libs/target.lua; Ashita libs/ffxi/targets.lua
      icon override 623 -> 62 ......... XIUI libs/texturemanager.lua
      hover boxes ..................... modules/hoverbox.lua (drawing and place), drawCrewTip / drawBuffTip here (what they say)
      buff timers (hover) ............. modules/bufftimers.lua (statustimers, XiPackets 0x0063 / 0x0076 / 0x0028)
      20.8' Cure range, 50' target .... FFXIclopedia "Distance"
]]--

-- LuaJIT allows 200 active locals per function, this main chunk included: group new state into tables.
require('common');
local chat     = require('chat');
local ffi      = require('ffi');
local d3d      = require('d3d8');
local imgui    = require('imgui');
local settings = require('settings');
local scaling  = require('scaling');
local socket   = require('socket');
local theme    = require('modules/theme');
local W        = require('modules/widgets'); -- settings window helpers (sections, tips)
local hilite   = require('modules/hilite'); -- settings hover preview
local ui       = require('modules/ui');
local crumb    = require('modules/crumb'); -- crash marker steps (modules/crumb.lua)
local BT       = require('modules/bufftimers'); -- buff time left for the icon hover tips
local goomswap = require('modules/goomswap'); -- a crew box's MeebSwap modes (optional)

local M = { };

-------------------------------------------------------------------------------
-- settings (per character: config/addons/meebui/<Name_Id>/settings.lua)
-------------------------------------------------------------------------------
local defaults = T{
    lowfi        = false, -- alt profile: 250 ms poll, no distance, no hover/receive (still sends crew data)
    updateMs     = 50,
    lofiMs       = 250,
    hideSolo     = false,
    hideAlliance = false,
    hideCutscene = true,
    group        = true,  -- dragging one list moves all three
    font         = 'Arial',
    textScale    = 1.0,   -- text size multiplier
    barW         = 200,
    layoutVer    = 1,     -- one-time migrations of saved layout values (missing key -> 1)
    castRange    = 21.8,  -- FFXIclopedia: most spells 21.8' (varies w/ target size); Cure ~20.8'
    targetRange  = 50,    -- FFXIclopedia: max draw/target 50'
    showDist     = true,
    showBuffs    = true,
    hideSelf     = false, -- your own row left out of the party list (the target bar's Self box shows your timers)
    ownBuffs     = true,  -- buffs on your own row (false: only its debuffs; meebTimers shows your buffs)
    debuffLine   = true,  -- debuffs on their own icon line (closest to the list), XIUI-style
    buffRight    = false,
    buffSize     = 16,
    buffsPerRow  = 12,
    buffGap      = 6,     -- px between the list edge and the buff icons (raise if big text overlaps)
    buffUnder    = false, -- icons under each member's row instead of beside the list (rows taller; dev 12-19)
    buffUnderLines = 1,   -- icon lines under each row (1-2)
    rowFrames    = false, -- a faint plate and edge round each member, a small gap between (dev 12-20: rows ran together)
    whitelist    = false,
    filters      = T{ },  -- [buffId] = true
    priority     = T{ },  -- buff ids shown first, in this order (then the rest in game order)
    clickTarget  = true,  -- left-click a member's row (in zone) to target them
    tpFlash      = true,  -- TP bar flashes once as TP reaches 1000 / 2000 / 3000 (bigger each step)
    tpSpentFlash = true,  -- TP bar flashes red for 2 s as TP drops from 1000+ to a lower 1000 (a weapon skill used)
    titles       = false, -- Party A / B / C label above each list
    fixedRows    = false, -- a list's panel is always 6 rows tall (Look page panel colour / border)
    jobColors    = true,  -- main/sub job text in MeebSwap's job colours (theme.JOB_ARGB)
    leaderStar   = true,  -- role icons after names: stars for leaders, chest for quartermaster (off: tinted names, QM box)
    crewShare    = true,  -- send own recasts to other MeebUI boxes (localhost UDP)
    crewHover    = true,  -- show crew recasts on hover
    buffTips     = true,  -- buff icon hover: name (#id), time left (exact: self / crew; else estimated)
    lofiHover    = false, -- low-fi: hover is opt-in (needs rx socket)
    allyStack    = true,  -- alliances stacked above party, each right above the rows shown below it (false = side by side)
    crewPort     = 37810, -- uses crewPort .. crewPort+7
    party        = T{ x = -1, y = -1, scale = 1.0 },
    alliance1    = T{ x = -1, y = -1, scale = 0.9 },
    alliance2    = T{ x = -1, y = -1, scale = 0.9 },
    color        = T{
        debuffBg = 0xFFFF2828, -- frame drawn over debuff icons
        plate    = 0x99000000, -- dark plate behind numbers inside bars
        mpText   = 0xFF9CC8FF, -- MP number (light blue)
        target   = 0x50FFFFFF, -- target row fill
        sub      = 0x604080FF, -- sub-target row fill (under the bars)
        subFrame = 0xFF60A8FF, -- sub-target row frame (over bars and icons)
        leader   = 0xFFFFD040, -- party leader name
        aLeader  = 0xFFFF9030, -- alliance leader name
        qm       = 0xFF40E060, -- party quartermaster border
        aQm      = 0xFF40E0C0, -- alliance quartermaster border
    },
};

require('modules/starter').apply('settings', defaults); -- starter settings for new characters (modules/starter.lua)
local S = settings.load(defaults);


-------------------------------------------------------------------------------
-- shared state
-------------------------------------------------------------------------------
local mm       = AshitaCore:GetMemoryManager();
local resMgr   = AshitaCore:GetResourceManager();
local listKeys = { [0] = 'party', 'alliance1', 'alliance2' };
local floor    = math.floor;
local setup    = false;
local visible  = false;
local zoning   = false;
local zoneHold = 0;
local lastTick = 0;
local tickNow = 0; -- ms, set each tick

local function say(m) print(chat.header(addon.name):append(chat.message(m))); end
local function warn(m) print(chat.header(addon.name):append(chat.error(m))); end

-- Errors inside the frame callbacks are caught and printed at most once per 10 s (no chat spam).
local errNext = 0;
local function reportErr(where, err)
    local now = ashita.time.get_tick64();
    if (now < errNext) then return; end
    errNext = now + 10000;
    local n = 0; -- message, then the Lua stack when there is one (xpcall + debug.traceback), max 10 lines
    for line in tostring(err):gmatch('[^\n]+') do
        n = n + 1;
        if (n > 10) then break; end
        line = (line:gsub('^%s+', ''):gsub('^.-[\\/]addons[\\/]', ''));
        if (n == 1) then warn(('%s error: %s'):fmt(where, line)); else say(line); end
    end
end

-- row geometry (unscaled px)
local P = { h = 50, jw = 50, x0 = 56, th = 14, -- th: Party A / B / C title strip above any list (S.titles)
    ctxt = 0xFFFFFFFF, cwarn = 0xFFFF5050 }; -- text / low HP colours (Party list > Text, RB.textCols each tick)
local A = { h = 26, jw = 30, x0 = 34 };
-- low-fi: one text line per member, no bars. Rows as tall as the full list's (P.h, A.h; the text centred in them), so
-- a list keeps its size and place when a character switches to low-fi (or low-fi for the other characters).
local PL = { h = 50, w = 236 };
local AL = { h = 26, w = 248 };
local function pW() return P.x0 + S.barW; end
local function aBW() return floor(S.barW * 0.85); end
local function aW() return A.x0 + aBW(); end
local function fsz(px, s) return math.max(6, floor(px * s + 0.5)); end

local jobCache, zoneCache = {}, {};
local function jobName(id)
    local s = jobCache[id];
    if (s == nil) then s = (id == 23) and 'MON' or resMgr:GetString('jobs.names_abbr', id) or ''; jobCache[id] = s; end
    return s;
end
-- job text colour: the job's MeebSwap colour, or dflt (setting off / no job)
local function jobArgb(id, dflt)
    if (not S.jobColors) then return dflt; end
    return theme.JOB_ARGB[jobName(id)] or dflt;
end
local function zoneName(id)
    local s = zoneCache[id];
    if (s == nil) then s = resMgr:GetString('zones.names', id) or '?'; zoneCache[id] = s; end
    return s;
end

local function hpColor(p)
    if (p > 75) then return P.ctxt; end
    if (p > 50) then return 0xFFFFFF80; end
    if (p > 25) then return 0xFFFFA040; end
    return P.cwarn;
end

-- HP number gradient (low-fi text). Bar fills use theme.HP_ARGB.
-- Precomputed once as 0xAARRGGBB: no per-tick color math or allocation.
local function gradLUT(stops)
    local lut = {};
    for pct = 0, 100 do
        local f = pct / 100;
        local r, g, b = stops[#stops][2], stops[#stops][3], stops[#stops][4];
        for i = 1, #stops - 1 do
            local hi, lo = stops[i], stops[i + 1];
            if (f <= hi[1] and f >= lo[1]) then
                local t = (hi[1] - lo[1] > 0) and (f - lo[1]) / (hi[1] - lo[1]) or 0;
                r, g, b = lo[2] + (hi[2] - lo[2]) * t, lo[3] + (hi[3] - lo[3]) * t, lo[4] + (hi[4] - lo[4]) * t;
                break;
            end
        end
        lut[pct] = 0xFF000000 + floor(r * 255 + 0.5) * 0x10000 + floor(g * 255 + 0.5) * 0x100 + floor(b * 255 + 0.5);
    end
    return lut;
end
local HP_TXT_LUT = gradLUT({ { 1.00, 0.35, 0.95, 0.35 }, { 0.75, 0.75, 0.95, 0.25 }, { 0.50, 1.00, 0.85, 0.20 },
                             { 0.25, 1.00, 0.55, 0.15 }, { 0.00, 1.00, 0.25, 0.25 } });
local function lutPct(p) return (p < 0) and 0 or ((p > 100) and 100 or floor(p)); end

-- distance text: green <= cast range (21.8'), yellow up to 50', grey beyond / unknown
local function distColor(d)
    if (d == nil or d > S.targetRange) then return 0xFF909090; end
    if (d > S.castRange) then return 0xFFFFE040; end
    return 0xFF50E050;
end

-- low-fi number colors (targetbar-like): MP blue; TP light blue < 1000, blue 1000+, purple at 3000
local LO_MP = 0xFF6FA8FF;
local function tpColorLo(tp)
    if (tp >= 3000) then return 0xFFC080FF; end
    if (tp >= 1000) then return 0xFF4A9AFF; end
    return 0xFFA8D4FF;
end

-- TP number color (full mode), one per 1000: white < 1000, lavender 1000+, peach 2000+, gold 3000
local TP_TXT = { [0] = 0xFFFFFFFF, 0xFFD6CEFF, 0xFFFFC0A0, 0xFFF0D27A };
local function tpColor(tp)
    local i = (tp >= 3000) and 3 or floor(tp / 1000);
    return (i < 1) and P.ctxt or TP_TXT[i] or P.ctxt;
end

local function fade(c, m)
    if (m >= 1) then return c; end
    return floor(floor(c / 0x1000000) * m) * 0x1000000 + (c % 0x1000000);
end

-------------------------------------------------------------------------------
-- game state helpers
-------------------------------------------------------------------------------
-- Cutscene / hidden interface / map (modules/ui.lua): signatures resolved one per tick (no load-time burst).
local uiCache, uiNext = false, 0;
local function uiBlockedRaw()
    if (not ui.warm()) then return false; end
    return ui.event() or ui.hidden() or ui.menu():find('map', 1, true) ~= nil;
end

local function uiBlocked()
    if (tickNow >= uiNext) then uiCache, uiNext = uiBlockedRaw(), tickNow + 200; end
    return uiCache;
end

-- held target idx, subtarget idx, party-cursor member idx
local function getTargets()
    local t = mm:GetTarget();
    local st = ui.party_pick();
    if (st ~= nil) then return t:GetTargetIndex(0), 0, st; end
    if (t:GetIsSubTargetActive() == 0) then return t:GetTargetIndex(0), 0, nil; end
    return t:GetTargetIndex(1), t:GetTargetIndex(0), nil;
end

local function anyOtherActive(party)
    for i = 1, 17 do
        if (party:GetMemberIsActive(i) ~= 0) then return true; end
    end
    return false;
end

-------------------------------------------------------------------------------
-- member data (one reused table) + setup dummies
-------------------------------------------------------------------------------
local D = {};
local function readMember(party, idx, myZone, entity)
    D.idx    = idx;
    D.name   = party:GetMemberName(idx) or '';
    D.sid    = party:GetMemberServerId(idx);
    D.zone   = party:GetMemberZone(idx);
    D.inZone = (idx == 0) or (D.zone == myZone);
    D.zoneName = nil;
    D.flags  = party:GetMemberFlagMask(idx);
    D.hp, D.hpp = party:GetMemberHP(idx), party:GetMemberHPPercent(idx);
    if (idx < 6) then -- alliance rows show neither MP nor sub job: skip 4 reads x 12 rows per tick
        D.mp, D.mpp = party:GetMemberMP(idx), party:GetMemberMPPercent(idx);
    else
        D.mp, D.mpp = 0, 0;
    end
    D.tp     = party:GetMemberTP(idx);
    D.mj, D.ml = party:GetMemberMainJob(idx), party:GetMemberMainJobLevel(idx);
    if (idx < 6) then
        D.sj, D.sl = party:GetMemberSubJob(idx), party:GetMemberSubJobLevel(idx);
    else
        D.sj, D.sl = 0, 0;
    end
    D.tidx   = party:GetMemberTargetIndex(idx);
    D.dist   = nil;
    D.buffs  = nil;
    if (entity ~= nil) then
        if (idx == 0) then
            D.dist = 0;
        elseif (D.inZone and D.tidx ~= 0 and D.sid ~= 0 and entity:GetServerId(D.tidx) == D.sid) then
            -- this member's entity is loaded -> 0 is valid (stacked boxes). Field is squared.
            -- (server id, not GetRawEntity: that makes 31 B of garbage per call, a getter none: MeebUI's old perf bench)
            local d = math.sqrt(entity:GetDistance(D.tidx));
            D.dist = d; -- shown grey past targetRange
        end
    end
end

local fakes = nil;
local fakeBuffIds = { 33, 34, 40, 41, 42, 43, 116, 251, 580, 37, 39, 195, 196, 214 };
local function makeFakes()
    fakes = {};
    for idx = 0, 17 do
        local f = { idx = idx };
        f.name = ('Member%d'):fmt(idx + 1);
        f.sid, f.zone, f.tidx = 1000 + idx, 0, idx + 1;
        f.inZone = (idx % 6) ~= 4;
        f.zoneName = 'Other Zone';
        f.flags = (idx == 0) and 0x0C or ((idx == 6 or idx == 12) and 0x04 or ((idx == 2) and 0x10 or 0));
        f.hp, f.hpp = 900 + (idx * 137) % 1800, 25 + (idx * 17) % 76;
        f.mp, f.mpp = 200 + (idx * 91) % 1200, 20 + (idx * 29) % 81;
        f.tp = (idx * 413) % 3000;
        f.mj, f.ml = 1 + idx % 22, 99;
        f.sj, f.sl = 1 + (idx * 7) % 22, 49;
        f.dist = (idx == 0) and 0 or ((idx * 7.3) % 49);
        f.buffs = { b = {}, d = {} };
        if (idx < 6) then
            for b = 1, 3 + idx * 3 do f.buffs.b[b] = fakeBuffIds[(b - 1) % #fakeBuffIds + 1]; end
            for b = 1, idx % 3 do f.buffs.d[b] = ({ 4, 134, 13 })[b]; end -- paralysis, dia, slow
        end
        fakes[idx] = f;
    end
end

-------------------------------------------------------------------------------
-- buffs
-------------------------------------------------------------------------------
local DEBUFF = require('modules/debuffs'); -- [id] = true
local rawBuffs, shownBuffs = {}, {};
local selfRaw, selfShown   = {}, { b = {}, d = {}, bk = {}, dk = {} };

-- filtered; out.b = buffs, out.d = debuffs. Runs only when a list changes.
-- Order: the Show first ids (S.priority, in its order), then the rest in game order.
-- out.bk / out.dk: which copy of its id each icon is (1, 2.. : two Marches), for the hover tip's timer. Copies of
-- one id keep their game order whichever pass places them, so the copy number still matches its timer.
local derive;
do
local occ, first = {}, {};
function derive(raw, out)
    local nb, nd, wl, f = 0, 0, S.whitelist, S.filters;
    local ob, od, obk, odk = out.b, out.d, out.bk, out.dk;
    for k in pairs(occ) do occ[k] = nil; end
    for k in pairs(first) do first[k] = nil; end
    local pr = S.priority;
    for p = 1, #pr + 1 do -- the Show first ids, then (p = #pr + 1) every other id in game order
        local want = tonumber(pr[p]);
        if (p > #pr or (want ~= nil and not first[want])) then
            if (want ~= nil) then first[want] = true; end
            for i = 1, #raw do
                local id = raw[i];
                if ((id == want or (want == nil and not first[id])) and (f[id] == true) == wl) then
                    local k = (occ[id] or 0) + 1;
                    occ[id] = k;
                    if (DEBUFF[id]) then nd = nd + 1; od[nd], odk[nd] = id, k; else nb = nb + 1; ob[nb], obk[nb] = id, k; end
                end
            end
        end
    end
    for i = #ob, nb + 1, -1 do ob[i], obk[i] = nil, nil; end
    for i = #od, nd + 1, -1 do od[i], odk[i] = nil, nil; end
    return out;
end
end

local function newShown() return { b = {}, d = {}, bk = {}, dk = {} }; end

local function rederiveAll()
    for sid, raw in pairs(rawBuffs) do shownBuffs[sid] = derive(raw, shownBuffs[sid] or newShown()); end
    derive(selfRaw, selfShown);
end

-- XiPackets 0x0076 member: u32 UniqueNo, u16 ActIndex, u16 pad, u64 Bits, u8 Buffs[32] (48 bytes)
-- id = ((Bits[i>>2] >> 2*(i%4)) & 3) << 8 | Buffs[i]; 0xFF + hi 0 = empty; 0 ignored.
local function readEntry(get, base, out)
    local n = 0;
    for j = 0, 31 do
        local lo = get(base + 0x10 + j);
        local hi = bit.band(bit.rshift(get(base + 8 + bit.rshift(j, 2)), 2 * (j % 4)), 3);
        if (not (lo == 0xFF and hi == 0)) then
            local id = hi * 256 + lo;
            if (id ~= 0) then n = n + 1; out[n] = id; end
        end
    end
    for i = #out, n + 1, -1 do out[i] = nil; end
end

local function u32(get, o)
    return get(o) + get(o + 1) * 0x100 + get(o + 2) * 0x10000 + get(o + 3) * 0x1000000;
end

-- Each 0x0076 (and the statusicons block) is a full snapshot of the other 5 members, so ids not
-- in it are dropped: a member who left/rejoined shows no stale icons.
local seenSid = {};
local function readAllEntries(get, start)
    for k in pairs(seenSid) do seenSid[k] = nil; end
    local now = ashita.time.get_tick64() / 1000;
    for i = 0, 4 do
        local base = start + i * 0x30;
        local sid  = u32(get, base);
        if (sid ~= 0) then
            seenSid[sid] = true;
            local raw = rawBuffs[sid] or {};
            rawBuffs[sid] = raw;
            readEntry(get, base, raw);
            shownBuffs[sid] = derive(raw, shownBuffs[sid] or newShown());
            BT.sync(sid, raw, now);
        end
    end
    for sid in pairs(rawBuffs) do
        if (not seenSid[sid]) then rawBuffs[sid] = nil; shownBuffs[sid] = nil; BT.drop(sid); end
    end
end

local function seedBuffs()
    local p = AshitaCore:GetPointerManager():Get('party.statusicons');
    if (p == nil or p == 0) then return; end
    p = ashita.memory.read_uint32(p);
    if (p == nil or p == 0) then return; end
    readAllEntries(function (o) return ashita.memory.read_uint8(p + o); end, 0);
end

local function updateSelfBuffs()
    local b = mm:GetPlayer():GetBuffs();
    if (b == nil) then return; end
    local n, changed = 0, false;
    for i = 0, 32 do -- covers 0- or 1-based tables
        local id = b[i];
        if (id ~= nil and id > 0 and id ~= 255) then
            n = n + 1;
            if (selfRaw[n] ~= id) then selfRaw[n] = id; changed = true; end
        end
    end
    if (#selfRaw ~= n) then
        for i = #selfRaw, n + 1, -1 do selfRaw[i] = nil; end
        changed = true;
    end
    if (changed) then derive(selfRaw, selfShown); end
    local sid = mm:GetParty():GetMemberServerId(0);
    if (changed or not BT.tracked(sid)) then BT.sync(sid, selfRaw, ashita.time.get_tick64() / 1000); end
end

-------------------------------------------------------------------------------
-- crew recasts over localhost UDP (independent of crewcd; different ports)
-------------------------------------------------------------------------------
local crew = { tx = nil, rx = nil, port = nil, nextBind = 0, nextSend = 0, namesNext = 0, data = {}, abil = {}, spell = {}, buf = {},
               sbi = {}, sbs = {}, -- own buffs: ids, seconds left (-1 = no timer)
               scanMap = {}, scanPos = 0, scanWant = false, scanDone = false };

local function abilityName(id, x)
    if (x == 0) then return 'SP1 (1-Hr)'; end -- atom0s recast: slot 0 = job one hour
    if (id == 254) then return 'SP2'; end      -- shared timer id across jobs
    if (id == 231) then return 'Stratagems (full)'; end
    local n = crew.abil[id];
    if (n ~= nil) then return n; end
    local a = resMgr:GetAbilityByTimerId(id);
    if (a ~= nil and a.Name[1] ~= nil and a.Name[1] ~= '') then
        crew.abil[id] = a.Name[1];
        return a.Name[1];
    end
    -- atom0s recast fallback (scan abilities by RecastTimerId), done in chunks by crewScanStep()
    n = crew.scanMap[id];
    if (n ~= nil) then crew.abil[id] = n; return n; end
    crew.scanWant = true;
    if (crew.scanDone) then crew.abil[id] = ('Recast %d'):fmt(id); return crew.abil[id]; end
    return ('Recast %d'):fmt(id); -- not cached: retried once the scan finishes
end

local function crewScanStep() -- 128 ability ids per call, only when a fallback was needed
    if (not crew.scanWant or crew.scanDone) then return; end
    local last = math.min(crew.scanPos + 127, 2048);
    for i = crew.scanPos, last do
        local b = resMgr:GetAbilityById(i);
        if (b ~= nil and crew.scanMap[b.RecastTimerId] == nil and b.Name[1] ~= nil and b.Name[1] ~= '') then
            crew.scanMap[b.RecastTimerId] = b.Name[1];
        end
    end
    crew.scanPos = last + 1;
    if (crew.scanPos > 2048) then crew.scanDone = true; end
end

local function spellName(id)
    local n = crew.spell[id];
    if (n ~= nil) then return n; end
    local sp = resMgr:GetSpellById(id);
    n = (sp ~= nil and sp.Name[1] ~= nil and sp.Name[1] ~= '') and sp.Name[1] or ('Spell %d'):fmt(id);
    crew.spell[id] = n;
    return n;
end

-- Bag facts for the treasure pool (pool.lua: which of your boxes can't lot an item). Items sit at 1 .. max: max is 80
-- for a full-size Inventory, slot 80 included (seen in game 12-19 and 12-24: itemwin.lua, boxwin.lua). A Rare item (Ashita SDK ItemFlags.Rare 0x8000)
-- held in any container blocks a lot on another (Square Enix support); so does a full inventory.
crew.held = {}; -- item id -> { t = next check (s), v = held anywhere }
local function holds(inv, id, now)
    local h = crew.held[id];
    if (h ~= nil and now < h.t) then return h.v; end
    local v = false;
    for c = 0, 16 do
        for i = 1, inv:GetContainerCountMax(c) do
            local it = inv:GetContainerItem(c, i);
            if (it ~= nil and it.Id == id) then v = true; break; end
        end
        if (v) then break; end
    end
    crew.held[id] = { t = now + 10, v = v };
    return v;
end
local function bagFacts(buf, n, now)
    local inv = mm:GetInventory();
    local max, used = inv:GetContainerCountMax(0), 0;
    for i = 1, max do
        local it = inv:GetContainerItem(0, i);
        if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535 and (it.Count or 0) > 0) then used = used + 1; end
    end
    n = n + 1; buf[n] = 'F' .. math.max(0, max - used);
    for slot = 0, 9 do
        local p = inv:GetTreasurePoolItem(slot);
        local id = (p ~= nil) and p.ItemId or 0;
        if (id > 0 and id ~= 65535) then
            local r = resMgr:GetItemById(id);
            if (r ~= nil and bit.band(r.Flags or 0, 0x8000) ~= 0 and holds(inv, id, now)) then
                n = n + 1; buf[n] = 'R' .. id;
            end
        end
    end
    return n;
end

local function buildPayload(now)
    local party = mm:GetParty();
    if (party:GetMemberIsActive(0) == 0) then return nil; end
    local me = party:GetMemberName(0);
    if (me == nil or me == '') then return nil; end
    local player, rc, buf = mm:GetPlayer(), mm:GetRecast(), crew.buf;
    local n = 4;
    buf[1], buf[2], buf[3], buf[4] = 'GMU1', me, tostring(player:GetMainJob()), tostring(player:GetSubJob());
    for i = 1, BT.readSelf(crew.sbi, crew.sbs) do -- buffs first: an older receiver's 160-item cap cuts recasts
        n = n + 1; buf[n] = ('B%d=%d'):fmt(crew.sbi[i], crew.sbs[i]);
    end
    for x = 0, 31 do
        local id, t = rc:GetAbilityTimerId(x), rc:GetAbilityTimer(x);
        if ((id ~= 0 or x == 0) and t > 0) then
            n = n + 1; buf[n] = ('A%s=%.1f'):fmt(abilityName(id, x), t / 60);
        end
    end
    for x = 0, 1024 do
        local t = rc:GetSpellTimer(x);
        if (t > 0) then n = n + 1; buf[n] = ('S%s=%.1f'):fmt(spellName(x), t / 60); end
    end
    n = bagFacts(buf, n, now);
    for i = #buf, n + 1, -1 do buf[i] = nil; end
    return table.concat(buf, '\t');
end

local function cmpRecast(a, b)
    if (a.k ~= b.k) then return a.k < b.k; end -- abilities (A) before spells (S)
    return a.s < b.s;
end

-- Wire format 'GMU1' (MeebUI 2.x boxes only): GMU1, name, main job, sub job, then items:
-- B<buff id>=<s left, -1 = no timer> (own buffs, slot order; older boxes skip them), A<ability>=<s>, S<spell>=<s>,
-- F<free inventory slots>, R<item id> (a Rare item in the treasure pool this box already holds; older boxes skip both).
-- Any local program can send to these ports, so everything is validated: size, item count,
-- name (letters, current party/alliance member only), job ids (integers 0-255), seconds (finite), buff ids 1-1023.
crew.maxMsg, crew.maxItems = 8192, 203; -- Ashita's LuaSocket caps a UDP receive at 8192; 160 recasts, 32 buffs, F, 10 R
crew.parts, crew.names = {}, {};

local function crewJob(v)
    v = tonumber(v);
    if (v == nil or v ~= v or v < 0 or v > 255 or v % 1 ~= 0) then return nil; end
    return v;
end

-- lowercased names of active party/alliance members (refreshed at most once per second, on receive)
local function crewRefreshNames()
    for k in pairs(crew.names) do crew.names[k] = nil; end
    local party = mm:GetParty();
    for i = 0, 17 do
        if (party:GetMemberIsActive(i) ~= 0) then
            local nm = party:GetMemberName(i);
            if (nm ~= nil and nm ~= '') then crew.names[nm:lower()] = true; end
        end
    end
end

local function crewParse(msg, now)
    if (#msg > crew.maxMsg) then return; end
    local parts, np = crew.parts, 0;
    for p in msg:gmatch('[^\t]+') do
        np = np + 1;
        parts[np] = p;
        if (np >= crew.maxItems + 4) then break; end
    end
    if (np < 4 or parts[1] ~= 'GMU1') then return; end
    local name = parts[2];
    if (#name > 15 or not name:match('^%a+$')) then return; end
    local key = name:lower();
    local own = (msg == crew.lastPayload); -- built locally from party slot 0: no membership check
    if (not own) then
        if (now >= crew.namesNext) then crew.namesNext = now + 1; crewRefreshNames(); end
        if (not crew.names[key]) then return; end
    end
    local mj, sj = crewJob(parts[3]), crewJob(parts[4]);
    if (mj == nil or sj == nil) then return; end
    if (own) then crew.selfKey = key; elseif (key == crew.selfKey) then return; end -- no spoofing our own row
    local e = crew.data[key] or { list = {} };
    crew.data[key] = e;
    e.name, e.mj, e.sj, e.t = name, mj, sj, now;
    local list, n = e.list, 0;
    local bi, bs, nb = e.bi or {}, e.bs or {}, 0;
    e.bi, e.bs = bi, bs;
    local rare, nr = e.rare or {}, 0;
    for k in pairs(rare) do rare[k] = nil; end
    e.rare, e.free = rare, nil;
    for i = 5, np do
        local p = parts[i];
        local c = p:byte(1);
        if (c == 70 or c == 82) then -- 'F' free slots (0-80), 'R' a Rare pool item held (at most 10)
            local v = tonumber(p:match('^[FR](%d+)$'));
            if (v ~= nil and c == 70 and v <= 80) then e.free = v;
            elseif (v ~= nil and c == 82 and v > 0 and v < 65535 and nr < 10) then nr = nr + 1; rare[v] = true; end
        elseif (p:byte(1) == 66) then -- 'B'
            local id, sec = p:match('^B(%d+)=(%-?%d+)$');
            id, sec = tonumber(id), tonumber(sec);
            if (id ~= nil and sec ~= nil and id >= 1 and id <= 1023 and sec >= -1 and nb < 32) then
                nb = nb + 1;
                bi[nb], bs[nb] = id, math.min(sec, 86400);
            end
        else
            local k, nm, sec = p:match('^([AS])(.-)=([%d%.]+)$');
            sec = tonumber(sec);
            if (k ~= nil and sec ~= nil and sec == sec) then
                n = n + 1;
                local it = list[n] or {};
                list[n] = it;
                it.k, it.n, it.s = k, (#nm > 48) and nm:sub(1, 48) or nm, math.min(sec, 86400);
            end
        end
    end
    for i = #list, n + 1, -1 do list[i] = nil; end
    for i = #bi, nb + 1, -1 do bi[i], bs[i] = nil, nil; end
    table.sort(list, cmpRecast);
    local party, sid = mm:GetParty(), nil; -- buff timers are per server id: this member's, by name (party only)
    for i = 0, 5 do
        if (party:GetMemberIsActive(i) ~= 0) then
            local nm = party:GetMemberName(i);
            if (nm ~= nil and (i == 0 and own or nm:lower() == key)) then sid = party:GetMemberServerId(i); break; end
        end
    end
    BT.setExact(sid, name, bi, bs, nb, now);
end

local function hoverOn() return S.crewHover and ((not S.lowfi) or S.lofiHover); end
local function buffTipsOn() return S.buffTips and S.showBuffs and ((not S.lowfi) or S.lofiHover); end

local function crewClose()
    if (crew.rx ~= nil) then crew.rx:close(); crew.rx = nil; crew.port = nil; end
    if (crew.tx ~= nil) then crew.tx:close(); crew.tx = nil; end
end

local function crewTick(now)
    if (not S.crewShare and not S.crewHover and not S.buffTips) then crewClose(); return; end
    local wantRx = hoverOn() or buffTipsOn(); -- buff tips: crew boxes' exact timers
    if (not wantRx and crew.rx ~= nil) then crew.rx:close(); crew.rx = nil; crew.port = nil; end
    if (wantRx and crew.rx == nil and now >= crew.nextBind) then
        crew.nextBind = now + 10;
        for k = 0, 7 do
            local s = socket.udp();
            if (s ~= nil) then
                s:settimeout(0);
                if (s:setsockname('127.0.0.1', S.crewPort + k)) then
                    crew.rx, crew.port = s, S.crewPort + k;
                    break;
                end
                s:close();
            end
        end
    end
    if (crew.rx ~= nil) then
        for _ = 1, 64 do
            local msg, err = crew.rx:receive();
            if (msg ~= nil) then crewParse(msg, now);
            elseif (err == 'timeout') then break; end -- other errors (e.g. ICMP reset): keep draining
        end
    end
    crewScanStep();
    if (now >= crew.nextSend) then
        crew.nextSend = now + (S.lowfi and 2 or 1);
        for key, e in pairs(crew.data) do -- forget boxes silent for 60 s (setup preview entry excepted)
            if (key ~= 'member2' and now - e.t > 60) then crew.data[key] = nil; end
        end
        local payload = buildPayload(now);
        if (payload ~= nil) then
            if (payload ~= crew.lastPayload) then -- own entry for self-hover; re-parse only on change
                crew.lastPayload = payload;
                crewParse(payload, now);
            else
                local me = crew.data[crew.selfKey or ''];
                if (me ~= nil) then me.t = now; BT.touch(mm:GetParty():GetMemberServerId(0), now);
                else crewParse(payload, now); end -- re-create after the 60 s forget
            end
            if (S.crewShare) then
                if (crew.tx == nil) then
                    local s = socket.udp();
                    if (s ~= nil) then
                        s:settimeout(0);
                        if (s:setsockname('127.0.0.1', 0)) then -- loopback-only source, ephemeral port
                            crew.tx = s;
                        else
                            s:close(); -- retried on the next send
                        end
                    end
                end
                if (crew.tx ~= nil) then
                    for k = 0, 7 do
                        local p = S.crewPort + k;
                        if (p ~= crew.port) then crew.tx:sendto(payload, '127.0.0.1', p); end
                    end
                end
            end
        end
    end
end

local function fmtTime(s)
    s = floor(s + 0.5);
    if (s < 60) then return s .. 's'; end
    if (s < 3600) then return ('%d:%02d'):fmt(floor(s / 60), s % 60); end
    return ('%d:%02d:%02d'):fmt(floor(s / 3600), floor(s / 60) % 60, s % 60);
end

-- the hover boxes' colours (ARGB, as the list's texts). spell: a recast that isn't an ability
local COL = { title = 0xFFFFD966, dim = 0xFFA0A0A8, spell = 0xFFB4B8C4, soon = 0xFFFFCC00, cd = 0xFFF0F0F4,
              ready = 0xFF59E070, mode = 0xFF9EC7FF, rule = 0x50FFFFFF };

-- A crew box's MeebSwap modes (modules/meebswap.lua; none without MeebSwap): the weapon mode ('+' when a Main / Sub /
-- Range / Ammo pick changed), then each mode changed since the job loaded and each toggle turned on, in MeebSwap's bar
-- words (gcdisplay.lua BAR_LABEL / TOGGLE_LABEL / DEF_PARTS).
local GS = {
    cyc = { { 'MeleeSet', 'melee' }, { 'WsSet', 'ws' }, { 'IdleSet', 'idle' }, { 'MagicSet', 'mag' }, { 'Weapon', 'wpn' },
            { 'TankSet', 'tank' }, { 'PupMode', 'pup' }, { 'Hoxne', 'hox' } },
    tog = { { 'DTset', 'dt' }, { 'MDTset', 'mdt' }, { 'Aminon', 'amin' }, { 'SIR', 'sir' }, { 'TH', 'th' },
            { 'Kite', 'kite' }, { 'PROC', 'proc' }, { 'Burst', 'mb' }, { 'Death', 'death' }, { 'String', 'harp' },
            { 'SongLock', 'lock' } },
    picks = { 'Main', 'Sub', 'Range', 'Ammo' },
    shown = setmetatable({}, { __mode = 'k' }), -- read result -> { weapon text, modes text }
};
local function gsModes(name)
    local v = goomswap.read(name);
    if (v == nil) then return nil, nil; end
    local t = GS.shown[v];
    if (t ~= nil) then return t[1], t[2]; end
    local out = {};
    for _, c in ipairs(GS.cyc) do
        local x = v.cyc[c[1]];
        if (x ~= nil and not v.cycd[c[1]]) then out[#out + 1] = c[2] .. ' ' .. x:lower(); end
    end
    for _, c in ipairs(GS.tog) do
        if (v.tog[c[1]] == 'true' and not v.togd[c[1]]) then out[#out + 1] = c[2]; end
    end
    local wk = (v.cyc.Weapons ~= nil) and 'Weapons' or ((v.cyc.Main ~= nil) and 'Main' or nil); -- as MeebSwap's bar
    local w = (wk ~= nil) and v.cyc[wk] or nil;
    if (w == '' or w == '-') then w = nil; end
    if (w ~= nil) then
        for _, k in ipairs(GS.picks) do
            if (k ~= wk and v.cyc[k] ~= nil and not v.cycd[k]) then w = w .. '+'; break; end
        end
    end
    t = { w, (#out > 0) and table.concat(out, '  ') or nil };
    GS.shown[v] = t;
    return t[1], t[2];
end

-- The hover boxes (modules/hoverbox.lua draws and places them): i / b: the row's and the icon's place in F's hits.
local HB = require('modules/hoverbox');
local F = nil; -- the renderer's state (initRenderer)
local function boxScale() return S.party.scale * theme.ui_scale; end

-- A member: name and jobs, a line, weapon, modes, then what is cooling down (soonest first, abilities before spells).
local function drawCrewTip(e, now, i)
    local age = now - e.t;
    HB.start(boxScale(), true);
    HB.line();
    HB.left(e.name, 12, P.ctxt);
    local mj, sj = jobName(e.mj), jobName(e.sj);
    if (mj ~= '') then HB.right(mj, 10, jobArgb(e.mj, COL.title)); end
    HB.right('/', 10, COL.dim);
    if (sj ~= '') then HB.right(sj, 10, jobArgb(e.sj, COL.title)); end
    HB.rule((mj ~= '') and (0x90000000 + jobArgb(e.mj, COL.title) % 0x1000000) or COL.rule);
    local wpn, modes = e.gsWpn, e.gsModes; -- set on the setup preview row
    if (wpn == nil and modes == nil) then wpn, modes = gsModes(e.name); end
    if (wpn ~= nil) then HB.line(); HB.left(wpn, 10, COL.cd); end
    if (modes ~= nil) then HB.line(); HB.left(modes, 10, COL.mode); end
    if (age > 5) then HB.line(); HB.left(('no data for %ds'):fmt(floor(age)), 10, COL.dim, e.name .. 'age'); end
    local shown = 0;
    for k = 1, #e.list do
        local it = e.list[k];
        local rem = it.s - age;
        if (rem > 0) then
            shown = shown + 1;
            if (shown == 1 and (wpn ~= nil or modes ~= nil or age > 5)) then HB.rule(COL.rule); end
            local whole = floor(rem + 0.5);
            if (it.fs ~= whole) then it.fs, it.ft = whole, fmtTime(rem); end
            HB.item(it.n, (it.k == 'A') and COL.cd or COL.spell, it.ft, (rem <= 10) and COL.soon or COL.cd, e.name .. it.k .. it.n, 10);
        end
    end
    if (shown == 0) then HB.line(); HB.left('All ready', 10, COL.ready); end
    HB.show(F, i, nil, e.name);
end

-- Buff icon box, as statustimers' (HealsCodes): 'Name (#id)', then time left. '~' = estimate.
local function drawBuffTip(id, sid, k, now, b, i)
    local key = 'buff' .. sid .. ':' .. id .. ':' .. k;
    HB.start(boxScale(), false);
    HB.line();
    HB.left(resMgr:GetString('buffs.names', id) or '?', 10, P.ctxt);
    HB.left(' (#' .. id .. ')', 10, COL.dim);
    local function say2(text, col, live) HB.line(); HB.left(text, 10, col, live and key or nil); end
    if (setup) then
        say2('preview', COL.dim);
    else
        local s, kind, x = BT.info(sid, id, k, now);
        if (kind == 'exact') then
            say2(fmtTime(s) .. ' left', (s <= 10) and COL.soon or COL.cd, true);
        elseif (kind == 'same') then
            say2('~' .. fmtTime(s) .. ' left', COL.title, true);
            say2('estimate: same cast as ' .. tostring(x), COL.dim);
        elseif (kind == 'learned') then
            say2((s > 0) and ('~' .. fmtTime(s) .. ' left') or 'should have worn off', COL.title, true);
            say2('estimate: lasts ' .. fmtTime(x) .. ' (seen on crew)', COL.dim);
        elseif (kind == 'notimer') then
            say2('no timer', COL.dim);
        elseif (kind == 'since') then
            say2('gained ' .. fmtTime(s) .. ' ago, length unknown', COL.dim, true);
        else
            say2('time unknown (had it before tracking)', COL.dim);
        end
    end
    HB.show(F, i, b, key);
end

-------------------------------------------------------------------------------
-- renderer: sprite (bars/icons/borders) then ManualRender Ashita fonts
-------------------------------------------------------------------------------
-- renderer limits
--   iconMax:   icon cache soft cap: past it, icons unused for iconIdle drawn passes are released
--   iconIdle:  fullTick passes (~10 s at 50 ms); passes, not time, so hiding the list ages nothing
--   fontBudget / iconBudget: max new text objects / icon textures per tick; rebuilds: text rebuilds per frame
local K = { iconMax = 128, iconIdle = 200, fontBudget = 8, iconBudget = 4, rebuilds = 3 };
local ICON_OVERRIDE = { [623] = 62 }; -- XIUI: Rampart shows BCNM icon
local gdiFailed = false; -- gdifonts DLL / font manager unavailable: bars and icons still draw, no text

local function iconsClear()
    for _, e in pairs(F.icons) do
        if (e) then e.tex:Release(); end
    end
    F.icons, F.iconCount = {}, 0;
end

-- Past K.iconMax, only icons idle for K.iconIdle drawn passes go (soft cap: visible icons never blink out).
local function iconsTrim()
    if (F.iconCount <= K.iconMax) then return; end
    local cut = F.pass - K.iconIdle;
    for id, e in pairs(F.icons) do
        if (e and e.used < cut) then
            e.tex:Release();
            F.icons[id] = nil;
            F.iconCount = F.iconCount - 1;
        end
    end
end

local function getIcon(id)
    local e = F.icons[id];
    if (e ~= nil) then
        if (e) then e.used = F.pass; return e; end
        return nil;
    end
    if (F.iconBudget <= 0) then return nil; end -- load next tick
    F.iconBudget = F.iconBudget - 1;
    F.icons[id] = false;
    local rid = ICON_OVERRIDE[id] or id;
    if (rid < 1 or rid > 0x3FF) then return nil; end
    local res = resMgr:GetStatusIconByIndex(rid);
    if (res == nil or res.Bitmap == nil or res.ImageSize == nil or res.ImageSize <= 0) then return nil; end
    local tp   = ffi.new('IDirect3DTexture8*[1]');
    local info = ffi.new('D3DXIMAGE_INFO');
    crumb.sub('party list: status icon texture');
    local hr = ffi.C.D3DXCreateTextureFromFileInMemoryEx(F.dev, res.Bitmap, res.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
        ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, info, nil, tp);
    crumb.back();
    if (hr ~= ffi.C.S_OK) then
        return nil;
    end
    local w = (info.Width > 0) and info.Width or 32;
    local h = (info.Height > 0) and info.Height or 32;
    e = { tex = ffi.cast('IDirect3DTexture8*', tp[0]), rect = ffi.new('RECT', { 0, 0, w, h }), w = w, used = F.pass };
    F.icons[id] = e;
    F.iconCount = F.iconCount + 1;
    return e;
end

local function rect(x, y, w, h, c)
    if (w < 1 or h < 1) then return; end
    local n = F.nR + 1;
    F.nR = n;
    F.RX[n], F.RY[n], F.RW[n], F.RH[n], F.RC[n] = floor(x), floor(y), floor(w + 0.5), floor(h + 0.5), c;
    F.RT[n] = false;
end

-- Part of a texture at 1:1 (u, v: its top-left in the texture), queued with the rects so it keeps their order
local RB = {}; -- rounded bars' helpers (one local: the file is near Lua's 200-local limit)
function RB.trect(tex, u, v, w, h, x, y, c)
    local n = F.nR + 1;
    F.nR = n;
    F.RX[n], F.RY[n], F.RW[n], F.RH[n], F.RC[n] = x, y, w, h, c;
    F.RT[n], F.RU[n], F.RV[n] = tex, u, v;
end

-- Rounded bars (Look page > Bar look > Rounding): an anti-aliased white disc of radius r (r <= 12) in the top-left
-- of a 32 px texture, one per radius, tinted when drawn. Straight alpha: white, a = coverage (4x4 samples).
function RB.discTex(r)
    local d = F.discs[r];
    if (d ~= nil) then return d or nil; end
    F.discs[r] = false;
    local res, tex = F.dev:CreateTexture(32, 32, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    if (res ~= ffi.C.S_OK or tex == nil) then return nil; end
    local hr, lr = tex:LockRect(0, nil, 0);
    if (hr ~= ffi.C.S_OK or lr == nil) then tex:Release(); return nil; end
    local okP, pitch = pcall(function () return tonumber(lr.Pitch); end);
    local stride = (okP and pitch ~= nil and pitch > 0) and floor(pitch / 4) or 32;
    local px = ffi.cast('uint32_t*', lr.pBits);
    local r2 = r * r;
    for y = 0, 32 - 1 do
        for x = 0, 32 - 1 do
            local k = 0;
            if (x < 2 * r and y < 2 * r) then
                for sy = 0, 3 do
                    for sx = 0, 3 do
                        local qx, qy = x + (sx + 0.5) / 4 - r, y + (sy + 0.5) / 4 - r;
                        if (qx * qx + qy * qy <= r2) then k = k + 1; end
                    end
                end
            end
            px[y * stride + x] = floor(k * 255 / 16 + 0.5) * 0x1000000 + 0xFFFFFF;
        end
    end
    tex:UnlockRect(0);
    F.discs[r] = tex;
    return tex;
end

-- Cheaper still: both ends of a rounded rect of height h (h <= 64), radius r, as one 32 x 64 texture: the left end
-- in columns 0 .. r-1, the right end in r .. 2r-1. A rounded rect is then 3 draws: left end, middle, right end.
function RB.capTex(r, h)
    local key = r * 128 + h;
    local d = F.caps[key];
    if (d ~= nil) then return d or nil; end
    F.caps[key] = false;
    local res, tex = F.dev:CreateTexture(32, 64, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    if (res ~= ffi.C.S_OK or tex == nil) then return nil; end
    local hr, lr = tex:LockRect(0, nil, 0);
    if (hr ~= ffi.C.S_OK or lr == nil) then tex:Release(); return nil; end
    local okP, pitch = pcall(function () return tonumber(lr.Pitch); end);
    local stride = (okP and pitch ~= nil and pitch > 0) and floor(pitch / 4) or 32;
    local px = ffi.cast('uint32_t*', lr.pBits);
    local r2 = r * r;
    for y = 0, 63 do
        for x = 0, 31 do
            local k = 0;
            if (x < 2 * r and y < h) then
                for sy = 0, 3 do
                    for sx = 0, 3 do
                        local qx, qy = x + (sx + 0.5) / 4, y + (sy + 0.5) / 4;
                        local dy = (qy < r) and (r - qy) or ((qy > h - r) and (qy - (h - r)) or 0);
                        local dx = qx - r; -- both ends' corner circles are centred on column r
                        if (dx * dx + dy * dy <= r2 or dy == 0) then k = k + 1; end
                    end
                end
            end
            px[y * stride + x] = floor(k * 255 / 16 + 0.5) * 0x1000000 + 0xFFFFFF;
        end
    end
    tex:UnlockRect(0);
    F.caps[key] = tex;
    return tex;
end

-- The rect's part inside rect a1,b1 - a2,b2 (screen px)
function RB.clipRect(x1, y1, x2, y2, a1, b1, a2, b2, c)
    local l, t, r, b = math.max(x1, a1), math.max(y1, b1), math.min(x2, a2), math.min(y2, b2);
    if (r > l and b > t) then rect(l, t, r - l, b - t, c); end
end
-- The rect's part inside one corner square (cx, cy, r wide, rh tall (default r)): that part of the texture at u, v
function RB.clipCorner(tex, x1, y1, x2, y2, cx, cy, u, v, r, c, rh)
    local l, t, rr, b = math.max(x1, cx), math.max(y1, cy), math.min(x2, cx + r), math.min(y2, cy + (rh or r));
    if (rr > l and b > t) then RB.trect(tex, u + l - cx, v + t - cy, rr - l, b - t, l, t, c); end
end
-- theme.draw's RR: the rect x, y, w, h inside the rounded rect sx, sy, sw, sh (radius r, at most half its sides):
-- 3 rects (the middle column, the side columns between the corners) and 4 disc quarters
local function rrect(x, y, w, h, c, sx, sy, sw, sh, r)
    r = math.min(floor(r + 0.5), floor(sw / 2), floor(sh / 2), 12);
    local x2, y2, sx2, sy2 = x + w, y + h, sx + sw, sy + sh;
    local cap = (r >= 1 and sh <= 64) and RB.capTex(r, sh) or nil;
    if (cap ~= nil) then -- 3 draws: the ends (the cap texture's two halves) and the middle
        RB.clipRect(x, y, x2, y2, sx + r, sy, sx2 - r, sy2, c);
        RB.clipCorner(cap, x, y, x2, y2, sx, sy, 0, 0, r, c, sh);
        RB.clipCorner(cap, x, y, x2, y2, sx2 - r, sy, r, 0, r, c, sh);
        return;
    end
    local tex = (r >= 1) and RB.discTex(r) or nil;
    if (tex == nil) then rect(x, y, w, h, c); return; end
    RB.clipRect(x, y, x2, y2, sx + r, sy, sx2 - r, sy2, c);
    RB.clipRect(x, y, x2, y2, sx, sy + r, sx + r, sy2 - r, c);
    RB.clipRect(x, y, x2, y2, sx2 - r, sy + r, sx2, sy2 - r, c);
    RB.clipCorner(tex, x, y, x2, y2, sx, sy, 0, 0, r, c);
    RB.clipCorner(tex, x, y, x2, y2, sx2 - r, sy, r, 0, r, c);
    RB.clipCorner(tex, x, y, x2, y2, sx, sy2 - r, 0, r, r, c);
    RB.clipCorner(tex, x, y, x2, y2, sx2 - r, sy2 - r, r, r, r, c);
end

local function box(x, y, w, h, c) -- 1px outline
    rect(x, y, w, 1, c); rect(x, y + h - 1, w, 1, c);
    rect(x, y, 1, h, c); rect(x + w - 1, y, 1, h, c);
end

-- overlay rect: drawn after icons (e.g. debuff frames on top of the icon)
local function orect(x, y, w, h, c)
    if (w < 1 or h < 1) then return; end
    local n = F.nO + 1;
    F.nO = n;
    F.OX[n], F.OY[n], F.OW[n], F.OH[n], F.OC[n] = floor(x), floor(y), floor(w + 0.5), floor(h + 0.5), c;
end

-- overlay frame, t px thick, inside x,y,w,h
local function oframe(x, y, w, h, t, c)
    orect(x, y, w, t, c); orect(x, y + h - t, w, t, c);
    orect(x, y + t, t, h - 2 * t, c); orect(x + w - t, y + t, t, h - 2 * t, c);
end

-- row highlight: target = light fill; sub-target = blue fill + bright frame on top (the fill alone hides
-- under the bars, hard to see while picking a party member for <stpt>)
local function rowMark(x, y, w, h, s, sel, sub)
    if (sel) then rect(x, y, w, h, S.color.target);
    elseif (sub) then
        rect(x, y, w, h, S.color.sub);
        oframe(x, y, w, h, math.max(2, floor(2 * s + 0.5)), S.color.subFrame);
    end
end

-- Themed bar (theme.lua style B): track, fill, light upper band, 1px top highlight,
-- 1px dark bottom edge. m = range fade multiplier (alpha).
local tbar_m = 1;
local function tbar_rect(x, y, w, h, c) rect(x, y, w, h, fade(c, tbar_m)); end
local function tbar_rr(x, y, w, h, c, sx, sy, sw, sh, r) rrect(x, y, w, h, fade(c, tbar_m), sx, sy, sw, sh, r); end
local function tbar(x, y, w, h, frac, col, m)
    tbar_m = m;
    theme.draw(tbar_rect, theme.A, floor(x), floor(y), floor(w + 0.5), floor(h + 0.5), frac, col, tbar_rr); -- Look page style
end

local function icon(e, x, y, size, c)
    local n = F.nI + 1;
    F.nI = n;
    F.IE[n], F.IX[n], F.IY[n], F.IS[n], F.IC[n] = e, floor(x), floor(y), size / e.w, c or 0xFFFFFFFF;
end

-- 5-point star texture (STAR_PX square): white fill, 2 px black outline, 4x4 supersampled edges.
-- Straight alpha (sprite blends SRCALPHA): rgb = fill share of the covered area, a = outline coverage.
local STAR_PX = 32;
local function makeStarTex()
    local res, tex = F.dev:CreateTexture(STAR_PX, STAR_PX, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    if (res ~= ffi.C.S_OK or tex == nil) then return nil; end
    local hr, lr = tex:LockRect(0, nil, 0);
    if (hr ~= ffi.C.S_OK or lr == nil) then tex:Release(); return nil; end
    local okP, pitch = pcall(function () return tonumber(lr.Pitch); end);
    local stride = (okP and pitch ~= nil and pitch > 0) and floor(pitch / 4) or STAR_PX;
    local px = ffi.cast('uint32_t*', lr.pBits);
    local c, ol = STAR_PX / 2, 2.0;
    local ro = c - ol - 0.5;
    local ri = ro * 0.381966; -- regular star: inner / outer radius
    local vx, vy = {}, {};
    for k = 0, 9 do
        local r, a = (k % 2 == 0) and ro or ri, -math.pi / 2 + k * math.pi / 5;
        vx[k + 1], vy[k + 1] = c + r * math.cos(a), c + 0.6 + r * math.sin(a); -- +0.6: centre the star's box
    end
    local function inside(x, y)
        local inS, j = false, 10;
        for i = 1, 10 do
            if ((vy[i] > y) ~= (vy[j] > y)) and (x < (vx[j] - vx[i]) * (y - vy[i]) / (vy[j] - vy[i]) + vx[i]) then inS = not inS; end
            j = i;
        end
        return inS;
    end
    local function near(x, y) -- within ol of an edge
        local j = 10;
        for i = 1, 10 do
            local ex, ey = vx[i] - vx[j], vy[i] - vy[j];
            local t = ((x - vx[j]) * ex + (y - vy[j]) * ey) / (ex * ex + ey * ey);
            t = (t < 0) and 0 or ((t > 1) and 1 or t);
            local dx, dy = x - (vx[j] + t * ex), y - (vy[j] + t * ey);
            if (dx * dx + dy * dy <= ol * ol) then return true; end
            j = i;
        end
        return false;
    end
    for y = 0, STAR_PX - 1 do
        for x = 0, STAR_PX - 1 do
            local f, o = 0, 0;
            for sy = 0, 3 do
                for sx = 0, 3 do
                    local qx, qy = x + (sx + 0.5) / 4, y + (sy + 0.5) / 4;
                    if (inside(qx, qy)) then f, o = f + 1, o + 1; elseif (near(qx, qy)) then o = o + 1; end
                end
            end
            local a = floor(o * 255 / 16 + 0.5);
            local g = (o > 0) and floor(f * 255 / o + 0.5) or 0;
            px[y * stride + x] = a * 0x1000000 + g * 0x10000 + g * 0x100 + g;
        end
    end
    tex:UnlockRect(0);
    return { tex = tex, rect = ffi.new('RECT', { 0, 0, STAR_PX, STAR_PX }), w = STAR_PX };
end

-- Quartermaster chest (STAR_PX square, as the self bar's in modules/bar.lua): lid with round top corners over a body,
-- black outline, a dark seam between them and a dark lock. Same straight alpha as the star.
function RB.makeChestTex()
    local res, tex = F.dev:CreateTexture(STAR_PX, STAR_PX, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    if (res ~= ffi.C.S_OK or tex == nil) then return nil; end
    local hr, lr = tex:LockRect(0, nil, 0);
    if (hr ~= ffi.C.S_OK or lr == nil) then tex:Release(); return nil; end
    local okP, pitch = pcall(function () return tonumber(lr.Pitch); end);
    local stride = (okP and pitch ~= nil and pitch > 0) and floor(pitch / 4) or STAR_PX;
    local px = ffi.cast('uint32_t*', lr.pBits);
    local l, r, top, mid, bot, rt, ol = 3, 29, 6, 14.5, 28, 5.5, 1.75;
    local function inside(x, y, e)
        if (x < l - e or x > r + e or y < top - e or y > bot + e) then return false; end
        if (y < top + rt) then
            local cx = (x < l + rt) and (l + rt) or ((x > r - rt) and (r - rt) or nil);
            if (cx ~= nil) then
                local dx, dy = x - cx, y - (top + rt);
                return dx * dx + dy * dy <= (rt + e) * (rt + e);
            end
        end
        return true;
    end
    local function detail(x, y)
        return math.abs(y - mid) < 1 or (x > 13 and x < 19 and y > mid - 2.5 and y < mid + 4.5);
    end
    for y = 0, STAR_PX - 1 do
        for x = 0, STAR_PX - 1 do
            local f, o = 0, 0;
            for sy = 0, 3 do
                for sx = 0, 3 do
                    local qx, qy = x + (sx + 0.5) / 4, y + (sy + 0.5) / 4;
                    if (inside(qx, qy, 0)) then
                        o = o + 1;
                        if (not detail(qx, qy)) then f = f + 1; end
                    elseif (inside(qx, qy, ol)) then o = o + 1; end
                end
            end
            local a = floor(o * 255 / 16 + 0.5);
            local g = (o > 0) and floor(f * 255 / o + 0.5) or 0;
            px[y * stride + x] = a * 0x1000000 + g * 0x10000 + g * 0x100 + g;
        end
    end
    tex:UnlockRect(0);
    return { tex = tex, rect = ffi.new('RECT', { 0, 0, STAR_PX, STAR_PX }), w = STAR_PX };
end

-- text object: gdifonts object (manual: not in gdifonts' own render list) + cached props.
-- Texture is (re)built by GDI+ inside put() -> cost shows up in tick timing; old texture released explicitly.
local gdi = nil; -- lazy require (in initRenderer)
-- Text texture rebuilds (GDI+ in gdifonts' DLL) run in present(), at most K.rebuilds a frame, oldest change
-- first: in the tick, a low-fi tick could rebuild 60 at once (10-20 ms frames in combat).
local function gdiH(h) return floor(h * S.textScale * 1.3 + 0.5); end -- gdifonts px vs old Ashita sizes
local VC_FIX = 0.6; -- vertical-centering correction (fraction of font px)

local function newText(h)
    local ok, g = pcall(gdi.create_object, gdi, {
        box_height = 0, box_width = 0, font_alignment = gdi.Alignment.Left,
        font_color = 0xFFFFFFFF, font_family = S.font, font_flags = gdi.FontFlags.Bold,
        font_height = gdiH(h or 10), gradient_color = 0, gradient_style = 0,
        outline_color = 0xFF000000, outline_width = 2,
        position_x = 0, position_y = 0, visible = true, text = '',
    }, true);
    if (not ok or g == nil) then -- e.g. CreateFontManager returned NULL ('Interface doesn't exist.')
        gdiFailed = true;
        reportErr('gdifonts', g);
        return nil;
    end
    local o = { g = g, text = '', x = -1000, y = -1000, h = -1, c = 0xFFFFFFFF, fam = S.font, w = 0, hh = 0, on = false, tex = nil, rect = nil };
    F.texts[#F.texts + 1] = o;
    F.budget = F.budget - 1;
    return o;
end

-- Texture builds. A text whose texture exists and changed takes a ticket (refreshTex, in the tick); serveTexts
-- rebuilds the oldest tickets each frame and puts the text back in place, so no text starves whatever the put()
-- order and the old texture stays on screen until then. A failed build keeps the old texture and retries in 1 s
-- (gdifonts clears is_dirty before building). Old textures are released explicitly. First builds (o.tex == nil)
-- run at once: K.fontBudget new objects per tick.
local function buildTex(o)
    local g = o.g;
    o.ticket = nil;
    local old = g.texture;
    g.is_dirty = true;
    crumb.sub('party list: text texture (gdifonts)');
    local tex, r = g:get_texture();
    crumb.back();
    if (tex ~= nil) then
        if (old ~= nil and old ~= tex) then ffi.gc(old, nil); old:Release(); end
        o.tex, o.rect, o.w, o.hh, o.retryAt = tex, r, r.right, r.bottom, nil;
    else
        g.texture, g.is_dirty, o.retryAt = old, true, tickNow + 1000;
    end
end

local function refreshTex(o)
    local g = o.g;
    if (tickNow < (o.retryAt or 0)) then return; end
    if (o.tex == nil) then buildTex(o); return; end
    if (not g.is_dirty) then o.ticket = nil; return; end
    if (o.ticket == nil) then o.ticket = F.ticketNext; F.ticketNext = F.ticketNext + 1; end
end

-- Screen position from what put() was given and the current texture size (again after a deferred rebuild).
local function place(o)
    local x = (o.rx ~= nil) and (o.rx - o.w) or o.lx;
    local y = o.ly;
    if (o.vc) then
        -- gdifonts textures carry extra space under the glyphs: texture-center put glyphs ~0.6 px-size too high
        -- (measured in-game 1.3.4: name 10 px, numbers 8 px above target). Shift down by VC_FIX * font px.
        y = o.cy - o.hh / 2 + VC_FIX * o.px;
    end
    o.x, o.y = floor(x), floor(y);
end

-- Up to n queued rebuilds of texts shown in the last tick, oldest ticket first.
local function serveTexts(n)
    local texts, pass = F.texts, F.pass;
    for _ = 1, n do
        local best = nil;
        for i = 1, #texts do
            local o = texts[i];
            if (o.ticket ~= nil and o.seen == pass and (best == nil or o.ticket < best.ticket)) then best = o; end
        end
        if (best == nil) then return; end
        if (tickNow < (best.retryAt or 0) or not best.g.is_dirty) then
            best.ticket = nil;
        else
            buildTex(best);
            if (best.tex ~= nil) then place(best); end
        end
    end
end

local function textSize(o) return o.w, o.hh; end

local function releaseText(o)
    local g = o.g;
    if (g.texture ~= nil) then
        local old = g.texture;
        g.texture = nil;
        ffi.gc(old, nil);
        old:Release();
    end
    o.tex, o.rect = nil, nil;
end

-- put(R, key, ...): text objects are created on first real use (lazy, budgeted).
-- rightX ~= nil: right-align at rightX. vc: y is the vertical center (measured height).
local function put(R, key, text, x, y, h, color, rightX, vc)
    local o = rawget(R, key);
    if (text == nil or text == '') then
        if (o ~= nil) then o.on = false; end
        return;
    end
    if (o == nil) then
        if (gdiFailed or F.budget <= 0) then return; end -- next tick
        o = newText(h);
        if (o == nil) then return; end
        R[key] = o;
        R.list[#R.list + 1] = o;
    end
    local g = o.g;
    if (o.h ~= h) then o.h = h; g:set_font_height(gdiH(h)); end
    if (o.text ~= text) then o.text = text; g:set_text(text); end
    o.c = color or 0xFFFFFFFF; -- applied as the sprite tint in draw(): no rebuild on colour/fade change
    o.seen = F.pass;
    if (g.is_dirty or o.tex == nil) then refreshTex(o); end
    if (o.tex == nil) then o.on = false; return; end
    o.rx, o.lx, o.ly, o.vc = rightX, x, y, vc;
    if (vc) then o.cy, o.px = y, gdiH(h); end
    place(o);
    o.on = true;
end

-- the main job, right-aligned at rightX in a column maxW wide: a wide one (THF99 in a big font) is drawn a bit smaller
-- instead of sticking out past the list's left edge (dev 12-28). The size is kept per text, size and font: one rebuild.
function RB.putJob(R, h, y, color, rightX, maxW)
    local k = R.jfit;
    if (k == nil or k.t ~= R.mjT or k.h ~= h or k.f ~= S.font or k.ts ~= S.textScale or k.w ~= maxW) then
        k = { t = R.mjT, h = h, f = S.font, ts = S.textScale, w = maxW, use = h };
        R.jfit = k;
    end
    put(R, 'main', R.mjT, 0, y, k.use, color, rightX, true);
    local o = R.main;
    if (o.on and o.w > maxW and k.use == h and h > 6 and not o.g.is_dirty) then
        k.use = math.max(6, math.min(h - 1, floor(h * maxW / o.w)));
        put(R, 'main', R.mjT, 0, y, k.use, color, rightX, true);
    end
end

local NOTEXT = { on = false }; -- inert stand-in for not-yet-created text slots
local TEXT_KEYS = { main = true, sub = true, name = true, hp = true, hpp = true, mp = true, tp = true, dist = true,
                    zone = true, mark = true, l1 = true, l2 = true, l3 = true, sl = true, act = true };
local ROW_MT = { __index = function (_, k) if (TEXT_KEYS[k]) then return NOTEXT; end end };

local function newRow(ally)
    return setmetatable({ ally = ally, list = {} }, ROW_MT);
end

local function getRow(idx)
    local R = F.rows[idx];
    if (R == nil) then R = newRow(idx >= 6); F.rows[idx] = R; end
    return R;
end

local function hideRow(R)
    if (R == nil) then return; end
    for i = 1, #R.list do R.list[i].on = false; end
end

local function hideAll()
    visible = false;
    if (F == nil) then return; end
    for idx = 0, 20 do hideRow(F.rows[idx]); end -- 18 .. 20: the list titles
    F.nR, F.nI, F.nHit, F.nO, F.nBuf = 0, 0, 0, 0, 0;
end

-- Font family and text size (textScale) for existing texts: run on settings load / character
-- switch and by the setup controls. o.h = -1 makes the next put() re-apply gdiH(); set_font_height
-- only marks the text dirty if the pixel size really changed.
local function applyFont()
    if (F == nil) then return; end
    for i = 1, #F.texts do
        local o = F.texts[i];
        o.h = -1;
        if (o.fam ~= S.font) then o.fam = S.font; o.g:set_font_family(S.font); end
    end
end

-- D3DXCreateSprite failure: report once and retry every 5 s; tick() skips layout until it exists.
local function createSprite()
    local sp = ffi.new('ID3DXSprite*[1]');
    if (ffi.C.D3DXCreateSprite(F.dev, sp) == ffi.C.S_OK) then
        F.sprite = ffi.cast('ID3DXSprite*', sp[0]);
        return;
    end
    F.spriteRetry = ashita.time.get_tick64() + 5000;
    if (not F.spriteWarned) then
        F.spriteWarned = true;
        warn('D3DXCreateSprite failed; retrying every 5 s.');
    end
end

local function initRenderer()
    if (gdi == nil and not gdiFailed) then
        local ok, lib = pcall(require, 'libs/gdifonts/include'); -- ffi.load of the DLL + font manager
        if (ok and type(lib) == 'table') then
            gdi = lib;
            gdi:set_auto_render(false); -- we draw the textures ourselves (our copy starts off: no event change mid-frame)
        else
            gdiFailed = true;
            warn('gdifonts failed to load; text disabled: ' .. tostring(lib));
        end
    end
    F = { rows = {}, texts = {}, icons = {}, iconCount = 0, selfNext = 0, budget = K.fontBudget, iconBudget = K.iconBudget,
          ticketNext = 1, spriteRetry = 0, pass = 0,
          RX = {}, RY = {}, RW = {}, RH = {}, RC = {}, nR = 0, RT = {}, RU = {}, RV = {}, discs = {}, caps = {}, parts = {},
          OX = {}, OY = {}, OW = {}, OH = {}, OC = {}, nO = 0,
          IE = {}, IX = {}, IY = {}, IS = {}, IC = {}, nI = 0,
          HX = {}, HY = {}, HW = {}, HH = {}, HN = {}, HS = {}, nHit = 0,
          BX = {}, BY = {}, BS = {}, BI = {}, BK = {}, BM = {}, nBuf = 0 }; -- buff icon hits: x, y, size, id, copy, sid
    F.dev = d3d.get_device();
    F.reAt = { ashita.time.get_tick64() + 3000, ashita.time.get_tick64() + 10000 };
    createSprite();
    -- 1x1 white texture built in code (IDirect3DDevice8::CreateTexture via Ashita d3d8 wrapper)
    local res, tex = F.dev:CreateTexture(1, 1, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED);
    if (res == ffi.C.S_OK and tex ~= nil) then
        local hr, lr = tex:LockRect(0, nil, 0);
        if (hr == ffi.C.S_OK and lr ~= nil) then
            ffi.cast('uint32_t*', lr.pBits)[0] = 0xFFFFFFFF;
            tex:UnlockRect(0);
        end
        F.white = tex;
    end
    F.star = makeStarTex();
    F.chest = RB.makeChestTex();
    F.vpos = ffi.new('D3DXVECTOR2', { 0, 0 });
    F.one  = ffi.new('D3DXVECTOR2', { 1, 1 });
    F.vscl = ffi.new('D3DXVECTOR2', { 1, 1 });
    F.unit = ffi.new('RECT', { 0, 0, 1, 1 });
    seedBuffs();
    rederiveAll();
end

local function destroyRenderer()
    if (F == nil) then return; end
    HB.release();
    for i = 1, #F.texts do releaseText(F.texts[i]); end
    iconsClear();
    if (F.white ~= nil) then F.white:Release(); end
    if (F.star ~= nil) then F.star.tex:Release(); end
    if (F.chest ~= nil) then F.chest.tex:Release(); end
    for _, t in pairs(F.discs) do if (t) then t:Release(); end end
    for _, t in pairs(F.caps) do if (t) then t:Release(); end end
    if (F.sprite ~= nil) then F.sprite:Release(); end
    F = nil;
end

-- Buff icons, 2 lines centered in the row, in READING order (left -> right, line 1 then line 2) so they
-- read like the game's own buff bar. Buffs on the left: each line is right-aligned to the list edge.
-- debuffLine: debuffs (tinted) end line 2, i.e. nearest the bars; overflow buffs come before them.
-- reused line buffers: per line ids, debuff flags, copy no. (k), count; sid = member being laid out (hover hits);
-- nok = no copy numbers (setup fakes)
local LB = { { id = {}, db = {}, k = {}, n = 0 }, { id = {}, db = {}, k = {}, n = 0 }, sid = 0, nok = {} };

local function push(line, id, deb, k)
    local L = LB[line];
    local n = L.n + 1;
    L.n, L.id[n], L.db[n], L.k[n] = n, id, deb, k or 1;
end

local function drawLine(L, ox, y, W, s, bs)
    local ids, debs, ks, n = L.id, L.db, L.k, L.n;
    for j = 1, n do
        local e = getIcon(ids[j]);
        if (e ~= nil) then
            local g = S.buffGap or 6;
            local x = S.buffRight and (ox + (W + g) * s + (j - 1) * bs) or (ox - g * s - (n - j + 1) * bs);
            icon(e, x, y, bs);
            local h = F.nBuf + 1;
            F.nBuf = h;
            F.BX[h], F.BY[h], F.BS[h], F.BI[h], F.BK[h], F.BM[h] = x, y, bs, ids[j], ks[j], LB.sid;
            if (debs[j]) then -- red frame on top of the icon edge (needs no spacing between icons)
                local t, c = math.max(2, floor(2 * s + 0.5)), S.color.debuffBg;
                orect(x, y, bs, t, c); orect(x, y + bs - t, bs, t, c);
                orect(x, y + t, t, bs - 2 * t, c); orect(x + bs - t, y + t, t, bs - 2 * t, c);
            end
        end
    end
end

-- the icons for a row: your own row with Your buffs off keeps only its debuffs
RB.NOB = { b = {}, bk = {} };
function RB.own(d)
    if (d.idx ~= 0 or S.ownBuffs ~= false) then return d.buffs; end
    RB.NOB.d, RB.NOB.dk = d.buffs.d, d.buffs.dk;
    return RB.NOB;
end

-- Under each member (S.buffUnder, dev 12-19: more room than beside the list): the rows grow by RB.under() (P.h / PL.h
-- set each tick, so every place that steps rows by them follows) and the icons fill lines across the row's width,
-- debuffs first. RB.BASE: the rows' own heights.
RB.BASE = { P = 50, PL = 50 };
function RB.under_lines()
    if (S.buffUnder ~= true or not S.showBuffs) then return 0; end
    return math.max(1, math.min(2, floor(tonumber(S.buffUnderLines) or 1)));
end
-- Buffs under each member on 2 lines (dev 12-19): while the member acts, the action shows on the second line in place
-- of its buffs. Returns that line's centre y, else nil (RB.skip2 set for drawUnder).
function RB.actLine(d, oy, baseH, s, cap)
    RB.skip2 = false;
    if (RB.under_lines() ~= 2 or RB.act(d) == nil) then return nil; end
    RB.skip2 = true;
    local bs = math.min(S.buffSize, cap) * s;
    return oy + baseH * s + s + bs * 1.5;
end
function RB.under(cap) local n = RB.under_lines(); return (n > 0) and (n * math.min(S.buffSize, cap) + 2) or 0; end
-- Member frames (S.rowFrames, off by default; dev 12-20: with buffs under each member the rows ran together): a faint
-- plate and a 1 px edge round each member's row, 2 px apart. Drawn first, so the row draws over it.
RB.FRAME = { fill = 0x38000000, edge = 0x30FFFFFF };
function RB.frame(x, y, w, h, s)
    if (S.rowFrames ~= true) then return; end
    local g = math.max(1, floor(s + 0.5));
    rect(x, y + g, w, h - 2 * g, RB.FRAME.fill);
    box(floor(x), floor(y + g), floor(w + 0.5), floor(h - 2 * g + 0.5), RB.FRAME.edge);
end
function RB.drawUnder(list, ox, oy, baseH, W, s, cap, sid)
    local b, d = list.b, list.d;
    local bk, dk = list.bk or LB.nok, list.dk or LB.nok;
    local bs = math.min(S.buffSize, cap) * s;
    local per = math.max(1, floor(W * s / bs));
    local lines = RB.skip2 and 1 or RB.under_lines();
    LB[1].n, LB[2].n, LB.sid = 0, 0, sid or 0;
    local n = 0;
    for i = 1, #d + #b do
        if (n >= per * lines) then break; end
        local deb = i <= #d;
        push((n < per) and 1 or 2, deb and d[i] or b[i - #d], deb, deb and dk[i] or bk[i - #d]);
        n = n + 1;
    end
    local y = oy + baseH * s + s;
    for li = 1, lines do
        local L = LB[li];
        local ids, debs, ks = L.id, L.db, L.k;
        for j = 1, L.n do
            local e = getIcon(ids[j]);
            if (e ~= nil) then
                local x = ox + (j - 1) * bs;
                icon(e, x, y, bs);
                local h = F.nBuf + 1;
                F.nBuf = h;
                F.BX[h], F.BY[h], F.BS[h], F.BI[h], F.BK[h], F.BM[h] = x, y, bs, ids[j], ks[j], LB.sid;
                if (debs[j]) then
                    local t, c = math.max(2, floor(2 * s + 0.5)), S.color.debuffBg;
                    orect(x, y, bs, t, c); orect(x, y + bs - t, bs, t, c);
                    orect(x, y + t, t, bs - 2 * t, c); orect(x + bs - t, y + t, t, bs - 2 * t, c);
                end
            end
        end
        y = y + bs;
    end
end

local function drawBuffs(list, ox, oy, rowH, W, s, cap, sid)
    local b, d = list.b, list.d;
    local bk, dk = list.bk or LB.nok, list.dk or LB.nok;
    local nb, nd = #b, #d;
    if (nb + nd == 0) then return; end
    if (RB.under_lines() > 0) then
        RB.drawUnder(list, ox, oy, (cap == 16) and RB.BASE.PL or RB.BASE.P, W, s, cap, sid);
        return;
    end
    local bs, per = math.min(S.buffSize, cap) * s, S.buffsPerRow;
    LB[1].n, LB[2].n, LB.sid = 0, 0, sid or 0;
    if (nd == 0 or not S.debuffLine) then -- one stream: buffs then debuffs, wrapped over 2 lines
        local n = 0;
        for i = 1, nb + nd do
            if (n >= per * 2) then break; end
            local deb = i > nb;
            push((n < per) and 1 or 2, deb and d[i - nb] or b[i], deb, deb and dk[i - nb] or bk[i]);
            n = n + 1;
        end
    else
        for i = 1, math.min(nb, per) do push(1, b[i], false, bk[i]); end   -- line 1: first buffs
        local nds = math.min(nd, per);
        local room = per - nds;                                     -- line 2: overflow buffs, then debuffs
        if (S.buffRight) then                                       -- (right side: debuffs nearest the list)
            for i = 1, nds do push(2, d[i], true, dk[i]); end
            for i = per + 1, math.min(nb, per + room) do push(2, b[i], false, bk[i]); end
        else
            for i = per + 1, math.min(nb, per + room) do push(2, b[i], false, bk[i]); end
            for i = 1, nds do push(2, d[i], true, dk[i]); end
        end
    end
    local y1 = oy + (rowH * s - 2 * bs - s) / 2;
    drawLine(LB[1], ox, y1, W, s, bs);
    drawLine(LB[2], ox, y1 + bs + s, W, s, bs);
end

local function rangeMult(d)
    if (d.idx == 0 or not S.showDist) then return 1; end
    if (d.dist == nil or d.dist > S.targetRange) then return 0.3; end
    if (d.dist > S.castRange) then return 0.55; end
    return 1;
end

local function cacheTexts(R, d)
    if (R.hpV ~= d.hp) then R.hpV = d.hp; R.hpT = tostring(d.hp); end
    if (R.hppV ~= d.hpp) then R.hppV = d.hpp; R.hppT = d.hpp .. '%'; end
    if (R.mpV ~= d.mp) then R.mpV = d.mp; R.mpT = tostring(d.mp); end
    if (R.tpV ~= d.tp) then R.tpV = d.tp; R.tpT = tostring(d.tp); end
    local mk = d.mj * 1000 + d.ml;
    if (R.mjK ~= mk) then
        R.mjK = mk;
        if (d.mj > 0) then
            R.mjT = R.ally and jobName(d.mj) or (jobName(d.mj) .. ((d.ml > 0) and tostring(d.ml) or ''));
        else
            R.mjT = '';
        end
    end
    local sk = d.sj * 1000 + d.sl;
    if (R.sjK ~= sk) then
        R.sjK = sk;
        R.sjT = (d.sj > 0 and d.sj ~= 23 and d.sl > 0) and (jobName(d.sj) .. tostring(d.sl)) or '';
    end
    if (R.jbMK ~= R.mjK or R.jbSK ~= R.sjK) then
        R.jbMK, R.jbSK = R.mjK, R.sjK;
        R.jbT = (R.sjT ~= '' and not R.ally) and (R.mjT .. '/' .. R.sjT) or R.mjT;
    end
    local q = d.dist and floor(d.dist * 10 + 0.5) or -1;
    if (R.dQ ~= q and (R.dT == nil or tickNow >= (R.dNext or 0))) then
        R.dQ, R.dNext = q, tickNow + 500;
        R.dT = (q >= 0) and ('%.1f'):fmt(q / 10) or '--';
    end
    if (R.nmV ~= d.name) then R.nmV = d.name; R.nmL = d.name:lower(); end
end

-- Action bars (modules/acts.lua + modules/actbar.lua; Target bar > Action bars, off by default; dev 12-18): while a
-- member casts, uses an item or a weapon skill, their name line shows that in place of their name, in the action's
-- colour, with a 2 px fill under it; their name is back a moment after. No added height. Guarded: a missing module
-- leaves the name as it was.
-- Action beside the name (modules/acts.lua; dev 12-18: the name never goes away). Right-aligned on the name
-- line, ending at rightX, with a thin progress fill under it. If it would reach the name or its role icons, the
-- state is dropped first, then the text (the fill stays under the name); the step is kept per label, so the
-- text isn't rebuilt every frame.
function RB.act(d)
    local A, acts = package.loaded['modules/actbar'], package.loaded['modules/acts'];
    if (A == nil or acts == nil or d.sid == nil or d.sid == 0) then return nil; end
    local ok, on = pcall(A.mini, 'party');
    if (not ok or not on) then return nil; end
    local ok2, e = pcall(acts.state, d.sid);
    if (ok2) then return e, acts; end
    return nil;
end
-- low-fi party rows keep a line for the action pop-up between the name and the numbers while party action bars are on
-- under the name (dev 12-18: room for it, so HP / MP / TP never hide); rows stay 50 px, the lines spread out
function RB.room()
    local A = package.loaded['modules/actbar'];
    if (A == nil or A.mini == nil or A.party_below == nil) then return false; end
    local ok, on = pcall(A.mini, 'party');
    return ok and on and A.party_below();
end
function RB.actText(R, d, rightX, cy, h, s, m, belowRight, belowY)
    local e, acts = RB.act(d);
    local A0 = package.loaded['modules/actbar'];
    local o = rawget(R, 'act');
    local ok, n, st;
    if (e ~= nil) then ok, n, st = pcall(acts.label, e); end
    local nm = R.name;
    if (not ok or n == nil or not nm.on or nm.cy == nil) then
        if (o ~= nil) then o.on = false; end
        R.actTxt = nil;
        return;
    end
    -- dev 12-18: just the action and its target ('Haste II > Shaymin'); done / damage / interrupted show only as the
    -- fill (full, red when stopped), so st is left out. Too wide: the target goes first.
    local tg = (e.tgt ~= nil and e.tgt ~= d.sid and A0 ~= nil and A0.name_of ~= nil) and A0.name_of(e.tgt) or nil;
    st = tg and ('> ' .. tg) or nil;
    local full = st and (n .. ' ' .. st) or n;
    if (R.actTxt ~= full) then R.actTxt, R.actStep = full, 1; end
    local c = (e.state == 'stop' and acts.COL.stop) or acts.COL[e.kind] or acts.COL.ws;
    local rgb = c[1] * 0x10000 + c[2] * 0x100 + c[3];
    -- dev 12-18: after it ends, two white blinks, then it fades out over the 3 s it stays (acts.tail)
    local okt, fl, ta = pcall(acts.tail, e, os.clock());
    if (okt) then if (fl == 1) then rgb = 0xFFFFFF; end m = m * (ta or 1); end
    if (m <= 0.01) then if (o ~= nil) then o.on = false; end return; end
    local step = R.actStep or 1;
    local txt = (step == 1 and full) or (step == 2 and st and n) or nil;
    if (step == 2 and txt == nil) then step = 3; R.actStep = 3; end
    local okf, f = pcall(acts.frac, e, os.clock());
    if (not okf) then f = 0; end
    local fh = math.max(2, floor(2 * s + 0.5));
    local A = package.loaded['modules/actbar'];
    if (belowRight ~= nil and (R.forceBelow or (A ~= nil and A.party_below ~= nil and A.party_below()))) then
        -- dev 12-18 in game: a small pop-up just under the name while they act, on a dark plate over the top of
        -- their HP row (the numbers it covers hide meanwhile); nothing moves. Too wide for the row: the state goes.
        local ph = gdiH(h);
        put(R, 'act', txt, nm.x + 3 * s, belowY or (nm.cy + nm.px * 0.5 + 2 * s + ph * 0.5), h, fade(0xFF000000 + rgb, m), nil, true);
        o = rawget(R, 'act');
        if (o == nil or not o.on) then return; end
        if (o.x + (o.w or 0) > belowRight) then o.on = false; R.actStep = step + 1; return; end
        -- dev 12-18 in game: no plate or bar; an outline round the text that fills clockwise from its top left as the
        -- action goes (full when done, red when stopped), on a faint track, like the target bar's Bags button
        local px0, py0, pw, phh = o.x - 3 * s, o.cy - o.px * 0.6, (o.w or 0) + 6 * s, o.px * 1.2 + fh + 1 * s;
        local t = math.max(1, floor(s + 0.5));
        local bx, by, bw, bh = floor(o.x - 3 * s), floor(o.cy - o.px * 0.5 - 2 * s), floor((o.w or 0) + 6 * s), floor(o.px + 4 * s);
        local tc, fc = fade(0x40FFFFFF, m), fade(0xFF000000 + rgb, m);
        orect(bx, by, bw, t, tc); orect(bx + bw - t, by, t, bh, tc); orect(bx, by + bh - t, bw, t, tc); orect(bx, by, t, bh, tc);
        local left = f * 2 * (bw + bh);
        local seg = math.min(left, bw); if (seg >= 1) then orect(bx, by, seg, t, fc); end           -- top, left to right
        left = left - bw; seg = math.min(left, bh); if (seg >= 1) then orect(bx + bw - t, by, t, seg, fc); end  -- right, down
        left = left - bh; seg = math.min(left, bw); if (seg >= 1) then orect(bx + bw - seg, by + bh - t, seg, t, fc); end -- bottom, right to left
        left = left - bw; seg = math.min(left, bh); if (seg >= 1) then orect(bx, by + bh - seg, t, seg, fc); end -- left, up
        for _, k in ipairs(belowY == nil and RB.UNDER or {}) do   -- (its own line: nothing under it)
            local u = rawget(R, k);
            if (u ~= nil and u.on and u.x < px0 + pw and u.x + (u.w or 0) > px0 and u.cy ~= nil
                and u.cy + u.px * 0.5 > py0 and u.cy - u.px * 0.5 < py0 + phh) then u.on = false; end
        end
        return;
    end
    put(R, 'act', txt, 0, cy, h, fade(0xFF000000 + rgb, m), rightX, true);
    o = rawget(R, 'act');
    local left = (R.nameEnd or (nm.x + (nm.w or 0))) + 4 * s;
    if (o ~= nil and o.on and o.x < left) then o.on = false; R.actStep = step + 1; end
    if (o ~= nil and o.on) then
        local w = textSize(o);
        if (w ~= nil and w > 0) then orect(o.x, floor(o.cy + o.px * 0.5), math.max(1, floor(w * f + 0.5)), fh, fade(0xE6000000 + rgb, m)); end
    elseif ((nm.w or 0) > 0) then
        orect(nm.x, floor(nm.cy + nm.px * 0.5), math.max(1, floor(nm.w * f + 0.5)), fh, fade(0xE6000000 + rgb, m));
    end
end
RB.UNDER = { 'hp', 'mp', 'tp', 'l1', 'l2', 'l3', 'dist', 'zone', 'hpp' };

-- leader color: alliance leader > party leader > nil. Flags per XiPackets GP_GROUP_ATTR.
local function leaderColor(d, c)
    local fl = d.flags or 0;
    if (d.sid ~= 0 and (d.sid == c.al or bit.band(fl, 0x08) ~= 0)) then return S.color.aLeader; end
    if (bit.band(fl, 0x04) ~= 0 or (d.sid ~= 0 and (d.sid == c.l1 or d.sid == c.l2 or d.sid == c.l3))) then return S.color.leader; end
    return nil;
end
local function nameColor(d, c) if (S.leaderStar) then return P.ctxt; end return leaderColor(d, c) or P.ctxt; end

-- Role icons right after the name (dev 12-17: icons, not tinted names and a QM box): a gold star for alliance leader,
-- a yellow star for party leader, a chest for quartermaster (green) and alliance quartermaster (gold); the self bar's
-- colours (modules/bar.lua C.SB_ROLE). Drawn sprites (white, black outline, tinted): the bundled gdifonttexture.dll
-- reads text as ANSI, so a U+2605 glyph came out garbled. Flags per XiPackets GP_GROUP_ATTR.
RB.ROLE = { al = 0xFFFFB31A, l = 0xFFFFED4D, aq = 0xFFFFB31A, q = 0xFF4DD959 };
local function leaderStar(R, d, c, m, s)
    local n = R.name;
    R.nameEnd = n.on and (n.x + (n.w or 0)) or nil;   -- where the name and its icons end (RB.actText)
    if (not S.leaderStar or not n.on or n.cy == nil) then return; end
    local fl = d.flags or 0;
    local sz = floor(n.px * 0.8 + 0.5);   -- a little under the name's height (dev 12-17: smaller by default)
    local x = n.x + n.w + 2 * s;
    local lc = leaderColor(d, c);
    if (lc ~= nil and F.star ~= nil) then
        icon(F.star, x, n.cy - sz / 2, sz, fade((lc == S.color.aLeader) and RB.ROLE.al or RB.ROLE.l, m));
        x = x + sz + 1 * s;
    end
    local qc = (bit.band(fl, 0x20) ~= 0) and RB.ROLE.aq or ((bit.band(fl, 0x10) ~= 0) and RB.ROLE.q or nil);
    if (qc ~= nil and F.chest ~= nil) then icon(F.chest, x, n.cy - sz / 2, sz, fade(qc, m)); x = x + sz; end
    R.nameEnd = x;
end

local function qmBorder(o, d)
    if (S.leaderStar) then return; end   -- the chest icon shows it
    local fl = d.flags or 0;
    local col = (bit.band(fl, 0x20) ~= 0) and S.color.aQm or ((bit.band(fl, 0x10) ~= 0) and S.color.qm or nil);
    if (col == nil or not o.on) then return; end
    local w = textSize(o);
    if (w > 0 and o.cy ~= nil) then box(o.x - 2, o.cy - o.px * 0.6, w + 4, o.px * 1.2, col); end -- around glyphs
end

-- sid: the member's server id when a click can target them (in zone, not a setup dummy), else 0
local function addHit(x, y, w, h, nameL, d)
    local n = F.nHit + 1;
    F.nHit = n;
    F.HX[n], F.HY[n], F.HW[n], F.HH[n], F.HN[n] = x, y, w, h, nameL;
    F.HS[n] = (d.inZone and not setup) and d.sid or 0;
end

-- dark plate behind an in-bar number (clamped to the bar's right edge)
local function plate(R, key, y, h, maxX, s)
    local o = rawget(R, key);
    if (o == nil or not o.on or o.w <= 0) then return; end
    local x = o.x - 1 * s;
    local w = math.min(o.w + 2 * s, maxX - x);
    rect(x, y, w, h, S.color.plate);
end

-- TP flash (Party list > Show > TP flash): as a member's TP reaches a new 1000 (1000, 2000, 3000) the TP bar pulses
-- for 3 / 4 / 5 s, brighter and wider at each step (3000 the largest), fading out. The step is kept per row; a row that
-- shows a new member (or shows for the first time) takes it quietly, so loading or zoning flashes nothing.
-- gl: glow scale (1 party, 0.5 the thin alliance bar).
function RB.tpFlash(R, d, x, y, w, h, s, m, gl)
    local tier = (d.tp >= 3000) and 3 or floor(d.tp / 1000);
    if (R.tfSid ~= d.sid) then R.tfSid, R.tfTier, R.tfT = d.sid, tier, nil; return; end
    if (S.tpFlash and tier > (R.tfTier or 0)) then R.tfT, R.tfK = tickNow, tier; end
    -- spent (dev 12-16): down from 1000+ to a lower 1000 (a weapon skill, or TP lost): red, 2 s, k = 0
    if (S.tpFlash and S.tpSpentFlash ~= false and tier < (R.tfTier or 0)) then R.tfT, R.tfK = tickNow, 0; end
    R.tfTier = tier;
    if (R.tfT == nil) then return; end
    local k = R.tfK;
    local dur = (k == 0) and 2000 or (2000 + 1000 * k); -- ms: spent 2 s; 3 / 4 / 5 s
    local e = tickNow - R.tfT;
    if (e >= dur or not S.tpFlash) then R.tfT = nil; return; end
    -- pulses every 0.6 s (bright at the start of each), under an envelope that fades out over the last half
    local a = (0.5 + 0.5 * math.cos(e * (2 * math.pi / 600))) * math.min(1, 2 * (1 - e / dur));
    a = a * ((k == 0) and 0.55 or (0.30 + 0.12 * k)); -- peak alpha 0.42 / 0.54 / 0.66, spent 0.55
    local g = math.max(0, floor((k - 1) * s * gl + 0.5)); -- reaches 0 / 1 / 2 px past the bar
    -- its colour (TP flash colour: theme.opt_rgb; white unless set; spent: red), ARGB
    local cr, cg, cb = theme.opt_rgb(S, 'tpFlashCol');
    local rgb = (k == 0) and 0xFF3333 or ((cr ~= nil) and (cr * 0x10000 + cg * 0x100 + cb) or 0xFFFFFF);
    local c = fade(floor(a * 255) * 0x1000000 + rgb, m);
    x, y, w, h = floor(x) - g, floor(y) - g, floor(w + 0.5) + 2 * g, floor(h + 0.5) + 2 * g;
    local r = theme.bar_round; -- rounded bars (Look page > Bar look > Rounding): the flash rounds with them
    if (r ~= nil and r > 0 and not theme.frame) then rrect(x, y, w, h, c, x, y, w, h, r + g); else rect(x, y, w, h, c); end
end

-- Party A / B / C title (S.titles) at the list's top-left; text slots in F.rows[18 .. 20]
function RB.title(li, L, s, on)
    local R = F.rows[18 + li];
    if (R == nil) then R = newRow(true); F.rows[18 + li] = R; end
    if (not on) then hideRow(R); return; end
    put(R, 'name', RB.TITLES[li], L.x, L.y + P.th * s / 2, fsz(10, s), 0xFFB8B8B8, nil, true);
end
RB.TITLES = { [0] = 'Party A', 'Party B', 'Party C' };

local function lofiOff(R)
    R.mark.on, R.l1.on, R.l2.on, R.l3.on, R.sl.on = false, false, false, false, false;
    if (R.hpp ~= nil) then R.hpp.on = false; end
end

-- full party row (46 px):
--   MNK99  Arin
--   WAR55  [5114 ========== HP ==========]
--     1.3  [415 ==== MP ====] [3000 === TP ===]   (all bars 13 px, numbers left, outline 2)
local function layParty(R, d, ox, oy, s, sel, sub, c)
    local bw, W, C = S.barW, pW(), S.color;
    local m = rangeMult(d);
    cacheTexts(R, d);
    lofiOff(R);
    RB.frame(ox - 3 * s, oy - s, (W + 6) * s, P.h * s, s);
    rowMark(ox - 2 * s, oy - s, (W + 4) * s, P.h * s, s, sel, sub);

    local jx, nx = ox + P.jw * s, ox + P.x0 * s;
    local hy, my = oy + 17 * s, oy + 33 * s;  -- HP bar 13 px, MP|TP bars 13 px (readable text)
    RB.putJob(R, fsz(12, s), oy + 8 * s, jobArgb(d.mj, P.ctxt), jx, (P.jw + 2) * s);
    put(R, 'sub',  R.sjT, 0, hy + 6 * s, fsz(10, s), jobArgb(d.sj, 0xFFA8A8A8), jx, true);
    put(R, 'name', d.name, nx, oy + 8 * s, fsz(12, s), fade(nameColor(d, c), m), nil, true);
    qmBorder(R.name, d);
    leaderStar(R, d, c, m, s);

    if (d.inZone) then
        local half = (bw - 4) / 2;
        local tx = nx + (half + 4) * s;
        tbar(nx, hy, bw * s, 13 * s, d.hpp / 100, theme.HP_ARGB[lutPct(d.hpp)], m);
        tbar(nx, my, half * s, 13 * s, d.mpp / 100, theme.A.MP, m);
        tbar(tx, my, half * s, 13 * s, math.min(d.tp, 3000) / 3000, theme.tp_argb(d.tp), m);
        RB.tpFlash(R, d, tx, my, half * s, 13 * s, s, m, 1);
        rect(tx + half * s / 3, my, 1, 13 * s, theme.A.TICK);     -- 1000 tick
        rect(tx + half * s * 2 / 3, my, 1, 13 * s, theme.A.TICK); -- 2000 tick
        -- numbers: colored per bar (HP by %, MP light blue, TP white/green/gold) on a dark plate so they
        -- stay readable on any fill color; plate is drawn after the fills (rect order = insertion order)
        put(R, 'hp', R.hpT, nx + 3 * s, hy + 6.5 * s, fsz(10, s), hpColor(d.hpp), nil, true);
        put(R, 'mp', R.mpT, nx + 3 * s, my + 6.5 * s, fsz(10, s), C.mpText, nil, true);
        put(R, 'tp', R.tpT, tx + 3 * s, my + 6.5 * s, fsz(10, s), tpColor(d.tp), nil, true);
        plate(R, 'hp', hy, 13 * s, nx + bw * s, s);
        plate(R, 'mp', my, 13 * s, nx + half * s, s);
        plate(R, 'tp', my, 13 * s, tx + half * s, s);
        if (S.showDist and d.idx ~= 0) then
            -- left column, 3rd line (under sub job)
            put(R, 'dist', R.dT, 0, my + 6.5 * s, fsz(10, s), distColor(d.dist), jx, true);
        else
            R.dist.on = false;
        end
        R.zone.on = false;
    else
        R.hp.on, R.mp.on, R.tp.on, R.dist.on = false, false, false, false;
        put(R, 'zone', d.zoneName or zoneName(d.zone), nx, hy + 6 * s, fsz(10, s), 0xFF909090, nil, true);
    end

    local ay = RB.actLine(d, oy, RB.BASE.P, s, 32);
    if (S.showBuffs and d.inZone and d.buffs ~= nil) then drawBuffs(RB.own(d), ox, oy, P.h, W, s, 32, d.sid); end
    if (ay ~= nil) then R.forceBelow = true; RB.actText(R, d, ox + W * s, ay, fsz(10, s), s, m, ox + W * s, ay);
    else R.forceBelow = nil; RB.actText(R, d, nx + bw * s, oy + 8 * s, fsz(10, s), s, m, nx + bw * s); end
    addHit(ox, oy, W * s, P.h * s, R.nmL, d);
end

-- full alliance row (26 px): NIN  Name  2544 / HP bar / TP bar
local function layAlly(R, d, ox, oy, s, sel, sub, c)
    local bw, W = aBW(), aW();
    local m = rangeMult(d);
    cacheTexts(R, d);
    lofiOff(R);
    R.tp.on = false;
    rowMark(ox - 2 * s, oy - s, (W + 4) * s, A.h * s, s, sel, sub);

    local nx, cy = ox + A.x0 * s, oy + 7 * s;
    RB.putJob(R, fsz(10, s), cy, jobArgb(d.mj, P.ctxt), ox + A.jw * s, (A.jw + 2) * s);
    put(R, 'name', d.name, nx, cy, fsz(10, s), fade(nameColor(d, c), m), nil, true);
    qmBorder(R.name, d);
    leaderStar(R, d, c, m, s);
    if (d.inZone) then
        tbar(nx, oy + 15 * s, bw * s, 5 * s, d.hpp / 100, theme.HP_ARGB[lutPct(d.hpp)], m);
        tbar(nx, oy + 21 * s, bw * s, 3 * s, math.min(d.tp, 3000) / 3000, theme.tp_argb(d.tp), m);
        RB.tpFlash(R, d, nx, oy + 21 * s, bw * s, 3 * s, s, m, 0.5);
        put(R, 'hp', R.hpT, 0, cy, fsz(10, s), hpColor(d.hpp), nx + bw * s, true);
        R.zone.on = false;
    else
        R.hp.on = false;
        put(R, 'zone', d.zoneName or zoneName(d.zone), nx, oy + 19 * s, fsz(9, s), 0xFF909090, nil, true);
    end
    RB.actText(R, d, (R.hp.on and R.hp.x or (nx + bw * s)) - 6 * s, cy, fsz(9, s), s, m, nx + bw * s);
    addHit(ox, oy, W * s, A.h * s, R.nmL, d);
end

-- low-fi name color: alliance leader > party leader > QM green > white (no boxes/bars)
local function lofiNameColor(d, c)
    if (S.leaderStar) then return P.ctxt; end   -- icons show the roles
    local col = nameColor(d, c);
    if (col ~= P.ctxt) then return col; end
    local fl = d.flags or 0;
    if (bit.band(fl, 0x30) ~= 0) then return S.color.qm; end
    return col;
end

-- low-fi selected / sub-target member: the row gets full mode's fill (rowMark: light fill; sub-target blue fill +
-- frame) and a '>' right-aligned to rightX, the gap left of the name (gold; sub-target in the sub frame blue).
local LO_MARK_SEL = 0xFFFFD040;
local function lofiMark(R, sel, sub, rightX, cy, h)
    if (sel) then put(R, 'mark', '>', 0, cy, h, LO_MARK_SEL, rightX, true);
    elseif (sub) then put(R, 'mark', '>', 0, cy, h, S.color.subFrame, rightX, true);
    else R.mark.on = false; end
end

local LBL = 0xFF8C8C8C; -- label grey

-- grey label hugging the left side of an existing number text
local function putLbl(R, key, text, numKey, cy, f, s)
    local n = rawget(R, numKey);
    if (n == nil or not n.on) then put(R, key, nil); return; end
    put(R, key, text, 0, cy, f, LBL, n.x - 4 * s, true);
end

-- low-fi party row (40 px, labeled, no bars; the selected / sub-target row gets a fill, rowMark):
--   > Arin                 MNK99/WAR55
--     HP  5114   MP  415   TP 3000    0.3
-- HP number colored by HP%, TP cyan at 1000+, distance orange past cast range.
local function layPartyLo(R, d, ox, oy, s, sel, sub, c)
    cacheTexts(R, d);
    R.hpp.on = false;
    local f9, f10, f11, f12 = fsz(9, s), fsz(10, s), fsz(11, s), fsz(12, s);
    local cy1, cy2 = oy + 14 * s, oy + 33 * s;   -- (+5: the 40 px of text centred in the 50 px row)
    local room = RB.room();
    if (room) then cy1, cy2 = oy + 11 * s, oy + 40 * s; end   -- the action's line between them (RB.room)
    RB.frame(ox - 3 * s, oy - s, (PL.w + 6) * s, PL.h * s, s);
    rowMark(ox - 2 * s, oy - s, (PL.w + 4) * s, PL.h * s, s, sel, sub);
    lofiMark(R, sel, sub, ox + 13 * s, cy1, fsz(16, s));
    put(R, 'name', d.name, ox + 14 * s, cy1, f12, fade(lofiNameColor(d, c), rangeMult(d)), nil, true);
    leaderStar(R, d, c, rangeMult(d), s);
    if (S.jobColors) then -- MNK99 / WAR55 as three texts (right to left): sub, grey slash, main
        local rx = ox + PL.w * s;
        put(R, 'sub', R.sjT, 0, cy1, f10, jobArgb(d.sj, 0xFFA8A8A8), rx, true);
        if (R.sub.on) then
            put(R, 'sl', '/', 0, cy1, f10, 0xFF8C8C8C, R.sub.x, true);
            if (R.sl.on) then rx = R.sl.x; end
        else
            R.sl.on = false;
        end
        put(R, 'main', R.mjT, 0, cy1, f10, jobArgb(d.mj, 0xFFA8A8A8), rx, true);
    else
        R.sub.on, R.sl.on = false, false;
        put(R, 'main', R.jbT, 0, cy1, f10, 0xFFA8A8A8, ox + PL.w * s, true);
    end
    local arx = (R.main.on and R.main.x or (ox + PL.w * s)) - 6 * s;
    if (d.inZone) then
        -- numbers right-aligned in fixed columns; each label hugs its number
        put(R, 'hp', R.hpT, 0, cy2, f11, HP_TXT_LUT[lutPct(d.hpp)], ox + 64 * s, true);
        put(R, 'mp', R.mpT, 0, cy2, f11, LO_MP, ox + 128 * s, true);
        put(R, 'tp', R.tpT, 0, cy2, f11, tpColorLo(d.tp), ox + 192 * s, true);
        putLbl(R, 'l1', 'HP', 'hp', cy2, f9, s);
        putLbl(R, 'l2', 'MP', 'mp', cy2, f9, s);
        putLbl(R, 'l3', 'TP', 'tp', cy2, f9, s);
        if (S.showDist and d.idx ~= 0) then
            put(R, 'dist', R.dT, 0, cy2, f10, distColor(d.dist), ox + PL.w * s, true);
        else
            R.dist.on = false;
        end
        R.zone.on = false;
    else
        R.l1.on, R.l2.on, R.l3.on = false, false, false;
        R.hp.on, R.mp.on, R.tp.on, R.dist.on = false, false, false, false;
        put(R, 'zone', d.zoneName or zoneName(d.zone), ox + 14 * s, cy2, f10, 0xFF909090, nil, true);
    end
    local ay = RB.actLine(d, oy, RB.BASE.PL, s, 16);
    if (S.showBuffs and d.inZone and d.buffs ~= nil) then drawBuffs(RB.own(d), ox, oy, PL.h, PL.w, s, 16, d.sid); end
    if (ay ~= nil) then R.forceBelow = true; RB.actText(R, d, ox + PL.w * s, ay, f10, s, rangeMult(d), ox + PL.w * s, ay);
    else
        R.forceBelow = nil;
        RB.actText(R, d, arx, cy1, room and f9 or f10, s, rangeMult(d), ox + PL.w * s, room and (oy + 24 * s) or nil);
    end
    addHit(ox, oy, PL.w * s, PL.h * s, R.nmL, d);
end

-- low-fi alliance row (26 px, 18 of text):  NIN  Name        HP 2544  TP 1956
local function layAllyLo(R, d, ox, oy, s, sel, sub, c)
    cacheTexts(R, d);
    R.l2.on = false;
    local f9, f10 = fsz(9, s), fsz(10, s);
    local cy = oy + 12 * s;   -- (+4: the 18 px of text centred in the 26 px row)
    rowMark(ox - 2 * s, oy - s, (AL.w + 4) * s, AL.h * s, s, sel, sub);
    lofiMark(R, sel, sub, ox + 9 * s, cy, fsz(13, s));
    put(R, 'main', R.mjT, ox + 10 * s, cy, f10, jobArgb(d.mj, 0xFFA8A8A8), nil, true);
    put(R, 'name', d.name, ox + 40 * s, cy, f10, fade(lofiNameColor(d, c), rangeMult(d)), nil, true);
    leaderStar(R, d, c, rangeMult(d), s);
    if (d.inZone) then
        put(R, 'hp', R.hpT, 0, cy, f10, HP_TXT_LUT[lutPct(d.hpp)], ox + 196 * s, true);
        put(R, 'tp', R.tpT, 0, cy, f10, tpColorLo(d.tp), ox + AL.w * s, true);
        putLbl(R, 'l1', 'HP', 'hp', cy, f9, s);
        putLbl(R, 'l3', 'TP', 'tp', cy, f9, s);
        R.zone.on = false;
    else
        R.l1.on, R.l3.on, R.hp.on, R.tp.on = false, false, false, false;
        put(R, 'zone', d.zoneName or zoneName(d.zone), 0, cy, f10, 0xFF909090, ox + AL.w * s, true);
    end
    local arx = (R.l1.on and R.l1.x) or (R.hp.on and R.hp.x) or (R.zone.on and R.zone.x) or (ox + AL.w * s);
    RB.actText(R, d, arx - 6 * s, cy, f9, s, rangeMult(d));
    addHit(ox, oy, AL.w * s, AL.h * s, R.nmL, d);
end

-- List plate (Look page > Panels: Own colour / Border): reserved before a list's rows so it draws under them
-- (rects draw in insertion order), filled once the row count is known. 5 slots: plate + 4 border edges.
local function plateReserve()
    local i = F.nR;
    for j = i + 1, i + 5 do F.RX[j], F.RY[j], F.RW[j], F.RH[j], F.RC[j], F.RT[j] = 0, 0, 0, 0, 0, false; end
    F.nR = i + 5;
    return i;
end
local function plateSet(j, x, y, w, h, c)
    F.RX[j], F.RY[j], F.RW[j], F.RH[j], F.RC[j] = floor(x), floor(y), floor(w + 0.5), floor(h + 0.5), c;
end
local function plateFill(i, x, y, w, h)
    -- Look > Panels > Apply to > Party list off: no plate (dev 12-19: a border showed with it off)
    if (theme.panel_fx == nil or theme.panel_fx.party ~= true) then return; end
    local bg = theme.panel_bg_argb;
    if (bg ~= nil) then
        if (theme.panel_style == 'clear') then bg = theme.scale_alpha(bg, 0.45); end
        plateSet(i + 1, x, y, w, h, theme.scale_alpha(bg, theme.panel_alpha));
    end
    local bc = theme.panel_border_argb;
    if (bc ~= nil) then
        local t = theme.panel_border_w;
        plateSet(i + 2, x, y, w, t, bc);
        plateSet(i + 3, x, y + h - t, w, t, bc);
        plateSet(i + 4, x, y + t, t, h - 2 * t, bc);
        plateSet(i + 5, x + w - t, y + t, t, h - 2 * t, bc);
    end
end

-- After MeebUI loads (a new version reloaded included), texts built in the first seconds can come out blank and stay
-- so until a font change rebuilds them all (dev 12-14: gone after reloading MeebUI, back on picking a font). Cause
-- inside the gdifonts DLL not found; the same full rebuild a font change does runs on its own 3 s and 10 s after the
-- renderer starts (a few textures a frame, serveTexts).
local function settleTexts()
    local at = F.reAt;
    if (at == nil or tickNow < at[1]) then return; end
    table.remove(at, 1);
    if (#at == 0) then F.reAt = nil; end
    for i = 1, #F.texts do
        local o = F.texts[i];
        if (o.tex ~= nil) then o.g.is_dirty = true; o.retryAt = nil; end
    end
end

-- crash marker names for each part of a tick (report 35, 12-18: an unload during the tick, part unknown)
K.cr = { read = {}, lay = {} };   -- (in K: the file is at Lua's 200-locals limit)
for i = 0, 17 do
    K.cr.read[i] = ('party list: member %d read'):format(i);
    K.cr.lay[i] = ('party list: member %d layout'):format(i);
end

local function fullTick(party, c)
    crumb.step('party list: icon trim');
    settleTexts();
    F.nR, F.nI, F.nHit, F.nO, F.nBuf = 0, 0, 0, 0, 0;
    F.budget, F.iconBudget = K.fontBudget, K.iconBudget;
    F.pass = F.pass + 1;
    P.h, PL.h = RB.BASE.P + RB.under(32), RB.BASE.PL + RB.under(16);   -- taller rows with buffs under them
    RB.sized = true;
    RB.tops(party); -- where each list starts (stacked alliances: right above the rows shown below them)
    iconsTrim(); -- nothing queued yet this tick
    local entity = S.showDist and mm:GetEntity() or nil;
    if (S.showBuffs and not setup) then
        local now = ashita.time.get_tick64();
        if (now >= F.selfNext) then -- GetBuffs() builds a new table: cap rate
            F.selfNext = now + (S.lowfi and 1000 or 250);
            crumb.step('party list: own buffs');
            updateSelfBuffs();
        end
    end
    for li = 0, 2 do
        local L = S[listKeys[li]];
        local s = L.scale * theme.ui_scale;
        -- your own row hidden: the list starts a row lower, so the others stay where they were (bottom kept, dev 12-16);
        -- stacked alliances: RB.tops
        if (RB.top[li] ~= L.y) then
            local sh = RB.shL[li];
            sh.x, sh.y, sh.scale = L.x, RB.top[li], L.scale;
            L = sh;
        end
        local n = 0;
        local enabled = (li == 0) or not S.hideAlliance;
        local pi = (enabled and theme.panel_fx.party and (theme.panel_bg_argb ~= nil or theme.panel_border_argb ~= nil))
            and plateReserve() or nil;
        local ty = S.titles and P.th * s or 0; -- rows start under the title strip
        for k = 0, 5 do
            local idx = li * 6 + k;
            if (enabled and (setup or party:GetMemberIsActive(idx) ~= 0) and not (idx == 0 and S.hideSelf and not setup)) then
                local d;
                if (setup) then
                    d = fakes[idx];
                else
                    crumb.step(K.cr.read[idx]);
                    readMember(party, idx, c.myZone, entity);
                    d = D;
                    if (idx == 0) then d.buffs = selfShown; elseif (idx < 6) then d.buffs = shownBuffs[d.sid]; end
                    if (idx > 0 and idx < 6 and not d.inZone) then BT.away(d.sid, tickNow / 1000); end
                end
                local sel = d.tidx ~= 0 and d.tidx == c.tMain;
                local sub = (c.stIdx == idx) or (d.tidx ~= 0 and d.tidx == c.tSub);
                local R = getRow(idx);
                crumb.step(K.cr.lay[idx]);
                if (S.lowfi) then
                    if (li == 0) then layPartyLo(R, d, L.x, L.y + ty + n * PL.h * s, s, sel, sub, c);
                    else layAllyLo(R, d, L.x, L.y + ty + n * AL.h * s, s, sel, sub, c); end
                elseif (li == 0) then
                    layParty(R, d, L.x, L.y + ty + n * P.h * s, s, sel, sub, c);
                else
                    layAlly(R, d, L.x, L.y + ty + n * A.h * s, s, sel, sub, c);
                end
                n = n + 1;
            else
                hideRow(F.rows[idx]);
            end
        end
        if (pi ~= nil and n > 0) then
            -- the rows' own marks span x - 2 .. w + 4; the plate sits 2 px outside them
            local rw, rh;
            if (S.lowfi) then
                rw, rh = (li == 0) and PL.w or AL.w, (li == 0) and PL.h or AL.h;
            else
                rw, rh = (li == 0) and pW() or aW(), (li == 0) and P.h or A.h;
            end
            local rows = S.fixedRows and ((li == 0) and RB.num[0] or 6) or n; -- Fixed size: the panel keeps 6 rows' height
            crumb.step('party list: panel plate');
            plateFill(pi, L.x - 4 * s, L.y - 3 * s, (rw + 8) * s, rows * rh * s + ty + 4 * s);
        end
        crumb.step('party list: title');
        RB.title(li, L, s, S.titles and n > 0);
    end
end

local function drawBody(sp)
    local vpos, vscl = F.vpos, F.vscl;
    if (F.white ~= nil) then
        local RX, RY, RW, RH, RC, white, unit = F.RX, F.RY, F.RW, F.RH, F.RC, F.white, F.unit;
        local RT, RU, RV, parts, one = F.RT, F.RU, F.RV, F.parts, F.one;
        for i = 1, F.nR do
            vpos.x, vpos.y = RX[i], RY[i];
            local t = RT[i];
            if (t) then -- part of a texture at 1:1 (a rounded bar's corner)
                local u, v, w, h = RU[i], RV[i], RW[i], RH[i];
                local key = u + 32 * (v + 64 * (w + 32 * h)); -- u, w < 32; v, h <= 64 (the cap texture)
                local part = parts[key];
                if (part == nil) then
                    part = ffi.new('RECT', { u, v, u + w, v + h });
                    parts[key] = part;
                end
                sp:Draw(t, part, one, nil, 0.0, vpos, RC[i]);
            else
                vscl.x, vscl.y = RW[i], RH[i];
                sp:Draw(white, unit, vscl, nil, 0.0, vpos, RC[i]);
            end
        end
    end
    local IE, IX, IY, IS, IC = F.IE, F.IX, F.IY, F.IS, F.IC;
    for i = 1, F.nI do
        local e = IE[i];
        vpos.x, vpos.y = IX[i], IY[i];
        vscl.x, vscl.y = IS[i], IS[i];
        sp:Draw(e.tex, e.rect, vscl, nil, 0.0, vpos, IC[i]);
    end
    if (F.white ~= nil) then
        local OX, OY, OW, OH, OC, white, unit = F.OX, F.OY, F.OW, F.OH, F.OC, F.white, F.unit;
        for i = 1, F.nO do
            vpos.x, vpos.y = OX[i], OY[i];
            vscl.x, vscl.y = OW[i], OH[i];
            sp:Draw(white, unit, vscl, nil, 0.0, vpos, OC[i]);
        end
    end
    local texts, one = F.texts, F.one;
    for i = 1, #texts do
        local o = texts[i];
        if (o.on and o.tex ~= nil) then
            vpos.x, vpos.y = o.x, o.y;
            sp:Draw(o.tex, o.rect, one, nil, 0.0, vpos, o.c); -- white glyphs x tint; black outline stays black
        end
    end
end

-- End() always runs, so an error mid-pass cannot leave the sprite begun.
local function draw()
    local sp = F.sprite;
    if (sp == nil) then return; end
    sp:Begin();
    local ok, err = xpcall(drawBody, debug.traceback, sp);
    sp:End();
    if (not ok) then reportErr('draw', err); end
end

-- Queued text rebuilds (a few a frame), then the sprite pass: the frame's draw time includes both.
local function drawFrame()
    if (not gdiFailed) then
        local ok, err = xpcall(serveTexts, debug.traceback, K.rebuilds);
        if (not ok) then reportErr('text', err); end
    end
    draw();
end

RB.HBC = { size = function (px) return gdiH(fsz(px, boxScale())); end }; -- the hover boxes' texts (modules/hoverbox.lua)
local function hoverTip()
    if (F == nil) then return; end
    HB.tick();
    local mx, my = ui.mouse_x, ui.mouse_y;
    local c = RB.HBC;
    c.gdi, c.font, c.px = (not gdiFailed) and gdi or nil, S.font, RB.HBC.size;
    HB.set(c);
    if (buffTipsOn()) then
        for i = 1, F.nBuf do
            local x, y, bs = F.BX[i], F.BY[i], F.BS[i];
            if (mx >= x and mx < x + bs and my >= y and my < y + bs) then
                local on = nil; -- the row it belongs to (the party's are the first hits)
                for k = 1, F.nHit do
                    if (y + bs / 2 >= F.HY[k] and y + bs / 2 < F.HY[k] + F.HH[k]) then on = k; break; end
                end
                drawBuffTip(F.BI[i], F.BM[i], F.BK[i], ashita.time.get_tick64() / 1000, i, on);
                return;
            end
        end
    end
    if (hoverOn()) then
        for i = 1, F.nHit do
            local x, y = F.HX[i], F.HY[i];
            if (mx >= x and mx < x + F.HW[i] and my >= y and my < y + F.HH[i]) then
                local e = crew.data[F.HN[i]];
                if (e ~= nil) then drawCrewTip(e, ashita.time.get_tick64() / 1000, i); return; end
                break;
            end
        end
    end
    HB.stop();
end

-- Click to target (Party list > Show): over an in-zone member's row an invisible ImGui button takes the left click
-- (so the game does not get it) and targets them by server id, the way XIUI's party list does
-- ('/target <server id>'). The window sits behind every other ImGui window (NoBringToFrontOnFocus puts it at the
-- back), so settings or other MeebUI windows over the list keep their clicks. Off in setup and Move windows.
RB.CPOS, RB.CSIZE, RB.ZERO = { 0, 0 }, { 0, 0 }, { 0, 0 };
RB.CFLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoMove,
    ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBringToFrontOnFocus);
function RB.clickTarget()
    if (not S.clickTarget or setup or hilite.snap.all or F == nil) then return; end
    local mx, my = ui.mouse_x, ui.mouse_y;
    for i = 1, F.nHit do
        local x, y, w, h = F.HX[i], F.HY[i], F.HW[i], F.HH[i];
        if (mx >= x and mx < x + w and my >= y and my < y + h) then
            local sid = F.HS[i];
            if (sid == nil or sid == 0) then return; end
            RB.CPOS[1], RB.CPOS[2], RB.CSIZE[1], RB.CSIZE[2] = x, y, w, h;
            imgui.SetNextWindowPos(RB.CPOS, ImGuiCond_Always);
            imgui.SetNextWindowSize(RB.CSIZE, ImGuiCond_Always);
            imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, RB.ZERO);
            if (imgui.Begin('##meebui_pl_click', true, RB.CFLAGS)) then
                if (imgui.InvisibleButton('##pl_ct', RB.CSIZE)) then
                    AshitaCore:GetChatManager():QueueCommand(-1, '/target ' .. tostring(sid));
                end
            end
            imgui.End();
            imgui.PopStyleVar(1);
            return;
        end
    end
end

-------------------------------------------------------------------------------
-- tick
-------------------------------------------------------------------------------
local ctx = {};
local function tick()
    tickNow = ashita.time.get_tick64();
    RB.textCols();
    crewTick(tickNow / 1000);
    local party, player = mm:GetParty(), mm:GetPlayer();
    local show = setup or (player:GetLoginStatus() == 2 and player:GetMainJob() ~= 0
                 and party:GetMemberIsActive(0) ~= 0 and not zoning
                 and tickNow >= zoneHold and AshitaCore:GetFontManager():GetVisible());
    if (show and not setup) then
        if (S.hideCutscene and uiBlocked()) then show = false;
        elseif (S.hideSolo and not anyOtherActive(party)) then show = false; end
    end
    if (not show) then hideAll(); return; end
    if (F == nil) then crumb.step('party list: renderer init (gdifonts DLL)'); initRenderer(); end
    if (F.sprite == nil) then
        if (tickNow >= F.spriteRetry) then crumb.step('party list: sprite create'); createSprite(); end
        if (F.sprite == nil) then hideAll(); return; end
    end
    visible = true;

    crumb.step('party list: update (party / target reads)');
    ctx.myZone = party:GetMemberZone(0);
    ctx.tMain, ctx.tSub, ctx.stIdx = getTargets();
    crumb.step('party list: update (alliance leaders)');
    ctx.l1 = party:GetAlliancePartyLeaderServerId1();
    ctx.l2 = party:GetAlliancePartyLeaderServerId2();
    ctx.l3 = party:GetAlliancePartyLeaderServerId3();
    ctx.al = party:GetAllianceLeaderServerId();
    if (setup) then
        ctx.tMain, ctx.tSub, ctx.stIdx, ctx.l1, ctx.l2, ctx.l3, ctx.al = 2, 3, nil, 0, 0, 0, 0;
        local fe = crew.data['member2'];
        if (fe ~= nil) then fe.t = ashita.time.get_tick64() / 1000; end
    end
    fullTick(party, ctx);
end

local function safeTick()
    local ok, err = xpcall(tick, debug.traceback);
    if (not ok) then reportErr('tick', err); hideAll(); end
end

-------------------------------------------------------------------------------
-- setup / config (/meebui or /mui)
-------------------------------------------------------------------------------
local dragInit  = {};
local fontBuf   = { '' };

local function screenSize()
    local w = (scaling.window.w > 0) and scaling.window.w or 1920;
    local h = (scaling.window.h > 0) and scaling.window.h or 1080;
    return w, h;
end

local function listSize(li)
    local s = S[listKeys[li]].scale * theme.ui_scale;
    local ty = S.titles and P.th * s or 0; -- the Party A / B / C strip
    if (S.lowfi) then
        if (li == 0) then return PL.w * s, PL.h * 6 * s + ty; end
        return AL.w * s, AL.h * 6 * s + ty;
    end
    if (li == 0) then return pW() * s, P.h * 6 * s + ty; end
    return aW() * s, A.h * 6 * s + ty;
end

-- alliance1 above party (right edges aligned), alliance2 left of alliance1
local function snapLists()
    local p, a1, a2 = S.party, S.alliance1, S.alliance2;
    local pw = listSize(0);
    local a1w, a1h = listSize(1);
    local a2w = listSize(2);
    local a2h = select(2, listSize(2));
    a1.x, a1.y = floor(p.x + pw - a1w), floor(p.y - a1h - 6);
    if (S.allyStack) then
        a2.x, a2.y = floor(p.x + pw - a2w), floor(a1.y - a2h - 6); -- above alliance1, right edges aligned
    else
        a2.x, a2.y = floor(a1.x - a2w - 10), a1.y;                 -- left of alliance1
    end
    a1.stacked, a2.stacked = true, true; -- (until dragged on their own; counts while Stack alliances is on)
    dragInit = {};
end

-- Stacked alliances (dev 12-27: gaps above a party with your own row hidden, and between alliances short of 6). A
-- saved spot is the top of a list's room for 6 rows, and rows fill it from the top, so a list snapped above the party
-- kept the room of the rows missing below it. While stacked, a list is drawn with its last row right above the first
-- row shown below it, counted each tick; an empty alliance takes no room. The saved spots stay as they are. A list
-- dragged on its own (Move together off) goes back to its own spot until Snap or Stack alliances is pressed.
--   RB.top[li]   where list li is drawn from (its title strip, if any)
--   RB.tall[li]  a stacked list's height as shown; nil: not stacked (room for 6 rows from its saved spot)
RB.top, RB.tall, RB.num = { [0] = 0, 0, 0 }, {}, { 0, 0 };
RB.shL, RB.boxOff = { [0] = {}, {}, {} }, {};
-- Saves from before L.stacked: stacked if they sit where Snap puts them (clampLists may have held them at the top edge).
function RB.stackInit()
    local p, a1, a2 = S.party, S.alliance1, S.alliance2;
    local right = p.x + listSize(0);
    local function at(L, li, below)
        local w, h = listSize(li);
        return math.abs(L.x - (right - w)) <= 2 and math.abs(L.y - math.max(0, below - h - 6)) <= 2;
    end
    if (a1.stacked == nil) then a1.stacked = at(a1, 1, p.y); end
    if (a2.stacked == nil) then a2.stacked = a1.stacked and at(a2, 2, a1.y); end
end
-- The party's own list is as tall as the rows it shows (dev 12-27: with five in the party it couldn't go lower than a
-- sixth row's room above the screen's bottom). RB.tall[0]: that height. S.party.low: let go on the screen's bottom edge
-- (or saved as low as it used to go), its last row stays there and it grows upward; anywhere else its first row keeps
-- its place, and it moves up only as far as a new row needs to stay on the screen.
function RB.selfOff()   -- your own row hidden: the others start a row lower (their places kept)
    return (S.hideSelf and not setup) and floor((S.lowfi and PL.h or P.h) * S.party.scale * theme.ui_scale) or 0;
end
function RB.partyTop(party, held)
    local p = S.party;
    if (not held) then
        local n = 0;
        for k = 0, 5 do
            if (setup or S.fixedRows or party:GetMemberIsActive(k) ~= 0) then n = n + 1; end
        end
        if (S.hideSelf and not setup) then n = n - 1; end
        RB.num[0] = math.max(1, n);
    end
    local s = p.scale * theme.ui_scale;
    local h = (S.titles and P.th * s or 0) + (RB.num[0] or 6) * (S.lowfi and PL.h or P.h) * s;
    local _, sh = screenSize();
    local most = math.max(0, floor(sh - h - 2));
    if (p.low == nil and RB.sized) then p.low = (p.y + select(2, listSize(0)) >= sh - 6); end
    RB.tall[0] = h;
    if (p.low) then return most; end
    return math.max(0, math.min(p.y + RB.selfOff(), most));
end
function RB.tops(party)
    local top = RB.top;
    top[0] = RB.partyTop(party, hilite.snap.all and not setup and dragInit.moved);
    if (S.allyStack and (S.alliance1.stacked == nil or S.alliance2.stacked == nil)) then RB.stackInit(); end
    local moving = hilite.snap.all and not setup;
    local held = moving and dragInit.moved; -- someone joins or leaves mid-drag: counted once it is let go
    local edge = top[0];
    for li = 1, 2 do
        local L = S[listKeys[li]];
        top[li], RB.tall[li] = L.y, nil;
        if (S.allyStack and L.stacked and not S.hideAlliance) then
            if (not held) then
                local n = 0;
                for k = li * 6, li * 6 + 5 do
                    if (setup or party:GetMemberIsActive(k) ~= 0) then n = n + 1; end
                end
                RB.num[li] = n;
            end
            local n = RB.num[li];
            -- Move windows: an empty list's box shows the room a full one takes (one row looked like a strip, dev 12-27);
            -- under a list with members in it only one row's, so that one isn't pushed up
            if (moving and n == 0) then n = (li == 2 or RB.num[2] == 0) and 6 or 1; end
            if (n > 0) then
                if (S.fixedRows) then n = 6; end
                local s = L.scale * theme.ui_scale;
                local h = (S.titles and P.th * s or 0) + n * (S.lowfi and AL.h or A.h) * s;
                edge = math.max(0, floor(edge - h - 6));
                top[li], RB.tall[li] = edge, h;
            end
        end
    end
end

-- clamp a list fully on screen (saved position is updated so the drag box matches)
local function clampLists()
    local sw, sh = screenSize();
    for li = 0, 2 do
        local L = S[listKeys[li]];
        local w, h = listSize(li);
        if (li == 0) then h = (RB.tall[0] or 0) + RB.selfOff(); end   -- (as shown; more rows: RB.partyTop moves it up)
        L.x = math.max(0, math.min(L.x, floor(sw - w - 2)));
        L.y = math.max((li == 0) and -RB.selfOff() or 0, math.min(L.y, floor(sh - h - 2)));   -- (own row hidden: up to the top edge too)
        -- the Move windows boxes go where the clamp put the lists; else next frame the box (still where it was) reads
        -- as moved, and with the lists grouped all three moved again, every frame (dev 12-19: the alliance lists fell
        -- to the screen's bottom once buffs under each member made the party list taller than its room)
        dragInit[li] = false;
    end
end

-- let go after a drag: on the screen's bottom edge the party's list stays there (S.party.low)
function RB.drop()
    clampLists();
    if (not dragInit.party) then return; end
    dragInit.party = nil;
    local _, sh = screenSize();
    S.party.low = (S.party.y + RB.selfOff() + (RB.tall[0] or 0) >= sh - theme.px(8));
end

local function ensurePositions()
    local w, h = screenSize();
    if ((S.layoutVer or 1) < 2) then -- 1.3.2: wider bars by default (old saves kept 110)
        if (S.barW < 200) then S.barW = 200; end
        S.layoutVer = 2;
    end
    if (S.layoutVer < 3) then -- 1.4: 21.8' cast range
        if (S.castRange == 20.8) then S.castRange = 21.8; end
        S.layoutVer = 3;
    end
    if (S.layoutVer < 4) then -- 1.5.2: debuff marker is a bright frame over the icon
        S.color.debuffBg = defaults.color.debuffBg;
        S.layoutVer = 4;
    end
    if (S.layoutVer < 5) then -- 2.0: sub-target row is brighter and framed
        S.color.sub, S.color.subFrame = defaults.color.sub, defaults.color.subFrame;
        S.layoutVer = 5;
    end
    if (S.party.x < 0) then S.party.x, S.party.y = w - pW() - 20, floor(h * 0.62); end
    if (S.alliance1.x < 0 or S.alliance2.x < 0) then snapLists(); end
    clampLists();
end

-- Text fields on the Party list page start from the saved values.
local function syncBufs()
    fontBuf[1] = S.font;
end

local function setSetup(on)
    setup = on;
    if (M.on_setup ~= nil) then M.on_setup(on); end
    if (on) then
        makeFakes();
        dragInit = {};
        crew.data['member2'] = { name = 'Member2', mj = 2, sj = 8, t = ashita.time.get_tick64() / 1000,
            gsWpn = 'Godhands', gsModes = 'melee acc  dt', list = {
            { k = 'A', n = 'Focus', s = 23 }, { k = 'A', n = 'Hundred Fists', s = 3540 }, { k = 'S', n = 'Cure IV', s = 4.5 } } };
        say('Party setup on. Drag boxes, hover Member2 for recast preview. /meebui setup again = save.');
    else
        fakes = nil;
        crew.data['member2'] = nil;
        RB.drop();
        settings.save();
        say('Saved.');
    end
end

-- Buffs to hide (or, Only ticked, the only ones shown): picked by name, saved as S.filters ids as before
local pick_q, all_status = { '' }, nil;
local function statuses()
    if (all_status ~= nil) then return all_status; end
    all_status = {};
    local rm = AshitaCore:GetResourceManager();
    for id = 1, 1023 do
        local n = rm:GetString('buffs.names', id);
        if (n ~= nil and n ~= '' and n ~= '.' and n ~= '(None)') then
            all_status[#all_status + 1] = { id = id, name = n, low = n:lower() };
        end
    end
    table.sort(all_status, function (a, b) if (a.low ~= b.low) then return a.low < b.low; end return a.id < b.id; end);
    return all_status;
end
local function filtered(id) return S.filters[id] == true or S.filters[tostring(id)] == true; end

local function filter_picker()
    local fs = imgui.GetFontSize();
    local pick = W.choice_row('Show', { { 'all', 'All but hidden' }, { 'only', 'Only ticked' } },
        S.whitelist and 'only' or 'all', 'pl_wl', W.col());
    if (pick ~= nil) then S.whitelist = (pick == 'only'); rederiveAll(); settings.save(); end
    W.hover('All but hidden: tick a buff or debuff to hide it. Only ticked: only ticked ones show.');
    imgui.PushItemWidth(fs * 12);
    imgui.InputText('Search##pl_fq', pick_q, 48);
    imgui.PopItemWidth();
    imgui.SameLine();
    imgui.TextDisabled(S.whitelist and 'type a buff\'s name, tick it to show it' or 'type a buff\'s name, tick it to hide it');
    local q = (pick_q[1] or ''):lower();
    -- the list only while it has something in it (ticked ones, or a search): no empty box
    local any = (q ~= '');
    if (not any) then for _, e in ipairs(statuses()) do if (filtered(e.id)) then any = true; break; end end end
    if (not any) then
        -- (dev 12-19: where the list is and how to add one wasn't clear)
        imgui.PushTextWrapPos(imgui.GetCursorPosX() + fs * 30);
        imgui.TextDisabled(S.whitelist and 'None ticked yet. Ticked buffs are listed here.'
            or 'None hidden yet. Type a name in Search (e.g. Haste): matches show here; tick one to hide it. '
            .. 'Hidden buffs stay listed here.');
        imgui.PopTextWrapPos();
        return;
    end
    imgui.BeginChild('##pl_fl', { 0, fs * 9 }, ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true);
    local shown = 0;
    local function row(e, on)
        shown = shown + 1;
        local v = { on };
        if (imgui.Checkbox(e.name .. '##pl_f_' .. e.id, v)) then
            S.filters[e.id], S.filters[tostring(e.id)] = v[1] or nil, nil;
            rederiveAll();
            settings.save();
        end
        if (DEBUFF[e.id]) then imgui.SameLine(); imgui.TextDisabled('Debuff'); end
    end
    -- ticked first, then (searching) every other one
    for _, e in ipairs(statuses()) do
        if (filtered(e.id) and (q == '' or e.low:find(q, 1, true))) then row(e, true); end
    end
    if (q ~= '') then
        for _, e in ipairs(statuses()) do
            if (not filtered(e.id) and e.low:find(q, 1, true)) then
                if (shown >= 300) then imgui.TextDisabled('... type more to narrow'); break; end
                row(e, false);
            end
        end
    end
    if (shown == 0) then imgui.TextDisabled((q == '') and 'Type a buff or debuff name to find it.' or 'Nothing by that name.'); end
    imgui.EndChild();
end

-- Settings rows: "Label   [x] a   [x] b": checkboxes on a grid of fixed cells, so the rows line up; wraps under the
-- first. RB.row() starts one (returns the column for W.row_label); check() and RB.flow() place its boxes; RB.rowEnd().
function RB.row()
    local fs = imgui.GetFontSize();
    RB.rw = { x = fs * 12, cell = fs * 9.5, col = 0, n = 0 };
    return RB.rw.x;
end
function RB.rowEnd() RB.rw = nil; end
function RB.white() return 255, 255, 255; end
function RB.red() return 255, 80, 80; end
-- Party list > Text: the Text and Low HP colours (Theme / Own, theme.opt_rgb) as GDI ARGB in P, white / red unset
function RB.argb(key, def)
    local r, g, b = theme.opt_rgb(S, key);
    if (r == nil) then return def; end
    return 0xFF000000 + r * 0x10000 + g * 0x100 + b;
end
function RB.textCols() P.ctxt, P.cwarn = RB.argb('txtCol', 0xFFFFFFFF), RB.argb('lowHpCol', 0xFFFF5050); end
function RB.flow(text)
    local r = RB.rw;
    if (r.avail == nil) then r.avail = imgui.GetContentRegionAvail(); end
    local w = (imgui.CalcTextSize(text) or 0) + imgui.GetFrameHeight() + imgui.GetFontSize() * 0.8;
    local cells = math.max(1, math.ceil(w / r.cell));
    if (r.n > 0) then
        if ((r.col + cells) * r.cell > r.avail) then r.col = 0; else imgui.SameLine(); end
        imgui.SetCursorPosX(r.x + r.col * r.cell);
    end
    r.n, r.col = r.n + 1, r.col + cells;
end

-- Installed font families (GDI EnumFontFamiliesExW, every charset), sorted; read once. Vertical (@) fonts left out.
function RB.fontList()
    if (RB.fonts ~= nil) then return RB.fonts; end
    RB.fonts = {};
    local ffi = require('ffi');
    for _, d in ipairs({
        'typedef struct { int32_t h, w, esc, ori, weight; uint8_t it, ul, so, cs, op, cp, q, pf; uint16_t face[32]; } meeb_LOGFONTW;',
        'typedef int (__stdcall *meeb_FONTENUMPROCW)(const meeb_LOGFONTW*, const void*, uint32_t, intptr_t);',
        'void* __stdcall GetDC(void* hwnd);',
        'int __stdcall ReleaseDC(void* hwnd, void* hdc);',
        'int __stdcall EnumFontFamiliesExW(void* hdc, meeb_LOGFONTW* lf, meeb_FONTENUMPROCW proc, intptr_t lp, uint32_t flags);',
        'int __stdcall WideCharToMultiByte(uint32_t cp, uint32_t fl, const uint16_t* w, int wn, char* s, int sn, const char* d, int* u);',
    }) do pcall(ffi.cdef, d); end
    local seen, buf = {}, ffi.new('char[128]');
    local ok, err = pcall(function ()
        local cb = ffi.cast('meeb_FONTENUMPROCW', function (lf)
            local n = ffi.C.WideCharToMultiByte(65001, 0, lf.face, -1, buf, 128, nil, nil);
            if (n > 1) then
                local s = ffi.string(buf, n - 1);
                if (s:sub(1, 1) ~= '@' and not seen[s]) then seen[s] = true; RB.fonts[#RB.fonts + 1] = s; end
            end
            return 1;
        end);
        local lf = ffi.new('meeb_LOGFONTW');
        lf.cs = 1;   -- DEFAULT_CHARSET: every family, any charset
        local dc = ffi.C.GetDC(nil);
        ffi.C.EnumFontFamiliesExW(dc, lf, cb, 0, 0);
        ffi.C.ReleaseDC(nil, dc);
        cb:free();
    end);
    if (not ok) then say('Font list unavailable: ' .. tostring(err)); end
    table.sort(RB.fonts, function (a, b) return a:lower() < b:lower(); end);
    return RB.fonts;
end

-- Font: a dropdown of the installed fonts, with a filter box at its top.
RB.fontQ = { '' };
function RB.fontPicker(label)
    local fs = imgui.GetFontSize();
    W.row_label(label or 'Font', fs * 12);
    imgui.SetNextItemWidth(fs * 14);
    if (imgui.BeginCombo('##pl_font', S.font or 'Arial')) then
        if (imgui.IsWindowAppearing()) then RB.fontQ[1] = ''; imgui.SetKeyboardFocusHere(); end
        imgui.SetNextItemWidth(-1);
        imgui.InputTextWithHint('##pl_fontq', 'filter', RB.fontQ, 64);
        local q = RB.fontQ[1]:lower();
        for _, f in ipairs(RB.fontList()) do
            if (q == '' or f:lower():find(q, 1, true)) then
                if (imgui.Selectable(f .. '##pl_f_' .. f, f == S.font)) then
                    if (gdi == nil or gdi:get_font_available(f)) then
                        S.font = f; fontBuf[1] = f; applyFont(); settings.save();
                    else say(f .. ': not usable here.'); end
                end
            end
        end
        imgui.EndCombo();
    end
    W.hover('The party list\'s font, on this character: your installed fonts. Type in the box at the top of the list to filter it.');
end
function M.font_row(label) RB.fontPicker(label); end   -- (Look > Font draws it too)

-- Low-fi on every other character on this PC (their settings.lua in config/addons/meebui/<Name>_<id>/), off here;
-- logged-in boxes reload via /mss (Multisend). Characters without a party list file yet are left as they are.
function RB.lowfiOthers()
    local root, me = settings.settings_path():match('^(.*\\)([^\\]+)\\$');
    if (root == nil or me == nil or not me:match('^%a+_%d+$')) then say('Log in first.'); return; end
    local n, skip = 0, 0;
    for _, dir in ipairs(ashita.fs.get_directory(root) or {}) do
        if (dir ~= me and dir:match('^%a+_%d+$')) then
            local path = ('%s%s\\settings.lua'):fmt(root, dir);
            local f = io.open(path, 'rb');
            local body = f and f:read('*a');
            if (f) then f:close(); end
            local out, k = nil, 0;
            if (body ~= nil) then
                out, k = body:gsub('\nsettings%["lowfi"%] = %a+;', '\nsettings["lowfi"] = true;', 1);
                if (k == 0) then out, k = body:gsub('\nreturn settings;', '\nsettings["lowfi"] = true;\nreturn settings;', 1); end
            end
            local o = (k > 0) and io.open(path, 'wb') or nil;
            if (o ~= nil) then o:write(out); o:close(); n = n + 1; else skip = skip + 1; end
        end
    end
    M.set_lowfi(false);
    AshitaCore:GetChatManager():QueueCommand(-1, '/mss /meebui reloadcfg');
    say(('Low-fi on for %d other character(s), off here.%s Logged-in boxes reload via /mss.'):fmt(n,
        (skip > 0) and (' %d have no party list settings yet.'):fmt(skip) or ''));
end

-- Show first (S.priority): buffs and debuffs picked by name; on every row they come before the rest, in this order
-- (buffs on the buff line, debuffs on the debuff line). Saved as ids.
RB.prioQ = { '' };
function RB.prioPicker()
    local fs, pr = imgui.GetFontSize(), S.priority;
    imgui.Text('Show first');
    W.hover('These come first on every row, in this order, before the rest (game order). Type a name to add one.');
    if (#pr == 0) then imgui.TextDisabled('None yet. Type a name in the box below (e.g. Doom), then click it to add it.'); end
    local act, at = nil, nil;
    for i = 1, #pr do
        local id = tonumber(pr[i]) or 0;
        local n = AshitaCore:GetResourceManager():GetString('buffs.names', id);
        imgui.Text(('%d. %s'):fmt(i, (n ~= nil and n ~= '') and n or ('#' .. id)));
        imgui.SameLine();
        if (i > 1 and imgui.SmallButton('Up##pl_pu' .. i)) then act, at = 'up', i; end
        if (i > 1 and i < #pr) then imgui.SameLine(); end
        if (i < #pr and imgui.SmallButton('Down##pl_pd' .. i)) then act, at = 'down', i; end
        imgui.SameLine();
        if (imgui.SmallButton('Remove##pl_px' .. i)) then act, at = 'del', i; end
    end
    imgui.PushItemWidth(fs * 12);
    imgui.InputText('Add##pl_pq', RB.prioQ, 48);
    imgui.PopItemWidth();
    local q = (RB.prioQ[1] or ''):lower();
    if (q ~= '') then
        imgui.BeginChild('##pl_pl', { 0, fs * 6 }, ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true);
        local shown = 0;
        for _, e in ipairs(statuses()) do
            if (e.low:find(q, 1, true)) then
                if (shown >= 100) then imgui.TextDisabled('... type more to narrow'); break; end
                shown = shown + 1;
                if (imgui.Selectable(e.name .. (DEBUFF[e.id] and '  (debuff)' or '') .. '##pl_pa' .. e.id)) then
                    act, at = 'add', e.id;
                end
            end
        end
        if (shown == 0) then imgui.TextDisabled('Nothing by that name.'); end
        imgui.EndChild();
    end
    if (act == nil) then return; end
    if (act == 'up') then pr[at], pr[at - 1] = pr[at - 1], pr[at];
    elseif (act == 'down') then pr[at], pr[at + 1] = pr[at + 1], pr[at];
    elseif (act == 'del') then table.remove(pr, at);
    else
        for i = 1, #pr do if (tonumber(pr[i]) == at) then at = nil; break; end end
        if (at ~= nil) then pr[#pr + 1] = at; end
        RB.prioQ[1] = '';
    end
    rederiveAll();
    settings.save();
end

-- Options (drawn on the settings window's Party list page): every change saves this character's settings.lua.
local function check(label, key, after)
    if (RB.rw ~= nil) then RB.flow(label:match('^(.-)##') or label); end   -- inside RB.row(): on its grid
    local v = { S[key] == true };
    if (imgui.Checkbox(label, v)) then
        S[key] = v[1];
        if (after) then after(); end
        settings.save();
    end
end

-- a slider's default: from defaults, or its sub-table for a sub-table of S (S.party ...)
local function defOf(t, key)
    local d = defaults;
    if (t ~= S) then
        d = nil;
        for k, v in pairs(S) do if (v == t) then d = defaults[k]; break; end end
    end
    local n = (type(d) == 'table') and d[key] or nil;
    return (type(n) == 'number') and n or nil;
end

local function sliderI(label, t, key, lo, hi)
    local n = W.number(label, t[key], lo, hi, { int = true, def = defOf(t, key) });
    if (n ~= nil) then t[key] = n; settings.save(); end
end

local function sliderF(label, t, key, lo, hi, after, fmt)
    local n = W.number(label, t[key], lo, hi, { fmt = fmt or '%.2f', def = defOf(t, key) });
    if (n ~= nil) then t[key] = n; if (after) then after(); end settings.save(); end
end

local function drawSetup()
    RB.tops(mm:GetParty());
    for li = 0, 2 do
        local L = S[listKeys[li]];
        if (li == 0 or not S.hideAlliance) then
            local w, h = listSize(li);
            -- your row hidden (Move windows, not setup) or a stacked alliance: the box covers what is drawn (dev 12-19:
            -- the outline still showed the removed slot); L keeps the list's own top. Whole pixels, as ImGui places
            -- windows: a part of one read as a drag.
            local off = floor(RB.top[li] - L.y);
            h = RB.tall[li] or h;
            if (not dragInit[li] or RB.boxOff[li] ~= off) then
                imgui.SetNextWindowPos({ L.x, L.y + off }, ImGuiCond_Always);
                dragInit[li] = true;
                RB.boxOff[li] = off;
            end
            hilite.snap.pre(listKeys[li]);   -- while dragged: where it snaps (grouped: the lists move together, not snapped to each other)
            imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
            imgui.PushStyleColor(ImGuiCol_WindowBg, { 1, 1, 0, 0.15 });
            if (imgui.Begin(('MeebUI drag %d'):fmt(li), true, bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoSavedSettings))) then
                hilite.snap.post(listKeys[li], true, S.group and 'party' or nil);
                do   -- its name on top of everything (empty ones show too)
                    local lx, ly = imgui.GetWindowPos();
                    hilite.snap.label(lx, ly, (li == 0) and 'party list' or ('alliance party ' .. (li + 1)));
                end
                local x, y = imgui.GetWindowPos();
                x, y = floor(x), floor(y - off);
                if (x ~= L.x or y ~= L.y) then
                    dragInit.moved = true;
                    local dx, dy = x - L.x, y - L.y;
                    if (li == 0 or S.group) then   -- the party's list moves from where it is shown, off the bottom edge
                        local p = S.party;
                        p.y, p.low, dragInit.party = floor(RB.top[0]) - RB.selfOff(), false, true;
                        if (li == 0) then y = p.y + dy; RB.boxOff[0] = RB.selfOff(); end
                    end
                    L.x, L.y = x, y;
                    if (not S.group) then -- on its own: it stays where it is dropped, what stood on it is back at its own spot
                        if (li > 0 and L.stacked and S.allyStack) then L.y = y + off; RB.boxOff[li] = 0; end
                        if (li < 2) then S.alliance1.stacked = false; end
                        S.alliance2.stacked = false;
                        RB.tops(mm:GetParty());
                    end
                    if (S.group) then
                        for o = 0, 2 do
                            if (o ~= li) then
                                local O = S[listKeys[o]];
                                O.x, O.y = O.x + dx, O.y + dy;
                                dragInit[o] = false; -- re-place next frame
                            end
                        end
                    end
                end
            end
            imgui.End();
            imgui.PopStyleColor(1);
        end
    end
    -- Move windows (no setup): saved on release, as there is no Done to press
    if (dragInit.moved and not setup and not imgui.IsMouseDown(0)) then dragInit.moved = false; RB.drop(); settings.save(); end
end

-------------------------------------------------------------------------------
-- events
-------------------------------------------------------------------------------
settings.register('settings', 'goomui_settings_update', function (s)
    if (s ~= nil) then S = s; end
    for li = 0, 2 do dragInit[li] = false; end   -- (Move windows on: each box goes to its new place, never the other way)
    dragInit.moved = false;
    ensurePositions();
    syncBufs();
    applyFont();
    rederiveAll();
end);

ashita.events.register('load', 'goomui_load', function ()
    ensurePositions();
    syncBufs();
end);

ashita.events.register('unload', 'goomui_unload', function ()
    destroyRenderer();
    if (gdi ~= nil) then gdi:destroy_interface(); gdi = nil; end -- gdifonts readme: required on unload
    crewClose();
end);

-- Commands (dispatched by meebui.lua): /meebui setup | lowfi | crew | bt | tdebug
function M.command(sub)
    if (sub == 'resetspots') then -- (/meebui resetspots) the lists back where they start: placed again on next draw
        for _, k in ipairs({ 'party', 'alliance1', 'alliance2' }) do S[k].x, S[k].y = -1, -1; end
        settings.save();
        return false; -- (the rest of /meebui resetspots runs too)
    end
    if (sub == 'lowfi') then
        S.lowfi = not S.lowfi;
        snapLists();
        settings.save();
        say('Low-fi ' .. (S.lowfi and 'on' or 'off') .. ' (this char).');
        return true;
    end
    if (sub == 'crew') then
        local names = {};
        local now = ashita.time.get_tick64() / 1000;
        for _, d in pairs(crew.data) do names[#names + 1] = ('%s(%ds)'):fmt(d.name, floor(now - d.t)); end
        say(('crew rx port=%s  seen: %s'):fmt(tostring(crew.port),
            (#names > 0) and table.concat(names, ' ') or 'none'));
        return true;
    end
    if (sub == 'bt') then -- buff timer diagnostics: learned lengths, tracked gains ('?' unknown, '*' caster seen)
        local pt = mm:GetParty();
        BT.debug(say, function (sid)
            for i = 0, 5 do
                if (pt:GetMemberIsActive(i) ~= 0 and pt:GetMemberServerId(i) == sid) then return pt:GetMemberName(i); end
            end
            return nil;
        end);
        return true;
    end
    if (sub == 'tdebug') then -- target-marker diagnostics: what each check sees right now
        local t, pt = mm:GetTarget(), mm:GetParty();
        local tm, ts, st = getTargets();
        say(('isSub=%s idx0=%d idx1=%d act0=%d act1=%d | tMain=%d tSub=%d stIdx=%s lowfi=%s'):fmt(
            tostring(t:GetIsSubTargetActive()), t:GetTargetIndex(0), t:GetTargetIndex(1),
            t:GetIsActive(0), t:GetIsActive(1), tm, ts, tostring(st), tostring(S.lowfi)));
        for idx = 0, 5 do
            if (pt:GetMemberIsActive(idx) ~= 0) then
                local ti = pt:GetMemberTargetIndex(idx);
                local R = F and F.rows[idx];
                local mk = (R ~= nil and rawget(R, 'mark') ~= nil) and tostring(R.mark.on) or '-';
                say(('  [%d] %s tidx=%d sel=%s sub=%s markOn=%s'):fmt(idx, pt:GetMemberName(idx) or '?', ti,
                    tostring(ti ~= 0 and ti == tm), tostring(st == idx or (ti ~= 0 and ti == ts)), mk));
            end
        end
        return true;
    end
    if (sub == 'setup' or sub == 'party') then
        setSetup(not setup);
        return true;
    end
    return false;
end

function M.toggle_setup() setSetup(not setup); end

-- Treasure pool (pool.lua): a crew box's free inventory slots and the Rare pool items it holds ({ [id] = true }); nil
-- when unknown (no MeebUI there, crew data off, or nothing from it for 10 s).
function M.crew_bag(name)
    local e = (name ~= nil and name ~= '') and crew.data[name:lower()] or nil;
    if (e == nil or e.free == nil or ashita.time.get_tick64() / 1000 - e.t > 10) then return nil; end
    return e.free, e.rare;
end
function M.in_setup() return setup; end
-- A party member's shown buffs and debuffs (0x0076: your own party only; the game sends none for the alliance), as the
-- list draws them: { b = { ids }, d = { ids }, bk, dk }. nil when none are known. (The target bar's focus panel.)
function M.member_buffs(sid)
    if (sid == nil or sid == 0) then return nil; end
    if (sid == mm:GetParty():GetMemberServerId(0)) then return selfShown; end
    return shownBuffs[sid];
end
-- the same as the game has them, unfiltered: { ids } or nil (modules/plates.lua)
function M.raw_buffs(sid) return (sid == mm:GetParty():GetMemberServerId(0)) and selfRaw or rawBuffs[sid]; end
-- seconds left on copy k of status id on sid (exact or learned), or nil (the party list's hover tip's source)
function M.buff_left(sid, id, k)
    local s = BT.info(sid, id, k or 1, ashita.time.get_tick64() / 1000);
    if (type(s) == 'number' and s >= 0) then return s; end
    return nil;
end

-- that page's rarely changed options, under More
function M.draw_more()
    W.section('Crew', 'Other MeebUI boxes on this PC (localhost UDP). /meebui crew = link status.');
    W.row_label('Recasts', RB.row());
    check('Share mine##pl_cs', 'crewShare');
    W.hover('Send this character\'s recasts to your other boxes.');
    check('Show theirs on hover##pl_ch', 'crewHover');
    W.hover('Hover a box\'s row: its recasts.');
    RB.rowEnd();

    W.section('Performance');
    W.row_label('Low-fi', RB.row());
    RB.flow('On');
    local lf = { S.lowfi == true };
    if (imgui.Checkbox('On##pl_lowfi', lf)) then M.set_lowfi(lf[1]); end
    W.hover('This character: text only (no bars), slower poll, no distance, no hover / receive (still sends crew data).');
    check('Allow hover##pl_lh', 'lofiHover');
    W.hover('Opt-in: needs the receive socket.');
    RB.rowEnd();
    imgui.SetCursorPosX(imgui.GetFontSize() * 12);
    if (W.confirm('Set low-fi on my other characters', 'pl_lfo')) then RB.lowfiOthers(); end
    W.hover('Low-fi on for every other character on this PC, off on this one. Logged-in boxes switch now (Multisend); '
        .. 'Copy settings leaves each character\'s low-fi as it is.');
    sliderI('Update ms##pl_ums', S, 'updateMs', 16, 250);
    sliderI('Low-fi update ms##pl_lms', S, 'lofiMs', 100, 1000);
end

-- The settings window's Party list page.
function M.draw_options()
    W.section('Position', '/meebui setup does the same as Move lists.');
    if (imgui.Button(setup and 'Done: save positions##pl_setup' or 'Move lists##pl_setup')) then setSetup(not setup); end
    W.hover('Drag boxes for party / alliance 1 / alliance 2. Hover Member2 for a recast preview.');
    imgui.SameLine();
    if (imgui.Button('Snap alliances above party##pl_snap')) then snapLists(); settings.save(); end
    W.row_label('Lists', RB.row());
    check('Move together##pl_grp', 'group');
    W.hover('Dragging one list moves all three.');
    check('Stack alliances##pl_stack', 'allyStack', snapLists);
    W.hover('Alliance 1 sits right above your party and alliance 2 above that, and they close up as people join and leave. '
        .. 'One you drag on its own (Move together off) stays where you drop it until you press Snap. '
        .. 'Off: alliance 2 sits left of alliance 1.');
    RB.rowEnd();

    W.section('Size', 'On top of MeebUI\'s own UI scale.');
    sliderF('Party scale##pl_s0', S.party, 'scale', 0.5, 2.5);
    sliderF('Alliance 1 scale##pl_s1', S.alliance1, 'scale', 0.5, 2.5);
    sliderF('Alliance 2 scale##pl_s2', S.alliance2, 'scale', 0.5, 2.5);
    sliderI('Bar width##pl_barw', S, 'barW', 80, 320);
    sliderF('Text size##pl_text', S, 'textScale', 0.6, 1.6, applyFont);
    RB.fontPicker();
    W.colour_opt(S, 'Text colour', 'txtCol', 'pl_txc', RB.row(), 'White (default)', RB.white, settings.save);
    W.hover('Names, jobs (Job colours off), HP over 75 % and TP under 1000. Leader names keep their colours. '
        .. 'Theme: white, or one of your colour preset\'s. Own: any colour. Low-fi: names only.');
    RB.rowEnd();
    W.colour_opt(S, 'Low HP colour', 'lowHpCol', 'pl_lhc', RB.row(), 'Red (default)', RB.red, settings.save);
    W.hover('The HP number at 25 % or less (yellow and orange in between stay). Not in low-fi.');
    RB.rowEnd();

    W.section('Show');
    W.row_label('Hide', RB.row());
    check('Solo##pl_hs', 'hideSolo');
    W.hover('No list while you are not in a party.');
    check('Alliance##pl_ha', 'hideAlliance');
    W.hover('Only your own party list.');
    check('Cutscene / map##pl_hc', 'hideCutscene');
    W.hover('Hidden during cutscenes and while the map is open.');
    RB.rowEnd();
    local GUI = package.loaded['modules/gui'];   -- what other parts have to do with this list is set here too (GUI.SH)
    local SH = (GUI ~= nil) and GUI.SH or nil;
    if (SH ~= nil) then
        W.row_label('Hide the game\'s', RB.row());
        RB.flow('Party list'); SH.hide('pl', 'hide_game_party', 'Party list');
        RB.flow('Alliance lists'); SH.hide('pl', 'hide_game_alliance', 'Alliance lists');
        RB.rowEnd();
    end
    W.row_label('Show', RB.row());
    check('Distance##pl_sd', 'showDist');
    W.hover('Distance to each member. Members past the cast range below dim.');
    check('Job colours##pl_jc', 'jobColors');
    W.hover('Main / sub job text in the MeebSwap job colours.');
    check('Leader / quartermaster icons##pl_ls', 'leaderStar');
    check('Member frames##pl_rf', 'rowFrames');
    W.hover('A faint plate and edge round each member, with a small gap between, so the rows read apart (most use '
        .. 'with buffs under each member).');
    check('Titles##pl_ti', 'titles', clampLists);
    W.hover('Party A / B / C at the top of each list. Alliances not stacked: Snap alliances above party re-spaces them.');
    RB.rowEnd();
    W.row_label('Extras', RB.row());
    check('Click to target##pl_ct', 'clickTarget');
    W.hover('Left-click a member in this zone to target them (not while moving windows).');
    check('TP flash##pl_tf', 'tpFlash');
    W.hover('The TP bar pulses for 3, 4 or 5 s as TP reaches 1000, 2000 or 3000; the TP number keeps a colour per '
        .. '1000. Not in low-fi.');
    check('Fixed size (6 rows)##pl_fr', 'fixedRows');
    W.hover('The panel behind the list, when it has one, stays 6 rows tall however many are in the party. Stacked '
        .. 'alliances keep room for 6 too.');
    RB.rowEnd();
    if (S.tpFlash) then
        check('Red flash when TP is spent##pl_tsf', 'tpSpentFlash');
        W.hover('The TP bar flashes red for 2 s as TP drops from 1000 or more to below the last 1000 '
            .. '(a weapon skill, or TP lost).');
        RB.rowEnd();
        W.colour_opt(S, 'TP flash colour', 'tpFlashCol', 'pl_tfc', RB.row(), 'White (default)', RB.white, settings.save);
        W.hover('The TP bar\'s pulse. Theme: white, or one of your colour preset\'s, following the '
            .. 'preset. Own: any colour.');
        RB.rowEnd();
    end
    sliderF('Cast range##pl_range', S, 'castRange', 5, 30, nil, '%.1f');
    W.hover(("Distance is green up to this, yellow to %d', grey beyond. With Distance on, members past it dim. "
        .. "Most spells: 21.8' (varies with target size)."):fmt(S.targetRange));

    if (SH ~= nil) then
        W.row_label('Yourself', RB.row());
        check('Hide your own row##pl_hs', 'hideSelf');
        W.hover('Leave yourself out of the party list (shown again while setting it up).');
        RB.flow('Self bar'); SH.tick('bar', 'pl', 'selfbar_on', 'Self bar', 'You like a party list row, by the target bar: name, job, HP / MP / TP, '
            .. 'with your buffs, debuffs and recasts under it.');
        RB.rowEnd();
        W.row_label('Members\' actions', RB.row());
        RB.flow('Show'); SH.tick('bar', 'pl', 'actbar_party', 'Show', 'A member\'s action in its colour with a thin fill, while they cast, use an '
            .. 'item or a weapon skill.');
        RB.flow('Pop-up under the name'); SH.tick('bar', 'pl', 'actbar_party_below', 'Pop-up under the name', 'On: a small pop-up over the top of their '
            .. 'HP row. Off: on the name line, beside the name. Low-fi alliance rows always use beside.');
        RB.rowEnd();
    else
        check('Hide your own row##pl_hs', 'hideSelf');
    end

    W.section('Buffs');
    W.row_label('Buffs', RB.row());
    check('Show##pl_sb', 'showBuffs');
    check('Yours##pl_ob', 'ownBuffs');
    W.hover('Buffs on your own row. Off: only your debuffs show there (meebTimers lists your buffs).');
    check('Debuffs on own line##pl_dl', 'debuffLine');
    W.hover('Debuffs on a second line, tinted red.');
    check('Right side##pl_br', 'buffRight');
    W.hover('Icons on the right of the list instead of the left.');
    check('Under each member##pl_bu', 'buffUnder');
    W.hover('Icons on a line under each member\'s row, across its width (debuffs first), instead of beside the list. '
        .. 'Rows get taller to fit them.');
    check('Timers on hover##pl_bt', 'buffTips');
    W.hover('Hover a buff icon: name (#id), time left. Exact for you and crew boxes; others estimated (~).');
    RB.rowEnd();
    sliderI('Icon size##pl_bsz', S, 'buffSize', 10, 32);
    sliderI('Icons per line##pl_bpr', S, 'buffsPerRow', 4, 32);
    if (S.buffUnder == true) then
        if (S.buffUnderLines == nil) then S.buffUnderLines = 1; end
        sliderI('Lines under each member##pl_bul', S, 'buffUnderLines', 1, 2);
    end
    if (S.buffGap == nil) then S.buffGap = 6; end
    sliderI('Gap to the list##pl_bgap', S, 'buffGap', 0, 60);
    W.hover('Raise it if big text overlaps the icons.');
    filter_picker();
    RB.prioPicker();

    if (W.more('party')) then M.draw_more(); end
end

-- Where a widget can sit between the party list and the alliance lists above it (the treasure pool summary), in
-- screen pixels: the party list's right edge and top; the bottom of the lowest alliance member row above it and the
-- top of the highest (nil, nil: no alliance list shown there). Rows are counted, as drawn (full and low-fi heights).
-- Nothing while the lists are hidden.
function M.dock()
    if (not visible) then return nil; end
    local p = S.party;
    RB.tops(mm:GetParty());
    local right, top = p.x + listSize(0), RB.top[0];   -- (as drawn)
    local above, stack = nil, nil;
    if (not S.hideAlliance) then
        local party = mm:GetParty();
        for li = 1, 2 do
            local L = S[listKeys[li]];
            local ly = RB.top[li];
            if (ly < top and L.x < right and L.x + listSize(li) > p.x) then
                local n = 0;
                for k = li * 6, li * 6 + 5 do
                    if (setup or party:GetMemberIsActive(k) ~= 0) then n = n + 1; end
                end
                if (n > 0) then
                    local ls = L.scale * theme.ui_scale;
                    local bottom = ly + (S.titles and P.th * ls or 0) + n * (S.lowfi and AL.h or A.h) * ls;
                    if (above == nil or bottom > above) then above = bottom; end
                    if (stack == nil or ly < stack) then stack = ly; end
                end
            end
        end
    end
    return right, top, above, stack;
end
function M.lowfi() return S.lowfi == true; end
-- Target bar > Panels shows this beside Self bar (dev 12-15)
function M.hide_self() return S.hideSelf == true; end
function M.set_hide_self(on) S.hideSelf = (on == true); settings.save(); end
function M.set_lowfi(on)
    if ((S.lowfi == true) == on) then return; end
    M.command('lowfi');
end

local function packet_in(e)
    if (e.id == 0x0076) then
        local data = e.data;
        readAllEntries(function (o) return data:byte(o + 1); end, 4); -- 4-byte header
    elseif (e.id == 0x000B) then
        -- LogoutState 4 (CANCELL): logout cancelled, client stays in zone and no 0x000A follows.
        -- Treating it as a zone left the list hidden until the next zone-in.
        if (e.data:byte(5) ~= 4) then
            zoning = true;
            hideAll();
        end
    elseif (e.id == 0x0028) then
        if (S.buffTips and S.showBuffs) then BT.action(e, ashita.time.get_tick64() / 1000); end
    elseif (e.id == 0x000A) then
        zoning = false;
        zoneHold = ashita.time.get_tick64() + 3000; -- skip stale pre-zone party data
        BT.zoned(ashita.time.get_tick64() / 1000);
    end
end
ashita.events.register('packet_in', 'goomui_packet_in', require('modules/report').wrap('Party packets', function (e)
    packet_in(e);
end));

local function present()
    local now = ashita.time.get_tick64();
    if (setup or now - lastTick >= (S.lowfi and S.lofiMs or S.updateMs)) then
        lastTick = now;
        crumb.step('party list: update');
        safeTick();
    end
    if (visible and F ~= nil and AshitaCore:GetFontManager():GetVisible()) then
        crumb.step('party list: sprite draw');
        drawFrame();
        crumb.step('party list: hover tip');
        hoverTip();
        crumb.step('party list: click to target');
        RB.clickTarget();
        local hl, sn = hilite.want('party'), hilite.snap.wanted();
        if (hl or sn) then
            local pt = AshitaCore:GetMemoryManager():GetParty();
            for li = 0, 2 do
                local on = (li == 0);
                if (not on and not S.hideAlliance) then
                    for k = 0, 5 do if (pt:GetMemberIsActive(li * 6 + k) ~= 0) then on = true; break; end end
                end
                if (on) then
                    local L = S[listKeys[li]];
                    local w, h = listSize(li);
                    -- as drawn (dev 12-18): your row hidden, a row lower and a row shorter; stacked alliances, their rows
                    local y = RB.top[li];
                    h = RB.tall[li] or h;
                    if (hl) then hilite.add(L.x, y, w, h); end
                    if (sn) then hilite.snap.note(listKeys[li], S.group and 'party' or nil, L.x, y, w, h); end
                end
            end
        end
    end
    if (setup or hilite.snap.all) then crumb.step('party list: setup window'); drawSetup(); end
end
-- Whole frame guarded (hover tip, setup window): an error is printed with its Lua stack instead of
-- Ashita unloading MeebUI.
ashita.events.register('d3d_present', 'goomui_present', require('modules/report').wrap('Party list', function ()
    crumb.begin('party list');
    theme.scale_begin();
    local ok, err = xpcall(present, debug.traceback);
    theme.scale_end();
    crumb.done();
    if (not ok) then reportErr('frame', err); end
end));

return M;
