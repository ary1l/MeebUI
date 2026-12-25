--[[
* MeebUI: the opt-in for the experimental parts, meeb menus and meebChat (dev 12-19: make EXPERIMENTAL clear, an
* opt-in box for them). While one of them is switched on but this character hasn't said yes yet (bar settings
* exp_ok_menus / exp_ok_chat), it doesn't run and a box in the middle of the screen asks: Turn on (yes saved) or Keep
* off (its switches turned off and saved, the game's own menus / chat log stay). Nothing runs before the yes.
--]]
require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');

local M = {};

-- the meeb menus' switches (Game UI page > meeb menus, gui.lua GU_MENUS)
M.MENU_KEYS = { 'cmd_replace', 'main_replace', 'list_replace', 'equip_replace', 'stat_replace', 'items_replace',
    'ki_replace', 'yesno_replace', 'invite_replace', 'choice_replace', 'lists_replace', 'mapw_on',
    'jobset_replace' };

local cfg = nil;
local on_chat = nil;   -- meebui.lua: re-applies meebChat's switch after a yes / no
function M.set_cfg(t) cfg = t; end
function M.set_chat_hook(fn) on_chat = fn; end

local function any_menu()
    if (cfg == nil) then return false; end
    for _, k in ipairs(M.MENU_KEYS) do if (cfg[k] == true) then return true; end end
    return false;
end
-- true: the meeb menus may run (said yes, or none is on)
function M.menus_ok() return cfg ~= nil and (cfg.exp_ok_menus == true or not any_menu()); end
-- true: meebChat may run
function M.chat_ok() return cfg ~= nil and (cfg.exp_ok_chat == true or cfg.goomchat_on ~= true); end

local FLAGS = bit.bor(ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoSavedSettings,
    ImGuiWindowFlags_NoResize);
local WARN = { 1.0, 0.72, 0.25, 1 };
local P_OPEN = { true };

local TEXT = {
    menus = { 'meeb menus', 'MeebUI draws its own look in place of the game\'s menus (Commands, main menu, Items, '
        .. 'Equipment, Status, lists, Yes / No...). They are EXPERIMENTAL: some may not match the game yet, sit in the '
        .. 'wrong place or miss a row. The game keeps its keys, and unticking one (Game UI page) gives the game\'s own '
        .. 'back at once. Please report what you find with a screenshot (/mui bug).' },
    chat = { 'meebChat', 'MeebUI\'s own chat window in place of the game\'s chat log. It is EXPERIMENTAL: lines may '
        .. 'look different from the game\'s, and some may be missed or doubled. /mchat off gives you the game\'s chat '
        .. 'log back at once. Please report what you find with a screenshot (/mui bug).' },
};

local function ask(kind)
    local t = TEXT[kind];
    local d = imgui.GetIO().DisplaySize;
    local w = math.min(d.x * 0.9, theme.px(460));
    imgui.SetNextWindowPos({ math.floor((d.x - w) / 2), math.floor(d.y * 0.25) }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, 0 }, ImGuiCond_Always);
    local answer = nil;
    P_OPEN[1] = true;
    if (imgui.Begin('EXPERIMENTAL: ' .. t[1] .. '##meebui_exp_' .. kind, P_OPEN, FLAGS)) then
        imgui.TextColored(WARN, 'EXPERIMENTAL');
        imgui.PushTextWrapPos(0);
        imgui.Text(t[1] .. ' is switched on for this character.');
        imgui.PopTextWrapPos();
        imgui.Separator();
        imgui.PushTextWrapPos(0);
        imgui.Text(t[2]);
        imgui.PopTextWrapPos();
        imgui.Spacing();
        if (imgui.Button('Turn on (I know it is experimental)##exp_yes_' .. kind)) then answer = true; end
        imgui.SameLine();
        if (imgui.Button('Keep off##exp_no_' .. kind)) then answer = false; end
    end
    imgui.End();
    return answer;
end

function M.render()
    if (cfg == nil) then return; end
    if (not M.menus_ok()) then
        local a = ask('menus');
        if (a == true) then
            cfg.exp_ok_menus = true;
            pcall(settings.save, 'bar');
        elseif (a == false) then
            for _, k in ipairs(M.MENU_KEYS) do if (cfg[k] == true) then cfg[k] = false; end end
            pcall(settings.save, 'bar');
        end
    elseif (not M.chat_ok()) then
        local a = ask('chat');
        if (a == true) then
            cfg.exp_ok_chat = true;
        elseif (a == false) then
            cfg.goomchat_on = false;
        end
        if (a ~= nil) then
            pcall(settings.save, 'bar');
            if (on_chat ~= nil) then pcall(on_chat); end
        end
    end
end

return M;
