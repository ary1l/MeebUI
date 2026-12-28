--[[
* MeebUI: meeb clock. Vana'diel time, day of the week and the zone's weather in one small window, so the game's own
* compass and clock can be hidden (Game UI page, modules/hidegame.lua).
*
* Sources:
*   time ......... Vana'diel runs 25 times faster than Earth: one day = 57 min 36 s (bgwiki "Vana'diel Time").
*                  Epoch: 2002-01-01 00:00 JST (unix 1009810800) = 886/01/01 00:00, as ZoneLines (modules/zl/world.lua
*                  VANA_EPOCH); matches the VanaTime gem's 2002-06-23 15:00 GMT = 898/02/01 00:00 (174 Earth days
*                  = 4350 Vana'diel days = 12 years 30 days). Corrected by the zone-in packet's GameTime as ZoneLines
*                  does (modules/zl/client.lua on_00a).
*   day .......... 8-day week, Firesday first (bgwiki / horizonffxi "Time"): Firesday Earthsday Watersday Windsday
*                  Iceday Lightningday Lightsday Darksday. Day 886/01/01 counted as Firesday (days since 0/01/01 mod 8):
*                  NOT YET CHECKED in game against the game's own clock.
*   weather ...... atom0s' XiPackets: 0x000A GP_SERV_LOGIN WeatherNumber u16 at 0x68 (GameTime u32 at 0x3C);
*                  0x0057 GP_SERV_WEATHER WeatherNumber u16 at 0x08. Ids 0x00-0x15 and their elements from the
*                  0x0057 table (fine suny clod mist dryw heat rain squl dust sand wind stom snow bliz thdr bolt aura
*                  ligt fogd dark fin1 sun1).
*                  Before the first packet (MeebUI loaded mid-zone): the client's weather global, found by its
*                  effects range check (mov ax,[global]; cmp ax,4; jb; cmp ax,20; from Subligar/headsup
*                  tests/test_native_locate.cpp). Read once, only when the pattern matches exactly once and the
*                  value is in range; else '?' until the next zone or weather change. Untested in game.
--]]

local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local DL = theme.DL;

local M = {};

local EPOCH     = 1009810800;   -- 2002-01-01 00:00 JST = 886/01/01 00:00
local BASE_YEAR = 886;
local DAY_S     = 86400;
local floor = math.floor;

local DAYS = {
    { 'Firesday',     'Fire' },    { 'Earthsday', 'Earth' }, { 'Watersday', 'Water' }, { 'Windsday', 'Wind' },
    { 'Iceday',       'Ice' },     { 'Lightningday', 'Thunder' }, { 'Lightsday', 'Light' }, { 'Darksday', 'Dark' },
};

-- XiPackets 0x0057 ids: name, element (nil = none), 1 or 2 (single / double weather)
local WEATHER = {
    [0x00] = { 'Clear' },              [0x01] = { 'Sunshine' },          [0x02] = { 'Clouds' },
    [0x03] = { 'Fog' },                [0x04] = { 'Hot spell', 'Fire', 1 }, [0x05] = { 'Heat wave', 'Fire', 2 },
    [0x06] = { 'Rain', 'Water', 1 },   [0x07] = { 'Squall', 'Water', 2 },
    [0x08] = { 'Dust storm', 'Earth', 1 }, [0x09] = { 'Sandstorm', 'Earth', 2 },
    [0x0A] = { 'Wind', 'Wind', 1 },    [0x0B] = { 'Gales', 'Wind', 2 },
    [0x0C] = { 'Snow', 'Ice', 1 },     [0x0D] = { 'Blizzards', 'Ice', 2 },
    [0x0E] = { 'Thunder', 'Thunder', 1 }, [0x0F] = { 'Thunderstorms', 'Thunder', 2 },
    [0x10] = { 'Auroras', 'Light', 1 }, [0x11] = { 'Stellar glare', 'Light', 2 },
    [0x12] = { 'Gloom', 'Dark', 1 },   [0x13] = { 'Darkness', 'Dark', 2 },
    [0x14] = { 'Clear' },              [0x15] = { 'Sunshine' },
};

local WEATHER_SIG = '66A1????????663D040072??663D1400';

local cfg = nil;
local skew = 0;          -- s: server clock vs the built-in epoch (zone-in GameTime)
local weather = nil;     -- current weather id, nil = not known yet
local mem_tried = false;
local placed, moved = false, false;
local p_open = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground);
local PANEL_BG = theme.u32(14, 12, 6, 150);
local WHITE    = theme.u32(255, 255, 255);
local DIM      = theme.u32(170, 170, 180);

local function u16(s, off) local a, b = s:byte(off + 1, off + 2); return a + b * 256; end
local function u32(s, off) local a, b, c, d = s:byte(off + 1, off + 4); return a + b * 256 + c * 65536 + d * 16777216; end

-- Vana'diel now: year, month, day, hour, minute, weekday (1-8).
function M.now(unix)
    local vs = ((unix or os.time()) - EPOCH + skew) * 25;     -- Vana'diel seconds since 886/01/01 00:00
    local days = floor(vs / DAY_S);
    local into = vs - days * DAY_S;
    local total = BASE_YEAR * 360 + days;                     -- days since 0/01/01
    local year = floor(total / 360);
    local doy = total - year * 360;
    return year, floor(doy / 30) + 1, doy % 30 + 1, floor(into / 3600), floor(into / 60) % 60, total % 8 + 1;
end

function M.weather() return weather; end
function M.weather_name(id) local w = WEATHER[id]; return w and w[1] or nil; end

-- 0x000A (zone in) and 0x0057 (weather change), from MeebUI's PACKET_IN list.
function M.packet_in(e)
    if (e.id == 0x00A) then
        local d = e.data;
        if (type(d) ~= 'string' or #d < 0x6A) then return; end
        local gt = u32(d, 0x3C);
        if (gt >= 1e8) then
            local s = gt - (os.time() - EPOCH);
            if (math.abs(s) <= DAY_S) then skew = floor(s + 0.5); end
        end
        local w = u16(d, 0x68);
        if (WEATHER[w] ~= nil) then weather = w; end
    elseif (e.id == 0x057) then
        local d = e.data;
        if (type(d) ~= 'string' or #d < 0x0A) then return; end
        local w = u16(d, 0x08);
        if (WEATHER[w] ~= nil) then weather = w; end
    end
end

-- Weather before the first packet: the client's global, once (see the header).
local function weather_from_memory()
    mem_tried = true;
    local ok, p = pcall(ashita.memory.find, 'FFXiMain.dll', 0, WEATHER_SIG, 0, 0);
    if (not ok or p == nil or p == 0) then return; end
    local ok2, p2 = pcall(ashita.memory.find, 'FFXiMain.dll', 0, WEATHER_SIG, 0, 1);
    if (ok2 and p2 ~= nil and p2 ~= 0) then return; end      -- more than one match: not trusted
    local g = ashita.memory.read_uint32(p + 2);
    if (g == nil or g < 0x10000) then return; end
    local w = ashita.memory.read_uint16(g);
    if (weather == nil and w ~= nil and WEATHER[w] ~= nil) then weather = w; end
end

local function rgb_u32(el, fallback)
    local c = el and theme.ELEMENT_RGB[el];
    return c and theme.u32(c[1], c[2], c[3]) or fallback;
end

local TP = { 0, 0 };
local function line(dl, x, y, col, s)
    theme.text_outlined(dl, x, y, col, s);
    local w = imgui.CalcTextSize(s);
    return w;
end

local STORM = { Fire = 178, Ice = 179, Wind = 180, Earth = 181, Thunder = 182, Water = 183, Light = 184, Dark = 185 };
local DOCK_FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoInputs);
local ZERO = { 0, 0 };
local A, B, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local function u32f(t, fb)   -- { r, g, b, a } 0-1 from the settings, else fb
    if (type(t) ~= 'table') then return fb; end
    local function c(v) return math.max(0, math.min(255, math.floor((tonumber(v) or 1) * 255 + 0.5))); end
    return theme.u32(c(t[1]), c(t[2]), c(t[3]), c(t[4]));
end
-- Day dot colours, picked to tell the eight days apart at a glance (theme.ELEMENT_RGB has Thunder and Dark almost the
-- same purple): the game's usual day colours, Darksday a dark dot in a light ring.
local DAY_DOT = { Fire = { 235, 60, 40 }, Earth = { 215, 170, 60 }, Water = { 50, 110, 255 }, Wind = { 60, 205, 90 },
    Ice = { 150, 225, 255 }, Thunder = { 215, 90, 245 }, Light = { 255, 255, 255 }, Dark = { 45, 35, 60 } };
local function pct(v) return math.max(0, math.min(100, tonumber(v) or 100)) / 100; end
-- the strip's background and frame (nil: none), as set for the map's strip; COL: the map's own colours
function M.strip_cols(COL)
    local fr = u32f(cfg and cfg.vclock_frame, COL and COL.rim or nil);
    local fo = pct(cfg and cfg.vclock_frame_op);
    return theme.scale_alpha(u32f(cfg and cfg.vclock_bg, COL and COL.plate or PANEL_BG), pct(cfg and cfg.vclock_bg_op)),
        (fr ~= nil and fo > 0) and theme.scale_alpha(fr, fo) or nil;
end
-- On meebMinimap: a thin framed strip flush under it (or over it, vclock_map_top). Short (vclock_icons, default):
-- a dot in the day's colour, the time, and the weather as its storm status icon(s), one or two for single / double
-- weather (Windower Resources buffs.lua 178-185; a dot in its colour if the icon isn't loaded; nothing for weather
-- with no element), in a small tab at the map's left; day and weather in words on hover. Otherwise as wide as the map:
-- dot, time, the day's full name in its colour (the strip grows past the map when it needs to), weather icons on the right.
-- Background and frame: the map's colours or the player's own (vclock_bg / vclock_frame), each with an opacity.
local function docked(mv, COL, t1, d, w, mon, day)
    local fp = theme.font_push(0.9);   -- a touch smaller than the rest, so a double weather fits (dev 12-15)
    local lh = imgui.GetTextLineHeight();
    local pad = theme.px(2);
    local icons = cfg.vclock_icons ~= false;
    local el = w and w[2] or nil;
    local sz, n = lh - theme.px(1), (el ~= nil) and (w[3] or 1) or 0;
    local r = lh * 0.32;
    local W_, H = mv.w, lh + pad * 2;
    -- the weather: the game's own storm icon when it is loaded; without one, a dot (icons on) or its name (text)
    local ic = nil;
    if (el ~= nil) then
        local okI, si = pcall(require, 'modules/statusicon');
        ic = okI and si.get(STORM[el]) or nil;
    end
    local wtxt = (el ~= nil and ic == nil and not icons) and ((w[3] == 2) and (w[1] .. ' x2') or w[1]) or nil;
    local ww = (wtxt ~= nil) and imgui.CalcTextSize(wtxt) or (n * sz + math.max(0, n - 1) * theme.px(1));
    if (icons) then
        W_ = theme.px(5) + 2 * r + theme.px(4) + imgui.CalcTextSize(t1) + theme.px(5) + ww + ((n > 0) and theme.px(4) or 0);
        W_ = math.min(math.ceil(W_), mv.w);
    else   -- text: time, the full day name (no dot, dev 12-16), weather; grows past the map's width when it needs to
        local need = theme.px(5) + imgui.CalcTextSize(t1) + theme.px(6) + imgui.CalcTextSize(d[1])
            + theme.px(6) + ww + theme.px(5);
        W_ = math.max(W_, math.ceil(need));
    end
    local x = mv.x;
    local y = (cfg.vclock_map_top == true) and (mv.y - H + 1) or (mv.y + mv.w - 1);
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ W_, H }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, ZERO);
    if (imgui.Begin('##meebui_vclock_map', p_open, DOCK_FLAGS)) then
        local dl = imgui.GetWindowDrawList();
        local bg, fr = M.strip_cols(COL);
        A[1], A[2], B[1], B[2] = x, y, x + W_, y + H;
        DL.AddRectFilled(dl, A, B, bg, 2);
        if (fr ~= nil) then DL.AddRect(dl, A, B, fr, 2); end
        local dd = DAY_DOT[d[2]];
        local dc = dd and theme.u32(dd[1], dd[2], dd[3]) or WHITE;
        local ix = x + W_ - ((wtxt ~= nil) and theme.px(5) or theme.px(4)) - ww;
        if (wtxt ~= nil) then
            line(dl, ix, y + pad, rgb_u32(el, WHITE), wtxt);
        elseif (el ~= nil) then
            for k = 1, n do
                local cx = ix + (k - 1) * (sz + theme.px(1));
                if (ic ~= nil) then
                    A[1], A[2], B[1], B[2] = cx, y + pad, cx + sz, y + pad + sz;
                    DL.AddImage(dl, ic.ptr, A, B, UV0, UV1, 0xFFFFFFFF);
                else
                    A[1], A[2] = cx + sz / 2, y + pad + sz / 2;
                    DL.AddCircleFilled(dl, A, sz * 0.35, rgb_u32(el, DIM), 12);
                    DL.AddCircle(dl, A, sz * 0.35, 0xE6000000, 12, 1);
                end
            end
        end
        local tx = x + theme.px(5);
        if (icons) then   -- the day as a dot in its element's colour
            local cx = tx + r;
            A[1], A[2] = cx, y + pad + lh / 2;
            DL.AddCircleFilled(dl, A, r, dc, 16);
            DL.AddCircle(dl, A, r, (d[2] == 'Dark') and 0xFFDCDCDC or 0xE6000000, 16, (d[2] == 'Dark') and 1.5 or 1);
            tx = cx + r + theme.px(4);
        end
        tx = tx + line(dl, tx, y + pad, WHITE, t1) + theme.px(6);
        if (not icons) then
            line(dl, tx, y + pad, dc, d[1]);
        end
        local mx, my = imgui.GetMousePos();
        if (mx >= x and mx <= x + W_ and my >= y and my <= y + H) then
            imgui.SetTooltip(('%s  %s\nVana\'diel %d/%02d\nWeather: %s'):format(t1, d[1], mon, day,
                w and (w[1] .. ((w[3] == 2) and ' (double)' or '')) or 'not known yet (zone to read it)'));
        end
    end
    imgui.End();
    imgui.PopStyleVar(1);
    theme.font_pop(fp);
end

function M.render(preview)
    if (cfg == nil or cfg.show_vclock ~= true) then placed = false; return; end
    local mm = AshitaCore:GetMemoryManager();
    local pl = mm and mm:GetPlayer();
    if (not preview and (pl == nil or pl:GetLoginStatus() ~= 2)) then placed = false; return; end
    if (not mem_tried and weather == nil) then pcall(weather_from_memory); end

    local _, mon, day, hh, mm_, wd = M.now();
    local d = DAYS[wd];
    local w = (weather ~= nil) and WEATHER[weather] or nil;
    local t1 = ('%02d:%02d'):format(hh, mm_);
    local t2 = d[1];
    local t3 = w and (w[3] == 2 and (w[1] .. ' (x2)') or w[1]) or 'Weather ?';

    -- On the minimap (default): a strip under meebMinimap, as wide as the map, while the map is shown
    local mv = nil;
    if (cfg.vclock_on_map ~= false) then
        local okm, mmod = pcall(require, 'modules/minimap');
        mv = okm and mmod.view or nil;
        if (mv ~= nil and (os.clock() - (mv.t or -1)) > 0.5) then mv = nil; end
    end
    if (mv ~= nil) then   -- part of the map: a strip flush under it, in the map's own colours
        local okm, mmod = pcall(require, 'modules/minimap');
        docked(mv, okm and mmod.COL or nil, t1, d, w, mon, day);
        return;
    end
    local flags;
    if (mv ~= nil) then
        imgui.SetNextWindowPos({ mv.x, mv.y + mv.w + theme.px(2) }, ImGuiCond_Always);
        placed = false;   -- back to its own spot when the map goes
        flags = bit.bor(FLAGS, ImGuiWindowFlags_NoMove);
    else
        if (not placed) then
            imgui.SetNextWindowPos({ cfg.vclock_x, cfg.vclock_y }, ImGuiCond_Always);
            placed = true;
        end
        snap.pre('vclock', true);
        flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    end
    p_open[1] = true;
    local fp = theme.font_push((tonumber(cfg.vclock_fs) or 100) / 100);
    if (imgui.Begin('##meebui_vclock', p_open, flags)) then
        if (mv == nil) then snap.post('vclock', true); end
        local wx, wy = imgui.GetWindowPos();
        local pad = theme.px(6);
        local lh = imgui.GetTextLineHeight();
        local gap = theme.px(8);
        local w1, w2, w3 = imgui.CalcTextSize(t1), imgui.CalcTextSize(t2), imgui.CalcTextSize(t3);
        local one = (cfg.vclock_one_line ~= false);
        if (mv ~= nil and w1 + w2 + w3 + gap * 2 + pad * 2 > mv.w) then one = false; end   -- too wide for the map: lines
        local cw, ch;
        if (one) then
            cw, ch = w1 + w2 + w3 + gap * 2, lh;
        else
            cw, ch = math.max(w1, w2, w3), lh * 3;
        end
        imgui.Dummy({ (mv ~= nil) and math.max(mv.w, cw + pad * 2) or (cw + pad * 2), ch + pad * 2 });
        local dl = imgui.GetWindowDrawList();
        local ww, wh = imgui.GetWindowSize();
        theme.plate(dl, wx, wy, wx + ww, wy + wh, PANEL_BG, 'vclock');
        local x, y = wx + pad + (ww - cw - pad * 2) / 2, wy + (wh - ch) / 2;
        local cday = rgb_u32(d[2], WHITE);
        local cw_ = rgb_u32(w and w[2], DIM);
        if (one) then
            line(dl, x, y, WHITE, t1); x = x + w1 + gap;
            line(dl, x, y, cday, t2);  x = x + w2 + gap;
            line(dl, x, y, cw_, t3);
        else
            line(dl, x, y, WHITE, t1);
            line(dl, x, y + lh, cday, t2);
            line(dl, x, y + lh * 2, cw_, t3);
        end
        if (imgui.IsWindowHovered()) then
            imgui.SetTooltip(('Vana\'diel %d/%02d, %s\nWeather: %s'):format(mon, day, d[1], w and w[1] or 'not known yet (zone to read it)'));
        end
        local nx, ny = floor(wx + 0.5), floor(wy + 0.5);
        if (mv == nil and not snap.lowered('vclock') and (nx ~= cfg.vclock_x or ny ~= cfg.vclock_y)) then cfg.vclock_x, cfg.vclock_y, moved = nx, ny, true; end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.set_cfg(t) cfg = t; placed = false; end

-- /meebui clock [lines]
function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'lines') then
        cfg.vclock_one_line = (cfg.vclock_one_line == false);
        pcall(settings.save, 'bar');
        return 'meeb clock: ' .. (cfg.vclock_one_line and 'one line.' or 'three lines.');
    end
    cfg.show_vclock = (cfg.show_vclock ~= true);
    pcall(settings.save, 'bar');
    local y, mo, da, hh, mi, wd = M.now();
    return ('meeb clock %s. Vana\'diel %d/%02d/%02d %02d:%02d %s, weather %s.'):format(cfg.show_vclock and 'on' or 'off',
        y, mo, da, hh, mi, DAYS[wd][1], weather and WEATHER[weather][1] or 'not known yet');
end

return M;
