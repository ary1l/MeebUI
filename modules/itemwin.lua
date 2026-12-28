--[[
* MeebUI: meeb Items and meeb shop list, in place of the game's item list windows (Game UI page, /meebui items).
*
* While the game's Items window or a shop's buy list is open (opened as always), it is hidden and this list is drawn
* where it was: the same rows, lit by the game's own cursor, with the lit item's description under it. The game keeps
* the keys and the pad, so Enter / confirm, using, sorting, buying and Escape all happen in the game as always. A
* click on an Items row picks it in the game as Enter would (rows on the game's page showing; modules/ui.lua
* game_pick); a click on a shop row does nothing. Nothing is sent.
*
* It only takes over when its rows match the game's: the game's own row count must equal the items it would list.
* When they differ, the game's window stays and the two counts are named once in chat, so the next build can follow.
*
* Sources:
*   window ids .... 'inventor' (Inventory), 'shop    ' (Merchant Items): Team-XIUI/XIUIplus
*                   src/shared/native_menu_windows.hpp. 'shopbuy ' / 'shopsell' are the buy / sell Yes/No prompts
*                   (genoxd/ffxi_hide_ui engine/core.h kPrompts), drawn by modules/yesnowin.lua.
*   picked row .... modules/ui.lua game_window_row: the cursor counts from the page's top, plus the list's scroll
*                   (sruon/Ashita4-MenuManager raw/yk_wnd_list.h, MIT).
*   bag rows ...... the bag's items in slot order, empty slots left out (IInventory:GetContainerItem, Ashita v4 SDK);
*                   the bag is the carried one whose item count is the game's row count, Inventory first.
*   shop rows ..... atom0s XiPackets server 0x003C GP_SERV_SHOP_LIST: 0x04 ShopItemOffsetIndex (u16), items from
*                   0x08, 12 bytes each: ItemPrice u32, ItemNo u16 (ShopIndex unused by the client); a list starts
*                   again when the offset is 0.
*   descriptions .. modules/equipwin.lua (the item's text, decoded).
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

-- Temporary Items (bag 3: Limbus, Abyssea...) are no list of their own: the game's Items list shows them first, in
-- orange, then Inventory's (dev's screenshot 12-18). rows_for joins the two when the counts add up.
local BAGS = { 0, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16 };
local TEMP_COL = { 1.0, 0.62, 0.25, 1 };
local STUCK_COL = { 0.55, 0.55, 0.6, 1 };   -- worn / in bazaar: can't be moved
local BAG_NAME = { [0] = 'Inventory', [3] = 'Temporary Items', [5] = 'Mog Satchel', [6] = 'Mog Sack', [7] = 'Mog Case', [8] = 'Wardrobe',
    [10] = 'Wardrobe 2', [11] = 'Wardrobe 3', [12] = 'Wardrobe 4', [13] = 'Wardrobe 5', [14] = 'Wardrobe 6',
    [15] = 'Wardrobe 7', [16] = 'Wardrobe 8' };
local IDS = { 'bank    ', 'inventor', 'shop    ' };
-- 'bank    ': a Moogle bag's list ('storage2' picks the bag; ids from the dev's probe 12-15). Bag row -> container
-- (Ashita v4 container ids: 1 Mog Safe, 9 Mog Safe 2, 4 Mog Locker, 5-7 Satchel / Sack / Case, 8 and 10-16 Wardrobes).
local BANK = { [1] = 1, [2] = 9, [3] = 4, [4] = 5, [5] = 6, [6] = 7, [7] = 8, [8] = 10, [9] = 11, [10] = 12, [11] = 13,
    [12] = 14, [13] = 15, [14] = 16, [15] = 2 };   -- 15: Storage, only in the Mog House's list ('storage ', below)
local BANK_NAME = { 'Mog Safe', 'Mog Safe 2', 'Mog Locker', 'Mog Satchel', 'Mog Sack', 'Mog Case', 'Mog Wardrobe',
    'Mog Wardrobe 2', 'Mog Wardrobe 3', 'Mog Wardrobe 4', 'Mog Wardrobe 5', 'Mog Wardrobe 6', 'Mog Wardrobe 7',
    'Mog Wardrobe 8', 'Storage' };
-- The Mog House's own list ('storage ', 15 rows, dev's shot 12-25) has Storage 3rd: its row -> BANK's key
local MH_ROW = { 1, 2, 15, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14 };
local bank_pick = nil;
local pick_at = nil;   -- when a bag list last showed the pick (nil: a typed /wardrobeN)
local desc_h = {};   -- [list key] = { h = the description room's height, at = last drawn }
-- typed /wardrobe, /wardrobe2 .. /wardrobe8 open a wardrobe's list with no storage list to read the pick from (dev
-- 12-19: /wardrobe2 showed the Mog Case picked earlier). The bag row (BANK) is taken from the command; a pick is
-- dropped once the list closes, so an old one never names the next list.
local BANK_OUT = { ['bank    '] = true };
local bank_out = {};
local bank_seen = false;   -- the bag list was open last frame
ashita.events.register('command', 'meebui_items_wardrobe', function (e)
    local c = (e.command or ''):lower():match('^%s*(/%S+)');
    local n = c and c:match('^/wardrobe(%d?)$');
    if (n ~= nil) then
        n = (n == '') and 1 or tonumber(n);
        if (n ~= nil and n >= 1 and n <= 8) then bank_pick, pick_at = 6 + n, nil; end   -- BANK rows 7 .. 14: Wardrobe .. Wardrobe 8
    end
end);
local TRADE_WINS, trade_out = { ['trade   '] = true, ['handover'] = true }, {};   -- trading: the selected item is stale
-- items that can't be moved, by the item's Flags (as MeebSwap gcmove.lua): worn, a worn linkshell, in your bazaar
local STUCK = { [5] = 'worn', [19] = 'worn', [25] = 'bazaar' };
-- Inventory's rows that can't go into the wardrobe open beside it, as the game greys them (dev 12-18 shot: a full
-- wardrobe, 80/80; items that aren't weapons or armour, ItemType 4 / 5, as modules/bagwin.lua): their reason.
local WARDROBE = { [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };
local function to_wardrobe_block(e, res, target)
    if (target == nil) then return nil; end
    if (target.full) then return 'full'; end
    local ty = (res ~= nil and res.Type) or 0;
    if (ty ~= 4 and ty ~= 5) then return 'not gear'; end
    return nil;
end   -- the last storage list row picked (BANK's key)
local SHOP = { ['shop    '] = true };
-- While meeb Shop is drawn: the game's item box and gil box under it are hidden (meeb Shop shows the description and
-- the gil), and the help bar (dev's shop probe 12-17: iteminfo 130,240 and money 16,240 overlapped meeb Shop; the help
-- bar read "Shop | Purchase merchandise."; the other agent's R24). Given back when meeb Shop goes.
local SHOP_HIDE = { ['iteminfo'] = true, ['money   '] = true };
local shop_extra = false;
-- The game's Buy / Sell box ('shopmain', 2 rows, at 16,818 over the chat in the probe): drawn meeb at meeb Shop's
-- spot while its list isn't up; the lit row follows the game's cursor; keys stay the game's (a click does nothing).
local SHOPMAIN = { ['shopmain'] = true };
local main_hidden = false;
local EQUIP = { ['equip   '] = true };
local shop = {};          -- [row from 1] = { id, price }, from 0x03C
-- Another player's bazaar (dev 12-28): one 0x105 an item (XiPackets GP_SERV_BAZAAR_LIST), kept by the item's index there.
-- rows: in the order the game shows them, found as the item lists' is (baz_rows). gen: changes with the list.
local baz = { at = {}, seen = 0, gen = 0, tax = 0, on = false, order = 1 };
local cache = { count = -1, t = -10 };   -- the bag rows last found
local cfg = nil;
local hidden = {};        -- ids hidden now
local told = {};          -- 'id:game:ours' named in chat this session
-- a count that doesn't match for a moment: moving an item into a bag reaches memory a few frames before the game's
-- list takes it (dev 12-19, Mog Wardrobe 3: 58 rows vs 59, the extra always the item just moved), so for GRACE s the
-- last matching rows stay drawn and nothing is said; only a lasting mismatch gives the game's window back
local GRACE = 0.8;
local mism, good = {}, {};
local lag = {};   -- since when a list whose order was read doesn't read as the bag
local out = {};
local moved = false;
local last_row, P_OPEN = {}, { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 200);
local GOLD = { 0.85, 0.75, 0.45, 1 };
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;

local function rm() return AshitaCore:GetResourceManager(); end
local function iname(id)
    local r = rm():GetItemById(id);
    return (r and r.Name and r.Name[1]) or ('#' .. tostring(id)), r;
end

-- a bag's items in slot order, empties left out
-- upto: read through slot size too (dev 12-19 in Apollyon: Inventory size 80 read 77 items, the game's list had 78 beside
-- its 14 temporary items; which slot held the 78th isn't known, so the count decides between the two reads)
local function bag_rows(inv, b, upto)
    local rows = {};
    -- a bag's size counts its hidden slot 0 (XiPackets 0x001C: "the first item of every container is hidden"), so
    -- its items are at 1 .. size - 1 (reading slot size too found one more than the game's list: dev 12-18, Mog Case)
    local max = inv:GetContainerCountMax(b) or 0;
    if (b == 3 and max < 81) then max = 81; end   -- (Temporary Items: its size may not be set; Ashita keeps 81 slots a bag)
    for i = 1, upto and max or (max - 1) do
        local it = inv:GetContainerItem(b, i);
        if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
            rows[#rows + 1] = { id = it.Id, n = it.Count or 1, slot = i, bag = b, tmp = (b == 3) or nil,
                stuck = STUCK[it.Flags or 0] };
        end
    end
    return rows;
end

-- The bag lit in an open list of bags (BANK's key): a moogle's ('storage2') or the Mog House's ('storage '); nil when
-- neither is open.
local function listed_bag()
    local ok, b = pcall(U.game_window_row, 'storage2');
    if (ok and b ~= nil) then return (b <= 14 and BANK[b] ~= nil) and b or nil; end
    ok, b = pcall(U.game_window_row, 'storage ');
    return (ok and b ~= nil) and MH_ROW[b] or nil;
end
-- An open bag list with no rows (dev 12-25 shot: an empty Storage was the game's blue box): its name and container, the
-- container nil when it isn't known which bag is open. The pick counts only while that bag is empty.
local function empty_bag()
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    if (inv == nil) then return 'Storage', nil; end
    local b = listed_bag() or bank_pick;
    if (b ~= nil and BANK[b] ~= nil and #bag_rows(inv, BANK[b], true) == 0) then return BANK_NAME[b], BANK[b]; end
    return (b ~= nil and BANK_NAME[b]) or 'Storage', nil;
end

-- The rows for an open window when they match the game's count: rows, title; else nil and the counts.
-- Bazaar > Set Prices fills the shop window with your own items, no 0x03C (dev 12-17 on 1497; view asked 02:56Z, the
-- other agent's R18b). Which of your items it lists isn't known yet (the shot had 30, then 78 rows), so three sets are
-- tried, each in Inventory slot order: all carried; not Ex (item flag 0x4000, LSB ITEM_FLAG_EX: can't be sold to
-- players); not Ex and not worn. Only a set whose count is the game's is drawn; the counts are said once in chat to
-- settle which. Right column: the price already set (Ashita sdk item_t Price: "if being sold in bazaar").
local baz_told = {};
local function bazaar_rows(count)
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local res = AshitaCore:GetResourceManager();
    if (inv == nil) then return nil; end
    local worn = {};
    for slot = 0, 15 do
        local eq = inv:GetEquippedItem(slot);
        local ix = eq and eq.Index or 0;
        if (ix ~= 0 and bit.rshift(ix, 8) == 0) then worn[bit.band(ix, 0xFF)] = true; end
    end
    -- read to size - 1, then through slot size too (dev 12-20: game 45 rows, carried 44, as Inventory's list in
    -- Apollyon 12-19: the slot past size - 1 can hold an item); the read whose count is the game's is drawn
    local function sets(upto)
        local all, noex, sell = {}, {}, {};
        local max = inv:GetContainerCountMax(0) or 0;
        for i = 1, upto and max or (max - 1) do
            local it = inv:GetContainerItem(0, i);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                local r = { id = it.Id, n = it.Count or 1, price = it.Price or 0, bz = true };
                all[#all + 1] = r;
                local ri = res:GetItemById(it.Id);
                if (ri ~= nil and bit.band(ri.Flags or 0, 0x4000) == 0) then
                    noex[#noex + 1] = r;
                    if (not worn[i]) then sell[#sell + 1] = r; end
                end
            end
        end
        return all, noex, sell;
    end
    local all, noex, sell = sets(false);
    local all2, noex2, sell2 = sets(true);
    for _, t in ipairs({ sell, noex, all, sell2, noex2, all2 }) do
        if (#t == count) then return t; end
    end
    -- no set matched: said once, and only once the game's count has held a second (dev 12-21: someone browsing a
    -- bazaar filled the list in steps, 12 / 23 / 31 rows, a line each)
    local now = os.clock();
    if (baz_told.count ~= count) then baz_told.count, baz_told.at = count, now; return nil; end
    if (now - baz_told.at < 1) then return nil; end
    local k = ('%d:%d:%d:%d:%d'):format(count, #all, #all2, #noex, #sell);
    if (not baz_told[k]) then
        baz_told[k] = true;
        print(('[MeebUI] meeb Bazaar check: game %d rows; carried %d (%d through slot size), not Ex %d, not Ex and not worn %d.')
            :format(count, #all, #all2, #noex, #sell));
    end
    return nil;
end

local baz_rows;
local function rows_for(id, count)
    if (SHOP[id]) then
        if (baz.on) then return baz_rows(count), 'Bazaar'; end
        if (#shop == count) then return shop, 'Shop'; end
        -- another player's bazaar (View Wares; dev 12-19: the check line repeated as its list filled): never ours
        local okt, other = pcall(function ()
            local mm = AshitaCore:GetMemoryManager();
            local tg = mm:GetTarget();
            local idx = tg:GetTargetIndex(tg:GetIsSubTargetActive());
            return idx ~= nil and idx >= 0x400 and idx < 0x700 and idx ~= mm:GetParty():GetMemberTargetIndex(0);
        end);
        if (okt and other) then return nil, #shop; end
        -- your own items in a shop window (a merchant's Sell list, Bazaar > Set Prices): the game lists them in an order
        -- of its own that MeebUI can't read (dev 12-25 at an NPC shop: meeb's 'Bazaar' rows in bag order beside the
        -- game's sorted Sell list), so the game's own window stays (bazaar_rows is kept for when that order is known)
        return nil, #shop;
    end
    if (id == 'bank    ') then
        -- the bag picked in the storage list; that list can close once a bag is picked (dev's shot 12-18 at a moogle:
        -- bank open, storage2 gone, the game's look stayed), so the last pick is kept (render_lists)
        local b = listed_bag() or bank_pick;
        local inv = AshitaCore:GetMemoryManager():GetInventory();
        if (inv == nil) then return nil, 0; end
        local c = b and BANK[b] or nil;
        if (c ~= nil) then
            local r = bag_rows(inv, c);
            -- through slot size too, when that gives the game's count (dev 12-19, Mog Wardrobe size 80: the game listed
            -- 74, 1 .. 79 read 73; the piece in slot 80 was left out)
            if (#r ~= count) then local r2 = bag_rows(inv, c, true); if (#r2 == count) then r = r2; end end
            if (#r == count) then return r, BANK_NAME[b]; end
        end
        -- a bag picked in a list of bags is that bag: another with the game's count isn't it (dev 12-25: Storage lists 39
        -- of its 69 items, which another bag could match)
        if (c ~= nil and pick_at ~= nil) then return nil, #bag_rows(inv, c); end
        -- else the one storage bag whose item count is the game's row count. Several (full wardrobes, 80 each: dev's
        -- /wardrobe 12-18 opened one with no storage list): the ones holding the game's selected item, while this list
        -- has the keys; still several or none: the game's look stays
        local sel = nil;
        local okf, f = pcall(U.focus_id);
        if (okf and f == 'bank    ') then
            local oks, v = pcall(function () return inv:GetSelectedItemId(); end);
            if (oks and v ~= nil and v ~= 0 and v ~= 65535) then sel = v; end
        end
        local hit, hb, hr = 0, nil, nil;
        for k = 1, 14 do   -- (not Storage: only the Mog House's list opens it)
            local bag = BANK[k];
            local r = bag_rows(inv, bag);
            if (#r ~= count) then local r2 = bag_rows(inv, bag, true); if (#r2 == count) then r = r2; end end
            local ok = (#r == count);
            if (ok and sel ~= nil) then
                ok = false;
                for _, v in ipairs(r) do if (v.id == sel) then ok = true; break; end end
            end
            if (ok) then hit, hb, hr = hit + 1, k, r; end
        end
        if (hit == 1) then bank_pick = hb; return hr, BANK_NAME[hb]; end
        return nil, (c ~= nil) and #bag_rows(inv, c) or 0;
    end
    local now = os.clock();
    if (cache.count == count and now - cache.t < 0.25) then return cache.rows, cache.title; end   -- (bags: 4 reads a second)
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    if (inv == nil) then return nil, 0; end
    local first, rows, title, bag = nil, nil, nil, nil;
    -- Temporary Items first, then Inventory (the game's Items list)
    local tmp = bag_rows(inv, 3);
    if (#tmp > 0) then
        local r0 = bag_rows(inv, 0);
        if (#tmp + #r0 ~= count) then r0 = bag_rows(inv, 0, true); end
        if (#tmp + #r0 == count) then
            rows, title, bag = tmp, BAG_NAME[0], 0;
            for _, v in ipairs(r0) do rows[#rows + 1] = v; end
        end
    end
    -- beside a storage bag's list (a moogle's or /wardrobe's), Items' list is Inventory's (dev's shot 12-18: another
    -- bag of the same count was drawn as it, titled Mog Case): no other bag
    local okb, bw = pcall(U.game_window_addr, 'bank    ');
    local bags = (okb and bw ~= nil) and { 0 } or BAGS;
    for _, b in ipairs(rows == nil and bags or {}) do
        local r = bag_rows(inv, b);
        if (first == nil) then first = #r; end
        if (b == 0 and #r ~= count) then local r2 = bag_rows(inv, 0, true); if (#r2 == count) then r = r2; end end
        if (#r == count) then rows, title, bag = r, BAG_NAME[b], b; break; end
    end
    -- fewer rows than carried: the game's list may hold only what can be used now (dev 12-24 in Kamihr Drifts: 13 rows,
    -- 56 carried). Items with the resource flag CanUse (Ashita sdk ffxi/enums.h ItemFlags 0x0200), Temporary Items first,
    -- in slot order; drawn only when that count is the game's (inv_matches still checks the lit row against the game's)
    if (rows == nil and #bag_rows(inv, 3) + #bag_rows(inv, 0, true) > count) then
        local res = rm();
        local function usable(list)
            local o = {};
            for _, v in ipairs(list) do
                local r = res:GetItemById(v.id);
                if (r ~= nil and bit.band(r.Flags or 0, 0x0200) ~= 0) then o[#o + 1] = v; end
            end
            return o;
        end
        for _, upto in ipairs({ false, true }) do
            local u = usable(bag_rows(inv, 3));
            for _, v in ipairs(usable(bag_rows(inv, 0, upto))) do u[#u + 1] = v; end
            if (#u == count) then rows, title, bag = u, 'Usable items', 0; break; end
        end
    end
    cache.count, cache.t, cache.rows, cache.title, cache.bag = count, now, rows, rows and title or first or 0, bag;
    return cache.rows, cache.title;
end

local function give_back(id)
    if (hidden[id]) then
        pcall(U.game_windows_vis, { [id] = true }, 1);
        pcall(U.game_windows_cursor, { [id] = true }, 1);
        hidden[id] = nil;
    end
end

local function gil_n()
    local g = 0;
    pcall(function () g = AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(0, 0).Count or 0; end);   -- slot 0 holds gil
    return g;
end
local function with_tax(p) return p + math.floor(p * baz.tax / 10000); end   -- (XiPackets: TaxRate 100 = 1%)
local function gil(n)   -- n (your gil when left out) as 1,234,567
    local t = tostring(n or gil_n());
    while true do local n; t, n = t:gsub('^(%d+)(%d%d%d)', '%1,%2'); if (n == 0) then break; end end
    return t;
end

-- The game's item description box, while meeb Inventory shows the lit item's own (dev 12-17 shot: "Flask of
-- panacea" above the chat log). Its id is taken from the shop probe (iteminfo: the item's description there); not
-- probed in Items.
local INV_HIDE = { ['iteminfo'] = true };
local inv_extra = false;
local function inv_extras(on)
    if (on) then pcall(U.game_windows_vis, INV_HIDE, 0);
    elseif (inv_extra) then pcall(U.game_windows_vis, INV_HIDE, 1); end
    inv_extra = on;
end

-- The game's own row order for the item list. Dev 12-17 on 1512: the game's Items list (Sort: Auto) showed Panacea,
-- Echo Drops, Holy Water, Remedy, Remedy, Icarus Wing, ... while meeb's rows (bag slot order) began Lustreless Hide,
-- and the game's selected item was Panacea at slot 38: the game lists the bag sorted, not by slot. Its sort rule isn't
-- documented, and its order wasn't found in the list's memory (1509's search), so meeb builds two orders, by item id
-- (ties by slot) and by slot, and uses the one whose row under the game's cursor is the game's selected item
-- (IInventory GetSelectedItemId). By item id comes first; the lit-row check below still gives the game's window back
-- when neither matches.
-- The game's Items list (Sort: Auto) is neither slot nor item id order (dev 12-17 on 1515). Ashita's IItem notes
-- ResourceId as "mainly used for AH sorting", so that order is tried first, then item id, then slot; the one whose
-- row under the game's cursor is the game's selected item is kept. The safety check below still gives the game's
-- window back when none matches.
local function rid(id)
    local r = AshitaCore:GetResourceManager():GetItemById(id or 0);
    return (r ~= nil and r.ResourceId) or 65535;
end
local function sorted_by(rows, key)
    local r, k = {}, {};
    for i, v in ipairs(rows) do r[i] = v; k[v] = key(v); end
    table.sort(r, function (a, b)
        if (k[a] ~= k[b]) then return k[a] < k[b]; end
        if (a.id ~= b.id) then return a.id < b.id; end
        return (a.slot or 0) < (b.slot or 0);
    end);
    return r;
end
local ORDERS = {
    function (rows) return sorted_by(rows, function (v) return rid(v.id); end); end,   -- resource id
    function (rows) return sorted_by(rows, function (v) return v.id; end); end,        -- item id
    function (rows) return rows; end,                                                  -- bag slot
};
-- per list: Items ('inventor') and a storage bag's list ('bank    ', dev 12-20: the game showed Mog Case sorted, Wind
-- Crystal, Wind Cluster, Lightning Cluster, Antacid... while meeb showed it in slot order)
local use_order_of = {};
-- Two or more stacks of one item (dev 12-24: Old Identification Card x99 and x82, meeb's order wasn't the game's): the
-- sorts above can't tell them apart, and the game's rule for them isn't known, so it isn't guessed. Each time the game
-- lights one, its slot (GetSelectedItemIndex) is kept with the row it sits on; within a run of one item, stacks seen
-- go back on their rows and the rest fill the others in slot order. Forgotten when the list closes.
local tiepos = {};   -- tiepos[list id][bag * 1000 + slot] = the game's row it was lit on
local function fix_ties(r, row, id, sel)
    local okx, sx = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetSelectedItemIndex(); end);
    local tp = tiepos[id];
    if (okx and sx ~= nil and sx > 0 and row ~= nil and r[row] ~= nil and r[row].id == sel) then
        -- the lit stack: the one row of this item whose slot is the game's selected one
        local hit = nil;
        for _, v in ipairs(r) do
            if (v.id == sel and v.slot == sx) then if (hit ~= nil) then hit = false; break; end hit = v; end
        end
        if (hit) then
            if (tp == nil) then tp = {}; tiepos[id] = tp; end
            local k = (hit.bag or 0) * 1000 + hit.slot;
            for kk, p in pairs(tp) do if (p == row and kk ~= k) then tp[kk] = nil; end end
            tp[k] = row;
        end
    end
    if (tp == nil or next(tp) == nil) then return r; end
    local i = 1;
    while (i <= #r) do
        local j = i;
        while (j < #r and r[j + 1].id == r[i].id and r[j + 1].bag == r[i].bag) do j = j + 1; end
        if (j > i) then
            local run, placed, free = {}, {}, {};
            for k = i, j do run[#run + 1] = r[k]; end
            for _, v in ipairs(run) do
                local p = tp[(v.bag or 0) * 1000 + (v.slot or 0)];
                if (p ~= nil and p >= i and p <= j and placed[p] == nil) then placed[p] = v; else free[#free + 1] = v; end
            end
            if (next(placed) ~= nil) then
                table.sort(free, function (a, b) return (a.slot or 0) < (b.slot or 0); end);
                local f = 1;
                for k = i, j do
                    if (placed[k] ~= nil) then r[k] = placed[k]; else r[k] = free[f]; f = f + 1; end
                end
            end
        end
        i = j + 1;
    end
    return r;
end
-- The game's own order, read from the list itself (dev 12-25: a box used up moved the rows, none of the three sorts above fit,
-- and the game's window came back). The auction, synthesis, blacklist, Monstrosity and Remodel lists are the same kind of
-- window (ui.lua game_window_list) and keep their rows at the list object's +0x38, 0x54 bytes each (aucwin.lua, from the
-- dev's probes 12-25), with the item's id in +0x28. NOT SEEN YET for Items or a storage bag, so nothing is taken on trust:
-- the ids read must be the bag's own items, every one, no more and no less. The slot, for two stacks of one item, is looked
-- for in the same rows and counts only when it fits every row. Else the sorts above are used, as before.
local ROW = 0x54;
local ID_AT = { 0x28, 0x2C, 0x48 };
local where = {};    -- where[list id] = { id = offset, slot = function or false, at = offset }: what fitted last
local function slot_u16(a) return ashita.memory.read_uint16(a); end
local function slot_low(a) return bit.band(ashita.memory.read_uint16(a), 0xFF); end
-- a pointer to the game's item record (Ashita sdk ffxi/inventory.h item_t: Id u16, Index u16)
local function slot_rec(a, id)
    local p = ashita.memory.read_uint32(a);
    if (p % 4 ~= 0 or require('modules/winprobe').readable(p, 4) < 4 or ashita.memory.read_uint16(p) ~= id) then return nil; end
    return ashita.memory.read_uint16(p + 2);
end
local function read_order(rows, id)
    local n = #rows;
    local win = U.game_window_addr(id);
    if (win == nil or n == 0 or n > 400) then return nil; end
    local WP = require('modules/winprobe');
    local rd32 = ashita.memory.read_uint32;
    if (WP.readable(win, 0x10) < 0x10) then return nil; end
    local mp = rd32(win + 0x0C);
    if (WP.readable(mp, 0x3C) < 0x3C) then return nil; end
    local at = rd32(mp + 0x38);
    if (at == 0 or WP.readable(at, n * ROW) < n * ROW) then return nil; end
    local function ids_at(o)
        local left, t = {}, {};
        for _, v in ipairs(rows) do left[v.id] = (left[v.id] or 0) + 1; end
        for i = 1, n do
            local v = rd32(at + (i - 1) * ROW + o);
            if ((left[v] or 0) == 0) then return nil; end
            left[v] = left[v] - 1;
            t[i] = v;
        end
        return t;
    end
    local w = where[id] or {};
    local ids, ido = w.id and ids_at(w.id) or nil, w.id;
    for _, o in ipairs(ids and {} or ID_AT) do ids = ids_at(o); if (ids ~= nil) then ido = o; break; end end
    if (ids == nil) then return nil; end
    local function place(o, get)
        local free, r = {}, {};
        for _, v in ipairs(rows) do
            local k = v.id * 256 + (v.slot or 0);
            free[k] = free[k] or {};
            table.insert(free[k], v);
        end
        for i = 1, n do
            local s = get(at + (i - 1) * ROW + o, ids[i]);
            local f = (s ~= nil and s < 256) and free[ids[i] * 256 + s] or nil;
            if (f == nil or f[1] == nil) then return nil; end
            r[i] = table.remove(f, 1);
        end
        return r;
    end
    if (w.slot and w.id == ido) then
        local r = place(w.at, w.slot);
        if (r ~= nil) then return r, true; end
    end
    where[id] = { id = ido, slot = false };
    if (w.slot ~= false or w.id ~= ido) then   -- (looked for once an opening)
        for _, get in ipairs({ slot_u16, slot_low, slot_rec }) do
            for o = 0, ROW - 4, (get == slot_rec) and 4 or 2 do
                if (o < 0x08 or o >= 0x28) then   -- (0x08 on: eight colours)
                    local r = place(o, get);
                    if (r ~= nil) then where[id] = { id = ido, slot = get, at = o }; return r, true; end
                end
            end
        end
    end
    -- the ids alone: right for every item but two stacks of one, which go in slot order (fix_ties puts them right as seen)
    local by, r = {}, {};
    for _, v in ipairs(rows) do by[v.id] = by[v.id] or {}; table.insert(by[v.id], v); end
    for _, l in pairs(by) do table.sort(l, function (a, b) return (a.slot or 0) < (b.slot or 0); end); end
    for i = 1, n do r[i] = table.remove(by[ids[i]], 1); end
    return r, false;
end
M.read_order = read_order;
local read_last = {};
-- rows in the game's order, and whether that was read from the game (else one of the sorts above)
local function ordered_rows(rows, row, id)
    id = id or 'inventor';
    local was = read_last[id];   -- (ten reads a second while the bag's rows are the same table)
    local okg, g, whole = true, nil, nil;
    if (was ~= nil and was.rows == rows and os.clock() - was.t < 0.1) then g, whole = was.g, was.whole;
    else
        okg, g, whole = pcall(read_order, rows, id);
        read_last[id] = (okg and g ~= nil) and { rows = rows, t = os.clock(), g = g, whole = whole } or nil;
    end
    if (okg and g ~= nil) then
        if (whole) then return g, true; end
        local oks, s = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetSelectedItemId(); end);
        return fix_ties(g, row, id, oks and s or nil), true;
    end
    local use_order = use_order_of[id] or 1;
    -- Temporary Items stay on top in their own order; only Inventory's part is sorted
    local tmp, rest = {}, {};
    for _, v in ipairs(rows) do if (v.tmp) then tmp[#tmp + 1] = v; else rest[#rest + 1] = v; end end
    local function by(n)
        local r = ORDERS[n](rest);
        if (#tmp == 0) then return r; end
        local o = {};
        for _, v in ipairs(tmp) do o[#o + 1] = v; end
        for _, v in ipairs(r) do o[#o + 1] = v; end
        return o;
    end
    local okv, sel = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetSelectedItemId(); end);
    local okf, f = pcall(U.focus_id);
    if (okf and f ~= '' and f ~= id) then okv = false; end   -- another list's item (inv_matches)
    local okt, nt = pcall(U.game_windows, TRADE_WINS, trade_out, false, true);
    if (okt and (nt or 0) > 0) then okv = false; end   -- trading: the selected item is stale (inv_matches)
    if (okv and sel ~= nil and sel ~= 0 and sel ~= 65535 and row ~= nil) then
        for i = 0, #ORDERS - 1 do
            local n = (use_order - 1 + i) % #ORDERS + 1;
            local r = by(n);
            if (r[row] ~= nil and r[row].id == sel) then use_order_of[id] = n; return fix_ties(r, row, id, sel); end
        end
    end
    return fix_ties(by(use_order), nil, id, nil);
end
-- What the game has lit in a bazaar: the item in its own item box (npcitem.lua reads it, hidden too), else its selected
-- item, whose slot can tell two stacks apart.
local function baz_lit()
    local okn, NI = pcall(require, 'modules/npcitem');
    local res = okn and NI.read() or nil;
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local oks, sel = pcall(function () return inv:GetSelectedItemId(); end);
    local okx, sx = pcall(function () return inv:GetSelectedItemIndex(); end);
    if (not oks or sel == 0 or sel == 65535) then sel = nil; end
    if (res ~= nil) then return res.Id, (sel == res.Id and okx) and sx or nil; end
    return sel, (sel ~= nil and okx) and sx or nil;
end
-- The bazaar's rows, nil unless there are as many as the game shows. Their order isn't known for sure: as they came, by
-- index, as the auction house sorts, by item id; the one whose row under the game's cursor is the lit item is used.
baz_rows = function (count)
    if (baz.made ~= baz.gen) then
        local l = {};
        for _, r in pairs(baz.at) do l[#l + 1] = r; end
        table.sort(l, function (a, b) return a.seq < b.seq; end);
        baz.lists = { l, sorted_by(l, function (v) return v.slot; end), sorted_by(l, function (v) return rid(v.id); end),
            sorted_by(l, function (v) return v.id; end) };
        for _, x in ipairs(baz.lists) do x.baz = true; end
        baz.made = baz.gen;
    end
    if (#baz.lists[1] ~= count) then return nil; end
    local okf, f = pcall(U.focus_id);
    local okr, row = pcall(U.game_window_row, 'shop    ');
    if (okf and f == 'shop    ' and okr and row ~= nil) then
        local sel = baz_lit();
        for i = 0, #baz.lists - 1 do
            local n = (baz.order - 1 + i) % #baz.lists + 1;
            local r = baz.lists[n][row];
            if (sel ~= nil and r ~= nil and r.id == sel) then baz.order = n; break; end
        end
    end
    return baz.lists[baz.order];
end
-- two stacks of the lit item that differ in price or number, and no slot to tell which one is lit
local function baz_unsure(rows, r, sx)
    if (sx ~= nil and sx == r.slot) then return false; end
    for _, v in ipairs(rows) do
        if (v.id == r.id and (v.price ~= r.price or v.n ~= r.n)) then return true; end
    end
    return false;
end
-- the first rows in resource id order, for the chat line when no order matches
local function rid_preview(rows)
    local r, t = ORDERS[1](rows), {};
    for i = 1, math.min(8, #r) do
        local res = AshitaCore:GetResourceManager():GetItemById(r[i].id);
        t[#t + 1] = ('%s (%s)'):format((res and res.Name and res.Name[1]) or tostring(r[i].id), tostring(rid(r[i].id)));
    end
    return table.concat(t, ', ');
end

-- Is meeb Inventory's lit row the game's own item? The game's selected item (Ashita IInventory GetSelectedItemId,
-- "the selected item id") against the item on meeb's lit row. Dev 12-17: meeb lit Kindred's Seal / Lustreless Hide
-- while the game's box showed Piece of void torsowear: COR / Flask of panacea. On a mismatch held 0.3 s the game's
-- window stays for the rest of that open, and both are named once in chat (Enter acts on the game's item, so meeb must
-- not show another). An id of 0 or 65535 (nothing selected) is no mismatch.
local function item_name(i)
    local r = AshitaCore:GetResourceManager():GetItemById(i or 0);
    return (r ~= nil and r.Name ~= nil and r.Name[1]) or tostring(i);
end
-- The lit row is the item the game will act on (dev 12-25: a trade took the x82 stack while meeb lit the x99, and the
-- shop's lists didn't line up), checked on every meeb list while it has the keys: the game's selected item
-- (GetSelectedItemId) must be the lit row's item, and where the list holds two stacks of it, the game's selected slot
-- (GetSelectedItemIndex) must be the lit row's slot. A shop list must have a readable selected item. On a mismatch held
-- 0.3 s the game's window comes back for the rest of that open; both are named once in chat.
-- 'read': the rows came from the game's own list. Then a mismatch isn't kept for the rest of that open: the game's item and the
-- lit row agreeing again for 0.3 s brings meeb's list back.
local bad, bad_t, fit_t = {}, {}, {};
local inv_told = {};
local function inv_matches(rows, row, lid, read)
    lid = lid or 'inventor';
    if (bad[lid] and not read) then return false; end
    -- the game's selected item is the focused list's: with a Moogle bag's list in focus beside Inventory it is that
    -- bag's item (dev 12-18 in Mog Safe), so a list is checked while it has the keys
    local okf, f = pcall(U.focus_id);
    if (okf and f ~= '' and f ~= lid) then bad_t[lid] = nil; return not bad[lid]; end
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local oks, sel = pcall(function () return inv:GetSelectedItemId(); end);
    local okx, sx = pcall(function () return inv:GetSelectedItemIndex(); end);
    sel = oks and sel or nil;
    sx = okx and sx or nil;
    if (rows.baz) then sel, sx = baz_lit(); end
    local r = row and rows[row] or nil;
    local ok;
    if (sel == nil or sel == 0 or sel == 65535 or r == nil) then
        ok = not SHOP[lid];   -- nothing selected: a bag list is fine (empty / closing); a shop list can't be checked
    elseif (r.id ~= sel) then
        ok = false;
    elseif (rows.baz) then
        ok = not baz_unsure(rows, r, sx);
    else
        ok = true;
        for i, v in ipairs(rows) do
            if (i ~= row and v.id == sel) then ok = (sx ~= nil and r.slot ~= nil and r.slot == sx); break; end
        end
    end
    local now = os.clock();
    if (bad[lid]) then
        if (not ok) then fit_t[lid] = nil; return false; end
        fit_t[lid] = fit_t[lid] or now;
        if (now - fit_t[lid] < 0.3) then return false; end
        bad[lid], fit_t[lid] = nil, nil;
    end
    if (ok) then bad_t[lid] = nil; return true; end
    if (bad_t[lid] == nil) then bad_t[lid] = now; end
    if (now - bad_t[lid] < 0.3) then return true; end
    bad[lid] = true;
    local k = ('%s:%s:%s:%s'):format(lid, tostring(sel), tostring(sx), r and tostring(r.id) .. '@' .. tostring(r.slot) or '-');
    if (rows.baz) then k = 'bazaar'; end   -- (once a session)
    if (not inv_told[k]) then
        inv_told[k] = true;
        print(('[MeebUI] meeb %s: the game\'s item is %s (slot %s), MeebUI\'s lit row %s is %s (slot %s); the game\'s window stays.')
            :format(rows.baz and 'Bazaar' or 'Items', (sel and sel ~= 0 and sel ~= 65535) and item_name(sel) or 'none', tostring(sx), tostring(row),
                r and item_name(r.id) or '-', r and tostring(r.slot) or '-'));
    end
    return false;
end

-- A bazaar's gear with data of its own (augments, a signature, charges): only the game's item box shows those, so it
-- stays, beside meeb's list (right of it, or at the nearest clear place). Its place is put back when it isn't needed.
local MONEY, own_box = { ['money   '] = true }, { on = false, win = nil, x = nil, y = nil };
local function own_box_back()
    if (own_box.win ~= nil and own_box.x ~= nil) then
        pcall(U.game_window_move, own_box.win, own_box.x, own_box.y);   -- (closed too; it does nothing once the game freed it)
    end
    own_box.win, own_box.x, own_box.y, own_box.key = nil, nil, nil, nil;
end
local function own_box_place(r)   -- r: meeb's list as drawn { x, y, w, h }
    local okw, win = pcall(U.game_window_addr, 'iteminfo');
    if (not okw or win == nil or r == nil) then return; end
    local okr, rw, rh = pcall(U.game_ref);
    local d = imgui.GetIO().DisplaySize;
    if (not okr or (rw or 0) <= 0 or (rh or 0) <= 0 or d.x <= 0 or d.y <= 0) then return; end
    local okf, ok2, l, t, rt, b = pcall(U.game_window_frame, win);
    local okp, x, y = pcall(U.game_window_pos, win);
    if (not okf or not ok2 or l == nil or rt <= l or b <= t or not okp or x == nil) then return; end
    if (own_box.win ~= win) then own_box.win, own_box.x, own_box.y, own_box.key = win, x, y, nil; end
    local w, h = (rt - l) * d.x / rw, (b - t) * d.y / rh;
    local key = ('%d,%d,%d,%d,%d'):format(r[1] + r[3], r[2], w, h, snap.gen());
    if (own_box.key ~= key) then
        own_box.key, own_box.px, own_box.py = key, snap.free(r[1] + r[3] + theme.px(6), r[2], w, h);
    end
    local tl, tt = math.floor(own_box.px * rw / d.x), math.floor(own_box.py * rh / d.y);
    if (l ~= tl or t ~= tt) then pcall(U.game_window_move, win, x + (tl - l), y + (tt - t)); end
end
local function shop_extras(on, box)   -- box: meeb's list's place while the game's item box stays beside it
    if (on and box ~= nil) then
        if (own_box.on ~= true) then own_box.on = true; pcall(U.game_windows_vis, SHOP_HIDE, 1); end
        pcall(U.game_windows_vis, MONEY, 0);
        pcall(U.help_bar, 'shop', true);
        own_box_place(box);
        shop_extra = true;
        return;
    end
    if (own_box.on) then own_box.on = false; own_box_back(); end
    if (on) then
        pcall(U.game_windows_vis, SHOP_HIDE, 0);   -- each frame: they may open after the list
        pcall(U.help_bar, 'shop', true);
    elseif (shop_extra) then
        pcall(U.game_windows_vis, SHOP_HIDE, 1);
        pcall(U.help_bar, 'shop', false);
    end
    shop_extra = on;
end

-- meeb's Buy / Sell box at meeb Shop's spot (its saved place, else the game's shop list spot, 16,48 of the frame)
local function draw_buysell(row)
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.shopl_x), tonumber(cfg.shopl_y);
    if (ex == nil or ey == nil) then
        local rw, rh = U.game_ref();
        if (rw == nil or rw <= 0 or rh == nil or rh <= 0) then rw, rh = d.x, d.y; end
        ex, ey = math.floor(16 * d.x / rw), math.floor(48 * d.y / rh);
    end
    snap.spot(ex, ey);
    snap.pre('shopmain', false);
    local fp = theme.font_push((tonumber(cfg.items_fs) or 100) / 100);
    if (imgui.Begin('##meebui_shopmain', P_OPEN, FLAGS)) then
        snap.post('shopmain', false);
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title(('Shop   %s gil'):format(gil()));
        local w = theme.px(160);
        for n, nm in ipairs({ 'Buy', 'Sell' }) do
            ML.sel_push();
            ML.lit(row == n, false, w);
            ML.selectable(nm .. '##shopmain' .. n, row == n, 0, { w, 0 });
            ML.sel_pop();
        end
    end
    imgui.End();
    theme.font_pop(fp);
end

-- The game's count box ('itemctrl', "Set the number of items": moving a stack between bags, buying at a shop or bazaar;
-- dev's probe 12-18 at 16,240 to 128,296) opens under meeb's lists, where it can't be seen or used. While it is open it
-- stands under the lowest meeb list drawn this moment, at their left edge, with the game's own move, or at the nearest place
-- no MeebUI window covers: they all draw over it (dev 12-27: a list sits right above meebChat). Its question after that
-- (Yes / No) is moved the same way when a list would cover it and meeb's own Yes / No isn't up in its place.
-- Looked at every frame: the game puts the box back at its own place each time it opens (dev 12-28: moved for the first
-- count only, so the next one was under the bazaar's list).
local drawn = {};          -- key -> { x, y, w, h, clock } of meeb's lists as drawn
M.drawn = drawn;           -- (boxwin.lua places its panels right of them)
local TITLE = 24;          -- the game's title over a box's frame, in the game's own pixels
local placed_g = {};       -- window id -> { win, hx, hy: its own place, key, x, y: the clear place found (px) }
local function place_one(id, only_if_covered)
    local okw, win = pcall(U.game_window_addr, id);
    if (not okw or win == nil) then placed_g[id] = nil; return; end
    local s = placed_g[id];
    if (s ~= nil and s.win ~= win) then s = nil; placed_g[id] = nil; end
    local now, left, bottom = os.clock(), nil, nil;
    for _, r in pairs(drawn) do
        if (now - r[5] < 0.2) then
            left = (left == nil) and r[1] or math.min(left, r[1]);
            bottom = (bottom == nil) and (r[2] + r[4]) or math.max(bottom, r[2] + r[4]);
        end
    end
    if (left == nil) then
        -- no meeb list now (closed, or the game's list came back mid-open: dev 12-25, an empty box stayed beside the
        -- game's list): the window goes back to its own place
        if (s ~= nil) then pcall(U.game_window_move, win, s.hx, s.hy); placed_g[id] = nil; end
        return;
    end
    local okr, rw, rh = pcall(U.game_ref);
    local d = imgui.GetIO().DisplaySize;
    if (not okr or rw == nil or rw <= 0 or rh == nil or rh <= 0 or d.x <= 0 or d.y <= 0) then return; end
    local okf, ok2, l, t, r, b = pcall(U.game_window_frame, win);
    local okp, x, y = pcall(U.game_window_pos, win);
    if (not okf or not ok2 or l == nil or not okp or x == nil) then return; end
    local kx, ky = d.x / rw, d.y / rh;
    local w, h, th = math.max(0, (r - l) * kx), math.max(0, (b - t) * ky), TITLE * ky;
    if (s == nil) then
        if (only_if_covered) then
            local bx, by, hit = l * kx, t * ky - th, false;
            for _, o in pairs(drawn) do
                if (now - o[5] < 0.2 and bx < o[1] + o[3] and o[1] < bx + w and by < o[2] + o[4] and o[2] < by + h + th) then hit = true; end
            end
            if (not hit) then return; end
        end
        s = { win = win, hx = x, hy = y };
        placed_g[id] = s;
    end
    local key = ('%d,%d,%d,%d,%d'):format(left, bottom, w, h, snap.gen());
    if (s.key ~= key) then
        local px, py = left, bottom + theme.px(4);
        if (w > 0 and h > 0) then px, py = snap.free(px, py, w, h + th); end
        s.key, s.x, s.y = key, px, py + th;
    end
    local tl, tt = math.floor(s.x / kx), math.floor(s.y / ky + 0.5);
    if (l ~= tl or t ~= tt) then pcall(U.game_window_move, win, x + (tl - l), y + (tt - t)); end
end
local ASK = { 'comyn   ', 'shopbuy ', 'shopsell' };
local function place_count()
    place_one('itemctrl', false);
    if (cfg.yesno_replace ~= true) then for _, id in ipairs(ASK) do place_one(id, true); end end
end

local NO_GIL, PRICE = { 0.95, 0.45, 0.40, 1 }, { 0.86, 0.84, 0.78, 1 };
-- how many of an item are in Inventory
local function carried(id)
    local n = 0;
    pcall(function ()
        for _, v in ipairs(bag_rows(AshitaCore:GetMemoryManager():GetInventory(), 0, true)) do if (v.id == id) then n = n + v.n; end end
    end);
    return n;
end
-- A click on a row: the game's cursor goes there first, and Ok is pressed only once the game's selected item is the one
-- clicked (its slot too with two stacks of it). Only the lit row is checked against the game (inv_matches); the order of
-- the others is a guess, so cursor and Ok together could open another item than the one clicked. The game's item is
-- another one: no Ok, and inv_matches takes it from there. Another stack of the same item: on to the row that stack is
-- on by now (fix_ties). The cursor went to another row and the selected item didn't change at all: Ok after
-- CLICK_S, as before.
local CLICK_S = 0.2;   -- (under inv_matches' 0.3 s)
local click_at = nil;  -- { id, n, item, slot, was, was_slot, there, t, hops }; there: the cursor was on that row already
local function selected()
    local ok, i, x = pcall(function ()
        local inv = AshitaCore:GetMemoryManager():GetInventory();
        return inv:GetSelectedItemId(), inv:GetSelectedItemIndex();
    end);
    if (ok) then return i, x; end
    return nil, nil;
end
local function click(id, n, e, row, hops)
    local c = click_at;
    if (c ~= nil and c.id == id and c.n == n and os.clock() - c.t < CLICK_S) then return; end   -- (a double click: the first is on its way)
    local i, x = selected();
    local ok, moved_to = pcall(U.game_pick, id, n, nil, 'move');
    click_at = (ok and moved_to) and { id = id, n = n, item = e.id, slot = e.slot, was = i, was_slot = x, there = (row == n), t = os.clock(), hops = hops or 0 } or nil;
end
local function click_step(id, rows, row)   -- each frame the list is drawn
    local c = click_at;
    if (c == nil or c.id ~= id) then return; end
    local late = os.clock() - c.t;
    if (late > 1 or (row ~= c.n and late >= CLICK_S)) then click_at = nil; return; end   -- (the cursor went elsewhere)
    if (row ~= c.n) then return; end
    local i, x = selected();
    local two = false;
    for _, v in ipairs(rows) do if (v.id == c.item and v.slot ~= c.slot) then two = true; break; end end
    local same = (i == c.was and x == c.was_slot);   -- not c.there: still the row the cursor left (or it doesn't follow)
    local hit = i == c.item and (not two or x == c.slot);
    if ((hit and (c.there or not same)) or (same and not c.there and late >= CLICK_S)) then
        click_at = nil;
        pcall(U.game_pick, id, nil, nil, 'ok');
    elseif (not same) then
        click_at = nil;
        if (i ~= c.item or c.hops >= 4) then return; end
        for k, v in ipairs(rows) do
            if (k ~= c.n and v.id == c.item and v.slot == c.slot) then click(id, k, v, row, c.hops + 1); return; end
        end
    end
end
local anchor = {};   -- key -> { x, y, t }: a list's place, latched when it opened (no saved place)
local wardrobe_target = nil;   -- { full } while a wardrobe's list is open beside Inventory (this frame)
-- the list with the keys (this frame): the other one's lit row is dimmed. (Inventory beside a storage bag's list: snap.spot.)
local keys_in = nil;
-- Where Enter (or a click) sends the lit item, on a line under the list with the keys (dev 12-27: the help bar's hint
-- "should be meebified/in the submenu if anything"). The game's bar names the other list's bag there (seen in the dev's
-- shot; lenonk/vana-client docs/modlog/items.md, Storage views: Enter works on both sides, row help names the
-- destination). named: each list's title and when it was drawn; the other list keeps the line's room, so nothing jumps.
local named = {};
local function dest_line(key, lit_e, blocked)
    local o = named[(key == 'items') and 'bankl' or 'items'];
    if (key == 'shopl' or o == nil or os.clock() - o[2] > 0.25) then return; end
    if (not (keys_in == ((key == 'items') and 'inventor' or 'bank    ')) or lit_e == nil or blocked) then imgui.Text(' '); return; end
    ML.soft(('Enter: move to %s'):format(o[1]));
end
-- A shop's or bazaar's list: how wide its three columns are (name, how many, price; dev 12-28: "x3700,000g"), and the list
-- as wide as its longest row needs, 280 px at least. Worked out again when the rows, the font or its size change.
local cols = {};
local function list_w(id, rows)
    local w0 = theme.px(280);
    if (not SHOP[id] or rows.empty) then return w0; end
    local k = ('%d:%d:%d:%s:%d:%d'):format(#rows, baz.gen, imgui.GetFontSize() * 100, tostring(theme.face), (rows[1] or {}).id or 0, w0);
    if (cols.k ~= k or cols.rows ~= rows) then
        local nm, num, pr = 0, 0, 0;
        for _, e in ipairs(rows) do
            nm = math.max(nm, imgui.CalcTextSize((iname(e.id))) or 0);
            if (rows.baz and e.n > 1) then num = math.max(num, imgui.CalcTextSize('x' .. e.n) or 0); end
            pr = math.max(pr, imgui.CalcTextSize(gil(e.price or 0) .. 'g') or 0);
        end
        local st = imgui.GetStyle();
        local gap = theme.px(10);
        local icon = ML.icons_on() and (math.floor(imgui.GetFontSize() + 0.5) + theme.px(4)) or 0;
        cols.k, cols.rows, cols.num, cols.pr, cols.gap = k, rows, num, pr, gap;
        cols.w = math.ceil(icon + nm + ((num > 0) and (num + gap) or 0) + gap + pr + 2 * st.WindowPadding.x + (tonumber(st.ScrollbarSize) or theme.px(14)) + 2);
    end
    local d = imgui.GetIO().DisplaySize;
    return math.max(w0, math.min(cols.w, math.floor(d.x * 0.45)));
end
local function draw(id, rows, title, row, rect)
    local d = imgui.GetIO().DisplaySize;
    local key = SHOP[id] and 'shopl' or ((id == 'bank    ') and 'bankl' or 'items');
    local ex, ey = tonumber(cfg[key .. '_x']), tonumber(cfg[key .. '_y']);
    if (ex == nil or ey == nil) then
        -- no saved place: the game's window's place when the list opened, kept while it stays open (the game moves
        -- its bag list up and down with each item's description; dev 12-19 at a moogle, Mog Wardrobe)
        local now, a = os.clock(), anchor[key];
        if (a == nil or now - a.t > 0.5) then
            a = { x = math.floor(rect[1] * d.x), y = math.floor(rect[2] * d.y) };
            anchor[key] = a;
        end
        a.t = now;
        ex, ey = a.x, a.y;
        -- Inventory beside a bag's list that is up too (dev 12-27, a moogle's Mog Safe: meeb's lists are wider than the
        -- game's, so Inventory at the game's place covered half the Safe's rows and its description): right of it, the
        -- same top; left of it when the screen has no room on the right; kept on screen
        local b = drawn.bankl;
        if (key == 'items' and b ~= nil and now - b[5] < 0.25) then
            local iw = (drawn.items ~= nil and drawn.items[3]) or theme.px(280);
            local gap = theme.px(8);
            if (b[1] + b[3] + gap + iw <= d.x) then ex = b[1] + b[3] + gap;
            elseif (b[1] - gap - iw >= 0) then ex = b[1] - gap - iw;
            else ex = math.max(0, d.x - iw); end
            ey = b[2];
        end
    end
    local w = list_w(id, rows);
    snap.spot(ex, ey);
    snap.raise(key);
    snap.pre(key, true);
    local dim = (id == 'inventor' and keys_in == 'bank    ') or (id == 'bank    ' and keys_in == 'inventor');
    local fp = theme.font_push((tonumber(cfg.items_fs) or 100) / 100);
    if (imgui.Begin('##meebui_' .. key, P_OPEN, FLAGS)) then
        snap.post(key, snap.all);
        snap.grab(key);
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging(key)) then
            if (wx ~= cfg[key .. '_x'] or wy ~= cfg[key .. '_y']) then cfg[key .. '_x'], cfg[key .. '_y'], moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        drawn[key] = { wx, wy, ww, wh, os.clock() };
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd', nil, 0.8);   -- meeb Commands' look
        if (rows.baz) then
            ML.title(('Bazaar  (%d)   %s gil'):format(#rows, gil()));
            if (baz.tax > 0) then ML.soft(('Tax here: %g%%'):format(baz.tax / 100)); end
        elseif (SHOP[id] and title == 'Shop') then ML.title(('%s  (%d)   %s gil'):format(title, #rows, gil()));
        elseif (rows.empty) then
            local okm, mx = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetContainerCountMax(rows.bag); end);
            ML.title((rows.bag ~= nil and okm and (mx or 0) > 0) and ('%s  0/%d'):format(title, mx) or title);
        elseif (SHOP[id] or title == 'Usable items') then ML.title(('%s  (%d)'):format(title, #rows));
        else
            -- a bag's own items over its size, as the game shows it (dev 12-24 in Apollyon: "Inventory (83)" counted the
            -- temporary items too, the game said 80/80); temporary items apart. The rows themselves stay whole.
            local n, t, b = 0, 0, nil;
            for _, v in ipairs(rows) do
                if (v.tmp) then t = t + 1; else n = n + 1; b = b or v.bag; end
            end
            local okm, mx = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetContainerCountMax(b or 0); end);
            mx = okm and mx or 0;
            local txt = (mx > 0) and ('%s  %d/%d'):format(title, n, mx) or ('%s  (%d)'):format(title, n);
            if (t > 0) then txt = txt .. ('   +%d temporary'):format(t); end
            ML.title(txt);
        end
        ML.child_push();
        -- a shop's list is as tall as its rows (dev 12-25 shot: three items in a box for eleven); a long one scrolls
        local lh = theme.px(260);
        local mine = SHOP[id] and gil_n() or 0;
        if (SHOP[id]) then lh = math.min(lh, math.max(#rows, 3) * imgui.GetTextLineHeightWithSpacing() + 2 * imgui.GetStyle().WindowPadding.y); end
        if (rows.empty) then lh = 3 * imgui.GetTextLineHeightWithSpacing();
        else   -- whole rows only (dev 12-28: the last one showing was cut in half)
            -- (the space over and under the rows half a line gap, so no sliver of the next one shows either)
            local rh = imgui.GetTextLineHeightWithSpacing();
            lh = math.max(1, math.floor(lh / rh + 0.01)) * rh;
        end
        local st = imgui.GetStyle();
        imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { st.WindowPadding.x, math.floor(st.ItemSpacing.y / 2) });
        imgui.BeginChild('##gitems_list_' .. key, { w, lh }, BORDER);
        imgui.PopStyleVar(1);
        ML.child_pop();
        if (rows.empty) then imgui.TextDisabled('Nothing stored here.'); end
        local lit, lit_e, lit_no = nil, nil, false;
        local ix, cw = imgui.GetCursorPosX(), imgui.GetContentRegionAvail();   -- the rows' room beside the scroll bar
        for n, e in ipairs(rows) do
            local nm, res = iname(e.id);
            -- worn / bazaar pieces (and, beside an open wardrobe, inventory items that can't go in): dimmed with the
            -- reason, as the game greys them (dev 12-18)
            local block = (id == 'inventor') and to_wardrobe_block(e, res, wardrobe_target) or nil;
            local right = (e.stuck ~= nil and not SHOP[id]) and e.stuck or block or (e.bz and ((e.price or 0) > 0 and (tostring(e.price) .. 'g') or ''))
                or SHOP[id] and (gil(e.price or 0) .. 'g') or ((e.n or 1) > 1 and ('x' .. e.n) or '');
            local on = (row == n);
            if (on) then lit, lit_e, lit_no = res, e, e.stuck ~= nil or block ~= nil; end
            -- a click picks the row in the game's Items window, as Enter on it (ui.lua game_pick: rows on the page
            -- showing only); a shop's rows don't: buying stays on the game's own keys
            ML.sel_push();
            ML.lit(on, dim, w);
            local iw = ML.icon(nil, res);
            if (e.tmp) then imgui.PushStyleColor(ImGuiCol_Text, TEMP_COL);   -- Temporary Items in orange, as the game
            elseif (e.stuck ~= nil or block ~= nil) then imgui.PushStyleColor(ImGuiCol_Text, STUCK_COL); end
            -- the right column as wide as its text ('not gear' was cut to 'not g', dev 12-19)
            local rw = (right ~= '') and (imgui.CalcTextSize(right) + theme.px(6)) or 0;
            if (SHOP[id]) then rw = cols.pr + cols.gap + ((cols.num > 0) and (cols.num + cols.gap) or 0); end
            rw = math.max(rw, math.min(theme.px(60), cw - iw - (imgui.CalcTextSize(nm) or 0) - theme.px(6)));   -- (a long name takes the spare)
            local picked = ML.selectable(nm .. '##gitem_' .. n, on, 0, { cw - rw - iw, 0 }, e.stuck ~= nil or block ~= nil);
            if (e.tmp or e.stuck ~= nil or block ~= nil) then imgui.PopStyleColor(1); end
            ML.sel_pop();
            if (picked and not snap.all and not SHOP[id]) then click(id, n, e, row); end
            -- right click: the same menu as meeb Commands' items (use on me / target, description, meeb Bags)
            if (not SHOP[id] and id ~= 'bank    ' and res ~= nil) then
                local cm = package.loaded['modules/cmdmenu'];
                if (cm ~= nil and cm.item_menu ~= nil) then
                    local bg = (id == 'inventor' or not SHOP[id]) and (e.bag or cache.bag) or nil;
                    local it = (bg ~= nil and e.slot ~= nil) and AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(bg, e.slot) or nil;
                    pcall(cm.item_menu, { name = nm, n = e.n, res = res, bag = (it ~= nil and it.Id == e.id) and bg or nil,
                        slot = e.slot, count = e.n, flags = it and it.Flags or 0, id = e.id, where = 'items' }, 'it' .. n);
                end
            end
            if (right ~= '') then
                if (SHOP[id]) then   -- prices line up at the right; one you can't pay is red
                    if (rows.baz and e.n > 1) then
                        local num = 'x' .. e.n;
                        imgui.SameLine(ix + cw - cols.pr - cols.gap - (imgui.CalcTextSize(num) or 0));
                        imgui.TextColored(ML.ink(ML.SOFT), num);
                    end
                    imgui.SameLine(ix + cw - (imgui.CalcTextSize(right) or 0));
                    imgui.TextColored(ML.ink(((rows.baz and with_tax(e.price) or e.price or 0) > mine) and NO_GIL or PRICE), right);
                else
                    imgui.SameLine(ix + cw - rw + theme.px(6));
                    if (on) then imgui.TextColored(ML.ink(ML.SOFT), right); else imgui.TextDisabled(right); end
                end
            end
        end
        -- the lit row in view, near the middle, and the list always at a whole row
        if (not rows.empty and #rows > 0) then
            local rh, sy = imgui.GetTextLineHeightWithSpacing(), imgui.GetScrollY() or 0;
            local at = sy / rh;
            if (row ~= nil and row ~= last_row[key]) then at = row - 1 - math.floor(lh / rh / 2); end
            at = math.max(0, math.floor(at + 0.5)) * rh;
            if (math.abs(at - sy) > 0.5) then imgui.SetScrollY(at); end
        end
        last_row[key] = row;
        imgui.EndChild();
        local bw = package.loaded['modules/bagwin'];
        if (bw ~= nil and bw.drop_popup ~= nil) then pcall(bw.drop_popup, 'items'); end
        dest_line(key, lit_e, lit_no);
        named[key] = { title, os.clock() };
        -- the description's room: at least the name and 5 lines, and never shorter than the tallest one shown since
        -- the list opened, so the window doesn't jump up and down from item to item (dev 12-19)
        local dy0 = imgui.GetCursorPosY();
        local okn, NI = false, nil;
        if (SHOP[id]) then okn, NI = pcall(require, 'modules/npcitem'); end
        if (lit ~= nil and okn) then   -- a shop's item: icon, name, Rare / Ex, who can wear it, its text, how many you carry
            NI.body(lit, w);
            if (rows.baz) then baz.lit = lit_e; end
            if (rows.baz and lit_e.n > 1) then
                imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
                ML.soft(('%s gil each, all %d%s: %s gil'):format(gil(lit_e.price), lit_e.n, (baz.tax > 0) and ' with tax' or '', gil(with_tax(lit_e.price * lit_e.n))));
                imgui.PopTextWrapPos();
            end
            local have = carried(lit.Id);
            if (have > 0) then imgui.TextDisabled(('You carry %d'):format(have)); end
        elseif (lit ~= nil) then
            local okd, ew = pcall(require, 'modules/equipwin');
            local t = (okd and type(ew.desc) == 'function') and ew.desc(lit) or '';
            -- the game breaks its text for its own box's width; a break before a small letter is mid-sentence, so it
            -- joins and wraps to this box (dev 12-17 shot: Panacea's "techniques have / been used" broke twice)
            t = t:gsub('\n(%l)', ' %1');
            imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
            imgui.TextColored(GOLD, (lit.Name and lit.Name[1]) or '');
            -- slot, level and jobs, as meeb Shop's box (dev 12-26: "doesnt show jobs or augment stats")
            local okg, ni = pcall(require, 'modules/npcitem');
            if (okg) then ni.jobs_line(lit); end
            if (t ~= '') then imgui.Text(t); end
            -- augments, Path / Rank (MeebSwap reads them, as meeb Equipment; dev 12-21: Mpaca's Hose rank)
            local bg = (lit_e ~= nil and not SHOP[id]) and (lit_e.bag or cache.bag) or nil;
            if (okd and bg ~= nil and lit_e.slot ~= nil and (lit.Slots or 0) ~= 0 and type(ew.aug_at) == 'function') then
                local oka, a = pcall(ew.aug_at, bg, lit_e.slot);
                if (oka and a ~= nil) then imgui.TextColored({ 0.55, 0.75, 1, 1 }, a); end
            end
            imgui.PopTextWrapPos();
        end
        local now = os.clock();
        local dh = desc_h[key];
        if (dh == nil or now - dh.at > 1) then dh = { h = imgui.GetTextLineHeightWithSpacing() * (SHOP[id] and 4 or 6) }; desc_h[key] = dh; end
        dh.at = now;
        local used = imgui.GetCursorPosY() - dy0;
        if (used > dh.h) then dh.h = used; end
        local pad = dh.h - used - imgui.GetStyle().ItemSpacing.y;
        if (pad > 0 and not rows.empty) then imgui.Dummy({ 1, pad }); end
    end
    imgui.End();
    theme.font_pop(fp);
end

local function main_back()
    if (main_hidden) then
        pcall(U.game_windows_vis, SHOPMAIN, 1);
        pcall(U.game_windows_cursor, SHOPMAIN, 1);
        main_hidden = false;
    end
end

local render_lists;
function M.render()
    if (cfg == nil) then return; end
    if (cfg.items_replace ~= true) then
        for id in pairs(hidden) do give_back(id); end
        shop_extras(false);
        inv_extras(false);
        pcall(U.help_bar, 'bank', false);
        main_back();
        return;
    end
    render_lists();
    baz.box = nil;
    if (hidden['shop    '] and baz.lit ~= nil and baz.lit.extra and drawn.shopl ~= nil and os.clock() - drawn.shopl[5] < 0.1) then baz.box = drawn.shopl; end
    shop_extras(hidden['shop    '] == true, baz.box);
    inv_extras(hidden['inventor'] == true);
    pcall(U.help_bar, 'bank', hidden['bank    '] == true);   -- a storage bag's list: no help bar (dev 12-27)
    -- the Buy / Sell box: meeb while the game's is open; hidden, not drawn, while meeb Shop's list is up
    local okm, nm = pcall(U.game_windows, SHOPMAIN, out, false, true);
    if (okm and (nm or 0) > 0) then
        pcall(U.game_windows_vis, SHOPMAIN, 0);
        pcall(U.game_windows_cursor, SHOPMAIN, 0);
        main_hidden = true;
        if (not hidden['shop    ']) then
            local okr, row = pcall(U.game_window_row, 'shopmain');
            draw_buysell(okr and row or nil);
        end
    else
        main_back();
    end
end

render_lists = function ()
    baz.lit = nil;
    local okk, kf = pcall(U.focus_id);
    keys_in = okk and kf or nil;
    local okbo, nbo = pcall(U.game_windows, BANK_OUT, bank_out, false, true);
    -- the bag list just closed: its pick goes (a /wardrobeN typed while it was closed is kept until its list opens)
    if (okbo and nbo == 0 and bank_seen) then bank_pick = nil; end
    if (okbo) then bank_seen = (nbo > 0); end
    -- the lit bag is noted while the list of bags is open, as it can close before the bag's list opens; backed out of
    -- it, the note goes after a few seconds
    local lb = listed_bag();
    if (lb ~= nil) then bank_pick, pick_at = lb, os.clock();
    elseif (okbo and nbo == 0 and pick_at ~= nil and os.clock() - pick_at > 3) then bank_pick, pick_at = nil, nil; end
    -- the Equipment menu opens the item list too (modules/equipwin.lua hides it): not ours then
    local oke, ne = pcall(U.game_windows, EQUIP, out, false, true);
    local equip = oke and ne > 0;
    for _, id in ipairs(IDS) do
        if (id == 'inventor') then   -- (bank comes first in IDS: its pick is this frame's)
            wardrobe_target = nil;
            local c = bank_pick and BANK[bank_pick] or nil;
            if (hidden['bank    '] and c ~= nil and WARDROBE[c]) then
                local inv = AshitaCore:GetMemoryManager():GetInventory();
                local okb, r = pcall(bag_rows, inv, c, true);   -- (slots 1 .. size: a full 80 holds slot 80)
                local size = inv and (inv:GetContainerCountMax(c) or 0) or 0;
                wardrobe_target = { full = okb and size > 1 and #r >= size };
            end
        end
        -- trading (an NPC's or a player's trade window): the game's selected item there isn't the lit row's, so the
        -- lit row can't be checked: the game's own list (dev 12-25: a trade took the other stack of the same item)
        if (id == 'inventor') then
            local okt, nt = pcall(U.game_windows, TRADE_WINS, trade_out, false, true);
            if (okt and (nt or 0) > 0) then give_back(id); goto next_id; end
        end
        local ok, n = false, 0;
        if (not (equip and id == 'inventor')) then ok, n = pcall(U.game_windows, U.only(id), out, false, true); end   -- true: still open while hidden
        local okl, page, top, count = pcall(U.game_window_list, id);
        if (ok and n > 0 and okl and page ~= nil) then
            local rows, title = nil, 0;
            -- an empty list is no bag of ours: Synthesis' crystal list with no crystals matched an empty Wardrobe 8
            -- and hid the game's list (dev 12-17 on 1477)
            if ((count or 0) > 0) then rows, title = rows_for(id, count); end
            if (rows == nil and (count or 0) == 0 and id == 'bank    ') then   -- an empty bag: meeb's, saying so
                local nm, bag = empty_bag();
                pcall(U.game_windows_vis, { [id] = true }, 0);
                pcall(U.game_windows_cursor, { [id] = true }, 0);
                hidden[id] = true;
                mism[id], good[id] = nil, nil;
                draw(id, { empty = true, bag = bag }, nm, nil, { out[2], out[3] });
            elseif (rows == nil and (count or 0) == 0) then
                give_back(id);
            elseif (rows == nil and good[id] ~= nil and os.clock() - (mism[id] or os.clock()) < GRACE) then
                mism[id] = mism[id] or os.clock();
                local okr, row = pcall(U.game_window_row, id);
                pcall(U.game_windows_vis, { [id] = true }, 0);
                pcall(U.game_windows_cursor, { [id] = true }, 0);
                hidden[id] = true;
                draw(id, good[id].rows, good[id].title, okr and row or nil, { out[2], out[3] });
            elseif (rows == nil) then
                mism[id] = mism[id] or os.clock();
                if (os.clock() - mism[id] < GRACE) then give_back(id); goto next_id; end
                give_back(id);
                local k = ('%s:%d:%d'):format(id, count, title or 0);
                -- the shop window with no matching merchant list is Bazaar > Set Prices (the game fills it with your
                -- own items, no 0x03C; dev 12-17 on 1497 "... 30 rows, MeebUI found 0"): left to the game, no chat line
                if (SHOP[id]) then told[k] = true; end
                -- the counts go to chat only after /mui items why (dev 12-25: Mog House > Storage's list, 39 of 69
                -- items, is one MeebUI leaves to the game; those lines were noise there)
                if (not told[k] and M.why) then
                    told[k] = true;
                    local LIST_NAME = { ['inventor'] = 'Items', ['bank    '] = 'storage', ['shop    '] = 'shop' };
                    print(('[MeebUI] meeb Items: the game\'s %s list has %d rows, MeebUI found %d; the game\'s window stays.')
                        :format(LIST_NAME[id] or (id:gsub('%s+$', '')), count, title or 0));
                    -- which of meeb's rows the game may leave out (dev 12-18: one more row than the game's in a
                    -- wardrobe; the cause isn't known): the bag, its size, items with flags, the last item read
                    -- dev 12-19 in Apollyon: 92 rows, 77 found, so the temporary items were not counted: what bag 3
                    -- holds (each slot 0 .. size, so a slot outside the 1 .. size - 1 read shows) and its size
                    if (id == 'inventor') then
                        pcall(function ()
                            local inv = AshitaCore:GetMemoryManager():GetInventory();
                            local mx = inv:GetContainerCountMax(3) or 0;
                            local f, n = {}, 0;
                            for i = 0, math.max(mx, 81) do
                                local it = inv:GetContainerItem(3, i);
                                if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                                    n = n + 1;
                                    if (#f < 6) then f[#f + 1] = ('%s @%d'):format(item_name(it.Id), i); end
                                end
                            end
                            local m0, hi = inv:GetContainerCountMax(0) or 0, {};
                            for i = math.max(0, m0 - 2), 81 do
                                local it = inv:GetContainerItem(0, i);
                                if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then hi[#hi + 1] = ('%s @%d'):format(item_name(it.Id), i); end
                            end
                            local use = 0;
                            for _, b in ipairs({ 3, 0 }) do
                                for _, v in ipairs(bag_rows(inv, b, true)) do
                                    local r = AshitaCore:GetResourceManager():GetItemById(v.id);
                                    if (r ~= nil and bit.band(r.Flags or 0, 0x0200) ~= 0) then use = use + 1; end
                                end
                            end
                            print(('[MeebUI] meeb Items: Temporary Items size %d, %d items (%s); Inventory %d items, size %d; usable %d; at its end: %s')
                                :format(mx, n, table.concat(f, ', '), #bag_rows(inv, 0), m0, use, (#hi > 0) and table.concat(hi, ', ') or 'none'));
                        end);
                    end
                    if (id == 'bank    ' and bank_pick ~= nil and BANK[bank_pick] ~= nil) then
                        pcall(function ()
                            local inv = AshitaCore:GetMemoryManager():GetInventory();
                            local c = BANK[bank_pick];
                            local r = bag_rows(inv, c);
                            local f = {};
                            for _, v in ipairs(r) do
                                local it = inv:GetContainerItem(c, v.slot);
                                if (it ~= nil and (it.Flags or 0) ~= 0) then
                                    f[#f + 1] = ('%s (slot %d, flags %d)'):format(item_name(v.id), v.slot, it.Flags);
                                end
                            end
                            local last = r[#r];
                            print(('[MeebUI] meeb Items: %s, size %d; with flags: %s; last: %s (slot %d)'):format(BANK_NAME[bank_pick],
                                inv:GetContainerCountMax(c) or 0, (#f > 0) and table.concat(f, ', ') or 'none',
                                last and item_name(last.id) or '-', last and last.slot or 0));
                        end);
                    end
                end
            else
                local okr, row = pcall(U.game_window_row, id);
                row = okr and row or nil;
                local okm, same, read = true, true, false;
                if (id == 'inventor' and rows == cache.rows) then rows, read = ordered_rows(rows, row);
                elseif (id == 'bank    ') then rows, read = ordered_rows(rows, row, id); end
                -- an item used or gained reaches the bag a moment before the game's list (or after): the last rows stay
                if (read) then lag[id] = nil;
                elseif (where[id] ~= nil and good[id] ~= nil) then
                    lag[id] = lag[id] or os.clock();
                    if (os.clock() - lag[id] < GRACE) then cache.count = -1; end   -- (the bag is read again each frame)
                end
                if (lag[id] ~= nil and os.clock() - lag[id] < GRACE and not bad[id]) then
                    pcall(U.game_windows_vis, { [id] = true }, 0);
                    pcall(U.game_windows_cursor, { [id] = true }, 0);
                    hidden[id] = true;
                    draw(id, good[id].rows, good[id].title, row, { out[2], out[3] });
                    goto next_id;
                end
                okm, same = pcall(inv_matches, rows, row, id, read);   -- every list: the lit row is the game's item
                if (not okm or not same) then
                    give_back(id);
                else
                    pcall(U.game_windows_vis, { [id] = true }, 0);
                    pcall(U.game_windows_cursor, { [id] = true }, 0);
                    hidden[id] = true;
                    mism[id], good[id] = nil, { rows = rows, title = title };
                    click_step(id, rows, row);
                    draw(id, rows, title, row, { out[2], out[3] });   -- (a bag's list and Inventory both show)
                end
            end
        else
            give_back(id);
            mism[id], good[id] = nil, nil;
            bad[id], bad_t[id], fit_t[id] = nil, nil, nil;   -- closed: the next open checks again
            where[id], lag[id] = nil, nil;
            tiepos[id] = nil;   -- (stacks may have moved before it opens again)
        end
        ::next_id::
    end
    pcall(place_count);
end

local function baz_clear(on)
    for k in pairs(baz.at) do baz.at[k] = nil; end
    baz.on, baz.gen, baz.seen, baz.tax, baz.order = on, baz.gen + 1, 0, 0, 1;
end
-- 0x105 out: a bazaar asked for; 0x104: left (XiPackets GP_CLI_BAZAAR_LIST / _EXIT)
function M.packet_out(e)
    if (e.id == 0x105) then baz_clear(true); elseif (e.id == 0x104) then baz_clear(false); end
end
-- 0x105: one item of the bazaar, sent again when its number changes; none left: gone from the list
local function baz_item(d)
    if (d == nil or #d < 0x11) then return; end
    local price, n = struct.unpack('I', d, 0x04 + 1), struct.unpack('I', d, 0x08 + 1);
    local tax, id, ix = struct.unpack('H', d, 0x0C + 1), struct.unpack('H', d, 0x0E + 1), struct.unpack('B', d, 0x10 + 1);
    baz.on, baz.gen = true, baz.gen + 1;
    if (id == 0 or id == 65535 or n == 0 or price == 0) then baz.at[ix] = nil; return; end
    baz.tax = tax;
    local r = baz.at[ix];
    if (r == nil or r.id ~= id) then baz.seen = baz.seen + 1; r = { seq = baz.seen, slot = ix, id = id }; baz.at[ix] = r; end
    r.price, r.n = price, n;
    local res = rm():GetItemById(id);
    r.extra = res ~= nil and (res.Slots or 0) ~= 0 and d:sub(0x11 + 1, 0x11 + 24):find('[^%z]') ~= nil;
end
-- 0x03C: a shop's items (XiPackets GP_SERV_SHOP_LIST); a new list when its offset is 0. 0x105 / 0x107: a bazaar's item,
-- the bazaar closed. 0x00A: another zone
function M.packet_in(e)
    if (e.id == 0x105) then baz_item(e.data); return; end
    if (e.id == 0x107 or e.id == 0x00A) then baz_clear(false); return; end
    if (e.id ~= 0x03C) then return; end
    if (baz.on) then baz_clear(false); end
    local d = e.data;   -- each e.data read copies the packet: once
    if (d == nil or #d < 8) then return; end
    local base = struct.unpack('H', d, 0x04 + 1);
    if (base == 0) then for k in pairs(shop) do shop[k] = nil; end end
    local n = 0;
    while (0x08 + (n + 1) * 12 <= #d) do
        local o = 0x08 + n * 12;
        local price, item = struct.unpack('I', d, o + 1), struct.unpack('H', d, o + 4 + 1);
        if (item ~= 0) then shop[base + n + 1] = { id = item, price = price }; end
        n = n + 1;
    end
end

-- Unload or switched off: the game's windows show again.
function M.restore() for id in pairs(hidden) do give_back(id); end shop_extras(false); inv_extras(false); pcall(U.help_bar, 'bank', false); main_back(); end

function M.set_cfg(t) cfg = t; end

-- /mui items infoprobe [item id] (dev 12-24: buying a storage slip from a Porter Moogle left the game's item box
-- 'iteminfo' up with no meeb list round it, so no item is known to show in its place). Read only: looks through the
-- box (its window and control, and one pointer step from each) for where the item's id is kept, so meeb can show the
-- box's item itself. id: the one given, else the game's selected item. Hits to chat and infoprobe.txt.
local ffi = require('ffi');
pcall(ffi.cdef, [[
typedef struct { uint32_t BaseAddress, AllocationBase, AllocationProtect, RegionSize, State, Protect, Type; } MEEB_MBI;
size_t __stdcall VirtualQuery(uint32_t lpAddress, MEEB_MBI* lpBuffer, size_t dwLength);
]]);
local mbi = nil;
local function can_read(p, len)
    if (p == nil or p < 0x10000 or p >= 0xFFFF0000) then return false; end
    local ok, r = pcall(function ()
        mbi = mbi or ffi.new('MEEB_MBI');
        if (ffi.C.VirtualQuery(p, mbi, ffi.sizeof('MEEB_MBI')) == 0) then return false; end
        local pr = mbi.Protect;
        if (mbi.State ~= 0x1000 or pr == 0x01 or bit.band(pr, 0x100) ~= 0) then return false; end
        return p + len <= mbi.BaseAddress + mbi.RegionSize;
    end);
    return ok and r == true;
end
local function info_probe(want)
    local id = tonumber(want);
    local okw, win = pcall(U.game_window_addr, 'iteminfo');
    if (not okw or win == nil or not can_read(win, 0x400)) then return 'items infoprobe: the game\'s item box (iteminfo) isn\'t open now.'; end
    local rd16, rd32 = ashita.memory.read_uint16, ashita.memory.read_uint32;
    -- dev 12-26: the box showed another item than the one typed. With no id, the box's own item (its object +0x24, as
    -- npcitem.lua reads it) is searched for. Also written: what meeb's item box (npcitem.lua) goes by, the player's
    -- status (4 = in an NPC's event) and the switches.
    local own = nil;
    pcall(function () local o = rd32(win + 0x0C); if (can_read(o, 0x28)) then own = rd16(o + 0x24); end end);
    if (id == nil) then id = own; end
    if (id == nil) then
        local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetSelectedItemId(); end);
        id = ok and v or nil;
    end
    if (id == nil or id == 0 or id == 65535) then return 'items infoprobe: give the item id (/mui items infoprobe 29327), or light an item in Items first.'; end
    local okst, st = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        return mm:GetEntity():GetStatus(mm:GetParty():GetMemberTargetIndex(0));
    end);
    local state = ('box object +0x24: %s (%s); player status %s; meeb Choices %s; menus opt-in %s'):format(tostring(own), iname(own or 0),
        okst and tostring(st) or '?', tostring(cfg ~= nil and cfg.choice_replace), tostring(cfg ~= nil and cfg.exp_ok_menus));
    local hits, lines = {}, {};
    local function scan(base, len, label)
        if (not can_read(base, len)) then return; end
        for o = 0, len - 2, 2 do
            if (rd16(base + o) == id) then hits[#hits + 1] = ('%s+0x%X'):format(label, o); end
        end
    end
    local ctl = rd32(win + 0x0C);
    local roots = { { win, 'win' } };
    if (can_read(ctl, 0x400)) then roots[2] = { ctl, 'ctl' }; end
    for _, r in ipairs(roots) do
        scan(r[1], 0x400, r[2]);
        for o = 0, 0x200 - 4, 4 do
            local p = rd32(r[1] + o);
            if (p ~= r[1] and can_read(p, 0x200)) then scan(p, 0x200, ('%s+0x%X->'):format(r[2], o)); end
        end
    end
    lines[1] = ('item %d (%s); iteminfo %08X, control %08X'):format(id, iname(id), win, ctl or 0);
    table.insert(lines, 2, state);
    for i, h in ipairs(hits) do lines[#lines + 1] = h; if (i >= 60) then break; end end
    local path = addon.path .. '\\infoprobe.txt';
    local f = io.open(path, 'w');
    if (f ~= nil) then f:write(table.concat(lines, '\n'), '\n'); f:close(); end
    print('[MeebUI] ' .. lines[1]);
    print('[MeebUI] ' .. lines[2]);
    for i = 3, math.min(#lines, 13) do print('[MeebUI]   at ' .. lines[i]); end
    return ('items infoprobe: %d places hold %d. Written to %s'):format(#hits, id, (f ~= nil) and path or 'nowhere');
end

-- /mui listprobe <label> (dev 12-25, for 1.0: meeb menus must work on every item list, not fall back). Read only:
-- for each open game item list (Items, a storage bag, a shop, plus whatever list has the keys) it writes the list's
-- state (YkWndList fields: sruon/Ashita4-MenuManager raw/yk_wnd_list.h, MIT), the game's selected item (Ashita
-- IInventory GetSelectedItemName / Id / Index) and display item (GetDisplayItemSlot / Pointer, Ashita sdk
-- ffxi/inventory.h), and searches the list's own memory for the table that maps each row to a bag slot: an array of
-- m_listmax entries (1, 2 or 4 bytes) holding the selected slot at the lit row, all different, all 0..81. Every read
-- is checked readable first (VirtualQuery). One file, a labelled section per run: listprobe.txt.
local LP_IDS = { 'inventor', 'bank    ', 'shop    ', 'iteminfo', 'storage ', 'storage2', 'handover', 'trade   ', 'mogcont ' };
-- windows that aren't item lists, read for the menus still to build (dev 12-25: one probe run for all): Gil entry,
-- delivery box, Auction House, friend / emote lists, synthesis, widescan (ids: docs/native-window-ids.md). Their
-- first bytes go to the file as hex, and a number given after the label is searched for in them (the gil typed).
local LP_MORE = { 'moneyctr', 'money   ', 'post1   ', 'post2   ', 'rmpost  ', 'delivery', 'auc1    ', 'auc2    ',
    'auclist ', 'auchisto', 'auc3    ', 'flistmai', 'friend  ', 'emote   ', 'tskill1 ', 'tskill2 ', 'cmbhlst ', 'scanlist' };
-- The game's rows, deeper (dev 12-25: the first probe run found no row -> slot table in an item list's own memory or one
-- pointer away, 57 to 80 rows, six lists). The game draws each row's item name, so that text sits somewhere the list can
-- reach: from the window and its list object, three pointers out (heap only, not the client's own image, every block
-- checked readable), each block is searched for the lit item's name and for a row -> slot table. Where a name is found,
-- the bytes round it and the chain of pointers that led there go to the file. Read only.
local DEEP_LISTS = { ['inventor'] = true, ['bank    '] = true, ['shop    '] = true };
local function deep_rows(add, win, mp, sid, sx, row, max)
    local WP = require('modules/winprobe');
    local res = AshitaCore:GetResourceManager():GetItemById(sid or 0);
    local names = {};
    if (res ~= nil) then
        for _, n in ipairs({ res.Name and res.Name[1], res.LogNameSingular and res.LogNameSingular[1] }) do
            if (type(n) == 'string' and #n >= 3) then names[#names + 1] = n; end
        end
    end
    add('   deep: lit item %s, names %s', tostring(sid), table.concat(names, ' | '));
    local u8 = ffi.typeof('uint8_t*');
    local rd32 = ashita.memory.read_uint32;
    local seen, queue, qi, blocks, hits, tabs = {}, {}, 1, 0, 0, 0;
    queue[1] = { win, 'win', 0 };
    queue[2] = { mp, 'list', 0 };
    while (qi <= #queue and blocks < 600 and hits < 24) do
        local q = queue[qi]; qi = qi + 1;
        local base, path, depth = q[1], q[2], q[3];
        local len = WP.readable(base, (depth == 0) and 0x800 or 0x400);
        if (len > 0 and not seen[base]) then
            seen[base] = true;
            blocks = blocks + 1;
            local m = ffi.cast(u8, base);
            -- the item's name
            for _, n in ipairs(names) do
                local b1 = n:byte(1);
                for o = 0, len - #n do
                    if (m[o] == b1) then
                        local ok = true;
                        for k = 2, #n do if (m[o + k - 1] ~= n:byte(k)) then ok = false; break; end end
                        if (ok) then
                            hits = hits + 1;
                            local a, t = base + o - (base + o) % 4 - 0x20, {};
                            for k = 0, 0x5C, 4 do t[#t + 1] = (WP.readable(a + k, 4) == 4) and ('%08X'):format(rd32(a + k)) or '--------'; end
                            add('   name %q at %08X  %s+0x%X  (block %08X)  around %08X: %s', n, base + o, path, o, base, a, table.concat(t, ' '));
                            if (hits >= 24) then break; end
                        end
                    end
                end
            end
            -- a row -> slot table (bag slots 0..80, 1 or 2 bytes, no repeats, the lit row's slot in place)
            if (sx ~= nil and row ~= nil and max ~= nil and max >= 2 and max <= 400 and row >= 1 and row <= max and tabs < 12) then
                for _, sz in ipairs({ 1, 2 }) do
                    for o = 0, len - max * sz, sz do
                        local function at(i) local a = o + i * sz; return (sz == 2) and (m[a] + m[a + 1] * 256) or m[a]; end
                        if (at(row - 1) == sx) then
                            local ok, dup = true, {};
                            for i = 0, max - 1 do
                                local v = at(i);
                                if (v > 81 or dup[v]) then ok = false; break; end
                                dup[v] = true;
                            end
                            if (ok) then
                                tabs = tabs + 1;
                                local vals = {};
                                for i = 0, math.min(max, 32) - 1 do vals[#vals + 1] = tostring(at(i)); end
                                add('   table? %s+0x%X (%d-byte, block %08X): %s', path, o, sz, base, table.concat(vals, ' '));
                                if (tabs >= 12) then break; end
                            end
                        end
                    end
                    if (tabs >= 12) then break; end
                end
            end
            if (depth < 3) then
                for o = 0, len - 4, 4 do
                    local v = rd32(base + o);
                    if (v ~= base and not seen[v] and v % 4 == 0 and v >= 0x10000) then
                        queue[#queue + 1] = { v, ('%s+%X>'):format(path, o), depth + 1 };
                    end
                end
            end
        end
    end
    add('   deep: %d blocks read, %d name places, %d tables', blocks, hits, tabs);
end

local function list_probe(label, find)
    label = (label ~= nil and label ~= '') and label or 'step';
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local L = {};
    local function add(f, ...) L[#L + 1] = (select('#', ...) > 0) and f:format(...) or f; end
    local function try(fn) local ok, v = pcall(fn); return ok and v or nil; end
    local sid, sx, sname = try(function () return inv:GetSelectedItemId(); end), try(function () return inv:GetSelectedItemIndex(); end),
        try(function () return inv:GetSelectedItemName(); end);
    local dslot, dptr = try(function () return inv:GetDisplayItemSlot(); end), try(function () return inv:GetDisplayItemPointer(); end);
    add('=== %s  %s', label, os.date('%H:%M:%S'));
    add('selected: id %s index %s name %s | display slot %s pointer %s | focus %s', tostring(sid), tostring(sx), tostring(sname),
        tostring(dslot), dptr and ('%08X'):format(dptr) or 'nil', tostring(try(U.focus_id)));
    if (dptr ~= nil and can_read(dptr, 16)) then
        add('display item: %08X %08X %08X %08X', ashita.memory.read_uint32(dptr), ashita.memory.read_uint32(dptr + 4),
            ashita.memory.read_uint32(dptr + 8), ashita.memory.read_uint32(dptr + 12));
    end
    local ids, seen = {}, {};
    for _, id in ipairs(LP_IDS) do ids[#ids + 1] = id; seen[id] = true; end
    local more = {};
    for _, id in ipairs(LP_MORE) do ids[#ids + 1] = id; seen[id] = true; more[id] = true; end
    local want = tonumber(find);
    local f = try(U.focus_id);
    if (f ~= nil and f ~= '' and not seen[f]) then ids[#ids + 1] = f; end
    local u8 = ffi.typeof('uint8_t*');
    for _, id in ipairs(ids) do
        local win = try(function () return U.game_window_addr(id); end);
        if (win ~= nil and can_read(win, 0x80)) then
            local rd16, rd32 = ashita.memory.read_uint16, ashita.memory.read_uint32;
            local mp = rd32(win + 0x0C);
            local okf, ok2, l, t, r, b = pcall(U.game_window_frame, win);
            add('-- window %q at %08X: frame %s,%s to %s,%s  cursor %d  buttons %d  vis %d %d', id, win, tostring(l), tostring(t),
                tostring(r), tostring(b), rd16(win + 0x4C), rd16(win + 0x58), ashita.memory.read_uint8(win + 0x69), ashita.memory.read_uint8(win + 0x6A));
            local function hex(base, n)
                local t = {};
                for o = 0, n - 1, 4 do t[#t + 1] = ('%08X'):format(rd32(base + o)); end
                return table.concat(t, ' ');
            end
            if ((more[id] or id == f) and can_read(win, 0x100)) then
                add('   win  +0..0x100: %s', hex(win, 0x100));
                if (can_read(mp, 0x100)) then add('   list +0..0x100: %s', hex(mp, 0x100)); end
            end
            if (want ~= nil and want > 0) then
                -- the number typed (gil, a price): where it sits, in the window, its list object or one pointer away
                local found = 0;
                local function look(base, n, lbl)
                    if (not can_read(base, n)) then return; end
                    for o = 0, n - 4, 2 do
                        if (rd32(base + o) == want or (want < 0x10000 and rd16(base + o) == want)) then
                            found = found + 1;
                            if (found <= 12) then add('   %d at %s+0x%X', want, lbl, o); end
                        end
                    end
                end
                look(win, 0x400, 'win');
                if (can_read(mp, 0x400)) then look(mp, 0x400, 'list'); end
                if (can_read(win, 0x200)) then
                    for o = 0, 0x200 - 4, 4 do
                        local q = rd32(win + o);
                        if (q ~= win and q >= 0x10000) then look(q, 0x200, ('win+0x%X->'):format(o)); end
                    end
                end
                add('   %d places hold %d', found, want);
            end
            if (can_read(mp, 0x2C)) then
                local function s16(o) local v = rd16(mp + o); return (v >= 0x8000) and (v - 0x10000) or v; end
                local col, page, st, en, cur, max, scr, last = s16(0x16), s16(0x18), s16(0x1A), s16(0x1C), s16(0x1E), s16(0x20), s16(0x22), s16(0x24);
                add('   list %08X: column %d pagemax %d start %d end %d listcur %d listmax %d listscr %d lastcur %d', mp, col, page, st, en, cur, max, scr, last);
                local row = cur + rd16(win + 0x4C);   -- the lit row from 1 (top + cursor, as U.game_window_row)
                add('   lit row %d', row);
                -- the row -> slot table: in the list object, or one pointer away from it or from the window
                if (max >= 1 and max <= 400 and sx ~= nil and row >= 1 and row <= max) then
                    local regions = { { mp, 0x800, 'list' }, { win, 0x200, 'win' } };
                    for _, base in ipairs({ { mp, 'list' }, { win, 'win' } }) do
                        for o = 0, 0x400 - 4, 4 do
                            if (can_read(base[1] + o, 4)) then
                                local q = rd32(base[1] + o);
                                if (q ~= base[1] and q >= 0x10000 and can_read(q, math.min(max * 4 + 16, 0x800))) then
                                    regions[#regions + 1] = { q, math.min(max * 4 + 16, 0x800), ('%s+0x%X->'):format(base[2], o) };
                                end
                            end
                        end
                    end
                    local hits = 0;
                    for _, rg in ipairs(regions) do
                        local len = rg[2];
                        while (len > 0 and not can_read(rg[1], len)) do len = len - 0x100; end
                        if (len > 0) then
                            local m = ffi.cast(u8, rg[1]);
                            for _, sz in ipairs({ 1, 2, 4 }) do
                                for o = 0, len - max * sz, sz do
                                    local function at(i) local a = o + i * sz; local v = m[a]; if (sz >= 2) then v = v + m[a + 1] * 256; end if (sz == 4) then v = v + m[a + 2] * 65536 + m[a + 3] * 16777216; end return v; end
                                    if (at(row - 1) % 256 == sx) then
                                        local ok, dup = true, {};
                                        for i = 0, max - 1 do
                                            local v = at(i);
                                            local lo = v % 256;
                                            if (lo > 81 or dup[v] or (sz >= 2 and math.floor(v / 256) % 256 > 20)) then ok = false; break; end
                                            dup[v] = true;
                                        end
                                        if (ok and max > 1) then
                                            hits = hits + 1;
                                            local vals = {};
                                            for i = 0, math.min(max, 24) - 1 do vals[#vals + 1] = ('%X'):format(at(i)); end
                                            add('   rows->slots? %s+0x%X (%d-byte): %s%s', rg[3], o, sz, table.concat(vals, ' '), (max > 24) and ' ...' or '');
                                            if (hits >= 12) then break; end
                                        end
                                    end
                                end
                                if (hits >= 12) then break; end
                            end
                        end
                        if (hits >= 12) then break; end
                    end
                    add('   %d candidate tables', hits);
                end
                if (DEEP_LISTS[id] and max >= 1) then
                    local okd, err = pcall(deep_rows, add, win, mp, sid, sx, row, max);
                    if (not okd) then add('   deep stopped: %s', tostring(err)); end
                end
            end
        end
    end
    local path = addon.path .. '\\listprobe.txt';
    local fh = io.open(path, 'a');
    if (fh ~= nil) then fh:write(table.concat(L, '\n'), '\n'); fh:close(); end
    return ('listprobe %s: %d lines added to %s'):format(label, #L, (fh ~= nil) and path or 'nowhere (could not write)');
end
-- After the lines above, one more read (dev 12-25, for a pick that walks the game's cursor until the game's selected bag
-- slot is the one wanted): does the selected slot follow a cursor move made the game's own way (SetCursol, as
-- U.game_pick 'move'), with no key press, and after how many frames? The probe moves the cursor of the list that has
-- the keys one row and back, waits up to 30 frames each time and writes what it saw. No Ok, no key, no packet.
local mv = nil;
local function mv_sel()
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local ok1, sid = pcall(function () return inv:GetSelectedItemId(); end);
    local ok2, sx = pcall(function () return inv:GetSelectedItemIndex(); end);
    return ok1 and sid or nil, ok2 and sx or nil;
end
local function mv_write(line)
    local fh = io.open(addon.path .. '\\listprobe.txt', 'a');
    if (fh ~= nil) then fh:write(line, '\n'); fh:close(); end
end
local function list_probe_move(label)
    for id in pairs(DEEP_LISTS) do
        local okr, r0, page, top = pcall(U.game_window_row, id);
        if (okr and r0 ~= nil and page ~= nil) then
            local cur = r0 - (top or 0);
            local r1 = (cur < page) and (r0 + 1) or (r0 - 1);
            local sid, sx = mv_sel();
            if (r1 >= 1 and U.game_pick(id, r1, false, 'move')) then
                mv = { id = id, label = label, r0 = r0, r1 = r1, sid = sid, sx = sx, n = 0, back = false };
                mv_write(('=== %s (cursor move)  %s  %q row %d -> %d, selected before: id %s slot %s'):format(label, os.date('%H:%M:%S'),
                    id, r0, r1, tostring(sid), tostring(sx)));
                return;
            end
        end
    end
    mv_write(('=== %s (cursor move)  no item list had the keys, nothing moved'):format(label));
end
ashita.events.register('d3d_present', 'meebui_listprobe_move', function ()
    if (mv == nil) then return; end
    mv.n = mv.n + 1;
    local sid, sx = mv_sel();
    local okr, row = pcall(U.game_window_row, mv.id);
    row = okr and row or nil;
    local moved = (sx ~= mv.sx or sid ~= mv.sid);
    if (moved or mv.n >= 30) then
        mv_write(('   %s: after %d frames the game\'s row reads %s, selected id %s slot %s (%s)'):format(mv.back and 'back' or 'moved',
            mv.n, tostring(row), tostring(sid), tostring(sx), moved and 'changed' or 'NOT changed'));
        if (mv.back) then mv = nil; return; end
        mv.back, mv.n, mv.sid, mv.sx = true, 0, sid, sx;
        if (not U.game_pick(mv.id, mv.r0, false, 'move')) then mv_write('   back: the cursor could not be moved back'); mv = nil; end
    end
end);
M.list_probe = function (label, find)
    local m = list_probe(label, find);
    pcall(list_probe_move, (label ~= nil and label ~= '') and label or 'step');
    return m;
end;

function M.command(arg, rest)
    if (cfg == nil) then return nil; end
    if (arg == 'infoprobe') then return info_probe(rest); end
    if (arg == 'why') then   -- this session only
        M.why = not M.why;
        local t = {};
        for _, id in ipairs({ 'inventor', 'bank    ' }) do
            local okw, win = pcall(U.game_window_addr, id);
            if (okw and win ~= nil) then
                local w = where[id];
                t[#t + 1] = ((id == 'inventor') and 'Items' or 'storage') .. ((w == nil) and ': order guessed'
                    or (': order read from the game (item +0x%X, slot %s)'):format(w.id, w.slot and ('+0x%X'):format(w.at) or 'not found'));
            end
        end
        if (t[1] ~= nil) then print('[MeebUI] meeb Items: ' .. table.concat(t, '; ') .. '.'); end
        return 'meeb Items: ' .. (M.why and 'says in chat why a game list stays the game\'s (counts, bags).' or 'quiet about game lists it leaves.');
    end
    if (arg == 'reset') then
        cfg.items_x, cfg.items_y, cfg.shopl_x, cfg.shopl_y, cfg.bankl_x, cfg.bankl_y = nil, nil, nil, nil, nil, nil;
        pcall(snap.detach, 'items'); pcall(snap.detach, 'shopl');
        pcall(settings.save, 'bar');
        return 'meeb Items: back where the game\'s windows open.';
    end
    cfg.items_replace = (cfg.items_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Items ' .. (cfg.items_replace and 'on: it takes the place of the game\'s item and shop lists.' or 'off.');
end

return M;
