--[[
* MeebUI: who of a crowd shows a nameplate (modules/plates.lua). Only geometry: nothing here draws or reads the game.
*
* A plate belongs at its owner's head. The answer to a crowd is not a tower and not a grid (the dev, 12-28: "just condense to # of bars"), but
* fewer plates: who fits at a normal place shows, the others fold into a "+N" chip (plates.lua tidy.chips), and unfold once there is room again.
*   first   you, your target and who you are picking (<st>) always show; then by class (q.cls): party members in trouble, casting, the rest in list
*           order, enemies with a skillchain, that cast, awake ones that fight you, those about to wake, the others, the sleeping ones, strangers, NPCs
*   place   right at the head, or up to two or three plates higher or lower where that is free; never sideways
*   whole   a plate shows with all its parts or not at all (the dev, 12-28: "fix the inconsistency within nameplates")
*   alone   never a "+1": the only one of its fight without a place gets the next free one, further up or down (r.far)
*   calm    a plate that shows stays where it is against its owner. When it gets covered it folds after a moment; a folded one comes back only
*           after a longer one, faded in at its new place; in trouble or casting (q.now) at once
* Folded plates cost next to nothing: plates.lua looks at each only now and then and hands it over in L.
--]]

if (jit ~= nil and jit.off ~= nil) then jit.off(true, true); end   -- (as in plates.lua)
local C = {};
local max, min, abs = math.max, math.min, math.abs;

local REACH = 80;               -- px at normal size: how far up from its owner's head a plate may start, two or three plates
local DOWN  = 16;               -- and how far down
local NUDGE = 14;               -- a line: how far one that shows may move rather than fold
local OUT, IN, REST = 0.6, 1.2, 2.5;   -- seconds: covered until it folds; free until it comes back; and folded at least
local SOON  = 0.12;             -- the same for one that is half covered
local STAY  = 2.5;              -- seconds a place is kept at least
local HOLD  = 1.5;              -- (the game's names:) seconds a plate stays slim after the last touch
local FAR   = 400;              -- px at normal size: how far away the only one left over may stand
local FAST  = 170;              -- px a second at normal size: no plate goes faster against its owner

C.B, C.bn = {}, 0;              -- bodies that plates with q.off keep clear of: 1 the enemy you look at, 2 yours (only for those with q.mode over 0)
local PB = {};                  -- which of the rects are those
local PA = {};                  -- the room under that rect for what it casts: only another one that casts minds it
local all, P, PR, np = {}, {}, {}, 0;   -- everybody in their order; the rects that are taken: x1, y1, x2, y2, and whose

local function order(a, b)
    if (a.cls ~= b.cls) then return a.cls < b.cls; end
    if (a.on ~= b.on) then return a.on; end
    if (a.far ~= b.far) then return a.far < b.far; end
    return a.i < b.i;
end
C.NONE = {};
local function take(q, lift)
    local o = np * 4;
    P[o + 1], P[o + 2], P[o + 3], P[o + 4] = q.x - q.hl, q.y - lift - q.up, q.x + q.hr + (q.tag or 0), q.y - lift + q.down;
    np = np + 1;
    PR[np], PA[np], PB[np] = q.r, q.act or 0, nil;
end
-- the rect that is most in the way of q at that lift, mx and my px of light wanted between them (under 0: so much may lie on each other); nil: free
local function blocked(q, lift, mx, my)
    local x1, y1, x2, y2 = q.x - q.hl - mx, q.y - lift - q.up - my, q.x + q.hr + mx, q.y - lift + q.down + my;
    local most, at, act = 0, nil, q.act or 0;
    if (act > 0) then y2 = y2 + act; end
    for o = 0, (np - 1) * 4, 4 do
        local b = PB[o / 4 + 1];
        local w, h = 0, 0;
        if (b == nil or (q.off and (b == 1 or (q.mode or 0) > 0))) then
        w, h = min(x2, P[o + 3]) - max(x1, P[o + 1]), min(y2, P[o + 4] + ((act > 0) and PA[o / 4 + 1] or 0)) - max(y1, P[o + 2]);
        end
        if (w > 0 and h > 0 and w * h > most) then most, at = w * h, o; end
    end
    return at;
end
-- the nearest free lift between -down and up; nil: none
C.K, C.kn = {}, 0;              -- the chips, as drawn last: nobody comes back onto one
local function on_chip(q, lift)
    local K = C.K;
    for o = 0, (C.kn - 1) * 4, 4 do if (q.x - q.hl < K[o + 3] and q.x + q.hr > K[o + 1] and q.y - lift - q.up < K[o + 4] and q.y - lift + q.down > K[o + 2]) then return true; end end
    return false;
end
local function on_shown(q, lift, c)   -- (one that shows but comes later in the order isn't in P yet; a lower class makes room)
    for k = 1, c do
        local o = all[k];
        if (o ~= q and o.cls <= q.cls and o.r.fold == false and o.r.goal ~= nil and not o.own and q.x - q.hl < o.x + o.hr and q.x + q.hr > o.x - o.hl
            and q.y - lift - q.up + 2 < o.y - o.r.goal + o.down and q.y - lift + q.down - 2 > o.y - o.r.goal - o.up) then return true; end
    end
    return false;
end
local function free(q, up, down, mx, tries)
    local at = blocked(q, 0, mx, 1);
    if (at == nil) then return 0; end
    local a, b = nil, nil;
    local l, o = 0, at;
    for _ = 1, tries or 6 do
        l = q.y + q.down + (q.act or 0) - P[o + 2] + 2;   -- (over it)
        if (l > up) then break; end
        o = blocked(q, l, mx, 1);
        if (o == nil) then a = l; break; end
    end
    l, o = 0, at;
    for _ = 1, tries or 6 do
        l = q.y - q.up - P[o + 4] - (((q.act or 0) > 0) and PA[o / 4 + 1] or 0) - 2;     -- (under it)
        if (l < -down) then break; end
        o = blocked(q, l, mx, 1);
        if (o == nil) then b = l; break; end
    end
    if (a ~= nil and (b == nil or a <= -b * 1.3)) then return a; end
    return b;
end

-- your target's plate against yours: over it, or under it when it stands well in front of you
local function clear_of(t, me)
    local r, to = t.r, 0;
    if (me ~= nil and min(me.x + me.hr, t.x + t.hr) - max(me.x - me.hl, t.x - t.hl) > 2) then
        local up, down = t.y + t.down + 3 - (me.y - me.up), me.y + me.down + 3 - (t.y - t.up);
        if (up > 0 and down > 0) then
            r.below = down < up * (r.below and 0.5 or 0.35);
            to = r.below and -down or up;
        end
    end
    return to;
end

-- (mode, off: how it stands to the bodies, plates.lua tidy.aside: 1 under its owner's feet, 2 beside the enemy; off: keeps clear of C.B)
-- Q[1..n]: { i = entity index, r = kept between frames, x, y = its place (the middle, the bottom), half = half its width, iw = its icons' and numbers'
--   beside that, half1, iw1 = the same at full size, up_full / up_slim = how high it is, down = how
--   far under y, chip = the room of the +N on your own's left, reach = how far up it may go, where that isn't REACH (a plain name), act = an enemy's room under it while it casts, head = the room over yours for what the one above it casts, tag = of its skillchain on its right,
--   g = its fight { rest = who of it is folded and not in L }, fix = your target, own = yours, must = shows whatever is there (picked, casting, or a skillchain is open on it), spare = an enemy or a stranger,
--   thin = the thin bar always, cls = its class, now = comes back at once, soon = after a short moment, far = its place in its class }.
-- L[1..m]: the same of folded ones that are looked at this frame (i, r, x, y, hl, hr, up, down, g, cls, now, far).
-- Sets q.lift (px up), q.dx (0), q.slim (0..1), q.hl, q.hr, r.fold, r.veil (1: folded, all gone). now, dt: seconds; px: theme.px; still: the names are
-- the game's and stay, so nothing moves or folds. sh: the screen's height
function C.place(Q, n, now, dt, px, still, L, m, sh)
    local ease, quick = min(1, dt * 7), min(1, dt * 14);
    if (still) then
        for k = 1, n do local q = Q[k]; q.hl, q.hr = q.half, q.half + q.iw; end
        for k = 1, n do   -- who touches whom, full size
            local a = Q[k];
            for j = k + 1, n do
                local b = Q[j];
                if (min(a.x + a.half1 + a.iw1, b.x + b.half1 + b.iw1) - max(a.x - a.half1, b.x - b.half1) > px(24) * 0.4 and a.y - a.up_full < b.y + b.down and b.y - b.up_full < a.y + a.down) then
                    a.r.touch, b.r.touch = now, now;
                end
            end
        end
    end
    local c, me = 0, nil;
    for k = 1, n do
        local q = Q[k];
        local r = q.r;
        local want = (not q.own and (q.thin or (still and not q.fix and r.touch ~= nil and now - r.touch < HOLD and now >= r.touch))) and 1 or 0;
        r.slim = (r.seen_crowd == nil) and want or (r.slim + (want - r.slim) * quick);
        if (abs(want - r.slim) < 0.02) then r.slim = want; end
        q.slim, q.dx, q.lift = r.slim, 0, 0;
        q.up = q.up_full + (q.up_slim - q.up_full) * r.slim;
        if (still) then r.fold, r.veil, r.seen_crowd = nil, 0, true;
        else
            q.hl, q.hr = q.half + 3 + (q.chip or 0), max(q.half + q.iw, q.wide or 0) + 3;
            q.on = r.fold ~= true;
            c = c + 1; all[c] = q;
            if (q.own) then me = q; end
        end
    end
    if (still) then return; end
    for k = 1, m do c = c + 1; all[c] = L[k]; L[k].on = false; end
    for k = #all, c + 1, -1 do all[k] = nil; end
    table.sort(all, order);
    np = 0;
    if (me ~= nil) then me.y = me.y + max(0, 4 - (me.y - me.up)); take(me, 0); P[2] = P[2] - (me.head or 0); me.r.fold, me.r.veil, me.r.lift = false, 0, 0; end   -- (not off the top of the screen)
    for k = 1, C.bn do
        local o, b = np * 4, (k - 1) * 4;
        P[o + 1], P[o + 2], P[o + 3], P[o + 4] = C.B[b + 1], C.B[b + 2], C.B[b + 3], C.B[b + 4];
        np = np + 1;
        PR[np], PA[np], PB[np] = C.NONE, 0, k;
    end
    C.bn = 0;
    local most = px(FAST) * dt;
    for k = 1, c do local g = all[k].g; if (g ~= nil) then g.out, g.fars = g.rest or 0, 0; end end
    for k = 1, c do
        local q = all[k];
        local r = q.r;
        if (not q.own) then
            local new, up = r.seen_crowd == nil, q.reach or px(REACH) * ((q.cls == 5 and 2) or (q.now and 1.25) or 1);   -- (an awake enemy rather far up than folded: a slept one makes room)
            local down = px(DOWN);
            if (q.mode == 1) then up, down = px(4), px(REACH) * 1.2; elseif (q.mode == 2) then up, down = px(REACH), px(REACH); end   -- (under the feet: only further down; beside a body: either way)
            q.new = new;
            if (q.fix) then
                if (r.fix_tick == nil or now - r.fix_tick > 0.2) then r.came = now; end   -- (your target since now)
                r.fix_tick = now;
                r.goal, r.fold, r.goal_at, r.on_at = clear_of(q, me), false, r.goal_at or now, r.on_at or now;
                r.bad, r.far = nil, nil;
            elseif (q.must) then
                r.on_at, r.far = r.on_at or now, nil;
                if (r.fold or new or r.goal == nil or blocked(q, r.goal, -px(4), -px(4)) ~= nil) then
                    if (r.bad == nil or now < r.bad) then r.bad = now; end
                    if (r.fold or new or r.goal == nil or now - r.bad > 0.3) then
                        r.goal, r.goal_at, r.bad = free(q, (q.mode == 1) and up or 1e4, (q.mode == 1) and 1e4 or down, 0, 40) or 0, now, nil;
                        if (r.fold or abs(r.goal - (r.lift or r.goal)) > px(NUDGE) * 2) then r.lift, r.veil = r.goal, 1; end   -- (faded in there)
                    end
                else r.bad = nil; end
                r.fold = false;
            elseif (new or r.fold == nil) then
                local l = nil;
                if (not q.tuck or q.now) then l = free(q, up, down, 2); end
                r.goal, r.goal_at, r.bad, r.good, r.far = l or 0, now, nil, nil, nil;
                r.fold, r.fold_at, r.on_at = l == nil, now, now;
            elseif (not r.fold) then
                local by = blocked(q, r.goal, -px(5), -px(3));
                if (q.tuck and not q.now and not r.far and now - (r.came or -9) > REST) then r.fold, r.fold_at, r.good = true, now, nil;   -- (it would lie on the enemy you look at)
                elseif (by ~= nil) then
                    if (r.bad == nil or now < r.bad) then r.bad = now; end
                    local other = PR[by / 4 + 1];
                    if (other.came ~= nil and now - other.came < 0.3) then r.fold, r.fold_at, r.good = true, now, nil;   -- (it makes room for that one at once)
                    -- (half of it under the other: at once, those two can't be read; the dev's shot of a sleep on a big pull, 12-28)
                    elseif (q.spare and now - r.bad > SOON and now - r.bad <= OUT * 0.5 and blocked(q, r.goal, -(q.hl + q.hr) * 0.25, -(q.up + q.down) * 0.25) ~= nil) then r.fold, r.fold_at, r.good = true, now, nil;
                    elseif (now - r.bad > OUT * 0.5) then
                        local l = (now - r.goal_at > STAY) and free(q, up, down, 0) or nil;
                        if (l ~= nil and abs(l - r.goal) < px(NUDGE)) then r.goal, r.goal_at, r.bad = l, now, nil;
                        elseif (now - r.bad > OUT) then r.fold, r.fold_at, r.good = true, now, nil; end
                    end
                else
                    r.bad = nil;
                    -- (where it could be right at its head again, or near it when it stands far off: once, and slowly)
                    local l = nil;
                    if (r.goal ~= 0 and now - r.goal_at > STAY) then
                        if (r.far) then l = free(q, up, down, px(5)); if (l ~= nil and on_shown(q, l, c)) then l = nil; end elseif (blocked(q, 0, px(6), px(3)) == nil) then l = 0; end
                    end
                    if (l ~= nil) then
                        if (r.back_at == nil or now < r.back_at) then r.back_at = now; end
                        if (now - r.back_at > 1.2) then if (abs(l - r.lift) > px(NUDGE) * 2) then r.lift, r.veil = l, 1; end   -- (not across the others: faded in there)
                            r.goal, r.goal_at, r.back_at, r.far = l, now, nil, nil; end
                    else r.back_at = nil; end
                end
            else
                local l = free(q, up, down, px(5));
                if (l == nil or (q.tuck and not q.now) or (not q.now and (on_chip(q, l) or on_shown(q, l, c)))) then r.good = nil;
                else
                    if (r.good == nil or now < r.good) then r.good = now; end
                    if (q.now or (now - r.good > (q.soon and 0.5 or IN) and now - r.fold_at > (q.soon and 0.8 or REST))) then
                        r.came = now;
                        r.fold, r.on_at, r.goal, r.goal_at, r.lift, r.bad, r.good, r.far = false, now, l, now, l, nil, nil, nil;
                    end
                end
            end
            if (not r.fold and (r.bad == nil or q.must or q.fix)) then take(q, r.goal); end
            local g = q.g;
            if (g ~= nil) then if (r.fold) then g.out = g.out + 1; elseif (r.far) then g.fars = g.fars + 1; end end
        end
    end
    -- two of a fight without a place: both fold. The only one: the next free place, however far
    for k = 1, c do
        local q = all[k];
        local r, g = q.r, q.g;
        if (g ~= nil and not q.own) then
            if (r.far and not r.fold and g.out + g.fars > 1) then r.fold, r.far, r.fold_at, r.good = true, nil, now, nil;
            elseif (r.fold and g.out + g.fars == 1) then
                local up, low = min((q.mode == 1) and px(4) or px(FAR), q.y - q.up - 4), min(px(FAR), (sh or 1e4) - q.y - q.down - 4);
                local l = free(q, up, low, 2, 30) or free(q, 1e4, 1e4, 0, 60) or 0;
                if ((r.veil or 1) > 0.9 or r.lift == nil or abs(l - r.lift) > px(NUDGE) * 2) then r.lift, r.veil = l, 1; end   -- (not across the others: faded in there)
                r.fold, r.far, r.goal, r.goal_at, r.bad, r.good, r.on_at = false, true, l, now, nil, nil, r.on_at or now;
                take(q, l);
            end
        end
    end
    for k = 1, c do
        local q = all[k];
        local r = q.r;
        if (not q.own) then
            local new = q.new;
            if (r.lift == nil or new) then r.lift = r.goal; else r.lift = r.lift + max(-most, min(most, (r.goal - r.lift) * ease)); end
            if (abs(r.goal - r.lift) < 0.3) then r.lift = r.goal; end
            local v = r.fold and 1 or 0;
            r.veil = new and v or (r.veil or 0) + max(-dt * 6, min(dt * 6, v - (r.veil or 0)));
            q.lift = r.lift;
        end
        r.seen_crowd, q.back = true, false;
        q.gone = (r.veil or 0) > 0.5;
    end
end

-- Room for w x h px beside a plate's name, its bottom px `up` over the plate's: 1 right, -1 left, 0 neither. first: the side to try
-- first. Every plate counts, with what is written beside it already (q.tx1, q.tx2).
function C.side(Q, n, q, w, h, up, first)
    local x, y2 = q.x + q.dx, q.y - q.lift - up;
    for t = 0, 1 do
        local s = (t == 0) and first or -first;
        local x1 = (s > 0) and (x + q.half + q.iw + 7) or (x - q.hl - 4 - w);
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
