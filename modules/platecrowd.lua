--[[
* MeebUI: where nameplates go in a crowd (modules/plates.lua). Only geometry: nothing here draws or reads the game.
*
* A plate belongs at its owner's head, so the answer to a crowd is smaller plates first, then short moves, never a tower
* (the dev, 12-27: rather overlap than "the massive stacking eiffel tower"):
*   slim    plates that would touch get a thin bar right under the name, no %, one row of icons (plates.lua draws that)
*   lift    each goes up only as far as it takes to clear the one in front of it, front ones (lower on screen) first
*   sides   five or more on one spot, or more than fit that way: two columns, left and right of it
*   squeeze what still rises more than ROOM (or into your target's plate) is pressed together evenly and overlaps
*   back    enemies and strangers behind a pile that can't be read any more are left out; your party never is
* Your target's plate, enemy or friend, stays as it is and the others make room: over it, or under it where there is some. All moves are eased, and every choice has two thresholds,
* so people walking about don't make plates hop.
--]]

local C = {};
local max, min, abs = math.max, math.min, math.abs;

local ROOM  = 58;        -- px at normal size: the most a plate rises
local HOLD  = 0.6;       -- seconds a plate stays slim after the last touch
local COLS_ON, COLS_OFF = 0.70, 0.90;     -- squeezed to less than this: two columns; back to one over that
local DEEP_ON, DEEP_OFF = 3.5, 2.5;       -- or this many plates high over the first one (five on a spot), whatever their size; back to one under that
local BACK_ON, BACK_OFF = 0.55, 0.72;     -- the same for leaving out
local line = {};         -- entity indexes, front (lowest on screen) first
local at = {};           -- entity index -> its q this frame
local cl = {};           -- position in line -> its pile (the first one's position)
local L, B = {}, {};     -- position -> how far up; how much of that only takes it over your target's plate
local D = {};            -- pile -> how many plates high it is over its first
local S, SR = {}, {};    -- pile -> squeeze

-- 0..1: how much of a side-by-side overlap counts: a little at the side is fine, and it comes on slowly
local function meets(a, b, soft)
    local w = min(a.px + a.hr, b.px + b.hr) - max(a.px - a.hl, b.px - b.hl) - soft * 0.4;
    return (w <= 0) and 0 or min(1, w / soft);
end

-- how far it reaches left and right of its middle: its icons are on the right, in the left one of two columns on the left
local function wings(q)
    local left = q.r.side == -1;
    q.hl, q.hr = q.half + (left and q.iw or 0), q.half + (left and 0 or q.iw);
end

-- front to back; two change places only once one is `slack` px lower
local function sort_line(Q, n, slack)
    for i in pairs(at) do at[i] = nil; end
    for k = 1, n do at[Q[k].i] = Q[k]; end
    local m = 0;
    for k = 1, #line do local i = line[k]; line[k] = nil; if (at[i] ~= nil and not at[i].lined) then m = m + 1; line[m] = i; at[i].lined = true; end end
    for k = 1, n do local q = Q[k]; if (not q.lined) then m = m + 1; line[m] = q.i; end q.lined = nil; end
    for _ = 1, m do
        local moved = false;
        for k = 1, m - 1 do
            local a, b = at[line[k]], at[line[k + 1]];
            if (b.y > a.y + slack) then line[k], line[k + 1], moved = line[k + 1], line[k], true; end
        end
        if (not moved) then break; end
    end
    return m;
end

-- L and the piles for the plates' places px; S: pile -> squeeze (1: none)
local function solve(m, soft, room)
    -- your target's plate stays where it is and full size. Who stands behind it goes over it, and so does who stands so close in front that not
    -- even one plate fits below it
    local t = nil;
    for k = 1, m do if (at[line[k]].fix) then t = at[line[k]]; end end
    for k = 1, m do
        local a = at[line[k]];
        cl[k], L[k], B[k] = k, 0, 0;
        if (t ~= nil and not a.fix and not a.gone) then
            local c, r = meets(a, t, soft), a.r;
            local free = a.y - a.up - t.y - t.down;
            r.over = free < (r.over and 0.3 or 0) * a.up;
            local need = (a.y + a.down - (t.y - t.up) + 2) * c;
            if (c > 0 and r.over and need > 0 and a.y - a.up < t.y + t.down and need <= room * 1.5) then L[k], B[k] = need, need; end
        end
        if (not a.fix and not a.gone) then
            for j = 1, k - 1 do
                local b = at[line[j]];
                local c = (b.gone or b.fix) and 0 or meets(a, b, soft);
                if (c > 0) then
                    local need = (a.y + a.down - (b.y - L[j] - b.up)) * c;
                    if (need > 0) then
                        L[k] = max(L[k], need);
                        if (need > 1) then
                            local from, to = cl[k], cl[j];
                            if (from ~= to) then for q = 1, k do if (cl[q] == from) then cl[q] = to; end end end
                        end
                    end
                end
            end
        end
    end
    for k = 1, m do S[k], SR[k], D[k] = 1, room, 0; end
    -- (rows of icons over or under some of them: room for those too, in two columns half of it)
    for k = 1, m do local a = at[line[k]]; if (not a.gone and a.row > 0) then SR[cl[k]] = min(room * 1.6, SR[cl[k]] + a.row * (a.cols and 0.5 or 1)); end end
    for k = 1, m do local a = at[line[k]]; if (not a.gone) then SR[cl[k]] = max(SR[cl[k]], a.up * 1.4); end end
    for k = 1, m do
        local a, p = at[line[k]], cl[k];
        if (L[k] > 0) then
            if (L[k] - B[k] > 0) then S[p] = min(S[p], SR[p] / (L[k] - B[k])); D[p] = max(D[p], (L[k] - B[k]) / max(1, a.up + a.down)); end
            for j = 1, m do   -- not up into the target's plate, as long as there is some room under it
                local t = at[line[j]];
                if (t.fix and t.y < a.y and B[k] == 0 and meets(a, t, soft) > 0.5) then
                    local free = a.y - a.up - t.y - t.down;
                    if (free > 0) then S[p] = min(S[p], max(0.5, free / L[k])); end
                end
            end
        end
    end
end

-- Q[1..n]: { i = entity index, r = kept between frames, x, y = its place (the middle, the bottom), half = half its width, iw = its icons' beside that,
--   half1, iw1 = the same at full size, up_full / up_slim = how high it is, down = how far under y, fix = your target, spare = an enemy or a stranger, drop = may be left out, row = how high its icons over or under it are }.
-- Sets r.pile (which pile it is in: an entity index), q.lift, q.dx (px up, px sideways), q.slim (0..1) and q.back. now, dt: seconds; px: theme.px; still: nothing moves
function C.place(Q, n, now, dt, px, still)
    local soft, room = px(24), px(ROOM);
    local ease, quick = min(1, dt * 7), min(1, dt * 14);
    for k = 1, n do local q = Q[k]; q.px, q.gone = q.x, (q.r.veil or 0) > 0.9; q.veiled = q.gone; wings(q); end
    -- who touches whom, full size, at their own places
    for k = 1, n do
        local a = Q[k];
        for j = k + 1, n do
            local b = Q[j];
            if (min(a.x + a.half1 + a.iw1, b.x + b.half1 + b.iw1) - max(a.x - a.half1, b.x - b.half1) > soft * 0.4 and a.y - a.up_full < b.y + b.down and b.y - b.up_full < a.y + a.down) then
                a.r.touch, b.r.touch = now, now;
            end
        end
    end
    for k = 1, n do
        local q = Q[k];
        local r = q.r;
        local want = (not q.fix and r.touch ~= nil and now - r.touch < HOLD and now >= r.touch) and 1 or 0;
        r.slim = (r.seen_crowd == nil) and want or (r.slim + (want - r.slim) * quick);
        if (abs(want - r.slim) < 0.02) then r.slim = want; end
        q.up = q.up_full + (q.up_slim - q.up_full) * r.slim;
    end
    if (still) then   -- (the names are the game's and stay: only slim)
        for k = 1, n do local q = Q[k]; q.r.side, q.r.cols, q.r.seen_crowd = nil, nil, true; wings(q); q.lift, q.dx, q.slim, q.back = 0, 0, q.r.slim, false; end
        return;
    end
    local m = sort_line(Q, n, px(7));
    solve(m, soft, room);
    -- too many for one column: two
    local any = false;
    for k = 1, m do
        local q = at[line[k]];
        local s = S[cl[k]];
        q.r.pile = at[line[cl[k]]].i;
        q.cols = not q.fix and (s < (q.r.cols and COLS_OFF or COLS_ON) or D[cl[k]] > (q.r.cols and DEEP_OFF or DEEP_ON));
        q.r.cols = q.cols;
        any = any or q.cols;
        if (not q.cols and q.r.side ~= nil) then q.r.side = nil; wings(q); end
    end
    if (any) then
        for p = 1, m do
            local mid, c, left, right = 0, 0, 0, 0;
            for k = p, m do
                local q = at[line[k]];
                if (cl[k] == p and q.cols) then
                    mid, c = mid + q.x, c + 1;
                    if (q.r.side == -1) then left = left + 1; elseif (q.r.side == 1) then right = right + 1; end
                end
            end
            if (c > 1) then
                mid = mid / c;
                local wl, wr, fl, fr = 0, 0, 0, 0;   -- (your group's columns and the others' each their own)
                for k = p, m do
                    local q = at[line[k]];
                    if (cl[k] == p and q.cols) then
                        local side = q.r.side;
                        if (side == nil) then
                            if (left == right) then side = (q.x < mid) and -1 or 1; else side = (left < right) and -1 or 1; end
                            if (side < 0) then left = left + 1; else right = right + 1; end
                        elseif (abs(left - right) > 1 and side == ((left > right) and -1 or 1)) then
                            if (side < 0) then left, right = left - 1, right + 1; else left, right = left + 1, right - 1; end
                            side = -side;
                        end
                        q.r.side = side;
                        if (q.spare) then if (side < 0) then fl = max(fl, q.half); else fr = max(fr, q.half); end
                        elseif (side < 0) then wl = max(wl, q.half); else wr = max(wr, q.half); end
                    end
                end
                -- each column as wide as its widest, so names, bars and what stands beside them line up
                for k = p, m do
                    local q = at[line[k]];
                    if (cl[k] == p and q.cols) then
                        local side = q.r.side;
                        if (q.spare) then q.half = (side < 0) and fl or fr; else q.half = (side < 0) and wl or wr; end
                        wings(q);
                        -- never far from its own place
                        q.px = q.x + max(-q.half * 1.3, min(q.half * 1.3, mid + side * (q.half + 3) - q.x));
                    end
                end
            end
        end
        solve(m, soft, room);
    end
    -- still a pile: leave out from the back what may be left out
    for _ = 1, m do
        local worst = nil;
        for k = m, 1, -1 do
            local q = at[line[k]];
            if (q.drop and not q.gone and S[cl[k]] < (q.r.back and BACK_OFF or BACK_ON)) then worst = q; break; end
        end
        if (worst == nil) then break; end
        worst.gone = true;
        solve(m, soft, room);
    end
    for k = 1, m do
        local q = at[line[k]];
        local r = q.r;
        q.gone = q.gone and not q.veiled;   -- (a veiled one, plates.lua: out of the others' way, at its own place)
        r.back = q.gone;
        local up, dx = B[k] + (L[k] - B[k]) * S[cl[k]], q.px - q.x;
        if (r.seen_crowd == nil or r.lift == nil or q.gone) then r.lift, r.dx = up, dx;
        else r.lift, r.dx = r.lift + (up - r.lift) * ease, r.dx + (dx - r.dx) * ease; end
        r.seen_crowd = true;
        q.lift, q.dx, q.slim, q.back = r.lift, r.dx, r.slim, q.gone;
    end
end

-- Room for w x h px beside a plate's name, its bottom px `up` over the plate's: 1 right, -1 left, 0 neither. first: the side to try
-- first. Every plate counts, with what is written beside it already (q.tx1, q.tx2).
function C.side(Q, n, q, w, h, up, first)
    local x, y2 = q.x + q.dx, q.y - q.lift - up;
    for t = 0, 1 do
        local s = (t == 0) and first or -first;
        local x1 = (s > 0) and (x + q.hr + 4) or (x - q.hl - 4 - w);
        local free = true;
        for k = 1, n do
            local o = Q[k];
            if (o ~= q and not o.gone) then
                local ox, oy = o.x + o.dx, o.y - o.lift;
                local o1, o2 = min(ox - o.hl, o.tx1 or 1e9), max(ox + o.hr, o.tx2 or -1e9);
                if (x1 < o2 and x1 + w > o1 and y2 - h < oy + o.down - 2 and y2 > oy - o.up + 2) then free = false; break; end
            end
        end
        if (free) then q.tx1, q.tx2 = x1, x1 + w; return s; end
    end
    return 0;
end

return C;
