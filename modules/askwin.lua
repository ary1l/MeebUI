--[[
* MeebUI: meeb number / text box, part of meeb Choices (its switch and text size: choice_replace, choice_fs).
*
* When an NPC asks for a typed number or word, the game opens its 'passinpu' window. This draws who asks and what has
* been typed so far, just above the game's box (or where meeb Choices was moved to). The game's own box is never hidden
* or covered, and it keeps the keys: typing, Enter and Escape are the game's. Nothing is written to the game and nothing
* is sent. When the box or the typed text can't be read, only the game's box shows (or this one without the text).
*
* Sources:
*   window ........ atom0s XiEvents OpCode 0x0071: an event's password (case 0x00) and number (0x10, 0x12, 0x30) boxes
*                   are one window class, YkWndPasswd; 'passinpu' (Password Entry) in the menu DAT (docs/native-window-ids.md).
*   asking ........ genoxd/ffxi_hide_ui (ISC licence) engine/game.h, passinpu's controller: +0x18 the most characters it
*                   takes, +0x1C its callback, set while it asks. The controller is the window's +0x0C, used only when
*                   its +0x08 is the window (as modules/choicewin.lua).
*   friend ........ 'msgline ' (Message Entry, same table): the line a message to a friend is typed on; vana-client
*                   docs/modlog/menus.md: up to 15, then 300 characters, typed on the game's own input line.
*   typed text .... Ashita IChatManager:IsInputOpen / GetInputTextRaw (Ashita v4 SDK). Whether it holds this box's text
*                   isn't seen in game yet, so the text shows only once it has changed since the box opened.
*   game's bar .... passinpu is the "Enter number:" bar over the chat log (dev's /mui lists dump 12-28: its frame is that
*                   bar's, it has the focus). Once this box shows what is typed, the bar's visibility bytes go to 0 (as
*                   meeb Commands hides its menu: focus and keys stay the game's); given back the frame this box isn't
*                   drawn with the text, for a friend's message (msgline), when meeb menus are off or this errors
*                   (a watchdog below), and on unload.
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local theme = require('modules/theme');
local ML    = require('modules/menulook');
local U     = require('modules/ui');
local snap  = require('modules/snap');

local M = { top = nil, at = -10, reads = false };   -- top: this box's top edge (px) while drawn above the game's (meebChat stops above it)

local ID, MSG = 'passinpu', 'msgline ';
local WANT = { [ID] = true, [MSG] = true };
local rd32 = ashita.memory.read_uint32;
local cfg = nil;
local out = {};
local P_OPEN = { true };
local raw0, h0 = nil, 0;   -- the input text as the box opened; this box's height last frame

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);

-- the most characters the open box takes; nil when it isn't asking or doesn't read back
local function asking()
    local win = U.game_window_addr(ID);
    if (win == nil) then return nil; end
    local ctl = rd32(win + 0x0C);
    if (ctl == nil or ctl < 0x10000 or rd32(ctl + 0x08) ~= win or rd32(ctl + 0x1C) == 0) then return nil; end
    local max = rd32(ctl + 0x18);
    return (max >= 1 and max <= 64) and max or nil;
end

local function typed()
    local cm = AshitaCore:GetChatManager();
    local open = cm:IsInputOpen();
    if (open == nil or open == 0) then return nil; end
    local s = cm:GetInputTextRaw();
    return (type(s) == 'string') and s or nil;
end

local BAR = { [ID] = true };
local bar_hidden, hid_at = false, 0;
local function bar_show(hide)
    if (hide) then hid_at = os.clock(); end
    if (hide == bar_hidden and not hide) then return; end   -- (hidden: written each frame, as the game may show it again)
    bar_hidden = hide;
    pcall(U.game_windows_vis, BAR, hide and 0 or 1);
end

local function closed() raw0, h0, M.top, M.reads = nil, 0, nil, false; bar_show(false); end

function M.render()
    if (cfg == nil or cfg.choice_replace ~= true) then closed(); return; end
    local ok, n = pcall(U.game_windows, WANT, out, nil, true);
    if (not ok or type(n) ~= 'number' or n < 1) then closed(); return; end
    local msg = out[1] == MSG;   -- (typing a message to a friend)
    if (not msg) then
        local okm, max = pcall(asking);
        if (not okm or max == nil) then closed(); return; end
    end
    local okt, s = pcall(typed);
    s = okt and s or nil;
    if (raw0 == nil and s ~= nil) then raw0 = s; end
    if (s ~= nil and s ~= raw0) then M.reads = true; end
    local d = imgui.GetIO().DisplaySize;
    local w = theme.px(msg and 360 or 260);
    local x, y = tonumber(cfg.choice_x), tonumber(cfg.choice_y);
    local above = (x == nil or y == nil);
    if (above) then
        x = math.floor(out[2] * d.x);
        y = math.max(0, math.floor(out[3] * d.y) - h0 - theme.px(6));
    end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    snap.raise('ask');
    local fp = theme.font_push((tonumber(cfg.choice_fs) or 100) / 100);
    if (imgui.Begin('##meebui_ask', P_OPEN, FLAGS)) then
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        if (msg) then ML.prompt('Message to a friend', 'Type it, then press Enter.', w);
        else ML.prompt(ML.npc() or 'Answer', 'Type your answer, then press Enter.', w); end
        if (M.reads and s ~= nil) then
            local caret = (math.floor(os.clock() * 2) % 2 == 0) and '_' or ' ';
            if (msg) then imgui.PushTextWrapPos(imgui.GetCursorPosX() + w); end
            imgui.TextColored(ML.accent(), (s:gsub('[^\32-\126]', '?')) .. caret);
            if (msg) then imgui.PopTextWrapPos(); end
        end
        ML.soft('Escape cancels');
        bar_show(not msg and M.reads and s ~= nil);   -- (this box shows the number: the game's bar is the same thing)
        h0 = wh;
        M.top, M.at = above and wy or nil, os.clock();
        M.x, M.y, M.w, M.h = wx, wy, ww, wh;   -- (menus stay clear of it: modules/room.lua)
    end
    imgui.End();
    theme.font_pop(fp);
end

-- the game's bar back when render stopped (meeb menus off, its error guard, the switch) or the box went away
ashita.events.register('d3d_present', 'meebui_ask_bar', function ()
    if (bar_hidden and os.clock() - hid_at > 0.2) then bar_show(false); end
end);
ashita.events.register('unload', 'meebui_ask_bar_unload', function () if (bar_hidden) then bar_show(false); end end);

function M.set_cfg(t) cfg = t; end

return M;
