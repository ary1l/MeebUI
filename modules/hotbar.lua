--[[
* MeebUI: hotbars and the controller crossbar. Any number of named bars, any rows x columns, horizontal or vertical.
* What a slot holds is looked up in layers: the pet that is out (pet-aware slots), the current palette, the sub job
* (main/sub: only its own slots), the main job (all of its palettes and subjobs), then all jobs. Palettes and pet
* layers belong to the main job. A slot holds an action, a command, or a shared macro (edit the macro
* once and every slot using it follows). Icons from config/addons/meebui/icons (tHotBar-style pack), else the shipped assets/icons, or the item's own
* picture; recast drain, cost, key, press flash; greyed (never crossed out) while not usable. Any action can be
* bound, known or not: the game decides when it is sent (Imperator without the sword on).
* The action library, slot editor, icon picker and keybinds window are in modules/hbui.lua.
*
* Sources:
*   Keyboard Bind / Unbind, 4.3 signature, silent binds ...... tHotBar ashitashim.lua, display.lua (Thorny, MIT)
*   macro lines, /wait, <wait n>, <st> waits; /tb stop, interrupt mode .. tHotBar macro.lua, readme (Thorny, MIT)
*   binding scope palette > job > global ...................... tHotBar / tCrossBar readme
*   id ranges: WS 1-0x1FF, JA 0x200-0x600, spells 1-0x400 ...... tHotBar bindinggui.lua
*   default target: <t> when Targets & 0xFC, else <me> ......... tHotBar bindinggui.lua
*   icon names: abilities/<Id - 0x200>.png (SP abilities without one: 1hr.png), spells/<Index>.png,
*   weaponskills/<Id>.png ...................................... tHotBar bindinggui.lua + the user's pack wsmap.lua
*   default keys 1-0, ^, !, +, @ rows ......................... tHotBar layouts/10x5.lua
*   known: IPlayer:HasSpell(index) / HasAbility(id) ........... tHotBar state/player.lua
*   item picture from the item resource Bitmap ............... modules/mobdebuff.lua, tHotBar texturecache.lua
*   resource by name: Get*ByName(name, 0) ...................... Ashita blusets blu.lua
*   pet: IEntity:GetPetTargetIndex(own index) ................. modules/bar.lua
*   skillchain hints: target = <t> (or the <st> pick), not players / trusts' targets, as tHotBar weaponskill.lua;
*   resonance and chains: modules/mobmarks.lua + modules/scdata.lua (tHotBar state/skillchain.lua, MIT)
*   crossbar: 6 trigger combos x 8 (dpad + face), element order and diamond layout .. tCrossBar controller.lua,
*   layouts/classic.lua (Thorny, MIT); input in modules/pad.lua
*   <st> pick: the action goes to the target bar's menu panel (modules/bar.lua set_st_pending)
*   game macro bars hidden: modules/nomacro.lua; their keys taken: Ctrl / Alt 1-0 bound to nothing (Ashita binds)
*   usable now: spell job / job point / addendum / buff checks, MP cost modifiers, ninjutsu tools, ability costs
*   (flourishes, runes, Angon / Tomahawk), charges .................. tHotBar updaters/spell.lua, ability.lua (MIT)
*   status effects that block actions ............................ ffxiclopedia status effect pages; ids: Windower buffs
*   Bind: req_input_closed (4.3); before 4.3 'hb k' checks IChatManager:IsInputOpen (ChatInputOpenStatus, 0 = closed)
*   ............................................................ Ashita SDK annotations IInputManager / IChatManager
*   events / hidden interface: modules/ui.lua (Tirem's statushelpers signatures, as XIUI)
*   MeebSwap mode slots: commands / mode names ........ MeebSwap common/gcdisplay.lua BAR_CMD, BAR_TCMD, gcinclude AliasList
--]]

require('common');
local textload = require('modules/textload');
local d3d8     = require('d3d8');
local ffi      = require('ffi');
local chat     = require('chat');
local bit      = require('bit');
local imgui    = require('imgui');
local settings = require('settings');
local theme    = require('modules/theme');
local hilite = require('modules/hilite'); -- settings hover preview
local snap = require('modules/snap'); -- windows snap together while dragged; Move windows unlocks them all
local DL = theme.DL;
local W        = require('modules/widgets');
local mobmarks = require('modules/mobmarks');   -- skillchain resonance per mob (hints on weapon skills)
local SCD      = require('modules/scdata');     -- skillchain properties: weapon skills, boosted spells
local pad      = require('modules/pad');        -- controller input (crossbar)
local nomacro  = require('modules/nomacro');    -- hide the game's macro bars

local M = {};
local H = {};   -- internals shared with modules/hbui.lua

local mm = AshitaCore:GetMemoryManager();
local rm = AshitaCore:GetResourceManager();

local bar = nil;   -- modules/bar.lua (recast helpers), set by meebui.lua
local ui  = nil;   -- modules/hbui.lua, loaded after H is filled
local goomswap = require('modules/goomswap');   -- MeebSwap's modes (mode slots), when it runs here
local cui = require('modules/ui');   -- client state: event (cutscene / NPC talk), hidden interface

------------------------------------------------------------
-- STORE: config/addons/meebui/<Name>_<id>/hotbar.lua, written here (the settings lib merges defaults back in,
-- so a deleted bar or slot would come back).
------------------------------------------------------------
local PREFIX = { '', '^', '!', '+', '@' };                  -- default key rows (tHotBar 10x5)
local COLKEY = { '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=' };

-- A new bar's spot: laid out on a 1920x1080 screen, moved to this one's (modules/starter.lua fit: 1440p, 4K, ultrawide).
local starter = require('modules/starter');
-- (x: the bar ends left of the screen's centre, where your character stands; at 500 it lay over them, dev 12-25)
local function bar_spot(n) return starter.fit(402, 500 + 60 * (n - 1), 480, 200); end
local function cross_spot() return starter.fit(600, 700, 560, 240); end
local function new_bar(id, name, rows, cols, keyrows)
    local x, y = bar_spot(id);
    return { id = id, name = name, on = true, rows = rows, cols = cols, vertical = false,
        x = x, y = y, size = 44, gap = 4, scale = 1.0, keyrows = keyrows, keys = {} };
end

-- Crossbar: rows 6 (the trigger combos) x cols 8 (dpad up, right, down, left, face top, right, bottom, left).
local function new_cross(id)
    local x, y = cross_spot();
    return { id = id, name = 'Crossbar', on = true, cross = true, rows = 6, cols = 8, x = x, y = y, size = 44, gap = 4,
        scale = 1.0, device = 'xbox', dbl_tap = true, priority = true, tap = 0.4, inv_pass = true, idle = 'show',
        bind_hold = 1.0, map = {}, keys = {} };
end

local function defaults()
    return {
        locked = true, show_keys = true, show_cost = true, show_recast = true, recast_look = 'drain', recast_flash = true, show_empty = false, sc_hints = true, mb_hints = true,
        labels = 'goomui',   -- MeebUI: art + text strip; hover: art, name over the slot under the mouse; none: art only; pack: the icon's own label strip
        interrupt = false,   -- a new macro stops the ones still running
        replace_native = false,
        sub_badges = true,   -- STR / SLP / element dot on actions that share a picture
        item_sharp = true,   -- item pictures at a whole-number scale (the game's 32 px picture, not blurred)
        slot_tips = true,    -- hover a slot: its details
        pal_tag = true,      -- a bar with several palettes shows which is on and how to switch (modules/hbpal.lua)
        hide_event = true,   -- bars hidden in events (cutscenes, NPC talk) and with the interface hidden
        idle_hide = 0,       -- s with no use before the bars hide (0: never), as meebChat's Hide when idle (dev 12-20); -1: shown only
                             -- while Ctrl, Alt or a crossbar trigger is held
        next_id = 2, next_macro = 1,
        bars = { new_bar(1, 'Main', 4, 10, true) },
        binds = {},          -- binds[main][bar id] = { pal, pals = { { name, slots } }, slots (main job layer), pets = { [pet] = { slots } } }
        macros = {},         -- macros['id'] = { id, name, lines, label, icon }
    };                       -- binds.ALL[bar id] = { slots = {...} }; binds['WAR/SAM'][bar id] = { slots } (sub job layer)
end

local S = defaults();
local function locked(b)   -- Move windows (snap.lua) unlocks the bars too; Lock all locks them
    if (b ~= nil and H.moving == b.id) then return false; end   -- this one is being moved (modules/hbstart.lua)
    return (S.locked or snap.held()) and not snap.all;
end
local loaded_path = nil;
-- the file's text as MeebUI last read or wrote it: MeebSwap's app (its Hotbars view) writes this file too, and a
-- different text on disk is reloaded (M.render checks every 2 s)
local disk = { text = nil, t = 0 };
local function read_text(p)
    local f = io.open(p, 'r');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

local function file_path() return settings.settings_path() .. 'hotbar.lua'; end

local function ser(v, ind, out)
    local t = type(v);
    if (t == 'table') then
        out[#out + 1] = '{\n';
        local keys = {};
        for k in pairs(v) do keys[#keys + 1] = k; end
        table.sort(keys, function (a, b)
            local ta, tb = type(a), type(b);
            if (ta ~= tb) then return ta < tb; end
            return a < b;
        end);
        for _, k in ipairs(keys) do
            out[#out + 1] = ind .. '    ';
            out[#out + 1] = (type(k) == 'number') and ('[' .. k .. '] = ') or ('[' .. string.format('%q', k) .. '] = ');
            ser(v[k], ind .. '    ', out);
            out[#out + 1] = ',\n';
        end
        out[#out + 1] = ind .. '}';
    elseif (t == 'string') then
        out[#out + 1] = string.format('%q', v);
    elseif (t == 'number' or t == 'boolean') then
        out[#out + 1] = tostring(v);
    else
        out[#out + 1] = 'nil';
    end
end

-- Undo: the slots and macros as they were before each save that changed them (a slider or key change does not count).
local undo = { last = nil, list = {} };
local function content_text()
    local out = {};
    ser({ binds = S.binds, macros = S.macros, next_macro = S.next_macro }, '', out);
    return table.concat(out);
end

-- The steps on disk (modules/hbundo.lua), so Undo works after a reload. Called with hotbar.lua holding undo.last.
H.hbundo = require('modules/hbundo');
function H.undo_write()
    pcall(function ()
        local path = settings.settings_path() .. H.hbundo.FILE;
        if (undo.last == nil or (#undo.list == 0 and not ashita.fs.exists(path))) then return; end
        undo.keep = undo.keep or {};
        local txt = H.hbundo.write(undo.last, undo.list, undo.keep);
        if (txt == undo.disk) then return; end
        local f = io.open(path, 'w');
        if (f == nil) then return; end
        f:write(txt);
        f:close();
        undo.disk = txt;
    end);
end

-- Three-way merge of a change made outside MeebUI (MeebSwap's app) into S, field by field: base = the file as meebui
-- last read or wrote it, ours = S, theirs = the file now. A field only one side changed takes that side's value;
-- one both changed keeps MeebUI's. Tables both sides hold are merged in place (bars and stores keep their identity).
local function ser_text(v) local out = {}; ser(v, '', out); return table.concat(out); end
H.read_text, H.ser, H.ser_text = read_text, ser, ser_text;
local function merge3(base, ours, theirs)
    local tb = ser_text(base);
    if (ser_text(theirs) == tb) then return ours; end
    if (type(ours) == 'table' and type(theirs) == 'table') then
        local keys = {};
        for k in pairs(ours) do keys[k] = true; end
        for k in pairs(theirs) do keys[k] = true; end
        for k in pairs(keys) do
            ours[k] = merge3(type(base) == 'table' and base[k] or nil, ours[k], theirs[k]);
        end
        return ours;
    end
    if (ser_text(ours) == tb) then return theirs; end
    return ours;
end

local function parse_text(txt)
    local fn = (txt ~= nil and txt ~= '') and textload.string(txt) or nil;
    if (fn == nil) then return nil; end
    local ok, t = pcall(fn);
    return (ok and type(t) == 'table') and t or nil;
end
H.parse_text = parse_text;

local function save()
    -- hotbar.lua is there but did not read when loaded (cut short, a bad edit): never write defaults over it
    if (disk.broken) then
        local cur = read_text(file_path());
        if (cur ~= nil and cur ~= '') then
            if (not disk.warned) then
                disk.warned = true;
                print(chat.header(addon.name):append(chat.error('Hotbars: hotbar.lua does not read, so changes are not '
                    .. 'saved. Fix or delete it, then /addon reload meebui.')));
            end
            return;
        end
        disk.broken = false;   -- the file is gone: saving makes a new one
    end
    -- changed outside MeebUI since MeebUI read it (the app wrote it, not yet seen by the 2 s check): merged, so
    -- neither side's change is lost (a file that does not read whole is left to the check)
    local txt = read_text(file_path());
    if (txt ~= nil and disk.text ~= nil and txt ~= disk.text) then
        local theirs = parse_text(txt);
        if (theirs ~= nil) then
            S = merge3(parse_text(disk.text), S, theirs);
            print(chat.header(addon.name):append(chat.message('Hotbars changed outside the game: merged with this change.')));
        end
    end
    local now = content_text();
    local steps = (now ~= undo.last);   -- (nil after an undo: its step is gone from the list)
    if (undo.last ~= nil and steps) then
        undo.list[#undo.list + 1] = undo.last;
        if (#undo.list > 30) then table.remove(undo.list, 1); end
    end
    undo.last = now;
    local out = { '-- MeebUI hotbars (written by MeebUI; edit in game: /meebui > Hotbars)\nreturn ' };
    ser(S, '', out);
    out[#out + 1] = ';\n';
    local f = io.open(file_path(), 'w');
    if (f == nil) then return; end
    disk.text = table.concat(out);
    f:write(disk.text);
    f:close();
    if (steps) then H.undo_write(); end
    require('modules/undo').mark(); -- the settings header's "Saved ... ago"
end

-- Layouts per subjob (before the sub job layer): binds['WAR/SAM'] held a whole copy of WAR's layout (palettes,
-- pets). Now palettes and pets belong to the main job and 'WAR/SAM' keeps only the slots it changes. Each old store:
-- written whole to hotbar_subjob_backup.lua first. With the old toggle off they were not shown: dropped. On: slots
-- that differ from WAR's stay as the sub job layer, palettes not in WAR's (by name) join WAR's ('Name (SAM)' when
-- WAR has one of that name with other slots), pet slots WAR lacks join WAR's. No main job store yet: the first
-- subjob's (by name) becomes it. Returns true when something changed.
local function migrate_subjobs(t)
    local function copy(v)
        if (type(v) ~= 'table') then return v; end
        local o = {};
        for k, x in pairs(v) do o[k] = copy(x); end
        return o;
    end
    local function same(a, b) return ser_text(a) == ser_text(b); end
    local keys = {};
    for k, bs in pairs(t.binds) do
        if (type(k) == 'string' and k:find('/', 1, true) and type(bs) == 'table') then
            for _, js in pairs(bs) do
                if (type(js) == 'table' and (js.pals ~= nil or js.pets ~= nil or js.pal ~= nil)) then keys[#keys + 1] = k; break; end
            end
        end
    end
    if (#keys == 0) then
        if (t.subjob ~= nil) then t.subjob = nil; return true; end
        return false;
    end
    table.sort(keys);
    local back = {};
    for _, k in ipairs(keys) do back[k] = copy(t.binds[k]); end
    local out = { '-- MeebUI: per-subjob layouts as they were before the sub job layer (not read by MeebUI)\nreturn ' };
    ser(back, '', out);
    out[#out + 1] = ';\n';
    local f = io.open(settings.settings_path() .. 'hotbar_subjob_backup.lua', 'a');
    if (f ~= nil) then f:write(table.concat(out)); f:close(); end
    local shown = (t.subjob == true);
    for _, k in ipairs(keys) do
        local main, sub = k:match('^([^/]+)/(.+)$');
        local bs = t.binds[k];
        local nb = {};
        for id, js in pairs(bs) do
            if (type(js) == 'table' and (js.pals ~= nil or js.pets ~= nil or js.pal ~= nil)) then
                if (shown) then
                    t.binds[main] = t.binds[main] or {};
                    local m = t.binds[main][id];
                    if (type(m) ~= 'table') then
                        t.binds[main][id] = { pal = js.pal, pals = js.pals, slots = js.slots, pets = js.pets };
                    else
                        m.slots = (type(m.slots) == 'table') and m.slots or {};
                        m.pals = (type(m.pals) == 'table') and m.pals or {};
                        m.pets = (type(m.pets) == 'table') and m.pets or {};
                        local ns = {};
                        for key, v in pairs(type(js.slots) == 'table' and js.slots or {}) do
                            if (not same(v, m.slots[key])) then ns[key] = v; end
                        end
                        if (next(ns) ~= nil) then nb[id] = { slots = ns }; end
                        for _, sp in ipairs(type(js.pals) == 'table' and js.pals or {}) do
                            if (type(sp) == 'table' and type(sp.name) == 'string') then
                                local hit = nil;
                                for _, mp in ipairs(m.pals) do
                                    if (type(mp.name) == 'string' and mp.name:lower() == sp.name:lower()) then hit = mp; break; end
                                end
                                if (hit == nil) then m.pals[#m.pals + 1] = sp;
                                elseif (not same(hit.slots, sp.slots)) then
                                    local nm, dup = sp.name .. ' (' .. sub .. ')', false;
                                    for _, mp in ipairs(m.pals) do if (mp.name == nm) then dup = true; break; end end
                                    if (not dup) then sp.name = nm; m.pals[#m.pals + 1] = sp; end
                                end
                            end
                        end
                        for pet, pv in pairs(type(js.pets) == 'table' and js.pets or {}) do
                            local mp = m.pets[pet];
                            if (type(mp) ~= 'table') then m.pets[pet] = pv;
                            elseif (type(pv) == 'table' and type(pv.slots) == 'table') then
                                mp.slots = (type(mp.slots) == 'table') and mp.slots or {};
                                for key, v in pairs(pv.slots) do if (mp.slots[key] == nil) then mp.slots[key] = v; end end
                            end
                        end
                    end
                end
            elseif (type(js) == 'table') then
                nb[id] = js;   -- already a sub job layer
            end
        end
        t.binds[k] = (next(nb) ~= nil) and nb or nil;
    end
    t.subjob = nil;
    print(chat.header(addon.name):append(chat.message('Hotbars: per-subjob layouts moved to the Sub job layer (old ones '
        .. 'kept in hotbar_subjob_backup.lua).')));
    return true;
end

local function load_file()
    local p = file_path();
    loaded_path = p;
    disk.text = read_text(p);
    disk.broken, disk.warned = false, false;
    local fn = textload.file(p);
    local t = nil;
    if (fn ~= nil) then
        local ok, r = pcall(fn);
        if (ok and type(r) == 'table') then t = r; end
    end
    local d = defaults();
    if (t == nil) then
        S = d;
        undo.last, undo.list, undo.disk = content_text(), {}, nil;   -- (another character's steps are not this one's)
        disk.broken = (disk.text ~= nil and disk.text ~= '');   -- save() leaves such a file alone
        return;
    end
    for k, v in pairs(d) do if (t[k] == nil) then t[k] = v; end end
    if (type(t.bars) ~= 'table') then t.bars = d.bars; end
    if (type(t.binds) ~= 'table') then t.binds = {}; end
    if (type(t.macros) ~= 'table') then t.macros = {}; end
    for _, b in ipairs(t.bars) do if (b.size == 48) then b.size = 44; end end   -- 48 was the default for a while (size has no setting; Scale does)
    local moved = migrate_subjobs(t);
    S = t;
    undo.last, undo.list, undo.disk = content_text(), {}, nil;
    local oku, l = pcall(function () return H.hbundo.read(read_text(settings.settings_path() .. H.hbundo.FILE), undo.last); end);
    if (oku and type(l) == 'table' and not moved) then undo.list = l; end   -- steps kept from before; none: no harm
    if (moved) then save(); end
end

-- Puts back the slots and macros from before the last change; false when there is nothing to undo.
local function undo_last()
    local txt = table.remove(undo.list);
    if (txt == nil) then return false; end
    local fn = textload.string('return ' .. txt);
    if (fn == nil) then return false; end
    local ok, t = pcall(fn);
    if (not ok or type(t) ~= 'table') then return false; end
    S.binds, S.macros, S.next_macro = t.binds or {}, t.macros or {}, t.next_macro or S.next_macro;
    undo.last = nil;   -- this save is the undo itself, not a new step
    save();
    return true;
end
function H.undo() return undo_last(); end
function H.undo_count() return #undo.list; end

------------------------------------------------------------
-- KEY BINDS (Ashita keyboard binds, silent; each runs /meebui hb <bar id> <slot>)
------------------------------------------------------------
local MODS = { ['!'] = 'alt', ['^'] = 'ctrl', ['@'] = 'win', ['#'] = 'apps', ['+'] = 'shift' };
local bound = {};   -- key string -> true

local function parse_key(key)
    local m, w = {}, key;
    while (#w > 1 and MODS[w:sub(1, 1)] ~= nil) do
        m[MODS[w:sub(1, 1)]] = true;
        w = w:sub(2);
    end
    return w, m;
end

local function kb_call(on, key, cmd)
    local kb = AshitaCore:GetInputManager():GetKeyboard();
    local w, m = parse_key(key);
    local dik = kb:S2D(w);
    if (dik == nil or dik == 0) then return false; end
    local a, ap, c, s, wn = m.alt == true, m.apps == true, m.ctrl == true, m.shift == true, m.win == true;
    if ((ashita.interface_version or 0) < 4.3) then
        if (on) then kb:Bind(dik, true, a, ap, c, s, wn, cmd); else kb:Unbind(dik, true, a, ap, c, s, wn); end
    else
        if (on) then kb:Bind(dik, true, a, ap, c, s, wn, true, false, cmd); else kb:Unbind(dik, true, a, ap, c, s, wn, true, false); end
    end
    return true;
end

-- Is this key bound in Ashita by something other than MeebUI? (keybinds window)
function H.bound_elsewhere(key)
    if (key == nil or key == '' or bound[key]) then return false; end
    local kb = AshitaCore:GetInputManager():GetKeyboard();
    local w, m = parse_key(key);
    local dik = kb:S2D(w);
    if (dik == nil or dik == 0) then return false; end
    local a, ap, c, s, wn = m.alt == true, m.apps == true, m.ctrl == true, m.shift == true, m.win == true;
    local ok, r;
    if ((ashita.interface_version or 0) < 4.3) then ok, r = pcall(kb.IsBound, kb, dik, true, a, ap, c, s, wn);
    else ok, r = pcall(kb.IsBound, kb, dik, true, a, ap, c, s, wn, true, false); end
    return ok and r == true;
end

-- Slot n's key: its own (keys['n'], '' = none), else the bar's default rows when keyrows is on.
local function default_key(b, n)
    if (b.cross or not b.keyrows) then return ''; end
    local r, c = math.floor((n - 1) / b.cols) + 1, (n - 1) % b.cols + 1;
    if (PREFIX[r] == nil or COLKEY[c] == nil) then return ''; end
    return PREFIX[r] .. COLKEY[c];
end
local function slot_key(b, n)
    if (b.cross) then return ''; end
    local k = b.keys and b.keys[tostring(n)];
    if (k ~= nil) then return k; end
    return default_key(b, n);
end
M.slot_key, H.slot_key = slot_key, slot_key;

local function unbind_all()
    local kb = AshitaCore:GetInputManager():GetKeyboard();
    local silent = kb:GetSilentBinds();
    kb:SetSilentBinds(true);
    for k in pairs(bound) do pcall(kb_call, false, k); end
    kb:SetSilentBinds(silent);
    bound, H.keyed = {}, nil;
end

-- The bars whose keys are MeebUI's now: on, and an action was put on them once (any job). An empty bar's keys do
-- nothing, so they stay the game's (Ctrl / Alt 1-0: its macros). H.keyed = the answer at the last rebind (nil: keys
-- let go, a key is being picked); M.render binds again when it changes.
function H.keyed_now()
    local out = '';
    for _, b in ipairs(S.bars) do
        if (b.on and not b.cross and H.start.used(b)) then out = out .. b.id .. ' '; end
    end
    return out;
end

local function rebind()
    unbind_all();
    local kb = AshitaCore:GetInputManager():GetKeyboard();
    local silent = kb:GetSilentBinds();
    kb:SetSilentBinds(true);
    for _, b in ipairs(S.bars) do
        if (b.on and not b.cross and H.start.used(b)) then
            for n = 1, b.rows * b.cols do
                local k = slot_key(b, n);
                if (k ~= '' and not bound[k]) then
                    -- before Ashita 4.3 a bind has no 'input closed' requirement: 'hb k' skips while chat is open
                    local cmd = ((ashita.interface_version or 0) < 4.3) and '/meebui hb k %d %d' or '/meebui hb %d %d';
                    local ok, r = pcall(kb_call, true, k, cmd:fmt(b.id, n));
                    if (ok and r) then bound[k] = true; end
                end
            end
        end
    end
    -- game macros replaced: the Ctrl / Alt 1-0 keys MeebUI does not use do nothing (no native macro runs)
    if (S.replace_native) then
        for _, p in ipairs({ '^', '!' }) do
            for c = 1, 10 do
                local k = p .. COLKEY[c];
                if (not bound[k]) then
                    local ok, r = pcall(kb_call, true, k, '/meebui hb nop');
                    if (ok and r) then bound[k] = true; end
                end
            end
        end
    end
    kb:SetSilentBinds(silent);
    H.keyed = H.keyed_now();
end
H.rebind = rebind;
H.unbind_all = unbind_all;   -- key capture: MeebUI keys do not fire while a key is picked

-- Set slot n's key ('' = none; the default row key is stored as no override).
function H.set_key(b, n, k)
    b.keys = b.keys or {};
    b.keys[tostring(n)] = nil;
    if (k ~= default_key(b, n)) then b.keys[tostring(n)] = k; end
    save();
    rebind();
end

------------------------------------------------------------
-- BINDINGS: pet > palette > sub job > main job > all jobs
------------------------------------------------------------
-- per-frame state (frame = render count: the job key is read once a frame)
local F = { sid = 0, best = 0, pet = nil, hid = false, hid_t = 0, frame = 0, mb = nil, mb_left = 0, fight = false };

local function abbr(j)
    if (j == nil or j == 0) then return nil; end
    return rm:GetString('jobs.names_abbr', j) or ('JOB' .. j);
end
H.abbr = abbr;

-- storage key for the current job: the main job ('WAR'); its palettes, job layer and pet layers live there
local function ctx_key()
    if (F.ctx_f == F.frame) then return F.ctx; end
    local pl = mm:GetPlayer();
    local main = abbr(pl and pl:GetMainJob() or 0) or 'NONE';
    local sub = abbr(pl and pl:GetSubJob() or 0);
    F.ctx, F.sub, F.ctx_f = main, sub and (main .. '/' .. sub) or nil, F.frame;
    return main;
end
H.ctx_key = ctx_key;
-- the sub job layer's key: 'WAR/SAM' (nil: no subjob)
local function sub_key() ctx_key(); return F.sub; end
H.sub_key = sub_key;

local function deep_copy(t)
    if (type(t) ~= 'table') then return t; end
    local o = {};
    for k, v in pairs(t) do o[k] = deep_copy(v); end
    return o;
end
H.deep_copy = deep_copy;

-- binds[main job][bar id] = { pal, pals, slots (main job layer), pets }
local function job_store(b, ctx)
    ctx = ctx or ctx_key();
    S.binds[ctx] = S.binds[ctx] or {};
    local id = tostring(b.id);
    local js = S.binds[ctx][id];
    if (js == nil) then
        js = { pal = 1, pals = { { name = 'Base', slots = {} } } };
        S.binds[ctx][id] = js;
    end
    if (type(js.pals) ~= 'table' or #js.pals == 0) then js.pals = { { name = 'Base', slots = {} } }; end
    if (js.pal == nil or js.pals[js.pal] == nil) then js.pal = 1; end
    if (type(js.slots) ~= 'table') then js.slots = {}; end
    if (type(js.pets) ~= 'table') then js.pets = {}; end
    return js;
end
M.job_store, H.job_store = job_store, job_store;

-- binds['WAR/SAM'][bar id] = { slots } : the sub job layer, over the main job, under the palette
local function sub_store(b, sk)
    sk = sk or sub_key();
    if (sk == nil) then return nil; end
    S.binds[sk] = S.binds[sk] or {};
    local id = tostring(b.id);
    local ss = S.binds[sk][id];
    if (type(ss) ~= 'table') then ss = { slots = {} }; S.binds[sk][id] = ss; end
    if (type(ss.slots) ~= 'table') then ss.slots = {}; end
    return ss;
end
H.sub_store = sub_store;

local function all_store(b)
    S.binds.ALL = S.binds.ALL or {};
    local id = tostring(b.id);
    S.binds.ALL[id] = S.binds.ALL[id] or { slots = {} };
    return S.binds.ALL[id];
end
H.all_store = all_store;

-- the pet that is out (name), read once a frame; F.fight with it (engaged: entity status 1, LuAshitacast
-- constants.lua EntityStatus, read as status + 1)
local function read_pet()
    local pt, ent = mm:GetParty(), mm:GetEntity();
    local me = pt and pt:GetMemberTargetIndex(0) or 0;
    F.fight = false;
    if (me == 0 or ent == nil) then return nil; end
    F.fight = (ent:GetStatus(me) == 1);
    local pi = ent:GetPetTargetIndex(me) or 0;
    if (pi == 0) then return nil; end
    local n = ent:GetName(pi);
    return (n ~= nil and n ~= '') and n or nil;
end
function H.pet() return F.pet; end

-- The slots table a layer writes to: 'pet' (the pet out now), 'pal', 'sub' (main/sub), 'job' (main job), 'all'.
local function layer(b, where)
    if (where == 'all') then return all_store(b).slots; end
    if (where == 'sub') then
        local ss = sub_store(b);
        return ss and ss.slots or nil;
    end
    local js = job_store(b);
    if (where == 'job') then return js.slots; end
    if (where == 'pet') then
        if (F.pet == nil) then return nil; end
        js.pets[F.pet] = js.pets[F.pet] or { slots = {} };
        return js.pets[F.pet].slots;
    end
    return js.pals[js.pal].slots;
end
H.layer = layer;

-- A slot's raw entry and the layer it came from.
local function slot_raw(b, n)
    local key = tostring(n);
    local js = job_store(b);
    if (F.pet ~= nil and js.pets[F.pet] ~= nil) then
        local v = js.pets[F.pet].slots[key];
        if (v ~= nil) then return v, 'pet'; end
    end
    local p = js.pals[js.pal];
    local v = p and p.slots[key];
    if (v ~= nil) then return v, 'pal'; end
    local sk = sub_key();
    local sb = sk and S.binds[sk];
    local ss = sb and sb[tostring(b.id)];
    v = ss and ss.slots and ss.slots[key];
    if (v ~= nil) then return v, 'sub'; end
    v = js.slots[key];
    if (v ~= nil) then return v, 'job'; end
    v = all_store(b).slots[key];
    if (v ~= nil) then return v, 'all'; end
    return nil, nil;
end
H.slot_raw = slot_raw;

-- A shared macro reference resolves to the macro itself.
local function resolve(v)
    if (v ~= nil and v.macro ~= nil) then return S.macros[tostring(v.macro)]; end
    return v;
end
H.resolve = resolve;

-- binding (resolved), and where it came from
local function slot_binding(b, n)
    local v, where = slot_raw(b, n);
    return resolve(v), where;
end
H.slot_binding = slot_binding;

function H.clear(b, n)
    local _, where = slot_raw(b, n);
    if (where ~= nil) then layer(b, where)[tostring(n)] = nil; save(); end
end

------------------------------------------------------------
-- SHARED MACROS
------------------------------------------------------------
function H.macros() return S.macros; end

function H.macro_new(name, lines, label, icon)
    local id = S.next_macro or 1;
    S.next_macro = id + 1;
    local m = { id = id, name = name, lines = lines, label = label, icon = icon };
    S.macros[tostring(id)] = m;
    save();
    return m;
end

-- Delete a macro: slots that use it keep its commands (as their own copy).
function H.macro_delete(id)
    local m = S.macros[tostring(id)];
    if (m == nil) then return; end
    local function fix(slots)
        for k, v in pairs(slots) do
            if (type(v) == 'table' and v.macro ~= nil and tostring(v.macro) == tostring(id)) then
                slots[k] = { kind = 'cmd', name = m.name, lines = deep_copy(m.lines), label = m.label or m.name, icon = m.icon };
            end
        end
    end
    for _, bars in pairs(S.binds) do
        for _, js in pairs(bars) do
            if (type(js) == 'table') then
                if (js.slots) then fix(js.slots); end
                for _, p in ipairs(js.pals or {}) do fix(p.slots or {}); end
                for _, p in pairs(js.pets or {}) do fix(p.slots or {}); end
            end
        end
    end
    S.macros[tostring(id)] = nil;
    save();
end

-- How many slots (any job / layer) use a macro.
function H.macro_uses(id)
    local n, sid = 0, tostring(id);
    local function count(slots) for _, v in pairs(slots or {}) do if (type(v) == 'table' and tostring(v.macro) == sid) then n = n + 1; end end end
    for _, bars in pairs(S.binds) do
        for _, js in pairs(bars) do
            if (type(js) == 'table') then
                count(js.slots);
                for _, p in ipairs(js.pals or {}) do count(p.slots); end
                for _, p in pairs(js.pets or {}) do count(p.slots); end
            end
        end
    end
    return n;
end

------------------------------------------------------------
-- ICONS: textures cached by key (false = none)
------------------------------------------------------------
local tex = {};

-- Two places: the player's own set (config\addons\meebui\icons, where MeebSwap's app or a hand-extracted
-- goomui_icons.zip puts it) and the set shipped with MeebUI (assets\icons). The own set is used when it has any
-- icons; a file it lacks is read from the shipped set.
local function user_icon_dir()
    return ('%sconfig\\addons\\meebui\\icons\\'):fmt(AshitaCore:GetInstallPath());
end
local function shipped_icon_dir() return ('%s\\assets\\icons\\'):fmt(addon.path); end
local dir_pick = { t = -10, dir = nil };
local function icon_dir()
    local now = os.clock();
    if (dir_pick.dir == nil or now - dir_pick.t >= 5) then
        dir_pick.t = now;
        local got = ashita.fs.get_directory(user_icon_dir() .. 'spells', '.*\\.png');
        dir_pick.dir = (type(got) == 'table' and #got > 0) and user_icon_dir() or shipped_icon_dir();
    end
    return dir_pick.dir;
end
H.icon_dir = icon_dir;
H.shipped_icon_dir = shipped_icon_dir;

local function tex_from_file(rel)
    local e = tex[rel];
    if (e ~= nil) then return e or nil; end
    tex[rel] = false;
    local dev = d3d8.get_device();
    local file = rel:gsub('/', '\\');
    local path = icon_dir() .. file;
    if (not ashita.fs.exists(path)) then path = shipped_icon_dir() .. file; end
    if (dev == nil or not ashita.fs.exists(path)) then return nil; end
    local tp = ffi.new('IDirect3DTexture8*[1]');
    if (ffi.C.D3DXCreateTextureFromFileA(dev, path, tp) ~= ffi.C.S_OK) then return nil; end
    local t = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', tp[0]));
    -- the label strip: 96 px pack icons have it from row 67 (spells, abilities) / 71 (weapon skills, inside their
    -- border), measured over every icon of the pack; 64 px icons have none (art = whole picture)
    local ok, desc = pcall(function () local r, d = t:GetLevelDesc(0); return (r == 0) and d or nil; end);
    local w = (ok and desc ~= nil) and desc.Width or 0;
    local art = 1;
    if (w == 96) then art = (rel:sub(1, 13) == 'weaponskills/') and (71 / 96) or (67 / 96); end
    e = { tex = t, ptr = tonumber(ffi.cast('uint32_t', t)), pack = art < 1, art = art };
    tex[rel] = e;
    return e;
end
M.tex_from_file, H.tex_from_file = tex_from_file, tex_from_file; -- (M: timers.lua's recast icons)
function H.tex_drop(rel) tex[rel] = nil; end   -- icon picker: free a page's textures (slots keep theirs)

local function tex_item(id)
    local key = 'item:' .. id;
    local e = tex[key];
    if (e ~= nil) then return e or nil; end
    tex[key] = false;
    local dev = d3d8.get_device();
    local res = rm:GetItemById(id);
    if (dev == nil or res == nil or res.Bitmap == nil or (res.ImageSize or 0) <= 0) then return nil; end
    local tp = ffi.new('IDirect3DTexture8*[1]');
    if (ffi.C.D3DXCreateTextureFromFileInMemoryEx(dev, res.Bitmap, res.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
        ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, nil, nil, tp) ~= ffi.C.S_OK) then
        return nil;
    end
    local t = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', tp[0]));
    local ok, desc = pcall(function () local r, d = t:GetLevelDesc(0); return (r == 0) and d or nil; end);
    e = { tex = t, ptr = tonumber(ffi.cast('uint32_t', t)), pack = false, item = (ok and desc ~= nil) and desc.Width or 32 };
    tex[key] = e;
    return e;
end
H.tex_item = tex_item;

------------------------------------------------------------
-- ACTION INFO (per binding table, rebuilt when it changes)
------------------------------------------------------------
local info = setmetatable({}, { __mode = 'k' });
function H.forget(bd) if (bd ~= nil) then info[bd] = nil; end end

-- A command line's action: '/ja "Name" <t>', '/ma Name <t>', ... -> kind, resource.
local VERB = { ['/ja'] = 'ja', ['/jobability'] = 'ja', ['/pet'] = 'ja', ['/ma'] = 'ma', ['/magic'] = 'ma', ['/ninjutsu'] = 'ma',
    ['/song'] = 'ma', ['/ws'] = 'ws', ['/weaponskill'] = 'ws', ['/item'] = 'item' };
local RANGED = { ['/ra'] = true, ['/range'] = true, ['/shoot'] = true };   -- ranged attack: the pack's misc/ra.png

-- MeebSwap modes (optional): a slot whose line is one of MeebSwap's mode commands shows that mode's value, read from
-- MeebSwap's HUD file (modules/meebswap.lua). Commands and mode names: MeebSwap common/gcdisplay.lua BAR_CMD /
-- BAR_TCMD (the bar's pills) and common/gcinclude.lua AliasList (/mset = /lac fwd mset); /def cycles DT > MDT >
-- Aminon > off (docs/commands.md). No word: the next value (cycles) or flip (toggles).
local GS = {   -- command word, mode name in the HUD file, name, short name (the slot), toggle
    { 'wm', 'Weapons', 'Weapon mode', 'Weapon' }, { 'mset', 'MeleeSet', 'Melee mode', 'Melee' },
    { 'wsset', 'WsSet', 'WS mode', 'WS' }, { 'idleset', 'IdleSet', 'Idle mode', 'Idle' },
    { 'def', 'def', 'Defense (DT > MDT > Aminon > off)', 'Def' },
    { 'dt', 'DTset', 'DT', 'DT', true }, { 'mdt', 'MDTset', 'MDT', 'MDT', true }, { 'aminon', 'Aminon', 'Aminon', 'Aminon', true },
    { 'magset', 'MagicSet', 'Magic mode', 'Magic' }, { 'burst', 'Burst', 'Burst every nuke', 'Burst', true },
    { 'mw', 'Main', 'Main pick', 'Main' }, { 'subw', 'Sub', 'Sub pick', 'Sub' }, { 'rw', 'Range', 'Range pick', 'Range' },
    { 'ammoset', 'Ammo', 'Ammo pick', 'Ammo' }, { 'sir', 'SIR', 'SIR', 'SIR', true }, { 'th', 'TH', 'TH', 'TH', true },
    { 'kite', 'Kite', 'Kite', 'Kite', true }, { 'proc', 'PROC', 'Proc', 'Proc', true },
    { 'tankset', 'TankSet', 'Tank set', 'Tank' }, { 'weapon', 'Weapon', 'Club / Staff', 'Weapon' },
    { 'death', 'Death', 'Death set', 'Death', true }, { 'hoxne', 'Hoxne', 'Hoxne', 'Hoxne' },
    { 'pupmode', 'PupMode', 'PUP mode', 'PUP' }, { 'forcestring', 'String', 'Harp every song', 'Harp', true },
    { 'songlock', 'SongLock', 'Song lock', 'Lock', true },
};
local GS_BY = {};
for _, g in ipairs(GS) do GS_BY[g[1]] = { word = g[1], key = g[2], name = g[3], short = g[4], toggle = g[5] == true }; end
GS_BY.nukeset = GS_BY.magset;   -- /nukeset is MeebSwap's old name for /magset: a slot saved with it still shows it
H.GS = GS;
function H.gs_mode(word) return GS_BY[word]; end
-- one line: '/mset' or '/mset acc' -> the mode; anything else nil
function H.gs_has(g)   -- this character's MeebSwap has that mode now (false without MeebSwap)
    local pt = mm:GetParty();
    local v = pt and goomswap.read(pt:GetMemberName(0)) or nil;
    if (v == nil) then return false; end
    if (g.key == 'def') then return v.tog.DTset ~= nil; end
    return (g.toggle and v.tog[g.key] or v.cyc[g.key]) ~= nil;
end
local function gs_line(l)
    local w = l:match('^%s*/(%a+)%s*%a*%s*$');
    return w and GS_BY[w:lower()] or nil;
end
local function line_action(l)
    local verb, rest = l:match('^%s*(/%a+)%s+(.+)$');
    local kind = verb and VERB[verb:lower()];
    if (kind == nil) then return nil; end
    local name = rest:match('^"([^"]+)"') or rest:match('^(.-)%s+<[^>]+>%s*$') or rest:match('^(.-)%s*$');
    if (name == nil or name == '') then return nil; end
    local res;
    if (kind == 'ma') then res = rm:GetSpellByName(name, 0);
    elseif (kind == 'item') then res = rm:GetItemByName(name, 0);
    else res = rm:GetAbilityByName(name, 0); end
    if (res == nil) then return nil; end
    if (kind == 'ja' and res.Id < 0x200) then kind = 'ws'; end   -- /ja on a weapon skill id: show it as one
    return kind, res;
end

-- What a binding shows: an action's own kind + resource; a command or macro: its last action line
-- (Boost, wait, Combo shows Combo, as XIUI+ picks the main action).
local function meta(bd)
    if (bd.kind == 'ma') then return 'ma', rm:GetSpellById(bd.id or 0); end
    if (bd.kind == 'ja' or bd.kind == 'ws') then return bd.kind, rm:GetAbilityById(bd.id or 0); end
    if (bd.kind == 'item') then return 'item', rm:GetItemById(bd.id or 0); end
    local lines = bd.lines or {};
    for i = #lines, 1, -1 do
        local k, r = line_action(lines[i]);
        if (k ~= nil) then return k, r; end
        local v = lines[i]:match('^%s*(/%a+)');
        if (v ~= nil and RANGED[v:lower()]) then return 'ra', nil; end
        local g = gs_line(lines[i]);
        if (g ~= nil) then return 'gs', g; end
    end
    return 'cmd', nil;
end

local function action_icon(kind, res)
    if (kind == 'ra') then return tex_from_file('misc/ra.png') or tex_from_file('misc/command.png'); end
    if (res == nil) then return tex_from_file('misc/command.png'); end
    if (kind == 'ma') then return tex_from_file(('spells/%d.png'):fmt(res.Index)); end
    if (kind == 'ws') then return tex_from_file(('weaponskills/%d.png'):fmt(res.Id)); end
    if (kind == 'ja') then
        -- SP abilities (recast timer 0 / 254) their own picture too; 1hr.png only where the pack has none
        local t = tex_from_file(('abilities/%d.png'):fmt(res.Id - 0x200));
        if (t == nil and (res.RecastTimerId == 0 or res.RecastTimerId == 254)) then t = tex_from_file('abilities/1hr.png'); end
        return t;
    end
    if (kind == 'item') then return tex_item(res.Id); end
    return nil;
end
M.action_icon, H.action_icon = action_icon, action_icon; -- (M: timers.lua's recast icons)

local function icon_path(p)
    if (p == nil or p == '') then return nil; end
    local id = p:match('^item:(%d+)$');
    if (id ~= nil) then return tex_item(tonumber(id)); end
    return tex_from_file(p);
end
H.icon_path = icon_path;

-- Tier badge from the action's name, drawn by MeebUI (readable at any size): 'Haste II' -> 'II' (label 'Haste'),
-- 'Indi-Haste' -> 'I', 'Geo-Haste' -> 'G' (label 'Haste'). The refined icon set has no baked-in chips.
local function tier_of(name)
    if (name == nil) then return nil, name; end
    local base, t = name:match('^(.-)%s+([IVX]+)$');
    if (t ~= nil and #t <= 4) then return t, base; end
    local rest = name:match('^Indi%-(.+)$');
    if (rest ~= nil) then return 'I', rest; end
    rest = name:match('^Geo%-(.+)$');
    if (rest ~= nil) then return 'G', rest; end
    return nil, name;
end

-- Sub badge: what tells apart actions that share one picture (the refined icon set has no chips). From the name:
--   Boost- / Gain- / Absorb- / Indi- / Geo- / Teleport- / Recall-<X>: X (stats as they are, else its first 3 letters);
--   Bar<status>(ra) and <status>na: the status (SLP, PSN, PAR, BLN, SIL, PET, VIR, AMN, CRS);
--   etudes: the stat their description names.
-- Element dot: storms, carols, threnodies, helixes, spirits, maneuvers, Quick Draw shots, spikes, Bar- / En- spells and
-- runes, coloured by the element their NAME says (the resource's Element is the magic's own element: Barfire and
-- Fire Carol read Water).
local SUBPFX = { Boost = true, Gain = true, Absorb = true, Indi = true, Geo = true, Teleport = true, Recall = true };
local STATUS = { { 'sleep', 'SLP' }, { 'poison', 'PSN' }, { 'paraly', 'PAR' }, { 'blind', 'BLN' }, { 'silen', 'SIL' },
    { 'petr', 'PET' }, { 'vir', 'VIR' }, { 'amnes', 'AMN' } };
local NA = { Poisona = 'PSN', Paralyna = 'PAR', Blindna = 'BLN', Silena = 'SIL', Stona = 'PET', Viruna = 'VIR', Cursna = 'CRS' };
local EWORD = { { 'fire', 'Fire' }, { 'fira', 'Fire' }, { 'pyro', 'Fire' }, { 'blaze', 'Fire' }, { 'flame', 'Fire' },
    { 'blizz', 'Ice' }, { 'ice', 'Ice' }, { 'cryo', 'Ice' }, { 'frost', 'Ice' }, { 'hail', 'Ice' },
    { 'aero', 'Wind' }, { 'aera', 'Wind' }, { 'wind', 'Wind' }, { 'anemo', 'Wind' }, { 'air', 'Wind' },
    { 'ston', 'Earth' }, { 'earth', 'Earth' }, { 'sand', 'Earth' }, { 'geo', 'Earth' },
    { 'thund', 'Thunder' }, { 'lightning', 'Thunder' }, { 'ltng', 'Thunder' }, { 'iono', 'Thunder' }, { 'shock', 'Thunder' },
    { 'water', 'Water' }, { 'rain', 'Water' }, { 'hydro', 'Water' },
    { 'light', 'Light' }, { 'aurora', 'Light' }, { 'lumino', 'Light' },
    { 'dark', 'Dark' }, { 'void', 'Dark' }, { 'nocto', 'Dark' } };
local RUNE = { Ignis = 'Fire', Gelus = 'Ice', Flabra = 'Wind', Tellus = 'Earth', Sulpor = 'Thunder', Unda = 'Water',
    Lux = 'Light', Tenebrae = 'Dark' };
local EN = { fire = true, blizzard = true, aero = true, stone = true, thunder = true, water = true, light = true, dark = true };
local STATS = { { 'STR', 'strength' }, { 'DEX', 'dexterity' }, { 'VIT', 'vitality' }, { 'AGI', 'agility' },
    { 'INT', 'intelligence' }, { 'MND', 'mind' }, { 'CHR', 'charisma' } };
local function word_element(w)
    w = (w or ''):lower();
    for _, e in ipairs(EWORD) do if (w:sub(1, #e[1]) == e[1]) then return e[2]; end end
    return nil;
end
local el_col = {};
local function sub_of(name, res)
    if (name == nil) then return nil, nil; end
    local sub, el = nil, nil;
    local pfx, rest = name:match('^(%a+)%-(.+)$');
    if (pfx ~= nil and SUBPFX[pfx]) then
        sub = (rest:match('^%u+$') and #rest <= 4) and rest or rest:sub(1, 3):upper();
    end
    local bar = name:match('^Bar(%l.*)$');
    if (bar ~= nil) then
        for _, st in ipairs(STATUS) do if (bar:sub(1, #st[1]) == st[1]) then sub = st[2]; end end
        if (sub == nil) then el = word_element(bar); end
    end
    sub = sub or NA[name];
    if (name:find(' Etude$') and res ~= nil and res.Description ~= nil) then
        local d = res.Description[1] or '';
        for _, st in ipairs(STATS) do
            if (d:find('%f[%a]' .. st[1] .. '%f[%A]') or d:lower():find(st[2], 1, true)) then sub = st[1]; end
        end
    end
    if (el == nil) then
        local en = name:match('^En(%l+)$') or name:match('^En(%l+) II$');
        if (en ~= nil and EN[en]) then el = word_element(en);
        elseif (RUNE[name]) then el = RUNE[name];
        elseif (name:lower():find('storm') or name:find(' Carol') or name:find(' Threnody') or name:find('helix')
            or name:find(' Spirit$') or name:find(' Maneuver$') or name:find(' Shot$') or name:find(' Spikes$')) then
            el = word_element(name:match('^(%a+)'));
        end
    end
    if (el ~= nil) then
        local c = el_col[el];
        if (c == nil) then
            local rgb = theme.ELEMENT_RGB[el] or { 255, 255, 255 };
            c = theme.u32(rgb[1], rgb[2], rgb[3]);
            el_col[el] = c;
        end
        el = c;
    end
    return sub, el;
end

-- Spells that burst (owner, in game): Elemental, Dark, Divine magic, elemental ninjutsu, Blue Magic with Burst
-- Affinity (buff 165, Windower buffs), Cure I-VI (spell 1-6) on an undead target (modules/undead.lua).
-- Kind per spell, fixed: 'y' bursts, 'blu' with Burst Affinity, 'cure' on undead.
local MB_SKILL = { [32] = true, [36] = true, [37] = true };
local MB_NIN = { Katon = true, Hyoton = true, Huton = true, Doton = true, Raiton = true, Suiton = true };
local MB_CURE = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true };
local UNDEAD = require('modules/undead');
local function mb_kind(res)
    if (MB_SKILL[res.Skill]) then return 'y'; end
    if (res.Skill == 43) then return 'blu'; end
    if (res.Skill == 39 and MB_NIN[(res.Name and res.Name[1] or ''):match('^(%a+):') or '']) then return 'y'; end
    if (MB_CURE[res.Index]) then return 'cure'; end
    return nil;
end

local function get_info(bd)
    local i = info[bd];
    if (i ~= nil) then return i; end
    local kind, res = meta(bd);
    local ic = icon_path(bd.icon) or action_icon(kind, res);
    local nm = (kind ~= 'gs' and res ~= nil and res.Name ~= nil and res.Name[1]) or bd.name;
    local tier, base = tier_of(nm);
    local sub, el = nil, nil;
    if (kind == 'ma' or kind == 'ja') then sub, el = sub_of(nm, res); end
    local own = bd.label ~= nil and bd.label ~= '';
    i = { kind = kind, res = res, icon = ic or false, tier = tier, sub = sub, el = el,
        label = own and bd.label or ((tier ~= nil and base) or bd.name or '?'),
        -- the text is the player's own words (a label, a command's or macro's name): modules/hbnames.lua leaves it alone
        typed = own or (bd.kind ~= 'ma' and bd.kind ~= 'ja' and bd.kind ~= 'ws' and bd.kind ~= 'item'
            and (res == nil or (tier == nil and bd.name ~= ((kind == 'gs') and res.name or nm)))),
        t = 0, usable = true, rem = 0, full = 0, cost = '', cost_ok = true, ready = false };
    -- skillchain properties (fixed per action): weapon skills; spells with Immanence ('imm') or Chain Affinity /
    -- Azure Lore ('aff') up
    if (res ~= nil and kind == 'ws') then i.scp = SCD.ws[res.Id];
    elseif (res ~= nil and kind == 'ma') then
        local idx = res.Index;
        if (SCD.immanence[idx] ~= nil) then i.scp, i.scb = SCD.immanence[idx], 'imm';
        elseif (SCD.affinity[idx] ~= nil) then i.scp, i.scb = SCD.affinity[idx], 'aff'; end
        i.mbk = mb_kind(res);
    end
    info[bd] = i;
    return i;
end
H.get_info = get_info;

-- Item counts: one scan of the bags a second, shared by every slot (inventory + temporary + wardrobes; main bag alone).
local BAGS = { 0, 3, 8, 10, 11, 12, 13, 14, 15, 16 };
local IC = { t = -1, all = {}, main = {} };
local function item_scan(now)
    if (now - IC.t < 1.0) then return; end
    IC.t = now;
    local all, main = IC.all, IC.main;
    for k in pairs(all) do all[k] = nil; end
    for k in pairs(main) do main[k] = nil; end
    local inv = mm:GetInventory();
    if (inv == nil) then return; end
    for bi = 1, #BAGS do
        local c = BAGS[bi];
        for s = 1, (inv:GetContainerCountMax(c) or 0) do
            local it = inv:GetContainerItem(c, s);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                local id, n = it.Id, it.Count or 0;
                all[id] = (all[id] or 0) + n;
                if (c == 0) then main[id] = (main[id] or 0) + n; end
            end
        end
    end
end
local function item_count(id) item_scan(os.clock()); return IC.all[id] or 0; end

------------------------------------------------------------
-- PLAYER STATE (once per 0.2 s): buffs, jobs; what the player's status effects block.
-- Blocks (ffxiclopedia status effect pages; ids: Windower buffs resource): sleep 2 / 19, Lullaby 193, petrification 7,
-- stun 10, terror 28, charm 14 / 17 and KO (HP 0) stop every action; silence 6, mute 29, Omerta 262 stop magic;
-- amnesia 16, impairment 261 stop job abilities, weapon skills and pet commands.
------------------------------------------------------------
local PS = { t = -1, buffs = {}, main = 0, mainlv = 0, sub = 0, sublv = 0, no_all = false, no_ma = false, no_ja = false };
-- Player / party objects, fetched once per frame (render's now: one os.clock a frame): each Get is a new 31 B object
-- (MeebUI's old perf bench, in game), and refresh ran them for every slot it updated. Not kept past the frame.
local FM = { at = -1, pl = nil, pt = nil };
local function frame_mgrs(now)
    if (FM.at ~= now) then FM.at, FM.pl, FM.pt = now, mm:GetPlayer(), mm:GetParty(); end
    return FM.pl, FM.pt;
end
local function pstate(now)
    if (now - PS.t < 0.2) then return PS; end
    PS.t = now;
    local pl, pt = frame_mgrs(now);
    local b = PS.buffs;
    for k in pairs(b) do b[k] = nil; end
    if (pl ~= nil) then
        -- indexed 0 to 32, never type-checked or walked with ipairs (dev's /mui list spell 12-21: 'your buffs:' empty with
        -- Unbridled Learning up, so every buff test here failed; party.lua / ring.lua read it this way and work)
        local ok, bl = pcall(pl.GetBuffs, pl);
        if (ok and bl ~= nil) then
            for i = 0, 32 do
                local okb, id = pcall(function () return bl[i]; end);
                if (okb and type(id) == 'number' and id > 0 and id ~= 255) then b[id] = true; end
            end
        end
        PS.main, PS.mainlv, PS.sub, PS.sublv = pl:GetMainJob() or 0, pl:GetMainJobLevel() or 0, pl:GetSubJob() or 0, pl:GetSubJobLevel() or 0;
    end
    local ko = pt ~= nil and pt:GetMemberIsActive(0) == 1 and pt:GetMemberHP(0) == 0;
    PS.no_all = (ko == true) or b[2] or b[19] or b[193] or b[7] or b[10] or b[28] or b[14] or b[17] or false;
    PS.no_ma = PS.no_all or b[6] or b[29] or b[262] or false;
    PS.no_ja = PS.no_all or b[16] or b[261] or false;
    return PS;
end
H.pstate = pstate;

-- Spell on the current jobs, as tHotBar updaters/spell.lua (Thorny, MIT): LevelRequired[job + 1] (-1 = not on that
-- job) against main / sub level; a job in JobPointMask needs main job 99 and that many job points spent on it;
-- Requirements bit 2 on SCH: Addendum White 401 / Black 402 (Type 1 / 2) or Enlightenment 416; bit 3: Tabula Rasa 377;
-- bit 4: Elemental Seal 79; Unbridled spells (736-753): Unbridled Learning 485 / Wisdom 505.
-- Returns on_job (castable at these levels), buffs_ok (its needed buff is up).
local function addendum(job, req, res, ps)
    if (job == 20 and bit.band(bit.rshift(req, 2), 1) == 1) then
        return ps.buffs[416] == true or ps.buffs[(res.Type == 1) and 401 or 402] == true;
    end
    return true;
end
local function spell_jobs(res, ps)
    -- indexed, never type-checked (Thorny / atom0s blucheck do the same): Ashita may hand it over as userdata, and a
    -- type(lr) == 'table' test then let every learned spell through on any job
    local lr = res.LevelRequired;
    if (lr == nil) then return true, true; end
    local req, jpm = res.Requirements or 0, res.JobPointMask or 0;
    local main_ok, main_add, sub_ok, sub_add = false, false, false, false;
    local mr = lr[ps.main + 1];
    if (bit.band(bit.rshift(jpm, ps.main), 1) == 1) then
        local pl = mm:GetPlayer();
        local ok, spent = pcall(pl.GetJobPointsSpent, pl, ps.main);
        main_ok = ps.mainlv >= 99 and mr ~= nil and mr >= 0 and ok and (spent or 0) >= mr;   -- gifts only at 99 (tHotBar)
        main_add = true;
    elseif (mr ~= nil and mr >= 0 and ps.mainlv >= mr) then
        main_ok, main_add = true, addendum(ps.main, req, res, ps);
    end
    local sr = lr[ps.sub + 1];
    if (bit.band(bit.rshift(jpm, ps.sub), 1) == 0 and sr ~= nil and sr >= 0 and ps.sublv >= sr) then
        sub_ok, sub_add = true, addendum(ps.sub, req, res, ps);
    end
    if (not main_ok and not sub_ok) then return false, false; end
    local ok = (main_ok and main_add) or (sub_ok and sub_add);
    if (ok) then
        -- the Unbridled spells first: they carry a Requirements bit too, so the Elemental Seal / Tabula Rasa test ran
        -- for them and kept them dimmed with Unbridled Learning up (dev 12-21)
        if (res.Index ~= nil and res.Index >= 736 and res.Index <= 753) then ok = ps.buffs[485] == true or ps.buffs[505] == true;
        elseif (bit.band(bit.rshift(req, 4), 1) == 1) then ok = ps.buffs[79] == true;
        elseif (bit.band(bit.rshift(req, 3), 1) == 1) then ok = ps.buffs[377] == true; end
    end
    return true, ok;
end
function H.spell_on_job(res) return (spell_jobs(res, pstate(os.clock()))); end
-- its needed buff is up (Unbridled Learning / Wisdom, Addendum, Tabula Rasa, Elemental Seal): meeb Magic dims it else
function M.spell_buffs_ok(res) local _, ok = spell_jobs(res, pstate(os.clock())); return ok ~= false; end
-- /mui list spell <name> (dev 12-21: Unbridled spells stayed dimmed with Unbridled Learning up): what the check reads
function M.spell_probe(res)
    local ps = pstate(os.clock() + 1);   -- (fresh: past the 0.2 s cache)
    local lr = res.LevelRequired;
    local function lv(j) local ok, v = pcall(function () return lr[j + 1]; end); return ok and tostring(v) or '?'; end
    local ids = {};
    for id in pairs(ps.buffs) do ids[#ids + 1] = id; end
    table.sort(ids);
    local on, ok = spell_jobs(res, ps);
    return ('%s: Index %s Id %s Requirements 0x%X JobPointMask 0x%X | main %d lv %d needs %s | sub %d lv %d needs %s | '
        .. 'on job %s, buff ok %s | your buffs: %s'):format(tostring(res.Name and res.Name[1]), tostring(res.Index),
        tostring(res.Id), res.Requirements or 0, res.JobPointMask or 0, ps.main, ps.mainlv, lv(ps.main), ps.sub, ps.sublv,
        lv(ps.sub), tostring(on), tostring(ok), table.concat(ids, ' '));
end
-- a trust spell: the spell's magic type 8 (Trust; Windower ResourceExtractor MagicType, ISpell.Type), its skill 0
-- (no magic skill; only trusts have none), or castable by WAR at 1 (tHotBar's check: only trusts are)
function H.is_trust(res)
    if (res == nil) then return false; end
    if (res.Type == 8 or res.Skill == 0) then return true; end
    local lr = res.LevelRequired;
    return lr ~= nil and lr[2] == 1;
end

-- MP cost with the player's buffs, as tHotBar ManaCost: Manafont 47 / Manawell 229 = 0; white (Type 1): Penury 360
-- x0.5, else Light Arts 358 / Addendum: White 401 x0.9, Dark Arts 359 / Addendum: Black 402 x1.2; black (Type 2):
-- Parsimony 361 x0.5, else Dark Arts / Addendum: Black x0.9, Light Arts / Addendum: White x1.2. Rounded up.
local function mp_cost(res, ps)
    local cost = res.ManaCost or 0;
    local b = ps.buffs;
    if (cost <= 0 or b[47] or b[229]) then return 0; end
    local mod = nil;
    if (res.Type == 1) then
        if (b[360]) then mod = 0.5; elseif (b[358] or b[401]) then mod = 0.9; elseif (b[359] or b[402]) then mod = 1.2; end
    elseif (res.Type == 2) then
        if (b[361]) then mod = 0.5; elseif (b[359] or b[402]) then mod = 0.9; elseif (b[358] or b[401]) then mod = 1.2; end
    end
    return mod and math.ceil(cost * mod) or cost;
end

-- Ninjutsu tools by spell index: { its own tool, the NIN-main universal tool } (tHotBar updaters/spell.lua).
-- Counted in the main inventory only, as tHotBar.
local NIN_TOOL = {
    [318] = { 2553, 2972 }, [319] = { 2555, 2973 }, [320] = { 1161, 2971 }, [321] = { 1161, 2971 }, [322] = { 1161, 2971 },
    [323] = { 1164, 2971 }, [324] = { 1164, 2971 }, [325] = { 1164, 2971 }, [326] = { 1167, 2971 }, [327] = { 1167, 2971 },
    [328] = { 1167, 2971 }, [329] = { 1170, 2971 }, [330] = { 1170, 2971 }, [331] = { 1170, 2971 }, [332] = { 1173, 2971 },
    [333] = { 1173, 2971 }, [334] = { 1173, 2971 }, [335] = { 1176, 2971 }, [336] = { 1176, 2971 }, [337] = { 1176, 2971 },
    [338] = { 1179, 2972 }, [339] = { 1179, 2972 }, [340] = { 1179, 2972 }, [341] = { 1182, 2973 }, [342] = { 1182, 2973 },
    [343] = { 1182, 2973 }, [344] = { 1185, 2973 }, [345] = { 1185, 2973 }, [346] = { 1185, 2973 }, [347] = { 1188, 2973 },
    [348] = { 1188, 2973 }, [349] = { 1188, 2973 }, [350] = { 1191, 2973 }, [351] = { 1191, 2973 }, [352] = { 1191, 2973 },
    [353] = { 1194, 2972 }, [354] = { 1194, 2972 }, [505] = { 8803, 2972 }, [506] = { 8804, 2972 }, [507] = { 2642, 2972 },
    [508] = { 2643, 2973 }, [509] = { 2644, 2972 }, [510] = { 2970, 2972 },
};
local function inv_count(tools, nin)   -- nin: the NIN-main universal tool counts too
    item_scan(os.clock());
    local m = IC.main;
    return (m[tools[1]] or 0) + (nin and (m[tools[2]] or 0) or 0);
end

-- Ability costs, as tHotBar updaters/ability.lua: flourishes need finishing moves (buffs 381-385 = 1-5, 588 = 6),
-- rune enchantments a rune up (buffs 523-530), Angon / Tomahawk their ammo (items 18259 / 18258); else MP cost,
-- else TP cost.
local FLOURISH = { [716] = 1, [717] = 1, [718] = 1, [719] = 1, [720] = 1, [721] = 2, [776] = 1, [825] = 2, [826] = 3 };
local FMOVES = { [381] = 1, [382] = 2, [383] = 3, [384] = 4, [385] = 5, [588] = 6 };
local RUNE_JA = { [856] = true, [878] = true, [880] = true, [881] = true, [883] = true, [884] = true, [885] = true,
    [887] = true, [888] = true };
local AMMO_JA = { [682] = 18259, [662] = 18258 };
local function ja_cost(res, ps, pt)
    local need = FLOURISH[res.Id];
    if (need ~= nil) then
        local n = 0;
        for id, c in pairs(FMOVES) do if (ps.buffs[id]) then n = c; end end
        return tostring(n), n >= need;
    end
    if (RUNE_JA[res.Id]) then
        local n = 0;
        for id = 523, 530 do if (ps.buffs[id]) then n = n + 1; end end
        return tostring(n), n > 0;
    end
    if (AMMO_JA[res.Id]) then
        local n = item_count(AMMO_JA[res.Id]);
        return tostring(n), n > 0;
    end
    local mp = res.ManaCost or 0;
    if (mp > 0) then return tostring(mp), (pt and pt:GetMemberMP(0) or 0) >= mp, true; end
    local tp = res.TPCost or 0;
    if (tp > 0) then return tostring(tp), (pt and pt:GetMemberTP(0) or 0) >= tp; end
    return nil;
end

-- Usable now / recast / cost, every 0.2 s per binding.
local function refresh(bd, i, now)
    if (now - i.t < ((i.kind == 'item') and 1.0 or 0.2)) then return; end
    i.t = now;
    local pl, pt = frame_mgrs(now);
    local res = i.res;
    local ps = pstate(now);
    i.rem, i.full, i.cost, i.cost_ok, i.ready, i.charges, i.why, i.cost_mp = 0, 0, '', true, false, nil, nil, false;
    if (i.kind == 'ma' and res ~= nil) then
        local known = pl ~= nil and pl:HasSpell(res.Index);
        local on_job, buffs_ok = true, true;
        if (known) then on_job, buffs_ok = spell_jobs(res, ps); end
        local tools = NIN_TOOL[res.Index];
        if (tools ~= nil) then
            local n = inv_count(tools, ps.main == 13);
            i.cost, i.cost_ok = tostring(n), n > 0;
        else
            local mp = pt and pt:GetMemberMP(0) or 0;
            local cost = mp_cost(res, ps);
            i.cost = (cost > 0) and tostring(cost) or '';
            i.cost_ok = mp >= cost;
            i.cost_mp = true;
        end
        if (bar ~= nil) then i.rem, i.full = bar.spell_recast(res); end
        i.usable = known and on_job and buffs_ok and i.cost_ok and not ps.no_ma;
        i.why = (not known) and 'Not learned' or (not on_job) and 'Not on this job / level'
            or (not buffs_ok) and 'Needs its buff (Addendum, Tabula Rasa, Elemental Seal, Unbridled)'
            or ps.no_ma and 'Status effect blocks magic' or (not i.cost_ok) and ((tools ~= nil) and 'No tools' or 'Not enough MP') or nil;
    elseif (i.kind == 'ja' and res ~= nil) then
        local known = pl ~= nil and pl:HasAbility(res.Id);
        i.usable = known and not ps.no_ja;
        if (bar ~= nil) then
            i.rem, i.full = bar.ability_recast(res);
            -- charge abilities (Stratagems, Quick Draw, Ready): usable while a charge is left, the count in the corner
            local av, _, nxt, per = bar.ability_charges(res);   -- (2nd: max charges)
            if (av ~= nil) then
                i.charges, i.cost, i.cost_ok = av, tostring(av), av > 0;
                if (av > 0) then i.rem, i.full = 0, 0; else i.rem, i.full = nxt, per; end
            end
        end
        if (i.charges == nil) then
            local c, ok, is_mp = ja_cost(res, ps, pt);
            if (c ~= nil) then i.cost, i.cost_ok, i.cost_mp = c, ok, is_mp == true; i.usable = i.usable and ok; end
        end
        i.why = (not known) and 'Not on this job / level' or ps.no_ja and 'Status effect blocks abilities'
            or (i.charges == 0) and 'No charges' or (not i.cost_ok) and 'Cost not met (MP / TP / finishing moves / runes / ammo)' or nil;
    elseif (i.kind == 'ws' and res ~= nil) then
        local tp = pt and pt:GetMemberTP(0) or 0;
        local known = pl ~= nil and pl:HasAbility(res.Id);
        local was = i.ready_known;
        i.ready = known and tp >= 1000 and not ps.no_ja;
        i.ready_known = i.ready;
        if (i.ready and was == false) then i.ready_at = now; end   -- crossed 1000: one soft flash
        i.tp3k = known and tp >= 3000;
        i.usable = known and not ps.no_ja;
        i.ws = true;
        i.why = (not known) and 'Not known (weapon / skill)' or ps.no_ja and 'Status effect blocks weapon skills' or nil;
    elseif (i.kind == 'item' and res ~= nil) then
        local n = item_count(res.Id);
        i.cost = tostring(n);
        i.cost_ok = n > 0;
        i.usable = n > 0 and not ps.no_all;
        i.why = (n == 0) and 'None carried' or ps.no_all and 'Status effect blocks actions' or nil;
    elseif (i.kind == 'gs' and res ~= nil) then
        -- this character's MeebSwap modes (its HUD file, rewritten at least every 3 s; none without MeebSwap)
        local v = pt and goomswap.read(pt:GetMemberName(0)) or nil;
        i.usable = v ~= nil;
        i.why = (v == nil) and 'MeebSwap is not running here' or nil;
        i.gs_on, i.gs_val = false, '';
        if (v ~= nil) then
            if (res.key == 'def') then
                local d = (v.tog.DTset == 'true' and 'DT') or (v.tog.MDTset == 'true' and 'MDT') or (v.tog.Aminon == 'true' and 'Aminon') or nil;
                i.gs_val, i.gs_on = d or 'off', d ~= nil;
            elseif (res.toggle) then
                local t = v.tog[res.key];
                if (t == nil) then i.gs_val, i.usable, i.why = '-', false, 'Not on this job';
                else i.gs_on = t == 'true'; i.gs_val = i.gs_on and 'on' or 'off'; end
            else
                local c = v.cyc[res.key];
                if (c == nil) then i.gs_val, i.usable, i.why = '-', false, 'Not on this job';
                else i.gs_val, i.gs_on = c, v.cycd[res.key] ~= true; end
            end
        end
    elseif (i.kind == 'ra') then
        i.usable = not ps.no_all;
        i.why = ps.no_all and 'Status effect blocks actions' or nil;
    else
        i.usable = true;
    end
end

------------------------------------------------------------
-- MACROS (tHotBar macro.lua: lines in order, /wait n and trailing <wait n>, wait out an <st> pick).
-- Each run carries the stop count it started under; /meebui hb stop (or a new macro, interrupt mode) moves it on.
------------------------------------------------------------
local ST = { ['<st>'] = 799, ['<stpc>'] = 525, ['<stnpc>'] = 18 };  -- GetSubTargetFlags while picking
local run_gen = 0;

local function run_lines(lines, gen)
    for idx, line in ipairs(lines) do
        if (gen ~= run_gen) then return; end
        local cmd, wait = nil, nil;
        if (line:sub(1, 6) == '/wait ') then
            wait = tonumber(line:sub(7));
        else
            cmd = line;
            local a = line:find(' <wait %d*%.?%d+>$');
            if (a ~= nil) then
                wait = tonumber(line:match(' <wait (%d*%.?%d+)>$'));
                cmd = line:sub(1, a - 1);
            end
        end
        if (cmd ~= nil and cmd ~= '') then
            -- an <st...> pick: the target bar shows what it is for (the game shows nothing for a macro's pick)
            if (bar ~= nil and bar.set_st_pending ~= nil and cmd:find('<st%a*>')) then
                local k, res = line_action(cmd);
                local fl = nil;
                for tag, flags in pairs(ST) do if (cmd:find(tag, 1, true)) then fl = flags; end end
                if (res ~= nil) then bar.set_st_pending(k, (k == 'ma') and res.Index or res.Id, res.Name and res.Name[1], fl);   -- spells: Index (GetSpellById key)
                end
            end
            AshitaCore:GetChatManager():QueueCommand(-1, cmd);
            if (idx < #lines) then
                for tag, flags in pairs(ST) do
                    if (cmd:find(tag, 1, true)) then
                        local tg = mm:GetTarget();
                        local t_end = os.clock() + 3;
                        while (tg:GetSubTargetFlags() ~= flags and os.clock() < t_end and gen == run_gen) do coroutine.sleepf(1); end
                        while (tg:GetSubTargetFlags() == flags and gen == run_gen) do coroutine.sleepf(1); end
                        coroutine.sleepf(1);
                    end
                end
            end
        end
        if (idx < #lines and wait ~= nil) then
            if (wait < 0.1) then coroutine.sleepf(1);
            else
                local t_end = os.clock() + wait;   -- in steps, so a stop lands within 0.1 s
                while (os.clock() < t_end and gen == run_gen) do coroutine.sleep(math.min(0.1, t_end - os.clock())); end
            end
        end
    end
end

function M.stop() run_gen = run_gen + 1; end

local flash = {};   -- 'bar:n' -> os.clock() of the last press
-- per-slot strings the draw asks for every frame, made once: 'bar:n' (flash, tip) and the slot button's ImGui id
local SKEY, SBTN, BWIN = {}, {}, {};   -- BWIN: each bar's window id
local function slot_strs(id, n)
    local t = SKEY[id];
    if (t == nil) then t = {}; SKEY[id] = t; SBTN[id] = {}; end
    local k = t[n];
    if (k == nil) then k = id .. ':' .. n; t[n] = k; SBTN[id][n] = ('##hbs%s_%d'):fmt(tostring(id), n); end
    return k, SBTN[id][n];
end

local function run_binding(bd)
    if (bd == nil or type(bd.lines) ~= 'table' or #bd.lines == 0) then return; end
    if (S.interrupt) then run_gen = run_gen + 1; end
    local lines, gen = {}, run_gen;
    for _, l in ipairs(bd.lines) do lines[#lines + 1] = l; end
    ashita.tasks.once(function () run_lines(lines, gen); end);
end
H.run_binding = run_binding;

local function find_bar(id)
    for _, b in ipairs(S.bars) do if (b.id == id) then return b; end end
    return nil;
end
H.find_bar = find_bar;
function H.bars() return S.bars; end
function H.store() return S; end
function H.used() F.used_at = os.clock(); end   -- (Hide when idle: counts as a use)
-- Ctrl or Alt (the keyboard bars' pages) or a crossbar trigger held: brings idle bars back and shows the palette tag
function H.keys_held()
    local io = imgui.GetIO();
    return io.KeyCtrl or io.KeyAlt or (pad.mode() ~= 0);
end
-- the same, and what shows the game's own macro bar on a controller with no crossbar: L2 / R2, or its Ctrl / Alt
-- macro palette up (whatever button the player has it on)
local PALLE, pal_out, pal_t, pal_up = { ['mcr1pall'] = true, ['mcr2pall'] = true, ['mcr1long'] = true, ['mcr2long'] = true }, {}, 0, false;
function H.macro_held(now)
    if (H.keys_held() or pad.trigger_held()) then return true; end
    if (now >= pal_t) then
        pal_t = now + 0.05;
        pal_up = cui.warm() and cui.game_windows(PALLE, pal_out) > 0 or false;
    end
    return pal_up;
end
H.save = function () save(); end
-- every bar and the crossbar back to the spot a new one starts at (new_bar / new_cross), then saved
H.reset_spots = function ()
    local nb = 0;
    for _, b in ipairs(S.bars) do
        if (b.cross) then b.x, b.y = cross_spot();
        else nb = nb + 1; b.x, b.y = bar_spot(nb); end
        b.force = true;
    end
    save();
end

function M.activate(bar_id, n)
    local b = find_bar(bar_id);
    if (b == nil or not b.on) then return; end
    flash[bar_id .. ':' .. n] = os.clock();
    F.used_at = os.clock();   -- (Hide when idle: a slot used shows the bars)
    run_binding((slot_binding(b, n)));
end

------------------------------------------------------------
-- DRAW
------------------------------------------------------------
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local VS, VP = { 0, 0 }, { 0, 0 };
local p_open = { true };

local C = {
    slot   = theme.u32(14, 16, 20, 170),
    empty  = theme.u32(255, 255, 255, 18),
    dim    = theme.u32(8, 10, 12, 150),
    band   = theme.u32(8, 10, 12, 200),
    drain  = theme.u32(0, 0, 0, 150),
    cd_shade = theme.u32(0, 0, 0, 90),    -- a slot on recast: all of its art
    cd_back  = theme.u32(0, 0, 0, 170),   -- behind its time
    txt    = theme.u32(235, 238, 242),
    key    = theme.u32(200, 205, 215),
    mp     = theme.u32(110, 180, 255),
    bad    = theme.u32(255, 110, 100),
    recast = theme.u32(255, 236, 120),
    wslow  = theme.u32(8, 10, 12, 60),
    drop   = theme.u32(120, 220, 210),
    pick   = theme.u32(255, 210, 120),
    badge  = theme.u32(6, 8, 12, 225),
    badge_edge = theme.u32(255, 255, 255, 110),
};
C.bad_v4 = { 1.0, 0.43, 0.39, 1.0 };   -- C.bad for imgui text
H.C = C;
H.pal = require('modules/hbpal').init(H);   -- which palette is on, and switching it
H.palwin = require('modules/hbpalwin').init(H);   -- the Palettes window: make, rename, copy, delete, what follows what

local function rect(dl, x1, y1, x2, y2, col, r)
    V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y2;
    if (r) then DL.AddRectFilled(dl, V1, V2, col, r); else DL.AddRectFilled(dl, V1, V2, col); end
end
local function frame(dl, x1, y1, x2, y2, col, r, th)
    V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y2;
    DL.AddRect(dl, V1, V2, col, r or 0, 0, th or 1);
end

-- Clock recast: the part of the art still to wait (frac of a turn) shaded, from 12 o'clock less the time gone round
-- to 12 again, to the square's edge and corners. Two fills at most (each half a turn or less: convex, clockwise as
-- ImGui's PathFillConvex wants). PathArcTo / PathFillConvex: Ashita 4.3 (XIUI checks dl.PathClear the same way).
local PI2, CORNER = math.pi * 2, { math.pi / 4, math.pi * 3 / 4, math.pi * 5 / 4, math.pi * 7 / 4 };
local function sw_edge(cx, cy, h, a)
    local dx, dy = math.sin(a), -math.cos(a);
    local m = math.max(math.abs(dx), math.abs(dy));
    V1[1], V1[2] = cx + h * dx / m, cy + h * dy / m;
end
local function sw_fill(dl, cx, cy, h, a0, a1, col)
    DL.PathClear(dl);
    V1[1], V1[2] = cx, cy; DL.PathLineTo(dl, V1);
    sw_edge(cx, cy, h, a0); DL.PathLineTo(dl, V1);
    for k = 1, 4 do
        local c = CORNER[k];
        if (c > a0 and c < a1) then sw_edge(cx, cy, h, c); DL.PathLineTo(dl, V1); end
    end
    sw_edge(cx, cy, h, a1); DL.PathLineTo(dl, V1);
    DL.PathFillConvex(dl, col);
end
local function sweep(dl, x1, y1, x2, y2, frac, col)
    local cx, cy, h = (x1 + x2) / 2, (y1 + y2) / 2, (x2 - x1) / 2;
    local a0 = (1 - frac) * PI2;
    if (a0 < math.pi) then sw_fill(dl, cx, cy, h, a0, math.pi, col); a0 = math.pi; end
    sw_fill(dl, cx, cy, h, a0, PI2, col);
end

local function fmt_t(s)
    if (s >= 60) then
        local m = math.floor(s / 60 + 0.5);
        return (m >= 60) and ('%dh'):fmt(math.floor(m / 60)) or ('%dm'):fmt(m);
    end
    return ('%d'):fmt(math.floor(s + 0.99));
end

local KEYSHOW = { ['^'] = 'C', ['!'] = 'A', ['+'] = 'S', ['@'] = 'W', ['#'] = 'M' };
local KL = {};   -- key -> its label (asked for every slot every frame)
local function key_label(k)
    local r = KL[k];
    if (r ~= nil) then return r; end
    local w, out = k, '';
    if (k ~= '') then
        while (#w > 1 and KEYSHOW[w:sub(1, 1)] ~= nil) do out = out .. KEYSHOW[w:sub(1, 1)]; w = w:sub(2); end
        out = out .. w:upper();
    end
    KL[k] = out;
    return out;
end
H.key_label = key_label;
function M.burst_hints() return S.mb_hints ~= false; end   -- meebui.lua: keep skillchains for the burst hints

-- A slot's name: modules/hbnames.lua (whole, else a short one players know, else cut); one the player typed is only cut
H.names = require('modules/hbnames');
-- text cut to fit w px (cached per text, width and font size)
local fit_cache, fit_n = {}, 0;
local function fit(s, w)
    local key = s .. '\0' .. w .. '\0' .. imgui.GetFontSize();
    local r = fit_cache[key];
    if (r ~= nil) then return r; end
    r = '';
    if ((imgui.CalcTextSize(s) or 0) <= w) then r = s;
    else
        for n = #s - 1, 1, -1 do
            local t = s:sub(1, n);
            if ((imgui.CalcTextSize(t) or 0) <= w) then r = t; break; end
        end
    end
    fit_n = fit_n + 1;
    if (fit_n > 2000) then fit_cache, fit_n = {}, 0; end
    fit_cache[key] = r;
    return r;
end

-- a slot name's real width at px: a font this small has whole-pixel letters (10 px as wide as 9), so it is measured, not
-- worked out from the full size (dev's shot 12-24: 'Gallant' ran into 'Double-Up')
function H.name_width(s, px)
    local fs = imgui.GetFontSize();
    local fp = (px < fs) and theme.font_push(px / fs) or false;
    local w = imgui.CalcTextSize(s) or 0;
    theme.font_pop(fp);
    return w;
end
-- the px for m of text size fs; fs itself where the text can't change size (Ashita < 4.3)
function H.name_size(fs, m)
    if (H.name_shrinks == nil) then
        local p = theme.font_push(0.9);
        H.name_shrinks = (p == true);
        theme.font_pop(p);
    end
    return H.name_shrinks and math.min(fs, math.max(7, math.floor(fs * m + 0.5))) or fs;
end
function H.name_fits(s) return H.name_width(s, H.name_min) <= H.name_w; end
function H.name_mid(s) return H.name_width(s, H.name_midpx) <= H.name_w; end
function H.name_big(s) return (imgui.CalcTextSize(s) or 0) <= H.name_w; end
function H.name_cut(s)
    for k = #s, 1, -1 do local x = s:sub(1, k):gsub('%s+$', ''); if (H.name_fits(x)) then return x; end end
    return '';
end
H.name_px = {};   -- [w][fs][name] = its text size: the largest that fits
-- slot n's name centred in w px round cx, its strip's text line at y: smaller when it is wider than w
function H.slot_name(dl, b, n, i, cx, y, w, col, tier_in)
    local fs = imgui.GetFontSize();
    H.name_w, H.name_min, H.name_midpx = w, H.name_size(fs, H.names.MIN), H.name_size(fs, H.names.MID);
    local s = H.names.slot(b.id, n, i, w, fs, F.frame, tier_in, H.name_fits, H.name_cut, H.name_big, H.name_mid);
    local c = H.name_px[w];
    if (c == nil) then c = {}; H.name_px[w] = c; end
    if (c[fs] == nil) then c[fs] = {}; end
    c = c[fs];
    local px = c[s];
    if (px == nil) then
        px = fs;
        while (px > H.name_min and H.name_width(s, px) > w) do px = math.max(H.name_min, px - 1); end
        c[s] = px;
    end
    local fp = (px < fs) and theme.font_push(px / fs) or false;
    if (fp) then y = y + math.floor((fs - px) / 2 + 0.5); end
    theme.text_outlined(dl, cx - (imgui.CalcTextSize(s) or 0) / 2, y, col, s);
    theme.font_pop(fp);
end

local editing = false;   -- settings window open: empty slots shown, clicks edit

-- (3 letters each: the chip stays inside a small slot)
local SC_ABBR = { Liquefaction = 'LIQ', Induration = 'IND', Detonation = 'DET', Scission = 'SCI', Impaction = 'IMP',
    Reverberation = 'REV', Transfixion = 'TRA', Compression = 'COM', Fusion = 'FUS', Fragmentation = 'FRA',
    Gravitation = 'GRA', Distortion = 'DIS', Light = 'LGT', Darkness = 'DRK' };
-- Burst hints: skillchain -> the element ids (the game's 0-7 order) a spell bursts with, and each element's colour
local MB_EL, MB_COL = {}, {};
for name, els in pairs(mobmarks.ELEMENTS) do
    local set = {};
    for _, e in ipairs(els) do
        for id, n in ipairs(theme.ELEMENT_ORDER) do if (n == e) then set[id - 1] = true; end end
    end
    MB_EL[name] = set;
end
for id, n in ipairs(theme.ELEMENT_ORDER) do
    local rgb = theme.ELEMENT_RGB[n];
    MB_COL[id - 1] = theme.u32(rgb[1], rgb[2], rgb[3]);
end
local sc_col = {};
local function sc_colour(name)
    local c = sc_col[name];
    if (c == nil) then
        local el = mobmarks.ELEMENTS[name] and mobmarks.ELEMENTS[name][1] or 'Light';
        local rgb = theme.ELEMENT_RGB[el] or { 255, 255, 255 };
        c = theme.u32(rgb[1], rgb[2], rgb[3]);
        sc_col[name] = c;
    end
    return c;
end

local function frame_target()
    local tg = mm:GetTarget();
    if (tg == nil) then return 0; end
    local idx = tg:GetTargetIndex(tg:GetIsSubTargetActive());
    if (idx == nil or idx == 0 or (idx >= 0x400 and idx < 0x700)) then return 0; end
    local ent = mm:GetEntity();
    if (idx >= 0x700 and ent:GetTrustOwnerTargetIndex(idx) ~= 0) then return 0; end
    F.tidx = idx;
    return ent:GetServerId(idx) or 0;
end

-- dashes marching round a rect (the ant trail)
local function ant_trail(dl, x1, y1, x2, y2, col, now)
    local w, h = x2 - x1, y2 - y1;
    local per = 2 * (w + h);
    local dash, gap = 6, 4;
    local off = (now * 24) % (dash + gap);
    local function pt(d)
        d = d % per;
        if (d < w) then return x1 + d, y1; end
        d = d - w;
        if (d < h) then return x2, y1 + d; end
        d = d - h;
        if (d < w) then return x2 - d, y2; end
        return x1, y2 - (d - w);
    end
    local d = off;
    while (d < per + off) do
        local a, e = d, math.min(d + dash, per + off);
        local s = a;
        while (s < e) do
            local t = math.min(e, s + 3);
            local ax, ay = pt(s);
            local bx, by = pt(t);
            V1[1], V1[2], V2[1], V2[2] = ax, ay, bx, by;
            DL.AddLine(dl, V1, V2, col, 2);
            s = t;
        end
        d = d + dash + gap;
    end
end

-- drag state: drag = { from = 'slot', b, n, bd, scope } (shift-drag) or { from = 'lib', entry, label } (library);
-- drop = the slot under the mouse this frame
local drag, drop = nil, nil;
function H.lib_drag(entry, label) if (drag == nil) then drag = { from = 'lib', entry = entry, label = label }; end end
function H.dragging() return drag ~= nil; end

local function reveal(b)   -- empty slots drawn (also while nothing is bound at all: right-click one to bind it)
    return S.show_empty or editing or not locked(b) or drag ~= nil or F.none or (ui ~= nil and ui.library_open());
end

local SMALL = 0.8;   -- key, cost and label text: this much of the bar's font
local RECAST = 1.15; -- a slot's recast time
-- Look > Text: the slots' text sizes (% of the built-in SMALL / RECAST) and colours (Theme / Own: theme.opt_u32),
-- read once a frame (H.text_look in M.render); unset keys keep the built-in look
C.base = { txt = C.txt, key = C.key, recast = C.recast, bad = C.bad };
function H.text_look()
    local b = C.base;
    C.txt, C.key = theme.opt_u32(S, 'hb_tcol', b.txt), theme.opt_u32(S, 'hb_kcol', b.key);
    C.recast, C.bad = theme.opt_u32(S, 'hb_rcol', b.recast), theme.opt_u32(S, 'hb_wcol', b.bad);
    SMALL = 0.8 * (tonumber(S.hb_text_fs) or 100) / 100;
    RECAST = 1.15 * (tonumber(S.hb_recast_fs) or 100) / 100;
end

-- later: draw_bar writes the key labels itself, all at once
local function draw_slot(dl, b, n, x, y, sz, now, later)
    local bd = slot_binding(b, n);
    local r = theme.panel_round and math.min(theme.panel_round, sz / 4) or 4;
    if (bd == nil) then
        H.names.gone(b.id, n);
        if (reveal(b)) then
            theme.plate(dl, x, y, x + sz, y + sz, C.slot, 'hotbar');
            rect(dl, x + 3, y + 3, x + sz - 3, y + sz - 3, C.empty, r);
        end
    else
        local i = get_info(bd);
        refresh(bd, i, now);
        theme.plate(dl, x, y, x + sz, y + sz, C.slot, 'hotbar');
        local ic = i.icon or nil;
        local tint = i.usable and 0xFFFFFFFF or 0xFF7A7A7A;
        local ws_low = i.ws and i.usable and not i.ready;      -- WS under 1000 TP: slightly dimmed
        if (ws_low) then tint = 0xFFB4B4B4; end
        local pad_ = 2;
        local inner = sz - pad_ * 2;
        local goom = (S.labels ~= 'pack');
        local x1, y1, x2, y2 = x + pad_, y + pad_, x + sz - pad_, y + sz - pad_;
        if (ic ~= nil) then
            V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y2;
            if (ic.pack and goom) then
                -- MeebUI labels: the square centre of the pack's art (above its own label strip) fills the slot
                local a = ic.art;
                UV0[1], UV0[2], UV1[1], UV1[2] = (1 - a) / 2, 0, (1 + a) / 2, a;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, tint);
                UV0[1], UV0[2], UV1[1], UV1[2] = 0, 0, 1, 1;
            elseif (ic.item ~= nil and S.item_sharp ~= false and inner >= ic.item) then
                -- the game's 32 px item picture at a whole-number scale, pixel aligned (scaled by a fraction it blurs)
                local d = ic.item * math.floor(inner / ic.item);
                local ix, iy = math.floor(x + (sz - d) / 2 + 0.5), math.floor(y + (sz - d) / 2 + 0.5);
                V1[1], V1[2], V2[1], V2[2] = ix, iy, ix + d, iy + d;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, tint);
            else
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, tint);
            end
        end
        if (not i.usable) then rect(dl, x1, y1, x2, y2, C.dim, r);
        elseif (ws_low) then rect(dl, x1, y1, x2, y2, C.wslow, r); end
        -- recast: a dark fill draining downward, time left in the middle
        -- (the whole art shaded too, the time large on a dark backing: readable over any picture)
        if (S.show_recast and i.rem > 0) then
            local frac = (i.full > 0) and math.min(1, i.rem / i.full) or 1;
            rect(dl, x1, y1, x2, y2, C.cd_shade, r);
            if (S.recast_look == 'clock' and DL.PathClear) then sweep(dl, x1, y1, x2, y2, frac, C.drain);
            else rect(dl, x1, y1 + inner * (1 - frac), x2, y2, C.drain); end
            local s = fmt_t(i.rem);
            local fpr = theme.font_push(RECAST);
            local fh = imgui.GetFontSize();
            local tw = imgui.CalcTextSize(s) or 0;
            local tx, ty = x + (sz - tw) / 2, y + (sz - fh) / 2 - (goom and sz * 0.08 or 0);
            rect(dl, tx - 3, ty, tx + tw + 3, ty + fh, C.cd_back, 3);
            local tc = C.recast;
            if (i.rem < 5 and S.recast_flash ~= false) then   -- last 5 s: the time pulses (XIUI's flashCooldownUnder5)
                tc = C.recast % 0x1000000 + math.floor(255 * (0.6 + 0.4 * math.sin(now * 8))) * 0x1000000;   -- ABGR: alpha on top
            end
            theme.text_outlined(dl, tx, ty, tc, s);
            theme.font_pop(fpr);
        end
        -- small text: label strip over the bottom of the art (MeebUI text), or the name centred when there is no icon
        local fp = theme.font_push(SMALL);
        local fs = imgui.GetFontSize();
        local hover_mode = (S.labels == 'hover');
        -- On hover: no text on the art at all (name, tier and status badges) but on the slot under the mouse
        local hovered = false;
        if (hover_mode) then
            local mx, my = imgui.GetMousePos();
            hovered = (mx >= x and mx < x + sz and my >= y and my < y + sz);
        end
        -- (not while a recast runs: on small slots the badges sit over the time, which matters more then)
        local badges = ((not hover_mode) or hovered) and not (S.show_recast and i.rem > 0);
        if (ic ~= nil and hover_mode) then
            -- the full name above the slot under the mouse (foreground: not cut by the bar's window)
            if (hovered) then
                local fl = imgui.GetForegroundDrawList();
                local tw = imgui.CalcTextSize(i.label) or 0;
                local tx, ty = x + (sz - tw) / 2, y - fs - 4;
                rect(fl, tx - 4, ty - 1, tx + tw + 4, ty + fs + 1, C.band, 3);
                theme.text_outlined(fl, tx, ty, i.usable and C.txt or C.key, i.label);
            end
        elseif (i.kind == 'gs' and ic == nil) then
            -- MeebSwap mode: its name small on top, its value in the middle (lit while on / not at its load value)
            H.slot_name(dl, b, n, i, x + sz / 2, y + (S.show_keys and fs + 1 or 2), inner - 2, C.key, nil);
            theme.font_pop(fp);
            local v = fit(i.gs_val or '', inner - 2);
            local tw = imgui.CalcTextSize(v) or 0;
            local vy = y + sz - imgui.GetFontSize() - 4;
            theme.text_outlined(dl, x + (sz - tw) / 2, vy, (not i.usable) and C.key or i.gs_on and C.drop or C.txt, v);
            fp = theme.font_push(SMALL);
        elseif ((goom and S.labels ~= 'none') or ic == nil) then
            local col = i.usable and C.txt or C.key;
            local tier_in = (ic == nil) and 'always' or (not badges) and 'twin' or nil;
            if (ic ~= nil) then
                rect(dl, x1, y2 - fs - 2, x2, y2, C.band);
                H.slot_name(dl, b, n, i, x + sz / 2, y2 - fs - 1, inner, col, tier_in);
            else
                H.slot_name(dl, b, n, i, x + sz / 2, y + (sz - fs) / 2, inner, col, tier_in);
            end
        end
        -- tier badge (II, IV, I = Indi-, G = Geo-): bottom right, over the label strip when there is one
        if (i.tier ~= nil and ic ~= nil and S.labels ~= 'pack' and badges) then
            local tw = imgui.CalcTextSize(i.tier) or 0;
            local by2 = (goom and S.labels ~= 'none' and S.labels ~= 'hover') and (y2 - fs - 3) or (y2 - 1);
            local bx2 = x2 - 1;
            rect(dl, bx2 - tw - 6, by2 - fs - 2, bx2, by2, C.badge, 3);
            frame(dl, bx2 - tw - 6, by2 - fs - 2, bx2, by2, C.badge_edge, 3, 1);
            theme.text_outlined(dl, bx2 - tw - 3, by2 - fs - 1, C.txt, i.tier);
        end
        -- sub badge (STR, SLP, ...) and element dot: bottom left, level with the tier badge
        if (ic ~= nil and S.sub_badges ~= false and S.labels ~= 'pack' and badges and (i.sub ~= nil or i.el ~= nil)) then
            local by2 = (goom and S.labels ~= 'none' and S.labels ~= 'hover') and (y2 - fs - 3) or (y2 - 1);
            local bx1 = x1 + 1;
            if (i.sub ~= nil) then
                local tw = imgui.CalcTextSize(i.sub) or 0;
                rect(dl, bx1, by2 - fs - 2, bx1 + tw + 6, by2, C.badge, 3);
                frame(dl, bx1, by2 - fs - 2, bx1 + tw + 6, by2, C.badge_edge, 3, 1);
                theme.text_outlined(dl, bx1 + 3, by2 - fs - 1, C.txt, i.sub);
                bx1 = bx1 + tw + 8;
            end
            if (i.el ~= nil) then
                local rr = math.max(3, fs * 0.32);
                V1[1], V1[2] = bx1 + rr + 1, by2 - rr - 2;
                DL.AddCircleFilled(dl, V1, rr + 1, 0xFF000000, 12);
                DL.AddCircleFilled(dl, V1, rr, i.el, 12);
            end
        end
        -- cost (MP / item count): top right
        if ((S.show_cost or i.charges ~= nil) and i.cost ~= '') then
            local tw = imgui.CalcTextSize(i.cost) or 0;
            theme.text_outlined(dl, x2 - tw - 1, y + 1, (not i.cost_ok) and C.bad or i.cost_mp and C.mp or C.txt, i.cost);
        end
        theme.font_pop(fp);
        -- weapon skill: a soft flash when TP crosses 1000, a gold line on top at 3000
        if (i.ws) then
            if (i.ready_at ~= nil) then
                local a = 1 - (now - i.ready_at) / 0.5;
                if (a > 0) then rect(dl, x, y, x + sz, y + sz, theme.scale_alpha(0xFFFFFFFF, a * 0.35), r);
                else i.ready_at = nil; end
            end
            if (i.tp3k) then rect(dl, x + 3, y + 1, x + sz - 3, y + 3, theme.U.TP_MAX, 1); end
        end
        -- skillchain hint (weapon skills; spells while their Immanence 470 / Chain Affinity 164 / Azure Lore 163 is
        -- up): result chip (top right), window drain (bottom), ant trail on the best one
        local scb = i.scb;
        if (i.scp ~= nil and F.sid ~= 0 and S.sc_hints ~= false and (scb == nil
            or (scb == 'imm' and PS.buffs[470]) or (scb == 'aff' and (PS.buffs[164] or PS.buffs[163])))) then
            local scn, lv, wait, left = mobmarks.chain_props(F.sid, i.scp);
            if (scn ~= nil) then
                local col = sc_colour(scn);
                local a = (wait > 0) and 0.45 or 1;
                -- the chip in the small font, top right; a slot too small for it gets a corner dot instead
                local t = (SC_ABBR[scn] or scn) .. ((lv >= 4) and '+' or '');
                local fpc = theme.font_push(SMALL);
                local tw, fs = imgui.CalcTextSize(t) or 0, imgui.GetFontSize();
                local cx2 = x + sz - 2;
                if (tw + 6 <= sz - 4) then
                    rect(dl, cx2 - tw - 4, y + 2, cx2, y + 2 + fs, theme.scale_alpha(col, a * 0.9), 3);
                    V1[1], V1[2] = cx2 - tw - 2, y + 2;
                    DL.AddText(dl, V1, theme.scale_alpha(0xFF101010, a), t);
                else
                    local rr = math.max(3, fs * 0.35);
                    V1[1], V1[2] = cx2 - rr - 1, y + rr + 3;
                    DL.AddCircleFilled(dl, V1, rr + 1, theme.scale_alpha(0xFF000000, a), 12);
                    DL.AddCircleFilled(dl, V1, rr, theme.scale_alpha(col, a), 12);
                end
                theme.font_pop(fpc);
                local frac = (wait > 0) and 1 or math.min(1, left / 6.3);
                rect(dl, x + 2, y + sz - 4, x + 2 + (sz - 4) * frac, y + sz - 1, theme.scale_alpha(col, a));
                local go = (scb == nil) and i.ready or (scb ~= nil and i.usable and i.rem <= 0);
                if (wait <= 0 and go and lv >= F.best) then ant_trail(dl, x, y, x + sz, y + sz, col, now); end
            end
        end
        -- burst hint: a skillchain on your target whose elements include this nuke's, and it can be cast now: a
        -- pulsing border in the element's colour, the window draining along the bottom
        local res = i.res;
        local mk = i.mbk;
        if (mk ~= nil and F.mb ~= nil and F.mb[res.Element] and i.usable and (i.rem or 0) <= 0
            and (mk == 'y' or (mk == 'blu' and PS.buffs[165]) or (mk == 'cure' and F.undead))) then
            local col = MB_COL[res.Element];
            frame(dl, x + 1, y + 1, x + sz - 1, y + sz - 1, theme.scale_alpha(col, 0.65 + 0.35 * math.sin(now * 8)), r, 2);
            rect(dl, x + 2, y + sz - 4, x + 2 + (sz - 4) * math.min(1, F.mb_left / mobmarks.WINDOW), y + sz - 1, col);
        end
    end
    if (S.show_keys and not later) then
        local k = key_label(slot_key(b, n));
        if (k ~= '') then
            local fp = theme.font_push(SMALL);
            theme.text_outlined(dl, x + 3, y + 1, C.key, k);
            theme.font_pop(fp);
        end
    end
    local sk = slot_strs(b.id, n);
    local ft = flash[sk];
    if (ft ~= nil) then
        local a = 1 - (now - ft) / 0.25;
        if (a > 0) then rect(dl, x, y, x + sz, y + sz, theme.scale_alpha(0xFFFFFFFF, a * 0.45), r);
        else flash[sk] = nil; end
    end
    -- the action library's target slot
    if (ui ~= nil) then
        local tb, tn = ui.target();
        if (tb == b and tn == n) then frame(dl, x - 1, y - 1, x + sz + 1, y + sz + 1, C.pick, 4, 2); end
    end
end

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoSavedSettings);
local WPAD = { 4, 4 };
local moved = {};
local menu = nil;   -- { b, n } of the slot whose right-click menu is open

-- move / swap a slot's entry onto another slot, in the layer it came from
local function move_slot(d, t)
    local from, to = layer(d.b, d.scope), layer(t.b, d.scope);
    if (from == nil or to == nil) then return; end
    local fk, tk = tostring(d.n), tostring(t.n);
    local mine, theirs = from[fk], to[tk];
    if (mine == nil) then return; end
    if (imgui.GetIO().KeyCtrl) then to[tk] = deep_copy(mine);   -- ctrl held at the drop: copy
    else to[tk], from[fk] = mine, theirs; end
    save();
end

local bar_rect = {};   -- bar id -> { x1, y1, x2, y2, frame } of its window (this frame's count) (drag off a bar = clear)
-- dropped away from every bar: the slot is cleared (its layer)
local function off_bars(mx, my)
    for _, r in pairs(bar_rect) do
        if (r[5] == F.frame and mx >= r[1] and mx < r[3] and my >= r[2] and my < r[4]) then return false; end
    end
    return true;
end

local tip = { key = nil, t = 0, seen = false };   -- the hovered slot and since when (tooltip delay)
local function slot_input(dl, b, n, x, y, sz)
    -- left click: fires (bars locked), picks the library's target (library open) or edits (settings open);
    -- right click: the slot menu. Unlocked: no buttons, so a drag anywhere moves the bar.
    if (locked(b)) then
        VP[1], VP[2] = x, y;
        imgui.SetCursorScreenPos(VP);
        VS[1], VS[2] = sz, sz;
        local sk, sid = slot_strs(b.id, n);
        if (imgui.InvisibleButton(sid, VS)) then
            if (drag ~= nil) then
                -- released on its own slot: a cancelled move, not a click
            elseif (ui.library_open()) then ui.set_target(b, n);
            elseif (editing) then ui.open_editor(b, n);
            else M.activate(b.id, n); end
        end
        if (imgui.IsItemHovered() and imgui.IsMouseClicked(1)) then
            menu = { b = b, n = n };
            imgui.OpenPopup('##hbslotmenu');
        end
        -- details after a short hover (Slot details on)
        if (S.slot_tips ~= false and drag == nil and imgui.IsItemHovered() and not imgui.IsMouseDown(0)) then
            local key = sk;
            if (tip.key ~= key) then tip.key, tip.t = key, os.clock(); end
            tip.seen = true;
            local bd = slot_binding(b, n);
            if (bd ~= nil and os.clock() - tip.t >= 0.4) then ui.slot_tooltip(b, n, bd, get_info(bd)); end
        end
        -- drag a bound slot: move / swap it (any bar). Shift + drag any time; a plain drag while MeebUI's settings
        -- or the library are open (in play a plain click-and-slide is a press, not a move)
        if (drag == nil and imgui.IsItemActive() and imgui.IsMouseDragging(0)
            and (imgui.GetIO().KeyShift or editing or ui.library_open())) then
            local raw, scope = slot_raw(b, n);
            if (raw ~= nil) then drag = { from = 'slot', b = b, n = n, bd = resolve(raw), scope = scope }; end
        end
    end
    if (drag ~= nil) then
        local mx, my = imgui.GetMousePos();
        if (mx >= x and mx < x + sz and my >= y and my < y + sz) then
            drop = { b = b, n = n };
            frame(dl, x, y, x + sz, y + sz, C.drop, 4, 2);
        end
        if (drag.from == 'slot' and drag.b == b and drag.n == n) then rect(dl, x, y, x + sz, y + sz, 0x99000000, 4); end
    end
end

local function slot_menu()
    if (menu == nil) then return; end
    local nc, nv = W.style_push();
    if (imgui.BeginPopup('##hbslotmenu')) then
        local b, n = menu.b, menu.n;
        local raw, where = slot_raw(b, n);
        imgui.TextDisabled(ui.slot_title(b, n));
        if (imgui.MenuItem('Bind...')) then ui.open_library(b, n); end
        if (not b.cross and imgui.MenuItem('Set key...')) then ui.capture_key(b, n); end
        if (raw ~= nil and imgui.MenuItem(('Clear (%s)'):fmt(ui.layer_name(where)))) then H.clear(b, n); end
        if (raw ~= nil) then H.palwin.slot_menu(b, n, where); end
        if (raw ~= nil and imgui.MenuItem('Test (run it)')) then run_binding((slot_binding(b, n))); end
        if (#undo.list > 0 and imgui.MenuItem(('Undo last change (%d)'):fmt(#undo.list))) then undo_last(); end
        H.pal.menu(b);
        H.start.menu(b);
        imgui.Separator();
        imgui.TextDisabled('Move: Shift + drag onto another slot');
        imgui.TextDisabled('(a plain drag while /meebui is open)');
        imgui.EndPopup();
    end
    W.style_pop(nc, nv);
end

local BSNAP = { };   -- bar id -> its snap id
-- window placement shared by bars and the crossbar; returns open, font pushed
local function bar_begin(b)
    local flags = FLAGS;
    if (locked(b)) then flags = bit.bor(flags, ImGuiWindowFlags_NoMove); end
    if (b.force or not moved[b.id]) then
        V1[1], V1[2] = b.x, b.y;
        imgui.SetNextWindowPos(V1, ImGuiCond_Always);
        b.force = nil;
    end
    if (BSNAP[b.id] == nil) then BSNAP[b.id] = 'hb_' .. b.id; end
    snap.gone(BSNAP[b.id], false);   -- shown
    snap.pre(BSNAP[b.id], true);   -- while dragged: where it snaps; attached: on that edge
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, WPAD);
    p_open[1] = true;
    local wid = BWIN[b.id];
    if (wid == nil) then wid = '##meebui_hb_' .. b.id; BWIN[b.id] = wid; end
    local open = imgui.Begin(wid, p_open, flags);
    if (open and hilite.want('hotbar')) then hilite.add_window(); end
    local fp = false;
    if (open) then fp = theme.font_push(tonumber(b.scale) or 1.0); end
    return open, fp;
end


local function bar_end(b, open, fp)
    if (open) then
        snap.post(BSNAP[b.id], not locked(b));
        local rx, ry = imgui.GetWindowPos();
        local rw, rh = imgui.GetWindowSize();
        local br = bar_rect[b.id];
        if (br == nil) then br = {}; bar_rect[b.id] = br; end
        br[1], br[2], br[3], br[4], br[5] = rx, ry, rx + rw, ry + rh, F.frame;
        if (not locked(b)) then
            -- moved by dragging the window: keep it, save on release
            local wx, wy = imgui.GetWindowPos();
            local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
            if (nx ~= b.x or ny ~= b.y) then b.x, b.y = nx, ny; moved[b.id] = 'drag'; end
            if (moved[b.id] == 'drag' and imgui.IsMouseReleased(0)) then moved[b.id] = true; save(); end
            if (H.moving ~= b.id) then theme.text_outlined(imgui.GetWindowDrawList(), wx + 2, wy - imgui.GetFontSize() - 2, C.key, b.name .. '  - drag'); end
        end
        if (not moved[b.id]) then moved[b.id] = true; end
        slot_menu();
    end
    theme.font_pop(fp);
    imgui.End();
    imgui.PopStyleVar(1);
end

local function first_bar()
    for _, b in ipairs(S.bars) do if (b.on and not b.cross) then return b; end end
    return nil;
end
local function draw_bar(b, now)
    -- out of combat (b.calm): shown, dimmed or hidden; shown while editing, unlocked, dragging or binding
    local calm = (not F.fight) and b.calm or nil;
    if (calm == 'hide' and locked(b) and not editing and drag == nil and not ui.library_open()) then
        snap.gone(BSNAP[b.id], true);   -- (what sits on it drops into its room)
        return;
    end
    local sc = tonumber(b.scale) or 1.0;
    local sz, gap = theme.px((b.size or 44) * sc), theme.px((b.gap or 4) * sc);
    local nr, nc = b.rows, b.cols;
    if (b.vertical) then nr, nc = b.cols, b.rows; end
    local w, h = nc * sz + (nc - 1) * gap, nr * sz + (nr - 1) * gap;
    local open, fp = bar_begin(b);
    if (open) then
        local dl = imgui.GetWindowDrawList();
        local x0, y0 = imgui.GetCursorScreenPos();
        VS[1], VS[2] = w, h;
        imgui.Dummy(VS);
        -- A slot the mouse isn't on takes no input, unless something is dragged or held down (a slot let go of elsewhere):
        -- no button made for it (40 slots: 200 calls a frame). The key labels share one font push.
        local mx, my = imgui.GetMousePos();
        local all = drag ~= nil or imgui.IsAnyItemActive();
        for n = 1, b.rows * b.cols do
            local r, c = math.floor((n - 1) / b.cols), (n - 1) % b.cols;
            if (b.vertical) then r, c = c, r; end
            local x, y = x0 + c * (sz + gap), y0 + r * (sz + gap);
            draw_slot(dl, b, n, x, y, sz, now, true);
            if (all or (mx >= x - 1 and mx <= x + sz + 1 and my >= y - 1 and my <= y + sz + 1)) then slot_input(dl, b, n, x, y, sz); end
        end
        if (S.show_keys) then
            local fpk = theme.font_push(SMALL);
            for n = 1, b.rows * b.cols do
                local k = key_label(slot_key(b, n));
                if (k ~= '') then
                    local r, c = math.floor((n - 1) / b.cols), (n - 1) % b.cols;
                    if (b.vertical) then r, c = c, r; end
                    theme.text_outlined(dl, x0 + c * (sz + gap) + 3, y0 + r * (sz + gap) + 1, C.key, k);
                end
            end
            theme.font_pop(fpk);
        end
        if (calm == 'faint') then rect(dl, x0 - 1, y0 - 1, x0 + w + 1, y0 + h + 1, 0x99000000, 4); end
        F.hint_until = F.hint_until or (now + 20);
        if (F.none and now < F.hint_until and b == first_bar() and not H.start.busy()) then
            local fl = imgui.GetForegroundDrawList();
            local t = 'Right-click a slot: put an action on it, move this bar or turn it off.';
            local fs = imgui.GetFontSize();
            local tw = imgui.CalcTextSize(t) or 0;
            if (snap.behind(fl, x0 - 2, y0 - fs - 8, x0 + tw + 6, y0 - 3)) then   -- (not over the settings)
                rect(fl, x0 - 2, y0 - fs - 8, x0 + tw + 6, y0 - 3, C.band, 3);
                theme.text_outlined(fl, x0 + 2, y0 - fs - 6, C.pick, t);
                snap.behind_end(fl);
            end
        end
    end
    bar_end(b, open, fp);
    if (open and locked(b)) then H.pal.tag(b, bar_rect[b.id], now); end
end

-- Crossbar: two halves (left L2 side, right R2 side), each a dpad diamond and a face diamond (tCrossBar classic).
-- Idle: L2 set left, R2 set right. A combo shows its set on its side (1, 3, 5 left; 2, 4, 6 right), the other dims.
local CROSS_SIDE = { 1, 2, 1, 2, 1, 2 };
local XY = { { 1, 0 }, { 2, 1 }, { 1, 2 }, { 0, 1 } };
local SETS = { 1, 2 };   -- the set shown on each half (reused each frame)   -- up, right, down, left in units of o

local function draw_cross(b, now)
    local mode = pad.mode();
    local idle = b.idle or 'show';
    local binding = pad.bind_mode();
    local note = (not binding) and H.pal.notice(b, now) or nil;   -- a palette was just switched: how to go back
    if (mode == 0 and idle == 'hide' and locked(b) and not editing and not binding and note == nil
        and not ui.library_open()) then return; end
    local sc = tonumber(b.scale) or 1.0;
    local sz, gap = theme.px((b.size or 44) * sc), theme.px((b.gap or 4) * sc);
    local o = math.floor(sz * 1.3 + gap + 0.5);         -- diamond centre -> element centre
    local cw = 2 * o + sz;                               -- one diamond
    local cgap = math.floor(sz * 0.5 + 0.5);             -- dpad diamond -> face diamond
    local hw = 2 * cw + cgap;                            -- one half
    local hgap = math.floor(sz * 0.9 + 0.5);             -- left half -> right half
    local fs = math.floor(imgui.GetFontSize() * sc + 0.5);   -- text is pushed to this size inside the window
    local top = fs + 4;
    local w, h = 2 * hw + hgap, top + cw;
    local open, fp = bar_begin(b);
    if (open) then
        local dl = imgui.GetWindowDrawList();
        local x0, y0 = imgui.GetCursorScreenPos();
        VS[1], VS[2] = w, h;
        imgui.Dummy(VS);
        if (binding) then
            -- bind mode prompt over the crossbar: what the buttons do now
            local t = ui.pad_help(true);
            local fl = imgui.GetForegroundDrawList();
            local tw = imgui.CalcTextSize(t) or 0;
            local tx, ty = x0 + (w - tw) / 2, y0 - fs - 10;
            rect(fl, tx - 6, ty - 3, tx + tw + 6, ty + fs + 3, C.band, 4);
            frame(fl, tx - 6, ty - 3, tx + tw + 6, ty + fs + 3, C.pick, 4, 1);
            theme.text_outlined(fl, tx, ty, C.pick, t);
        elseif (note ~= nil) then
            H.pal.line(note, x0 + (w - (imgui.CalcTextSize(note) or 0)) / 2, y0 - 7, fs);
        end
        local sets = SETS;
        sets[1], sets[2] = 1, 2;
        if (mode ~= 0) then sets[CROSS_SIDE[mode]] = mode; end
        local js = job_store(b);
        for side = 1, 2 do
            local set = sets[side];
            local hx, hy = x0 + (side - 1) * (hw + hgap), y0 + top;
            local live = (mode == set) or (mode == 0 and idle ~= 'faint');
            -- set chip above the half: combo name; with several palettes the one on (left) and, while L2 / R2 is
            -- held, the button that switches
            local t = pad.SET_NAMES[set] .. H.pal.chip(b, side, mode, binding);
            if (side == 1 and binding) then t = t .. '  - BIND MODE'; end
            local tw = imgui.CalcTextSize(t) or 0;
            local cx = hx + (hw - tw) / 2;
            if (mode == set or (side == 1 and #js.pals > 1 and H.pal.lit(b, now))) then
                rect(dl, cx - 5, y0, cx + tw + 5, y0 + fs + 2, theme.scale_alpha(binding and C.pick or C.drop, 0.85), 3);
                V1[1], V1[2] = cx, y0 + 1;
                DL.AddText(dl, V1, 0xFF101010, t);   -- dark on the chip, no outline
            else
                theme.text_outlined(dl, cx, y0 + 1, binding and C.pick or C.key, t);
            end
            for cl = 0, 1 do
                local dx = hx + cl * (cw + cgap);
                -- centre mark: a small plus for the dpad, four dots for the face buttons
                local mx, my, m = dx + o + sz / 2, hy + o + sz / 2, math.max(3, math.floor(sz * 0.14));
                if (cl == 0) then
                    rect(dl, mx - m * 2, my - 1, mx + m * 2, my + 1, C.empty);
                    rect(dl, mx - 1, my - m * 2, mx + 1, my + m * 2, C.empty);
                else
                    for k = 1, 4 do
                        local px, py = mx + (XY[k][1] - 1) * m * 2, my + (XY[k][2] - 1) * m * 2;
                        rect(dl, px - 2, py - 2, px + 2, py + 2, C.empty, 2);
                    end
                end
                for k = 1, 4 do
                    local i = cl * 4 + k;
                    local n = (set - 1) * 8 + i;
                    local x, y = dx + XY[k][1] * o, hy + XY[k][2] * o;
                    draw_slot(dl, b, n, x, y, sz, now);
                    if (S.show_keys and cl == 1) then
                        local fp = theme.font_push(SMALL);
                        theme.text_outlined(dl, x + 3, y + 1, C.key, pad.face_label(k));
                        theme.font_pop(fp);
                    end
                    if (not live) then rect(dl, x, y, x + sz, y + sz, C.dim, 4); end
                    slot_input(dl, b, n, x, y, sz);
                end
            end
        end
    end
    bar_end(b, open, fp);
end

------------------------------------------------------------
-- MODULE API
------------------------------------------------------------
H.build_meta = meta;
H.new_bar, H.new_cross = new_bar, new_cross;
H.start = require('modules/hbstart').init(H);   -- the box on a bar: move, set up, turn off (first use, /meebui hb setup)
function H.open_library(b) ui.open_library(b, 1); end
function H.open_page(b)   -- the Hotbars page at this bar's settings (modules/hbpage.lua page_bar; on_open: meebui.lua)
    H.show_bar = b.id;
    if (M.on_open ~= nil) then M.on_open(); end
end
ui = require('modules/hbui');
ui.init(H);

-- Welcome window: which kind of bar this character uses. 'hotbar' / 'crossbar' turns the other kind off (kept, with
-- its slots, so ticking it back is no loss) and adds a crossbar when there is none; 'both' turns every bar on.
function M.layout_kind()
    local hb, cb = false, false;
    for _, b in ipairs(S.bars) do
        if (b.on) then if (b.cross) then cb = true; else hb = true; end end
    end
    return (hb and cb) and 'both' or (cb and 'crossbar') or (hb and 'hotbar') or 'none';
end
function M.set_layout_kind(kind)
    if (kind == 'none') then   -- (welcome: no MeebUI bars, dev 12-21) every bar off, none made, none deleted
        for _, b in ipairs(S.bars) do b.on = false; end
        save(); rebind();
        return;
    end
    local has_cross = false;
    for _, b in ipairs(S.bars) do if (b.cross) then has_cross = true; end end
    if (kind ~= 'hotbar' and not has_cross) then
        S.bars[#S.bars + 1] = new_cross(S.next_id); S.next_id = S.next_id + 1;
    end
    local has_bar = false;
    for _, b in ipairs(S.bars) do if (not b.cross) then has_bar = true; end end
    if (kind ~= 'crossbar' and not has_bar) then
        S.bars[#S.bars + 1] = new_bar(S.next_id, 'Main', 4, 10, true); S.next_id = S.next_id + 1;
    end
    for _, b in ipairs(S.bars) do
        if (kind == 'both') then b.on = true;
        elseif (kind == 'crossbar') then b.on = (b.cross == true);
        else b.on = (b.cross ~= true); end
    end
    save(); rebind();
end
function M.set_bar(b) bar = b; end
function H.ability_full(res)   -- s, highest recast seen since it last read 0 (0 = not seen)
    if (bar == nil or res == nil) then return 0; end
    local _, full = bar.ability_recast(res);
    return full or 0;
end

-- Character switch / load: this character's file, its keys, the game macro bars.
function M.reload()
    H.start.reset();
    load_file();
    info = setmetatable({}, { __mode = 'k' });
    for _, b in ipairs(S.bars) do b.force = true; end
    rebind();
    nomacro.set(S.replace_native == true);
end

function M.unload() unbind_all(); pad.set(nil); nomacro.unload(); end

-- the controller drives the first crossbar that is on
local pad_bar = nil;
local PAD_CB = {
    macro = function (set, i) if (pad_bar ~= nil) then M.activate(pad_bar.id, (set - 1) * 8 + i); end end,
    pal = function (dir)
        if (pad_bar == nil) then return; end
        H.pal.step(pad_bar, dir);
    end,
    bind = function (set, i) if (pad_bar ~= nil) then ui.open_library(pad_bar, (set - 1) * 8 + i); end end,
    nav = function (cmd) ui.nav(cmd); end,
    nav_on = function () return ui.library_open(); end,
};

-- Palette follows weapon (a bar's b.wpal): when the main weapon's type changes (or the job), the bar takes the
-- palette given that type (palette.weapons = { skill ids }, any name: Hotbars page), else the one named after it:
-- Sword, Great Katana (or GK / GKT), Hand-to-Hand (H2H; also with nothing in the main hand)... Neither: it stays. Skill ids: Windower resources skills.lua; IItem.Skill: Ashita SDK.
local WPN_NAMES = { [1] = { 'hand-to-hand', 'h2h', 'hand to hand' }, [2] = { 'dagger' }, [3] = { 'sword' },
    [4] = { 'great sword', 'gs' }, [5] = { 'axe' }, [6] = { 'great axe', 'ga' }, [7] = { 'scythe' },
    [8] = { 'polearm', 'pole' }, [9] = { 'katana' }, [10] = { 'great katana', 'gk', 'gkt' }, [11] = { 'club' },
    [12] = { 'staff' } };
H.WPN = { { 1, 'H2H' }, { 2, 'Dagger' }, { 3, 'Sword' }, { 4, 'GS' }, { 5, 'Axe' }, { 6, 'GA' }, { 7, 'Scythe' },
    { 8, 'Polearm' }, { 9, 'Katana' }, { 10, 'GK' }, { 11, 'Club' }, { 12, 'Staff' } };   -- the page's ticks
local WSK = {};   -- item id -> its skill (read once)
local WF = { t = 0, sk = nil, ctx = nil };
local function main_skill()   -- the main hand's weapon skill (equipment slot 0); empty: hand-to-hand
    local inv = mm:GetInventory();
    local eq = inv and inv:GetEquippedItem(0);
    if (eq == nil or (eq.Index or 0) == 0) then return 1; end
    local it = inv:GetContainerItem(bit.rshift(bit.band(eq.Index, 0xFF00), 8), bit.band(eq.Index, 0xFF));
    local id = it and it.Id or 0;
    if (id == 0) then return 1; end
    local sk = WSK[id];
    if (sk == nil) then
        local r = rm:GetItemById(id);
        sk = r and r.Skill or 0;
        WSK[id] = sk;
    end
    return sk;
end
local function weapon_follow(now)
    if (now - WF.t < 0.25) then return; end
    WF.t = now;
    local any = false;
    for _, b in ipairs(S.bars) do if (b.wpal) then any = true; break; end end
    if (not any) then WF.sk = nil; return; end
    local sk, ctx = main_skill(), ctx_key();
    if (sk == WF.sk and ctx == WF.ctx) then return; end
    WF.sk, WF.ctx = sk, ctx;
    local names = WPN_NAMES[sk];
    if (names == nil) then return; end
    local changed = false;
    for _, b in ipairs(S.bars) do
        if (b.wpal) then
            local js = job_store(b);
            local to = nil;
            for i, p in ipairs(js.pals) do   -- given this type
                if (type(p.weapons) == 'table') then
                    for _, w in ipairs(p.weapons) do if (w == sk) then to = i; break; end end
                end
                if (to ~= nil) then break; end
            end
            if (to == nil) then   -- named after it
                for i, p in ipairs(js.pals) do
                    local n = p.name:lower();
                    for _, w in ipairs(names) do if (n == w) then to = i; break; end end
                    if (to ~= nil) then break; end
                end
            end
            if (to ~= nil and js.pal ~= to) then
                js.last, js.pal, changed = js.pal, to, true;
                H.pal.changed(b, nil, 'weapon');
            end
        end
    end
    if (changed) then save(); end
end

function M.render(settings_open)
    editing = settings_open == true;
    F.frame = F.frame + 1;
    local pl = mm:GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then return; end
    if (loaded_path ~= file_path()) then M.reload(); end
    local now = os.clock();
    if (now >= disk.t) then
        disk.t = now + 2;
        local txt = read_text(file_path());
        local fn = (txt ~= nil and txt ~= '' and txt ~= disk.text) and textload.string(txt) or nil;
        local okp, tp = false, nil;
        if (fn ~= nil) then okp, tp = pcall(fn); end
        if (okp and type(tp) == 'table') then   -- (a file being written, or broken, waits: never defaults over it)
            -- changed outside MeebUI (MeebSwap's app): read again; the slots as they were stay one undo away
            local prev, list = undo.last, undo.list;
            M.reload();
            if (prev ~= nil and prev ~= undo.last) then
                list[#list + 1] = prev;
                if (#list > 30) then table.remove(list, 1); end
            end
            undo.list = list;
            H.undo_write();
            print(chat.header(addon.name):append(chat.message('Hotbars changed outside the game: loaded again.')));
        end
    end
    -- hidden in events (cutscenes, NPC dialogue) and while the game's interface is hidden; the controller and the
    -- bind window keep working off the bars only where they need the bars
    if (now >= F.hid_t) then
        F.hid_t = now + 0.2;
        F.hid = S.hide_event ~= false and cui.warm() and (cui.event() or cui.hidden()) or false;
    end
    if (F.hid and not editing) then
        pad.suspend(true);
        drag, drop = nil, nil;
        ui.draw();
        return;
    end
    pad.suspend(false);
    H.text_look();
    F.pet = read_pet();
    weapon_follow(os.clock());
    F.sid, F.best = (S.sc_hints ~= false or S.mb_hints ~= false) and frame_target() or 0, 0;
    F.mb, F.mb_left = nil, 0;
    if (F.sid ~= 0 and S.mb_hints ~= false) then
        local prop, _, left = mobmarks.sc(F.sid);
        if (prop ~= nil) then F.mb, F.mb_left = MB_EL[prop], left; end
        if (F.mb ~= nil and F.und_sid ~= F.sid) then   -- undead target (cures burst): read once per target
            local nm = mm:GetEntity():GetName(F.tidx) or '';
            F.und_sid, F.undead = F.sid, UNDEAD[nm:lower():gsub('[^%a%d]', '')] == true;
        end
    end
    if (F.sid ~= 0 and S.sc_hints ~= false) then
        local pt = mm:GetParty();
        if ((pt and pt:GetMemberTP(0) or 0) >= 1000) then
            for _, b in ipairs(S.bars) do
                if (b.on) then
                    for n = 1, b.rows * b.cols do
                        local bd = slot_binding(b, n);
                        if (bd ~= nil) then
                            local i = get_info(bd);
                            if (i.kind == 'ws' and i.res ~= nil) then
                                local _, lv, wait = mobmarks.chain_props(F.sid, i.scp);
                                if (lv ~= nil and wait <= 0 and lv > F.best) then F.best = lv; end
                            end
                        end
                    end
                end
            end
        end
    end
    local cb = nil;
    for _, b in ipairs(S.bars) do if (b.on and b.cross) then cb = b; break; end end
    if (cb ~= pad_bar) then pad_bar = cb; pad.set(cb, PAD_CB); end
    pad.tick();
    drop = nil;
    -- nothing bound on any bar: empty slots shown, a hint over the first bar for 20 s after load
    if (now >= (F.none_t or 0)) then
        F.none_t = now + 1;
        local none = true;
        for _, b in ipairs(S.bars) do
            if (b.on and none) then
                for n = 1, b.rows * b.cols do if (slot_raw(b, n) ~= nil) then none = false; break; end end
            end
        end
        F.none = none;
        H.start.check(none);
        if (H.keyed ~= nil and H.keyed ~= H.keyed_now()) then H.rebind(); end   -- first action on a bar, or its last one gone
    end
    -- Hide when idle (S.idle_hide s; dev 12-20 'hide on idle like chatlog'): the bars go after that long with none of:
    -- the mouse over a bar (its last place), a slot used (key, click, controller), a crossbar trigger held, Ctrl or Alt
    -- held (the keyboard bars' pages), engaged, a drag, Move windows, the Hotbars page open
    -- S.idle_hide -1 (dev 12-27: "only appear when pressing ctrl/alt like normal macro bar"): shown only while Ctrl, Alt
    -- or a crossbar trigger is held, or while they are being set up. Their place stays taken, so a self bar or target
    -- bar sitting on them doesn't drop and jump back at each press.
    local idle_s = tonumber(S.idle_hide) or 0;
    if (idle_s < 0 and not (editing or snap.all or drag ~= nil or H.macro_held(now) or ui.library_open() or pad.bind_mode()
        or H.palwin.is_open() or H.start.busy() or F.none)) then
        for _, b in ipairs(S.bars) do if (b.on) then snap.keep(BSNAP[b.id]); end end
        tip.key = nil;
        ui.draw();
        return;
    end
    if (idle_s > 0) then
        local busy = editing or snap.all or drag ~= nil or H.keys_held() or H.palwin.is_open() or H.start.busy();
        if (not busy) then
            local mx, my = imgui.GetMousePos();
            for _, r in pairs(bar_rect) do
                if (mx >= r[1] and my >= r[2] and mx <= r[3] and my <= r[4]) then
                    busy = not snap.lowered_at(mx, my);   -- (a window that dropped there: the mouse is on that one)
                    break;
                end
            end
        end
        if (not busy) then
            local oke, st = pcall(function () return mm:GetEntity():GetStatus(mm:GetParty():GetMemberTargetIndex(0)); end);
            busy = oke and st == 1;
        end
        if (busy or F.used_at == nil) then F.used_at = now; end   -- (first frame: counted from now)
        if (not busy and now - (F.used_at or 0) > idle_s) then
            for _, b in ipairs(S.bars) do snap.gone(BSNAP[b.id], b.on); end
            if (not tip.seen) then tip.key = nil; end
            ui.draw();
            return;
        end
    end
    tip.seen = false;
    for _, b in ipairs(S.bars) do
        if (not b.on) then snap.gone(BSNAP[b.id], false); end
        if (b.on) then if (b.cross) then draw_cross(b, now); else draw_bar(b, now); end end
    end
    H.start.draw(now, bar_rect, F.frame);
    if (not tip.seen) then tip.key = nil; end
    if (drag ~= nil) then
        if (drag.from == 'slot' and not locked()) then
            drag = nil;
        else
            local mx, my = imgui.GetMousePos();
            local fl = imgui.GetForegroundDrawList();
            local lb = (drag.from == 'lib') and drag.label or (drag.bd and (drag.bd.label or drag.bd.name)) or '?';
            local clearing = drag.from == 'slot' and drop == nil and off_bars(mx, my);
            if (clearing) then lb = lb .. '  - drop: clear';
            elseif (drag.from == 'slot' and imgui.GetIO().KeyCtrl) then lb = lb .. '  - copy'; end
            theme.text_outlined(fl, mx + 14, my + 4, clearing and C.bad or C.drop, lb);
            if (imgui.IsMouseReleased(0)) then
                if (drop ~= nil) then
                    if (drag.from == 'lib') then
                        ui.put(drop.b, drop.n, drag.entry);
                        ui.set_target(drop.b, drop.n);
                    elseif (drop.b ~= drag.b or drop.n ~= drag.n) then
                        move_slot(drag, drop);
                    end
                elseif (drag.from == 'slot' and off_bars(mx, my)) then
                    local t = layer(drag.b, drag.scope);
                    if (t ~= nil) then t[tostring(drag.n)] = nil; save(); end
                end
                drag = nil;
            end
        end
    end
    ui.draw();
end

-- Import Thorny's tHotBar / tCrossBar bindings: modules/hbimport.lua

-- Copy hotbar layout to all characters, saved job layouts: modules/hblayout.lua

-- /meebui hb <bar id> <slot> | on | off | setup [bar] | stop | lib | keys | nop | pal | pal <bar id|name> next|prev|last|<name>
function M.command(args)
    local a = args[3] and args[3]:lower() or nil;
    if (a == 'nop') then return nil; end
    if (a == 'stop') then M.stop(); return 'macros stopped'; end
    if (a == 'undo') then return undo_last() and ('undone (%d more)'):fmt(#undo.list) or 'nothing to undo'; end
    if (a == 'lib' or a == 'actions') then ui.open_library(nil, nil); return nil; end
    if (a == 'on' or a == 'off' or a == 'setup') then return H.start.command(a, args[4]); end
    if (a == 'keys' or a == 'keybinds') then ui.open_keybinds(); return nil; end
    if (a == 'import') then
        local w = args[4] and args[4]:lower() or '';
        if (w == 'thotbar' or w == 'tcrossbar') then return M.import_thorny(w); end
        return 'hb import thotbar | tcrossbar';
    end
    if (a == 'share') then   -- modules/hbshare.lua (via hblayout): copy this job's layout, or import a copied one
        local w = args[4] and args[4]:lower() or 'copy';
        if (w == 'copy') then return M.share_out(M.share_choices()[1], false); end
        if (w == 'paste') then
            local P, msg = M.share_read(imgui.GetClipboardText() or '');
            if (P == nil) then return msg; end
            M.share_in(P, args[5] ~= nil and args[5]:lower() == 'drop');
            return nil;
        end
        return 'hb share copy | paste [drop]';
    end
    if (a == 'pal') then
        local who, what = args[4], args[5];
        if (who == nil) then H.palwin.open(nil); return nil; end
        for _, b in ipairs(S.bars) do
            if (tostring(b.id) == who or (who ~= nil and b.name:lower() == who:lower())) then
                local js = job_store(b);
                if (what == nil) then H.palwin.open(b); return nil;
                elseif (what == 'next') then H.pal.step(b, 1);
                elseif (what == 'prev' or what == 'previous') then H.pal.step(b, -1);
                elseif (what == 'last') then if (js.last ~= nil) then H.pal.set(b, js.last); end
                else
                    local to = nil;
                    for i, p in ipairs(js.pals) do if (what ~= nil and p.name:lower() == what:lower()) then to = i; end end
                    if (to ~= nil) then H.pal.set(b, to); end
                end
                return ('%s: palette %s'):fmt(b.name, js.pals[js.pal].name);
            end
        end
        return 'hb pal (the Palettes window) | hb pal <bar id or name> next | prev | last | <palette name>';
    end
    if (a == 'k') then
        local cm = AshitaCore:GetChatManager();
        local ok, open = pcall(cm.IsInputOpen, cm);   -- ChatInputOpenStatus: 0 closed (Ashita constants.lua)
        if (ok and open ~= nil and open ~= false and open ~= 0) then return nil; end
        local id, n = tonumber(args[4]), tonumber(args[5]);
        if (id ~= nil and n ~= nil) then M.activate(id, n); end
        return nil;
    end
    local id, n = tonumber(args[3]), tonumber(args[4]);
    if (id ~= nil and n ~= nil) then M.activate(id, n); return nil; end
    return 'hb <bar id> <slot> | hb on | off | setup [bar] | hb stop | hb undo | hb lib | hb keys | hb pal | hb pal <bar> next | prev | last | <name> | hb import thotbar | tcrossbar | hb share copy | paste [drop]';
end

------------------------------------------------------------
-- SETTINGS PAGE: modules/hbpage.lua
------------------------------------------------------------
local page = require('modules/hbpage');
page.init(H, M);
M.page = page.page;
M.import_thorny = require('modules/hbimport').init(H);
require('modules/hblayout').init(H, M);

-- for the meeb Commands menu (modules/cmdmenu.lua): the same known-spell and trust checks as the action library
M.spell_on_job = function (res) return H.spell_on_job(res); end
M.is_trust = function (res) return H.is_trust(res); end

return M;
