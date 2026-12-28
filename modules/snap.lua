--[[
* MeebUI: windows snap together while dragged, and one switch unlocks every MeebUI window (Move windows).
*
* Each part notes its rect every frame it draws; a window being dragged snaps its rect's edges to the edges of the
* others near it and to the screen's edges, within SNAP px, with a guide line where it snapped. Shift held: no snap.
* Only MeebUI's own windows, and MeebSwap's gear grid: Ashita's ImGui (one GuiManager for every addon, libs/imgui.lua)
* has no call that reads another window's position, so MeebSwap writes the grid's to a file (meebswap.lua M.grid).
*
*   before Begin ..... S.pre(id)                    sets the window's place while it is dragged (after the part's own
*                                                   SetNextWindowPos, so it wins)
*   after Begin ...... S.post(id, movable, group,   notes the part's rect (default: this window's) and starts a drag
*                      x, y, w, h)                  on a click in the window; group: rects that move with it, not
*                                                   snapped to (the target bar's stacked panels, the party lists)
*   S.note(id, group, x, y, w, h) ................. a rect only (parts not drawn as an ImGui window)
*   S.spot(x, y) .................................. a meeb menu, in place of its SetNextWindowPos just before S.pre: where
*                                                   it wants to be. Drawn at the nearest clear place while something it must
*                                                   not cover is there (modules/room.lua)
*   S.all ............................................ Move windows on: modules treat their lock as off
*
* The drag follows the mouse itself (offset kept from the click), so the window shows where it will land; ImGui's own
* move is overridden each frame by the SetNextWindowPos here.
*
* Attached: a window let go flush against another's edge (above, below, left or right of it, overlapping it along that
* edge) stays on that edge: each frame it is placed from the other's rect as drawn, so it moves when the other grows
* (the target bar's skillchain or sub-target panels) or is moved. A group (the target bar's stack) counts as one rect,
* the box round its panels. Dragged off the edge: detached. Saved in the bar settings (snap_links: id -> link). Only
* windows drawn from their own window's place can be attached (S.pre(id, true)); the target bar and the party lists,
* drawn from their saved place, are only attached to. Along the edge it keeps its place from the other's start (left or
* top), or from its end for a window that grows that way (S.pre(id, true, up, left)): a list that grows upward beside
* another keeps its bottom level with the other's. Move windows on: a green line marks each attached edge.
]]--

require('common');
local imgui = require('imgui');
local bit = require('bit');
local chat = require('chat');
local settings = require('settings');
local theme = require('modules/theme');
local room = require('modules/room');

local S = { all = false };
local DL = theme.DL;
local floor, abs = math.floor, math.abs;

local rects = { };      -- id -> { x, y, w, h, at = os.clock(), g = group, dx, dy (its window - the rect) }
local boxes = { };      -- group -> { x, y, w, h }: the box round its members' rects (last seen)
local follow = { };     -- id -> { up, left }: may be attached (S.pre(id, true, up, left)); grows upward / leftward
local cfg = nil;        -- the bar settings (S.set_cfg): cfg.snap_links
local drag = nil;       -- { id, ox, oy (mouse - part), dx, dy (window - part), w, h, g, x, y (snapped part) }
local STALE = 0.3;      -- a rect not noted for this long is gone (part hidden)
-- Pinned: a window attached under one of these groups stays put and the group sits on it, its bottom edge on the
-- window's top (S.pin, called by the group's own module, moves it). The target bar grows and shrinks upward, so a
-- hotbar under it never moves. While that window is hidden, the group drops into its place (S.pin).
-- (dev 12-22: each detached target bar panel too, 'bar_<k>': a detached self bar sits on its hotbar and drops into its
-- room when the hotbar hides, as the target bar did while the self bar was stacked on it)
local PIN = setmetatable({ bar = true }, { __index = function (_, g)
    return type(g) == 'string' and g:sub(1, 4) == 'bar_';
end });
local pin_check = { };  -- group -> true: just let go after a drag (still on its window? close to one?)
local V1, V2 = { 0, 0 }, { 0, 0 };

local function note(id, g, x, y, w, h)
    if (x == nil or w == nil or w <= 0 or h == nil or h <= 0) then return; end
    local r = rects[id];
    if (r == nil) then r = { dx = 0, dy = 0 }; rects[id] = r; end
    if (r.hard ~= false and (r.x ~= x or r.y ~= y or r.w ~= w or r.h ~= h)) then room.touched(id, r); end
    r.x, r.y, r.w, r.h, r.g, r.at = x, y, w, h, g, os.clock();
end
S.note = note;

function S.set_cfg(t) cfg = t; room.set_cfg(t); end

-- Ground rings stay out of every MeebUI window (ring.lua LATE): snap parts (rects) and other windows (S.cover, after
-- their Begin: settings, AAEV), noted within STALE.
local covers = { };     -- id -> { x, y, w, h, at }: not snap parts (nothing snaps to them)
room.bind(rects, covers);
function S.cover(id)
    local x, y = imgui.GetWindowPos();
    local w, h = imgui.GetWindowSize();
    local r = covers[id];
    if (r == nil) then r = { }; covers[id] = r; end
    r.x, r.y, r.w, r.h, r.at = x, y, w, h, os.clock();
end
-- What is drawn on the foreground list (over every window) stays out of the settings window: S.behind(dl, x1, y1, x2, y2)
-- before drawing it, S.behind_end(dl) after. The part beside the settings still shows; false: nothing of it would.
local BA, BB, clipped = { 0, 0 }, { 0, 0 }, false;
function S.behind(dl, x1, y1, x2, y2)
    clipped = false;
    local c = covers['gui'];
    if (c == nil or os.clock() - c.at > STALE or x1 >= c.x + c.w or x2 <= c.x or y1 >= c.y + c.h or y2 <= c.y) then return true; end
    local w, h = x2 - x1, y2 - y1;
    local l, r, t, b = (c.x - x1) * h, (x2 - c.x - c.w) * h, (c.y - y1) * w, (y2 - c.y - c.h) * w;
    local m = math.max(l, r, t, b);   -- the biggest strip left clear of it
    if (m <= 0 or not (DL.PushClipRect and DL.PopClipRect)) then return false; end
    BA[1], BA[2], BB[1], BB[2] = x1, y1, x2, y2;
    if (m == l) then BB[1] = c.x; elseif (m == r) then BA[1] = c.x + c.w; elseif (m == t) then BB[2] = c.y; else BA[2] = c.y + c.h; end
    DL.PushClipRect(dl, BA, BB, true);
    clipped = true;
    return true;
end
function S.behind_end(dl) if (clipped) then DL.PopClipRect(dl); clipped = false; end end
-- Move windows' sample boxes with no saved place (meeb Choices / Yes-No, dev 12-24: the Choose sample covered the Confirm
-- one, both over the settings window): the free spot nearest x, y, on a grid of the box's own size, clear of the
-- settings window (cover 'gui') and of the windows named in avoid (ids). Size: the box's last rect, else w, h.
-- None free: x, y as given. A saved place never comes here.
local CAND = nil;
function S.sample_spot(id, x, y, w, h, avoid)
    local r = rects[id];
    if (r ~= nil and r.w ~= nil and r.w > 0) then w, h = r.w, r.h; end
    local ds = imgui.GetIO().DisplaySize;
    if (ds == nil or ds.x <= 0 or ds.y <= 0) then return x, y; end
    local now, g = os.clock(), 8;
    local boxes = { };
    local c = covers['gui'];
    if (c ~= nil and now - c.at <= STALE) then boxes[#boxes + 1] = c; end
    for _, a in ipairs(avoid or { }) do
        local o = rects[a];
        if (o ~= nil and now - o.at <= STALE) then boxes[#boxes + 1] = o; end
    end
    if (#boxes == 0) then return x, y; end
    if (CAND == nil) then
        CAND = { };
        for i = -6, 6 do for j = -6, 6 do CAND[#CAND + 1] = { i, j, i * i + j * j }; end end
        table.sort(CAND, function (a, b) return a[3] < b[3]; end);
    end
    for _, k in ipairs(CAND) do
        local cx, cy = x + k[1] * (w + g), y + k[2] * (h + g);
        if (cx >= 0 and cy >= 0 and cx + w <= ds.x and cy + h <= ds.y) then
            local hit = false;
            for _, b in ipairs(boxes) do
                if (cx < b.x + b.w + g and b.x < cx + w + g and cy < b.y + b.h + g and b.y < cy + h + g) then hit = true; break; end
            end
            if (not hit) then return floor(cx), floor(cy); end
        end
    end
    return x, y;
end
-- out[4k+1..4k+4] = x, y, w, h as fractions of the screen; returns k (0 when the screen size is unknown).
-- ids (optional, /meebui ring cuts): ids[k] = that window's id.
function S.cuts(out, ids)
    local d = imgui.GetIO().DisplaySize;
    local dw, dh = d.x, d.y;
    if (dw == nil or dh == nil or dw <= 0 or dh <= 0) then return 0; end
    local now, n = os.clock(), 0;
    for pass = 1, 2 do
        for id, r in pairs((pass == 1) and rects or covers) do
            if (r.at ~= nil and now - r.at <= STALE and r.w ~= nil and r.w > 0 and r.h > 0) then
                local i = n * 4;
                out[i + 1], out[i + 2], out[i + 3], out[i + 4] = r.x / dw, r.y / dh, r.w / dw, r.h / dh;
                n = n + 1;
                if (ids ~= nil) then ids[n] = id; end
            end
        end
    end
    return n;
end
-- Lock all (Settings > Home; bar cfg lock_all): every window stays put whatever its own lock says, until Move windows
-- (which still unlocks them all) or it is unticked. Each window's own lock is left as it was.
-- A meeb menu: in front of the other ImGui windows, chat panels included (dev 12-15: meebChat drawn over meeb
-- Commands; focusing it only when it opened was not enough in game). Call before its Begin: asks for focus each frame
-- front_ok allows, as the MeebSwap grid does. The menus have NoNav, so ImGui takes no keys from the game for it.
function S.raise(id)
    -- Move windows with the settings open: what shows is a sample, and stays behind them (dev 12-27: Choose and Confirm over
    -- Copy settings)
    if (S.all and covers.gui ~= nil and os.clock() - covers.gui.at <= STALE) then return; end
    if (S.front_ok()) then imgui.SetNextWindowFocus(); end
end
function S.held() return cfg ~= nil and cfg.lock_all == true and not S.all; end
function S.lock_all(on) if (cfg ~= nil) then cfg.lock_all = (on == true); settings.save('bar'); end end   -- (W.lock_all_box)
local function links()
    if (cfg == nil) then return nil; end
    if (type(cfg.snap_links) ~= 'table') then cfg.snap_links = { }; end
    return cfg.snap_links;
end

-- a key's rect: a group's box round its members seen in the last STALE s (else its last box), or one id's last rect
local function rect_of(key, now)
    local r = rects[key];
    if (r ~= nil and r.g == nil) then return r; end
    local x1, y1, x2, y2 = nil, nil, nil, nil;
    for _, m in pairs(rects) do
        if (m.g == key and now - m.at <= STALE) then
            if (x1 == nil) then x1, y1, x2, y2 = m.x, m.y, m.x + m.w, m.y + m.h;
            else
                if (m.x < x1) then x1 = m.x; end
                if (m.y < y1) then y1 = m.y; end
                if (m.x + m.w > x2) then x2 = m.x + m.w; end
                if (m.y + m.h > y2) then y2 = m.y + m.h; end
            end
        end
    end
    local b = boxes[key];
    if (x1 ~= nil) then
        if (b == nil) then b = { }; boxes[key] = b; end
        b.x, b.y, b.w, b.h = x1, y1, x2 - x1, y2 - y1;
    end
    return b;
end

-- Is another part's window under this rect? (skip: an id left out; not_chat: meebChat's windows left out.) modules/hbpal.lua
-- looks for room beside a hotbar.
function S.taken(x, y, w, h, skip, not_chat)
    local now = os.clock();
    for id, r in pairs(rects) do
        if (id ~= skip and now - r.at <= STALE and x < r.x + r.w and r.x < x + w and y < r.y + r.h and r.y < y + h
            and not (not_chat and type(id) == 'string' and id:sub(1, 8) == 'goomchat')) then
            return true;
        end
    end
    return false;
end

-- what can be snapped to: each group as its box, each other rect alone (seen in the last STALE s)
local TK, TR = { }, { };
local function targets(self, g, now)
    local n = 0;
    local seen = { };
    for id, r in pairs(rects) do
        local key = r.g or id;
        if (id ~= self and (g == nil or r.g ~= g) and now - r.at <= STALE and not seen[key]) then
            seen[key] = true;
            local b = (r.g ~= nil) and rect_of(key, now) or r;
            if (b ~= nil) then n = n + 1; TK[n], TR[n] = key, b; end
        end
    end
    return n;
end

-- best move on one axis: a (start), b (end) against the candidates C (K: their target's key, false for the screen;
-- E: 's' / 'e' its start / end edge; G: a group's box). An edge that would attach (my start on its end, my end on its
-- start, overlapping along it: ov[k]) wins over one that only lines up, and a group's outer edge over a lone rect's,
-- within lim (lim_s for the screen's edges). Returns the move, the line's place, and the key and side it attaches by.
local function best(a, b, C, K, E, G, n, lim, lim_s, ov, s1, s2)
    local d, at, key, side, score = nil, nil, nil, nil, nil;
    for i = 1, n do
        local c, k = C[i], K[i];
        local l = (k == false) and lim_s or lim;
        for pass = 1, 2 do
            local e = c - ((pass == 1) and a or b);
            if (abs(e) <= l) then
                local sd = nil;   -- start on their end: after it (below / right); end on their start: before it
                if (k and ov[k]) then
                    if (pass == 1 and E[i] == 'e') then sd = s2; elseif (pass == 2 and E[i] == 's') then sd = s1; end
                end
                local sc = abs(e) - (sd and lim or 0) - ((sd and G[i]) and lim * 0.5 or 0);
                if (score == nil or sc < score) then d, at, key, side, score = e, c, sd and k or nil, sd, sc; end
            end
        end
    end
    return d, at, key, side;
end

local CX, CY, KX, KY, EX, EY, GX, GY, OVX, OVY = { }, { }, { }, { }, { }, { }, { }, { }, { }, { };
-- the part's rect (x, y, w, h) moved to the nearest edges; returns x, y, the guide lines' positions (or nil) and the
-- edge it would attach to if let go now (key, side; nil: none)
S.RANGE = { };   -- id -> snap range in px (before scaling) for that window being dragged; default 14
local function solve(x, y, w, h)
    local lim = theme.px(S.RANGE[drag.id] or 14);
    local lim_s = theme.px(24); -- the screen's edges: easier to reach
    local near = theme.px(64);  -- another rect counts for an axis when it is this close on the other axis
    local now = os.clock();
    local nx, ny = 0, 0;
    local d = imgui.GetIO().DisplaySize;
    if (d ~= nil and d.x ~= nil and d.x > 0) then
        nx, ny = 2, 2;
        CX[1], CX[2], CY[1], CY[2] = 0, d.x, 0, d.y;
        KX[1], KX[2], KY[1], KY[2] = false, false, false, false;
        EX[1], EX[2], EY[1], EY[2] = 's', 'e', 's', 'e';
    end
    for k in pairs(OVX) do OVX[k] = nil; end
    for k in pairs(OVY) do OVY[k] = nil; end
    for i = 1, targets(drag.id, drag.g, now) do
        local r, k = TR[i], TK[i];
        local g = (rects[k] == nil or rects[k].g ~= nil);   -- a group's box (its key is no lone rect)
        -- vertical gap / overlap: x edges count when the rects are near each other up and down, and so on
        local gy = math.max(r.y - (y + h), y - (r.y + r.h));
        local gx = math.max(r.x - (x + w), x - (r.x + r.w));
        if (gy <= near) then
            CX[nx + 1], CX[nx + 2], KX[nx + 1], KX[nx + 2], EX[nx + 1], EX[nx + 2] = r.x, r.x + r.w, k, k, 's', 'e';
            GX[nx + 1], GX[nx + 2] = g, g;
            nx = nx + 2;
        end
        if (gx <= near) then
            CY[ny + 1], CY[ny + 2], KY[ny + 1], KY[ny + 2], EY[ny + 1], EY[ny + 2] = r.y, r.y + r.h, k, k, 's', 'e';
            GY[ny + 1], GY[ny + 2] = g, g;
            ny = ny + 2;
        end
        if (x < r.x + r.w and x + w > r.x) then OVY[k] = true; end   -- overlap along its top / bottom edge
        if (y < r.y + r.h and y + h > r.y) then OVX[k] = true; end   -- along its sides
    end
    local dx, ax, kx, sx = best(x, x + w, CX, KX, EX, GX, nx, lim, lim_s, OVX, 'left', 'right');
    local dy, ay, ky, sy = best(y, y + h, CY, KY, EY, GY, ny, lim, lim_s, OVY, 'above', 'below');
    if (ky ~= nil) then return x + (dx or 0), y + (dy or 0), ax, ay, ky, sy; end  -- a top / bottom edge before a side
    return x + (dx or 0), y + (dy or 0), ax, ay, kx, sx;
end

local function guides(x, y, w, h, ax, ay)
    local dl = imgui.GetForegroundDrawList();
    local now = os.clock();
    local dim = theme.u32(255, 255, 255, 60);
    for i = 1, targets(drag.id, drag.g, now) do   -- what it can snap to
        local r = TR[i];
        V1[1], V1[2], V2[1], V2[2] = r.x, r.y, r.x + r.w, r.y + r.h;
        DL.AddRect(dl, V1, V2, dim, 0, 0, 1);
    end
    local col = theme.u32(255, 210, 60, 230);
    local d = imgui.GetIO().DisplaySize;
    if (ax ~= nil) then
        V1[1], V1[2], V2[1], V2[2] = ax, 0, ax, (d and d.y) or (y + h);
        DL.AddLine(dl, V1, V2, col, 1.5);
    end
    if (ay ~= nil) then
        V1[1], V1[2], V2[1], V2[2] = 0, ay, (d and d.x) or (x + w), ay;
        DL.AddLine(dl, V1, V2, col, 1.5);
    end
end

-- key's chain of links reaches id (or id's group): attaching id to key would go round in a circle
local function loops(id, g, key, L)
    for _ = 1, 16 do
        if (key == id or (g ~= nil and key == g)) then return true; end
        local l = rawget(L, key);
        if (type(l) ~= 'table') then return false; end
        key = l.to;
    end
    return true;
end

-- on release: attach to the edge it was let go flush against (overlapping along it), or detach
local function settle(d)
    local L = links();
    if (L == nil or not follow[d.id] or d.x == nil) then return; end   -- (a click with no move changes nothing)
    local old = rawget(L, d.id);
    local x, y, w, h = d.x, d.y, d.w, d.h;
    local link = nil;
    local lo = (d.lk ~= nil and not imgui.GetIO().KeyShift) and rect_of(d.lk, os.clock()) or nil;
    if (lo ~= nil and not loops(d.id, d.g, d.lk, L)) then
        -- the edge it was snapped to when let go (green line while dragging): attach there
        local vert = (d.ls == 'above' or d.ls == 'below');
        link = { to = d.lk, side = d.ls, d = vert and (x - lo.x) or (y - lo.y),
            e = vert and ((x + w) - (lo.x + lo.w)) or ((y + h) - (lo.y + lo.h)) };
    elseif (not imgui.GetIO().KeyShift) then
        local now = os.clock();
        for i = 1, targets(d.id, d.g, now) do
            local o = TR[i];
            local ox = x < o.x + o.w and x + w > o.x;    -- overlap along a top / bottom edge
            local oy = y < o.y + o.h and y + h > o.y;    -- along a side
            local side = nil;
            if (ox and abs(y + h - o.y) <= 1) then side = 'above';
            elseif (ox and abs(y - (o.y + o.h)) <= 1) then side = 'below';
            elseif (oy and abs(x + w - o.x) <= 1) then side = 'left';
            elseif (oy and abs(x - (o.x + o.w)) <= 1) then side = 'right'; end
            if (side ~= nil and not loops(d.id, d.g, TK[i], L)) then
                local vert = (side == 'above' or side == 'below');
                -- d: from the other's start edge, e: from its end edge (a window that grows up / left keeps e)
                link = { to = TK[i], side = side, d = vert and (x - o.x) or (y - o.y),
                    e = vert and ((x + w) - (o.x + o.w)) or ((y + h) - (o.y + o.h)) };
                if (vert) then break; end   -- a top / bottom edge before a side
            end
        end
    end
    if (link == nil and old == nil) then return; end
    L[d.id] = link;
    pcall(settings.save, 'bar');
end

-- Move windows on: a green line along the edge an attached window shares with what it is attached to
local function mark(x, y, w, h, o)
    local dl = imgui.GetForegroundDrawList();
    local col = theme.u32(90, 220, 120, 230);
    local x1, x2 = math.max(x, o.x), math.min(x + w, o.x + o.w);
    local y1, y2 = math.max(y, o.y), math.min(y + h, o.y + o.h);
    if (x2 - x1 >= 2) then          -- above / below: the shared top / bottom edge
        local ey = (abs(y + h - o.y) <= 1) and o.y or (o.y + o.h);
        V1[1], V1[2], V2[1], V2[2] = x1, ey, x2, ey;
    elseif (y2 - y1 >= 2) then      -- beside: the shared side
        local ex = (abs(x + w - o.x) <= 1) and o.x or (o.x + o.w);
        V1[1], V1[2], V2[1], V2[2] = ex, y1, ex, y2;
    else return; end
    DL.AddLine(dl, V1, V2, col, 3);
end

-- A window that takes the width of what it is attached to, on that window's top or bottom edge (the meeb action bar, dev
-- 12-27: "match self bar"): that width, or nil (not attached so, or to something too narrow to read a cast in). The
-- last one seen is kept, so it doesn't change size while the other is hidden for a moment.
local EDGE_MIN, edge_w = 140, {};
function S.edge_width(id)
    if (id ~= 'actbar') then return nil; end
    if (drag ~= nil and drag.id == id) then return edge_w.w; end   -- being dragged: the size it was picked up at
    local L = links();
    local l = L and rawget(L, id);
    if (type(l) ~= 'table' or (l.side ~= 'above' and l.side ~= 'below')) then edge_w.w, edge_w.to = nil, nil; return nil; end
    if (edge_w.to ~= l.to) then edge_w.w, edge_w.to = nil, l.to; end
    local o = rect_of(l.to, os.clock());
    if (o ~= nil and o.w > 0) then edge_w.w = (o.w >= theme.px(EDGE_MIN)) and floor(o.w + 0.5) or nil; end
    return edge_w.w;
end

-- Hotbars hidden as idle (dev 12-27: the minimap and the gear grid on top of them stayed up in the air): a window on
-- their top edge slides down by what is gone, and back up when they show. Straight from the hidden bar's own place,
-- never kept: nothing saves it (S.lowered), Move windows shows every window at its normal place.
local gone = {};             -- a hotbar's id -> true while it is hidden so
local off, off_at, off_v = {}, {}, {};  -- window id -> how far down it is now, when that was worked out, px a second
function S.gone(id, v) if (id ~= nil) then gone[id] = v and true or nil; end end
-- the bottom of the hidden bars from this one down (bars stacked on each other)
local function floor_of(id)
    local r = rects[id];
    local b = r.y + r.h;
    for _ = 1, 10 do
        local more = false;
        for k in pairs(gone) do
            local q = rects[k];
            if (q ~= nil and q.y + q.h > b + 1 and abs(q.y - b) <= theme.px(14) and q.x < r.x + r.w and q.x + q.w > r.x) then
                b, more = q.y + q.h, true;
                break;
            end
        end
        if (not more) then break; end
    end
    return b;
end
local function slide(id, to)
    local c, now = off[id] or 0, os.clock();
    if (S.all) then c = 0;
    elseif (c ~= to) then
        off_v[id] = off_v[id] or abs(to - c) / 0.15;   -- the whole way in 0.15 s
        local step = off_v[id] * math.min(0.1, now - (off_at[id] or now));
        if (c < to) then c = math.min(to, c + step); else c = math.max(to, c - step); end
    end
    if (c == to) then off_v[id] = nil; end
    off[id], off_at[id] = (c ~= 0) and c or nil, now;
    return c;
end
-- down now, itself or through what it is attached to: where it is drawn is not its own place, so it must not be saved
function S.lowered(id)
    if (next(off) == nil) then return false; end
    local L = links();
    for _ = 1, 16 do
        if (off[id] ~= nil) then return true; end
        local l = L and rawget(L, id);
        if (type(l) ~= 'table') then return false; end
        id = l.to;
    end
    return false;
end
-- The strip on MeebSwap's gear grid (bar.lua M.grid_strip): its height over the grid and under it (0: none), so what
-- is attached to that edge keeps clear of it, and its rect, which moves with the grid.
local strip = { up = 0, down = 0, x = 0, y = 0, w = 0, h = 0 };
function S.strip(up, down, x, y, w, h) strip.up, strip.down, strip.x, strip.y, strip.w, strip.h = up, down, x or 0, y or 0, w or 0, h or 0; end
-- a window that slid down is at x, y (so the mouse there is on it, not on the hidden bar's place)
function S.lowered_at(x, y)
    if (next(off) == nil) then return false; end
    for id, r in pairs(rects) do
        if (x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h and S.lowered(id)) then return true; end
    end
    return x >= strip.x and y >= strip.y and x < strip.x + strip.w and y < strip.y + strip.h and S.lowered('gsgrid');
end

-- an attached window's rect from what it is attached to (nil: not attached, or nothing seen of it yet)
local function attached(id, r)
    local L = links();
    local l = L and rawget(L, id);
    if (type(l) ~= 'table') then return nil; end
    if (l.side == 'below' and PIN[l.to]) then return nil; end   -- pinned: the group moves, not this window
    local o = rect_of(l.to, os.clock());
    if (o == nil) then return nil; end
    local f = follow[id];
    local d, e = tonumber(l.d) or 0, tonumber(l.e);
    -- along the edge: kept from the other's start, or from its end for a window that grows that way (so a list that
    -- grows upward beside another keeps its bottom on the other's, and one that grows leftward keeps its right edge)
    if (l.side == 'above' or l.side == 'below') then
        local x = (f and f.left and e ~= nil) and (o.x + o.w + e - r.w) or (o.x + d);
        if (S.edge_width(id) ~= nil) then x = o.x; end   -- as wide as it: from its left edge
        if (l.side == 'below') then return x, o.y + o.h + ((l.to == 'gsgrid') and strip.down or 0) + ((id == 'gsgrid') and strip.up or 0), o; end
        return x, o.y - r.h - ((l.to == 'gsgrid') and strip.up or 0) - ((id == 'gsgrid') and strip.down or 0) + slide(id, gone[l.to] and (floor_of(l.to) - o.y) or 0), o;
    elseif (l.side == 'left' or l.side == 'right') then
        -- beside a pinned group (the target bar: it sits on its hotbar and grows upward, its top moving as panels come
        -- and go) a window keeps its bottom's distance from the group's bottom, so it stays put (dev 12-17: the gear
        -- grid beside the target bar, and the points box above the grid, jumped while a spell was hovered in meeb Magic
        -- and the bar's spell line opened above it)
        local y = (e ~= nil and ((f and f.up) or PIN[l.to])) and (o.y + o.h + e - r.h) or (o.y + d);
        return (l.side == 'left') and (o.x - r.w) or (o.x + o.w), y, o;
    end
    return nil;
end

-- before Begin: while this window is dragged, put it where its snapped part goes; attached (follow: it may be),
-- on the edge it is attached to. True when it set the place.
local SP, spot_x, spot_y = { 0, 0 }, nil, nil;
function S.spot(x, y)
    SP[1], SP[2] = x, y;
    imgui.SetNextWindowPos(SP, ImGuiCond_Always);
    spot_x, spot_y = x, y;
end
-- the same for a window that sets its own place only when it opens (Conquest, Map, Merits)
function S.home(x, y) spot_x, spot_y = x, y; end
local RP = { 0, 0 };
local away = {};   -- id -> true: drawn off its own place last frame
function S.pre(id, can_follow, up, left)
    local x, y = spot_x, spot_y;
    spot_x, spot_y = nil, nil;
    local res = S.pre_spot(id, can_follow, up, left);
    if (x == nil and not theme.menu_w) then return res; end   -- not a meeb menu
    if (S.all or not room.on() or (drag ~= nil and drag.id == id)) then
        pcall(room.hold, id);
        if (away[id]) then away[id] = nil; if (x ~= nil and not res) then RP[1], RP[2] = x, y; imgui.SetNextWindowPos(RP, ImGuiCond_Always); end end
        return res;
    end
    if (res) then x, y = V1[1], V1[2]; end   -- on the edge it is attached to
    local ok, nx, ny = pcall(room.pre, id, x, y);
    if (ok and nx ~= nil) then
        away[id] = true;
        RP[1], RP[2] = nx, ny;
        imgui.SetNextWindowPos(RP, ImGuiCond_Always);
    elseif (away[id]) then
        away[id] = nil;
        if (x ~= nil) then RP[1], RP[2] = x, y; imgui.SetNextWindowPos(RP, ImGuiCond_Always); end
    end
    return res;
end
-- drawn away from its own place now: a window that saves where it is drawn must not save that
function S.shifted(id) return away[id] == true; end
-- a clear place (px) for one of the game's own windows, which every MeebUI window would cover
function S.free(x, y, w, h) return room.free(x, y, w, h); end
function S.over_game(x, y, w, h) return room.over_game(x, y, w, h); end
function S.gen() return room.gen(); end   -- changes when a menu or chat window came, went or moved
function S.pre_spot(id, can_follow, up, left)
    if (can_follow) then
        local f = follow[id];
        if (f == nil) then f = { }; follow[id] = f; end
        f.up, f.left = up == true, left == true;
    end
    if (drag == nil or drag.id ~= id) then
        local r = rects[id];
        if (not can_follow or r == nil) then return false; end
        local x, y, o = attached(id, r);
        if (x == nil) then
            local l = S.all and links() and rawget(links(), id);
            if (type(l) == 'table' and l.side == 'below' and PIN[l.to]) then   -- pinned: the green line only
                o = rect_of(l.to, os.clock());
                if (o ~= nil) then mark(r.x, r.y, r.w, r.h, o); end
            end
            l = links() and rawget(links(), id);
            if (type(l) == 'table' and l.side == 'below' and PIN[l.to] and S.edge_width(id) ~= nil
                and not (drag ~= nil and drag.g == l.to)) then   -- as wide as the bar on top of it: in line with it
                o = rect_of(l.to, os.clock());
                if (o ~= nil) then
                    V1[1], V1[2] = floor(o.x + 0.5) + r.dx, r.y + r.dy;
                    imgui.SetNextWindowPos(V1, ImGuiCond_Always);
                    return true;
                end
            end
            return false;
        end
        x, y = floor(x + 0.5), floor(y + 0.5);
        -- kept on screen: attached above meebChat, meeb Equipment went off the top while the chat was expanded (dev
        -- 12-18); it overlaps the chat then, and goes back on its edge when the chat shrinks (the link stays)
        local ds = imgui.GetIO().DisplaySize;
        if (ds ~= nil and ds.x > 0 and ds.y > 0) then
            x = math.max(0, math.min(x, ds.x - r.w));
            y = math.max(0, math.min(y, ds.y - r.h));
        end
        if (S.all) then mark(x, y, r.w, r.h, o); end
        V1[1], V1[2] = x + r.dx, y + r.dy;
        imgui.SetNextWindowPos(V1, ImGuiCond_Always);
        return true;
    end
    local cur = rects[id];   -- its size now (a timer list grows and shrinks while it is dragged)
    if (cur ~= nil and os.clock() - cur.at <= STALE) then drag.w, drag.h = cur.w, cur.h; end
    if (not imgui.IsMouseDown(0)) then
        local d = drag;
        drag = nil;     -- released: the window stays where it was put last frame
        if (d.g ~= nil and PIN[d.g]) then pin_check[d.g] = true; end
        settle(d);
        local okd, new = pcall(room.dropped, d.id, d.x, d.y, d.w, d.h);
        if (okd and new) then pcall(settings.save, 'bar'); end
        return false;
    end
    local mx, my = imgui.GetMousePos();
    local x, y = mx - drag.ox, my - drag.oy;
    local ax, ay, lk, ls = nil, nil, nil, nil;
    if (not imgui.GetIO().KeyShift) then x, y, ax, ay, lk, ls = solve(x, y, drag.w, drag.h); end
    x, y = floor(x + 0.5), floor(y + 0.5);
    drag.x, drag.y = x, y;
    drag.lk, drag.ls = (follow[id] ~= nil) and lk or nil, ls;   -- (only a window that may be attached)
    guides(x, y, drag.w, drag.h, ax, ay);
    if (drag.lk ~= nil) then   -- let go now: attached there (green line)
        local o = rect_of(drag.lk, os.clock());
        if (o ~= nil) then mark(x, y, drag.w, drag.h, o); end
    end
    V1[1], V1[2] = x + drag.dx, y + drag.dy;
    imgui.SetNextWindowPos(V1, ImGuiCond_Always);
    return true;
end

-- after Begin (the window is current): note the part's rect, and start a drag on a click in the window
function S.post(id, movable, g, x, y, w, h)
    local wx, wy = imgui.GetWindowPos();
    if (x == nil) then
        x, y = wx, wy;
        w, h = imgui.GetWindowSize();
    end
    note(id, g, x, y, w, h);
    local r = rects[id];
    if (r ~= nil and r.at ~= nil) then r.dx, r.dy = wx - x, wy - y; end
    if (r ~= nil and r.hard) then room.post(id, w, h); end
    if (S.why_till ~= nil and os.clock() < S.why_till and imgui.IsMouseClicked(0)) then
        -- /meebui move why: each window under a click says why a drag did or didn't start (dev 12-20: target bar,
        -- hotbar and gear grid didn't move while the minimap did)
        local mx, my = imgui.GetMousePos();
        local ww, wh = imgui.GetWindowSize();
        if (mx >= wx and my >= wy and mx <= wx + ww and my <= wy + wh) then
            print(('[meebui] move why: %s  movable %s  hovered %s  item %s  drag %s  held %s  all %s'):format(tostring(id),
                tostring(movable), tostring(imgui.IsWindowHovered()), tostring(imgui.IsAnyItemHovered()),
                tostring(drag and drag.id), tostring(S.held()), tostring(S.all)));
        end
    end
    if (not movable or drag ~= nil or S.held()) then return; end
    if (imgui.IsMouseClicked(0) and imgui.IsWindowHovered() and not imgui.IsAnyItemHovered()) then
        local mx, my = imgui.GetMousePos();
        drag = { id = id, g = g, ox = mx - x, oy = my - y, dx = wx - x, dy = wy - y, w = w, h = h };
    end
end

-- With Move windows on, start a drag on a click anywhere in the window's rect as noted by S.post this frame, even
-- over its items (S.post leaves a click on an item to the item). For a window whose items are inert while moving.
function S.grab(id)
    if (not S.all or drag ~= nil or not imgui.IsMouseClicked(0)) then return false; end
    local r = rects[id];
    if (r == nil or os.clock() - (r.at or -1) > 0.05) then return false; end
    local mx, my = imgui.GetMousePos();
    if (mx < r.x or my < r.y or mx > r.x + r.w or my > r.y + r.h) then return false; end
    drag = { id = id, g = r.g, ox = mx - r.x, oy = my - r.y, dx = r.dx or 0, dy = r.dy or 0, w = r.w, h = r.h };
    return true;
end

-- A window let go after a resize: its right and bottom edges moved onto another window's edge (or the screen's)
-- within the range, so resized panels line up flush (meebChat, dev 12-15). Returns the new w, h.
function S.snap_size(id, x, y, w, h)
    local lim = theme.px(S.RANGE[id] or 14);
    local now = os.clock();
    local bx, by, ex, ey = nil, nil, x + w, y + h;
    local function try(c, e, b) if (abs(c - e) <= lim and (b == nil or abs(c - e) < abs(b - e))) then return c; end return b; end
    local d = imgui.GetIO().DisplaySize;
    if (d ~= nil and d.x ~= nil) then bx, by = try(d.x, ex, bx), try(d.y, ey, by); end
    for i = 1, targets(id, nil, now) do
        local r = TR[i];
        bx = try(r.x, ex, bx); bx = try(r.x + r.w, ex, bx);
        by = try(r.y, ey, by); by = try(r.y + r.h, ey, by);
    end
    return bx and (bx - x) or w, by and (by - y) or h;
end

-- a part drawn by another addon (MeebSwap's gear grid, meebswap.lua): where the edge it is attached to puts it (nil:
-- not attached), and dropping its link (moved over there)
function S.attached_at(id)
    local r = rects[id];
    if (r == nil) then return nil; end
    local x, y = attached(id, r);
    if (x == nil) then return nil; end
    return floor(x + 0.5), floor(y + 0.5);
end
function S.detach(id)
    local L = links();
    if (L == nil or rawget(L, id) == nil) then return; end
    L[id] = nil;
    pcall(settings.save, 'bar');
end

-- the box round a group's members drawn in the last 0.1 s (x1, y1, x2, y2; nil: none)
local function fresh_box(g, now)
    local x1, y1, x2, y2 = nil, nil, nil, nil;
    for _, m in pairs(rects) do
        if (m.g == g and now - m.at <= 0.1) then
            if (x1 == nil) then x1, y1, x2, y2 = m.x, m.y, m.x + m.w, m.y + m.h;
            else
                x1, y1 = math.min(x1, m.x), math.min(y1, m.y);
                x2, y2 = math.max(x2, m.x + m.w), math.max(y2, m.y + m.h);
            end
        end
    end
    return x1, y1, x2, y2;
end

-- A pinned group (PIN), called by its module before it places its panels: how far to move it down (px, may be < 0)
-- so its bottom sits on the window attached under it; nil: nothing to do. Let go after a drag: still close to that
-- window, it goes back on it, else that window is detached; with none, it sits on a window it was let go close to.
-- A detached panel's own pin (dev 12-22): L['@pin:' .. g] = { id = the window under it }, so a hotbar can carry the
-- target bar and a detached self bar side by side (a window's own link, L[id], holds only one 'to'). The target bar
-- keeps its old link, L[id] = { to = 'bar', side = 'below' }; a window linked under any group that way counts too.
local function pin_of(L, g)
    for id, l in pairs(L) do
        if (type(l) == 'table' and l.to == g and l.side == 'below') then return id, id; end
    end
    local p = rawget(L, '@pin:' .. g);
    if (type(p) == 'table' and p.id ~= nil) then return p.id, '@pin:' .. g; end
    return nil, nil;
end
-- sits on a window, its bottom edge kept there
function S.pinned(g) local L = links(); return L ~= nil and PIN[g] == true and pin_of(L, g) ~= nil; end
local PB = { };
function S.pin(g)
    local L = links();
    if (L == nil or not PIN[g]) then return nil; end
    if (drag ~= nil and drag.g == g) then return nil; end   -- being dragged: where the mouse puts it
    local now = os.clock();
    local check = pin_check[g];
    pin_check[g] = nil;
    local pid, lkey = pin_of(L, g);
    local x1, y1, x2, y2 = fresh_box(g, now);
    if (x1 == nil) then return nil; end
    local lim = theme.px(14);
    -- let go after a drag away from the window it sat on: off it here, so the search below can put it on the window
    -- it was let go on instead (dev 12-22: the target bar moved from the hotbar onto meebChat stayed up when the chat
    -- shrank; the old link was dropped after the check, so nothing new was looked for)
    if (check and pid ~= nil) then
        local r = rects[pid];
        if (r ~= nil and abs(r.y - ((pid == 'gsgrid') and strip.up or 0) - y2) > lim and not (drag ~= nil and drag.id == pid)) then
            L[lkey] = nil;
            pcall(settings.save, 'bar');
            pid, lkey = nil, nil;
        end
    end
    if (pid == nil) then
        if (not check) then return nil; end
        for id, r in pairs(rects) do
            if (follow[id] and r.g == nil and now - r.at <= STALE and r.x < x2 and r.x + r.w > x1
                and abs(r.y - y2) <= lim and not loops(id, nil, g, L)) then
                if (g == 'bar') then
                    L[id] = { to = g, side = 'below', d = r.x - x1, e = (r.x + r.w) - x2 };
                else
                    L['@pin:' .. g] = { id = id };
                end
                pcall(settings.save, 'bar');
                pid = id;
                break;
            end
        end
        if (pid == nil) then return nil; end
    end
    local r = rects[pid];
    if (r == nil or (drag ~= nil and drag.id == pid)) then return nil; end   -- its window dragged: stays till let go
    -- that window hidden (not noted for STALE s: hotbars' Hide when idle, dev 12-21): the group drops into its room,
    -- its bottom where the window's bottom was; back up on it when the window shows again
    if (now - r.at > STALE and not check) then
        local dy = floor((gone[pid] and floor_of(pid) or (r.y + r.h)) - y2 + 0.5);
        return (dy ~= 0) and dy or nil;
    end
    -- Move windows on: the green line on the edge it sits on (the target bar's own link draws it in S.pre)
    if (S.all and lkey ~= pid) then
        PB.x, PB.y, PB.w, PB.h = x1, y1, x2 - x1, y2 - y1;
        mark(r.x, r.y, r.w, r.h, PB);
    end
    local top = r.y - ((pid == 'gsgrid') and strip.up or 0);
    return ((top - y2) ~= 0) and floor(top - y2 + 0.5) or nil;
end

function S.dragging(id) return drag ~= nil and (id == nil or drag.id == id); end
-- attached windows follow what they are attached to: the parts it may be need their rects every frame
-- (also while a meeb menu is up, so it opens clear of the party lists and MeebSwap's gear grid)
function S.wanted() return drag ~= nil or room.busy() or (cfg ~= nil and type(cfg.snap_links) == 'table' and next(cfg.snap_links) ~= nil); end

-- Move windows on: a window's name (and its outline, w / h given) on top of everything, so no other window covers it
function S.label(x, y, text, w, h)
    local dl = imgui.GetForegroundDrawList();
    if (w ~= nil and h ~= nil) then
        V1[1], V1[2], V2[1], V2[2] = x, y, x + w, y + h;
        DL.AddRect(dl, V1, V2, theme.u32(255, 210, 60, 200), 4, 0, 1.5);
    end
    -- just outside the top edge (under the bottom one when the window is at the screen's top), covering nothing of it
    local lh = imgui.GetFontSize() + 2;
    local ty = (y >= lh) and (y - lh) or (y + (h or lh) + 2);
    theme.text_outlined(dl, x + 2, ty, theme.u32(255, 225, 120, 255), text);
end

-- a key's rect as drawn: a group's box round its members (the target bar's stack), or one window's (nil: not seen)
function S.box(key) return rect_of(key, os.clock()); end
-- a part hidden for the moment keeps its place (hotbars shown only while Ctrl / Alt is held)
function S.keep(id) local r = id and rects[id]; if (r ~= nil and r.at ~= nil) then r.at = os.clock(); end end
-- one part's own rect as last noted (nil: not seen)
function S.rect(id) return rects[id]; end

-- Move windows on: a bar at the top centre of the screen, in front of every window while no button is held (so
-- it never hides behind one, and never takes a drag away), saying how it works, with a Done button.
local W = nil;
-- Whether a window may be brought to the front this frame: never while a button is held, on the frame it is let go,
-- while any widget is active or text is being typed. (Focusing another window clears ImGui's active widget, so a
-- button pressed in the settings window, its X or Done, would never see its release and never fire.)
function S.front_ok()
    if (imgui.IsAnyMouseDown() or imgui.IsMouseReleased(0) or imgui.IsMouseReleased(1)) then return false; end
    if (imgui.IsAnyItemActive()) then return false; end
    -- (nor while a popup, a combo's list or a colour picker, is open: it would end up behind)
    local ok, open = pcall(imgui.IsPopupOpen, '', rawget(_G, 'ImGuiPopupFlags_AnyPopup') or 3072);
    if (ok and open) then return false; end
    local io = imgui.GetIO();
    return not io.WantTextInput;
end
local BAR_POS, BAR_PIV = { 0, 0 }, { 0.5, 0 };
local BAR_FLAGS = nil;
-- The bar's height on screen: near the top, or the first place down from there clear of every window (dev 12-28: the focus
-- target's sample lay over its text). Looked at while no button is held, so it never runs from a window being dragged.
local MB = { y = nil, w = 0, h = 0, at = 0 };
local function bar_y(dw, dh)
    local y0 = theme.px(44);
    if (MB.w <= 0) then return y0; end
    local now = os.clock();
    if (now - MB.at < 0.25 or imgui.IsAnyMouseDown()) then return MB.y or y0; end
    MB.at = now;
    local x, g = (dw - MB.w) / 2, theme.px(6);
    local function clear(y) return not S.taken(x - g, y - g, MB.w + 2 * g, MB.h + 2 * g); end
    if (MB.y ~= nil and clear(MB.y) and not clear(y0)) then return MB.y; end   -- (stays where it is while that's clear)
    MB.y = y0;
    for y = y0, dh * 0.6, theme.px(8) do if (clear(y)) then MB.y = y; break; end end
    return MB.y;
end
function S.move_bar()
    if (not S.all) then MB.y, MB.w = nil, 0; return; end
    W = W or require('modules/widgets');
    BAR_FLAGS = BAR_FLAGS or bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
        ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoFocusOnAppearing);
    local d = imgui.GetIO().DisplaySize;
    BAR_POS[1], BAR_POS[2] = ((d and d.x) or 1280) / 2, bar_y((d and d.x) or 1280, (d and d.y) or 720);
    imgui.SetNextWindowPos(BAR_POS, ImGuiCond_Always, BAR_PIV);
    if (S.front_ok()) then imgui.SetNextWindowFocus(); end
    local nc, nv = W.style_push();
    -- dev 12-19 (a tester): the bar was too small to notice with everything else on screen. Now larger text, a
    -- pulsing accent frame round the bar and a thin one round the whole screen, so Move windows reads as a mode.
    local fp = theme.font_push(1.35);
    local acc = W.accent();
    local pulse = 0.55 + 0.45 * math.abs(math.sin(os.clock() * 3));
    local col = imgui.GetColorU32({ acc[1], acc[2], acc[3], pulse });
    if (imgui.Begin('##meebui_move_bar', { true }, BAR_FLAGS)) then
        imgui.TextColored(acc, 'MOVING MEEBUI WINDOWS');
        imgui.SameLine();
        imgui.Text('drag to snap  -  let go on an edge to attach (green line)  -  Shift: no snap');
        imgui.SameLine();
        if (imgui.Button('  Done  ##meebui_move_done')) then
            S.toggle();
            print(chat.header(addon.name):append(chat.message('Move windows off: each window is back to its own lock.')));
        end
        local fdl = imgui.GetForegroundDrawList();
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        MB.w, MB.h = ww, wh;
        local t = math.max(2, theme.px(3));
        V1[1], V1[2], V2[1], V2[2] = wx - t, wy - t, wx + ww + t, wy + wh + t;
        DL.AddRect(fdl, V1, V2, col, 6, 0, t);
        V1[1], V1[2], V2[1], V2[2] = 1, 1, ((d and d.x) or 1280) - 1, ((d and d.y) or 720) - 1;
        DL.AddRect(fdl, V1, V2, col, 0, 0, math.max(2, theme.px(2)));
    end
    theme.font_pop(fp);
    imgui.End();
    W.style_pop(nc, nv);
end

-- Move windows: on / off (session only; each part's own lock is kept and comes back when it is turned off)
function S.toggle()
    S.all = not S.all;
    if (S.on_toggle ~= nil) then S.on_toggle(S.all); end
    return S.all;
end

return S;
