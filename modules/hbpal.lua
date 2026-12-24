--[[
* MeebUI hotbars: which palette is on and how to switch it, shown at the bar itself (dev 12-24: a crossbar palette
* switched by accident, and nothing said how to go back). Only for a bar with two palettes or more.
*
*   hotbar ....... a small tag '< Nuke 2/3 >' beside the bar: click > or < , or the name for the Palettes window
*                  (modules/hbpalwin.lua). Only up while Ctrl, Alt or a crossbar
*                  trigger is held (H.keys_held, what brings idle bars back), a moment after, while the mouse is on
*                  it and just after a switch (dev 12-24: not always up). It takes the first free spot of above,
*                  below, right, left (snap.taken: no other MeebUI window there), so the bar never moves for it. None
*                  free: over a meebChat window beside the bar, in front of it.
*   crossbar ..... the name on the left chip; while L2 or R2 is held its chip says the button that switches, and after
*                  a switch a line over the bar says how to go back (the bar's own buttons: pad.control).
*   both ......... right-click a slot > Palettes... or Palette (modules/hotbar.lua slot_menu)
* Off: Hotbars > Look > Palette name and switch (S.pal_tag).
--]]

local bit   = require('bit');
local imgui = require('imgui');
local theme = require('modules/theme');
local snap  = require('modules/snap');
local pad   = require('modules/pad');
local W     = require('modules/widgets');
local DL    = theme.DL;

local P = {};
local H = nil;   -- modules/hotbar.lua's internals
local C = nil;   -- its colours
function P.init(h) H, C = h, h.C; return P; end

local FLASH, NOTICE = 2.5, 5;   -- s: the name lit after a switch, the line over a crossbar
local LINGER = 1.5;             -- s: the hotbar tag stays this long after the key is let go
local st = {};                  -- bar id -> { at, dir, how } the last switch; { spot, t, x, y, w, h, seen } the tag's place
local V1, V2, V0, VM, VT = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 }, { 8, 6 };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav,
    ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoMove);

local function state(b)
    local s = st[b.id];
    if (s == nil) then s = {}; st[b.id] = s; end
    return s;
end
local function on() return H.store().pal_tag ~= false; end
local function btn(k) return ((pad.control(k) or '?'):gsub('_', ' ')); end

-- a palette change on bar b, saved by the caller. dir: -1 / 1 by the controller; how: 'weapon' (follows the weapon)
function P.changed(b, dir, how)
    local s = state(b);
    s.at, s.dir, s.how = os.clock(), dir, how;
    if (how ~= 'weapon') then H.used(); end   -- (Hide when idle: shown, so the new name is seen)
end
-- palette i on bar b; false when it is on already or there is none
function P.set(b, i, dir)
    local js = H.job_store(b);
    if (js.pals[i] == nil or js.pal == i) then return false; end
    js.last, js.pal = js.pal, i;   -- (hb pal <bar> last goes back to it)
    P.changed(b, dir);
    H.save();
    return true;
end
function P.step(b, dir)
    local js = H.job_store(b);
    return P.set(b, (js.pal - 1 + dir) % #js.pals + 1, dir);
end

-- 'Nuke 2/3' (made again only when something in it changes)
function P.label(b)
    local js, s = H.job_store(b), state(b);
    local n = js.pals[js.pal].name;
    if (s.l_n ~= n or s.l_i ~= js.pal or s.l_c ~= #js.pals) then
        s.l_n, s.l_i, s.l_c = n, js.pal, #js.pals;
        s.label = ('%s %d/%d'):format((#n > 18) and (n:sub(1, 16) .. '..') or n, js.pal, #js.pals);
    end
    return s.label;
end
function P.lit(b, now)
    local at = state(b).at;
    return at ~= nil and now - at < FLASH and on();
end

-- Crossbar: what follows the set's name on a half's chip. Only L2 alone / R2 alone switch (modules/pad.lua trigger).
function P.chip(b, side, mode, binding)
    if (#H.job_store(b).pals < 2) then return ''; end
    local t = (side == 1) and ('   ' .. P.label(b)) or '';
    if (on() and not binding and mode == side) then
        t = t .. ((side == 1) and ('   +%s: previous'):format(btn('PreviousPalette'))
            or ('   +%s: next palette'):format(btn('NextPalette')));
    end
    return t;
end
-- the line over a bar just after a switch: nil when there is none to show
function P.notice(b, now)
    local s = state(b);
    if (s.at == nil or now - s.at >= NOTICE or s.how == 'weapon' or not on()) then return nil; end
    local js = H.job_store(b);
    if (#js.pals < 2) then return nil; end
    local t = ('Palette: %s (%d of %d)'):format(js.pals[js.pal].name, js.pal, #js.pals);
    if (s.dir == 1) then t = t .. ('   to go back: hold %s, tap %s'):format(btn('ComboLeft'), btn('PreviousPalette'));
    elseif (s.dir == -1) then t = t .. ('   to go back: hold %s, tap %s'):format(btn('ComboRight'), btn('NextPalette')); end
    return t;
end

-- the right-click menu's part
function P.menu(b)
    local js = H.job_store(b);
    imgui.Separator();
    if (imgui.MenuItem('Palettes: make, rename, delete...###hbpal_win')) then H.palwin.open(b); end
    if (#js.pals < 2) then return; end
    if (imgui.BeginMenu(('Palette: %s###hbpal_menu'):format(P.label(b)))) then
        for i, p in ipairs(js.pals) do
            if (imgui.MenuItem(('%s##hbpal%d'):format(p.name, i), nil, js.pal == i)) then P.set(b, i); end
        end
        if (b.cross) then
            imgui.Separator();
            imgui.TextDisabled(('Next: hold %s, tap %s'):format(btn('ComboRight'), btn('NextPalette')));
            imgui.TextDisabled(('Previous: hold %s, tap %s'):format(btn('ComboLeft'), btn('PreviousPalette')));
        end
        imgui.EndMenu();
    end
end

-- Hotbar tag: where it fits. r = the bar's window rect { x1, y1, x2, y2 }
local function spot(k, r, w, h)
    if (k == 1) then return r[1] + 4, r[2] - h + 2;
    elseif (k == 2) then return r[1] + 4, r[4] - 2;
    elseif (k == 3) then return r[3], r[2] + 4; end
    return r[1] - w, r[2] + 4;
end
-- Over a meebChat window, by its full box: idle, the chat shrinks or hides and leaves room, then grows back as soon as
-- the mouse is in that box, so a tag put in the room was gone before it could be clicked (dev 12-24).
local function on_chat(x, y, w, h)
    local ok, rs = pcall(function () return require('modules/goomchat').rects(); end);
    if (not ok or type(rs) ~= 'table') then return false; end
    for _, c in ipairs(rs) do
        if (x < c[1] + c[3] and c[1] < x + w and y < c[2] + c[4] and c[2] < y + h) then return true; end
    end
    return false;
end
-- 0: nothing there; 1: only a meebChat window (it always stays behind the tag: NoBringToFrontOnFocus); nil: no room
local function room(b, k, r, w, h, now)
    local x, y = spot(k, r, w, h);
    local d = imgui.GetIO().DisplaySize;
    if (x < 0 or y < 0 or x + w > d.x or y + h > d.y) then return nil; end
    if (snap.taken(x, y, w, h, 'hb_' .. b.id, true)) then return nil; end
    for id, o in pairs(st) do   -- another bar's tag
        if (id ~= b.id and o.seen ~= nil and now - o.seen < 0.3 and x < o.x + o.w and o.x < x + w
            and y < o.y + o.h and o.y < y + h) then return nil; end
    end
    return on_chat(x, y, w, h) and 1 or 0;
end
-- the spot to use: the one it has while nothing else is there, else the first free one, else one over the chat
local function pick(b, cur, r, w, h, now)
    local have = cur and room(b, cur, r, w, h, now);
    if (have == 0) then return cur; end
    local over = have and cur or nil;
    for k = 1, 4 do
        local c = room(b, k, r, w, h, now);
        if (c == 0) then return k; end
        if (c == 1 and over == nil) then over = k; end
    end
    return over;
end

function P.tag(b, r, now)
    local js = H.job_store(b);
    if (#js.pals < 2 or not on()) then return; end
    local s = state(b);
    local mx, my = imgui.GetMousePos();
    local under = s.spot ~= nil and s.seen ~= nil and now - s.seen < 0.3   -- the mouse is on the tag
        and mx >= s.x - 6 and mx < s.x + s.w + 6 and my >= s.y - 6 and my < s.y + s.h + 6;
    if (under or H.keys_held()) then s.up = now; end
    local switched = s.at ~= nil and now - s.at < FLASH and s.how ~= 'weapon';
    if (not switched and (s.up == nil or now - s.up > LINGER)) then return; end
    local fp = theme.font_push(0.85 * (tonumber(b.scale) or 1.0));
    local fs = imgui.GetFontSize();
    local t = P.label(b);
    local aw = math.floor(fs * 1.4);   -- each arrow's room, the part of the tag that clicks as it
    local tw = imgui.CalcTextSize(t) or 0;
    local w, h = math.floor(tw + aw * 2 + 0.5), fs + 4;
    -- its place, looked at 4 times a second; never moved away from under the mouse
    if (s.t == nil or now - s.t > 0.25 or s.t_w ~= w) then
        s.t, s.t_w = now, w;
        if (not under) then s.spot = pick(b, s.spot, r, w, h, now); end
    end
    if (s.spot == nil) then   -- no room beside the bar: a line over it just after a switch, and the slot menu
        s.seen = nil;
        local n = P.notice(b, now);
        if (n ~= nil) then P.line(n, r[1] + 4, r[2] + 2, fs); end
        theme.font_pop(fp);
        return;
    end
    local x, y = spot(s.spot, r, w, h);
    s.x, s.y, s.w, s.h, s.seen = x, y, w, h, now;
    V1[1], V1[2], V2[1], V2[2] = x, y, w, h;
    imgui.SetNextWindowPos(V1, ImGuiCond_Always);
    imgui.SetNextWindowSize(V2, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, V0);
    imgui.PushStyleVar(ImGuiStyleVar_WindowMinSize, VM);   -- (imgui's 32 px minimum would cover the slots)
    s.wid = s.wid or ('##meebui_hbpal_' .. b.id);
    if (imgui.Begin(s.wid, nil, FLAGS)) then
        V1[1], V1[2] = w, h;
        local hit = imgui.InvisibleButton('##tag', V1);
        local hot = imgui.IsItemHovered();
        local back, fwd = mx < x + aw, mx >= x + w - aw;
        if (hit) then if (back or fwd) then P.step(b, back and -1 or 1); else H.palwin.open(b); end end
        if (hot) then H.used(); end
        local lit = P.lit(b, now);
        local dl = imgui.GetWindowDrawList();
        V1[1], V1[2], V2[1], V2[2] = x, y, x + w, y + h;
        DL.AddRectFilled(dl, V1, V2, lit and C.drop or C.band, 3);
        local key, txt = lit and 0xFF101010 or C.key, lit and 0xFF101010 or C.txt;
        local pick = lit and 0xFF101010 or C.pick;
        V1[2] = y + 2;
        V1[1] = x + aw * 0.35;
        DL.AddText(dl, V1, (hot and back) and pick or key, '<');
        V1[1] = x + aw;
        DL.AddText(dl, V1, (hot and not back and not fwd) and pick or txt, t);
        V1[1] = x + aw + tw + aw * 0.3;
        DL.AddText(dl, V1, (hot and fwd) and pick or key, '>');
        if (hot) then
            imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, VT);   -- (the tooltip's own)
            W.hover(('%s: palette %s, %d of %d.\nClick > for the next one, < for the one before, or the name to '
                .. 'make, rename or delete palettes.\nOn a key: /bind ^up /meebui hb pal %d next%s'):format(b.name,
                js.pals[js.pal].name, js.pal, #js.pals, b.id,
                b.wpal and '\nIt also switches by itself with your main weapon.' or ''));
            imgui.PopStyleVar(1);
        end
    end
    imgui.End();
    imgui.PopStyleVar(2);
    theme.font_pop(fp);
end

-- text on a dark box in front of everything, its bottom at y
function P.line(t, x, y, fs)
    local fl = imgui.GetForegroundDrawList();
    local tw = imgui.CalcTextSize(t) or 0;
    V1[1], V1[2], V2[1], V2[2] = x - 6, y - fs - 6, x + tw + 6, y;
    DL.AddRectFilled(fl, V1, V2, C.band, 4);
    DL.AddRect(fl, V1, V2, C.pick, 4, 0, 1);
    theme.text_outlined(fl, x, y - fs - 3, C.pick, t);
end

return P;
