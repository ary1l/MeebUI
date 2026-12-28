--[[
* MeebUI - content timer (Odyssey, Delve, Domain Invasion, Skirmish ...): the game's own time-left count, which shows
* with its command menu. Shown in its own small movable meeb panel while a count runs (dev 12-17: it sat in the meeb
* Commands title line before). /mui timer turns it on or off (off by default since 12-18: experimental).
*
* Source: server packet 0x0075 (atom0s XiPackets world/server/0x0075: Mode +0x04, Timestamp +0x08 = seconds since
* the Vana'diel epoch 1009810800, Duration +0x0C, DurationWarn +0x10, Flags +0x24, bit 0x01 = the timer fields are
* used; Mode 0 clears). Windower's packets fields.lua 0x075 names its bars "Bar 1 for mask/izzat": Odyssey sends it.
* Time left = 1009810800 + Timestamp + Duration - os.time() (the PC's clock: off by however far it is from the server's).
* Missed if MeebUI loads after the packet came (zone or reload inside the content): no count until the next one.
]]--

require('common');
local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');

local M = {};
local EPOCH = 1009810800;
local t_end, t_warn = nil, 60;

local function u32(s, off) local a, b, c, d = s:byte(off + 1, off + 4); return a + b * 256 + c * 65536 + d * 16777216; end

-- The content's bars (Data, Flags 0x02; XiPackets 0x0075): Mode 0xFFFF = six entries at +0x28, each Progress (uint32:
-- percent filled up to 100, 0 = greyed, more = no bar) and Name (16 bytes, first byte 0 = not shown). Entries are 20
-- bytes apart, not XiPackets' 24 (its own note: six of 24 don't fit Data's 128): dev's dump in Limbus 12-17 had
-- 'Temenos_Lv135' at +0 (Progress FFFFFFFF, no bar in game) and 'Uniq_Data0' at +40 (Progress 0x26), names empty
-- at +20/+60/+80/+100. A later Limbus dump came as Mode 0xFFFE (not in XiPackets) with the same entries, so it's read
-- the same way. Mode 0x1000 (Yorcia Skirmish) = Marchland / Stronghold score, progress and max.
-- bars = { { name, frac or nil (greyed / no bar), label } ... } or nil.
local bars = nil;
local function i32(d, off) local v = u32(d, off); return (v >= 0x80000000) and (v - 0x100000000) or v; end
local function read_bars(mode, d)
    if (mode == 0xFFFF or mode == 0xFFFE) then
        local b = {};
        for k = 0, 5 do
            local o = 0x28 + k * 20;
            if (o + 20 > #d) then break; end
            local name = d:sub(o + 5, o + 20):match('^[^%z]*');
            if (name ~= nil and name ~= '') then
                local p = u32(d, o);
                if (p == 0) then b[#b + 1] = { name, 0, '' };              -- greyed: an empty gauge
                elseif (p > 100) then b[#b + 1] = { name, nil, '' };       -- no bar (the game shows the name alone)
                -- Odyssey's Izzat is a whole number (dev 12-23: "remove ody %"; its dump: Progress 0x12, shown 18), Limbus' %
                else b[#b + 1] = { name, p / 100, (name == 'Izzat') and tostring(p) or ('%d%%'):format(p) }; end
            end
        end
        return (#b > 0) and b or nil;
    elseif (mode == 0x1000 and #d >= 0x28 + 24) then
        local b = {};
        for k, name in ipairs({ 'Marchland', 'Stronghold' }) do
            local sc, pr, mx = i32(d, 0x28 + (k - 1) * 4), u32(d, 0x30 + (k - 1) * 8), u32(d, 0x34 + (k - 1) * 8);
            b[#b + 1] = { ('%s %d'):format(name, sc), (mx > 0) and math.min(pr / mx, 1) or nil, (mx > 0) and ('%d/%d'):format(pr, mx) or '' };
        end
        return b;
    end
    return nil;
end

-- Kept in the character's settings (cfg.ctimer_keep: zone, end, warning, bars) so a MeebUI reload inside the content
-- has its count back (dev 12-21 in Reisenjima: reloaded, the game's count showed, meeb's none: the 0x0075 came before
-- the load). Given back only in the same zone and while the end is still ahead; a zone change clears it.
local cfg = nil;
local keep_saved = 0;
local function zone_now()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and z or nil;
end
local function keep(force)
    if (cfg == nil) then return; end
    local old = cfg.ctimer_keep;
    if (t_end == nil and bars == nil) then
        if (old ~= nil) then cfg.ctimer_keep = nil; pcall(settings.save, 'bar'); end
        return;
    end
    local t_changed = (type(old) ~= 'table') or (old.t_end ~= t_end);
    cfg.ctimer_keep = { zone = zone_now(), t_end = t_end, t_warn = t_warn, bars = bars };
    if (force or t_changed or os.clock() - keep_saved > 30) then keep_saved = os.clock(); pcall(settings.save, 'bar'); end
end
local function unkeep()
    local k = (cfg ~= nil) and cfg.ctimer_keep or nil;
    if (type(k) ~= 'table' or t_end ~= nil or bars ~= nil) then return; end
    if (k.zone ~= zone_now() or (k.t_end ~= nil and tonumber(k.t_end) ~= nil and k.t_end < os.time())) then return; end
    t_end, t_warn = tonumber(k.t_end), tonumber(k.t_warn) or 60;
    if (type(k.bars) == 'table' and #k.bars > 0) then
        bars = {};
        for _, b in ipairs(k.bars) do
            if (type(b) == 'table' and type(b[1]) == 'string') then bars[#bars + 1] = { b[1], tonumber(b[2]), tostring(b[3] or '') }; end
        end
        if (#bars == 0) then bars = nil; end
    end
end
function M.packet_in(e)
    if (e.id == 0x00A) then   -- zoning: cleared, unless the content's 0x0075 came with it (just before)
        if (M.last == nil or os.clock() - M.last.clk > 3) then t_end, bars = nil, nil; pcall(keep); end
        return;
    end
    if (e.id ~= 0x075) then return; end
    local d = e.data;
    if (#d < 0x25) then return; end
    local mode, flags = u32(d, 0x04), d:byte(0x24 + 1);
    M.last = { clk = os.clock(), at = os.time(), mode = mode, flags = flags, len = #d, data = d:sub(0x29, math.min(#d, 0x28 + 128)) };
    if (mode == 0) then t_end, bars = nil, nil; pcall(keep); return; end
    -- neither the timer nor the bars in use: the content ended (dev's dump 12-18 after a battlefield win: mode 0x1,
    -- flags 0x00, all zero; the count stayed up)
    if (bit.band(flags, 0x03) == 0) then t_end, bars = nil, nil; pcall(keep); return; end
    if (bit.band(flags, 0x02) ~= 0) then bars = read_bars(mode, d); end
    if (bit.band(flags, 0x01) == 0) then pcall(keep); return; end            -- bars only: the timer stands as it was
    local ts, dur, warn = u32(d, 0x08), u32(d, 0x0C), u32(d, 0x10);
    if (dur == 0) then t_end = nil; pcall(keep); return; end
    t_end, t_warn = EPOCH + ts + dur, (warn > 0) and warn or 60;
    pcall(keep);
end
function M.bars() return bars; end

-- seconds left (0 at the end) and whether it is in the game's warning time; nil when no content timer runs
function M.left()
    if (t_end == nil) then return nil; end
    local s = t_end - os.time();
    if (s < -5) then t_end = nil; return nil; end
    s = math.max(0, s);
    return s, s <= t_warn;
end

function M.text()
    local s, warn = M.left();
    if (s == nil) then return nil; end
    local h, m, x = math.floor(s / 3600), math.floor(s / 60) % 60, s % 60;
    return (h > 0) and ('%d:%02d:%02d'):format(h, m, x) or ('%d:%02d'):format(m, x), warn;
end

local placed, moved = false, false;
local p_open = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground);
local PANEL_BG = theme.u32(14, 12, 6, 150);

local function place()
    if (placed) then return; end
    local x, y = cfg.ctimer_x, cfg.ctimer_y;
    if (x == nil or x < 0) then
        local io = imgui.GetIO();
        x, y = math.floor(io.DisplaySize.x * 0.5 - theme.px(60)), theme.px(90);
    end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    placed = true;
end

-- The game's own count (window 'cnttime ', dev's /mui cmd probe 12-17: top left, 16,47 to 144,71 at 2560x1080) and
-- its Izzat gauge ('gaugewin', 16,48 to 144,92 while it shows) are hidden while this panel shows, shown again when it
-- goes. The game still draws the gauge with its visibility bytes at 0 (dev's probe 12-17: gaugewin visible 0 0, the
-- bar still on screen), as with comyn and menuwind (yesnowin.lua, mainwin.lua): so it also goes off screen to the right
-- with the game's own move (U.game_window_move), and back to where the game had it. This panel doesn't show the bars.
local GAME = { ['cnttime '] = true };
local OFF = { 'cnttime ' };
-- The content gauges at the top left go off screen while open, whenever this timer is on (dev 12-18: the panel
-- shows their bars; cfg.ctimer_gauges_show keeps them, /mui timer gauges): 'gaugewin' (Odyssey's Izzat) and 'titlewin' (Limbus' Temenos level and data, dev's
-- test 12-17: /mui timer moveoff titlewin took it away). MeebUI doesn't show what they show.
local GAUGES = { 'gaugewin', 'titlewin' };
local game_hidden = false;
local away = {};   -- away[id] = { win, x, y }: the game's own position (+0x52 / +0x54)
local plug_hid = {};   -- [id] = true: hidden by the meebhide plugin instead of moved
local function move_back(U, id) end
-- where moved windows go: x + OFFS[1], y + OFFS[2] (/mui timer offset). Up, not right: dev 12-18 13:35Z, 0,-600 left
-- nothing on screen; one screen width right left a 1px line at the right edge.
local OFF_DEF = { 0, -600 };
local OFFS = { OFF_DEF[1], OFF_DEF[2] };
local function move_off(U, id)
    -- With meebhide loaded the plugin also stops the window's own drawing (its menu_draw). Dev 12-18 13:30Z: hidden by
    -- the plugin alone, Limbus' Temenos gauge still drew at the top left (part of it is drawn outside the window's
    -- menu_draw), so the window is moved off screen as well, as before bebe3dc. The 1px line moving left at the right
    -- edge (dev 12-18) should be the window's own frame, which the plugin now stops; /mui timer offset moves it
    -- elsewhere if not.
    if (U.native_hide_on ~= nil and U.native_hide_on()) then
        pcall(U.game_windows_vis, { [id] = true }, 0);
        plug_hid[id] = true;
    elseif (plug_hid[id]) then
        plug_hid[id] = nil; pcall(U.game_windows_vis, { [id] = true }, 1);
    end
    -- A closed window keeps its record: the game reopens the same window where it was left (moved), and clearing the
    -- record then took the moved place as the game's own, so turning the timer off later left it off screen (dev
    -- 12-18: the Temenos window came back only after opening the status menu).
    local win = U.game_window_addr(id);
    if (win == nil) then return; end
    local a = away[id];
    if (a ~= nil and a[1] ~= win) then away[id], a = nil, nil; end   -- a new window: the old one is gone
    local okr, rw = pcall(U.game_ref);
    if (not okr or rw == nil) then return; end
    local okp, x, y = pcall(U.game_window_pos, win);
    if (not okp or x == nil) then return; end
    local dx, dy = OFFS[1] or rw, OFFS[2] or 0;
    if (a == nil) then
        local okm, did = pcall(U.game_window_move, win, x + dx, y + dy);
        if (okm and did) then away[id] = { win, x, y, dx, dy }; end
    elseif (x ~= a[2] + a[4] or y ~= a[3] + a[5]) then   -- the game put it back: keep its new place, move again
        a[2], a[3], a[4], a[5] = x, y, dx, dy;
        pcall(U.game_window_move, win, x + dx, y + dy);
    end
end
move_back = function (U, id)
    if (plug_hid[id]) then plug_hid[id] = nil; pcall(U.game_windows_vis, { [id] = true }, 1); end
    local a = away[id];
    if (a == nil) then return; end
    away[id] = nil;
    local okw, win = pcall(U.game_window_addr, id, true);   -- closed too: it opens again where it was left
    if (okw and win == a[1]) then pcall(U.game_window_move, win, a[2], a[3]); end   -- only a window still in the list
end
local function game_vis(v)
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.game_windows_vis == nil) then return; end
    if (v == 0 or game_hidden) then pcall(U.game_windows_vis, GAME, v); end
    for _, id in ipairs(OFF) do
        if (v == 0) then pcall(move_off, U, id); else pcall(move_back, U, id); end
    end
    game_hidden = (v == 0);
end
function M.restore() if (game_hidden or away['cnttime '] ~= nil or plug_hid['cnttime ']) then game_vis(1); end end
local izzat_told = false;   -- the "can't hide the Izzat bar" line, once per session
local function gauges()
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.game_window_move == nil) then return; end
    local on = (cfg ~= nil and cfg.ctimer_on == true and cfg.ctimer_gauges_show ~= true);
    for _, id in ipairs(GAUGES) do
        if (on) then pcall(move_off, U, id); elseif (away[id] ~= nil or plug_hid[id]) then pcall(move_back, U, id); end
    end
    -- Odyssey's Izzat bar draws outside gaugewin (dev 12-21: moved off + hidden, it still showed). With meebhide
    -- loaded its draws are dropped by caller (R153, dev 12-22: whole bar gone, nothing else); without it, no change.
    if (U.native_izzat ~= nil) then
        local okz, hid, why = pcall(U.native_izzat, on);
        -- dev 12-23: the game's Izzat bar was back with no word why. Said once per session, only in Odyssey (the game's
        -- Izzat window open) and only while the gauges are to be hidden.
        if (okz and on and not hid and why ~= nil and not izzat_told and U.game_window_addr ~= nil and U.game_window_addr('gaugewin') ~= nil) then
            izzat_told = true;
            local msg = {
                noplug = 'the meebhide plugin is not loaded (Settings: Load the meebhide plugin, or /load meebhide)',
                old    = 'the loaded meebhide is older than MeebUI\'s: /unload meebhide then /load meebhide',
                moved  = 'its draw call is not where it was (game update?): send /meebhide bytes 221AE3',
            };
            print('[MeebUI] The game\'s Izzat bar can\'t be hidden: ' .. (msg[why] or why) .. '.');
        end
    end
end

-- the bars, one row each: name, a meeb gauge (theme.bar) and its percent; a greyed one shows an empty grey gauge
local BAR_COL, BAR_GREY = theme.u32(120, 200, 255, 255), theme.u32(90, 90, 90, 200);
function M.draw_bars(dl)
    local fs = imgui.GetFontSize();
    local nw = 0;
    for _, b in ipairs(bars) do nw = math.max(nw, imgui.CalcTextSize(b[1]) or 0); end
    local bw, bh = theme.px(120), math.max(theme.px(6), math.floor(fs * 0.5));
    local x0 = imgui.GetCursorPosX();
    for _, b in ipairs(bars) do
        local name = b[1]:gsub('_', ' ');
        if (b[2] == nil) then   -- a name alone (Limbus' level line): gold, like a heading
            imgui.TextColored({ 1, 0.85, 0.45, 1 }, name);
        else
            imgui.TextColored({ 0.85, 0.85, 0.85, 1 }, name);
            imgui.SameLine(x0 + nw + theme.px(10));
            local cx, cy = imgui.GetCursorScreenPos();
            theme.bar(dl, cx, cy + math.floor((fs - bh) / 2), bw, bh, b[2], (b[3] ~= '') and BAR_COL or BAR_GREY);
            imgui.Dummy({ bw, fs });
            if (b[3] ~= '') then imgui.SameLine(); imgui.TextColored({ 0.7, 0.85, 1, 1 }, b[3]); end
        end
    end
end

local unkeep_at = 0;
function M.render()
    pcall(gauges);
    if (t_end == nil and bars == nil and cfg ~= nil and cfg.ctimer_keep ~= nil and os.clock() - unkeep_at > 1) then
        unkeep_at = os.clock(); pcall(unkeep);   -- (the zone may not be known yet when set_cfg runs at load)
    end
    if (cfg == nil or cfg.ctimer_on ~= true) then placed = false; M.restore(); return; end
    local tt, warn = M.text();
    if (tt == nil and bars == nil) then M.restore(); return; end
    if (tt ~= nil) then game_vis(0); else M.restore(); end
    place();
    snap.pre('ctimer', true);
    local flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    p_open[1] = true;
    if (imgui.Begin('##meebui_ctimer', p_open, flags)) then
        snap.post('ctimer', true);
        -- the meeb menus' look (dev 12-17: "could prob be meebified"): their plate and border, mascot and title
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        local okL, ML = pcall(require, 'modules/menulook');
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, okL and ML.bg() or PANEL_BG, 'cmd');
        local title = (tt ~= nil) and 'Time left' or 'Content';
        if (okL) then ML.title(title); else imgui.Text(title); end
        if (tt ~= nil) then
            imgui.SameLine();
            local blink = warn and (math.floor(os.clock() * 2) % 2 == 0);
            imgui.TextColored(blink and { 1, 0.35, 0.35, 1 } or (warn and { 1, 0.6, 0.6, 1 } or { 0.92, 0.92, 0.92, 1 }), tt);
        end
        if (bars ~= nil) then pcall(M.draw_bars, imgui.GetWindowDrawList()); end
        if (imgui.IsWindowHovered()) then
            imgui.SetTooltip('Time left and the content\'s bars, from the game.\nDrag it where you like. /mui timer to hide.');
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        if (not snap.lowered('ctimer') and (nx ~= cfg.ctimer_x or ny ~= cfg.ctimer_y)) then cfg.ctimer_x, cfg.ctimer_y, moved = nx, ny, true; end
        if (moved and imgui.IsMouseReleased(0)) then moved = false; pcall(settings.save, 'bar'); end
    end
    imgui.End();
end

function M.set_cfg(t) cfg = t; placed = false; pcall(unkeep); end

-- /mui timer moveoff <id>: a test (dev 12-17, Limbus' Temenos gauge at the top left didn't hide): moves that game
-- window off screen with the game's own move, or back if it is off. For finding which window draws a gauge.
local test_off = {};
function M.moveoff(id)
    if (id == nil or id == '') then return 'usage: /mui timer moveoff <window id> (from /mui cmd probe, like titlewin)'; end
    id = (id .. '        '):sub(1, 8);
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.game_window_move == nil) then return 'moveoff: not available'; end
    if (test_off[id]) then
        test_off[id] = nil;
        pcall(move_back, U, id);
        return 'moveoff: ' .. id .. ' back where the game had it.';
    end
    if (U.game_window_addr(id) == nil) then return 'moveoff: no open game window ' .. id .. '.'; end
    pcall(move_off, U, id);
    if (away[id] == nil) then return 'moveoff: ' .. id .. ' could not be moved.'; end
    test_off[id] = true;
    return 'moveoff: ' .. id .. ' moved off screen. Same command again puts it back.';
end
function M.restore_tests()   -- (unload) every window moved off: back where the game had it
    local okU, U = pcall(require, 'modules/ui');
    if (not okU) then return; end
    local ids = {};
    for id in pairs(away) do ids[id] = true; end
    for id in pairs(plug_hid) do ids[id] = true; end
    for id in pairs(ids) do pcall(move_back, U, id); end
    if (U.native_izzat ~= nil) then pcall(U.native_izzat, false); end
    test_off = {};
end

function M.command(a, id)
    if (a == 'moveoff') then return M.moveoff(id); end
    if (a == 'offset') then   -- test (dev 12-18): where moved game windows go, as dx,dy from their own place; this session only
        local okU, U = pcall(require, 'modules/ui');
        local dx, dy = tostring(id or ''):match('^(%-?%d+),(%-?%d+)$');
        if (dx == nil) then OFFS[1], OFFS[2] = OFF_DEF[1], OFF_DEF[2];
        else OFFS[1], OFFS[2] = tonumber(dx), tonumber(dy); end
        if (okU) then for k in pairs(away) do pcall(move_back, U, k); end end   -- moved again at the new offset next frame
        return ('moved game windows go %d,%d from their own place (default %d,%d: /mui timer offset)'):format(
            OFFS[1], OFFS[2], OFF_DEF[1], OFF_DEF[2]);
    end
    if (a == 'probe') then   -- dev 12-18: the Izzat bar stays at the top left with gaugewin moved off; read only
        local okU, U = pcall(require, 'modules/ui');
        if (not okU or U.each_node == nil) then return 'timer probe: not available'; end
        local rd32, rd16, rd8 = ashita.memory.read_uint32, ashita.memory.read_int16, ashita.memory.read_uint8;
        local function ok(p) return p ~= nil and p >= 0x10000 and p < 0xFFFF0000; end
        local lines, n, hits = {}, 0, 0;
        local okr, rw, rh = pcall(U.game_ref);
        lines[#lines + 1] = ('reference %s x %s'):format(tostring(rw), tostring(rh));
        U.each_node(function (node, win, id, removed, closed)
            n = n + 1;
            local line = ('%-8s win %08X removed %d closed %d vis %d %d pos %d,%d frame %d,%d to %d,%d'):format(tostring(id), win,
                removed and 1 or 0, closed and 1 or 0, rd8(win + 0x69), rd8(win + 0x6A), rd16(win + 0x52), rd16(win + 0x54),
                rd16(win + 0x3A), rd16(win + 0x3C), rd16(win + 0x3E), rd16(win + 0x40));
            lines[#lines + 1] = line;
            local want = (id == 'gaugewin' or id == 'cnttime ' or id == 'titlewin' or id == 'helpwind');
            if (want) then
                hits = hits + 1;
                print('[meebui] ' .. line);
                local hx = {};
                for o = 0, 0x7F, 4 do hx[#hx + 1] = ('%08X'):format(rd32(win + o)); end
                lines[#lines + 1] = '  win +00..+7F: ' .. table.concat(hx, ' ');
                local mp = rd32(win + 0x0C);
                if (ok(mp)) then
                    hx = {};
                    for o = 0, 0xFF, 4 do hx[#hx + 1] = ('%08X'):format(rd32(mp + o)); end
                    lines[#lines + 1] = ('  owner %08X +00..+FF: '):format(mp) .. table.concat(hx, ' ');
                end
                local c, seen = rd32(win + 0x14), 0;   -- its parts (buttons, texts, pictures), as /meebui lists dump
                while (ok(c) and seen < 64) do
                    seen = seen + 1;
                    local ob = rd32(c + 0x10);
                    if (ok(ob)) then
                        lines[#lines + 1] = ('  part removed %d kind %d at %d,%d %dx%d +10 %08X'):format(rd8(c + 0x14), rd16(ob),
                            rd16(ob + 0x2A), rd16(ob + 0x2C), rd16(ob + 0x2E), rd16(ob + 0x30), rd32(ob + 0x10));
                    end
                    local nx = rd32(c);
                    if (nx == c) then break; end
                    c = nx;
                end
            end
        end);
        -- dev 12-19: the Izzat window is held at the count window's owner +0x78 (owner +0x70 is its own owner); it went
        -- missing from this list at a high address (0x8023D4D0, the old filter stopped at 0x7FFF0000)
        local cw = U.game_window_addr('cnttime ', true);
        local co = cw and rd32(cw + 0x0C) or 0;
        local gw = ok(co) and rd32(co + 0x78) or 0;
        if (ok(gw)) then
            local res = rd32(gw + 4);
            local nm = ok(res) and ashita.memory.read_string(res + 0x46, 16) or '?';
            local line = ('count part window %08X %s vis %d %d pos %d,%d frame %d,%d to %d,%d own %08X'):format(gw, nm,
                rd8(gw + 0x69), rd8(gw + 0x6A), rd16(gw + 0x52), rd16(gw + 0x54), rd16(gw + 0x3A), rd16(gw + 0x3C),
                rd16(gw + 0x3E), rd16(gw + 0x40), rd32(gw + 0x0C));
            print('[meebui] ' .. line);
            lines[#lines + 1] = line;
        end
        -- appended, each run under a dated line (dev 12-21: one run with a game menu shut, one with Status open)
        local path = addon.path .. '\\gaugeprobe.txt';
        local f = io.open(path, 'a');
        if (f ~= nil) then
            local okf, fid = pcall(U.focus_id);
            f:write(('== %s, focus %s\n'):format(os.date('%Y-%m-%d %H:%M:%S'), okf and tostring(fid) or '?'));
            f:write(table.concat(lines, '\n'), '\n');
            f:close();
        end
        return ('timer probe: %d windows, %d content ones (above). Written to %s'):format(n, hits, (f ~= nil) and path or 'nowhere (could not write)');
    end
    if (a == 'izzat') then   -- test (dev 12-19): the Izzat bar stays with every game window moved
        -- Dev's gaugeprobe 12-19: the game's count window ('cnttime ') was moved up to 16,-553, but its owner still
        -- holds a rect 16,48 to 144,92 (owner +0x8C x1,y1 / +0x90 x2,y2, int16, inside a part at owner +0x70), the
        -- spot the Izzat bar draws at. This reads it, and with a number moves its y by that much (back: undo).
        local okU, U = pcall(require, 'modules/ui');
        if (not okU) then return 'timer izzat: not available'; end
        local rd32, rd16 = ashita.memory.read_uint32, ashita.memory.read_int16;
        local win = U.game_window_addr('cnttime ', true);
        if (win == nil) then return 'timer izzat: no game count window (cnttime) now'; end
        local o = rd32(win + 0x0C);
        if (o < 0x10000 or o >= 0xFFFF0000 or rd32(o + 8) ~= win or rd32(o + 0x70) < 0x10000) then
            return ('timer izzat: owner %08X not as expected'):format(o);
        end
        local x1, y1, x2, y2 = rd16(o + 0x8C), rd16(o + 0x8E), rd16(o + 0x90), rd16(o + 0x92);
        local msg = ('timer izzat: rect %d,%d to %d,%d (owner %08X)'):format(x1, y1, x2, y2, o);
        if (x2 <= x1 or y2 <= y1 or x2 - x1 > 2000 or y2 - y1 > 2000) then return msg .. ', not a rect: nothing moved'; end
        local dy = tonumber(id);
        if (id == 'back') then
            if (M.iz == nil or M.iz[1] ~= o) then return msg .. ', nothing to put back'; end
            dy = M.iz[2] - y1;
        end
        if (dy == nil) then return msg .. '. /mui timer izzat -600 moves it up, /mui timer izzat back undoes'; end
        ashita.memory.write_int16(o + 0x8E, y1 + dy);
        ashita.memory.write_int16(o + 0x92, y2 + dy);
        if (id == 'back') then M.iz = nil elseif (M.iz == nil or M.iz[1] ~= o) then M.iz = { o, y1 }; end
        return ('%s, y moved %d: now %d,%d to %d,%d'):format(msg, dy, rd16(o + 0x8C), rd16(o + 0x8E), rd16(o + 0x90), rd16(o + 0x92));
    end
    if (a == 'title') then   -- test (dev 12-21): Limbus' gauge draws at the top left while a game menu is open
        -- Dev's gaugeprobe 12-21 (Apollyon, meeb Status open, gauge on screen): 'titlewin' moved up to 16,-584, but its
        -- owner (+0x0C, owner +8 points back at it) still holds a rect 16,16 to 128,46 at owner +0x14..+0x1A (int16
        -- x1,y1,x2,y2), as the count window's owner did for the Izzat bar. This reads it, and with a number moves its y.
        local okU, U = pcall(require, 'modules/ui');
        if (not okU) then return 'timer title: not available'; end
        local rd32, rd16 = ashita.memory.read_uint32, ashita.memory.read_int16;
        local win = U.game_window_addr('titlewin', true);
        if (win == nil) then return 'timer title: no titlewin now'; end
        local o = rd32(win + 0x0C);
        if (o < 0x10000 or o >= 0xFFFF0000 or rd32(o + 8) ~= win) then return ('timer title: owner %08X not as expected'):format(o); end
        local x1, y1, x2, y2 = rd16(o + 0x14), rd16(o + 0x16), rd16(o + 0x18), rd16(o + 0x1A);
        local msg = ('timer title: rect %d,%d to %d,%d (owner %08X)'):format(x1, y1, x2, y2, o);
        if (x2 <= x1 or y2 <= y1 or x2 - x1 > 3000 or y2 - y1 > 3000) then return msg .. ', not a rect: nothing moved'; end
        local dy = tonumber(id);
        if (id == 'back') then
            if (M.tr == nil or M.tr[1] ~= o) then return msg .. ', nothing to put back'; end
            dy = M.tr[2] - y1;
        end
        if (dy == nil) then return msg .. '. /mui timer title -600 moves it up, /mui timer title back undoes'; end
        ashita.memory.write_int16(o + 0x16, y1 + dy);
        ashita.memory.write_int16(o + 0x1A, y2 + dy);
        if (id == 'back') then M.tr = nil elseif (M.tr == nil or M.tr[1] ~= o) then M.tr = { o, y1 }; end
        return ('%s, y moved %d: now %d,%d to %d,%d'):format(msg, dy, rd16(o + 0x14), rd16(o + 0x16), rd16(o + 0x18), rd16(o + 0x1A));
    end
    if (a == 'dump') then   -- the last content message (0x0075) as it came: for finding where a content keeps its bars
        local l = M.last;
        if (l == nil) then return 'timer dump: no content message (0x0075) since MeebUI loaded. Zone in again, then try.'; end
        local hex = l.data:gsub('.', function (c) return ('%02X'):format(c:byte()); end);
        local txt = l.data:gsub('[^%w%p ]', '.');
        print(('[meebui] timer dump: %d s ago, mode 0x%X, flags 0x%02X, %d bytes, %d bars read'):format(os.time() - l.at, l.mode, l.flags, l.len, (bars ~= nil) and #bars or 0));
        for k = 0, #hex - 1, 48 do print('  ' .. hex:sub(k + 1, k + 48) .. '  ' .. txt:sub(k / 2 + 1, k / 2 + 24)); end
        return nil;
    end
    if (cfg == nil) then return nil; end
    if (a == 'gauges') then
        cfg.ctimer_gauges_show = (cfg.ctimer_gauges_show ~= true);
        pcall(settings.save, 'bar');
        return 'the game\'s content gauges (Izzat, Limbus) ' .. (cfg.ctimer_gauges_show and 'shown.' or 'hidden while the timer is on.');
    end
    cfg.ctimer_on = (cfg.ctimer_on ~= true);
    pcall(settings.save, 'bar');
    return 'meeb content timer ' .. (cfg.ctimer_on and 'on.' or 'off.');
end

return M;
