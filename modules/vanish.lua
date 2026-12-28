--[[
* MeebUI Vanish: hides other players' models on your screen (the Vanish addon, Copyright (c) 2026 Broguypal,
* BSD 3-Clause, github.com/Broguypal/Addons; its notice is at the end of this header), inside MeebUI.
* Off until turned on (Settings > Vanish; key vanish_on in bar.lua). /vanish (or /van) and its commands as before.
*
*   settings ..... config/addons/meebui/<Name>_<id>/vanish.lua (alias 'vanish'): mode, blacklist, whitelist. The
*                  first time, the character's config/addons/vanish/<Name>_<id>/settings.lua (the Ashita port's
*                  comma-separated lists) is brought over.
*   how .......... as the addon's native module: on every player entity (Type 0, not you), bit 0x1000 of
*                  Render.Flags1 (entity +0x124; Ashita SDK ffxi/entity.h) hides the model. As the Ashita port: the
*                  bit is owned only when this module set it from clear (by server id and name), only owned bits are
*                  cleared again, and ownership is dropped on a zone or character change. Nothing is sent and no
*                  packet is read. Party and alliance members count only when in this zone with a matching id.
*   addon ........ while the standalone vanish addon is loaded, this does nothing (/addon unload vanish).
*   modes ........ vanish: the blacklist is hidden. vanishga: only the whitelist, your party and alliance are drawn.
*
* Copyright © 2026 Broguypal
*
* Redistribution and use in source and binary forms, with or without
* modification, are permitted provided that the following conditions are met:
*
* 1. Redistributions of source code must retain the above copyright notice, this
*    list of conditions and the following disclaimer.
*
* 2. Redistributions in binary form must reproduce the above copyright notice,
*    this list of conditions and the following disclaimer in the documentation
*    and/or other materials provided with the distribution.
*
* 3. Neither the name of the copyright holder nor the names of its contributors
*    may be used to endorse or promote products derived from this software
*    without specific prior written permission.
*
* THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
* ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
* WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
* DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
* ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
* (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
* LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
* ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
* (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
* SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
]]--

require('common');
local bit      = require('bit');
local chat     = require('chat');
local imgui    = require('imgui');
local settings = require('settings');
local W        = require('modules/widgets');

local V = { };

V.defaults = T{
    mode      = 'vanish',     -- vanish or vanishga
    blacklist = T{ },         -- lower-case names: hidden in Vanish mode
    whitelist = T{ },         -- lower-case names: drawn in Vanishga mode (with your party and alliance)
    imported  = false,        -- the vanish addon's settings were looked for
};

local HIDE_BIT = 0x1000;      -- Render.Flags1 (as the addon)
local MAX_INDEX = 0x8FF;      -- last entity index looked at (as the addon)
local FIRST, LAST = 0x400, 0x6FF;   -- the players' entity indexes (modules/cmdmenu.lua)
local cfg, bar_cfg = nil, nil;
local on, paused = false, false;   -- paused: /vanish off or Pause (not saved)
local owned = { };            -- index -> { id, name }: this module set the bit
local session, session_zone = nil, nil;   -- your server id and zone: a change drops ownership
local addon_on, addon_at = false, -10;   -- the standalone vanish addon is loaded (looked at once a second)
local black, white, lists_of = { }, { }, nil;
local low, lows = { }, 0;   -- a name in small letters, kept

local function say(m) print(chat.header('vanish'):append(chat.message(m))); end

local function set_of(list)
    local s = { };
    for _, n in ipairs(list or { }) do s[n] = true; end
    return s;
end
local function has(list, name)
    for _, n in ipairs(list or { }) do if (n == name) then return true; end end
    return false;
end
local function list_key(which)
    if (which == 'blacklist' or which == 'whitelist') then return which; end
    return (cfg and cfg.mode == 'vanishga') and 'whitelist' or 'blacklist';
end
local function lists_changed() lists_of = nil; end

----------------------------------------------------------------------------------------------------
-- hiding (the Ashita port's engine)
----------------------------------------------------------------------------------------------------
local function clear_bit(ent, i)
    local f = ent:GetRenderFlags1(i) or 0;
    if (bit.band(f, HIDE_BIT) ~= 0) then ent:SetRenderFlags1(i, bit.band(f, bit.bnot(HIDE_BIT))); end
end

-- shows everyone this module hid that is still the same entity
local function restore_all()
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i, o in pairs(owned) do
        if (ent:GetServerId(i) == o.id and ent:GetName(i) == o.name) then clear_bit(ent, i); end
    end
    owned = { };
end

local function standalone()
    local now = os.clock();
    if (now - addon_at >= 1) then
        addon_at = now;
        local ok, r = pcall(function () return AddonManager:IsLoaded('vanish'); end);
        addon_on = ok and r == true;
    end
    return addon_on;
end

local exempt, turn, none = { }, 0, false;
local function hide_him(ent, i, name, vanishga)
    if (exempt[i] or ent:GetType(i) ~= 0) then return false; end
    local k = low[name];
    if (k == nil) then
        if (lows >= 2000) then low, lows = { }, 0; end
        k = name:lower(); low[name], lows = k, lows + 1;
    end
    if (vanishga) then return not white[k]; end
    return black[k] == true;
end

local function look(ent, a, b, by, vanishga)
    for i = a, b, by do
        if (owned[i] == nil) then
            local id = ent:GetServerId(i);
            if (id ~= nil and id ~= 0) then
                local name = ent:GetName(i) or '';
                if (hide_him(ent, i, name, vanishga)) then
                    local f = ent:GetRenderFlags1(i) or 0;
                    if (bit.band(f, HIDE_BIT) == 0) then
                        ent:SetRenderFlags1(i, bit.bor(f, HIDE_BIT));
                        owned[i] = { id = id, name = name };
                    end
                end
            end
        end
    end
end

local function tick()
    if (cfg == nil or paused) then return; end
    if (standalone()) then if (next(owned) ~= nil) then restore_all(); end return; end
    local mm = AshitaCore:GetMemoryManager();
    local ent, party = mm:GetEntity(), mm:GetParty();
    -- you, by index and server id (both, or nothing yet: a zone line)
    local me, myid = party:GetMemberTargetIndex(0), party:GetMemberServerId(0);
    if (me == nil or me == 0 or myid == nil or myid == 0 or ent:GetServerId(me) ~= myid) then owned = { }; return; end
    local zone = party:GetMemberZone(0);
    if (session ~= myid or session_zone ~= zone) then owned, session, session_zone = { }, myid, zone; end
    for i in pairs(exempt) do exempt[i] = nil; end
    exempt[me] = true;
    for m = 1, 17 do
        if (party:GetMemberIsActive(m) ~= 0) then
            local i, id = party:GetMemberTargetIndex(m), party:GetMemberServerId(m);
            if (i ~= nil and i > 0 and id ~= nil and id ~= 0 and party:GetMemberZone(m) == zone
                and ent:GetServerId(i) == id) then exempt[i] = true; end
        end
    end
    if (lists_of ~= cfg) then black, white, lists_of, none = set_of(cfg.blacklist), set_of(cfg.whitelist), cfg, #(cfg.blacklist or { }) == 0; end
    local vanishga = (cfg.mode == 'vanishga');
    -- who is hidden now: every frame (the game puts the flag back)
    for i, o in pairs(owned) do
        if (ent:GetServerId(i) ~= o.id or ent:GetName(i) ~= o.name) then owned[i] = nil;
        elseif (not hide_him(ent, i, o.name, vanishga)) then clear_bit(ent, i); owned[i] = nil;
        else
            local f = ent:GetRenderFlags1(i) or 0;
            if (bit.band(f, HIDE_BIT) == 0) then ent:SetRenderFlags1(i, bit.bor(f, HIDE_BIT)); end
        end
    end
    if (not vanishga and none) then return; end   -- (an empty blacklist: nobody to look for)
    -- anyone new: a quarter of the players' places a frame, and a sixteenth of all the others (looking at every one of
    -- 2,303 places each frame was 0.5 ms, a dev's recording 12-27)
    look(ent, FIRST + turn % 4, LAST, 4, vanishga);
    look(ent, 1 + turn, FIRST - 1, 16, vanishga);
    look(ent, LAST + 1 + turn, MAX_INDEX, 16, vanishga);
    turn = (turn + 1) % 16;
end

function V.hidden_count()
    local n = 0;
    for _ in pairs(owned) do n = n + 1; end
    return n;
end
function V.paused() return paused; end
function V.addon_loaded() return addon_on; end
function V.pause(p)
    paused = p;
    if (p) then pcall(restore_all); end
end

----------------------------------------------------------------------------------------------------
-- lists, mode
----------------------------------------------------------------------------------------------------
local function my_name()
    local n = AshitaCore:GetMemoryManager():GetParty():GetMemberName(0);
    return (n or ''):lower();
end

function V.set_mode(m)
    if (cfg == nil or (m ~= 'vanish' and m ~= 'vanishga')) then return; end
    cfg.mode = m;
    paused = false;   -- (as the port: picking a mode resumes)
    settings.save('vanish');
end
-- returns true, or false and why
function V.add(which, name)
    local key = list_key(which);
    name = (name or ''):gsub('^%s+', ''):gsub('%s+$', ''):lower();
    if (cfg == nil) then return false, 'not loaded'; end
    if (not name:match('^[a-z][a-z%-]*$')) then return false, 'not a name'; end
    if (key == 'blacklist' and name == my_name()) then return false, 'you'; end
    if (has(cfg[key], name)) then return false, 'already'; end
    cfg[key][#cfg[key] + 1] = name;
    table.sort(cfg[key]);
    lists_changed();
    settings.save('vanish');
    return true;
end
function V.remove(which, name)
    local key = list_key(which);
    if (cfg == nil) then return false; end
    for i, n in ipairs(cfg[key]) do
        if (n == (name or ''):lower()) then
            table.remove(cfg[key], i);
            lists_changed();
            settings.save('vanish');
            return true;
        end
    end
    return false;
end
function V.clear(which)
    local key = list_key(which);
    if (cfg == nil) then return; end
    cfg[key] = T{ };
    lists_changed();
    settings.save('vanish');
end

-- the name of your current target when it is another player, else nil
function V.target_name()
    local t = AshitaCore:GetMemoryManager():GetTarget();
    local i = t and t:GetTargetIndex(0) or 0;
    if (i == 0) then return nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    if (ent:GetServerId(i) == 0 or ent:GetType(i) ~= 0) then return nil; end
    local n = ent:GetName(i);
    if (n == nil or n == '' or n:lower() == my_name()) then return nil; end
    return n;
end

-- the first time per character: the standalone addon's lists and mode (Ashita port: comma-separated strings)
local function import()
    if (cfg == nil or cfg.imported) then return; end
    local folder = settings.settings_path():match('([^\\]+)\\+$');
    if (folder == nil or folder == 'defaults') then return; end
    cfg.imported = true;
    local path = ('%sconfig\\addons\\vanish\\%s\\settings.lua'):fmt(AshitaCore:GetInstallPath(), folder);
    if (ashita.fs.exists(path)) then
        local fn = loadfile(path);
        local ok, old = false, nil;
        if (fn ~= nil) then ok, old = pcall(fn); end
        if (ok and type(old) == 'table') then
            local n = 0;
            for _, key in ipairs({ 'blacklist', 'whitelist' }) do
                for name in tostring(old[key] or ''):gmatch('[^,]+') do
                    name = name:match('^%s*(.-)%s*$'):lower();
                    if (name:match('^[a-z][a-z%-]*$') and not has(cfg[key], name)) then
                        cfg[key][#cfg[key] + 1] = name;
                        n = n + 1;
                    end
                end
                table.sort(cfg[key]);
            end
            if (old.mode == 'vanish' or old.mode == 'vanishga') then cfg.mode = old.mode; end
            lists_changed();
            say(('%d name(s) brought over from the vanish addon.'):fmt(n));
        end
    end
    settings.save('vanish');
end

----------------------------------------------------------------------------------------------------
-- /vanish, /van (the addon's commands, and the port's on / off)
----------------------------------------------------------------------------------------------------
local HELP = {
    '/vanish (or /van): open the Vanish page.  vanish | vanishga | cycle: the mode.  off | on: pause / resume.',
    'add <name> | remove <name>: the active mode\'s list.  blacklist add|remove <name>, whitelist add|remove <name>.',
    'list: both lists.  clear: empty the active mode\'s list.  To bind a key: /bind <key> /vanish cycle',
};
local WHY = { ['not a name'] = 'is not a character name', you = 'is you: you always stay drawn',
    already = 'is already on' };
local function mode_line()
    return (cfg.mode == 'vanishga') and 'Vanishga mode: only the whitelist, your party and your alliance are drawn.'
        or 'Vanish mode: everyone on the blacklist is hidden.';
end
local function edit(key, act, name)
    if (act == 'add') then
        local ok, why = V.add(key, name);
        say(ok and ('%s added to the %s.'):fmt(name, key) or ('%s %s.'):fmt(name, WHY[why] or why));
    else
        say(('%s %s the %s.'):fmt(name, V.remove(key, name) and 'removed from' or 'is not on', key));
    end
end
local function command(e)
    local a = e.command:args();
    if (#a == 0 or (a[1]:lower() ~= '/vanish' and a[1]:lower() ~= '/van')) then return; end
    e.blocked = true;
    if (cfg == nil) then return; end
    local sub = a[2] and a[2]:lower() or nil;
    if (sub == nil) then if (V.on_open ~= nil) then V.on_open(); end
    elseif (sub == 'vanish' or sub == 'vanishga') then V.set_mode(sub); say(mode_line());
    elseif (sub == 'cycle') then V.set_mode((cfg.mode == 'vanish') and 'vanishga' or 'vanish'); say(mode_line());
    elseif (sub == 'off' or sub == 'on') then
        V.pause(sub == 'off');
        say(paused and 'Paused: everyone it hid is shown. /vanish on resumes.' or mode_line());
    elseif ((sub == 'add' or sub == 'remove') and a[3]) then edit(list_key(nil), sub, a[3]);
    elseif ((sub == 'blacklist' or sub == 'whitelist') and (a[3] == 'add' or a[3] == 'remove') and a[4]) then
        edit(sub, a[3], a[4]);
    elseif (sub == 'list') then
        say(mode_line() .. (paused and ' (paused)' or ''));
        say('Blacklist: ' .. ((#cfg.blacklist > 0) and table.concat(cfg.blacklist, ', ') or '(empty)'));
        say('Whitelist: ' .. ((#cfg.whitelist > 0) and table.concat(cfg.whitelist, ', ') or '(empty)'));
    elseif (sub == 'clear') then V.clear(nil); say(('The %s is empty.'):fmt(list_key(nil)));
    else
        for _, l in ipairs(HELP) do say(l); end
    end
end

----------------------------------------------------------------------------------------------------
-- on / off, settings
----------------------------------------------------------------------------------------------------
function V.start()
    if (on) then return; end
    on, paused, session, addon_at = true, false, nil, -10;
    import();
    if (standalone()) then say('The vanish addon is loaded: /addon unload vanish, and this takes over.'); end
end
function V.stop()
    if (not on) then return; end
    on = false;
    pcall(restore_all);
end
function V.running() return on; end
V.unload = V.stop;

local report = require('modules/report');
report.hook('d3d_present', 'goomui_vanish', 'Vanish', tick, V.running);
report.hook('command', 'goomui_vanish_cmd', 'Vanish command', command, V.running);

-- the vanish settings table (load and character switch); bar: MeebUI's bar table (vanish_on)
function V.set_cfg(s)
    if (on) then pcall(restore_all); end
    cfg, session = s, nil;
    lists_changed();
    if (on) then import(); end
end
function V.set_bar(b)
    bar_cfg = b;
    if (b ~= nil and b.vanish_on) then V.start(); else V.stop(); end
end

----------------------------------------------------------------------------------------------------
-- Settings > Vanish
----------------------------------------------------------------------------------------------------
local ui = { black = { '' }, white = { '' }, msg = nil };
local WHY_UI = { ['not a name'] = 'Not a character name.', you = 'That is you: you always stay drawn.',
    already = 'Already on the list.' };

-- one list: its names with Remove, then a name box with Add and Add target
local function list_box(key, title, tip, buf)
    local fs = imgui.GetFontSize();
    W.section(title, tip);
    imgui.PushItemWidth(fs * 10);
    if (imgui.InputTextWithHint ~= nil) then imgui.InputTextWithHint('##van_in_' .. key, 'name', buf, 24);
    else imgui.InputText('##van_in_' .. key, buf, 24); end
    imgui.PopItemWidth();
    imgui.SameLine();
    if (imgui.Button('Add##van_add_' .. key)) then
        local ok, why = V.add(key, buf[1]);
        if (ok) then buf[1], ui.msg = '', nil; else ui.msg = { key, WHY_UI[why] or why }; end
    end
    imgui.SameLine();
    local t = V.target_name();
    if (t ~= nil) then
        if (imgui.Button('Add ' .. t .. '##van_tg_' .. key)) then V.add(key, t); end
        W.hover('Your target.');
    else
        imgui.TextDisabled('or target a player');
        W.hover('Target another player (not you), and a button to add them shows here.');
    end
    if (ui.msg ~= nil and ui.msg[1] == key) then imgui.TextDisabled(ui.msg[2]); end
    local gone = W.name_list('van_' .. key, title, cfg[key]);
    if (gone ~= nil) then V.remove(key, gone); end
end

function V.page()
    local fs = imgui.GetFontSize();
    W.section('Vanish', 'Vanish (Broguypal\'s addon) inside MeebUI: hides other players\' models on your screen only. '
        .. 'Nothing is sent to the server. Unload the vanish addon when this is on, or /vanish runs twice.');
    local v = { bar_cfg ~= nil and bar_cfg.vanish_on == true };
    if (imgui.Checkbox('Use Vanish##van_on', v) and bar_cfg ~= nil) then
        bar_cfg.vanish_on = v[1];
        V.set_bar(bar_cfg);
        settings.save('bar');
    end
    W.hover('This character. Also /vanish (or /van); /vanish help lists its commands. The first time, the vanish '
        .. 'addon\'s lists for this character are brought over.');
    if (not on or cfg == nil) then return; end
    if (V.addon_loaded()) then
        W.warn('The vanish addon is loaded: /addon unload vanish');
        W.hover('While it is loaded this does nothing, so the two never fight over the same players.');
    else
        imgui.SameLine();
        if (imgui.Button((paused and 'Resume' or 'Pause') .. '##van_pause')) then V.pause(not paused); end
        W.hover('Until you resume, pick a mode or reload: shows everyone it hid. Also /vanish off and /vanish on.');
        imgui.SameLine();
        imgui.TextDisabled(paused and 'Paused' or ('Hiding %d now'):fmt(V.hidden_count()));
    end
    local pick = W.choice_row('Mode', { { 'vanish', 'Hide the blacklist' }, { 'vanishga', 'Show only the whitelist' } },
        cfg.mode, 'van_mode', W.col());
    W.hover('Hide the blacklist: Vanish mode. Show only the whitelist: Vanishga mode, which also draws your party and '
        .. 'alliance. /vanish cycle swaps them; to bind a key: /bind <key> /vanish cycle');
    if (pick ~= nil) then V.set_mode(pick); end
    list_box('blacklist', 'Blacklist', 'Hidden in Vanish mode (Hide the blacklist).', ui.black);
    list_box('whitelist', 'Whitelist', 'Drawn in Vanishga mode (Show only the whitelist), with your party and alliance.',
        ui.white);
end

return V;
