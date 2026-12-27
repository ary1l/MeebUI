--[[
* MeebUI: the name on a nameplate (modules/plates.lua): letters set apart a little, a dark outline and the game's colours, or
* plain and small in meeb's; a linkshell pearl in the shell's colour, or a bazaar bag, before a player's name (icons_ls), and the
* three stars of a mastered job over it (stars; off: the dev, 12-27, doesn't want them).
*   marks ... from the game's own packets, XiPackets world/server: 0x000D (a player) Flags1 bit 17 linkshell, bit 31 bazaar,
*             Flags2 the linkshell's colour (r, g, b), Flags4 bit 6 job mastered, sent with SendFlg bit 2; 0x0037 (yourself)
*             Flags0 bit 25, Flags1 bit 29, r g b, Flags4 bit 7. Nothing is asked of the server, so after MeebUI is loaded in the
*             middle of play a player's marks show from that player's next update on.
--]]

local imgui = require('imgui');
local ffi   = require('ffi');
local theme = require('modules/theme');
local DL = theme.DL;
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
    if (m.rgb ~= c) then m.rgb, m.col = c, theme.u32(r, g, b); m.hi = theme.u32(floor((r + 510) / 3), floor((g + 510) / 3), floor((b + 510) / 3), 210); end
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
local function disc(dl, x, y, r, col) V[1][1], V[1][2] = x, y; DL.AddCircleFilled(dl, V[1], r, col, 16); end

local DARK, DARK2 = theme.u32(20, 16, 10, 235), theme.u32(0, 0, 0, 220);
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
local function pearl(dl, x, y, r, m)
    disc(dl, x, y - r * 0.18, r + 1.2, DARK2); disc(dl, x, y + r * 0.18, r + 1.2, DARK2);
    disc(dl, x, y - r * 0.18, r, m.col); disc(dl, x, y + r * 0.18, r, m.col);
    disc(dl, x - r * 0.25, y - r * 0.4, r * 0.34, m.hi);
end
local function bag(dl, x, y, r)
    disc(dl, x, y + r * 0.25, r + 1.2, DARK); tri(dl, x - r * 0.75, y - r * 1.35, x + r * 0.75, y - r * 1.35, x, y + r * 0.3, DARK);
    disc(dl, x, y + r * 0.25, r, GOLD); tri(dl, x - r * 0.5, y - r * 1.1, x + r * 0.5, y - r * 1.1, x, y + r * 0.2, GOLD);
    disc(dl, x - r * 0.3, y, r * 0.3, PALE);
end

------------------------------------------------------------
-- the letters
------------------------------------------------------------
local wide = {};   -- font, size -> letter -> its width
local BLACK = theme.u32(0, 0, 0);
-- thin: the four sides; thick: the four corners, which cover the sides too (all eight cost near twice as much and look the same)
local OUT = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } };
local P = { 0, 0 };
local function widths()
    local key = tostring(theme.face) .. floor(imgui.GetFontSize() + 0.5);
    local t = wide[key];
    if (t == nil) then t = {}; wide[key] = t; end
    return t;
end
local function letters(t, c)
    local v = t[c];
    if (v == nil) then v = (imgui.CalcTextSize(c)) or 0; t[c] = v; end
    return v;
end
local function space(cfg, s, px)
    if (cfg.letters == 'close' or s:find('[\128-\255]')) then return 0; end
    return max(1, floor(px * 0.07 + 0.5));
end
local function length(s, sp)
    if (sp == 0) then return imgui.CalcTextSize(s) or 0; end
    local t, w = widths(), 0;
    for i = 1, #s do w = w + letters(t, s:sub(i, i)); end
    return w + sp * (#s - 1);
end
-- the width at the current font
local function has_mark(cfg, m) return m ~= nil and cfg.icons_ls ~= false and (m.bag or m.ls); end
function N.width(cfg, s, strong, m)
    return ((has_mark(cfg, m)) and imgui.GetFontSize() * 0.85 or 0) + N.letters(cfg, s, strong);
end
-- the height of it all as a share of the text size
function N.tall(cfg, m) return (cfg.stars == true and m ~= nil and m.stars) and 2.1 or 1; end
function N.letters(cfg, s, strong) return length(s, (strong ~= nil and strong < 1) and 0 or space(cfg, s, imgui.GetFontSize())); end

-- s with its line's bottom at y, in the current font; strong: 0..1, nil 1. Returns the top of it.
function N.draw(dl, cfg, cx, y, col, s, strong, m)
    local px = imgui.GetFontSize();
    local faint = strong ~= nil and strong < 1;
    local sp = faint and 0 or space(cfg, s, px);   -- (a faint one: one text in place of a letter at a time, a tenth of the calls)
    local side = has_mark(cfg, m) and px * 0.85 or 0;
    local x, top = floor(cx - (length(s, sp) + side) / 2 + 0.5), y - floor(px + 0.5);
    if (side > 0) then
        local r = px * 0.29;
        if (m.bag) then bag(dl, x + r + 1, top + px * 0.52, r); else pearl(dl, x + r + 1, top + px * 0.52, r, m); end
        x = floor(x + side + 0.5);
    end
    local black = BLACK;
    if (faint) then black, col = theme.scale_alpha(BLACK, strong), theme.scale_alpha(col, strong); end
    local t, n = widths(), (cfg.outline == 'thin' or px < 14) and 0 or 4;   -- (small ones: thin, thick would fill the letters)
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
