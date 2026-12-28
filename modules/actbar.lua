--[[
* MeebUI: the meeb action bar (dev 12-18, after iLVL-Key's Bars' Self Actions bar; no code from it). Off by default
* (cfg.actbar_on; /mui actbar). While on, your own spell, item, weapon skill or ability shows in a small movable meeb
* panel: its name, who it's aimed at, a fill, then done / the damage / missed / interrupted for a moment
* (modules/acts.lua reads them from the action packet).
*
* The game's own cast bar (window 'casttime', genoxd's hide_ui window list; XIUI+'s native HUD list names it the
* same) is hidden while this is on (cfg.actbar_hide ~= false): its visibility bytes to 0 and moved off screen with
* the game's own move, as the content timer does with the game's count (modules/ctimer.lua: the game still drew a
* gauge with its bytes at 0). Given back when switched off or on unload.
* For your own spells and items the fill is the game's own cast bar (its percent, IMemoryManager:GetCastBar), so Fast
* Cast counts.
* Untested in game.
--]]

require('common');
local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local acts     = require('modules/acts');

local M = {};
local cfg = nil;
local placed, moved = false, false;
local p_open = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoSavedSettings);
local PANEL_BG = theme.u32(14, 12, 6, 150);

function M.on() return cfg ~= nil and cfg.actbar_on == true; end

------------------------------------------------------------
-- the game's cast bar
------------------------------------------------------------
local GAME = { ['casttime'] = true };
local away = nil;     -- { win, x, y }: the game's own place for the window we moved
local hidden = false;

local function hide_game()
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.game_window_addr == nil) then return; end
    local okw, win = pcall(U.game_window_addr, 'casttime');
    if (not okw or win == nil) then away = nil; return; end
    pcall(U.game_windows_vis, GAME, 0);
    hidden = true;
    if (away ~= nil and away[1] ~= win) then away = nil; end   -- a new window
    local okr, rw = pcall(U.game_ref);
    local okp, x, y = pcall(U.game_window_pos, win);
    if (not okr or rw == nil or not okp or x == nil) then return; end
    if (away == nil) then
        local okm, did = pcall(U.game_window_move, win, x + rw, y);
        if (okm and did) then away = { win, x, y }; end
    elseif (x ~= away[2] + rw) then   -- the game put it back: keep its new place, move again
        away[2], away[3] = x, y;
        pcall(U.game_window_move, win, x + rw, y);
    end
end

function M.restore()
    if (not hidden and away == nil) then return; end
    local okU, U = pcall(require, 'modules/ui');
    if (not okU) then return; end
    if (away ~= nil) then
        local okw, win = pcall(U.game_window_addr, 'casttime');
        if (okw and win == away[1]) then pcall(U.game_window_move, win, away[2], away[3]); end
        away = nil;
    end
    if (hidden) then pcall(U.game_windows_vis, GAME, 1); hidden = false; end
end

------------------------------------------------------------
-- names
------------------------------------------------------------
local names = {};   -- server id -> name (a short cache: ids are reused)
local names_at = 0;
local function name_of(id)
    if (id == nil or id == 0) then return nil; end
    local now = os.clock();
    if (now - names_at > 10) then names, names_at = {}, now; end
    local n = names[id];
    if (n ~= nil) then return n or nil; end
    local mm = AshitaCore:GetMemoryManager();
    local pt, ent = mm:GetParty(), mm:GetEntity();
    for i = 0, 17 do
        if (pt:GetMemberServerId(i) == id) then n = pt:GetMemberName(i); break; end
    end
    if (n == nil) then
        local g = bit.band(id, 0xFFF);   -- NPC / mob ids carry their index in the low 12 bits (modules/ring.lua)
        -- only inside the entity table (0x900 entries, as ring / aaev / absorb check): a player's id can give a low
        -- 12 bits past it, and reading there crashed the game's process (dev 12-19, a party member acting on a
        -- player after a reraise: MeebUI unloaded during "party list: member 5 layout")
        if (g < 0x900 and ent:GetServerId(g) == id) then n = ent:GetName(g); end
    end
    if (n == nil) then   -- a player out of the party: their own target, as the game has it
        local t = mm:GetTarget();
        local ti = t and t:GetTargetIndex(0) or 0;
        if (ti ~= 0 and ent:GetServerId(ti) == id) then n = ent:GetName(ti); end
    end
    names[id] = n or false;
    return n;
end

local function self_id()
    local pt = AshitaCore:GetMemoryManager():GetParty();
    return pt and pt:GetMemberServerId(0) or 0;
end

------------------------------------------------------------
-- draw
------------------------------------------------------------
local function place()
    if (placed) then return; end
    local x, y = cfg.actbar_x, cfg.actbar_y;
    if (x == nil or x < 0) then
        local io = imgui.GetIO();
        x, y = math.floor(io.DisplaySize.x * 0.5 - theme.px(130)), math.floor(io.DisplaySize.y * 0.62);
    end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    placed = true;
end

local DEMO = { kind = 'ma', name = 'Cure IV', state = 'go', t0 = 0, len = 2.5 };

local function f4(c, a) return { c[1] / 255, c[2] / 255, c[3] / 255, a or 1 }; end

function M.render()
    acts.ja = (cfg == nil or cfg.actbar_ja ~= false);
    if (not M.on()) then placed = false; M.restore(); return; end
    if (cfg.actbar_hide ~= false) then pcall(hide_game); else M.restore(); end

    local now = os.clock();
    local me = self_id();
    local e = (me ~= 0) and acts.state(me, now) or nil;
    local demo = (e == nil and snap.all);
    if (demo) then DEMO.t0 = now - (now % 3); e = DEMO; end
    if (e == nil) then return; end

    place();
    snap.pre('actbar', true);
    local flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    -- attached to a window's top or bottom edge: as wide as that window (dev 12-27)
    local w = snap.edge_width('actbar') or theme.px(tonumber(cfg.actbar_w) or 260);
    imgui.SetNextWindowSize({ w, 0 }, ImGuiCond_Always);
    p_open[1] = true;
    -- slim (dev 12-18: "everything on 1 line"): one text line, the fill drawn behind it, little padding
    local slim = (cfg.bar_slim == true);
    if (slim) then imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { theme.px(8), theme.px(2) }); end
    local began = imgui.Begin('##meebui_actbar', p_open, flags);
    if (slim) then imgui.PopStyleVar(1); end
    if (began) then
        snap.post('actbar', true);
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        local dl = imgui.GetWindowDrawList();
        local okL, ML = pcall(require, 'modules/menulook');
        -- dev 12-18: after it ends, two white blinks, then it fades out over the 3 s it stays (acts.tail);
        -- worked out before the plate so the plate fades with it (it read an undefined global before)
        local fl, ta = 0, 1;
        if (not demo and acts.tail ~= nil) then fl, ta = acts.tail(e, now); end
        theme.plate(dl, wx, wy, wx + ww, wy + wh, okL and ML.bg() or PANEL_BG, 'cmd', ta);

        local c = acts.COL[e.kind] or acts.COL.ws;
        if (fl == 1) then c = { 255, 255, 255 }; end
        local name, st = acts.label(e);
        local tgt = (not demo and e.tgt ~= nil and e.tgt ~= me) and name_of(e.tgt) or nil;
        local pct = nil;
        if (e.state == 'go' and (e.kind == 'ma' or e.kind == 'item') and not demo) then
            local cb = AshitaCore:GetMemoryManager():GetCastBar();
            pct = cb and cb:GetPercent() or nil;
        end
        local frac = acts.frac(e, now, pct);
        if (st == nil and e.len ~= nil) then st = ('%d%%'):format(math.floor(frac * 100)); end

        -- line: name (kind colour) -> target, state at the right. dev 12-18: a long target ran under the state;
        -- the state's room is kept now and the target (then the name) is cut with '..' to fit before it.
        local pw = imgui.GetStyle().WindowPadding.x;
        local sp = imgui.GetStyle().ItemSpacing.x;
        local stw = (st ~= nil) and imgui.CalcTextSize(st) or 0;
        local room = ww - 2 * pw - ((st ~= nil) and (stw + theme.px(10)) or 0);
        local function fit(s, w)
            if (w <= 0) then return ''; end
            if (imgui.CalcTextSize(s) <= w) then return s; end
            local n = #s;
            while (n > 1 and imgui.CalcTextSize(s:sub(1, n) .. '..') > w) do n = n - 1; end
            return (n > 1) and (s:sub(1, n) .. '..') or '';
        end
        local nm = fit(name, room);
        local fc = (e.state == 'stop' and fl ~= 1) and acts.COL.stop or c;
        if (slim) then   -- the fill behind the line
            local lx, ly = imgui.GetCursorScreenPos();
            local fs = imgui.GetFontSize();
            theme.bar(dl, lx, ly, ww - 2 * pw, fs, frac, theme.u32(fc[1], fc[2], fc[3], math.floor(110 * ta)));
        end
        imgui.TextColored(f4(c, ta), nm);
        if (tgt ~= nil and nm == name) then
            local rest = room - imgui.CalcTextSize(nm) - 2 * sp - imgui.CalcTextSize('->');
            local tt = fit(tgt, rest);
            if (tt ~= '') then
                imgui.SameLine(); imgui.TextColored({ 0.6, 0.6, 0.6, ta }, '->');
                imgui.SameLine(); imgui.TextColored({ 1, 1, 1, ta }, tt);
            end
        end
        if (st ~= nil) then
            local sc = (e.state == 'stop') and acts.COL.stop or ((e.state == 'ok') and acts.COL.ok or { 220, 220, 220 });
            imgui.SameLine(ww - stw - pw);
            imgui.TextColored(f4(sc, ta), st);
        end
        -- the fill (slim: drawn behind the line above)
        if (not slim) then
            local bh = math.max(theme.px(6), math.floor(imgui.GetFontSize() * 0.45));
            local bx, by = imgui.GetCursorScreenPos();
            local bw = ww - 2 * imgui.GetStyle().WindowPadding.x;
            theme.bar(dl, bx, by, bw, bh, frac, theme.u32(fc[1], fc[2], fc[3], math.floor(235 * ta)));
            imgui.Dummy({ bw, bh });
        end

        if (demo and imgui.IsWindowHovered()) then
            imgui.SetTooltip('meeb action bar: your spells, items, weapon skills and abilities.\nDrag it where you like.');
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        if (not snap.lowered('actbar') and (nx ~= cfg.actbar_x or ny ~= cfg.actbar_y)) then cfg.actbar_x, cfg.actbar_y, moved = nx, ny, true; end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
end

function M.set_cfg(t) cfg = t; placed = false; end

-- /mui actbar [game|ja|party|target|focus]: on / off, or one of its parts
local PARTS = {
    game = { 'actbar_hide', 'the game\'s cast bar hidden', true },
    ja = { 'actbar_ja', 'abilities on the action bar', true },
    party = { 'actbar_party', 'small action bars on the party list', false },
    target = { 'actbar_target', 'a small action bar on the target bar', false },
    focus = { 'actbar_focus', 'a small action bar on the focus panel', false },
};
function M.command(a)
    if (cfg == nil) then return nil; end
    local p = PARTS[a or ''];
    if (p ~= nil) then
        local cur = cfg[p[1]];
        if (cur == nil) then cur = p[3]; end
        cfg[p[1]] = not cur;
        pcall(settings.save, 'bar');
        return p[2] .. ': ' .. (cfg[p[1]] and 'on.' or 'off.');
    end
    cfg.actbar_on = not (cfg.actbar_on == true);
    if (not cfg.actbar_on) then M.restore(); end
    pcall(settings.save, 'bar');
    return 'meeb action bar ' .. (cfg.actbar_on and 'on' or 'off') .. ' (alpha, untested). Parts: /mui actbar game|ja|party|target|focus';
end

-- for the party list, target bar and focus panel: is their small bar on?
function M.mini(where) return cfg ~= nil and cfg['actbar_' .. where] == true; end
function M.party_below() return cfg == nil or cfg.actbar_party_below ~= false; end
M.name_of = function (id) return name_of(id); end
-- actions are read while the bar or any small bar is on
function M.tracking()
    return M.on() or M.mini('party') or M.mini('target') or M.mini('focus');
end

return M;
