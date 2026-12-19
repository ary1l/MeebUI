--[[
* MeebUI: meeb party invite, in place of the game's party / alliance invitation (Game UI page > meeb menus,
* /meebui invite). Off by default (dev's goal 12-17: meeb menus for almost every game window). Untested in game.
*
* An invite that Autojoin leaves to you (or every invite, with Autojoin off) is taken before the game shows it, and
* this card shows instead: who invites you, party or alliance, and Join / Decline. A click answers the server as the
* game's own window would; the game never opens its window ('prtyjoin') or prints its invite line, so the card stays
* until you pick one. While the standalone autojoin addon is loaded, invites are left to the game and that addon.
*
* Sources: (atom0s XiPackets) in 0x00DC GP_SERV_GROUP_SOLICIT_REQ: AnonFlag at 0x0A (0x02: the client hides the
* invite message; left to the game), Kind at 0x0B (5 = alliance, any other = party), sName[16] at 0x0C. The answer is
* out 0x0074 GP_CLI_GROUP_SOLICIT_RES (Res 1 join, 0 decline), sent by modules/autojoin.lua A.answer, which already
* answers invites this way. Window id 'prtyjoin' (Party Invitation) from docs/native-window-ids.md.
--]]

require('common');
local imgui    = require('imgui');
local bit      = require('bit');
local chat     = require('chat');
local settings = require('settings');
local theme    = require('modules/theme');
local ML       = require('modules/menulook');
local snap     = require('modules/snap');

local M = {};

local cfg = nil;
local pending = nil;   -- { name, alliance }
local moved = false;
local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoSavedSettings);

local function say(m) print(chat.header('meebui'):append(chat.message(m))); end

local function standalone_autojoin()
    local ok, r = pcall(function () return AddonManager:IsLoaded('autojoin'); end);
    return ok and r == true;
end

-- packet_in: run for every incoming packet (meebui.lua's packet list)
function M.packet_in(e)
    if (e.id ~= 0x00DC or cfg == nil or cfg.invite_replace ~= true or e.blocked) then return; end
    if (standalone_autojoin()) then return; end
    local d = e.data_modified;
    if (#d < 0x1C) then return; end
    local name = struct.unpack('c16', d, 0x0C + 1):gsub('%z.*$', '');
    if (name == '') then return; end
    if (bit.band(struct.unpack('B', d, 0x0A + 1), 0x02) ~= 0) then return; end   -- the game hides this one: its way
    local A = package.loaded['modules/autojoin'];
    if (A == nil or A.answer == nil) then return; end
    -- Autojoin answers this name itself (its join / decline lists or its Anyone else): leave it to Autojoin
    if (A.running ~= nil and A.running() and A.action_for ~= nil and A.action_for(name:lower()) ~= 'ask') then return; end
    e.blocked = true;
    pending = { name, struct.unpack('B', d, 0x0B + 1) == 5 };
end

local function answer(join)
    local A = package.loaded['modules/autojoin'];
    if (pending == nil or A == nil or A.answer == nil) then return; end
    A.answer(join and 1 or 0);
    say(('%s %s\'s %s invite.'):fmt(join and 'Joined' or 'Declined', pending[1], pending[2] and 'alliance' or 'party'));
    pending = nil;
end

function M.render()
    if (pending == nil or cfg == nil) then return; end
    local d = imgui.GetIO().DisplaySize;
    local w = theme.px(260);
    local x, y = tonumber(cfg.invite_x), tonumber(cfg.invite_y);
    if (x == nil or y == nil) then x, y = math.floor((d.x - w) / 2), math.floor(d.y * 0.3); end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    snap.raise('invite');
    snap.pre('invite', true);
    local fp = theme.font_push((tonumber(cfg.invite_fs) or 100) / 100);
    if (imgui.Begin('##meebui_invite', P_OPEN, FLAGS)) then
        snap.post('invite', snap.all);
        snap.grab('invite');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('invite')) then
            if (wx ~= cfg.invite_x or wy ~= cfg.invite_y) then cfg.invite_x, cfg.invite_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        local text = pending[2] and ('%s invites your party to join an alliance.'):fmt(pending[1])
            or ('%s invites you to join a party.'):fmt(pending[1]);
        ML.prompt(pending[2] and 'Alliance invite' or 'Party invite', text, w);
        local pick = nil;
        for i, row in ipairs({ { 'Join', true }, { 'Decline', false } }) do
            ML.sel_push();
            local hit = ML.selectable(row[1] .. '##ginvite_' .. i, false, 0, { w, 0 });
            ML.sel_pop();
            if (hit and not snap.all) then pick = row; end
        end
        if (pick ~= nil) then answer(pick[2]); end
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.set_cfg(t) cfg = t; end

-- /meebui invite: on / off
function M.command()
    if (cfg == nil) then return nil; end
    cfg.invite_replace = (cfg.invite_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb party invite ' .. (cfg.invite_replace and 'on: invites Autojoin leaves to you show as a meeb card.'
        or 'off: the game\'s own invite.');
end

return M;
