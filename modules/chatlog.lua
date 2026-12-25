--[[
* MeebUI battle log: SimpleLog (Battlemod by Byrth, ported to Ashita by Spike2D, MIT: modules/chatlog/LICENSE), sped up,
* inside MeebUI. Off until turned on (Settings > Battle log); /bmod opens that page.
*
*   files ........ modules/chatlog/ (SimpleLog's lib/, configuration / filters / colors defaults), loaded on first use
*   settings UI .. MeebUI's own page (modules/chatpage.lua); SimpleLog's window (lib/ui.lua) is not used
*   globals ...... SimpleLog's code runs in its own environment table (E, falling back to _G): its many globals
*                  (gStatus, gProfileFilter, get_spell ...) stay out of _G
*   settings ..... config/addons/meebui/<Name>_<id>/chatlog/ (MeebUI's Copy settings carries them); the first time,
*                  the character's old config/addons/simplelog/<Name>_<id>/ files are copied in
*   events ....... registered on start, unregistered on stop; each call guarded by report.wrap (printed once, a crash
*                  file saved, the rest of MeebUI goes on)
*
* Not done here (SimpleLog does it on Ashita 4.3+): addon_feature.use_packet_chunks, as it would change how MeebUI's
* own packet events arrive.
]]--

require('common');
local chat = require('chat');

local bit = require('bit');
local M = { };
local GOOM = addon.name;
local DIR = ('%s\\modules\\chatlog\\'):fmt(addon.path);
local E = nil;      -- SimpleLog's environment, made on first start
local on = false;

local function make_env()
    local env = { };
    for k, v in pairs(_G) do rawset(env, k, v); end   -- builtins at hand (no metatable hop); later ones via __index
    setmetatable(env, { __index = _G });
    env.addon = { name = 'simplelog', author = 'Created by Byrth, Ported by Spiken', version = '0.1.3',
        desc = 'Combat log Parser', link = 'https://github.com/Spike2D/SimpleLog', path = addon.path,
        instance = addon.instance };
    env.SL_DIR = DIR;
    env.SL_FOLDER = function (name, id)
        return ('%sconfig\\addons\\%s\\%s_%u\\chatlog\\'):fmt(AshitaCore:GetInstallPath(), GOOM, name, id);
    end
    local loaded = { };
    -- SimpleLog's own files (lib\..., configuration) from modules/chatlog, in this environment; anything else as usual
    env.require = function (name)
        local r = loaded[name];
        if (r ~= nil) then return r; end
        local path = DIR .. name .. '.lua';
        if (not ashita.fs.exists(path)) then return require(name); end
        local fn, err = loadfile(path);
        if (fn == nil) then error(err, 2); end
        setfenv(fn, env);
        r = fn();
        if (r == nil) then r = true; end
        loaded[name] = r;
        return r;
    end
    return env;
end

-- SimpleLog's simplelog.lua, minus its event registrations (start / stop below)
local function boot(env)
    local req = env.require;
    req('lib\\constants');
    env.chat = require('chat');
    env.UTF8toSJIS = req('lib\\shift_jis');
    env.res_actmsg = req('lib\\res\\action_messages');
    -- the 1.4 MB grammar table loads on first use (non-simplify item messages)
    env.res_igramm = setmetatable({ }, { __index = function (t, k)
        local data = req('lib\\res\\items_grammar');
        setmetatable(t, { __index = data });
        return data[k];
    end });
    env.res_skills = req('lib\\res\\skills');
    env.gDefaultSettings = req('configuration');
    env.gStatus = req('lib\\profilehandler');
    env.gFuncs = req('lib\\functions');
    env.gFileTools = req('lib\\filetools');
    env.gCommandHandlers = req('lib\\commandhandlers');
    env.gTextHandlers = req('lib\\texthandlers');
    env.gPacketHandlers = req('lib\\packethandlers');
    env.gActionHandlers = req('lib\\actionhandlers');
    -- lines whose colour in action_messages.lua doesn't say what they are (56 = "good" is also on kills, dispels, enemy
    -- status moves and plain "uses X"). The second line of an area move takes its first line's kind (constants.lua message_map).
    local GKIND = { };
    for kind, ids in pairs({
        defeat = { 20, 113, 406, 605, 646 },                       -- falls to the ground
        miss   = { 14, 31, 32, 70, 282, 535 },                     -- shadows, dodge, parry, evade
        debuff = { 142, 242, 270, 277, 279, 652, 776,              -- "is <status>" and stats down, TP loss, chainbound
            231, 342, 344, 362, 363, 405, 431, 757, 792 },         -- effects removed (Dispelga ...), TP reduced
        melee  = { 33, 536 },                                      -- counter, retaliation
        cast   = { 3, 327, 716 },                                  -- starts casting
        ready  = { 43, 326, 675 },                                 -- readies a move
        [0]    = { 42, 101, 109, 135, 221, 309, 316, 418, 734 },   -- plain "casts / uses X": by the kind of action
    }) do for _, id in ipairs(ids) do GKIND[id] = kind; end end
    -- meebChat: action lines go to it straight, tagged with a glyph kind, while it takes the game's lines
    env.gGlyph = function (cat, id, unknown)
        local r = env.res_actmsg[id];
        if (r == nil) then return nil; end
        local en, col = r.en or '', r.color;
        if (en:find('^Skillchain')) then return 'sc'; end
        if (en:find('Magic Burst', 1, true) or (type(unknown) == 'number' and bit.band(unknown, 4) == 4)) then return 'mb'; end
        if (en:find('defeat', 1, true)) then return 'defeat'; end
        if (en:find('drain', 1, true)) then return 'drain'; end   -- HP / MP / TP / effects taken from the target
        local own = GKIND[id];
        if (own ~= nil and own ~= 0) then return own; end
        if (own == 0) then col = nil; end
        if (col == 'M') then return 'miss'; end
        if (col == 'R') then return 'resist'; end
        if (col == 'H') then return 'heal'; end
        if (col == 'B' or col == 56 or col == 60) then return 'buff'; end
        if (col == 'DB' or col == 57 or col == 61) then return 'debuff'; end
        if ((cat == 1 or cat == 2) and en:find('critical hit', 1, true)) then return 'crit'; end
        if (cat == 1) then return 'melee'; end
        if (cat == 2) then return 'ranged'; end
        if (cat == 3 or cat == 11) then return 'ws'; end
        if (cat == 4) then return (col == 'D') and 'nuke' or 'spell'; end
        if (cat == 6 or cat == 13 or cat == 14 or cat == 15) then return 'ja'; end
        return nil;
    end
    env.gEmit = function (color, message, glyph, to)
        local gc = package.loaded['modules/goomchat'];
        if (type(gc) == 'table' and gc.take_combat ~= nil) then
            local ok, took = pcall(gc.take_combat, color, message, glyph, to);
            if (ok and took) then return; end
        end
        AshitaCore:GetChatManager():AddChatMessage(color, false, message);
    end
    -- /bmod: MeebUI's Battle log page (M.on_open, set by meebui.lua) in place of SimpleLog's window
    env.gConfig = { toggle_menu = function (t) if (t == 1 and M.on_open ~= nil) then M.on_open(); end end };
    env.gProfileSettings = nil;
    env.gProfileFilter = nil;
    env.gProfileColor = nil;
end

local function guarded(name, fn) return require('modules/report').wrap('Battle log (' .. name .. ')', fn); end

local EVENTS = {
    { 'text_in', 'goomui_chatlog_text', function (e) E.gTextHandlers.HandleIncomingText(e); end },
    { 'packet_in', 'goomui_chatlog_pin', function (e) E.gPacketHandlers.HandleIncomingPacket(e); end },
    { 'packet_out', 'goomui_chatlog_pout', function (e) E.gPacketHandlers.HandleOutgoingPacket(e); end },
    { 'command', 'goomui_chatlog_cmd', function (e) E.gCommandHandlers.HandleCommand(e); end },
};

-- registered once at MeebUI's load (before meebChat's) and idle while off: start / stop can run inside a packet_in
-- callback (character switch at login), where registering an event made Ashita call a nil handler.
for _, ev in ipairs(EVENTS) do
    local fn = guarded(ev[1], ev[3]);
    ashita.events.register(ev[1], ev[2], function (e)
        if (e.id == 0x0029 and ev[1] == 'packet_in') then   -- meebChat: whose effect wears off, before the line is written
            local gc = package.loaded['modules/goomchat'];
            if (type(gc) == 'table' and gc.wear_note ~= nil) then pcall(gc.wear_note, e); end
        end
        if (on and E ~= nil) then fn(e); end
    end);
end

function M.start()
    if (on) then return true; end
    if (E == nil) then
        local env = make_env();
        local ok, err = pcall(boot, env);
        if (not ok) then
            print(chat.header('meebLog'):append(chat.error('Did not load: ' .. tostring(err))));
            return false;
        end
        E = env;
    end
    on = true;
    guarded('load', function () E.gStatus.Init(); end)();   -- (MeebUI is loaded already: its 'load' has passed)
    return true;
end

function M.stop()
    if (not on) then return; end
    on = false;
end

function M.running() return on; end

-- after MeebUI's Copy settings put new files in this character's chatlog folder
function M.reload()
    if (on and E ~= nil) then guarded('reload', function () E.gStatus.AutoLoadProfile(); end)(); end
end

----------------------------------------------------------------------------------------------------
-- Settings for MeebUI's Battle log page (modules/chatpage.lua). Each change is saved at once.
----------------------------------------------------------------------------------------------------
-- settings (mode / lang), filters, colours, SimpleLog's status (folder, job, filter file); nil when not running
function M.data()
    if (not on or E == nil or E.gProfileSettings == nil) then return nil; end
    return E.gProfileSettings, E.gProfileFilter, E.gProfileColor, E.gStatus;
end

-- a table as Lua text, keys sorted (T{ } so SimpleLog's T methods work on what it loads)
local function ser(v, ind, out)
    local tv = type(v);
    if (tv == 'table') then
        local keys = { };
        for k in pairs(v) do keys[#keys + 1] = k; end
        table.sort(keys, function (a, b) return tostring(a) < tostring(b); end);
        out[#out + 1] = 'T{\n';
        for _, k in ipairs(keys) do
            local key = (type(k) == 'string' and k:match('^[%a_][%w_]*$')) and k or ('[%s]'):fmt(type(k) == 'string' and ('%q'):fmt(k) or tostring(k));
            out[#out + 1] = ind .. '    ' .. key .. ' = ';
            ser(v[k], ind .. '    ', out);
            out[#out + 1] = ',\n';
        end
        out[#out + 1] = ind .. '}';
    elseif (tv == 'string') then
        out[#out + 1] = ('%q'):fmt(v);
    else
        out[#out + 1] = tostring(v);
    end
end

local function write(path, tbl)
    local out = { '-- MeebUI battle log (SimpleLog format)\nreturn ' };
    ser(tbl, '', out);
    out[#out + 1] = ';\n';
    local f = io.open(path, 'w');
    if (f == nil) then return false; end
    f:write(table.concat(out));
    f:close();
    return true;
end

local FILES = { settings = 'config.lua', colors = 'chat_colors.lua' };

-- what: 'settings' | 'filters' | 'colors'. Not when SimpleLog fell back on its built-in defaults (a file did not
-- load): those would overwrite the character's file.
function M.save(what)
    local s, fl, co, st = M.data();
    if (s == nil or E.static_config or st.SettingsFolder == nil) then return false; end
    E.gFileTools.CreateDirectories(st.SettingsFolder);
    if (what == 'filters') then
        return write(st.SettingsFolder .. (st.CurrentFilters or 'default_filters.lua'), fl);
    end
    return write(st.SettingsFolder .. FILES[what], (what == 'colors') and co or s);
end

function M.saving_off() return E ~= nil and E.static_config == true; end

-- this job's filter file name (e.g. COR.lua)
function M.job_file()
    local _, _, _, st = M.data();
    if (st == nil) then return nil; end
    return ('%s.lua'):fmt(AshitaCore:GetResourceManager():GetString('jobs.names_abbr', st.PlayerJob) or '?');
end

-- filters for this job only (on: the current filters copied to <JOB>.lua; off: that file removed, back to the
-- default filters)
function M.set_job_filters(want)
    local _, fl, _, st = M.data();
    local name = M.job_file();
    if (fl == nil or name == nil or st.SettingsFolder == nil) then return; end
    local path = st.SettingsFolder .. name;
    if (want) then
        if (write(path, fl)) then st.CurrentFilters = name; end
    else
        os.remove(path);
        st.LoadFilters();
    end
end

-- the colour as SimpleLog writes it (lib/functions.lua ColorIt): 256-508 = 0x1E (n - 254, 4 shown as 3), 1-255 =
-- 0x1F n, 0 = the game's own colour
function M.colour_text(n, text)
    n = tonumber(n) or 0;
    if (n >= 256 and n < 509) then
        n = n - 254;
        if (n == 4) then n = 3; end
        return chat.color1(n, text);
    elseif (n > 0) then
        return chat.color2(n, text);
    end
    return text;
end

-- a line in the chat log in that colour (FFXI's chat colours come from the game client: only the chat log shows them)
function M.sample(n, label)
    AshitaCore:GetChatManager():AddChatMessage(6, false,
        ('Battle log colour %s: %s'):fmt(tostring(n), M.colour_text(n, label .. ' sample text')));
end

-- the colours SimpleLog's colour test lists (1-262, less repeats / unusable ones: lib/constants.lua)
function M.colour_list()
    if (E == nil) then return { }; end
    local out = { };
    for n = 1, 262 do
        if (not E.color_redundant:contains(n) and not E.black_colors:contains(n)) then out[#out + 1] = n; end
    end
    return out;
end

-- every colour from that list in the chat log, 16 to a line (SimpleLog's Color Test)
function M.colour_test()
    local line, k = { }, 0;
    for _, n in ipairs(M.colour_list()) do
        line[#line + 1] = M.colour_text(n, ('%03d'):fmt(n));
        k = k + 1;
        if (k == 16) then
            AshitaCore:GetChatManager():AddChatMessage(6, false, table.concat(line, ' '));
            line, k = { }, 0;
        end
    end
    if (k > 0) then AshitaCore:GetChatManager():AddChatMessage(6, false, table.concat(line, ' ')); end
end

-- Colour schemes: two built in (SimpleLog's defaults, the game's own) and the player's own, saved for every character
-- in config/addons/meebui/battlelog_colours.lua (name -> { key = number })
local SCHEMES = ('%sconfig\\addons\\%s\\battlelog_colours.lua'):fmt(AshitaCore:GetInstallPath(), GOOM);
local function load_lua(path)
    local fn = loadfile(path);
    if (fn == nil) then return nil; end
    local ok, r = pcall(fn);
    return (ok and type(r) == 'table') and r or nil;
end
function M.default_colours() return load_lua(DIR .. 'colors.lua') or T{ }; end
local own_c, names_c = nil, nil   -- (read once; saving or deleting reads it again)
function M.schemes()
    if (own_c == nil) then
        own_c, names_c = load_lua(SCHEMES) or T{ }, { };
        for k, v in pairs(own_c) do
            if (type(k) == 'string' and type(v) == 'table') then names_c[#names_c + 1] = k; end
        end
        table.sort(names_c, function (a, b) return a:lower() < b:lower(); end);
    end
    return own_c, names_c;
end
function M.save_scheme(name, co)
    local own = M.schemes();
    local t = T{ };
    for k, v in pairs(co) do if (type(v) == 'number') then t[k] = v; end end
    own[name] = t;
    ashita.fs.create_directory(('%sconfig\\addons\\%s\\'):fmt(AshitaCore:GetInstallPath(), GOOM));
    local ok = write(SCHEMES, own);
    own_c = nil;
    return ok;
end
function M.delete_scheme(name)
    local own = M.schemes();
    own[name] = nil;
    local ok = write(SCHEMES, own);
    own_c = nil;
    return ok;
end
-- a scheme onto this character's colours (only the keys it has), saved, and a line per group in chat showing it
function M.use_scheme(co, from, groups)
    for k, v in pairs(from) do if (co[k] ~= nil and type(v) == 'number') then co[k] = v; end end
    M.save('colors');
    M.show_colours(co, groups);
end
-- this character's colours as other characters' battle log colours (root: '...\meebui\', dirs: folder -> true).
-- Returns how many were written.
function M.copy_colours(co, root, dirs)
    local t, n = T{ }, 0;
    for k, v in pairs(co) do if (type(v) == 'number') then t[k] = v; end end
    for dir in pairs(dirs) do
        local d = ('%s%s\\chatlog\\'):fmt(root, dir);
        ashita.fs.create_directory(d);
        if (write(d .. 'chat_colors.lua', t)) then n = n + 1; end
    end
    return n;
end
-- a line per group in chat: each row's name in its colour
function M.show_colours(co, groups)
    for _, g in ipairs(groups or { }) do
        local parts = { };
        for _, r in ipairs(g[2]) do parts[#parts + 1] = M.colour_text(co[r[1]], r[2]); end
        AshitaCore:GetChatManager():AddChatMessage(6, false, g[1] .. ': ' .. table.concat(parts, ', '));
    end
end

return M;
