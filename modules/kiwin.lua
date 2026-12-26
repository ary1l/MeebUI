--[[
* MeebUI: meeb Key items list, in place of the game's key item window (Game UI page, /meebui ki).
*
* While the game's key item window is open (opened from the game's main menu as always), it is hidden and this list
* is drawn where it was: every key item you have, by name, with a Find box; a click shows its description. It only
* reads: nothing is sent. Escape closes the game's window, and this list with it. /meebui ki open shows it without
* the game's window (again: close it).
*
* Sources:
*   window id ..... 'evitem  ' (onimitch/ffxi-ashita-minimapcontrol defines.lua; the client's own menu table as XIUI+
*                   lists it: Team-XIUI/XIUIplus src/shared/native_menu_windows.hpp). Status > Currencies and
*                   Currencies 2 are the same id on pages 1 / 2: those stay the game's (ui.lua currency_page).
*   owned ......... Ashita IPlayer:HasKeyItem(id) (Ashita v4 SDK); ids 0 - 3583: the server fills the client's key
*                   items in tables 0 - 6 of 512 bits (atom0s XiPackets 0x0055 GP_SERV_COMMAND_SCENARIOITEM,
*                   GetItemFlag[16] x 32 bits, TableIndex 0 - 6).
*   names ......... IResourceManager:GetString('keyitems.names' / 'keyitems.descriptions', id) (Ashita's own
*                   itemwatch addon listmanager.lua; tables in config/ashita/ashita.datmap.ini). Shift-JIS, with
*                   symbols such as the stars in "Sow★Your★Seed!" (Windower Resources key_items.lua id 2412).
*   hiding ........ modules/ui.lua game_windows_vis / game_windows_cursor, as meeb Commands.
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local U     = require('modules/ui');
local snap  = require('modules/snap');
local equipwin = require('modules/equipwin');

local M = { free = false };

local WANT = { ['evitem  '] = true };
local MAX_ID = 3583;
local out, names = {}, {};
local cfg = nil;
local was_open = false;
local moved = false;
local filter = { '' };
local pick = nil;            -- the key item clicked: its description shows
local have = { t = -10, list = {}, key = nil, shown = {} };
local P_OPEN = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 200);
-- the detached description's window: moves by dragging (the list's own window doesn't)
local DFLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoSavedSettings);
local detached = nil;   -- this frame: draws the description in its own window
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;

local mm = AshitaCore:GetMemoryManager();
local rm = AshitaCore:GetResourceManager();

-- The game's text (Shift-JIS: ★ in "Sow★Your★Seed!", ♪, ♂) as the font can draw it (meeb Equipment's decoder);
-- a description's own line breaks (cut for the game's narrow window) joined, so ImGui wraps it to this width.
local descs = {};
local function text(s)
    local ok, d = pcall(equipwin.decode, s);
    return (ok and type(d) == 'string') and d or s;
end
local function kdesc(id)
    local d = descs[id];
    if (d == nil) then
        local s = rm:GetString('keyitems.descriptions', id);
        d = (s ~= nil and s ~= '') and text(s):gsub('\n\n+', '\0'):gsub('\n', ' '):gsub('%z', '\n\n'):gsub('  +', ' ') or false;
        descs[id] = d;
    end
    return d or nil;
end

local function kname(id)
    local n = names[id];
    if (n == nil) then
        local s = rm:GetString('keyitems.names', id);
        n = (s ~= nil and s ~= '' and s ~= '.') and text(s) or false;
        names[id] = n;
    end
    return n or nil;
end

-- the key items you have, by name (read again each second while shown: one arrives, one is used up)
local function owned()
    local now = os.clock();
    if (now - have.t < 1) then return have.list; end
    have.t = now;
    local pl = mm:GetPlayer();
    local list = have.list;
    for i = #list, 1, -1 do list[i] = nil; end
    if (pl == nil) then return list; end
    for id = 0, MAX_ID do
        if (pl:HasKeyItem(id)) then
            local n = kname(id);
            if (n ~= nil) then list[#list + 1] = { id = id, name = n, low = n:lower() }; end
        end
    end
    table.sort(list, function (a, b) return a.low < b.low; end);
    have.key = nil;
    return list;
end

local function shown()
    local list = owned();
    local q = filter[1]:lower();
    if (have.key == q) then return have.shown; end
    have.key = q;
    local s = have.shown;
    for i = #s, 1, -1 do s[i] = nil; end
    for _, e in ipairs(list) do
        if (q == '' or e.low:find(q, 1, true) ~= nil) then s[#s + 1] = e; end
    end
    return s;
end

local function draw(native)
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.ki_x), tonumber(cfg.ki_y);
    if (ex == nil or ey == nil) then
        if (native) then ex, ey = math.floor(out[2] * d.x), math.floor(out[3] * d.y);
        else ex, ey = math.floor(d.x * 0.30), math.floor(d.y * 0.25); end
    end
    local w = theme.px(300);
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('ki');
    snap.pre('ki', true);
    local fp = theme.font_push((tonumber(cfg.ki_fs) or 100) / 100);
    if (imgui.Begin('##meebui_ki', P_OPEN, FLAGS)) then
        snap.post('ki', snap.all);
        snap.grab('ki');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('ki')) then
            if (wx ~= cfg.ki_x or wy ~= cfg.ki_y) then cfg.ki_x, cfg.ki_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');   -- meeb Commands' look
        local list = shown();
        -- the description: below (the default), above, left or right of the list, or in a window of its own you can
        -- move (cfg.ki_desc; Game UI > meeb Key items > Description, or /meebui ki desc <side>; dev 12-15)
        local side = M.SIDES[cfg.ki_desc] and cfg.ki_desc or 'below';
        local function desc()
            if (pick == nil) then return; end
            imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
            imgui.Text(kdesc(pick) or '(no description)');
            imgui.PopTextWrapPos();
        end
        if (side == 'above') then desc(); end
        if (side == 'left' and pick ~= nil) then
            imgui.BeginGroup(); imgui.Dummy({ w, 0 }); desc(); imgui.EndGroup(); imgui.SameLine();
        end
        imgui.BeginGroup();
        ML.title(('Key Items  (%d)'):format(#have.list));
        imgui.SetNextItemWidth(w);
        imgui.InputTextWithHint('##gki_find', 'Find...', filter, 64);
        ML.child_push();
        imgui.BeginChild('##gki_list', { w, theme.px(260) }, BORDER);
        ML.child_pop();
        if (#list == 0) then imgui.TextDisabled('Nothing here.'); end
        for n, e in ipairs(list) do
            ML.sel_push();
            ML.lit(pick == e.id, false, imgui.GetContentRegionAvail() or w);
            if (ML.selectable(e.name .. '##gki_' .. n, pick == e.id) and not snap.all) then
                pick = (pick == e.id) and nil or e.id;
            end
            ML.sel_pop();
        end
        imgui.EndChild();
        imgui.EndGroup();
        if (side == 'right' and pick ~= nil) then
            imgui.SameLine(); imgui.BeginGroup(); imgui.Dummy({ w, 0 }); desc(); imgui.EndGroup();
        end
        if (side == 'below') then desc(); end
        detached = (side == 'detached') and desc or nil;
        if (not native) then
            if (ML.close('##gki_close')) then M.free = false; end
        end
    end
    imgui.End();
    -- detached: its own window, moved by dragging it (cfg.ki_dx / ki_dy; first beside the list)
    if (detached ~= nil and pick ~= nil) then
        local dx, dy = tonumber(cfg.ki_dx), tonumber(cfg.ki_dy);
        if (dx == nil or dy == nil) then dx, dy = ex + w + theme.px(40), ey; end
        imgui.SetNextWindowPos({ dx, dy }, ImGuiCond_Appearing);
        if (imgui.Begin('##meebui_ki_desc', nil, DFLAGS)) then
            local px, py = imgui.GetWindowPos();
            local pw, ph = imgui.GetWindowSize();
            theme.plate(imgui.GetWindowDrawList(), px, py, px + pw, py + ph, ML.bg(), 'cmd');
            detached();
            if (not imgui.IsMouseDown(0) and (px ~= tonumber(cfg.ki_dx) or py ~= tonumber(cfg.ki_dy))) then
                cfg.ki_dx, cfg.ki_dy = px, py;
                pcall(settings.save, 'bar');
            end
        end
        imgui.End();
    end
    detached = nil;
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    if (cfg.ki_replace ~= true) then
        if (was_open) then M.restore(); end
        if (M.free) then draw(false); end
        return;
    end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);   -- true: still open while we hide it
    if (ok and n > 0) then
        -- Status > Currencies / Currencies 2 use this id too: leave those to the game (ui.lua currency_page)
        local okw, win = pcall(U.game_window_addr, 'evitem  ');
        local okp, page = false, 0;
        if (okw and win ~= nil) then okp, page = pcall(U.currency_page, win); end
        if (okp and page ~= nil and page > 0) then n = 0; end
    end
    if (not ok or n == 0) then
        if (was_open) then M.restore(); end
        if (M.free) then draw(false); end
        return;
    end
    was_open = true;
    pcall(U.game_windows_vis, WANT, 0);
    pcall(U.game_windows_cursor, WANT, 0);
    pcall(U.help_bar, 'ki', true);   -- the top help bar too, as meeb Commands (dev 12-15: it stayed up)
    M.free = false;
    draw(true);
end

-- Unload, switched off or the window closed: give the game its window back.
function M.restore()
    if (was_open) then pcall(U.game_windows_vis, WANT, 1); pcall(U.game_windows_cursor, WANT, 1); was_open = false; end
    pcall(U.help_bar, 'ki', false);
end

M.SIDES = { below = true, above = true, left = true, right = true, detached = true };
function M.set_cfg(t) cfg = t; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'open') then
        M.free = not M.free;
        have.t = -10;
        return nil;
    end
    local side = arg and arg:match('^desc%s*(%a*)$');
    if (side ~= nil) then
        if (not M.SIDES[side]) then return 'meeb Key items: /meebui ki desc below | above | left | right | detached'; end
        cfg.ki_desc = side;
        pcall(settings.save, 'bar');
        return 'meeb Key items: the description shows ' .. ((side == 'detached') and 'in its own window (drag it).' or side .. ' the list.');
    end
    if (arg == 'reset') then
        cfg.ki_x, cfg.ki_y, cfg.ki_dx, cfg.ki_dy = nil, nil, nil, nil;
        pcall(snap.detach, 'ki');
        pcall(settings.save, 'bar');
        return 'meeb Key items: back where the game\'s key item window opens.';
    end
    cfg.ki_replace = (cfg.ki_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Key items ' .. (cfg.ki_replace and 'on: it takes the place of the game\'s key item window.' or 'off.');
end

return M;
