--[[
* MeebUI: meeb Choices, in place of the game's NPC choice list (Game UI page, /meebui choice).
*
* While an NPC's question is up (the game's 'query' window), the game's list is hidden and this one is drawn where it
* was: the question and every option, lit by the game's own cursor. The game keeps the keys and the pad. A click on a
* row the game shows moves the game's cursor there; a click on the lit row picks it as Enter would (modules/ui.lua
* game_pick). Rows the game hasn't scrolled to are lit and listed but are reached with the keys. Nothing is sent by
* MeebUI itself.
*
* Source: genoxd/ffxi_hide_ui (ISC licence) engine/game.h, the query class's controller: +0x08 its window, +0x14 the
* options (a list: node +0x00 next, +0x10 item, +0x14 removed), +0x24 the count, +0x30 the cursor (from 0), +0x32 the
* first shown (the window's cursor is cursor - top + 1), +0x36 the title's glyph count (u8), +0x38 its int16 glyphs;
* an option: +0x04 int16 glyphs, +0x106 their count (u8). A glyph 0..0x5F is the character + 0x20; below 0 a colour;
* 0x60 and up a two-byte character, which MeebUI can't turn back yet and shows as '?'. The controller is the window's
* class instance (+0x0C, sruon/Ashita4-MenuManager m_pMP), used only when its +0x08 is the window and the options read
* back to the count with the cursor inside them; else the game's list stays.
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local settings = require('settings');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local U     = require('modules/ui');
local snap  = require('modules/snap');
local MW    = require('modules/mainwin');   -- move_one / unmove_id: windows the visibility bytes don't hide

local M = {};

local ID = 'query   ';
local WANT = { [ID] = true };
local rd32, rd16, rd8 = ashita.memory.read_uint32, ashita.memory.read_int16, ashita.memory.read_uint8;
local cfg = nil;
local hidden = false;
local out = {};
local moved = false;
local P_OPEN = { true };
local lastcur = nil;
-- the game's item info box (an exchange NPC's "Which item?" list: icon + description, dev shot 12-18) isn't hidden
-- by the visibility bytes: moved off screen while the meeb choice shows, as meeb main menu does (checkwin.lua);
-- the lit row's item description shows in the choice instead.
local INFO = { ['iteminfo'] = true };
local iout = {};
local info_moved = false;
M.has_info = false;   -- the game's item box is up under this list and put away here (modules/npcitem.lua leaves it alone)

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
-- Ashita 4.3's BeginChild takes child flags (a number), not the old bool
local NOBORDER = ((ashita.interface_version or 0) >= 4.3) and 0 or false;
local PANEL_BG = theme.u32(14, 12, 6, 200);

-- n int16 glyphs at p as text: 0..0x5F printable ASCII, colours dropped, two-byte characters '?'.
-- Two-byte characters by glyph number, filled from what the game shows (dev 12-18: a battlefield list's star read
-- '?'); one not known yet is named once in chat with its number, so it can be added.
local GLYPH = {
    [0x60] = '',   -- drawn as nothing in the game's list (dev's shots 12-18: "Equipment for purchase." / "Learn about Sheol: Gaol." read '.?')
};
local told_glyph = {};
local function glyphs(p, n)
    local t = {};
    for i = 0, math.min(n, 127) - 1 do
        local g = rd16(p + 2 * i);
        if (g >= 0x60 and GLYPH[g] ~= nil) then t[#t + 1] = GLYPH[g];
        elseif (g >= 0x60) then
            t[#t + 1] = '?';
            if (not told_glyph[g]) then
                told_glyph[g] = true;
                print(('[MeebUI] meeb Choices: a character MeebUI can\'t show yet (glyph %d / 0x%X) shows as ?; tell the dev which one it is in the game\'s list.'):format(g, g));
            end
        elseif (g >= 0) then t[#t + 1] = string.char(g + 0x20); end
    end
    return table.concat(t);
end

-- The open question: title, options, cursor (from 0), top (from 0), window; nil when it doesn't read back whole.
local function read()
    local win = U.game_window_addr(ID);
    if (win == nil) then return nil; end
    local ctl = rd32(win + 0x0C);
    if (ctl == nil or ctl < 0x10000 or rd32(ctl + 0x08) ~= win) then return nil; end
    local count, cur, top = rd32(ctl + 0x24), rd16(ctl + 0x30), rd16(ctl + 0x32);
    if (count < 1 or count > 64 or cur < 0 or cur >= count or top < 0 or top > cur) then return nil; end
    local opts, node, steps = {}, rd32(ctl + 0x14), 0;
    while (node ~= 0 and node >= 0x10000 and steps < 512) do
        steps = steps + 1;
        if (rd8(node + 0x14) == 0) then
            local item = rd32(node + 0x10);
            if (item < 0x10000) then return nil; end
            opts[#opts + 1] = glyphs(item + 0x04, rd8(item + 0x106));
        end
        node = rd32(node);
    end
    if (#opts ~= count) then return nil; end
    return glyphs(ctl + 0x38, rd8(ctl + 0x36)), opts, cur, top, win;
end

local function give_back()
    M.has_info = false;
    if (info_moved) then
        pcall(MW.unmove_id, 'iteminfo');
        info_moved = false;
    end
    if (hidden) then
        pcall(U.game_windows_vis, WANT, 1);
        pcall(U.game_windows_cursor, WANT, 1);
        hidden = false;
    end
    lastcur = nil;
end

-- the lit row's item description (only while the game had its item info box up), decoded as meeb Equipment does
local descs = {};
local function item_desc(name)
    if (name == nil or name == '') then return nil; end
    local d = descs[name];
    if (d ~= nil) then return d or nil; end
    d = false;
    local okr, res = pcall(function () return AshitaCore:GetResourceManager():GetItemByName(name, 0); end);
    if (okr and res ~= nil and res.Description ~= nil and res.Description[1] ~= nil) then
        local oke, EW = pcall(require, 'modules/equipwin');
        if (oke and EW.decode ~= nil) then
            local okd, s = pcall(EW.decode, res.Description[1]);
            if (okd and s ~= nil and s ~= '') then d = s; end
        end
    end
    descs[name] = d;
    return d or nil;
end

local function draw(title, opts, cur, top, win, rect, info)
    local d = imgui.GetIO().DisplaySize;
    local ex, ey = tonumber(cfg.choice_x), tonumber(cfg.choice_y);
    local w = theme.px(340);
    if (ex == nil or ey == nil) then
        ex, ey = math.floor(rect[1] * d.x), math.floor(rect[2] * d.y);
        -- Move windows' sample, never placed: clear of the settings window (snap.sample_spot; dev 12-24)
        if (win == nil and snap.all and snap.sample_spot ~= nil) then ex, ey = snap.sample_spot('choice', ex, ey, w, theme.px(110)); end
    end
    imgui.SetNextWindowPos({ ex, ey }, ImGuiCond_Always);
    snap.raise('choice');
    snap.pre('choice', true);
    local fp = theme.font_push((tonumber(cfg.choice_fs) or 100) / 100);
    if (imgui.Begin('##meebui_choice', P_OPEN, FLAGS)) then
        snap.post('choice', snap.all);
        snap.grab('choice');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('choice')) then
            if (wx ~= cfg.choice_x or wy ~= cfg.choice_y) then cfg.choice_x, cfg.choice_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');   -- meeb Commands' look
        ML.prompt(ML.npc() or 'Choose', title, w);   -- mascot, who asks, the question, a line (meeb look)
        local shown = (win ~= nil) and rd16(win + 0x58) or 0;   -- (nil: Move windows' sample)
        imgui.BeginChild('##gchoice_rows', { w, math.min(#opts, 8) * imgui.GetTextLineHeightWithSpacing() + 4 }, NOBORDER);
        for i, text in ipairs(opts) do
            local on = (i - 1 == cur);
            ML.sel_push();   -- the lit row: soft accent bar, as meeb Commands (menulook)
            ML.lit(on, false, imgui.GetContentRegionAvail() or w);
            local hit = ML.selectable(text .. '##gchoice_' .. i, on);
            ML.sel_pop();
            if (hit and not snap.all) then
                local button = i - top;   -- the game's row on its page, from 1
                if (button >= 1 and button <= shown) then pcall(U.game_pick, ID, button, true, on and 'ok' or 'move'); end
            end
            if (on and lastcur ~= cur) then imgui.SetScrollHereY(0.5); end
        end
        lastcur = cur;
        imgui.EndChild();
        if (info) then
            -- the item in the game's box itself (modules/npcitem.lua); the row's name looked up only when that can't be read
            local okn, NI = pcall(require, 'modules/npcitem');
            local res = okn and NI.read() or nil;
            local d = (res == nil) and item_desc(opts[cur + 1]) or nil;
            if (res ~= nil) then
                imgui.Separator();
                NI.body(res, w);
            elseif (d ~= nil) then
                imgui.Separator();
                imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
                imgui.TextColored({ 0.85, 0.85, 0.85, 1 }, d);
                imgui.PopTextWrapPos();
            end
        end
        ML.back(ID);   -- right click: back, as Escape (the two clicks to pick stay: dev 12-22)
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    if (cfg.choice_replace ~= true) then give_back(); return; end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);   -- true: still open while hidden
    local okr, title, opts, cur, top, win = false, nil, nil, nil, nil, nil;
    if (ok and n > 0) then okr, title, opts, cur, top, win = pcall(read); end
    if (okr and opts ~= nil) then
        pcall(U.game_windows_vis, WANT, 0);
        pcall(U.game_windows_cursor, WANT, 0);
        hidden = true;
        local oki, ni = pcall(U.game_windows, INFO, iout, false, true);
        local info = oki and (ni or 0) > 0;
        M.has_info = info;
        if (info) then
            pcall(MW.move_one, iout[1], iout[2], iout[3]);
            info_moved = true;
        elseif (info_moved) then
            pcall(MW.unmove_id, 'iteminfo');
            info_moved = false;
        end
        draw(title, opts, cur, top, win, { out[2], out[3] }, info);
    else
        give_back();
        -- Move windows: a sample, so its place can be set before an NPC asks (dev 12-19: Yes/No and Choices showed
        -- only while the game asked, too briefly to move)
        if (snap.all) then draw('Sample question', { 'First choice', 'Second choice', 'Third choice' }, 0, 0, nil, { 0.40, 0.30 }, false); end
    end
end

function M.restore() give_back(); end

function M.set_cfg(t) cfg = t; end

function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.choice_x, cfg.choice_y = nil, nil;
        pcall(snap.detach, 'choice');
        pcall(function () require('modules/npcitem').reset(); end);   -- and the item box's
        pcall(settings.save, 'bar');
        return 'meeb Choices: back where the game\'s list opens.';
    end
    cfg.choice_replace = (cfg.choice_replace ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Choices ' .. (cfg.choice_replace and 'on: it takes the place of the game\'s NPC choice lists.' or 'off.');
end

return M;
