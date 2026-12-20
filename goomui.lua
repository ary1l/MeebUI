addon.name     = 'goomui';
addon.author   = 'aryl';
-- (must match meebui.lua's addon.version: the GoomSuite app from before MeebUI checks this file's version. dev.yml sets
-- both in dev / alpha builds; release.yml and check.yml stop a release where they differ.)
addon.version = '0.99.17';
addon.desc     = 'goomui is MeebUI now: /addon load meebui';
addon.link     = 'https://github.com/ary1l/meebui';

-- goomui is MeebUI now (addons\meebui\meebui.lua). This file is for the setups still loading goomui:
-- * the GoomSuite app from before MeebUI puts an update in only when the zip has goomui.lua, so it puts MeebUI's files
--   in addons\goomui\ with this one and reloads goomui;
-- * a MeebUI zip unpacked by hand over addons\goomui\;
-- * a startup script still saying /addon load goomui.
-- Loaded, it puts MeebUI where Ashita looks for it: MeebUI's files here (addons\goomui\meebui.lua and the rest) are
-- copied into addons\meebui\ when that has no MeebUI or an older one (meebui.lua last, so a cut-short copy never
-- looks whole; the pictures in assets\, about 370 MB, moved instead). Then each startup script (scripts\*.txt) that
-- loads goomui loads meebui instead (kept first as <name>.meebui-<date>; where it already loads meebui, the goomui
-- line is turned off), and goomui goes out and MeebUI in. MeebUI carries goomui's settings over as it loads.
-- (The MeebSuite app does the same when it updates; whichever comes first, the other finds it done.)
local function say(s) print('[goomui] ' .. s); end

local function version_of(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local t = f:read('*a'); f:close();
    return t and t:match("addon%.version%s*=%s*'([^']+)'") or nil;
end
-- '0.99.1.1262' > '0.99.1.1261'
local function newer(a, b)
    local x, y = { }, { };
    for n in a:gmatch('%d+') do x[#x + 1] = tonumber(n); end
    for n in b:gmatch('%d+') do y[#y + 1] = tonumber(n); end
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0;
        if (p ~= q) then return p > q; end
    end
    return false;
end
-- a folder's files and subfolders (names), each once: get_directory(path) alone gives subfolders only (XIUI lists its
-- character folders that way), with a mask files too
local function dir_names(path)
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
-- true copied, false failed, nil: not a file (a folder doesn't open)
local function copy_file(from, to)
    local f = io.open(from, 'rb');
    if (f == nil) then return nil; end
    local data = f:read('*a'); f:close();
    local o = (data ~= nil) and io.open(to, 'wb') or nil;
    if (o == nil) then return false; end
    o:write(data); o:close();
    return true;
end
-- MeebUI's files from addons\goomui\ into addons\meebui\ (this file, meebui.lua and assets\ apart): copied, failed
local TOP_SKIP = { ['goomui.lua'] = true, ['meebui.lua'] = true, ['assets'] = true };
local function copy_tree(from, to, depth)
    if (depth > 12) then return 0, 0; end
    ashita.fs.create_directory(to);
    local n, bad = 0, 0;
    for _, name in ipairs(dir_names(from)) do
        if (name:sub(1, 1) ~= '.' and not (depth == 0 and TOP_SKIP[name])) then
            local r = copy_file(from .. name, to .. name);
            if (r == nil) then
                local a, b = copy_tree(from .. name .. '\\', to .. name .. '\\', depth + 1);
                n, bad = n + a, bad + b;
            elseif (r) then n = n + 1;
            else bad = bad + 1; end
        end
    end
    return n, bad;
end

-- scripts\*.txt: /addon load goomui -> /addon load meebui (turned off where meebui is loaded already); n changed
local function boot_swap(inst)
    local dir, n = inst .. 'scripts\\', 0;
    local ok, list = pcall(ashita.fs.get_directory, dir, '.*\\.txt');
    for _, name in ipairs((ok and type(list) == 'table') and list or { }) do
        local f = name:lower():match('%.txt$') and io.open(dir .. name, 'rb') or nil;
        local text = f and f:read('*a');
        if (f) then f:close(); end
        if (text and text:lower():find('/addon%s+load%s+goomui')) then
            local has = false;
            for line in (text .. '\n'):gmatch('([^\n]*)\n') do
                if (line:lower():match('^%s*/addon%s+load%s+meebui%s*\r?$')) then has = true; end
            end
            local changed = 0;
            local out = text:gsub('([^\n]*)', function (line)
                local lead = line:match('^(%s*)/[Aa][Dd][Dd][Oo][Nn]%s+[Ll][Oo][Aa][Dd]%s+[Gg][Oo][Oo][Mm][Uu][Ii]%s*\r?$');
                if (lead == nil) then return nil; end
                changed = changed + 1;
                local cr = line:find('\r$') and '\r' or '';
                if (has) then return '# (MeebUI now) ' .. line; end
                has = true;
                return lead .. '/addon load meebui' .. cr;
            end);
            if (changed > 0) then
                local b = io.open(dir .. name .. '.meebui-' .. os.date('%Y%m%d-%H%M%S'), 'wb');
                if (b ~= nil) then
                    b:write(text); b:close();
                    local o = io.open(dir .. name, 'wb');
                    if (o ~= nil) then o:write(out); o:close(); n = n + 1; end
                end
            end
        end
    end
    return n;
end

local function switch()
    local inst = AshitaCore:GetInstallPath():gsub('[\\/]+$', '') .. '\\';
    local here, there = inst .. 'addons\\goomui\\', inst .. 'addons\\meebui\\';
    local hv, tv = version_of(here .. 'meebui.lua'), version_of(there .. 'meebui.lua');
    if (hv ~= nil and (tv == nil or newer(hv, tv))) then
        local n, bad = copy_tree(here, there, 0);
        if (ashita.fs.exists(here .. 'assets') and not ashita.fs.exists(there .. 'assets')) then
            os.rename(here .. 'assets', there .. 'assets');
        end
        if (bad == 0 and copy_file(here .. 'meebui.lua', there .. 'meebui.lua')) then
            say(('MeebUI %s put in addons\\meebui (%d files; addons\\goomui stays as it is).'):format(hv, n + 1));
            tv = hv;
        else
            say(('MeebUI %s could not be put in addons\\meebui (%d file(s) failed). The MeebSuite app\'s Update puts it'
                .. ' in; or, with the game closed, copy addons\\goomui\\ into addons\\meebui\\.'):format(hv, bad));
            return;
        end
    end
    if (tv == nil) then
        say('goomui is MeebUI now, and MeebUI is not here yet (addons\\meebui). The MeebSuite app\'s Update puts it'
            .. ' in; then /addon unload goomui and /addon load meebui.');
        return;
    end
    local sw = boot_swap(inst);
    say(('goomui is MeebUI now: loading MeebUI %s in its place (your goomui settings come over as it loads).%s'):format(tv,
        (sw > 0) and (' Startup script' .. ((sw == 1) and '' or 's') .. ' changed: /addon load meebui.') or ''));
    AshitaCore:GetChatManager():QueueCommand(-1, '/addon unload goomui');
    AshitaCore:GetChatManager():QueueCommand(-1, '/addon load meebui');
end

ashita.events.register('load', 'goomui_is_meebui', function ()
    local ok, err = pcall(switch);
    if (not ok) then
        say('goomui is MeebUI now. Switching over failed (' .. tostring(err) .. '): /addon unload goomui, then /addon load meebui.');
    end
end);
