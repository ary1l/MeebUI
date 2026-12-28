--[[
    MeebUI: treasure pool window. Items in the pool, time left, and every member's lot / pass.

    Sources (checked 2026-11):
      items ........ Ashita v4 SDK ffxi/inventory.h treasureitem_t via IInventory:GetTreasurePoolItem(0-9)
                     (ItemId, Count, Lot, WinningLot, WinningEntityName, DropTime). Own Lot: 0 = none,
                     65535 = passed (XIUI treasurepool/data.lua).
      0x0D2 ........ XiPackets GP_SERV_COMMAND_TROPHY_LIST: item found -> pool. 0x10 TrophyItemNo u16,
                     0x14 TrophyItemIndex u8 (pool slot).
      0x0D3 ........ XiPackets GP_SERV_COMMAND_TROPHY_SOLUTION: someone lotted / passed, or the item was
                     judged. 0x08 EntryUniqueNo u32, 0x12 EntryPoint i16, 0x14 TrophyItemIndex u8,
                     0x15 JudgeFlg u8 (>= 1: item gone), 0x26 sLootName2[16] (who acted).
                     Lot vs pass is read from EntryPoint (< 0 = pass, as XIUI does): XiPackets and XIUI
                     disagree on the EntryFlg bit, so it is not used. Lots are 0-999 (FFXIclopedia "Cast Lots").
      timeout ...... 5 minutes from the drop (FFXIclopedia "Treasure Pool"). Timed from when MeebUI saw the
                     0x0D2; items already in the pool at load / zone-in show no timer.
    Lots made before MeebUI loaded (or before you zoned in) are not known; the leader still comes from memory.

    Look (2026-12): drawn like meebTimers on the theme plate: per item its icon, name, time left and a draining bar for the
    5 minutes, Lot / Pass pills (or your lot / Passed), then who lotted (leader gold, you green), who passed, how many wait.

    Docked (pool_dock, the default): a one-line summary (items, how many you have not acted on, soonest time left)
    sits between the party list and alliance 1; clicking it shows or hides the full window. Not docked: the window.

    Buttons (lot / pass, lot all / pass all) send what the client sends from its own treasure menu:
      0x041 ........ XiPackets GP_CLI_COMMAND_TROPHY_ENTRY (size 0x08): 0x04 TrophyItemIndex, 0x05 PropertyItemIndex.
                     PropertyItemIndex: sent 0, as LootWhore (ThornyFFXI/Lootwhore helpers.cpp LotItem), which
                     lots on dev's retail setup (12-22). No server answer in 5 s: sent again, 3 sends at most
                     (LootWhore's lockout / MaxRetry). /meebui pool trace shows what the game's own lot sends.
      0x042 ........ XiPackets GP_CLI_COMMAND_TROPHY_ABSENCE (size 0x06, sent padded to 8 as XIUI does):
                     0x04 TrophyItemIndex.
      injected with AshitaCore:GetPacketManager():AddOutgoingPacket(id, bytes) (Ashita v4 IPacketManager).

    Lot here, the other characters pass (/meebui pool mine; pool_mine = every lot on this character):
      trigger ...... the server's 0x0D3 for our own lot (EntryUniqueNo = our server id, EntryPoint >= 0, JudgeFlg 0),
                     not the click: a lot the server refuses (full inventory, rare item already owned) sends no
                     0x0D3 (LandSandBoat CTreasurePool::lotItem), so nobody passes for it.
      send ......... '/mso /meebui pool passfor <name> <slot>:<item> ...' (MultiSend: /mso = every character but
                     this one; /mss includes this one. ThornyFFXI/MultiSend README).
      receive ...... one pool per party / alliance in a zone, same slot numbers for every member (LandSandBoat
                     CParty::ReloadTreasurePool, CTreasurePool::addItem), so a character passes only when the
                     lotter is in its party / alliance and zone, and the slot holds the same item it has not acted on.
--]]

local imgui    = require('imgui');
local ffi      = require('ffi');
local d3d8     = require('d3d8');
local settings = require('settings');
local theme    = require('modules/theme');
local hilite = require('modules/hilite'); -- settings hover preview
local snap = require('modules/snap'); -- windows snap together while dragged
local DL = theme.DL;

local M = {};

local POOL_SECS  = 300;
local ZONE_GRACE = 5;     -- s after a zone packet: 0x0D2s are the pool resync, not new drops
local GONE_READS = 3;     -- reads a slot must be empty before its lots are dropped
local IDLE_READ  = 0.5;   -- s between memory reads while the pool is empty (a pool packet reads at once)
local WIDTH      = 300;

local cfg  = nil;          -- bar.lua settings table (pool_* keys live there)
local hist = {};           -- slot -> { key, item, seen (s or nil), lots = { sid -> {name, lot} }, pass = { sid -> name } }
local fresh = {};          -- slot -> { item, t }: a 0x0D2 for a new drop, waiting for memory to show it
local gone = {};           -- slot -> empty reads in a row
local zoned_at = -100;
local idle_next = 0;       -- empty pool: next memory read
local demo = false;
local sample_on = false; -- MeebUI's settings page shows sample rows (nothing is sent)
local function fake() return demo or sample_on; end
local placed = false;      -- window position applied since it last appeared (then it is dragged freely)
local moved = false;
local passAllAt = -100;    -- 'Pass all' asks for a second click within 3 s
local p_open = { true };
local WIN_PAD = { 8, 6 };

local COL = {
    title  = { 0.85, 0.75, 0.45, 1.0 },
    item   = { 1.00, 1.00, 1.00, 1.0 },
    timer  = { 0.70, 0.70, 0.75, 1.0 },
    urgent = { 1.00, 0.45, 0.35, 1.0 },
    lead   = { 1.00, 0.82, 0.25, 1.0 },
    lot    = { 0.80, 0.90, 1.00, 1.0 },
    me     = { 0.55, 1.00, 0.55, 1.0 },
    pass   = { 0.55, 0.55, 0.55, 1.0 },
    wait   = { 0.45, 0.45, 0.50, 1.0 },
    cant   = { 1.00, 0.45, 0.35, 1.0 },
};
local PANEL_BG = theme.u32(14, 12, 6, 150);
local ACCENT   = theme.u32(200, 165, 70);
-- the summary chip's outlined text (same hues as COL)
local CHIP_COL = {
    title = theme.u32(217, 191, 115), item = theme.u32(255, 255, 255), me = theme.u32(140, 255, 140),
    timer = theme.u32(190, 190, 200), urgent = theme.u32(255, 115, 89), dim = theme.u32(160, 160, 170),
};

-- Clickable (buttons) and draggable anywhere off the buttons; position saved on release.
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground);

local function now() return ashita.time.get_tick64() / 1000; end

local function cstr(data, off, n) -- fixed-size, NUL-padded name
    local s = data:sub(off + 1, off + n);
    return s:match('^[^%z]*') or '';
end

local names = {};
local function item_name(id)
    local n = names[id];
    if (n == nil) then
        local r = AshitaCore:GetResourceManager():GetItemById(id);
        n = (r ~= nil and r.Name ~= nil and r.Name[1] ~= nil and r.Name[1] ~= '') and r.Name[1] or ('item ' .. id);
        names[id] = n;
    end
    return n;
end

-- Your boxes' bags (party.lua crew data: MeebUI on each box): free inventory slots, Rare pool items held. nil: unknown.
local function crew_bag(name)
    local party = package.loaded['modules/party'];
    if (party == nil or party.crew_bag == nil) then return nil; end
    return party.crew_bag(name);
end

local function new_hist(key, item, seen)
    return { key = key, item = item, seen = seen, lots = {}, pass = {} };
end

------------------------------------------------------------
-- lot / pass (outgoing)
------------------------------------------------------------
-- One at a time, 0.3 s apart: Lot all / Pass all sent every slot's packet in one frame and none took (dev 12-18);
-- the game's own menu acts on one item at a time.
local outq, outbusy = {}, false;

-- /meebui pool trace: chat lines for every 0x041 / 0x042 (the game's own menu and meeb's), the server's 0x0D3, and
-- the message packets (0x029 / 0x02A / 0x053, raw bytes 0x04-0x1F) for 5 s after one: one test shows what the game
-- itself sends for a lot and what the server answers. Session only, off by default.
local trace = false;
local trace_in;            -- (defined with the packet handlers)
local trace_until = 0;    -- message packets are printed until then
local trace_msgs = 0;     -- message lines printed in that window (max 8)
-- What the game's own 0x041 put in PropertyItemIndex, relative to the first empty inventory slot: shown by the trace
-- only. meeb sends 0 there, as LootWhore (ThornyFFXI/Lootwhore helpers.cpp LotItem: byte 4 = pool slot, rest 0),
-- which lots on dev's retail setup (dev 12-22).
local prop_add = nil;     -- nil: not seen yet; a number, or 'zero' (the game sent 0)
-- No server answer: send again, as LootWhore (5 s lockout, MaxRetry 3: Structs.h / helpers.cpp / logic.cpp).
local RETRY_SECS, RETRY_MAX = 5, 3;
local send;               -- (below: the retry in send_next calls it)
local sent_last = nil;    -- { id, pool slot, t }: meeb's last injection (in case e.injected is not set)
local function tr(fmt, ...) if (trace) then print(('[MeebUI] pool trace: ' .. fmt):fmt(...)); end end

-- first empty inventory slot from 1 (0: none). Slots read through 80: Inventory can hold an item at slot = size
-- (dev 12-19 Apollyon, bd47791), so size - 1 alone could call a bag full that has its last slot free.
local function first_empty()
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    if (inv == nil) then return 0, 0; end
    local max = inv:GetContainerCountMax(0) or 0;
    for i = 1, math.min(max, 80) do
        local it = inv:GetContainerItem(0, i);
        if (it == nil or it.Id == 0) then return i, max; end
    end
    return 0, max;
end

local function send_next()
    local j = table.remove(outq, 1);
    if (j == nil) then outbusy = false; return; end
    -- 0x041 as LootWhore sends it (helpers.cpp LotItem): +0x04 pool slot, +0x05 PropertyItemIndex 0. XiPackets says the
    -- client puts its first empty inventory slot there; LootWhore's 0 lots on retail (dev 12-22), so 0 it is. A full
    -- inventory: the lot isn't sent (the server takes no lot then).
    local prop, fe, max = 0, 0, 0;
    if (j[1] == 0x41) then
        fe, max = first_empty();
        if (fe == 0) then
            print('[MeebUI] Treasure pool: your inventory is full, so the lot was not sent.');
            tr('lot on pool slot %d not sent: no empty inventory slot (size %d)', j[2], max);
            (function () send_next(); end):once(0.3);
            return;
        end
    end
    local it = AshitaCore:GetMemoryManager():GetInventory():GetTreasurePoolItem(j[2]);
    local id = (it ~= nil) and it.ItemId or 0;
    if (j[1] == 0x41) then
        tr('meeb sends 0x041 lot: pool slot %d (%s), inventory slot byte %d (first empty %d, size %d), try %d',
            j[2], (id ~= 0 and id ~= 65535) and item_name(id) or 'empty', prop, fe, max, j[3] or 1);
    else
        tr('meeb sends 0x042 pass: pool slot %d (%s), try %d', j[2], (id ~= 0 and id ~= 65535) and item_name(id) or 'empty',
            j[3] or 1);
    end
    trace_until, trace_msgs = now() + 5, 0;
    sent_last = { j[1], j[2], now(), prop };
    AshitaCore:GetPacketManager():AddOutgoingPacket(j[1], { j[1], 0x04, 0x00, 0x00, j[2], prop, 0x00, 0x00 });
    -- in 5 s: the slot still holds that item and shows no lot / pass of ours -> again (3 sends at most)
    local slot, op, n = j[2], j[1], j[3] or 1;
    if (id ~= 0 and id ~= 65535) then
        (function ()
            local it2 = AshitaCore:GetMemoryManager():GetInventory():GetTreasurePoolItem(slot);
            if (it2 == nil or it2.ItemId ~= id or (it2.Lot or 0) ~= 0) then return; end
            if (n >= RETRY_MAX) then
                print(('[MeebUI] Treasure pool: the server did not take the %s on %s (%d tries).')
                    :fmt((op == 0x41) and 'lot' or 'pass', item_name(id), n));
                return;
            end
            tr('no answer for %s on pool slot %d after %d s: sending again', (op == 0x41) and 'lot' or 'pass', slot, RETRY_SECS);
            send(op, slot, n + 1);
        end):once(RETRY_SECS);
    end
    (function () send_next(); end):once(0.3);
end
send = function (id, slot, try)
    for _, j in ipairs(outq) do if (j[1] == id and j[2] == slot) then return; end end   -- (already queued)
    outq[#outq + 1] = { id, slot, try };
    if (not outbusy) then outbusy = true; send_next(); end
end
local function lot(slot)
    if (fake()) then tr('Lot on pool slot %d: demo / sample rows, nothing sent', slot); return; end
    send(0x41, slot);
end
local function pass(slot)
    if (fake()) then tr('Pass on pool slot %d: demo / sample rows, nothing sent', slot); return; end
    send(0x42, slot);
end

------------------------------------------------------------
-- mine: lot here, the other characters pass (header: trigger / send / receive)
------------------------------------------------------------
local WANT_SECS = 10;    -- a /meebui pool mine lot waits this long for the server's 0x0D3
local OUT_WAIT  = 0.2;   -- s to gather a Lot all's confirmations into one /mso
local want = {};         -- slot -> { item, t }: lotted by /meebui pool mine
local outq, outAt = {}, nil; -- slot -> item: our confirmed lots, not sent yet

local function queue_pass(slot, item)
    outq[slot] = item;
    if (outAt == nil) then outAt = now(); end
end

local function flush()
    if (outAt == nil or now() - outAt < OUT_WAIT) then return; end
    outAt = nil;
    local parts = {};
    for slot, item in pairs(outq) do parts[#parts + 1] = slot .. ':' .. item; outq[slot] = nil; end
    table.sort(parts);
    local me = AshitaCore:GetMemoryManager():GetParty():GetMemberName(0);
    if (#parts == 0 or me == nil or me == '') then return; end
    AshitaCore:GetChatManager():QueueCommand(-1, ('/mso /meebui pool passfor %s %s'):fmt(me, table.concat(parts, ' ')));
end

local function pool_item(slot) -- id in that pool slot (0: none)
    local it = AshitaCore:GetMemoryManager():GetInventory():GetTreasurePoolItem(slot);
    local id = (it ~= nil) and it.ItemId or 0;
    if (id == nil or id == 65535) then id = 0; end
    return id, it;
end

-- /meebui pool mine [item]: every item (or those whose name contains it) not passed here: lot it, then the others pass
local function mine(filter)
    if (demo) then return 'Treasure pool demo is on (/meebui pool demo): nothing sent.'; end
    local got = {};
    for slot = 0, 9 do
        local id, it = pool_item(slot);
        local nm = (id > 0) and item_name(id) or nil;
        if (nm ~= nil and (filter == nil or nm:lower():find(filter, 1, true) ~= nil)) then
            local my = it.Lot or 0;
            if (my == 0) then
                want[slot] = { item = id, t = now() };
                send(0x41, slot);
                got[#got + 1] = nm;
            elseif (my ~= 65535) then -- lotted already: only the others' pass
                queue_pass(slot, id);
                got[#got + 1] = nm;
            end
        end
    end
    if (#got == 0) then
        return (filter ~= nil) and ('Treasure pool: nothing to lot matching "%s".'):fmt(filter) or 'Treasure pool: nothing to lot.';
    end
    return 'Mine: ' .. table.concat(got, ', ') .. ' (your other characters pass once the lot lands).';
end

-- the pool window's Mine on one item: lot it (not acted yet) or, lotted already, only the others' pass
local function mine_slot(slot)
    if (fake()) then return; end
    local id, it = pool_item(slot);
    if (id == 0) then return; end
    local my = it.Lot or 0;
    if (my == 0) then
        want[slot] = { item = id, t = now() };
        send(0x41, slot);
    elseif (my ~= 65535) then
        queue_pass(slot, id);
    end
end

-- /meebui pool passfor <lotter> <slot>:<item> ...: run here by the lotter's /mso
local function pass_for(args)
    local who = args[4];
    if (who == nil) then return nil; end
    local party = AshitaCore:GetMemoryManager():GetParty();
    local zone, lw, ok = party:GetMemberZone(0), who:lower(), false;
    for i = 1, 17 do
        local nm = party:GetMemberName(i);
        if (party:GetMemberIsActive(i) ~= 0 and nm ~= nil and nm:lower() == lw and party:GetMemberZone(i) == zone) then
            ok = true;
            break;
        end
    end
    if (not ok) then return nil; end -- another party or zone: another pool, its slot numbers are not ours
    local done = {};
    for i = 5, #args do
        local s, n = args[i]:match('^(%d+):(%d+)$');
        local slot, item = tonumber(s), tonumber(n);
        if (slot ~= nil and slot < 10) then
            local id, it = pool_item(slot);
            if (id > 0 and id == item and (it.Lot or 0) == 0) then
                send(0x42, slot);
                done[#done + 1] = item_name(id);
            end
        end
    end
    if (#done == 0) then return nil; end
    return ('Passed for %s: %s.'):fmt(who, table.concat(done, ', '));
end

------------------------------------------------------------
-- packets
------------------------------------------------------------
local function hex(d, a, b)
    local t = {};
    for i = a + 1, math.min(b, #d) do t[#t + 1] = ('%02X'):format(d:byte(i)); end
    return table.concat(t, ' ');
end

-- /meebui pool trace, incoming: every 0x0D3 (XiPackets GP_SERV_COMMAND_TROPHY_SOLUTION fields as the header above),
-- and 0x029 / 0x02A / 0x053 raw for 5 s after a lot / pass went out (a refused lot may answer with a message).
trace_in = function (e)
    if (e.id == 0x00D3) then
        local d = e.data;
        if (#d < 0x36) then tr('server 0x0D3 (short, %d bytes): %s', #d, hex(d, 0, #d)); return; end
        local sid  = struct.unpack('I4', d, 0x08 + 1);
        local pt   = struct.unpack('h', d, 0x12 + 1);
        local slot = struct.unpack('B', d, 0x14 + 1);
        local jf   = struct.unpack('B', d, 0x15 + 1);
        local mine = (sid ~= 0 and sid == AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0));
        tr('server 0x0D3: pool slot %d, by %s%s, point %d (%s), judged %d', slot, cstr(d, 0x26, 16),
            mine and ' (you)' or '', pt, (pt < 0) and 'pass' or 'lot', jf);
    elseif ((e.id == 0x0029 or e.id == 0x002A or e.id == 0x0053) and now() < trace_until and trace_msgs < 8) then
        trace_msgs = trace_msgs + 1;
        tr('server 0x%03X: %s', e.id, hex(e.data, 4, 0x20));
    end
end

-- /meebui pool trace, outgoing: every 0x041 / 0x042 (the game's own treasure menu and meeb's), and what the game's own
-- 0x041 put in PropertyItemIndex (prop_add, for the trace only).
function M.packet_out(e)
    if (e.id ~= 0x041 and e.id ~= 0x042) then return; end
    local d = e.data;
    if (d == nil or #d < 6) then return; end
    local slot = d:byte(0x04 + 1);
    local own = (e.injected == true)
        or (sent_last ~= nil and sent_last[1] == e.id and sent_last[2] == slot and now() - sent_last[3] < 1
            and (e.id ~= 0x041 or d:byte(0x05 + 1) == sent_last[4]));
    if (e.id == 0x041) then
        local prop = d:byte(0x05 + 1);
        local fe, max = first_empty();
        if (not own and fe > 0) then
            local add = (prop == 0) and 'zero' or (prop - fe);   -- 'zero': the game sent 0, meeb sends 0 too
            if (add ~= prop_add) then
                prop_add = add;
                tr('the game\'s own lot sends %s (meeb sends 0, as LootWhore)', (add == 'zero') and '0' or ('first empty slot %+d'):fmt(add));
            end
        end
        tr('%s 0x041 lot out: pool slot %d, inventory slot byte %d (first empty now %d, size %d); bytes %s',
            own and 'injected' or 'game', slot, prop, fe, max, hex(d, 0, #d));
    else
        tr('%s 0x042 pass out: pool slot %d; bytes %s', own and 'injected' or 'game', slot, hex(d, 0, #d));
    end
    trace_until, trace_msgs = now() + 5, 0;
end
function M.packet_in(e)
    if (e.id == 0x000A or e.id == 0x00D2 or e.id == 0x00D3) then idle_next = 0; end
    if (trace) then trace_in(e); end
    if (e.id == 0x000A) then
        zoned_at = now();
        want, outq, outAt = {}, {}, nil; -- a new zone, a new pool
    elseif (e.id == 0x00D2) then
        local d = e.data;   -- each e.data read copies the packet: once
        local item = struct.unpack('H', d, 0x10 + 1);
        local slot = struct.unpack('B', d, 0x14 + 1);
        if (item ~= 0 and slot < 10 and now() - zoned_at > ZONE_GRACE) then
            fresh[slot] = { item = item, t = now() };
        end
    elseif (e.id == 0x00D3) then
        local d = e.data;
        local slot = struct.unpack('B', d, 0x14 + 1);
        if (slot >= 10) then return; end
        if (struct.unpack('B', d, 0x15 + 1) >= 1) then -- judged: won, lost or cleared
            hist[slot], fresh[slot], want[slot], outq[slot] = nil, nil, nil, nil;
            return;
        end
        local sid  = struct.unpack('I4', d, 0x08 + 1);
        local pt   = struct.unpack('h', d, 0x12 + 1);
        local name = cstr(d, 0x26, 16);
        if (sid == 0 or name == '') then return; end
        if (pt >= 0 and sid == AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0)) then -- our lot landed
            local w = want[slot];
            want[slot] = nil;
            if ((cfg ~= nil and cfg.pool_mine) or (w ~= nil and now() - w.t < WANT_SECS)) then
                local id = pool_item(slot);
                if (id == 0 and w ~= nil) then id = w.item; end
                if (id > 0) then queue_pass(slot, id); end
            end
        end
        local h = hist[slot];
        if (h == nil) then h = new_hist(nil, 0, nil); h.made = now(); hist[slot] = h; end -- memory catches up next frame
        if (pt < 0) then
            h.lots[sid], h.pass[sid] = nil, name;
        else
            h.lots[sid], h.pass[sid] = { name = name, lot = pt }, nil;
        end
    end
end

------------------------------------------------------------
-- memory read (once per frame)
------------------------------------------------------------
local rows = {};  -- reused: { slot, h, my, lead, leadLot }

local function read_pool()
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local n = 0;
    for slot = 0, 9 do
        local it = inv:GetTreasurePoolItem(slot);
        local id = (it ~= nil) and it.ItemId or 0;
        if (id ~= nil and id > 0 and id ~= 65535) then
            gone[slot] = 0;
            local key = id .. ':' .. tostring(it.DropTime);
            local h = hist[slot];
            -- (a key-less one older than 5 s is stale: lots for an item that already left, not this new one's)
            if (h ~= nil and h.key == nil and (h.item == id or (h.item == 0 and now() - (h.made or 0) < 5))) then
                h.key, h.item = key, id; -- lots arrived before memory showed the item
            end
            if (h == nil or h.key ~= key) then
                local f = fresh[slot];
                local seen = (f ~= nil and f.item == id) and f.t or nil;
                h = new_hist(key, id, seen);
                hist[slot] = h;
            end
            local f = fresh[slot];
            if (h.seen == nil and f ~= nil and f.item == id) then h.seen = f.t; end
            fresh[slot] = nil;
            n = n + 1;
            local r = rows[n] or {};
            rows[n] = r;
            r.slot, r.h, r.my = slot, h, it.Lot or 0; -- one item per slot: three crystals are three slots (XiPackets 0x0D2 TrophyItemNum)
            r.lead = (it.WinningEntityName ~= nil) and tostring(it.WinningEntityName):match('^[^%z]*') or '';
            r.leadLot = it.WinningLot or 0;
        else
            gone[slot] = (gone[slot] or 0) + 1;
            if (gone[slot] >= GONE_READS and hist[slot] ~= nil and hist[slot].key ~= nil) then hist[slot] = nil; end
        end
    end
    for i = n + 1, #rows do rows[i] = nil; end
    return n;
end

------------------------------------------------------------
-- demo rows (/meebui pool demo)
------------------------------------------------------------
local function demo_rows()
    local t = now();
    local function H(id, seen, lots, passes, n)
        local h = new_hist('demo' .. id .. ':' .. (n or 1), id, seen);
        for i, l in ipairs(lots) do h.lots[i] = { name = l[1], lot = l[2] }; end
        for i, p in ipairs(passes) do h.pass[100 + i] = p; end
        return h;
    end
    -- Member1 = you (same placeholder names as the party list setup)
    rows[1] = { slot = 0, my = 0, lead = 'Member3', leadLot = 912,
        h = H(16555, t - 40, { { 'Member3', 912 }, { 'Member4', 455 } }, { 'Member6' }) };
    rows[2] = { slot = 1, my = 65535, lead = '', leadLot = 0,
        h = H(13014, t - 250, {}, { 'Member2', 'Member5' }) };
    -- three of the same drop: three slots, one item each (the pool never stacks them)
    for i = 0, 2 do
        rows[3 + i] = { slot = 2 + i, my = 0, lead = '', leadLot = 0, h = H(844, t - 15, {}, {}, i + 1) };
    end
    for i = 6, #rows do rows[i] = nil; end
    return 5;
end

------------------------------------------------------------
-- draw: the meebTimers look. Theme plate + stripe, outlined text, the item's icon, the 5 minutes as a draining
-- bar, small pill buttons. Laid out on the window's draw list; each button is an InvisibleButton over its pill, so
-- the window still drags from anywhere off them.
------------------------------------------------------------
local V1, V2, UV0, UV1, VS = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 }, { 0, 0 };
local U = {};                                 -- COL as U32 for outlined text (M.render, every frame)
local TRACK  = theme.u32(0, 0, 0, 130);
local SEP    = theme.u32(255, 255, 255, 34);
local BTN = { lot = theme.u32(70, 150, 80), pass = theme.u32(95, 95, 108), all = ACCENT };
local tip = nil;                              -- tooltip asked for this frame (shown once, after the rows)

local function rect(dl, x1, y1, x2, y2, c, r)
    V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y2;
    if (r) then DL.AddRectFilled(dl, V1, V2, c, r); else DL.AddRectFilled(dl, V1, V2, c); end
end

local clip = nil;   -- { y1, y2 } while drawing the scrolled item list: rows scrolled out of it aren't hovered
local function hovering(x1, y1, x2, y2)
    if (not imgui.IsWindowHovered()) then return false; end
    local mx, my = imgui.GetMousePos();
    if (clip ~= nil and (my < clip[1] or my >= clip[2])) then return false; end
    return mx >= x1 and mx < x2 and my >= y1 and my < y2;
end

-- item icon: the client's own bitmap (IItem.Bitmap / ImageSize, Ashita v4 SDK), as modules/equipwin.lua loads it
local icons = {};
local function icon(id)
    local e = icons[id];
    if (e ~= nil) then return e or nil; end
    icons[id] = false;
    local dev = d3d8.get_device();
    local res = AshitaCore:GetResourceManager():GetItemById(id);
    if (dev == nil or res == nil or res.Bitmap == nil or (res.ImageSize or 0) <= 0) then return nil; end
    local tp = ffi.new('IDirect3DTexture8*[1]');
    if (ffi.C.D3DXCreateTextureFromFileInMemoryEx(dev, res.Bitmap, res.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
        ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, nil, nil, tp) ~= ffi.C.S_OK) then
        return nil;
    end
    local t = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', tp[0]));
    e = { tex = t, ptr = tonumber(ffi.cast('uint32_t', t)) };
    icons[id] = e;
    return e;
end

-- s cut to max px (ending '..'); cached per text, width and font size
local fitc, fitn = {}, 0;
local function fit(s, max)
    local key = s .. '\0' .. math.floor(max) .. '\0' .. imgui.GetFontSize();
    local v = fitc[key];
    if (v ~= nil) then return v; end
    v = s;
    if (imgui.CalcTextSize(v) > max) then
        local n = #s;
        while (n > 1 and imgui.CalcTextSize(s:sub(1, n) .. '..') > max) do n = n - 1; end
        v = (s:sub(1, n):gsub('%s+$', '')) .. '..';
    end
    fitn = fitn + 1;
    if (fitn > 500) then fitc, fitn = {}, 0; end
    fitc[key] = v;
    return v;
end

-- a pill button at x, y (h tall); returns clicked, its width. Nothing is drawn behind a fake() row's send.
local function pill(dl, id, label, x, y, h, col, hint)
    local tw, th = imgui.CalcTextSize(label);
    local w = tw + theme.px(12);
    V1[1], V1[2] = x, y;
    imgui.SetCursorScreenPos(V1);
    VS[1], VS[2] = w, h;
    local hit = imgui.InvisibleButton(id, VS);
    local hov = imgui.IsItemHovered();
    local r = theme.px(3);
    rect(dl, x, y, x + w, y + h, theme.scale_alpha(col, hov and 1.0 or 0.6), r);
    if (hov) then
        V1[1], V1[2], V2[1], V2[2] = x, y, x + w, y + h;
        DL.AddRect(dl, V1, V2, U.item, r, 0, 1.0);
        if (hint ~= nil) then tip = hint; end
    end
    theme.text_outlined(dl, math.floor(x + (w - tw) / 2), math.floor(y + (h - th) / 2), U.item, label);
    return hit, w;
end
local function pill_w(label) return imgui.CalcTextSize(label) + theme.px(12); end

-- Text pieces flowing left to right from (x, y), a new line when the next does not fit in w px; a piece wider than
-- the line is cut to it. Returns the piece's rect (hover tips).
local fl = { x0 = 0, x = 0, y = 0, w = 0, lh = 0, first = true };
local function flow_start(x, y, w, lh) fl.x0, fl.x, fl.y, fl.w, fl.lh, fl.first = x, x, y, w, lh, true; end
local function flow(dl, col, s)
    local gap = theme.px(8);
    local w = imgui.CalcTextSize(s);
    if (w > fl.w) then s = fit(s, fl.w); w = imgui.CalcTextSize(s); end
    if (fl.first) then
        fl.first = false;
    elseif (fl.x + gap + w <= fl.x0 + fl.w) then
        fl.x = fl.x + gap;
    else
        fl.x, fl.y = fl.x0, fl.y + fl.lh;
    end
    local x1, y1 = fl.x, fl.y;
    theme.text_outlined(dl, x1, y1, col, s);
    fl.x = fl.x + w;
    return x1, y1, x1 + w, y1 + fl.lh;
end

local list = {};
local function sorted_lots(h)
    for i = #list, 1, -1 do list[i] = nil; end
    for _, l in pairs(h.lots) do list[#list + 1] = l; end
    table.sort(list, function (a, b) return a.lot > b.lot; end);
    return list;
end

-- [Mine] [Lot] [Pass] (or your lot / Passed), right to left from xr; returns the x left of them
local function act_pills(dl, r, sid, y, bh, xr, ty)
    local bx = xr;
    if (r.my ~= 65535) then
        bx = bx - pill_w('Pass');
        if (pill(dl, '##meebui_pool_pass' .. sid, 'Pass', bx, y, bh, BTN.pass)) then pass(r.slot); end
        bx = bx - theme.px(4);
    end
    if (r.my == 0) then
        bx = bx - pill_w('Lot');
        if (pill(dl, '##meebui_pool_lot' .. sid, 'Lot', bx, y, bh, BTN.lot)) then lot(r.slot); end
        bx = bx - theme.px(4);
    end
    if (r.my ~= 65535) then
        bx = bx - pill_w('Mine');
        if (pill(dl, '##meebui_pool_mine' .. sid, 'Mine', bx, y, bh, BTN.all, (r.my == 0)
            and 'Lot here; your other characters pass it once the lot lands (MultiSend)'
            or 'Your other characters pass it (MultiSend)')) then mine_slot(r.slot); end
        bx = bx - theme.px(6);
    end
    if (r.my ~= 0) then
        local s = (r.my == 65535) and 'Passed' or ('Lotted ' .. r.my);
        bx = bx - imgui.CalcTextSize(s);
        theme.text_outlined(dl, bx, ty, (r.my == 65535) and U.pass or U.me, s);
        bx = bx - theme.px(8);
    end
    return bx;
end

-- One item: icon | name ... [Mine] [Lot] [Pass] (or your lot / Passed), the draining bar and time left, then who lotted
-- (high to low: leader gold, you green), who passed, and how many still to act. Returns the y under it.
local function draw_row(dl, r, party, myName, myZone, x0, y, W, lh)
    local h = r.h;
    local fs = imgui.GetFontSize();
    local isz = lh * 2 - theme.px(2);           -- icon: the name line and the bar line
    local tx = x0 + isz + theme.px(6);           -- text column
    local xr = x0 + W;
    local sid = tostring(r.slot);

    -- line 1, right to left: [Mine] [Lot] [Pass] (or your lot / Passed)
    local ty = y + math.floor((lh - fs) / 2);
    local bx = act_pills(dl, r, sid, y, lh, xr, ty);

    -- icon (two lines tall) and name
    local ic = icon(h.item);
    if (ic ~= nil) then
        V1[1], V1[2], V2[1], V2[2] = x0, y, x0 + isz, y + isz;
        DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
    else
        rect(dl, x0, y, x0 + isz, y + isz, TRACK, theme.px(3));
    end
    local name = item_name(h.item);
    local shown = fit(name, math.max(theme.px(20), bx - tx));
    theme.text_outlined(dl, tx, ty, U.item, shown);
    if (shown ~= name and hovering(x0, y, bx, y + lh)) then tip = name; end

    -- line 2: the 5 minutes draining, time left at its right (unknown start: neither)
    local left = (h.seen ~= nil) and math.max(0, POOL_SECS - (now() - h.seen)) or nil;
    local y2 = y + lh;
    if (left ~= nil) then
        local t = ('%d:%02d'):fmt(math.floor(left / 60), math.floor(left % 60));
        local tw = imgui.CalcTextSize(t);
        local urgent = left < 60;
        theme.text_outlined(dl, xr - tw, y2 + math.floor((lh - fs) / 2), urgent and U.urgent or U.timer, t);
        local bw = xr - tw - theme.px(8) - tx;
        local bt = y2 + math.floor((lh - theme.px(5)) / 2);
        rect(dl, tx, bt, tx + bw, bt + theme.px(5), TRACK, theme.px(2));
        local f = left / POOL_SECS;
        if (f > 0) then rect(dl, tx, bt, tx + bw * f, bt + theme.px(5), urgent and U.urgent or ACCENT, theme.px(2)); end
    end

    -- who acted
    flow_start(tx, y + isz + theme.px(2), xr - tx, lh);
    local acted, any = {}, false;
    local lots = sorted_lots(h);
    local mineShown = false;
    for i = 1, #lots do
        local l = lots[i];
        acted[l.name] = true;
        local col = (l.name == myName) and U.me or ((l.name == r.lead or (i == 1 and r.lead == '')) and U.lead or U.lot);
        if (l.name == myName) then mineShown = true; end
        flow(dl, col, ('%s %d'):fmt(l.name, l.lot)); any = true;
    end
    if (not mineShown and r.my > 0 and r.my < 65535) then -- own lot from memory (e.g. made before MeebUI saw it)
        flow(dl, U.me, ('%s %d'):fmt(myName, r.my)); any = true; acted[myName] = true;
    end
    if (#lots == 0 and r.lead ~= '' and r.leadLot > 0 and not acted[r.lead]) then
        flow(dl, U.lead, ('%s %d'):fmt(r.lead, r.leadLot)); any = true; acted[r.lead] = true;
    end
    local ps = {};
    for _, nm in pairs(h.pass) do acted[nm] = true; ps[#ps + 1] = nm; end
    if (r.my == 65535 and not acted[myName]) then acted[myName] = true; ps[#ps + 1] = myName; end -- own pass (memory)
    if (#ps > 0) then
        table.sort(ps);
        local x1, y1, x2, y2 = flow(dl, U.pass, (#ps <= 2) and ('pass ' .. table.concat(ps, ', ')) or (#ps .. ' passed'));
        if (#ps > 2 and hovering(x1, y1, x2, y2)) then tip = 'Passed: ' .. table.concat(ps, ', '); end
        any = true;
    end
    if (party ~= nil and not fake()) then
        -- members in this zone still to act; trusts (entity index 1792+, XiPackets 0x00E: spawnables) never lot.
        -- Of those, your boxes that can't lot it: a full inventory, or a Rare item they already hold.
        local w, cant = {}, {};
        for i = 0, 17 do
            if (party:GetMemberIsActive(i) ~= 0 and party:GetMemberZone(i) == myZone
                and party:GetMemberTargetIndex(i) < 1792) then
                local nm = party:GetMemberName(i);
                if (nm ~= nil and nm ~= '' and not acted[nm]) then
                    w[#w + 1] = nm;
                    local free, rare = crew_bag(nm);
                    if (free == 0) then cant[#cant + 1] = nm .. ' (full)';
                    elseif (rare ~= nil and rare[h.item]) then cant[#cant + 1] = nm .. ' (has one)'; end
                end
            end
        end
        if (#w > 0) then -- a count; the names on hover (an alliance's 17 names were most of the window)
            local x1, y1, x2, y2 = flow(dl, U.wait, ('%d waiting'):fmt(#w));
            if (hovering(x1, y1, x2, y2)) then tip = 'Still to lot or pass: ' .. table.concat(w, ', '); end
            any = true;
        end
        if (#cant > 0) then flow(dl, U.cant, "can't: " .. table.concat(cant, ', ')); any = true; end
    end
    if (not any) then flow(dl, U.wait, 'no lots yet'); end
    return fl.y + lh;
end

-- Free inventory slots of your boxes in this zone, when two or more report them (MeebUI crew data).
local function draw_free(dl, party, myZone, x0, y, W, lh)
    if (party == nil or fake()) then return y; end
    local names, free = {}, {};
    for i = 0, 17 do
        if (party:GetMemberIsActive(i) ~= 0 and party:GetMemberZone(i) == myZone) then
            local nm = party:GetMemberName(i);
            local f = crew_bag(nm);
            if (f ~= nil) then names[#names + 1], free[#names + 1] = nm, f; end
        end
    end
    if (#names < 2) then return y; end
    rect(dl, x0, y, x0 + W, y + 1, SEP);
    flow_start(x0, y + theme.px(4), W, lh);
    flow(dl, U.wait, 'Free slots');
    for i = 1, #names do flow(dl, (free[i] == 0) and U.cant or U.lot, ('%s %d'):fmt(names[i], free[i])); end
    return fl.y + lh;
end

-- Your boxes in this zone with a full inventory, for the summary: their name (one) or how many.
local function full_boxes(party, myZone)
    if (party == nil or fake()) then return nil; end
    local first, n = nil, 0;
    for i = 0, 17 do
        if (party:GetMemberIsActive(i) ~= 0 and party:GetMemberZone(i) == myZone) then
            local nm = party:GetMemberName(i);
            if (crew_bag(nm) == 0) then n = n + 1; first = first or nm; end
        end
    end
    if (n == 0) then return nil; end
    return (n == 1) and (first .. ' full') or (n .. ' full');
end

-- title row: name, item count; right: Lot all (items you have not acted on) / Pass all (a second click within 3 s)
local function draw_title(dl, n, x0, y, W, lh)
    local fs = imgui.GetFontSize();
    local ty = y + math.floor((lh - fs) / 2);
    local mineOn = (cfg.pool_mine == true);
    local confirm = (now() - passAllAt) < 3;
    local pl = confirm and 'Pass all? again' or 'Pass all';
    -- the title on a line of its own when it and the buttons don't fit on one (dev 12-17 on 1512: "D..")
    local full = fake() and 'Pool (demo)' or (mineOn and 'Pool - others pass' or 'Treasure pool');
    local need = imgui.CalcTextSize(full) + theme.px(8) + pill_w(pl) + pill_w('Lot all') + pill_w('Mine all') + theme.px(8);
    local y0 = y;
    if (need > W) then y = y + lh; end
    local bx = x0 + W - pill_w(pl);
    if (pill(dl, '##meebui_pool_passall', pl, bx, y, lh, confirm and BTN.lot or BTN.pass,
        'Pass every item you have not passed (click twice)')) then
        if (confirm) then
            passAllAt = -100;
            for i = 1, n do if (rows[i].my ~= 65535) then pass(rows[i].slot); end end
        else
            passAllAt = now();
        end
    end
    bx = bx - theme.px(4) - pill_w('Lot all');
    if (pill(dl, '##meebui_pool_lotall', 'Lot all', bx, y, lh, BTN.lot, 'Lot every item you have not acted on')) then
        for i = 1, n do if (rows[i].my == 0) then lot(rows[i].slot); end end
    end
    bx = bx - theme.px(4) - pill_w('Mine all');
    if (pill(dl, '##meebui_pool_mineall', 'Mine all', bx, y, lh, BTN.all,
        'Lot every item here; your other characters pass each once its lot lands (MultiSend)')) then
        if (not fake()) then mine(nil); end
    end
    -- title (shortened, then the count, as room allows)
    local room = (y ~= y0) and W or (bx - theme.px(8) - x0);
    y, ty = y0, y0 + math.floor((lh - fs) / 2);
    local title = full;
    if (imgui.CalcTextSize(title) > room) then title = fake() and 'Demo' or 'Pool'; end
    title = fit(title, room);
    theme.text_outlined(dl, x0, ty, U.title, title);
    local tw = imgui.CalcTextSize(title);
    if (mineOn and hovering(x0, y, x0 + tw, y + lh)) then
        tip = 'A lot here makes your other characters pass that item (MultiSend). /meebui pool mine off';
    end
    local cnt = (n == 1) and '1 item' or (n .. ' items');
    if (tw + theme.px(8) + imgui.CalcTextSize(cnt) <= room) then
        theme.text_outlined(dl, x0 + tw + theme.px(8), ty, U.timer, cnt);
    end
    return y + ((need > W) and lh * 2 + theme.px(2) or lh);
end

-- One item on one line, for a pool of more than FULL_ROWS items (dev 12-17: "like 4 max ... a consolidated view that
-- fits 10 items (max per game)"): icon | name ... top lot | time left | [Mine] [Lot] [Pass], a thin draining line under
-- it; who lotted and passed on hover.
local FULL_ROWS = 4;
local full_h = 0;   -- the full rows' height last frame
local NOBORDER = ((ashita.interface_version or 0) >= 4.3) and 0 or false;   -- BeginChild's border argument (as choicewin)
local function draw_row_compact(dl, r, myName, x0, y, W, lh)
    local h = r.h;
    local fs = imgui.GetFontSize();
    local isz = lh - theme.px(2);
    local tx = x0 + isz + theme.px(6);
    local xr = x0 + W;
    local ty = y + math.floor((lh - fs) / 2);
    -- Mine / Lot / Pass only on the line under the mouse, so the names have the width (dev 12-17 on 1512:
    -- "Phoen..", "R.. M.."); other lines show your lot or Passed
    local bx = xr;
    if (hovering(x0, y, xr, y + lh + theme.px(2))) then
        bx = act_pills(dl, r, tostring(r.slot), y, lh, xr, ty);
    elseif (r.my ~= 0) then
        local st = (r.my == 65535) and 'Passed' or ('Lotted ' .. r.my);
        bx = bx - imgui.CalcTextSize(st);
        theme.text_outlined(dl, bx, ty, (r.my == 65535) and U.pass or U.me, st);
        bx = bx - theme.px(8);
    end
    local left = (h.seen ~= nil) and math.max(0, POOL_SECS - (now() - h.seen)) or nil;
    if (left ~= nil) then
        local t = ('%d:%02d'):fmt(math.floor(left / 60), math.floor(left % 60));
        bx = bx - imgui.CalcTextSize(t);
        theme.text_outlined(dl, bx, ty, (left < 60) and U.urgent or U.timer, t);
        bx = bx - theme.px(8);
        local f = left / POOL_SECS;
        if (f > 0) then rect(dl, tx, y + lh - theme.px(1), tx + (xr - tx) * f, y + lh + theme.px(1), (left < 60) and U.urgent or ACCENT); end
    end
    local lots = sorted_lots(h);
    local top = lots[1];
    local ts = nil;
    if (top ~= nil) then ts = ('%s %d'):fmt(top.name, top.lot);
    elseif (r.lead ~= '' and r.leadLot > 0) then ts = ('%s %d'):fmt(r.lead, r.leadLot); end
    if (ts ~= nil and r.my == 0) then   -- (your own lot already shows as Lotted N)
        local room = math.max(theme.px(20), (bx - tx) * 0.45);
        ts = fit(ts, room);
        bx = bx - imgui.CalcTextSize(ts);
        theme.text_outlined(dl, bx, ty, (top ~= nil and top.name == myName) and U.me or U.lead, ts);
        bx = bx - theme.px(8);
    end
    local ic = icon(h.item);
    if (ic ~= nil) then
        V1[1], V1[2], V2[1], V2[2] = x0, y + theme.px(1), x0 + isz, y + theme.px(1) + isz;
        DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
    else
        rect(dl, x0, y + theme.px(1), x0 + isz, y + theme.px(1) + isz, TRACK, theme.px(3));
    end
    local name = item_name(h.item);
    theme.text_outlined(dl, tx, ty, U.item, fit(name, math.max(theme.px(20), bx - tx)));
    if (hovering(x0, y, bx, y + lh)) then
        local parts = { name };
        if (#lots > 0) then
            local l = {};
            for i = 1, #lots do l[i] = ('%s %d'):fmt(lots[i].name, lots[i].lot); end
            parts[#parts + 1] = 'Lots: ' .. table.concat(l, ', ');
        end
        local ps = {};
        for _, nm in pairs(h.pass) do ps[#ps + 1] = nm; end
        if (#ps > 0) then table.sort(ps); parts[#parts + 1] = 'Passed: ' .. table.concat(ps, ', '); end
        if (#parts == 1) then parts[2] = 'No lots yet'; end
        tip = table.concat(parts, '\n');
    end
    return y + lh + theme.px(2);
end

-- the whole window's content from the cursor: title, items, free slots; reserves its size with a Dummy
local function draw_body(dl, n, party, myName, myZone)
    local W = WIDTH - theme.px(16);
    local lh = math.floor(imgui.GetFontSize() + theme.px(4));
    local x0, y0 = imgui.GetCursorScreenPos();
    local y = draw_title(dl, n, x0, y0, W, lh);
    y = y + theme.px(3);
    rect(dl, x0, y, x0 + W, y + 1, SEP);
    y = y + theme.px(5);
    if (n > FULL_ROWS) then
        for i = 1, n do y = draw_row_compact(dl, rows[i], myName, x0, y, W, lh) + theme.px(2); end
    else
        -- the full rows scroll past FULL_ROWS rows' worth of height instead of growing (dev 12-17: "scrollbar if
        -- needed for expanded treasure view"); last frame's height sizes the box
        local cap = FULL_ROWS * (lh * 3 + theme.px(6));
        local ch = math.max(lh, math.min(full_h, cap));
        local sb = (full_h > cap) and theme.px(14) or 0;   -- room for the scrollbar
        V1[1], V1[2] = x0, y;
        imgui.SetCursorScreenPos(V1);
        if (imgui.BeginChild('##meebui_pool_items', { W, ch }, NOBORDER)) then
            local cdl = imgui.GetWindowDrawList();
            local cx, cy = imgui.GetCursorScreenPos();
            clip = { y, y + ch };
            local yy = cy;
            for i = 1, n do
                if (i > 1) then rect(cdl, cx + theme.px(4), yy - theme.px(3), cx + W - sb - theme.px(4), yy - theme.px(2), SEP); end
                yy = draw_row(cdl, rows[i], party, myName, myZone, cx, yy, W - sb, lh) + theme.px(6);
            end
            clip = nil;
            full_h = yy - cy;
            V1[1], V1[2] = cx, cy;
            imgui.SetCursorScreenPos(V1);
            imgui.Dummy({ W - sb, math.max(1, full_h) });
        end
        imgui.EndChild();
        clip = nil;
        y = y + ch;
    end
    y = draw_free(dl, party, myZone, x0, y, W, lh);
    V1[1], V1[2] = x0, y0;
    imgui.SetCursorScreenPos(V1);
    VS[1], VS[2] = W, math.max(1, y - y0);
    imgui.Dummy(VS);
end

------------------------------------------------------------
-- summary (docked between the party list and alliance 1)
------------------------------------------------------------
local CHIP_FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoMove);
local chipW, chipH = 150, 16; -- its size last frame (placement uses it)
local CHIP_PAD = { 6, 1 };     -- one text line high: fits the low-fi gap under an alliance (one empty 12 px row + 6)
local CHIP_V = { 0, 0 };   -- the chip's place / size, reused each frame
local CHIP_GAP = 10;           -- px between its pieces
local chip_open = { true };
local chip_t, chip_c, chip_n = {}, {}, 0;
local function piece(t, c) chip_n = chip_n + 1; chip_t[chip_n], chip_c[chip_n] = t, c; end

local function dock()
    local party = package.loaded['modules/party'];
    if (party == nil or party.dock == nil) then return nil; end
    return party.dock();
end

local function summary(n) -- items you have not acted on, soonest time left (nil: none timed), newest drop seen
    local act, soon, newest = 0, nil, nil;
    for i = 1, n do
        local r = rows[i];
        if (r.my == 0) then act = act + 1; end
        local seen = r.h.seen;
        if (seen ~= nil) then
            local left = math.max(0, POOL_SECS - (now() - seen));
            if (soon == nil or left < soon) then soon = left; end
            if (newest == nil or seen > newest) then newest = seen; end
        end
    end
    return act, soon, newest;
end

-- Right-aligned to the party list: centred in the gap under the alliance's last member row; no room there (a full
-- alliance), above the alliance lists, never over a member; no alliance, just above the party list. With the lists
-- hidden, just above the window's saved spot.
local function draw_chip(n)
    local right, top, above, stack = dock();
    local x, y = cfg.pool_x, cfg.pool_y - chipH - 4;
    if (right ~= nil) then
        x = math.floor(right - chipW);
        if (above == nil) then
            y = math.floor(top - chipH - 4);
        elseif ((top - above) >= chipH + 4) then
            y = math.floor(above + ((top - above) - chipH) / 2);
        else
            y = math.floor(stack - chipH - 4);
        end
    end
    CHIP_V[1], CHIP_V[2] = x, y;
    imgui.SetNextWindowPos(CHIP_V, ImGuiCond_Always);
    chip_open[1] = true;
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, CHIP_PAD);
    if (imgui.Begin('##meebui_pool_chip', chip_open, CHIP_FLAGS)) then
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        chipW, chipH = ww, wh;
        local act, soon, newest = summary(n);
        local dl = imgui.GetWindowDrawList();
        theme.plate(dl, wx, wy, wx + ww, wy + wh, PANEL_BG, 'pool');
        if (theme.panel_stripe) then DL.AddRectFilled(dl, { wx, wy + 2 }, { wx + 3, wy + wh - 2 }, ACCENT); end
        if (newest ~= nil and now() - newest < 4) then -- a new drop: outlined for a few seconds
            DL.AddRect(dl, { wx, wy }, { wx + ww, wy + wh }, ACCENT, 4.0, 0, 1.5);
        end
        -- Pool  5 items  4 to lot  0:50 left  [+]   (outlined like the party list text)
        chip_n = 0;
        piece(fake() and 'Pool (demo)' or 'Pool', CHIP_COL.title);
        piece((n == 1) and '1 item' or (n .. ' items'), CHIP_COL.item);
        if (act > 0) then piece(act .. ' to lot', CHIP_COL.me); end
        if (soon ~= nil) then
            piece(('%d:%02d left'):fmt(math.floor(soon / 60), math.floor(soon % 60)),
                (soon < 60) and CHIP_COL.urgent or CHIP_COL.timer);
        end
        local p = AshitaCore:GetMemoryManager():GetParty();
        local full = full_boxes(p, p:GetMemberZone(0));
        if (full ~= nil) then piece(full, CHIP_COL.urgent); end
        piece(cfg.pool_open and '[-]' or '[+]', CHIP_COL.dim);
        local tw = 0;
        for i = 1, chip_n do tw = tw + imgui.CalcTextSize(chip_t[i]) + ((i > 1) and CHIP_GAP or 0); end
        local _, th = imgui.CalcTextSize('Hg');
        local tx, ty = imgui.GetCursorScreenPos();
        CHIP_V[1], CHIP_V[2] = tw + 2, th;
        imgui.Dummy(CHIP_V);
        tx = tx + 1;
        for i = 1, chip_n do
            theme.text_outlined(dl, tx, ty, chip_c[i], chip_t[i]);
            tx = tx + imgui.CalcTextSize(chip_t[i]) + CHIP_GAP;
        end
        if (imgui.IsWindowHovered()) then
            imgui.SetTooltip(cfg.pool_open and 'Click: hide the pool window' or 'Click: show the pool window');
            if (imgui.IsMouseClicked(0)) then
                cfg.pool_open = not cfg.pool_open;
                placed = false;
                pcall(settings.save, 'bar');
            end
        end
    end
    imgui.End();
    imgui.PopStyleVar();
end

-- Content > Treasure pool > Text: item names (and the summary's) and the time left under 60 s (Theme / Own,
-- theme.opt_rgb on bar.lua's pool_tcol / pool_wcol), and the text size pushed (meebui.lua pops it)
COL.base = { item = { 1.00, 1.00, 1.00 }, urgent = { 1.00, 0.45, 0.35 } };
COL.keys = { item = 'pool_tcol', urgent = 'pool_wcol' };
function M.text_begin()
    if (cfg == nil) then return false; end
    for k, key in pairs(COL.keys) do
        local t, d = COL[k], COL.base[k];
        local r, g, b = theme.opt_rgb(cfg, key);
        if (r ~= nil) then t[1], t[2], t[3] = r / 255, g / 255, b / 255; else t[1], t[2], t[3] = d[1], d[2], d[3]; end
    end
    CHIP_COL.item = theme.u32(math.floor(COL.item[1] * 255 + 0.5), math.floor(COL.item[2] * 255 + 0.5),
        math.floor(COL.item[3] * 255 + 0.5));
    for k, c in pairs(COL) do
        if (type(c[1]) == 'number') then
            U[k] = theme.u32(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5));
        end
    end
    return theme.font_push((tonumber(cfg.pool_fs) or 100) / 100);
end
function M.render(preview)
    sample_on = (preview == true) and (cfg ~= nil) and (cfg.show_pool ~= false);
    -- Pixel sizes follow the global UI scale (theme.ui_scale).
    WIDTH, CHIP_GAP = theme.px(300), theme.px(10);
    CHIP_PAD[1], CHIP_PAD[2] = theme.px(6), theme.px(1);
    flush(); -- confirmed lots -> the other characters' pass (also with the window off)
    if (cfg == nil or cfg.show_pool == false) then return; end
    local n = 0;
    if (demo) then
        n = demo_rows();
    else
        if (sample_on or now() >= idle_next) then
            n = read_pool();
            if (n == 0) then idle_next = now() + IDLE_READ; end
        end
        -- the settings page's sample: only while the real pool is empty
        if (n == 0 and sample_on) then n = demo_rows(); else sample_on = false; end
    end
    if (n == 0) then placed = false; return; end
    if (cfg.pool_dock ~= false) then
        draw_chip(n);
        if (not cfg.pool_open and not sample_on) then placed = false; return; end
    end

    local party = AshitaCore:GetMemoryManager():GetParty();
    local myName = fake() and 'Member1' or (party:GetMemberName(0) or '');
    local myZone = party:GetMemberZone(0);

    if (not placed) then -- saved spot once when it appears; dragged freely after that
        imgui.SetNextWindowPos({ cfg.pool_x, cfg.pool_y }, ImGuiCond_Always);
        placed = true;
    end
    snap.pre('pool', true);   -- while dragged: where it snaps; attached: on that edge
    p_open[1] = true;
    WIN_PAD[1], WIN_PAD[2] = theme.px(8), theme.px(6);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, WIN_PAD);
    -- Lock all (Home): it stays put
    if (imgui.Begin('##meebui_pool', p_open, snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS)) then
        if (hilite.want('content')) then hilite.add_window(); end
        snap.post('pool', true);
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        local dl = imgui.GetWindowDrawList();
        theme.plate(dl, wx, wy, wx + ww, wy + wh, PANEL_BG, 'pool');
        if (theme.panel_stripe) then rect(dl, wx, wy + 2, wx + theme.px(3), wy + wh - 2, ACCENT); end
        tip = nil;
        local ok, err = pcall(draw_body, dl, n, party, myName, myZone);
        if (not ok) then imgui.End(); imgui.PopStyleVar(); error(err, 0); end -- keep Begin / End paired
        if (tip ~= nil) then imgui.SetTooltip((tip:gsub('%%', '%%%%'))); tip = nil; end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        if (not snap.lowered('pool') and (nx ~= cfg.pool_x or ny ~= cfg.pool_y)) then
            cfg.pool_x, cfg.pool_y, moved = nx, ny, true;
        end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
    imgui.PopStyleVar();
end

function M.set_cfg(t) cfg = t; placed = false; end

-- /meebui pool [demo|open|dock|mine [item|on|off]|passfor ...]; args = the whole command line, split
function M.command(arg, args)
    if (arg == 'demo') then demo = not demo; return demo and 'Treasure pool demo on.' or 'Treasure pool demo off.'; end
    if (arg == 'passfor') then return pass_for(args or {}); end
    if (arg == 'trace') then
        trace = not trace;
        if (not trace) then return 'Treasure pool trace off.'; end
        local fe, max = first_empty();
        return ('Treasure pool trace on: lots / passes (the game\'s and meeb\'s) and the server\'s answers go to chat. '
            .. 'First empty inventory slot %d (size %d). /meebui pool trace again: off.'):fmt(fe, max);
    end
    if (cfg == nil) then return nil; end
    if (arg == 'mine') then
        local f = (args ~= nil and #args >= 4) and table.concat(args, ' ', 4):lower() or nil;
        if (f ~= 'on' and f ~= 'off') then return mine(f); end
        cfg.pool_mine = (f == 'on');
        pcall(settings.save, 'bar');
        return cfg.pool_mine and 'Treasure pool: a lot here makes your other characters pass it (MultiSend).'
            or 'Treasure pool: lots here are plain lots.';
    end
    if (arg == 'open') then
        cfg.pool_open, placed = not cfg.pool_open, false;
        pcall(settings.save, 'bar');
        return 'Treasure pool window ' .. (cfg.pool_open and 'shown.' or 'hidden (summary only).');
    elseif (arg == 'dock') then
        cfg.pool_dock = (cfg.pool_dock == false);
        pcall(settings.save, 'bar');
        return cfg.pool_dock and 'Treasure pool: summary by the party list (click it for the window).'
            or 'Treasure pool: window only.';
    end
    cfg.show_pool = (cfg.show_pool == false);
    pcall(settings.save, 'bar');
    return 'Treasure pool window ' .. (cfg.show_pool and 'on.' or 'off.');
end

return M;
