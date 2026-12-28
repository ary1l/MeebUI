--[[
* MeebUI: starter settings. A new character's settings files start from MeebUI's defaults with a starter set laid
* over them: one player's own settings (/meebui starter save), their window positions and UI scale scaled from that
* player's screen to this one. A character that has its files keeps them; /meebui starter apply puts the starter on it.
*
* The starter is config/addons/meebui/starter.lua when there is one (/meebui starter save writes it), else starter.lua
* in the addon folder (shipped with MeebUI). It holds the screen it was saved on and, per settings file (bar, ring,
* aaev, settings = party list, minimap), the settings that differ from MeebUI's defaults, plus every window position
* and the UI scale. Character state is left out (SKIP: map zooms, import flags, Sortie index fixes, multibox keys).
*
* Scaling to this screen (Ashita's scaling lib: the game's window resolution, which is ImGui's screen):
* - UI scale (every MeebUI size and font): times this screen's height / the saved screen's height, so MeebUI keeps its
*   share of the screen's height (0.5 - 3).
* - Windows keep to the side of the screen their centre was in: left, middle or right third (top, middle, bottom for
*   y). The gap to that edge, or the centre's offset from the screen's centre, changes as the UI scale did, so a
*   window's size and its gap stay in step. On a screen of the same shape (16:9 to 16:9) that is every position times
*   the resolution change; on a wider or narrower one, windows at the sides stay at the sides. Then each window is
*   kept on screen, as far as it was on the saved screen. The three party lists move as one, by the party list's side.
* - The AAEV chat strip (when not auto): X and width times the width change (as its auto values, a share of the
*   screen's width), height and gap to the bottom times the height change.
* Window sizes here are close, not exact (several windows size to their content): they only pick the side and keep
* the window on screen.
--]]

require('common');
local chat    = require('chat');
local scaling = require('scaling');

local M = {};
local floor, min, max = math.floor, math.min, math.max;

-- Every settings file MeebUI writes per character (settings = party list), in the starter's order.
M.ALIASES = { 'bar', 'ring', 'aaev', 'settings', 'minimap' };

-- Not in a starter, and kept as they are by apply: character state, and choices made per box of a multibox setup.
local SKIP = {
    bar      = { migrated = true, pool_open = true, pool_mine = true, sortie_idx = true },
    ring     = { migrated = true, geo_indi_jp = true },
    aaev     = { migrated = true },
    settings = { lowfi = true, crewPort = true },
    minimap  = { zooms = true },
};

-- Saved even where they equal MeebUI's defaults: they are scaled to the screen, the defaults are not.
local ALWAYS = {
    bar      = { 'pos_x', 'pos_y', 'pool_x', 'pool_y', 'sortie_x', 'sortie_y', 'timers_x', 'timers_y', 'vclock_x',
                 'vclock_y', 'ui_scale' },
    aaev     = { 'ChartStartX', 'ChartStartY', 'PetChartStartX', 'PetChartStartY', 'StripX', 'StripW', 'StripH',
                 'StripBottom' },
    settings = { 'party', 'alliance1', 'alliance2' },
    minimap  = { 'x', 'y' },
};

local function num(v, d) return tonumber(v) or d; end

-- Windows by their top-left corner (keys), and their size at UI scale u from the settings s they belong to.
local WINDOWS = {
    bar = {
        { 'pos_x', 'pos_y', function (s, u) return (num(s.bar_width, 400) + 16) * u, 32 * u; end },  -- target panel
        { 'pool_x', 'pool_y', function (s, u) return 300, 120 * u; end },        -- treasure pool (pool.lua WIDTH)
        { 'sortie_x', 'sortie_y', function (s, u) return 230 * u + 16, 80 * u; end }, -- Sortie radar
        { 'timers_x', 'timers_y', function (s, u) return (num(s.timers_w, 200) + 16) * u, 240 * u; end }, -- buff list
        { 'vclock_x', 'vclock_y', function (s, u) return 180 * u, 28 * u; end },  -- Vana'diel clock
    },
    aaev = {
        { 'ChartStartX', 'ChartStartY', function (s, u)
            return num(s.ChartWidth, 100) * u + 10, num(s.ChartHeight, 43) * u + 8; end },
        { 'PetChartStartX', 'PetChartStartY', function (s, u)
            return num(s.PetChartWidth, 100) * u + 10, num(s.PetChartHeight, 43) * u + 8; end },
    },
    minimap = {
        { 'x', 'y', function (s, u) local w = num(s.size, 220) * u + 2; return w, w; end },
    },
};

-- A party list's size at UI scale u, as modules/party.lua's listSize (lists with bars).
local LISTS = { 'party', 'alliance1', 'alliance2' };
local function list_size(s, key, u)
    local L = s[key];
    local sc = num(type(L) == 'table' and L.scale or nil, 1) * u;
    local bw = num(s.barW, 200);
    if (key == 'party') then return (56 + bw) * sc, 300 * sc; end
    return (34 + floor(bw * 0.85)) * sc, 156 * sc;
end

-------------------------------------------------------------------------------
-- tables
-------------------------------------------------------------------------------
local function is_list(t)
    local n = #t;
    if (n == 0) then return false; end
    for k in pairs(t) do
        if (type(k) ~= 'number' or k < 1 or k > n or k ~= floor(k)) then return false; end
    end
    return true;
end

-- Deep copy of settings data: number and string keys; number, string, boolean and table values (others dropped).
local function copy(v)
    if (type(v) ~= 'table') then return v; end
    local t = T{ };
    for k, x in pairs(v) do
        local tk, tx = type(k), type(x);
        if ((tk == 'number' or tk == 'string') and (tx == 'number' or tx == 'string' or tx == 'boolean' or tx == 'table')) then
            t[k] = copy(x);
        end
    end
    return t;
end

local function same(a, b)
    if (type(a) ~= 'table' or type(b) ~= 'table') then return a == b; end
    for k, v in pairs(a) do if (not same(v, rawget(b, k))) then return false; end end
    for k in pairs(b) do if (rawget(a, k) == nil) then return false; end end
    return true;
end

-- A table MeebUI's defaults hold empty (a list such as the party list's buff filters) or as a list (a colour) is
-- taken whole; other tables key by key.
local function whole(dv) return next(dv) == nil or is_list(dv); end

-- Lays the starter's values s over MeebUI's defaults d: keys d has (and skip does not), values of the same type.
local function overlay(d, s, skip)
    for k, v in pairs(s) do
        local dv = rawget(d, k);
        if (dv ~= nil and type(v) == type(dv) and not (skip and skip[k])) then
            if (type(v) ~= 'table') then
                d[k] = v;
            elseif (whole(dv)) then
                d[k] = copy(v);
            else
                overlay(dv, v);
            end
        end
    end
end

-- The settings s holds that differ from MeebUI's defaults d (keys d has, values of the same type), or nil.
local function diff(s, d, skip)
    local out = nil;
    for k, dv in pairs(d) do
        local v = rawget(s, k);
        if (not (skip and skip[k]) and v ~= nil and type(v) == type(dv)) then
            local o = nil;
            if (type(v) ~= 'table') then
                if (v ~= dv) then o = v; end
            elseif (whole(dv)) then
                if (not same(v, dv)) then o = copy(v); end
            else
                o = diff(v, dv);
            end
            if (o ~= nil) then
                out = out or { };
                out[k] = o;
            end
        end
    end
    return out;
end

local function count(t)
    local n = 0;
    for _, v in pairs(t) do
        if (type(v) == 'table' and not is_list(v) and next(v) ~= nil) then n = n + count(v); else n = n + 1; end
    end
    return n;
end

-------------------------------------------------------------------------------
-- scaling
-------------------------------------------------------------------------------
-- From the starter's screen to this one. Not known (either screen size missing): nothing is scaled.
local function factors(st)
    local sc = (type(st.screen) == 'table') and st.screen or { };
    local bar = (type(st.bar) == 'table') and st.bar or { };
    local W0, H0 = num(sc.w, 0), num(sc.h, 0);
    local W1, H1 = num(scaling.window.w, 0), num(scaling.window.h, 0);
    local u0 = max(0.5, min(3, num(bar.ui_scale, 1)));   -- 1: MeebUI's default (bar.lua), for a starter without it
    local f = { W0 = W0, H0 = H0, W1 = W1, H1 = H1, u0 = u0, u1 = u0, k = 1, rx = 1, ry = 1, known = false };
    if (W0 > 0 and H0 > 0 and W1 > 0 and H1 > 0) then
        f.known, f.rx, f.ry = true, W1 / W0, H1 / H0;
        f.u1 = max(0.5, min(3, u0 * f.ry));
        f.k = f.u1 / u0;
    end
    return f;
end

-- The side a window keeps to, by its centre c on a screen side S0 long (S1 here), as o in: new = o + old * k.
local function side(c, S0, S1, k)
    if (c < S0 / 3) then return 0; end                  -- left / top: its gap to that edge times k
    if (c > S0 * 2 / 3) then return S1 - S0 * k; end    -- right / bottom
    return (S1 - S0 * k) / 2;                           -- middle: its offset from the screen's centre times k
end

-- New position of a window at p, d long, on a saved screen side S0 long. Kept on screen as far as it was on the
-- saved screen: a window that ran off an edge there may run off by as much (times k) here.
local function place(p, o, k, d, S0, S1)
    local q = min(o + p * k, S1 - min(d, S0 - p) * k);
    if (p >= 0) then q = max(0, q); end
    return floor(q + 0.5);
end

local function scale(alias, d, s, f)
    if (alias == 'bar') then d.ui_scale = f.u1; end
    if (not f.known) then return; end
    local k = f.k;
    for _, w in ipairs(WINDOWS[alias] or { }) do
        local xk, yk = w[1], w[2];
        if (type(s[xk]) == 'number' and type(s[yk]) == 'number') then
            local ww, wh = w[3](d, f.u0);
            d[xk] = place(s[xk], side(s[xk] + ww / 2, f.W0, f.W1, k), k, ww, f.W0, f.W1);
            d[yk] = place(s[yk], side(s[yk] + wh / 2, f.H0, f.H1, k), k, wh, f.H0, f.H1);
        end
    end
    if (alias == 'aaev') then
        -- chat strip: -1 = auto (a share of the screen's width), left as it is
        if (type(s.StripX) == 'number' and s.StripX >= 0) then d.StripX = floor(s.StripX * f.rx + 0.5); end
        if (type(s.StripW) == 'number' and s.StripW > 0) then d.StripW = floor(s.StripW * f.rx + 0.5); end
        if (type(s.StripH) == 'number') then d.StripH = max(8, min(40, floor(s.StripH * f.ry + 0.5))); end
        if (type(s.StripBottom) == 'number') then d.StripBottom = max(0, floor(s.StripBottom * f.ry + 0.5)); end
    elseif (alias == 'settings') then
        -- -1 = auto (modules/party.lua places it), left as it is
        local function at(L) return type(L) == 'table' and type(L.x) == 'number' and type(L.y) == 'number'
            and L.x >= 0 and L.y >= 0; end
        local ox, oy = nil, nil;
        if (at(s.party)) then
            local w, h = list_size(d, 'party', f.u0);
            ox, oy = side(s.party.x + w / 2, f.W0, f.W1, k), side(s.party.y + h / 2, f.H0, f.H1, k);
        end
        for _, key in ipairs(LISTS) do
            local L, D = s[key], d[key];
            if (at(L) and type(D) == 'table') then
                local w, h = list_size(d, key, f.u0);
                D.x = place(L.x, ox or side(L.x + w / 2, f.W0, f.W1, k), k, w, f.W0, f.W1);
                D.y = place(L.y, oy or side(L.y + h / 2, f.H0, f.H1, k), k, h, f.H0, f.H1);
            end
        end
    end
end

-- MeebUI's own defaults (spots in the modules, not from a starter) are laid out on a 1920x1080 screen. On any other
-- (1440p, 4K, ultrawide) they are scaled as a starter is: the UI scale goes with the screen's height, windows keep
-- to their side of the screen and stay on it.
local REF = { w = 1920, h = 1080 };
local function ref()
    local W1, H1 = num(scaling.window.w, 0), num(scaling.window.h, 0);
    if (W1 <= 0 or H1 <= 0) then return nil; end
    return W1, H1, max(0.5, min(3, H1 / REF.h));
end
-- A default spot x, y (top-left corner of a window w x h at UI scale 1, on the 1920x1080 screen) on this screen.
function M.fit(x, y, w, h)
    local W1, H1, k = ref();
    if (k == nil) then return x, y; end
    return place(x, side(x + w / 2, REF.w, W1, k), k, w, REF.w, W1),
        place(y, side(y + h / 2, REF.h, H1, k), k, h, REF.h, H1);
end
-- The UI scale MeebUI starts at on this screen (1 on a 1080-high one).
function M.fit_scale() local _, _, k = ref(); return k or 1; end

-- Every default spot of alias the starter s (nil: none) does not set: from MeebUI's own (p) to this screen.
local CHAT_WINS = { '', '2', '3', '4' };
local function fit_rest(alias, d, s, p)
    local W1, H1, k = ref();
    if (k == nil) then return; end
    if (alias == 'bar' and not (s ~= nil and type(s.ui_scale) == 'number')) then d.ui_scale = k; end
    for _, w in ipairs(WINDOWS[alias] or { }) do
        local xk, yk = w[1], w[2];
        local set = (s ~= nil and type(s[xk]) == 'number' and type(s[yk]) == 'number');
        if (not set and type(p[xk]) == 'number' and type(p[yk]) == 'number') then
            local ww, wh = w[3](p, 1);
            d[xk], d[yk] = M.fit(p[xk], p[yk], ww, wh);
        end
    end
    if (alias == 'goomchat' and type(p.x) == 'number' and type(p.w) == 'number') then
        -- meebChat's windows move as one, by window 1's side; their sizes go with the UI scale
        local ox, oy = side(p.x + p.w / 2, REF.w, W1, k), side(p.y + p.h / 2, REF.h, H1, k);
        for _, n in ipairs(CHAT_WINS) do
            local xk, yk, wk, hk = 'x' .. n, 'y' .. n, 'w' .. n, 'h' .. n;
            local x, y, w, h = p[xk], p[yk], p[wk], p[hk];
            if (type(x) == 'number' and type(y) == 'number' and type(w) == 'number' and type(h) == 'number') then
                d[xk], d[yk] = place(x, ox, k, w, REF.w, W1), place(y, oy, k, h, REF.h, H1);
                d[wk], d[hk] = floor(w * k + 0.5), floor(h * k + 0.5);
            end
        end
    end
end

-------------------------------------------------------------------------------
-- the starter file
-------------------------------------------------------------------------------
local data, data_path, loaded = nil, nil, false;
local pristine, defs = { }, { };   -- per alias: MeebUI's own defaults (a copy), the module's defaults table

local function warn(s) print(chat.header(addon.name):append(chat.error(s))); end

function M.config_path()
    return ('%s\\config\\addons\\%s\\starter.lua'):fmt(AshitaCore:GetInstallPath(), addon.name);
end
local function shipped_path() return ('%s\\starter.lua'):fmt(addon.path); end

-- A starter file: Lua returning a table, run with no globals.
local function read(path)
    if (not ashita.fs.exists(path)) then return nil; end
    local fn, err = loadfile(path);
    if (fn == nil) then return nil, err; end
    setfenv(fn, { });
    local ok, t = pcall(fn);
    if (not ok) then return nil, t; end
    if (type(t) ~= 'table') then return nil, 'it does not return a table'; end
    return t;
end

local function load_data()
    loaded, data, data_path = true, nil, nil;
    for _, p in ipairs({ M.config_path(), shipped_path() }) do
        local t, err = read(p);
        if (t ~= nil) then
            data, data_path = t, p;
            return;
        end
        if (err ~= nil) then warn(('Starter settings not read (%s): %s'):fmt(p, tostring(err))); end
    end
end

local function restore(alias)
    local d = defs[alias];
    for k, v in pairs(pristine[alias]) do d[k] = copy(v); end
end

-- Lays the starter over a module's defaults table d (in place), before settings.load(d, alias) reads or makes the
-- character's file. The settings lib keeps d for character switches, so every character made later starts from it.
function M.apply(alias, d)
    if (pristine[alias] == nil) then pristine[alias] = copy(d); end
    defs[alias] = d;
    if (not loaded) then load_data(); end
    local s = (data ~= nil and type(data[alias]) == 'table') and data[alias] or nil;
    local ok, err = pcall(function ()
        if (s ~= nil) then
            overlay(d, s, SKIP[alias]);
            scale(alias, d, s, factors(data));
        end
        fit_rest(alias, d, s, pristine[alias]);
    end);
    if (not ok) then
        restore(alias);
        warn(('Starter %s settings not used: %s'):fmt(alias, tostring(err)));
    end
end

-- Reads the starter again and lays it over every defaults table anew (after a save).
local function refresh()
    load_data();
    for alias in pairs(defs) do
        restore(alias);
        M.apply(alias, defs[alias]);
    end
end

-- Places with no default (every meeb menu's main_x, stat_x ..., the panels', what is attached to what: bar.lua keys):
-- not in the defaults table, as the settings lib would fill them in on characters that have their files (dev 12-28: a
-- starter left them out). bar.at in the starter; put on a character's settings by M.first and M.put.
local spots = require('modules/spots');
local function at_of(s)
    local t = { };
    for k, v in pairs(s) do
        if (spots.is('bar', k) and rawget(pristine.bar, k) == nil and k ~= 'menu_room_ok') then t[k] = copy(v); end
    end
    return t;
end
local function put_at(s)
    local at = data ~= nil and type(data.bar) == 'table' and data.bar.at or nil;
    if (type(at) ~= 'table') then return; end   -- (a starter from before: the character's own stay)
    for k in pairs(at_of(s)) do s[k] = nil; end
    for k, v in pairs(at) do if (spots.is('bar', k)) then s[k] = copy(v); end end
    local f = factors(data);
    if (not f.known) then return; end
    for k, v in pairs(at) do
        if (type(k) == 'string' and k:sub(-1) == 'x' and spots.is_bar_xy(k) and type(v) == 'number' and v >= 0) then
            local ky = k:sub(1, -2) .. 'y';
            local y = at[ky];
            s[k] = place(v, side(v + 100, f.W0, f.W1, f.k), f.k, 200, f.W0, f.W1);
            if (type(y) == 'number' and y >= 0) then s[ky] = place(y, side(y + 60, f.H0, f.H1, f.k), f.k, 120, f.H0, f.H1); end
        end
    end
end
-- A character's bar settings as just loaded: a new one's (nothing in them differs from the defaults) get those places.
function M.first(s)
    local d = defs.bar;
    if (d == nil or data == nil or next(at_of(s)) ~= nil or diff(s, d, nil) ~= nil) then return; end
    put_at(s);
end

-------------------------------------------------------------------------------
-- writing a starter: /meebui starter save
-------------------------------------------------------------------------------
local KEYWORDS = { };
for w in ('and break do else elseif end false for function goto if in local nil not or repeat return then true until while')
    :gmatch('%a+') do KEYWORDS[w] = true; end

local function num_text(v)
    if (v ~= v or v == math.huge or v == -math.huge) then return nil; end
    if (v == floor(v) and math.abs(v) < 2^53) then return ('%.0f'):format(v); end
    for _, f in ipairs({ '%.6g', '%.10g', '%.14g', '%.17g' }) do
        local t = f:format(v);
        if (tonumber(t) == v) then return t; end
    end
end

local function key_text(k)
    if (type(k) == 'number') then return '[' .. num_text(k) .. ']'; end
    if (k:match('^[%a_][%w_]*$') and not KEYWORDS[k]) then return k; end
    return ('[%q]'):format(k);
end

local function keys(t)
    local ks = { };
    for k in pairs(t) do
        if ((type(k) == 'string') or (type(k) == 'number' and num_text(k) ~= nil)) then ks[#ks + 1] = k; end
    end
    table.sort(ks, function (a, b)
        if (type(a) ~= type(b)) then return type(a) == 'number'; end
        return a < b;
    end);
    return ks;
end

local function text(v, ind)
    local t = type(v);
    if (t == 'boolean') then return tostring(v); end
    if (t == 'number') then return num_text(v); end
    if (t == 'string') then return ('%q'):format(v); end
    if (t ~= 'table') then return nil; end
    if (next(v) == nil) then return '{ }'; end
    if (is_list(v)) then -- a colour: one line
        local parts = { };
        for i = 1, #v do parts[i] = text(v[i], ind) or 'false'; end
        return '{ ' .. table.concat(parts, ', ') .. ' }';
    end
    local lines = { '{' };
    for _, k in ipairs(keys(v)) do
        local s = text(v[k], ind .. '    ');
        if (s ~= nil) then lines[#lines + 1] = ('%s    %s = %s,'):format(ind, key_text(k), s); end
    end
    lines[#lines + 1] = ind .. '}';
    return table.concat(lines, '\n');
end

-- Writes this character's settings (get(alias): the settings lib's table) as the starter: config/addons/meebui.
-- Returns the path and the number of settings, or nil and why.
function M.save(get)
    local W, H = num(scaling.window.w, 0), num(scaling.window.h, 0);
    if (W <= 0 or H <= 0) then return nil, 'the game\'s window size could not be read'; end
    local out, n = { }, 0;
    for _, alias in ipairs(M.ALIASES) do
        local s, p = get(alias), pristine[alias];
        if (s ~= nil and p ~= nil) then
            local t = diff(s, p, SKIP[alias]) or { };
            for _, key in ipairs(ALWAYS[alias] or { }) do
                local v = rawget(s, key);
                if (v ~= nil and type(v) == type(p[key])) then t[key] = copy(v); end
            end
            if (alias == 'bar') then t.at = at_of(s); end
            if (next(t) ~= nil) then
                out[alias] = t;
                n = n + count(t);
            end
        end
    end
    local lines = {
        ('-- MeebUI starter settings: /meebui starter save, %s, on a %dx%d screen.'):fmt(os.date('%Y-%m-%d'), W, H),
        '-- New characters start with these (modules/starter.lua); window positions and the UI scale are scaled from',
        '-- this screen to each player\'s own. Only settings that differ from MeebUI\'s defaults, plus every window',
        '-- position and the UI scale.',
        'return {',
        ('    screen = { w = %d, h = %d },'):fmt(W, H),
    };
    for _, alias in ipairs(M.ALIASES) do
        if (out[alias] ~= nil) then lines[#lines + 1] = ('    %s = %s,'):fmt(key_text(alias), text(out[alias], '    ')); end
    end
    lines[#lines + 1] = '};';
    local path = M.config_path();
    ashita.fs.create_dir(path:match('^(.*)\\'));
    local f = io.open(path, 'w');
    if (f == nil) then return nil, 'cannot write ' .. path; end
    f:write(table.concat(lines, '\n') .. '\n');
    f:close();
    refresh();
    return path, n;
end

-------------------------------------------------------------------------------
-- /meebui starter apply, /meebui starter
-------------------------------------------------------------------------------
-- Copies this character's files to <its folder>\backup, then puts the starter (as laid over the defaults, scaled to
-- this screen) on every setting but the character state. The caller saves and reloads. Returns the backup folder, or
-- nil and why.
function M.put(get, folder)
    if (data == nil) then return nil, 'no starter settings (MeebUI\'s own defaults are in use)'; end
    local bak = folder .. 'backup\\';
    ashita.fs.create_dir(bak);
    for _, alias in ipairs(M.ALIASES) do
        local fi = io.open(('%s%s.lua'):fmt(folder, alias), 'rb');
        if (fi ~= nil) then
            local body = fi:read('*a');
            fi:close();
            local fo = io.open(('%s%s.lua'):fmt(bak, alias), 'wb');
            if (fo == nil) then return nil, 'cannot write ' .. bak; end
            fo:write(body);
            fo:close();
        end
    end
    for _, alias in ipairs(M.ALIASES) do
        local s, d = get(alias), defs[alias];
        if (s ~= nil and d ~= nil) then
            local skip = SKIP[alias];
            for k, v in pairs(d) do
                if (not skip[k]) then s[k] = copy(v); end
            end
            if (alias == 'bar') then put_at(s); end
        end
    end
    return bak;
end

function M.status()
    if (not loaded) then load_data(); end
    if (data == nil) then
        return { 'No starter settings: new characters start with MeebUI\'s own defaults. /meebui starter save makes one.' };
    end
    local f = factors(data);
    local n = 0;
    for _, alias in ipairs(M.ALIASES) do
        if (type(data[alias]) == 'table') then n = n + count(data[alias]); end
    end
    local r = { ('Starter: %s (%d settings, saved on %s, UI scale x%.2f).'):fmt(data_path, n,
        f.W0 > 0 and ('%dx%d'):fmt(f.W0, f.H0) or 'an unknown screen', f.u0) };
    if (f.known) then
        r[2] = ('On this %dx%d screen: UI scale x%.2f, windows kept to their side of the screen, sizes x%.2f.')
            :fmt(f.W1, f.H1, f.u1, f.k);
    else
        r[2] = 'Not scaled: a screen size is unknown.';
    end
    r[3] = 'New characters start with it. /meebui starter apply puts it on this one (old files kept in backup).';
    return r;
end

return M;
