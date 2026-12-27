--[[
* MeebUI: the name on a nameplate (modules/plates.lua): letters set apart a little, a dark outline and the game's colours, or
* plain and small in meeb's. No pictures of its own for linkshell, bazaar or mastery stars (the dev, 12-27).
--]]

local imgui = require('imgui');
local theme = require('modules/theme');
local DL = theme.DL;
local N = {};
local floor, max = math.floor, math.max;

-- as the game has them (sampled from the shots): you and players white, your party, NPCs, unclaimed enemies
N.COL = { you = theme.u32(255, 255, 255), party = theme.u32(200, 255, 255), pc = theme.u32(255, 255, 255),
    npc = theme.u32(224, 255, 224), free = theme.u32(250, 250, 210) };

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
function N.width(cfg, s, strong) return length(s, (strong ~= nil and strong < 1) and 0 or space(cfg, s, imgui.GetFontSize())); end

-- s with its line's bottom at y, in the current font; strong: 0..1, nil 1. Returns the top of it.
function N.draw(dl, cfg, cx, y, col, s, strong)
    local px = imgui.GetFontSize();
    local faint = strong ~= nil and strong < 1;
    local sp = faint and 0 or space(cfg, s, px);   -- (a faint one: one text in place of a letter at a time, a tenth of the calls)
    local x, top = floor(cx - length(s, sp) / 2 + 0.5), y - floor(px + 0.5);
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
    return top;
end

return N;
