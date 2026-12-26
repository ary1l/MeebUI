--[[
* MeebUI: meeb Bags, a read-only list of what is in each bag (/meebui bag). Its own window, opened and closed by
* command; the game's item window is left alone (its id isn't read in game yet). Pick a bag, or All to find which bag
* holds something; a click on an item shows its description. Right click: Use, Move to, Drop (dev 12-16).
*
* Sources:
*   bags .......... container indexes 0 - 17 and names: atom0s XiPackets world/server/0x001C (GP_SERV_COMMAND_ITEM_MAX).
*   items ......... Ashita IInventory:GetContainerCountMax / GetContainerItem (Id, Count), as modules/hbui.lua reads
*                   them (slots from 1; slot 0 is hidden and holds gil: XiPackets 0x001C; the space shown is the
*                   raw max, because the game's own window read 78/80 where max - 1 read 78/79, 12-14/12-15); names and descriptions from
*                   IResourceManager:GetItemById (Name[1], Description[1]); icons: modules/hotbar.lua action_icon
*                   'item' (the item's own bitmap from the resource, as the hotbar and meeb equipment draw it).
*   right click ... Move: GP_CLI_COMMAND_ITEM_MOVE 0x0029 (ItemNum u32, Category1 from, Category2 to, ItemIndex1, ItemIndex2
*                   82 for another container), atom0s XiPackets world/client/0x0029. Drop: GP_CLI_COMMAND_ITEM_DUMP 0x0028
*                   (ItemNum u32, Category, ItemIndex), world/client/0x0028. Where each bag can be reached: Windower
*                   Resources bags.lua (access: Mog House for Safe, Safe 2, Storage, Locker; Everywhere for the rest;
*                   Temporary situational); wardrobes hold weapons and armour only (ItemType 4 / 5, Ashita SDK
*                   ffxi/enums.h). Moves go through Inventory, as the game's own. Use: /item "name" <t> or <me>, as meeb
*                   Commands (Targets, tHotBar). Only items whose own flags read 0 (not worn, not in a bazaar).
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local snap  = require('modules/snap');

local M = { open = false };

local BAGS = { 0, 3, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 1, 9, 2, 4, 17 };
local BAG_NAME = { [0] = 'Inventory', [1] = 'Mog Safe', [2] = 'Storage', [3] = 'Temporary', [4] = 'Locker',
    [5] = 'Satchel', [6] = 'Sack', [7] = 'Case', [8] = 'Wardrobe', [9] = 'Mog Safe 2', [10] = 'Wardrobe 2',
    [11] = 'Wardrobe 3', [12] = 'Wardrobe 4', [13] = 'Wardrobe 5', [14] = 'Wardrobe 6', [15] = 'Wardrobe 7',
    [16] = 'Wardrobe 8', [17] = 'Recycle Bin' };

local cfg = nil;
local moved = false;
local filter = { '' };
local bag = 0;               -- the bag shown, or -1 for All
local by_slot = false;      -- sort: false = by name, true = as the bag holds them
local pick = nil;            -- the item clicked (its id): its description shows
local data = { t = -10, items = {}, max = {} };   -- items[bag] = { { id, name, low, count }, ... }
local P_OPEN = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 200);
local DL = theme.DL;
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local ALIGN = ImGuiStyleVar_SelectableTextAlign;   -- name beside the icon, middle of the row (nil: binding lacks it)

local function need(name) local ok, m = pcall(require, name); return ok and m or nil; end
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;

local mm = AshitaCore:GetMemoryManager();
local rm = AshitaCore:GetResourceManager();

-- every bag, read again each second while shown (items come and go)
local function read()
    local now = os.clock();
    if (now - data.t < 1) then return; end
    data.t = now;
    local inv = mm:GetInventory();
    for _, b in ipairs(BAGS) do
        local list = data.items[b] or {};
        for i = #list, 1, -1 do list[i] = nil; end
        local max = inv and inv:GetContainerCountMax(b) or 0;
        data.max[b] = max;
        for s = 1, max do
            local it = inv:GetContainerItem(b, s);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                local res = rm:GetItemById(it.Id);
                local nm = res and res.Name and res.Name[1];
                if (nm == nil or nm == '' or nm == '.') then nm = ('item %d'):format(it.Id); end
                list[#list + 1] = { id = it.Id, name = nm, low = nm:lower(), count = it.Count or 1, bag = b, res = res,
                    slot = s, flags = it.Flags or 0 };
            end
        end
        if (by_slot) then table.sort(list, function (a, c) return a.slot < c.slot; end);
        else table.sort(list, function (a, c) if (a.low ~= c.low) then return a.low < c.low; end return a.slot < c.slot; end); end   -- (two stacks of one item: slot order, steady; dev 12-24)
        data.items[b] = list;
    end
end

local function bag_label(b)
    if (b == -1) then return 'All bags'; end
    local max = data.max[b] or 0;   -- the game shows the raw max (78/80 in dev's screenshots), not max - 1
    if (max > 1) then return ('%s  %d/%d'):format(BAG_NAME[b] or tostring(b), #(data.items[b] or {}), max); end
    return ('%s  (%d)'):format(BAG_NAME[b] or tostring(b), #(data.items[b] or {}));
end

-- right click on an item: Use, Move to, Drop
local MOG_BAG = { [1] = true, [2] = true, [4] = true, [9] = true };   -- Mog House only (bags.lua access)
local TO_BAGS = { 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 1, 9, 2, 4 };
local WARDROBE = { [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };
local drop_e, drop_where = nil, nil;   -- the item Drop asks about, and the window that asks (meeb Bags or Items)
local function in_mog()
    local ok, r = pcall(function () return require('modules/zl/client').in_mog(); end);
    if (ok and r) then return true; end
    local okz, z = pcall(function () return mm:GetParty():GetMemberZone(0); end);
    return okz and z == 280;
end
local function u32le(t, v) for k = 0, 3 do t[#t + 1] = bit.band(bit.rshift(v, 8 * k), 0xFF); end end
local function send_move(e, to)
    local head = bit.bor(0x29, bit.lshift(12 / 4, 9));
    local b = { bit.band(head, 0xFF), bit.rshift(head, 8), 0x00, 0x00 };
    u32le(b, e.count or 1);
    b[#b + 1], b[#b + 2], b[#b + 3], b[#b + 4] = e.bag, to, e.slot, 82;
    AshitaCore:GetPacketManager():AddOutgoingPacket(0x29, b);
    data.t = -10;
end
local function send_drop(e)
    local head = bit.bor(0x28, bit.lshift(12 / 4, 9));
    local b = { bit.band(head, 0xFF), bit.rshift(head, 8), 0x00, 0x00 };
    u32le(b, e.count or 1);
    b[#b + 1], b[#b + 2], b[#b + 3], b[#b + 4] = e.bag, e.slot, 0x00, 0x00;
    AshitaCore:GetPacketManager():AddOutgoingPacket(0x28, b);
    data.t = -10;
end
local function has_room(b) return (data.max[b] or 0) > 1 and #(data.items[b] or {}) < (data.max[b] or 0) - 1; end
-- Move to and Drop for one item (e: bag, slot, count, flags, res, name). Also on meeb Items' right click (dev 12-17:
-- "id want the drop/etc features direct from items menu"), so where names the window whose drop question shows.
local function actions(e, where)
    read();
    local free = (e.flags or 0) == 0;
    if (not free) then imgui.TextDisabled('(worn or in a bazaar)'); end
    -- Move to: Inventory from any other bag; from Inventory to a bag that can take it here
    local mog = in_mog();
    if (free and e.bag ~= 3 and e.bag ~= 17 and (not MOG_BAG[e.bag] or mog)) then
        if (imgui.BeginMenu('Move to##gbag_mv')) then
            local any = false;
            if (e.bag ~= 0) then
                any = true;
                if (imgui.MenuItem('Inventory##gbag_to0', nil, false, has_room(0))) then send_move(e, 0); end
            else
                local ty = e.res and e.res.Type or 0;
                for _, b in ipairs(TO_BAGS) do
                    if ((data.max[b] or 0) > 1 and (not MOG_BAG[b] or mog) and (not WARDROBE[b] or ty == 4 or ty == 5)) then
                        any = true;
                        if (imgui.MenuItem((BAG_NAME[b] or tostring(b)) .. '##gbag_to' .. b, nil, false, has_room(b))) then
                            send_move(e, b);
                        end
                    end
                end
            end
            if (not any) then imgui.TextDisabled('No bag can take it here'); end
            imgui.EndMenu();
        end
    end
    -- Drop: from Inventory, asked first (it can't be undone)
    if (e.bag == 0 and free) then
        imgui.Separator();
        if (imgui.Selectable('Drop...##gbag_drop')) then drop_e, drop_where = e, where; end
    end
end
M.actions = actions;

-- The Drop question, inside the window that asked (call each frame, after its rows)
local function drop_popup(where)
    if (drop_where ~= where) then return; end
    if (drop_e ~= nil) then imgui.OpenPopup('##gbag_dropask'); end
    if (imgui.BeginPopup('##gbag_dropask')) then
        local e = drop_e;
        if (e == nil) then imgui.CloseCurrentPopup();
        else
            imgui.Text(('Drop %s%s?'):format(e.name, ((e.count or 1) > 1) and (' x' .. e.count) or ''));
            imgui.TextDisabled('It is gone for good.');
            if (imgui.Button('Drop##gbag_dropyes')) then send_drop(e); drop_e = nil; imgui.CloseCurrentPopup(); end
            imgui.SameLine();
            if (imgui.Button('Cancel##gbag_dropno')) then drop_e = nil; imgui.CloseCurrentPopup(); end
        end
        imgui.EndPopup();
    else
        drop_e, drop_where = nil, nil;
    end
end
M.drop_popup = drop_popup;

local function item_menu(e, n)
    if (not imgui.BeginPopupContextItem('##gbag_ctx_' .. n)) then return; end
    imgui.TextDisabled(e.name);
    local free = (e.flags or 0) == 0;
    -- Use: Inventory or Temporary, items that have a target (as meeb Commands)
    local tg = e.res and e.res.Targets or 0;
    if ((e.bag == 0 or e.bag == 3) and tg ~= 0 and free) then
        if (imgui.Selectable('Use##gbag_use')) then
            AshitaCore:GetChatManager():QueueCommand(-1, ('/item "%s" %s'):format(e.name,
                (bit.band(tg, 0xFC) ~= 0) and '<t>' or '<me>'));
        end
    end
    actions(e, 'bag');
    imgui.EndPopup();
end

local function rows(w)
    local q = filter[1]:lower();
    local n = 0;
    local hb = need('modules/hotbar');
    local sz = theme.px(24);
    local dl = imgui.GetWindowDrawList();
    if (ALIGN ~= nil) then imgui.PushStyleVar(ALIGN, { 0, 0.5 }); end
    local function one(e, show_bag)
        if (q ~= '' and e.low:find(q, 1, true) == nil) then return; end
        n = n + 1;
        local x, y = imgui.GetCursorScreenPos();
        -- only rows in view load their icon (All bags can be hundreds: no stall on opening)
        local vis = (imgui.IsRectVisible == nil) or imgui.IsRectVisible({ sz, sz });
        if (vis and hb ~= nil and hb.action_icon ~= nil and e.res ~= nil) then
            local ok, ic = pcall(hb.action_icon, 'item', e.res);
            if (ok and ic ~= nil and ic.ptr ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            end
        end
        imgui.Dummy({ sz, sz });
        imgui.SameLine();
        local label = e.name .. ((e.count or 1) > 1 and (' x' .. e.count) or '')
            .. (show_bag and ('   ' .. (BAG_NAME[e.bag] or '')) or '');
        local rw = w - sz - theme.px(24);
        ML.sel_push();
        ML.lit(pick == e.id, false, rw);
        if (ML.selectable(label .. '##gbag_' .. n, pick == e.id, 0, { rw, sz }) and not snap.all) then
            pick = (pick == e.id) and nil or e.id;
        end
        ML.sel_pop();
        if (not snap.all) then item_menu(e, n); end
    end
    if (bag == -1) then
        for _, b in ipairs(BAGS) do for _, e in ipairs(data.items[b] or {}) do one(e, true); end end
    else
        for _, e in ipairs(data.items[bag] or {}) do one(e, false); end
    end
    if (ALIGN ~= nil) then imgui.PopStyleVar(1); end
    if (n == 0) then imgui.TextDisabled('Nothing here.'); end
end

local function draw()
    read();
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.bag_x), tonumber(cfg.bag_y);
    if (ex == nil or ey == nil) then ex, ey = math.floor(d.x * 0.30), math.floor(d.y * 0.20); end
    local w = theme.px(320);
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('bag');
    snap.pre('bag', true);
    local fp = theme.font_push((tonumber(cfg.bag_fs) or 100) / 100);
    if (imgui.Begin('##meebui_bag', P_OPEN, FLAGS)) then
        snap.post('bag', snap.all);
        snap.grab('bag');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('bag')) then
            if (wx ~= cfg.bag_x or wy ~= cfg.bag_y) then cfg.bag_x, cfg.bag_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');   -- meeb Commands' look
        ML.title('Bags');
        imgui.SetNextItemWidth(w);
        if (imgui.BeginCombo('##gbag_pick', bag_label(bag))) then
            if (imgui.Selectable('All bags##gbag_all', bag == -1)) then bag = -1; end
            for _, b in ipairs(BAGS) do
                if ((data.max[b] or 0) > 1 and imgui.Selectable(bag_label(b) .. '##gbag_b' .. b, bag == b)) then bag = b; end
            end
            imgui.EndCombo();
        end
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##gbag_find', 'Find...', filter, 64);
        if (imgui.SmallButton((by_slot and 'Sort: bag order' or 'Sort: name') .. '##gbag_sort')) then
            by_slot, data.t = not by_slot, -10;
        end
        ML.child_push();
        imgui.BeginChild('##gbag_list', { w, theme.px(300) }, BORDER);
        ML.child_pop();
        rows(w);
        imgui.EndChild();
        drop_popup('bag');
        if (pick ~= nil) then
            local res = rm:GetItemById(pick);
            local s = res and res.Description and res.Description[1];
            imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
            local ni = need('modules/npcitem');   -- slot, level and jobs (dev 12-26)
            if (ni ~= nil) then ni.jobs_line(res); end
            imgui.Text((s ~= nil and s ~= '') and s or '(no description)');
            imgui.PopTextWrapPos();
        end
        if (ML.close('##gbag_close')) then M.open = false; end
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil or not M.open) then return; end
    draw();
end

function M.set_cfg(t) cfg = t; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.bag_x, cfg.bag_y = nil, nil;
        pcall(snap.detach, 'bag');
        pcall(settings.save, 'bar');
        return 'meeb Bags: back to its first place.';
    end
    M.open = not M.open;
    data.t = -10;
    return nil;
end

return M;
