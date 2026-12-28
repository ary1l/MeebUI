--[[
* MeebUI: window positions in a settings copy (Settings > Your characters > Copy settings > Window positions, dev 12-28:
* not every place set in Move windows came along).
*
* The places are kept in the parts' own files: every meeb menu's in bar.lua, so 'Look & target bar' was the only part that
* took them. Now they are a part of their own: ticked, the places, sizes, locks and attached edges of every window go
* along whatever else is ticked; not ticked, the other character keeps its own. The MeebSwap gear grid's place goes too.
* The change is made in the file's text: lines put before its end, so the rest of the file stays as it is.
*
* A copied character also gets <Name>_<id>\copied.txt ("time w h": when, and the screen it was copied from). One that is
* logged in reads its files again within 2 s, with or without MultiSend; on a screen of another size its windows keep to
* their side of the screen, and on it.
--]]

local settings = require('settings');
local scaling  = require('scaling');
local textload = require('modules/textload');

local M = {};
local floor, min, max = math.floor, math.min, math.max;

M.ALIASES = { 'bar', 'settings', 'minimap', 'aaev', 'goomchat' };   -- (settings: the party list; the hotbars': modules/hblayout.lua)

local BAR = { snap_links = true, menu_room_ok = true, stack = true, self_attach = true, self_side = true, debuffs_below = true,
    locked = true, self_lock = true, lock_all = true, mapw_size = true, bar_width = true, pool_dock = true, vclock_on_map = true,
    vclock_map_top = true, main_sub_side = true, selfbar_grid_side = true };
local OTHER = {
    settings = { party = true, alliance1 = true, alliance2 = true, group = true, allyStack = true },
    minimap = { x = true, y = true, size = true, lock = true },
    aaev = { Position = true },
};
-- a place in bar.lua, of any window (the timer lists' are timers_x, timers_dx, timers_drx, timers_dby ...)
function M.is_bar_xy(k) return k:match('_d?[xy]$') ~= nil or k:match('^timers_%l*[xy]$') ~= nil; end
-- does key k of file alias say where a window is (its place, size, lock, or what it is attached to)?
function M.is(alias, k)
    if (type(k) ~= 'string') then return false; end
    if (alias == 'bar') then
        return BAR[k] == true or M.is_bar_xy(k) or k:match('^split_') ~= nil or (k:match('_w$') ~= nil and k ~= 'panel_border_w')
            or k:match('^timers_.*up$') ~= nil or k:match('^timers_.*left$') ~= nil or k == 'timers_locked';
    elseif (alias == 'goomchat') then return k:match('^[xywh]%d?$') ~= nil or k:match('^lines%d$') ~= nil;
    elseif (alias == 'aaev' and (k:match('Start[XY]$') or k:match('^Strip%a*[XYWH]$') or k == 'StripBottom')) then return true; end
    return OTHER[alias] ~= nil and OTHER[alias][k] == true;
end

-- a settings file's text -> its table (nil: it does not read)
local function parse(body)
    local fn = textload.string(body, 'settings', { T = function (t) return t or {}; end, require = function () end });
    local ok, t = false, nil;
    if (fn ~= nil) then ok, t = pcall(fn); end
    return (ok and type(t) == 'table') and t or nil;
end
M.parse = parse;

local function val(v)
    if (type(v) == 'string') then return (('%q'):format(v):gsub('\\\n', '\\n')); end
    if (type(v) == 'number' and v == v and math.abs(v) ~= math.huge) then return ('%.14g'):format(v); end
    if (type(v) == 'boolean') then return tostring(v); end
    return 'nil';
end
local function put(out, at, v)
    if (type(v) ~= 'table') then out[#out + 1] = at .. ' = ' .. val(v) .. ';'; return; end
    out[#out + 1] = at .. ' = T{ };';
    for k, x in pairs(v) do
        if (type(k) == 'string' or type(k) == 'number') then put(out, at .. '[' .. val(k) .. ']', x); end
    end
end
local EMPTY = 'require(\'common\');\n\nlocal settings = T{ };\n\nreturn settings;\n';

-- body (a settings file's text; nil: no file yet) with every place of alias as from (another file's text) has it.
-- nil: one of the two does not read.
function M.with(alias, body, from)
    body = (body ~= nil and body ~= '') and body or EMPTY;
    local a, b = parse(body), (from ~= nil and from ~= '') and parse(from) or nil;
    if (a == nil or b == nil) then return nil; end
    local out = {};
    for k in pairs(a) do if (b[k] == nil and M.is(alias, k)) then out[#out + 1] = ('settings[%q] = nil;'):format(k); end end
    for k, v in pairs(b) do if (M.is(alias, k)) then put(out, ('settings[%q]'):format(k), v); end end
    if (#out == 0) then return body; end
    local add = '\n' .. table.concat(out, '\n') .. '\nreturn settings;';
    local n;
    body, n = body:gsub('\nreturn settings;%s*$', function () return add .. '\n'; end);
    return (n == 1 and parse(body) ~= nil) and body or nil;
end

local function read(p)
    local f = io.open(p, 'rb');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end
local function write(p, s)
    local f = io.open(p, 'wb');
    if (f == nil) then return false; end
    f:write(s);
    f:close();
    return true;
end
M.read, M.write = read, write;

-- MeebSwap's gear grid: its place (x,y in bar\<Name>_gear.txt; the rest of the line is its own) from one character to
-- another, folders <Name>_<id>. MeebSwap takes a changed file within 2 s while the grid shows. No grid file: nothing.
function M.grid(from, to)
    local dir = AshitaCore:GetInstallPath() .. 'config\\addons\\luashitacast\\meebswap\\bar\\';
    local src, fp = read(dir .. from:gsub('_%d+$', '') .. '_gear.txt'), dir .. to:gsub('_%d+$', '') .. '_gear.txt';
    local dst = read(fp);
    if (src == nil or dst == nil) then return false; end
    local xy, rest = src:match('^([%-%w]+,[%-%w]+),'), dst:match('^[%-%w]+,[%-%w]+(,.*)$');
    if (xy == nil or rest == nil) then return false; end
    return write(fp, xy .. rest);
end

------------------------------------------------------------
-- the character copied to
------------------------------------------------------------
local FILE = 'copied.txt';
local function screen() return tonumber(scaling.window.w) or 0, tonumber(scaling.window.h) or 0; end

function M.stamp(folder)
    local w, h = screen();
    write(folder .. FILE, ('%d %d %d'):format(os.time(), w, h));
end

-- A place p, d long, from a screen side S0 long to one S1 long: the same gap to the side it was at, or from the middle.
local function fit(p, d, S0, S1)
    local c, o = p + d / 2, 0;
    if (c > S0 * 2 / 3) then o = S1 - S0; elseif (c >= S0 / 3) then o = (S1 - S0) / 2; end
    return o;
end
local function on(p, d, S1) return max(0, min(floor(p + 0.5), S1 - d)); end
-- list: { t, kx, ky, w, h } that move as one (by the first one's side)
local function move(list, W0, H0, W1, H1)
    local ox, oy = nil, nil;
    for _, e in ipairs(list) do
        local t, kx, ky = e[1], e[2], e[3];
        local x, y = tonumber(t[kx]), tonumber(t[ky]);
        if (x ~= nil and y ~= nil and x >= 0 and y >= 0) then   -- (-1: not set, MeebUI places it)
            ox, oy = ox or fit(x, e[4], W0, W1), oy or fit(y, e[5], H0, H1);
            t[kx], t[ky] = on(x + ox, e[4], W1), on(y + oy, e[5], H1);
        end
    end
end
M.move = move;

local function refit(W0, H0, W1, H1, hotbar)
    local get = settings.get;
    local s = get('bar');
    if (s ~= nil) then
        local ks = {};
        for k in pairs(s) do if (type(k) == 'string' and k:sub(-1) == 'x' and M.is_bar_xy(k)) then ks[#ks + 1] = k; end end
        for _, k in ipairs(ks) do
            local ky = k:sub(1, -2) .. 'y';
            if (s[ky] == nil and k == 'timers_drx') then ky = 'timers_dy'; end
            move({ { s, k, ky, (k == 'pos_x') and (tonumber(s.bar_width) or 400) or 200, 60 } }, W0, H0, W1, H1);
        end
    end
    s = get('settings');
    if (s ~= nil) then
        local l = {};
        for _, k in ipairs({ 'party', 'alliance1', 'alliance2' }) do if (type(s[k]) == 'table') then l[#l + 1] = { s[k], 'x', 'y', 250, 150 }; end end
        move(l, W0, H0, W1, H1);
    end
    s = get('minimap');
    if (s ~= nil) then local d = tonumber(s.size) or 220; move({ { s, 'x', 'y', d, d } }, W0, H0, W1, H1); end
    s = get('aaev');
    if (s ~= nil) then
        for _, k in ipairs({ 'ChartStart', 'PetChartStart', 'StripFree' }) do move({ { s, k .. 'X', k .. 'Y', 110, 50 } }, W0, H0, W1, H1); end
    end
    s = get('goomchat');
    if (s ~= nil) then
        local l = {};
        for _, k in ipairs({ '', '2', '3', '4' }) do l[#l + 1] = { s, 'x' .. k, 'y' .. k, tonumber(s['w' .. k]) or 460, tonumber(s['h' .. k]) or 120 }; end
        move(l, W0, H0, W1, H1);
    end
    if (hotbar ~= nil and hotbar.refit ~= nil) then
        hotbar.reload();   -- (the copied layout first, not the one still in use)
        hotbar.refit(function (l) move(l, W0, H0, W1, H1); end);
    end
end

-- Taken once: this character was copied to. reload: its files read again first. True when there was something.
function M.take(reload, hotbar)
    local dir = settings.settings_path();
    if (not dir:match('_%d+\\$')) then return false; end
    local s = read(dir .. FILE);
    if (s == nil) then return false; end
    os.remove(dir .. FILE);
    if (reload ~= nil) then reload(); end
    local W0, H0 = s:match('^%d+ (%d+) (%d+)');
    W0, H0 = tonumber(W0) or 0, tonumber(H0) or 0;
    local W1, H1 = screen();
    if (W0 > 0 and H0 > 0 and W1 > 0 and H1 > 0 and (W0 ~= W1 or H0 ~= H1)) then
        refit(W0, H0, W1, H1, hotbar);
        for _, a in ipairs(M.ALIASES) do settings.save(a); end
        for _, a in ipairs(M.ALIASES) do settings.reload(a); end   -- (each window goes to its new place)
    end
    return true;
end
local at = 0;
function M.poll(reload, hotbar)
    local now = os.clock();
    if (now < at and at - now < 5) then return; end
    at = now + 1;
    return M.take(reload, hotbar);
end

return M;
