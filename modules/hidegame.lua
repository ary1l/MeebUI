--[[
* MeebUI: hide the game's own party list, alliance lists and target frame (Game UI page), for MeebUI's party
* list and target cursor in their place.
*
* Method of Ashita's bundled hideparty addon (atom0s): two signatures give the frames' objects; each frame, a hidden
* frame's primitive gets its two visibility bytes set to 0 (+0x69 and +0x6A of the object pointed to at +0x08 of the
* frame object). Hiding the target frame also hides the game's target arrow (checked in game), the stock target cursor
* atom0s notes losing when hideparty hides the frames.
*
* Only frames switched on here are written. One switched back off (or MeebUI unloaded) is shown once and then left
* alone, so the game and other addons keep control of it. Do not run hideparty as well: while loaded it writes
* every frame.
*
* Spell cost box: the game's info box for the highlighted spell or ability (MP cost, Next: recast), drawn by its party
* list while a magic or ability list is open. Its object slot sits 4 bytes before the target frame's (CowXIUI's
* hideparty module 'castinfo', found in game; the client's menu table names that slot 'menu    subwindo', UIBegone's
* native UI research). Written only while its primitive points back at the object and its menu name reads
* 'menu    subwindo'; switched off, the flags it had are put back if they still read 0 (hudbegone's restore).
*
* Status icons: your own buffs and debuffs the game draws. Method of statustimers' block_native.lua (Heals,
* statustimers 4.3.0202; signatures found by atom0s): three 2-byte code patches in FFXiMain.dll, made once when the
* option is switched on. Switched off (or MeebUI unloaded), each patch is undone only while it still reads as MeebUI
* wrote it. statustimers makes the same patches while loaded: the signatures are then not found and the option says so.
* The bytes MeebUI replaced are kept in config\addons\meebui\icons_patch.txt until undone, so when MeebUI stopped
* without undoing them (Ashita unloads an addon after an error), the next load finds its own patches and takes them
* back over instead of reporting the signatures missing. The file is only trusted where the patched bytes still read.
--]]

local bit = require('bit');
local M = {};

-- hideparty.lua: main party (+0x19) and target (+0x23) frames; alliance frames (+0x01, +0x07).
local SIG_MAIN = '66C78182000000????C7818C000000????????C781900000';
local SIG_ALLY = 'A1????????8B0D????????89442424A1????????33DB89';
local CAST_NAME = 'menu    subwindo';

-- block_native.lua: { signature, the 2 bytes written there (little-endian u16) }.
local ICON_PATCH = {
    { '75??8B4E0851B9',             0x9090 }, -- jnz short: nop nop
    { '7D??33C05EC20400C6',         0x9090 }, -- jge short: nop nop
    { '85C00F??????????6A0232DBE8', 0xC031 }, -- test eax, eax: xor eax, eax
};
local icons = { on = nil, at = {}, old = {} }; -- on: true patched, false signatures not found, nil not patched

local ptrs = nil   -- { party, ally1, ally2, target, castinfo }; false: a signature was not found

-- Compass: hudbegone hud.lua (SlowCircuit, atom0s; 'derived from hideparty and the hidecompass extraction') and
-- UIBegone native_ui.lua (credits Arielfy's FancyCompass): the routine that answers whether the compass shows;
-- the byte 0x24 past this signature is its 'yes' (mov al,1). It reads 1; 0 hides the compass. Put back to 1 when
-- switched off or MeebUI unloads, only while it still reads 0.
local COMPASS_SIG = '33C0668B81????????483DE3000000';
local compass = { at = nil, on = false, bad = false }; -- at: nil not looked, 0 not found; bad: found but not 1
-- Clock: the game's own /clock off | on (UIBegone memory_io.lua). Sent when the option changes, once logged in; not
-- undone on unload (dev 12-17).
local clock_sent = false;
local hidden = {}  -- frame name -> true while MeebUI keeps it hidden
local cast = { prim = 0, obj = 0, f69 = 1, f6a = 1, seen = nil }; -- seen: another menu name read at its slot

local function resolve()
    local p1 = ashita.memory.find(0, 0, SIG_MAIN, 0, 0) or 0;
    local p2 = ashita.memory.find(0, 0, SIG_ALLY, 0, 0) or 0;
    if (p1 == 0 or p2 == 0) then return false; end
    local target = ashita.memory.read_uint32(p1 + 0x23);
    return {
        party  = ashita.memory.read_uint32(p1 + 0x19),
        target = target,
        castinfo = (target ~= 0) and (target - 4) or 0,
        ally1  = ashita.memory.read_uint32(p2 + 0x01),
        ally2  = ashita.memory.read_uint32(p2 + 0x07),
    };
end

local okUI, UI = pcall(require, 'modules/ui');
local function lay_bad() return okUI and UI.layout_bad ~= nil and UI.layout_bad(); end   -- see modules/ui.lua layout_ok
local function set_visible(p, v)
    if (p == nil or p == 0 or lay_bad()) then return; end
    local o = ashita.memory.read_uint32(p);
    if (o == 0) then return; end
    o = ashita.memory.read_uint32(o + 0x08);
    if (o == 0) then return; end
    ashita.memory.write_uint8(o + 0x69, v);
    ashita.memory.write_uint8(o + 0x6A, v);
end

-- The spell cost box's primitive and object while it exists and checks out; nil otherwise.
local function cast_prim()
    local slot = ptrs and ptrs.castinfo or 0;
    if (slot == 0) then return nil; end
    local obj = ashita.memory.read_uint32(slot);
    if (obj == 0) then return nil; end
    local prim = ashita.memory.read_uint32(obj + 0x08);
    if (prim == 0 or ashita.memory.read_uint32(prim + 0x0C) ~= obj) then return nil; end
    local head = ashita.memory.read_uint32(prim + 0x04);
    if (head == 0) then return nil; end
    local name = (ashita.memory.read_string(head + 0x46, 16) or ''):gsub('%z', '');
    if (name ~= CAST_NAME) then cast.seen = name; return nil; end
    cast.seen = nil;
    return prim, obj;
end

local function hide_cast()
    local prim, obj = cast_prim();
    if (prim == nil or lay_bad()) then return; end
    local f69, f6a = ashita.memory.read_uint8(prim + 0x69), ashita.memory.read_uint8(prim + 0x6A);
    -- A new box, or the game set its flags again: those are the ones to put back.
    if (prim ~= cast.prim or obj ~= cast.obj or f69 ~= 0 or f6a ~= 0) then
        cast.prim, cast.obj, cast.f69, cast.f6a = prim, obj, f69, f6a;
    end
    ashita.memory.write_uint8(prim + 0x69, 0);
    ashita.memory.write_uint8(prim + 0x6A, 0);
end

local function show_cast()
    local prim, obj = cast_prim();
    if (prim ~= nil and prim == cast.prim and obj == cast.obj
        and ashita.memory.read_uint8(prim + 0x69) == 0 and ashita.memory.read_uint8(prim + 0x6A) == 0) then
        ashita.memory.write_uint8(prim + 0x69, cast.f69);
        ashita.memory.write_uint8(prim + 0x6A, cast.f6a);
    end
    cast.prim, cast.obj = 0, 0;
end

local function patch_file() return AshitaCore:GetInstallPath() .. 'config\\addons\\meebui\\icons_patch.txt'; end

-- the signature as it reads once patched (its first 2 bytes are the ones written)
local function patched_sig(p)
    return ('%02X%02X'):format(bit.band(p[2], 0xFF), bit.rshift(p[2], 8)) .. p[1]:sub(5);
end

-- MeebUI's own patches from an earlier load, still in place: { at, old } from icons_patch.txt, or nil
local function own_patches()
    local f = io.open(patch_file(), 'r');
    if (f == nil) then return nil; end
    local at, old = {}, {};
    for line in f:lines() do
        local a, o = line:match('^(%d+) (%d+)$');
        if (a ~= nil) then at[#at + 1], old[#old + 1] = tonumber(a), tonumber(o); end
    end
    f:close();
    if (#at ~= #ICON_PATCH) then return nil; end
    for i, p in ipairs(ICON_PATCH) do
        if ((ashita.memory.find('FFXiMain.dll', 0, patched_sig(p), 0, 0) or 0) ~= at[i]
            or ashita.memory.read_uint16(at[i]) ~= p[2]) then return nil; end
    end
    return { at = at, old = old };
end

-- Patch all three sites, or none when one is not found. True when patched (or MeebUI's patches were still there).
local function icons_hide()
    local at = {};
    for i, p in ipairs(ICON_PATCH) do
        at[i] = ashita.memory.find('FFXiMain.dll', 0, p[1], 0, 0) or 0;
        if (at[i] == 0) then
            local own = own_patches();
            if (own ~= nil) then icons.at, icons.old = own.at, own.old; return true; end
            -- All three already read as patched (an earlier MeebUI before the record above, or statustimers, left
            -- them): the icons are hidden, which is what was asked. Their old bytes are not known, so they stay
            -- hidden until the game restarts even if this is switched off.
            for _, q in ipairs(ICON_PATCH) do
                if ((ashita.memory.find('FFXiMain.dll', 0, patched_sig(q), 0, 0) or 0) == 0) then return false; end
            end
            icons.at, icons.old, icons.kept = {}, {}, true;
            return true;
        end
    end
    for i, p in ipairs(ICON_PATCH) do
        icons.old[i] = ashita.memory.read_uint16(at[i]);
        ashita.memory.write_uint16(at[i], p[2]);
    end
    icons.at = at;
    local f = io.open(patch_file(), 'w');
    if (f ~= nil) then
        for i = 1, #at do f:write(('%d %d\n'):format(at[i], icons.old[i])); end
        f:close();
    end
    return true;
end

-- Undo each patch that still reads as written here.
local function icons_show()
    for i, p in ipairs(ICON_PATCH) do
        local at = icons.at[i];
        if (at ~= nil and at ~= 0 and ashita.memory.read_uint16(at) == p[2]) then
            ashita.memory.write_uint16(at, icons.old[i]);
        end
    end
    icons.at, icons.old = {}, {};
    os.remove(patch_file());
end

-- name -> the frames it covers
local FRAMES = { party = { 'party' }, alliance = { 'ally1', 'ally2' }, target = { 'target' } };

-- A chat line, once per load, when an option that is on cannot work (meebui.lua sets M.warn = its chat say).
local warned = {};
local function warn(key, text)
    if (warned[key] or M.warn == nil) then return; end
    warned[key] = true;
    M.warn(text);
end

-- Each frame (d3d_present): cfg = the bar settings (hide_game_party / hide_game_alliance / hide_game_target /
-- hide_game_castinfo / hide_game_status).
local function compass_apply(want)
    if (want) then
        if (compass.on) then return; end
        if (compass.at == nil) then
            local p = ashita.memory.find('FFXiMain.dll', 0, COMPASS_SIG, 0, 0) or 0;
            compass.at = (p ~= 0) and (p + 0x24) or 0;
        end
        if (compass.at == 0) then return; end
        if (ashita.memory.read_uint8(compass.at) ~= 1) then compass.bad = true; return; end
        ashita.memory.write_uint8(compass.at, 0);
        compass.on, compass.bad = true, false;
    else
        if (compass.on and compass.at ~= nil and compass.at ~= 0 and ashita.memory.read_uint8(compass.at) == 0) then
            ashita.memory.write_uint8(compass.at, 1);
        end
        compass.on, compass.bad = false, false;
    end
end

local function clock_apply(want)
    want = (want == true);
    if (want == clock_sent) then return; end
    local pl = AshitaCore:GetMemoryManager():GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then return; end
    AshitaCore:GetChatManager():QueueCommand(-1, want and '/clock off' or '/clock on');
    clock_sent = want;
end

local WANT = {};
function M.apply(cfg)
    if (cfg == nil) then return; end
    -- Status icons: patched once on switching on; not found is not retried until switched off and on again.
    if (cfg.hide_game_status == true) then
        if (icons.on == nil) then
            icons.on = icons_hide();
            -- (not found: said on the Party list page, not in chat on every load)
        end
    elseif (icons.on ~= nil) then
        if (icons.on) then icons_show(); end
        icons.on = nil;
    end
    compass_apply(cfg.hide_game_compass == true);
    clock_apply(cfg.hide_game_clock);
    local want = WANT;   -- (one table: this runs every frame)
    want.party, want.alliance, want.target = cfg.hide_game_party == true, cfg.hide_game_alliance == true, cfg.hide_game_target == true;
    -- a Mog House room object targeted (a door, furniture: target index 0, the target's room callback set, dev 12-20
    -- '/meebui tinfo'): it isn't an entity, so meeb's cursor has no position for it; the game's frame and its arrow
    -- show meanwhile (dev picked this, 12-20)
    if (want.target) then
        local okr, room = pcall(function ()
            local t = AshitaCore:GetMemoryManager():GetTarget();
            return t:GetIsActive(0) ~= 0 and t:GetTargetIndex(0) == 0 and (t:GetMyroomCallback() or 0) ~= 0;
        end);
        if (okr and room) then want.target = false; end
    end
    local want_cast = cfg.hide_game_castinfo == true;
    if (ptrs == nil and (want.party or want.alliance or want.target or want_cast)) then ptrs = resolve(); end
    if (not ptrs) then
        if (ptrs == false) then
            warn('frames', "Hiding the game's party list / alliance / target / cost box does nothing in this client "
                .. '(not found). /mui > Game UI page: turn them off.');
        end
        return;
    end
    for name, frames in pairs(FRAMES) do
        if (want[name]) then
            for _, f in ipairs(frames) do set_visible(ptrs[f], 0); end
            hidden[name] = true;
        elseif (hidden[name]) then
            for _, f in ipairs(frames) do set_visible(ptrs[f], 1); end
            hidden[name] = nil;
        end
    end
    if (want_cast) then
        hide_cast();
        hidden.castinfo = true;
    elseif (hidden.castinfo) then
        show_cast();
        hidden.castinfo = nil;
    end
end

-- Compass option: true hidden here, false not found or changed by another addon, nil off / not tried.
function M.compass_state()
    if (compass.on) then return true; end
    if (compass.at == 0 or compass.bad) then return false; end
    return nil;
end

-- False when a signature was not found (this client build): the GUI says the options do nothing.
function M.available() return ptrs ~= false; end

-- The menu name found where the spell cost box should be, when it was another one (the option then does nothing).
function M.castinfo_mismatch() return cast.seen; end

-- False when the status icon signatures were not found (this client build).
function M.icons_found() return icons.on ~= false; end
-- True when the icons were already hidden by an earlier patch MeebUI cannot undo (back after a game restart).
function M.icons_kept() return icons.kept == true; end

-- /meebui menudbg: the spell cost box as read now ('none', 'other <name>', or its two flags).
function M.cast_debug()
    if (ptrs == nil) then ptrs = resolve(); end
    if (not ptrs) then return 'no signature'; end
    local prim = cast_prim();
    if (prim == nil) then return cast.seen and ('other ' .. cast.seen) or 'none'; end
    return ('box %d/%d'):format(ashita.memory.read_uint8(prim + 0x69), ashita.memory.read_uint8(prim + 0x6A));
end

-- Unload: show what MeebUI hid.
function M.restore()
    if (icons.on) then icons_show(); end
    icons.on = nil;
    pcall(compass_apply, false);
    -- the game's clock is left as it is (dev 12-17: each /clock prints the time, so a reload printed it twice); it
    -- comes back when the option is switched off, or with /clock on
    if (not ptrs) then return; end
    for name in pairs(hidden) do
        if (name == 'castinfo') then
            show_cast();
        else
            for _, f in ipairs(FRAMES[name]) do set_visible(ptrs[f], 1); end
        end
    end
    hidden = {};
end

return M;
