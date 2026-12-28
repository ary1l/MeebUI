--[[
* MeebUI: the name on a nameplate (modules/plates.lua): letters set apart a little, a dark outline and the game's colours, or
* plain and small in meeb's; the game's own bazaar bag (bazaar) or linkshell pearl (linkshell) before a player's name, and the
* three stars of a mastered job over it (stars; off: the dev, 12-27, doesn't want them).
*   marks ... from the game's own packets, XiPackets world/server: 0x000D (a player) Flags1 bit 17 linkshell, bit 31 bazaar,
*             Flags2 the linkshell's colour (r, g, b), Flags4 bit 6 job mastered, sent with SendFlg bit 2; 0x0037 (yourself)
*             Flags0 bit 25, Flags1 bit 29, r g b, Flags4 bit 7. Nothing is asked of the server, so after MeebUI is loaded in the
*             middle of play a player's marks show from that player's next update on.
--]]

local imgui = require('imgui');
local ffi   = require('ffi');
local theme = require('modules/theme');
local nicon = require('modules/nameicon');
local DL = theme.DL;
if (jit ~= nil and jit.off ~= nil) then jit.off(true, true); end   -- (as in plates.lua)
local N = {};
local floor, max, band, sin, cos, rad = math.floor, math.max, bit.band, math.sin, math.cos, math.rad;

-- as the game has them (sampled from the shots): you and players white, your party, NPCs, unclaimed enemies
N.COL = { you = theme.u32(255, 255, 255), party = theme.u32(200, 255, 255), pc = theme.u32(255, 255, 255),
    npc = theme.u32(224, 255, 224), free = theme.u32(250, 250, 210) };

------------------------------------------------------------
-- the marks
------------------------------------------------------------
local seen, count = {}, 0;   -- server id -> { ls, bag, stars, col }
local function u32(d, o) local a, b, c, e = d:byte(o + 1, o + 4); return a + b * 0x100 + c * 0x10000 + e * 0x1000000; end
local function keep(sid, ls, bag, stars, r, g, b)
    local m = seen[sid];
    if (m == nil) then
        if (count >= 600) then seen, count = {}, 0; end
        m = {}; seen[sid] = m; count = count + 1;
    end
    m.ls, m.bag, m.stars = ls, bag, stars;
    local c = r * 0x10000 + g * 0x100 + b;
    m.rgb = c;
end
-- hide: the game doesn't draw the stars either (its copy of the packet says no)
function N.packet(e, hide)
    local d = e.data;
    if (hide and ((e.id == 0x00D and #d >= 0x34) or (e.id == 0x037 and #d >= 0x59))) then
        local at, bitv = (e.id == 0x00D) and 0x33 or 0x58, (e.id == 0x00D) and 0x40 or 0x80;
        local p = ffi.cast('uint8_t*', e.data_modified_raw);
        if (band(p[at], bitv) ~= 0) then p[at] = p[at] - bitv; end
    end
    if (e.id == 0x00D) then
        if (#d < 0x34 or band(d:byte(0x0B), 4) == 0) then return; end
        local r, g, b = d:byte(0x25, 0x27);
        local f = d:byte(0x23);   -- Flags1 bits 16 to 23
        keep(u32(d, 0x04), band(f, 2) ~= 0, d:byte(0x24) >= 0x80, band(d:byte(0x34), 0x40) ~= 0, r, g, b);
    elseif (e.id == 0x037) then
        if (#d < 0x59) then return; end
        local r, g, b = d:byte(0x32, 0x34);
        keep(u32(d, 0x24), band(d:byte(0x2C), 2) ~= 0, band(d:byte(0x30), 0x20) ~= 0, d:byte(0x59) >= 0x80, r, g, b);
    end
end
function N.marks(sid) return seen[sid]; end

local V = { { 0, 0 }, { 0, 0 }, { 0, 0 } };
local function tri(dl, x1, y1, x2, y2, x3, y3, col)
    V[1][1], V[1][2], V[2][1], V[2][2], V[3][1], V[3][2] = x1, y1, x2, y2, x3, y3;
    DL.AddTriangleFilled(dl, V[1], V[2], V[3], col);
end

local DARK = theme.u32(20, 16, 10, 235);
local GOLD, PALE = theme.u32(240, 188, 92), theme.u32(255, 240, 196);
-- a star: five triangles from a tip to the two inner corners across from it
local TIP = {};
for i = 0, 4 do
    local a = -90 + i * 72;
    TIP[i + 1] = { cos(rad(a)), sin(rad(a)), cos(rad(a + 108)) * 0.42, sin(rad(a + 108)) * 0.42, cos(rad(a - 108)) * 0.42, sin(rad(a - 108)) * 0.42 };
end
local function star(dl, x, y, r)
    for p = 1, 2 do
        local s, col = (p == 1) and (r + 1.6) or r, (p == 1) and DARK or GOLD;
        for i = 1, 5 do
            local t = TIP[i];
            tri(dl, x + t[1] * s, y + t[2] * s, x + t[3] * s, y + t[4] * s, x + t[5] * s, y + t[6] * s, col);
        end
    end
    if (r >= 5) then tri(dl, x, y - r * 0.72, x - r * 0.18, y + r * 0.05, x, y + r * 0.1, PALE); end
end
------------------------------------------------------------
-- the letters
------------------------------------------------------------
local wide = {};   -- size -> letter or text -> its width
local BLACK = theme.u32(0, 0, 0);
-- thin: the four sides; thick: the four corners, which cover the sides too (all eight cost near twice as much and look the same)
local OUT = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } };
local P, A1, A2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local face, kept = nil, 0;
-- px: the text size now, where the caller knows it (each look at it is a call)
local function widths(px)
    if (theme.face ~= face or kept > 4000) then wide, face, kept = {}, theme.face, 0; end
    px = floor((px or imgui.GetFontSize()) + 0.5);
    local t = wide[px];
    if (t == nil) then t = {}; wide[px] = t; end
    return t;
end
local function letters(t, c)
    local v = t[c];
    if (v == nil) then v = (imgui.CalcTextSize(c)) or 0; t[c] = v; kept = kept + 1; end
    return v;
end
local function space(cfg, s, px)
    if (cfg.letters == 'close' or s:find('[\128-\255]')) then return 0; end
    return max(1, floor(px * 0.07 + 0.5));
end
local function length(s, sp, px)
    if (sp == 0) then return letters(widths(px), s); end
    local t, w = widths(px), 0;
    for i = 1, #s do w = w + letters(t, s:sub(i, i)); end
    return w + sp * (#s - 1);
end
-- the width at the current font
-- the icon before it, a little taller than the letters and never under 13 px: a bag that small is only a brown spot. The bazaar goes first
local function mark(cfg, m, px)
    if (m == nil) then return nil; end
    local kind = (m.bag and cfg.bazaar ~= false) and 'bag' or ((m.ls and cfg.linkshell == true) and 'pearl' or nil);
    if (kind == nil) then return nil; end
    return nicon.get(kind, max(theme.px(13), px * 1.2), m.rgb);
end
function N.width(cfg, s, strong, m, px)
    px = px or imgui.GetFontSize();
    local ic = mark(cfg, m, px);
    return (ic and ic.w + 1 or 0) + N.letters(cfg, s, strong, px);
end
-- the height of it all as a share of the text size
function N.tall(cfg, m) return (cfg.stars == true and m ~= nil and m.stars) and 2.1 or 1; end
function N.letters(cfg, s, strong, px)
    px = px or imgui.GetFontSize();
    return length(s, (strong ~= nil and strong < 1) and 0 or space(cfg, s, px), px);
end

-- s with its line's bottom at y, in the current font; strong: 0..1, nil 1. Returns the top of it.
function N.draw(dl, cfg, cx, y, col, s, strong, m, px, bold)   -- (bold: the thick outline, whatever is set)
    px = px or imgui.GetFontSize();
    local faint = strong ~= nil and strong < 1;
    local sp = faint and 0 or space(cfg, s, px);   -- (a faint one: one text in place of a letter at a time, a tenth of the calls)
    local ic = mark(cfg, m, px);
    local side = ic and ic.w + 1 or 0;
    local x, top = floor(cx - (length(s, sp, px) + side) / 2 + 0.5), y - floor(px + 0.5);
    if (ic) then
        local y0 = floor(top + px * 0.52 - ic.h / 2 + 0.5);
        A1[1], A1[2], A2[1], A2[2] = x, y0, x + ic.w, y0 + ic.h;
        DL.AddImage(dl, ic.ptr, A1, A2, UV0, UV1, 0xFFFFFF + floor(255 * (strong or 1) + 0.5) * 0x1000000);
        x = x + side;
    end
    local black = BLACK;
    if (faint) then black, col = theme.scale_alpha(BLACK, strong), theme.scale_alpha(col, strong); end
    local t, n = widths(px), (not bold and (cfg.outline == 'thin' or px < 14)) and 0 or 4;   -- (small ones: thin, thick would fill the letters)
    for pass = 1, 5 do
        local o = OUT[pass + n];
        local c, ox, oy = black, 0, 0;
        if (pass == 5) then c = col; else ox, oy = o[1], o[2]; end
        if (sp == 0) then P[1], P[2] = x + ox, top + oy; DL.AddText(dl, P, c, s);
        else
            local at = x;
            for i = 1, #s do
                local ch = s:sub(i, i);
                if (ch ~= ' ') then P[1], P[2] = floor(at + 0.5) + ox, top + oy; DL.AddText(dl, P, c, ch); end
                at = at + letters(t, ch) + sp;
            end
        end
    end
    if (cfg.stars == true and m ~= nil and m.stars) then
        local r, by = px * 0.46, top - px * 0.40;
        star(dl, cx - px * 0.68, by + r * 0.45, r * 0.43); star(dl, cx + px * 0.68, by + r * 0.45, r * 0.43);
        star(dl, cx, by, r);
        top = top - floor(px * 0.95 + 0.5);
    end
    return top;
end

return N;
