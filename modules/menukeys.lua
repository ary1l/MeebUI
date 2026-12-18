--[[
* MeebUI: keys and gamepad for the meeb menus that take the place of a game menu (meeb Commands, meeb equipment).
*
* While such a meeb menu is up and a game menu has focus (the game's own menu, hidden under it), the arrow keys
* and Enter / numpad Enter move and pick in the meeb menu (numpad 8 / 2 / 4 / 6 stay the game's, for moving), and the game does not get them (so its
* hidden cursor stays put and its hidden menu does not act). Escape goes to the meeb menu only while it has a list or
* a slot open (it closes that, as the game's menus step back); otherwise the game gets it and closes its menu.
* Typing in a meeb filter box (Find...): the meeb menu's cursor stays put, but arrows and Enter still don't reach the
* game's hidden menu (dev 12-14: with the box focused they moved it to Chat and changed the chat mode; the box takes
* its keys from the window messages, not DirectInput). Escape is the game's then.
*
* Gamepad: through the crossbar's controller (modules/pad.lua, crossbar on), its library buttons (Settings > Hotbars
* > Controller: Library up / down / previous / next / confirm / cancel), as the action library uses them.
*
* Sources:
*   key_data .... Ashita's keyboard event as modules/hbui.lua uses it: e.key a DirectInput key code (kb:D2S), e.down,
*                 e.blocked = true keeps it from the game.
*   key codes ... DirectInput DIK_ values (dinput.h): ESCAPE 0x01, RETURN 0x1C, NUMPAD8 0x48, NUMPAD4 0x4B,
*                 NUMPAD6 0x4D, NUMPAD2 0x50, NUMPADENTER 0x9C, UP 0xC8, LEFT 0xCB, RIGHT 0xCD, DOWN 0xD0.
*   menu focus .. modules/ui.lua U.menu() (the focused game menu's name, '' when none).
*   key_state ... Ashita's keyboard state event: e.data_raw (writable) the 256-byte DirectInput array (AshitaXI
*                 example addon); the taken keys are cleared there too, so the game's own polling doesn't see them.
--]]

local U = require('modules/ui');

local M = {};

-- numpad 8 / 2 / 4 / 6 are left to the game, for moving (dev 12-17 on 0.99.9.1464: "numpad still controls meebmenus
-- too rather than allowing numpad to go to game and allow movement"): only the arrow keys move in a meeb menu.
local KEYS = { [0xC8] = 'up', [0xD0] = 'down', [0xCB] = 'left', [0xCD] = 'right', [0x1C] = 'ok', [0x9C] = 'ok',
    [0x01] = 'back' };
local PAD = { BindingUp = 'up', BindingDown = 'down', BindingPrevious = 'left', BindingNext = 'right',
    BindingConfirm = 'ok', BindingCancel = 'back' };
local LISTS = { ['magic   '] = true, ['ability '] = true, ['mount   '] = true };   -- game lists that keep their keys (U.focus_id)
local RANK = { equip = 2, cmd = 1 };   -- both up (equipment opened from meeb Commands): equipment gets the keys

local claims = {};    -- owner -> { t = os.clock() of its last claim, back = it has something Escape closes }
local queue = {};     -- commands not yet taken
local qpad = {};      -- qpad[i]: queue[i] came from the pad
local qowner = nil;
local held = {};      -- key code -> true while its press was kept from the game (its release is kept too)

-- Each frame a meeb menu is drawn in a game menu's place: it wants the keys. back: Escape / cancel would close
-- something in it (a list, a picked slot). find: its own Find box is the text box being typed in (its Down / Enter /
-- Escape then come to it, to leave the box).
-- pick: a monster pick is up (modules/mobpick.lua): the arrows are left to the game (its camera), and Tab / Shift+Tab
-- come to the menu as 'next' / 'prev', as the game's own Switch Target keys (dev 12-17: "it should be tab to pick
-- mobs", Shift+Tab back: "correct thats the game way"; Tab, Shift-Tab = Switch Target in the game's key list).
function M.claim(owner, back, find, pick)
    local c = claims[owner];
    if (c == nil) then c = {}; claims[owner] = c; end
    c.t, c.back, c.find, c.pick = os.clock(), back == true, find == true, pick == true;
end

-- A meeb menu gives the keys back at once (meeb Commands handing Magic / Abilities to the game's own menu).
function M.release(owner) claims[owner] = nil; end

-- The meeb menu that has the keys now, or nil.
local function owner()
    local now, best, rank = os.clock(), nil, 0;
    for o, c in pairs(claims) do
        if (now - c.t < 0.25 and (RANK[o] or 0) > rank) then best, rank = o, RANK[o] or 0; end
    end
    if (best == nil) then return nil; end
    -- the game's target arrow is up (Switch Target, a <st> pick): its keys are the game's (dev 12-17: numpad
    -- movement was blocked after Switch Target from meeb Commands). Ashita ITarget:GetIsSubTargetActive.
    local oka, a = pcall(function () return AshitaCore:GetMemoryManager():GetTarget():GetIsSubTargetActive(); end);
    if (oka and a ~= nil and a ~= 0 and a ~= false) then return nil; end
    local ok, name = pcall(U.menu);
    if (not ok or name == nil or name == '' or name == 'menu    inline  ') then return nil; end
    -- a game list has focus (opened over the hidden menu): its keys are the game's (modules/listwin.lua follows it)
    local okf, f = pcall(U.focus_id);
    if (okf and LISTS[f]) then return nil; end
    return best;
end
M.owner = owner;

local function typing()
    local ok, io = pcall(function () return require('imgui').GetIO(); end);
    return ok and io ~= nil and io.WantTextInput == true;
end

-- Held arrows / numpad / pad directions repeat (the keyboard's events don't: dev 12-14, one press per row):
-- after REP_WAIT, every REP_EVERY seconds, for as long as it is held. src: the key code or pad control.
local REP_WAIT, REP_EVERY = 0.35, 0.06;
local MOVE = { up = true, down = true, left = true, right = true };
local rep = {};   -- src -> { cmd, next = os.clock() of its next repeat }

-- cmd for the owner; true when the game must not get it
local function take(cmd, down, src)
    if (src ~= nil and not down) then rep[src] = nil; end
    local o = owner();
    if (o == nil) then return false; end
    local pad = type(src) == 'string';
    if (claims[o].pick and MOVE[cmd] and not pad) then return false; end   -- a monster pick: arrows are the camera's
    if (src ~= nil and down and MOVE[cmd]) then rep[src] = { cmd = cmd, pad = pad, next = os.clock() + REP_WAIT }; end
    if (cmd == 'back' and not claims[o].back) then return false; end
    if (down) then
        if (qowner ~= o) then queue, qpad, qowner = {}, {}, o; end
        if (#queue < 8) then queue[#queue + 1] = cmd; qpad[#queue] = pad; end
    end
    return true;
end

-- The commands queued for this meeb menu since its last call (up / down / left / right / ok / back), oldest first,
-- and which of them came from the pad (second return, [i] = true).
function M.pop(o)
    -- (no repeats while a Find box is typed in: a held Up that went into the box repeated there and came straight back
    -- out, dev 12-15 "cursor fights")
    if (next(rep) ~= nil and typing()) then for k in pairs(rep) do rep[k] = nil; end end
    if (next(rep) ~= nil) then
        if (owner() ~= o) then
            if (owner() == nil) then for k in pairs(rep) do rep[k] = nil; end end
        else
            local now = os.clock();
            for _, r in pairs(rep) do
                if (now >= r.next) then
                    if (qowner ~= o) then queue, qpad, qowner = {}, {}, o; end
                    if (#queue < 8) then queue[#queue + 1] = r.cmd; qpad[#queue] = r.pad; end
                    r.next = now + REP_EVERY;
                end
            end
        end
    end
    if (qowner ~= o or #queue == 0) then return nil; end
    local q, p = queue, qpad;
    queue, qpad = {}, {};
    return q, p;
end

-- From modules/pad.lua: a library button (its control name) changed; true = the game must not see it.
local pad_ok = false;   -- the pad's confirm button is down
function M.pad(control, down)
    local cmd = PAD[control];
    if (cmd == nil) then return false; end
    if (cmd == 'ok') then pad_ok = down == true; end
    return take(cmd, down, control);
end

-- A command picked in a meeb menu goes to the game only once the Enter / confirm that picked it is let go, and two
-- frames after: sent on the press, the game's target arrow opened while that key was still down and took it as its
-- own confirm, on whatever it pointed at ("You cannot perform that action on the selected sub-target" at once for
-- every <stal> / <stpt> / <st> from meeb Commands, while the same line typed in chat works; dev 12-18). 1 = Typed
-- (Ashita.h CommandMode), as the player types it.
local function enter_down()
    return pad_ok or held[0x1C] == true or held[0x9C] == true;
end
-- A <st..> pick from a meeb menu also closes the game's own menu under it first (Escape, a press every few frames, as
-- the key array the game reads), then goes: with the game's menu still open, every <stal> / <stpt> / <st> from meeb
-- Commands was refused at once ("cannot perform that action on the selected sub-target"), while the same line typed in
-- chat works (dev 12-18 on 1648 / 1649). The game's own menu closes when a spell picked there gets its target too.
local function game_menu_open()
    local ok, name = pcall(U.menu);
    return ok and name ~= nil and name ~= '' and name ~= 'menu    inline  ';
end
-- /mui cmd echo also turns this on (dev 12-18, meeb's casts refused, typed ones fine): each command meeb hands to the
-- game, and each /ma /ja /ws line the game is given by anyone (typed too: Ashita's command event), is printed with its
-- byte length, any byte outside plain ASCII in hex, the mode, the game's menu and focus and the arrow, so the two can
-- be set side by side.
M.diag = false;
local function bytes(s)
    local odd = {};
    for i = 1, #s do local b = s:byte(i); if (b < 0x20 or b > 0x7E) then odd[#odd + 1] = ('%d:%02X'):format(i, b); end end
    return ('%d bytes%s'):format(#s, (#odd > 0) and (' odd ' .. table.concat(odd, ' ')) or '');
end
local function state()
    local okm, m = pcall(U.menu);
    local okf, f = pcall(U.focus_id);
    local oka, a = pcall(function () return AshitaCore:GetMemoryManager():GetTarget():GetIsSubTargetActive(); end);
    return ('menu=%q focus=%q arrow=%s'):format(okm and tostring(m) or '?', okf and tostring(f) or '?', oka and tostring(a) or '?');
end
local function queue_cmd(cmd)
    if (M.diag) then print(('[meeb diag] meeb sends mode 1: %s | %s | %s'):format(cmd, bytes(cmd), state())); end
    AshitaCore:GetChatManager():QueueCommand(1, cmd);
end
ashita.events.register('command', 'meebui_menukeys_diag', function (e)
    if (not M.diag) then return; end
    local c = e.command or '';
    local w = c:match('^%s*(/%a+)');
    if (w == nil) then return; end
    w = w:lower();
    if (w ~= '/ma' and w ~= '/magic' and w ~= '/ja' and w ~= '/ws' and w ~= '/weaponskill' and w ~= '/jobability') then return; end
    print(('[meeb diag] game gets mode %s: %s | %s | %s'):format(tostring(e.mode), c, bytes(c), state()));
end);
local pend = {};   -- { cmd, quiet = frames seen with nothing down, t = os.clock() queued, close = Escape the game menu }
local esc = { on = false, n = 0 };   -- Escape pressed into the game's key array (key_state below)
M.esc = esc;
function M.send(cmd)
    local close = cmd:find('<st', 1, true) ~= nil and game_menu_open();
    if (not close and not enter_down() and #pend == 0) then
        queue_cmd(cmd);
        return;
    end
    pend[#pend + 1] = { cmd = cmd, quiet = 0, t = os.clock(), close = close };
end
ashita.events.register('d3d_present', 'meebui_menukeys_send', function ()
    if (#pend == 0) then esc.on = false; return; end
    local p = pend[1];
    if (enter_down() and os.clock() - p.t < 3) then p.quiet, esc.on = 0, false; return; end
    p.quiet = p.quiet + 1;
    if (p.quiet < 3) then return; end
    if (p.close and game_menu_open() and os.clock() - p.t < 2) then esc.on = true; return; end
    esc.on = false;
    table.remove(pend, 1);
    queue_cmd(p.cmd);
end);

-- From modules/pad.lua: a dpad direction not bound to the library's buttons (src: its control name).
function M.dir(cmd, down, src)
    return take(cmd, down, src);
end

-- The game also reads the keyboard's state each frame (DirectInput key array), not only key events: a held or pressed
-- arrow / Enter reached its hidden menu that way (dev 12-14: the hidden Abilities submenu opened and its cursor moved
-- while meeb Commands had the keys). So while a meeb menu has the keys, those keys read as up to the game there too.
-- key_state: e.data_raw is the writable 256-byte array, one byte per DIK code (Ashita's example addon).
-- A key cleared here stays cleared until it is let go, even when the meeb menu closes on that press (Enter that picks
-- and closes): otherwise the game sees it still down the next frame, as a press on its own menu (XIUI+ input rule:
-- own a key through its release, docs/reference/input.md, keyboard_suppression.hpp).
local ffi = require('ffi');
local owned = {};   -- DIK code -> true: cleared in the state array and not yet let go
ashita.events.register('key_state', 'goomui_menukeys_state', function (e)
    if (e.data_raw == nil) then return; end
    local k = ffi.cast('uint8_t*', e.data_raw);
    if (next(owned) ~= nil) then
        for code in pairs(owned) do
            if (code == 0x01 and esc.on) then owned[code] = nil;   -- (M.send's own Escape, below)
            elseif (k[code] == 0) then owned[code] = nil; else k[code] = 0; end
        end
    end
    if (next(claims) == nil) then return; end
    local o = owner();
    if (o == nil) then return; end
    local t = typing();
    if (claims[o].pick and k[0x0F] ~= 0) then k[0x0F] = 0; owned[0x0F] = true; end   -- Tab: the pick's, not the game's
    for code, cmd in pairs(KEYS) do
        if (k[code] ~= 0 and not (code == 0x01 and esc.on) and not (claims[o].pick and (MOVE[cmd] or cmd == 'back')) and (cmd ~= 'back' or claims[o].find or (not t and (claims[o].back or held[code])))) then
            k[code] = 0;
            owned[code] = true;
        end
    end
end);
-- M.send closing the game's menu: Escape down two reads, up two, until the menu is gone (pend's d3d_present stops it)
ashita.events.register('key_state', 'meebui_menukeys_esc', function (e)
    if (not M.esc.on or e.data_raw == nil) then M.esc.n = 0; return; end
    M.esc.n = M.esc.n + 1;
    if (M.esc.n % 4 < 2) then ffi.cast('uint8_t*', e.data_raw)[0x01] = 0x80; end
end);

local shift = false;   -- a Shift key is down (DIK LSHIFT 0x2A, RSHIFT 0x36)
ashita.events.register('key_data', 'goomui_menukeys', require('modules/report').wrap('Menu keys', function (e)
    if (e.key == 0x2A or e.key == 0x36) then shift = e.down == true; return; end
    if (e.key == 0x0F) then   -- Tab (DIK_TAB): steps a monster pick
        if (not e.down) then if (held[0x0F]) then held[0x0F] = nil; e.blocked = true; end return; end
        local o = owner();
        if (o == nil or not claims[o].pick or typing()) then return; end
        if (qowner ~= o) then queue, qpad, qowner = {}, {}, o; end
        if (#queue < 8) then queue[#queue + 1] = shift and 'prev' or 'next'; qpad[#queue] = false; end
        held[0x0F] = true; e.blocked = true;
        return;
    end
    local cmd = KEYS[e.key];
    if (cmd == nil) then return; end
    if (not e.down) then
        rep[e.key] = nil;
        if (held[e.key]) then held[e.key] = nil; e.blocked = true; end
        return;
    end
    if (typing()) then   -- typing in a Find box: not for the meeb cursor, and still not for the hidden game menu
        local o = owner();
        if (o == nil) then return; end
        -- the meeb menu's own Find box: Down / Enter / Escape go back to its list (dev 12-14)
        if (claims[o].find and (cmd == 'down' or cmd == 'ok' or cmd == 'back')) then
            if (qowner ~= o) then queue, qpad, qowner = {}, {}, o; end
            if (#queue < 8) then queue[#queue + 1] = cmd; qpad[#queue] = false; end
            held[e.key] = true; e.blocked = true;
            return;
        end
        if (cmd ~= 'back') then held[e.key] = true; e.blocked = true; end
        return;
    end
    if (take(cmd, true, e.key)) then held[e.key] = true; e.blocked = true; end
end));

return M;
