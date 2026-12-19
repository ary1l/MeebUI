--[[
* MeebUI: meeb Yes/No, in place of the game's yes/no questions (Game UI page, /meebui yesno).
*
* While one of the game's yes/no windows asks (shop buy / sell, merits, raise, and the game's common one), it is hidden
* and this box is drawn where it was: the question and Yes / No, lit by the game's own cursor. The game keeps the keys
* and the pad. A click on Yes or No picks it in the game as Enter on it would (modules/ui.lua game_pick); on the shop's
* buy / sell questions only the keys do, so no click buys or sells. Nothing is sent by MeebUI itself.
*
* Sources: genoxd/ffxi_hide_ui (ISC licence) engine/core.h kPrompts (the yes/no windows: comyn, merityn, resyn,
* resynus, resynde, resynfr, shopbuy, shopsell) and engine/game.h, the yes/no class's controller: +0x08 its window
* (kCtlMenu), +0x14 the callback, set while a question is pending, +0x1C the question (the game's text, NUL-ended),
* +0x20 the window's 16-byte key, +0x39 cancellable; rows 1 Yes, 2 No on the window's cursor +0x4C. The controller is
* the window's class instance (+0x0C, sruon/Ashita4-MenuManager m_pMP, whose +8 points back at the window). It is only
* used when its +0x08 is the window, its key is the window's and a question is pending; else the game's box stays.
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

local SHOP = { ['shopbuy '] = true, ['shopsell'] = true };   -- shop questions: keys only (no click buys or sells)
local IDS = { 'comyn   ', 'merityn ', 'resyn   ', 'resynus ', 'resynde ', 'resynfr ', 'shopbuy ', 'shopsell' };
local rd32, rd16, rd8 = ashita.memory.read_uint32, ashita.memory.read_int16, ashita.memory.read_uint8;
local cfg = nil;
local hidden = {};
local out = {};
local moved = false;
local P_OPEN = { true };
local texts = {};   -- [raw] = decoded

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 200);

-- The pending question of yes/no window id: its text, or nil when not this class's or none is pending.
local function question(id)
    local win = U.game_window_addr(id);
    if (win == nil) then return nil; end
    local ctl = rd32(win + 0x0C);
    if (ctl == nil or ctl < 0x10000 or rd32(ctl + 0x08) ~= win) then return nil; end
    if (ashita.memory.read_string(ctl + 0x20, 16) ~= 'menu    ' .. id) then return nil; end
    if (rd32(ctl + 0x14) == 0) then return nil; end
    local p = rd32(ctl + 0x1C);
    if (p == nil or p < 0x10000) then return nil; end
    local raw = ashita.memory.read_string(p, 512) or '';
    raw = raw:match('^([^%z]*)') or '';
    local t = texts[raw];
    if (t == nil) then
        local okd, ew = pcall(require, 'modules/equipwin');
        t = (okd and type(ew.decode) == 'function') and ew.decode(raw) or raw;
        texts[raw] = t;
    end
    return t, win;
end

-- The game draws comyn's Yes / No buttons even with its visibility bytes at 0 (dev's Shut Down probe 12-17: comyn
-- visible 0 0, buttons inside meeb's box), as menuwind does (mainwin move_one): so it also goes off screen to the right
-- with the game's own move (U.game_window_move), and back to where the game had it when the question ends.
-- away[id] = { win, x, y, fx, fy }: the game's position (+0x52/+0x54) and its frame's left / top as screen shares.
local away = {};
local function move_off(id, fx, fy)
    local win = U.game_window_addr(id);
    if (win == nil) then return; end
    local a = away[id];
    if (a ~= nil and a[1] ~= win) then away[id], a = nil, nil; end   -- a new window: the old one is gone
    local okr, rw = pcall(U.game_ref);
    if (not okr or rw == nil) then return; end
    local okp, x, y = pcall(U.game_window_pos, win);
    if (not okp or x == nil) then return; end
    if (a == nil) then
        local okm, did = pcall(U.game_window_move, win, x + rw, y);
        if (okm and did) then away[id] = { win, x, y, fx, fy }; end
    elseif (x ~= a[2] + rw) then   -- the game put it back: keep its new place, move again
        a[2], a[3] = x, y;
        pcall(U.game_window_move, win, x + rw, y);
    end
end
local function move_back(id)
    local a = away[id];
    if (a == nil) then return; end
    away[id] = nil;
    local okw, win = pcall(U.game_window_addr, id);
    if (okw and win == a[1]) then pcall(U.game_window_move, win, a[2], a[3]); end   -- only a window still open
end

local function give_back(id)
    if (hidden[id]) then
        pcall(U.game_windows_vis, { [id] = true }, 1);
        pcall(U.game_windows_cursor, { [id] = true }, 1);
        hidden[id] = nil;
    end
    move_back(id);
end

local function draw(id, text, win, rect)
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.yesno_x), tonumber(cfg.yesno_y);
    if (ex == nil or ey == nil) then ex, ey = math.floor(rect[1] * d.x), math.floor(rect[2] * d.y); end
    local w = theme.px(320);
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.pre('yesno', true);
    local fp = theme.font_push((tonumber(cfg.yesno_fs) or 100) / 100);
    pcall(snap.raise, 'yesno');
    if (imgui.Begin('##meebui_yesno', P_OPEN, FLAGS)) then
        snap.post('yesno', snap.all);
        snap.grab('yesno');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('yesno')) then
            if (wx ~= cfg.yesno_x or wy ~= cfg.yesno_y) then cfg.yesno_x, cfg.yesno_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');   -- meeb Commands' look
        ML.prompt(ML.npc() or 'Confirm', (text ~= '') and text or 'Are you sure?', w);   -- meeb look
        local cur = rd16(win + 0x4C);
        -- Yes left, No right, as the game's box: the game's keys move with Left / Right (dev 12-17)
        local bw = math.floor((w - theme.px(8)) / 2);
        for i, name in ipairs({ 'Yes', 'No' }) do
            local on = (cur == i);
            if (i == 2) then imgui.SameLine(0, theme.px(8)); end
            ML.sel_push();   -- the lit choice: soft accent bar, as meeb Commands (menulook)
            ML.lit(on, false, bw);
            local hit = imgui.Selectable(name .. '##gyesno_' .. i, on, 0, { bw, 0 });
            ML.sel_pop();
            if (hit and not snap.all and not SHOP[id]) then pcall(U.game_pick, id, i, true); end
        end
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    if (cfg.yesno_replace ~= true) then
        for id in pairs(hidden) do give_back(id); end
        return;
    end
    local shown = false;
    for _, id in ipairs(IDS) do
        local ok, n = pcall(U.game_windows, { [id] = true }, out, false, true);   -- true: still open while hidden
        local okq, text, win = false, nil, nil;
        if (ok and n > 0 and not shown) then okq, text, win = pcall(question, id); end
        if (okq and text ~= nil and win ~= nil) then
            pcall(U.game_windows_vis, { [id] = true }, 0);
            pcall(U.game_windows_cursor, { [id] = true }, 0);
            hidden[id] = true;
            shown = true;
            -- with meebhide loaded the game's box no longer draws or takes clicks where it is: no need to move it off
            local okh, nh = pcall(U.native_hide_on);
            if (okh and nh) then
                if (away[id] ~= nil) then pcall(move_back, id); end
            elseif (away[id] == nil or away[id][1] ~= win) then pcall(move_off, id, out[2], out[3]); else pcall(move_off, id); end
            local a = away[id];
            draw(id, text, win, (a ~= nil) and { a[4], a[5] } or { out[2], out[3] });   -- where the game had it
        else
            give_back(id);
        end
    end
end

function M.restore() for id in pairs(hidden) do give_back(id); end end

function M.set_cfg(t) cfg = t; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'probe') then   -- why an open yes/no stays the game's (dev 12-18: the raise question 'resynus' did)
        print(('meeb Yes/No: %s.'):format(cfg.yesno_replace and 'on' or 'off'));
        for _, id in ipairs(IDS) do
            local win = U.game_window_addr(id);
            if (win ~= nil) then
                local ctl = rd32(win + 0x0C);
                local ok = ctl ~= nil and ctl >= 0x10000;
                local key = ok and (ashita.memory.read_string(ctl + 0x20, 16) or '') or '';
                local okq, text = pcall(question, id);
                print(('  %s win %08X ctl %08X ctl+8 %s key "%s" cb %08X text %08X -> %s'):format(id, win, ctl or 0,
                    ok and ((rd32(ctl + 0x08) == win) and 'ok' or ('%08X'):format(rd32(ctl + 0x08))) or '-',
                    key:gsub('%z', '.'), ok and rd32(ctl + 0x14) or 0, ok and rd32(ctl + 0x1C) or 0,
                    (okq and text ~= nil) and ('"' .. tostring(text):sub(1, 40) .. '"') or 'not read'));
            end
        end
        return nil;
    end
    if (arg == 'reset') then
        cfg.yesno_x, cfg.yesno_y = nil, nil;
        pcall(snap.detach, 'yesno');
        pcall(settings.save, 'bar');
        return 'meeb Yes/No: back where the game\'s box opens.';
    end
    cfg.yesno_replace = (cfg.yesno_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Yes/No ' .. (cfg.yesno_replace and 'on: it takes the place of the game\'s yes/no questions.' or 'off.');
end

return M;
