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
* Your party (block): the plates of those who stand with you have fixed places over yours, in party order, two in a row, and yours stays at your
* own head. Nothing but coming, going or a new order moves them there, least of all what you target (the dev, 12-27: "changing my target bounces
* around").
* Your target's plate stays as it is, but clear of that block, and the others make room: over it, or under it where there is some. All moves are eased, and every choice has two thresholds,
* so people walking about don't make plates hop.
--]]

local C = {};
local max, min, abs = math.max, math.min, math.abs;

local ROOM  = 58;        -- px at normal size: the most a plate rises
local HOLD  = 1.5;       -- seconds a plate stays slim after the last touch
local OUT_S = 4;         -- and left out at least
local FAST  = 170;       -- px a second at normal size: no plate goes faster against its owner
local COLS_ON, COLS_OFF = 0.70, 0.90;     -- squeezed to less than this: two columns; back to one over that
local DEEP_ON, DEEP_OFF = 3.5, 2.5;       -- or this many on top of the first one, each touching the next (five in all), however little they rise for it:
                                          -- a party that stands in a line away from you too; back to one under that
local BACK_ON, BACK_OFF = 0.55, 0.72;     -- the same for leaving out
local OURS_ON, OURS_OFF = 0.78, 0.90;     -- and in a pile with someone of your group in it: their names stay clear
local line = {};         -- entity indexes, front (lowest on screen) first
local at = {};           -- entity index -> its q this frame
local cl = {};           -- position in line -> its pile (the first one's position)
local L, B = {}, {};     -- position -> how far up; how much of that only takes it over your target's plate
local LIM, G = {}, {};   -- pile -> the plate that squeezes it most; whether one of your group is in it
local D, H = {}, {};     -- pile -> how many are on top of its first; position -> how many it stands on
local S, SR = {}, {};    -- pile -> squeeze
local OURS, K = 1000, {};    -- position -> its pile, for one of your group + OURS (S, SR, D and LIM have both)
local M = {};               -- positions k * 64 + j (j in front of k) -> how much they meet, for solve
local COUNT = { { 0, 0 }, { 0, 0 } };
local LOW = {};          -- pile -> how far all of it goes down, where your target's plate leaves too little room over it

-- 0..1: how much of a side-by-side overlap counts: a little at the side is fine, and it comes on slowly. Not an icon on or under someone else's
-- name or bar, which would read as theirs (the dev, 12-27: a doom skull under the neighbour's bar)
local function meets(a, b, soft)
    local clear = a.fix or b.fix or a.own or b.own or a.boxed and b.boxed;   -- (your target's and your own stay whole; two boxes side by side don't run into each other)
    local w = min(a.px + a.hr, b.px + b.hr) - max(a.px - a.hl, b.px - b.hl) - (clear and 0 or soft * 0.4);
    local c = (w <= 0) and 0 or min(1, w / (clear and soft * 0.3 or soft));
    if (c < 1 and (a.icons > 0 or b.icons > 0)) then
        w = max(min(a.px + a.ir, b.px + b.half) - max(a.px - a.il, b.px - b.half), min(b.px + b.ir, a.px + a.half) - max(b.px - b.il, a.px - a.half));
        if (w > 1) then c = max(c, min(1, (w - 1) / (soft * 0.3))); end
    end
    return c;
end

-- how far it reaches left and right of its middle. Icons are always on the right, right at the bar's end, only in the left column of your party's
-- block on the left: no plate ever changes side (the dev, 12-27: "icons be tweakin/fighting for space"). An enemy's numbers make nobody move
local function wings(q)
    local left, w = q.r.side == -1, (q.spare and not q.fix) and q.icons or q.iw;
    q.hl, q.hr = q.half + (left and w or 0), q.half + (left and 0 or w);
    q.il, q.ir = q.half + (left and q.icons or 0), q.half + (left and 0 or q.icons);   -- (with its icons only)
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
            if ((b.held and b.ky or b.y) > (a.held and a.ky or a.y) + slack) then line[k], line[k + 1], moved = line[k + 1], line[k], true; end
        end
        if (not moved) then break; end
    end
    return m;
end

local function join(k, j)
    local from, to = cl[k], cl[j];
    if (to > from) then from, to = to, from; end   -- (a pile goes by its first one: what goes through it starts there)
    if (from ~= to) then for q = 1, k do if (cl[q] == from) then cl[q] = to; end end end
end

-- L and the piles for the plates' places px; S: pile -> squeeze (1: none)
local function solve(m, soft, room)
    -- your target's plate stays where it is and full size. Who stands behind it goes over it, and so does who stands so close in front that not
    -- even one plate fits below it
    local t = nil;
    for k = 1, m do if (at[line[k]].fix) then t = at[line[k]]; end end
    for k = 1, m do
        local a = at[line[k]];
        cl[k], L[k], B[k], H[k] = k, 0, 0, 0;
        if (t ~= nil and not a.fix and not a.held and not a.gone) then
            local c, r = meets(a, t, soft), a.r;
            local free = a.y - a.up - t.y - t.down;
            r.over = free < (r.over and 0.3 or 0) * a.up;
            local need = (a.y + a.down - (t.y - t.up) + 2) * c;
            if (c > 0 and r.over and need > 0 and a.y - a.up < t.y + t.down and need <= room * 1.5) then L[k], B[k] = need, need; end
        end
        if (not a.fix and not a.held and not a.gone) then
            for j = 1, k - 1 do
                local b = at[line[j]];
                local c = (b.gone or b.fix) and 0 or meets(a, b, soft);
                M[k * 64 + j] = c;
                if (c > 0) then
                    local need = (a.y + a.down - (b.y - L[j] - b.up)) * c;
                    -- (in columns already: near is enough, or one step back would undo them)
                    if (c > 0.5 and a.spare == b.spare and need > (a.r.cols and -0.7 * a.up or 0)) then H[k] = max(H[k], H[j] + 1); if (need <= 0) then join(k, j); end end
                    if (need > 0) then
                        L[k] = max(L[k], need);
                        if (need > 1) then join(k, j); end
                    end
                end
            end
        end
    end
    -- in a pile your group and the others are pressed together each for themselves: a dozen enemies on top of your party don't make its names unreadable
    for k = 1, m do for g = 0, OURS, OURS do S[k + g], SR[k + g], D[k + g], LIM[k + g] = 1, room, 0, nil; end G[k], LOW[k] = false, 0; end
    for k = 1, m do
        local a = at[line[k]];
        K[k] = cl[k] + ((a.spare or a.fix) and 0 or OURS);
        if (not a.gone) then
            local p = K[k];
            if (p > OURS) then G[cl[k]] = true; end
            -- (rows of icons over or under some of them: room for those too, in two columns half of it)
            if (a.row > 0) then SR[p] = min(room * 1.6, SR[p] + a.row * (a.cols and 0.5 or 1)); end
        end
    end
    for k = 1, m do local a = at[line[k]]; if (not a.gone) then SR[K[k]] = max(SR[K[k]], a.up * 1.4); end end
    for k = 1, m do D[K[k]] = max(D[K[k]], H[k]); end
    for g = OURS, 0, -OURS do   -- your group first
        for k = 1, m do
            local a, p = at[line[k]], K[k];
            if (L[k] > 0 and (p > OURS) == (g > 0)) then
                if (g == 0 and G[p] and not a.gone) then   -- what takes it over your group's isn't squeezed
                    for j = 1, k - 1 do
                        local b = at[line[j]];
                        if (cl[j] == p and not b.gone and not b.fix) then
                            local c = M[k * 64 + j];
                            if (c > 0) then
                                local up = (K[j] > OURS) and B[j] + (L[j] - B[j]) * S[K[j]] + b.up + a.down or B[j];
                                B[k] = max(B[k], min(L[k], room * 0.9, (a.y - b.y + up) * c));
                            end
                        end
                    end
                end
                if (L[k] - B[k] > 0) then
                    local s = ((g == 0 and G[p]) and max(SR[p] * 0.6, SR[p] * 1.4 - B[k]) or SR[p]) / (L[k] - B[k]);
                    if (s < S[p]) then S[p], LIM[p] = s, k; end
                end
                for j = 1, m do   -- not up into the target's plate, as long as there is some room under it
                    local t = at[line[j]];
                    if (t.fix and t.y < a.y and B[k] == 0 and meets(a, t, soft) > 0.5) then
                        local free = a.y - a.up - t.y - t.down;
                        if (free > 0 and g > 0) then local d = min(room, L[k] * 0.9 - free); if (d > LOW[cl[k]]) then LOW[cl[k]] = d; end free = free + max(0, d); end
                        if (free > 0) then local s = max(0.5, free / L[k]); if (s < S[p]) then S[p], LIM[p] = s, k; end end
                    end
                end
            end
        end
    end
end

-- pressed together too much for q to stay in pile p
local function tight(q, p) if (p > OURS or G[p]) then return S[p] < (q.r.back and OURS_OFF or OURS_ON); end return S[p] < (q.r.back and BACK_OFF or BACK_ON); end

-- who has to go: the one that rises most in a pile that is too tight, or, when that may not, one it stands on; nil: nobody
local again = { at = -10, i = 0 };
local function over(m, soft)
    for n = 1, m * 2 do
        local p = (n > m) and n - m + OURS or n;
        local x = LIM[p];
        if (x ~= nil) then
            local q = at[line[x]];
            if (q.drop and not q.gone) then if (tight(q, p)) then return q; end
            else
                for k = x - 1, 1, -1 do
                    local o = at[line[k]];
                    if (o.drop and not o.gone and cl[k] == cl[x] and tight(o, p) and meets(q, o, soft) > 0) then return o; end
                end
            end
        end
    end
    return nil;
end

-- Your party's block. Yours is where your head is; who stands with you (near on the screen, whatever their plate touches) has a place over it: two
-- columns, in party order, from the top left. Someone else gets or leaves a place only after a moment, so a step aside changes nothing. An
-- enemy's plate that is your target goes over the block, or under it when it stands well in front of you
local JOIN, LEAVE, KEEP = 0.5, 2.5, 10;   -- seconds; KEEP: how long somebody's place stays empty for them, so the others don't close up at every step (the dev, 12-27: "way too eager to dance around")
local slots, pushed = {}, {};
local function by_rank(a, b) return a.rank < b.rank; end
function C.block(Q, n, now, ease, px)
    for k = #slots, 1, -1 do slots[k] = nil; end
    local me, t = nil, nil;
    for k = 1, n do
        local q = Q[k];
        q.held = false;
        if (q.own) then me = q; elseif (q.fix) then t = q; end
    end
    if (me == nil) then for k = 1, n do Q[k].r.slot, Q[k].r.side = nil, nil; end return; end
    me.held = true;
    local near, wide, pitch = px(ROOM) * 1.8, 0, 0;
    for k = 1, n do
        local q = Q[k];
        local r = q.r;
        if (q.rank ~= nil and not q.fix) then
            local f = r.slot and 1.9 or 1;
            local want = abs(q.x - me.x) < (q.hb + me.hb) * f and abs(q.y - me.y) < near * f;
            if (r.seen_crowd == nil) then r.slot, r.slot_at = want or nil, now;
            elseif (want == (r.slot == true) or r.slot_at == nil or now < r.slot_at) then r.slot_at = now;
            elseif (now - r.slot_at > (want and JOIN or LEAVE)) then r.slot, r.slot_at = want or nil, now; end
            if (r.slot) then r.slot_last = now; end
            if (r.slot or (r.slot_last ~= nil and now - r.slot_last < KEEP and now >= r.slot_last)) then slots[#slots + 1] = q; wide, pitch = max(wide, q.hb), max(pitch, q.pitch); end
        else r.slot = nil; end
    end
    local c = #slots;
    table.sort(slots, by_rank);
    local rows, mid = math.ceil(c / 2), px(7);
    local top = me.y - me.up_full - 6 - rows * pitch;
    me.y = me.y + max(0, 4 - top);   -- (not off the top of the screen)
    local base, half = me.y - me.up_full - 7, (c > 1) and wide * 2 + mid or max(wide, me.hb);
    for j = 1, c do
        local q = slots[j];
        if (q.r.slot) then
        local r, side, row = q.r, (c > 1) and ((j % 2 == 1) and -1 or 1) or nil, math.floor((j - 1) / 2);
        local dx, dy = side and side * (wide + mid) or 0, base - (rows - 1 - row) * pitch - me.y;
        if (r.seen_crowd == nil) then r.bx, r.by = dx, dy;
        elseif (r.bx == nil) then r.bx, r.by = q.x + (r.dx or 0) - me.x, q.y - (r.lift or 0) - me.y; end
        r.bx, r.by = r.bx + (dx - r.bx) * ease, r.by + (dy - r.by) * ease;
        if (abs(dx - r.bx) < 0.3 and abs(dy - r.by) < 0.3) then r.bx, r.by = dx, dy; end
        r.dx, r.lift = me.x + r.bx - q.x, q.y - me.y - r.by;
        r.side, r.lane, q.held, q.half = side, nil, true, wide;
        end
    end
    for k = 1, n do local q = Q[k]; if (not q.held or q.own) then q.r.bx, q.r.side = nil, nil; end end
    if (t ~= nil) then
        local r = t.r;
        top = me.y - me.up_full - 3 - rows * pitch;
        local to = 0;
        if (min(me.x + half, t.x + t.half + t.iw) - max(me.x - half, t.x - t.half) > 2) then
            local up, down = t.y + t.down + 4 - top, me.y + me.down + 4 - (t.y - t.up_full);
            if (up > 0 and down > 0) then
                r.below = down < up * (r.below and 0.5 or 0.35);
                to = r.below and -down or up;
            end
        end
        if (r.clear == nil or r.clear_at == nil or now - r.clear_at > 0.2) then r.clear = (r.seen_crowd ~= nil) and r.lift or to; end
        r.clear, r.clear_at = r.clear + (to - r.clear) * ease, now;
        t.y = t.y - r.clear;
    end
end

-- Where a plate stands against its owner stays as it is until it is really covered, or could stand much nearer to its owner; then it goes once,
-- and not again for a while. up, dx: where there would be room now. A little overlap is better than plates on the move
local STAY, COVERED = 2.5, 0.4;
local function settle(Q, m, k, q, up, dx, now, px)
    local r = q.r;
    if (r.goal == nil or r.seen_crowd == nil or r.goal_at == nil or now < r.goal_at) then r.goal, r.goal_dx, r.goal_at, r.bad_at = up, dx, now, nil; return; end
    if (abs(up - r.goal) + abs(dx - r.goal_dx) < px(8)) then r.bad_at = nil; return; end
    local x, y, on = q.x + r.goal_dx, q.y - r.goal, 0;
    for j = 1, m do
        local o = at[line[j]];
        if (o ~= q and not o.gone and (j < k or o.held or o.fix)) then   -- (of two on each other only the one behind moves)
            local ox, oy = o.x + ((o.held or o.fix) and (o.px - o.x) or o.r.dx or 0), o.y - ((o.held or o.fix) and 0 or o.r.lift or 0);
            local w, h = min(x + q.half, ox + o.half) - max(x - q.half, ox - o.half), min(y, oy) - max(y - q.up, oy - o.up);
            if (w > 0 and h > 0) then on = max(on, w * h / max(1, 2 * q.half * q.up)); end
        end
    end
    local home = abs(r.goal) + abs(r.goal_dx) - abs(up) - abs(dx) > px(18);
    if (on < COVERED and not home) then r.bad_at = nil; return; end
    if (r.bad_at == nil or now < r.bad_at) then r.bad_at = now; end
    if (now - r.bad_at > (home and 1.2 or 0.4) and now - r.goal_at > STAY) then r.goal, r.goal_dx, r.goal_at, r.bad_at = up, dx, now, nil; end
end

-- Q[1..n]: { i = entity index, r = kept between frames, x, y = its place (the middle, the bottom), half = half its width, iw = its icons' and numbers' beside that, icons, tw = the icons' and the numbers' part of it,
--   half1, iw1 = the same at full size, up_full / up_slim = how high it is, down = how far under y, fix = your target, own = yours, spare = an enemy or a stranger, drop = may be left out, row = how high its icons over or under it are,
--   rank = its place in your party's list, hb, pitch = half its width and its height as a place in the block has them (the same targeted or not) }.
-- Sets r.pile (which pile it is in: an entity index), q.lift, q.dx (px up, px sideways), q.slim (0..1) and q.back. now, dt: seconds; px: theme.px; still: nothing moves
function C.place(Q, n, now, dt, px, still)
    local soft, room = px(24), px(ROOM);
    local ease, quick = min(1, dt * 7), min(1, dt * 14);
    for k = 1, n do local q = Q[k]; q.px, q.gone = q.x, (q.r.veil or 0) > 0.9; q.veiled = q.gone; if (q.drop and q.r.back and not still) then q.gone = true; end end
    if (still) then for k = 1, n do Q[k].held, Q[k].r.slot = false, nil; end else C.block(Q, n, now, ease, px); end
    for k = 1, n do wings(Q[k]); end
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
        local want = (not q.fix and not q.own and ((q.held or q.thin or r.touch ~= nil and now - r.touch < HOLD and now >= r.touch))) and 1 or 0;
        r.slim = (r.seen_crowd == nil) and want or (r.slim + (want - r.slim) * quick);
        if (abs(want - r.slim) < 0.02) then r.slim = want; end
        q.up = q.up_full + (q.up_slim - q.up_full) * r.slim;
        if (q.held) then q.ky = 0; if (not q.own) then q.px, q.y = q.x + r.dx, q.y - r.lift; end end
    end
    for k = 1, n do local q = Q[k]; if (q.own) then for j = 1, n do if (Q[j].held) then Q[j].ky = q.y; end end break; end end
    if (still) then   -- (the names are the game's and stay: only slim)
        for k = 1, n do local q = Q[k]; q.r.side, q.r.lane, q.r.cols, q.r.seen_crowd = nil, nil, nil, true; wings(q); q.lift, q.dx, q.slim, q.back = 0, 0, q.r.slim, false; end
        return;
    end
    local m = sort_line(Q, n, px(12));
    solve(m, soft, room);
    -- too many for one column: two
    local any = false;
    for k = 1, m do
        local q = at[line[k]];
        local s, d = S[K[k]], D[K[k]];
        q.r.pile = at[line[cl[k]]].i;
        local want, r = not q.fix and not q.held and (s < (q.r.cols and COLS_OFF or COLS_ON) or d > (q.r.cols and DEEP_OFF or DEEP_ON)), q.r;
        if (r.seen_crowd == nil or r.cols == nil or q.fix or q.held) then r.cols, r.cols_at = want, now;
        elseif (want == r.cols or now < r.cols_at) then r.cols_at = now;
        elseif (now - r.cols_at > (want and 0.4 or 2)) then r.cols, r.cols_at = want, now; end
        q.cols = r.cols;
        any = any or q.cols;
        if (not q.cols) then q.r.lane = nil; end
    end
    if (any) then
        for p = 1, m do
            local m1, m2, c1, c2 = 0, 0, 0, 0;   -- (the middle of each)
            local lt, rt = COUNT[1], COUNT[2];   -- how many on each side: [1] your group, [2] the others, each shared out evenly
            lt[1], lt[2], rt[1], rt[2] = 0, 0, 0, 0;
            for k = p, m do
                local q = at[line[k]];
                if (cl[k] == p and q.cols) then
                    if (q.spare) then m2, c2 = m2 + q.x, c2 + 1; else m1, c1 = m1 + q.x, c1 + 1; end
                    local g = q.spare and 2 or 1;
                    if (q.r.lane == -1) then lt[g] = lt[g] + 1; elseif (q.r.lane == 1) then rt[g] = rt[g] + 1; end
                end
            end
            if (c1 + c2 > 1) then
                m1, m2 = m1 / max(1, c1), m2 / max(1, c2);
                local wl, wr, fl, fr = 0, 0, 0, 0;   -- (your group's columns and the others' each their own)
                for k = p, m do
                    local q = at[line[k]];
                    if (cl[k] == p and q.cols) then
                        local side, g = q.r.lane, q.spare and 2 or 1;
                        local left, right, mid = lt[g], rt[g], q.spare and m2 or m1;
                        if (side == nil) then
                            if (left == right) then side = (q.x < mid) and -1 or 1; else side = (left < right) and -1 or 1; end
                            if (side < 0) then left = left + 1; else right = right + 1; end
                        elseif (abs(left - right) > 1 and side == ((left > right) and -1 or 1)) then
                            if (side < 0) then left, right = left - 1, right + 1; else left, right = left + 1, right - 1; end
                            side = -side;
                        end
                        lt[g], rt[g] = left, right;
                        q.r.lane = side;
                        if (q.spare) then if (side < 0) then fl = max(fl, q.half); else fr = max(fr, q.half); end
                        elseif (side < 0) then wl = max(wl, q.half); else wr = max(wr, q.half); end
                    end
                end
                -- (room for an icon at the end of the left ones' bars, whether they have one now or not)
                for k = p, m do
                    local q = at[line[k]];
                    if (cl[k] == p and q.cols) then
                        local side, mid = q.r.lane, q.spare and m2 or m1;
                        local half = q.spare and ((side < 0) and fl or fr) or ((side < 0) and wl or wr);
                        -- never far from its own place
                        q.px = q.x + max(-half * 1.3, min(half * 1.3, mid + ((side < 0) and -half - 3 - px(20) or half + 3) - q.x));
                    end
                end
            end
        end
        solve(m, soft, room);
    end
    -- Still a pile: leave out from the back what may be left out, one a frame. Who is out stays out, and every tenth of a second one of them is
    -- tried in the pile again (12-27: starting over from nothing each frame solved the pile up to twenty times, the slowest frames there were)
    local try = nil;
    if (now - again.at > 0.1 or now < again.at) then
        again.at = now;
        for k = 1, m do   -- (the next one after the last that was tried)
            local q = at[line[k]];
            if (q.gone and not q.veiled and now - (q.r.out_at or -9) > OUT_S and (try == nil or (q.i > again.i and (try.i <= again.i or q.i < try.i)) or (try.i <= again.i and q.i < try.i))) then try = q; end
        end
        if (try ~= nil) then
            again.i, try.gone = try.i, false;
            solve(m, soft, room);
            if (over(m, soft) ~= nil) then try.gone, try.r.out_at = true, now; solve(m, soft, room); end
        end
    end
    if (try == nil) then
        local worst = over(m, soft);
        if (worst == nil) then again.since = nil;
        elseif (again.since == nil) then again.since = now; end   -- (only once it has been too tight for a moment, or one step of somebody takes a plate away)
        if (worst ~= nil and (worst.r.seen_crowd == nil or now - again.since > 0.5)) then worst.gone, worst.r.out_at = true, now; solve(m, soft, room); end
    end
    local t, most = nil, px(FAST) * dt;
    for k = #pushed, 1, -1 do pushed[k] = nil; end
    for k = 1, n do if (Q[k].fix) then t = Q[k]; end end
    for k = 1, m do
        local q = at[line[k]];
        local r = q.r;
        q.gone = q.gone and not q.veiled;   -- (a veiled one, plates.lua: out of the others' way, at its own place)
        r.back = q.gone;
        if (q.held) then r.back, r.seen_crowd = false, true; q.lift, q.dx, q.slim, q.back = 0, q.px - q.x, r.slim, false; if (q.own) then r.lift, r.dx = 0, 0; end
        elseif (q.fix) then r.back, r.seen_crowd = false, true; r.lift, r.dx = r.clear_at == now and r.clear or 0, (r.dx or 0) * (1 - ease); q.lift, q.dx, q.slim, q.back = 0, r.dx, r.slim, false;   -- (y has its lift: C.block)
        else
        local up, dx = B[k] + (L[k] - B[k]) * S[K[k]] - LOW[cl[k]], q.px - q.x;
        settle(Q, m, k, q, up, dx, now, px);
        up, dx = r.goal, r.goal_dx;
        if (t ~= nil and not q.gone and min(q.x + dx + q.hr, t.x + t.hr) - max(q.x + dx - q.hl, t.x - t.hl) > 3) then   -- never on your target's plate or its icons: over it, or under it
            local over, under = q.y + q.down - (t.y - t.up) + 2, q.y - q.up - (t.y + t.down) - 2;   -- (how far up to be over it; no further up than that to be under it)
            if (up < over and up > under) then
                r.under = under > 0 and t.r.clear == 0 and up - under < (over - up) * (r.under and 1.5 or 0.8);
                if (r.under) then up = under;
                else   -- (those over it a little over each other, four high at most; who has a step keeps it)
                    local step = 0;
                    for j = 1, #pushed do
                        local o = pushed[j];
                        if (min(q.x + dx + q.half, o.px_at + o.half) - max(q.x + dx - q.half, o.px_at - o.half) > q.half * 0.6) then step = max(step, o.r.step + 1); end
                    end
                    if (r.step == nil or r.step_at == nil or now - r.step_at > 6 or now < r.step_at) then
                        step = min(step, 3);
                        if (r.step ~= step) then r.step, r.step_at = step, now; end
                    end
                    q.px_at = q.x + dx;
                    pushed[#pushed + 1] = q;
                    up = over + r.step * q.up * 0.75;
                end
            end
        end
        if (r.seen_crowd == nil or r.lift == nil or q.gone) then r.lift, r.dx = up, dx;
        else r.lift, r.dx = r.lift + max(-most, min(most, (up - r.lift) * ease)), r.dx + max(-most, min(most, (dx - r.dx) * ease)); end
        r.seen_crowd = true;
        q.lift, q.dx, q.slim, q.back = r.lift, r.dx, r.slim, q.gone;
        end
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

-- Run it on made up crowds once, at load. LuaJIT compiles this code the first times it runs hot, and in the first pull that made frames of 5 ms
-- and more (measured 12-27 outside the game, on 2110's code too)
function C.warm()
    local Q, seed = {}, 7;
    local function rnd(a, b) seed = (seed * 16807) % 2147483647; return a + (b - a) * seed / 2147483647; end
    for _, n in ipairs({ 6, 14, 24 }) do
        for k = 1, n do
            Q[k] = { i = k, r = {}, x = rnd(600, 760), y = rnd(400, 460), half = rnd(35, 50), iw = 0, tw = 0, icons = 0, half1 = 50, iw1 = 0, up_full = 30, up_slim = 18, down = 0, row = 0,
                hb = 46, pitch = 26, rank = (k > 2 and k < 7) and k or nil, fix = k == 2, own = k == 1, spare = k > 6, drop = k > 6 and k % 3 > 0 };
            if (k % 2 == 0) then Q[k].icons, Q[k].iw, Q[k].iw1 = 18, 18, 18; end
        end
        for f = 1, 70 do
            for k = 1, n do local q = Q[k]; q.x, q.y = q.x + rnd(-3, 3), q.y + rnd(-3, 3); q.half, q.iw, q.hl, q.hr = 40, q.icons, nil, nil; end
            C.place(Q, n, f / 30, 1 / 30, function (v) return v; end, false);
        end
    end
    for k = #line, 1, -1 do line[k] = nil; end
    again.at, again.i = -10, 0;
end

return C;
