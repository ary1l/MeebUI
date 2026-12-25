--[[
* MeebUI: meeb Faculties, a monster's twelve instincts in place of the game's 'mp_cstm ' (Monstrosity > Customization), part of
* meeb lists (lists_replace, group monstrosity). dev 12-25. Each slot by name with what it costs; a click opens the instincts
* you can put there, as Enter does in the game (modules/aucwin.lua draws that list). Read only: nothing is sent.
*
* Sources:
*   buttons ....... the dev's /mui listprobe 12-25: elements 1-12, three to a row, top to bottom; 13 the species' picture.
*   which slot each button is: vana-client docs/modlog/activities.md (Customization): slot i is button {1, 4, 7, 10, 2, 5, 8,
*     11, 3, 6, 9, 12}[i]. NOT CHECKED IN GAME: a wrong order would only put a name on the wrong slot.
*   what's in them: the game's copy of packet 0x0044 for job 23 (jobsetwin.job_data): 12 x u16 at +8 from its job byte, an
*     instinct is item 0x7400 + n (same notes; the probe's list has the same item ids). 0 or 0xFFFF: empty.
*   cost, name .... Ashita sdk IItem InstinctCost, Name.
* The game's window stays when any of it doesn't read. Untested in game.
--]]
require('common');
local bit      = require('bit');
local imgui    = require('imgui');
local settings = require('settings');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local ML       = require('modules/menulook');
local U        = require('modules/ui');

local M = { at = -10 };
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local ID, WANT = 'mp_cstm ', { ['mp_cstm '] = true };
local SLOT = {};   -- button -> slot
for i, b in ipairs({ 1, 4, 7, 10, 2, 5, 8, 11, 3, 6, 9, 12 }) do SLOT[b] = i; end
local rd16 = ashita.memory.read_uint16;

local function read()
    local b = require('modules/jobsetwin').job_data(23);
    if (b == nil) then return nil; end
    local rm = AshitaCore:GetResourceManager();
    local t = { used = 0 };
    for i = 1, 12 do
        local n = bit.band(rd16(b + 8 + (i - 1) * 2), 0xFFFF);
        if (n == 0 or n == 0xFFFF) then t[i] = false;
        else
            local it = (n < 0x400) and rm:GetItemById(0x7400 + n) or nil;
            if (it == nil or it.Name == nil or (it.Name[1] or '') == '') then return nil; end
            t[i] = { name = it.Name[1], cost = it.InstinctCost or 0, item = it };
            t.used = t.used + t[i].cost;
        end
    end
    return t;
end

local hidden = false;
function M.restore()
    if (not hidden) then return; end
    pcall(U.game_windows_vis, WANT, 1);
    pcall(U.game_windows_cursor, WANT, 1);
    hidden = false;
end

local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local out, got, got_at, moved = {}, nil, -10, false;

local function draw(t, x, y, cur, here)
    imgui.SetNextWindowPos({ tonumber(cfg.monfac_x) or x, tonumber(cfg.monfac_y) or y }, ImGuiCond_Always);
    snap.raise('monfac');
    snap.pre('monfac', true);
    local fp = theme.font_push((tonumber(cfg.lists_fs) or 100) / 100);
    if (imgui.Begin('##meebui_monfac', P_OPEN, FLAGS)) then
        snap.post('monfac', snap.all);
        snap.grab('monfac');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('monfac')) then
            if (wx ~= cfg.monfac_x or wy ~= cfg.monfac_y) then cfg.monfac_x, cfg.monfac_y, moved = wx, wy, true; end
        elseif (moved) then moved = false; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        M.right, M.at = wx + ww, os.clock();
        ML.title('Faculties');
        local x0, cw, gap = imgui.GetCursorPosX(), 0, theme.px(8);
        for i = 1, 12 do cw = math.max(cw, (imgui.CalcTextSize(t[i] and t[i].name or '(empty)'))); end
        cw = cw + theme.px(8);
        for b = 1, 12 do
            local e, col = t[SLOT[b]], (b - 1) % 3;
            if (col > 0) then imgui.SameLine(x0 + col * (cw + gap)); end
            local on = here and cur == b;
            ML.sel_push();
            ML.lit(on, false, cw);
            if (not e) then imgui.PushStyleColor(ImGuiCol_Text, ML.OFF); end
            local hit = ML.selectable((e and e.name or '(empty)') .. '##monfac' .. b, on, 0, { cw, 0 });
            if (not e) then imgui.PopStyleColor(1); end
            ML.sel_pop();
            if (e and imgui.IsItemHovered()) then imgui.SetTooltip('Cost ' .. e.cost); end
            local hov = ML.hover_new('monfac', b);   -- the slot under the mouse lights the game's cursor too, as the other lists
            if (here and not snap.all) then
                if (hit) then pcall(U.game_pick, ID, b); elseif (hov and not on) then pcall(U.game_pick, ID, b, false, 'move'); end
            end
        end
        imgui.TextColored(ML.text(), 'Cost in use: ' .. t.used);
        if (here) then ML.back(ID); end
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    local off = type(cfg.lists_off) == 'table' and cfg.lists_off.monstrosity;
    if (cfg.lists_replace ~= true or off) then M.restore(); return; end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);
    if (not ok or (n or 0) == 0) then M.restore(); got = nil; return; end
    local now = os.clock();
    if (got == nil or now - got_at > 0.5) then
        local okr, t = pcall(read);
        got, got_at = okr and t or nil, now;
    end
    if (got == nil) then M.restore(); return; end
    pcall(U.game_windows_vis, WANT, 0);
    pcall(U.game_windows_cursor, WANT, 0);
    hidden = true;
    local d = imgui.GetIO().DisplaySize;
    local okf, f = pcall(U.focus_id);
    local okc, cur = pcall(U.game_window_cursor, ID);
    draw(got, math.floor(out[2] * d.x), math.floor(out[3] * d.y), okc and cur or nil, okf and f == ID);
end

function M.reset()
    if (cfg ~= nil) then cfg.monfac_x, cfg.monfac_y = nil, nil; pcall(snap.detach, 'monfac'); end
end

return M;
