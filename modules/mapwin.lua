--[[
* MeebUI: meeb Map (off by default, /meebui map window; alpha). While the game's own map is open, the whole map of the
* zone and floor you are on, drawn by meebMinimap (minimap.full: the client's map image or Remapster's art, the drawn
* map where the client has none, Sheol's floor pictures), with you and the same dots; the game's map window hidden
* behind it. Keys still go to the game's map: Escape closes both.
*
* Sources:
*   window ........ 'mapframe' (Map), from the client's window table as listed by XIUI+ (docs/native-window-ids.md).
*                   'maplist' (Map > Change Map's list) seen with /meebui winlog in game (dev, 12-20, Al'Taieu).
*                   Once it shows, meeb Map steps aside and the game's own map is shown until the map is closed, so
*                   the map picked there is the game's. Widescan's windows are left as they are.
*   map ........... modules/minimap.lua (its Sources).
* Not shown: the game's own map markers.
--]]

require('common');
local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local minimap  = require('modules/minimap');
local okU, U   = pcall(require, 'modules/ui');

local M = {};

local GAME = { mapframe = true };
local LIST = { ['maplist '] = true };   -- ids are 8 characters, space padded
local game_out = {};
local aside = false;   -- Change Map used: the game's map until it closes
local function list_open()
    if (not okU or U.game_windows == nil) then return false; end
    local ok, n = pcall(U.game_windows, LIST, game_out, false, false);
    if (ok and (n or 0) > 0) then return true; end
    local okf, id = pcall(U.focus_id);   -- or it holds focus
    return okf and id == 'maplist ';
end
local function game_map_open()
    if (not okU or U.game_windows == nil) then return false; end
    -- the tutorial's pictures use the map's window (vana-client menus.md, the Adventuring Primer): the game's to show
    if (U.game_window_addr('guide01 ') ~= nil) then return false; end
    local ok, n = pcall(U.game_windows, GAME, game_out, false, true);
    return ok and (n or 0) > 0;
end

local cfg = nil;
local placed, moved = false, false;
local p_open = { true };
local hidden = false;
local SIZE_MIN, SIZE_MAX = 256, 1024;

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoScrollWithMouse);
local GOLD     = theme.u32(240, 210, 120);
local DIM      = theme.u32(170, 170, 180);

local function vis(v)
    if (not okU or U.game_windows_vis == nil) then return; end
    if (v == 0 or hidden) then pcall(U.game_windows_vis, GAME, v); end
    hidden = (v == 0);
end

-- its own place, told to snap every frame (snap.home): it makes room for meebChat and other menus, and that isn't saved
local home_x, home_y = nil, nil;
local function place(w)
    if (placed) then return; end
    local x, y = cfg.mapw_x, cfg.mapw_y;
    if (x == nil or x < 0) then   -- first time: the middle of the screen
        local io = imgui.GetIO();
        x, y = math.floor((io.DisplaySize.x - w) / 2), math.floor((io.DisplaySize.y - w) / 2);
    end
    home_x, home_y = x, y;
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    placed = true;
end

function M.render()
    if (cfg == nil or cfg.mapw_on ~= true) then placed = false; if (hidden) then vis(1); end return; end
    local pl = AshitaCore:GetMemoryManager():GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then placed = false; return; end
    local list = list_open();
    local open = game_map_open();
    if (list) then aside = true; elseif (not open) then aside = false; end
    if (aside) then placed = false; if (hidden) then vis(1); end return; end
    -- closed: 'hidden' is kept, so if the game reuses its window and meeb has no map next time, it is shown again
    if (not open) then placed = false; if (hidden and U.game_window_addr('guide01 ') ~= nil) then vis(1); end return; end
    local w = theme.px(tonumber(cfg.mapw_size) or 512);
    local pad, lh = theme.px(6), imgui.GetTextLineHeight();
    place(w + pad * 2);
    snap.home(home_x, home_y);
    snap.pre('mapw', true);
    local flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    p_open[1] = true;
    local have = false;
    if (imgui.Begin('##meebui_mapwin', p_open, flags)) then
        snap.post('mapw', true);
        local wx, wy = imgui.GetWindowPos();
        imgui.Dummy({ w + pad * 2, w + lh + pad * 3 });
        local dl = imgui.GetWindowDrawList();
        local ww, wh = imgui.GetWindowSize();
        -- the meeb menus' panel at their opacity (Look & game UI > meeb menus), as the other meeb windows
        local okL, ML = pcall(require, 'modules/menulook');
        theme.plate(dl, wx, wy, wx + ww, wy + wh, okL and ML.bg() or theme.u32(14, 12, 6, 200), 'mapw');
        local ok, name, why = pcall(minimap.full, dl, wx + pad, wy + pad * 2 + lh, w);
        if (not ok) then imgui.End(); error(name, 0); end
        have = (name ~= nil);
        theme.text_outlined(dl, wx + pad, wy + pad, have and GOLD or DIM, name or why or 'No map here');
        if (imgui.IsWindowHovered()) then
            local wheel = imgui.GetIO().MouseWheel or 0;   -- the wheel: size
            if (wheel ~= 0) then
                local s = math.max(SIZE_MIN, math.min(SIZE_MAX, (tonumber(cfg.mapw_size) or 512) + wheel * 32));
                if (s ~= cfg.mapw_size) then cfg.mapw_size, moved = s, true; end
            end
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        -- kept on screen: grown with the wheel, or saved on a bigger screen, it moves back in on the next frame
        local ds = imgui.GetIO().DisplaySize;
        if (ds ~= nil and ds.x > 0 and not snap.dragging('mapw')) then
            local cx = math.max(0, math.min(nx, math.floor(ds.x - ww)));
            local cy = math.max(0, math.min(ny, math.floor(ds.y - wh)));
            if (cx ~= nx or cy ~= ny) then nx, ny, placed = cx, cy, false; end
        end
        if (not snap.shifted('mapw')) then
            home_x, home_y = nx, ny;
            if (nx ~= cfg.mapw_x or ny ~= cfg.mapw_y) then cfg.mapw_x, cfg.mapw_y, moved = nx, ny, true; end
        end
        if (moved and not imgui.IsMouseDown(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
    -- the game's map hidden only while there is a map to show in its place
    if (have) then vis(0); elseif (hidden) then vis(1); end
end

function M.restore() if (hidden) then vis(1); end end

function M.set_cfg(t) cfg = t; placed = false; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.mapw_x, cfg.mapw_y, cfg.mapw_size, placed = -1, -1, 512, false;
        pcall(settings.save, 'bar');
        return 'meeb Map back to the middle of the screen, 512 px.';
    end
    cfg.mapw_on = (cfg.mapw_on ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Map ' .. (cfg.mapw_on and 'on: it shows in place of the game\'s map (Menu > Map). The mouse wheel over it changes its size.' or 'off.');
end

return M;
