--[[
* MeebUI: the rows of the last game menus whose words nothing in their windows gives, for modules/mirrorwin.lua, and Search's
* level and name boxes under Refine, for modules/pagewin.lua.
*   Mog House exit door ('mogdoor'), the Adventuring Primer ('guide00' categories, 'guide01' topics), Trust Ascension ('fe_main')
*   and Alter Ego Points ('fp_cat', 'fp_cat2').
* Every read is checked against something else the game holds; where they disagree nothing is returned, and the game's own window
* stays. Read only, but for the game's own keys (U.game_pick, U.game_key). Untested in game.
*
* Sources: lenonk/vana-client (MIT), docs/modlog, notes read from the client's own code; atom0s' XiPackets; menu-dat = the client's
* menu file (ROM/119/51.DAT). A window's object is its +0x0C, whose +8 points back at the window (Ashita4-MenuManager).
*   mogdoor ... mog-house.md, myroom.rs: rows 1-4 (the dev's shot 12-25 has their words), +0x18 1 while the areas show in the same
*               window, +0x19 Mog Garden open to you, +0x1A the other floor open. Areas by the house's city, in the order of
*               MyRoomExitMode (XiPackets world/client/0x005E has San d'Oria's). 5 buttons (menu-dat).
*   primer .... menus.md "The Adventuring Primer": the names are records in the client's item files, 0xF620 on (file 55678) the
*               categories, 0xF630 on (55677) the topics; bytes turned 5 bits; a category's topics u16 count +6, u32 ids +8; its words
*               at +0x108, a topic's at +8. guide01 is a paged list (+0x30 the row lit, +0x38 the first shown, +0x40 how many,
*               +0x48 a page: as the Emote List, read right on the dev's probe 12-25). Its pictures open in 'mapframe'.
*   fe_main ... menus.md "Celestite windows"; the rows' words the dev's own (12-15).
*   fp_* ...... menus.md "Alter Ego Points"; ids and names XiPackets world/client/0x00C1; levels, costs and points s2c 0x008E.
*   boxes ..... menus.md "Search menu, part 2" and searchmenu.rs: scchar / scmlev +0x18 from, +0x1A to (both your level when it opens),
*               buttons 1 from, 2 to, 3 OK; scname +0x18 the name, buttons 1 the name, 2 OK, 3 Cancel.
--]]
require('common');
local bit = require('bit');
local U   = require('modules/ui');

local M = {};
local rd8, rd16, rd32 = ashita.memory.read_uint8, ashita.memory.read_uint16, ashita.memory.read_uint32;

local function object(win)
    local o = rd32(win + 0x0C);
    if (o == nil or o < 0x10000 or o >= 0xFFFF0000 or rd32(o + 8) ~= win) then return nil; end
    return o;
end
M.object = object;
local function by_no(btns)
    local t = {};
    for _, r in ipairs(btns) do t[r[1]] = r; end
    return t;
end
local function add(rows, b, text, cols, off)
    local r = { b[1], b[2], b[3], b[4], b[5], text, cols = cols, off = off };
    rows[#rows + 1] = r;
    return r;
end

----------------------------------------------------------------------------------------------------
-- Mog House exit door
----------------------------------------------------------------------------------------------------
local DOOR = { 'Stay in your room', 'Area you entered from', 'Change floors', 'Select an area to exit to' };
local GARDEN = 280;
local AREAS = { { 230, 231, 232, GARDEN }, { 234, 235, 236, GARDEN }, { 238, 239, 240, 241, GARDEN }, { 243, 244, 245, 246, GARDEN },
    { 48, 50, GARDEN }, { 80 }, { 87 }, { 94 }, { 256, 257, GARDEN } };
local function here()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and tonumber(z) or 0;
end
local function zone_name(z)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', z); end);
    return (ok and type(n) == 'string' and n ~= '') and n or nil;
end
function M.mogdoor(win, btns, rows)
    local o = object(win);
    if (o == nil) then return; end
    local list, garden, floors = rd8(o + 0x18), rd8(o + 0x19), rd8(o + 0x1A);
    if (list > 1 or garden > 1 or floors > 1) then return; end
    local b = by_no(btns);
    if (list == 0) then
        for i = 1, 4 do if (b[i] == nil) then return; end end
        for i, t in ipairs(DOOR) do
            add(rows, b[i], t, nil, (i == 3 and floors == 0) and 'Your Mog House\'s other floor isn\'t open to you here.' or nil);
        end
        return;
    end
    local z, a = here(), nil;
    for _, l in ipairs(AREAS) do for _, id in ipairs(l) do if (id == z and z ~= GARDEN) then a = l; end end end
    if (a == nil) then return; end
    local names = {};
    for i, id in ipairs(a) do
        names[i] = zone_name(id);
        if (names[i] == nil or b[i] == nil) then return; end
    end
    for i, id in ipairs(a) do
        add(rows, b[i], names[i], nil, (id == GARDEN and garden == 0) and 'Mog Garden isn\'t open to you yet.' or nil);
    end
end

----------------------------------------------------------------------------------------------------
-- The Adventuring Primer
----------------------------------------------------------------------------------------------------
local function s16(s, o) local a, b = s:byte(o + 1, o + 2); return a + b * 256; end
local function s32(s, o) local a, b, c, d = s:byte(o + 1, o + 4); return a + b * 256 + c * 65536 + d * 16777216; end
local ROR = {};
for i = 0, 255 do ROR[string.char(i)] = string.char(math.floor(i / 32) + (i % 32) * 8); end
-- the first word of a record's string table at 'at': count, then { offset, kind (0 text) } each; a text starts 0x1C in
local function first_text(r, at)
    local n = s32(r, at);
    if (n < 1 or n > 64 or s32(r, at + 8) ~= 0) then return nil; end
    local o = at + s32(r, at + 4) + 0x1C;
    if (o + 2 > #r) then return nil; end
    local t = r:sub(o + 1, o + 80):match('^(%Z*)%z');
    if (t == nil or #t < 2 or t:find('[^\32-\126]')) then return nil; end
    return t;
end
local function records(file, first, n)
    local path = (AshitaCore:GetResourceManager():GetFilePath(file) or ''):match('^[^%z]*');
    if (path == '') then return nil; end
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local size = (f:seek('end') == n * 0x1400) and 0x1400 or 0xC00;
    return f, function (id)
        if (id < first or id >= first + n or f:seek('set', (id - first) * size) == nil) then return nil; end
        local r = f:read(size);
        if (r == nil or #r < size) then return nil; end
        r = r:gsub('.', ROR);
        return (s32(r, 0) == id) and r or nil;
    end
end
local book = nil;   -- { { name, topics = { names } } }; false: couldn't be read
local function load()
    local fc, cat = records(55678, 0xF620, 16);
    local ft, top = nil, nil;
    if (fc ~= nil) then ft, top = records(55677, 0xF630, 240); end
    local out = {};
    local ok = ft ~= nil and pcall(function ()
        for k = 0, 7 do
            local r = cat(0xF620 + k);
            if (r == nil) then break; end
            local n = s16(r, 6);
            if (n == 0) then break; end
            local c = { assert(first_text(r, 0x108)), topics = {} };
            assert(n <= 64);
            for i = 0, n - 1 do c.topics[i + 1] = assert(first_text(assert(top(s32(r, 8 + i * 4))), 8)); end
            out[#out + 1] = c;
        end
        assert(#out > 0);
    end);
    if (fc ~= nil) then fc:close(); end
    if (ft ~= nil) then ft:close(); end
    return ok and out or false;
end
function M.book() if (book == nil) then local ok, b = pcall(load); book = ok and b or false; end return book or nil; end

function M.guide00(win, btns, rows)
    local t, b = M.book(), by_no(btns);
    if (t == nil) then return; end
    for i, c in ipairs(t) do if (b[i] == nil) then return; end end
    if (rd16(win + 0x4C) > #t) then return; end
    for i, c in ipairs(t) do add(rows, b[i], c[1]); end
    -- under its topics, or a picture: hidden, not drawn
    if (U.game_window_addr('guide01 ') ~= nil or U.game_window_addr('mapframe') ~= nil) then rows.quiet = true; end
end
-- Which category guide01 shows: the one with as many topics; where two have as many (11 and 11 today), the one whose id
-- the two windows' objects hold (its record is kept at +0xB0 of one, menus.md); neither or both: not known, the game's window.
local function shown_cat(t, obj, n)
    local fit = {};
    for k, c in ipairs(t) do if (#c.topics == n) then fit[#fit + 1] = k; end end
    if (#fit <= 1) then return fit[1]; end
    local can = require('modules/winprobe').readable;
    local g = U.game_window_addr('guide00 ');
    local hit, two = nil, false;
    local function see(v)
        for _, k in ipairs(fit) do
            if (v == 0xF61F + k) then two = two or (hit ~= nil and hit ~= k); hit = k; end
        end
    end
    for _, o in ipairs({ obj, (g ~= nil) and object(g) or nil }) do
        if (can(o, 0xC0, true) >= 0xC0) then
            for a = 0x60, 0xBC, 4 do see(rd32(o + a)); end
            local p = rd32(o + 0xB0);
            if (p >= 0x10000 and p < 0xFFFF0000 and can(p, 4, true) >= 4) then see(rd32(p)); end
        end
    end
    return (not two) and hit or nil;
end
function M.guide01(win, btns, rows)
    local t, b, o = M.book(), by_no(btns), object(win);
    if (t == nil or o == nil) then return; end
    if (U.game_window_addr('mapframe') ~= nil) then rows.quiet = true; for i = 1, 8 do if (b[i] ~= nil) then add(rows, b[i], ''); end end return; end
    local cur, top, n, page = rd32(o + 0x30), rd32(o + 0x38), rd32(o + 0x40), rd32(o + 0x48);
    if (n < 1 or n > 64 or page ~= 8 or top >= n or cur >= n) then return; end
    local c = rd16(win + 0x4C);
    if (c >= 1 and c <= 8 and cur - top ~= c - 1) then return; end   -- (9 and 10: the arrows)
    local k = shown_cat(t, o, n);
    if (k == nil) then return; end
    for i = 1, math.min(8, n - top) do
        if (b[i] == nil) then return; end
        add(rows, b[i], t[k].topics[top + i]);
    end
    rows.title, rows.list, rows.lines = t[k][1], { page, top, n }, true;
    if (#t > 1) then
        local p, x = t[(k - 2) % #t + 1][1], t[k % #t + 1][1];
        rows.pages = { { '< ' .. p, 4 }, { x .. ' >', 3 } };
    end
end

----------------------------------------------------------------------------------------------------
-- Trust Ascension, Alter Ego Points
----------------------------------------------------------------------------------------------------
local ASCEND = { 'Alter Ego Points', 'Tank', 'Melee Fighter', 'Ranged Fighter', 'Offensive Caster', 'Healer', 'Support' };
function M.fe_main(win, btns, rows)
    local b, off = by_no(btns), {};
    local ok, n = pcall(U.game_window_buttons, 'fe_main ', off);
    local grey = {};
    if (ok and n ~= nil) then for i = 1, n do if (off[i][7] == 5) then grey[off[i][1]] = true; end end end
    for i = 1, 7 do if (b[i] == nil) then return; end end
    for i, t in ipairs(ASCEND) do
        add(rows, b[i], t, nil, grey[i] and ((i == 1) and 'Needs level 99 and the cipher bracelet.' or 'Not open to you yet.') or nil);
    end
end

local ae = nil;   -- s2c 0x008E: { points, [id] = { level, cost } }
function M.packet_in(e)
    if (e.id ~= 0x08E or e.data == nil or #e.data < 0x68) then return; end
    local t = { points = s16(e.data, 4) };
    for i = 0, 31 do t[i] = { e.data:byte(8 + i + 1), s16(e.data, 0x28 + i * 2) }; end
    ae = t;
end
local CATS = { 'HP/MP', 'Attributes', 'Skills' };
local ATTR = { { { 8, 'Max HP' }, { 9, 'Max MP' } },
    { { 10, 'STR' }, { 11, 'DEX' }, { 12, 'VIT' }, { 13, 'AGI' }, { 14, 'INT' }, { 15, 'MND' }, { 16, 'CHR' } },
    { { 17 }, { 18 } } };   -- (their names aren't in any source read: only the list's own words will do)
local MAX = 60;
local function points() return (ae ~= nil) and ('%d of 1,000 points'):format(ae.points) or nil; end
local function plain_list(id, btns, n)   -- a one-page row list with n rows
    local ok, page, top, count = pcall(U.game_window_list, id);
    if (not ok or page == nil or top ~= 0 or count ~= n) then return nil; end
    local b = by_no(btns);
    for i = 1, n do if (b[i] == nil) then return nil; end end
    return b;
end
function M.fp_cat(win, btns, rows, words)
    local b = plain_list('fp_cat  ', btns, #CATS);
    if (b == nil) then return; end
    for i, t in ipairs(CATS) do add(rows, b[i], words[i] or t); end
    rows.under = points();
    if (U.game_window_addr('fp_cat2 ') ~= nil) then rows.quiet = true; end
end
function M.fp_cat2(win, btns, rows, words)
    local g = U.game_window_addr('fp_cat  ');
    local k = (g ~= nil) and rd16(g + 0x4C) or 0;
    local l = ATTR[k];
    if (l == nil) then return; end
    local b = plain_list('fp_cat2 ', btns, #l);
    if (b == nil) then return; end
    for i, a in ipairs(l) do if (words[i] == nil and a[2] == nil) then return; end end
    for i, a in ipairs(l) do
        local v, cols = ae and ae[a[1]] or nil, nil;
        if (v ~= nil) then cols = { ('%d / %d'):format(v[1], MAX), (v[1] < MAX) and ('next: %d'):format(v[2]) or 'max' }; end
        add(rows, b[i], words[i] or a[2], cols);
    end
    rows.title, rows.under = words.title or CATS[k], points();
end

M.ROWS = { ['mogdoor '] = M.mogdoor, ['guide00 '] = M.guide00, ['guide01 '] = M.guide01, ['fe_main '] = M.fe_main,
    ['fp_cat  '] = M.fp_cat, ['fp_cat2 '] = M.fp_cat2 };

----------------------------------------------------------------------------------------------------
-- One line up or down in a game list or number box: keys 1 and 2 of the same call as Right, Left, Ok and Cancel (3-6). Which is
-- which, and whether the game takes them there, is seen from what the number does.
----------------------------------------------------------------------------------------------------
local up = nil;   -- the key that makes the number bigger
function M.step(id, want, get)   -- want < 0 or > 0; get(): the number now. true: it moved
    for _, k in ipairs((up ~= nil) and { (want > 0) and up or 3 - up } or { 2, 1 }) do
        local v = get();
        pcall(U.game_key, id, k, true);
        local d = (get() or v) - v;
        if (d ~= 0) then up = (d > 0) and k or 3 - k; return true; end
    end
    return false;
end
-- the mouse wheel on the tutorial's topics: the row at the edge first, then a line further
function M.guide_wheel(back)
    local win = U.game_window_addr('guide01 ');
    local o = (win ~= nil) and object(win) or nil;
    if (o == nil) then return; end
    local function top() return rd32(o + 0x38); end
    local n, row = rd32(o + 0x40), back and 1 or 8;
    if ((back and top() == 0) or (not back and top() + 8 >= n)) then return; end
    pcall(U.game_pick, 'guide01 ', row, true, 'move');
    local from = top();
    for _ = 1, 4 do
        if (not M.step('guide01 ', back and -1 or 1, function () return rd32(o + 0x30); end) or top() ~= from) then return; end
    end
end

----------------------------------------------------------------------------------------------------
-- Search's level box under Refine: the numbers chosen here are put into the game's own box with its own keys, then its OK
----------------------------------------------------------------------------------------------------
local box = { win = nil, ok = false };
local function level_vals(win)
    local o = object(win);
    if (o == nil) then return nil; end
    return rd16(o + 0x18), rd16(o + 0x1A), o;
end
-- opened, and read right: both numbers the same and, for levels, your own. mine: your main level, or nil
function M.level_ready(win, mine)
    if (box.win ~= win) then box.win, box.ok, box.job, box.at = win, false, nil, os.clock(); end
    if (box.ok) then return box.bad ~= true; end
    local a, b = level_vals(win);
    if (a == nil or a ~= b or a > 99 or (mine ~= nil and a ~= mine)) then return false; end
    box.ok, box.bad = true, false;
    return true;
end
function M.level_go(id, lo, hi) box.job = { id = id, lo = lo, hi = hi, f = 2, picked = false, t = os.clock() }; end
function M.level_busy() return box.job ~= nil; end
-- a few steps a frame; box.bad: it didn't take them, so the game's box is shown with what it has
function M.level_tick()
    local j = box.job;
    if (j == nil) then return; end
    local win = U.game_window_addr(j.id);
    if (win == nil or win ~= box.win) then box.job = nil; return; end
    local want = (j.f == 2) and j.hi or j.lo;
    local function get() local a, b = level_vals(win); return (j.f == 2) and b or a; end
    if (os.clock() - j.t > 4) then box.job, box.bad = nil, true; return; end
    if (get() ~= want) then
        if (not j.picked) then j.picked = true; pcall(U.game_pick, j.id, j.f, true); return; end
        for _ = 1, 5 do
            local v = get();
            if (v == want) then break; end
            if (not M.step(j.id, want - v, get)) then box.job, box.bad = nil, true; pcall(U.game_key, j.id, 5); return; end
        end
        return;
    end
    if (j.picked) then j.picked = false; pcall(U.game_key, j.id, 5); return; end   -- done with this number
    if (j.f == 2) then j.f = 1; return; end
    local a, b = level_vals(win);
    box.job = nil;
    if (a == j.lo and b == j.hi) then pcall(U.game_pick, j.id, 3, true); else box.bad = true; end
end

----------------------------------------------------------------------------------------------------
-- Search's name box under Refine: the game keeps the typing, as a new linkshell's name (pagewin.lua)
----------------------------------------------------------------------------------------------------
local nm = { win = nil };
local function chat_line()
    local ok, on, s = pcall(function ()
        local cm = AshitaCore:GetChatManager();
        local v = cm:IsInputOpen();
        return v ~= nil and v ~= 0, cm:GetInputTextRaw();
    end);
    if (not ok or not on or type(s) ~= 'string') then return nil; end
    return (s:match('^[^%z]*'));
end
-- The name and whether it is being typed; nil: the game's box should show
function M.name_state(win)
    local o = object(win);
    if (o == nil) then return nil; end
    local t = '';
    for i = 0, 16 do
        local c = rd8(o + 0x18 + i);
        if (c == 0) then break; end
        if (i > 14 or c < 32 or c > 126) then return nil; end
        t = t .. string.char(c);
    end
    if (nm.win ~= win) then nm.win, nm.bad, nm.asked, nm.typed, nm.last = win, false, nil, nil, nil; end
    if (nm.bad) then return nil; end
    local s = chat_line();
    if (s ~= nil) then nm.asked, nm.last = nil, s; return s, true; end
    if (nm.last ~= nil) then   -- typed and closed: the name read here must be what was typed
        if (nm.last ~= t) then
            nm.typed = nm.typed or os.clock();
            if (os.clock() - nm.typed > 0.5) then nm.bad = true; return nil; end
        else nm.last, nm.typed = nil, nil; end
    end
    if (nm.asked ~= nil and os.clock() - nm.asked > 0.4) then nm.bad = true; return nil; end   -- asked to type, and it doesn't show here
    return t, false;
end
function M.name_type() nm.asked = os.clock(); end   -- its row was clicked

return M;
