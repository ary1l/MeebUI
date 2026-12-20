--[[
* meebhide in the release (dev 12-18: "plugin should be in release"). The plugin's DLL ships in MeebUI's own files
* (libs/meebhide/meebhide.dll, built and committed by the meebhide workflow from plugin/meebhide, so it rides the
* release's signed file list). With "Load the meebhide plugin" on (cfg.meebhide_load, off by default), MeebUI copies it
* to Ashita's plugins folder when it is missing or different, then types /load meebhide once. If it doesn't load
* within a few seconds (an older Ashita: the DLL needs the newest v4 SDK), it says so once and stops trying until the
* setting is turned on again. A newer copy over a loaded one: the old file is renamed meebhide.dll.old (Windows lets a
* loaded DLL be renamed, not written) and the new one is used from the next /unload meebhide, /load meebhide or game
* start. Turning it off types /unload meebhide (ui.lua checks IsLoaded before each call, so nothing calls into it after).
]]--
local M = {};
local cfg = nil;
local st = { tried = false, wait_until = nil, said = false };

local function say(t) print('[meebui] ' .. t); end
local function loaded()
    local ok, v = pcall(function () return AshitaCore:GetPluginManager():IsLoaded('meebhide'); end);
    return ok and v == true;
end
local function readf(p)
    local f = io.open(p, 'rb');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end
local function writef(p, s)
    local f = io.open(p, 'wb');
    if (f == nil) then return false; end
    local ok = f:write(s) ~= nil;
    return f:close() and ok;
end
local function src_path() return addon.path .. 'libs\\meebhide\\meebhide.dll'; end
local function dst_path() return AshitaCore:GetInstallPath() .. 'plugins\\meebhide.dll'; end

-- copy the shipped DLL over when missing or different; returns 'same', 'copied', 'later' (loaded: takes effect on
-- the next load) or nil, why
local function put_in()
    local new = readf(src_path());
    if (new == nil or #new < 1024) then return nil, 'MeebUI\'s copy of the plugin is missing (libs\\meebhide)'; end
    local dst = dst_path();
    local old = readf(dst);
    if (old == new) then return 'same'; end
    if (old ~= nil and loaded()) then
        -- the loaded file is moved aside under a free name: after an earlier update this session, meebhide.dll.old
        -- is itself the loaded one and can't be removed, so renaming onto it failed (dev 12-20, alpha reloads)
        local aside = nil;
        for i = 1, 9 do
            local p = dst .. ((i == 1) and '.old' or ('.old' .. i));
            os.remove(p);
            if (readf(p) == nil) then aside = p; break; end
        end
        if (aside == nil or not os.rename(dst, aside)) then return nil, 'could not rename the loaded plugins\\meebhide.dll'; end
        if (not writef(dst, new)) then os.rename(aside, dst); return nil, 'could not write plugins\\meebhide.dll'; end
        return 'later';
    end
    if (not writef(dst, new)) then return nil, 'could not write plugins\\meebhide.dll'; end
    return 'copied';
end

local function cmd(t) pcall(function () AshitaCore:GetChatManager():QueueCommand(-1, t); end); end

function M.set_cfg(s) cfg = s; end

-- each frame (cheap): once per login with the setting on, put it in and load it; then watch the load
-- With the setting off, a meebhide.dll already in Ashita's plugins (loaded from the boot script, dev 12-18: "instruct
-- people to put it in their boot file") is still kept up to date, once per login, and nothing is loaded.
function M.tick()
    if (cfg == nil or (st.tried and st.wait_until == nil)) then return; end
    if (not st.tried) then
        local mm = AshitaCore:GetMemoryManager();
        local pl = mm and mm:GetPlayer();
        if (pl == nil or pl:GetLoginStatus() ~= 2) then return; end
        st.tried = true;
        if (cfg.meebhide_load ~= true) then
            if (readf(dst_path()) == nil) then return; end
            local r = put_in();
            if (r == 'later') then say('meebhide: a newer plugin is in Ashita\'s plugins folder; it is used from the next game start.'); end
            return;
        end
        local r, why = put_in();
        if (r == nil) then say('meebhide: ' .. why .. '.'); return; end
        if (r == 'later') then say('meebhide: a newer plugin is in Ashita\'s plugins folder; it is used from the next game start (or /unload meebhide, then /load meebhide).'); end
        if (not loaded()) then
            cmd('/load meebhide');
            st.wait_until = os.clock() + 5;
        end
        return;
    end
    if (st.wait_until ~= nil and os.clock() > st.wait_until) then
        st.wait_until = nil;
        if (cfg.meebhide_load == true and not loaded() and not st.said) then
            st.said = true;
            say('meebhide did not load. It needs a recent Ashita v4: update Ashita, then turn "Load the meebhide plugin" off and on again (Game UI), or /mui meebhide on.');
        end
    end
end

-- setting changed (Game UI or /mui meebhide)
function M.changed()
    st.tried, st.wait_until, st.said = false, nil, false;
    if (cfg ~= nil and cfg.meebhide_load ~= true and loaded()) then cmd('/unload meebhide'); end
end

function M.command(a)
    if (cfg == nil) then return nil; end
    if (a == 'on' or a == 'off') then
        cfg.meebhide_load = (a == 'on');
        pcall(function () require('settings').save('bar'); end);
        M.changed();
        return 'meebhide plugin: ' .. (cfg.meebhide_load and 'loads with MeebUI (copied to Ashita\'s plugins folder when needed).' or 'off (unloaded).');
    end
    return ('meebhide plugin: %s, %s. /mui meebhide on|off'):format(cfg.meebhide_load and 'on' or 'off',
        loaded() and 'loaded' or 'not loaded');
end

return M;
