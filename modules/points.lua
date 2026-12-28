--[[
* MeebUI: meeb Points tracker (off by default, /meebui points). Experience, capacity, limit and exemplar points per
* hour on the window; totals, job points and merit points earned this session on hover (dev 12-17).
*
* Sources:
*   packet ........ 0x02D GP_SERV_BATTLE_MESSAGE2 (atom0s XiPackets world/server/0x002D): Data u32 at 0x10,
*                   MessageNum u16 at 0x18. The game's own "gains N ... points" lines come from it.
*   message ids ... Windower Resources action_messages.lua: 8 / 105 / 253 experience, 371 / 372 limit, 718 / 735
*                   capacity, 719 job point earned, 50 / 368 merit point earned. 809 / 810 exemplar from PointWatch
*                   (Windower Lua addons/pointwatch, Byrth, BSD), which reads the same packet and takes the gain from
*                   Data for every one of these ids.
*   capped ........ every gain line the game sends is counted, capped or not (limit points with merits full, capacity
*                   points with job points full, and so on). Whether the game still sends the line when capped is not
*                   checked in game here.
*   per hour ...... the gains of the last 10 minutes (or since the first gain, if sooner; at least 1 minute) scaled
*                   to an hour. Totals are since login or /meebui points reset.
* Untested in game.
--]]

local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');

local M = {};

-- message id -> kind
local KIND = { [8] = 'xp', [105] = 'xp', [253] = 'xp', [371] = 'lp', [372] = 'lp', [718] = 'cp', [735] = 'cp',
    [809] = 'ep', [810] = 'ep', [719] = 'jp', [50] = 'mp', [368] = 'mp' };
local ROWS = { { 'xp', 'EXP' }, { 'lp', 'LP' }, { 'cp', 'CP' }, { 'ep', 'Exemplar' } };
local WINDOW = 600;

local cfg = nil;
local tot, log, t0 = {}, {}, nil;   -- log: { time, kind, amount }, oldest first
local placed, moved = false, false;
local p_open = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground);
local PANEL_BG = theme.u32(14, 12, 6, 150);
local WHITE    = theme.u32(255, 255, 255);
local DIM      = theme.u32(170, 170, 180);
local GOLD     = theme.u32(240, 210, 120);

-- The rate is read every 5 s, not every frame: the span grows each second, so the number (and with it the
-- window's auto-size) changed every frame and the box jumped (dev 12-17 02:21: "bounce every couple of seconds").
local shown, shown_t = {}, -1;
local RATE_EVERY = 5;

local function reset() tot, log, t0 = {}, {}, nil; shown_t = -1; end

local function u16(d, o) return d:byte(o + 1) + d:byte(o + 2) * 256; end
local function u32(d, o) return u16(d, o) + u16(d, o + 2) * 65536; end

function M.packet_in(e)
    if (e.id ~= 0x02D or cfg == nil or cfg.points_on ~= true) then return; end
    local d = e.data;
    if (d == nil or #d < 0x1A) then return; end
    local k = KIND[u16(d, 0x18)];
    if (k == nil) then return; end
    local n = (k == 'jp' or k == 'mp') and 1 or u32(d, 0x10);
    if (n <= 0 or n > 1000000) then return; end
    local now = os.time();
    tot[k] = (tot[k] or 0) + n;
    if (k ~= 'jp' and k ~= 'mp') then
        t0 = t0 or now;
        log[#log + 1] = { now, k, n };
        shown_t = -1;   -- a gain shows at once
    end
end

local function per_hour(now)
    while (#log > 0 and now - log[1][1] > WINDOW) do table.remove(log, 1); end
    local span = math.max(60, math.min(WINDOW, now - (t0 or now)));
    local r = {};
    for _, g in ipairs(log) do r[g[2]] = (r[g[2]] or 0) + g[3]; end
    for k, v in pairs(r) do r[k] = v * 3600 / span; end
    return r;
end

local function num(n)
    if (n >= 1000000) then return ('%.2fm'):format(n / 1000000); end
    if (n >= 1000) then return ('%.1fk'):format(n / 1000); end
    return tostring(math.floor(n + 0.5));
end

function M.render()
    if (cfg == nil or cfg.points_on ~= true) then placed = false; return; end
    local mm = AshitaCore:GetMemoryManager();
    local pl = mm and mm:GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then placed = false; return; end
    local now = os.time();
    if (shown_t < 0 or now - shown_t >= RATE_EVERY or now < shown_t) then shown, shown_t = per_hour(now), now; end
    local rate = shown;
    local lines = {};
    for _, r in ipairs(ROWS) do
        if (tot[r[1]] ~= nil) then
            lines[#lines + 1] = { r[2], ('%s/h'):format(num(rate[r[1]] or 0)), num(tot[r[1]]) };
        end
    end
    local extra = {};
    if (tot.jp) then extra[#extra + 1] = ('+%d JP'):format(tot.jp); end
    if (tot.mp) then extra[#extra + 1] = ('+%d merits'):format(tot.mp); end

    if (not placed) then
        local x, y = cfg.points_x, cfg.points_y;
        if (x == nil or x < 0) then
            local io = imgui.GetIO();
            x, y = math.floor(io.DisplaySize.x - theme.px(220)), theme.px(40);
        end
        imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
        placed = true;
    end
    snap.pre('points', true);
    local flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    p_open[1] = true;
    if (imgui.Begin('##meebui_points', p_open, flags)) then
        snap.post('points', true);
        local wx, wy = imgui.GetWindowPos();
        local pad, gap = theme.px(6), theme.px(10);
        local lh = imgui.GetTextLineHeight();
        -- the rate only on the window; totals, job points and merits on hover (dev 12-17)
        -- fixed rate column: as wide as the widest the format can be, so a new digit never resizes the box
        local c1, c2 = 0, (imgui.CalcTextSize('888.8k/h'));
        for _, l in ipairs(lines) do
            c1 = math.max(c1, (imgui.CalcTextSize(l[1])));
            c2 = math.max(c2, (imgui.CalcTextSize(l[2])));
        end
        local et = table.concat(extra, '  ');
        local idle = (#lines == 0) and 'Points/h' or nil;
        local w = math.max(c1 + c2 + gap, (imgui.CalcTextSize(idle or '')));
        local nl = #lines + (idle and 1 or 0);
        imgui.Dummy({ w + pad * 2, nl * lh + pad * 2 });
        local dl = imgui.GetWindowDrawList();
        local ww, wh = imgui.GetWindowSize();
        theme.plate(dl, wx, wy, wx + ww, wy + wh, PANEL_BG, 'points');
        local y = wy + pad;
        for _, l in ipairs(lines) do
            local x = wx + pad;
            theme.text_outlined(dl, x, y, GOLD, l[1]);
            theme.text_outlined(dl, x + c1 + gap + c2 - imgui.CalcTextSize(l[2]), y, WHITE, l[2]);
            y = y + lh;
        end
        if (idle) then theme.text_outlined(dl, wx + pad, y, DIM, idle); end
        if (imgui.IsWindowHovered()) then
            local tl = {};
            for _, l in ipairs(lines) do tl[#tl + 1] = ('%s  %s total'):format(l[1], l[3]); end
            if (et ~= '') then tl[#tl + 1] = et; end
            if (#tl == 0) then tl[1] = 'No points gained yet.'; end
            imgui.SetTooltip(table.concat(tl, '\n') .. '\n\nPer hour: the last 10 minutes. Totals: since login.\n'
                .. 'Every gain the game reports counts, capped or not.\n/mui points reset to start over.');
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        if (not snap.lowered('points') and (nx ~= cfg.points_x or ny ~= cfg.points_y)) then cfg.points_x, cfg.points_y, moved = nx, ny, true; end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
end

function M.set_cfg(t) cfg = t; placed = false; end

-- /meebui points [reset | where | free]
function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then reset(); return 'EXP/LP+CP+EP tracker: totals and rates reset.'; end
    -- where: what the box is stuck to (an attached window follows the other's edge each frame, so it moves when that
    -- one grows or shrinks; dev 12-17 "still bounces"); free: unstick it (stays where it is)
    if (arg == 'where' or arg == 'free') then
        if (arg == 'where' and os.clock() - (M.where_at or -9) < 3) then return nil; end   -- once per 3 s (dev's shot: 11 lines in 2 s)
        M.where_at = os.clock();
        local l = (type(cfg.snap_links) == 'table') and rawget(cfg.snap_links, 'points') or nil;
        if (type(l) ~= 'table') then return 'meeb Points: not attached to another window.'; end
        local what = ('%s %s'):format(tostring(l.side), tostring(l.to));
        if (arg == 'free') then snap.detach('points'); return 'meeb Points: no longer attached (' .. what .. ').'; end
        return 'meeb Points: attached ' .. what .. '. /mui points free unsticks it.';
    end
    cfg.points_on = (cfg.points_on ~= true);
    pcall(settings.save, 'bar');
    return 'EXP/LP+CP+EP tracker ' .. (cfg.points_on and 'on.' or 'off.');
end

return M;
