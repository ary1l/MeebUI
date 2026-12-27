--[[
* MeebUI: the game's last pages and typing boxes as meeb ones, part of meeb lists (lists_replace, lists_fs; groups search,
* linkshell, unity, race, automaton). dev 12-25: 1.0 has a meeb version of everything but Config.
*   Search by name / level / master level ('scname', 'scchar', 'scmlev'): type or slide here, then the game's own /sea runs. The
*     game's own box is filled in when it narrows a search already on screen (Refine; lastmenus.lua): /sea can't add to one.
*   Naming a new linkshell ('link11'), Unity's pages ('quest00' / 'quest01' over 'ut_menu') and accolades ('ut_point'), the
*     automaton's status ('statpup'), the chocobo race's betting board ('chocobor') and entrants ('racecard').
* Each page hides the game's window only while all it needs has been read; else the game's own shows.
*
* Sources (vana-client's docs/modlog notes are read from the client's own code):
*   /sea .......... menus.md, the /search grammar: all, name <x>, <low>-<high>, mlevel <low>-<high>. No area: this zone.
*   link11 ........ menus.md: the window's object (+0x0C, its +8 the window): +0x14 what is being changed (0 none, 1 name, 2-4
*                   a colour), +0x30 red, green, blue (0-15), +0x34 the name. Its buttons from the client's menu file (51.DAT).
*   unity ......... s2c 0x0063 type 7 (XiPackets; week 0 the last, 1 this one: LandSandBoat 0x063_miscdata_unity.h): block 1 members,
*                   block 2 points, dword u = unity u; the rank is by points a member (menus.md, Unity). Yours: s2c 0x0061 (XiPackets
*                   CLISTATUS: unity_info, unity_points1 / 2). Leaders in LandSandBoat roe.h order, as menus.md's words.
*   automaton ..... jobsetwin.lua job_data(18): LandSandBoat 0x044_extended_job_pup.h.
*   races ......... LandSandBoat 0x073_chocobo_toteboard.h, 0x074_chocobo_list.h, 0x069_chocobo_racing.h, enum/chocobo_racing.lua and
*                   chocobo_raising.lua; act.md for the board's clock (its object +0x24, 60 a second) and the rank letters.
* Read only, but for the clicks (the game's own cursor and Ok) and /sea. Untested in game.
--]]
require('common');
local bit      = require('bit');
local imgui    = require('imgui');
local settings = require('settings');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local ML       = require('modules/menulook');
local U        = require('modules/ui');
local LAST     = require('modules/lastmenus');

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end
local rd8, rd16, rd32 = ashita.memory.read_uint8, ashita.memory.read_uint16, ashita.memory.read_uint32;
local band, rshift = bit.band, bit.rshift;
local SOFT = ML.SOFT;
local function num(n) return require('modules/boxwin').num(n); end   -- 12,345

local function u16(s, o) local a, b = s:byte(o + 1, o + 2); return a + b * 256; end
local function u32(s, o) local a, b, c, d = s:byte(o + 1, o + 4); return a + b * 256 + c * 65536 + d * 16777216; end
local function cmd(s) AshitaCore:GetChatManager():QueueCommand(1, s); end
local function open(id) local ok, w = pcall(U.game_window_addr, id); return (ok and w ~= nil) and w or nil; end
-- a window's object, when it points back at the window
local function object(win)
    local o = rd32(win + 0x0C);
    if (o == nil or o < 0x10000 or o >= 0xFFFF0000 or rd32(o + 8) ~= win) then return nil; end
    return o;
end

----------------------------------------------------------------------------------------------------
-- The window they share
----------------------------------------------------------------------------------------------------
local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local out, moved = {}, {};
M.at = {};   -- key -> { x, y, w, h, when }: drawn there

local function page(key, title, id, x, y, body)
    local k = 'page_' .. key;
    local p = type(cfg.page_pos) == 'table' and cfg.page_pos[key] or nil;
    if (type(p) == 'table' and tonumber(p[1]) ~= nil and tonumber(p[2]) ~= nil) then x, y = p[1], p[2]; end
    local d, r = imgui.GetIO().DisplaySize, M.at[key];
    if (r ~= nil and p == nil) then
        local MN = package.loaded['modules/mainwin'];
        local l = (x > d.x / 2 and MN ~= nil and MN.menus_left ~= nil) and MN.menus_left() or 0;   -- beside meeb's menus, not over them
        if (l > 0 and x + r[3] > l and l - r[3] - theme.px(6) >= 0) then x = l - r[3] - theme.px(6); end
        x, y = math.max(0, math.min(x, d.x - r[3])), math.max(0, math.min(y, d.y - r[4]));
    end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    snap.raise(k);
    snap.pre(k, true);
    local fp = theme.font_push((tonumber(cfg.lists_fs) or 100) / 100);
    if (imgui.Begin('##meebui_' .. k, P_OPEN, FLAGS)) then
        snap.post(k, snap.all);
        snap.grab(k);
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging(k)) then
            if (type(cfg.page_pos) ~= 'table') then cfg.page_pos = {}; end
            cfg.page_pos[key], moved[key] = { wx, wy }, true;
        elseif (moved[key]) then moved[key] = nil; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        M.at[key] = { wx, wy, ww, wh, os.clock() };
        ML.title(title);
        imgui.SameLine(0, 0); imgui.Dummy({ theme.px(30), 1 });   -- (room for the x)
        body();
        -- right click or the small x: back, as Escape, while the game's page has the keys
        local okf, f = pcall(U.focus_id);
        if (okf and f == id) then
            ML.back(id);
            if (ML.close('##page_x_' .. key) and not snap.all) then pcall(U.game_key, id, 6); end
        end
    end
    imgui.End();
    theme.font_pop(fp);
end
-- rows of texts in columns; a row's col[i] its colour
local function columns(rows, gap)
    local w = {};
    for _, r in ipairs(rows) do
        for i, t in ipairs(r) do w[i] = math.max(w[i] or 0, (imgui.CalcTextSize(t))); end
    end
    local x0 = imgui.GetCursorPosX();
    for _, r in ipairs(rows) do
        local x = x0;
        for i, t in ipairs(r) do
            if (i > 1) then imgui.SameLine(x); end
            imgui.TextColored(r.col ~= nil and r.col[i] or (r.head and SOFT) or ML.text(), t);
            x = x + w[i] + theme.px(gap or 14);
        end
    end
end
-- a row that lights and picks in the game's window, as the other meeb lists do
-- (twice: a row that can't be undone takes a second click; now: the option that is set, in gold)
local function pick_row(id, no, label, here, w, twice, now)
    local ok, win = pcall(U.game_window_addr, id);
    local cur = ok and win ~= nil and rd16(win + 0x4C) or 0;
    local on = here and cur == no;
    ML.sel_push();
    ML.lit(on, false, w);
    ML.cur(now, w);
    local hit = ML.selectable(label .. '##page_' .. id .. no, on, 0, { w, 0 });
    ML.cur_end(now);
    ML.sel_pop();
    local ck = 'page_' .. id .. no;
    if (twice) then ML.sure_tip(ck); end
    local hov = ML.hover_new('page_' .. id, no);
    if (here and not snap.all) then
        if (hit and (not twice or ML.sure(ck))) then pcall(U.game_pick, id, no, true);
        elseif ((hit or hov) and not on) then pcall(U.game_pick, id, no, true, 'move'); end
    end
end

----------------------------------------------------------------------------------------------------
-- What the server sent
----------------------------------------------------------------------------------------------------
local unity = { [0] = {}, [1] = {} };   -- [week][1 members / 2 points] = { [unity] = n }; ready once all its blocks came
local mine = nil;                       -- { id, points, now, last }
local board, card = nil, { rows = {}, names = {} };
local chat_on = nil;                    -- Unity chat, once it was switched here
function M.packet_in(e)
    local d = e.data;
    if (type(d) ~= 'string') then return; end
    if (e.id == 0x0061 and #d >= 0x60) then
        local v = u32(d, 0x58);
        mine = { id = band(v, 0x1F), points = band(rshift(v, 10), 0x1FFFF), now = u16(d, 0x5C), last = u16(d, 0x5E) };
    elseif (e.id == 0x0063 and #d >= 0x8C and u16(d, 4) == 7) then
        local w, k = d:byte(9) ~= 0 and 1 or 0, d:byte(10);
        if (k == 1 or k == 2) then
            local t = {};
            for u = 1, 11 do t[u] = u32(d, 0x0C + u * 4); end
            unity[w][k] = t;
        elseif (k == 0x1F) then unity[w].ready = unity[w][1] ~= nil and unity[w][2] ~= nil; end
    elseif (e.id == 0x0073 and #d >= 0x48) then
        local v = u32(d, 0x08);
        board = { no = band(v, 0x3FFFF), grade = rshift(v, 18), odds = {} };
        for i = 1, 28 do board.odds[i] = u16(d, 0x10 + (i - 1) * 2); end
    elseif (e.id == 0x0074 and #d >= 0x14) then
        local mode, at = d:byte(0x11), d:byte(0x12);
        if (mode == 1) then card = { rows = {}, names = {} };
        elseif (mode == 2 and #d >= 0x14 + 0x60) then
            for i = 0, 7 do
                local o = 0x14 + i * 12;
                card.rows[at + i + 1] = { ord = band(d:byte(o + 1), 0xF), d:byte(o + 5, o + 8) };
                card.rows[at + i + 1].dna = u32(d, o + 8);
            end
        elseif (mode == 3 and #d >= 0x14 + 0xA0) then
            for i = 0, 7 do card.names[at + i + 1] = d:sub(0x14 + i * 20 + 5, 0x14 + i * 20 + 20):match('^%Z*'); end
        elseif (mode == 4) then card.done = true; end
    end
end
function M.packet_out(e)
    if (e.id == 0x0118 and type(e.data) == 'string' and #e.data >= 5) then chat_on = e.data:byte(5) ~= 0; end
end

----------------------------------------------------------------------------------------------------
-- Unity
----------------------------------------------------------------------------------------------------
local LEADER = { 'Pieuje', 'Ayame', 'Invincible Shield', 'Apururu', 'Maat', 'Aldo', 'Jakoh Wahcondalo', 'Naja Salaheem',
    'Flaviria', 'Yoran-Oran', 'Sylvie' };
-- a week's unities by points a member: { u, average, rank }; equal ones share a rank
local function ranking(w)
    local t = {};
    for u = 1, 11 do
        local m, p = unity[w][1][u], unity[w][2][u];
        t[u] = { u = u, avg = (m > 0) and math.floor(p / m) or 0 };
    end
    table.sort(t, function (a, b) if (a.avg ~= b.avg) then return a.avg > b.avg; end return a.u < b.u; end);
    for i, r in ipairs(t) do r.rank = (i > 1 and t[i - 1].avg == r.avg) and t[i - 1].rank or i; end
    return t, t[1].avg > 0;
end
M.ranking = ranking;
local function unity_on() return open('ut_menu ') ~= nil; end
M.unity_on = unity_on;   -- mirrorwin.lua: quest00 / quest01 are Unity's then
local function unity_info(here)
    local a, any0 = ranking(0);
    local b, any1 = ranking(1);
    local function of(t, any)
        for _, r in ipairs(t) do if (r.u == mine.id) then return any and ('#' .. r.rank) or '--', num(r.avg); end end
        return '--', '--';
    end
    imgui.TextColored(ML.accent(), LEADER[mine.id] or 'No Unity joined yet');
    if (LEADER[mine.id] ~= nil) then
        local r1, p1 = of(b, any1);
        local r0, p0 = of(a, any0);
        columns({ { '', 'Rank', 'Points', 'Yours', head = true }, { 'This week', r1, p1, num(mine.now) },
            { 'Last week', r0, p0, num(mine.last) } });
    end
    imgui.TextColored(SOFT, 'Accolades  ' .. num(mine.points) .. ' / 99,999');
    imgui.Separator();
    local w = theme.px(200);
    pick_row('quest00 ', 1, 'Unity chat on', here, w, false, chat_on == true);
    pick_row('quest00 ', 2, 'Unity chat off', here, w, false, chat_on == false);
end
local function unity_ranks()
    local rows = { { '', 'This week', 'Points', '', 'Last week', 'Points', head = true } };
    local b, any1 = ranking(1);
    local a, any0 = ranking(0);
    for i = 1, 11 do
        local r, q = b[i], a[i];
        local mb, ma = mine ~= nil and r.u == mine.id, mine ~= nil and q.u == mine.id;
        rows[#rows + 1] = { any1 and ('#' .. r.rank) or '--', LEADER[r.u], num(r.avg), any0 and ('#' .. q.rank) or '--', LEADER[q.u],
            num(q.avg), col = { SOFT, mb and ML.accent() or nil, mb and ML.accent() or nil, SOFT, ma and ML.accent() or nil, ma and ML.accent() or nil } };
    end
    columns(rows);
    imgui.TextColored(SOFT, 'Points are the average for each member.');
end

----------------------------------------------------------------------------------------------------
-- Automaton
----------------------------------------------------------------------------------------------------
local function pup()
    local ok, b = pcall(function () return require('modules/jobsetwin').job_data(18); end);
    if (not ok or b == nil) then return nil; end
    local nm = '';
    for i = 0, 15 do local c = rd8(b + 0x54 + i); if (c == 0) then break; end nm = nm .. string.char(c); end
    if (not nm:match('^[%w%s%p]+$')) then return nil; end
    local t = { name = nm, hp = rd16(b + 0x64), hpm = rd16(b + 0x66), mp = rd16(b + 0x68), mpm = rd16(b + 0x6A), sk = {}, st = {} };
    for i = 0, 2 do t.sk[i + 1] = { rd16(b + 0x6C + i * 4), rd16(b + 0x6E + i * 4) }; end
    for i = 0, 6 do
        local v = rd16(b + 0x7E + i * 4);
        t.st[i + 1] = { rd16(b + 0x7C + i * 4), v > 32767 and v - 65536 or v };
    end
    return t;
end
local UP, DOWN = { 0.45, 0.9, 0.5, 1 }, { 1, 0.5, 0.45, 1 };
local function pup_page(t)
    imgui.TextColored(ML.accent(), t.name);
    local rows = { { 'HP', ('%d / %d'):format(t.hp, t.hpm), '' }, { 'MP', ('%d / %d'):format(t.mp, t.mpm), '' } };
    for i, n in ipairs({ 'Melee', 'Ranged', 'Magic' }) do rows[#rows + 1] = { n, ('%d / %d'):format(t.sk[i][1], t.sk[i][2]), '' }; end
    for i, n in ipairs({ 'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR' }) do
        local v = t.st[i][2];
        rows[#rows + 1] = { n, tostring(t.st[i][1]), (v ~= 0) and ('%+d'):format(v) or '', col = { nil, nil, v > 0 and UP or DOWN } };
    end
    columns(rows);
end

----------------------------------------------------------------------------------------------------
-- Chocobo races
----------------------------------------------------------------------------------------------------
local GRADE = { [0] = 'Race', [11] = 'Altana Cup II', [12] = 'C1 Crystal Stakes', [13] = 'C2 Chocobo Race', [14] = 'C3 Chocobo Race',
    [15] = 'C4 Chocobo Race' };
local TIER = { UP, nil, { 0.95, 0.85, 0.4, 1 }, DOWN };
local function clock_left(win)
    local o = object(win);
    if (o == nil) then return nil; end
    local v = rd32(o + 0x24);
    if (v > 0x7FFFFFFF) then return 'Betting is closed.'; end
    local s = math.floor(v / 60);
    if (s > 86400) then return nil; end
    if (s < 1) then return 'Betting is about to close.'; end
    if (s >= 3600) then return ('Betting ends in %d:%02d:%02d'):format(math.floor(s / 3600), math.floor(s / 60) % 60, s % 60); end
    return ('Betting ends in %d:%02d'):format(math.floor(s / 60), s % 60);
end
local function board_page(win)
    imgui.TextColored(SOFT, 'Race No. ' .. board.no);
    local ok, l = pcall(clock_left, win);
    if (ok and l ~= nil) then imgui.TextColored(ML.accent(), l); end
    local rows, i = { { '', '2', '3', '4', '5', '6', '7', '8', head = true } }, 0;
    for a = 1, 7 do
        local r = { tostring(a), col = { SOFT } };
        for b = 2, 8 do
            if (b <= a) then r[b] = '';
            else
                i = i + 1;
                local o = board.odds[i];
                r[b] = tostring(o);
                r.col[b] = TIER[(o < 200) and 1 or (o < 1000) and 2 or (o < 3000) and 3 or 4];
            end
        end
        rows[#rows + 1] = r;
    end
    columns(rows);
    imgui.TextColored(SOFT, 'The two birds, down the side and along the top. Low odds: the favorites.');
end
local LETTER = { [0] = 'F', 'E', 'D', 'C', 'B', 'A', 'S', 'SS' };
local ABILITY = { 'Gallop', 'Canter', 'Burrow', 'Bore', 'Auto-Regen', 'Treasure Finder' };
local WEATHER = { 'Hot', 'Rain', 'Sand', 'Wind', 'Snow', 'Thunder', 'Auroras', 'Dark' };
local COLOR = { [0] = 'Yellow', 'Black', 'Blue', 'Red', 'Green' };
local ORDER = { [0] = 'Sprint', 'Keep pace', 'Final spurt' };
local function card_ok()
    if (not card.done) then return false; end
    for i = 1, 8 do if (card.rows[i] == nil or (card.names[i] or '') == '') then return false; end end
    return true;
end
local function card_page()
    local rows = { { '', 'Name', 'STR', 'END', 'DSC', 'RCP', 'Likes', 'Abilities', 'Orders', 'Color', head = true } };
    for i = 1, 8 do
        local r = card.rows[i];
        local dna = r.dna;
        local a, b = ABILITY[band(rshift(dna, 9), 0xF)], ABILITY[band(rshift(dna, 13), 0xF)];
        local ab = (a ~= nil and b ~= nil) and (a .. ', ' .. b) or a or b or '';
        rows[#rows + 1] = { tostring(i), card.names[i], LETTER[rshift(r[1], 5)], LETTER[rshift(r[2], 5)], LETTER[rshift(r[3], 5)],
            LETTER[rshift(r[4], 5)], WEATHER[band(rshift(dna, 20), 0xF)] or '', ab, ORDER[r.ord] or '',
            (COLOR[band(rshift(dna, 25), 7)] or '') .. (band(rshift(dna, 24), 1) == 1 and ' female' or ' male'),
            col = { SOFT, ML.accent() } };
    end
    columns(rows, 12);
end

----------------------------------------------------------------------------------------------------
-- Search by name, level, master level: typed here, searched with /sea
----------------------------------------------------------------------------------------------------
local NAME = { '' };
local ask = { id = nil, lo = { 1 }, hi = { 99 }, focus = false };
local later = nil;   -- { command, when }: once the game's box has closed
local function search(id, what, all)
    pcall(U.game_key, id, 6);
    later = { '/sea ' .. (all and 'all ' or '') .. what, os.clock() + 0.3, id };
end
local function both(id, what)   -- Everywhere / In this area / Cancel
    if (imgui.Button('Search everywhere##page_all')) then search(id, what, true); end
    imgui.SameLine();
    if (imgui.Button('In this area##page_here')) then search(id, what, false); end
    imgui.SameLine();
    if (imgui.Button('Cancel##page_no')) then pcall(U.game_key, id, 6); end
end
local function my_level()
    local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetMainJobLevel(); end);
    return ok and tonumber(v) or 99;
end
local function name_page()
    imgui.SetNextItemWidth(theme.px(220));
    if (ask.focus) then pcall(imgui.SetWindowFocus); imgui.SetKeyboardFocusHere(); ask.focus = false; end
    local enter = imgui.InputText('##page_name', NAME, 16, ImGuiInputTextFlags_EnterReturnsTrue);
    local n = (NAME[1] or ''):gsub('[^%a]', '');
    if (enter == true and n ~= '') then search('scname  ', 'name ' .. n, true); return; end
    if (n == '') then   -- (the line stays, so the box keeps its size)
        imgui.TextColored(SOFT, 'Type a name, or how it starts.');
        imgui.SameLine(); if (imgui.Button('Cancel##page_no')) then pcall(U.game_key, 'scname  ', 6); end
    else both('scname  ', 'name ' .. n); end
end
local function level_page(id, max, word)
    imgui.SetNextItemWidth(theme.px(220));
    if (imgui.SliderInt('from##page_lo', ask.lo, max == 99 and 1 or 0, max)) then ask.hi[1] = math.max(ask.hi[1], ask.lo[1]); end
    imgui.SetNextItemWidth(theme.px(220));
    if (imgui.SliderInt('to##page_hi', ask.hi, max == 99 and 1 or 0, max)) then ask.lo[1] = math.min(ask.lo[1], ask.hi[1]); end
    both(id, ('%s%d-%d'):format(word, ask.lo[1], ask.hi[1]));
end

-- Narrowing the search on screen: the game's own box takes it
local function narrow_name(t, typing, here)
    pick_row('scname  ', 1, typing and ('Name: ' .. t .. ((math.floor(os.clock() * 2) % 2 == 0) and '_' or ''))
        or (t ~= '') and ('Name: ' .. t) or 'Name: click to type', here and not typing, theme.px(240));
    if (here and not typing and imgui.IsItemClicked() and not snap.all) then LAST.name_type(); end
    imgui.TextColored(SOFT, typing and 'Enter keeps it.' or 'Adds to the search on screen.');
    pick_row('scname  ', 2, 'Search', here and not typing and t ~= '', theme.px(240));
    pick_row('scname  ', 3, 'Cancel', here and not typing, theme.px(240));
end
local function narrow_level(id, max)
    if (LAST.level_busy()) then imgui.TextColored(SOFT, ('Setting %d to %d...'):format(ask.lo[1], ask.hi[1])); return; end
    local least = (id == 'scchar  ') and 1 or 0;
    imgui.SetNextItemWidth(theme.px(220));
    if (imgui.SliderInt('from##page_lo', ask.lo, least, max)) then ask.hi[1] = math.max(ask.hi[1], ask.lo[1]); end
    imgui.SetNextItemWidth(theme.px(220));
    if (imgui.SliderInt('to##page_hi', ask.hi, least, max)) then ask.lo[1] = math.min(ask.lo[1], ask.hi[1]); end
    imgui.TextColored(SOFT, 'Adds to the search on screen.');
    if (imgui.Button('Search##page_go') and not snap.all) then LAST.level_go(id, ask.lo[1], ask.hi[1]); end
    imgui.SameLine();
    if (imgui.Button('Cancel##page_no') and not snap.all) then pcall(U.game_key, id, 6); end
end

----------------------------------------------------------------------------------------------------
-- A new linkshell's name and colour
----------------------------------------------------------------------------------------------------
local LS = 'link11  ';
local typing = { raw = nil, seen = false, was = 0 };
local function chat_line()
    local cm = AshitaCore:GetChatManager();
    local o = cm:IsInputOpen();
    if (o == nil or o == 0) then return nil; end
    local s = cm:GetInputTextRaw();
    return type(s) == 'string' and s or nil;
end
local function shell(win)
    local o = object(win);
    if (o == nil) then return nil; end
    local t = { state = rd32(o + 0x14), rd8(o + 0x30), rd8(o + 0x31), rd8(o + 0x32), name = '' };
    if (t.state > 4 or t[1] > 15 or t[2] > 15 or t[3] > 15) then return nil; end
    for i = 0, 19 do
        local c = rd8(o + 0x34 + i);
        if (c == 0) then break; end
        if (c < 32 or c > 126) then return nil; end
        t.name = t.name .. string.char(c);
    end
    if (t.state == 1) then
        local ok, s = pcall(chat_line);
        s = ok and s or nil;
        if (typing.was ~= 1) then typing.raw, typing.name, typing.seen = s, t.name, false; end
        if (s ~= nil and s ~= typing.raw) then typing.seen, t.name = true, (s:gsub('[^\32-\126]', '')); end
        if (t.name ~= typing.name) then typing.seen = true; end
        if (not typing.seen) then typing.was = 1; return nil; end   -- what is typed doesn't show here: the game's box does
        t.name = t.name .. ((math.floor(os.clock() * 2) % 2 == 0) and '_' or '');
    end
    typing.was = t.state;
    return t;
end
local function shell_page(t, here)
    local w = theme.px(240);
    imgui.TextColored({ t[1] * 17 / 255, t[2] * 17 / 255, t[3] * 17 / 255, 1 }, (t.name ~= '') and t.name or 'Your linkshell');
    local function can(no) return here and (t.state == 0 or (t.state == no and no > 1)); end   -- (while one is being changed, only that one)
    pick_row(LS, 1, (t.state == 1) and 'Name: type it, then Enter' or 'Name: click to type', can(1), w);
    for i, n in ipairs({ 'Red', 'Green', 'Blue' }) do
        local on = t.state == i + 1;
        pick_row(LS, i + 1, ('%s  %d'):format(n, t[i]), can(i + 1), w);
        if (on and here and not snap.all) then
            imgui.SameLine(w - theme.px(50));
            if (imgui.SmallButton('-##page_ls' .. i)) then pcall(U.game_key, LS, 4); end
            imgui.SameLine();
            if (imgui.SmallButton('+##page_ls' .. i)) then pcall(U.game_key, LS, 3); end
        end
    end
    if (t.state >= 2) then imgui.TextColored(SOFT, 'Left and Right change it. Enter keeps it.'); end
    imgui.Separator();
    pick_row(LS, 5, 'Make the linkshell', can(5), w, true);
    pick_row(LS, 6, 'Cancel', can(6), w);
end

----------------------------------------------------------------------------------------------------
-- Which page is up
----------------------------------------------------------------------------------------------------
local hidden = {};
local function hide(id, on)
    if (on and not hidden[id]) then hidden[id] = true; end
    if (hidden[id] == nil or (not on and open(id) == nil)) then return; end   -- (closed: given back at its next open)
    pcall(U.game_windows_vis, { [id] = true }, on and 0 or 1);
    pcall(U.game_windows_cursor, { [id] = true }, on and 0 or 1);
    if (not on) then hidden[id] = nil; end
end
function M.restore() for id in pairs(hidden) do hide(id, false); end end

local function place(id)
    local ok, n = pcall(U.game_windows, { [id] = true }, out, false, true);
    if (not ok or (n or 0) == 0) then return nil; end
    local d = imgui.GetIO().DisplaySize;
    return math.floor(out[2] * d.x), math.floor(out[3] * d.y);
end

local PAGES = {
    { 'statpup ', 'automaton', function (_, x, y)
        local t = pup();
        if (t == nil) then return false; end
        page('pup', 'Automaton', 'statpup ', x, y, function () pup_page(t); end);
    end },
    { 'chocobor', 'race', function (win, x, y)
        if (board == nil) then return false; end
        page('board', GRADE[board.grade] or 'Chocobo Race', 'chocobor', x, y, function () board_page(win); end);
    end },
    { 'racecard', 'race', function (_, x, y)
        if (not card_ok()) then return false; end
        page('card', 'Race entrants', 'racecard', x, y, card_page);
    end },
    { 'ut_point', 'unity', function (_, x, y)
        if (mine == nil) then return false; end
        local MN = package.loaded['modules/mainwin'];
        local rx, ry, rw, rh;
        if (MN ~= nil and MN.solo_at ~= nil) then rx, ry, rw, rh = MN.solo_at('ut_menu '); end
        if (rx ~= nil) then x, y = rx, ry + rh + theme.px(6); end
        page('points', 'Accolades', nil, x, y, function () imgui.TextColored(ML.accent(), num(mine.points) .. ' / 99,999'); end);
    end },
    { 'quest01 ', 'unity', function () return unity[0].ready and unity[1].ready; end, unity = true },   -- (its ranking shows on quest00's page)
    { 'quest00 ', 'unity', function (_, x, y, here)
        if (mine == nil or not unity[0].ready or not unity[1].ready) then return false; end
        local ok, row = pcall(U.game_window_row, 'ut_menu ');
        if (not ok or (row ~= 1 and row ~= 2)) then return false; end
        local top = open('quest01 ') ~= nil and 'quest01 ' or 'quest00 ';
        if (row == 1) then page('unity', 'Unity', top, x, y, function () unity_info(here); end);
        else page('unity', 'Unity Rankings', top, x, y, unity_ranks); end
    end, unity = true },
    { 'link11  ', 'linkshell', function (win, x, y, here)
        local ok, t = pcall(shell, win);
        if (not ok or t == nil) then return false; end
        page('shell', 'New Linkshell', (t.state == 0) and 'link11  ' or nil, x, y, function () shell_page(t, here); end);
    end },
    { 'scname  ', 'search', function (win, x, y, here)
        if (open('scresult') ~= nil) then
            local ok, t, typing = pcall(LAST.name_state, win);
            if (not ok or t == nil) then return false; end
            page('search', 'Narrow by Name', (not typing) and 'scname  ' or nil, x, y, function () narrow_name(t, typing, here); end);
            return;
        end
        page('search', 'Search by Name', 'scname  ', x, y, name_page);
    end, ask = true },
    { 'scchar  ', 'search', function (win, x, y)
        if (open('scresult') ~= nil) then
            local ok, r = pcall(LAST.level_ready, win, my_level());
            if (not ok or not r) then return false; end
            page('search', 'Narrow by Level', 'scchar  ', x, y, function () narrow_level('scchar  ', 99); end);
            return;
        end
        page('search', 'Search by Level', 'scchar  ', x, y, function () level_page('scchar  ', 99, ''); end);
    end, ask = true },
    { 'scmlev  ', 'search', function (win, x, y)
        if (open('scresult') ~= nil) then
            local ok, r = pcall(LAST.level_ready, win, nil);
            if (not ok or not r) then return false; end
            page('search', 'Narrow by Master Level', 'scmlev  ', x, y, function () narrow_level('scmlev  ', 50); end);
            return;
        end
        page('search', 'Search by Master Level', 'scmlev  ', x, y, function () level_page('scmlev  ', 50, 'mlevel '); end);
    end, ask = true },
};

function M.render()
    if (cfg == nil or cfg.lists_replace ~= true) then M.restore(); return; end
    if (later ~= nil and os.clock() >= later[2]) then
        if (open(later[3]) == nil or os.clock() - later[2] > 1) then local c = later[1]; later = nil; cmd(c); end
    end
    pcall(LAST.level_tick);
    local off = type(cfg.lists_off) == 'table' and cfg.lists_off or {};
    local okf, focus = pcall(U.focus_id);
    local asked = nil;
    for _, p in ipairs(PAGES) do
        local id = p[1];
        local win = (not off[p[2]]) and open(id) or nil;
        if (win ~= nil and p.unity and not unity_on()) then win = nil; end
        if (win ~= nil and p.ask) then
            if (later ~= nil) then win = nil;   -- just sent
            else
                asked = id;
                if (ask.id ~= id) then
                    ask.id, ask.focus, NAME[1] = id, true, '';
                    local l = my_level();
                    ask.lo[1], ask.hi[1] = (id == 'scmlev  ') and 0 or l, (id == 'scmlev  ') and 50 or l;
                end
            end
        end
        local shown = false;
        if (win ~= nil) then
            local x, y = place(id);
            if (x ~= nil) then shown = p[3](win, x, y, okf and focus == id) ~= false; end
        end
        if (shown) then hide(id, true); elseif (hidden[id] and not (later ~= nil and later[3] == id)) then hide(id, false); end
    end
    ask.id = asked;
end

function M.reset() if (cfg ~= nil) then cfg.page_pos = nil; end end

local report = require('modules/report');
ashita.events.register('packet_in', 'meebui_pagewin_in', report.wrap('Unity and race packets', M.packet_in));
ashita.events.register('packet_in', 'meebui_lastmenus_in', report.wrap('Alter Ego Points packet', LAST.packet_in));
ashita.events.register('packet_out', 'meebui_pagewin_out', report.wrap('Unity packets', M.packet_out));

return M;
