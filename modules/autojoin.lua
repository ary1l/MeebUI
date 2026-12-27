--[[
* MeebUI Autojoin: answers party and alliance invites for you, by name or for anyone (MeebUI's own code; the idea is
* the autojoin addon by atom0s and Thorny). Off until turned on (Settings > Autojoin; key autojoin_on in bar.lua).
*
*   settings ..... config/addons/meebui/<Name>_<id>/autojoin.lua (alias 'autojoin'): mode for anyone else, and the
*                  join / decline / ask name lists. The first time, the character's
*                  config/addons/autojoin/<Name>_<id>/settings.lua is brought over.
*   packets ...... (atom0s XiPackets) in 0x00DC GP_SERV_GROUP_SOLICIT_REQ: sName[16] at 0x0C, Kind at 0x0B
*                  (5 = alliance, else party). out 0x0074 GP_CLI_GROUP_SOLICIT_RES, size 8: Res at 0x04
*                  (0 = decline, 1 = join). An answered invite is blocked, so the game does not show it too.
*   addon ........ while the standalone autojoin addon is loaded, this does nothing (/addon unload autojoin).
]]--

require('common');
local bit      = require('bit');
local chat     = require('chat');
local imgui    = require('imgui');
local settings = require('settings');
local W        = require('modules/widgets');

local A = { };

A.defaults = T{
    mode     = 'ask',         -- anyone not listed: join, decline or ask (the game's invite, as usual)
    join     = T{ },          -- lower-case names
    decline  = T{ },
    ask      = T{ },
    imported = false,         -- the autojoin addon's settings were looked for
};

local LISTS = { 'join', 'decline', 'ask' };
local cfg, bar_cfg = nil, nil;
local on = false;
local addon_on, addon_at = false, -10;

local function say(m) print(chat.header('autojoin'):append(chat.message(m))); end

local function has(list, name)
    for i, n in ipairs(list or { }) do if (n == name) then return i; end end
    return nil;
end
local function title(n) return (n:gsub('^%l', string.upper)); end

local function standalone()
    local now = os.clock();
    if (now - addon_at >= 1) then
        addon_at = now;
        local ok, r = pcall(function () return AddonManager:IsLoaded('autojoin'); end);
        addon_on = ok and r == true;
    end
    return addon_on;
end
function A.addon_loaded() return addon_on; end

-- what to do with an invite from name: 'join', 'decline' or 'ask'
function A.action_for(name)
    for _, k in ipairs(LISTS) do if (has(cfg[k], name)) then return k; end end
    return cfg.mode;
end

local function answer(res)
    local head = bit.bor(0x74, bit.lshift(8 / 4, 9));
    AshitaCore:GetPacketManager():AddOutgoingPacket(0x74, {
        bit.band(head, 0xFF), bit.rshift(head, 8), 0x00, 0x00, res, 0x00, 0x00, 0x00 });
end

function A.answer(res) answer(res); end   -- (modules/invitewin.lua, meeb party invite)

local function packet_in(e)
    if (e.id ~= 0x00DC or cfg == nil or standalone()) then return; end
    local name = struct.unpack('c16', e.data_modified, 0x0C + 1):gsub('%z.*$', '');
    if (name == '') then return; end
    local kind = (struct.unpack('B', e.data_modified, 0x0B + 1) == 5) and 'alliance' or 'party';
    local act = A.action_for(name:lower());
    if (act == 'ask') then return; end
    e.blocked = true;
    answer((act == 'join') and 1 or 0);
    say(('%s %s\'s %s invite.'):fmt((act == 'join') and 'Joined' or 'Declined', name, kind));
end

----------------------------------------------------------------------------------------------------
-- lists, mode
----------------------------------------------------------------------------------------------------
function A.set_mode(m)
    if (cfg == nil or (m ~= 'join' and m ~= 'decline' and m ~= 'ask')) then return; end
    cfg.mode = m;
    settings.save('autojoin');
end
-- puts name on one list (off the others); returns true, or false and why
function A.put(list, name)
    name = (name or ''):gsub('^%s+', ''):gsub('%s+$', ''):lower();
    if (cfg == nil) then return false, 'not loaded'; end
    if (not name:match('^[a-z][a-z%-]*$')) then return false, 'not a name'; end
    if (has(cfg[list], name)) then return false, 'already'; end
    for _, k in ipairs(LISTS) do
        local i = has(cfg[k], name);
        if (i ~= nil) then table.remove(cfg[k], i); end
    end
    cfg[list][#cfg[list] + 1] = name;
    table.sort(cfg[list]);
    settings.save('autojoin');
    return true;
end
function A.remove(name)
    if (cfg == nil) then return false; end
    name = (name or ''):lower();
    for _, k in ipairs(LISTS) do
        local i = has(cfg[k], name);
        if (i ~= nil) then
            table.remove(cfg[k], i);
            settings.save('autojoin');
            return true;
        end
    end
    return false;
end

-- the first time per character: the autojoin addon's mode (0 decline, 1 join, 2 ignore) and lists
local OLD_MODE = { [0] = 'decline', [1] = 'join', [2] = 'ask' };
local function import()
    if (cfg == nil or cfg.imported) then return; end
    local folder = settings.settings_path():match('([^\\]+)\\+$');
    if (folder == nil or folder == 'defaults') then return; end
    cfg.imported = true;
    local path = ('%sconfig\\addons\\autojoin\\%s\\settings.lua'):fmt(AshitaCore:GetInstallPath(), folder);
    if (ashita.fs.exists(path)) then
        local fn = loadfile(path);
        local ok, old = false, nil;
        if (fn ~= nil) then ok, old = pcall(fn); end
        if (ok and type(old) == 'table') then
            local n = 0;
            for from, to in pairs({ join = 'join', decline = 'decline', ignore = 'ask' }) do
                for _, name in ipairs((type(old[from]) == 'table') and old[from] or { }) do
                    if (type(name) == 'string' and A.put(to, name)) then n = n + 1; end
                end
            end
            if (OLD_MODE[tonumber(old.mode) or -1] ~= nil) then cfg.mode = OLD_MODE[tonumber(old.mode)]; end
            say(('%d name(s) brought over from the autojoin addon.'):fmt(n));
        end
    end
    settings.save('autojoin');
end

----------------------------------------------------------------------------------------------------
-- /autojoin (or /ajoin; not /aj, the game's Assist channel in Japanese)
----------------------------------------------------------------------------------------------------
local HELP = {
    '/autojoin (or /ajoin): open or close the Autojoin page.  mode <join|decline|ask>: anyone not on a list.',
    'join <name> | decline <name> | ask <name>: always do that for them.  remove <name>.  list: the lists.',
};
local WHY = { ['not a name'] = 'is not a character name', already = 'is already on that list' };
local function command(e)
    local a = e.command:args();
    if (#a == 0 or (a[1]:lower() ~= '/autojoin' and a[1]:lower() ~= '/ajoin')) then return; end
    e.blocked = true;
    if (cfg == nil) then return; end
    local sub = a[2] and a[2]:lower() or nil;
    if (sub == nil) then if (A.on_open ~= nil) then A.on_open(); end
    elseif (sub == 'mode' and a[3]) then
        A.set_mode(a[3]:lower());
        say('Anyone else: ' .. cfg.mode .. '.');
    elseif ((sub == 'join' or sub == 'decline' or sub == 'ask') and a[3]) then
        local ok, why = A.put(sub, a[3]);
        say(ok and ('%s: %s.'):fmt(title(a[3]:lower()), sub) or ('%s %s.'):fmt(a[3], WHY[why] or why));
    elseif (sub == 'remove' and a[3]) then
        say(('%s %s.'):fmt(a[3], A.remove(a[3]) and 'removed' or 'is not on a list'));
    elseif (sub == 'list') then
        say('Anyone else: ' .. cfg.mode .. '.');
        for _, k in ipairs(LISTS) do
            say(('%s: %s'):fmt(title(k), (#cfg[k] > 0) and table.concat(cfg[k], ', ') or '(empty)'));
        end
    else
        for _, l in ipairs(HELP) do say(l); end
    end
end

----------------------------------------------------------------------------------------------------
-- on / off, settings
----------------------------------------------------------------------------------------------------
-- registered once at MeebUI's load and idle while off: start / stop can run inside a packet_in callback (the
-- settings library's character switch at login), where registering packet_in made Ashita call a nil handler.
ashita.events.register('packet_in', 'goomui_autojoin_in', require('modules/report').wrap('Autojoin packets',
    function (e) if (on) then packet_in(e); end end));
ashita.events.register('command', 'goomui_autojoin_cmd', require('modules/report').wrap('Autojoin command',
    function (e) if (on) then command(e); end end));
function A.start()
    if (on) then return; end
    on, addon_at = true, -10;
    import();
    if (standalone()) then say('The autojoin addon is loaded: /addon unload autojoin, and this takes over.'); end
end
function A.stop()
    if (not on) then return; end
    on = false;
end
function A.running() return on; end

-- the autojoin settings table (load and character switch); bar: MeebUI's bar table (autojoin_on)
function A.set_cfg(s)
    cfg = s;
    if (on) then import(); end
end
function A.set_bar(b)
    bar_cfg = b;
    if (b ~= nil and b.autojoin_on) then A.start(); else A.stop(); end
end

----------------------------------------------------------------------------------------------------
-- Settings > Autojoin
----------------------------------------------------------------------------------------------------
local ui = { name = { '' }, msg = nil };
local WHY_UI = { ['not a name'] = 'Not a character name.', already = 'Already on that list.' };
local LIST_TIP = {
    join    = 'Their invites are joined at once.',
    decline = 'Their invites are declined at once.',
    ask     = 'Their invites show as usual, whatever Anyone else says.',
};

function A.page()
    local fs = imgui.GetFontSize();
    W.section('Autojoin', 'Answers party and alliance invites for you: join or decline by name, or for anyone. '
        .. 'Unload the autojoin addon when this is on.');
    local v = { bar_cfg ~= nil and bar_cfg.autojoin_on == true };
    if (imgui.Checkbox('Use Autojoin##aj_on', v) and bar_cfg ~= nil) then
        bar_cfg.autojoin_on = v[1];
        A.set_bar(bar_cfg);
        settings.save('bar');
    end
    W.hover('This character. Also /autojoin (or /ajoin); /autojoin help lists its commands. The first time, the '
        .. 'autojoin addon\'s lists for this character are brought over.');
    if (not on or cfg == nil) then return; end
    if (A.addon_loaded()) then
        W.warn('The autojoin addon is loaded: /addon unload autojoin');
        W.hover('While it is loaded this does nothing, so an invite is never answered twice.');
    end
    local pick = W.choice_row('Anyone else', { { 'join', 'Join' }, { 'decline', 'Decline' }, { 'ask', 'Ask me' } },
        cfg.mode, 'aj_mode', W.col());
    W.hover('Invites from anyone not on a list below. Ask me: the game\'s invite shows as usual.');
    if (pick ~= nil) then A.set_mode(pick); end
    W.section('People', 'Each name is on one list at most: putting it on another moves it.');
    imgui.PushItemWidth(fs * 10);
    if (imgui.InputTextWithHint ~= nil) then imgui.InputTextWithHint('##aj_name', 'name', ui.name, 24);
    else imgui.InputText('##aj_name', ui.name, 24); end
    imgui.PopItemWidth();
    for _, k in ipairs(LISTS) do
        imgui.SameLine();
        if (imgui.Button(('Always %s##aj_put_%s'):fmt((k == 'ask') and 'ask' or k, k))) then
            local ok, why = A.put(k, ui.name[1]);
            if (ok) then ui.name[1], ui.msg = '', nil; else ui.msg = WHY_UI[why] or why; end
        end
        W.hover(LIST_TIP[k]);
    end
    if (ui.msg ~= nil) then imgui.TextDisabled(ui.msg); end
    local gone = nil;
    for _, k in ipairs(LISTS) do
        gone = W.name_list('aj_' .. k, title(k), cfg[k], LIST_TIP[k]) or gone;
    end
    if (gone ~= nil) then A.remove(gone); end
end

return A;
