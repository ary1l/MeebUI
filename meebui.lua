addon.name    = 'meebui';
addon.author  = 'aryl';
addon.version = '0.99.22';
-- true only in dev / alpha builds (.github/workflows/dev.yml sets it): the diagnostic commands (DIAG) work there only
local TEST_BUILD = false;
-- true only in alpha builds (dev.yml sets it on the alpha branch): the meeb menus (Commands, equipment, Magic /
-- Abilities list, Key items, main menu, Bags, Status) are there only. Releases and dev builds go without them.
local ALPHA_BUILD = false;
-- the meeb menus ship in releases from 0.99.9, marked experimental (dev 12-16); false puts them back to alpha only
local MEEB_MENUS = true;
addon.desc    = 'Party list + target/cast/JA/menu bars + ground rings + GEO bubbles + optional AAEV, one look. Per-character settings.';
addon.link    = 'https://github.com/ary1l/meebui';

-- MeebUI was goomui (to 0.99.1): its settings carry over once. config\addons\goomui\ is copied into
-- config\addons\meebui\, over what is there (its crash\ and backup\ left out; each MeebUI file it replaces kept first
-- in config\addons\meebui\backup\carryover-<date>\), then carried_over3.txt there says it's done and lists what was
-- copied; the old folder stays. /meebui carryover does it again (goomui's settings over MeebUI's) and reloads. The
-- pictures the app put in addons\goomui\assets\ (about 370 MB) are moved, not copied. Before anything reads either
-- folder.
-- (carried_over.txt and carried_over2.txt, the first two tries, listed folders with get_directory(path) alone. That
-- call gives a folder's subfolders, not its files, when it has no mask (XIUI lists its character folders that way;
-- VanaCore's Addons.dll stand-in, compat/ashita.lua: "Folders always; files unless mask and subfolders are both
-- nil"), so the files in each character folder never came over (dev 12-15: settings did not carry over). Now each
-- folder is listed both ways (no mask, and the mask '.*'), which finds files and folders whichever way the call
-- works. This third one runs once even after the first two.)
local CARRY = 'carried_over3.txt';
local carry_note = nil; -- (said again once a character is logged in: said at the game's start, chat may not show it)
local function dir_names(path)   -- a folder's files and subfolders (names), each once
    local out, seen = { }, { };
    for _, mask in ipairs({ false, '.*' }) do
        local ok, list;
        if (mask) then ok, list = pcall(ashita.fs.get_directory, path, mask);
        else ok, list = pcall(ashita.fs.get_directory, path); end
        for _, n in ipairs((ok and type(list) == 'table') and list or { }) do
            if (n ~= '.' and n ~= '..' and not seen[n]) then seen[n] = true; out[#out + 1] = n; end
        end
    end
    return out;
end
local function carry_over(say_none)
    local inst = AshitaCore:GetInstallPath():gsub('[\\/]+$', '') .. '\\';
    local SKIP = { crash = true, backup = true, ['carried_over.txt'] = true, ['carried_over2.txt'] = true, [CARRY] = true };
    local copied, kept = { }, 0;
    local old, new = inst .. 'config\\addons\\goomui\\', inst .. 'config\\addons\\meebui\\';
    local bak = new .. 'backup\\carryover-' .. os.date('%Y%m%d-%H%M%S') .. '\\';
    local function copy_tree(from, to, rel, depth)
        if (depth > 12) then return 0; end
        ashita.fs.create_directory(to);
        local n = 0;
        for _, name in ipairs(dir_names(from)) do
            if (not (depth == 0 and SKIP[name])) then
                local f = io.open(from .. name, 'rb');
                if (f ~= nil) then -- a file (a folder doesn't open)
                    local data = f:read('*a'); f:close();
                    if (data ~= nil) then
                        local cur = io.open(to .. name, 'rb');   -- MeebUI's own file there: kept first
                        if (cur ~= nil) then
                            local body = cur:read('*a'); cur:close();
                            if (body ~= nil and body ~= data) then
                                local p = bak;
                                ashita.fs.create_directory(new .. 'backup\\');
                                ashita.fs.create_directory(p);
                                for part in rel:gmatch('[^\\]+') do p = p .. part .. '\\'; ashita.fs.create_directory(p); end
                                local b = io.open(p .. name, 'wb');
                                if (b ~= nil) then b:write(body); b:close(); kept = kept + 1; end
                            end
                        end
                        local o = io.open(to .. name, 'wb');
                        if (o ~= nil) then o:write(data); o:close(); n = n + 1; copied[#copied + 1] = rel .. name; end
                    end
                else
                    n = n + copy_tree(from .. name .. '\\', to .. name .. '\\', rel .. name .. '\\', depth + 1);
                end
            end
        end
        return n;
    end
    if (not ashita.fs.exists(old)) then
        if (say_none) then print('[MeebUI] No goomui settings here (config\\addons\\goomui\\): nothing to carry over.'); end
    elseif (not ashita.fs.exists(new .. CARRY)) then
        local ok, n = pcall(copy_tree, old, new, '', 0);
        local m = io.open(new .. CARRY, 'w');
        if (m ~= nil) then
            m:write('goomui settings copied here from config\\addons\\goomui\\ ', os.date('%Y-%m-%d %H:%M'), ': ',
                ok and tostring(n) or ('error: ' .. tostring(n)), (kept > 0) and (' (MeebUI files replaced: ' .. kept
                .. ', kept in ' .. bak .. ')') or '', '\n', table.concat(copied, '\n'), '\n');
            m:close();
        end
        carry_note = string.format('[MeebUI] goomui settings carried over: %s file(s) from config\\addons\\goomui\\ (the old folder is kept).%s',
            ok and tostring(n) or ('error: ' .. tostring(n)),
            (kept > 0) and string.format(' The %d MeebUI file(s) they replaced are in config\\addons\\meebui\\backup\\%s.', kept,
                bak:match('(carryover%-[%d%-]+)\\$') or '') or '');
        print(carry_note);
    end
    local oldA, newA = inst .. 'addons\\goomui\\assets', inst .. 'addons\\meebui\\assets';
    if (ashita.fs.exists(oldA) and not ashita.fs.exists(newA)) then os.rename(oldA, newA); end
    return new .. CARRY;
end
carry_over(false);
-- Hotbar icons kept in goomui's config folder (config\addons\goomui\icons\, the player's own set) when MeebUI has
-- none of its own yet: copied over at load, files already in MeebUI's folder left as they are. The one-time carry
-- above misses a set put in goomui's folder after it ran (a tester 12-17: the icons folder had to be moved by hand).
local function carry_icons()
    local inst = AshitaCore:GetInstallPath():gsub('[\\/]+$', '') .. '\\';
    local old, new = inst .. 'config\\addons\\goomui\\icons\\', inst .. 'config\\addons\\meebui\\icons\\';
    local function pngs(dir)
        local ok, l = pcall(ashita.fs.get_directory, dir .. 'spells', '.*\\.png');
        return (ok and type(l) == 'table') and #l or 0;
    end
    if (pngs(old) == 0 or pngs(new) > 0) then return; end
    local n = 0;
    local function copy(from, to, depth)
        if (depth > 6) then return; end
        ashita.fs.create_directory(to);
        for _, name in ipairs(dir_names(from)) do
            local f = io.open(from .. name, 'rb');
            if (f ~= nil) then
                local data = f:read('*a'); f:close();
                local cur = io.open(to .. name, 'rb');
                if (cur ~= nil) then cur:close();
                elseif (data ~= nil) then
                    local o = io.open(to .. name, 'wb');
                    if (o ~= nil) then o:write(data); o:close(); n = n + 1; end
                end
            else
                copy(from .. name .. '\\', to .. name .. '\\', depth + 1);
            end
        end
    end
    pcall(ashita.fs.create_directory, inst .. 'config\\addons\\meebui\\');
    pcall(copy, old, new, 0);
    if (n > 0) then
        local m = ('[MeebUI] Your hotbar icons came over from config\\addons\\goomui\\icons\\ (%d files).'):format(n);
        print(m);
        carry_note = (carry_note ~= nil) and (carry_note .. ' ' .. m) or m;
    end
end
pcall(carry_icons);

require('common');
-- Ashita v4 runs an addon's LuaJIT with the compiler off; its own addons that loop over data turn it on (chatfix and
-- gateway, atom0s & Thorny: "Enable jitting.."). Compiled, MeebUI's map work (decode, clean and copies of a map
-- image, drawn maps) runs about 35 times faster: interpreted, Lower Jeuno's 2048 map took about a minute to show
-- (in game, 2026-12; 1421 frames of 4 ms in tests against 48 compiled). Calls into the game's own code stay
-- interpreted (jit.off on the functions making them: minimap floor_at, bar menu_selected_raw, rings head_offset).
local jit = require('jit');
local jit_at_load = jit.status();
jit.on();
-- LuaJIT keeps at most maxtrace compiled traces (default 1000) in maxmcode KB of machine code; when a new trace finds
-- no free slot it throws every trace away (lj_trace.c trace_start: no free trace -> lj_trace_flushall) and all hot
-- code compiles again, which allocates. In game a perf run (since removed) showed 5 flushes in 20 s and ~1 KB per target ring
-- draw that its Lua doesn't make (0 B in a loop). Room for MeebUI's traces: this addon's own Lua state only.
-- 4000 still flushed (owner's combat perf 20, build .121: 'highest trace number 4000'); moonjit caps it at 65535
-- (lj_trace.c trace_findfree). Machine code doubled with it (no mcode flush seen at 8192).
pcall(jit.opt.start, 'maxtrace=16000', 'maxmcode=16384');
local perf     = require('modules/perf');   -- /mui perf: every handler registered from here on can be timed
perf.wrap(); perf.start_events();
local chat     = require('chat');
local settings = require('settings');
local bar      = require('modules/bar');
local ring     = require('modules/ring');
local aaev     = require('modules/aaev');
local gui      = require('modules/gui');
local undo     = require('modules/undo');   -- settings window Undo / Redo
local party    = require('modules/party');   -- registers its own draw / packet / mouse events
local theme    = require('modules/theme');
local mobdebuff = require('modules/mobdebuff');
local mobmarks = require('modules/mobmarks'); -- TH tag / level, skillchain burst window (Target bar page)
local absorb   = require('modules/absorb');   -- Absorb-TP row on the target bar (Target bar page)
local pool     = require('modules/pool');
local boxwin   = require('modules/boxwin');    -- meeb lists: Delivery Box contents, auction sales
local equipsetwin = require('modules/equipsetwin');  -- meeb Equipment Sets (/meebui equipsets)
local macrowin = require('modules/macrowin');  -- meeb Macros (/meebui macros)
local jobsetwin = require('modules/jobsetwin'); -- meeb Blue Magic / Automaton sets (/meebui blu, /meebui pup)
local scanwin  = require('modules/scanwin');   -- meeb Widescan (off by default, /meebui scan)
local sortie   = require('modules/sortie'); -- Sortie NM / Bitzer radar (Outer Ra'Kaznar)
local minimap  = require('modules/minimap'); -- the client's zone map with dots (test)
local report   = require('modules/report');   -- /meebui bug: the bug report window (to MeebSuite's report relay)
local hidegame = require('modules/hidegame'); -- the game's own party / alliance / target frames (Party list page)
local vclock   = require('modules/vclock');   -- meeb clock: Vana'diel time, day, weather (Game UI page)
local ctimer = require('modules/ctimer'); -- content time left (Odyssey ...), its own panel (/meebui timer)
local acts   = require('modules/acts');   -- who is doing what, from 0x028 (action bars)
local actbar = require('modules/actbar'); -- meeb action bar in place of the game's cast bar (/meebui actbar)
local combatsnd = require('modules/combatsnd'); -- combat sounds (off until one is ticked, /meebui sounds)
local plates = require('modules/plates'); -- nameplates over enemies (alpha, off by default, /meebui plates)
local cmdmenu = require('modules/cmdmenu'); -- meeb Commands menu in place of the game's (Game UI page)
local equipwin = require('modules/equipwin'); -- meeb equipment window in place of the game's (Game UI page)
local listwin = require('modules/listwin'); -- meeb Magic / Abilities list in place of the game's (Game UI page)
local checkwin = require('modules/checkwin'); -- meeb Check window (alpha, with the meeb main menu)
local mainwin = require('modules/mainwin'); -- meeb main menu in place of the game's (Game UI page)
local bagwin = require('modules/bagwin');   -- meeb Bags: what is in each bag, read only (/meebui bag)
local statwin = require('modules/statwin');   -- meeb Status: your character's page, read only (/meebui status)
local itemwin = require('modules/itemwin');   -- meeb Items / shop list in place of the game's (alpha, /meebui items)
local yesnowin = require('modules/yesnowin'); -- meeb Yes/No in place of the game's yes/no questions (alpha, /meebui yesno)
local winlog = require('modules/winlog'); -- game window log (/meebui winlog, session only)
local invitewin = require('modules/invitewin'); -- meeb party invite (alpha, /meebui invite)
local askwin    = require('modules/askwin');   -- meeb number / text box over an NPC's typed question (part of meeb Choices)
local aucwin    = require('modules/aucwin');     -- meeb lists: the Auction House's item list and price history
local monwin    = require('modules/monwin');     -- meeb lists: Monstrosity's Faculties
local pagewin   = require('modules/pagewin');    -- meeb lists: search boxes, a new linkshell, Unity, the automaton's status, chocobo races
local npcitem   = require('modules/npcitem');   -- meeb item box in place of the game's while an NPC talks about an item (part of meeb Choices)
local choicewin = require('modules/choicewin'); -- meeb Choices in place of the game's NPC choice list (alpha, /meebui choice)
local mirrorwin = require('modules/mirrorwin'); -- meeb lists: Linkshell, Level Sync, Missions, Quests (alpha, /meebui lists)
local kiwin = require('modules/kiwin');     -- meeb Key items in place of the game's (Game UI page)
local menulook = require('modules/menulook'); -- the meeb menus' shared look (panel opacity, mascot title, row icons)
local crumb    = require('modules/crumb');  -- crash marker: names the step a native crash happened in
local hotbar   = require('modules/hotbar');
local snap     = require('modules/snap');    -- /meebui move: every MeebUI window unlocked, snapping together
local num5     = require('modules/num5');    -- numpad 5 kept from the game (first person), opt in
local goomswap = require('modules/goomswap'); -- MeebSwap's gear grid snaps with them (its rect through a file)
local timers   = require('modules/timers');  -- meebTimers: own buffs / debuffs (Timers page)  -- hotbars: bars, palettes, key binds (Hotbars page)
local starter  = require('modules/starter');
local nomacro  = require('modules/nomacro');   -- the game's macro bars and other code patches
local chatlog  = require('modules/chatlog');  -- battle log: SimpleLog inside MeebUI (off until turned on)
local roe      = require('modules/roe');      -- RoE profiles: the roe addon inside MeebUI (off until turned on)
local vanish   = require('modules/vanish');   -- Vanish: hides other players (Broguypal's addon; off until turned on)
local autojoin = require('modules/autojoin'); -- Autojoin: answers party invites (off until turned on)
local tourist  = require('modules/tourist');  -- Tourist: the next zone's picture (Bryenne's addon; off until turned on)
local zonelines = require('modules/zonelines'); -- ZoneLines: zone exits, warps and ship times (SQLCommit's addon; off until turned on)
local jobchange = require('modules/jobchange'); -- Job Change: /jc at a moogle (Sammeh and Akaden's JobChange)
local nofile = require('modules/nofile'); -- a job with no MeebSwap file: one line offering to make one (dev 12-22)
local shorthand = require('modules/shorthand'); -- Shorthand page: edits Thorny's Shorthand plugin's settings file
local tradewin = require('modules/tradewin'); -- meeb Trade frame (alpha builds only, /meebui tradeframe)
local netbar = require('modules/netbar'); -- meeb Network bar (alpha builds only, /meebui netbar)
local hideplug = require('modules/hideplug'); -- copies and loads the meebhide plugin (opt-in, /meebui meebhide)
local points = require('modules/points'); -- meeb Points tracker (/meebui points)
local conqwin = require('modules/conqwin'); -- meeb Conquest (/meebui conquest)
local mapwin = require('modules/mapwin'); -- meeb Map in place of the game's map (/meebui map window)
local meritwin = require('modules/meritwin'); -- meeb Merits: merits and job points (/meebui merits)
local stpick = require('modules/stpick'); -- which target pick is up (bar.lua mode frames)
local poolhide = require('modules/poolhide'); -- the game's treasure pool window hidden (alpha builds only, /meebui poolhide)
local menulift = require('modules/menulift'); -- game menus above meebChat (alpha builds only, /meebui lift)
local expgate  = require('modules/expgate');  -- the opt-in box for the experimental parts (meeb menus, meebChat)
local fontpick = require('modules/fontpick'); -- the fonts picked for every window, meebChat, the target bar (/meebui font)
local goomchat = require('modules/goomchat'); -- meebChat: MeebUI's own chat window in place of the game's log (alpha; off until turned on)
local hivemind = require('modules/hivemind'); -- Hivemind: tells and linkshell lines between your characters (off until turned on)
require('modules/einherjar');                  -- Einherjar Entry Gate: /ejenter /ejlamps /ejexit, lamp trades
gui.DEF = { bar = bar.defaults, ring = ring.defaults, aaev = aaev.defaults, minimap = minimap.defaults }; -- sliders' Default -- starter settings: new characters start from them (party: in party.lua)
minimap.jit_at_load = jit_at_load;

--[[
* Settings: Ashita's settings lib is per-character by design.
*   config/addons/meebui/<Name>_<id>/bar.lua, ring.lua, aaev.lua   (logged in)
*   config/addons/meebui/<Name>_<id>/settings.lua                  (party list, same file meebUI 1.6 used)
*   config/addons/meebui/defaults/...                              (logged out)
* On a character switch the lib saves, then loads a NEW table per alias and raises
* settings.register callbacks. Modules must adopt that table (the lib saves by
* reference), which is what set_cfg does.
--]]
local cfg = { bar = nil, ring = nil, aaev = nil, map = nil };

local function say(s) print(chat.header(addon.name):append(chat.message(s))); end

local function char_folder()
    return settings.settings_path():match('([^\\]+)\\+$') or 'defaults';
end

local function load_file(file)
    if (not ashita.fs.exists(file)) then return nil; end
    local ok, t = pcall(dofile, file);
    return (ok and type(t) == 'table') and t or nil;
end

-- Copies the keys defaults has, when the old value has the same type; returns how many.
local SKIP = { migrated = true };
local function copy_keys(old, s, defaults)
    local n = 0;
    for k, v in pairs(defaults) do
        if (not SKIP[k] and old[k] ~= nil and type(old[k]) == type(v)) then
            s[k] = old[k];
            n = n + 1;
        end
    end
    return n;
end

-- targethud 1.x kept bar/ring/aaev under config/addons/targethud/<char>/<alias>.lua.
local function from_targethud(alias, s, defaults)
    local old = load_file(('%s\\config\\addons\\targethud\\%s\\%s.lua'):fmt(AshitaCore:GetInstallPath(), char_folder(), alias));
    if (old == nil) then return false; end
    say(('Imported %d targethud %s settings (%s).'):fmt(copy_keys(old, s, defaults), alias, char_folder()));
    return true;
end

-- One-time import of the old addon's file for the same character folder.
local function migrate(alias, s, defaults, old_addon)
    if (alias == 'bar') then starter.first(s); end   -- (a new character: the starter's window places)
    if (s.migrated) then return; end
    s.migrated = true;
    if (not from_targethud(alias, s, defaults)) then
        local old = load_file(('%s\\config\\addons\\%s\\%s\\settings.lua'):fmt(AshitaCore:GetInstallPath(), old_addon, char_folder()));
        if (old ~= nil) then
            say(('Imported %d %s settings (%s).'):fmt(copy_keys(old, s, defaults), old_addon, char_folder()));
        end
    end
    settings.save(alias);
end

-- AAEV kept one shared (not per-char) set in its addon folder:
-- aaev_settings.lua (hand-edited) < aaev_saved.lua (GUI) < aaev_positions.lua.
-- Imported into each character's aaev.lua once. Found files => module enabled.
local function migrate_aaev(s)
    if (s.migrated) then return; end
    s.migrated = true;
    if (from_targethud('aaev', s, aaev.defaults)) then settings.save('aaev'); return; end

    local dir = ('%s\\addons\\aaev\\'):fmt(AshitaCore:GetInstallPath());
    local keys, found = { }, false;

    local function take(t)
        if (t == nil) then return; end
        found = true;
        for k, v in pairs(aaev.defaults) do
            if (k ~= 'enabled' and k ~= 'migrated' and t[k] ~= nil and type(t[k]) == type(v)) then
                s[k] = t[k];
                keys[k] = true;
            end
        end
    end

    take(load_file(dir .. 'aaev_settings.lua'));
    take(load_file(dir .. 'aaev_saved.lua'));

    local pos = load_file(dir .. 'aaev_positions.lua');
    if (pos ~= nil) then
        found = true;
        local map = { px = 'ChartStartX', py = 'ChartStartY', ex = 'PetChartStartX', ey = 'PetChartStartY' };
        for pk, sk in pairs(map) do
            if (type(pos[pk]) == 'number') then s[sk] = pos[pk]; keys[sk] = true; end
        end
    end

    if (found) then
        s.enabled = true;
        local n = 0;
        for _ in pairs(keys) do n = n + 1; end
        say(('Imported %d aaev settings (%s); AAEV enabled.'):fmt(n, char_folder()));
    end

    settings.save('aaev');
end

-- Colour preset (stored in bar.lua as `theme`): rebuild theme colours, then
-- let modules that copied them refresh. The party list reads theme live.
local function apply_theme(name)
    if (theme.apply(name)) then
        bar.retheme();
        aaev.retheme();
    end
end

local function adopt_bar(s)
    migrate('bar', s, bar.defaults, 'targetbar');
    -- 0.99: the mob's debuff row takes its target panel's colour (one box) by default; flip older saves once
    local dbmig = (s.debuff_panel_mig ~= true);
    if (dbmig) then
        if (s.debuff_mob_col == false) then s.debuff_mob_col = 'panel'; end
        s.debuff_panel_mig = true;
    end
    -- once per save: the content timer and its gauge hiding were on by default in 0.99.11 (experimental; a tester
    -- had them on without touching a setting, 12-18). Back to off; turn on again in Game UI or /mui timer.
    if (s.ctimer_def_mig ~= true) then
        s.ctimer_on, s.ctimer_def_mig = false, true;
    end
    -- 0.99.10: songs, rolls, SP and job abilities shown in the buff timers out of the box (dev 12-17: Madrigal had
    -- to be searched for). Once per save, the four groups are added to an Only-ticked list; nothing is taken out.
    if (s.timers_pick_mig ~= true) then
        if (s.timers_buff_mode == 'only' and type(s.timers_buff_only) == 'string') then
            local l = s.timers_buff_only;
            if (l:sub(1, 1) ~= '|') then l = '|' .. l; end
            if (l:sub(-1) ~= '|') then l = l .. '|'; end
            for _, g in ipairs({ 'song', 'roll', 'sp', 'ja' }) do
                if (not l:find('|g.' .. g .. '|', 1, true)) then l = l .. 'g.' .. g .. '|'; end
            end
            s.timers_buff_only = l;
        end
        s.timers_pick_mig = true;
    end
    cfg.bar = s;
    bar.set_cfg(s);
    pool.set_cfg(s);       -- pool window keys live in bar.lua
    boxwin.set_cfg(s);
    equipsetwin.set_cfg(s);
    macrowin.set_cfg(s);
    jobsetwin.set_cfg(s);
    scanwin.set_cfg(s);    -- and meeb Widescan's
    vclock.set_cfg(s);     -- and the meeb clock's
    cmdmenu.set_cfg(s);    -- the meeb Commands menu's
    equipwin.set_cfg(s);   -- and the meeb equipment window's
    listwin.set_cfg(s);    -- and the meeb Magic / Abilities list's
    kiwin.set_cfg(s);      -- and meeb Key items'
    mainwin.set_cfg(s);    -- and the meeb main menu's
    checkwin.set_cfg(s);   -- and meeb Check's
    menulift.set_cfg(s);   -- game menus above meebChat (alpha)
    netbar.set_cfg(s);
    hideplug.set_cfg(s);
    points.set_cfg(s);
    conqwin.set_cfg(s);
    mapwin.set_cfg(s);
    meritwin.set_cfg(s);
    ctimer.set_cfg(s);
    actbar.set_cfg(s);
    stpick.set_cfg(s);
    tradewin.set_cfg(s);
    poolhide.set_cfg(s);   -- the game's treasure pool window hidden (alpha)
    bagwin.set_cfg(s);     -- and meeb Bags'
    statwin.set_cfg(s);    -- and meeb Status'
    itemwin.set_cfg(s);    -- and meeb Items'
    yesnowin.set_cfg(s);   -- and meeb Yes/No's
    invitewin.set_cfg(s);  -- meeb party invite's
    choicewin.set_cfg(s);  -- and meeb Choices'
    askwin.set_cfg(s);     -- and its number / text box
    aucwin.set_cfg(s);     -- and the auction's item list and price history
    monwin.set_cfg(s);
    pagewin.set_cfg(s);
    npcitem.set_cfg(s);    -- and its item box
    mirrorwin.set_cfg(s);  -- and the meeb lists'
    mirrorwin.on_roe = function ()   -- Quests' RoE rows open MeebUI's RoE page
        if (not (gui.open[1] and gui.page == 'roe')) then gui.show_page('roe'); end
    end
    menulook.set_cfg(s);   -- and the meeb menus' look
    expgate.set_cfg(s);    -- and the experimental opt-in (meeb menus, meebChat)
    expgate.set_chat_hook(function () goomchat.set_bar(s); end);
    timers.set_cfg(s);     -- and meebTimers'
    snap.set_cfg(s);       -- and which windows are attached to which (snap_links)
    num5.set_cfg(s);       -- and numpad 5 (block_num5)
    sortie.set_cfg(s);     -- and the Sortie radar's
    if (type(s.theme) == 'string' and theme.RENAMED[s.theme] ~= nil) then s.theme = theme.RENAMED[s.theme]; end -- (a replaced preset: saved under its new name next save)
    apply_theme(s.theme);
    theme.set_look(s.bar_style, s.bar_texture, s.bar_frame);
    theme.set_bar_round(s.bar_round);
    theme.set_panel(s.panel_style, s.panel_alpha);
    theme.set_panel_extra(s);
    theme.set_ui_scale(s.ui_scale);
    if (s.chatlog_on) then chatlog.start(); else chatlog.stop(); end
    roe.set_bar(s);
    vanish.set_bar(s);
    autojoin.set_bar(s);
    tourist.set_bar(s);
    hivemind.set_bar(s);
    goomchat.set_bar(s);
    zonelines.set_bar(s);
    bar.update_rcache();
    aaev.retheme();
    -- MeebUI 2.0 single-style names (segmented / striped / outline) -> new keys
    if (s.bar_style ~= theme.shape or s.bar_texture ~= theme.texture or s.bar_frame ~= theme.frame) then
        s.bar_style, s.bar_texture, s.bar_frame = theme.shape, theme.texture, theme.frame;
        settings.save('bar');
    elseif (dbmig) then
        settings.save('bar');
    end
    undo.base('bar', s);
end

local function adopt_ring(s)
    migrate('ring', s, ring.defaults, 'targetring');
    cfg.ring = s;
    ring.set_cfg(s);
    undo.base('ring', s);
end

local function adopt_aaev(s)
    migrate_aaev(s);
    cfg.aaev = s;
    aaev.set_cfg(s);
    undo.base('aaev', s);
end

local function adopt_map(s)
    cfg.map = s;
    minimap.set_cfg(s);
    undo.base('minimap', s);
end

-- Every settings file this addon writes per character (settings = party list).
local ALIASES = { 'bar', 'ring', 'aaev', 'settings', 'minimap', 'roe', 'vanish', 'autojoin', 'tourist', 'hivemind', 'zonelines', 'goomchat', 'plates', 'combatsnd' };

-- The battle log's files (<Name>_<id>/chatlog/*.lua) from one character folder to another (root: MeebUI's config).
local function copy_chatlog(root, from, to)
    local src, dst = ('%s%s\\chatlog\\'):fmt(root, from), ('%s%s\\chatlog\\'):fmt(root, to);
    local n = 0;
    for _, f in ipairs(ashita.fs.get_directory(src, '.*\\.lua') or { }) do
        local i = io.open(src .. f, 'rb');
        local body = i and i:read('*a');
        if (i) then i:close(); end
        if (body ~= nil) then
            ashita.fs.create_directory(dst);
            local o = io.open(dst .. f, 'wb');
            if (o ~= nil) then o:write(body); o:close(); n = n + 1; end
        end
    end
    return n;
end

-- Copies this character's files over the other <Name>_<id> folders (targets: folder -> true, nil = all; parts: alias
-- -> true, nil = all), then asks logged-in boxes (/mss, MultiSend) to reload from disk so their open tables do not save
-- the old values back (a box not copied to reloads its own files: no change).
-- The party list's low-fi stays each character's own when its settings are copied: body (the copied settings.lua)
-- with the low-fi line of old (the file it replaces), when old has one.
local function keep_lowfi(body, old)
    local v = old and old:match('\nsettings%["lowfi"%] = (%a+);');
    if (v == nil) then return body; end
    local line = '\nsettings["lowfi"] = ' .. v .. ';';
    local out, k = body:gsub('\nsettings%["lowfi"%] = %a+;', line, 1);
    if (k == 0) then out = body:gsub('\nreturn settings;', line .. '\nreturn settings;', 1); end
    return out;
end

local spots = require('modules/spots');
-- One character's files from another's (src, folders under root): parts whole; Window positions (parts.spots) from src's
-- too, else dst keeps its own places. get(alias): src's file text. The files as they were go to dst's backup folder.
-- Returns how many files changed.
local function copy_files(root, dst, get, parts)
    local n, bak = 0, ('%s%s\\backup\\'):fmt(root, dst);
    for _, a in ipairs(ALIASES) do
        local whole, place = (parts == nil or parts[a] == true), (parts == nil or parts.spots == true);
        local has = false;
        for _, x in ipairs(spots.ALIASES) do has = has or x == a; end
        local body = (whole or (place and has)) and get(a) or nil;
        if (body ~= nil and body ~= '') then
            local path = ('%s%s\\%s.lua'):fmt(root, dst, a);
            local old = spots.read(path);
            if (whole) then
                if (a == 'settings') then body = keep_lowfi(body, old); end
                if (has and not place and old ~= nil) then body = spots.with(a, body, old) or body; end
            else
                body = spots.with(a, old, body);   -- (nil: a file that does not read is left alone)
            end
            if (body ~= nil and body ~= old) then
                if (old ~= nil) then ashita.fs.create_directory(bak); spots.write(bak .. a .. '.lua', old); end
                if (spots.write(path, body)) then n = n + 1; end
            end
        end
    end
    return n;
end

local function apply_all(targets, parts)
    local src = char_folder();
    if (src == 'defaults') then say('Log in first: nothing to copy from.'); return; end
    for _, a in ipairs(ALIASES) do settings.save(a); end

    if (parts ~= nil and next(parts) == nil) then say('Nothing picked to copy.'); return; end
    local data = { };
    for _, a in ipairs(ALIASES) do data[a] = spots.read(('%s%s.lua'):fmt(settings.settings_path(), a)); end
    local function get(a) return data[a]; end
    local chat_too, place = (parts == nil or parts.chatlog), (parts == nil or parts.spots);

    local root = ('%s\\config\\addons\\%s\\'):fmt(AshitaCore:GetInstallPath(), addon.name);
    local n, dirs = 0, { };
    for _, dir in ipairs(ashita.fs.get_directory(root) or { }) do
        if (dir ~= src and dir:match('^%a+_%d+$') and (targets == nil or targets[dir])) then
            copy_files(root, dir, get, parts);
            if (chat_too) then copy_chatlog(root, src, dir); end
            if (place) then pcall(spots.grid, src, dir); end
            n = n + 1;
            dirs[n] = dir;
        end
    end
    -- the hotbar layout (Look > Copy settings > Hotbar layout, dev 12-20): bars, places and look; their actions stay
    if ((parts == nil or parts.hotbar or parts.spots) and hotbar.layout_apply_all ~= nil) then
        pcall(hotbar.layout_apply_all, targets, false, (parts ~= nil and not parts.hotbar) and 'only' or (not place) and 'keep' or nil);
    end
    for _, dir in ipairs(dirs) do spots.stamp(root .. dir .. '\\'); end   -- (last: whoever finds it reads whole files)
    AshitaCore:GetChatManager():QueueCommand(-1, '/mss /meebui reloadcfg');
    say(('Copied %s settings to %d character(s). Logged-in ones take them within 2 seconds.'):fmt(src, n));
end

-- The other character folders (<Name>_<id>) under config/addons/meebui/, sorted.
local function other_chars()
    local src = char_folder();
    local root = ('%s\\config\\addons\\%s\\'):fmt(AshitaCore:GetInstallPath(), addon.name);
    local out = { };
    for _, dir in ipairs(ashita.fs.get_directory(root) or { }) do
        if (dir ~= src and dir:match('^%a+_%d+$')) then out[#out + 1] = dir; end
    end
    table.sort(out);
    return out;
end

-- Copies another character's files (folder from, parts: alias -> true) over this character's, then reloads them.
local function copy_from(from, parts)
    local me = char_folder();
    if (me == 'defaults') then say('Log in first: nothing to copy into.'); return; end
    local root = ('%s\\config\\addons\\%s\\'):fmt(AshitaCore:GetInstallPath(), addon.name);
    for _, a in ipairs(ALIASES) do settings.save(a); end
    local n = copy_files(root, me, function (a) return spots.read(('%s%s\\%s.lua'):fmt(root, from, a)); end, parts);
    if (n > 0) then for _, a in ipairs(ALIASES) do settings.reload(a); end end
    if (parts.spots) then pcall(spots.grid, from, me); end
    if (parts.chatlog and copy_chatlog(root, from, me) > 0) then n = n + 1; chatlog.reload(); end
    if ((parts.hotbar or parts.spots) and hotbar.layout_from ~= nil) then
        local ok, done, why = pcall(hotbar.layout_from, from, (not parts.hotbar) and 'only' or (not parts.spots) and 'keep' or nil);
        if (ok and done) then n = n + 1; else say('Hotbar layout not copied: ' .. tostring(ok and why or done)); end
    end
    say((n > 0) and ('Copied %d part(s) from %s.'):fmt(n, from) or ('%s has none of those parts saved.'):fmt(from));
end

local function reload_all()
    for _, a in ipairs(ALIASES) do settings.reload(a); end
    chatlog.reload();
end
-- another character copied its settings to this one: its files read again (modules/spots.lua)
local function take_copy()
    if (spots.poll(reload_all, hotbar)) then say('Settings copied from another character are on.'); end
end

-- /meebui starter [save|apply]: the settings new characters start with (modules/starter.lua).
local function starter_command(a)
    if (a == 'save') then
        if (char_folder() == 'defaults') then say('Log in first: the starter is saved from a character.'); return; end
        local path, n = starter.save(settings.get);
        if (path == nil) then say('Starter not saved: ' .. tostring(n)); return; end
        say(('Saved %d settings of %s as the starter: %s'):fmt(n, char_folder(), path));
        say('New characters on this PC start with it. To give it to others, put that file in their addons\\meebui folder.');
    elseif (a == 'apply') then
        for _, x in ipairs(ALIASES) do settings.save(x); end
        local bak, err = starter.put(settings.get, settings.settings_path());
        if (bak == nil) then say('Starter not applied: ' .. tostring(err)); return; end
        for _, x in ipairs(ALIASES) do settings.save(x); end
        reload_all();
        say(('Starter settings put on %s. Its old files: %s'):fmt(char_folder(), bak));
    else
        for _, line in ipairs(starter.status()) do say(line); end
    end
end

-- /meebui resetspots (Settings > General > Reset all window spots): every MeebUI window back where a new install puts
-- it, the MeebSwap gear grid too (/meeb grid reset), then a reload so each window is placed again. Sizes, looks and
-- every other setting stay. A spot is a key named x / y or ending _x _y _dx _dy (offsets from what a window is
-- attached to) or StartX / StartY / StripFreeX / StripFreeY (AAEV); nested tables (the ring's hide boxes) are left.
local SPOT_CFG = {};
local function is_spot(k)
    if (type(k) ~= 'string') then return false; end
    return k == 'x' or k == 'y' or k:match("^[xy]%d$") ~= nil or k:match('_d?[xy]$') ~= nil or k:match('^timers_%l*[xy]$') ~= nil or k:match('Start[XY]$') ~= nil or k:match('^StripFree[XY]$') ~= nil;
end
local function reset_table(t, d)
    if (type(t) ~= 'table') then return 0; end
    local n, keys = 0, {};
    for k in pairs(t) do if (is_spot(k)) then keys[#keys + 1] = k; end end
    if (type(d) == 'table') then for k in pairs(d) do if (is_spot(k) and t[k] == nil) then keys[#keys + 1] = k; end end end
    for _, k in ipairs(keys) do
        local dv = (type(d) == 'table') and d[k] or nil;
        if (type(dv) ~= 'table' and type(t[k]) ~= 'table') then
            if (t[k] ~= dv) then n = n + 1; end
            t[k] = dv;
        end
    end
    return n;
end
local function reset_spots()
    reset_table(cfg.bar, bar.defaults);
    if (cfg.bar ~= nil) then cfg.bar.snap_links, cfg.bar.menu_room_ok = {}, nil; end -- (windows attached to each other: let go, as on a new install)
    reset_table(cfg.ring, ring.defaults);
    reset_table(cfg.aaev, aaev.defaults);
    reset_table(cfg.map, minimap.defaults);
    reset_table(SPOT_CFG.goomchat, goomchat.defaults);
    for _, a in ipairs({ 'bar', 'ring', 'aaev', 'minimap', 'goomchat' }) do pcall(settings.save, a); end
    pcall(hotbar.reset_spots);
    -- (the party lists: party.command('resetspots') ran first, from the command handler)
    AshitaCore:GetChatManager():QueueCommand(-1, '/meeb grid reset');
    say('Every MeebUI window is back where it starts, the MeebSwap gear grid too. MeebUI reloads now.');
    AshitaCore:GetChatManager():QueueCommand(-1, '/addon reload meebui');
end

ashita.events.register('load', 'thud_load', report.wrap('Load', function ()
    local crashed = crumb.report();
    if (crashed ~= nil) then
        print(chat.header(addon.name):append(chat.error(
            ('Last time MeebUI was unloaded by a crash during: %s. Please report this line.'):fmt(crashed))));
        report.error('Crash (MeebUI unloaded)', 'during: ' .. crashed);
    end
    bar.init();
    starter.apply('bar', bar.defaults);
    starter.apply('ring', ring.defaults);
    starter.apply('aaev', aaev.defaults);
    starter.apply('minimap', minimap.defaults);
    undo.init({ bar = function () return cfg.bar; end, ring = function () return cfg.ring; end,
        aaev = function () return cfg.aaev; end, minimap = function () return cfg.map; end },
        { bar = adopt_bar, ring = adopt_ring, aaev = adopt_aaev, minimap = adopt_map });
    pcall(nofile.load);
    zonelines.set_cfg(settings.load(zonelines.defaults, 'zonelines'));   -- (before the bar: it starts ZoneLines)
    starter.apply('goomchat', goomchat.defaults);   -- (its spots and sizes on this screen; no starter data for it)
    SPOT_CFG.goomchat = settings.load(goomchat.defaults, 'goomchat');
    goomchat.set_cfg(SPOT_CFG.goomchat);   -- (before the bar: it starts meebChat)
    adopt_bar(settings.load(bar.defaults, 'bar'));
    adopt_ring(settings.load(ring.defaults, 'ring'));
    adopt_aaev(settings.load(aaev.defaults, 'aaev'));
    adopt_map(settings.load(minimap.defaults, 'minimap'));
    roe.set_cfg(settings.load(roe.defaults, 'roe'));
    vanish.set_cfg(settings.load(vanish.defaults, 'vanish'));
    autojoin.set_cfg(settings.load(autojoin.defaults, 'autojoin'));
    tourist.set_cfg(settings.load(tourist.defaults, 'tourist'));
    hivemind.set_cfg(settings.load(hivemind.defaults, 'hivemind'));
    aaev.init();
    aaev.on_config = gui.open_window;
    -- setup options live on that page. Not show_page: it closes settings when that page is already open, and closing
    -- settings ends setup (gui.lua), so Move lists on the Party page saved at once (tester 12-17)
    party.on_setup = function (on) if (on and not (gui.open[1] and gui.page == 'party')) then gui.go('party'); end end;
    aaev.anchor_fn = bar.anchor;   -- docked AAEV chart follows the target bar
    aaev.dock_report = bar.set_dock_h; -- and the bar's downward stack starts under it
    aaev.strip_spot_fn = bar.strip_spot; -- AAEV's strip over / under the target bar
    aaev.strip_report = bar.set_strip;    -- and the bar makes room for it
    gui.on_theme = function (name)
        if (cfg.bar == nil) then return; end
        cfg.bar.theme = name;
        settings.save('bar');
        apply_theme(name);
    end
    gui.on_panel = function (style, alpha)
        if (cfg.bar == nil) then return; end
        theme.set_panel(style, alpha);
        cfg.bar.panel_style, cfg.bar.panel_alpha = theme.panel_style, theme.panel_alpha;
        settings.save('bar');
        aaev.retheme();   -- AAEV plate follows the panel look
    end
    gui.panel_cfg = function () return cfg.bar; end
    gui.report = report;
    gui.alpha = ALPHA_BUILD or MEEB_MENUS;    -- Game UI page: the meeb menus' settings in alpha builds only
    report.set_state(function () -- what's on, for a bug report
        local b, on = cfg.bar or { }, { };
        for _, k in ipairs({ 'timers_on', 'chatlog_on', 'roe_on', 'vanish_on', 'autojoin_on', 'tourist_on', 'hivemind_on', 'goomchat_on', 'zonelines_on', 'show_pool', 'show_sortie', 'show_debuffs', 'show_th',
            'show_sc', 'show_absorb', 'show_sheol' }) do
            if (b[k]) then on[#on + 1] = k; end
        end
        if (cfg.aaev and cfg.aaev.enabled) then on[#on + 1] = 'aaev'; end
        return { 'On: ' .. table.concat(on, ', '), ('Look: %s, %s, UI scale %.2f'):fmt(tostring(theme.current),
            tostring(theme.panel_style), tonumber(theme.ui_scale) or 0) };
    end);
    gui.on_panel_extra = function (save)
        if (cfg.bar == nil) then return; end
        theme.set_panel_extra(cfg.bar);
        aaev.retheme();   -- AAEV plate / border follow (Apply to AAEV)
        if (save) then settings.save('bar'); end
    end
    gui.on_scale = function (v)
        if (cfg.bar == nil) then return; end
        theme.set_ui_scale(v);
        cfg.bar.ui_scale = theme.ui_scale;
        settings.save('bar');
        bar.update_rcache();
        aaev.retheme();   -- AAEV re-measures its window at the new size
    end
    gui.on_look = function (shape, texture, frame)
        if (cfg.bar == nil) then return; end
        theme.set_look(shape, texture, frame);
        cfg.bar.bar_style, cfg.bar.bar_texture, cfg.bar.bar_frame = theme.shape, theme.texture, theme.frame;
        settings.save('bar');
    end
    gui.on_bar_round = function (v, save)
        if (cfg.bar == nil) then return; end
        theme.set_bar_round(v);
        cfg.bar.bar_round = (theme.bar_round ~= nil) and theme.bar_round or -1;
        if (save) then settings.save('bar'); end
    end
    gui.on_apply_all = apply_all;
    hidegame.warn = function (s) print(chat.header(addon.name):append(chat.error(s))); end
    gui.on_copy_from, gui.other_chars = copy_from, other_chars;
    gui.on_starter = starter_command;
    gui.chatlog = chatlog;  -- Battle log page
    chatlog.on_open = function () gui.show_page('chat'); end   -- /bmod
    gui.roe = roe;          -- RoE page
    roe.on_open = function () gui.show_page('roe'); end        -- /roe
    gui.vanish = vanish;    -- Vanish page
    vanish.on_open = function () gui.show_page('vanish'); end  -- /vanish
    gui.autojoin = autojoin;
    autojoin.on_open = function () gui.show_page('autojoin'); end  -- /autojoin
    gui.tourist = tourist;
    tourist.on_open = function () gui.show_page('tourist'); end    -- /tourist
    gui.hivemind = hivemind;
    gui.goomchat = goomchat;
    goomchat.on_open = function () gui.show_page('goomchat'); end  -- /mchat settings
    gui.zonelines = zonelines;
    gui.jobchange = jobchange;
    gui.nofile = nofile; -- its setting on the Job Change page
    gui.shorthand = shorthand;  -- Shorthand page
    jobchange.on_open = function () gui.show_page('jobchange'); end  -- /jc
    hivemind.on_open = function () gui.show_page('hivemind'); end  -- /hivemind
    gui.plates = plates;
    gui.sounds = combatsnd;
    zonelines.on_open = function () gui.show_page('zonelines'); end  -- /zl
    -- first run on this PC: the welcome window, once logged in (modules/gui.lua welcome)
    local welcome_file = ('%s\\config\\addons\\%s\\welcome.txt'):fmt(AshitaCore:GetInstallPath(), addon.name);
    gui.want_welcome = not ashita.fs.exists(welcome_file);
    do   -- had goomui or GoomSwap here (their folders stay after the carry-over): the welcome names the old commands
        local cfgdir = AshitaCore:GetInstallPath() .. '\\config\\addons\\';
        gui.from_goom = ashita.fs.exists(cfgdir .. 'goomui') or ashita.fs.exists(cfgdir .. 'luashitacast\\goomswap');
    end
    gui.char_ok = function () return char_folder() ~= 'defaults'; end
    gui.on_welcome_done = function ()
        local f = io.open(welcome_file, 'w');
        if (f ~= nil) then f:write('shown\n'); f:close(); end
    end
    gui.hotbar = hotbar;   -- Hotbars page
    hotbar.on_open = function () if (not (gui.open[1] and gui.page == 'hotbar')) then gui.show_page('hotbar'); end end   -- from a bar's own menu

    hotbar.set_bar(bar);   -- recast helpers
    -- the settings text (Home > Copy settings) carries the hotbar layout too (dev 12-20); the paster keeps its actions
    require('modules/setshare').EXTRA.hotbar = {
        get = function () return hotbar.layout_get ~= nil and hotbar.layout_get() or nil; end,
        put = function (t) if (hotbar.layout_put == nil) then return false; end return hotbar.layout_put(t); end,
    };
    -- and the battle log's settings, filters and colours (dev 12-21)
    require('modules/setshare').EXTRA.chatlog = {
        get = function ()
            local s, fl, co = chatlog.data();
            if (s == nil) then return nil; end
            return { settings = s, filters = fl, colors = co };
        end,
        dst = function ()
            local s, fl, co = chatlog.data();
            if (s == nil) then return nil; end
            return { settings = s, filters = fl, colors = co };
        end,
        save = function () chatlog.save('settings'); chatlog.save('filters'); chatlog.save('colors'); end,
    };
    settings.register('bar',  'thud_bar_switch',  adopt_bar);
    settings.register('ring', 'thud_ring_switch', adopt_ring);
    settings.register('aaev', 'thud_aaev_switch', adopt_aaev);
    settings.register('minimap', 'thud_map_switch', adopt_map);
    settings.register('roe', 'thud_roe_switch', roe.set_cfg);
    settings.register('vanish', 'thud_vanish_switch', vanish.set_cfg);
    settings.register('autojoin', 'thud_autojoin_switch', autojoin.set_cfg);
    settings.register('tourist', 'thud_tourist_switch', tourist.set_cfg);
    settings.register('hivemind', 'thud_hivemind_switch', hivemind.set_cfg);
    settings.register('goomchat', 'thud_goomchat_switch', goomchat.set_cfg);
    plates.set_cfg(settings.load(plates.defaults, 'plates'));
    settings.register('plates', 'meeb_plates_switch', plates.set_cfg);
    combatsnd.set_cfg(settings.load(combatsnd.defaults, 'combatsnd'));
    settings.register('combatsnd', 'meeb_combatsnd_switch', combatsnd.set_cfg);
    settings.register('zonelines', 'thud_zonelines_switch', zonelines.set_cfg);
    require('modules/gcpace').settle();   -- last: loading is over
end, true));

ashita.events.register('unload', 'thud_unload', function ()
    pcall(perf.stop, true);  -- a recording still running is written
    pcall(hidegame.restore);
    pcall(plates.close);     -- the game's own names show again, and stay
    pcall(cmdmenu.restore);  -- the game's command menu shows again
    pcall(equipwin.restore); -- the game's Equipment menu shows again
    pcall(statwin.restore);  -- and its status page
    pcall(itemwin.restore);  -- and its item / shop lists
    pcall(yesnowin.restore); -- and its yes/no questions
    pcall(choicewin.restore); -- and its NPC choice list
    pcall(npcitem.restore);  -- and its item box
    pcall(aucwin.restore);   -- and its auction list
    pcall(monwin.restore);
    pcall(pagewin.restore);
    pcall(meritwin.restore); -- and its merit menus
    pcall(mirrorwin.restore); -- and its Linkshell / Level Sync / Missions / Quests lists
    pcall(listwin.restore);  -- the game's spell / ability lists show again
    pcall(kiwin.restore);    -- the game's key item window shows again
    pcall(mapwin.restore);   -- the game's map shows again
    pcall(conqwin.restore);  -- the game's Conquest Status / Points boxes show again
    pcall(ctimer.restore); pcall(ctimer.restore_tests);   -- the game's own content count shows again
    pcall(actbar.restore);   -- the game's cast bar shows again
    pcall(winlog.stop);   -- the window log's counts written, its file closed
    pcall(mainwin.restore);  -- and its main menu
    pcall(checkwin.restore); -- and its Check window
    pcall(menulift.restore); -- the game's menus back where it had them
    pcall(poolhide.restore); -- the game's treasure pool window shows again
    pcall(nomacro.move_off, true);  -- the game's code back as it was
    pcall(vanish.unload);  -- shows everyone it hid
    pcall(tourist.unload); -- its picture
    pcall(hivemind.unload); -- tells the other characters this one left
    pcall(goomchat.unload); -- the game's chat log gets every line again
    pcall(fontpick.unload); -- the font previews' text library
    pcall(zonelines.unload); -- its fonts, textures, crests and signs
    pcall(sortie.unload);  -- ends NM tracking
    pcall(minimap.unload); -- frees the map textures
    bar.unload();
    pcall(hotbar.unload);  -- its key binds
    aaev.unload();
    settings.save('bar');
    settings.save('ring');
    settings.save('aaev');
    settings.save('minimap');
end);

-- Every module's packet handler from one registration, in this order, each under its own pcall: an error in one
-- cannot stop the others (it is printed once per module and that handler is then skipped until reload).
local debuffs_on = true;
local PACKET_IN = {
    { 'Target bar',    function (e) bar.packet_in(e); end },
    { 'Rings',         function (e) ring.packet_in(e); end },
    { 'AAEV',          function (e) aaev.packet_in(e); end },
    -- Mob debuffs: 0x028 / 0x029 only while the row is on (Target bar page); zone, merit and job point packets always.
    { 'Mob debuffs',   function (e)
        local on = (cfg.bar == nil) or (cfg.bar.show_debuffs ~= false) or plates.want_debuffs();
        if (on ~= debuffs_on) then
            debuffs_on = on;
            if (not on) then mobdebuff.clear(); end
        end
        if (not on and (e.id == 0x028 or e.id == 0x029)) then return; end
        mobdebuff.packet_in(e);
    end },
    { 'TH / skillchain', function (e)
        local c = cfg.bar;
        mobmarks.packet_in(e, c == nil or c.show_th ~= false or plates.want_th(), c == nil or c.show_sc ~= false or hotbar.burst_hints() or plates.want_chain());
    end },
    { 'Absorb-TP',     function (e) absorb.packet_in(e, cfg.bar == nil or cfg.bar.show_absorb ~= false); end },
    { 'Treasure pool', function (e) pool.packet_in(e); end },
    { 'meeb clock',    function (e) if (e.id == 0x00A or e.id == 0x057) then vclock.packet_in(e); end end },
    { 'Sortie radar',  function (e) sortie.packet_in(e); end },
    { 'Content timer', function (e) if (e.id == 0x075 or e.id == 0x00A) then ctimer.packet_in(e); end end },
    { 'Action bars',   function (e)
        if (e.id == 0x00A) then acts.clear(); elseif (e.id == 0x028 and (actbar.tracking() or plates.want_acts())) then acts.packet_in(e); end
    end },
    { 'Nameplates',    function (e) if (e.id == 0x028 or e.id == 0x00A or e.id == 0x00D or e.id == 0x037) then plates.packet_in(e); end end },
    { 'Combat sounds', function (e) if ((e.id == 0x028 or e.id == 0x029 or e.id == 0x00A) and combatsnd.on()) then combatsnd.packet_in(e); end end },
    { 'meeb Items',    function (e) if (e.id == 0x03C or e.id == 0x105 or e.id == 0x107 or e.id == 0x00A) then itemwin.packet_in(e); end end },
    { 'meeb Check',    function (e) if (e.id == 0x0C9) then checkwin.packet_in(e); end end },
    { 'meeb Status',   function (e) if (e.id == 0x01B or e.id == 0x063 or e.id == 0x113 or e.id == 0x118) then statwin.packet_in(e); end end },
    { 'meeb Network bar', function (e) netbar.packet_in(e); end },
    { 'meeb Points',   function (e) if (e.id == 0x02D) then points.packet_in(e); end end },
    { 'meeb Conquest', function (e) if (e.id == 0x05E or e.id == 0x071) then conqwin.packet_in(e); end end },
    { 'meeb Merits',   function (e) if (e.id == 0x08C or e.id == 0x08D or e.id == 0x00A) then meritwin.packet_in(e); end end },
    { 'meeb party invite', function (e) if (e.id == 0x0DC and (ALPHA_BUILD or MEEB_MENUS)) then invitewin.packet_in(e); end end },
};
local PACKET_OUT = {
    { 'meeb Commands', function (e) cmdmenu.packet_out(e); end },   -- first: it may block a cast the others would count
    { 'Target bar', function (e) bar.packet_out(e); end },
    { 'Action bars', function (e) if (e.id == 0x01A) then acts.packet_out(e); end end },
    { 'Rings',      function (e) ring.packet_out(e); end },
    { 'meeb Network bar', function (e) netbar.packet_out(e); end },
    { 'Treasure pool', function (e) pool.packet_out(e); end },
    { 'meeb Items', function (e) if (e.id == 0x105 or e.id == 0x104) then itemwin.packet_out(e); end end },
};
local function packet_handler(list, kind)
    local off = {};
    local function trace(err) return debug.traceback(tostring(err), 1); end
    -- The handlers get one stand-in for the event per packet: Ashita makes a new copy of the bytes on every read of
    -- e.data / e.data_modified, so a field is read from the event once and kept for the next handlers. Reused table
    -- (cleared each packet); writes go through to the event. No handler keeps the event past its call.
    local cur = nil;
    local P = setmetatable({}, {
        __index = function (t, k) local v = cur[k]; rawset(t, k, v); return v; end,
        __newindex = function (_, k, v) cur[k] = v; end,
    });
    return function (e0)
        for k in pairs(P) do rawset(P, k, nil); end
        cur = e0;
        local e = P;
        for i = 1, #list do
            if (not off[i]) then
                local ok, err = xpcall(list[i][2], trace, e);
                if (not ok) then
                    off[i] = true;
                    report.error(list[i][1] .. ' ' .. kind .. ' handler', err);
                    print(chat.header(addon.name):append(chat.error(('%s %s handler off until reload (/meebui bug to report it):')
                        :fmt(list[i][1], kind))));
                    local n = 0;
                    for line in tostring(err):gmatch('[^\n]+') do
                        n = n + 1;
                        if (n > 8) then break; end
                        print(chat.header(addon.name):append(chat.message((line:gsub('^%s+', ''):gsub('^.-[\\/]addons[\\/]', '')))));
                    end
                end
            end
        end
    end
end
ashita.events.register('packet_in',  'thud_packet_in',  packet_handler(PACKET_IN, 'packet'));
ashita.events.register('packet_out', 'thud_packet_out', packet_handler(PACKET_OUT, 'outgoing packet'));
-- Draw callbacks run guarded: an error turns that one piece off until reload and prints where it happened
-- (message + Lua stack), instead of Ashita unloading all of MeebUI on the first bad frame.
local gameui = require('modules/ui');
local function guard(label, fn, noscale, undo)   -- undo: gives the game's own windows back when it is turned off (dev 12-27: meeb Check stopped, and the game's was left as an empty box)
    local failed = false;
    local function trace(err) return debug.traceback(tostring(err), 1); end
    return function (...)
        if (failed) then return; end
        crumb.begin(label);
        if (not noscale) then theme.scale_begin(); end
        gameui.drawing(true);
        local ok, err = xpcall(fn, trace, ...);
        gameui.drawing(false);
        if (not noscale) then theme.scale_end(); end
        crumb.done();
        if (ok) then return; end
        failed = true;
        if (undo ~= nil) then pcall(undo); end
        report.error(label, err);
        print(chat.header(addon.name):append(chat.error(label .. ' off until reload (/meebui bug to report it):')));
        local n = 0;
        for line in tostring(err):gmatch('[^\n]+') do
            n = n + 1;
            if (n > 10) then break; end
            print(chat.header(addon.name):append(chat.message((line:gsub('^%s+', ''):gsub('^.-[\\/]addons[\\/]', '')))));
        end
    end
end

-- a meeb menu: as guard, its widths as wide as the picked font needs (theme.lua T.wide)
local function menu_guard(label, fn, undo) return guard(label, function () theme.menu_w = true; fn(); end, nil, undo); end

-- the carry-over's line again once logged in (at the game's start the chat may not be there to show it; loaded while
-- logged in, it was seen)
ashita.events.register('load', 'meeb_carry_seen', function ()
    if (char_folder() ~= 'defaults') then carry_note = nil; end
end);
ashita.events.register('d3d_present', 'meeb_carry_note', function ()
    if (carry_note ~= nil and char_folder() ~= 'defaults') then print(carry_note); carry_note = nil; end
end);
ashita.events.register('d3d_present', 'meeb_copied', guard('Copied settings', take_copy, true));
ashita.events.register('d3d_present', 'thud_ring_draw', guard('Rings', function () ring.render(); end, true)); -- world-space, no ImGui text
ashita.events.register('d3d_present', 'meebui_plates_draw', guard('Nameplates', function ()
    if (not plates.on()) then return; end
    local fp = fontpick.push('plates', 1);
    local ok, err = pcall(plates.render, ring);
    fontpick.pop(fp);
    if (not ok) then pcall(plates.restore); error(err, 0); end   -- (turned off by the guard: the game's own names back)
end));
ashita.events.register('d3d_beginscene', 'meebui_plates_scene', function () if (plates.on()) then pcall(plates.scene); end end);
ashita.events.register('d3d_present', 'thud_bar_draw',  guard('Target bar', function ()
    pcall(require('modules/ui').prehide, cfg.bar ~= nil and cfg.bar.menu_prehide == true);   -- (game menus hidden before they draw)
    local fp = bar.text_begin(); -- Target bar > Target > Text: its size and colours
    bar.render(gui.bar_preview(), gui.page == 'content');
    bar.text_end(fp);
end));
ashita.events.register('d3d_present', 'thud_pool_draw', guard('Treasure pool window', function ()
    local fp = pool.text_begin(); -- Content > Treasure pool > Text
    pool.render(gui.open[1] and gui.page == 'content');
    theme.font_pop(fp);
end));
ashita.events.register('d3d_present', 'meebui_boxwin_draw', menu_guard('meeb Delivery Box', function () boxwin.render(); end));
ashita.events.register('d3d_present', 'meebui_macro_draw', menu_guard('meeb Macros', function () macrowin.render(); require('modules/winprobe').update(say); end));
ashita.events.register('d3d_present', 'meebui_equipset_draw', menu_guard('meeb Equipment Sets', function () equipsetwin.render(); end));
ashita.events.register('d3d_present', 'meebui_jobset_draw', menu_guard('meeb Blue Magic / Automaton', function () jobsetwin.render(); end));
ashita.events.register('d3d_present', 'meebui_scan_draw', menu_guard('meeb Widescan', function () scanwin.render(); end));
ashita.events.register('d3d_present', 'meeb_nofile_draw', guard('No MeebSwap file line', function () nofile.render(); end));
ashita.events.register('d3d_present', 'thud_vclock_draw', guard('meeb clock', function () vclock.render(gui.open[1] and gui.page == 'party'); end));
if (ALPHA_BUILD or MEEB_MENUS) then -- the meeb menus: alpha builds only
    ashita.events.register('d3d_present', 'thud_cmd_draw', menu_guard('meeb Commands', function () if (expgate.menus_ok()) then cmdmenu.render(); else pcall(cmdmenu.restore); end end, cmdmenu.restore));
    ashita.events.register('d3d_present', 'thud_equip_draw', menu_guard('meeb equipment', function () if (expgate.menus_ok()) then equipwin.render(); else pcall(equipwin.restore); end end, equipwin.restore));
    ashita.events.register('d3d_present', 'thud_list_draw', menu_guard('meeb list', function () if (expgate.menus_ok()) then listwin.render(); else pcall(listwin.restore); end end, listwin.restore));
    ashita.events.register('d3d_present', 'thud_ki_draw', menu_guard('meeb Key items', function () if (expgate.menus_ok()) then kiwin.render(); else pcall(kiwin.restore); end end, kiwin.restore));
    ashita.events.register('d3d_present', 'thud_main_draw', menu_guard('meeb main menu', function () if (expgate.menus_ok()) then mainwin.render(); else pcall(mainwin.restore); end end, mainwin.restore));
    ashita.events.register('d3d_present', 'thud_check_draw', menu_guard('meeb Check', function () if (expgate.menus_ok()) then checkwin.render(); else pcall(checkwin.restore); end end, checkwin.restore));
    menulift.set_chat(goomchat);
    ashita.events.register('d3d_present', 'thud_lift_draw', guard('meeb menu lift', function () menulift.render(); end, nil, menulift.restore));
    ashita.events.register('d3d_present', 'thud_netbar_draw', guard('meeb Network bar', function () netbar.render(); end));
    ashita.events.register('d3d_present', 'thud_hideplug_tick', guard('meebhide plugin', function () hideplug.tick(); end));
    ashita.events.register('d3d_present', 'thud_points_draw', guard('meeb Points', function () points.render(); end));
    ashita.events.register('d3d_present', 'thud_conq_draw', menu_guard('meeb Conquest', function () conqwin.render(); end, conqwin.restore));
    ashita.events.register('d3d_present', 'thud_mapwin_draw', guard('meeb Map', function () if (expgate.menus_ok()) then mapwin.render(); else pcall(mapwin.restore); end end, nil, mapwin.restore));
    ashita.events.register('d3d_present', 'thud_merit_draw', menu_guard('meeb Merits', function () meritwin.render(); end, meritwin.restore));
    ashita.events.register('d3d_present', 'thud_ctimer_draw', guard('Content timer', function () ctimer.render(); end, nil, ctimer.restore));
    ashita.events.register('d3d_present', 'thud_actbar_draw', guard('meeb action bar', function ()
        local fp = fontpick.push('bar', 1);   -- the target bar's font, MeebUI's text size
        actbar.render();
        fontpick.pop(fp);
    end, nil, actbar.restore));
    ashita.events.register('d3d_present', 'thud_stpick_draw', guard('meeb Switch Target pick', function () stpick.update(); end));
    ashita.events.register('d3d_present', 'thud_trade_draw', guard('meeb Trade frame', function () tradewin.render(); end));
    ashita.events.register('d3d_present', 'thud_poolhide_draw', guard('meeb pool hide', function () poolhide.render(); end, nil, poolhide.restore));
    ashita.events.register('d3d_present', 'thud_bag_draw', menu_guard('meeb Bags', function () if (expgate.menus_ok()) then bagwin.render(); end end));
    ashita.events.register('d3d_present', 'thud_stat_draw', menu_guard('meeb Status', function () if (expgate.menus_ok()) then statwin.render(); else pcall(statwin.restore); end end, statwin.restore));
    ashita.events.register('d3d_present', 'thud_items_draw', menu_guard('meeb Items', function () if (expgate.menus_ok()) then itemwin.render(); else pcall(itemwin.restore); end end, itemwin.restore));
    ashita.events.register('d3d_present', 'thud_yesno_draw', menu_guard('meeb Yes/No', function () if (expgate.menus_ok()) then yesnowin.render(); else pcall(yesnowin.restore); end end, yesnowin.restore));
    ashita.events.register('d3d_present', 'thud_winlog', guard('Window log', function () winlog.update(); end));
    ashita.events.register('d3d_present', 'thud_invite_draw', menu_guard('meeb party invite', function () if (expgate.menus_ok()) then invitewin.render(); end end));
    ashita.events.register('d3d_present', 'thud_choice_draw', menu_guard('meeb Choices', function () if (expgate.menus_ok()) then choicewin.render(); else pcall(choicewin.restore); end end, choicewin.restore));
    -- (after meeb Choices: the box under an open list is that one's)
    ashita.events.register('d3d_present', 'thud_npcitem_draw', menu_guard('meeb item box', function () if (expgate.menus_ok()) then npcitem.render(); else pcall(npcitem.restore); end end, npcitem.restore));
    ashita.events.register('d3d_present', 'thud_monfac_draw', menu_guard('meeb Faculties', function () if (expgate.menus_ok()) then monwin.render(); else pcall(monwin.restore); end end, monwin.restore));
    ashita.events.register('d3d_present', 'thud_pages_draw', menu_guard('meeb pages', function () if (expgate.menus_ok()) then pagewin.render(); else pcall(pagewin.restore); end end, pagewin.restore));
    ashita.events.register('d3d_present', 'thud_auc_draw', menu_guard('meeb Auction House', function () if (expgate.menus_ok()) then aucwin.render(); else pcall(aucwin.restore); end end, aucwin.restore));
    ashita.events.register('d3d_present', 'thud_ask_draw', menu_guard('meeb number box', function () if (expgate.menus_ok()) then askwin.render(); end end));
    ashita.events.register('d3d_present', 'thud_lists_draw', menu_guard('meeb lists', function () if (expgate.menus_ok()) then mirrorwin.update(); mirrorwin.render(); else pcall(mirrorwin.restore); end end, mirrorwin.restore));
end
ashita.events.register('d3d_present', 'thud_sortie_draw', guard('Sortie radar', function () sortie.render(gui.open[1] and gui.page == 'content'); end));
ashita.events.register('d3d_present', 'thud_map_draw',    guard('Minimap', function () minimap.render(); end));
ashita.events.register('d3d_present', 'thud_timers_draw', guard('Timers', function ()
    timers.render(function () settings.save('bar'); end, gui.open[1] and gui.page == 'timers');
end));
ashita.events.register('d3d_present', 'thud_hotbar_draw', guard('Hotbars', function () hotbar.render(gui.open[1]); end));
ashita.events.register('d3d_present', 'thud_goomchat_draw', guard('meebChat', function () goomchat.render(); end));
ashita.events.register('d3d_present', 'thud_exp_draw', guard('Experimental opt-in', function () expgate.render(); end));
ashita.events.register('d3d_present', 'thud_aaev_draw', guard('AAEV', function () aaev.render(); end));
ashita.events.register('d3d_present', 'thud_gui_draw',  guard('Settings window', function () gui.render(cfg, bar, ring, aaev, party); end));
ashita.events.register('d3d_present', 'thud_report_draw', guard('Bug report window', function () report.render(); end));
ashita.events.register('d3d_present', 'thud_gridstrip_draw', guard('Gear grid strip', function () goomswap.strip(snap, bar); end));
ashita.events.register('d3d_present', 'thud_move_draw', guard('Move windows bar', function () goomswap.grid(snap); snap.move_bar(); end));
ashita.events.register('d3d_present', 'thud_hidegame',  guard('Game UI hiding', function () hidegame.apply(cfg.bar); end, true));

-- The version this game runs, for MeebSwap's app (Home > Updates: each box's MeebUI; a reload when it lags the
-- files): config\addons\meebui\running\<Name>.txt, written once per character logged in (checked every 2 s).
local running = { t = 0, name = nil, loaded = os.time() };
ashita.events.register('d3d_present', 'thud_running', report.wrap('Version file', function ()
    local now = os.clock();
    if (now < running.t) then return; end
    running.t = now + 2;
    local mm = AshitaCore:GetMemoryManager();
    local pl, pt = mm:GetPlayer(), mm:GetParty();
    if (pl == nil or pt == nil or pl:GetLoginStatus() ~= 2) then return; end
    local name = pt:GetMemberName(0);
    if (name == nil or name == '' or name == running.name or not name:match('^%w+$')) then return; end
    local dir = AshitaCore:GetInstallPath() .. 'config\\addons\\meebui\\running\\';
    local mk = ashita.fs.create_dir or ashita.fs.create_directory;
    if (mk ~= nil and not ashita.fs.exists(dir)) then pcall(mk, dir); end
    local f = io.open(dir .. name .. '.txt', 'w');
    if (f == nil) then return; end
    f:write(('version %s\nloaded %d\n'):fmt(addon.version, running.loaded));
    f:close();
    running.name = name;
end));

-- /meebui look ...: preset by name or next / prev; shape / texture / frame.
local function look_command(a, b, args)
    if (cfg.bar == nil) then return; end
    local order = theme.PRESET_ORDER;
    if (a == 'next' or a == 'prev') then
        local i = 1;
        for k, n in ipairs(order) do if (n == theme.current) then i = k; end end
        i = (a == 'next') and (i % #order + 1) or ((i - 2) % #order + 1);
        gui.on_theme(order[i]);
    elseif (a ~= nil and theme.known(a) ~= nil) then
        gui.on_theme(theme.known(a));
    elseif (a == 'shape' and b ~= nil) then
        gui.on_look(b, theme.texture, theme.frame);
    elseif (a == 'texture' and b ~= nil) then
        gui.on_look(theme.shape, b, theme.frame);
    elseif (a == 'panel' and b ~= nil) then
        gui.on_panel(b, theme.panel_alpha);
    elseif (a == 'opacity' and tonumber(b) ~= nil) then
        gui.on_panel(theme.panel_style, tonumber(b));
    elseif (a == 'frame') then
        local on = (b == 'on') or (b == nil and not theme.frame);
        gui.on_look(theme.shape, theme.texture, on);
    elseif (a == 'set' and args ~= nil and #args >= 9) then
        -- /meebui look set <preset> <shape> <texture> <frame on|off> <panel> <opacity>: all at once (Apply to all)
        local v = function (i) return args[i]:lower(); end
        if (theme.known(v(4)) == nil or tonumber(args[9]) == nil) then
            say('look set <preset> <shape> <texture> <frame on|off> <panel> <opacity>');
            return;
        end
        gui.on_theme(theme.known(v(4)));
        gui.on_look(v(5), v(6), v(7) == 'on');
        gui.on_panel(v(8), tonumber(args[9]));
    elseif (a ~= nil) then
        local names = {};
        for _, n in ipairs(order) do names[#names + 1] = n; end
        say('Presets: ' .. table.concat(names, ' '));
        return;
    end
    say(('Look: %s | shape %s | texture %s | frame %s | panel %s x%.2f'):fmt(theme.PRESET_LABEL[theme.current] or '?',
        theme.shape, theme.texture, theme.frame and 'on' or 'off', theme.panel_style, theme.panel_alpha));
end

local HELP = {
    '/meebui  (or /mui)              toggle settings window',
    '/meebui help [word]             the Commands page, searched for the word (/meebui help chat: this list)',
    '/meebui bug                     send a bug report to the dev (data collected on the press; no GitHub account or email)',
    '/meebui perf on | off           record what each part of MeebUI costs a frame, for a bug report (a text file in config\\addons\\meebui\\perf)',
    '/meebui setup                   party list setup: drag lists, list options (again = save)',
    '/meebui move                    move windows: unlock every MeebUI window, dragged ones snap together (again = done)',
    '/meebui lowfi | crew            party: low-fi toggle / crew link status',
    '/meebui pool [demo|open|dock]   treasure pool on/off / sample items / full window / summary by the party',
    '/meebui pool mine [item|on|off] lot here, your other characters pass (MultiSend); on = every lot here',
    '/meebui pool trace              chat: each lot / pass sent (game and meeb) and the server\'s answer',
    '/meebui clock [lines]           meeb clock on/off (Vana\'diel time, day, weather) / one line or three',
    '/meebui carryover               goomui\'s settings over MeebUI\'s again (config\\addons\\goomui), then reload',
    '/meebui cmd                     meeb Commands menu on/off (in place of the game\'s command menu)',
    '/meebui cmd open                meeb Commands menu without the game\'s (again: close it)',
    '/meebui cmd reset               meeb Commands menu back where the game\'s menu opens',
    '/meebui equip                   meeb equipment window on/off (in place of the game\'s Equipment menu)',
    '/meebui equip reset             meeb equipment window back where the game\'s menu opens',
    '/meebui list                    meeb Magic / Abilities list on/off (in place of the game\'s lists)',
    '/meebui list reset              meeb Magic / Abilities list back where the game\'s list opens',
    '/meebui ki                      meeb Key items on/off (in place of the game\'s key item window)',
    '/meebui ki open                 meeb Key items without the game\'s window (again: close it)',
    '/meebui ki reset                meeb Key items back where the game\'s window opens',
    '/meebui ki desc <side>          its description: below, above, left, right or detached',
    '/meebui main                    meeb main menu on/off (in place of the game\'s main menu)',
    '/meebui main reset              meeb main menu back beside the game\'s',
    '/meebui main trace              meeb main menu: the game menu\'s raw cursor fields in chat (testing)',
    '/meebui bag                     meeb Bags: what is in each bag (open / close)',
    '/meebui bag reset               meeb Bags back to its first place',
    '/meebui status                  meeb Status: your character page (open / close)',
    '/meebui items                   meeb Items on/off (in place of the game\'s item and shop lists)',
    '/meebui macros                  meeb Macros: the set you are on, by name, and what each macro does (again: closes; reset: its spot)',
    '/meebui blu | pup               meeb Blue Magic / Automaton: set spells or attachments with a click (again: closes; reset: its spot)',
    '/meebui scan                    meeb Widescan on/off (beside the game\'s list: find, nearest first, click tracks)',
    '/meebui items reset             meeb Items / shop list back where the game\'s windows open',
    '/meebui yesno                   meeb Yes/No on/off (in place of the game\'s yes/no questions)',
    '/meebui yesno reset             meeb Yes/No back where the game\'s box opens',
    '/meebui winlog [off]            log each game window the first time it opens (config\\addons\\meebui\\winlog.txt)',
    '/meebui invite                  meeb party invite on/off (in place of the game\'s party / alliance invites)',
    '/meebui choice                  meeb Choices on/off (in place of the game\'s NPC choice lists)',
    '/meebui choice reset            meeb Choices back where the game\'s list opens',
    '/meebui lists                   meeb lists on/off (Linkshell, Level Sync, Missions, Quests, Mog House, Auction, Help, Friends, Titles, Search, Synth History, Emotes)',
    '/meebui lists off|on <group>    one group off/on: linkshell levelsync missions quests moghouse auction help friends titles search synthesis emotes trust',
    '/meebui lists dump [secs]       write open game windows\' buttons to listrows.txt',
    '/meebui main move               meeb main menu: move the game\'s menu off screen (testing, not saved)',
    '/meebui room [on|off]           meeb menus make room for meebChat and each other (list: where each one is)',
    '/meebui lift                    the game\'s menus that meebChat covers move up above it (on/off)',
    '/meebui poolhide                hide the game\'s treasure pool window while MeebUI\'s shows (on/off)',
    '/meebui nethide                 hide the game\'s Network box at the top right (on/off)',
    '/meebui netbar [probe]          meeb Network bar: R from the game, packet bytes in / out (on/off; probe: values near R)',
    '/meebui meebhide on|off         load the meebhide plugin with MeebUI (copied to Ashita\'s plugins folder; needs a recent Ashita)',
    '/meebui points [reset]          EXP/LP+CP+EP tracker (points tracker): EXP, CP, LP and exemplar per hour (on/off; reset: start over)',
    '/meebui conquest                meeb Conquest: region owners, days to tally, conquest points (on/off)',
    '/meebui merits [auto|reset|dump] meeb Merits: merits and job points, all at once (auto: beside the game\'s menus)',
    '/meebui map window [reset]      meeb Map on/off: the whole map in place of the game\'s map (wheel: size)',
    '/meebui timer                   content time left (Odyssey ...) in its own movable panel (on/off)',
    '/meebui timer gauges            the game\'s content gauges (Izzat, Limbus) hidden or shown',
    '/meebui timer dump              the last content message (bars) as it came, for checking',
    '/meebui timer moveoff <id>      test: move a game window off screen and back (ids from /mui cmd probe)',
    '/meebui actbar                  (alpha) meeb action bar in place of the game\'s cast bar (on/off)',
    '/meebui actbar game|ja|party|target|focus   (alpha) one of its parts on/off',
    '/meebui plates                  (alpha) nameplates over enemies: HP, debuffs, buffs, action (on/off)',
    '/meebui plates target|engaged|all   on your target, on enemies fighting your group, or on every enemy near you',
    '/meebui plates up 5 | down 5 | under | above | name | cost   move them, whose name shows, or what they cost',
    '/meebui sounds                  combat sounds: a sound for crits, misses, KOs ... (opens the page)',
    '/meebui modeframes              target bar: a frame colour per mode (pick, Switch Target, focus) (on/off)',
    '/meebui tradeframe [native]     meeb frame and title round the game\'s trade window (native: round Trust Ascension, Merits...)',
    '/meebui look [next|prev|<preset>] colour preset (no word = show current)',
    '/meebui look shape soft|flat|glass | texture none|segmented|striped|quarters|scanline|fade | frame [on|off]',
    '/meebui look panel tinted|dark|clear|framed | opacity <0.25-2>',
    '/meebui sortie [on|off|<A-H|boss>] Sortie radar on/off / set sector by hand',
    '/meebui sortie where  your position and the nearest warp spot (to report a missed sector)',
    '/meebui sortie index <A-H> <nm|bitzer> <n|reset>  fix a wrong NM / Bitzer index',
    '/meebui map [on|off|info|reload] minimap on/off / what it found for this zone / reload its images',
    '/meebui map zoom <1-8> | size <120-600> | edges map|off | floors|drawn|art|sheol on|off | lock',
    '/meebui applyall                copy this character\'s settings (not hotbars) to every character folder',
    '/meebui starter [save|apply]    settings new characters start with: show / save this character\'s / put on this one',
    '/meebui resetspots              every MeebUI window (and the MeebSwap gear grid) back where it starts',
    '/meebui focus [name|clear]      focus target: your target (or the nearest one with that name) on its own panel; again to drop it',
    '/meebui scale <0.5-3>           UI scale: text + sizes of every MeebUI window (small / high-DPI screens)',
    '/meebui font [reset]            the fonts picked; reset: every window back to the default font',
    '/meebui ring                    ring status',
    '/meebui ring on|off|arrow|runes|fade|flip',
    '/meebui ring scale <n> | slices <n>',
    '/meebui ring range on|off|geo|hitbox | base <n> | fill <n>',
    '/meebui cursor [on|off] | style|color|sub <x> | size <n> | float|spin [on|off] | lift <px>',
    '/meebui geo [on|off|buffs|cure|bubble|clear | radius|cap|scan|slices <n>]',
    '/meebui aaev on|off             enable / disable auto-attack chart',
    '/meebui aaev [show|hide|demo|lock|unlock|zone|help ...]',
};
-- a word /mui doesn't know: one line (dev 12-24: it printed all of HELP)
local NO_CMD = '/mui %s: no such command. /mui help lists them.';
-- the meeb menus' commands: alpha builds only (ALPHA_BUILD), out of the help elsewhere
local MENUS = { cmd = true, equip = true, list = true, ki = true, main = true, bag = true, status = true, items = true, yesno = true, choice = true, lift = true, room = true, poolhide = true, nethide = true, netbar = true, points = true, conquest = true, merits = true, timer = true, modeframes = true, tradeframe = true };
if (not (ALPHA_BUILD or MEEB_MENUS)) then
    for i = #HELP, 1, -1 do
        local w = HELP[i]:match('^/meebui (%a+)');
        if (w ~= nil and MENUS[w]) then table.remove(HELP, i); end
    end
end
-- diagnostics: dev / alpha builds only (TEST_BUILD)
local DIAG = { bt = true, tdebug = true, tinfo = true, menudbg = true };
if (TEST_BUILD) then
    for _, l in ipairs({
        '/meebui bt                      (test builds) party: buff timer diagnostics (learned lengths, tracked gains)',
        '/meebui tdebug                  (test builds) party: target-marker diagnostics',
        '/meebui tinfo                   (test builds) target bar: what it reads for your current target',
        '/meebui menudbg                 (test builds) menu panel: a chat line each time it changes',
    }) do HELP[#HELP + 1] = l; end
end

ashita.events.register('command', 'thud_command', report.wrap('Command', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end
    local c = args[1]:lower();
    if (c ~= '/meebui' and c ~= '/mui') then return; end
    e.blocked = true;

    local sub = args[2] and args[2]:lower() or nil;

    if (sub == 'help' and args[3] ~= nil and args[3]:lower() == 'chat') then
        for _, line in ipairs(HELP) do say(line); end
    elseif (sub == 'help') then
        gui.show_commands(table.concat(args, ' ', 3));
    elseif (sub ~= nil and DIAG[sub] and not TEST_BUILD) then
        say(NO_CMD:fmt(sub));
    elseif (sub == nil) then
        gui.toggle();
    elseif (sub == 'perf') then
        local v = args[3] and args[3]:lower() or (perf.on and 'off' or 'on');
        say((v == 'off' or v == 'stop') and perf.stop() or perf.start(plates.counts));
    elseif (party.command(sub)) then
        return;
    elseif (sub == 'focus') then
        local rest = table.concat(args, ' ', 3);
        say(bar.focus((rest:lower() == 'clear' or rest:lower() == 'off') and rest:lower() or rest));
    elseif (sub == 'resetspots') then
        reset_spots();
    elseif (sub == 'ja0') then
        nomacro.move_command(args[3]);
    elseif ((sub == 'move' or sub == 'layout') and args[3] == 'why') then
        snap.why_till = os.clock() + 60;
        if (not snap.all) then snap.toggle(); end
        say('Move windows on. For a minute, a click on a MeebUI window prints why it did or didn\'t start moving.');
    elseif (sub == 'move' or sub == 'layout') then
        say(snap.toggle() and 'Move windows on: drag any MeebUI window, it snaps to the others and the screen edges (Shift: no snap). Done on the bar at the top, or /meebui move again.'
            or 'Move windows off: each window is back to its own lock.');
    elseif (sub == 'carryover') then   -- goomui's settings over MeebUI's again, then a reload (carry_over above)
        local inst = AshitaCore:GetInstallPath():gsub('[\\/]+$', '') .. '\\';
        if (not ashita.fs.exists(inst .. 'config\\addons\\goomui\\')) then
            say('No goomui settings here (config\\addons\\goomui\\): nothing to carry over.');
        else
            os.remove(inst .. 'config\\addons\\meebui\\' .. CARRY);
            say('Carrying goomui\'s settings over MeebUI\'s: MeebUI reloads now.');
            AshitaCore:GetChatManager():QueueCommand(-1, '/addon reload meebui');
        end
    elseif (sub == 'bug' or sub == 'report') then
        report.open();
    elseif (sub == 'pool') then
        local m = pool.command(args[3] and args[3]:lower() or nil, args);
        if (m ~= nil) then say(m); end
    elseif (sub == 'clock') then
        local m = vclock.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (not (ALPHA_BUILD or MEEB_MENUS) and MENUS[sub]) then
        say('The meeb menus (/meebui ' .. sub .. ') are in alpha builds only.');
    elseif (sub == 'cmd') then
        local m = cmdmenu.command(args[3] and args[3]:lower() or nil, args[4]);
        if (m ~= nil) then say(m); end
    elseif (sub == 'equip') then
        local m = equipwin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'list') then
        local m = listwin.command(args[3] and args[3]:lower() or nil, args[4] and table.concat(args, ' ', 4) or nil);   -- (list spell <name of words>)
        if (m ~= nil) then say(m); end
    elseif (sub == 'ki') then
        local m = kiwin.command(args[3] and table.concat(args, ' ', 3):lower() or nil);   -- (ki desc <side>: two words)
        if (m ~= nil) then say(m); end
    elseif (sub == 'status') then
        local m = statwin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'macros') then
        local m = macrowin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'equipsets') then
        local m = equipsetwin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'blu' or sub == 'pup') then
        local m = jobsetwin.command(sub, args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'scan') then
        local m = scanwin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'listprobe' and args[3] ~= nil and args[3]:lower() == 'auto') then say(require('modules/winprobe').set_auto());
    elseif (sub == 'listprobe' and args[3] ~= nil and (args[3]:lower() == 'off' or args[3]:lower() == 'stop')) then
        -- dev 12-25: '/mui listprobe off' and '... stop' were taken as labels and auto stayed on: both end auto (set_auto toggles)
        local WP = require('modules/winprobe');
        local m = WP.set_auto();
        if (m:find(': on', 1, true)) then m = WP.set_auto(); end
        say(m);
    elseif (sub == 'listprobe') then   -- read only: the game's item lists, for meeb's lists (itemwin.list_probe)
        local okp, m = pcall(itemwin.list_probe, args[3], args[4]);
        say(okp and m or ('listprobe failed: ' .. tostring(m)));
        pcall(function () require('modules/winprobe').run(args[3]); end);   -- the auction, synthesis, delivery and friend windows in depth
    elseif (sub == 'items') then
        local m = itemwin.command(args[3] and args[3]:lower() or nil, args[4]);
        if (m ~= nil) then say(m); end
    elseif (sub == 'winlog') then
        local m = winlog.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'invite') then
        local m = invitewin.command();
        if (m ~= nil) then say(m); end
    elseif (sub == 'choice') then
        local m = choicewin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'lists') then
        local m = mirrorwin.command(args[3] and args[3]:lower() or nil, args[4]);
        if (m ~= nil) then say(m); end
    elseif (sub == 'yesno') then
        local m = yesnowin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'bag') then
        local m = bagwin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'main') then
        local m = mainwin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'lift') then
        local m = menulift.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'room') then
        require('modules/room').command(args[3], say);   -- (required here: this function is at LuaJIT's 60 upvalues)
    elseif (sub == 'poolhide') then
        local m = poolhide.command();
        if (m ~= nil) then say(m); end
    elseif (sub == 'nethide') then
        local m = poolhide.net_command();
        if (m ~= nil) then say(m); end
    elseif (sub == 'tradeframe') then
        local m = tradewin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'netbar') then
        local m = netbar.command(args[3] and args[3]:lower() or nil, say);
        if (m ~= nil) then say(m); end
    elseif (sub == 'modeframes') then
        local m = stpick.command();
        if (m ~= nil) then say(m); end
    elseif (sub == 'conquest') then
        local m = conqwin.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'merits') then
        local m = meritwin.command(args[3] and args[3]:lower() or nil, { unpack(args, 4) });
        if (m ~= nil) then say(m); end
    elseif (sub == 'meebhide') then
        local m = hideplug.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'timer') then
        local m = ctimer.command(args[3] and args[3]:lower() or nil, args[4] and args[4]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'actbar') then
        local m = actbar.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'plates') then
        local m = plates.command(args[3] and args[3]:lower() or nil, args[4]);
        if (m ~= nil) then say(m); end
    elseif (sub == 'sounds') then
        gui.show_page('sounds');
    elseif (sub == 'points') then
        local m = points.command(args[3] and args[3]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'sortie') then
        local m = sortie.command(args);
        if (m ~= nil) then say(m); end
    elseif (sub == 'map' and args[3] ~= nil and args[3]:lower() == 'window') then
        local m = mapwin.command(args[4] and args[4]:lower() or nil);
        if (m ~= nil) then say(m); end
    elseif (sub == 'map') then
        for _, line in ipairs(minimap.command(args)) do say(line); end
    elseif (sub == 'applyall') then
        apply_all();
    elseif (sub == 'reloadcfg') then
        reload_all();
    elseif (sub == 'starter') then
        starter_command(args[3] and args[3]:lower() or nil);
    elseif (sub == 'hb') then
        local m = hotbar.command(args);
        if (m ~= nil) then say(m); end
    elseif (sub == 'menudbg') then
        say(bar.menu_debug() and 'Menu panel debug on: a chat line each time it changes. /meebui menudbg: off.' or 'Menu panel debug off.');
    elseif (sub == 'tinfo') then
        for _, line in ipairs(bar.target_info()) do say(line); end
    elseif (sub == 'scale') then
        if (args[3] ~= nil and tonumber(args[3]) ~= nil) then gui.on_scale(tonumber(args[3])); end
        say(('UI scale x%.2f (0.5 - 3). /meebui scale <n>'):fmt(theme.ui_scale));
    elseif (sub == 'font') then
        fontpick.command(args[3] and args[3]:lower() or nil, args[4] and args[4]:lower() or nil);
    elseif (sub == 'look') then
        look_command(args[3] and args[3]:lower() or nil, args[4] and args[4]:lower() or nil, args);
    elseif (sub == 'ring') then
        -- Old /tring layout: args[2] = sub-command. Drop the 'ring' word.
        local a = { args[1] };
        for i = 3, #args do a[#a + 1] = args[i]; end
        ring.command(a);
    elseif (sub == 'geo') then
        ring.command(args);     -- already /tring geo <opt> <val> layout
    elseif (sub == 'cursor') then
        ring.cursor_command(args);
    elseif (sub == 'aaev') then
        local opt = args[3] and args[3]:lower() or nil;
        if (opt == 'on' or opt == 'off') then
            aaev.set_enabled(opt == 'on');
            say('AAEV ' .. opt .. '.');
        elseif (not aaev.enabled() and opt ~= 'config') then
            say('AAEV is off: /meebui aaev on');
        else
            local a = { args[1] };
            for i = 3, #args do a[#a + 1] = args[i]; end
            aaev.command(a);
        end
    else
        say(NO_CMD:fmt(sub));
    end
end));
