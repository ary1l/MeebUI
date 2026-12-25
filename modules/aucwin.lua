--[[
* MeebUI: the Auction House's item list and price history and Synthesis > History, in place of the game's, part of meeb
* lists (its switch and text size: lists_replace, lists_fs; groups auction, synthesis). dev 12-25: 1.0 should run on meeb menus.
*   Item list: the game's own rows in its own order, how many are up for sale (single and stacks), a Find box, and the lit
*     item's description. A click opens the item's menu, as Enter does in the game; the game keeps the keys and the pad.
*   Price history: the last sales, newest on top: price, when (your clock), seller and buyer.
*   Synthesis History: what you made, by name; a click puts its ingredients in, as Enter does in the game.
* Read only: nothing is sent or written but the game's own window hidden while this one shows. Bidding and selling stay the
* game's. When the rows don't read as they should, or the lit row isn't the item the game has selected, the game's stays.
*
* Sources: the dev's /mui listprobe 12-25 (labels ahlist5, ahhistory, synth):
*   'auclist ' / 'auchisto' are list windows (ui.lua game_window_list); their object's +0x38 points at the rows, 0x54 apart,
*   each with a pointer to the server's record at +0x48.
*   list row ...... item id +0x28 and +0x2C. Record: 3 +0, item id +4, singles +8, stacks +0xC (-1: doesn't stack).
*   'cmbhlst ' has the same rows; the id is what the recipe makes (its lit row 3 was 19788, the game's selected item).
*   history row ... unix time +0x28. Record: 5 +0, price +4, time +8, first name +0xC, second +0x1C (16 bytes each).
*   what the fields are: LandSandBoat src/search/packets/auction_list.cpp and auction_history.cpp (notes by atom0s): item,
*   single amount, stack amount; price, date, seller, buyer, sent oldest first (data_loader.cpp).
*   the selected item: IInventory GetSelectedItemId (Ashita sdk), the lit row's in both probe runs.
*   Blacklist ..... 'blklist ' (the dev's probe 12-25): row +0x28 the name's text, +0x48 its record: id +0, name +4 (so the
*   order is always the game's own). A click opens the game's box with Delete.
*   Species ....... 'mp_invnt' in Monstrosity (same probe): row +0x28 and +0x48 0xF000 + species code; the first row, -1, is
*   Refine by Type. Faculties' instincts and Naming's names come in the same window (the dev's probe 12-25, 07:04Z):
*     instincts ... two rows of -1 (Type, Refine by Cost) and one of -2 (Remove All), then item ids 0x7400 up at +0x48 (the
*       item's name, description and InstinctCost: Ashita sdk IItem).
*     names ....... 249 rows, +0x28 1 and +0x48 the name's number from 0. Their words are only in the client: one table of
*       16-byte names, 0 empty (vana-client docs/modlog/activities.md), found by one name in it and checked end to end.
* Untested in game.
--]]

require('common');
local bit   = require('bit');
local imgui = require('imgui');
local settings = require('settings');
local theme = require('modules/theme');
local snap  = require('modules/snap');
local ML    = require('modules/menulook');
local U     = require('modules/ui');
local WP    = require('modules/winprobe');   -- readable()
local NI    = require('modules/npcitem');    -- body(): an item's icon, name, who can wear it, description

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local LIST, HIST, INFO, SYN = 'auclist ', 'auchisto', 'iteminfo', 'cmbhlst ';
local BLK, MON = 'blklist ', 'mp_invnt';   -- the Blacklist, Monstrosity's species
local PLAIN = { [BLK] = true, [MON] = true };   -- no items in them
local KEY = { [LIST] = 'aucwin', [HIST] = 'aucwin', [SYN] = 'synhwin', [BLK] = 'blckwin', [MON] = 'monwin' };   -- (its saved place)
local STRIDE = 0x54;
local rd8, rd32 = ashita.memory.read_uint8, ashita.memory.read_uint32;

-- the client's table of Monstrosity names: { [0] = '', 'Name', ... } (249), or false when it isn't found
local WORDS = 249;
local words = nil;
local function mon_words()
    if (words ~= nil) then return words; end
    words = false;
    local okf, at = pcall(ashita.memory.find, 'FFXiMain.dll', 0, '44657374696E79000000000000000000', 0, 0);   -- 'Destiny'
    if (not okf or at == nil or at == 0) then return words; end
    local base = at;
    for _ = 1, WORDS do
        base = base - 16;
        if (rd8(base) == 0) then break; end
    end
    local t = { [0] = '' };
    for i = 0, WORDS - 1 do
        local s, ended = {}, false;
        for k = 0, 15 do
            local c = rd8(base + i * 16 + k);
            if (c == 0) then ended = true;
            elseif (ended or c < 0x20 or c > 0x7E) then return words; end
            if (not ended) then s[#s + 1] = string.char(c); end
        end
        if (not ended or (#s == 0) ~= (i == 0)) then return words; end
        t[i] = table.concat(s);
    end
    words = t;
    return words;
end
M.mon_words = mon_words;

local function num(n)
    local s, k = tostring(math.floor(n)), 0;
    repeat s, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); until k == 0;
    return s;
end
local function text16(p)
    local t = {};
    for i = 0, 15 do
        local c = rd8(p + i);
        if (c == 0) then break; end
        if (c < 0x20 or c > 0x7E) then return nil; end
        t[#t + 1] = string.char(c);
    end
    return table.concat(t);
end

-- the open list's rows, or nil when they don't read as expected. Also the lit row, the page's size and its first row.
local function rows_of(id, count)
    local win = U.game_window_addr(id);
    if (win == nil or WP.readable(win, 0x10) < 0x10) then return nil; end
    local mp = rd32(win + 0x0C);
    if (WP.readable(mp, 0x3C) < 0x3C) then return nil; end
    local at = rd32(mp + 0x38);
    if (WP.readable(at, count * STRIDE) < count * STRIDE) then return nil; end
    local t, good = {}, 0;
    for i = 1, count do
        local r = at + (i - 1) * STRIDE;
        local rec = rd32(r + 0x48);
        local e = nil;
        if (id == BLK) then
            if (rec ~= 0 and rd32(r + 0x28) == rec + 4 and WP.readable(rec, 0x14) == 0x14) then
                local s = text16(rec + 4);
                if (s ~= nil and #s > 2) then e = { text = s }; end
            end
        elseif (id == MON) then
            if (rec == 0xFFFFFFFF and i <= 2) then e = { text = (i == 1) and 'Refine by type' or 'Refine by cost' };
            elseif (rec == 0xFFFFFFFE and i == 3) then e = { text = 'Remove all' };
            elseif (rec >= 0x7400 and rec < 0x7800 and rd32(r + 0x28) == rec) then
                local it = AshitaCore:GetResourceManager():GetItemById(rec);
                if (it ~= nil and it.Name ~= nil and (it.Name[1] or '') ~= '') then
                    e = { id = rec, side = ((it.InstinctCost or 0) > 0) and ('Cost ' .. it.InstinctCost) or '' };
                end
            elseif (count == WORDS and rec == i - 1 and rd32(r + 0x28) == 1) then
                local w = mon_words();
                if (w) then e = { text = (rec == 0) and '(none)' or w[rec], word = true }; end
            elseif (rec >= 0xF000 and rec < 0xF200 and rd32(r + 0x28) == rec) then
                local nm, lv, now = require('modules/homewin').species(rec - 0xF000);
                if (nm ~= nil) then e = { text = nm, side = lv and ('Lv ' .. lv) or '', now = now }; end
            end
            if (e == nil or count < 2) then return nil; end
        elseif (id == SYN) then
            local it = rd32(r + 0x28);
            if (it > 0 and it < 65535 and it == rd32(r + 0x2C)) then e = { id = it }; end
        elseif (WP.readable(rec, 0x2C) == 0x2C) then
            local kind = rd32(rec);
            if (id == LIST) then
                local it = rd32(r + 0x28);
                if (kind == 3 and it > 0 and it < 65535 and it == rd32(r + 0x2C) and it == rd32(rec + 4)) then
                    local one, st = rd32(rec + 8), rd32(rec + 0x0C);
                    e = { id = it, one = one, stack = (st ~= 0xFFFFFFFF) and st or nil };
                end
            elseif (kind == 5 and rd32(r + 0x28) == rd32(rec + 8)) then
                local a, b = text16(rec + 0x0C), text16(rec + 0x1C);
                if (a ~= nil and b ~= nil) then e = { price = rd32(rec + 4), at = rd32(rec + 8), from = a, to = b }; end
            end
        end
        if (e ~= nil) then good = good + 1; end
        t[i] = e or false;   -- (a long list may still be coming in)
    end
    return (good > 0) and t or nil;
end
M.rows_of = rows_of;

local NAMES = {};
local function item(id)
    local r = NAMES[id];
    if (r == nil) then r = AshitaCore:GetResourceManager():GetItemById(id) or false; NAMES[id] = r; end
    return r or nil;
end
local function iname(id) local r = item(id); return (r ~= nil and r.Name and r.Name[1]) or ('#' .. id); end
local function selected()
    local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetSelectedItemId(); end);
    return ok and v or nil;
end
local function gil()
    local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(0, 0).Count; end);
    return ok and v or nil;
end

-- The game picks only rows of the page showing: a click further down turns its pages first (its own Left / Right keys, one
-- press at a time, each checked), then picks. Given up when a press doesn't turn the page.
local seek = nil;   -- { n = row, top = the first row when last pressed, at = when, left = presses left }
local function seek_step(id, page, top, count)
    if (seek == nil or seek.id ~= id) then return; end
    if (seek.n > count) then seek = nil; return; end
    if (seek.n > top and seek.n <= top + page) then
        local n = seek.n;
        seek = nil;
        pcall(U.game_pick, id, n);
        return;
    end
    if (seek.top == top) then
        if (os.clock() - seek.at > 0.6) then seek = nil; end   -- (it didn't turn)
        return;
    end
    if (seek.left <= 0) then seek = nil; return; end
    seek.top, seek.at, seek.left = top, os.clock(), seek.left - 1;
    local ok, did = pcall(U.game_key, id, (seek.n > top) and 3 or 4);
    if (not (ok and did)) then seek = nil; end
end

local hidden = {};   -- id -> true while its game window is hidden by us
local ONE = { [LIST] = { [LIST] = true }, [HIST] = { [HIST] = true }, [INFO] = { [INFO] = true }, [SYN] = { [SYN] = true },
    [BLK] = { [BLK] = true }, [MON] = { [MON] = true } };
local function hide(id)
    pcall(U.game_windows_vis, ONE[id], 0);
    pcall(U.game_windows_cursor, ONE[id], 0);
    hidden[id] = true;
end
local function give_back(id)
    if (not hidden[id]) then return; end
    pcall(U.game_windows_vis, ONE[id], 1);
    pcall(U.game_windows_cursor, ONE[id], 1);
    hidden[id] = nil;
end
function M.restore() for _, id in ipairs({ LIST, HIST, INFO, SYN, BLK, MON }) do give_back(id); end end

local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;
local FILTER = { '' };
local moved, last_row, hover, room = false, nil, nil, 0;

local function draw_list(id, rows, row, w)
    local auc, f = id == LIST, '';
    local kind = 'Species';
    if (id == MON) then
        if (rows[1] and rows[1].word) then kind = 'Naming'; elseif (rows[3] and rows[3].text == 'Remove all') then kind = 'Instincts'; end
    end
    if (auc) then
        local g = gil();
        ML.title(('Auction House  (%d)%s'):format(#rows, (g ~= nil) and ('   ' .. num(g) .. ' gil') or ''));
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##meebui_auc_find', 'Find...', FILTER, 32);
        f = (FILTER[1] or ''):lower();
    elseif (id == BLK) then ML.title(('Blacklist  (%d)'):format(#rows));
    else ML.title((id == MON) and kind or 'Synthesis History'); end
    if (kind == 'Naming') then
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##meebui_auc_find', 'Find...', FILTER, 32);
        f = (FILTER[1] or ''):lower();
    end
    ML.child_push();
    imgui.BeginChild('##meebui_auc_rows', { w, imgui.GetTextLineHeightWithSpacing() * ((auc or kind == 'Naming') and 15 or (math.min(#rows, 14) + 1)) }, BORDER);
    ML.child_pop();
    local x0, cw = imgui.GetCursorPosX(), imgui.GetContentRegionAvail();
    local shown, over = 0, nil;
    for n, e in ipairs(rows) do
        local nm = e and (e.text or iname(e.id)) or '...';
        if (f == '' or (e and nm:lower():find(f, 1, true))) then
            shown = shown + 1;
            local on = (row == n);
            local side, none = e and e.side or '', false;
            if (e and auc) then
                local t = {};
                if (e.one > 0) then t[1] = tostring(e.one); end
                if ((e.stack or 0) > 0) then t[#t + 1] = e.stack .. ((e.stack == 1) and ' stack' or ' stacks'); end
                side, none = table.concat(t, ' + '), t[1] == nil;
            end
            local sw = (side ~= '') and ((imgui.CalcTextSize(side) or 0) + theme.px(8)) or 0;
            ML.sel_push();
            ML.lit(on, false, cw);
            local iw = PLAIN[id] and 0 or ML.icon(nil, e and item(e.id) or nil);
            if (none or not e) then imgui.PushStyleColor(ImGuiCol_Text, { 0.55, 0.55, 0.6, 1 });
            elseif (e.now) then imgui.PushStyleColor(ImGuiCol_Text, ML.accent()); end   -- none for sale
            local picked = ML.selectable(nm .. '##auc' .. n, on, 0, { math.max(theme.px(40), cw - sw - iw), 0 });
            if (none or not e or e.now) then imgui.PopStyleColor(1); end
            ML.sel_pop();
            if (imgui.IsItemHovered()) then over = n; end
            if (picked and e and not snap.all) then seek = { id = id, n = n, left = math.ceil(#rows / 5) + 2 }; end
            if (on and row ~= last_row) then imgui.SetScrollHereY(0.5); end
            if (side ~= '') then imgui.SameLine(x0 + cw - sw + theme.px(8)); if (PLAIN[id]) then imgui.TextColored(ML.accent(), side); else imgui.TextDisabled(side); end end
        end
    end
    last_row = row;
    if (shown == 0) then imgui.TextDisabled('No name matches.'); end
    imgui.EndChild();
    if (PLAIN[id] and kind ~= 'Instincts') then return; end
    -- the item under the mouse, else the lit one; the room under the list only grows, so the window doesn't jump
    hover = over;
    local e = rows[hover or row or 0];
    if (e and e.id == nil) then e = nil; end
    local y0 = imgui.GetCursorPosY();
    if (e and item(e.id) ~= nil) then NI.body(item(e.id), w); end
    local used = imgui.GetCursorPosY() - y0;
    room = math.max(room, used, imgui.GetTextLineHeightWithSpacing() * 6);
    if (room - used > 1) then imgui.Dummy({ 1, room - used - imgui.GetStyle().ItemSpacing.y }); end
end

local function draw_hist(rows, w)
    local id = selected();
    ML.title('Price History');
    local x0, w1, w2 = imgui.GetCursorPosX(), 0, 0;
    local t = {};
    for i = #rows, 1, -1 do   -- (the game's rows are oldest first)
        local e = rows[i];
        if (e) then
            local r = { num(e.price), os.date('%b %d  %H:%M', e.at), e.from .. '  to  ' .. e.to };
            t[#t + 1] = r;
            w1, w2 = math.max(w1, imgui.CalcTextSize(r[1]) or 0), math.max(w2, imgui.CalcTextSize(r[2]) or 0);
        end
    end
    for _, r in ipairs(t) do
        imgui.SetCursorPosX(x0 + w1 - (imgui.CalcTextSize(r[1]) or 0));
        imgui.TextColored(ML.text(), r[1]);
        imgui.SameLine(x0 + w1 + theme.px(16)); imgui.TextDisabled(r[2]);
        imgui.SameLine(x0 + w1 + w2 + theme.px(32)); imgui.Text(r[3]);
    end
    imgui.Dummy({ w, 1 });
    if (id ~= nil and id > 0 and id < 65535 and item(id) ~= nil) then imgui.Separator(); NI.body(item(id), w); end
end

local anchor = {};
M.drawn = {};   -- id -> { right edge, top, when }, for the synthesis panel beside it (boxwin.lua)
local function draw(id, rows, row, rect)
    local d = imgui.GetIO().DisplaySize;
    local key = KEY[id];
    local kx, ky = key .. '_x', key .. '_y';
    local ex, ey = tonumber(cfg[kx]), tonumber(cfg[ky]);
    if (ex == nil or ey == nil) then
        if (anchor[key] == nil) then
            anchor[key] = { math.floor(rect[1] * d.x), math.floor(rect[2] * d.y) };
            local MW = package.loaded['modules/monwin'];   -- (beside meeb's Faculties)
            if (id == MON and MW ~= nil and MW.right ~= nil and os.clock() - MW.at < 0.5) then
                anchor[key][1] = math.max(anchor[key][1], MW.right + theme.px(6));
            end
        end
        ex, ey = anchor[key][1], anchor[key][2];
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
            if (wx ~= cfg[kx] or wy ~= cfg[ky]) then cfg[kx], cfg[ky], moved = wx, wy, true; end
        elseif (moved) then moved = false; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        M.drawn[id] = { wx + ww, wy, os.clock() };
        local w = theme.px((id == SYN or PLAIN[id]) and 280 or 340);
        if (id == HIST) then draw_hist(rows, w); else draw_list(id, rows, row, w); end
        ML.back(id);   -- right click: back, as Escape
    end
    imgui.End();
    theme.font_pop(fp);
end

local out = {};
local caches = {};    -- id -> { n, at, rows }
local bad_at = {};   -- id -> since when its rows didn't fit
local GRACE = 0.7;   -- (seconds: the list just opened, or the cursor just moved)
local function one(id)
    local ok, n = pcall(U.game_windows, ONE[id], out, false, true);
    if (not ok or (n or 0) == 0) then
        give_back(id);
        bad_at[id] = nil;
        caches[id] = nil;
        return false;
    end
    local rect = { out[2], out[3] };
    local okl, page, top, count = pcall(U.game_window_list, id);
    if (not okl or page == nil or (count or 0) < 1 or count > 4000) then give_back(id); return false; end
    local now = os.clock();
    local cache = caches[id];
    if (cache == nil or cache.n ~= count or now - cache.at > 0.25) then
        local okr, rows = pcall(rows_of, id, count);
        if (cache == nil and id ~= HIST) then room, last_row, seek, FILTER[1] = 0, nil, nil, ''; end
        cache = { n = count, at = now, rows = okr and rows or nil };
        caches[id] = cache;
    end
    local okc, cur = pcall(U.game_window_cursor, id);
    local row = (okc and cur ~= nil) and top + cur or nil;
    local fits = cache.rows ~= nil;
    if (fits and id ~= HIST and not PLAIN[id]) then
        local e, sel = cache.rows[row or 0], selected();
        if (e and sel ~= nil and sel ~= 0 and sel ~= e.id) then fits = false; end
    end
    if (not fits) then
        bad_at[id] = bad_at[id] or now;
        if (cache.rows == nil or not hidden[id] or now - bad_at[id] > GRACE) then give_back(id); seek = nil; return false; end
    else bad_at[id] = nil; end
    hide(id);
    seek_step(id, page, top, count);
    draw(id, cache.rows, row, rect);
    return true;
end

function M.render()
    if (cfg == nil) then return; end
    local off = type(cfg.lists_off) == 'table' and cfg.lists_off or {};
    if (cfg.lists_replace ~= true) then M.restore(); return; end
    local a, b, c = false, false, false;
    if (not off.auction) then a, b = one(LIST), one(HIST); else give_back(LIST); give_back(HIST); end
    if (not off.synthesis) then c = one(SYN); else give_back(SYN); end
    for id, g in pairs({ [BLK] = 'friends', [MON] = 'monstrosity' }) do
        if (off[g]) then give_back(id); elseif (not one(id)) then anchor[KEY[id]] = nil; end
    end
    if (a or b or c) then hide(INFO); else give_back(INFO); end   -- (its item is under meeb's rows)
    if (not a and not b) then anchor.aucwin = nil; end
    if (not c) then anchor.synhwin = nil; end
end

function M.reset()
    if (cfg == nil) then return; end
    for _, k in ipairs({ 'aucwin', 'synhwin', 'blckwin', 'monwin' }) do cfg[k .. '_x'], cfg[k .. '_y'] = nil, nil; pcall(snap.detach, k); end
end

return M;
