--[[
* MeebUI: the party list's hover boxes (a member's gear, modes and recasts; a buff icon's time left), in the list's own
* look (dev 12-27: "the hover pt menu doesnt look great"): its font, outline and job colours on a rounded see-through
* panel with the meeb menus' border, beside the list instead of over it.
*
*   text ..... gdifonts textures (libs/gdifonts, Thorny), as the list's: white with a black outline, tinted when drawn.
*              One per string and size, kept (KEEP) and reused, oldest first, so a countdown builds one small texture a
*              second and moving back to a member builds none. At most BUILD a frame: until a box's texts are all there,
*              the last box stays up, so nothing flickers or fills in piece by piece. No gdifonts: ImGui's font.
*   drawing .. on ImGui's foreground list: no window, so it never takes the mouse and has no size to settle.
*   place .... M.show(): beside the list, level with the row, on the side nearer the screen's middle, unless buff icons or
*              another list are there; never over a member's row while any side has room. The side is kept while you
*              stay on that list.
--]]

local ffi   = require('ffi');
local imgui = require('imgui');
local theme = require('modules/theme');

local M = {};
local floor, max, min = math.floor, math.max, math.min;
local DL = theme.DL;
local KEEP, BUILD = 160, 6;

-- A box: rows top to bottom. l: texts from the left, r: texts ending at the right edge; each { text, size, colour, key }
-- (key: a countdown's own name; while its new second isn't built the last one shows). rule: a line; list: name / time
-- rows, side by side in columns when there are too many for the screen.
local box = { n = 0, rows = {}, s = 1, solid = false };
local function row(kind)
    local n = box.n + 1;
    box.n = n;
    local r = box.rows[n];
    if (r == nil) then r = { l = {}, r = {} }; box.rows[n] = r; end
    r.kind, r.nl, r.nr, r.col = kind, 0, 0, nil;
    return r;
end
local function add(list, n, text, size, col, key)
    local t = list[n];
    if (t == nil) then t = {}; list[n] = t; end
    t.text, t.size, t.col, t.key, t.o = text, size, col, key, nil;
end
-- solid: twice the meeb menus' opacity (dev 12-18: the recast box "so it can be read"), a little short of opaque
function M.start(s, solid) box.n, box.s, box.solid = 0, s, solid == true; end
function M.line() row('line'); end
function M.left(text, size, col, key) local r = box.rows[box.n]; r.nl = r.nl + 1; add(r.l, r.nl, text, size, col, key); end
function M.right(text, size, col, key) local r = box.rows[box.n]; r.nr = r.nr + 1; add(r.r, r.nr, text, size, col, key); end
function M.item(name, col, time, tcol, key, size) -- one row of the recast list
    row('item'); M.left(name, size, col); M.right(time, size, tcol, key);
end
function M.rule(col) row('rule').col = col; end

-- texts ---------------------------------------------------------------------
local cache, order, live = {}, {}, {};
local frame, built, cfg = 0, 0, nil;
-- c: { gdi = lib or nil, font = family, px = function (size) -> gdifonts height }
local failed = false; -- gdifonts can't make a text: ImGui's font
function M.set(c) cfg = c; if (failed) then c.gdi = nil; end end

local function release(o)
    local g = o.g;
    if (g ~= nil and g.texture ~= nil) then
        local t = g.texture;
        g.texture = nil;
        ffi.gc(t, nil);
        t:Release();
    end
    o.id = nil;
end
function M.release()
    for i = 1, #order do release(order[i]); end
    cache, order, live = {}, {}, {};
    M.stop();
end

local function make(o)
    local ok, tex, r = pcall(o.g.get_texture, o.g);
    if (not ok or tex == nil) then o.w, o.h, o.id = 0, 0, nil; return; end -- (a text that can't be drawn takes no room)
    o.id, o.w, o.h, o.u, o.v = tonumber(ffi.cast('uint32_t', tex)), r.right, r.bottom, 1, 1;
    -- the texture can be larger than its text
    local okd, desc = pcall(function () local e, d = tex:GetLevelDesc(0); return (e == 0) and d or nil; end);
    if (okd and desc ~= nil and desc.Width > 0 and desc.Height > 0) then o.u, o.v = r.right / desc.Width, r.bottom / desc.Height; end
end

local function text_of(text, size)
    if (cfg.gdi == nil) then
        local w, h = imgui.CalcTextSize(text);
        return { text = text, w = w, h = h, px = h, seen = frame };
    end
    local px = cfg.px(size);
    local key = px .. cfg.font .. '\0' .. text;
    local o = cache[key];
    if (o == nil) then
        if (built >= BUILD) then return nil; end
        built = built + 1;
        if (#order >= KEEP) then -- the one unused longest; never one drawn this frame or the last
            local best = nil;
            for i = 1, #order do
                if (order[i].seen < frame - 1 and (best == nil or order[i].seen < best.seen)) then best = order[i]; end
            end
            if (best ~= nil) then
                cache[best.key] = nil;
                release(best);
                o = best;
                o.g.is_dirty = true;
                o.g:set_text(text); o.g:set_font_height(px); o.g:set_font_family(cfg.font);
            end
        end
        if (o == nil) then
            local gdi = cfg.gdi;
            local ok, g = pcall(gdi.create_object, gdi, { font_alignment = gdi.Alignment.Left, font_color = 0xFFFFFFFF,
                font_family = cfg.font, font_flags = gdi.FontFlags.Bold, font_height = px,
                outline_color = 0xFF000000, outline_width = 2, text = text }, true);
            if (not ok or g == nil) then failed, cfg.gdi = true, nil; return text_of(text, size); end
            o = { g = g };
            order[#order + 1] = o;
        end
        o.key, o.px, o.seen = key, px, frame;
        cache[key] = o;
        make(o);
    end
    o.seen = frame;
    return o;
end

-- drawing -------------------------------------------------------------------
local A, B, U0, U1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local function abgr(c) -- the list's ARGB -> ImGui's
    local a, rgb = floor(c / 0x1000000), c % 0x1000000;
    local r, g, b = floor(rgb / 0x10000), floor(rgb / 0x100) % 0x100, rgb % 0x100;
    return a * 0x1000000 + b * 0x10000 + g * 0x100 + r;
end
local out, last = { n = 0, t = {}, r = {}, nr = 0 }, { n = 0, t = {}, r = {}, nr = 0, on = -9 };
local function put(o, x, cy, col)
    local n = out.n + 1;
    out.n = n;
    local t = out.t[n];
    if (t == nil) then t = {}; out.t[n] = t; end
    -- the list's own centring (party.lua place(): room under the glyphs in gdifonts' textures)
    t.o, t.x, t.col = o, floor(x), abgr(col);
    t.y = floor((o.g ~= nil) and (cy - o.h / 2 + 0.6 * o.px) or (cy - o.h / 2));
end
local function line(x1, y, x2, h, col)
    local n = out.nr + 1;
    out.nr = n;
    local t = out.r[n];
    if (t == nil) then t = {}; out.r[n] = t; end
    t[1], t[2], t[3], t[4], t[5] = floor(x1), floor(y), floor(x2), h, abgr(col);
end

local function paint(d)
    local dl = imgui.GetForegroundDrawList();
    local round = (theme.panel_fx.cmd ~= false) and theme.panel_round or 4;
    round = min(round * max(1, theme.ui_scale), d.h / 2);
    A[1], A[2], B[1], B[2] = d.x, d.y, d.x + d.w, d.y + d.h;
    DL.AddRectFilled(dl, A, B, d.bg, round);
    local bw = theme.panel_border_w or 1;
    local e = (bw - 1) / 2; -- (AddRect itself steps half a pixel in: a 1 px frame stays sharp)
    A[1], A[2], B[1], B[2] = d.x + e, d.y + e, d.x + d.w - e, d.y + d.h - e;
    if (d.bd ~= nil) then DL.AddRect(dl, A, B, d.bd, round, 0, bw); end
    for i = 1, d.nr do
        local t = d.r[i];
        A[1], A[2], B[1], B[2] = d.x + t[1], d.y + t[2], d.x + t[3], d.y + t[2] + t[4];
        DL.AddRectFilled(dl, A, B, t[5]);
    end
    for i = 1, d.n do
        local t = d.t[i];
        local o = t.o;
        A[1], A[2] = d.x + t.x, d.y + t.y;
        if (o.id ~= nil) then
            o.seen = frame;
            B[1], B[2], U1[1], U1[2] = A[1] + o.w, A[2] + o.h, o.u, o.v;
            DL.AddImage(dl, o.id, A, B, U0, U1, t.col);
        elseif (o.g == nil) then
            B[1], B[2] = A[1] + 1, A[2] + 1;
            DL.AddText(dl, B, 0xFF000000, o.text);
            DL.AddText(dl, A, t.col, o.text);
        end
    end
end

-- placing -------------------------------------------------------------------
-- hits: the members' rows drawn now (F of party.lua: HX HY HW HH, nHit), icons: BX BY BS BM, nBuf.
local spot = { x = nil, side = nil }; -- the list the box was last beside, and where
local function cover(F, x, y, w, h, icons) -- how much of members' rows (far worse) and buff icons the box would cover
    local c = 0;
    for i = 1, F.nHit do
        local a = min(x + w, F.HX[i] + F.HW[i]) - max(x, F.HX[i]);
        local b = min(y + h, F.HY[i] + F.HH[i]) - max(y, F.HY[i]);
        if (a > 0 and b > 0) then c = c + 1000 * a * b; end
    end
    if (icons) then
        for i = 1, F.nBuf do
            local bs = F.BS[i];
            local a, b = min(x + w, F.BX[i] + bs) - max(x, F.BX[i]), min(y + h, F.BY[i] + bs) - max(y, F.BY[i]);
            if (a > 0 and b > 0) then c = c + a * b; end
        end
    end
    return c;
end
local cx, cy = {}, {};
-- i: the hovered row in F's hits (nil: the icon's own row isn't known); b: the hovered icon, or nil
local function place(F, i, b, w, h, s)
    local ds = imgui.GetIO().DisplaySize;
    local sw, sh = ds.x, ds.y;
    local gap = floor(9 * s + 0.5);
    -- this list's own edges, its edges with its buff icons, and everything's
    local x1, x2, i1, i2, a1, a2 = 1e9, -1e9, 1e9, -1e9, 1e9, -1e9;
    local hx = (i ~= nil) and F.HX[i] or nil;
    for k = 1, F.nHit do
        local l, r = F.HX[k], F.HX[k] + F.HW[k];
        if (hx == nil or (l == hx and F.HW[k] == F.HW[i])) then x1, x2 = min(x1, l), max(x2, r); end
        a1, a2 = min(a1, l), max(a2, r);
    end
    local jl = x1; -- a wide font's job names reach out left of the rows
    for k = 0, 17 do
        local R = F.rows[k];
        for t = 1, (R ~= nil) and #R.list or 0 do
            local o = R.list[t];
            if (o.on and o.x < jl and o.x > x1 - 80 * s) then jl = o.x; end
        end
    end
    for k = 1, F.nBuf do i1, i2 = min(i1, F.BX[k]), max(i2, F.BX[k] + F.BS[k]); end
    a1, a2 = min(a1, i1, jl), max(a2, i2);
    i1, i2 = min(i1, jl), max(i2, x2);
    local y = (i ~= nil) and (F.HY[i] - floor(s + 0.5)) or F.BY[b];
    local lft = (x1 + x2) / 2 > sw / 2; -- the list is on the right: its left side first
    local n = 0;
    local ix, bs = (b ~= nil) and F.BX[b] or 0, (b ~= nil) and F.BS[b] or 0;
    if (b ~= nil and (ix < x1 or ix >= x2)) then -- icons beside the list: past the end of that member's, else under or over it
        local e1, e2, iy = ix, ix + bs, F.BY[b];
        for k = 1, F.nBuf do
            if (F.BM[k] == F.BM[b]) then e1, e2 = min(e1, F.BX[k]), max(e2, F.BX[k] + bs); end
        end
        local x = (ix < x1) and min(ix, jl - gap - w) or ix;
        cx[1], cy[1] = (ix < x1) and (e1 - gap - w) or (e2 + gap), iy + (bs - h) / 2;
        cx[2], cy[2], cx[3], cy[3], n = x, iy + bs + 3, x, iy - h - 3, 3;
        y = iy;
    end
    for k = 0, 2 do
        local l = ((k == 0) and jl or (k == 1) and i1 or a1) - gap - w;
        local r = ((k == 0) and x2 or (k == 1) and i2 or a2) + gap;
        cx[n + 1], cx[n + 2] = lft and l or r, lft and r or l;
        cy[n + 1], cy[n + 2] = y, y;
        n = n + 2;
    end
    local near = (b ~= nil) and (n - 6) or 0; -- under / over an icon: only the rows count
    local best, bx, by, bk = nil, 0, 0, nil;
    for t = 0, n do
        local k = t;
        if (t == 0) then k = (b == nil and spot.x == x1) and spot.side or nil; end -- the side it is on now, while it still fits
        if (k ~= nil and k <= n) then
            local x = max(2, min(floor(cx[k]), sw - w - 2));
            local yy = max(2, min(floor(cy[k]), sh - h - 2));
            local c = cover(F, x, yy, w, h, b == nil or t == 1 or t > near);
            if (best == nil or c < best) then best, bx, by, bk = c, x, yy, k; end
            if (c == 0) then break; end
        end
    end
    if (b == nil) then spot.x, spot.side = x1, bk; end
    return bx, by;
end

-- Lays the box out, places it and draws it. key: what it is about (a member, an icon); its time column only grows
-- while that stays the same, so 10s -> 9s moves nothing.
local grow = { key = nil, t = 0 };
function M.stop() last.on, spot.x, spot.side, grow.key = -9, nil, nil, nil; end
function M.tick() frame, built = frame + 1, 0; end -- once a frame, before any box
local function repeat_last()
    if (last.on == frame - 1) then last.on = frame; paint(last); end
end
function M.show(F, i, b, key)
    local s, rows = box.s, box.rows;
    local ready = true;
    for n = 1, box.n do -- every text, or the last box once more
        local r = rows[n];
        for side = 1, 2 do
            local list, m = (side == 1) and r.l or r.r, (side == 1) and r.nl or r.nr;
            for k = 1, m do
                local t = list[k];
                local o = text_of(t.text, t.size);
                if (t.key ~= nil) then
                    if (o ~= nil) then live[t.key] = o; else
                        o = live[t.key];
                        if (o ~= nil and o.seen >= frame - 1 and o.id ~= nil) then o.seen = frame; else o = nil; end
                    end
                end
                t.o = o;
                if (o == nil) then ready = false; end
            end
        end
    end
    if (not ready) then repeat_last(); return; end
    if (grow.key ~= key) then
        grow.key, grow.t = key, 0;
        for k, o in pairs(live) do if (o.seen < frame) then live[k] = nil; end end
    end

    -- sizes: a text line is as tall as its largest text, a little apart
    local pad, py, gap = floor(9 * s + 0.5), floor(6 * s + 0.5), floor(14 * s + 0.5);
    local w, nw, items, ih = 0, 0, 0, 0;
    for n = 1, box.n do
        local r = rows[n];
        local a, c, hh = 0, 0, 0;
        for k = 1, r.nl do a, hh = a + r.l[k].o.w, max(hh, r.l[k].o.px); end
        for k = 1, r.nr do c, hh = c + r.r[k].o.w, max(hh, r.r[k].o.px); end
        r.wr, r.h = c, (r.kind == 'rule') and floor(7 * s + 0.5) or floor(hh * 1.25 + 0.5);
        if (r.kind == 'item') then
            items, nw, grow.t, ih = items + 1, max(nw, a), max(grow.t, c), max(ih, r.h);
        else w = max(w, a + ((c > 0) and (gap + c) or 0)); end
    end
    local colw, per, cols = nw + gap + grow.t, items, 1;
    if (items > 0) then
        local most = max(6, floor(imgui.GetIO().DisplaySize.y * 0.55 / ih));
        cols = math.ceil(items / most);
        per = math.ceil(items / cols);
        w = max(w, colw * cols + 2 * gap * (cols - 1));
        colw = (w - 2 * gap * (cols - 1)) / cols;
    end

    out.n, out.nr = 0, 0;
    local y, it, top = py, 0, 0;
    for n = 1, box.n do
        local r = rows[n];
        if (r.kind == 'rule') then
            line(pad, y + r.h / 2, pad + w, max(1, floor(s + 0.5)), r.col);
            y = y + r.h;
        elseif (r.kind == 'item') then
            if (it == 0) then top = y; end
            local x = pad + floor(it / per) * (colw + 2 * gap);
            local yc = top + (it % per + 0.5) * ih;
            put(r.l[1].o, x, yc, r.l[1].col);
            put(r.r[1].o, x + colw - r.r[1].o.w, yc, r.r[1].col);
            it = it + 1;
            y = top + min(it, per) * ih;
        else
            local x = pad;
            for k = 1, r.nl do put(r.l[k].o, x, y + r.h / 2, r.l[k].col); x = x + r.l[k].o.w; end
            x = pad + w - r.wr;
            for k = 1, r.nr do put(r.r[k].o, x, y + r.h / 2, r.r[k].col); x = x + r.r[k].o.w; end
            y = y + r.h;
        end
    end

    out.w, out.h = floor(w + 2 * pad + 0.5), floor(y + py + 0.5);
    local okL, ML = pcall(require, 'modules/menulook');
    local bg = okL and ML.bg() or theme.u32(14, 12, 6, 204);
    if (box.solid) then
        local a = floor(bg / 0x1000000);
        bg = bg % 0x1000000 + min(230, a * 2) * 0x1000000;
    end
    out.bg = bg;
    out.bd = theme.menu_border or (box.solid and theme.u32(77, 191, 204, 255)) or nil; -- (always framed: dev 12-18)
    out.x, out.y = place(F, i, b, out.w, out.h, s);
    out.on = frame;
    paint(out);
    out, last = last, out;
end

return M;
