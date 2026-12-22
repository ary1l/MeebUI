--[[
* MeebUI: hide the game's own treasure pool window while MeebUI's shows (alpha builds only, off by default,
* /meebui poolhide).
*
* Sources:
*   window id ..... 'loot    ' (Treasure Pool), from the client's own menu table as XIUI+ lists it (Team-XIUI/XIUIplus,
*                   GPL-3.0: src/shared/native_menu_windows.hpp; 'lnowin  ' Treasure Results hidden with it, 'lootope '
*                   lot/pass actions left alone). dev's probe 12-22: 'loot    ' hidden (visible 0 0) with the pool open.
*   hiding ........ modules/ui.lua game_windows_vis (the +0x69 / +0x6A bytes, as meeb Commands). Unknown whether the
*                   game honours them for this window (its main menu doesn't); if it still shows, say so.
*   Network box ... also here (dev 12-16: "look into removing/restyling that network indicator"), its own switch
*                   (net_hide_native, /meebui nethide): the top-right box (arrows, %, S send / R receive per bg-wiki
*                   Draft:Network). Id 'netstat ' is in the stock ROM/119/51.DAT menu list and in XIUI+'s HUD list
*                   (modules/menulift.lua SKIP); 'netbar  ' and 'netmeter' sit beside it in 51.DAT and are hidden too in
*                   case the box is one of them (unverified which). Restyling waits on finding where its numbers live.
* Untested in game.
--]]

require('common');
local settings = require('settings');
local U = require('modules/ui');

local M = {};
-- 'lnowin  ' (Treasure Results, the lot box beside the pool, top right) hidden with it (dev 12-22: probe showed it
-- visible 1 1 at 2432,48 while 'loot    ' was hidden; dev said yes)
local WANT = { ['loot    '] = true, ['lnowin  '] = true };
local cfg = nil;
local hid = false;
-- The lot box can still draw with its visibility bytes at 0, as gaugewin / comyn / menuwind do (modules/ctimer.lua):
-- dev 12-22 03:32Z: "didn't work" with 'lnowin  ' only in WANT. So it also goes off screen, 600 px up, with the game's
-- own move (U.game_window_move), and back to the game's place when hiding ends (as ctimer.lua move_off / move_back).
local OFF = { 'lnowin  ' };
local INFO = 'iteminfo';
local OFFY = -600;
local away = {};   -- away[id] = { win, x, y }: the game's own position
local function move_off(id)
    local win = U.game_window_addr(id);
    if (win == nil) then return; end
    local a = away[id];
    if (a ~= nil and a[1] ~= win) then away[id], a = nil, nil; end   -- a new window
    local x, y = U.game_window_pos(win);
    if (x == nil) then return; end
    if (a == nil) then
        if (y < 0) then return; end   -- already off screen (another meeb window moved it): leave it to that one
        if (U.game_window_move(win, x, y + OFFY)) then away[id] = { win, x, y }; end
    elseif (x ~= a[2] or y ~= a[3] + OFFY) then   -- the game put it back: keep its new place, move again
        a[2], a[3] = x, y;
        U.game_window_move(win, x, y + OFFY);
    end
end
local function move_back(id)
    local a = away[id];
    if (a == nil) then return; end
    away[id] = nil;
    local win = U.game_window_addr(id, true);
    if (win == a[1]) then U.game_window_move(win, a[2], a[3]); end   -- only a window still in the list
end
local last = 0;
local NET = { ['netstat '] = true, ['netbar  '] = true, ['netmeter'] = true };
local nhid, nlast = false, 0;

local function net()
    if (cfg.net_hide_native ~= true) then
        if (nhid) then pcall(U.game_windows_vis, NET, 1); nhid = false; end
        return;
    end
    local ok, n = pcall(U.game_windows_vis, NET, 0);
    if (ok and n > 0) then nhid = true; end
end

function M.render()
    if (cfg == nil) then return; end
    if (os.clock() - nlast >= 0.1) then nlast = os.clock(); net(); end
    if (cfg.pool_hide_native ~= true or cfg.show_pool == false) then   -- MeebUI's pool off: the game's shows
        if (hid) then pcall(U.game_windows_vis, WANT, 1); hid = false; end
        for _, id in ipairs(OFF) do pcall(move_back, id); end
        pcall(move_back, INFO);
        return;
    end
    local now = os.clock();
    if (now - last < 0.1) then return; end
    last = now;
    local ok, n = pcall(U.game_windows_vis, WANT, 0);
    if (ok and n > 0) then hid = true; end
    for _, id in ipairs(OFF) do pcall(move_off, id); end
    -- the item description box (bottom left) the game's pool shows for its lit item: off screen only while the game's
    -- pool window is open (dev 12-22 shot: Shivite's box over the chat with the pool hidden). 'iteminfo' is shared with
    -- Items / Check / shops, whose meeb windows move it themselves; visibility bytes don't hide it (checkwin.lua).
    local okl, loot = pcall(U.game_window_addr, 'loot    ');
    if (okl and loot ~= nil) then pcall(move_off, INFO); else pcall(move_back, INFO); end
end

function M.restore()
    if (hid) then pcall(U.game_windows_vis, WANT, 1); hid = false; end
    for _, id in ipairs(OFF) do pcall(move_back, id); end
    pcall(move_back, INFO);
    if (nhid) then pcall(U.game_windows_vis, NET, 1); nhid = false; end
end
function M.set_cfg(t) cfg = t; end

function M.command()
    if (cfg == nil) then return nil; end
    cfg.pool_hide_native = (cfg.pool_hide_native ~= true);
    if (not cfg.pool_hide_native) then M.restore(); end
    pcall(settings.save, 'bar');
    return 'Game\'s treasure pool window and lot box ' .. (cfg.pool_hide_native and 'hidden while MeebUI\'s shows.' or 'shown again.');
end

function M.net_command()
    if (cfg == nil) then return nil; end
    cfg.net_hide_native = (cfg.net_hide_native ~= true);
    if (not cfg.net_hide_native and nhid) then pcall(U.game_windows_vis, NET, 1); nhid = false; end
    pcall(settings.save, 'bar');
    return 'Game\'s Network box ' .. (cfg.net_hide_native and 'hidden.' or 'shown again.');
end

return M;
