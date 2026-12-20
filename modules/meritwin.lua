--[[
* MeebUI: meeb Merits (alpha, /meebui merits). One window with every merit you have spent, your main job's merit
* groups, and each job's job points: all at once, where the game shows them one category at a time. Read only:
* raising or lowering still happens in the game's own Merit Points and Job Points menus, which stay as they are.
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
*                         client's window table as listed by XIUI+ (docs/native-window-ids.md). Not seen with
*                         /meebui winlog yet.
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

-- what the server sent: merits[index] = { count, next }; jp[job][index] = { level, next }
local merits, jp = {}, {};
local have_merits, have_jp = false, false;
local who = nil;      -- the character the data is for
local page = 1;       -- 1 merits, 2 job points
local pick = nil;     -- the job shown on the job points page (nil: main job)
local cat_pick = nil; -- the merit group shown on the merits page (its first id; nil: the first group)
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
    if (c == 0) then return { name, 0, DIM }; end
    if (m[2] == 0) then return { name, c, GOLD }; end   -- maxed: the level in gold (the word 'max' on every row was noise)
    return { name, c, nil, ('next %d'):format(m[2]) };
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
        U.stat_grid('##mmer_' .. cur[1][1], cur[1][2], cur[2], 1);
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
        if (ML.selectable(label .. '##mjp_' .. j, j == job, 0, { lw, 0 })) then pick = j; end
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
        imgui.TextDisabled(have_jp and 'Not sent for this job yet.' or 'Shows once the game sends them:');
        if (not have_jp) then imgui.TextDisabled('open the game\'s Job Points menu once.'); end
    else
        rows = {};
        for idx = 0, 31 do
            local e = t[idx];
            if (e ~= nil) then
                local name = D.JP[job * 32 + idx] or ('Job point ' .. (idx + 1));
                if (e[1] >= 20) then rows[#rows + 1] = { name, e[1], GOLD };
                elseif (e[1] == 0) then rows[#rows + 1] = { name, 0, DIM, ('next %d'):format(e[2]) };
                else rows[#rows + 1] = { name, e[1], nil, ('next %d'):format(e[2]) }; end
            end
        end
        U.stat_grid('##mjp_list', 'Categories', rows, 1);
    end
    imgui.EndGroup();
end

local function game_open()
    if (U.game_windows == nil) then return false; end
    local ok, n = pcall(U.game_windows, GAME, game_out, false, false);
    return ok and (n or 0) > 0;
end

local function place()
    if (placed) then return; end
    local x, y = tonumber(cfg.merit_x), tonumber(cfg.merit_y);
    if (x == nil or x < 0) then
        local io = imgui.GetIO();
        x, y = math.floor(io.DisplaySize.x * 0.55), math.floor(io.DisplaySize.y * 0.15);
    end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    placed = true;
end

function M.render()
    if (cfg == nil) then return; end
    local auto = (cfg.merit_auto == true and game_open());
    if (not auto) then dismissed = false; end
    local show = M.open or (auto and not dismissed);
    if (not show) then placed = false; return; end
    local mm = AshitaCore:GetMemoryManager();
    local pl = mm and mm:GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then placed = false; return; end
    check_who();
    local mj = call(pl, 'GetMainJob');
    place();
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
        if (nx ~= cfg.merit_x or ny ~= cfg.merit_y) then cfg.merit_x, cfg.merit_y, moved = nx, ny, true; end
        if (moved and not imgui.IsMouseDown(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
end

function M.set_cfg(t) cfg = t; placed = false; end

function M.command(arg)
    if (cfg == nil) then return nil; end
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
