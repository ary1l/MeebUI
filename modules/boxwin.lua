--[[
* MeebUI: Delivery Box contents, your auction sales, a player trade and guild shops as text lists, part of meeb lists
* (its switch and text size: lists_replace, lists_fs; groups moghouse, auction, trade, guild, synthesis). dev 12-25: 1.0 should run on meeb menus.
* Beside the game's window, which is left as it is and not read. Read only: nothing is sent, taken or returned here.
*   Delivery Box: the 8 slots by name, how many, and who from / to (the game's grid shows pictures, one name at a time).
*   Auction House: what you have on sale and its price, once the game has asked for it (Sales Status) this visit.
*   Trade with a player: what you give and what they give, with full names and counts.
*   Guild Shop: every item with its price and how many are left.
*   Synthesis: the crystal and ingredients that are in, how many of each your Inventory holds, and how often that is enough.
*
* Sources:
*   0x004B S->C GP_SERV_PBX_RESULT (atom0s XiPackets): Command +4, BoxNo +5 (1 in, 2 out), PostWorkNo +6 (slot 0-7), Result
*     +0xC (1 done, 2 on its way); with 0x58 bytes GP_POST_BOX_STATE at +0x10: Stat, name +0x14 (16), ItemNo +0x30, Stack
*     +0x38. Commands 0x0D / 0x0E: a box opens. An emptied slot comes with Stat 0 (LandSandBoat 0x04b_pbx_result.cpp).
*   0x004C S->C GP_SERV_AUC (atom0s XiPackets): Command +4, slot +5 (0-6), Result +6, parcel at +0x14: Stat, ItemNo +0x28,
*     ItemQuantity +0x2A (LandSandBoat 0x04c_auc.cpp: 0 a stack, 1 a single), Price +0x2C. Command 2: the auction opens.
*   0x0025 / 0x0023 S->C your / the other player's trade slot (atom0s XiPackets): ItemNum +4; 0x0025 ItemNo +8, TradeIndex
*     +0xA; 0x0023 ItemNo +0xA, TradeIndex +0xD; ItemNum 0: the slot is empty. 0x0022 Kind +8: 0 starts, 1 cancelled, 9 done.
*   0x0083 / 0x0085 S->C what the guild sells / buys (atom0s XiPackets): 30 x { ItemNo u16, Count, Max, Price i32 } at +4,
*     Count +0xF4, Stat +0xF5 (0x40 first packet, 0x80 last). C->S 0x00AB / 0x00AD ask for them.
*   Synthesis: the 'tskill1 ' window's object (+0x0C) holds item ids from +0x20, u16 each: the crystal, then 8 ingredients (the
*     dev's /mui listprobe 12-25: 4238, 720, 735, 1459 with Gorkhali Kukri picked, its recipe in LandSandBoat synth_recipes.sql).
*     Crystals 4096-4103 and 4238-4245 (LandSandBoat item_basic.sql).
*   windows: 'trade   ', 'gift    ', 'money   ' (tradewin.lua), 'guildsho'; docs/native-window-ids.md ('delivery', 'post2', 'rmpost'; 'auc1', 'auc3'). Untested in game.
--]]

require('common');
local bit   = require('bit');
local imgui = require('imgui');
local settings = require('settings');
local theme = require('modules/theme');
local snap  = require('modules/snap');
local ML    = require('modules/menulook');
local HOME  = require('modules/homewin');   -- gardening, furniture, Monstrosity
local U     = require('modules/ui');

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local box = { [1] = {}, [2] = {} };   -- box[1 in / 2 out][slot 0-7] = { id, n, who, stat }
local which = 1;                      -- the box the game last spoke of
local sale = {};                      -- sale[slot 0-6] = { id, n, price, stat }

local function u16(d, o) return d:byte(o + 1) + d:byte(o + 2) * 256; end
local function u32(d, o) return u16(d, o) + u16(d, o + 2) * 65536; end

local mine, theirs = {}, {};          -- trade slots: [i] = { id, n }
local guild = { buy = {}, sell = {}, buy_open = false, sell_open = false };   -- what the guild sells / buys
local gside = 'buy';
local function guild_in(d, side)
    local n, stat = d:byte(0xF5), d:byte(0xF6);
    if (n == nil or stat == nil) then return; end
    if (bit.band(stat, 0x40) ~= 0 or not guild[side .. '_open']) then guild[side] = {}; end
    guild[side .. '_open'] = bit.band(stat, 0x80) == 0;
    gside = side;
    for i = 0, math.min(n, 30) - 1 do
        local o = 4 + i * 8;
        local id = u16(d, o);
        if (id ~= 0) then
            guild[side][#guild[side] + 1] = { id = id, n = d:byte(o + 3), max = d:byte(o + 4), price = u32(d, o + 4) };
        end
    end
end

function M.packet_out(e)
    if (e.id == 0x00AB) then gside = 'buy'; elseif (e.id == 0x00AD) then gside = 'sell'; end
end
function M.packet_in(e)
    local d = e.data;
    if (e.id == 0x000A) then 
        box, sale, mine, theirs = { [1] = {}, [2] = {} }, {}, {}, {};
        guild = { buy = {}, sell = {}, buy_open = false, sell_open = false };
        return;
    end
    if (d == nil) then return; end
    local size = math.min(#d, tonumber(e.size) or #d);
    if (e.id == 0x0083 or e.id == 0x0085) then
        if (size >= 0xF6) then guild_in(d, (e.id == 0x0083) and 'buy' or 'sell'); end
        return;
    elseif (e.id == 0x0063) then
        HOME.packet_in(e.id, d, size);
        return;
    elseif (e.id == 0x0022) then
        local k = (size >= 0x0C) and u32(d, 8) or nil;
        if (k == 0 or k == 1 or k == 9) then mine, theirs = {}, {}; end
        return;
    elseif (e.id == 0x0025 or e.id == 0x0023) then
        if (size < ((e.id == 0x0025) and 0x0C or 0x0E)) then return; end
        local n = u32(d, 4);
        if (e.id == 0x0025) then mine[d:byte(0x0B)] = (n > 0) and { id = u16(d, 8), n = n } or nil;
        else theirs[d:byte(0x0E)] = (n > 0) and { id = u16(d, 0x0A), n = n } or nil; end
        return;
    end
    if (e.id ~= 0x004B and e.id ~= 0x004C) then return; end
    if (size < 0x10) then return; end
    local cmd = d:byte(5);
    if (e.id == 0x004B) then
        if (cmd == 0x0D or cmd == 0x0E) then
            box = { [1] = {}, [2] = {} };
            which = (cmd == 0x0D) and 1 or 2;
            return;
        end
        local b, slot, res = d:byte(6), d:byte(7), d:byte(13);
        if (box[b] == nil or slot > 7 or size < 0x58) then return; end
        which = b;
        if (res == 2) then return; end
        local id, stat = u16(d, 0x30), u32(d, 0x10);
        if (id == 0 or stat == 0) then
            if (res == 1 or cmd == 0x04) then box[b][slot] = nil; end   -- (an error elsewhere leaves the slot as it was)
            return;
        end
        box[b][slot] = { id = id, n = u32(d, 0x38), who = (d:sub(0x15, 0x24):gsub('%z.*$', '')), stat = stat };
        return;
    end
    if (cmd == 0x02) then sale = {}; return; end
    local slot, res = d:byte(6), d:byte(7);
    if (slot > 6 or res == 2 or size < 0x3C or not (cmd >= 0x0A and cmd <= 0x0D or cmd == 0x10)) then return; end
    local id, stat = u16(d, 0x28), d:byte(0x15);
    if (id == 0 or stat == 0) then
        if (res < 0x80) then sale[slot] = nil; end
        return;
    end
    sale[slot] = { id = id, n = d:byte(0x2B), price = u32(d, 0x2C), stat = stat };
end

local function num(n)
    local s = tostring(math.floor(n));
    local k;
    repeat s, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); until k == 0;
    return s;
end
M.num = num;
local NAMES = {};
local function name(id)
    if (NAMES[id] == nil) then
        local r = AshitaCore:GetResourceManager():GetItemById(id);
        NAMES[id] = (r ~= nil and r.Name[1]) or ('#' .. id);
    end
    return NAMES[id];
end

-- parcel states (XiPackets GP_AUC_BOX Stat): 3 on sale, 0xA / 0xC / 0xF / 0x12 / 0x14 / 0x15 sold, 0xB / 0xD / 0xE / 0x11 /
-- 0x13 / 0x16 sent back
local SOLD = { [0x0A] = true, [0x0C] = true, [0x0F] = true, [0x12] = true, [0x14] = true, [0x15] = true };
local BACK = { [0x0B] = true, [0x0D] = true, [0x0E] = true, [0x11] = true, [0x13] = true, [0x16] = true };

-- Inventory's room, for screens where items come in (dev 12-27: the trade summary didn't say how much room was left).
-- incoming: { { id, n }, ... }. A stack takes a slot unless an Inventory stack of that item has room for all of it
-- (resource StackSize; that much is certain); gil takes none. Items you give aren't counted as freeing a slot.
local function inv_room(t, incoming)
    local inv, rm = AshitaCore:GetMemoryManager():GetInventory(), AshitaCore:GetResourceManager();
    local max = inv:GetContainerCountMax(0) or 0;
    if (max <= 0) then return; end
    local used, room = 0, {};
    for slot = 1, max do   -- (80 for a full-size Inventory, the game's own 80 / 80; an item can sit at slot 80: dev 12-19, 12-24, itemwin.lua)
        local it = inv:GetContainerItem(0, slot);
        if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
            used = used + 1;
            local r = rm:GetItemById(it.Id);
            local sz = (r ~= nil and r.StackSize) or 1;
            if (sz > 1) then room[it.Id] = math.max(room[it.Id] or 0, sz - (it.Count or 0)); end
        end
    end
    local free = math.max(0, max - used);
    t[#t + 1] = { 'Inventory', ('%d/%d'):format(used, max), (free == 0) and 'full' or (free .. ' free'), head = true };
    if (incoming == nil) then return; end
    local need = 0;
    for _, s in ipairs(incoming) do
        if (s.id ~= 65535) then
            if ((room[s.id] or 0) >= s.n) then room[s.id] = room[s.id] - s.n; else need = need + 1; end
        end
    end
    if (need > 0) then
        t[#t + 1] = { (need > free) and ('Needs %d free slots, you have %d'):format(need, free) or ('Takes %d slot%s'):format(need, (need == 1) and '' or 's'),
            '', big = (need > free) };
    end
end

local function rows_box(b)
    local t = {};
    for i = 0, 7 do
        local s = box[b][i];
        if (s ~= nil) then
            local gil = s.id == 65535;
            t[#t + 1] = { gil and (num(s.n) .. ' gil') or (name(s.id) .. ((s.n > 1) and (' x' .. s.n) or '')),
                (s.who ~= '') and (((b == 1) and 'from ' or 'to ') .. s.who) or '',
                (b == 2) and ((s.stat == 1 or s.stat == 5) and 'not sent' or (s.stat == 3 and 'sent' or nil)) or nil };
        end
    end
    if (b == 1) then pcall(inv_room, t, nil); end   -- (taking items out of the box)
    return t;
end
local function rows_sale()
    local t = {};
    for i = 0, 6 do
        local s = sale[i];
        if (s ~= nil) then
            t[#t + 1] = { name(s.id) .. ((s.n == 0) and ' (stack)' or ((s.n > 1) and (' x' .. s.n) or '')), num(s.price) .. ' gil',
                SOLD[s.stat] and 'sold' or (BACK[s.stat] and 'sent back' or nil) };
        end
    end
    return t;
end

local function rows_trade()
    local t = {};
    for k, list in ipairs({ mine, theirs }) do
        t[#t + 1] = { (k == 1) and 'You give' or 'They give', '', head = true };
        local ids, any = {}, false;
        for i in pairs(list) do ids[#ids + 1] = i; end
        table.sort(ids);
        for _, i in ipairs(ids) do
            local s = list[i];
            any = true;
            t[#t + 1] = { (s.id == 65535) and (num(s.n) .. ' gil') or (name(s.id) .. ((s.n > 1) and (' x' .. s.n) or '')), '' };
        end
        if (not any) then t[#t + 1] = { 'nothing yet', '', dim = true }; end
    end
    local inc = {};
    for _, s in pairs(theirs) do inc[#inc + 1] = s; end
    pcall(inv_room, t, inc);
    return t;
end
local function rows_guild()
    local t = {};
    for _, s in ipairs(guild[gside]) do
        t[#t + 1] = { name(s.id), num(s.price) .. ' gil', (s.n .. '/' .. s.max), dim = (gside == 'buy' and s.n == 0) };
    end
    return t;
end

-- Synthesis: { rows }, or nil while no crystal reads
local function rows_synth()
    local AW = require('modules/winprobe');
    local win = U.game_window_addr('tskill1 ');
    if (win == nil) then return nil; end
    local ob = ashita.memory.read_uint32(win + 0x0C);
    if (AW.readable(ob, 0x34) < 0x34) then return nil; end
    local order, need = {}, {};
    for i = 0, 8 do
        local id = ashita.memory.read_uint16(ob + 0x20 + i * 2);
        if (i == 0 and not ((id >= 4096 and id <= 4103) or (id >= 4238 and id <= 4245))) then return nil; end
        if (id ~= 0 and id ~= 65535) then
            if (need[id] == nil) then need[id] = 0; order[#order + 1] = id; end
            need[id] = need[id] + 1;
        end
    end
    local have, inv = {}, AshitaCore:GetMemoryManager():GetInventory();
    for i = 1, 80 do
        local it = inv:GetContainerItem(0, i);
        if (it ~= nil and need[it.Id] ~= nil) then have[it.Id] = (have[it.Id] or 0) + it.Count; end
    end
    local t, times = {}, nil;
    for _, id in ipairs(order) do
        local h = have[id] or 0;
        times = math.min(times or 9999, math.floor(h / need[id]));
        t[#t + 1] = { name(id) .. ((need[id] > 1) and (' x' .. need[id]) or ''), 'you have ' .. h };
    end
    if (#order > 1) then t[#t + 1] = { ('Enough for %d'):format(times), '', head = true }; end
    return t;
end
M.rows_synth = rows_synth;

local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;
local out, moved = {}, false;
local BOXW = { ['delivery'] = true, ['post2   '] = true, ['rmpost  '] = true };
local BOXP = { ['delivery'] = true, ['post2   '] = true, ['rmpost  '] = true, ['inventor'] = true };   -- (placed beside the bag list too, as TRADEP)
local TRADE1, GUILDW = { ['trade   '] = true }, { ['guildsho'] = true };
-- placed beside the trade windows and the bag list the game opens to their right (dev 12-27: the trade summary sat over
-- the game's own window; placing went by 'trade' / 'gift' / 'money' alone, so it landed on 'inventor')
local TRADEP = { ['trade   '] = true, ['gift    '] = true, ['money   '] = true, ['inventor'] = true };
local SYNW = { ['tskill1 '] = true };
local AUCW = { ['auc1    '] = true, ['auc3    '] = true };

local function draw(title, rows, rect, empty)
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.boxwin_x), tonumber(cfg.boxwin_y);
    if (ex == nil or ey == nil) then
        ex, ey = math.floor(rect[1] * d.x) + theme.px(8), math.floor(rect[2] * d.y);
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.pre('boxwin', true);
    local fp = theme.font_push((tonumber(cfg.lists_fs) or 100) / 100);
    if (imgui.Begin('##meebui_boxwin', P_OPEN, FLAGS)) then
        snap.post('boxwin', snap.all);
        snap.grab('boxwin');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('boxwin')) then cfg.boxwin_x, cfg.boxwin_y, moved = wx, wy, true;
        elseif (moved) then moved = false; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title(title);
        if (rows[1] == nil) then ML.soft(empty); end
        local w1, w2 = 0, 0;
        for _, r in ipairs(rows) do
            w1, w2 = math.max(w1, (imgui.CalcTextSize(r[1]))), math.max(w2, (imgui.CalcTextSize(r[2])));
        end
        local long = #rows > 20;   -- (a guild's list can be long)
        if (long) then
            ML.child_push();
            imgui.BeginChild('##meebui_boxwin_rows', { w1 + w2 + theme.px(110), imgui.GetTextLineHeightWithSpacing() * 20 }, BORDER);
            ML.child_pop();
        end
        local x0 = imgui.GetCursorPosX();
        for _, r in ipairs(rows) do
            if (r.dim) then imgui.TextColored(ML.OFF, r[1]); else imgui.TextColored(r.head and ML.accent() or ML.text(), r[1]); end
            if (r[2] ~= '') then imgui.SameLine(x0 + w1 + theme.px(16)); if (r.dim) then imgui.TextColored(ML.OFF, r[2]); else imgui.TextColored(r.big and ML.accent() or ML.text(), r[2]); end end
            if (r[3] ~= nil) then imgui.SameLine(x0 + w1 + w2 + theme.px(32)); imgui.TextColored(r.big and ML.text() or ML.accent(), r[3]); end
        end
        if (long) then imgui.EndChild(); end
    end
    imgui.End();
    theme.font_pop(fp);
end

-- the same windows plus the game's bag list, for placing: a panel goes right of all of them (dev 12-27: the trade summary
-- sat on the bag list the game opens beside its trade window; synthesis, guild, auction and Mog House panels can have it too)
local placing = {};
local function with_bag(want)
    local t = placing[want];
    if (t == nil) then
        t = { ['inventor'] = true };
        for k in pairs(want) do t[k] = true; end
        placing[want] = t;
    end
    return t;
end

local function find(want)
    local ok, n = pcall(U.game_windows, want, out, false, true);
    if (not ok or (n or 0) == 0) then return nil; end
    local r = { 0, 1 };
    for i = 0, n - 1 do r[1], r[2] = math.max(r[1], out[i * 5 + 4]), math.min(r[2], out[i * 5 + 3]); end
    -- (meeb's own bag list, wider than the game's, when it is up: right of it too)
    local IW, dx = package.loaded['modules/itemwin'], imgui.GetIO().DisplaySize.x;
    if (want['inventor'] and IW ~= nil and IW.drawn ~= nil and dx > 0) then
        for _, k in ipairs({ 'items', 'bankl' }) do
            local b = IW.drawn[k];
            if (b ~= nil and os.clock() - b[5] < 0.25) then r[1] = math.max(r[1], (b[1] + b[3]) / dx); end
        end
    end
    -- (a menu meeb draws itself is wider than the game's: beside meeb's)
    local MN, sw = package.loaded['modules/mainwin'], imgui.GetIO().DisplaySize.x;
    if (MN ~= nil and MN.solo_at ~= nil and sw > 0) then
        for i = 0, n - 1 do
            local x, _, w = MN.solo_at(out[i * 5 + 1]);
            if (x ~= nil) then r[1] = math.max(r[1], (x + w) / sw); end
        end
    end
    return r;
end

local home = { at = -10 };
function M.render()
    if (cfg == nil or cfg.lists_replace ~= true) then return; end
    local off = type(cfg.lists_off) == 'table' and cfg.lists_off or {};
    if (not off.moghouse) then
        if (find(BOXW) ~= nil) then
            draw((which == 2) and 'Outgoing' or 'Delivery Box', rows_box(which), find(BOXP), 'Nothing here.');
            return;
        end
    end
    -- (meeb's own species list has the levels: aucwin.lua)
    local AW = package.loaded['modules/aucwin'];
    local sp = AW ~= nil and AW.drawn ~= nil and AW.drawn['mp_invnt'] or nil;
    local MW = package.loaded['modules/monwin'];
    local listed = (sp ~= nil and os.clock() - sp[3] < 0.5) or (MW ~= nil and MW.right ~= nil and os.clock() - MW.at < 0.5);
    for _, p in ipairs(HOME.PANELS) do
        if (not off[p.group] and not (listed and p.group == 'monstrosity')) then
            local r = find(p.wins) and find(with_bag(p.wins));
            if (r ~= nil) then
                local now = os.clock();
                if (home.p ~= p or now - home.at > 0.5) then   -- (reads two bags: twice a second)
                    local ok, a, b, c = pcall(p.fn);
                    home.p, home.at, home.title, home.rows, home.empty = p, now, ok and a or nil, b, c;
                end
                -- (Monstrosity's status page: beside meeb Status, drawn in its place)
                local ST = package.loaded['modules/statwin'];
                local sw = imgui.GetIO().DisplaySize.x;
                if (ST ~= nil and ST.rect ~= nil and now - (ST.rect_at or -10) < 0.5 and sw > 0 and r[1] < ST.rect[3] / sw) then
                    r[1] = ST.rect[3] / sw;
                end
                if (home.title ~= nil) then draw(home.title, home.rows, r, home.empty); return; end
            end
        end
    end
    if (not off.trade and find(TRADE1) ~= nil) then
        draw('Trade', rows_trade(), find(TRADEP), '');
        return;
    end
    if (not off.synthesis) then
        local r = find(SYNW) and find(with_bag(SYNW));
        if (r ~= nil) then
            local now = os.clock();
            if (home.p ~= SYNW or now - home.at > 0.25) then
                local ok, t = pcall(rows_synth);
                home.p, home.at, home.rows = SYNW, now, ok and t or nil;
            end
            if (home.rows ~= nil) then
                -- beside meeb's Synthesis History while that is up (aucwin.lua)
                local AU = package.loaded['modules/aucwin'];
                local a = AU ~= nil and AU.drawn ~= nil and AU.drawn['cmbhlst '] or nil;
                local d = imgui.GetIO().DisplaySize;
                if (a ~= nil and now - a[3] < 0.5 and d.x > 0) then r[1] = math.max(r[1], a[1] / d.x); end
                draw('Synthesis', home.rows, r, '');
            end
            return;
        end
    end
    if (not off.guild and guild[gside][1] ~= nil) then
        local r = find(GUILDW) and find(with_bag(GUILDW));
        if (r ~= nil) then
            draw((gside == 'buy') and 'Guild Shop: for sale' or 'Guild Shop: what they buy', rows_guild(), r, '');
            return;
        end
    end
    if (not off.auction and next(sale) ~= nil) then
        local r = find(AUCW) and find(with_bag(AUCW));
        if (r ~= nil) then
            local rows = rows_sale();
            draw(('On sale %d/7'):format(#rows), rows, r, '');
        end
    end
end

function M.reset() if (cfg ~= nil) then cfg.boxwin_x, cfg.boxwin_y = nil, nil; pcall(snap.detach, 'boxwin'); end end

ashita.events.register('packet_in', 'meebui_boxwin_in', require('modules/report').wrap('Delivery Box packets', M.packet_in));
ashita.events.register('packet_out', 'meebui_boxwin_out', require('modules/report').wrap('Delivery Box packets', M.packet_out));

return M;
