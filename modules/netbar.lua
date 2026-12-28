--[[
* MeebUI: meeb Network bar (alpha builds only, off by default, /meebui netbar). A small box in place of the game's
* Network box (hide that one with /meebui nethide).
*
* Sources:
*   game box ...... two arrows, a %, S (send) and R (receive); green at 100%, red as packets drop (bg-wiki
*                   Draft:Network). Window 'netstat ' (XIUI+ native_hud_options.hpp "Network frame, S/R, and arrows";
*                   XIUI+ only hides it, it reads no numbers).
*   value ......... shown as "net N", not as R: FancyChat and cexi frenslist only test it for 0 (= R0); whether it is
*                   the box's R number is not checked (docs/network-box.md item 2). Rename it R once dev's screenshot
*                   shows it matches.
*   R0 ............ FancyChat (ariel-logos/FancyChat, GPL-3.0) R0 warning: pattern 8935????????81C6????????56E8 in
*                   FFXiMain.dll; +0x02 = address of the connection object pointer, +0x08 = offset of R in it. The
*                   pointer is 0 until zone-in finishes. R 0 = R0 (nothing coming in).
*   S and % ....... not found yet. /meebui netbar probe prints the values around R so dev can match them to the game box.
*                   The probe also dumps the game's own 'netstat ' window object (U.game_window_addr) from +0x00 to
*                   +0x9F as uint16, where the % and arrow state may sit (docs/network-box.md item 1, a guess). (The
*                   4 uint16 the box's draw function reads are likely its position, not S/R/%: same doc, 14:35Z.)
*   R0 picture .... modules/art/meeble_r0.png (238x187, dev's Meeble covering its head, 299cac3): shown alone, no text,
*                   while R has been 0 for 3 s (dev 12-16: "meeble covering its head no text r0").
*   in / out ...... MeebUI's own count of game packet bytes per second (Ashita packet_in / packet_out, e.size). Not the
*                   game's S / R numbers.
* Untested in game.
--]]

local imgui    = require('imgui');
local settings = require('settings');
local bit      = require('bit');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local U        = require('modules/ui');

local M = {};
local SIG = '8935????????81C6????????56E8';

local cfg = nil;
local base, off, tried = nil, nil, -100;
local bin, bout, rin, rout, tick = 0, 0, 0, 0, 0;
local r0_since = nil;
local placed, moved = false, false;
local last_x, last_y, last_w = nil, nil, nil;   -- last frame's spot and width
local p_open = { true };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground);
local PANEL_BG = theme.u32(14, 12, 6, 150);
local WHITE    = theme.u32(255, 255, 255);
local DIM      = theme.u32(170, 170, 180);
local GREEN    = theme.u32(120, 220, 120);
local RED      = theme.u32(240, 90, 90);
local R0_PNG, R0_W, R0_H = 'meeble_r0.png', 238, 187;
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };

-- the R0 Meeble's texture, or nil (no picture / gui not loaded)
local function r0_tex()
    local G = package.loaded['modules/gui'];
    if (G == nil or G.png == nil) then return nil; end
    local ok, t = pcall(G.png, R0_PNG);
    return ok and t or nil;
end

local function resolve()
    if (base ~= nil or os.clock() - tried < 10) then return base ~= nil; end
    tried = os.clock();
    local a = ashita.memory.find('FFXiMain.dll', 0, SIG, 0, 0);
    if (a == nil or a == 0) then return false; end
    base, off = ashita.memory.read_uint32(a + 0x02), ashita.memory.read_uint32(a + 0x08);
    if (base == 0 or off == nil or off > 0x10000) then base, off = nil, nil; return false; end
    return true;
end

-- the connection object, or nil (not found / not zoned in yet)
local function obj()
    if (not resolve()) then return nil; end
    local z = ashita.memory.read_uint32(base);
    if (z == nil or z == 0) then return nil; end
    return z;
end

function M.r_value()
    local z = obj();
    return z and ashita.memory.read_uint32(z + off) or nil;
end

function M.packet_in(e) bin = bin + (tonumber(e.size) or 0); end
function M.packet_out(e) bout = bout + (tonumber(e.size) or 0); end

local function rate(n)
    if (n >= 1024) then return ('%.1fk'):format(n / 1024); end
    return tostring(math.floor(n));
end

function M.render()
    if (cfg == nil or cfg.net_bar ~= true) then placed = false; return; end
    local now = os.clock();
    if (now - tick >= 1) then
        local dt = (tick > 0) and (now - tick) or 1;
        rin, rout, bin, bout, tick = bin / dt, bout / dt, 0, 0, now;
    end
    local mm = AshitaCore:GetMemoryManager();
    local pl = mm and mm:GetPlayer();
    if (pl == nil or pl:GetLoginStatus() ~= 2) then placed = false; return; end
    local r = M.r_value();
    if (r == 0) then r0_since = r0_since or now; else r0_since = nil; end
    local bad = (r0_since ~= nil and now - r0_since >= 3);

    -- Kept on its right edge (dev 12-18: "should be able to snap to corner cos it moves width and can leave gap or get
    -- partially hidden"): let go with its right edge within 16 px of the screen's (or never moved: top right), it
    -- keeps that gap (cfg.net_rgap) and grows leftward as its text changes width. Elsewhere it stays put, kept on
    -- screen. Last frame's width; not while the mouse is down (a drag).
    local ds = imgui.GetIO().DisplaySize;
    if ((cfg.net_x == nil or cfg.net_x < 0) and cfg.net_rgap == nil) then cfg.net_rgap = theme.px(4); end
    local rgap = tonumber(cfg.net_rgap);
    if (not placed) then
        local x, y = cfg.net_x, cfg.net_y;
        if (x == nil or x < 0) then x, y = math.floor(ds.x - theme.px(260)), theme.px(4); end
        if (rgap ~= nil and last_w ~= nil) then x = ds.x - rgap - last_w; end
        imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
        placed = true;
    elseif (last_w ~= nil and last_x ~= nil and not imgui.IsMouseDown(0)) then
        local x = (rgap ~= nil) and (ds.x - rgap - last_w) or math.min(last_x, ds.x - last_w);
        x = math.floor(math.max(0, x) + 0.5);
        if (x ~= last_x) then imgui.SetNextWindowPos({ x, last_y }, ImGuiCond_Always); end
    end
    snap.pre('netbar', true);
    local flags = snap.held() and bit.bor(FLAGS, ImGuiWindowFlags_NoMove) or FLAGS;
    p_open[1] = true;
    -- dev 12-18 "gotta be reduced in size": text at 80 % and a thinner edge (theme.font_push: Ashita 4.3+ only)
    local fp = theme.font_push(0.8);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { theme.px(4), theme.px(2) });
    local opened = imgui.Begin('##meebui_netbar', p_open, flags);
    imgui.PopStyleVar(1);
    if (opened) then
        snap.post('netbar', true);
        local wx, wy = imgui.GetWindowPos();
        local pad = theme.px(6);
        local lh = imgui.GetTextLineHeight();
        local pic = bad and r0_tex() or nil;
        local dl = imgui.GetWindowDrawList();
        local ww, wh = imgui.GetWindowSize();
        -- the meeb menus' look (dev 12-17: "could prob be meebified"): their plate and border, mascot and title
        local okL, ML = pcall(require, 'modules/menulook');
        theme.plate(dl, wx, wy, wx + ww, wy + wh, okL and ML.bg() or PANEL_BG, 'cmd');
        if (pic ~= nil) then   -- R0: the Meeble alone
            local ph = math.floor(lh * 2.5 + 0.5);
            local pw = math.floor(ph * R0_W / R0_H + 0.5);
            imgui.Dummy({ pw + pad * 2, ph + pad * 2 });
            V1[1], V1[2] = wx + (ww - pw) / 2, wy + (wh - ph) / 2;
            V2[1], V2[2] = V1[1] + pw, V1[2] + ph;
            theme.DL.AddImage(dl, pic.id, V1, V2, UV0, UV1, 0xFFFFFFFF);
        else
            if (okL) then ML.title('Network'); else imgui.Text('Network'); end
            imgui.SameLine();
            imgui.TextColored((r == nil) and { 0.67, 0.67, 0.7, 1 } or (bad and { 0.94, 0.35, 0.35, 1 } or { 0.47, 0.86, 0.47, 1 }),
                (r == nil) and 'net ?' or ('net %d'):format(r));
            imgui.SameLine();
            imgui.Text(('in %s/s'):format(rate(rin)));
            imgui.SameLine();
            imgui.Text(('out %s/s'):format(rate(rout)));
        end
        if (imgui.IsWindowHovered()) then
            imgui.SetTooltip((r == nil) and 'net: not read (not zoned in yet, or the game\'s value was not found)'
                or ('net %d: the game\'s connection value; 0 means R0 (not checked yet whether it is the box\'s R).'
                    .. '\nin / out: game packet bytes per second MeebUI counts.'):format(r));
        end
        local nx, ny = math.floor(wx + 0.5), math.floor(wy + 0.5);
        last_x, last_y, last_w = nx, ny, ww;
        if (not snap.lowered('netbar') and (nx ~= cfg.net_x or ny ~= cfg.net_y)) then cfg.net_x, cfg.net_y, moved = nx, ny, true; end
        if (moved and imgui.IsMouseReleased(0)) then
            moved = false;
            local gap = ds.x - (wx + ww);
            cfg.net_rgap = (gap <= theme.px(16)) and math.max(0, math.floor(gap + 0.5)) or nil;
            pcall(settings.save, 'bar');
        end
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.set_cfg(t) cfg = t; placed = false; end

-- /meebui netbar [probe]
function M.command(arg, say)
    if (cfg == nil) then return nil; end
    if (arg == 'probe') then
        base, tried = nil, -100;
        local z = obj();
        if (z == nil) then return 'meeb Network bar: the game\'s connection value was not found (zoned in?).'; end
        say(('netbar probe: object %08X, R at +%X. Offset from R: uint32 / low, high uint16 / float'):format(z, off));
        for d = -0x20, 0x20, 4 do
            local u = ashita.memory.read_uint32(z + off + d);
            local f = ashita.memory.read_float(z + off + d);
            u = u or 0;
            say(('  %s%02X  %10u  %5u %5u  %g'):format(d < 0 and '-' or '+', math.abs(d), u, u % 65536,
                math.floor(u / 65536), f or 0));
        end
        local ok, win = pcall(U.game_window_addr, 'netstat ');
        if (ok and win ~= nil) then
            say(('netstat window %08X, uint16 from +00:'):format(win));
            for o = 0, 0x9F, 0x10 do
                local t = {};
                for k = 0, 0x0E, 2 do t[#t + 1] = ('%5d'):format(ashita.memory.read_uint16(win + o + k) or 0); end
                say(('  +%02X %s'):format(o, table.concat(t, ' ')));
            end
        else
            say('netstat window: not found (is the game\'s box shown? /mui nethide off).');
        end
        return 'Compare with the game box\'s %, S and R (/mui nethide off to see it).';
    end
    cfg.net_bar = (cfg.net_bar ~= true);
    pcall(settings.save, 'bar');
    return 'meeb Network bar ' .. (cfg.net_bar and 'on.' or 'off.');
end

return M;
