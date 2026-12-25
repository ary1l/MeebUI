--[[
* MeebUI: meeb Widescan (dev 12-25: 1.0 should run on meeb menus; the game's Widescan list had no meeb version).
* A list of what the last wide scan found, beside the game's own list, with a name filter, nearest first:
* a click tracks the entry (as the game's own pick), a right click targets it. Off by default (/meebui scan).
*
* Sources (atom0s XiPackets):
*   0x0F4 S->C GP_SERV_COMMAND_TRACKING_LIST: one entry per packet: ActIndex u16 (+0x04), Level u8 (+0x06), Type 3 bits
*         (+0x07: 1 friendly NPC green, 2 enemy red, 0 player / named, hidden when sName is empty), x / z int16
*         (+0x08 / +0x0A, the distance from you), sName[16] (+0x0C).
*   0x0F4 C->S GP_CLI_COMMAND_TRACKING_LIST: the client asks for a scan: the list starts over.
*   0x0F5 C->S GP_CLI_COMMAND_TRACKING_START: ActIndex u32 (+0x04): track that entity (what the game's list sends).
* The game's list window id 'scanlist' (XIUI+ native_menu_windows.hpp, docs/native-window-ids.md). The game's window is
* left as it is: meeb's list sits beside it and reads nothing from it. Untested in game.
--]]

local imgui = require('imgui');
local settings = require('settings');
local bit   = require('bit');
local theme = require('modules/theme');
local snap  = require('modules/snap');
local U     = require('modules/ui');
local ML    = require('modules/menulook');

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local list, got_at = {}, 0;   -- list[i] = { idx, lv, kind, x, z, name }
local FILTER = { '' };
local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;
local moved = false;
local KIND_COL = { [0] = { 0.45, 0.65, 1, 1 }, [1] = { 0.45, 0.9, 0.45, 1 }, [2] = { 1, 0.45, 0.45, 1 } };

local function s16(v) return (v >= 0x8000) and (v - 0x10000) or v; end
function M.packet_in(e)
    if (e.id ~= 0x00F4 or e.data == nil or #e.data < 0x1C) then return; end
    local d = e.data;
    local b = function (o) return d:byte(o + 1); end
    local idx = b(4) + b(5) * 256;
    local kind = bit.band(b(7), 0x07);
    local name = d:sub(0x0C + 1, 0x0C + 16):gsub('%z.*$', '');
    if (kind == 0 and name == '') then return; end   -- the game hides these too (XiPackets note)
    if (name == '') then
        local ok, n = pcall(function () return AshitaCore:GetMemoryManager():GetEntity():GetName(idx); end);
        name = (ok and n ~= nil and n ~= '') and n or ('#' .. idx);
    end
    list[#list + 1] = { idx = idx, lv = b(6), kind = kind, x = s16(b(8) + b(9) * 256), z = s16(b(10) + b(11) * 256), name = name };
    got_at = os.clock();
end
function M.packet_out(e)
    if (e.id == 0x00F4) then list = {}; end   -- a new scan
end

local function track(idx)
    AshitaCore:GetPacketManager():AddOutgoingPacket(0xF5, { 0xF5, 0x04, 0x00, 0x00,
        bit.band(idx, 0xFF), bit.band(bit.rshift(idx, 8), 0xFF), 0x00, 0x00 });
end

local out = {};
function M.render()
    if (cfg == nil or cfg.scan_on ~= true) then return; end
    local ok, n = pcall(U.game_windows, { ['scanlist'] = true }, out, false, true);
    if (not (ok and (n or 0) > 0) and not snap.all) then return; end
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.scan_x), tonumber(cfg.scan_y);
    if (ex == nil or ey == nil) then
        ex = (ok and (n or 0) > 0) and math.floor((out[4] or 0.3) * d.x + 8) or math.floor(d.x * 0.3);
        ey = (ok and (n or 0) > 0) and math.floor((out[3] or 0.2) * d.y) or math.floor(d.y * 0.2);
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.pre('scan', true);
    if (imgui.Begin('##meebui_scan', P_OPEN, FLAGS)) then
        snap.post('scan', snap.all);
        snap.grab('scan');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('scan')) then cfg.scan_x, cfg.scan_y, moved = wx, wy, true;
        elseif (moved) then moved = false; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title(('Widescan (%d)'):format(#list));
        local w = theme.px(260);
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##meebui_scan_find', 'Find a name', FILTER, 32);
        local f = (FILTER[1] or ''):lower();
        local rows = {};
        for _, v in ipairs(list) do
            if (f == '' or v.name:lower():find(f, 1, true)) then rows[#rows + 1] = v; end
        end
        table.sort(rows, function (a, b) return a.x * a.x + a.z * a.z < b.x * b.x + b.z * b.z; end);
        ML.child_push();
        imgui.BeginChild('##meebui_scan_rows', { w, theme.px(300) }, BORDER);
        ML.child_pop();
        ML.sel_push();
        -- name, then level and distance in columns of their own, measured (any font), at the right end
        local x0, cw = imgui.GetCursorPosX(), imgui.GetContentRegionAvail();
        local dw = imgui.CalcTextSize('8888') or 0;
        local lw = (imgui.CalcTextSize('Lv888') or 0) + theme.px(10);
        for i, v in ipairs(rows) do
            local dist = math.floor(math.sqrt(v.x * v.x + v.z * v.z) + 0.5);
            imgui.PushStyleColor(ImGuiCol_Text, KIND_COL[v.kind] or KIND_COL[0]);
            if (ML.selectable(v.name .. '##scan' .. i, false) and not snap.all) then pcall(track, v.idx); end
            if (imgui.IsItemClicked(1)) then
                pcall(function () AshitaCore:GetMemoryManager():GetTarget():SetTarget(v.idx, false); end);
            end
            if (v.lv > 0) then imgui.SameLine(x0 + cw - dw - lw); imgui.Text('Lv' .. v.lv); end
            local ds = tostring(dist);
            imgui.SameLine(x0 + cw - (imgui.CalcTextSize(ds) or 0));
            imgui.Text(ds);
            imgui.PopStyleColor(1);
        end
        ML.sel_pop();
        if (#rows == 0) then imgui.TextDisabled((#list == 0) and 'Nothing yet: run a wide scan.' or 'No name matches.'); end
        imgui.EndChild();
        imgui.TextDisabled('Click: track   Right click: target');
    end
    imgui.End();
end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then cfg.scan_x, cfg.scan_y = nil, nil; pcall(settings.save, 'bar'); return 'meeb Widescan: back beside the game\'s list.'; end
    cfg.scan_on = (cfg.scan_on ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Widescan ' .. (cfg.scan_on and 'on: beside the game\'s Widescan list (click tracks, right click targets).' or 'off.');
end

local wrap = require('modules/report').wrap;
ashita.events.register('packet_in', 'meebui_scanwin_in', wrap('Widescan packets', M.packet_in));
ashita.events.register('packet_out', 'meebui_scanwin_out', wrap('Widescan packets', M.packet_out));

return M;
