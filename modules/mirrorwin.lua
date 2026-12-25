--[[
* MeebUI: meeb lists for Linkshell, Level Sync, Missions, Quests and plain menus (Mog House, Auction categories, Help,
* Friends, a title NPC's Titles, Search's filters) (alpha, off by default, /meebui lists; /meebui lists off|on <group>).
*
* While one of these game windows is open, its buttons are read from the window's own draw list (as
* U.game_window_buttons: CTkMenuCtrlData +0x14, button +0x2A x, +0x2C y, +0x3A number) together with each button's
* text, and drawn as a meeb list where the game had it. The game keeps the keys and the pad; a click on a row moves the
* game's cursor there, a click on the lit row picks it as Enter would (U.game_pick). Nothing is sent by MeebUI itself.
*
* A button's text: genoxd/ffxi_hide_ui (0BSD) engine/hideui.cpp read_elements, a list item's text pointer at +0x40,
* else +0x44. Rows whose text doesn't read are left out; when no row reads, the game's window stays as it is. Not yet
* checked in game: `/meebui lists dump` writes every open game window's buttons and texts to listrows.txt, so a wrong
* read shows there.
--]]

require('common');
local imgui    = require('imgui');
local bit      = require('bit');
local settings = require('settings');
local theme    = require('modules/theme');
local ML       = require('modules/menulook');
local U        = require('modules/ui');
local snap     = require('modules/snap');

local M = {};

-- ids and titles (XIUI+ names, docs/native-window-ids.md)
local TITLE = {
    ['link1   '] = 'Linkshell', ['link2   '] = 'Linkshell Members', ['link3   '] = 'Linkshell Member',
    ['link4   '] = 'Linkshell', ['link5   '] = 'Linkshell', ['link7   '] = 'Linkshell Administration',
    ['link8   '] = 'Linkshell Invitations', ['link9   '] = 'Linkshell Member', ['link10  '] = 'Linkshell',
    ['link12  '] = 'Linkshell Members', ['link13  '] = 'Linkshell',
    ['levelsyn'] = 'Level Sync',
    ['missionm'] = 'Missions', ['miss00  '] = 'Missions',
    ['quest00 '] = 'Quests', ['quest01 '] = 'Quests', ['quset   '] = 'Quests',
    -- plain menus (12-17 later): no prices, counts or entry boxes in them
    ['bankmenu'] = 'Storage', ['roomlist'] = 'Rooms',
    ['mogdoor '] = 'Mog House Exit',
    -- a Moogle's Change Jobs (main / support pick and the job list) and Delivery Box's first menu (12-22, XIUI+ ids
    -- jobchang / jobcsel / post1, not probed: rows with no text leave the game's window as it is)
    ['jobchang'] = 'Change Jobs', ['jobcsel '] = 'Jobs', ['post1   '] = 'Delivery Box',
    ['auc1    '] = 'Auction House', ['auc2    '] = 'Auction', ['aucweapo'] = 'Weapons', ['aucarmor'] = 'Armor',
    ['aucammo '] = 'Ammunition', ['aucmagic'] = 'Magic', ['aucmater'] = 'Materials', ['aucfood '] = 'Food',
    ['aucmeals'] = 'Meals', ['aucitem '] = 'Items', ['wepsort '] = 'Weapons', ['armsort '] = 'Armor',
    ['guide00 '] = 'Tutorial', ['faqmain '] = 'Help', ['friend  '] = 'Friend List',
    ['titlehan'] = 'Titles',   -- a title NPC's list of titles
    -- Search's filter lists (menus thread's split, 12-17): picks only, the search itself is the game's
    ['acoption'] = 'Search', ['scsibori'] = 'Search Filters', ['searchjo'] = 'Jobs', ['searchra'] = 'Races',
    ['searchna'] = 'Nations',
    -- Search Results (dev's probe 12-19: 'scresult' 16,48 to 382,296, 15 rows a page of 36). A row's text read as the
    -- other lists' (job / name columns not checked in game: /mui lists dump shows what reads)
    ['scresult'] = 'Search Results',
    -- Search > Area's region list (dev's probe 12-17: 16,690 to 382,778, 5 rows a page of 52; its rows carry no text,
    -- so the names come from M.area_rows)
    ['arealist'] = 'Search Area',
    -- Synthesis > History's recipe list (XIUI+ id, not probed) and Communication > Emote List (dev's probe 12-17)
    ['cmbhlst '] = 'Synthesis History', ['emote   '] = 'Emotes',
};
-- groups each can be turned off on its own (/meebui lists off <group>), in case one reads wrong
local GROUP = {};
for id in pairs(TITLE) do
    local g = id:match('^link') and 'linkshell' or (id == 'levelsyn') and 'levelsync' or id:match('^miss') and 'missions'
        or (id:match('^quest') or id == 'quset   ') and 'quests' or id:match('^auc') and 'auction'
        or (id == 'wepsort ' or id == 'armsort ') and 'auction' or (id == 'guide00 ' or id == 'faqmain ') and 'help'
        or (id == 'friend  ' or id == 'blkmain ') and 'friends' or (id == 'titlehan') and 'titles'
        or (id == 'acoption' or id == 'arealist' or id:match('^sc') or id:match('^search')) and 'search'
        or (id == 'cmbhlst ') and 'synthesis' or (id == 'emote   ') and 'emotes' or 'moghouse';
    GROUP[id] = g;
end
local GROUPS = { linkshell = true, levelsync = true, missions = true, quests = true, moghouse = true, auction = true,
    help = true, friends = true, titles = true, search = true, synthesis = true, emotes = true,
    trade = true, guild = true, gardening = true, furniture = true, monstrosity = true };   -- (these: boxwin.lua)
local ORDER = {};
for id in pairs(TITLE) do ORDER[#ORDER + 1] = id; end
table.sort(ORDER);

local rd32, rd16, rd8 = ashita.memory.read_uint32, ashita.memory.read_int16, ashita.memory.read_uint8;
local cfg = nil;
local hidden = {};       -- id -> true while its game window is hidden by us
local out = {};
local moved = {};
local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);

local function ptr_ok(p) return p ~= nil and p >= 0x10000 and p < 0xFFFF0000; end

-- A game text at p (char*): printable ASCII kept, auto-translate (0xFD .. 0xFD) and colour codes dropped,
-- a two-byte character as '?'. At most 96 bytes.
local function text_at(p)
    if (not ptr_ok(p)) then return nil; end
    local t, i = {}, 0;
    while (i < 96) do
        local c = rd8(p + i);
        if (c == nil or c == 0) then break; end
        if (c == 0xFD) then   -- auto-translate: 0xFD, 4 bytes, 0xFD
            i = i + 6;
        elseif (c == 0x1E or c == 0x1F or c == 0x7F) then   -- colour codes: the code and its byte
            i = i + 2;
        elseif (c >= 0x20 and c < 0x7F) then
            t[#t + 1] = string.char(c);
            i = i + 1;
        elseif (c >= 0x81) then
            t[#t + 1] = '?';
            i = i + 2;
        else
            i = i + 1;
        end
    end
    local s = table.concat(t):gsub('^%s+', ''):gsub('%s+$', '');
    return s;
end

-- The buttons of an open game window with their texts: rows = { {no, x, y, w, h, text}, ... } sorted top to bottom,
-- then left to right; only buttons with text. Returns rows, cursor (+0x4C), win; nil when the window isn't open.
-- Picture-label menus: the labels by row (top to bottom), used only when the help lines match these exactly (a
-- menu that shows other rows stays the game's). link13: an unequipped pearl's menu (dev's shot 12-18: Set as No.1, Set as
-- No.2, Drop; dump: the two Set rows share one help line, Drop's is "Dispose of this linkshell.").
local PIC = {
    -- link4: an equipped pearl's menu (dev's shot + dump 12-18: Link List, Unequip).
    ['link4   '] = { help = { 'Display members currently linked to this group.',
        'Activate link and participate in linkshell chat.' }, labels = { 'Link List', 'Unequip' } },
    -- link9: a member's menu from the member list (dev's dump 12-19: two picture buttons, Tell and Kick by their help)
    ['link9   '] = { help = { 'Send a chat message directly to this member.', 'Remove this member from linkshell group.' },
        labels = { 'Tell', 'Kick' } },
    ['link13  '] = { help = { 'Activate Linkshell item and participate in its chat channel.',
        'Activate Linkshell item and participate in its chat channel.', 'Dispose of this linkshell.' },
        labels = { 'Set as No.1', 'Set as No.2', 'Drop' } },
};
local BUF = {};
local function read(id)
    local win = U.game_window_addr(id);
    if (win == nil) then return nil; end
    local rows, node, seen, pics, blanks = {}, rd32(win + 0x14), 0, {}, {};
    while (ptr_ok(node) and seen < 128) do
        seen = seen + 1;
        local ob = rd32(node + 0x10);
        if (rd8(node + 0x14) == 0 and ptr_ok(ob) and rd16(ob) == 1) then
            local s = text_at(rd32(ob + 0x40));
            if (s == nil or s == '') then s = text_at(rd32(ob + 0x44)); end
            -- A standard 88-wide menu button whose label is a picture (Linkshell's Link List / Unequip, dump 12-18):
            -- +0x40 is then its help line and +0x44 is empty, so the row would read as the help. Left out, so these
            -- menus stay the game's own.
            local l44 = text_at(rd32(ob + 0x44));
            -- (with a label at +0x44, as the main menu's buttons, that label is the row)
            if (rd16(ob + 0x2E) == 88) then
                if (l44 == nil or l44 == '') then
                    pics[#pics + 1] = { rd16(ob + 0x3A), rd16(ob + 0x2A), rd16(ob + 0x2C), rd16(ob + 0x2E), rd16(ob + 0x30), s };
                end
                s = (l44 ~= nil and l44 ~= '') and l44 or nil;
            end
            if (s ~= nil and s ~= '') then
                rows[#rows + 1] = { rd16(ob + 0x3A), rd16(ob + 0x2A), rd16(ob + 0x2C), rd16(ob + 0x2E), rd16(ob + 0x30), s };
            elseif (rd16(ob + 0x2E) ~= 88) then
                blanks[#blanks + 1] = { rd16(ob + 0x3A), rd16(ob + 0x2A), rd16(ob + 0x2C), rd16(ob + 0x2E), rd16(ob + 0x30), nil, blank = true };
            end
        end
        local nxt = rd32(node);
        if (nxt == node) then break; end
        node = nxt;
    end
    if (#rows == 0 and id == 'link12  ') then M.ls_rows(win, blanks, rows); end
    if (#rows == 0 and id == 'arealist') then M.area_rows(win, blanks, rows); end
    local p = PIC[id];
    if (#rows == 0 and p ~= nil and #pics == #p.help) then
        table.sort(pics, function (a, b) return a[3] < b[3]; end);
        local ok = true;
        for i, r in ipairs(pics) do if (r[6] ~= p.help[i]) then ok = false; break; end end
        if (ok) then
            for i, r in ipairs(pics) do r[6] = p.labels[i]; rows[#rows + 1] = r; end
        end
    end
    table.sort(rows, function (a, b) if (a[3] ~= b[3]) then return a[3] < b[3]; end return a[2] < b[2]; end);
    return rows, rd16(win + 0x4C), win;
end

-- Kept as hidden while the window is closed: if the client reuses the window and its vis byte, the next open still
-- gets it back (the menus thread's f8e757d pattern).
local function give_back(id)
    local okw, w = false, nil;
    if (hidden[id]) then okw, w = pcall(U.game_window_addr, id); end
    if (hidden[id] and okw and w ~= nil) then
        pcall(U.game_windows_vis, { [id] = true }, 1);
        pcall(U.game_windows_cursor, { [id] = true }, 1);
        hidden[id] = nil;
    end
end

-- A small accent arrow at the right end of a row: more rows above (up) or below the game's page.
local TV1, TV2, TV3 = { 0, 0 }, { 0, 0 }, { 0, 0 };
local function more_mark(x, y, w, up)
    local h = imgui.GetTextLineHeight();
    local r = h * 0.28;
    local cx, cy = x + w - r - theme.px(2), y + h / 2;
    local a = ML.accent();
    if (up) then
        TV1[1], TV1[2], TV2[1], TV2[2], TV3[1], TV3[2] = cx, cy - r * 0.6, cx + r, cy + r * 0.5, cx - r, cy + r * 0.5;
    else
        TV1[1], TV1[2], TV2[1], TV2[2], TV3[1], TV3[2] = cx - r, cy - r * 0.5, cx + r, cy - r * 0.5, cx, cy + r * 0.6;
    end
    theme.DL.AddTriangleFilled(imgui.GetWindowDrawList(), TV1, TV2, TV3,
        imgui.GetColorU32({ a[1], a[2], a[3], 0.9 }));
end

-- Quests' Records of Eminence rows go to MeebUI's RoE page (dev 12-17: "RoE thing in meebMenu could just divert to
-- the RoE Addon"). quest00's cursor by row, from dev's probes 12-17: Current 1, Completed 2, RoE Current 3, RoE
-- Objective List 4. Click only: the game's keys still open its own RoE pages, where a row offers the same jump.
-- meebui.lua sets M.on_roe. cfg.lists_roe = false keeps the game's RoE pages.
M.on_roe = nil;
local ROE_ROW = { [3] = true, [4] = true };
local function roe_on() return M.on_roe ~= nil and cfg.lists_roe ~= false; end
local function quest_roe()   -- a quest01 page opened from an RoE row of quest00
    local q = U.game_window_addr('quest00 ');
    return q ~= nil and ROE_ROW[rd16(q + 0x4C)] == true;
end

-- drawn this frame: [id] = { x, y, w, h, at, liy (the lit row's top) }; PARENT: the meeb list a menu opens from
M.drawn = {};
local PARENT = { ['link9   '] = 'link12  ' };
-- more: { up, down } when the game's list scrolls (rows above / below the page shown), else nil
-- The Linkshell header (link6, over the member list: dev's probe 12-19, 16,48 to 382,104, no row texts). Dev 12-22:
-- "meeb ls header": hidden while the member list is meeb, and meeb's list shows the shell's name in its colour and the
-- member count under its title. Which shells are worn: 0x0E0 (XiPackets GP_SERV_GROUP_COMLINK: LinkshellNum 0 / 1,
-- ItemIndex, Category = bag), seen at zone-in and when one is put on or taken off. The name and colour: the shell's
-- item extdata as Windower's libs/extdata.lua decode.Linkshell reads it (colour bytes 7 / 8: r = low 4 bits of 7,
-- g = high 4 of 7, b = low 4 of 8, each x17; status byte 9, 0 unopened; the name 6 bits a letter from byte 10, most
-- significant bit first, 0 = ', 1-26 a-z, 27-52 A-Z). The name shows only when one shell is known worn (the member
-- list doesn't say which shell it is).
local LSW = { [0] = nil, [1] = nil };   -- [n] = { bag, index } of the shell worn in slot n
local LS_MAP = "'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
local function ls_decode(x)
    if (type(x) ~= 'string' or #x < 10) then return nil; end
    if (x:byte(9) == 0) then return nil; end
    local e = #x;
    while (e > 10 and x:byte(e) == 0) do e = e - 1; end
    local bits, nb, acc, out = 0, 0, 0, {};
    for i = 10, e do
        acc = acc * 256 + x:byte(i);
        nb = nb + 8;
        while (nb >= 6) do
            local v = math.floor(acc / 2 ^ (nb - 6)) % 64;
            nb = nb - 6;
            acc = acc % 2 ^ nb;
            if (v > 52) then return (#out > 0) and table.concat(out) or nil; end
            out[#out + 1] = LS_MAP:sub(v + 1, v + 1);
            if (#out >= 20) then break; end
        end
        if (#out >= 20) then break; end
    end
    local nm = table.concat(out):gsub("'+$", '');   -- the padding past the name reads as 0 (')
    if (#nm < 1) then return nil; end
    local c7, c8 = x:byte(7), x:byte(8);
    return nm, { (c7 % 16) * 17 / 255, math.floor(c7 / 16) * 17 / 255, (c8 % 16) * 17 / 255, 1 };
end
M.ls_decode = ls_decode;   -- (meeb Check: the checked player's shell)
local function ls_worn()
    local one = nil;
    for n = 0, 1 do
        local w = LSW[n];
        if (w ~= nil) then
            if (one ~= nil) then return nil; end
            one = w;
        end
    end
    if (one == nil) then return nil; end
    local ok, it = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(one[1], one[2]); end);
    if (not ok or it == nil or (it.Id or 0) == 0) then return nil; end
    return ls_decode(it.Extra);
end
ashita.events.register('packet_in', 'meebui_mirror_lsworn', function (e)
    if (e.id ~= 0x0E0) then return; end
    local d = e.data;
    if (d == nil or #d < 7) then return; end
    local n, idx, bag = d:byte(5), d:byte(6), d:byte(7);
    if (n ~= 0 and n ~= 1) then return; end
    LSW[n] = (idx ~= 0) and { bag, idx } or nil;
end);
local function ls_header(nrows)
    local okc, count = false, nil;
    local okl, page, top, cnt = pcall(U.game_window_list, 'link12  ');
    if (okl and cnt ~= nil and cnt > 0) then count = cnt; end
    local okn, nm, col = pcall(ls_worn);
    if (okn and nm ~= nil) then
        imgui.TextColored(col, nm);
        if (count ~= nil) then imgui.SameLine(); end
    end
    if (count ~= nil) then imgui.TextColored({ 0.75, 0.75, 0.8, 1 }, ('%d member%s'):format(count, count == 1 and '' or 's')); end
end

local function draw(id, rows, cur, rect, focused, more)
    local d = imgui.GetIO().DisplaySize;
    local key = 'lists_' .. id:gsub(' ', '');
    local pos = cfg.lists_pos and cfg.lists_pos[id] or nil;
    local ex, ey = pos and tonumber(pos[1]) or nil, pos and tonumber(pos[2]) or nil;
    if (ex == nil or ey == nil) then
        ex, ey = math.floor(rect[1] * d.x), math.floor(rect[2] * d.y);
        -- dev 12-19: the member menu (link9) opened at the game's spot, top right under meeb Menu. A menu opened
        -- from a meeb list goes beside that list at its lit row; any other one that would land on meeb Menu goes
        -- to its left. (Only with no place saved: a dragged list keeps its place.)
        local now, gap = os.clock(), theme.px(6);
        local pr = M.drawn[PARENT[id] or ''];
        local mine = M.drawn[id];
        local w = mine and mine.w or theme.px(240);
        if (pr ~= nil and now - pr.at < 0.5) then
            ex, ey = math.floor(pr.x + pr.w + gap), math.floor(pr.liy or pr.y);
        else
            local m = snap.rect('main');
            local h = mine and mine.h or theme.px(80);
            if (m ~= nil and m.at ~= nil and now - m.at < 0.5 and ex < m.x + m.w and ex + w > m.x and ey < m.y + m.h
                and ey + h > m.y) then
                ex = math.max(0, math.floor(m.x - w - gap));
            end
        end
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise(key);
    snap.pre(key, true);
    local fp = theme.font_push((tonumber(cfg.lists_fs) or 100) / 100);
    if (imgui.Begin('##meebui_' .. key, P_OPEN, FLAGS)) then
        snap.post(key, snap.all);
        snap.grab(key);
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging(key)) then
            cfg.lists_pos = cfg.lists_pos or {};
            local p = cfg.lists_pos[id];
            if (p == nil or p[1] ~= wx or p[2] ~= wy) then cfg.lists_pos[id] = { wx, wy }; moved[id] = true; end
        elseif (moved[id]) then
            moved[id] = nil;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title(TITLE[id] or id);
        if (id == 'link12  ') then pcall(ls_header, #rows); end
        local w = theme.px(220);
        for i = 1, #rows do
            local tw = imgui.CalcTextSize(rows[i][6]);
            if (type(tw) == 'table') then tw = tw.x or tw[1]; end
            if (tw ~= nil and tw + theme.px(24) > w) then w = tw + theme.px(24); end
        end
        local dr = M.drawn[id] or {};
        M.drawn[id] = dr;
        dr.x, dr.y, dr.w, dr.h, dr.at, dr.liy = wx, wy, ww, wh, os.clock(), nil;
        for i, r in ipairs(rows) do
            local on = focused and (r[1] == cur);
            ML.sel_push();
            ML.lit(on, not focused, w);
            local rx, ry = imgui.GetCursorScreenPos();
            if (r[1] == cur) then dr.liy = ry; end
            local hit = ML.selectable(r[6] .. '##' .. key .. '_' .. i, on, 0, { w, 0 });
            -- the row under the mouse lights the game's cursor too (dev 12-22: easy for players who don't read)
            if (ML.hover_new(key, i) and focused and not on and not snap.all) then pcall(U.game_pick, id, r[1], true, 'move'); end
            ML.sel_pop();
            if (more ~= nil and ((i == 1 and more[1]) or (i == #rows and more[2]))) then
                more_mark(rx, ry, w, i == 1 and more[1]);
            end
            if (hit and focused and not snap.all) then
                if (id == 'quest00 ' and ROE_ROW[r[1]] and roe_on()) then
                    pcall(M.on_roe);
                else
                    pcall(U.game_pick, id, r[1], true);   -- one click picks (dev 12-22; NPC choices keep two)
                end
            end
        end
        ML.back(id);   -- right click: back, as Escape
        -- the small x at the top right, as meeb Status and Bags: back, as Escape (only while the list has the keys)
        if (focused and ML.close('##' .. key .. '_x') and not snap.all and U.game_key ~= nil) then pcall(U.game_key, id, 6); end
        -- the mouse wheel pages the game's list (Left / Right, as its own keys), once U.game_key is in ui.lua
        if (more ~= nil and focused and not snap.all and U.game_key ~= nil and imgui.IsWindowHovered()) then
            local wheel = imgui.GetIO().MouseWheel or 0;
            local now = os.clock();
            if (wheel ~= 0 and now - (M.wheel_at or 0) > 0.12 and ((wheel > 0 and more[1]) or (wheel < 0 and more[2]))) then
                M.wheel_at = now;
                pcall(U.game_key, id, (wheel > 0) and 4 or 3);
            end
        end
        if (id == 'quest01 ' and roe_on() and quest_roe()) then
            ML.sel_push();
            if (ML.selectable('Open MeebUI RoE##' .. key .. '_roe', false, 0, { w, 0 }) and not snap.all) then
                pcall(M.on_roe);
            end
            ML.sel_pop();
        end
    end
    imgui.End();
    theme.font_pop(fp);
end

local LS_HEAD = { ['link6   '] = true };
local ls_head_hidden = false;
local function ls_head_back()
    if (ls_head_hidden) then ls_head_hidden = false; pcall(U.game_windows_vis, LS_HEAD, 1); end
end

function M.render()
    if (cfg == nil) then return; end
    if (cfg.lists_replace ~= true) then
        for id in pairs(hidden) do give_back(id); end
        ls_head_back();
        return;
    end
    local head_was = ls_head_hidden;
    ls_head_hidden = false;
    local okf, focus = pcall(U.focus_id);
    local off = type(cfg.lists_off) == 'table' and cfg.lists_off or {};
    for _, id in ipairs(ORDER) do
        local want = { [id] = true };
        if (off[GROUP[id]]) then give_back(id); goto continue; end
        local ok, n = pcall(U.game_windows, want, out, false, true);   -- true: still open while hidden
        local okr, rows, cur = false, nil, nil;
        if (ok and n > 0) then okr, rows, cur = pcall(read, id); end
        if (okr and rows ~= nil and #rows > 0) then
            pcall(U.game_windows_vis, want, 0);
            pcall(U.game_windows_cursor, want, 0);
            hidden[id] = true;
            -- a scrolling list (pagemax, first row shown from 0, count): arrows on the first / last row
            local okl, page, top, count = pcall(U.game_window_list, id);
            local more = nil;
            if (okl and page ~= nil and count > page) then more = { top > 0, top + page < count }; end
            draw(id, rows, cur, { out[2], out[3] }, okf and focus == id, more);
            if (id == 'link12  ') then ls_head_hidden = true; pcall(U.game_windows_vis, LS_HEAD, 0); end
        else
            give_back(id);
        end
        ::continue::
    end
    -- the header back once the member list isn't meeb (closed, unreadable or its group off)
    if (head_was and not ls_head_hidden) then pcall(U.game_windows_vis, LS_HEAD, 1); end
end

function M.restore() for id in pairs(hidden) do give_back(id); end ls_head_back(); end

function M.set_cfg(t) cfg = t; end

-- Where a list's row texts live when its buttons carry none (link12 / scresult, dump 12-19: +40 / +44 empty, the rows
-- drawn as columns): printable runs of 4+ characters inside the window's class instance (win +0x0C) and the window
-- itself, and inside the blocks their pointer fields point at, one level down. Written under the window in the dump.
local ffi = require('ffi');
pcall(ffi.cdef, [[
typedef struct { uint32_t BaseAddress, AllocationBase, AllocationProtect, RegionSize, State, Protect, Type; } MEEB_MBI;
size_t __stdcall VirtualQuery(uint32_t lpAddress, MEEB_MBI* lpBuffer, size_t dwLength);
]]);
local mbi = nil;
-- p .. p + len committed and readable (a stray number that looks like a pointer would crash the read)
local function can_read(p, len)
    if (not ptr_ok(p)) then return false; end
    local ok, r = pcall(function ()
        mbi = mbi or ffi.new('MEEB_MBI');
        if (ffi.C.VirtualQuery(p, mbi, ffi.sizeof('MEEB_MBI')) == 0) then return false; end
        local pr = mbi.Protect;
        if (mbi.State ~= 0x1000 or pr == 0x01 or bit.band(pr, 0x100) ~= 0) then return false; end
        return p + len <= mbi.BaseAddress + mbi.RegionSize;
    end);
    return ok and r == true;
end
-- Linkshell member list (link12): its row buttons carry no text (dumps 12-19). Dev's /meebui lists find 12-19: the
-- members are records 0x4C apart, the first at (class instance +0x38) +0x2C, each with its name (16 bytes) at +4; the
-- next record's name followed Shaymin's 0x4C on. Row i of the window is record top + i (U.game_window_list). Any name
-- that doesn't read as a name leaves the list the game's own.
M.LS = { step = 0x4C, name = 4 };
function M.ls_rows(win, btns, rows)
    local cls = rd32(win + 0x0C);
    local b = ptr_ok(cls) and rd32(cls + 0x38) or 0;
    local first = ptr_ok(b) and rd32(b + 0x2C) or 0;
    if (not ptr_ok(first)) then return; end
    local okl, page, top, count = pcall(U.game_window_list, 'link12  ');
    if (not okl or page == nil or top == nil or count == nil or count < 1 or count > 128 or top < 0 or top >= count) then return; end
    local bl = {};
    for _, r in ipairs(btns) do if (r.blank) then bl[#bl + 1] = r; end end
    table.sort(bl, function (a, c) return a[3] < c[3]; end);
    local out = {};
    for i, r in ipairs(bl) do
        local k = top + i - 1;
        if (k >= count) then break; end
        local np = first + k * M.LS.step + M.LS.name;
        if (not can_read(np, 16)) then return; end
        local okn, nm = pcall(ffi.string, ffi.cast('const char*', np));
        if (not okn or nm == nil or #nm < 3 or #nm > 15 or not nm:match('^%a+$')) then return; end
        out[#out + 1] = { r[1], r[2], r[3], r[4], r[5], nm };
    end
    for _, r in ipairs(out) do rows[#rows + 1] = r; end
end

-- Search > Area (arealist): its rows carry no text either. Dev's /meebui lists find jeuno 12-19: (class instance +0x38)
-- is an array of 0x54-byte entries, each with a pointer at +0x28 to its name; entry 6 pointed at "Jeuno" and entries
-- 3, 4, 5 at the three names just before it, packed one after another as the game's region order has them (San d'Oria,
-- Bastok, Windurst). Row i of the window is entry top + i, as with the LS members (not checked in game). Any entry
-- whose name doesn't read leaves the list the game's own.
M.AREA = { step = 0x54, name = 0x28 };
function M.area_rows(win, btns, rows)
    local cls = rd32(win + 0x0C);
    local b = ptr_ok(cls) and rd32(cls + 0x38) or 0;
    if (not ptr_ok(b)) then return; end
    local okl, page, top, count = pcall(U.game_window_list, 'arealist');
    if (not okl or page == nil or top == nil or count == nil or count < 1 or count > 128 or top < 0 or top >= count) then return; end
    local bl = {};
    for _, r in ipairs(btns) do if (r.blank) then bl[#bl + 1] = r; end end
    table.sort(bl, function (a, c) return a[3] < c[3]; end);
    local out = {};
    for i, r in ipairs(bl) do
        local k = top + i - 1;
        if (k >= count) then break; end
        local e = b + k * M.AREA.step;
        if (not can_read(e, M.AREA.step)) then return; end
        local np = rd32(e + M.AREA.name);
        if (not can_read(np, 32)) then return; end
        local okn, nm = pcall(ffi.string, ffi.cast('const char*', np));
        if (not okn or nm == nil or #nm < 2 or #nm > 31 or not nm:match('^[%w][%w%s%p]*$')) then return; end
        out[#out + 1] = { r[1], r[2], r[3], r[4], r[5], nm };
    end
    for _, r in ipairs(out) do rows[#rows + 1] = r; end
end

local function runs(p, len, tag, out, cap)
    if (not can_read(p, len)) then return; end
    local i, start = 0, nil;
    while (i <= len) do
        local c = (i < len) and rd8(p + i) or 0;
        local pr = c ~= nil and c >= 0x20 and c < 0x7F;
        if (pr and start == nil) then start = i;
        elseif (not pr and start ~= nil) then
            if (i - start >= 4 and #out < cap) then
                local t = {};
                for k = start, math.min(i, start + 48) - 1 do t[#t + 1] = string.char(rd8(p + k)); end
                out[#out + 1] = ('    %s+0x%X "%s"'):format(tag, start, table.concat(t));
            end
            start = nil;
        end
        i = i + 1;
    end
end
local function deep(win, out)
    local cap = #out + 300;
    local bases = { { 'win', win, 0x200 } };
    local cls = rd32(win + 0x0C);
    if (ptr_ok(cls)) then bases[#bases + 1] = { 'cls', cls, 0x800 }; end
    for _, b in ipairs(bases) do
        if (not can_read(b[2], b[3])) then goto next; end
        runs(b[2], b[3], b[1], out, cap);
        for o = 0, b[3] - 4, 4 do
            local q = rd32(b[2] + o);
            if (q ~= win and q ~= cls and can_read(q, 0x400)) then
                runs(q, 0x400, ('%s[0x%X]'):format(b[1], o), out, cap);
            end
        end
        ::next::
    end
end

-- Every open game window's buttons, texts and list state to <addon>\listrows.txt.
local function dump()
    local all, lines = {}, {};
    pcall(U.game_window_ids, all);
    local okf, focus = pcall(U.focus_id);
    lines[#lines + 1] = 'focus: ' .. tostring(okf and focus or '?');
    for id in pairs(all) do
        local win = U.game_window_addr(id);
        if (win ~= nil) then
            local okl, page, top, count = pcall(U.game_window_list, id);
            lines[#lines + 1] = ('[%s] win %08X cursor %d shown %d list %s'):format(id, win, rd16(win + 0x4C), rd16(win + 0x58),
                (okl and page ~= nil) and ('page %d top %d count %d'):format(page, top, count) or 'none');
            local node, seen = rd32(win + 0x14), 0;
            while (ptr_ok(node) and seen < 128) do
                seen = seen + 1;
                local ob = rd32(node + 0x10);
                if (rd8(node + 0x14) == 0 and ptr_ok(ob)) then
                    local kind = rd16(ob);
                    if (kind == 1) then
                        local p40, p44, mb = rd32(ob + 0x40), rd32(ob + 0x44), rd32(ob + 0x0C);
                        lines[#lines + 1] = ('  btn %d at %d,%d %dx%d st %08X  +40 %08X "%s"  +44 %08X "%s"  mb %08X'):format(
                            rd16(ob + 0x3A), rd16(ob + 0x2A), rd16(ob + 0x2C), rd16(ob + 0x2E), rd16(ob + 0x30), rd32(ob + 0x10),
                            p40, tostring(text_at(p40)), p44, tostring(text_at(p44)), mb);
                    else
                        lines[#lines + 1] = ('  kind %d'):format(kind);
                    end
                end
                local nxt = rd32(node);
                if (nxt == node) then break; end
                node = nxt;
            end
            -- a list whose rows read no text: where its texts are (see deep)
            local okr, rows = pcall(read, id);
            if (okl and page ~= nil and page > 0 and page < 64 and okr and rows ~= nil and #rows == 0) then
                lines[#lines + 1] = '  texts near it:';
                pcall(deep, win, lines);
            end
        end
    end
    local path = addon.path .. '\\listrows.txt';
    local f = io.open(path, 'w');
    if (f == nil) then return 'meeb lists: could not write ' .. path; end
    f:write(table.concat(lines, '\n'), '\n');
    f:close();
    return 'meeb lists: open windows written to ' .. path;
end

-- /meebui lists find <text> (test, dev 12-19: link12's rows carry no text and deep() found no names one level down):
-- follows pointers out from each open list window that reads no row texts (and its class instance), up to 4 levels,
-- reading 0x400 bytes at each, and writes where <text> shows (case ignored) to listfind.txt, as a chain of offsets.
local function find_text(want)
    want = tostring(want or ''):lower();
    if (#want < 3) then return 'meeb lists find: give 3 or more letters of a name shown in the list'; end
    local all, starts = {}, {};
    pcall(U.game_window_ids, all);
    for id in pairs(all) do
        local win = U.game_window_addr(id);
        local okl, page = pcall(U.game_window_list, id);
        local okr, rows = pcall(read, id);
        if (win ~= nil and okl and page ~= nil and page > 0 and page < 64 and okr and rows ~= nil and #rows == 0) then
            starts[#starts + 1] = { id, win };
        end
    end
    if (#starts == 0) then return 'meeb lists find: no open list without row texts (open the member list first)'; end
    local lines, hits, seen, blocks = {}, 0, {}, 0;
    for _, st in ipairs(starts) do
        local q = { { st[2], st[1]:gsub(' ', '') .. '.win', 0 } };
        local cls = rd32(st[2] + 0x0C);
        if (ptr_ok(cls)) then q[#q + 1] = { cls, st[1]:gsub(' ', '') .. '.cls', 0 }; end
        local h = 1;
        while (h <= #q and blocks < 6000 and hits < 40) do
            local p, path, d = q[h][1], q[h][2], q[h][3];
            h = h + 1;
            if (not seen[p] and can_read(p, 0x400)) then
                seen[p] = true;
                blocks = blocks + 1;
                local okb, blk = pcall(ffi.string, ffi.cast('const char*', p), 0x400);
                if (okb) then
                    local low, from = blk:lower(), 1;
                    while (hits < 40) do
                        local at = low:find(want, from, true);
                        if (at == nil) then break; end
                        hits = hits + 1;
                        local a0 = math.max(1, at - 8);
                        local ctx = blk:sub(a0, at + #want + 24):gsub('[^\32-\126]', '.');
                        lines[#lines + 1] = ('%s+0x%X (%08X) "%s"'):format(path, at - 1, p + at - 1, ctx);
                        -- (the class instance's hits: the bytes round the name, to see a row's layout and its step)
                        if (path:find('.cls', 1, true) and can_read(p + at - 1 - 0x20, 0xA0)) then
                            local hx = {};
                            for o = -0x20, 0x7F, 4 do hx[#hx + 1] = ('%08X'):format(rd32(p + at - 1 + o)); end
                            lines[#lines + 1] = '    -20..+7F: ' .. table.concat(hx, ' ');
                        end
                        from = at + 1;
                    end
                    if (d < 4) then
                        for o = 0, 0x400 - 4, 4 do
                            local np = rd32(p + o);
                            if (ptr_ok(np) and not seen[np]) then q[#q + 1] = { np, ('%s[0x%X]'):format(path, o), d + 1 }; end
                        end
                    end
                end
            end
        end
    end
    -- (dev 12-19 find: link12's names sit under cls +0x38, at its +0x2C / +0x48: that block, to find the row list)
    for _, st in ipairs(starts) do
        local cls = rd32(st[2] + 0x0C);
        local b = ptr_ok(cls) and rd32(cls + 0x38) or 0;
        if (can_read(b, 0x80)) then
            local hx = {};
            for o = 0, 0x7F, 4 do hx[#hx + 1] = ('%08X'):format(rd32(b + o)); end
            lines[#lines + 1] = ('%s cls+0x38 = %08X +00..+7F: %s'):format(st[1], b, table.concat(hx, ' '));
        end
    end
    local path = addon.path .. '\\listfind.txt';
    local f = io.open(path, 'w');
    if (f ~= nil) then
        f:write(('find "%s": %d hits in %d blocks\n'):format(want, hits, blocks), table.concat(lines, '\n'), '\n');
        f:close();
    end
    return ('meeb lists find "%s": %d hits in %d blocks, written to %s'):format(want, hits, blocks, (f ~= nil) and path or 'nowhere');
end

local dump_at = nil;
function M.update()
    if (dump_at ~= nil and os.clock() >= dump_at) then
        dump_at = nil;
        local ok, m = pcall(dump);
        print(ok and m or ('meeb lists dump: ' .. tostring(m)));
    end
end

function M.command(arg, arg2)
    if (cfg == nil) then return nil; end
    if (arg == 'dump') then
        local wait = tonumber(arg2 or '');
        if (wait ~= nil and wait > 0) then
            dump_at = os.clock() + math.min(wait, 60);
            return ('meeb lists: dump in %d s. Open the game menu now.'):format(math.min(wait, 60));
        end
        local ok, m = pcall(dump);
        return ok and m or ('meeb lists dump: ' .. tostring(m));
    end
    if (arg == 'find') then
        local ok, m = pcall(find_text, arg2);
        return ok and m or ('meeb lists find: ' .. tostring(m));
    end
    if ((arg == 'off' or arg == 'on') and arg2 ~= nil) then
        local g = arg2:lower();
        if (not GROUPS[g]) then
            return 'meeb lists groups: linkshell, levelsync, missions, quests, moghouse, auction, help, friends, titles, search, synthesis, emotes, trade, guild, gardening, furniture, monstrosity.';
        end
        cfg.lists_off = type(cfg.lists_off) == 'table' and cfg.lists_off or {};
        cfg.lists_off[g] = (arg == 'off') or nil;
        pcall(settings.save, 'bar');
        return ('meeb lists: %s %s.'):format(g, arg);
    end
    if (arg == 'reset') then
        pcall(function () require('modules/boxwin').reset(); require('modules/aucwin').reset(); end);
        cfg.lists_pos = nil;
        for id in pairs(TITLE) do pcall(snap.detach, 'lists_' .. id:gsub(' ', '')); end
        pcall(settings.save, 'bar');
        return 'meeb lists: back where the game\'s windows open.';
    end
    cfg.lists_replace = (cfg.lists_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb lists (Linkshell, Level Sync, Missions, Quests, Mog House, Auction, Help, Friends, Titles, Search filters, Synthesis History, Emotes) ' ..
        (cfg.lists_replace and 'on: they take the place of the game\'s lists.' or 'off.');
end

return M;
