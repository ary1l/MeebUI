--[[
* MeebUI: meeb's windows make room for each other (dev 12-27: "more care in ensuring meebmenus dont run over each other
* like items menu and chatlogs etc"). The one place that decides where a meeb menu is drawn.
*
* A menu says where it wants to be, just before snap.pre:   snap.spot(x, y);   snap.pre(id, true);
* It is drawn there, or at the nearest clear place while that place would cover something:
*   never covered .... meebChat's windows (their full size, also while shrunk or faded out) and the battle log (AAEV),
*                      meeb menus opened before it, the game's own gil, typing and trade windows, the screen's edges
*   if it can ....... the HUD (hotbars, target bar, party lists, timers, minimap...): counted when it opens, and only as
*                      far as a short move clears it. A HUD part it was dropped on in Move windows is left out.
* Who gives way: HUD parts and meebChat never move. Of two menus the one opened later moves. With no clear place left it
* takes the one that covers least, game windows first to stay clear, then menus, then chat, then the HUD.
* While it is open it stays where it is drawn: it moves only when something it must not cover comes over it, when it grows
* onto such a thing, or back to its own place once that is clear again. Nothing is saved: the saved place stays as it was.
* Cost: a few number compares a frame per open menu; places are worked out only when one of the things above changed.
* Off: settings menu_room = false (/mui room). Not used while Move windows is on or the window is dragged.
--]]

local imgui = require('imgui');
local theme = require('modules/theme');

local M = {};
local rects, covers = {}, {};   -- modules/snap.lua's (S.note, S.cover)
local cfg = nil;
function M.bind(r, c) rects, covers = r, c; end
function M.set_cfg(t) cfg = t; end
function M.on() return cfg ~= nil and cfg.menu_room ~= false; end

local STALE = 0.3;              -- as snap.lua: a rect not noted for this long is gone
local REACH = 1200;             -- how far (px) a HUD part wholly covered may push a menu; less for less
local W_GAME, W_MENU, W_CHAT = 100, 10, 3;
local STRIP = 'aaev_strip';     -- the battle log's one-line strip: a HUD part (modules/aaev.lua; also a rect while in the target bar)
local st = {};                  -- id -> a menu's state: seq (order opened), t, n (frames), x, y (nil: at its own place)
local hist = {};                -- id -> { w, h, ui }: the largest it was this session, so a menu that moved has room to grow
local last = {};                -- id -> { hx, hy, x, y }: where it went when it last had to move, so it opens there again
local gen, seq = 0, 0;          -- gen: something that must not be covered came, went, moved or changed size
local floor, max, min, abs = math.floor, math.max, math.min, math.abs;

local function is_chat(id) return type(id) == 'string' and id:sub(1, 8) == 'goomchat'; end
-- snap.lua S.note: this rect changed. Counts for menus and meebChat's windows only.
function M.touched(id, r)
    if (r.hard == nil) then r.hard = is_chat(id); end
    if (r.hard) then gen = gen + 1; end
end

----------------------------------------------------------------------------------------------------
-- The game's own windows that have to stay readable: number and text entry with the gil beside it (at once: gil was once
-- bid blind, 12-27), the trade windows with the game's bag list (once up for a moment: meeb may be hiding them).
local NOW = { ['moneyctr'] = true, ['stringdl'] = true, ['keypad3 '] = true, ['passinpu'] = true };
local LATE = { ['trade   '] = true, ['gift    '] = true, ['handover'] = true };
local ALL = { ['money   '] = true, ['inventor'] = true };
for k in pairs(NOW) do ALL[k] = true; end
for k in pairs(LATE) do ALL[k] = true; end
local gout, since = {}, {};
local game = { n = 0, at = -1 };
local function poll(now, dw, dh)
    if (now - game.at < 0.05) then return; end
    game.at = now;
    local U = package.loaded['modules/ui'];
    local ok, n = false, 0;
    if (U ~= nil and U.game_windows ~= nil) then ok, n = pcall(U.game_windows, ALL, gout, false, false); end
    n = (ok and tonumber(n)) or 0;
    local entry, trade = false, false;
    for id in pairs(since) do since[id].up = false; end
    for i = 0, n - 1 do
        local id = gout[i * 5 + 1];
        local s = since[id];
        if (s == nil) then s = { t = now }; since[id] = s; end
        s.up = true;
        if (NOW[id]) then entry = true; elseif (LATE[id] and now - s.t >= 0.25) then trade = true; end
    end
    for id, s in pairs(since) do if (not s.up) then since[id] = nil; end end
    local k = 0;
    local changed = false;
    local function keep(x, y, w, h)
        k = k + 1;
        local g = game[k];
        if (g == nil) then g = { x = 0, y = 0, w = 0, h = 0 }; game[k] = g; changed = true; end
        if (abs(g.x - x) > 2 or abs(g.y - y) > 2 or abs(g.w - w) > 2 or abs(g.h - h) > 2) then
            g.x, g.y, g.w, g.h, changed = x, y, w, h, true;
        end
    end
    for i = 0, n - 1 do
        local o = i * 5;
        local id = gout[o + 1];
        if ((NOW[id]) or (LATE[id] and trade) or (id == 'money   ' and (entry or trade)) or (id == 'inventor' and trade)) then
            local x, y = gout[o + 2] * dw - 4, gout[o + 3] * dh - 4;
            local w, h = (gout[o + 4] - gout[o + 2]) * dw + 8, (gout[o + 5] - gout[o + 3]) * dh + 8;
            keep(x, y, w, h);
        end
    end
    -- meeb's number / text box, which sits on the game's (modules/askwin.lua)
    local ask = package.loaded['modules/askwin'];
    if (ask ~= nil and ask.w ~= nil and now - ask.at <= STALE) then keep(ask.x, ask.y, ask.w, ask.h); end
    if (changed or k ~= game.n) then game.n = k; gen = gen + 1; end
    -- a menu or chat window that closed
    for _, r in pairs(rects) do
        if (r.hard) then
            local live = now - (r.at or -1) <= STALE;
            if (live ~= r.live) then r.live = live; gen = gen + 1; end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- what is on screen now, for one menu: OB[1..n] = { x, y, w, h, k (weight; 0: HUD) }
local OB = {};
local function add(n, x, y, w, h, k)
    if (x == nil or w == nil or h == nil or w <= 0 or h <= 0) then return n; end
    n = n + 1;
    local o = OB[n];
    if (o == nil) then o = {}; OB[n] = o; end
    o.x, o.y, o.w, o.h, o.k = x, y, w, h, k;
    return n;
end
local function gather(id, s, now, hud)
    local n = 0;
    for i = 1, game.n do local g = game[i]; n = add(n, g.x, g.y, g.w, g.h, W_GAME); end
    local gc = package.loaded['modules/goomchat'];
    if (gc ~= nil and type(gc.rects) == 'function') then   -- their full size (shrunk or faded out: they grow back)
        local ok, rs = pcall(gc.rects);
        if (ok and type(rs) == 'table') then for _, r in ipairs(rs) do n = add(n, r[1], r[2], r[3], r[4], W_CHAT); end end
    end
    local okd = hud and type(cfg.menu_room_ok) == 'table' and cfg.menu_room_ok[id] or nil;
    for oid, r in pairs(rects) do
        if (oid ~= id and r.at ~= nil and now - r.at <= STALE) then
            local m = st[oid];
            if (m ~= nil) then
                if (m.seq < s.seq) then n = add(n, r.x, r.y, r.w, r.h, W_MENU); end
            elseif (is_chat(oid)) then n = add(n, r.x, r.y, r.w, r.h, W_CHAT);   -- (expanded: larger than its own size)
            elseif (hud and not (type(okd) == 'table' and okd[r.g or oid])) then n = add(n, r.x, r.y, r.w, r.h, 0); end
        end
    end
    for oid, r in pairs(covers) do
        if (r.at ~= nil and now - r.at <= STALE and oid ~= 'gui') then
            if (oid ~= STRIP) then n = add(n, r.x, r.y, r.w, r.h, W_CHAT);   -- (the battle log's windows)
            elseif (hud and not (rects[oid] ~= nil and now - (rects[oid].at or -1) <= STALE) and not (type(okd) == 'table' and okd[oid])) then
                n = add(n, r.x, r.y, r.w, r.h, 0);
            end
        end
    end
    return n;
end
-- covered at x, y: hard (weighted share of what must not be), soft (share of HUD parts). 2 px of touching is none.
local function cover(n, x, y, w, h, all)
    local hard, soft = 0, 0;
    for i = 1, n do
        local o = OB[i];
        local cw, ch = min(x + w, o.x + o.w) - max(x, o.x), min(y + h, o.y + o.h) - max(y, o.y);
        if (cw > 2 and ch > 2) then
            local part = cw * ch / min(w * h, o.w * o.h);
            if (o.k > 0 or all) then hard = hard + (o.k > 0 and o.k or 1) * (0.05 + part); else soft = soft + 0.05 + part; end
        end
    end
    return hard, soft;
end
local CX, CY = {}, {};
-- the nearest place to hx, hy with the least covered; all: the HUD counts as never covered too. Returns x, y, hard.
local search;
search = function (n, hx, hy, w, h, dw, dh, all, tight)
    local gap = tight and 0 or theme.px(6);
    local ex, ey = max(0, dw - w), max(0, dh - h);   -- the last place still on screen
    hx, hy = max(0, min(hx, ex)), max(0, min(hy, ey));
    local nx, ny = 3, 3;
    CX[1], CX[2], CX[3], CY[1], CY[2], CY[3] = hx, 0, ex, hy, 0, ey;
    for i = 1, n do
        local o = OB[i];
        local a, b = o.x - w - gap, o.x + o.w + gap;
        if (a >= 0) then nx = nx + 1; CX[nx] = a; end
        if (b <= ex) then nx = nx + 1; CX[nx] = b; end
        a, b = o.y - h - gap, o.y + o.h + gap;
        if (a >= 0) then ny = ny + 1; CY[ny] = a; end
        if (b <= ey) then ny = ny + 1; CY[ny] = b; end
    end
    local reach = theme.px(REACH);
    local bx, by, bh, bs = hx, hy, nil, nil;
    for i = 1, nx do
        local dx = abs(CX[i] - hx);
        for j = 1, ny do
            local far = dx + abs(CY[j] - hy);
            if (bh == nil or bh > 0 or far < bs) then   -- (farther than the best clear one: no need to look)
                local hard, soft = cover(n, CX[i], CY[j], w, h, all);
                local sc = far + reach * soft;
                if (bh == nil or hard < bh - 1e-6 or (hard <= bh + 1e-6 and sc < bs)) then bx, by, bh, bs = CX[i], CY[j], hard, sc; end
            end
        end
    end
    if (bh > 0 and not tight) then   -- (a gap between them is worth less than a clear place)
        local x, y, left = search(n, hx, hy, w, h, dw, dh, all, true);
        if (left < bh) then return x, y, left; end
    end
    return floor(bx + 0.5), floor(by + 0.5), bh;
end

----------------------------------------------------------------------------------------------------
-- A menu is about to be drawn and wants hx, hy (nil: its place can't be changed; it still counts for the others).
-- Returns the place to draw it at, or nil: its own.
function M.pre(id, hx, hy)
    local now = os.clock();
    local s = st[id];
    if (s == nil or now - s.t > STALE) then
        seq = seq + 1;
        s = { seq = seq, n = 0 };
        st[id] = s;
    end
    s.t, s.n = now, s.n + 1;
    M.at = now;
    local r = rects[id];
    if (r ~= nil) then r.hard = true; end
    if (hx == nil or r == nil) then return nil; end   -- (r nil: never drawn; ImGui shows a new window from its second frame)
    local d = imgui.GetIO().DisplaySize;
    if (d == nil or d.x <= 0 or d.y <= 0) then return nil; end
    poll(now, d.x, d.y);
    -- its size: the largest since it opened (the first frame still has the last opening's)
    local grew = false;
    if (s.n <= 2) then grew = s.w ~= r.w or s.h ~= r.h; s.w, s.h = r.w, r.h;
    elseif (r.w > s.w + 1 or r.h > s.h + 1) then s.w, s.h, grew = max(s.w, r.w), max(s.h, r.h), true; end
    local off = s.hx == nil or abs(s.hx - hx) > 8 or abs(s.hy - hy) > 8 or s.dw ~= d.x or s.dh ~= d.y;
    local settle = s.n == 3;   -- (the party lists note their place once a menu is up)
    if (not grew and not off and not settle and s.gen == gen) then return s.x, s.y; end
    s.gen, s.dw, s.dh = gen, d.x, d.y;
    if (off) then s.hx, s.hy = hx, hy; end
    local first = s.n <= 3 or off;
    local w, h = s.w, s.h;
    if (not first) then
        -- open: stays put while clear, back to its own place once that is
        local n = gather(id, s, now, false);
        local out = hx < 0 or hy < 0 or hx + w > d.x or hy + h > d.y;
        local home = not out and cover(n, hx, hy, w, h) == 0;
        if (s.x == nil and home) then return nil; end
        if (s.x ~= nil and cover(n, s.x, s.y, w, h) == 0 and s.x + w <= d.x and s.y + h <= d.y and not (home and s.pushed)) then
            return s.x, s.y;
        end
        if (home and s.pushed) then s.x, s.y, s.pushed = nil, nil, false; return nil; end
    end
    local n = gather(id, s, now, true);
    local hard, soft = cover(n, hx, hy, w, h);
    s.pushed = hard > 0;
    if (hard == 0 and soft == 0 and hx >= 0 and hy >= 0 and hx + w <= d.x and hy + h <= d.y) then
        s.x, s.y = nil, nil;
        return nil;
    end
    local x, y, left = nil, nil, 1;
    local g, p = hist[id], last[id];
    if (hard > 0 and g ~= nil and g.ui == theme.ui_scale and (g.w > w or g.h > h)) then   -- with room for its largest, if there is any
        x, y, left = search(n, hx, hy, max(w, g.w), max(h, g.h), d.x, d.y);
    end
    if (left > 0) then x, y, left = search(n, hx, hy, w, h, d.x, d.y); end
    -- where it last went, when that is clear and about as near (a timer more or less doesn't move it between openings)
    if (p ~= nil and abs(p.hx - hx) <= 8 and abs(p.hy - hy) <= 8 and p.x + w <= d.x and p.y + h <= d.y
        and abs(p.x - hx) + abs(p.y - hy) <= abs(x - hx) + abs(y - hy) + theme.px(80)) then
        local ph, ps = cover(n, p.x, p.y, w, h);
        if (ph == 0 and ps == 0) then x, y, left = p.x, p.y, 0; end
    end
    if (abs(x - hx) <= 1 and abs(y - hy) <= 1) then x, y = nil, nil; end
    s.x, s.y = x, y;
    if (x ~= nil and left == 0) then last[id] = { hx = hx, hy = hy, x = x, y = y }; end
    return x, y;
end
-- after it was drawn (snap.lua S.post): its largest size this session
function M.post(id, w, h)
    local s = st[id];
    if (s == nil or s.n <= 2) then return; end
    local g = hist[id];
    if (g == nil or g.ui ~= theme.ui_scale) then hist[id] = { w = w, h = h, ui = theme.ui_scale };
    else g.w, g.h = max(g.w, w), max(g.h, h); end
end
-- dragged, or Move windows on: its own place, worked out again afterwards
function M.hold(id)
    local s = st[id];
    if (s ~= nil) then s.hx, s.x, s.y = nil, nil, nil; end
end
-- drawn away from its own place now (a window that saves where it is drawn must not save that)
function M.shifted(id) return st[id] ~= nil and st[id].x ~= nil; end
-- a meeb menu was up within the last second (the party lists note their place then)
function M.busy() return M.at ~= nil and os.clock() - M.at < 1; end
-- Dropped at x, y in Move windows: the HUD parts under it are fine there from now on (ids; a group by its name).
-- Returns true when the note changed.
function M.dropped(id, x, y, w, h)
    if (cfg == nil or st[id] == nil or x == nil) then return false; end
    local now, on = os.clock(), nil;
    for oid, r in pairs(rects) do
        if (oid ~= id and st[oid] == nil and not is_chat(oid) and r.at ~= nil and now - r.at <= STALE
            and min(x + w, r.x + r.w) - max(x, r.x) > 2 and min(y + h, r.y + r.h) - max(y, r.y) > 2) then
            on = on or {};
            on[r.g or oid] = true;
        end
    end
    local c = covers[STRIP];
    if (c ~= nil and c.at ~= nil and now - c.at <= STALE and min(x + w, c.x + c.w) - max(x, c.x) > 2 and min(y + h, c.y + c.h) - max(y, c.y) > 2) then
        on = on or {};
        on[STRIP] = true;
    end
    local all = type(cfg.menu_room_ok) == 'table' and cfg.menu_room_ok or nil;
    local old = all ~= nil and all[id] or nil;
    local same = (old == nil) == (on == nil);
    if (same and on ~= nil) then
        for k in pairs(on) do if (old[k] ~= true) then same = false; end end
        for k in pairs(old) do if (on[k] == nil) then same = false; end end
    end
    if (same) then return false; end
    if (all == nil) then all = {}; cfg.menu_room_ok = all; end
    all[id] = on;
    return true;
end
-- A clear place for one of the game's own windows (px), which every MeebUI window would cover: nearest to x, y.
function M.free(x, y, w, h)
    local d = imgui.GetIO().DisplaySize;
    if (d == nil or d.x <= 0 or d.y <= 0) then return x, y; end
    local n = gather(nil, { seq = math.huge }, os.clock(), true);
    return search(n, x, y, w, h, d.x, d.y, true);
end
function M.gen() return gen; end
-- the game's number or typing box (or its trade windows) is up and this rect lies over it: an expanded meebChat window
-- goes back to its own size meanwhile (goomchat.lua)
function M.over_game(x, y, w, h)
    local d = imgui.GetIO().DisplaySize;
    if (d == nil or d.x <= 0 or d.y <= 0) then return false; end
    poll(os.clock(), d.x, d.y);
    for i = 1, game.n do
        local g = game[i];
        if (x < g.x + g.w and g.x < x + w and y < g.y + g.h and g.y < y + h) then return true; end
    end
    return false;
end

-- /mui room [on|off|list]
function M.command(a, say)
    if (cfg == nil) then return; end
    a = a and a:lower() or nil;
    if (a == 'list') then M.report(say); return; end
    if (a == 'on' or a == 'off') then cfg.menu_room = (a == 'on'); else cfg.menu_room = (cfg.menu_room == false); end
    pcall(require('settings').save, 'bar');
    say(cfg.menu_room and 'meeb menus make room for meebChat and each other.'
        or 'meeb menus open where they are placed, even over meebChat or each other.');
end
-- each open menu, where it wants to be and where it is
function M.report(say)
    local now, any = os.clock(), false;
    for id, s in pairs(st) do
        if (now - s.t <= STALE) then
            any = true;
            say(('%s: place %s,%s size %sx%s, %s'):format(tostring(id), tostring(s.hx), tostring(s.hy), tostring(s.w), tostring(s.h),
                (s.x ~= nil) and ('drawn at %d,%d'):format(s.x, s.y) or 'drawn there'));
        end
    end
    if (not any) then say('No meeb menu is open.'); end
end

return M;
