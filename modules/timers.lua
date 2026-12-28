--[[
* MeebUI: meebTimers. Your own buffs with a timer, by kind (songs, rolls, SP, job abilities, magic, other), as
* draining bars; your own debuffs on their own strip: bigger icons, red frames, pulsing in their last seconds.
* Party members' buffs stay on the party list's icon hover.
*
* Sources:
*   own status ids + time left ...... modules/bufftimers.lua readSelf (statustimers' get_utcstamp / buff_duration)
*   kinds ........................... modules/timerdata.lua (Windower Resources resources_data)
*   names ........................... client resource strings 'buffs.names'
*   icons ........................... client status icons, modules/statusicon.lua (shared)
*   recasts: IRecast ability slots 0-31 (slot 0 = the one-hour, timer id 254 = SP2), GetAbilityByTimerId, spell
*   timers by spell id; values in 1/60 s; full length = the highest value seen (no recast delay in client data
*   for abilities) .................. modules/party.lua / modules/bar.lua (atom0s recast)
--]]

require('common');
local bit   = require('bit');
local imgui = require('imgui');
local theme = require('modules/theme');
local hilite = require('modules/hilite'); -- settings hover preview
local snap = require('modules/snap'); -- windows snap together while dragged; Move windows unlocks them all
local DL = theme.DL;
local BT    = require('modules/bufftimers');
local DATA  = require('modules/timerdata');

local M = {};
local rm = AshitaCore:GetResourceManager();

M.TABS = { 'Buffs', 'Debuffs', 'Recasts' };   -- the Timers settings page's tabs (modules/gui.lua)
M.KINDS = { { 'song', 'Songs' }, { 'roll', 'Rolls' }, { 'sp', 'SP abilities' }, { 'ja', 'Job abilities' },
    { 'magic', 'Magic buffs' }, { 'other', 'Other' } };

local KIND = {};
for k, ids in pairs(DATA) do for _, id in ipairs(ids) do KIND[id] = k; end end
-- Debuffs as the party list has them (modules/debuffs.lua), so the two agree on what is a debuff on you
do
    local ok, D = pcall(require, 'modules/debuffs');
    if (ok and type(D) == 'table') then for id in pairs(D) do KIND[id] = 'debuff'; end end
end
local ORDER = { sp = 1, roll = 2, song = 3, ja = 4, magic = 5, other = 6 };

local cfg = nil;
function M.set_cfg(t) cfg = t; end
local barmod = nil;   -- modules/bar.lua (charge maths), loaded on first use
local function charges(r, left)
    if (r.pv ~= nil) then return r.pv[1], r.pv[2], r.pv[3], r.pv[4]; end   -- settings preview
    if (r.tid == nil) then return nil; end
    barmod = barmod or require('modules/bar');
    return barmod.charges(r.tid, left, r.c1, r.c2);
end

------------------------------------------------------------
-- icons
------------------------------------------------------------
local icon = require('modules/statusicon').get; -- status icons (shared with the other module)

local names = {};
local function name_of(id)
    local n = names[id];
    if (n == nil) then
        n = rm:GetString('buffs.names', id) or ('#' .. id);
        names[id] = n;
    end
    return n;
end

------------------------------------------------------------
-- state: read twice a second, counted down between reads
------------------------------------------------------------
local ids, secs = {}, {};
local rows, debs = {}, {};     -- { id, k, endt (os.clock, nil = no timer), full }
local inst = {};               -- 'id:k' -> { last = s, full = s }
local next_read = 0;

-- recasts: key ('a<id>' / 's<id>') -> { name, cat, endt, full, back (os.clock it came back) }
local rcs, rlist = {}, {};
local seen_rc = {};   -- name -> cat, every recast seen this session (for the filter list)
local seen_buff = {}; -- status id -> true, every own buff with a timer seen this session (for the buff picker)
local seen_ver = 0;   -- bumped when seen_buff grows (the picker's sorted copy is rebuilt only then)

-- Pet command timer ids (Windower Resources ability_recasts.lua, as modules/bar.lua ABILITY_TIMER):
-- Blood Pact: Rage 173, Ward 174; Ready / Sic 102, Reward 103, Call Beast 104; Call Wyvern 163, Spirit Link 162,
-- Deep Breathing 164, Steady Wing 70; Activate 205, Repair 206, Deploy 207, Deactivate 208, Retrieve 209.
local PET_TIMER = { [173] = true, [174] = true, [102] = true, [103] = true, [104] = true, [163] = true, [162] = true,
    [164] = true, [70] = true, [205] = true, [206] = true, [207] = true, [208] = true, [209] = true };

local function listed(list, name) return type(list) == 'string' and list:find('|' .. name .. '|', 1, true) ~= nil; end
local function rc_shown(r)
    if (r.cat == 'spells') then return cfg.timers_rc_spells == true; end   -- picked in their own list (read only those)
    if (cfg['timers_rc_' .. r.cat] == false) then return false; end
    if (cfg.timers_rc_mode == 'only') then return listed(cfg.timers_rc_only, r.name); end
    return not listed(cfg.timers_rc_hide, r.name);
end

-- for the settings page: every recast seen this session, sorted, with its kind
-- spells: every named spell { id, name, low } (sorted), and the ids of the picked list (cached per list string)
local all_spells = nil;
function M.spells()
    if (all_spells ~= nil) then return all_spells; end
    all_spells = {};
    local seen = {};
    for id = 1, 1024 do
        local sp = rm:GetSpellById(id);
        local n = sp and sp.Name[1];
        if (n ~= nil and n ~= '' and n ~= '.' and not seen[n]) then
            seen[n] = true;
            all_spells[#all_spells + 1] = { id = id, name = n, low = n:lower(), index = sp.Index };
        end
    end
    table.sort(all_spells, function (a, b) return a.low < b.low; end);
    return all_spells;
end
local pick_key, pick_ids = nil, {};
local function picked_spell_ids()
    local l = cfg.timers_rc_spell_list or '|';
    if (l ~= pick_key) then
        pick_key, pick_ids = l, {};
        for _, e in ipairs(M.spells()) do if (listed(l, e.name)) then pick_ids[#pick_ids + 1] = e; end end
    end
    return pick_ids;
end

function M.rc_seen()
    local out = {};
    for n, c in pairs(seen_rc) do if (c ~= 'spells') then out[#out + 1] = { name = n, cat = c }; end end
    table.sort(out, function (a, b) if (a.cat ~= b.cat) then return a.cat < b.cat; end return a.name < b.name; end);
    return out;
end
function M.rc_listed(list, name) return listed(list, name); end

-- for the settings page buff picker: { id, name, low, kind } lists. Debuffs are left out (they have their strip).
M.KIND_LABEL = { song = 'Song', roll = 'Roll', sp = 'SP', ja = 'Job ability', magic = 'Magic', other = 'Other' };
local function buff_entry(id)
    local n = rm:GetString('buffs.names', id);
    if (n == nil or n == '' or n == '.' or n == '(None)') then return nil; end
    return { id = id, name = n, low = n:lower(), kind = KIND[id] or 'other' };
end
local all_buffs = nil;
function M.buffs_all()   -- every named status id 1-1023 but debuffs, by name (read once, on the first search)
    if (all_buffs ~= nil) then return all_buffs; end
    all_buffs = {};
    for id = 1, 1023 do
        if (KIND[id] ~= 'debuff') then
            local e = buff_entry(id);
            if (e ~= nil) then all_buffs[#all_buffs + 1] = e; end
        end
    end
    table.sort(all_buffs, function (a, b) if (a.low ~= b.low) then return a.low < b.low; end return a.id < b.id; end);
    return all_buffs;
end
local seen_list, seen_list_ver = {}, -1;
function M.buffs_seen()
    if (seen_list_ver == seen_ver) then return seen_list; end
    seen_list, seen_list_ver = {}, seen_ver;
    for id in pairs(seen_buff) do local e = buff_entry(id); if (e ~= nil) then seen_list[#seen_list + 1] = e; end end
    table.sort(seen_list, function (a, b) if (a.low ~= b.low) then return a.low < b.low; end return a.id < b.id; end);
    return seen_list;
end
function M.buff_entry(id) return buff_entry(id); end
function M.rc_toggle(list, name)
    list = (type(list) == 'string' and list ~= '') and list or '|';
    if (listed(list, name)) then return (list:gsub('|' .. name:gsub('%p', '%%%0') .. '|', '|', 1)); end
    return list .. name .. '|';
end
local rnames = {};
-- an ability by its recast timer id. rm:GetAbilityByTimerId finds none for some (dev 12-20: Diffusion 184, Unbridled
-- Learning 81 showed "Recast 184" with no icon), so on a miss every ability is read once and kept by its RecastTimerId
-- (the first named one per timer; party.lua's crew list does the same in steps).
local tidmap = nil;   -- timer id -> ability id
local function ab_by_tid(id)
    local a = rm:GetAbilityByTimerId(id);
    if (a ~= nil and a.Name[1] ~= nil and a.Name[1] ~= '') then return a; end
    if (tidmap == nil) then
        tidmap = {};
        for i = 0, 2048 do
            local b = rm:GetAbilityById(i);
            if (b ~= nil and b.RecastTimerId ~= nil and tidmap[b.RecastTimerId] == nil and b.Name[1] ~= nil and b.Name[1] ~= '') then
                tidmap[b.RecastTimerId] = i;
            end
        end
    end
    local i = tidmap[id];
    return i ~= nil and rm:GetAbilityById(i) or nil;
end
-- shared timers named for the group, not the first ability found on them
local RC_NAME = { [231] = 'Stratagems', [195] = 'Quick Draw', [102] = 'Ready', [173] = 'Blood Pact: Rage', [174] = 'Blood Pact: Ward' };
local function ab_name(id, slot)
    if (slot == 0) then return 'SP1 (1-hour)'; end
    if (id == 254) then return 'SP2'; end
    if (RC_NAME[id] ~= nil) then return RC_NAME[id]; end
    local k = 'a' .. id;
    local n = rnames[k];
    if (n == nil) then
        local a = ab_by_tid(id);
        n = (a ~= nil and a.Name[1] ~= nil and a.Name[1] ~= '') and a.Name[1] or ('Recast %d'):fmt(id);
        rnames[k] = n;
    end
    return n;
end

-- (read twice a second: these reused, not made each read)
local LIVE = {};      -- keys read this time
local AKEY = setmetatable({}, { __index = function (t, id) local k = 'a' .. id; t[id] = k; return k; end });
local SKEY = setmetatable({}, { __index = function (t, id) local k = 's' .. id; t[id] = k; return k; end });
local function put(now, k, name, cat, t, tid, c1, c2)
    local s = t / 60;
    seen_rc[name] = cat;
    local r = rcs[k];
    if (r == nil or r.back ~= nil or s > (r.endt - now) + 1) then r = { name = name, cat = cat, full = s }; rcs[k] = r; end
    r.tid, r.c1, r.c2 = tid, c1, c2;
    if (s > r.full) then r.full = s; end
    r.endt = now + s;
    LIVE[k] = true;
end
local function rc_order(a, b)
    if ((a.back ~= nil) ~= (b.back ~= nil)) then return a.back ~= nil; end   -- READY first
    if (a.endt ~= b.endt) then return a.endt < b.endt; end
    return a.name < b.name;
end

local function read_recasts(now)
    local rc = AshitaCore:GetMemoryManager():GetRecast();
    if (rc == nil) then return; end
    local live = LIVE;
    for k in pairs(live) do live[k] = nil; end
    for slot = 0, 31 do
        local id, t = rc:GetAbilityTimerId(slot), rc:GetAbilityTimer(slot);
        if ((id ~= 0 or slot == 0) and t ~= nil and t > 0 and t < 0xFFFF0000) then
            local cat = (slot == 0 or id == 254) and 'sp' or (PET_TIMER[id] and 'pet' or 'ja');
            put(now, AKEY[id], ab_name(id, slot), cat, t, id, rc:GetAbilityCalc1(slot) or 0, rc:GetAbilityCalc2(slot) or 0);
        end
    end
    if (cfg.timers_rc_spells == true) then
        for _, e in ipairs(picked_spell_ids()) do
            local t = rc:GetSpellTimer(e.index);   -- by the spell's Index, as modules/bar.lua spell_recast
            if (t ~= nil and t > 0) then put(now, SKEY[e.index], e.name, 'spells', t); end
        end
    end
    local hold = tonumber(cfg.timers_rc_ready) or 5;
    local n = 0;
    for k, r in pairs(rcs) do
        if (not live[k] and r.back == nil) then r.back = now; end
        if (r.back ~= nil and now - r.back >= hold) then rcs[k] = nil;
        elseif (rc_shown(r)) then n = n + 1; rlist[n] = r; end
    end
    for i = #rlist, n + 1, -1 do rlist[i] = nil; end
    table.sort(rlist, rc_order);
end

local SEEN, KEEP = {}, {};   -- reused each read (KEEP and inst swap)
local IKEY = {};             -- id -> { [n] = 'id:n' }
local function ikey(id, n)
    local t = IKEY[id];
    if (t == nil) then t = {}; IKEY[id] = t; end
    local k = t[n];
    if (k == nil) then k = id .. ':' .. n; t[n] = k; end
    return k;
end
local function row_at(list, n)   -- the list's n-th row table, reused
    local r = list[n];
    if (r == nil) then r = {}; list[n] = r; end
    return r;
end
local function buff_order(a, b)
    local oa, ob = ORDER[a.kind] or 9, ORDER[b.kind] or 9;
    if (oa ~= ob) then return oa < ob; end
    return a.endt < b.endt;
end

local function read(now)
    local n = BT.readSelf(ids, secs);
    local seen, nrow, ndeb, keep = SEEN, 0, 0, KEEP;
    for k in pairs(seen) do seen[k] = nil; end
    for k in pairs(keep) do keep[k] = nil; end
    for i = 1, n do
        local id, s = ids[i], secs[i];
        seen[id] = (seen[id] or 0) + 1;
        local key = ikey(id, seen[id]);
        local kind = KIND[id] or 'other';
        if (s >= 0 and kind ~= 'debuff' and not seen_buff[id]) then seen_buff[id] = true; seen_ver = seen_ver + 1; end
        local it = inst[key];
        if (s >= 0) then
            if (it == nil or s > it.last + 1) then  -- new / refreshed
                -- put on again while nearly out, to a short timer: kept up by something in a cycle (as the
                -- screenshots showed: a few seconds a time). Shown steady, not a bar refilling every few seconds
                local cycle = (it ~= nil) and (it.last <= 10) and (s <= 15);
                it = { full = math.max(s, 1), cycle = cycle or nil };
                inst[key] = it;
            end
            it.last = s;
        end
        keep[key] = it;
        local r = nil;
        if (kind == 'debuff') then ndeb = ndeb + 1; r = row_at(debs, ndeb);
        elseif (s >= 0) then nrow = nrow + 1; r = row_at(rows, nrow); end
        if (r ~= nil) then
            r.id, r.kind, r.endt, r.full, r.cycle = id, kind, (s >= 0) and (now + s) or nil, it and it.full or 0, it and it.cycle;
        end
    end
    KEEP, inst = inst, keep;
    for i = #rows, nrow + 1, -1 do rows[i] = nil; end
    for i = #debs, ndeb + 1, -1 do debs[i] = nil; end
    table.sort(rows, buff_order);
end

------------------------------------------------------------
-- draw
------------------------------------------------------------
local V1, V2, UV0, UV1, VS = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 }, { 0, 0 };
local p_open = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoSavedSettings);
local PAD = { 6, 5 };

local C = {
    plate = theme.u32(12, 14, 18, 150),
    track = theme.u32(255, 255, 255, 22),
    txt   = theme.u32(232, 236, 240),
    dim   = theme.u32(170, 176, 186),
    warn  = theme.u32(255, 190, 90),
    red   = theme.u32(235, 70, 60),
    redbg = theme.u32(60, 10, 10, 170),
    ready = theme.u32(120, 230, 150),
    rc    = theme.u32(120, 220, 210),
};
-- bar colour per kind
local KCOL = {
    song  = theme.u32(120, 200, 255), roll = theme.u32(255, 200, 80), sp = theme.u32(255, 120, 200),
    ja    = theme.u32(140, 230, 140), magic = theme.u32(170, 150, 255), other = theme.u32(190, 195, 205),
    debuff = theme.u32(235, 70, 60),
};

local function fmt(s)
    if (s >= 3600) then return ('%dh%02d'):fmt(math.floor(s / 3600), math.floor(s % 3600 / 60)); end
    if (s >= 60) then return ('%d:%02d'):fmt(math.floor(s / 60), math.floor(s % 60)); end
    return ('%d'):fmt(math.ceil(s));
end
-- short form for narrow columns: 2h, 23m, 38s (the exact time is in the hover tip)
local function fmts(s)
    if (s >= 3600) then return ('%dh'):fmt(math.floor(s / 3600)); end
    if (s >= 60) then return ('%dm'):fmt(math.floor(s / 60)); end
    return ('%ds'):fmt(math.ceil(s));
end
-- Right-click one of your buffs to cancel it (dev 12-27, as HealsCodes/statustimers): the client's own
-- request, C -> S 0x0F1 GP_CLI_COMMAND_BUFFCANCEL, 8 bytes, BuffNo (uint16) at 0x04 (atom0s/XiPackets
-- world/client/0x00F1). It names the kind of buff only: with two of the same up, the server picks. Only one the client
-- lets you cancel (CanCancel in its status icon data, as statustimers checks), and never a sample or a debuff.
local ccan = {};    -- status id -> CanCancel
local press = nil;  -- the icon the button went down on: { id, x, y }
local cids, csecs = {}, {};
local function can_cancel(r)
    if (r == nil or snap.all or r.id == nil or r.id <= 0 or r.id >= 0x400 or r.id == 255) then return false; end
    local mine = false;
    for i = 1, #rows do if (rows[i] == r) then mine = true; break; end end
    if (not mine) then return false; end
    local c = ccan[r.id];
    if (c == nil) then
        local ok, v = pcall(function () return AshitaCore:GetResourceManager():GetStatusIconByIndex(r.id).CanCancel; end);
        if (not ok or v == nil) then return false; end   -- (not known: asked again next time)
        c = v ~= 0 and v ~= false;
        ccan[r.id] = c;
    end
    return c;
end
local function send_cancel(id)
    for i = 1, BT.readSelf(cids, csecs) do
        if (cids[i] == id) then   -- still up
            AshitaCore:GetPacketManager():AddOutgoingPacket(0x0F1, { 0x00, 0x00, 0x00, 0x00, bit.band(id, 0xFF), bit.rshift(id, 8), 0x00, 0x00 });
            return true;
        end
    end
    return false;
end
-- the mouse is on buff r's icon at x, y (its window takes the click): cancelled when the button goes down and up on it
local function cancel_click(r, x, y)
    x, y = math.floor(x), math.floor(y);
    if (imgui.IsMouseClicked(1)) then press = { r.id, x, y };
    elseif (imgui.IsMouseReleased(1) and press ~= nil) then
        local p = press;
        press = nil;
        if (p[1] == r.id and p[2] == x and p[3] == y) then send_cancel(r.id); end
    end
end
-- each frame: a press let go somewhere else is over
local function press_tick()
    if (press ~= nil and not imgui.IsMouseDown(1) and not imgui.IsMouseReleased(1)) then press = nil; end
end
local CANCEL = 'Right-click to cancel';

-- hover tip for a row: full name and exact time, while the mouse is over the row (x1, y1, x2, y2). r: a buff of yours
local tipn, tipt, tipc;
local function hover(x1, y1, x2, y2, name, t, r)
    if (tipn ~= nil or not imgui.IsWindowHovered()) then return; end
    local mx, my = imgui.GetMousePos();
    if (mx >= x1 and mx < x2 and my >= y1 and my < y2) then
        tipn, tipt = name, t;
        tipc = r ~= nil and can_cancel(r);
        if (tipc) then cancel_click(r, x1, y1); end
    end
end
local function show_tip()
    if (tipn == nil) then return; end
    local s = (tipt ~= nil and tipt ~= '') and (tipn .. '  ' .. tipt) or tipn;
    if (tipc) then s = s .. '\n' .. CANCEL; end
    imgui.SetTooltip((s:gsub('%%', '%%%%')));
    tipn, tipt = nil, nil;
end

local function rect(dl, x1, y1, x2, y2, c, r)
    V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y2;
    if (r) then DL.AddRectFilled(dl, V1, V2, c, r); else DL.AddRectFilled(dl, V1, V2, c); end
end

local dragging, held = {}, {};
-- Move windows: each box's name over its outline, as the other windows have (dev 12-28)
local BOX_NAME = { ['##meebui_timers'] = 'buffs', ['##meebui_timers_deb'] = 'debuffs', ['##meebui_timers_rc'] = 'recasts' };
-- A window at cfg[kx], cfg[ky]; draggable while unlocked (position saved on release by save_fn).
-- h given: an anchored window, placed every frame at cfg[kx] - ox, cfg[ky] - h except while the mouse holds it;
-- on release cfg[kx], cfg[ky] are saved the same way. h = its height: cfg[ky] is its bottom edge (grows upward);
-- h = 0: its top. ox: how far it reaches left of cfg[kx] (columns added on the left).
local function begin_win(id, kx, ky, save_fn, h, ox)
    local locked = (cfg.timers_locked ~= false or snap.held()) and not snap.all;
    ox = ox or 0;
    if (h ~= nil) then
        if (locked or not held[id]) then
            V1[1], V1[2] = (cfg[kx] or 600) - ox, (cfg[ky] or 300) - h;
            imgui.SetNextWindowPos(V1, ImGuiCond_Always);
        end
    elseif (locked or not (dragging[id] == 'moved' and imgui.IsMouseDown(0))) then   -- (unlocked too: Undo, Reset or a character switch moves it)
        V1[1], V1[2] = cfg[kx] or 600, cfg[ky] or 300;
        imgui.SetNextWindowPos(V1, ImGuiCond_Always);
    end
    snap.pre(id, true, (h or 0) > 0, ox > 0);   -- dragged: where it snaps; attached: on that edge (wins over the place above)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, PAD);
    p_open[1] = true;
    local flags = locked and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    local open = imgui.Begin(id, p_open, flags);
    if (open and hilite.want('timers')) then hilite.add_window(); end
    if (open) then snap.post(id, not locked); end
    if (open and snap.all and BOX_NAME[id] ~= nil) then
        local lx, ly = imgui.GetWindowPos();
        local lw, lh = imgui.GetWindowSize();
        snap.label(lx, ly, BOX_NAME[id], lw, lh);
    end
    if (open and not locked and h ~= nil) then
        if (not held[id] and imgui.IsWindowHovered() and imgui.IsMouseClicked(0)) then held[id] = true; end
        if (held[id]) then
            local wx, wy = imgui.GetWindowPos();
            local nx, nb = math.floor(wx + ox + 0.5), math.floor(wy + h + 0.5);
            if (nx ~= cfg[kx] or nb ~= cfg[ky]) then cfg[kx], cfg[ky] = nx, nb; held[id] = 'moved'; end
            if (not imgui.IsMouseDown(0)) then
                if (held[id] == 'moved') then save_fn(); end
                held[id] = false;
            end
        end
    elseif (open and not locked) then
        local wx, wy = imgui.GetWindowPos();
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        if (nx ~= cfg[kx] or ny ~= cfg[ky]) then cfg[kx], cfg[ky] = nx, ny; dragging[id] = 'moved'; end
        if (dragging[id] == 'moved' and imgui.IsMouseReleased(0)) then dragging[id] = true; save_fn(); end
        if (not dragging[id]) then dragging[id] = true; end
    end
    return open;
end
local function end_win()
    imgui.End();
    imgui.PopStyleVar(1);
end

-- a name cut to max px (ending '..') so it never runs into the time at the row's right; cached per name and width
local fitc, fitn = {}, 0;
local function fit(name, max)
    local key = name .. '\0' .. math.floor(max) .. '\0' .. imgui.GetFontSize();
    local v = fitc[key];
    if (v ~= nil) then return v; end
    v = name;
    if ((imgui.CalcTextSize(v) or 0) > max) then
        local n = #name;
        while (n > 1 and (imgui.CalcTextSize(name:sub(1, n) .. '..') or 0) > max) do n = n - 1; end
        v = name:sub(1, n):gsub('%s+$', '') .. '..';
    end
    fitn = fitn + 1;
    if (fitn > 2000) then fitc, fitn = {}, 0; end   -- (the width moves with the time's text: keys pile up)
    fitc[key] = v;
    return v;
end

-- a name made to fit max px by shortening its words, not cutting its end: left to right, each long word to its first
-- 4 letters and a dot (Flourishes III -> Flou. III), then 3; numerals (III, 2) stay; fit() if that is not enough
local shortc, shortn = {}, 0;
local function short(name, max)
    if ((imgui.CalcTextSize(name) or 0) <= max) then return name; end
    if (max < (imgui.CalcTextSize('Abc.') or 0)) then return ''; end   -- no room even for a short word: no name
    local key = name .. '\0' .. math.floor(max) .. '\0' .. imgui.GetFontSize();
    local v = shortc[key];
    if (v ~= nil) then return v; end
    local words = {};
    for wd in name:gmatch('%S+') do words[#words + 1] = wd; end
    for _, n in ipairs({ 4, 3 }) do
        for i, wd in ipairs(words) do
            local core = wd:gsub('[%.:,]+$', '');
            if (#core > n + 1 and not core:match('^[IVX]+$') and not core:match('%d')) then
                words[i] = core:sub(1, n) .. '.';
                v = table.concat(words, ' ');
                if ((imgui.CalcTextSize(v) or 0) <= max) then break; end
                v = nil;
            end
        end
        if (v ~= nil) then break; end
    end
    v = v or fit(table.concat(words, ' '), max);
    shortn = shortn + 1;
    if (shortn > 2000) then shortc, shortn = {}, 0; end
    shortc[key] = v;
    return v;
end

-- per-buff picks: cfg.timers_buff_mode 'all' (all but hidden) / 'only' (only ticked); lists '|id|id|'
-- (timers_buff_hide / timers_buff_only), read into a set once per list change, not per frame
local bset_key, bset_mode, bset = nil, nil, {};
-- whole groups ('|g.song|' in the same lists): a kind (timerdata.lua), or a set of status ids
-- (of: the kind they are; Windower Resources buffs.lua: 300-307 Fire..Dark Maneuver, 523-530 Ignis..Tenebrae, 178-185 / 589-596 Firestorm..Voidstorm I / II)
local function id_range(a, b, t) t = t or {}; for i = a, b do t[i] = true; end return t; end
M.GROUPS = {
    { key = 'song', label = 'All songs', kind = 'song' }, { key = 'roll', label = 'All rolls', kind = 'roll' },
    { key = 'sp', label = 'All SP abilities', kind = 'sp' }, { key = 'ja', label = 'All job abilities', kind = 'ja' },
    { key = 'magic', label = 'All magic buffs', kind = 'magic' }, { key = 'other', label = 'All other', kind = 'other' },
    { key = 'maneuver', label = 'Maneuvers', of = 'other', set = id_range(300, 307) }, { key = 'rune', label = 'Runes', of = 'ja', set = id_range(523, 530) },
    { key = 'storm', label = 'Storms', of = 'magic', set = id_range(589, 596, id_range(178, 185)) },
};
function M.group_has(g, id) return g.set ~= nil and g.set[id] == true; end
local GROUP = {};
for _, g in ipairs(M.GROUPS) do GROUP[g.key] = g; end
local function in_group(g, id)
    if (g.kind ~= nil) then return (KIND[id] or 'other') == g.kind; end
    return g.set[id] == true;
end
local bgrp = {};
local function buff_pick_ok(id)
    local mode = cfg.timers_buff_mode or 'all';
    local l = (mode == 'only') and cfg.timers_buff_only or cfg.timers_buff_hide;
    if (l ~= bset_key or mode ~= bset_mode) then
        bset_key, bset_mode, bset, bgrp = l, mode, {}, {};
        if (type(l) == 'string') then
            for n in l:gmatch('%d+') do bset[tonumber(n)] = true; end
            for k in l:gmatch('|g%.(%a+)') do if (GROUP[k] ~= nil) then bgrp[#bgrp + 1] = GROUP[k]; end end
        end
    end
    local hit = bset[id] == true;
    if (not hit) then for i = 1, #bgrp do if (in_group(bgrp[i], id)) then hit = true; break; end end end
    if (mode == 'only') then return hit; end
    return not hit;
end

local SHOWN = {};
local KEY = { song = 'timers_song', roll = 'timers_roll', sp = 'timers_sp', ja = 'timers_ja', magic = 'timers_magic',
    other = 'timers_other', debuff = 'timers_debuff' };
-- Test mode (M.test, set on the Timers page, off as soon as that page is left; also on while Move windows is): lots of sample timers that count
-- down on a loop, the count going up and down every 1.5 s, so each box shows how it grows and shrinks
M.test = false;
-- the narrowest each list box can be drawn, by its Width key (unscaled, like the Width setting): the settings page
-- stops Width there
M.minw = {};
local TB = { { 33, 'magic', 180 }, { 40, 'magic', 1800 }, { 41, 'magic', 1800 }, { 116, 'magic', 180 }, { 43, 'magic', 150 },
    { 42, 'magic', 60 }, { 195, 'song', 120 }, { 196, 'song', 120 }, { 198, 'song', 120 }, { 214, 'song', 120 },
    { 310, 'roll', 300 }, { 311, 'roll', 300 }, { 312, 'roll', 300 }, { 56, 'ja', 180 }, { 44, 'sp', 45 }, { 251, 'other', 1800 } };
local TR = { { 'Reverse Flourish', 30 }, { 'Flourishes III', 90 }, { 'Saber Dance', 180 }, { 'Contradance', 300 },
    { 'No Foot Rise', 180 }, { 'Presto', 30 }, { 'Climactic Flourish', 90 }, { 'Berserk', 300 }, { 'Jump', 60 }, { 'High Jump', 120 } };
local TD = { 4, 15, 13, 3, 5, 6, 12, 134 };
local tbl = { b = {}, r = {}, d = {} };
local function test_n(nmax, now)
    local t = math.floor(now / 1.5) % (2 * nmax);
    return math.max(1, (t <= nmax) and t or (2 * nmax - t));
end
local function test_list(which, now, fixed)
    local out, n = tbl[which], 0;
    local function cnt(nmax) return fixed and math.min(fixed, nmax) or test_n(nmax, now); end
    if (which == 'b') then
        n = cnt(#TB);
        for i = 1, n do
            local e = TB[i];
            local r = out[i] or {}; out[i] = r;
            r.id, r.kind, r.full = e[1], e[2], e[3];
            r.endt = now + e[3] - ((now + i * 7) % e[3]);
        end
    elseif (which == 'r') then
        n = cnt(#TR);
        for i = 1, n do
            local e = TR[i];
            local r = out[i] or {}; out[i] = r;
            r.name, r.full, r.back, r.pv = e[1], e[2], nil, nil;
            r.endt = now + e[2] - ((now + i * 5) % e[2]);
        end
        table.sort(out, function (a, b) return a.endt < b.endt; end);
    else
        n = cnt(#TD);
        for i = 1, n do
            local r = out[i] or {}; out[i] = r;
            r.id, r.kind, r.full = TD[i], 'debuff', 60;
            r.endt = now + 60 - ((now + i * 9) % 60);
        end
    end
    for i = #out, n + 1, -1 do out[i] = nil; end
    return out;
end
-- Move windows on: the real list as it is, or (none) a steady 3 samples, so each box keeps the size it has in play and
-- what is attached to it stays put (the looping samples, Test mode only, grow and shrink it)
local function shown(which, now, real, test)
    if (M.test or test) then return test_list(which, now); end
    if (snap.all) then return (#real > 0) and real or test_list(which, now, 3); end
    return real;
end

-- recast icons: the hotbar's pictures (modules/hotbar.lua action_icon: abilities/<Id - 0x200>.png, spells/<Index>.png,
-- SP: 1hr.png); an ability by its timer id, a spell by its name, else the name as an ability then a spell (samples)
local hb = nil;   -- modules/hotbar, loaded on first use (meebui.lua loads it before this)
local rcic = {};  -- key -> texture entry, or false: none
local function rc_icon(r)
    local key = r.tid and AKEY[r.tid] or r.name;
    local e = rcic[key];
    if (e ~= nil) then return e or nil; end
    if (hb == nil) then local ok, m = pcall(require, 'modules/hotbar'); hb = (ok and type(m) == 'table') and m or false; end
    if (not hb) then return nil; end
    if (r.tid == 0 or r.tid == 254 or r.cat == 'sp') then
        e = hb.tex_from_file('abilities/1hr.png');
    elseif (r.tid ~= nil) then
        local a = ab_by_tid(r.tid);
        e = a and hb.action_icon('ja', a);
    else
        local a = (r.cat ~= 'spells') and rm:GetAbilityByName(r.name, 0) or nil;
        if (a ~= nil) then e = hb.action_icon('ja', a);
        else local sp = rm:GetSpellByName(r.name, 0); e = sp and hb.action_icon('ma', sp); end
    end
    rcic[key] = e or false;
    return e or nil;
end
-- draws r's icon in the square x, y, sz (a pack icon: the square centre of its art, above its label strip, as the
-- hotbar does); false when it has none
local UA, UB = { 0, 0 }, { 1, 1 };
local function rc_img(dl, r, x, y, sz, tint)
    local e = rc_icon(r);
    if (e == nil) then return false; end
    local a = e.pack and e.art or 1;
    UA[1], UA[2], UB[1], UB[2] = (1 - a) / 2, 0, (1 + a) / 2, a;
    V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
    DL.AddImage(dl, e.ptr, V1, V2, UA, UB, tint);
    return true;
end

-- Box colour (buffs, debuffs, recasts), so they tell apart at a glance: a wash over the box and the stripe on its left
-- edge (Look > Panels > Kind stripe), drawn over the plate so it shows with any panel style or own panel colour.
-- Theme (default): the colour preset's own (buffs its full-HP green, debuffs its low-HP red, recasts its job ability
-- blue), or a swatch of the preset (timers_bcol_sw ...); own: cfg timers_bcol / timers_dcol / timers_rccol { r, g, b }
-- 0 - 1 with timers_bcol_on / ... _on (theme.opt_u32).
local ACC = { b = { 'timers_bcol', 'HP' }, d = { 'timers_dcol', 'DEAD' }, r = { 'timers_rccol', 'MENU_JA' } };
function M.accent(which)
    local a = ACC[which];
    if (a == nil) then return nil; end
    local u = theme.opt_u32(cfg, a[1], nil);
    if (u ~= nil) then return u; end
    if (a[2] == 'HP') then return theme.HP_U32 and theme.HP_U32[100]; end
    return theme.U[a[2]];
end
local AV1, AV2 = { 0, 0 }, { 0, 0 };
-- A box's card: the plate, then its accent wash and stripe, times its Background (timers_bg_b / _d / _r, 0-100 %;
-- 0: no card). box: 'b' buffs, 'd' debuffs, 'r' recasts.
function M.card(dl, x1, y1, x2, y2, col, acc, box)
    local m = (tonumber(cfg['timers_bg_' .. (box or 'b')]) or 100) / 100;
    if (m <= 0) then return; end
    theme.plate(dl, x1, y1, x2, y2, col, 'timers', m);
    if (acc == nil) then return; end
    AV1[1], AV1[2], AV2[1], AV2[2] = x1, y1, x2, y2;
    DL.AddRectFilled(dl, AV1, AV2, theme.scale_alpha(acc, 0.28 * m), theme.panel_round or 4);
    if (theme.panel_stripe) then
        AV1[1], AV1[2], AV2[1], AV2[2] = x1, y1 + 2, x1 + theme.px(3), y2 - 2;
        DL.AddRectFilled(dl, AV1, AV2, theme.scale_alpha(acc, m));
    end
end

-- Fixed size (timers_bfix / timers_dfix / timers_rcfix): the box is a card of one size whatever comes and goes. List:
-- Rows per column x Columns; Row of icons: Icons per row x Rows (timers_bfixn / timers_dfixn / timers_rcfixn); hidden
-- with nothing in it (Test mode and Move windows show it full of samples), and when more come than fit it only grows longer, never wider: a Row of icons adds
-- rows, a List adds rows to each of its columns (col true). Returns per, lines (nil: not fixed).
local function card(pre, per, n, def, col)
    if (pre == nil or cfg[pre .. 'fix'] ~= true) then return nil; end
    if (per < 1) then per = def; end
    local m = math.max(1, math.floor(tonumber(cfg[pre .. 'fixn']) or 2));
    if (col) then return math.max(per, math.ceil(n / m)), m; end
    return per, math.max(m, math.ceil(n / per));
end

-- "Row of icons" mode (timers_bmode / timers_rcmode 'bar'): cells side by side, the time under each, more than
-- perrow go on in another row. o: id, list, cw, ch (cell size), perrow, up / left (Grow upward / leftward),
-- kx, krx, ky, kby (cfg keys: left edge, right edge, top, bottom), plate (colour), cell(dl, r, x, y) -> name, exact time,
-- pre (cfg key start for Fixed size: timers_b / timers_rc).
-- Returns the box's outer width and height (for the Grow upward / leftward ticks to keep it in place).
local SMALL_T = 0.72;   -- the time under a small icon: this much of the text size
-- (icons under 24 px: the time in the small text of the self bar's row, so '14m' and '57m' stay apart)
local function small_time(sz) return (sz < theme.px(24)) and theme.time_push(SMALL_T, sz + theme.px(6) - 1) or false; end
local function time_h(sz) local fp = small_time(sz); local h = imgui.GetFontSize(); theme.font_pop(fp); return h; end
local function strip(o, save_fn)
    local list, n = o.list, #o.list;
    local gap, vgap = theme.px(6), theme.px(4);
    local perrow = (o.perrow >= 1) and o.perrow or n;
    local nr, ncol = math.ceil(n / perrow), math.min(n, perrow);
    local fp, fl = card(o.pre, o.perrow, n, 8);
    if (fp ~= nil) then perrow, nr, ncol = fp, fl, fp; end
    VS[1], VS[2] = ncol * o.cw + (ncol - 1) * gap, nr * o.ch + (nr - 1) * vgap;
    local ow, oh = VS[1] + PAD[1] * 2, VS[2] + PAD[2] * 2;
    if (o.up and cfg[o.kby] == nil) then cfg[o.kby] = (cfg[o.ky] or 300) + oh; save_fn(); end
    if (o.left) then
        if (cfg[o.krx] == nil) then cfg[o.krx] = (cfg[o.kx] or 600) + ow; save_fn(); end
        cfg[o.kx] = cfg[o.krx] - ow;   -- the left edge follows, for the list mode
    end
    if (begin_win(o.id, o.left and o.krx or o.kx, o.up and o.kby or o.ky, save_fn, o.up and oh or 0, o.left and ow or 0)) then
        local dl = imgui.GetWindowDrawList();
        local x0, y0 = imgui.GetCursorScreenPos();
        local bw = VS[1];
        local wx, wy = imgui.GetWindowPos();
        M.card(dl, wx, wy, x0 + VS[1] + PAD[1], y0 + VS[2] + PAD[2], o.plate, o.acc, o.box);
        imgui.Dummy(VS);
        for k, r in ipairs(list) do
            local row, col = math.floor((k - 1) / perrow), (k - 1) % perrow;
            local x = o.left and (x0 + bw - o.cw - col * (o.cw + gap)) or (x0 + col * (o.cw + gap));
            local y = y0 + (o.up and (nr - 1 - row) or row) * (o.ch + vgap);
            local fp = small_time(o.cw);
            local name, t = o.cell(dl, r, x, y);
            theme.font_pop(fp);
            hover(x, y, x + o.cw, y + o.ch, name, t, (o.box == 'b') and r or nil);
        end
        show_tip();
    end
    end_win();
    return ow, oh;
end

local function draw_buff_strip(now, save_fn, shown)
    local sz = theme.px(tonumber(cfg.timers_bsize) or 32);
    local fs = time_h(sz);
    local warn = tonumber(cfg.timers_warn) or 10;
    M.b_w, M.b_h = strip({ id = '##meebui_timers', list = shown, cw = sz, ch = sz + fs + 2, pre = 'timers_b',
        perrow = math.floor(tonumber(cfg.timers_rows) or 0), up = cfg.timers_up == true, left = cfg.timers_bleft == true,
        kx = 'timers_x', krx = 'timers_brx', ky = 'timers_y', kby = 'timers_by', plate = C.plate, acc = M.accent('b'), box = 'b',
        cell = function (dl, r, x, y)
            local left = math.max(0, r.endt - now);
            local ic = icon(r.id);
            if (ic ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            end
            -- time left as a thin bar in the kind colour along the icon's bottom
            local frac = r.cycle and 1 or ((r.full > 0) and math.min(1, left / r.full) or 0);
            local by = y + sz - theme.px(3);
            rect(dl, x, by, x + sz, y + sz, C.track);
            if (frac > 0) then rect(dl, x, by, x + sz * frac, y + sz, KCOL[r.kind] or KCOL.other); end
            local t = r.cycle and 'on' or fmts(left);
            local tw = imgui.CalcTextSize(t) or 0;
            theme.text_outlined(dl, x + (sz - tw) / 2, y + sz + 1, ((left <= warn) and not r.cycle) and C.warn or C.txt, t);
            return name_of(r.id), r.cycle and '' or fmt(left);
        end }, save_fn);
end

-- a list of icon rows (buff bars; debuffs in their List mode): icon, a draining bar in the kind colour, name and time.
-- o: id, kw (width), krows (rows per column), kup (Grow upward), kx, ky, kby (left, top, bottom edge keys), plate,
-- noname (icon, bar and short time only), pre (cfg key start for Fixed size: timers_b / timers_d).
-- Returns the box's outer height (for the Grow upward tick to keep it in place).
local function icon_list(now, save_fn, shown, o)
    local w = theme.px(tonumber(cfg[o.kw]) or 200);
    local fs = imgui.GetFontSize();
    -- icon size: o.ksz (0: as tall as the text); a row is as tall as the icon or the text, whichever is taller
    local isz = math.floor(fs + 4);
    local want = o.ksz and tonumber(cfg[o.ksz]) or 0;
    if (want ~= nil and want > 0) then isz = theme.px(math.max(12, want)); end   -- never so small it can't be seen
    -- Time bar (o.kbar): 'icon' (default) a line under the icon, as wide as it, so the name and time get the whole
    -- row beside it; 'text' the old bar under the name, from the icon to the row's end
    local under = cfg[o.kbar] ~= 'text';
    local uh = under and math.max(2, math.floor(isz * 0.12 + 0.5)) or 0;   -- the line's height, with the icon
    local ih = under and (isz + uh + 1) or isz;                            -- icon and its line
    local rh, gap = math.max(ih, math.floor(fs + 4)), theme.px(3);
    -- more rows than timers_rows (0: no limit) go on in another column, left to right; the columns share the one
    -- Width (the list never gets wider), each row icon, bar and short time (23m, 38s), name and exact time on hover
    local percol = math.floor(tonumber(cfg[o.krows]) or 0);
    local fp, fl = card(o.pre, percol, #shown, 4, true);
    if (percol < 1) then percol = #shown; end
    local cols = math.ceil(#shown / percol);
    local nrow = math.min(#shown, percol);
    if (fp ~= nil) then percol, cols, nrow = fp, fl, fp; end
    local fillup = fp ~= nil and cfg[o.kup] == true;   -- a card that grows upward fills from its bottom row
    local narrow, cg = cols > 1, theme.px(6);
    local lh = nrow * rh + (nrow - 1) * gap;
    -- anchored every frame (see begin_win); with Grow upward, from its bottom edge (timers_by),
    -- the first time from where the list's bottom is now
    local oh = lh + PAD[2] * 2;
    local ok;
    if (cfg[o.kup] == true) then
        if (cfg[o.kby] == nil) then cfg[o.kby] = (cfg[o.ky] or 400) + oh; save_fn(); end
        ok = begin_win(o.id, o.kx, o.kby, save_fn, oh, 0);
    else
        ok = begin_win(o.id, o.kx, o.ky, save_fn, 0, 0);
    end
    if (ok) then
        local dl = imgui.GetWindowDrawList();
        local bx0, y0 = imgui.GetCursorScreenPos();
        -- one column's width. The icon keeps its size: a tight column (narrow columns, debuffs) has the time slide
        -- over the icon's right side instead. The narrowest a column can be: the icon and a little bar, and never
        -- narrower than a short time ('88m'), so the time is never cut at the box's edge.
        local tw = theme.px(5) + math.ceil(imgui.CalcTextSize('88m') or 0) + 2;
        local cmin = math.max(isz + theme.px(9), tw);
        local wmin = cmin * cols + cg * (cols - 1);
        M.minw[o.kw] = wmin / theme.ui_scale;
        w = math.max(w, wmin);
        local cw = math.floor((w - cg * (cols - 1)) / cols);
        cw = math.max(cw, cmin);
        w = math.max(w, cw * cols + cg * (cols - 1));
        VS[1], VS[2] = w, lh;
        local x0 = bx0;
        -- plate behind (drawn with the channel order: plate first)
        local wx, wy = imgui.GetWindowPos();
        M.card(dl, wx, wy, bx0 + w + PAD[1], y0 + VS[2] + PAD[2], o.plate, o.acc, o.box);
        imgui.Dummy(VS);
        local warn = tonumber(cfg.timers_warn) or 10;
        w = cw;
        for k, r in ipairs(shown) do
            local c, j = math.floor((k - 1) / percol), (k - 1) % percol;
            x0 = bx0 + c * (w + cg);
            local y = y0 + (fillup and (nrow - 1 - j) or j) * (rh + gap);
            local left = r.endt and math.max(0, r.endt - now) or nil;   -- nil: no timer (some debuffs)
            local ic = icon(r.id);
            local iy = y + math.floor((rh - ih) / 2);
            if (ic ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x0, iy, x0 + isz, iy + isz;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            end
            local bx = x0 + isz + theme.px(5);
            local bw = w - (bx - x0);
            -- the time bar: track + drain in the kind colour, under the icon or under the text
            local frac = r.cycle and 1 or ((left ~= nil and (r.full or 0) > 0) and math.min(1, left / r.full) or 0);
            local lx, lw, by, by2 = bx, bw, y + rh - theme.px(4), y + rh;
            if (under) then lx, lw, by = x0, isz, iy + isz + 1; by2 = by + uh; end
            rect(dl, lx, by, lx + lw, by2, C.track, under and 1 or 2);
            if (frac > 0) then rect(dl, lx, by, lx + lw * frac, by2, KCOL[r.kind] or KCOL.other, under and 1 or 2); end
            local ty = under and (y + math.floor((rh - fs) / 2)) or (y - 1);   -- text: centred when the row is all its own
            local tcol = ((left ~= nil and left <= warn) and not r.cycle) and C.warn or C.txt;
            local sh = narrow or o.noname;
            local t = r.cycle and 'on' or ((left == nil) and '' or (sh and fmts(left) or fmt(left)));
            local tw = imgui.CalcTextSize(t) or 0;
            -- narrow columns (and debuffs): icon, bar and time only (the name is in the hover tip)
            if (not sh) then
                theme.text_outlined(dl, bx, ty, C.txt, fit(name_of(r.id), bw - tw - theme.px(6)));
            end
            -- right-aligned in the column: on the bar, or over the icon's right side when the bar is too short for it
            theme.text_outlined(dl, math.max(x0, bx + bw - tw), ty, tcol, t);
            hover(x0, y, x0 + w, y + rh + gap, name_of(r.id), (r.cycle or left == nil) and '' or fmt(left), (o.box == 'b') and r or nil);
        end
        show_tip();
    end
    end_win();
    return oh;
end

local function draw_buffs(now, save_fn, preview)
    local list = shown('b', now, rows);
    if (preview and #list == 0) then
        -- one or two of each kind (ids from timerdata.lua), one under the amber time
        list = { { id = 33, kind = 'magic', endt = now + 170, full = 180 }, { id = 40, kind = 'magic', endt = now + 1500, full = 1800 },
            { id = 116, kind = 'magic', endt = now + 60, full = 180 }, { id = 195, kind = 'song', endt = now + 95, full = 120 },
            { id = 214, kind = 'song', endt = now + 40, full = 120 }, { id = 310, kind = 'roll', endt = now + 8, full = 300 },
            { id = 311, kind = 'roll', endt = now + 210, full = 300 }, { id = 56, kind = 'ja', endt = now + 120, full = 180 },
            { id = 44, kind = 'sp', endt = now + 30, full = 45 } };
    end
    local shown, ns = SHOWN, 0;   -- reused each frame
    for _, r in ipairs(list) do
        if (cfg[KEY[r.kind] or ('timers_' .. r.kind)] ~= false and r.endt ~= nil and (list ~= rows or buff_pick_ok(r.id))) then
            ns = ns + 1; shown[ns] = r;
        end
    end
    for i = #shown, ns + 1, -1 do shown[i] = nil; end
    if (ns == 0) then return; end   -- empty: no card (Test mode / Move windows fill it with samples)
    if (cfg.timers_bmode == 'tbar') then return; end   -- the target bar draws them (M.self_buffs below)
    if (cfg.timers_bmode == 'bar') then return draw_buff_strip(now, save_fn, shown); end
    M.b_h = icon_list(now, save_fn, shown, { id = '##meebui_timers', kw = 'timers_w', krows = 'timers_rows', kup = 'timers_up', ksz = 'timers_lsize', pre = 'timers_b', kbar = 'timers_bbarpos',
        kx = 'timers_x', ky = 'timers_y', kby = 'timers_by', plate = C.plate, acc = M.accent('b'), box = 'b' });
end

local function draw_debuffs(now, save_fn, preview)
    local list = shown('d', now, debs);
    if (preview and #list == 0) then list = { { id = 4, kind = 'debuff', endt = now + 42, full = 60 }, { id = 15, kind = 'debuff', endt = now + 6, full = 30 }, { id = 13, kind = 'debuff', endt = now + 120, full = 180 } }; end
    if (cfg.timers_debuff == false or #list == 0) then return; end
    if (cfg.timers_dmode == 'tbar') then return; end   -- the target bar draws them (M.self_debuffs below)
    if (cfg.timers_dmode == 'list') then
        M.d_h = icon_list(now, save_fn, list, { id = '##meebui_timers_deb', kw = 'timers_dw', krows = 'timers_drow', kup = 'timers_dup',
            kx = 'timers_dx', ky = 'timers_dy', kby = 'timers_dby', plate = C.plate, acc = M.accent('d'), box = 'd', noname = true, pre = 'timers_d', kbar = 'timers_dbarpos' });
        return;
    end
    local acc = M.accent('d');
    local sz = theme.px(tonumber(cfg.timers_dsize) or 32);
    local gap, vgap = theme.px(6), theme.px(4);
    local fs = time_h(sz);
    local ch = sz + fs + 2;   -- one icon with its time under it
    local n = #list;
    -- more icons than timers_drow (0: no limit) go on in another row; Grow upward: the first row at the bottom edge
    -- (timers_dby), more rows above it; Grow leftward: the right edge (timers_drx) stays put, rows line up on it
    local perrow = math.floor(tonumber(cfg.timers_drow) or 0);
    local fp, fl = card('timers_d', perrow, n, 8);
    if (perrow < 1) then perrow = n; end
    local nr, ncol = math.ceil(n / perrow), math.min(n, perrow);
    if (fp ~= nil) then perrow, nr, ncol = fp, fl, fp; end
    local up, lft = cfg.timers_dup == true, cfg.timers_dleft == true;
    VS[1], VS[2] = ncol * sz + (ncol - 1) * gap, nr * ch + (nr - 1) * vgap;
    M.d_w, M.d_h = VS[1] + PAD[1] * 2, VS[2] + PAD[2] * 2;
    if (up and cfg.timers_dby == nil) then cfg.timers_dby = (cfg.timers_dy or 260) + M.d_h; save_fn(); end
    if (lft and cfg.timers_drx == nil) then cfg.timers_drx = (cfg.timers_dx or 900) + M.d_w; save_fn(); end
    if (lft) then cfg.timers_dx = cfg.timers_drx - M.d_w; end   -- the left edge follows, for the list mode
    -- anchored every frame (see begin_win)
    if (begin_win('##meebui_timers_deb', lft and 'timers_drx' or 'timers_dx', up and 'timers_dby' or 'timers_dy', save_fn,
            up and M.d_h or 0, lft and M.d_w or 0)) then
        local dl = imgui.GetWindowDrawList();
        local x0, y0 = imgui.GetCursorScreenPos();
        local bw = VS[1];
        local wx, wy = imgui.GetWindowPos();
        M.card(dl, wx, wy, x0 + VS[1] + PAD[1], y0 + VS[2] + PAD[2], C.plate, acc, 'd');
        imgui.Dummy(VS);
        for k, r in ipairs(list) do
            local row, col = math.floor((k - 1) / perrow), (k - 1) % perrow;
            local x = lft and (x0 + bw - sz - col * (sz + gap)) or (x0 + col * (sz + gap));
            local y = y0 + (up and (nr - 1 - row) or row) * (ch + vgap);
            local ic = icon(r.id);
            if (ic ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            end
            -- red frame; its last 10 s it pulses
            local a = 1;
            local left = r.endt and math.max(0, r.endt - now) or nil;
            if (left ~= nil and left <= 10) then a = 0.45 + 0.55 * math.abs(math.sin(now * 5)); end
            V1[1], V1[2], V2[1], V2[2] = x - 1, y - 1, x + sz + 1, y + sz + 1;
            DL.AddRect(dl, V1, V2, theme.scale_alpha(acc, a), 3, 0, 2);
            -- the short time under it (none: no timer); the name and exact time on hover
            if (left ~= nil) then
                local t = fmts(left);
                local fp1 = small_time(sz);
                local tw = imgui.CalcTextSize(t) or 0;
                theme.text_outlined(dl, x + (sz - tw) / 2, y + sz + 1, (left <= 10) and C.warn or C.txt, t);
                theme.font_pop(fp1);
            end
            hover(x, y, x + sz, y + ch, name_of(r.id), left and fmt(left) or '');
        end
        show_tip();
    end
    end_win();
end

-- recasts as a row of icons (the hotbar's pictures, dimmed while on recast): a bar along the icon's bottom that
-- fills back up, the short time under it; back: a green frame. No picture: the short name on a dark square.
local function draw_recast_strip(now, save_fn, list)
    local sz = theme.px(tonumber(cfg.timers_rsize) or 32);
    local fs = time_h(sz);
    local bh = theme.px(3);
    M.rc_w, M.rc_h = strip({ id = '##meebui_timers_rc', list = list, cw = sz, ch = sz + fs + 2, pre = 'timers_rc',
        perrow = math.floor(tonumber(cfg.timers_rc_rows) or 0), up = cfg.timers_rc_up == true, left = cfg.timers_rc_bleft == true,
        kx = 'timers_rx', krx = 'timers_rc_brx', ky = 'timers_ry', kby = 'timers_rby', plate = C.plate, acc = M.accent('r'), box = 'r',
        cell = function (dl, r, x, y)
            local back = r.back ~= nil;
            if (not rc_img(dl, r, x, y, sz, back and 0xFFFFFFFF or 0xFF8A8A8A)) then
                rect(dl, x, y, x + sz, y + sz, C.track, 3);
                local nm = short(r.name, sz - 2);
                local nw = imgui.CalcTextSize(nm) or 0;
                theme.text_outlined(dl, x + (sz - nw) / 2, y + (sz - fs) / 2 - bh, back and C.txt or C.dim, nm);
            end
            local by = y + sz - bh;
            local t, tcol, tip;
            if (back) then
                local a = math.max(0.5, 1 - (now - r.back) / 0.6);
                V1[1], V1[2], V2[1], V2[2] = x - 1, y - 1, x + sz + 1, y + sz + 1;
                DL.AddRect(dl, V1, V2, theme.scale_alpha(C.ready, a), 3, 0, 2);
                t, tcol, tip = '', C.ready, 'READY';
            else
                local left = math.max(0, r.endt - now);
                local av, mx, nxt = charges(r, left);
                rect(dl, x, by, x + sz, y + sz, C.track);
                if (av ~= nil) then
                    if (av > 0) then rect(dl, x, by, x + sz * av / mx, y + sz, C.ready); end
                    -- charges ready, on the icon's corner
                    local cn = tostring(av);
                    local cw_ = imgui.CalcTextSize(cn) or 0;
                    theme.text_outlined(dl, x + sz - cw_ - 2, y, (av > 0) and C.ready or C.warn, cn);
                    t, tcol, tip = fmts(nxt), C.txt, ('%d/%d  %s'):fmt(av, mx, fmt(nxt));
                else
                    local frac = (r.full > 0) and (1 - math.min(1, left / r.full)) or 0;
                    if (frac > 0) then rect(dl, x, by, x + sz * frac, y + sz, C.rc); end
                    t, tcol, tip = fmts(left), C.txt, fmt(left);
                end
            end
            if (t ~= '') then
                local tw = imgui.CalcTextSize(t) or 0;
                theme.text_outlined(dl, x + (sz - tw) / 2, y + sz + 1, tcol, t);
            end
            return r.name, tip;
        end }, save_fn);
end

local function draw_recasts(now, save_fn, preview)
    -- the Timers page previews it even while it is off, so its place and look can be set first
    if (cfg.timers_rc == false and not preview) then return; end
    local list = shown('r', now, rlist);
    if (preview and (#list == 0 or cfg.timers_rc == false)) then
        list = { { name = 'Meditate', endt = now, full = 60, back = now }, { name = 'Stratagems', endt = now + 50, full = 165, pv = { 3, 5, 17, 33 } },
            { name = 'Hasso', endt = now + 45, full = 60 }, { name = 'Berserk', endt = now + 192, full = 300 },
            { name = 'Mighty Strikes', endt = now + 3480, full = 3600 } };
    end
    if (#list == 0) then return; end
    if (cfg.timers_rcmode == 'tbar') then return; end   -- the target bar draws them (M.self_recasts below)
    if (cfg.timers_rcmode == 'bar') then return draw_recast_strip(now, save_fn, list); end
    local fs = imgui.GetFontSize();
    local rh, gap = math.floor(fs + 4), theme.px(3);
    -- more rows than timers_rc_rows (0: no limit) go on in another column; the columns share the one Width (the box
    -- never gets wider), names shortened to fit (short()); the first (soonest) column on the right with timers_rc_left
    local percol = math.floor(tonumber(cfg.timers_rc_rows) or 0);
    local fp, fl = card('timers_rc', percol, #list, 4, true);
    if (percol < 1) then percol = #list; end
    local cols, nrow = math.ceil(#list / percol), math.min(#list, percol);
    if (fp ~= nil) then percol, cols, nrow = fp, fl, fp; end
    local fillup = fp ~= nil and cfg.timers_rc_up == true;   -- a card that grows upward fills from its bottom row
    local w = theme.px(tonumber(cfg.timers_rw) or 180);
    local cg = theme.px(6);
    local lh = nrow * rh + (nrow - 1) * gap;
    local onleft = cfg.timers_rc_left ~= false;
    local ox = 0;
    -- anchored every frame (see begin_win); with Grow upward, from its bottom edge (timers_rby),
    -- the first time from where the box's bottom is now
    M.rc_h = lh + PAD[2] * 2;
    local ok;
    if (cfg.timers_rc_up == true) then
        if (cfg.timers_rby == nil) then cfg.timers_rby = (cfg.timers_ry or 250) + M.rc_h; save_fn(); end
        ok = begin_win('##meebui_timers_rc', 'timers_rx', 'timers_rby', save_fn, M.rc_h, ox);
    else
        ok = begin_win('##meebui_timers_rc', 'timers_rx', 'timers_ry', save_fn, 0, ox);
    end
    if (ok) then
        local dl = imgui.GetWindowDrawList();
        local bx0, y0 = imgui.GetCursorScreenPos();
        -- each column at least its picture, a little bar and a short time (2m), so Width stops there
        local wmin = cols * (rh + theme.px(4) + math.ceil(imgui.CalcTextSize('88m') or 0) + 2) + cg * (cols - 1);
        M.minw.timers_rw = wmin / theme.ui_scale;
        w = math.max(w, wmin);
        VS[1], VS[2] = w, lh;
        local wx, wy = imgui.GetWindowPos();
        M.card(dl, wx, wy, bx0 + VS[1] + PAD[1], y0 + VS[2] + PAD[2], C.plate, M.accent('r'), 'r');
        imgui.Dummy(VS);
        local narrow = cols > 1;
        local cw0 = math.floor((w - cg * (cols - 1)) / cols);   -- one column's width
        for k, r in ipairs(list) do
            -- column c (0 = first, soonest), row j in it
            local c, j = math.floor((k - 1) / percol), (k - 1) % percol;
            local cx = bx0 + (onleft and (cols - 1 - c) or c) * (cw0 + cg);
            local y = y0 + (fillup and (nrow - 1 - j) or j) * (rh + gap);
            -- the hotbar's picture first (dimmed while on recast); the bar, name and time beside it
            local x0, w = cx, cw0;
            if (rc_img(dl, r, cx, y, rh, (r.back ~= nil) and 0xFFFFFFFF or 0xFF9A9A9A)) then
                x0 = cx + rh + theme.px(4);
                w = cw0 - (x0 - cx);
            end
            local by = y + rh - theme.px(4);
            local t, tcol, tip;
            if (r.back ~= nil) then
                -- back: full bar, READY, a short glow as it lands
                local a = math.max(0, 1 - (now - r.back) / 0.6);
                rect(dl, x0, by, x0 + w, y + rh, C.ready, 2);
                if (a > 0) then rect(dl, cx - 2, y - 1, cx + cw0 + 2, y + rh + 1, theme.scale_alpha(C.ready, a * 0.35), 3); end
                -- (in narrow columns the full green bar says it: no word, so the name keeps the room)
                t, tcol = narrow and '' or 'READY', C.ready;
            else
                local left = math.max(0, r.endt - now);
                local av, mx, nxt, per = charges(r, left);
                if (av ~= nil) then
                    -- charges: a dot each, along the bottom from the left. Full: filled. The next one: a ring with a
                    -- dot growing in it as it comes back. Empty: a ring (on any box colour: 3/5 reads as 5 dots).
                    -- count + time to the next
                    local pr = math.max(2.5, theme.px(3));
                    local step = math.min(2 * pr + theme.px(3), w / mx);
                    local edge = theme.scale_alpha(C.ready, 0.55);
                    V1[2] = y + rh - pr;
                    for s = 1, mx do
                        V1[1] = x0 + pr + (s - 1) * step;
                        if (s <= av) then DL.AddCircleFilled(dl, V1, pr, C.ready, 12);
                        else
                            DL.AddCircleFilled(dl, V1, pr, C.track, 12);
                            if (s == av + 1 and per > 0) then
                                local f = 1 - math.min(1, nxt / per);
                                if (f > 0) then DL.AddCircleFilled(dl, V1, pr * f, C.rc, 12); end
                            end
                            DL.AddCircle(dl, V1, pr, edge, 12, 1);
                        end
                    end
                    t, tcol = (narrow and '%d/%d %s' or '%d/%d  %s'):fmt(av, mx, narrow and fmts(nxt) or fmt(nxt)), (av > 0) and C.ready or C.warn;
                    -- a narrow column with no room for the count: the time only (the pips show the count, the tip both)
                    if (narrow and (imgui.CalcTextSize(t) or 0) > w) then t = fmts(nxt); end
                    tip = ('%d/%d  %s'):fmt(av, mx, fmt(nxt));
                else
                    local frac = (r.full > 0) and (1 - math.min(1, left / r.full)) or 0;
                    rect(dl, x0, by, x0 + w, y + rh, C.track, 2);
                    if (frac > 0) then rect(dl, x0, by, x0 + w * frac, y + rh, C.rc, 2); end
                    t, tcol = narrow and fmts(left) or fmt(left), C.txt;
                    tip = fmt(left);
                end
            end
            local tw = (t ~= '') and (imgui.CalcTextSize(t) or 0) or 0;
            local room = w - tw - theme.px(narrow and 4 or 6);
            theme.text_outlined(dl, x0, y - 1, (r.back ~= nil) and C.txt or C.dim, narrow and short(r.name, room) or fit(r.name, room));
            if (t ~= '') then theme.text_outlined(dl, x0 + w - tw, y - 1, tcol, t); end
            hover(cx, y, cx + cw0, y + rh + gap, r.name, tip or 'READY');
        end
        show_tip();
    end
    end_win();
end

-- Show as 'On target bar': the target bar (modules/bar.lua) draws your debuffs in a row of its own. The list to draw
-- (nil: none, or another Show as). preview: a sample while nothing is on you (Target bar or Timers page open).
local SELF_SAMPLE = { { id = 4, kind = 'debuff', full = 60, dt = 42 }, { id = 15, kind = 'debuff', full = 30, dt = 6 },
    { id = 13, kind = 'debuff', full = 180, dt = 120 } };
-- tbtest: the target bar's own Test mode (Target bar > Debuffs): the same looping samples as this page's
function M.self_debuffs(preview, tbtest)
    if (cfg == nil or cfg.timers_on == false or cfg.timers_debuff == false or cfg.timers_dmode ~= 'tbar') then return nil; end
    local now = os.clock();
    local list = shown('d', now, debs, tbtest);
    if (#list == 0 and (preview or M.tb_preview)) then
        for _, r in ipairs(SELF_SAMPLE) do r.endt = now + r.dt; end
        list = SELF_SAMPLE;
    end
    return (#list > 0) and list or nil;
end
-- Buffs and recasts can go on the target bar too (Show as 'On target bar'), each a row of its own under / over the
-- panel with your debuffs: buffs nearest the panel, then debuffs, then recasts.
local SELFB, SELFB_SAMPLE = {}, { { id = 33, kind = 'magic', full = 180, dt = 170 }, { id = 40, kind = 'magic', full = 1800, dt = 1500 },
    { id = 195, kind = 'song', full = 120, dt = 95 }, { id = 310, kind = 'roll', full = 300, dt = 8 } };
function M.self_buffs(preview, tbtest)
    if (cfg == nil or cfg.timers_on == false or cfg.timers_bmode ~= 'tbar') then return nil; end
    local now = os.clock();
    local list = shown('b', now, rows, tbtest);
    local n = 0;
    for _, r in ipairs(list) do
        if (cfg[KEY[r.kind] or ('timers_' .. r.kind)] ~= false and r.endt ~= nil and (list ~= rows or buff_pick_ok(r.id))) then
            n = n + 1; SELFB[n] = r;
        end
    end
    for i = #SELFB, n + 1, -1 do SELFB[i] = nil; end
    if (n == 0 and (preview or M.tb_preview)) then
        for _, r in ipairs(SELFB_SAMPLE) do r.endt = now + r.dt; end
        return SELFB_SAMPLE;
    end
    return (n > 0) and SELFB or nil;
end
local SELFR_SAMPLE = { { name = 'Berserk', full = 300, dt = 192 }, { name = 'Jump', full = 60, dt = 20 }, { name = 'Hasso', full = 60, dt = 45 } };
function M.self_recasts(preview, tbtest)
    if (cfg == nil or cfg.timers_on == false or cfg.timers_rc == false or cfg.timers_rcmode ~= 'tbar') then return nil; end
    local now = os.clock();
    local list = shown('r', now, rlist, tbtest);
    if (#list == 0 and (preview or M.tb_preview)) then
        for _, r in ipairs(SELFR_SAMPLE) do r.endt = now + r.dt; end
        return SELFR_SAMPLE;
    end
    return (#list > 0) and list or nil;
end
-- recasts come up there all the time (job abilities, or spells picked): your box with Fixed size keeps their line. Off,
-- or only SP / pet ones: a line only while something needs it
function M.self_rc_kept()
    return cfg.timers_on ~= false and cfg.timers_rc ~= false and cfg.timers_rcmode == 'tbar' and (cfg.timers_rc_ja ~= false
        or (cfg.timers_rc_spells == true and (cfg.timers_rc_spell_list or '|') ~= '|'));
end
-- One row of them at x0, y0 inside a target bar panel, laid out like the mob's debuff row (icon, its time beside it;
-- more rows past width). Hover: name and exact time (the panels take no mouse input: modules/ui's mouse position).
-- Returns the rows' height, for the panel's Dummy.
local ui;
-- times_on (Target bar > Debuffs > Timers under icons): the small time text's height added under the line
function M.self_row_h(n, width, size, times_on)
    if (not times_on) then return size; end -- one line, always (draw_self_row shrinks the icons instead)
    local fp = theme.time_push(SMALL_T, size + M.self_gap(times_on) - 1);
    local h = imgui.GetFontSize();
    theme.font_pop(fp);
    return size + h;
end
-- kind: 'd' your debuffs (default), 'b' buffs, 'r' recasts (the hotbar's picture, dimmed while on recast, a bar along
-- its bottom that fills back up, a green frame once it is back)
-- the space between icons: wider with times under them, so '14m' and '57m' do not run together
function M.self_gap(times_on) return times_on and theme.px(7) or 4; end
-- how wide n icons are drawn at full size
function M.self_w(n, size, times_on) local g = M.self_gap(times_on); return math.max(0, n * (size + g) - g); end
-- an icon's frame as a timer: a dim full frame, then `frac` of it in col, clockwise from the top centre
local FRAME_DIM = 0x50FFFFFF;
-- these panels take no mouse: while it is on a buff's icon, an empty window over that icon does, so the click cancels
-- the buff (cancel_click) and never reaches the game. True while the mouse is really on it, no window over it.
local Z_FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoMove,
    ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBringToFrontOnFocus);
local ZP, ZS, ZM = { 0, 0 }, { 0, 0 }, { 1, 1 };
local function cancel_zone(x, y, w, h, r)
    ZP[1], ZP[2], ZS[1], ZS[2] = x, y, w, h;
    imgui.PushStyleVar(ImGuiStyleVar_WindowMinSize, ZM);   -- (imgui's 32 px minimum would cover the icons beside it)
    imgui.SetNextWindowPos(ZP, ImGuiCond_Always);
    imgui.SetNextWindowSize(ZS, ImGuiCond_Always);
    local on = false;
    if (imgui.Begin('##meebui_buffclick', true, Z_FLAGS)) then
        on = imgui.IsWindowHovered();
        if (on) then cancel_click(r, x, y); end
    end
    imgui.End();
    imgui.PopStyleVar(1);
    return on;
end
function M.frame_left(dl, x, y, s, frac, col)
    local x1, y1, x2, y2 = x - 1, y - 1, x + s + 1, y + s + 1;
    V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y2;
    DL.AddRect(dl, V1, V2, FRAME_DIM, 0, 0, 1);
    local w = x2 - x1;
    local left = frac * 4 * w;
    -- the five runs from the top centre: right half of the top, right side, bottom, left side, left half of the top
    local runs = M.FRAME_RUNS;
    runs[1][1], runs[1][2], runs[1][3], runs[1][4] = x1 + w / 2, y1, x2, y1;
    runs[2][1], runs[2][2], runs[2][3], runs[2][4] = x2, y1, x2, y2;
    runs[3][1], runs[3][2], runs[3][3], runs[3][4] = x2, y2, x1, y2;
    runs[4][1], runs[4][2], runs[4][3], runs[4][4] = x1, y2, x1, y1;
    runs[5][1], runs[5][2], runs[5][3], runs[5][4] = x1, y1, x1 + w / 2, y1;
    for i = 1, 5 do
        if (left <= 0) then break; end
        local r = runs[i];
        local len = math.abs(r[3] - r[1]) + math.abs(r[4] - r[2]);
        local f = (left >= len) and 1 or (left / len);
        V1[1], V1[2] = r[1], r[2];
        V2[1], V2[2] = r[1] + (r[3] - r[1]) * f, r[2] + (r[4] - r[2]) * f;
        DL.AddLine(dl, V1, V2, col, 2);
        left = left - len;
    end
end
M.FRAME_RUNS = { {}, {}, {}, {}, {} };
function M.draw_self_row(dl, list, x0, y0, width, size, times_on, kind)
    kind = kind or 'd';
    ui = ui or require('modules/ui');
    -- one line at `width`, never taller: icons only, `size` px until they no longer fit, then smaller (centred in
    -- the line); name and exact time on hover
    local now, n, gap = os.clock(), #list, M.self_gap(times_on);
    local s = size;
    if (n * (size + gap) - gap > width) then s = math.max(6, math.floor((width + gap) / n) - gap); end
    local step = s + gap;
    local y = y0 + math.floor((size - s) / 2);
    local fp = times_on and theme.time_push(SMALL_T, size + gap - 1) or false;
    local th = times_on and imgui.GetFontSize() or 0;
    for i, r in ipairs(list) do
        local x = x0 + (i - 1) * step;
        if (x + s > x0 + width + 0.5) then break; end -- (past 6 px icons: the rest left off)
        local left = r.endt and math.max(0, r.endt - now) or nil;
        local t, tcol, tip = nil, nil, nil;
        if (kind == 'r') then
            local back = r.back ~= nil;
            if (not rc_img(dl, r, x, y, s, back and 0xFFFFFFFF or 0xFF8A8A8A)) then
                rect(dl, x, y, x + s, y + s, C.track, 3);
                local nm = short(r.name, s - 2);
                local nw = imgui.CalcTextSize(nm) or 0;
                theme.text_outlined(dl, x + (s - nw) / 2, y + (s - imgui.GetFontSize()) / 2, back and C.txt or C.dim, nm);
            end
            local bh = theme.px(3);
            if (not back) then   -- a frame in the recast colour (Timers > Recasts, blue by default): they read as a group
                local fc = M.accent('r');
                if (fc ~= nil) then
                    V1[1], V1[2], V2[1], V2[2] = x - 1, y - 1, x + s + 1, y + s + 1;
                    DL.AddRect(dl, V1, V2, fc, 3, 0, 2);
                end
            end
            if (back) then
                V1[1], V1[2], V2[1], V2[2] = x - 1, y - 1, x + s + 1, y + s + 1;
                DL.AddRect(dl, V1, V2, theme.scale_alpha(C.ready, math.max(0.5, 1 - (now - r.back) / 0.6)), 3, 0, 2);
                t, tcol, tip = '', C.ready, 'READY';
            else
                local av, mx, nxt = charges(r, left or 0);
                rect(dl, x, y + s - bh, x + s, y + s, C.track);
                if (av ~= nil) then
                    if (av > 0) then rect(dl, x, y + s - bh, x + s * av / mx, y + s, C.ready); end
                    t, tip = fmts(nxt), ('%d/%d  %s'):fmt(av, mx, fmt(nxt));
                elseif (left ~= nil) then
                    local frac = (r.full and r.full > 0) and (1 - math.min(1, left / r.full)) or 0;
                    if (frac > 0) then rect(dl, x, y + s - bh, x + s * frac, y + s, C.rc); end
                    t, tip = fmts(left), fmt(left);
                end
                tcol = C.txt;
            end
        else
            local ic = icon(r.id);
            if (ic ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x, y, x + s, y + s;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            end
            -- a frame on each icon in the box's colour (Timers > Debuffs / Buffs), like the party list's;
            -- its last 10 s it pulses, as on the strip
            local a = 1;
            if (left ~= nil and left <= 10) then a = 0.45 + 0.55 * math.abs(math.sin(now * 5)); end
            local fc = M.accent(kind);
            if (s < size and left ~= nil and r.full and r.full > 0) then
                -- shrunk to fit: no room for the time under it, so the frame shows it, running down clockwise from
                -- the top (the warning colour its last 10 s)
                M.frame_left(dl, x, y, s, math.min(1, left / r.full), (left <= 10) and theme.scale_alpha(C.warn, a)
                    or (fc or C.txt));
            elseif (fc ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x - 1, y - 1, x + s + 1, y + s + 1;
                DL.AddRect(dl, V1, V2, theme.scale_alpha(fc, a), 3, 0, 2);
            end
            if (left ~= nil) then t, tcol, tip = fmts(left), (left <= 10) and C.warn or C.txt, fmt(left); end
        end
        if (times_on and s >= size and t ~= nil and t ~= '') then
            local tw = imgui.CalcTextSize(t) or 0;
            if (tw <= step + gap) then
                theme.text_outlined(dl, x + (s - tw) / 2, y0 + size + 1, tcol, t);
            end
        end
        if (ui.mouse_x ~= nil and ui.mouse_x >= x - gap / 2 and ui.mouse_x < x + s + gap / 2 and ui.mouse_y >= y0 and ui.mouse_y < y0 + size + th) then
            local nm = (kind == 'r') and (r.name or '') or name_of(r.id);
            if (kind == 'b' and can_cancel(r)) then
                if (cancel_zone(x - gap / 2, y0, s + gap, size + th, r)) then tip = ((tip and tip ~= '') and tip or '') .. '\n' .. CANCEL; end
            end
            imgui.SetTooltip(((((tip and tip ~= '') and (nm .. '  ' .. tip) or nm)):gsub('%%', '%%%%')));
        end
    end
    theme.font_pop(fp);
end

-- Each box's Text, Warning and Flash (recasts: READY) colours (Timers > its tab; theme.opt_u32), put in C while that
-- box draws, the built-in ones back after.
local C_TXT, C_WARN, C_READY = C.txt, C.warn, C.ready;
local BOXCOL = { b = { 'timers_tcol_b', 'timers_wcol_b' }, d = { 'timers_tcol_d', 'timers_wcol_d' },
    r = { 'timers_tcol_r', 'timers_wcol_r', 'timers_fcol_r' } };
local function box_cols(x)
    local k = BOXCOL[x];
    C.txt, C.warn = theme.opt_u32(cfg, k[1], C_TXT), theme.opt_u32(cfg, k[2], C_WARN);
    C.ready = (k[3] ~= nil) and theme.opt_u32(cfg, k[3], C_READY) or C_READY;
end

-- settings_open: preview rows / icons while the settings window is on the Timers page and nothing is up
function M.render(save_fn, preview)
    if (cfg == nil or cfg.timers_on == false) then return; end
    local pl = AshitaCore:GetMemoryManager():GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then return; end
    local now = os.clock();
    press_tick();
    if (M.test and not preview) then M.test = false; end
    M.tb_preview = preview == true;
    if (now >= next_read) then
        next_read = now + 0.5;
        read(now);
        if (cfg.timers_rc ~= false) then read_recasts(now); end
    end
    -- each box's Text size (% of MeebUI's text; Ashita 4.3+): pushed before the box measures itself
    local fp = theme.font_push((tonumber(cfg.timers_fs_b) or 100) / 100);
    box_cols('b');
    draw_buffs(now, save_fn, preview);
    theme.font_pop(fp);
    fp = theme.font_push((tonumber(cfg.timers_fs_d) or 100) / 100);
    box_cols('d');
    draw_debuffs(now, save_fn, preview);
    theme.font_pop(fp);
    fp = theme.font_push((tonumber(cfg.timers_fs_r) or 100) / 100);
    box_cols('r');
    draw_recasts(now, save_fn, preview);
    theme.font_pop(fp);
    C.txt, C.warn, C.ready = C_TXT, C_WARN, C_READY;
end

return M;
