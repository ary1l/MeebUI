--[[
* MeebUI: client UI state shared by the party list, the rings and the mob debuff row.
*   hidden / event / menu: signatures from Tirem's statushelpers (credit Velyn), as XIUI uses them.
*   mouse: WM_MOUSEMOVE (512) position, as atom0s' crosshair addon reads it.
*   list: the game's open-window list, signature and layout as XIUI+ reads them (Team-XIUI/XIUIplus,
*         src/host/native_menu_controller.cpp): node +0 next, +0x10 window, +0x14 removed; window +4 resource
*         (name at +0x46, as 'menu' above), +0x3A frame (int16 left, top, right, bottom), +0x70 closed;
*         list +0x80 the frame coordinates' reference size (int16 w, h).
--]]

local U = { mouse_x = -1, mouse_y = -1 };

local SIGS = {
    menu   = { '8B480C85C974??8B510885D274??3B05', 16 },
    event  = { 'A0????????84C0741AA1????????85C0741166A1????????663B05????????0F94C0C3', 0 },
    hidden = { '8B4424046A016A0050B9????????E8????????F6D81BC040C3', 0 },
    list   = { '32DBB9????????E8????????85C08944240C74??8D44240CB9????????50E8????????8BF0', 0 },
};
local ORDER = { 'menu', 'event', 'hidden', 'list' };
local ptr = {};

local function find(k)
    local p = ptr[k];
    if (p == nil) then
        p = ashita.memory.find('FFXiMain.dll', 0, SIGS[k][1], SIGS[k][2], 0) or 0;
        ptr[k] = p;
    end
    return p;
end

-- Resolves at most one signature per call (a scan of FFXiMain.dll is slow); true once all are known.
function U.warm()
    for _, k in ipairs(ORDER) do
        if (ptr[k] == nil) then find(k); return false; end
    end
    return true;
end

-- The interface-hidden flag: the UI toggle and the letterboxed part of cutscenes.
function U.hidden()
    local p = find('hidden');
    if (p == 0) then return false; end
    p = ashita.memory.read_uint32(p + 10);
    return p ~= 0 and ashita.memory.read_uint8(p + 0xB4) == 1;
end

-- An event (cutscene / NPC dialogue) is running.
function U.event()
    local p = find('event');
    if (p == 0) then return false; end
    p = ashita.memory.read_uint32(p + 1);
    return p ~= 0 and ashita.memory.read_uint8(p) == 1;
end

function U.knows(k) return find(k) ~= 0; end   -- was that signature found?

-- Name of the menu that holds focus ('' when none).
function U.menu()
    local p = find('menu');
    if (p == 0) then return ''; end
    p = ashita.memory.read_uint32(p);
    if (p == 0) then return ''; end
    p = ashita.memory.read_uint32(p);
    if (p == 0) then return ''; end
    p = ashita.memory.read_uint32(p + 4);
    if (p == 0) then return ''; end
    return ((ashita.memory.read_string(p + 0x46, 16) or ''):gsub('%z', ''));
end

local rd32, rd16, rd8 = ashita.memory.read_uint32, ashita.memory.read_int16, ashita.memory.read_uint8;
-- Which windows are in the list, looked up once a frame: about 100 looks a frame asked for menus that were closed, each
-- walking the whole list and reading every name (1.1 ms of a frame, a dev's recording 12-27). Only for "is it there at
-- all": one that is there is still read from the list itself, as before. It holds only while one of MeebUI's draw
-- handlers runs (U.drawing, meebui.lua guard) in the same ImGui frame: packets, keys and the mouse walk the list.
local WL = { on = false, frame = nil, built = false, n = 0, ids = {}, has = {}, name = {}, names = 0 };
local im = require('imgui');
function U.drawing(on)
    if (not on) then WL.on = false; return; end
    local f = im.GetFrameCount and im.GetFrameCount() or nil;
    if (f == nil) then return; end
    if (f ~= WL.frame) then WL.frame, WL.built = f, false; end
    WL.on = true;
end
-- a resource's window name, from its two halves as numbers (no text made each time); false: not a menu window
local function res_id(res)
    local a, b, c = rd32(res + 0x4E), rd32(res + 0x52), WL.name[res];
    if (c ~= nil and c[1] == a and c[2] == b) then return c[3]; end
    local name = ashita.memory.read_string(res + 0x46, 16);
    local id = name ~= nil and name:sub(1, 8) == 'menu    ' and name:sub(9, 16);
    if (c ~= nil) then c[1], c[2], c[3] = a, b, id; return id; end
    if (WL.names >= 300) then WL.name, WL.names = {}, 0; end
    WL.name[res], WL.names = { a, b, id }, WL.names + 1;
    return id;
end
local function look()
    for i = 1, WL.n do WL.has[WL.ids[i]] = nil; end
    WL.n, WL.built = 0, true;
    local p = find('list');
    local list = (p ~= 0) and rd32(p + 3) or 0;
    local node, seen = (list ~= 0) and rd32(list) or 0, 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        local res = (win ~= 0 and rd8(node + 0x14) == 0) and rd32(win + 4) or 0;
        local id = (res ~= 0) and res_id(res);
        if (id and not WL.has[id]) then WL.n = WL.n + 1; WL.ids[WL.n], WL.has[id] = id, true; end
        if (nxt == node) then break; end
        node = nxt;
    end
end
-- { [id] = true }, one kept for each id (the every-frame questions made one each time)
local ONLY = {};
function U.only(id)
    local t = ONLY[id];
    if (t == nil) then t = { [id] = true }; ONLY[id] = t; end
    return t;
end
local function none_of(want)
    if (not WL.on) then return false; end
    if (not WL.built) then look(); end
    for i = 1, WL.n do if (want[WL.ids[i]]) then return false; end end
    return true;
end
local function not_there(id)
    if (not WL.on) then return false; end
    if (not WL.built) then look(); end
    return not WL.has[id];
end

-- Open game windows whose names (the 8 characters after 'menu    ', e.g. 'logwindo') are keys of want.
-- Fills out with name, left, top, right, bottom per window as fractions of the screen; returns the count.
-- A window also counts as gone while its two visibility bytes (+0x69, +0x6A: what Ashita's hideparty clears) read 0.
-- Reads only on the game's own thread (render events), where the list isn't changing under us.
-- dump: print every window named in want with its raw state (for /meebui ring cuts).
function U.game_windows(want, out, dump, any_vis)   -- any_vis: count windows hidden by U.game_windows_vis too
    if (not dump and none_of(want)) then return 0; end
    local p = find('list');
    if (p == 0) then return 0; end
    local list = rd32(p + 3);
    if (list == 0) then return 0; end
    local rw, rh = rd16(list + 0x80), rd16(list + 0x82);
    if (dump) then print(('  game window list: reference %dx%d'):fmt(rw, rh)); end
    if (rw < 320 or rh < 240) then return 0; end
    local node, n, seen = rd32(list), 0, 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        if (win ~= 0 and rd8(node + 0x14) == 0) then
            local res = rd32(win + 4);
            local id = (res ~= 0) and res_id(res);
            if (id) then
                if (want[id]) then
                    local l, t, r, b = rd16(win + 0x3A), rd16(win + 0x3C), rd16(win + 0x3E), rd16(win + 0x40);
                    local closed, v1, v2 = rd8(win + 0x70), rd8(win + 0x69), rd8(win + 0x6A);
                    if (dump) then
                        -- cursor / buttons / status / priority / cursor drawn: CTkMenuCtrlData +0x4C, +0x58, +0x10 (0xE
                        -- while closing), +0x60, +0x62 (sruon/Ashita4-MenuManager raw/tk_menu_ctrl_data.h, MIT)
                        print(('  game window %s: frame %d,%d to %d,%d | closed %d | visible %d %d | cursor %d of %d | status %d | priority %d | arrow %d')
                            :fmt(id, l, t, r, b, closed, v1, v2, rd16(win + 0x4C), rd16(win + 0x58), rd32(win + 0x10),
                                rd8(win + 0x60), rd8(win + 0x62)));
                    end
                    if (closed == 0 and (any_vis or v1 ~= 0 or v2 ~= 0) and r > l and b > t) then
                        local o = n * 5;
                        out[o + 1], out[o + 2], out[o + 3], out[o + 4], out[o + 5] = id, l / rw, t / rh, r / rw, b / rh;
                        n = n + 1;
                    end
                end
            end
        end
        if (nxt == node) then break; end
        node = nxt;
    end
    return n;
end

-- Every open game window's id (the 8 characters after 'menu    '): out[id] = true. For /mchat probe. Returns the count.
function U.game_window_ids(out)
    local p = find('list');
    if (p == 0) then return 0; end
    local list = rd32(p + 3);
    if (list == 0) then return 0; end
    local node, n, seen = rd32(list), 0, 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        if (win ~= 0 and rd8(node + 0x14) == 0) then
            local res = rd32(win + 4);
            local id = (res ~= 0) and res_id(res);
            if (id and rd8(win + 0x70) == 0) then
                out[id] = true;
                n = n + 1;
            end
        end
        if (nxt == node) then break; end
        node = nxt;
    end
    return n;
end

-- The id of the game window that holds focus ('' when none): CTkMenuMng m_pCurMCD, +0x54 of the menu manager the
-- 'list' signature gives (it is Ashita4-MenuManager's kManagerPattern, +3; sruon, raw/tk_menu_mng.h, MIT).
function U.focus_id()
    local p = find('list');
    if (p == 0) then return ''; end
    local mng = rd32(p + 3);
    if (mng == 0) then return ''; end
    local win = rd32(mng + 0x54);
    if (win == 0) then return ''; end
    local res = rd32(win + 4);
    if (res == 0) then return ''; end
    local name = ashita.memory.read_string(res + 0x46, 16);
    if (name == nil or name:sub(1, 8) ~= 'menu    ') then return ''; end
    return name:sub(9, 16);
end

-- Show or hide open game windows by name (keys of want, as U.game_windows): the two visibility bytes of the window's
-- primitive (+0x69, +0x6A), the bytes atom0s' hideparty writes on the party frames' primitive. v: 0 hidden, 1 shown.
-- Returns how many it wrote.
-- Without the meebhide plugin, a window hidden here still took the mouse: a click on a meeb menu over it also hit the
-- game's window under it (a tester 12-17: couldn't pick gear in meeb Equipment). Its mouse hit-test byte, +0x77
-- (genoxd/ffxi_hide_ui game.h kMenuMouse, as meebhide sets it), is 0 while hidden and its own value put back when it
-- shows again (its +0x6A back on, whichever module's call sees it), on that same window (address and name). Another
-- module's call that doesn't name it leaves it as it is. The plugin, when loaded, does this itself.
local msave = {};   -- [win] = { name, value }
function U.game_windows_vis(want, v)
    if (not U.layout_ok()) then return 0; end
    local p = find('list');
    if (p == 0) then return 0; end
    local list = rd32(p + 3);
    if (list == 0) then return 0; end
    local node, n, seen = rd32(list), 0, 0;
    local plug = (U.native_hide_on ~= nil) and U.native_hide_on() or false;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        if (win ~= 0 and rd8(node + 0x14) == 0) then
            local res = rd32(win + 4);
            local name = (res ~= 0) and ashita.memory.read_string(res + 0x46, 16) or nil;
            local hit = name ~= nil and name:sub(1, 8) == 'menu    ' and want[name:sub(9, 16)];
            if (hit) then
                if (rd8(win + 0x69) ~= v) then ashita.memory.write_uint8(win + 0x69, v); end
                if (rd8(win + 0x6A) ~= v) then ashita.memory.write_uint8(win + 0x6A, v); end
                if (v == 0) then U.native_hide(name:sub(9, 16), true); end   -- meebhide plugin, when loaded
                n = n + 1;
            end
            local m = msave[win];
            if (hit and v == 0 and not plug) then
                local mv = rd8(win + 0x77);
                if (m == nil and mv ~= 0) then msave[win] = { name, mv }; m = msave[win]; end
                if (m ~= nil and mv ~= 0) then ashita.memory.write_uint8(win + 0x77, 0); end
            elseif (m ~= nil and (plug or (hit and v ~= 0) or rd8(win + 0x6A) ~= 0)) then   -- shown again (by anyone)
                if (m[1] == name and rd8(win + 0x77) == 0) then ashita.memory.write_uint8(win + 0x77, m[2]); end
                msave[win] = nil;
            end
        end
        if (nxt == node) then break; end
        node = nxt;
    end
    if (v ~= 0) then for id in pairs(want) do U.native_hide(id, false); end end
    return n;
end

-- Unload: every window whose +0x77 game_windows_vis set 0 gets its own value back (live, same name).
function U.mouse_restore()
    if (next(msave) == nil) then return; end
    local p = find('list');
    local list = (p ~= 0) and rd32(p + 3) or 0;
    local node, seen = (list ~= 0) and rd32(list) or 0, 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        local m = (win ~= 0) and msave[win] or nil;
        if (m ~= nil and rd8(node + 0x14) == 0) then
            local res = rd32(win + 4);
            local name = (res ~= 0) and ashita.memory.read_string(res + 0x46, 16) or nil;
            if (name == m[1] and rd8(win + 0x77) == 0) then ashita.memory.write_uint8(win + 0x77, m[2]); end
        end
        if (nxt == node) then break; end
        node = nxt;
    end
    msave = {};
end

-- The selected row of the open game window with this id (CTkMenuCtrlData +0x4C, sruon/Ashita4-MenuManager
-- raw/tk_menu_ctrl_data.h, MIT), and its button count (+0x58); nil when it isn't open. In game (dev's probe 12-14,
-- main menu 'menuwind'): 1 for its first row, Magic = 3; count 15 with 12 rows shown.
function U.game_window_addr(id, closed_ok)   -- closed_ok: also a closed window (+0x70) still in the list
    if (not_there(id)) then return nil; end
    local p = find('list');
    if (p == 0) then return nil; end
    local list = rd32(p + 3);
    if (list == 0) then return nil; end
    local node, seen = rd32(list), 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        if (win ~= 0 and rd8(node + 0x14) == 0 and (closed_ok or rd8(win + 0x70) == 0)) then
            local res = rd32(win + 4);
            if (res ~= 0 and res_id(res) == id) then return win; end
        end
        if (nxt == node) then break; end
        node = nxt;
    end
    return nil;
end

-- Move a game window's frame (+0x3A int16 left, top, right, bottom) to l, t, r, b, only while win is still a node of
-- the open-window list (closed or not), so a freed window is never written. Returns true when written. For
-- /meebui main move (testing whether the frame is where the game draws it; unconfirmed).
function U.game_window_frame(win, l, t, r, b)
    local p = find('list');
    if (p == 0 or win == nil) then return false; end
    local list = rd32(p + 3);
    if (list == 0) then return false; end
    local node, seen = rd32(list), 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        if (rd32(node + 0x10) == win and rd8(node + 0x14) == 0) then
            if (l == nil) then return true, rd16(win + 0x3A), rd16(win + 0x3C), rd16(win + 0x3E), rd16(win + 0x40); end
            if (not U.layout_ok()) then return false; end
            ashita.memory.write_uint16(win + 0x3A, l); ashita.memory.write_uint16(win + 0x3C, t);
            ashita.memory.write_uint16(win + 0x3E, r); ashita.memory.write_uint16(win + 0x40, b);
            return true;
        end
        local nxt = rd32(node);
        if (nxt == node) then break; end
        node = nxt;
    end
    return false;
end

-- The game's own window move, as XIUI+ calls it (Team-XIUI/XIUIplus src/host/native_menu_controller.cpp, GPL-3.0:
-- 'reposition_' signature, __thiscall(window, x, y)). It sets the window's position (+0x52 x, +0x54 y, int16: the
-- function's own 'mov [esi+52h]' / 'mov [esi+54h]') and the game moves its parts with it; a write to the frame
-- (+0x3A) alone may be reset or leave the art behind. Another plugin (HeadsUp, per XIUI+) can put a jump over the
-- first 8 bytes: then the rest must match and the entry must start with that jump (0xE9), and calls go through it.
-- Calling it from Lua: LuaJIT's ffi takes __thiscall on x86 (LuaJIT doc/ext_ffi_semantics.html); XIUI's macros.lua
-- and castcost call game __thiscall functions this way. From MeebUI it is new: untested in game.
local ffi = require('ffi');
pcall(ffi.cdef, 'typedef void (__thiscall* meebui_win_move_f)(uint32_t, int32_t, int32_t);');
-- The meebhide plugin (plugin/meebhide, an Ashita C++ plugin ported from genoxd/ffxi_hide_ui): while it is loaded, a
-- window game_windows_vis hides also stops drawing at all (its frame and its parts, which the visibility bytes leave:
-- the main menu's edge lines, Equipment's slot boxes) and stops taking clicks. Without it nothing changes.
-- The plugin hides by name; here a name is given back once its window is closed, or once its +0x6A byte is back to 1
-- with no hide asked for half a second (checked a few times a second): so a window is never left hidden when a module
-- never calls game_windows_vis(..., 1), and a module that hides every frame keeps it hidden even if the game rewrites
-- the byte.
-- Its C API through LuaJIT's ffi: meebhide_abi() 1 or more (2: compass and arrows; 3: izzat), meebhide_ready(), meebhide_set(name, hidden), meebhide_clear(), meebhide_izzat(hidden).
pcall(ffi.cdef, 'void* GetModuleHandleA(const char* name);');
pcall(ffi.cdef, 'void* GetProcAddress(void* mod, const char* name);');
local NH = { names = {}, mod = 0, fn = nil, frame = 0 };   -- names: id -> frame of the last hide asked
local PRE;   -- pre-hide state (U.prehide, set below)
local function nh_look()
    local okl, loaded = pcall(function () return AshitaCore:GetPluginManager():IsLoaded('meebhide'); end);
    if (not okl or not loaded) then
        NH.mod, NH.fn, NH.names = 0, nil, {};   -- unloaded: its Release showed everything
        return nil;
    end
    local okm, mod = pcall(ffi.C.GetModuleHandleA, 'meebhide.dll');
    if (not okm or mod == nil) then return nil; end
    local base = tonumber(ffi.cast('uintptr_t', mod));
    if (NH.fn == nil or NH.mod ~= base) then
        NH.fn, NH.mod, NH.names = nil, base, {};
        local function get(n, t)
            local f = ffi.C.GetProcAddress(mod, n);
            return (f ~= nil) and ffi.cast(t, f) or nil;
        end
        local abi = get('meebhide_abi', 'int32_t (__cdecl*)(void)');
        if (abi == nil or abi() < 1) then return nil; end
        local fn = {
            ready = get('meebhide_ready', 'int32_t (__cdecl*)(void)'),
            set   = get('meebhide_set', 'int32_t (__cdecl*)(const char*, int32_t)'),
            izzat = (abi() >= 3) and get('meebhide_izzat', 'int32_t (__cdecl*)(int32_t)') or nil,   -- nil on an older DLL
        };
        if (fn.ready == nil or fn.set == nil) then return nil; end
        NH.fn = fn;
    end
    if (NH.fn.ready() ~= 1) then return nil; end
    return NH.fn;
end
-- (asked for every hidden window: while MeebUI draws, once a frame)
local function nh_api()
    if (WL.on and NH.at == WL.frame) then return NH.got; end
    local f = nh_look();
    NH.at, NH.got = WL.on and WL.frame or nil, f;
    return f;
end

-- Hide (true) or give back one game window by id through meebhide; false when the plugin isn't there.
function U.native_hide(id, on)
    if (on) then
        if (NH.names[id]) then NH.names[id] = NH.frame; return true; end
        local f = nh_api();
        if (f == nil) then return false; end
        if (f.set(id, 1) >= 0) then NH.names[id] = NH.frame; end
        if (not PRE.skip[id]) then PRE.learn[id] = true; end
        return true;
    end
    if (not NH.names[id]) then return false; end
    NH.names[id] = nil;
    local f = nh_api();
    if (f ~= nil) then f.set(id, 0); end
    return true;
end

-- The Odyssey Izzat bar, drawn outside every window (dev 12-22 draw probes; meebhide drops its draws by caller).
-- Asked every frame by the content timer's gauge hiding; the plugin is only called when the wish changes or the
-- plugin was (re)loaded. Returns true while meebhide hides it; else false and why: 'noplug' (meebhide not loaded or
-- not active), 'old' (a meebhide.dll older than ABI 3 is loaded), 'moved' (the bar's draw call is not where it was:
-- client update), or nil when not asked.
local IZ = { want = false, mod = 0, done = false, why = nil };
function U.native_izzat(on)
    on = (on == true);
    if (not on and not IZ.done) then IZ.want = false; return false, nil; end
    local f = nh_api();
    if (f == nil or f.izzat == nil) then
        IZ.done, IZ.want = false, on;
        return false, on and ((f == nil) and 'noplug' or 'old') or nil;
    end
    if (IZ.want ~= on or IZ.mod ~= NH.mod or (on and not IZ.done)) then
        IZ.want, IZ.mod = on, NH.mod;
        local ok, r = pcall(f.izzat, on and 1 or 0);
        IZ.done = on and ok and r == 1;
        IZ.why = (on and not IZ.done) and 'moved' or nil;
    end
    return IZ.done, IZ.why;
end

-- Whether meebhide is loaded and hiding (for windows that cover the game's art themselves, as meeb Equipment's COVER).
function U.native_hide_on() return nh_api() ~= nil; end

-- Pre-hide (Game UI > meeb menus: "Hide game menus before they show", menu_prehide, off by default; dev 12-19: the
-- game's menus flashed for a frame before meeb took over). Needs meebhide. A window meeb has hidden once this session
-- is hidden by name again as soon as it closes, so its next opening draws nothing; when it opens and no meeb menu
-- takes it within 0.25 s (a list meeb can't read), it is given back. The game's HUD and chat windows are never.
PRE = { on = false, learn = {}, armed = {}, open_at = {},
    skip = { ['inline  '] = true, ['logwindo'] = true, ['logwin2 '] = true, ['fulllog '] = true, ['buff    '] = true,
        ['partywin'] = true, ['netstat '] = true, ['helpwind'] = true, ['titlewin'] = true, ['cnttime '] = true,
        ['gaugewin'] = true, ['targetwi'] = true, ['fep     '] = true } };
function U.prehide(on)
    on = (on == true);
    if (on == PRE.on) then return; end
    PRE.on = on;
    if (not on) then
        local f = nh_api();
        for id in pairs(PRE.armed) do if (f ~= nil and not NH.names[id]) then f.set(id, 0); end end
        PRE.armed, PRE.open_at = {}, {};
    end
end
local function pre_tick()
    local f = nh_api();
    if (f == nil) then return; end
    local now = os.clock();
    for id in pairs(PRE.learn) do
        local okw, win = pcall(U.game_window_addr, id);
        if (not okw or win == nil) then
            PRE.open_at[id] = nil;
            if (not PRE.armed[id] and not NH.names[id]) then
                if (f.set(id, 1) >= 0) then PRE.armed[id] = true; end
            end
        else
            PRE.open_at[id] = PRE.open_at[id] or now;
            if (PRE.armed[id]) then
                if (NH.names[id]) then PRE.armed[id] = nil;   -- a meeb menu took it: hidden as usual from here
                elseif (now - PRE.open_at[id] > 0.25) then f.set(id, 0); PRE.armed[id] = nil; end
            end
        end
    end
end

local nh_tick = 0;
ashita.events.register('d3d_present', 'meebui_ui_nativehide', function ()
    NH.frame = NH.frame + 1;
    if (PRE.on) then U.drawing(true); pcall(pre_tick); U.drawing(false); end
    if (next(NH.names) == nil) then return; end
    nh_tick = nh_tick + 1;
    if (nh_tick < 15) then return; end
    nh_tick = 0;
    local drop = {};
    for id, at in pairs(NH.names) do
        local okw, win = pcall(U.game_window_addr, id);
        if (not okw or win == nil or (rd8(win + 0x6A) ~= 0 and NH.frame - at > 30)) then drop[#drop + 1] = id; end
    end
    for _, id in ipairs(drop) do U.native_hide(id, false); end
end);
ashita.events.register('unload', 'meebui_ui_nativehide_unload', function ()
    for id in pairs(NH.names) do U.native_hide(id, false); end
    pcall(U.prehide, false);
    pcall(U.mouse_restore);
end);

-- Layout check (dev 12-18: "would this work after an update where menus get changed?"). The window list and the
-- game's functions are found by signature (nothing found: those features do nothing), and windows by name. The
-- fields inside a window (+0x3A frame, +0x52 position, +0x62 cursor, +0x69 / +0x6A visible, +0x77 mouse) are fixed
-- offsets, so before MeebUI writes any of them the chat log window ('logwindo', always open in game) must read sane:
-- a frame smaller than the screen and visible bytes of 0 or 1. If it doesn't, MeebUI leaves the game's windows alone
-- for the session (no hiding, moving or key presses; meeb's own windows still draw) and says so once.
local LAY = { ok = nil, t = 0 };
function U.layout_ok()
    if (LAY.ok ~= nil) then return LAY.ok; end
    local now = os.clock();
    if (now < LAY.t) then return false; end   -- not checked yet: no writes until it is
    LAY.t = now + 1;
    local okw, win = pcall(U.game_window_addr, 'logwindo');
    if (not okw or win == nil) then return false; end   -- not in game yet
    local okr, rw, rh = pcall(U.game_ref);
    if (not okr or rw == nil or rh == nil or rw <= 0 or rh <= 0) then return false; end
    local l, t, r, b = rd16(win + 0x3A), rd16(win + 0x3C), rd16(win + 0x3E), rd16(win + 0x40);
    local v1, v2 = rd8(win + 0x69), rd8(win + 0x6A);
    LAY.ok = (l < r and t < b and r - l <= rw * 2 and b - t <= rh * 2 and v1 <= 1 and v2 <= 1);
    if (not LAY.ok) then
        print(('[meebui] The game\'s windows do not read as expected (a game update may have changed them: log window '
            .. 'frame %d,%d to %d,%d, visible %d %d). MeebUI leaves the game\'s menus alone this session. Tell the dev.')
            :format(l, t, r, b, v1, v2));
    end
    return LAY.ok;
end
-- true only once the check ran and failed (for writes that ran before the check existed: hidegame)
function U.layout_bad() return LAY.ok == false; end

local MOVE_SIG = '83EC0C668B44241453558B6C2418568BF15733FF8D5E1466896E528BCB66894654897C2414897C2418E8';
local move_fn = nil;   -- nil: not looked up yet; false: not found
local function find_unique(sig)
    local a = ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0) or 0;
    if (a == 0 or (ashita.memory.find('FFXiMain.dll', 0, sig, 0, 1) or 0) ~= 0) then return 0; end
    return a;
end
local function find_move()
    if (move_fn ~= nil) then return move_fn; end
    local a = find_unique(MOVE_SIG);
    if (a == 0) then
        a = find_unique(('??'):rep(8) .. MOVE_SIG:sub(17));
        if (a ~= 0 and rd8(a) ~= 0xE9) then a = 0; end
    end
    move_fn = (a ~= 0) and ffi.cast('meebui_win_move_f', a) or false;
    return move_fn;
end

-- The game's key item window and its two Currencies pages share the id 'evitem  '. XIUI+ tells them apart
-- (Team-XIUI/XIUIplus native_menu_controller.cpp WindowIndex + 'currency_draw_' signature, GPL-3.0): the owner's
-- draw function (owner +0 table, +0x10) is the currency one and the owner's +0x88 reads 1 or 2. Returns that page
-- (1 / 2), 0 for any other window, nil when the signature isn't found. Owner = window +0xC (Ashita SDK target.h:
-- CTkMenuPrimitive +8 m_pParentMCD points back at the window, checked here as XIUI+ does). Untested in game.
local CUR_SIG = '83EC18568BF18A86880000003C0175??E8????????5E83C418C33C0275';
local cur_fn = nil;
function U.currency_page(win)
    if (cur_fn == nil) then cur_fn = find_unique(CUR_SIG); end
    if (cur_fn == 0) then return nil; end
    if (win == nil or win == 0) then return 0; end
    local owner = rd32(win + 0xC);
    if (owner == 0 or rd32(owner + 8) ~= win) then return 0; end
    local tbl = rd32(owner);
    if (tbl == 0 or rd32(tbl + 0x10) ~= cur_fn) then return 0; end
    local page = rd8(owner + 0x88);
    return (page == 1 or page == 2) and page or 0;
end

-- Calls fn(win, id, closed) for each window node of the game's open-window list (not removed): id is the 8
-- characters after 'menu    ', closed the +0x70 flag. Read on the game's thread (render events) only.
function U.each_window(fn)
    local p = find('list');
    if (p == 0) then return; end
    local list = rd32(p + 3);
    if (list == 0) then return; end
    local node, seen = rd32(list), 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        if (win ~= 0 and rd8(node + 0x14) == 0) then
            local res = rd32(win + 4);
            local name = (res ~= 0) and ashita.memory.read_string(res + 0x46, 16) or nil;
            if (name ~= nil and name:sub(1, 8) == 'menu    ') then fn(win, name:sub(9, 16), rd8(win + 0x70) ~= 0); end
        end
        if (nxt == node) then break; end
        node = nxt;
    end
end

-- Calls fn(node, win, id, removed, closed) for every node of the game's window list, removed (+0x14) and closed (+0x70)
-- ones too (for /mui timer probe: which window draws a gauge that stays after its window moved). Read only.
function U.each_node(fn)
    local p = find('list');
    if (p == 0) then return; end
    local list = rd32(p + 3);
    if (list == 0) then return; end
    local node, seen = rd32(list), 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        if (win >= 0x10000 and win < 0xFFFF0000) then
            local res = rd32(win + 4);
            local name = (res >= 0x10000 and res < 0xFFFF0000) and ashita.memory.read_string(res + 0x46, 16) or nil;
            local id = (name ~= nil and name:sub(1, 8) == 'menu    ') and name:sub(9, 16) or tostring(name);
            fn(node, win, id, rd8(node + 0x14) ~= 0, rd8(win + 0x70) ~= 0);
        end
        if (nxt == node) then break; end
        node = nxt;
    end
end

-- A game window's position (+0x52, +0x54 int16), or nil.
function U.game_window_pos(win)
    if (win == nil or win == 0) then return nil; end
    return rd16(win + 0x52), rd16(win + 0x54);
end

-- Move a game window with the game's own move function, only while win is still a node of the open-window list
-- (closed or not, as XIUI+ also puts closed windows back), so a freed window is never touched. Returns true when
-- called; false when the function wasn't found (then the caller can fall back to game_window_frame).
function U.game_window_move(win, x, y)
    local fn = find_move();
    if (fn == false or win == nil or not U.layout_ok()) then return false; end
    if (U.game_window_frame(win) ~= true) then return false; end   -- not a list node any more
    x = math.max(-16000, math.min(16000, math.floor(x)));
    y = math.max(-16000, math.min(16000, math.floor(y)));
    return (pcall(fn, win, x, y));
end

-- The frame coordinates' reference size (list +0x80 / +0x82), or nil.
function U.game_ref()
    local p = find('list');
    if (p == 0) then return nil; end
    local list = rd32(p + 3);
    if (list == 0) then return nil; end
    return rd16(list + 0x80), rd16(list + 0x82);
end

function U.game_window_cursor(id)
    local win = U.game_window_addr(id);
    if (win == nil) then return nil; end
    return rd16(win + 0x4C), rd16(win + 0x58);
end

-- Scroll state of a list window (inventory, storage, item pickers, long submenus): the window's class instance
-- (CTkMenuCtrlData m_pMP +0x0C) as YkWndList: +0x18 m_pagemax (rows per page), +0x1E m_listcur (first row shown, from
-- 0), +0x20 m_listmax (item count). The cursor +0x4C counts from the page's top, so the item picked, from 1, is
-- top + cursor. sruon/Ashita4-MenuManager raw/yk_wnd_list.h and src/window_list.cpp (MIT), which judges a window a
-- list only when pagemax > 0, top >= 0, count >= top and end (+0x1C) <= count; nil when it isn't one.
local function s16(v) return (v >= 0x8000) and (v - 0x10000) or v; end
function U.game_window_list(id)
    local win = U.game_window_addr(id);
    if (win == nil) then return nil; end
    local mp = rd32(win + 0x0C);
    if (mp == nil or mp < 0x10000) then return nil; end
    local page, last, top, count = s16(rd16(mp + 0x18)), s16(rd16(mp + 0x1C)), s16(rd16(mp + 0x1E)), s16(rd16(mp + 0x20));
    if (page <= 0 or top < 0 or count < top or last > count) then return nil; end
    return page, top, count;
end

-- Pick a row of an open game window as the game's own keys would: move its cursor to the row (CTkMenuCtrlData::SetCursol)
-- and press Ok to the menu manager (CTkMenuMng::OnKeyDown, key 5). Both found by sruon/Ashita4-MenuManager's patterns
-- (src/create.cpp, MIT); both are __thiscall (its edx argument is the fastcall stand-in), called through LuaJIT's ffi
-- as game_window_move is. Only as its CanPress allows: the window has focus (manager +0x54), isn't closing (+0x10 0xE),
-- and the row is a button of the page showing (1 .. +0x58); rows scrolled off the page can't be picked this way.
-- item: from 1, counting scrolled rows (as game_window_row). Returns true when pressed. Untested in game.
pcall(ffi.cdef, 'typedef void (__thiscall* meebui_setcursol_f)(uint32_t, int32_t, int32_t);');
pcall(ffi.cdef, 'typedef int32_t (__thiscall* meebui_keydown_f)(uint32_t, int32_t);');
local CURSOL_SIG = '83EC0856578B7C24148BF16685FF7F05BF01000000668B4658';
local KEYDOWN_SIG = '568BF1E8????????84C0753A8BCEE8????????84C07420';
local pick_fns = nil;
-- The window id's manager and window while the game would take a press there (CanPress), else nil.
local function pick_target(id)
    if (pick_fns == nil) then
        local c, k = find_unique(CURSOL_SIG), find_unique(KEYDOWN_SIG);
        pick_fns = (c ~= 0 and k ~= 0) and { ffi.cast('meebui_setcursol_f', c), ffi.cast('meebui_keydown_f', k) } or false;
    end
    if (pick_fns == false or not U.layout_ok()) then return nil; end
    local p = find('list');
    if (p == 0) then return nil; end
    local mng = rd32(p + 3);
    local win = U.game_window_addr(id);
    if (mng == 0 or win == nil or rd32(mng + 0x54) ~= win or rd32(win + 0x10) == 0xE) then return nil; end
    return mng, win;
end

-- mode: nil picks (cursor then Ok); 'move' only moves the cursor; 'ok' only presses Ok on the row under it.
function U.game_pick(id, item, raw, mode)   -- raw: item is the page's button as is (not a list window)
    if (item == nil and mode ~= 'ok') then return false; end
    local mng, win = pick_target(id);
    if (mng == nil) then return false; end
    if (mode ~= 'ok') then
        local okl, page, top = false, nil, 0;
        if (not raw) then okl, page, top = pcall(U.game_window_list, id); end
        local button = item - ((okl and page ~= nil) and top or 0);
        if (button < 1 or button > rd16(win + 0x58)) then return false; end
        if (not pcall(pick_fns[1], win, button, 0)) then return false; end
        if (mode == 'move') then return true; end
    end
    return (pcall(pick_fns[2], mng, 5));
end

-- Press one of the game's menu keys to an open game window, as U.game_pick presses Ok, while the game would take it
-- (pick_target). key: 3 Right, 4 Left, 5 Ok, 6 Cancel (sruon/Ashita4-MenuManager ffxi/menu_key.h). For the meeb lists:
-- the mouse wheel pages the game's list with Left / Right (asked by the menus session, dev 12-22). Untested in game.
-- step: also 1 and 2, one line up or down (which is which isn't in a source: lastmenus.lua M.step sees it from what moves).
function U.game_key(id, key, step)
    if (key ~= 3 and key ~= 4 and key ~= 5 and key ~= 6 and not (step and (key == 1 or key == 2))) then return false; end
    local mng = pick_target(id); if (mng == nil) then return false; end
    return (pcall(pick_fns[2], mng, key));
end

-- The row picked in an open game window, from 1: its cursor, plus the scroll when it is a list window.
function U.game_window_row(id)
    local cur = U.game_window_cursor(id);
    if (cur == nil) then return nil; end
    local okl, page, top, count = pcall(U.game_window_list, id);
    -- only a list that reads sane: other windows can show numbers there (dumps 12-18: helpwind 'page 24 top 9857',
    -- partywin 'page 31624'), which put the row far off (dev 12-18: the Moogle menu lit no row)
    if (okl and page ~= nil and page > 0 and page <= 64 and top ~= nil and top >= 0 and count ~= nil
            and count <= 1024 and top < math.max(count, 1)) then
        return top + cur, page, top;
    end
    return cur;
end

-- The buttons a game window draws, read from its draw list (CTkMenuCtrlData +0x14 m_DrawShapes, a CTkObList: node +0
-- next, +0x10 object, +0x14 removed). Each draw object starts with int16 m_RecKind: 0 frame, 1 button, 2 cursor.
-- Button (CTkDrawCtrlButton): +0x10 status, +0x2A x, +0x2C y, +0x2E width, +0x30 height (menu pixels), +0x3A its
-- number on the page (what the cursor +0x4C holds). Cursor (CTkDrawCtrlCursol): +0x20 x, +0x22 y.
-- sruon/Ashita4-MenuManager include/menumanager/raw/tk_draw_ctrl_*.h and src/window_objects.cpp (MIT).
-- out[i] = { no, x, y, w, h, status, own state } (tables reused; the own state, +0x18, is 5 on a row the game has switched
-- off, 16 on a caption, 0 else, also while the cursor is on it: the dev's listprobe 12-25, tskill1's Synthesize, and
-- lenonk/vana-client docs/modlog/menus.md). Returns the count, the cursor's x and y (nil if none) and the
-- cursor number (+0x4C); nil when the window isn't open.
local BTN = {};
function U.game_window_buttons(id, out)
    local win = U.game_window_addr(id);
    if (win == nil) then return nil; end
    out = out or BTN;
    local node, n, seen, cx, cy = rd32(win + 0x14), 0, 0, nil, nil;
    while (node ~= nil and node >= 0x10000 and seen < 64) do
        seen = seen + 1;
        local ob = rd32(node + 0x10);
        if (rd8(node + 0x14) == 0 and ob ~= nil and ob >= 0x10000) then
            local kind = rd16(ob);
            if (kind == 1) then
                n = n + 1;
                local e = out[n] or {};
                out[n] = e;
                e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8] = rd16(ob + 0x3A), rd16(ob + 0x2A), rd16(ob + 0x2C), rd16(ob + 0x2E),
                    rd16(ob + 0x30), rd32(ob + 0x10), rd32(ob + 0x18), rd32(ob + 0x44);
            elseif (kind == 2) then
                cx, cy = rd16(ob + 0x20), rd16(ob + 0x22);
            end
        end
        local nxt = rd32(node);
        if (nxt == node) then break; end
        node = nxt;
    end
    for i = n + 1, #out do out[i] = nil; end
    return n, cx, cy, rd16(win + 0x4C);
end

-- The row the game's cursor is on, counted the way the rows show on screen (top to bottom), for a window of nrows
-- rows in one column: the buttons that share the most common left edge (page arrows and the like sit elsewhere),
-- and if that is more than nrows, those of the most common height; sorted by their top. Only when exactly nrows of
-- them are found, so a list that isn't what we expect falls back to
-- the raw cursor (caller). Returns the row (nil when the cursor is on none of them) and a table row -> button
-- number (for game_pick raw); nil, nil when the buttons don't read as nrows rows.
local VB, VCOL, VMAP = {}, {}, {};
function U.game_window_vrow(id, nrows)
    local n, _, _, cur = U.game_window_buttons(id, VB);
    if (n == nil or n < nrows) then return nil, nil; end
    -- the most common left edge (within 2 px)
    local bestx, bestc = nil, 0;
    for i = 1, n do
        local c = 0;
        for j = 1, n do if (math.abs(VB[j][2] - VB[i][2]) <= 2) then c = c + 1; end end
        if (c > bestc) then bestx, bestc = VB[i][2], c; end
    end
    if (bestc < nrows) then return nil, nil; end
    for i = #VCOL, 1, -1 do VCOL[i] = nil; end
    for i = 1, n do if (math.abs(VB[i][2] - bestx) <= 2) then VCOL[#VCOL + 1] = VB[i]; end end
    if (#VCOL > nrows) then
        -- more buttons in the column than rows (statcom2 counts 14 for 13 rows, the main menu 15 for 12): keep the
        -- ones of the most common height, as rows share one size; a title, an arrow or an empty slot rarely does
        local besth, hc = nil, 0;
        for i = 1, #VCOL do
            local c = 0;
            for j = 1, #VCOL do if (math.abs(VCOL[j][5] - VCOL[i][5]) <= 1) then c = c + 1; end end
            if (c > hc) then besth, hc = VCOL[i][5], c; end
        end
        if (hc ~= nrows or besth <= 0) then return nil, nil; end
        local k = 0;
        for i = 1, #VCOL do
            if (math.abs(VCOL[i][5] - besth) <= 1) then k = k + 1; VCOL[k] = VCOL[i]; end
        end
        for i = #VCOL, k + 1, -1 do VCOL[i] = nil; end
    end
    table.sort(VCOL, function (a, b) return a[3] < b[3]; end);
    local row = nil;
    for i = 1, #VCOL do
        VMAP[i] = VCOL[i][1];
        if (VCOL[i][1] == cur) then row = i; end
    end
    for i = #VCOL + 1, #VMAP do VMAP[i] = nil; end
    return row, VMAP;
end

-- Turn the menu cursor (the game's pointing arrow) of open game windows on or off by name: CTkMenuCtrlData
-- m_EnableCursolDraw at +0x62 (sruon/Ashita4-MenuManager raw/tk_menu_ctrl_data.h, MIT; the game clears it itself while
-- a text field has focus). The window's visibility bytes above don't stop the cursor drawing. v: 0 off, 1 on.
function U.game_windows_cursor(want, v)
    if (not U.layout_ok()) then return 0; end
    local p = find('list');
    if (p == 0) then return 0; end
    local list = rd32(p + 3);
    if (list == 0) then return 0; end
    local node, n, seen = rd32(list), 0, 0;
    while (node ~= 0 and seen < 256) do
        seen = seen + 1;
        local nxt, win = rd32(node), rd32(node + 0x10);
        if (win ~= 0 and rd8(node + 0x14) == 0) then
            local res = rd32(win + 4);
            local name = (res ~= 0) and ashita.memory.read_string(res + 0x46, 16) or nil;
            if (name ~= nil and name:sub(1, 8) == 'menu    ' and want[name:sub(9, 16)]) then
                if (rd8(win + 0x62) ~= v) then ashita.memory.write_uint8(win + 0x62, v); end
                n = n + 1;
            end
        end
        if (nxt == node) then break; end
        node = nxt;
    end
    return n;
end

-- The game's help bar at the top ('helpwind', its title box 'titlewin': read in game with /meebui cmd probe, dev
-- 12-14): it shows the hidden game menu's help ('Commands: Open input window...') under a meeb menu. Hidden while any
-- meeb menu that takes a game menu's place asks (owner: 'cmd', 'equip', ...).
-- When the last one lets go the bar stays hidden for as long as it has nothing to say (dev 12-26: the bar across the top
-- after Escape out of a meeb menu; 12-18 too). The game keeps it open with its visibility bytes on all the time: with no
-- help text it only fades its art, 180 ticks after the last text and over 20 more (lenonk/vana-client
-- docs/modlog/hud.md, Top-bar fade), so giving the bytes back as the menu closed put an empty bar up. Given back
-- (help_tick) while a game window has the keys (its own menus, lists and prompts show their help as ever), while the
-- game picks a sub-target, for a content's objective text (its slot 3, same source; read in memory, not confirmed in
-- game), on unload, and at once for a command with <st...>: 8a280f3 left it hidden there, and casts from meeb Commands
-- were refused (dev 12-18).
local HELP = { ['helpwind'] = true, ['titlewin'] = true };
local help = { owners = {}, saved = nil, idle = false, shown = false, t = 0, since = 0, st = 0, f = nil };
local function help_give(ids)   -- each window's own visibility back
    for id, v in pairs(help.saved or {}) do
        if (ids == nil or ids[id]) then U.game_windows_vis({ [id] = true }, v); end
    end
end
function U.help_bar(owner, hide)
    local o = help.owners;
    if (hide) then
        do   -- each help window's own visibility, the first frame it is seen (it may open after the menu)
            local s = help.saved or {};
            local p = find('list');
            local list = (p ~= 0) and rd32(p + 3) or 0;
            local node, seen = (list ~= 0) and rd32(list) or 0, 0;
            while (node ~= 0 and seen < 256) do
                seen = seen + 1;
                local nxt, win = rd32(node), rd32(node + 0x10);
                if (win ~= 0 and rd8(node + 0x14) == 0) then
                    local res = rd32(win + 4);
                    local name = (res ~= 0) and ashita.memory.read_string(res + 0x46, 16) or nil;
                    local id = name and name:sub(9, 16);
                    if (name ~= nil and name:sub(1, 8) == 'menu    ' and HELP[id] and s[id] == nil) then s[id] = rd8(win + 0x69); end
                end
                if (nxt == node) then break; end
                node = nxt;
            end
            help.saved = s;
        end
        o[owner] = true;
        help.idle = false;
        U.game_windows_vis(HELP, 0);
        return;
    end
    if (not o[owner]) then return; end
    o[owner] = nil;
    if (next(o) ~= nil or help.saved == nil) then return; end
    if (help.unload) then help_give(); help.saved = nil; return; end
    help.idle, help.shown, help.since, help.f, help.title = true, false, os.clock(), nil, false;
    if (os.clock() - help.st < 1) then help.shown = true; help_give(); end   -- an <st> just sent closed the menu
end

-- The text slot a top bar shows (0 the command menu's, 1 the focused window's, 2 a window's own, 3 a content's
-- objective; more than 3: none), or nil. Its text object sits at the bar's owner (window +0xC) +0x20 for helpwind,
-- +0xA4 for titlewin, the slot at +0x70 of that (lenonk/vana-client docs/modlog/hud.md and items.md). Read only.
function U.help_slot(id)
    local okw, win = pcall(U.game_window_addr, id);
    if (not okw or win == nil) then return nil; end
    local own = rd32(win + 0xC);
    if (own < 0x10000 or own >= 0xFFFF0000 or rd32(own + 8) ~= win) then return nil; end
    return rd8(own + ((id == 'titlewin') and 0xA4 or 0x20) + 0x70);
end
function U.help_state()   -- for /mui cmd probe
    return ('help bar %s | text slot %s, title %s'):format((next(help.owners) ~= nil) and 'hidden by a meeb menu'
        or (help.idle and (help.shown and 'given back' or 'kept hidden')) or 'the game\'s',
        tostring(U.help_slot('helpwind')), tostring(U.help_slot('titlewin')));
end

local TITLE = { ['titlewin'] = true };
local function help_tick()
    if (not help.idle) then return; end
    local now = os.clock();
    if (now - help.t < 0.1) then return; end
    help.t = now;
    -- the game's window with the keys, seen twice running: a menu that is closing still has them for a moment, and one
    -- a meeb menu takes has its owner by then
    local f = U.focus_id();
    if (f == 'inline  ' or f == 'inline') then f = ''; end
    local game = f ~= '' and f == help.f;
    if (game) then
        local win = U.game_window_addr(f);
        game = win ~= nil and rd32(win + 0x10) ~= 0xE;
    end
    help.f = f;
    local oks, sub = pcall(function () return AshitaCore:GetMemoryManager():GetTarget():GetIsSubTargetActive(); end);
    local want = game or (oks and (tonumber(sub) or 0) ~= 0) or now - help.st < 1 or U.help_slot('helpwind') == 3;
    if (want) then
        if (not help.shown) then help.shown = true; help_give(); end
        return;
    end
    if (help.shown) then help.shown, help.since, help.title = false, now, false; end
    -- the title box has contents' own lines too (Limbus): only until the game has faded it (200 ticks)
    if (now - help.since > 4) then
        if (not help.title) then help.title = true; help_give(TITLE); end   -- once: ctimer hides it too
        U.game_windows_vis({ ['helpwind'] = true }, 0);
    else
        U.game_windows_vis(HELP, 0);
    end
end
ashita.events.register('d3d_present', 'meebui_ui_helpbar', function () if (help.idle) then pcall(help_tick); end end);
ashita.events.register('command', 'meebui_ui_helpbar_cmd', function (e)
    if (help.saved == nil or type(e.command) ~= 'string' or not e.command:lower():find('<st', 1, true)) then return; end
    help.st = os.clock();
    if (help.idle and not help.shown) then help.shown = true; pcall(help_give); end
end);
ashita.events.register('unload', 'meebui_ui_helpbar_unload', function ()
    help.unload = true;
    if (help.saved ~= nil) then pcall(help_give); end
end);

ashita.events.register('mouse', 'goomui_ui_mouse', require('modules/report').wrap('Mouse', function (e)
    if (e.message == 512) then U.mouse_x, U.mouse_y = e.x, e.y; end
end));

-- Your title, as text. Id: IPlayer:GetTitle() (Ashita v4 SDK Ashita.h). Name: Ashita's resource strings 'titles.names'
-- or 'titles' if it has them (unconfirmed; NaturalGhast/xihq tries both), else modules/titles_data.lua, Windower
-- Resources' generated titles.lua as is (BSD licence in the file; elijahbartolome/XIchecklistAshita ships the same
-- file for Ashita). With none, 'Title #id'. nil with no title (0) or no player.
function U.title_name(pl)
    if (pl == nil) then return nil; end
    local ok, id = pcall(pl.GetTitle, pl);
    if (not ok or type(id) ~= 'number' or id == 0) then return nil; end
    local rm = AshitaCore:GetResourceManager();
    for _, t in ipairs({ 'titles.names', 'titles' }) do
        local okn, n = pcall(rm.GetString, rm, t, id);
        if (okn and type(n) == 'string' and n ~= '') then return n; end
    end
    if (U.titles == nil) then
        local okt, t = pcall(require, 'modules/titles_data');
        U.titles = (okt and type(t) == 'table') and t or false;
    end
    local e = U.titles and U.titles[id];
    if (e ~= nil and type(e.en) == 'string' and e.en ~= '') then return e.en; end
    return ('Title #%d'):format(id);
end

-- A grid of stats in the look of MeebSwap's set editor Stats tab (gceditui views.DrawSummary): a blue group name
-- over its rows, `pairs` stat / value pairs to a line, every other line faintly lighter, values right-aligned.
-- rows: { name, value text, colour or nil, extra text or nil, extra colour or nil }.
local imgui, bit = require('imgui'), require('bit');
local SG_BLUE, SG_TEXT, SG_DIM = { 0.55, 0.75, 1, 1 }, { 1, 1, 1, 1 }, { 0.62, 0.62, 0.62, 1 };
function U.stat_grid(id, group, rows, pairs, minw)
    if (#rows == 0) then return 0, 0; end
    pairs = pairs or 2;
    local fs = imgui.GetFontSize();
    local function tw(t) local w = imgui.CalcTextSize(t); return (type(w) == 'table') and (w.x or w[1]) or w; end
    local nw, vw = minw or 0, 0;
    for _, r in ipairs(rows) do
        nw = math.max(nw, tw(r[1]));
        vw = math.max(vw, tw(tostring(r[2]) .. (r[4] and (' ' .. r[4]) or '')));
    end
    nw, vw = nw + fs * 0.6, vw + fs * 1.2;
    if (group ~= nil) then imgui.TextColored(SG_BLUE, group); end
    local alt = (ImGuiCol_TableRowBg ~= nil and ImGuiCol_TableRowBgAlt ~= nil);
    if (alt) then
        imgui.PushStyleColor(ImGuiCol_TableRowBg, { 0, 0, 0, 0 });
        imgui.PushStyleColor(ImGuiCol_TableRowBgAlt, { 1, 1, 1, 0.045 });
    end
    -- an outer width of its own: with none a table takes all the room there is, and in an auto-sizing window that
    -- grows the window every frame (seen in game 12-16: meeb Equipment ran off the screen)
    local cell = (imgui.GetStyle and imgui.GetStyle().CellPadding) or nil;
    local px = (type(cell) == 'table') and (cell.x or cell[1]) or 4;
    if (imgui.BeginTable(id, pairs * 2, bit.bor(ImGuiTableFlags_RowBg or 0, ImGuiTableFlags_SizingFixedFit),
            { pairs * (nw + vw + px * 4), 0 })) then
        for _ = 1, pairs do
            imgui.TableSetupColumn('n', ImGuiTableColumnFlags_WidthFixed, nw);
            imgui.TableSetupColumn('v', ImGuiTableColumnFlags_WidthFixed, vw);
        end
        for i, r in ipairs(rows) do
            if ((i - 1) % pairs == 0) then imgui.TableNextRow(); end
            local c = r[3] or SG_TEXT;
            imgui.TableNextColumn(); imgui.TextColored(c, r[1]);
            imgui.TableNextColumn();
            local v, x = tostring(r[2]), r[4] and (' ' .. r[4]) or '';
            local push = vw - fs * 0.6 - tw(v .. x);
            if (push > 0) then imgui.SetCursorPosX(imgui.GetCursorPosX() + push); end
            imgui.TextColored(c, v);
            if (x ~= '') then imgui.SameLine(0, 0); imgui.TextColored(r[5] or SG_DIM, x); end
        end
        imgui.EndTable();
    end
    if (alt) then imgui.PopStyleColor(2); end
    return pairs * (nw + vw + px * 4), nw + vw + px * 4;   -- the table's width, one pair's width
end

-- The party cursor's row (0-17) while the game's party pick is up, or nil. The pick's own memory is the game's and can
-- be gone the moment it closes: checked readable before each frame's read, as a read of freed memory unloads MeebUI
-- with no error line (one way crash report 35 could happen).
function U.party_pick()
    local rd = ashita.memory.read_uint32;
    local WP = require('modules/winprobe');
    local p = AshitaCore:GetPointerManager():Get('party');
    if (p == nil or p == 0) then return nil; end
    p = rd(p);
    if (WP.readable(p, 4, true) < 4) then return nil; end
    p = rd(p);
    if (WP.readable(p, 0x58, true) < 0x58 or rd(p + 0x54) == 0) then return nil; end
    return ashita.memory.read_uint8(p + 0x50);
end

return U;
