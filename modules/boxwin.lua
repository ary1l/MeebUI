--[[
* MeebUI: Delivery Box contents and your auction sales as text lists, part of meeb lists (its switch and text size:
* lists_replace, lists_fs; groups moghouse / auction). dev 12-25: 1.0 should run on meeb menus.
* Beside the game's window, which is left as it is and not read. Read only: nothing is sent, taken or returned here.
*   Delivery Box: the 8 slots by name, how many, and who from / to (the game's grid shows pictures, one name at a time).
*   Auction House: what you have on sale and its price, once the game has asked for it (Sales Status) this visit.
*
* Sources:
*   0x004B S->C GP_SERV_PBX_RESULT (atom0s XiPackets): Command +4, BoxNo +5 (1 in, 2 out), PostWorkNo +6 (slot 0-7), Result
*     +0xC (1 done, 2 on its way); with 0x58 bytes GP_POST_BOX_STATE at +0x10: Stat, name +0x14 (16), ItemNo +0x30, Stack
*     +0x38. Commands 0x0D / 0x0E: a box opens. An emptied slot comes with Stat 0 (LandSandBoat 0x04b_pbx_result.cpp).
*   0x004C S->C GP_SERV_AUC (atom0s XiPackets): Command +4, slot +5 (0-6), Result +6, parcel at +0x14: Stat, ItemNo +0x28,
*     ItemQuantity +0x2A (LandSandBoat 0x04c_auc.cpp: 0 a stack, 1 a single), Price +0x2C. Command 2: the auction opens.
*   windows: docs/native-window-ids.md ('delivery', 'post2', 'rmpost'; 'auc1', 'auc3'). Untested in game.
--]]

require('common');
local bit   = require('bit');
local imgui = require('imgui');
local settings = require('settings');
local theme = require('modules/theme');
local snap  = require('modules/snap');
local ML    = require('modules/menulook');
local U     = require('modules/ui');

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local box = { [1] = {}, [2] = {} };   -- box[1 in / 2 out][slot 0-7] = { id, n, who, stat }
local which = 1;                      -- the box the game last spoke of
local sale = {};                      -- sale[slot 0-6] = { id, n, price, stat }

local function u16(d, o) return d:byte(o + 1) + d:byte(o + 2) * 256; end
local function u32(d, o) return u16(d, o) + u16(d, o + 2) * 65536; end

function M.packet_in(e)
    local d = e.data;
    if (e.id == 0x000A) then box, sale = { [1] = {}, [2] = {} }, {}; return; end
    if (d == nil or (e.id ~= 0x004B and e.id ~= 0x004C)) then return; end
    local size = math.min(#d, tonumber(e.size) or #d);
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

local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local out, moved = {}, false;
local BOXW = { ['delivery'] = true, ['post2   '] = true, ['rmpost  '] = true };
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
        if (rows[1] == nil) then imgui.TextDisabled(empty); end
        local w1, w2 = 0, 0;
        for _, r in ipairs(rows) do
            w1, w2 = math.max(w1, (imgui.CalcTextSize(r[1]))), math.max(w2, (imgui.CalcTextSize(r[2])));
        end
        local x0 = imgui.GetCursorPosX();
        for _, r in ipairs(rows) do
            imgui.TextColored(ML.text(), r[1]);
            if (r[2] ~= '') then imgui.SameLine(x0 + w1 + theme.px(16)); imgui.TextDisabled(r[2]); end
            if (r[3] ~= nil) then imgui.SameLine(x0 + w1 + w2 + theme.px(32)); imgui.TextColored(ML.accent(), r[3]); end
        end
    end
    imgui.End();
    theme.font_pop(fp);
end

local function find(want)
    local ok, n = pcall(U.game_windows, want, out, false, true);
    if (not ok or (n or 0) == 0) then return nil; end
    local r = { 0, 1 };
    for i = 0, n - 1 do r[1], r[2] = math.max(r[1], out[i * 5 + 4]), math.min(r[2], out[i * 5 + 3]); end
    return r;
end

function M.render()
    if (cfg == nil or cfg.lists_replace ~= true) then return; end
    local off = type(cfg.lists_off) == 'table' and cfg.lists_off or {};
    if (not off.moghouse) then
        local r = find(BOXW);
        if (r ~= nil) then
            draw((which == 2) and 'Outgoing' or 'Delivery Box', rows_box(which), r, 'Nothing here.');
            return;
        end
    end
    if (not off.auction and next(sale) ~= nil) then
        local r = find(AUCW);
        if (r ~= nil) then
            local rows = rows_sale();
            draw(('On sale %d/7'):format(#rows), rows, r, '');
        end
    end
end

function M.reset() if (cfg ~= nil) then cfg.boxwin_x, cfg.boxwin_y = nil, nil; pcall(snap.detach, 'boxwin'); end end

ashita.events.register('packet_in', 'meebui_boxwin_in', require('modules/report').wrap('Delivery Box packets', M.packet_in));

return M;
