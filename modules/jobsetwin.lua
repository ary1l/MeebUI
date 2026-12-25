--[[
* MeebUI: meeb Blue Magic and meeb Automaton (dev 12-25: 1.0 should run on meeb menus; these two had none).
* Beside the game's "Set Blue Magic" / automaton equipment window while it is open, or any time by command
* (/meebui blu, /meebui pup): what is set on top, then everything you can set, with a name filter. One click sets or takes
* off. The game's own window is left as it is and nothing is read from it. meeb menus' switch: jobset_replace.
*
* Sources:
*   job data ...... the game's own copy of packet 0x0044 (extended job info, one for the main job, one 0x9C after it for
*                   the support job), its address, the set points used / the most, and the game's function that sends
*                   packet 0x0102 (cdecl: is it the support job, 0x1000 BLU / 0x1200 PUP, slot from 0, id or 0 to take
*                   off): atom0s, Ashita-v4beta addons/blusets/blu.lua (GPL-3.0), its 'safe' mode, a second between sends.
*   0x0102 ........ atom0s XiPackets world/client/0x0102 (ids: spell - 512, head / frame - 8192, attachment - 8448; PUP
*                   slots 0 head, 1 frame, 2-13 attachments).
*   0x0044 PUP .... LandSandBoat 0x044_extended_job_pup.h: +4 head, +5 frame, +6 attachments[12], +0x14 heads owned,
*                   +0x18 frames owned, +0x34 attachments owned (32 bytes, a bit per id), +0x98 extra room per element.
*   no change ..... LandSandBoat 0x102_extended_job.cpp: not in an event; not with an automaton out; set blue magic can't
*                   be cast for 60 s after any change.
*   spell slots ... bg-wiki Blue Mage, Blue Magic Set Points: 6 at level 1, 2 more each 10 levels, 20 from 71.
*   costs, traits, elements ... modules/jobsetdata.lua.
* A change the game doesn't take is said once in chat. Untested in game.
--]]

require('common');
local bit      = require('bit');
local ffi      = require('ffi');
local imgui    = require('imgui');
local chat     = require('chat');
local settings = require('settings');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local ML       = require('modules/menulook');
local U        = require('modules/ui');
local DATA     = require('modules/jobsetdata');

local M = {};
local cfg = nil;
local rd8, rd32 = ashita.memory.read_uint8, ashita.memory.read_uint32;
local function say(s) print(chat.header(addon.name):append(chat.message(s))); end
local function ptr_ok(p) return p ~= nil and p >= 0x10000 and p < 0xFFFF0000; end

pcall(ffi.cdef, 'typedef uint8_t (__cdecl *meeb_equipex_t)(uint8_t isSubJob, uint16_t jobType, uint16_t index, uint8_t id);');
-- looked up once, the first time a window shows; 0: not found (a client update): no window
local P = nil;
local function ptrs()
    if (P == nil) then
        local function f(pat, off) local ok, v = pcall(ashita.memory.find, 0, 0, pat, off, 0); return (ok and v) or 0; end
        P = { offset = f('C1E1032BC8B0018D????????????B9????????F3A55F5E5B', 10),
            points = f('A1????????33C98A4E5E33D28A565D5F5E8950148948185B83C414C20400', 1),
            send = f('8B0D????????81EC9C00000085C95356570F??????????8B', 0) };
    end
    return P;
end

-- { sub = is it the support job, level } for job 16 / 18; nil when it is neither
-- (job 23, Monstrosity: modules/monwin.lua)
local function job_on(job)
    local p = AshitaCore:GetMemoryManager():GetPlayer();
    if (p == nil) then return nil; end
    if (p:GetMainJob() == job) then return { sub = false, level = p:GetMainJobLevel() }; end
    if (p:GetSubJob() == job) then return { sub = true, level = p:GetSubJobLevel() }; end
    return nil;
end
-- the game's copy of that job's data; nil until it reads as this job's
local function buffer(job, on)
    local p = ptrs();
    if (p.offset == 0) then return nil; end
    local a = rd32(AshitaCore:GetPointerManager():Get('inventory'));
    if (not ptr_ok(a)) then return nil; end
    a = rd32(a);
    if (not ptr_ok(a)) then return nil; end
    local b = a + rd32(p.offset) + (on.sub and 0x9C or 0);
    if (rd8(b) ~= job) then return nil; end
    return b;
end
function M.job_data(job) local on = job_on(job); return on and buffer(job, on) or nil; end

------------------------------------------------------------
-- Changes: one at a time, a second apart, each checked against the game's data
------------------------------------------------------------
local GAP, WAIT = 1.0, 4.0;
local queue, sent, next_at = {}, nil, 0;   -- queue[i] = { kind, id, want = true set / false off, name }
local KIND = {};                          -- 'blu' / 'pup': { job, type, title, read(), ... }

local function pending(k, id)
    if (sent ~= nil and sent.kind == k and sent.id == id) then return sent.want; end
    for _, q in ipairs(queue) do if (q.kind == k and q.id == id) then return q.want; end end
    return nil;
end
local function ask(k, id, want, name)
    for i, q in ipairs(queue) do
        if (q.kind == k and q.id == id) then table.remove(queue, i); return; end   -- clicked again: taken back
    end
    if (sent ~= nil and sent.kind == k and sent.id == id) then return; end
    queue[#queue + 1] = { kind = k, id = id, want = want, name = name };
end
local function tick()
    if (sent == nil and queue[1] == nil) then return; end
    local now = os.clock();
    if (sent ~= nil) then
        local st = KIND[sent.kind].read();
        if (st == nil) then sent, queue = nil, {}; return; end
        if ((st.at[sent.id] ~= nil) == sent.want) then sent, next_at = nil, math.max(next_at, now);
        elseif (now > sent.till) then
            say(('%s: the game didn\'t %s %s.'):format(KIND[sent.kind].title, sent.want and 'set' or 'take off', sent.name));
            sent, queue = nil, {};   -- (what follows may have needed the room)
        end
        return;
    end
    if (now < next_at) then return; end
    local q = table.remove(queue, 1);
    local K = KIND[q.kind];
    local st = K.read();
    if (st == nil) then queue = {}; return; end
    if ((st.at[q.id] ~= nil) == q.want) then return; end
    local no = K.blocked(st) or (q.want and K.room(st, q.id)) or nil;
    if (no) then say(('%s: %s'):format(K.title, no)); queue = {}; return; end
    local slot = q.want and K.free(st, q.id) or st.at[q.id];
    if (slot == nil or ptrs().send == 0) then queue = {}; return; end
    ffi.cast('meeb_equipex_t', ptrs().send)(st.on.sub and 1 or 0, K.type, slot, q.want and K.wire(q.id) or 0);
    sent = { kind = q.kind, id = q.id, want = q.want, name = q.name, till = now + WAIT };
    next_at = now + GAP;
end

local function in_event()
    local ok, st = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        return mm:GetEntity():GetStatus(mm:GetParty():GetMemberTargetIndex(0));
    end);
    return ok and st == 4;
end

------------------------------------------------------------
-- Blue magic (ids here: spell ids, 512 up)
------------------------------------------------------------
local function words(s) return (s:gsub('_', ' '):gsub('%f[%a]%l', string.upper):gsub('%f[%a][HMT]p%f[%A]', string.upper)); end

KIND.blu = { job = 16, type = 0x1000, title = 'meeb Blue Magic', wins = { ['bluinven'] = true, ['bluequip'] = true } };
function KIND.blu.read()
    local on = job_on(16);
    local b = on and buffer(16, on) or nil;
    if (b == nil) then return nil; end
    local st = { on = on, at = {}, n = 0, slots = {} };
    st.cap = math.min(20, 6 + 2 * math.floor((math.max(1, on.level) - 1) / 10));
    for i = 0, 19 do
        local v = rd8(b + 4 + i);
        st.slots[i] = v;
        if (v ~= 0) then st.at[v + 512] = i; st.n = st.n + 1; end
    end
    local p = ptrs().points;
    if (p ~= 0) then
        local a = rd32(p);
        a = ptr_ok(a) and rd32(a) or 0;
        if (ptr_ok(a)) then st.used, st.max = rd8(a + 0x14), rd8(a + 0x18); end
    end
    if (st.max == nil or st.max == 0) then   -- (not filled until the game's window was open once): from the costs
        st.used, st.max = 0, nil;
        for id in pairs(st.at) do st.used = st.used + ((DATA.blu[id - 512] or {})[1] or 0); end
    end
    return st;
end
function KIND.blu.blocked() return in_event() and 'not while you are talking to an NPC.' or nil; end
function KIND.blu.room(st, id)
    if (st.n >= st.cap) then return ('all %d spell slots are full. Click a set spell to take it off first.'):format(st.cap); end
    local c = (DATA.blu[id - 512] or {})[1];
    if (c ~= nil and st.max ~= nil and st.used + c > st.max) then
        return ('it needs %d points, %d left.'):format(c, st.max - st.used);
    end
    return nil;
end
function KIND.blu.free(st) for i = 0, st.cap - 1 do if (st.slots[i] == 0) then return i; end end return nil; end
function KIND.blu.wire(id) return id - 512; end
function KIND.blu.list(st)
    local pl, rm = AshitaCore:GetMemoryManager():GetPlayer(), AshitaCore:GetResourceManager();
    local t = {};
    for k, d in pairs(DATA.blu) do
        local id = k + 512;
        local r = rm:GetSpellById(id);
        if (r ~= nil and (st.at[id] ~= nil or pl:HasSpell(id))) then
            -- [job + 1]; a job in JobPointMask: main job at 99 with that many job points spent (as hotbar.lua, from tHotBar)
            local lv, ok = r.LevelRequired[17] or -1, nil;
            if (bit.band(bit.rshift(r.JobPointMask or 0, 16), 1) == 1) then
                ok = not st.on.sub and st.on.level >= 99 and lv >= 0 and (pl:GetJobPointsSpent(16) or 0) >= lv;
            else ok = lv >= 0 and lv <= st.on.level; end
            if (st.at[id] ~= nil or ok) then
                t[#t + 1] = { id = id, name = r.Name[1], cost = d[1], tip = r.Description and r.Description[1] or nil,
                    note = d[2] and words(d[2]) or nil };
            end
        end
    end
    return t;
end
function KIND.blu.head(st)
    local t = ('Points %d%s     Spells %d/%d'):format(st.used, st.max and ('/' .. st.max) or '', st.n, st.cap);
    -- job traits from the set spells: 8 points a rank (LandSandBoat traits.yaml; gifts can add ranks, so no rank shown)
    local sum, out = {}, {};
    for id in pairs(st.at) do
        local d = DATA.blu[id - 512];
        if (d ~= nil and d[2] ~= nil) then sum[d[2]] = (sum[d[2]] or 0) + d[3]; end
    end
    for k, v in pairs(sum) do out[#out + 1] = (v >= 8) and ('%s (%d)'):format(words(k), v) or ('%s (%d of 8)'):format(words(k), v); end
    table.sort(out);
    return t, (#out > 0) and ('Job traits: ' .. table.concat(out, ', ')) or nil;
end
KIND.blu.foot = 'Click: set or take off. Set blue magic can\'t be cast for a minute after a change.';

------------------------------------------------------------
-- Automaton (ids here: item ids; heads 8193-, frames 8224-, attachments 8449-)
------------------------------------------------------------
local ELEM = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };
local function el(id, e) return bit.band(bit.rshift(DATA.pup[id] or 0, (e - 1) * 4), 0xF); end
local function bit_at(b, n) return bit.band(rd8(b + math.floor(n / 8)), bit.lshift(1, n % 8)) ~= 0; end

KIND.pup = { job = 18, type = 0x1200, title = 'meeb Automaton', wins = { ['automato'] = true, ['pupequip'] = true } };
function KIND.pup.read()
    local on = job_on(18);
    local b = on and buffer(18, on) or nil;
    if (b == nil) then return nil; end
    local st = { on = on, at = {}, n = 0, cap = 12, slots = {}, buf = b, use = {}, room = {} };
    st.slots[0], st.slots[1] = rd8(b + 4), rd8(b + 5);
    if (st.slots[0] ~= 0) then st.head = 8192 + st.slots[0]; st.at[st.head] = 0; end
    if (st.slots[1] ~= 0) then st.frame = 8192 + st.slots[1]; st.at[st.frame] = 1; end
    for i = 2, 13 do
        local v = rd8(b + 4 + i);
        st.slots[i] = v;
        if (v ~= 0) then st.at[8448 + v] = i; st.n = st.n + 1; end
    end
    local extra = rd8(b + 0x98);
    for e = 1, 8 do
        st.room[e] = (st.head and el(st.head, e) or 0) + (st.frame and el(st.frame, e) or 0) + extra;
        st.use[e] = 0;
        for id, slot in pairs(st.at) do if (slot >= 2) then st.use[e] = st.use[e] + el(id, e); end end
    end
    return st;
end
local function kind_of(id) return (id < 8224) and 0 or ((id < 8449) and 1 or 2); end   -- head, frame, attachment
function KIND.pup.blocked()
    if (in_event()) then return 'not while you are talking to an NPC.'; end
    local ok, pet = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        return mm:GetEntity():GetPetTargetIndex(mm:GetParty():GetMemberTargetIndex(0));
    end);
    if (ok and pet ~= nil and pet ~= 0) then return 'your automaton is out. Use Deactivate first.'; end
    return nil;
end
function KIND.pup.room(st, id)
    if (kind_of(id) < 2) then return nil; end
    if (st.n >= 12) then return 'all 12 attachment slots are full. Click a set one to take it off first.'; end
    for e = 1, 8 do
        local c = el(id, e);
        if (c > 0 and st.use[e] + c > st.room[e]) then
            return ('it needs %d %s, %d left.'):format(c, ELEM[e], math.max(0, st.room[e] - st.use[e]));
        end
    end
    return nil;
end
function KIND.pup.free(st, id)
    local k = kind_of(id);
    if (k < 2) then return k; end
    for i = 2, 13 do if (st.slots[i] == 0) then return i; end end
    return nil;
end
function KIND.pup.wire(id) return id - ((id >= 8448) and 8448 or 8192); end
function KIND.pup.list(st)
    local rm, t = AshitaCore:GetResourceManager(), {};
    for id in pairs(DATA.pup) do
        local k = kind_of(id);
        local own;
        if (k == 0) then own = id == 8193 or bit_at(st.buf + 0x14, id % 16);
        elseif (k == 1) then own = id == 8224 or bit_at(st.buf + 0x18, id % 16);
        else own = bit_at(st.buf + 0x34, id - 8448); end
        local r = (own or st.at[id] ~= nil) and rm:GetItemById(id) or nil;
        if (r ~= nil) then
            local n = {};
            if (k == 2) then for e = 1, 8 do if (el(id, e) > 0) then n[#n + 1] = ELEM[e] .. ' ' .. el(id, e); end end end
            t[#t + 1] = { id = id, name = r.Name[1], group = k, tip = r.Description and r.Description[1] or nil,
                note = (k == 0) and 'Head' or ((k == 1) and 'Frame' or table.concat(n, ' ')) };
        end
    end
    return t;
end
function KIND.pup.head(st)
    local t = {};
    for e = 1, 8 do if (st.room[e] > 0 or st.use[e] > 0) then t[#t + 1] = ('%s %d/%d'):format(ELEM[e], st.use[e], st.room[e]); end end
    return ('Attachments %d/12'):format(st.n), table.concat(t, '   ');
end
KIND.pup.foot = 'Click: set or take off. Not while your automaton is out.';

------------------------------------------------------------
-- The window
------------------------------------------------------------
local P_OPEN, FILTER = { true }, { '' };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;
local out, moved = {}, false;
local by_cmd = nil;               -- 'blu' / 'pup': opened by command, stays until closed
local cache = { at = -10 };       -- the list, read again twice a second

local function rows_of(k, st)
    local now = os.clock();
    if (cache.k ~= k or now - cache.at > 0.5) then
        local ok, t = pcall(KIND[k].list, st);
        cache.k, cache.at, cache.t = k, now, ok and t or {};
    end
    for _, r in ipairs(cache.t) do r.on = st.at[r.id] ~= nil; end
    table.sort(cache.t, function (a, b)
        if (a.on ~= b.on) then return a.on; end
        if ((a.group or 0) ~= (b.group or 0)) then return (a.group or 0) < (b.group or 0); end
        if (a.name ~= b.name) then return a.name < b.name; end
        return a.id < b.id;
    end);
    return cache.t;
end

local function draw(k, st, rect)
    local K = KIND[k];
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.jobset_x), tonumber(cfg.jobset_y);
    if (ex == nil or ey == nil) then
        ex = math.floor((rect and rect[1] or 0.35) * d.x) + theme.px(8);
        ey = math.floor((rect and rect[2] or 0.2) * d.y);
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.pre('jobset', true);
    local fp = theme.font_push((tonumber(cfg.jobset_fs) or 100) / 100);
    if (imgui.Begin('##meebui_jobset', P_OPEN, FLAGS)) then
        snap.post('jobset', snap.all);
        snap.grab('jobset');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('jobset')) then cfg.jobset_x, cfg.jobset_y, moved = wx, wy, true;
        elseif (moved) then moved = false; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        local w = theme.px(340);
        ML.title((k == 'blu') and 'Blue Magic' or 'Automaton');
        if (by_cmd ~= nil) then
            imgui.SameLine(w - theme.px(44));
            if (imgui.SmallButton('Close##meebui_jobset_x')) then by_cmd = nil; end
        end
        local a, b = K.head(st);
        imgui.Text(a);
        if (b ~= nil) then
            imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
            imgui.TextDisabled(b);
            imgui.PopTextWrapPos();
        end
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##meebui_jobset_find', 'Find', FILTER, 32);
        local f = (FILTER[1] or ''):lower();
        local rows = rows_of(k, st);
        ML.child_push();
        imgui.BeginChild('##meebui_jobset_rows', { w, theme.px(340) }, BORDER);
        ML.child_pop();
        ML.sel_push();
        local cw = imgui.GetContentRegionAvail();
        local shown, line = 0, false;
        for _, r in ipairs(rows) do
            if (f == '' or r.name:lower():find(f, 1, true) or (r.note or ''):lower():find(f, 1, true)) then
                if (shown > 0 and line and not r.on) then imgui.Separator(); end
                line, shown = r.on, shown + 1;
                local p = pending(k, r.id);
                local no = (not r.on and p == nil) and K.room(st, r.id) or nil;
                ML.cur(r.on, cw);
                if (no ~= nil) then imgui.PushStyleColor(ImGuiCol_Text, { 0.55, 0.55, 0.6, 1 }); end
                local label = (r.cost ~= nil) and ('%2d  %s'):format(r.cost, r.name) or r.name;
                if (p ~= nil) then label = label .. (p and '   (setting)' or '   (taking off)'); end
                if (ML.selectable(label .. '##js' .. r.id, false) and not snap.all) then
                    -- a head or frame that is on can't come off, only be replaced by another
                    if (r.on and (r.group or 2) < 2) then say(K.title .. ': pick another ' .. r.note:lower() .. ' to replace it.');
                    else
                        local why = K.blocked(st) or no;
                        if (why ~= nil) then say(K.title .. ': ' .. r.name .. ': ' .. why);
                        else ask(k, r.id, not r.on, r.name); end
                    end
                end
                if (imgui.IsItemHovered()) then
                    imgui.BeginTooltip();
                    imgui.Text(r.name);
                    if (r.tip ~= nil and r.tip ~= '') then
                        local oke, EW = pcall(require, 'modules/equipwin');
                        local okd, s = false, nil;
                        if (oke and EW.decode ~= nil) then okd, s = pcall(EW.decode, r.tip); end
                        if (okd and s ~= nil) then imgui.Text(s); end
                    end
                    if (no ~= nil) then imgui.TextColored({ 1, 0.7, 0.35, 1 }, (no:gsub('^%l', string.upper))); end
                    imgui.EndTooltip();
                end
                if (no ~= nil) then imgui.PopStyleColor(1); end
                ML.cur_end(r.on);
                if (r.note ~= nil and r.note ~= '') then
                    imgui.SameLine(cw - imgui.CalcTextSize(r.note) - theme.px(16));
                    imgui.TextDisabled(r.note);
                end
            end
        end
        ML.sel_pop();
        if (shown == 0) then imgui.TextDisabled('Nothing by that name.'); end
        imgui.EndChild();
        imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
        imgui.TextDisabled(K.foot);
        imgui.PopTextWrapPos();
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    tick();
    local k, rect = by_cmd, nil;
    if (cfg.jobset_replace == true) then
        for _, id in ipairs({ 'blu', 'pup' }) do
            local ok, n = pcall(U.game_windows, KIND[id].wins, out, false, true);
            if (ok and (n or 0) > 0) then
                k, rect = id, { 0, 1 };
                for i = 0, n - 1 do rect[1], rect[2] = math.max(rect[1], out[i * 5 + 4]), math.min(rect[2], out[i * 5 + 3]); end
                break;
            end
        end
    end
    if (k == nil) then FILTER[1] = ''; return; end
    local st = KIND[k].read();
    if (st == nil) then if (by_cmd == k) then by_cmd = nil; end return; end   -- (job changed, or not read yet)
    draw(k, st, rect);
end

function M.set_cfg(t)
    cfg = t;
    if (cfg.jobset_seen ~= true) then   -- added 12-25: on for someone who already runs every meeb menu
        cfg.jobset_seen = true;
        local all = true;
        for _, key in ipairs(require('modules/expgate').MENU_KEYS) do
            if (key ~= 'jobset_replace' and cfg[key] ~= true) then all = false; break; end
        end
        if (all) then cfg.jobset_replace = true; end
    end
end

function M.command(k, arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.jobset_x, cfg.jobset_y = nil, nil;
        pcall(snap.detach, 'jobset');
        pcall(settings.save, 'bar');
        return KIND[k].title .. ': back where it opens.';
    end
    if (by_cmd == k) then by_cmd = nil; return nil; end
    if (job_on(KIND[k].job) == nil) then return KIND[k].title .. ((k == 'blu') and ': you are not on Blue Mage.' or ': you are not on Puppetmaster.'); end
    if (KIND[k].read() == nil) then return KIND[k].title .. ': the game\'s data for it can\'t be read now.'; end
    by_cmd = k;
    return nil;
end

return M;
