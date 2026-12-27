--[[
* MeebUI: meeb equipment window, in place of the game's Equipment menu (Game UI page, /meebui equip).
*
* While the game's Equipment menu is open (opened from the game's menus as always), its windows are hidden and this
* window is drawn where it was. The game's menu stays open underneath: Escape / the game's back key closes it, and
* this window goes with it. Keys and gamepad (modules/menukeys.lua): arrows move over the slots, Enter opens a slot's
* list, Right from the last column / Left go between slots and list, Enter in the list equips, Escape steps back.
*
* Sources:
*   open windows . the game's window list (modules/ui.lua U.game_windows, XIUI+ layout); names 'equip' (Equipment
*                  menu) and 'mnstorag' (its storage pick) from RaraProjects/metrics windows/menu.lua and
*                  onimitch/ffxi-ashita-minimapcontrol defines.lua. Hidden with the primitive's two visibility bytes
*                  (U.game_windows_vis, atom0s' hideparty method), every frame while open.
*   slots ........ XiPackets SAVE_EQUIP_KIND (server 0x0050): 0 main, 1 sub, 2 range, 3 ammo, 4 head, 5 body, 6 hands,
*                  7 legs, 8 feet, 9 neck, 10 waist, 11/12 ears, 13/14 rings, 15 back. Item Slots bitmask bit n =
*                  slot n; Jobs bitmask bit n = job n; Level (Ashita v4 SDK Ashita.h IItem).
*   worn ......... IInventory:GetEquippedItem(slot).Index: low byte index, high byte container (as modules/ring.lua).
*   containers ... inventory 0, wardrobes 8 and 10-16 (as modules/hbui.lua CARRIED, less temporary items).
*   equip ........ XiPackets client 0x0050 GP_CLI_COMMAND_EQUIP_SET (size 0x08): 0x04 PropertyItemIndex (0 = take
*                  off), 0x05 EquipKind, 0x06 Category (container). Sent with AddOutgoingPacket as modules/pool.lua.
--]]

require('common');
local imgui = require('imgui');
local ffi   = require('ffi');
local d3d8  = require('d3d8');
local bit   = require('bit');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local U     = require('modules/ui');
local snap  = require('modules/snap');
local MK    = require('modules/menukeys');
local settings = require('settings');
local DL = theme.DL;

local M = {};

local NAMES = { 'Main', 'Sub', 'Range', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist',
    'Ear 1', 'Ear 2', 'Ring 1', 'Ring 2', 'Back' };                    -- [slot + 1]
local GRID = { 0, 1, 2, 3, 4, 9, 11, 12, 5, 6, 13, 14, 15, 10, 7, 8 }; -- the game's 4 x 4 layout, row by row
local SLOT_TAG = { 'Main', 'Sub', 'Rng', 'Ammo', 'Head', 'Body', 'Hand', 'Legs', 'Feet', 'Neck', 'Wst', 'Ear', 'Ear',
    'Ring', 'Ring', 'Back' };                                           -- [slot + 1], an empty slot's label
local BAGS = { 0, 8, 10, 11, 12, 13, 14, 15, 16 };
local BAG_NAME = { [0] = 'Inventory', [8] = 'Wardrobe', [10] = 'Wardrobe 2', [11] = 'Wardrobe 3', [12] = 'Wardrobe 4',
    [13] = 'Wardrobe 5', [14] = 'Wardrobe 6', [15] = 'Wardrobe 7', [16] = 'Wardrobe 8' };

local WANT = { ['equip   '] = true };
-- iteminfo / inventor / money / persona: seen opening with the menu in game (12-14, named by the learning below)
local HIDE = { ['equip   '] = true, ['mnstorag'] = true, ['iteminfo'] = true, ['inventor'] = true,
    ['money   '] = true, ['persona '] = true };
-- The Equipment menu opens several game windows (status, storage list, item info, title, gil) whose names are not
-- all known: every window that opens while the menu is open, and was not open just before it, is taken as part of
-- it and hidden with it (named once in chat, so the names get learnt). Never: the chat windows.
local KEEP = { ['inline  '] = true, ['logwindo'] = true, ['fulllog '] = true,
    -- the target window: its +0x6A callback keeps the arrows over your target and a sub-target pick (XIUI+ docs/reference/game-hud.md,
    -- its Hide leaves that byte alone); it was taken in (the dev's probe 12-26)
    ['targetwi'] = true, ['casttime'] = true,
    ['gaugewin'] = true, ['cnttime '] = true, ['titlewin'] = true,   -- content gauges pop up on their own
    ['netstat '] = true, ['netbar  '] = true, ['netmeter'] = true };  -- the game's Network box (poolhide's)
local base = {};      -- windows open the frame before the menu opened
local ids = {};
local told = {};
local opened_at = 0;      -- os.clock() when the game's Equipment menu opened
local out = {};
local cfg = nil;
local sel = nil;      -- slot picked (0-15)
local filter = { '' };
local icons = {};
local was_open = false;
local P_OPEN = { true };
local moved = false;
local goff = nil;     -- the grid's top-left from the window's, last frame: { dx, dy } (to pin the grid on the box)
-- keys / pad (modules/menukeys.lua): on once one was used; col 'grid' (k: 1-16, GRID order) or 'list' (lrow)
-- find / to_find / from_find / wait: the Filter box by keyboard, as meeb Commands' Find (Up on the list's first row in;
-- Down / Enter / Escape out)
local kb = { on = false, col = 'grid', k = 1, lrow = 1, scroll = false, find = false, to_find = false, from_find = false, wait = false };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 170);
local COVER    = theme.u32(14, 12, 6, 250);
local SLOT_BG  = theme.u32(40, 40, 46, 200);
local SLOT_SEL = theme.u32(255, 210, 90, 255);
local SLOT_HOV = theme.u32(150, 200, 255, 255);
local DIM      = theme.u32(150, 150, 160);
local WHITE    = theme.u32(255, 255, 255);
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;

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

-- The item worn in a slot: id, container, index (nil when empty).
local function worn(inv, slot)
    local eq = inv:GetEquippedItem(slot);
    if (eq == nil) then return nil; end
    local index = bit.band(eq.Index, 0xFF);
    local container = bit.rshift(bit.band(eq.Index, 0xFF00), 8);
    if (index == 0) then return nil; end
    local it = inv:GetContainerItem(container, index);
    if (it == nil or it.Id == 0 or it.Id == 65535) then return nil; end
    return it.Id, container, index;
end

local function send(slot, container, index)
    AshitaCore:GetPacketManager():AddOutgoingPacket(0x050, { 0x50, 0x04, 0x00, 0x00, index, slot, container, 0x00 });
end

local function name_of(res) return (res and res.Name and res.Name[1]) or '?'; end

-- An item's text as the game stores it: Shift-JIS with the game's control bytes (colours, 0x7F codes, element
-- glyphs), lines split by 0x0A. Decoded line by line with meebChat's decoder (modules/meebchat.lua pieces), then
-- full-width forms (U+FF01-FF5E, U+3000) folded to ASCII, as ImGui's font has no glyph for them (drawn as '?').
local descs = {};
-- The symbols key item names use (Windower Resources key_items.lua: ★ ♪ ∮ ♂ ♀) and curly quotes, which the font
-- also lacks, folded the same way.
local SYM = { ['\226\152\133'] = '*', ['\226\153\170'] = '', ['\226\136\174'] = '', ['\226\153\130'] = 'M',
    ['\226\153\128'] = 'F', ['\226\128\152'] = "'", ['\226\128\153'] = "'", ['\226\128\156'] = '"',
    ['\226\128\157'] = '"' };
local function fold(u)
    u = u:gsub('\227\128\128', ' '):gsub('\226\136\146', '-'):gsub('\227\128\156', '~');
    u = u:gsub('\226[\128-\191][\128-\191]', SYM);
    return (u:gsub('\239([\188\189])([\128-\191])', function(a, b)
        local cp = 0xFF00 + (a:byte() - 0xBC) * 64 + (b:byte() - 0x80);
        if (cp >= 0xFF01 and cp <= 0xFF5E) then return string.char(cp - 0xFEE0); end
        return nil;
    end));
end
local function decode(raw)
    local okg, gc = pcall(require, 'modules/goomchat');
    local lines = {};
    raw = raw:gsub('\r\n', '\n');
    for line in (raw .. '\n'):gmatch('([^\n\r]*)[\n\r]') do
        local t = line;
        if (okg and type(gc.pieces) == 'function') then
            local ok, _, plain = pcall(gc.pieces, line, nil);
            if (ok and plain ~= nil) then t = plain; end
        end
        lines[#lines + 1] = fold(t);
    end
    while (#lines > 0 and lines[#lines]:match('^%s*$')) do lines[#lines] = nil; end
    return table.concat(lines, '\n');
end
local function desc(res)
    local id = res.Id or 0;
    local d = descs[id];
    if (d ~= nil) then return d; end
    d = decode(res.Description and res.Description[1] or '');
    descs[id] = d;
    return d;
end

-- the item the info box under the grid shows (as the game's Equipment window does: dev 12-15): the one hovered,
-- else the keys' cursor's, else the picked slot's; set while drawing, shown at the end of the frame
local focus, focus_hov = nil, false;
-- focus_ci: the bag and slot (container * 256 + index) of a piece from the slot's list (not worn), whose augments
-- MeebSwap reads on ask (dev 12-18: "selecting equipment ... does not show augments"); nil for worn pieces
local focus_ci, ask_ci, last_ci = nil, nil, nil;
-- the slot's list draws after the info box: its hovered / keys-lit piece is kept for the next frame's box, over the
-- picked slot's worn piece (dev 12-21: Mpaca's Hose lit, the box showed the worn Revelation Brais)
local list_cur, list_last = nil, nil;
local ext_ci, ext_t = nil, 0;   -- a piece meeb Items asks about (M.aug_at)
local function tip(res, hovered, ci)
    if (res == nil) then return; end
    if (ci ~= nil and (hovered or list_cur == nil)) then list_cur = { res = res, ci = ci, hov = hovered == true }; end
    if (hovered or not focus_hov) then focus, focus_hov, focus_ci = res, hovered == true, ci; end
end

-- Items that fit the slot, in the bags. Rebuilt each frame the list shows (bags change). Ones this job or level can't
-- wear are listed too, grey and after the rest (e.no), as the game's menu shows them (dev 12-21: Mpaca's Hose on BRD).
local function choices(inv, slot, job, lvl)
    local list, rm = {}, AshitaCore:GetResourceManager();
    local sbit = bit.lshift(1, slot);
    local jbit = bit.lshift(1, job);
    local busy = {};
    for s = 0, 15 do
        local id, c, i = worn(inv, s);
        if (id ~= nil and s ~= slot) then busy[c * 256 + i] = true; end
    end
    local f = filter[1]:lower();
    for _, c in ipairs(BAGS) do
        for i = 1, (inv:GetContainerCountMax(c) or 0) do
            local it = inv:GetContainerItem(c, i);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535 and not busy[c * 256 + i]) then
                local res = rm:GetItemById(it.Id);
                if (res ~= nil and bit.band(res.Slots or 0, sbit) ~= 0) then
                    local nm = name_of(res);
                    if (f == '' or nm:lower():find(f, 1, true)) then
                        local no = bit.band(res.Jobs or 0, jbit) == 0 or (res.Level or 0) > lvl;
                        list[#list + 1] = { id = it.Id, c = c, i = i, res = res, name = nm, no = no };
                    end
                end
            end
        end
    end
    table.sort(list, function (a, b)
        if (a.no ~= b.no) then return not a.no; end
        if (a.name ~= b.name) then return a.name < b.name; end
        return a.c < b.c;
    end);
    return list;
end

local function draw_grid(inv, sz, gap)
    local rm = AshitaCore:GetResourceManager();
    local x0, y0 = imgui.GetCursorScreenPos();
    local dl = imgui.GetWindowDrawList();
    for k = 1, 16 do
        local slot = GRID[k];
        local col, row = (k - 1) % 4, math.floor((k - 1) / 4);
        local x, y = x0 + col * (sz + gap), y0 + row * (sz + gap);
        imgui.SetCursorScreenPos({ x, y });
        imgui.Dummy({ sz, sz });
        local hov = imgui.IsItemHovered();
        local click = hov and imgui.IsMouseClicked(0) and not snap.all;
        V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
        DL.AddRectFilled(dl, V1, V2, SLOT_BG, 3);
        local id = worn(inv, slot);
        local res = id and rm:GetItemById(id) or nil;
        local ic = id and icon(id) or nil;
        if (ic ~= nil) then
            V1[1], V1[2], V2[1], V2[2] = x + 2, y + 2, x + sz - 2, y + sz - 2;
            DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
        else
            local t = SLOT_TAG[slot + 1];
            local tw = imgui.CalcTextSize(t) or 0;
            theme.text_outlined(dl, x + math.floor((sz - tw) / 2), y + math.floor((sz - imgui.GetFontSize()) / 2), DIM, t);
        end
        local key = kb.on and kb.col == 'grid' and kb.k == k;
        if (sel == slot or hov or key) then
            V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
            if (sel == slot or key) then ML.slot_lit(dl, x, y, sz, (sel == slot) and SLOT_SEL or SLOT_HOV);
            else DL.AddRect(dl, V1, V2, SLOT_HOV, 3, 0, 2); end
        end
        if (hov and res ~= nil) then tip(res, true); end
        if ((key or (sel == slot)) and res ~= nil) then tip(res, false); end
        if (click) then sel = (sel == slot) and nil or slot; filter[1] = ''; end
        if (hov and imgui.IsMouseClicked(1) and id ~= nil) then send(slot, 0, 0); end   -- right click: take it off
    end
    imgui.SetCursorScreenPos({ x0, y0 + 4 * (sz + gap) - gap });
    imgui.Dummy({ 4 * (sz + gap) - gap, 0 });   -- an item, so the group takes the grid's size
    return x0, y0;
end

local function draw_list(inv, job, lvl, w, h)
    local _, c0, i0 = worn(inv, sel);
    imgui.Text(NAMES[sel + 1]);
    imgui.SameLine();
    if (imgui.SmallButton('Remove##geq_off')) then send(sel, 0, 0); end
    if (kb.from_find) then   -- (left out one frame, so ImGui lets go of it)
        kb.from_find, kb.find, kb.wait = false, false, false;
        imgui.Dummy({ w, imgui.GetFrameHeight() });
    else
        if (kb.to_find) then
            pcall(imgui.SetWindowFocus);
            imgui.SetKeyboardFocusHere();
            kb.to_find, kb.find, kb.wait = false, true, true;
        end
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##geq_filter', 'Filter', filter, 64);
        if (imgui.IsItemActive() == true) then kb.find, kb.wait = true, false;
        elseif (not kb.wait) then kb.find = false; end
    end
    if (imgui.BeginChild('##geq_list', { w, h }, BORDER)) then
        local list = choices(inv, sel, job, lvl);
        if (#list == 0) then imgui.TextDisabled('Nothing for this slot.'); end
        local isz = imgui.GetTextLineHeight();
        local dl = imgui.GetWindowDrawList();
        for n, e in ipairs(list) do
            local on = (e.c == c0 and e.i == i0);
            local ic = icon(e.id);
            local x, y = imgui.GetCursorScreenPos();
            imgui.Dummy({ isz, isz });
            if (ic ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x, y, x + isz, y + isz;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            end
            imgui.SameLine();
            local key = kb.on and kb.col == 'list' and kb.lrow == n;
            local label = e.name .. ((e.c ~= 0) and ('  (' .. (BAG_NAME[e.c] or e.c) .. ')') or '')
                .. '##geq_it' .. n;
            -- the keys' row solid, the piece you wear in gold with a dot, as the other meeb menus (dev 12-26)
            local room = imgui.GetContentRegionAvail() or theme.px(200);
            ML.sel_push();
            ML.lit(key, false, room);
            ML.cur(on, room);
            if (e.no) then imgui.PushStyleColor(ImGuiCol_Text, ML.OFF); end
            if (ML.selectable(label, key, nil, nil, e.no) and not e.no) then send(sel, e.c, e.i); end
            if (e.no) then imgui.PopStyleColor(); end
            ML.cur_end(on);
            ML.sel_pop();
            if (key and kb.scroll) then imgui.SetScrollHereY(0.5); kb.scroll = false; end
            if (imgui.IsItemHovered()) then tip(e.res, true, e.c * 256 + e.i); elseif (key) then tip(e.res, false, e.c * 256 + e.i); end
        end
    end
    imgui.EndChild();
end

-- keys and pad, while a game menu is open under this window (modules/menukeys.lua)
local function keys(inv, job, lvl)
    if (sel == nil) then kb.find, kb.wait, kb.to_find = false, false, false; end   -- no list: no Filter box
    MK.claim('equip', sel ~= nil, sel ~= nil and kb.find);
    local q, qp = MK.pop('equip');
    if (q == nil) then return; end
    kb.on = true;
    for i, c in ipairs(q) do
        local list = (sel ~= nil) and choices(inv, sel, job, lvl) or nil;
        if (list == nil) then kb.col = 'grid'; end
        if (kb.find and list ~= nil) then   -- out of the Filter box, to the list's first row (Escape also empties it)
            if (c == 'down' or c == 'ok' or c == 'back') then
                if (c == 'back') then filter[1] = ''; end
                kb.from_find, kb.find, kb.col, kb.lrow, kb.scroll = true, false, 'list', 1, true;
            end
        elseif (c == 'up' and kb.col == 'list' and kb.lrow == 1 and list ~= nil and not (qp and qp[i])) then
            kb.to_find = true;   -- keyboard Up on the list's first row: into Filter
        elseif (kb.col == 'grid') then
            local col, row = (kb.k - 1) % 4, math.floor((kb.k - 1) / 4);
            if (c == 'up') then row = (row - 1) % 4;   -- wraps round (dev 12-15)
            elseif (c == 'down') then row = (row + 1) % 4;
            elseif (c == 'left') then col = math.max(0, col - 1);
            elseif (c == 'right') then
                if (col == 3 and list ~= nil) then kb.col = 'list'; else col = math.min(3, col + 1); end
            elseif (c == 'back') then sel = nil;
            elseif (c == 'ok' and not snap.all) then
                sel, filter[1] = GRID[kb.k], '';
                kb.col, kb.lrow, kb.scroll = 'list', 1, true;
            end
            kb.k = row * 4 + col + 1;
        else
            if (c == 'up' or c == 'down') then
                kb.lrow = ((kb.lrow + ((c == 'up') and -1 or 1) - 1) % math.max(#list, 1)) + 1;   -- wraps round (dev 12-15)
                kb.scroll = true;
            elseif (c == 'left' or c == 'back') then
                kb.col = 'grid';
            elseif (c == 'ok' and not snap.all and list[kb.lrow] ~= nil and not list[kb.lrow].no) then
                local e = list[kb.lrow];
                send(sel, e.c, e.i);
            end
        end
    end
end

-- the game's Equipment window's left column: name, jobs, HP / MP / TP, the stats with gear's part, Attack / Defense,
-- resists (Ashita v4 IPlayer, as modules/statwin.lua reads them; HP / MP / TP now from the party, member 0)
local STATS = { 'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR' };
local RESIST = { 'Fire', 'Ice', 'Wind', 'Earth', 'Ltng', 'Water', 'Light', 'Dark' };
local GOLD = { 0.85, 0.75, 0.45, 1 };
local GREEN = { 0.45, 0.85, 0.45, 1 };
local function call(o, f, ...)
    local ok, v = pcall(o[f], o, ...);
    return ok and v or nil;
end
-- a theme colour (ImGui u32, ABGR) as floats, for the HP / MP / TP rows (in the theme's colours, dev 12-16)
local function f4(u)
    if (u == nil) then return nil; end
    return { bit.band(u, 0xFF) / 255, bit.band(bit.rshift(u, 8), 0xFF) / 255, bit.band(bit.rshift(u, 16), 0xFF) / 255, 1 };
end
local function stats(pl)
    local rm = AshitaCore:GetResourceManager();
    local party = AshitaCore:GetMemoryManager():GetParty();
    local function ab(id) return (id and id ~= 0) and (rm:GetString('jobs.names_abbr', id) or '?') or nil; end
    local mj, sj = call(pl, 'GetMainJob') or 0, call(pl, 'GetSubJob') or 0;
    local rows = { { 'Job', ('%s%d'):format(ab(mj) or '?', call(pl, 'GetMainJobLevel') or 0)
        .. ((sj ~= 0) and ('/%s%d'):format(ab(sj), call(pl, 'GetSubJobLevel') or 0) or ''),
        theme.JOB_F4 and theme.JOB_F4[ab(mj) or ''] or nil } };   -- in the main job's colour, as the self bar
    if (party ~= nil) then
        local hpp = math.max(0, math.min(100, call(party, 'GetMemberHPPercent', 0) or 100));
        local tp = call(party, 'GetMemberTP', 0) or 0;
        local tpc = (tp >= 3000) and theme.U.TP_MAX or ((tp >= 1000) and theme.U.TP_RDY or theme.U.TP);
        rows[#rows + 1] = { 'HP', ('%d/%d'):format(call(party, 'GetMemberHP', 0) or 0, call(pl, 'GetHPMax') or 0),
            f4(theme.HP_U32 and theme.HP_U32[hpp]) };
        rows[#rows + 1] = { 'MP', ('%d/%d'):format(call(party, 'GetMemberMP', 0) or 0, call(pl, 'GetMPMax') or 0),
            f4(theme.U.MP) };
        rows[#rows + 1] = { 'TP', tp, f4(tpc) };
    end
    -- gil, as the game's Equipment page shows it (dev 12-19: meeb menus showed it nowhere): Inventory slot 0's count
    -- (slot 0 holds gil: XiPackets 0x001C, as modules/bagwin.lua)
    local okg, gil = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(0, 0).Count; end);
    if (okg and tonumber(gil) ~= nil) then
        local g = tostring(math.floor(tonumber(gil))):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '');
        rows[#rows + 1] = { 'Gil', g, { 1.0, 0.82, 0.3, 1 } };   -- gold (dev 12-19)
    end
    local w1 = U.stat_grid('##meq_core', nil, rows, 2, imgui.CalcTextSize('Defense'));
    rows = {};
    for i, st in ipairs(STATS) do   -- base, then gear and buffs in green (red when lowered)
        local b, m = call(pl, 'GetStat', i - 1) or 0, call(pl, 'GetStatModifier', i - 1) or 0;
        rows[#rows + 1] = { st, b, nil, (m ~= 0) and (((m > 0) and '+' or '') .. m) or nil,
            (m < 0) and { 0.95, 0.45, 0.4, 1 } or GREEN };
    end
    rows[#rows + 1] = { 'Attack', call(pl, 'GetAttack') or 0 };
    rows[#rows + 1] = { 'Defense', call(pl, 'GetDefense') or 0 };
    local w2 = U.stat_grid('##meq_attr', 'Attributes', rows, 2, imgui.CalcTextSize('Defense'));
    return math.max(w1 or 0, w2 or 0);
end
local function resists(pl)
    local rows = {};
    for i, r in ipairs(RESIST) do rows[#rows + 1] = { r, call(pl, 'GetResist', i - 1) or 0 }; end
    return (U.stat_grid('##meq_res', 'Resistances', rows, 2));
end

-- The worn gear's totals, as the set editor's Stats tab (MeebSwap common/gcwornstats.lua, by its stats.Build): asked
-- for with hud\<Name>.want (os.time()) about every second while this window is drawn; read from hud\<Name>.stats
-- ("group\tname\ttext" lines) twice a second. No MeebSwap folder: a line saying so.
local gear = { ask = 0, read = 0, groups = nil, none = false, augs = {}, augat = {} };   -- augs: worn piece id -> lines;
-- augat: container * 256 + index -> lines, for the piece asked on .want's second line (MeebSwap gcwornstats)
local function gear_dir() return AshitaCore:GetInstallPath() .. 'config\\addons\\luashitacast\\meebswap\\hud\\'; end
local function gear_poll()
    local party = AshitaCore:GetMemoryManager():GetParty();
    local name = party and party:GetMemberName(0) or '';
    if (name == '') then return; end
    local now = os.clock();
    if (ext_ci ~= nil and now - ext_t < 0.5) then ask_ci = ext_ci; end
    if (now >= gear.ask or ask_ci ~= last_ci) then
        gear.ask, last_ci = now + 1, ask_ci;
        local f = io.open(gear_dir() .. name .. '.want', 'w');
        gear.none = (f == nil);
        if (f ~= nil) then
            f:write(tostring(os.time()));
            if (ask_ci ~= nil) then f:write(('\n%d,%d'):format(math.floor(ask_ci / 256), ask_ci % 256)); end
            f:close();
        end
    end
    if (now >= gear.read) then
        gear.read = now + 0.5;
        local f = io.open(gear_dir() .. name .. '.stats', 'r');   -- (.gear is MeebSwap gcgear.lua's own)
        if (f == nil) then gear.groups = nil; return; end
        local groups, by = {}, {};
        gear.items, gear.err, gear.augs, gear.augat = nil, nil, {}, {};
        for line in (f:read('*a') or ''):gmatch('[^\n]+') do
            local g, n, t = line:match('^([^\t]*)\t([^\t]*)\t([^\t\r]*)');
            local mk, mv = line:match('^#(%a+)\t([^\r]*)');
            if (mk == 'aug') then
                local id, list = mv:match('^(%d+)\t(.*)$');
                if (id ~= nil) then gear.augs[tonumber(id)] = list:gsub('|', '\n'); end
            elseif (mk == 'augat') then
                local c, i, list = mv:match('^(%d+),(%d+)\t(.*)$');
                if (c ~= nil) then gear.augat[tonumber(c) * 256 + tonumber(i)] = list:gsub('|', '\n'); end
            elseif (mk == 'items') then gear.items = tonumber(mv);
            elseif (mk == 'err') then gear.err = mv;
            elseif (g ~= nil) then
                if (by[g] == nil) then by[g] = { name = g, rows = {} }; groups[#groups + 1] = by[g]; end
                local rows = by[g].rows;
                rows[#rows + 1] = { n, t };
            end
        end
        f:close();
        gear.groups, gear.flat = groups, nil;
    end
end
-- the set editor's stat names, shortened the way players write them (bgwiki / ffxiah usage)
local SHORT = { ['Accuracy'] = 'Acc', ['Attack'] = 'Atk', ['Ranged accuracy'] = 'R.Acc', ['Ranged attack'] = 'R.Atk',
    ['Double Attack'] = 'DA', ['Triple Attack'] = 'TA', ['Quadruple Attack'] = 'QA', ['Dual Wield'] = 'DW',
    ['Critical hit rate'] = 'Crit rate', ['Critical hit damage'] = 'Crit dmg', ['Weapon skill damage'] = 'WSD',
    ['Skillchain bonus'] = 'SC bonus', ['Store TP'] = 'STP', ['Subtle Blow'] = 'SB', ['TP Bonus'] = 'TP bonus',
    ['Physical damage limit'] = 'PDL', ['Magic accuracy'] = 'M.Acc', ['Magic attack bonus'] = 'MAB',
    ['Magic burst damage'] = 'MBB', ['Magic burst damage II'] = 'MBB II', ['Magic defense bonus'] = 'MDB',
    ['Magic evasion'] = 'M.Eva', ['Evasion'] = 'Eva', ['Damage taken'] = 'DT', ['Physical damage taken'] = 'PDT',
    ['Magic damage taken'] = 'MDT', ['Breath damage taken'] = 'BDT', ['Spell interruption rate down'] = 'SIRD',
    ['Fast Cast'] = 'FC', ['Cure potency'] = 'Cure pot.', ['Cure potency received'] = 'Cure recv.',
    ['Quad Attack'] = 'QA', ['Damage taken II'] = 'DT II', ['Physical damage taken II'] = 'PDT II',
    ['Magic damage taken II'] = 'MDT II', ['Subtle Blow II'] = 'SB II', ['Weapon skill accuracy'] = 'WS acc',
    ['WS damage'] = 'WSD', ['Defense'] = 'Def', ['Enmity'] = 'Enmity', ['Regain'] = 'Regain', ['Refresh'] = 'Refresh', ['Regen'] = 'Regen' };
-- Long names cut down so the totals stay a narrow table (dev 12-16): "Main: Dagger skill" -> "Main Dagger",
-- "Pet: Magic accuracy" -> "Pet M.Acc", quotes dropped, the damage-chance lines as players write them; anything still
-- long is cut at 16 characters.
local CHANCE = { ['Absorbs magic damage taken chance'] = 'MDT absorb', ['Annuls magic damage chance'] = 'Annul MDT',
    ['Annuls physical damage chance'] = 'Annul PDT', ['Sic and Ready ability delay'] = 'Ready delay',
    ['Weapon damage'] = 'DMG', ['Weapon delay'] = 'Delay', ['Magic accuracy skill'] = 'M.Acc skill' };
local function short_name(n)
    if (SHORT[n] ~= nil) then return SHORT[n]; end
    n = n:gsub('"', '');
    if (CHANCE[n] ~= nil) then return CHANCE[n]; end
    local who, rest = n:match('^(%a+): (.+)$');
    if (who ~= nil) then
        if (CHANCE[rest] ~= nil) then rest = CHANCE[rest];
        elseif (SHORT[rest] ~= nil) then rest = SHORT[rest];
        else
            local up = rest:sub(1, 1):upper() .. rest:sub(2);
            rest = SHORT[up] or (rest:gsub(' skill$', ''));
        end
        n = who .. ' ' .. rest;
    end
    n = n:gsub('^Augments (%a+) chance$', '%1 aug.');
    if (#n > 16) then n = n:sub(1, 15) .. '.'; end
    return n;
end
local SKIP = { ['Fire resistance'] = true, ['Ice resistance'] = true, ['Wind resistance'] = true,
    ['Earth resistance'] = true, ['Lightning resistance'] = true, ['Water resistance'] = true,
    ['Light resistance'] = true, ['Dark resistance'] = true };
-- rows laid out in the most columns (4 at most) that fit in have: { rows, n, nw = names' widths, vw = values' }
local function gear_cols(rows, have, fs)
    for n = 4, 1, -1 do
        local nw, vw, sum = {}, {}, 0;
        for k = 1, n do nw[k], vw[k] = 0, 0; end
        for q, r in ipairs(rows) do
            local k = (q - 1) % n + 1;
            nw[k] = math.max(nw[k], (imgui.CalcTextSize(r[1])));
            vw[k] = math.max(vw[k], (imgui.CalcTextSize(tostring(r[2]))));
        end
        for k = 1, n do sum = sum + nw[k] + vw[k] + fs * 0.6 + ((k < n) and fs * 1.1 or 0); end
        if (sum <= have or n == 1) then return { rows = rows, n = n, nw = nw, vw = vw }; end
    end
end
local function gear_totals(w, room)
    pcall(gear_poll);
    imgui.TextColored(GOLD, 'Gear totals');
    if (gear.none) then imgui.SameLine(); imgui.TextDisabled('(needs MeebSwap)'); return; end
    if (gear.groups == nil) then imgui.SameLine(); imgui.TextDisabled('(working them out)'); return; end
    if (gear.err ~= nil) then imgui.SameLine(); imgui.TextColored({ 0.95, 0.45, 0.4, 1 }, 'MeebSwap: ' .. gear.err); return; end
    if (#gear.groups == 0) then
        imgui.SameLine();
        imgui.TextDisabled('(none)');
        return;
    end
    -- condensed (dev 12-16): one table, short names, four to a line; the attributes and element resistances are left
    -- out (the +mods and Resistances above already show them)
    local rows = gear.flat;
    if (rows == nil) then
        rows = {};
        for _, g in ipairs(gear.groups) do
            if (g.name ~= 'Attributes') then
                for _, r in ipairs(g.rows) do
                    if (not SKIP[r[1]]) then rows[#rows + 1] = { short_name(r[1]), r[2] }; end
                end
            end
        end
        -- Main <x> and Sub <x> with the same value: one line, '<x>' (condensed, dev 12-16)
        local val, drop = {}, {};
        for _, r in ipairs(rows) do val[r[1]] = r[2]; end
        for _, r in ipairs(rows) do
            local rest = r[1]:match('^Main (.+)$');
            if (rest ~= nil and val['Sub ' .. rest] ~= nil and val['Sub ' .. rest] == r[2]) then
                r[1] = rest; drop['Sub ' .. rest] = true;
            end
        end
        local kept = {};
        for _, r in ipairs(rows) do if (not drop[r[1]]) then kept[#kept + 1] = r; end end
        rows = kept;
        gear.flat = rows;
    end
    -- as many pairs to a line as fit, each column as wide as its own names and values; the long names after the short
    -- ones, on lines of their own (dev 12-26 shot: one long name made it one pair to a line)
    local fs, lh = imgui.GetFontSize(), imgui.GetTextLineHeightWithSpacing();
    local have = (w or theme.px(380)) - theme.px(36);   -- the box's padding and scroll bar
    if (gear.cols == nil or gear.cols.rows ~= rows or gear.cols.w ~= have or gear.cols.fs ~= fs) then
        local short, long = {}, {};
        for _, r in ipairs(rows) do local t = (#r[1] <= 7) and short or long; t[#t + 1] = r; end
        gear.cols = { rows = rows, w = have, fs = fs, gear_cols(short, have, fs), gear_cols(long, have, fs) };
    end
    local h = math.max(room - lh, lh * 5 + theme.px(10));
    ML.child_push();
    if (imgui.BeginChild('##geq_gear', { w or 0, h }, BORDER)) then
        local x0 = imgui.GetCursorPosX();
        for _, c in ipairs(gear.cols) do
            for q, r in ipairs(c.rows) do
                local k = (q - 1) % c.n + 1;
                local x = x0;
                for m = 1, k - 1 do x = x + c.nw[m] + c.vw[m] + fs * 1.7; end
                if (k > 1) then imgui.SameLine(x); end
                imgui.Text(r[1]);
                local v = tostring(r[2]);
                imgui.SameLine(x + c.nw[k] + fs * 0.6 + c.vw[k] - (imgui.CalcTextSize(v)));
                imgui.Text(v);
            end
        end
    end
    imgui.EndChild();
    ML.child_pop();
end
-- The hovered / picked piece, in a framed box along the window's bottom: its icon, name, slot / level / jobs, and side by
-- side its text and its augments, so nothing is cut (dev 12-26: "still a bit awkward"; it was a 7 line box that
-- scrolled). As tall as the tallest piece shown since the window opened, so it doesn't jump from piece to piece.
local box = { h = 0, at = -10 };
local function info(f, ci, w)
    local lh, now = imgui.GetTextLineHeightWithSpacing(), os.clock();
    if (now - box.at > 1) then box.h = lh * 6; end
    box.at = now;
    ML.child_push();
    if (imgui.BeginChild('##geq_info', { w, math.min(box.h, lh * 16) }, BORDER)) then
        local y0 = imgui.GetCursorPosY();
        if (f == nil) then imgui.TextDisabled('Point at a piece to read it.');
        else
            local s = math.floor(imgui.GetFontSize() * 2.2);
            local ic = (f.Id ~= nil) and icon(f.Id) or nil;
            local x, y = imgui.GetCursorScreenPos();
            if (ic ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = x, y, x + s, y + s;
                DL.AddRectFilled(imgui.GetWindowDrawList(), V1, V2, SLOT_BG, 3);
                DL.AddImage(imgui.GetWindowDrawList(), ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            end
            imgui.Dummy({ s, s });
            imgui.SameLine(0, theme.px(8));
            imgui.BeginGroup();
            imgui.PushTextWrapPos(0);
            imgui.TextColored(GOLD, name_of(f));
            local okn, ni = pcall(require, 'modules/npcitem');   -- slot, level and jobs (dev 12-26)
            if (okn) then ni.jobs_line(f); end
            imgui.PopTextWrapPos();
            imgui.EndGroup();
            local d = desc(f);
            local a = (ci ~= nil) and gear.augat[ci] or gear.augs[f.Id or 0];   -- augments, Path / Rank first (MeebSwap)
            local cx = imgui.GetCursorPosX();
            local half = (a ~= nil) and math.floor(w * 0.55) or 0;   -- no augments: the text has the whole width
            imgui.BeginGroup();
            imgui.PushTextWrapPos((half > 0) and (cx + half - theme.px(10)) or 0);
            if (d ~= '') then imgui.Text(d); else imgui.Dummy({ 1, 1 }); end
            imgui.PopTextWrapPos();
            imgui.EndGroup();
            if (a ~= nil) then
                imgui.SameLine(cx + half);
                imgui.BeginGroup();
                imgui.PushTextWrapPos(0);
                imgui.TextColored({ 0.55, 0.75, 1, 1 }, a);
                imgui.PopTextWrapPos();
                imgui.EndGroup();
            end
        end
        box.h = math.max(box.h, imgui.GetCursorPosY() - y0 + theme.px(14));
    end
    imgui.EndChild();
    ML.child_pop();
end
local last_focus, last_fci = nil, nil;   -- last frame's: the slot list (drawn after the box) sets focus later in the frame

local draw;   -- (below) the window itself; native: the game's menu is open (hidden) under it

function M.render()
    if (cfg == nil) then return; end
    if (cfg.equip_replace ~= true) then
        if (was_open) then pcall(U.game_windows_vis, HIDE, 1); pcall(U.help_bar, 'equip', false); was_open = false; end
        if (M.free) then return draw(false); end
        return;
    end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);   -- true: still open while we hide it
    for k in pairs(ids) do ids[k] = nil; end
    pcall(U.game_window_ids, ids);
    local native = ok and n > 0;
    if (not native and M.free) then return draw(false); end   -- opened from the meeb Commands menu, no game menu
    if (not ok or n == 0) then
        if (was_open) then pcall(U.game_windows_vis, HIDE, 1); pcall(U.help_bar, 'equip', false); end   -- (open ones the game keeps: shown again)
        was_open, sel = false, nil;
        kb.on, kb.col, kb.k, kb.lrow, kb.find, kb.to_find, kb.from_find, kb.wait = false, 'grid', 1, 1, false, false, false, false;
        for k in pairs(base) do base[k] = nil; end
        for k in pairs(ids) do base[k] = true; end
        return;
    end
    if (not was_open) then opened_at = os.clock(); end
    was_open = true;
    -- only windows that open with the menu, in its first half second (as meeb Commands); not printed in chat
    if (os.clock() - opened_at < 0.5) then
        for id in pairs(ids) do
            if (not base[id] and not KEEP[id] and not HIDE[id]) then HIDE[id] = true; told[id] = true; end
        end
    end
    pcall(U.game_windows_vis, HIDE, 0);
    pcall(U.help_bar, 'equip', true);   -- the top help bar too (modules/ui.lua)
    M.free = false;   -- the game's own menu took over
    return draw(true);
end

draw = function (native)
    local mm = AshitaCore:GetMemoryManager();
    local inv, pl = mm:GetInventory(), mm:GetPlayer();
    if (inv == nil or pl == nil) then return; end
    local job, lvl = pl:GetMainJob(), pl:GetMainJobLevel();
    keys(inv, job, lvl);
    local d = imgui.GetIO().DisplaySize;
    -- The game still draws the menu's empty slot boxes after its window's visibility bytes are cleared (seen in game
    -- 12-14): a solid patch over the game's equipment window, under every ImGui window, so they don't show through
    -- (or show at the game's spot when this window is moved away). Not needed while the meebhide plugin hides the
    -- game's window outright (U.native_hide_on).
    if (native and not (U.native_hide_on ~= nil and U.native_hide_on())) then
        local bl = imgui.GetBackgroundDrawList();
        V1[1], V1[2] = math.floor(out[2] * d.x), math.floor(out[3] * d.y);
        V2[1], V2[2] = math.ceil(out[4] * d.x), math.ceil(out[5] * d.y);
        DL.AddRectFilled(bl, V1, V2, COVER, theme.px(4));
    end
    -- where it was moved to (Move windows: dragged like the other MeebUI windows), else where the game's menu is
    -- Over the game's menu: the 4 x 4 grid is sized to that patch and its top-left pinned to the patch's, so the gear
    -- sits inside it and no patch shows beside the window (dev 12-17: pinned, a moved spot is for the free window only).
    -- With the meebhide plugin hiding the game's window there is no patch to sit on, so a moved spot holds there too
    -- (tester 12-18: it kept snapping back to the game's spot).
    local hidden = native and U.native_hide_on ~= nil and U.native_hide_on() == true;
    local ex, ey = tonumber(cfg.equip_x), tonumber(cfg.equip_y);
    local pin = nil;
    if ((native and not hidden) or ex == nil or ey == nil) then
        if (native) then
            ex, ey = math.floor(out[2] * d.x), math.floor(out[3] * d.y);
            pin = math.min(math.ceil(out[4] * d.x) - ex, math.ceil(out[5] * d.y) - ey);
            if (goff ~= nil) then ex, ey = ex - goff[1], math.max(0, ey - goff[2]); end
        else ex, ey = math.floor(d.x * 0.1), math.floor(d.y * 0.15); end
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('equip');
    snap.pre('equip', true);
    local fp = theme.font_push((tonumber(cfg.equip_fs) or 100) / 100);
    if (imgui.Begin('##meebui_equip', P_OPEN, FLAGS)) then
        snap.post('equip', snap.all);   -- only with Move windows on, so a click on a slot never starts a drag
        snap.grab('equip');             -- (and then from anywhere in it, slots too: they do nothing while moving)
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('equip') and (hidden or not native)) then
            if (wx ~= cfg.equip_x or wy ~= cfg.equip_y) then cfg.equip_x, cfg.equip_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'equip');
        local sz, gap = theme.px(40), theme.px(4);
        if (pin ~= nil and pin > 4 * gap + 64) then sz = math.floor((pin - 3 * gap) / 4); end
        -- one header line: Equipment, your name and title; the how-to on hover
        local party = mm:GetParty();
        ML.title('Equipment');
        if (imgui.IsItemHovered()) then imgui.SetTooltip('Click a slot to pick its gear; right click takes it off.'); end
        imgui.SameLine(0, theme.px(10));
        imgui.TextColored(GOLD, party and party:GetMemberName(0) or '');
        local title = U.title_name(pl);
        if (title ~= nil) then imgui.SameLine(); imgui.TextDisabled(title); end
        if (not native) then   -- at the window's top right (dev 12-16)
            if (ML.close('##geq_close')) then M.free = false; end
        end
        focus, focus_hov, focus_ci = nil, false, nil;
        local sw = 4 * (sz + gap) - gap;
        local top_w = nil;
        imgui.BeginGroup();   -- the grid (resistances under it) | job, HP / MP / TP and attributes | the slot's list
        imgui.BeginGroup();
        local gx, gy = draw_grid(inv, sz, gap);
        goff = { gx - wx, gy - wy };
        imgui.Dummy({ 0, theme.px(2) });
        local rw = resists(pl) or 0;
        local _, left_y = imgui.GetCursorScreenPos();
        imgui.EndGroup();
        imgui.SameLine(0, theme.px(12));
        imgui.BeginGroup();
        local stw = stats(pl) or theme.px(300);
        local f = focus or last_focus;
        local fci = (focus ~= nil) and focus_ci or last_fci;
        if (list_last ~= nil and sel ~= nil and (list_last.hov or not focus_hov)) then f, fci = list_last.res, list_last.ci; end
        ask_ci = fci;
        do
            local _, cy = imgui.GetCursorScreenPos();
            gear_totals(stw, math.max(imgui.GetTextLineHeightWithSpacing() * 4, (left_y or cy) - cy - theme.px(4)));
        end
        local _, right_y = imgui.GetCursorScreenPos();
        imgui.EndGroup();
        top_w = math.max(sw, rw) + theme.px(12) + stw;
        if (sel ~= nil) then
            imgui.SameLine();
            imgui.BeginGroup();
            draw_list(inv, job, lvl, theme.px(260), math.max((left_y or gy) - gy, (right_y or gy) - gy, 4 * (sz + gap)) - imgui.GetFrameHeightWithSpacing() * 2);
            imgui.EndGroup();
        end
        imgui.EndGroup();
        info(f, fci, (sel ~= nil) and (top_w + theme.px(268)) or top_w);
        last_focus, last_fci = focus, focus_ci;
        list_last, list_cur = list_cur, nil;
    end
    imgui.End();
    theme.font_pop(fp);
end

-- Unload or switched off while open: give the game its windows back.
function M.restore() if (was_open) then pcall(U.game_windows_vis, HIDE, 1); was_open = false; end pcall(U.help_bar, 'equip', false); end

function M.set_cfg(t) cfg = t; end
M.desc = desc;   -- an item's description as text (meeb Items / shop use it)
-- a bag piece's augments (Path / Rank first) from MeebSwap, asked while meeb Items keeps calling this for it (dev 12-21)
function M.aug_at(c, i)
    if (c == nil or i == nil) then return nil; end
    ext_ci, ext_t = c * 256 + i, os.clock();
    pcall(gear_poll);
    return gear.augat[ext_ci];
end
M.decode = decode;   -- the game's text (Shift-JIS, control bytes) as plain text (meeb Yes/No uses it)

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.equip_x, cfg.equip_y = nil, nil;
        pcall(snap.detach, 'equip');
        pcall(require('settings').save, 'bar');
        return 'meeb equipment window: back where the game\'s Equipment menu opens.';
    end
    cfg.equip_replace = (cfg.equip_replace ~= true);
    pcall(require('settings').save, 'bar');
    return 'meeb equipment window ' .. (cfg.equip_replace and 'on: it takes the place of the game\'s Equipment menu.' or 'off.');
end

-- shared with meeb Check (modules/checkwin.lua)
M.icon, M.GRID, M.NAMES, M.TAGS, M.desc = icon, GRID, NAMES, SLOT_TAG, desc;

return M;
