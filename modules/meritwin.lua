--[[
* MeebUI: meeb Merits (alpha, /meebui merits). One window with every merit you have spent, your main job's merit
* groups, and each job's job points. A merit's - / + lowers or raises it, a job point's Raise (clicked twice) spends
* job points on it: the same packets as the game's own menus (see Raising and lowering below).
* /meebui merits auto: shows it beside those menus while they are open (off by default).
*
* Sources:
*   0x08C merits ........ XiPackets world/server/0x008C (atom0s): uint16 count at 0x04, then 4-byte entries from 0x08:
*                         uint16 index (the merit's name index, from 0x40 Max HP), uint8 next (points to the next
*                         level, 0 when maxed), uint8 count (levels spent). Up to 61 entries a packet; a raise or
*                         lower sends one entry; a merit lowered to 0 comes as index + 1 (low bit set) and is dropped.
*                         Only merits with points spent are sent, after every zone (the client empties its list on
*                         zone in, 0x00A): so the list is emptied there too.
*   0x08D job points .... XiPackets world/server/0x008D: 64 uint32 entries from 0x04, bits from the low end:
*                         index 5, job 11, next 10, level 6. Job 0 or 24 and up is skipped, as the client does.
*   totals .............. Ashita's player: GetMeritPoints / GetMeritPointsMax / GetLimitPoints, GetJobPoints /
*                         GetJobPointsSpent / GetCapacityPoints by job (as modules/statwin.lua).
*   names ............... modules/meritdata.lua (from LandSandBoat's data files; see there).
*   windows (auto) ...... meritcat, merit1, merit2, merit3, levmerit, meritinf, merit2ca, levmeri2, jbpcat, from the
*                         client's window table as listed by XIUI+ (docs/native-window-ids.md). Seen with
*                         /meebui winlog (dev 12-20): meritcat, merit1, levmerit, meritinf (+ persona, level, bluehelp).
* Untested in game.
--]]

require('common');
local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local ML       = require('modules/menulook');
local D        = require('modules/meritdata');
local U        = require('modules/ui');

local M = {};
M.open = false;

local cfg = nil;
local placed, moved = false, false;
local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoSavedSettings);

local GOLD = { 0.85, 0.75, 0.45, 1 };
local BLUE = { 0.55, 0.75, 1, 1 };
local DIM  = { 0.62, 0.62, 0.62, 1 };

local GAME = {
    ['meritcat'] = true, ['merit1  '] = true, ['merit2  '] = true, ['merit3  '] = true, ['levmerit'] = true,
    ['meritinf'] = true, ['merit2ca'] = true, ['levmeri2'] = true, ['jbpcat  '] = true,
};
local game_out = {};
-- hidden with them: the windows the game opens beside its merit menus (dev's /meebui winlog 12-20, Merit Points
-- open: persona 16,16, level 16,208 (with levmerit), bluehelp 130,240 (the description)). Only hidden while a merit
-- menu is open, so elsewhere they show as usual.
local HIDE = {};
for k in pairs(GAME) do HIDE[k] = true; end
for _, k in ipairs({ 'persona ', 'level   ', 'bluehelp' }) do HIDE[k] = true; end
local native_hidden = false;   -- the game's merit menus hidden by us

-- what the server sent: merits[index] = { count, next }; jp[job][index] = { level, next }
local merits, jp = {}, {};
local have_merits, have_jp = false, false;
local who = nil;      -- the character the data is for
local page = 1;       -- 1 merits, 2 job points
local pick = nil;     -- the job shown on the job points page (nil: main job)
local cat_pick = nil; -- the merit group shown on the merits page (its first id; nil: the first group)
local pending_till = 0;  -- a raise / lower sent: the next waits until the server's reply or this time
local dismissed = false;   -- closed while the game's menus are open (auto): back the next time they open

local function u16(d, o) return d:byte(o + 1) + d:byte(o + 2) * 256; end
local function u32(d, o) return u16(d, o) + u16(d, o + 2) * 65536; end

function M.packet_in(e)
    local d = e.data;
    if (d == nil) then return; end
    if (e.id == 0x00A) then
        -- zone in: the client empties its merit list and the server sends 0x08C only for merits with points spent
        -- (none at all when nothing is spent; XiPackets 0x008C), so ours starts empty too
        merits, have_merits = {}, true;
    elseif (e.id == 0x08C) then
        if (#d < 8) then return; end
        local n = math.min(u16(d, 0x04), 61, math.floor((#d - 8) / 4));
        for i = 0, n - 1 do
            local o = 0x08 + i * 4;
            local idx = u16(d, o);
            if (idx >= 0x40) then
                if (bit.band(idx, 1) == 1) then
                    merits[idx - 1] = nil;   -- lowered to 0
                else
                    merits[idx] = { d:byte(o + 4), d:byte(o + 3) };
                end
            end
        end
        have_merits = true;
        pending_till = 0;
    elseif (e.id == 0x08D) then
        local n = math.min(64, math.floor((#d - 4) / 4));
        for i = 0, n - 1 do
            local v = u32(d, 0x04 + i * 4);
            local idx = bit.band(v, 0x1F);
            local job = bit.band(bit.rshift(v, 5), 0x7FF);
            if (job >= 1 and job < 24) then
                jp[job] = jp[job] or {};
                jp[job][idx] = { bit.band(bit.rshift(v, 26), 0x3F), bit.band(bit.rshift(v, 16), 0x3FF) };
                have_jp = true;
                pending_till = 0;
            end
        end
    end
end

local function call(o, f, ...)
    if (o == nil or o[f] == nil) then return nil; end
    local ok, v = pcall(o[f], o, ...);
    if (ok) then return v; end
    return nil;
end

local function job_abbr(j)
    local ok, s = pcall(function () return AshitaCore:GetResourceManager():GetString('jobs.names_abbr', j); end);
    return (ok and s ~= nil and s ~= '') and s or ('Job ' .. j);
end

-- a new character: the old one's numbers go
local function check_who()
    local mm = AshitaCore:GetMemoryManager();
    local party = mm and mm:GetParty();
    local name = party and call(party, 'GetMemberName', 0) or nil;
    if (name ~= nil and name ~= '' and name ~= who) then
        if (who ~= nil) then merits, jp, have_merits, have_jp, pick = {}, {}, false, false, nil; end
        who = name;
    end
end

local function merit_row(id, all)
    local m = merits[id];
    local c = m and m[1] or 0;
    if (c == 0 and not all) then return nil; end
    local name = D.MERIT[id] or ('Merit ' .. id);
    if (c == 0) then return { name, 0, DIM, id = id, next = m and m[2] or nil }; end
    if (m[2] == 0) then return { name, c, GOLD, id = id, next = 0 }; end   -- maxed: the level in gold
    return { name, c, nil, ('next %d'):format(m[2]), id = id, next = m[2] };
end

------------------------------------------------------------
-- Raising and lowering (dev 12-20). Client packets, XiPackets world/client 0x00BE / 0x00BF / 0x00C0 (atom0s), the
-- same as AlgarDude's BigSpender (Windower) sends:
--   0x0BE (12 bytes): 0x04 = 3 (edit), 0x05 = 1 raise / 0 lower, 0x06 uint16 = the merit's index >> 1 (BigSpender
--                     sends res id / 2; the index 0x08C reports, e.g. 0x40 Max HP, is that res id), 0x08 uint32 0
--   0x0BF (8 bytes):  0x04 uint16 = category (5 bits) | job << 5, as 0x08D reports them (D.JP's key)
--   0x0C0 (4 bytes):  no content: the job point list, as opening the game's Job Points menu asks for it
-- Checks before a send: anywhere, no Mog House check (dev 12-20: "allow it", as the Nomad addon for Ashita lets the
-- game's menus do; bg-wiki says the menus are a Mog House's, LandSandBoat refuses outside one, so where the server
-- refuses the change simply isn't taken and a run stops); idle, engaged or resting (status 0 / 1 / 33, as BigSpender); merits from main job level 75; the cost within the
-- points you have, where it is known (a merit never raised has no cost sent yet: the server checks it). One change at
-- a time: the next waits for the server's reply (0x08C / 0x08D) or 3 s.
------------------------------------------------------------
local function head(id, size) local h = bit.bor(id, bit.lshift(size / 4, 9)); return bit.band(h, 0xFF), bit.rshift(h, 8); end
local function send(id, size, body)
    local a, b = head(id, size);
    local t = { a, b, 0x00, 0x00 };
    for _, v in ipairs(body) do t[#t + 1] = v; end
    AshitaCore:GetPacketManager():AddOutgoingPacket(id, t);
end
local function idle_ok()
    local mm = AshitaCore:GetMemoryManager();
    local ok, st = pcall(function ()
        local i = mm:GetParty():GetMemberTargetIndex(0);
        return mm:GetEntity():GetStatus(i);
    end);
    if (not ok or st == nil) then return true; end
    return st == 0 or st == 1 or st == 33;
end
-- why a change can't be sent now (nil: it can)
local function merit_why(pl, r, raise)
    if (os.clock() < pending_till) then return 'Waiting for the game to answer the last change.'; end
    if (not idle_ok()) then return 'Only while idle, engaged or resting.'; end
    if ((call(pl, 'GetMainJobLevel') or 0) < 75) then return 'Merits from main job level 75.'; end
    if (raise) then
        if (r.next == 0) then return 'Already at its most.'; end
        if (r.next ~= nil and (call(pl, 'GetMeritPoints') or 0) < r.next) then return ('Needs %d merit points.'):format(r.next); end
    elseif ((tonumber(r[2]) or 0) <= 0) then return 'Not raised.'; end
    return nil;
end
local function jp_why(pl, job, mj, e)
    if (os.clock() < pending_till) then return 'Waiting for the game to answer the last change.'; end
    if (not idle_ok()) then return 'Only while idle, engaged or resting.'; end
    if (e[1] >= 20) then return 'Already at its most.'; end
    if ((call(pl, 'GetJobPoints', job) or 0) < e[2]) then return ('Needs %d job points.'):format(e[2]); end
    return nil;
end
local function merit_send(id, raise)
    local v = bit.rshift(id, 1);
    send(0x0BE, 12, { 0x03, raise and 1 or 0, bit.band(v, 0xFF), bit.rshift(v, 8), 0, 0, 0, 0 });
    pending_till = os.clock() + 3;
end
local function jp_send(job, idx)
    local v = bit.bor(idx, bit.lshift(job, 5));
    send(0x0BF, 8, { bit.band(v, 0xFF), bit.rshift(v, 8), 0, 0 });
    pending_till = os.clock() + 3;
end
local jp_asked = 0;
local function jp_ask()
    if (os.clock() - jp_asked < 10) then return; end
    jp_asked = os.clock();
    send(0x0C0, 4, {});
end

-- a group's rows with their buttons: kind 'm' (merits: - and +) or 'j' (job points: Raise, clicked twice, as job
-- points spent can't be taken back)
local function rows_ui(kind, title, rows, pl, job, mj)
    local W = require('modules/widgets');
    if (title ~= nil) then imgui.TextColored(BLUE, title); end
    local fs = imgui.GetFontSize();
    local nw = 0;
    for _, r in ipairs(rows) do
        local w = imgui.CalcTextSize(r[1]);
        if (type(w) == 'table') then w = w.x or w[1]; end
        nw = math.max(nw, w);
    end
    for i, r in ipairs(rows) do
        imgui.PushID(kind .. i);
        local c = r[3] or { 0.9, 0.9, 0.9, 1 };
        imgui.TextColored(c, r[1]);
        imgui.SameLine(nw + fs * 1.5);
        imgui.TextColored(c, tostring(r[2]));
        imgui.SameLine(nw + fs * 3.2);
        imgui.TextColored(DIM, r[4] or '');
        imgui.SameLine(nw + fs * 8.5);
        if (kind == 'm') then
            local why_dn, why_up = merit_why(pl, r, false), merit_why(pl, r, true);
            if (imgui.SmallButton(' - ') and why_dn == nil) then merit_send(r.id, false); end
            if (imgui.IsItemHovered()) then imgui.SetTooltip(why_dn or ('Lower ' .. r[1] .. ' one level.')); end
            imgui.SameLine();
            if (imgui.SmallButton(' + ') and why_up == nil) then merit_send(r.id, true); end
            if (imgui.IsItemHovered()) then imgui.SetTooltip(why_up or ('Raise ' .. r[1] .. (r.next and (' for ' .. r.next .. ' merit points.') or '.'))); end
        else
            local why = jp_why(pl, job, mj, r.e);
            if (W.confirm('Raise', 'mjp_up' .. job .. '_' .. r.id) and why == nil) then jp_send(job, r.id); end
            if (imgui.IsItemHovered()) then imgui.SetTooltip(why or ('Spend ' .. r.e[2] .. ' job points on ' .. r[1] .. ' (click twice; job points spent stay spent).')); end
        end
        imgui.PopID();
    end
end

-- Command line (dev 12-20, after BigSpender's //spend): /meebui merits up | down <merit> [n], /meebui merits jp [job]
-- <job point> [n], /meebui merits stop. Names match without case, a part is enough when only one fits. Each step
-- is one send, the next after the server's reply, with the same checks as the buttons; a refused step ends the run.
local queue = nil;   -- { kind 'm' / 'j', id, raise, left, job, name }
local function qsay(t)
    local chat = require('chat');
    print(chat.header('meebui'):append(chat.message('meeb Merits: ' .. t)));
end
local function find(names, want)
    want = want:lower();
    local exact, part = nil, {};
    for k, n in pairs(names) do
        local l = n:lower();
        if (l == want) then exact = k; end
        if (l:find(want, 1, true)) then part[#part + 1] = k; end
    end
    if (exact ~= nil) then return exact; end
    if (#part == 1) then return part[1]; end
    if (#part == 0) then return nil, 'no ' .. want .. ' found.'; end
    local list = {};
    for i = 1, math.min(#part, 6) do list[#list + 1] = names[part[i]]; end
    return nil, want .. ' fits ' .. #part .. ': ' .. table.concat(list, ', ') .. ((#part > 6) and '...' or '') .. '.';
end
local function q_step(pl, mj)
    if (queue == nil or os.clock() < pending_till) then return; end
    local q = queue;
    local now_lv;
    if (q.kind == 'm') then now_lv = merits[q.id] and merits[q.id][1] or 0;
    else now_lv = jp[q.job] and jp[q.job][q.id] and jp[q.job][q.id][1] or 0; end
    -- the last send changed nothing (refused: a category cap, no Job Breaker...): the run ends
    if (q.sent_at ~= nil and now_lv == q.sent_at) then queue = nil; qsay(q.name .. ': the game didn\'t take the last change; stopped.'); return; end
    if (q.left <= 0) then queue = nil; qsay('done: ' .. q.name .. ' is at ' .. now_lv .. '.'); return; end
    local why;
    if (q.kind == 'm') then
        local m = merits[q.id];
        local r = { q.name, m and m[1] or 0, id = q.id, next = m and m[2] or nil };
        why = merit_why(pl, r, q.raise);
        if (why == nil) then merit_send(q.id, q.raise); end
    else
        local e = jp[q.job] and jp[q.job][q.id];
        if (e == nil) then jp_ask(); why = 'its job points aren\'t known yet: try again in a moment.';
        else
            why = jp_why(pl, q.job, mj, e);
            if (why == nil) then jp_send(q.job, q.id); end
        end
    end
    if (why ~= nil) then queue = nil; qsay(q.name .. ': ' .. why); return; end
    q.left, q.sent_at = q.left - 1, now_lv;
end
function M.cmd_spend(verb, words)
    if (verb == 'stop') then
        if (queue == nil) then return 'meeb Merits: nothing to stop.'; end
        queue = nil;
        return 'meeb Merits: stopped after the change already sent.';
    end
    if (queue ~= nil) then return 'meeb Merits: a run is going (' .. queue.name .. '): /meebui merits stop first.'; end
    local n = 1;
    if (#words > 1 and tonumber(words[#words]) ~= nil) then n = math.floor(tonumber(table.remove(words))); end
    n = math.max(1, math.min(n, 50));
    if (verb == 'jp') then
        local pl = AshitaCore:GetMemoryManager():GetPlayer();
        local job = call(pl, 'GetMainJob');
        if (#words > 1) then
            for j = 1, 22 do
                if (job_abbr(j):lower() == words[1]:lower()) then job = j; table.remove(words, 1); break; end
            end
        end
        local names = {};
        for idx = 0, 31 do local nm = D.JP[job * 32 + idx]; if (nm ~= nil) then names[idx] = nm; end end
        local idx, why = find(names, table.concat(words, ' '));
        if (idx == nil) then return 'meeb Merits: ' .. why; end
        queue = { kind = 'j', id = idx, job = job, raise = true, left = n, name = job_abbr(job) .. ' ' .. names[idx] };
        if (jp[job] == nil) then jp_ask(); end
        return ('meeb Merits: spending job points on %s, %d time%s.'):format(queue.name, n, (n > 1) and 's' or '');
    end
    local id, why = find(D.MERIT, table.concat(words, ' '));
    if (id == nil) then return 'meeb Merits: ' .. why; end
    queue = { kind = 'm', id = id, raise = (verb == 'up'), left = n, name = D.MERIT[id] };
    return ('meeb Merits: %s %s, %d time%s.'):format(queue.raise and 'raising' or 'lowering', queue.name, n, (n > 1) and 's' or '');
end

local function merits_body(pl, mj)
    local rows = {
        { 'Merit points', ('%d / %d'):format(call(pl, 'GetMeritPoints') or 0, call(pl, 'GetMeritPointsMax') or 0) },
        { 'Limit points', ('%d / 10000'):format(call(pl, 'GetLimitPoints') or 0) },
    };
    U.stat_grid('##mmer_tot', nil, rows, 2);
    if (not have_merits) then
        -- the server sends 0x08C only after a zone (XiPackets client 0x0BE has no list request; dev 12-18: opening
        -- the Merit Points menu after a reload filled nothing)
        imgui.TextDisabled('Your merits show after your next zone:');
        imgui.TextDisabled('the game sends them only then.');
        return;
    end
    local all = (cfg.merit_all == true);
    local groups = {};
    for _, cat in ipairs(D.CATS) do
        -- everyone's groups, then your main job's; other jobs' groups only where you have spent merits
        local mine = (cat[3] == 0 or cat[3] == mj);
        local cr = {};
        for _, id in ipairs(cat[4]) do
            local r = merit_row(id, all and mine);
            if (r ~= nil) then cr[#cr + 1] = r; end
        end
        if (#cr > 0) then groups[#groups + 1] = { cat, cr }; end
    end
    if (#groups == 0) then imgui.TextDisabled('No merits spent yet.'); end
    -- one group at a time, picked from a list on the left, as the game's menu and the Job Points page do (dev 12-20:
    -- every group at once filled the screen, 'allow click in per job/group')
    if (#groups > 0) then
        local cur = nil;
        for _, g in ipairs(groups) do if (g[1][1] == cat_pick) then cur = g; end end
        if (cur == nil) then cur = groups[1]; cat_pick = cur[1][1]; end
        local fs = imgui.GetFontSize();
        local lw = 0;
        for _, g in ipairs(groups) do
            local w = imgui.CalcTextSize(g[1][2] .. '  00');
            if (type(w) == 'table') then w = w.x or w[1]; end
            lw = math.max(lw, w);
        end
        lw = lw + fs;
        imgui.BeginGroup();
        ML.sel_push();
        for _, g in ipairs(groups) do
            local sum = 0;
            for _, r in ipairs(g[2]) do sum = sum + (tonumber(r[2]) or 0); end
            local on = (g == cur);
            ML.lit(on, false, lw);
            if (ML.selectable(('%s  %d##mmer_cat%d'):format(g[1][2], sum, g[1][1]), on, 0, { lw, 0 })) then cat_pick = g[1][1]; end
        end
        ML.sel_pop();
        imgui.EndGroup();
        imgui.SameLine(0, fs);
        imgui.BeginGroup();
        rows_ui('m', cur[1][2], cur[2], pl, nil, mj);
        imgui.EndGroup();
    end
    local v = { all };
    if (imgui.Checkbox('Show merits not raised yet##mmer_all', v)) then
        cfg.merit_all = v[1];
        pcall(settings.save, 'bar');
    end
end

local function jp_body(pl, mj)
    local job = pick or mj;
    if (job == nil or job < 1 or job > 22) then job = 1; end
    local fs = imgui.GetFontSize();
    -- the jobs, with their spent job points; the picked one lit
    imgui.BeginGroup();
    ML.sel_push();
    local lw = fs * 6.5;
    for j = 1, 22 do
        local spent = call(pl, 'GetJobPointsSpent', j) or 0;
        local label = ('%s  %d'):format(job_abbr(j), spent);
        ML.lit(j == job, false, lw);
        ML.cur(j == mj, lw);   -- the job on now (dev 12-24: the set option marked apart from the lit row)
        if (ML.selectable(label .. '##mjp_' .. j, j == job, 0, { lw, 0 })) then pick = j; end
        ML.cur_end(j == mj);
    end
    ML.sel_pop();
    imgui.EndGroup();
    imgui.SameLine(0, fs);
    imgui.BeginGroup();
    local rows = {
        { 'Job points', ('%d / 500'):format(call(pl, 'GetJobPoints', job) or 0) },
        { 'Spent', ('%d / 2100'):format(call(pl, 'GetJobPointsSpent', job) or 0) },
        { 'Capacity points', ('%d / 30000'):format(call(pl, 'GetCapacityPoints', job) or 0) },
    };
    U.stat_grid('##mjp_tot', job_abbr(job) .. ((job == mj) and '  (main job)' or ''), rows, 1);
    local t = jp[job];
    if (t == nil) then
        jp_ask();   -- the list, as the game's Job Points menu asks for it (0x0C0)
        imgui.TextDisabled(have_jp and 'Not sent for this job yet.' or 'Asking the game for your job points...');
    else
        rows = {};
        for idx = 0, 31 do
            local e = t[idx];
            if (e ~= nil) then
                local name = D.JP[job * 32 + idx] or ('Job point ' .. (idx + 1));
                if (e[1] >= 20) then rows[#rows + 1] = { name, e[1], GOLD, id = idx, e = e };
                elseif (e[1] == 0) then rows[#rows + 1] = { name, 0, DIM, ('next %d'):format(e[2]), id = idx, e = e };
                else rows[#rows + 1] = { name, e[1], nil, ('next %d'):format(e[2]), id = idx, e = e }; end
            end
        end
        rows_ui('j', 'Categories', rows, pl, job, mj);
    end
    imgui.EndGroup();
end

local function game_open()
    if (U.game_windows == nil) then return false; end
    local ok, n = pcall(U.game_windows, GAME, game_out, false, true);   -- (true: hidden by us still counts as open)
    return ok and (n or 0) > 0;
end

-- its own place, told to snap every frame (snap.home): it makes room for meebChat and other menus, and that isn't saved
local home_x, home_y = nil, nil;
local function place()
    if (placed) then return; end
    local x, y = tonumber(cfg.merit_x), tonumber(cfg.merit_y);
    if (x == nil or x < 0) then
        local io = imgui.GetIO();
        x, y = math.floor(io.DisplaySize.x * 0.55), math.floor(io.DisplaySize.y * 0.15);
    end
    home_x, home_y = x, y;
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    placed = true;
end

function M.render()
    if (cfg == nil) then return; end
    if (queue ~= nil) then
        local okq, pl = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer(); end);
        if (okq and pl ~= nil) then pcall(q_step, pl, call(pl, 'GetMainJob')); end
    end
    local auto = (cfg.merit_auto == true and game_open());
    if (not auto) then dismissed = false; end
    local show = M.open or (auto and not dismissed);
    -- shown beside the game's merit menus: those menus hidden meanwhile (dev 12-20 'doesnt hide native game merits
    -- screen'); merit_replace false keeps them. Back when meeb Merits closes or the menus do.
    local hide = show and auto and cfg.merit_replace ~= false;
    if (hide) then pcall(U.game_windows_vis, HIDE, 0); native_hidden = true;
    elseif (native_hidden) then pcall(U.game_windows_vis, HIDE, 1); native_hidden = false; end
    if (not show) then placed = false; return; end
    local mm = AshitaCore:GetMemoryManager();
    local pl = mm and mm:GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then placed = false; return; end
    check_who();
    local mj = call(pl, 'GetMainJob');
    place();
    snap.home(home_x, home_y);
    snap.pre('merit', true);
    local flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    P_OPEN[1] = true;
    if (imgui.Begin('##meebui_merit', P_OPEN, flags)) then
        snap.post('merit', true);
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        -- a reading window: never as see-through as the menus can be (dev 12-20: the lists were hard to read over
        -- the game and meebChat at the menus' 60%)
        -- (theme.plate scales by the panel see-through, 0.4 on a tinted look: a solid base under it first)
        local dl = imgui.GetWindowDrawList();
        theme.DL.AddRectFilled(dl, { wx, wy }, { wx + ww, wy + wh }, theme.u32(14, 12, 6, 230), 4);
        theme.plate(dl, wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title('Merits and Job Points');
        -- the two pages, as lit rows side by side
        local fs = imgui.GetFontSize();
        ML.sel_push();
        for i, name in ipairs({ 'Merits', 'Job Points' }) do
            if (i > 1) then imgui.SameLine(0, fs); end
            local w = (imgui.CalcTextSize(name));
            if (type(w) == 'table') then w = w.x or w[1]; end
            ML.lit(page == i, false, w);
            if (ML.selectable(name .. '##mmer_page' .. i, page == i, 0, { w, 0 })) then page = i; end
        end
        ML.sel_pop();
        imgui.Separator();
        if (page == 1) then merits_body(pl, mj); else jp_body(pl, mj); end
        if (ML.close('##mmer_close')) then
            M.open = false;
            dismissed = true;
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        if (not snap.shifted('merit')) then
            home_x, home_y = nx, ny;
            if (nx ~= cfg.merit_x or ny ~= cfg.merit_y) then cfg.merit_x, cfg.merit_y, moved = nx, ny, true; end
        end
        if (moved and not imgui.IsMouseDown(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
end

function M.set_cfg(t) cfg = t; placed = false; end
function M.restore()
    if (native_hidden) then pcall(U.game_windows_vis, HIDE, 1); native_hidden = false; end
end

function M.command(arg, words)
    if (cfg == nil) then return nil; end
    if (arg == 'stop' or ((arg == 'up' or arg == 'down' or arg == 'jp') and type(words) == 'table' and #words > 0)) then
        return M.cmd_spend(arg, words or {});
    end
    if (arg == 'reset') then
        cfg.merit_x, cfg.merit_y, placed = -1, -1, false;
        pcall(settings.save, 'bar');
        return 'meeb Merits back to its first place.';
    elseif (arg == 'dump') then   -- what has been read, for testing
        local n, parts = 0, {};
        for id, m in pairs(merits) do n = n + 1; parts[#parts + 1] = ('%s %d'):format(D.MERIT[id] or ('0x%04X'):format(id), m[1]); end
        table.sort(parts);
        local js = {};
        for j = 1, 23 do
            if (jp[j] ~= nil) then
                local c = 0;
                for _, e in pairs(jp[j]) do c = c + e[1]; end
                js[#js + 1] = ('%s %d'):format(job_abbr(j), c);
            end
        end
        return ('meeb Merits: %d merits read%s; job points read for %s.'):format(n,
            (n > 0) and (' (' .. table.concat(parts, ', ') .. ')') or '', (#js > 0) and table.concat(js, ', ') or 'no job');
    elseif (arg == 'auto') then
        cfg.merit_auto = (cfg.merit_auto ~= true);
        pcall(settings.save, 'bar');
        return 'meeb Merits ' .. (cfg.merit_auto and 'shows beside the game\'s Merit Points and Job Points menus while they are open.'
            or 'no longer opens with the game\'s menus.');
    end
    M.open = not M.open;
    return nil;
end

return M;
