--[[
* MeebUI: controller input for the crossbar. Reads Ashita's xinput_button / dinput_button events (e.button, e.state,
* e.blocked: AshitaXI/example example.lua), turns them into named buttons and the six trigger combos, and blocks
* only what the crossbar uses (the game keeps everything else).
*
* Bind mode: hold both combo buttons and both palette buttons for the hold time (1 s, tCrossBar BindMenuTimer).
* While on, a combo + macro button picks that slot for the action library instead of firing it, and with the
* library open (no combo held) the dpad / confirm / cancel / tab buttons drive the library; the palette buttons (no
* combo) step Save to, and From / Type / Target have a button each (MeebUI's own, not tCrossBar's).
*
* Sources (tCrossBar, Thorny, MIT):
*   button ids, button names, POV angles, stick axes + dead zones (10837 XInput, 42 DirectInput), trigger offsets
*   (16 with ashita.interface_version, else 32), default controls incl. Binding* ...... resources/controllers/*.lua
*   combos 1-6, double tap / priority, tap timer, palette L2+L1 / R2+R1, blocking rules,
*   bind menu hold (both combos + both palette keys) ................................... controller.lua
*   inventory passthrough (combo buttons to the game in 'menu    inventor' / 'menu    bank    ')
--]]

local ui = require('modules/ui');

local P = {};

-- Combo sets: 1 L2, 2 R2, 3 L2 then R2, 4 R2 then L2 (priority), 5 L2 double tap, 6 R2 double tap.
P.SET_NAMES = { 'L2', 'R2', 'L2 > R2', 'R2 > L2', 'L2 x2', 'R2 x2' };

-- Controls a device maps to buttons (order shown in the remap table).
P.CONTROLS = {
    { 'ComboLeft', 'Combo left (L2)' }, { 'ComboRight', 'Combo right (R2)' },
    { 'PreviousPalette', 'Previous palette' }, { 'NextPalette', 'Next palette' },
    { 'Macro1', 'Dpad up slot' }, { 'Macro2', 'Dpad right slot' }, { 'Macro3', 'Dpad down slot' }, { 'Macro4', 'Dpad left slot' },
    { 'Macro5', 'Face top slot' }, { 'Macro6', 'Face right slot' }, { 'Macro7', 'Face bottom slot' }, { 'Macro8', 'Face left slot' },
    { 'BindingUp', 'Library: up' }, { 'BindingDown', 'Library: down' }, { 'BindingNext', 'Library: next' },
    { 'BindingPrevious', 'Library: previous' }, { 'BindingConfirm', 'Library: confirm' }, { 'BindingCancel', 'Library: cancel' },
    { 'BindingTab', 'Library: category' }, { 'BindingScopePrev', 'Library: save to, back' },
    { 'BindingScopeNext', 'Library: save to, next' }, { 'BindingFrom', 'Library: Yours / All' },
    { 'BindingType', 'Library: type / weapon' }, { 'BindingTarget', 'Library: target' },
};

local DIRS = { 'Up', 'UpRight', 'Right', 'DownRight', 'Down', 'DownLeft', 'Left', 'UpLeft' };
local function with_sticks(t, pov)
    if (pov) then for _, d in ipairs(DIRS) do t[#t + 1] = 'Dpad_' .. d; end end
    for _, s in ipairs({ 'LStick', 'RStick' }) do for _, d in ipairs(DIRS) do t[#t + 1] = s .. '_' .. d; end end
    return t;
end

------------------------------------------------------------
-- DEVICES (tCrossBar resources/controllers)
------------------------------------------------------------
local POV = { [0] = 'Up', [4500] = 'UpRight', [9000] = 'Right', [13500] = 'DownRight', [18000] = 'Down',
    [22500] = 'DownLeft', [27000] = 'Left', [31500] = 'UpLeft' };

local toff = (ashita.interface_version ~= nil) and 16 or 32;

local DEVICES = {
    xbox = {
        name = 'Xbox (XInput)', x = true, dead = 10837,
        buttons = { [0] = 'Dpad_Up', [1] = 'Dpad_Down', [2] = 'Dpad_Left', [3] = 'Dpad_Right', [4] = 'Menu', [5] = 'View',
            [6] = 'L3', [7] = 'R3', [8] = 'L1', [9] = 'R1', [12] = 'A', [13] = 'B', [14] = 'X', [15] = 'Y' },
        triggers = { [toff] = 'L2', [toff + 1] = 'R2' },
        sticks = { [toff + 2] = { 'LStick', 'h' }, [toff + 3] = { 'LStick', 'v' }, [toff + 4] = { 'RStick', 'h' }, [toff + 5] = { 'RStick', 'v' } },
        list = with_sticks({ 'A', 'B', 'X', 'Y', 'L1', 'R1', 'L2', 'R2', 'L3', 'R3', 'Dpad_Up', 'Dpad_Right', 'Dpad_Down', 'Dpad_Left', 'Menu', 'View' }),
        def = { ComboLeft = 'L2', ComboRight = 'R2', PreviousPalette = 'L1', NextPalette = 'R1',
            Macro1 = 'Dpad_Up', Macro2 = 'Dpad_Right', Macro3 = 'Dpad_Down', Macro4 = 'Dpad_Left',
            Macro5 = 'Y', Macro6 = 'B', Macro7 = 'A', Macro8 = 'X',
            BindingUp = 'Dpad_Up', BindingDown = 'Dpad_Down', BindingNext = 'Dpad_Right', BindingPrevious = 'Dpad_Left',
            BindingConfirm = 'A', BindingCancel = 'B', BindingTab = 'Y',
            BindingScopePrev = 'L1', BindingScopeNext = 'R1', BindingFrom = 'X', BindingType = 'Menu', BindingTarget = 'View' },
    },
    dualsense = {
        name = 'DualSense / DirectInput', d = true, pov = 32, dead = 42,
        buttons = { [48] = 'Square', [49] = 'Cross', [50] = 'Circle', [51] = 'Triangle', [52] = 'L1', [53] = 'R1',
            [56] = 'Create', [57] = 'Options', [58] = 'L3', [59] = 'R3', [60] = 'Playstation', [61] = 'Touchpad', [62] = 'Microphone' },
        dtrig = { [54] = 'L2', [55] = 'R2' }, atrig = { [12] = 'L2', [16] = 'R2' },   -- pressed bit / analog intensity
        sticks = { [0] = { 'LStick', 'h' }, [4] = { 'LStick', 'v' }, [8] = { 'RStick', 'h' }, [20] = { 'RStick', 'v' } },
        list = with_sticks({ 'Square', 'Cross', 'Circle', 'Triangle', 'L1', 'R1', 'L2', 'R2', 'L3', 'R3', 'Create', 'Options' }, true),
        def = { ComboLeft = 'L2', ComboRight = 'R2', PreviousPalette = 'L1', NextPalette = 'R1',
            Macro1 = 'Dpad_Up', Macro2 = 'Dpad_Right', Macro3 = 'Dpad_Down', Macro4 = 'Dpad_Left',
            Macro5 = 'Triangle', Macro6 = 'Circle', Macro7 = 'Cross', Macro8 = 'Square',
            BindingUp = 'Dpad_Up', BindingDown = 'Dpad_Down', BindingNext = 'Dpad_Right', BindingPrevious = 'Dpad_Left',
            BindingConfirm = 'Circle', BindingCancel = 'Cross', BindingTab = 'Triangle',
            BindingScopePrev = 'L1', BindingScopeNext = 'R1', BindingFrom = 'Square', BindingType = 'Options', BindingTarget = 'Create' },
    },
    switchpro = {
        name = 'Switch Pro', d = true, pov = 32, dead = 42,
        buttons = { [48] = 'B', [49] = 'A', [50] = 'Y', [51] = 'X', [52] = 'L', [53] = 'R', [54] = 'ZL', [55] = 'ZR',
            [56] = 'Minus', [57] = 'Plus', [58] = 'LStick_Button', [59] = 'RStick_Button', [60] = 'Home', [61] = 'Capture' },
        sticks = { [0] = { 'LStick', 'h' }, [4] = { 'LStick', 'v' }, [12] = { 'RStick', 'h' }, [16] = { 'RStick', 'v' } },
        list = with_sticks({ 'A', 'B', 'X', 'Y', 'L', 'R', 'ZL', 'ZR', 'LStick_Button', 'RStick_Button', 'Minus', 'Plus', 'Home', 'Capture' }, true),
        def = { ComboLeft = 'ZL', ComboRight = 'ZR', PreviousPalette = 'L', NextPalette = 'R',
            Macro1 = 'Dpad_Up', Macro2 = 'Dpad_Right', Macro3 = 'Dpad_Down', Macro4 = 'Dpad_Left',
            Macro5 = 'X', Macro6 = 'A', Macro7 = 'B', Macro8 = 'Y',
            BindingUp = 'Dpad_Up', BindingDown = 'Dpad_Down', BindingNext = 'Dpad_Right', BindingPrevious = 'Dpad_Left',
            BindingConfirm = 'A', BindingCancel = 'B', BindingTab = 'X',
            BindingScopePrev = 'L', BindingScopeNext = 'R', BindingFrom = 'Y', BindingType = 'Plus', BindingTarget = 'Minus' },
    },
    stadia = {
        name = 'Stadia', d = true, pov = 32, dead = 42,
        buttons = { [48] = 'A', [49] = 'B', [50] = 'X', [51] = 'Y', [52] = 'L1', [53] = 'R1', [54] = 'L3', [55] = 'R3',
            [56] = 'Options', [57] = 'Menu', [58] = 'Stadia', [59] = 'R2', [60] = 'L2', [61] = 'Assistant', [62] = 'Capture' },
        sticks = { [0] = { 'LStick', 'h' }, [4] = { 'LStick', 'v' }, [8] = { 'RStick', 'h' }, [20] = { 'RStick', 'v' } },
        list = with_sticks({ 'A', 'B', 'X', 'Y', 'L1', 'R1', 'L2', 'R2', 'L3', 'R3', 'Menu', 'Options', 'Assistant', 'Capture', 'Stadia' }, true),
        def = { ComboLeft = 'L2', ComboRight = 'R2', PreviousPalette = 'L1', NextPalette = 'R1',
            Macro1 = 'Dpad_Up', Macro2 = 'Dpad_Right', Macro3 = 'Dpad_Down', Macro4 = 'Dpad_Left',
            Macro5 = 'Y', Macro6 = 'B', Macro7 = 'A', Macro8 = 'X',
            BindingUp = 'Dpad_Up', BindingDown = 'Dpad_Down', BindingNext = 'Dpad_Right', BindingPrevious = 'Dpad_Left',
            BindingConfirm = 'A', BindingCancel = 'B', BindingTab = 'Y',
            BindingScopePrev = 'L1', BindingScopeNext = 'R1', BindingFrom = 'X', BindingType = 'Menu', BindingTarget = 'Options' },
    },
};
P.DEVICES = DEVICES;
P.ORDER = { 'xbox', 'dualsense', 'switchpro', 'stadia' };

------------------------------------------------------------
-- STATE
------------------------------------------------------------
local cfg = nil;          -- the crossbar bar: device, dbl_tap, priority, tap, inv_pass, bind_hold, map[device][control]
local cb = {};            -- macro(set, i), pal(dir), bind(set, i), nav(cmd), nav_on() -> bool
local held = {};          -- name -> { down, blocking }
local dpad = 'Idle';
local stick = { LStick = { h = 0, v = 0, s = 'Idle' }, RStick = { h = 0, v = 0, s = 'Idle' } };
local trig = { L2 = { a = 0, p = false }, R2 = { a = 0, p = false } };
local C = { mode = 0, left = false, right = false, ltap = 0, rtap = 0, prev = false, next = false };
local bind = { on = false, pending = false, at = 0 };

function P.mode() return C.mode; end
function P.bind_mode() return bind.on; end
function P.set_bind_mode(v) bind.on = v == true; end
function P.device_key() return (cfg and DEVICES[cfg.device or 'xbox']) and cfg.device or 'xbox'; end
function P.device() return DEVICES[P.device_key()]; end

-- The button a control is on: the bar's own choice for this device, else the device default.
function P.control(name, c, dk)
    c, dk = c or cfg, dk or P.device_key();
    local m = c and type(c.map) == 'table' and type(c.map[dk]) == 'table' and c.map[dk][name] or nil;
    if (m ~= nil and m ~= '') then return m; end
    return DEVICES[dk].def[name];
end

-- Short glyph for a face slot (k = 1..4: top, right, bottom, left) as mapped now.
function P.face_label(k)
    local n = P.control('Macro' .. (k + 4)) or '';
    local SHORT = { Triangle = 'Tri', Circle = 'Cir', Cross = 'Crs', Square = 'Sq' };
    return SHORT[n] or n:gsub('_', ' ');
end

local INV = { ['menu    inventor'] = true, ['menu    bank    '] = true };
local MNAV = { BindingUp = true, BindingDown = true, BindingPrevious = true, BindingNext = true, BindingConfirm = true,
    BindingCancel = true };
local DPAD = { Up = 'up', Down = 'down', Left = 'left', Right = 'right' };   -- dpad under a meeb menu, when not library-bound
local NAV = { 'BindingUp', 'BindingDown', 'BindingNext', 'BindingPrevious', 'BindingConfirm', 'BindingCancel', 'BindingTab',
    'BindingScopePrev', 'BindingScopeNext', 'BindingFrom', 'BindingType', 'BindingTarget' };

-- Suspended (cutscene / hidden interface, modules/hotbar.lua): the game gets every button, combos reset.
local off = false;
function P.suspend(v)
    v = v == true;
    if (v and not off) then C.mode, C.left, C.right, C.prev, C.next = 0, false, false, false, false; end
    off = v;
end

-- one button changed; true = the game must not see it
local function trigger(name, down)
    if (off) then return false; end
    local ct = P.control;
    local cl, cr, pp, pn = ct('ComboLeft'), ct('ComboRight'), ct('PreviousPalette'), ct('NextPalette');
    if (cfg.inv_pass ~= false and (name == cl or name == cr) and INV[ui.menu()]) then return false; end
    local now = os.clock();
    if (name == cl) then
        if (down) then
            if (not C.right) then C.mode = (cfg.dbl_tap and now < C.ltap) and 5 or 1;
            else C.mode = cfg.priority and 4 or 3; end
            C.left, C.ltap = true, now + (cfg.tap or 0.4);
        else
            C.mode = C.right and 2 or 0;
            C.left = false;
        end
        return true;
    elseif (name == cr) then
        if (down) then
            if (not C.left) then C.mode = (cfg.dbl_tap and now < C.rtap) and 6 or 2;
            else C.mode = 3; end
            C.right, C.rtap = true, now + (cfg.tap or 0.4);
        else
            C.mode = C.left and 1 or 0;
            C.right = false;
        end
        return true;
    end
    if (name == pp or name == pn) then
        if (name == pp) then C.prev = down; else C.next = down; end
        if (down and cb.pal ~= nil) then
            if (name == pp and C.mode == 1) then cb.pal(-1); end
            if (name == pn and C.mode == 2) then cb.pal(1); end
        end
        if (C.mode ~= 0) then return true; end
    end
    -- a meeb menu in a game menu's place (meeb Commands / equipment, modules/menukeys.lua): the library's
    -- up / down / previous / next / confirm / cancel buttons drive it
    if (C.mode == 0) then
        for k in pairs(MNAV) do
            if (name == ct(k)) then
                local okm, mk = pcall(require, 'modules/menukeys');
                if (okm and mk.pad(k, down)) then return true; end
                break;
            end
        end
        -- the dpad is the game's menu cursor: under a meeb menu it never reaches the hidden menu, even where the
        -- library's buttons are bound elsewhere or it is a diagonal (dev 12-14: chat mode changed by itself while
        -- meeb Commands stayed on Attack). Its four directions move the meeb menu.
        if (name:sub(1, 5) == 'Dpad_') then
            local okm, mk = pcall(require, 'modules/menukeys');
            if (okm and mk.owner() ~= nil) then
                local d = DPAD[name:sub(6)];
                if (d ~= nil) then mk.dir(d, down, name); end
                return true;
            end
        end
    end
    -- library open in bind mode, no combo held: the library's buttons drive it
    if (C.mode == 0 and bind.on and cb.nav_on ~= nil and cb.nav_on()) then
        for _, k in ipairs(NAV) do
            if (name == ct(k)) then
                if (down and cb.nav ~= nil) then cb.nav(k); end
                return true;
            end
        end
    end
    if (C.mode ~= 0 and down) then
        for i = 1, 8 do
            if (ct('Macro' .. i) == name) then
                if (bind.on) then
                    if (cb.bind ~= nil) then cb.bind(C.mode, i); end
                elseif (cb.macro ~= nil) then cb.macro(C.mode, i); end
                return true;
            end
        end
    end
    return false;
end

-- press / release with tCrossBar's rule: a release is blocked when its press was
local function button(name, down)
    local h = held[name];
    if (h == nil) then h = { down = false, blocking = false }; held[name] = h; end
    if (not down) then
        if (h.down) then
            trigger(name, false);
            local b = h.blocking;
            h.down, h.blocking = false, false;
            return b;
        end
        return false;
    end
    if (not h.down) then
        h.down = true;
        h.blocking = trigger(name, true) == true;
    end
    return h.blocking;
end

-- an 8-way state (dpad POV or a stick): release the old direction, press the new one
local function direction(prefix, old, new)
    local b = false;
    if (old ~= 'Idle') then b = button(prefix .. '_' .. old, false); end
    if (new ~= 'Idle') then b = button(prefix .. '_' .. new, true) or b; end
    return b;
end

local function pov(v)
    local s = POV[v] or 'Idle';
    if (s == dpad) then local h = held['Dpad_' .. s]; return h ~= nil and h.blocking or false; end
    local b = direction('Dpad', dpad, s);
    dpad = s;
    return b;
end

local function axis(name, which, v, dead)
    local st = stick[name];
    if (v == nil or math.abs(v) < dead) then v = 0; end
    st[which] = v;
    local s = 'Idle';
    if (st.v ~= 0) then
        s = (st.v < 0) and 'Up' or 'Down';
        if (st.h ~= 0) then s = s .. ((st.h > 0) and 'Right' or 'Left'); end
    elseif (st.h ~= 0) then
        s = (st.h > 0) and 'Right' or 'Left';
    end
    if (s == st.s) then local h = held[name .. '_' .. s]; return h ~= nil and h.blocking or false; end
    local b = direction(name, st.s, s);
    st.s = s;
    return b;
end

-- No crossbar bar on: the pad still drives a meeb menu in a game menu's place (meeb Commands / Equipment,
-- modules/menukeys.lua), with the device's default Library buttons (XInput: the Xbox ones, A confirm, B cancel;
-- DirectInput: the DualSense ones, Circle confirm, Cross cancel) and the dpad. Before (dev 12-18: a tester on
-- controller couldn't pick gear in meeb Equipment) the pad only reached a meeb menu with the crossbar on, and
-- otherwise went to the game's hidden menu under it. Nothing is taken while no meeb menu has the keys.
local fb = { held = {}, dpad = 'Idle', trig = {} };
-- L2 / R2 held with no crossbar on (the usual macro buttons): hotbars shown only while held come up for a pad too.
-- Nothing is taken from the game. XInput: past the trigger's rest range (30 of 255); DirectInput: buttons 54 / 55
-- (L2 / R2 on a DualSense, ZL / ZR on a Switch Pro).
function P.trigger_held() return (cfg == nil or not cfg.on) and next(fb.trig) ~= nil; end
local function fb_ctl(dev, name)
    for k in pairs(MNAV) do if (dev.def[k] == name) then return k; end end
    return nil;
end
local function fb_button(dev, name, down)
    local okm, mk = pcall(require, 'modules/menukeys');
    if (not okm) then return false; end
    local k = fb_ctl(dev, name);
    local d = (name:sub(1, 5) == 'Dpad_') and DPAD[name:sub(6)] or nil;
    if (not down) then
        if (not fb.held[name]) then return false; end
        fb.held[name] = nil;
        if (k ~= nil) then mk.pad(k, false); elseif (d ~= nil) then mk.dir(d, false, name); end
        return true;
    end
    if (fb.held[name]) then return true; end
    if (off or mk.owner() == nil) then return false; end
    local taken = false;
    if (k ~= nil) then taken = mk.pad(k, true); end
    if (not taken and d ~= nil) then mk.dir(d, true, name); taken = true; end
    if (taken) then fb.held[name] = true; end
    return taken;
end
local function fallback(e, xin)
    local id, st = e.button, e.state;
    local b = false;
    if (xin) then
        local dev = DEVICES.xbox;
        local n = dev.buttons[id];
        if (dev.triggers[id] ~= nil) then fb.trig[id] = (st > 30) or nil; end
        if (n ~= nil) then b = fb_button(dev, n, st == 1); end
    else
        local dev = DEVICES.dualsense;
        if (dev.dtrig[id] ~= nil) then fb.trig[id] = (st == 128) or nil; end
        if (id == dev.pov) then
            local s = POV[st] or 'Idle';
            if (s == fb.dpad) then b = fb.held['Dpad_' .. s] == true;
            else
                if (fb.dpad ~= 'Idle') then b = fb_button(dev, 'Dpad_' .. fb.dpad, false); end
                if (s ~= 'Idle') then b = fb_button(dev, 'Dpad_' .. s, true) or b; end
                fb.dpad = s;
            end
        elseif (dev.buttons[id] ~= nil) then
            b = fb_button(dev, dev.buttons[id], st == 128);
        end
    end
    if (b) then e.blocked = true; end
end

local function handle(e, xin)
    if (cfg == nil or not cfg.on) then return fallback(e, xin); end
    local dev = P.device();
    if ((xin and not dev.x) or (not xin and not dev.d)) then return; end
    local id, st = e.button, e.state;
    local b = false;
    local sk = dev.sticks[id];
    if (sk ~= nil) then
        b = axis(sk[1], sk[2], st, dev.dead);
    elseif (dev.x) then
        local n = dev.buttons[id];
        if (n ~= nil) then b = button(n, st == 1);
        elseif (dev.triggers[id] ~= nil) then b = button(dev.triggers[id], st > 0); end
    else
        if (id == dev.pov) then b = pov(st);
        elseif (dev.dtrig ~= nil and dev.dtrig[id] ~= nil) then
            local t = trig[dev.dtrig[id]];
            t.p = (st == 128);
            b = button(dev.dtrig[id], t.p or t.a > 0);
        elseif (dev.atrig ~= nil and dev.atrig[id] ~= nil) then
            local t = trig[dev.atrig[id]];
            t.a = st or 0;
            b = button(dev.atrig[id], t.p or t.a > 0);
        elseif (dev.buttons[id] ~= nil) then
            b = button(dev.buttons[id], st == 128);
        end
    end
    if (b) then e.blocked = true; end
end

-- Each frame: the bind-mode hold (both combos + both palette buttons, tCrossBar controller:Tick).
function P.tick()
    if (cfg == nil) then return; end
    local all = C.left and C.right and C.prev and C.next;
    if (not all) then bind.pending = false; return; end
    local now = os.clock();
    if (not bind.pending) then bind.pending, bind.at = true, now + (tonumber(cfg.bind_hold) or 1.0); return; end
    if (bind.at ~= nil and now >= bind.at) then
        bind.on = not bind.on;
        bind.at = nil;   -- once per hold
    end
end

-- c: the crossbar bar's table (read live); callbacks: macro, pal, bind, nav, nav_on
function P.set(c, callbacks)
    cfg, cb = c, callbacks or {};
    fb.trig = {};
    if (c == nil) then
        C.mode, C.left, C.right, C.prev, C.next = 0, false, false, false, false;
        held, dpad, bind.on = {}, 'Idle', false;
        stick.LStick.s, stick.RStick.s = 'Idle', 'Idle';
    end
end

ashita.events.register('xinput_button', 'goomui_pad_x', require('modules/report').wrap('Controller', function (e) handle(e, true); end));
ashita.events.register('dinput_button', 'goomui_pad_d', require('modules/report').wrap('Controller', function (e) handle(e, false); end));

return P;
