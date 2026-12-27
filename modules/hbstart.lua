--[[
* MeebUI hotbars: the box on a bar that turns it off, moves it and sets it up (dev 12-25: a new character's empty
* hotbar sat on screen and nothing on it said how to move or remove it).
*
*   first use .... on the first bar that is on, while this character never put anything on a bar, on any job:
*                  Move and resize / Add actions / Turn it off, and Hide this (S.start_ok). The first action ends it.
*   moving ....... H.moving = bar id: that bar alone is unlocked (hotbar.lua locked(b)), with its rows and size, until
*                  Done. From the box, a slot's right-click menu and the Hotbars page.
*   turned off ... in the bar's old place for OFF_S: how to turn it back on, and Put it back. Chat says it too.
* /meebui hb on | off [bar], /meebui hb setup [bar]: modules/hotbar.lua M.command -> P.command.
* P.used(bar): false while the bar never held an action; its keys are the game's until then.
* The bar's slots, keys and palettes are never changed here; a bar turned off is kept (b.on = false).
--]]

local bit   = require('bit');
local imgui = require('imgui');
local chat  = require('chat');
local snap  = require('modules/snap');
local W     = require('modules/widgets');

local P = {};
local H = nil;   -- modules/hotbar.lua's internals
function P.init(h) H = h; return P; end

local OFF_S = 30;            -- s the turned off line stays
local off = nil;             -- { id, name, x, y, till }: the bar just turned off
local want = nil;            -- bar id whose box was asked for (/meebui hb setup): this session only
local fresh = false;         -- nothing on any bar for any job, and the box not hidden (P.check, once a second)
local box = { w = 0, h = 60, key = nil, front = 0 };   -- its size last frame, what it showed
local V1 = { 0, 0 };
local FLAGS = nil;
local SIZES = { { 0.75, 'Small' }, { 1.0, 'Normal' }, { 1.25, 'Large' }, { 1.5, 'Larger' } };

local function say(s) print(chat.header(addon.name):append(chat.message(s))); end
local function find(id)
    for _, b in ipairs(H.store().bars) do if (b.id == id) then return b; end end
    return nil;
end
local function kind(b) return b.cross and 'crossbar' or 'hotbar'; end

-- any slot of any job, palette, pet or subjob layer holds something
local function any_slot(t, d)
    for k, v in pairs(t) do
        if (type(v) == 'table') then
            if (k == 'slots') then if (next(v) ~= nil) then return true; end
            elseif (d < 6 and any_slot(v, d + 1)) then return true; end
        end
    end
    return false;
end
-- anything was ever put on this bar, on any job. Until then hotbar.lua leaves its keys to the game (dev 12-25).
function P.used(b)
    local id = tostring(b.id);
    for _, t in pairs(H.store().binds) do
        if (type(t) == 'table' and type(t[id]) == 'table' and any_slot(t[id], 0)) then return true; end
    end
    return false;
end
-- none: nothing bound on the bars now (hotbar.lua F.none), looked at once a second
function P.check(none)
    local S = H.store();
    fresh = none and S.start_ok ~= true and not any_slot(S.binds, 0);
end
function P.reset() off, want, fresh, H.moving = nil, nil, false, nil; end   -- (another character)

-- the bar the box is on now: the one being moved, the one asked for, else the first one on while nothing was ever bound
local function target()
    local b = (H.moving ~= nil) and find(H.moving) or nil;
    if (b ~= nil and b.on) then return b, 'move'; end
    H.moving = nil;
    b = (want ~= nil) and find(want) or nil;
    if (b ~= nil and b.on) then return b, 'start'; end
    want = nil;
    if (fresh) then
        for _, o in ipairs(H.store().bars) do if (o.on) then return o, 'start'; end end
    end
    return nil;
end
-- a box is up: the bars don't hide as idle, and the old hint line stays away
function P.busy() return (target()) ~= nil; end

function P.move(b) H.moving = b.id; off = nil; end
function P.done() H.moving = nil; H.save(); end

-- bars off / on. What was turned off last is kept (S.off_ids), so '/meebui hb on' brings back just that.
function P.turn_off(list)
    local S = H.store();
    local ids, names = {}, {};
    for _, b in ipairs(list) do
        if (b.on) then b.on = false; ids[#ids + 1] = b.id; names[#names + 1] = b.name; end
        if (H.moving == b.id) then H.moving = nil; end
        if (want == b.id) then want = nil; end
    end
    if (#ids == 0) then return false; end
    S.off_ids = ids;
    local b = find(ids[1]);
    off = { id = b.id, name = (#ids == 1) and (b.name .. ' ' .. kind(b)) or (#ids .. ' bars'), x = b.x, y = b.y, till = os.clock() + OFF_S };
    H.save(); H.rebind();
    say(('%s: off, slots kept, keys back to the game. Back on: /mui hb on, or /mui > Hotbars.'):fmt(table.concat(names, ', ')));
    return true;
end
function P.turn_on(list)
    local n = 0;
    for _, b in ipairs(list) do if (not b.on) then b.on, n = true, n + 1; end end
    if (n == 0) then return false; end
    H.store().off_ids, off = nil, nil;
    H.save(); H.rebind();
    return true;
end
local function last_off()
    local S, out = H.store(), {};
    for _, id in ipairs(type(S.off_ids) == 'table' and S.off_ids or {}) do
        local b = find(id);
        if (b ~= nil and not b.on) then out[#out + 1] = b; end
    end
    if (#out > 0) then return out; end
    for _, b in ipairs(S.bars) do if (b.on) then return {}; end end   -- some are on: say which one
    return S.bars;
end

-- /meebui hb on | off | setup [bar id or name]
function P.command(what, who)
    local S = H.store();
    local pick = nil;
    if (who ~= nil) then
        for _, b in ipairs(S.bars) do
            if (tostring(b.id) == who or b.name:lower() == who:lower()) then pick = b; break; end
        end
        if (pick == nil) then
            local names = {};
            for _, b in ipairs(S.bars) do names[#names + 1] = ('%d %s'):fmt(b.id, b.name); end
            return ('no bar "%s" (%s)'):fmt(who, table.concat(names, ', '));
        end
    end
    if (what == 'off') then
        if (not P.turn_off(pick and { pick } or S.bars)) then return 'already off. Back on: /mui hb on'; end
        return nil;   -- (it said so)
    end
    if (what == 'on') then
        local list = pick and { pick } or last_off();
        if (P.turn_on(list)) then return (pick and pick.name or 'hotbars') .. ' on'; end
        return pick and (pick.name .. ' is on already') or 'nothing to turn back on (one bar: /mui hb on <name>)';
    end
    if (pick == nil) then for _, b in ipairs(S.bars) do if (b.on) then pick = b; break; end end end
    if (pick == nil or not pick.on) then return 'that bar is off. Turn it on: /mui hb on'; end
    want, off, H.moving = pick.id, nil, nil;
    return nil;
end

-- the slot menu's part (hotbar.lua slot_menu): any bar, any time
function P.menu(b)
    imgui.Separator();
    if (imgui.MenuItem('Move and resize this bar')) then P.move(b); end
    if (imgui.MenuItem('This bar\'s settings...')) then H.open_page(b); end
    if (imgui.MenuItem('Turn this bar off')) then P.turn_off({ b }); end
end

local function start_box(b)
    imgui.TextColored(W.accent(), fresh and ('This is your %s. It\'s empty.'):fmt(kind(b)) or ('%s (%s)'):fmt(b.name, kind(b)));
    if (W.choice('Move and resize', true, 'hbst_move')) then P.move(b); end
    W.hover(b.cross and 'Drag it where you want it and pick its size.' or 'Drag it where you want it, pick how many rows and how big.');
    imgui.SameLine();
    if (imgui.Button('Add actions##hbst_add')) then H.open_library(b); end
    W.hover('Opens the list of your spells, abilities, weapon skills and items: click a slot, then an action. '
        .. 'Or right-click any slot.');
    imgui.SameLine();
    if (imgui.Button('Turn it off##hbst_off')) then P.turn_off({ b }); end
    W.hover('Takes the bar off your screen and gives its keys back to the game. It isn\'t deleted: /mui hb on or '
        .. '/mui > Hotbars brings it back.');
    imgui.SameLine();
    if (imgui.Button('Hide this##hbst_x')) then
        if (fresh) then H.store().start_ok = true; fresh = false; H.save(); end
        want = nil;
    end
    W.hover('Keeps the bar as it is. The same choices are on a slot\'s right-click menu and on /mui > Hotbars.');
end

local function move_box(b)
    imgui.TextColored(W.accent(), ('Drag the %s where you want it.'):fmt(kind(b)));
    local x = imgui.CalcTextSize('Rows') + imgui.GetFontSize();
    if (not b.cross) then
        W.row_label('Rows', x);
        for n = 1, math.max(4, math.min(12, b.rows)) do
            if (n > 1) then imgui.SameLine(0, imgui.GetFontSize() * 0.35); end
            if (W.choice(tostring(n), b.rows == n, 'hbst_r' .. n)) then b.rows = n; H.save(); H.rebind(); end
        end
    end
    W.row_label('Size', x);
    for i, s in ipairs(SIZES) do
        if (i > 1) then imgui.SameLine(0, imgui.GetFontSize() * 0.35); end
        if (W.choice(s[2], math.abs((tonumber(b.scale) or 1) - s[1]) < 0.01, 'hbst_s' .. i)) then b.scale = s[1]; H.save(); end
    end
    if (W.choice('Done', true, 'hbst_done')) then P.done(); end
    imgui.SameLine();
    if (imgui.Button('More settings##hbst_more')) then H.open_page(b); end
    W.hover('Columns, vertical, keys, gap, palettes: /mui > Hotbars.');
end

local function off_box()
    imgui.TextColored(W.accent(), ('%s off.'):fmt(off.name));
    imgui.Text('To bring it back later: /mui hb on, or /mui > Hotbars.');
    if (W.choice('Put it back', true, 'hbst_back')) then P.turn_on(last_off()); return; end
    imgui.SameLine();
    if (imgui.Button('OK##hbst_ok')) then off = nil; end
end

-- r: the bar's window rect now { x1, y1, x2, y2 } (nil: not drawn). Above it, else below, kept on the screen.
local function place(r, x, y)
    local d = imgui.GetIO().DisplaySize;
    local px, py = x, y;
    if (r ~= nil) then
        px, py = r[1], r[2] - box.h - 4;
        if (py < 0) then py = r[4] + 4; end
    end
    if (d ~= nil and d.x > 0 and d.y > 0) then
        px, py = math.max(0, math.min(px, d.x - box.w)), math.max(0, math.min(py, d.y - box.h));
    end
    V1[1], V1[2] = math.floor(px + 0.5), math.floor(py + 0.5);
    imgui.SetNextWindowPos(V1, ImGuiCond_Always);
end

function P.draw(now, rects, frame)
    if (off ~= nil and now > off.till) then off = nil; end
    local b, what = target();
    if (b == nil and off == nil) then box.key = nil; return; end
    if (snap.all and what ~= 'move') then return; end   -- (Move windows has its own bar and names)
    local show_off = off ~= nil and what ~= 'move';     -- (said first; the next empty bar's box after it)
    local key = show_off and 'off' or (what .. b.id);
    if (box.key ~= key) then box.key, box.front = key, 2; end
    if (show_off) then place(nil, off.x, off.y);
    else
        local r = rects[b.id];
        if (r == nil or r[5] ~= frame) then return; end   -- (the bar is not drawn now: out of combat, ...)
        place(r);
    end
    FLAGS = FLAGS or bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoSavedSettings,
        ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoMove);
    if (box.front > 0 and snap.front_ok()) then imgui.SetNextWindowFocus(); box.front = box.front - 1; end   -- (in front once, not held there)
    local nc, nv = W.style_push();
    if (imgui.Begin('##meebui_hbstart', nil, FLAGS)) then
        if (show_off) then off_box(); elseif (what == 'move') then move_box(b); else start_box(b); end
        box.w, box.h = imgui.GetWindowSize();
        local wx, wy = imgui.GetWindowPos();
        snap.note('hbstart', b ~= nil and ('hb_' .. b.id) or nil, wx, wy, box.w, box.h);   -- (meeb menus open clear of it)
    end
    imgui.End();
    W.style_pop(nc, nv);
end

return P;
