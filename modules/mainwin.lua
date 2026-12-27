--[[
* MeebUI: meeb main menu, in place of the game's main menu (the "+" menu, Game UI page, /meebui main).
*
* While the game's main menu is open (opened as always), it is hidden and this list is drawn beside where it was, with
* the game's own rows. The game keeps the keys and the pad: its hidden cursor moves as always, and this list's
* highlight follows it; Enter / confirm open the row in the game. Its list submenus (Status, Magic, Synthesis,
* Abilities, Search, Region Info, Mog House) are hidden too and drawn left of this list the same way; other windows show as
* usual, meeb ones where MeebUI has them, like meeb equipment. A click on a submenu row picks it in the game
* (modules/ui.lua game_pick); a click on a main menu row does nothing yet (its rows and the game's count differ).
*
* Sources:
*   window id ..... 'menuwind' (onimitch/ffxi-ashita-minimapcontrol defines.lua main menu = 'menuwind'), seen in game
*                   in dev's /meebui cmd probe 12-14 (frame 2432,48 to 2544,250 of 2560x1080). Page 2 'socialme':
*                   from that list too, not seen in game yet.
*   cursor ........ CTkMenuCtrlData +0x4C (sruon/Ashita4-MenuManager raw/tk_menu_ctrl_data.h, MIT): dev's probe,
*                   cursor on Magic = 3, so 1 = the first row. Count +0x58 reads 15 with 12 rows shown (unknown why).
*   rows .......... dev's screenshot of the retail main menu 12-14 (the game draws them, Lua can't read them).
*   submenus ...... window ids from XIUI+'s native window table (Team-XIUI/XIUIplus src/shared/native_menu_windows.hpp:
*                   statcom 'Status Menu', mgcmenu 'Magic Menu', tskill1 'Synthesis Menu', abimenu 'Ability Menu',
*                   searchma 'Search Menu', cnqframe 'Region Info Menu', myroom 'Mog House Menu'); mgcmenu also seen
*                   in dev's probe 12-14. Mog House rows, and Map read as Mog House there: BG-Wiki Main Menu page.
*                   (cursor 8 on Trust, so 1 = the first row as the main menu). Rows from dev's screenshots 12-14.
*                   Party (prty1) is left to the game: its rows change with party state. Map and Linkshell open
*                   windows, not lists. Their rows are drawn left of the meeb main menu, lit by the game's cursor.
*   hiding ........ modules/ui.lua game_windows_vis / game_windows_cursor, as meeb Commands. The game draws this one
*                   anyway (dev 12-14), so /meebui main move (test) moves it off screen with the game's own move
*                   function (ui.lua game_window_move, XIUI+'s way), else by its frame.
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local U     = require('modules/ui');
local snap  = require('modules/snap');

local M = {};

-- the two command pages (Left / Right in the game switch them): page 2's id 'socialme' (minimapcontrol's list) is
-- confirmed by the dev's Help Desk probe 12-17 (cursor 8 on Help Desk, the 8th row; Help Desk's list 'faqsub' opens at
-- the left, 16,48 to 382,296, clear of meeb's menus)
local PAGES = {
    menuwind = { 'Status', 'Equipment', 'Magic', 'Items', 'Synthesis', 'Abilities', 'Party', 'Trade', 'Search',
        'Linkshell', 'Region Info', 'Map' },
    socialme = { 'Missions', 'Quests', 'Key Items', 'View House', 'Bazaar', 'Macros', 'Config', 'Help Desk',
        'Current Time', 'Communication', 'Shut Down', 'Log Out' },
};
-- the main menu's submenus (keys are the game's 8-character ids)
local SUBS = {
    ['statcom '] = { 'Status', { 'Profile', 'Job Levels', 'Master Levels', 'Combat Skl.', 'Magic Skl.', 'Craft Skl.',
        'Currencies', 'Currencies 2', 'Unity', 'Play Time', 'Merit Points', 'Job Points', 'Trust Ascension' } },
    ['mgcmenu '] = { 'Magic Spells', { 'White Magic', 'Black Magic', 'Songs', 'Ninjutsu', 'Summoning', 'Blue Magic',
        'Geomancy', 'Trust' } },
    -- the list is 'cmbmenu ' (dev's probe 12-17: cursor 1 of 2); 'tskill1 ' (the id list's 'Synthesis Menu') never opened
    ['cmbmenu '] = { 'Synthesis', { 'Crystal Synthesis', 'History' } },
    ['abimenu '] = { 'Abilities', { 'Job Traits', 'Job Abil.', 'Weapon Skl.', 'Ranged Atk.', 'Mount', 'Pet Command' } },
    ['searchma'] = { 'Search', { 'Area', 'Name', 'Job', 'Country', 'Race', 'Level', 'Master Level', 'Rank', 'Request',
        'Unity', 'Friend', 'Linkshell', 'Linkshell 2', 'Ballista', 'Monstrosity', 'Comment', 'Edit Comment' } },
    -- the list is 'region  ' (cursor N of 4); 'cnqframe' opens with it but is only a 14 px frame with no rows, so
    -- picks there reached Conquest only (dev's traces 12-17: beseige1 / campresu / colopoin open from rows 2-4)
    ['region  '] = { 'Region Info', { 'Conquest', 'Besieged', 'Campaign', 'Colonization' } },
    -- Map's list ('map0', dev's probe 12-17: 2432,48 to 2544,106, cursor 1 of 4): the client's layout (51.DAT 'map0')
    -- has 3 rows, element 1-3 top to bottom, and its title (element 4, so the count reads 4); the screenshot's 'Map'
    -- over Markers / Wide Scan / Change Map is that title. Labels read from the client's file 12-25: no longer test only.
    ['map0    '] = { 'Map', { 'Markers', 'Wide Scan', 'Change Map' } },
    -- BG-Wiki Main Menu (Mog House): Remodel is last, so a menu without it shifts no row above it
    ['myroom  '] = { 'Mog House', { 'Storage', 'Delivery Box', 'Change Jobs', 'Gardening', 'Layout', 'Open/Close Mog',
        'Remodel' } },
};
-- In a Mog House or the Mog Garden (zone 280, Windower Resources zones.lua) the game's Map row reads Mog House
-- (BG-Wiki Main Menu): same row, new name.
local function in_mog()
    local ok, r = pcall(function () return require('modules/zl/client').in_mog(); end);
    if (ok and r) then return true; end
    local okz, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return okz and z == 280;
end
-- The game's cursor (+0x4C) holds a row's element number, which is not its place on screen in some menus: the
-- client's menu layouts (ROM/119/51.DAT, 'menu    <id>' chunks; element number at +0x12, y at +0x04, read with
-- XiView's stock copy, handoff/menu-dat-layout.md 12-16) put Synthesis at element 10 though it shows 5th, so Trade
-- read 7 and Communication 9 (the dev's trace 12-15). NUMS[id][row] = the element shown at that row, top to bottom.
-- Rows not listed here are read by where the game draws its buttons (ui.lua game_window_vrow), else as the cursor.
local NUMS = {
    menuwind     = { 1, 2, 3, 4, 10, 5, 6, 7, 8, 9, 11, 12 },
    socialme     = { 1, 2, 3, 4, 5, 6, 7, 8, 10, 9, 11, 12 },
    ['statcom2'] = { 1, 2, 12, 3, 4, 5, 6, 10, 11, 9, 7, 8, 13 },   -- why the keys skipped Craft Skl. and Currencies 2
    ['abimenu '] = { 1, 2, 3, 4, 6, 5 },                           -- Mount 6, Pet Command 5
};
-- The lit row and a row -> element map for game_pick (raw), for the open window id with nrows rows. The map is nil
-- when neither the table nor the buttons gave one (then the caller reads the cursor as before).
local function lit_row(id, nrows)
    local nums = NUMS[id];
    if (nums ~= nil and #nums == nrows) then
        local okc, c = pcall(U.game_window_cursor, id);
        local cur = nil;
        if (okc and c ~= nil) then for i, e in ipairs(nums) do if (e == c) then cur = i; break; end end end
        return cur, nums;
    end
    local okv, vr, vmap = pcall(U.game_window_vrow, id, nrows);
    if (okv and vmap ~= nil) then return vr, vmap; end
    return nil, nil;
end
-- The Status list can open as 'statcom2' too: same 13 rows, but its count +0x58 reads 14 and its cursor is one
-- ahead (the dev's trace 12-16: cursor 6 opened Currencies, the 7th row), so off = 1 maps meeb's rows to the game's.
SUBS['statcom2'] = { SUBS['statcom '][1], SUBS['statcom '][2], off = 1 };
-- Rows the game has switched off (dev 12-25: "idk hy i cant get to em": meeb drew Mog House > Layout as any other row in a
-- rented room, where the game greys it): drawn grey, with why under the mouse. A click still goes to the game, which says no.
local OFF_BT, OFF_COL = {}, ML.OFF;
local function off_rows(id)   -- [button number] = true
    local ok, n = pcall(U.game_window_buttons, id, OFF_BT);
    local t = nil;
    if (ok and n ~= nil) then
        for i = 1, n do if (OFF_BT[i][7] == 5) then t = t or {}; t[OFF_BT[i][1]] = true; end end
    end
    return t;
end
-- the Mog House menu's 6th row in the game's own words, 'Open Mog House' or its opposite (its button's label, the dev's probe
-- 12-25 07:11Z); after off_rows, which reads the buttons
local function mog_open_row()
    for i = 1, 12 do
        local e = OFF_BT[i];
        if (e ~= nil and e[1] == 6 and e[8] ~= nil and e[8] >= 0x10000 and e[8] < 0xFFFF0000) then
            local t = {};
            for k = 0, 23 do
                local c = ashita.memory.read_uint8(e[8] + k);
                if (c == nil or c < 0x20 or c > 0x7E) then break; end
                t[#t + 1] = string.char(c);
            end
            return (table.concat(t):match('^%u%l+ Mog House$'));
        end
    end
    return nil;
end
-- Layout isn't in a rented room (Jeuno's all are, and other nations' cities): HorizonXI wiki, Rent-a-Room. Remodel needs the
-- second floor, and both need the house closed to visitors and the Moogle there: vana-client docs/modlog/mog-house.md.
local OWN = 'Only in your own nation\'s Mog House';
local WHY = {
    ['myroom  '] = { [4] = 'Not while your Moogle is away.', [5] = OWN .. ', not a rented room (all of Jeuno), and while it is closed to visitors.',
        [6] = OWN .. ', not a rented room.', [7] = OWN .. ', once it has a second floor, and while it is closed to visitors.' },
};
local function off_tip(id, no)
    if (imgui.IsItemHovered()) then imgui.SetTooltip((WHY[id] or {})[no] or 'The game has this switched off right now.'); end
end
-- in Monstrosity (job 23, Monstrosity's MON) the main menu's second row is Customization and the last stays Map (vana-client
-- docs/modlog/activities.md)
local function monster()
    local ok, j = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetMainJob(); end);
    return ok and j == 23;
end
local WANT = { menuwind = true, socialme = true };
local SUBW = {};
for k in pairs(SUBS) do SUBW[k] = true; end
local ALL = { menuwind = true, socialme = true };
for k, v in pairs(SUBS) do if (not v.test) then ALL[k] = true; end end   -- test lists: hidden only while /mui main nest
local out, sout = {}, {};
local keep_on_screen;
local main_rect = { 0, 0, 0 };   -- the meeb main menu's x, y, width this frame (sub_x / sub_w: its open list)
-- the left edge of meeb's menus (the main menu, and its open list when that sits left of it)
local function menus_left()
    local x = main_rect[1];
    if ((main_rect.sub_w or 0) > 0 and main_rect.sub_x ~= nil and main_rect.sub_x < x) then x = main_rect.sub_x; end
    return x;
end
local cfg = nil;
local was_open = false;
local moved = false;
local P_OPEN = { true };
local trace, last = false, nil;
-- /meebui main move (testing, off by default, not saved): moves the game's main menu frame past the right edge of the
-- screen, as its visibility bytes don't hide it (dev 12-14). moved_w[win] = { l, t, r, b, nx, ny } as the game had it
-- (nx, ny: its left / top as a share of the screen, for meeb's place).
local moved_w = {};
-- the game's main menu off screen while meeb's shows (dev 12-16: it still drew at the right): on unless /meebui main
-- move turned it off (saved)
local function move_on() return cfg ~= nil and cfg.main_move ~= false; end
local sub_moved = nil;   -- the open list moved off screen (M.render)   -- /meebui main trace: the game window's raw fields in chat, on every change

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 200);
-- the row whose submenu or window has the keys: lit at half strength (ML.lit dim; dev 12-17 "menu mismatched too")

local main_w = 0;   -- the menu's row width last frame (wider than usual with a big text size)
local function draw()
    local d = imgui.GetIO().DisplaySize;
    local w = math.max(theme.px(150), main_w);
    local ex, ey = tonumber(cfg.main_x), tonumber(cfg.main_y);
    if (ex == nil or ey == nil) then
        -- left of the game's menu: its submenus open in its own place and stay in view
        local nx, ny = out[2], out[3];
        for _, m in pairs(moved_w) do
            if (WANT[m.id]) then nx, ny = m[5], m[6]; break; end   -- moved: where the game had it
        end
        ex, ey = math.floor(nx * d.x) - w - theme.px(20), math.floor(ny * d.y);
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('main');
    snap.pre('main', true);
    local fp = theme.font_push((tonumber(cfg.main_fs) or 100) / 100);
    if (imgui.Begin('##meebui_main', P_OPEN, FLAGS)) then
        snap.post('main', snap.all);
        snap.grab('main');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('main')) then
            if (wx ~= cfg.main_x or wy ~= cfg.main_y) then cfg.main_x, cfg.main_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        main_rect[1], main_rect[2], main_rect[3] = wx, wy, ww;
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');   -- meeb Commands' look
        ML.title('Menu');
        local id = out[1];
        local rows = PAGES[id] or PAGES.menuwind;
        -- the lit row by where the game draws its buttons (ui.lua game_window_vrow): the cursor holds a button
        -- number, which drifted from the row on Trade / Communication (dev 12-15). Else the raw cursor, as before.
        local cur, vmap = lit_row(id, #rows);
        if (vmap == nil) then
            vmap = nil;
            local okc, c = pcall(U.game_window_row, id);
            cur = okc and c or nil;
        end
        local okf, f = pcall(U.focus_id);
        local here = okf and f == id;   -- a submenu or window opened from it has the keys: its row shows dim
        local mon = (id == 'menuwind') and monster();
        local mog = (id == 'menuwind') and not mon and in_mog();
        local offs = off_rows(id);
        w = ML.fit(theme.px(150), rows, ML.icons_on() and (imgui.GetFontSize() + theme.px(4)) or 0);
        main_w = w;
        for i, name in ipairs(rows) do
            if (mog and name == 'Map') then name = 'Mog House'; elseif (mon and name == 'Equipment') then name = 'Customization'; end
            local no = (vmap ~= nil) and vmap[i] or i;
            local grey = offs ~= nil and offs[no] == true;
            local on = (cur == i);
            local dim = on and not here;
            ML.sel_push();
            ML.lit(on, dim, w);
            local iw = ML.icon(name);
            if (grey) then imgui.PushStyleColor(ImGuiCol_Text, OFF_COL); end
            local hit = ML.selectable(name .. '##gmain_' .. i, on, 0, { w - iw, 0 }, grey);
            if (grey) then imgui.PopStyleColor(1); off_tip(id, no); end
            -- the row under the mouse lights the game's cursor too; one click picks it (dev 12-22: fewer clicks)
            if (ML.hover_new('main', i) and here and not on and not snap.all) then
                if (vmap ~= nil) then pcall(U.game_pick, id, vmap[i], true, 'move'); else pcall(U.game_pick, id, i, false, 'move'); end
            end
            if (hit and here and not snap.all) then
                if (vmap ~= nil) then pcall(U.game_pick, id, vmap[i], true); else pcall(U.game_pick, id, i, false); end
            end
            ML.sel_pop();
        end
        if (here) then ML.back(id); end   -- right click: back, as Escape
    end
    imgui.End();
    theme.font_pop(fp);
end

-- The open submenu (sid: its id) left of the meeb main menu, its rows lit by the game's cursor as the main menu's.
local function draw_sub(sid)
    local sub = SUBS[sid];
    if (sub == nil) then return; end
    local w = theme.px(150);
    local gap = theme.px(6);
    -- which side of the main menu it opens on (main_sub_side 'left' / 'right', dev 12-17); the other side when it
    -- would run off the screen
    local sw = main_rect.sub_w or (w + theme.px(16));
    local dx = imgui.GetIO().DisplaySize.x or 0;
    local lx, rx = main_rect[1] - gap - sw, main_rect[1] + main_rect[3] + gap;
    local sx = lx;
    if (cfg.main_sub_side == 'right') then sx = (rx + sw <= dx or lx < 0) and rx or lx;
    elseif (lx < 0 and rx + sw <= dx) then sx = rx; end
    main_rect.sub_x = sx;
    imgui.SetNextWindowPos({ sx, main_rect[2] }, ImGuiCond_Always);
    local fp = theme.font_push((tonumber(cfg.main_fs) or 100) / 100);
    if (imgui.Begin('##meebui_main_sub', P_OPEN, FLAGS)) then
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        main_rect.sub_w = ww;   -- (last frame's width places it next frame)
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title(sub[1]);
        -- by where the game draws its buttons (as the main menu above): the Status list skipped Craft Skl. and
        -- Currencies 2 on the keys (dev 12-16), which a fixed offset can't follow. Else the raw cursor less 'off'.
        local off = sub.off or 0;
        local cur, vmap = lit_row(sid, #sub[2]);
        if (vmap == nil) then
            vmap = nil;
            local okc, c = pcall(U.game_window_row, sid);   -- (plus its scroll: Search has 17 rows)
            cur = (okc and c ~= nil) and (c - off) or nil;
        end
        local okf, f = pcall(U.focus_id);
        local here = okf and f == sid;   -- a window opened from it has the keys: its row shows dim
        local offs = off_rows(sid);
        w = ML.fit(w, sub[2]);
        for i, name in ipairs(sub[2]) do
            local no = (vmap ~= nil) and vmap[i] or (i + off);
            if (sid == 'myroom  ' and no == 6) then name = mog_open_row() or name; end
            local grey = offs ~= nil and offs[no] == true;
            local on = (cur == i);
            local dim = on and not here;
            ML.sel_push();
            ML.lit(on, dim, w);
            if (grey) then imgui.PushStyleColor(ImGuiCol_Text, OFF_COL); end
            local hit = ML.selectable(name .. '##gmsub_' .. i, on, 0, { w, 0 }, grey);
            if (grey) then imgui.PopStyleColor(1); off_tip(sid, no); end
            if (ML.hover_new('msub', i) and here and not on and not snap.all) then
                if (vmap ~= nil) then pcall(U.game_pick, sid, vmap[i], true, 'move'); else pcall(U.game_pick, sid, i + off, false, 'move'); end
            end
            if (hit and not snap.all) then
                -- picks the row in the game, as Enter on it (ui.lua game_pick)
                if (vmap ~= nil) then pcall(U.game_pick, sid, vmap[i], true); else pcall(U.game_pick, sid, i + off); end
            end
            ML.sel_pop();
        end
        if (here) then ML.back(sid); end
    end
    imgui.End();
    theme.font_pop(fp);
end

-- Windows the game opens on their own, not from the main menu (ids, rows and counts from the dev's /mui cmd probe
-- 12-15): the Nomad Moogle's menu ('mogext  ', 3 rows) its Delivery Box ('mogpost ', 2 rows) and Change Jobs
-- ('jobchang', 2 rows) choices, drawn right of the moogle menu (else where the game has them). Each game window is
-- hidden only while its row count matches ours, so other rows stay the game's.
local SOLO = {
    ['mogext  '] = { 'Moogle', { 'Storage', 'Delivery Box', 'Change Jobs' } },
    ['mogpost '] = { 'Delivery Box', { 'Receive', 'Send' }, parent = 'mogext  ' },
    ['jobchang'] = { 'Change Jobs', { 'Main Job', 'Support Job' }, parent = 'mogext  ', now = true },
    -- Storage's bag list ('storage2', 14 rows) and the job grid ('jobcselu', 22 rows, job ids 1-22 in order, two
    -- columns as the game's), both from the dev's probe and screenshots 12-15.
    ['storage2'] = { 'Storage', { 'Mog Safe', 'Mog Safe 2', 'Mog Locker', 'Mog Satchel', 'Mog Sack', 'Mog Case',
        'Mog Wardrobe', 'Mog Wardrobe 2', 'Mog Wardrobe 3', 'Mog Wardrobe 4', 'Mog Wardrobe 5', 'Mog Wardrobe 6',
        'Mog Wardrobe 7', 'Mog Wardrobe 8' }, parent = 'mogext  ' },
    -- Mog House > Storage's own bag list ('storage ', 15 rows with Storage 3rd: dev's shot 12-25, cursor 3 of 15 on
    -- Storage; the client's layout has buttons 1-15 top to bottom). itemwin.lua reads the bag picked here.
    ['storage '] = { 'Storage', { 'Mog Safe', 'Mog Safe 2', 'Storage', 'Mog Locker', 'Mog Satchel', 'Mog Sack',
        'Mog Case', 'Mog Wardrobe', 'Mog Wardrobe 2', 'Mog Wardrobe 3', 'Mog Wardrobe 4', 'Mog Wardrobe 5',
        'Mog Wardrobe 6', 'Mog Wardrobe 7', 'Mog Wardrobe 8' } },
    ['jobcselu'] = { 'Job', { 'Warrior', 'Monk', 'White Mage', 'Black Mage', 'Red Mage', 'Thief', 'Paladin',
        'Dark Knight', 'Beastmaster', 'Bard', 'Ranger', 'Samurai', 'Ninja', 'Dragoon', 'Summoner', 'Blue Mage',
        'Corsair', 'Puppetmaster', 'Dancer', 'Scholar', 'Geomancer', 'Rune Fencer' }, parent = 'jobchang', cols = 2,
        lv = true, now = true },
    -- Search > Edit Comment's categories ('comgenre', dev's probe 12-17 2432,48 to 2544,170). The client's layout
    -- (51.DAT 'comgenre') has 7 rows, element 1-7 top to bottom, plus its title (element 8, so the count reads 8):
    -- the screenshot's first line 'Options' is that title. Labels read from the client's own file 12-25
    -- (modules/optmenus.lua), so no longer test only.
    ['comgenre'] = { 'Comment', { 'EXP Party', 'Battle Content', 'Missions & Quests', 'Item', 'Linkshell',
        'Looking for Friends', 'Others' }, alt = 8, chk = true },
    -- Main menu page 2's lists (ids and counts from the dev's probes 12-17 on 1477, labels from the dev's screenshots,
    -- row order from the client's layout 51.DAT: ord[row] = the button number the game's cursor holds; alt: the count
    -- read with the list's title). Their own nested lists stay the game's.
    ['missionm'] = { 'Missions', { 'Nations', 'Zilart', 'Promathia', 'Aht Urhgan', 'Altana', 'Adoulin', 'Add-ons' },
        ord = { 1, 2, 3, 4, 5, 7, 6 } },
    ['mogcont '] = { 'View House', { 'Mog Safe', 'Mog Safe 2', 'Storage', 'Mog Locker', 'Mog Satchel', 'Mog Sack',
        'Mog Case', 'Mog Wardrobe', 'Mog Wardrobe 2', 'Mog Wardrobe 3', 'Mog Wardrobe 4', 'Mog Wardrobe 5',
        'Mog Wardrobe 6', 'Mog Wardrobe 7', 'Mog Wardrobe 8' }, ord = { 1, 8, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15 } },
    ['bazaar  '] = { 'Bazaar', { 'Set Prices', 'Edit Comment' }, alt = 3 },
    ['mcrmenu '] = { 'Macros', { 'Edit Macro', 'Edit Equip.Set' }, alt = 3 },
    ['commenu '] = { 'Communication', { 'Friend List', 'Emote List' }, alt = 3 },
    ['configwi'] = { 'Config', { 'Gameplay', 'Chat Filters', 'Font Colors', 'Windows', 'Log', 'Misc.', 'Misc. 2',
        'Misc. 3', 'Misc. 4', 'Effects', 'Mouse/Cam.', 'Global', 'Gamepad' },
        ord = { 1, 2, 3, 4, 10, 5, 6, 11, 12, 7, 8, 9, 13 }, alt = 14 },
    -- Items > Enter on an item ('iuse', dev's probes 12-17 22:44 and 22:52: Use is row 1, Drop row 2, the count reads 3
    -- with its title 'Item'; the same two rows for Ash Wood and Panacea) and its Drop's yes / no ('sortyn': Yes 1,
    -- No 2, the game lights No first; title 'Commands'). Keys stay the game's; one click picks (asks: Drop has that box after it).
    ['iuse    '] = { 'Item', { 'Use', 'Drop' }, alt = 3, asks = true },
    -- Items' sort Options (numpad +; dev's probes 12-17 22:44 and 22:57: itmsort2, count 3, cursor 1 on Auto; the
    -- client's layout has the same 3 rows for itmsortw, Item Sorting). Rows 2 and 3 in layout order.
    ['itmsort2'] = { 'Options', { 'Auto', 'Manual', 'Recycle Bin' } },
    ['itmsortw'] = { 'Item Sorting', { 'Auto', 'Manual', 'Recycle Bin' } },
    ['sortyn  '] = { 'Commands', { 'Yes', 'No' }, alt = 3 },
    -- Party's lists (rows from dev's screenshots 12-16/12-17, ord from the client's layout 51.DAT as the windows
    -- thread's notes give it; counts read with the title, so alt = rows + 1). Checked in game by dev 12-17 23:07 to
    -- 23:08: prty3 Member List lit on cursor 2, Distribution on 3; prty8 Quartermaster on 2 and picking it set the
    -- quartermaster. prty1 matched 4 reads. prty2 and prty7: labels and order read from the client's file 12-25. Greyed rows
    -- (Alliance...) drawn as the rest.
    ['prty1   '] = { 'Party', { 'Seek Party', 'Find Member', 'Request', 'View Request', 'Autogroup', 'Languages',
        'Alarm Type' }, ord = { 1, 2, 5, 6, 3, 4, 7 }, alt = 8 },
    ['prty2   '] = { 'Party', { 'Member List', 'Request', 'View Request', 'Rearrange', 'Focus', 'Distribution',
        'Disband' }, ord = { 1, 6, 7, 4, 5, 2, 3 }, alt = 8, chk = true },
    ['prty3   '] = { 'Party', { 'Find Member', 'Member List', 'Request', 'View Request', 'Distribution',
        'Chg. Leader', 'Rearrange', 'Focus', 'Rmv. Member', 'Disband', 'Alliance', 'Level Sync' },
        ord = { 1, 2, 11, 12, 3, 4, 9, 10, 5, 6, 7, 8 }, alt = 13 },
    ['prty7   '] = { 'Party', { 'Find Member', 'Member List', 'Request', 'View Request', 'Distribution',
        'Change Leader', 'Rearrange', 'Focus', 'Remove Member', 'Disband', 'Dissolve', 'Level Sync' },
        ord = { 1, 2, 11, 12, 3, 4, 9, 10, 5, 6, 7, 8 }, alt = 13, chk = true },
    ['prty8   '] = { 'Distribution', { 'Lottery', 'Quartermaster' }, alt = 3, parent = 'prty3   ' },
    -- Search Results' Options ('scoption', Member List or Search > Enter on a name; dev's probe 12-17 23:07: 2432,48 to
    -- 2544,138, count 6, cursor 1 on Tell). Labels and button order from the client's file 12-25.
    ['scoption'] = { 'Options', { 'Tell', 'Request', 'Cancel Request', 'Send Message', 'Invite' },
        ord = { 1, 4, 5, 2, 3 }, alt = 6, chk = true, by = 'scresult' },
    -- meeb Commands > Abilities' list of kinds ('abiselec': dev's /meebui lists dump 12-18 with it open from the
    -- game's command menu: count 6 with its title, buttons 1-5 top to bottom by y at 790, 806, 822, 854, 838, so Mount is
    -- button 5 and Pet Command button 4; labels from dev's screenshot 12-18). cmd: drawn while meeb Commands hands
    -- Magic / Abilities to the game's menu, even with the meeb main menu off.
    ['abiselec'] = { 'Abilities', { 'Job Abil.', 'Weapon Skl.', 'Ranged Atk.', 'Mount', 'Pet Command' },
        ord = { 1, 2, 3, 5, 4 }, alt = 6, cmd = true },
    -- Trust Ascension's list ('fe_main ', 7 rows; the dev's probe and screenshot 12-15, rows confirmed by the dev).
    -- Off 12-16 (dev: keys didn't reach it, only clicks; rows drawn wrong): the game's own list shows until a trace
    -- of it is in.
    -- ['fe_main '] = { 'Trust Ascension', { 'Alter Ego Points', 'Tank', 'Melee Fighter', 'Ranged Fighter',
    --     'Offensive Caster', 'Healer', 'Support' }, alt = 8 },
};
-- the small option menus (sorting, friends, macros, gardening, furniture, Monstrosity ...), from the client's menu file
local OPT = require('modules/optmenus');
for k, v in pairs(OPT.LIST) do if (SOLO[k] == nil) then SOLO[k] = v; end end
local SOLOW = {};
for k in pairs(SOLO) do SOLOW[k] = true; end
local solo_out, solo_open, solo_rect = {}, {}, {};
-- where one of these lists is drawn now: x, y, width, height; nil while it isn't (boxwin.lua puts its boxes beside it)
function M.solo_at(id)
    local r = solo_open[id] and solo_rect[id] or nil;
    if (r ~= nil) then return r[1], r[2], r[3], r[4]; end
end
-- The game's help bar goes while a moogle's menus are meeb's (dev 12-27: "y" to hiding it there), as with the main menu;
-- the bag's list opened from them does the same (itemwin.lua). mogpost's Delivery Box itself is the game's window: its help shows.
local MOOGLE = { 'mogext  ', 'mogpost ', 'jobchang', 'storage2', 'storage ', 'jobcselu' };
local function moogle_help()
    local on = false;
    for _, id in ipairs(MOOGLE) do if (solo_open[id]) then on = true; break; end end
    pcall(U.help_bar, 'moogle', on);
end
local function solo_restore(keep)
    for id in pairs(solo_open) do
        if (keep == nil or not keep[id]) then
            local one = { [id] = true };
            pcall(U.game_windows_vis, one, 1);
            pcall(U.game_windows_cursor, one, 1);
            for win, m in pairs(moved_w) do   -- moved off screen (below): back where the game had it
                if (m.id == id) then
                    if (m.x ~= nil) then pcall(U.game_window_move, win, m.x, m.y);
                    else pcall(U.game_window_frame, win, m[1], m[2], m[3], m[4]); end
                    moved_w[win] = nil;
                end
            end
            solo_open[id] = nil;
        end
    end
    if (keep == nil) then moogle_help(); end
end
local function job_lv(i)
    local ok, lv = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetJobLevel(i); end);
    return (ok and lv) or 0;
end
-- The jobs on now (dev 12-24: "should more clearly show what the currently selected respective job is"): read live
-- from the player each frame. Job ids 1-22 are the job grid's rows in order (as job_lv).
local JOB3 = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN',
    'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
local function jobs_now()
    local ok, m, ml, s, sl = pcall(function ()
        local pl = AshitaCore:GetMemoryManager():GetPlayer();
        return pl:GetMainJob(), pl:GetMainJobLevel(), pl:GetSubJob(), pl:GetSubJobLevel();
    end);
    if (not ok) then return 0, 0, 0, 0; end
    return m or 0, ml or 0, s or 0, sl or 0;
end
local solo_moved = false;
local function solo_draw(id, sub, x, y)
    -- the job grid: room for 'Rune Fencer  L99  main'; Change Jobs: 'Support Job  DNC58'
    local w = theme.px(sub.cols and 210 or (sub.now and 175) or 150);
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    -- a list with no parent (the Nomad Moogle's menu...) moves with Move windows (dev 12-17: "cant move this menu");
    -- its own lists follow it
    local key = (sub.parent == nil) and ('solo_' .. id:gsub(' ', '')) or nil;
    if (key ~= nil) then snap.pre(key, false); end
    local fp = theme.font_push((tonumber(cfg.main_fs) or 100) / 100);
    if (imgui.Begin('##meebui_solo_' .. id, P_OPEN, FLAGS)) then
        if (key ~= nil) then
            snap.post(key, snap.all);
            snap.grab(key);
            local px, py = imgui.GetWindowPos();
            if (snap.dragging(key)) then
                if (type(cfg.solo_pos) ~= 'table') then cfg.solo_pos = {}; end
                local sp = cfg.solo_pos[key];
                if (sp == nil or sp[1] ~= px or sp[2] ~= py) then cfg.solo_pos[key], solo_moved = { px, py }, true; end
            elseif (solo_moved) then
                solo_moved = false;
                pcall(settings.save, 'bar');
            end
        end
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        solo_rect[id] = { wx, wy, ww, wh };
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title(sub[1]);
        local okc, cur = pcall(U.game_window_row, id);
        cur = okc and cur or nil;
        local okf, f = pcall(U.focus_id);
        local here = okf and f == id;   -- a window opened from it has the keys: its row shows dim
        -- the jobs on now: Change Jobs names them beside its rows; the job grid tags them 'main' / 'sub', gold for the
        -- side being changed (Change Jobs' lit row while the grid is open), dim for the other
        local mj, ml, sj, sl, side = 0, 0, 0, 0, nil;
        if (sub.now) then
            mj, ml, sj, sl = jobs_now();
            if (sub.lv) then local oks, r = pcall(U.game_window_row, 'jobchang'); side = oks and r or nil; end
        end
        local offs = off_rows(id);
        if (sub.lv) then w = ML.fit(w, { ('%s main'):format(theme.pad('Rune Fencer   L99', 17)) }, imgui.GetFontSize());
        elseif (sub.now) then w = ML.fit(w, { ('%s DNC99'):format(theme.pad('Support Job', 12)) });
        else w = ML.fit(w, sub[2]); end
        for r, name in ipairs(sub[2]) do
            local i = sub.ord and sub.ord[r] or r;   -- the row's button number (the game's cursor value)
            local grey = offs ~= nil and offs[i] == true;
            local on = (cur == i);
            local dim = on and not here;
            ML.sel_push();
            ML.lit(on, dim, w);
            local lv = sub.lv and job_lv(i) or nil;
            if (lv ~= nil and lv > 0) then name = ('%s L%d'):format(theme.pad(name, 13), lv); end
            -- Change Jobs: the jobs on now beside its rows (information, no mark); the job grid: the shared 'set now'
            -- mark (ML.cur) on the main and support jobs, tagged, full for the side being changed, half for the other
            local cur, cdim = false, false;
            if (sub.now and not sub.lv) then
                local j, l = (i == 1) and mj or sj, (i == 1) and ml or sl;
                if (JOB3[j] ~= nil) then name = ('%s %s%d'):format(theme.pad(name, 12), JOB3[j], l); end
            elseif (sub.now and (i == mj or i == sj)) then
                local is_side = (i == mj and side == 1) or (i == sj and side == 2);
                name = ('%s %s'):format(theme.pad(name, 17), (i == mj) and 'main' or 'sub');
                cur, cdim = true, not (is_side or side == nil);
            end
            ML.cur(cur, w, cdim);
            if (lv ~= nil and lv == 0) then imgui.PushStyleColor(ImGuiCol_Text, ML.OFF); end
            if (grey) then imgui.PushStyleColor(ImGuiCol_Text, OFF_COL); end
            local hit = ML.selectable(name .. '##gmsolo_' .. id .. i, on, 0, { w, 0 }, grey or lv == 0);
            if (grey) then imgui.PopStyleColor(1); off_tip(id, i); end
            -- as the main menu: the row under the mouse lights, one click picks (dev 12-22), but for rows that throw something
            -- away: those take a second click, unless the game asks after them itself (sub.asks)
            local ck = OPT.CARE[sub[2][r]] and not sub.asks and ('solo' .. id .. i) or nil;
            if (ck ~= nil) then ML.sure_tip(ck); end
            local hov = ML.hover_new('solo' .. id, i);
            if (here and not snap.all) then
                if (hit and (ck == nil or ML.sure(ck))) then pcall(U.game_pick, id, i, false, on and 'ok' or nil);
                elseif ((hit or hov) and not on) then pcall(U.game_pick, id, i, false, 'move'); end
            end
            if (lv ~= nil and lv == 0) then imgui.PopStyleColor(1); end
            ML.cur_end(cur);
            ML.sel_pop();
            if (sub.cols and r % sub.cols ~= 0) then imgui.SameLine(); end
        end
        if (here) then ML.back(id); end   -- right click: back, as Escape
    end
    imgui.End();
    theme.font_pop(fp);
end
local function solo_render(only_cmd)   -- only_cmd: just the lists meeb Commands opens (cmd = true)
    local ok, n = pcall(U.game_windows, SOLOW, solo_out, false, true);
    n = ok and n or 0;
    local found, order = {}, {};
    for k = 0, n - 1 do
        local id = solo_out[k * 5 + 1];
        local sub = SOLO[id];
        local okw, win = pcall(U.game_window_addr, id);
        if (sub ~= nil and sub.test and cfg.main_nest ~= true) then sub = nil; end   -- test-only lists: /mui main nest
        if (sub ~= nil and only_cmd and not sub.cmd) then sub = nil; end
        if (sub ~= nil and okw and win ~= nil and (ashita.memory.read_uint16(win + 0x58) == #sub[2]
                or ashita.memory.read_uint16(win + 0x58) == sub.alt)   -- alt: a count that reads one more
                and (not sub.chk or OPT.matches(U, id, sub))) then     -- chk: and exactly these buttons
            found[id] = { solo_out[k * 5 + 2], solo_out[k * 5 + 3] };
            order[#order + 1] = id;
        end
    end
    solo_restore(found);
    if (#order == 0) then return; end
    local function depth(id) local n = 0; while (SOLO[id] and SOLO[id].parent) do n, id = n + 1, SOLO[id].parent; end return n; end
    table.sort(order, function (x, y) return depth(x) < depth(y); end);   -- parents first
    local d = imgui.GetIO().DisplaySize;
    local drawn = {};   -- this frame's lists so far: { x, y, w, h }
    for _, id in ipairs(order) do
        local sub = SOLO[id];
        if (not solo_open[id]) then
            local one = { [id] = true };
            pcall(U.game_windows_vis, one, 0);
            pcall(U.game_windows_cursor, one, 0);
            solo_open[id] = true;
        end
        -- these ignore the visibility bytes (as 'menuwind' does, dev 12-15): moved off screen as /mui main move does
        local fx, fy = found[id][1], found[id][2];
        M.move_one(id, fx, fy);
        for _, m in pairs(moved_w) do
            if (m.id == id) then fx, fy = m[5], m[6]; break; end   -- moved: where the game had it
        end
        local x, y = math.floor(fx * d.x), math.floor(fy * d.y);
        local pr = sub.parent and found[sub.parent] and solo_rect[sub.parent];
        if (pr) then x, y = pr[1] + pr[3] + theme.px(6), pr[2]; end
        if (sub.by ~= nil) then   -- beside the meeb list it opens from, at its lit row (mirrorwin.lua)
            local mw = package.loaded['modules/mirrorwin'];
            local r = mw ~= nil and mw.drawn ~= nil and mw.drawn[sub.by] or nil;
            if (r ~= nil and r.at ~= nil and os.clock() - r.at < 0.5) then x, y = r.x + r.w + theme.px(6), r.liy or r.y; end
        end
        local sp = (sub.parent == nil and type(cfg.solo_pos) == 'table') and cfg.solo_pos['solo_' .. id:gsub(' ', '')] or nil;
        local placed = type(sp) == 'table' and tonumber(sp[1]) ~= nil and tonumber(sp[2]) ~= nil;
        if (placed) then x, y = tonumber(sp[1]), tonumber(sp[2]); end   -- where it was moved (Move windows)
        -- off the screen's right edge (Trust Ascension's list sits at the game's right edge, dev 12-16): left of
        -- meeb's menus instead (the main menu and the open list left of it), else just inside the edge
        local sw = (solo_rect[id] and solo_rect[id][3]) or theme.px(150);
        if (x + sw > d.x) then
            local g = theme.px(6);
            local lx = (main_rect[3] > 0) and (menus_left() - g - sw) or -1;
            x = (lx >= 0) and lx or math.max(0, d.x - sw - g);
        end
        -- the game puts these at the log's top-left: keep them above meebChat, not under it
        local okc, cx, cy, cw = pcall(function () return require('modules/goomchat').rect(); end);
        local w = (solo_rect[id] and solo_rect[id][3]) or theme.px(150);
        local h = (solo_rect[id] and solo_rect[id][4]) or theme.px(90);
        if (not placed and okc and cx ~= nil and x < cx + cw and x + w > cx and y + h > cy) then
            y = math.max(0, cy - h - theme.px(6));
        end
        -- past the screen's bottom (dev 12-17: Change Jobs' job grid beside the moogle menu at the log's top-left):
        -- moved up to fit
        if (y + h > d.y) then y = math.max(0, d.y - h - theme.px(6)); end
        -- two lists the game opens in one spot (dev 12-18: Items' sort Options and an item's Use / Drop, both at the
        -- top right, one over the other): a list not moved by hand goes beside the one already there, on the nested
        -- lists' side (main_sub_side), else the other side when that runs off the screen
        if (not placed) then
            local g = theme.px(6);
            for _ = 1, #drawn do
                local hit = nil;
                for _, r in ipairs(drawn) do
                    if (x < r[1] + r[3] and x + w > r[1] and y < r[2] + r[4] and y + h > r[2]) then hit = r; break; end
                end
                if (hit == nil) then break; end
                local lx, rx = hit[1] - w - g, hit[1] + hit[3] + g;
                if (cfg.main_sub_side == 'right') then x = (rx + w <= d.x) and rx or math.max(0, lx);
                else x = (lx >= 0) and lx or math.min(rx, d.x - w); end
            end
        end
        drawn[#drawn + 1] = { x, y, w, h };
        solo_draw(id, sub, x, y);
    end
end

-- Game lists meeb leaves to the game that open at the main menu's spot (top right) wider than it: Trust Ascension
-- ran off the screen's right edge (dev 12-17, its title cut at "Trust Ascen..."). Moved left with the game's own
-- move, to sit beside meeb's menus (main_sub_side), while it covers them or runs past the screen's right edge.
-- ut_menu (Unity: Unity Info, Ranking Info, Unity Lists) and merit1 (Merit Points' 2-row list) also open over meeb's
-- Menu at the top right (dev's probe 12-17: merit1 2432,48 to 2544,90). Job Points' lists (merit2ca, levmeri2) open
-- at the left and are left alone.
local EDGE = { ['fe_main '] = true, ['fp_cat  '] = true, ['fp_cat2 '] = true, ['comgenre'] = true, ['sccompar'] = true,
    ['ut_menu '] = true, ['merit1  '] = true,
    -- page 2's lists, all at the main menu's spot (dev's probes 12-17 on 1477): Missions, View House, Macros, Config,
    -- Communication, Bazaar. Rows not drawn meeb yet (the client's layout gives row counts, not labels).
    ['missionm'] = true, ['mogcont '] = true, ['mcrmenu '] = true, ['configwi'] = true, ['commenu '] = true, ['bazaar  '] = true,
    ['cmbhwin '] = true,   -- Synthesis > History's Options box (XIUI+ id; dev 12-17: over meeb's Menu)
    -- Macros > Edit Macro's book list (dev's probe 12-17 on 1495: mcrselec 2432,48 to 2544,378, 20 rows, right over
    -- meeb's Menu) and the next list after a book (mcrselop, 5 rows in the client's layout). Left to the game: the book
    -- names are the player's own.
    ['mcrselec'] = true, ['mcrselop'] = true,
    -- Macros > Edit Equip.Set's set list (dev's probe 12-18: mcres20 2432,48 to 2544,378, 23 rows, over meeb's Menu);
    -- left to the game (the set names are the player's own)
    ['mcres20 '] = true,
    -- Items' sort Options box (Auto, Manual, Recycle Bin; dev 12-17 shot: over meeb's Menu). Both ids have those 3
    -- rows in the client's layout (itmsortw Item Sorting, itmsort2 Item Sorting Options); which one shows isn't probed.
    ['itmsortw'] = true, ['itmsort2'] = true,
    -- Communication's own lists (dev's probes 12-17 22:21, both over meeb's Menu): Friend List's list (flistmai, 2432,48
    -- to 2544,106: To List, Messages, Online Stat.) and Emote List's sort box (abisortw, 2432,48 to 2544,90). The emote
    -- list itself (emote) opens at the left and is left alone.
    ['flistmai'] = true, ['abisortw'] = true,
    -- Items > an item's own list (Enter on a row; dev's probe 12-17 22:44: iuse 2432,48 to 2544,90, right
    -- over meeb's Menu). Drawn meeb (SOLO above); placed here only if its row count ever reads otherwise.
    ['iuse    '] = true,
    ['sortyn  '] = true,
    -- Region Info > Campaign's Controlled Areas box and Colonization's ranking box (dev's probes 12-17 22:59: campresu
    -- 2432,48 to 2544,136, colorank 2432,48 to 2544,168, both over meeb's Menu)
    ['campresu'] = true, ['colorank'] = true };   -- its Drop's yes / no (dev's probe 12-17 22:44: 2432,124 to 2544,166)
local edge_out, edge_set = {}, {};   -- edge_set[win]: the x we moved it to
-- Points boxes the game opens at the bottom right, over meeb's party list, moved under their list's box while both are
-- open: Unity's (ut_point under ut_menu; dev's probes 12-17 22:40: 2432,888 to 2544,928), Campaign's Allied Notes
-- (allied under campresu) and Colonization's points (colopoin under colorank) (probes 12-17 22:59, both 2432,888).
-- Besieged's Imperial Standing ('imperial', same spot) waits for its top box's id. Frames in the game's units.
M.menus_left = menus_left;
local FOLLOW = { { 'ut_point', 'ut_menu ' }, { 'allied  ', 'campresu' }, { 'colopoin', 'colorank' } };
local follow_set = {};   -- follow_set[win]: 'x,y' we moved it to
local function follow_boxes(rw, dx)
    for _, pr in ipairs(FOLLOW) do
        local okm, mw = pcall(U.game_window_addr, pr[2]);
        local okp, pw = pcall(U.game_window_addr, pr[1]);
        -- (not when its list is meeb's, off screen: pagewin.lua places the box)
        if (okm and okp and mw ~= nil and pw ~= nil and not solo_open[pr[2]]) then
            local ok1, a1, ml, _, _, mb = pcall(U.game_window_frame, mw);
            local ok2, a2, pl, pt = pcall(U.game_window_frame, pw);
            if (ok1 and a1 and ok2 and a2 and ml ~= nil and pl ~= nil) then
                local tl, tt = ml, mb + math.max(1, math.floor(theme.px(6) * rw / dx));
                local okq, x, y = pcall(U.game_window_pos, pw);
                if ((pl ~= tl or pt ~= tt) and okq and x ~= nil) then
                    local nx, ny = x + (tl - pl), y + (tt - pt);
                    local k = nx .. ',' .. ny;
                    if (follow_set[pw] ~= k) then   -- once per placement (a frame that doesn't follow the move)
                        pcall(U.game_window_move, pw, nx, ny);
                        follow_set[pw] = k;
                    end
                end
            end
        end
    end
end
keep_on_screen = function ()
    local ok, n = pcall(U.game_windows, EDGE, edge_out, false, true);
    if (not ok or (n or 0) == 0) then return; end
    local okr, rw = pcall(U.game_ref);
    if (not okr or rw == nil or rw <= 0) then return; end
    local dx = imgui.GetIO().DisplaySize.x;
    if (dx == nil or dx <= 0) then return; end
    for k = 0, n - 1 do
        local okw, win = pcall(U.game_window_addr, edge_out[k * 5 + 1]);
        local okf, ok2, l, t, r = false, false;
        local eid = edge_out[k * 5 + 1];
        if (solo_open[eid] or (SUBS[eid] and cfg.main_nest == true)) then okw = false; end   -- meeb draws it: stays off screen
        if (okw and win ~= nil) then okf, ok2, l, t, r = pcall(U.game_window_frame, win); end
        -- in display pixels: over meeb's menus (dev 12-17: 0.99.9.1457 left Trust Ascension on top of meeb's Menu,
        -- only its title past the edge) or past the screen's right edge
        local ml, mr = menus_left(), main_rect[1] + main_rect[3];
        if ((main_rect.sub_w or 0) > 0 and main_rect.sub_x ~= nil and main_rect.sub_x > main_rect[1]) then
            mr = main_rect.sub_x + main_rect.sub_w;
        end
        local over = okf and ok2 and r > l and main_rect[3] > 0 and (l * dx / rw) < mr and (r * dx / rw) > ml;
        if (okf and ok2 and r > l and (r > rw or over)) then
            local gap = theme.px(6);
            local ww = (r - l) * dx / rw;   -- its width on screen
            -- its title tab (modules/tradewin.lua) when wider (dev 12-17 shot: "Trust Ascension" over meeb's Status)
            local tw = package.loaded['modules/tradewin'];
            if (tw ~= nil and type(tw.tab_width) == 'function') then
                local okt, tab_w = pcall(tw.tab_width, eid);
                if (okt and tab_w ~= nil and tab_w > ww) then ww = tab_w; end
            end
            -- beside meeb's menus, on the side set for nested lists (main_sub_side), else the side with room
            local lx = ml - gap - ww;
            if ((cfg.main_sub_side == 'right' and mr + gap + ww <= dx) or lx < 0) then lx = mr + gap; end
            local tl = math.floor(lx * rw / dx);   -- the target left, in the game's units
            if (tl < 0) then tl = 0; end
            if (tl + (r - l) > rw) then tl = rw - (r - l); end
            local okp, x, y = pcall(U.game_window_pos, win);
            -- once per placement: a frame that doesn't follow the move must not walk it further left each frame
            if (okp and x ~= nil and edge_set[win] ~= x) then
                local nx = x + (tl - l);
                pcall(U.game_window_move, win, nx, y);
                edge_set[win] = nx;
            end
        end
    end
    follow_boxes(rw, dx);
end

function M.render()
    if (cfg == nil) then return; end
    if (cfg.main_replace ~= true) then
        if (was_open) then M.restore(); end
        -- meeb Commands handed Magic / Abilities to the game's menu: its list of kinds still drawn meeb
        local cm = package.loaded['modules/cmdmenu'];
        local okh, handed = false, false;
        if (cm ~= nil and type(cm.handed) == 'function') then okh, handed = pcall(cm.handed); end
        if (okh and handed) then solo_render(true); else solo_restore(); end
        return;
    end
    solo_render();
    moogle_help();
    local ok, n = pcall(U.game_windows, WANT, out, false, true);   -- true: still open while we hide it
    if (not ok or n == 0) then
        if (sub_moved ~= nil) then   -- closed with the menu: nothing to write back to
            for win, m in pairs(moved_w) do if (m.id == sub_moved) then moved_w[win] = nil; end end
            sub_moved = nil;
        end
        if (was_open) then M.restore(); end
        return;
    end
    was_open = true;
    local oks, ns = pcall(U.game_windows, SUBW, sout, false, true);
    local sid = (oks and ns > 0) and sout[1] or nil;
    if (sid ~= nil and SUBS[sid] and SUBS[sid].test) then   -- test-only list: the game's own unless /mui main nest
        if (cfg.main_nest == true) then pcall(U.game_windows_vis, { [sid] = true }, 0); else sid = nil; end
    end
    if (trace) then
        local okw, win = pcall(U.game_window_addr, sid or out[1]);
        if (okw and win ~= nil) then
            local r16, r8 = ashita.memory.read_uint16, ashita.memory.read_uint8;
            local t = {};
            for o = 0x44, 0x5E, 2 do t[#t + 1] = ('%X=%d'):fmt(o, r16(win + o)); end
            local okf, f = pcall(U.focus_id);
            local okr, row = pcall(U.game_window_row, sid or out[1]);
            local okl, pg, top, cnt = pcall(U.game_window_list, sid or out[1]);
            -- the row by the buttons' places (game_window_vrow) and which button the cursor is on: settles the drift
            local tid = sid or out[1];
            local nr = (SUBS[tid] and #SUBS[tid][2]) or (PAGES[tid] and #PAGES[tid]) or 0;
            local okv, vr, vm = pcall(U.game_window_vrow, tid, nr);
            local lr = lit_row(tid, nr);
            local line = ('%s %s | vis %d %d | status %d | focus %s | row %s | list %s %s %s | lit %s | vrow %s%s'):fmt(tid,
                table.concat(t, ' '), r8(win + 0x69), r8(win + 0x6A), ashita.memory.read_uint32(win + 0x10),
                okf and f or '?', okr and tostring(row) or '?', okl and tostring(pg) or '?', tostring(top), tostring(cnt), tostring(lr),
                okv and tostring(vr) or '?', (okv and vm == nil) and ' (buttons not ' .. nr .. ' in a column)' or '');
            if (line ~= last) then last = line; print('meeb main: ' .. line); end
        end
    end
    pcall(U.game_windows_vis, ALL, 0);
    pcall(U.game_windows_cursor, ALL, 0);
    pcall(U.help_bar, 'main', true);   -- the top help bar too, as meeb Commands
    if (move_on()) then
        M.move_one(out[1], out[2], out[3]);
        if (sid ~= nil) then M.move_one(sid, sout[2], sout[3]); end
    else
        -- the open list (Status, ...): the game draws it even hidden (dev 12-15/16: under Trust Ascension, and its
        -- buttons beside meeb's), so it goes off screen as /mui main move does. A list that closed: its window is
        -- gone, so it is only forgotten (nothing written back).
        if (sub_moved ~= nil and sub_moved ~= sid) then
            for win, m in pairs(moved_w) do if (m.id == sub_moved) then moved_w[win] = nil; end end
            sub_moved = nil;
        end
        if (sid ~= nil) then M.move_one(sid, sout[2], sout[3]); sub_moved = sid; end
    end
    draw();
    if (sid ~= nil) then draw_sub(sid); end
    keep_on_screen();
end

-- /meebui main move: one open game window (id, its left / top as a share of the screen) off screen to the right.
function M.move_one(id, fx, fy)
    do
        local okr, rw = pcall(U.game_ref);
        local okw, win = pcall(U.game_window_addr, id);
        if (okr and rw ~= nil and okw and win ~= nil) then
            local m = moved_w[win];
            if (m == nil) then
                local okf, ok2, l, t, r, b = pcall(U.game_window_frame, win);
                if (okf and ok2 and r > l) then
                    -- first the game's own move (XIUI+'s way, its position +0x52); the frame write if that isn't found
                    local okp, x, y = pcall(U.game_window_pos, win);
                    local okm, did = false, false;
                    if (okp and x ~= nil) then okm, did = pcall(U.game_window_move, win, x + rw, y); end
                    if (okm and did) then
                        moved_w[win] = { l, t, r, b, fx, fy, x = x, y = y, ax = x + rw, id = id };
                    else
                        moved_w[win] = { l, t, r, b, fx, fy, id = id };
                        pcall(U.game_window_frame, win, l + rw, t, r + rw, b);
                    end
                end
            elseif (m.x ~= nil) then
                -- the game put it back (as XIUI+ watches for): keep its new place as the one to restore, move again
                local okp, x, y = pcall(U.game_window_pos, win);
                if (okp and x ~= nil and x ~= m.ax) then
                    m.x, m.y, m.ax = x, y, x + rw;
                    pcall(U.game_window_move, win, x + rw, y);
                end
            end
        end
    end
end

-- For other meeb windows (modules/checkwin.lua): where a moved window was (fx, fy, shares of the screen), and give one back.
function M.moved_at(id)
    for _, m in pairs(moved_w) do if (m.id == id) then return m[5], m[6]; end end
    return nil;
end
function M.unmove_id(id)
    for win, m in pairs(moved_w) do
        if (m.id == id) then
            -- only to a window that is still open (as unmove: a closed one's memory may be gone; it is forgotten)
            local okw, live = pcall(U.game_window_addr, id);
            if (not okw or live ~= win) then
            elseif (m.x ~= nil) then pcall(U.game_window_move, win, m.x, m.y);
            else pcall(U.game_window_frame, win, m[1], m[2], m[3], m[4]); end
            moved_w[win] = nil;
        end
    end
end

-- Unload, switched off or the menu closed: give the game its window back.
-- only to a window that is still open (a closed one's memory may be gone: it is just forgotten)
local function unmove()
    for win, m in pairs(moved_w) do
        local okw, live = pcall(U.game_window_addr, m.id);
        if (not okw or live ~= win) then
        elseif (m.x ~= nil) then pcall(U.game_window_move, win, m.x, m.y);
        else pcall(U.game_window_frame, win, m[1], m[2], m[3], m[4]); end
    end
    moved_w = {};
end

function M.restore()
    unmove();
    sub_moved = nil;
    solo_restore();
    if (was_open) then pcall(U.game_windows_vis, ALL, 1); pcall(U.game_windows_cursor, ALL, 1); was_open = false; end
    pcall(U.help_bar, 'main', false);
end

function M.set_cfg(t) cfg = t; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'trace') then
        trace, last = not trace, nil;
        return 'meeb main menu trace ' .. (trace and 'on: a chat line each time the game\'s main menu changes.' or 'off.');
    end
    if (arg == 'buttons') then   -- every button of the open main menu and its list: number, place, size, status
        local any = false;
        for _, id in ipairs({ out[1], sout[1] }) do
            local bt = {};
            local okb, n, cx, cy, cur = pcall(U.game_window_buttons, id, bt);
            if (id ~= nil and okb and n ~= nil) then
                any = true;
                print(('meeb main: %s %d buttons, cursor %s at %s,%s'):fmt(id, n, tostring(cur), tostring(cx), tostring(cy)));
                for i, b in ipairs(bt) do
                    print(('  %d: no %d at %d,%d size %dx%d status %d'):fmt(i, b[1], b[2], b[3], b[4], b[5], b[6]));
                end
            end
        end
        return any and 'meeb main: buttons listed above (in the order the game keeps them).'
            or 'meeb main: open the game\'s main menu (and a list like Status) first.';
    end
    if (arg == 'nest') then   -- test: nested lists meeb draws only when asked (Edit Comment's categories)
        cfg.main_nest = (cfg.main_nest ~= true);
        pcall(settings.save, 'bar');
        return 'meeb main menu: test nested lists (Map, Search > Edit Comment) ' .. (cfg.main_nest and 'on.' or 'off: the game\'s own show.');
    end
    if (arg == 'move') then
        cfg.main_move = not move_on();
        if (not move_on()) then unmove(); end
        pcall(settings.save, 'bar');
        return 'meeb main menu: the game\'s menu ' .. (move_on() and 'goes off screen while meeb\'s shows.' or 'stays where it is (off screen is off).');
    end
    if (arg == 'reset') then
        cfg.main_x, cfg.main_y, cfg.solo_pos = nil, nil, nil;
        pcall(snap.detach, 'main');
        pcall(settings.save, 'bar');
        return 'meeb main menu: back beside the game\'s main menu (and the moogle\'s menus back where the game has them).';
    end
    cfg.main_replace = (cfg.main_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb main menu ' .. (cfg.main_replace and 'on: it takes the place of the game\'s main menu.' or 'off.');
end

return M;
