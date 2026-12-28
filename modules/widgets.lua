--[[
* MeebUI: settings window look + small widgets shared by gui.lua, party.lua and aaev.lua.
* Colours follow the colour preset: accent = the preset's MP colour (theme.P.mp).
* Only calls that exist in both Ashita ImGui builds (main and 4.3): constants are looked up by name and skipped
* when missing, BeginChild is called without flags (its 3rd argument differs between the builds).
--]]

require('common');
local bit = require('bit');
local imgui = require('imgui');
local theme = require('modules/theme');

local W = { };

local function mix(a, b, t, alpha)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, alpha or 1.0 };
end

local WHITE = { 1.0, 1.0, 1.0 };
local BTN   = { 0.17, 0.19, 0.23 };
local FRAME = { 0.13, 0.14, 0.17 };
local DARK  = { 0.08, 0.09, 0.11 };
local WINDOW = { 0.07, 0.08, 0.10 }; -- the window's background (ImGuiCol_WindowBg below)

local cache_key, C = nil, nil;

-- Window colours for the current preset (rebuilt when the preset changes).
local function colours()
    local key = theme.current or theme.DEFAULT;
    if (key == cache_key and C ~= nil) then return C; end
    local p = theme.P.mp;
    local a = { p[1] / 255, p[2] / 255, p[3] / 255 };
    C = {
        accent      = theme.readable({ a[1], a[2], a[3], 1.0 }, WINDOW), -- (as text: readable on the window)
        head        = mix(a, WHITE, 0.45),
        choice      = mix(BTN, a, 0.75),
        choice_hov  = mix(BTN, a, 0.90),
        nav_bg      = { 0.05, 0.06, 0.07, 0.55 },
        list = {
            { 'ImGuiCol_WindowBg',             { WINDOW[1], WINDOW[2], WINDOW[3], 0.97 } },
            { 'ImGuiCol_PopupBg',              { 0.09, 0.10, 0.12, 0.98 } },
            { 'ImGuiCol_Border',               { 0.24, 0.26, 0.30, 0.60 } },
            { 'ImGuiCol_FrameBg',              { FRAME[1], FRAME[2], FRAME[3], 1.0 } },
            { 'ImGuiCol_FrameBgHovered',       mix(FRAME, a, 0.25) },
            { 'ImGuiCol_FrameBgActive',        mix(FRAME, a, 0.40) },
            { 'ImGuiCol_TitleBg',              { DARK[1], DARK[2], DARK[3], 1.0 } },
            { 'ImGuiCol_TitleBgActive',        mix(DARK, a, 0.45) },
            { 'ImGuiCol_TitleBgCollapsed',     { DARK[1], DARK[2], DARK[3], 1.0 } },
            { 'ImGuiCol_ScrollbarBg',          { 0.0, 0.0, 0.0, 0.20 } },
            { 'ImGuiCol_ScrollbarGrab',        { 0.25, 0.27, 0.31, 1.0 } },
            { 'ImGuiCol_ScrollbarGrabHovered', mix(BTN, a, 0.50) },
            { 'ImGuiCol_ScrollbarGrabActive',  { a[1], a[2], a[3], 1.0 } },
            { 'ImGuiCol_CheckMark',            mix(a, WHITE, 0.25) },
            { 'ImGuiCol_SliderGrab',           { a[1], a[2], a[3], 1.0 } },
            { 'ImGuiCol_SliderGrabActive',     mix(a, WHITE, 0.30) },
            { 'ImGuiCol_Button',               { BTN[1], BTN[2], BTN[3], 1.0 } },
            { 'ImGuiCol_ButtonHovered',        mix(BTN, a, 0.45) },
            { 'ImGuiCol_ButtonActive',         mix(BTN, a, 0.70) },
            { 'ImGuiCol_Header',               mix(BTN, a, 0.60) },
            { 'ImGuiCol_HeaderHovered',        mix(BTN, a, 0.35) },
            { 'ImGuiCol_HeaderActive',         mix(BTN, a, 0.75) },
            { 'ImGuiCol_Separator',            { 0.24, 0.26, 0.30, 1.0 } },
            { 'ImGuiCol_ResizeGrip',           mix(BTN, a, 0.30, 0.50) },
            { 'ImGuiCol_ResizeGripHovered',    mix(BTN, a, 0.60, 0.80) },
            { 'ImGuiCol_ResizeGripActive',     { a[1], a[2], a[3], 1.0 } },
            { 'ImGuiCol_TextDisabled',         { 0.56, 0.59, 0.65, 1.0 } },
        },
    };
    cache_key = key;
    return C;
end

local WBG, WBD = { 0, 0, 0, 0.94 }, { 0, 0, 0, 1 };   -- Settings windows' own colour / border (reused)
local VARS = { { 'ImGuiStyleVar_WindowRounding', 5.0 }, { 'ImGuiStyleVar_FrameRounding', 3.0 },
    { 'ImGuiStyleVar_GrabRounding', 3.0 } };

-- Push the window style; returns the counts for W.style_pop.
function W.style_push()
    local nc, nv = 0, 0;
    for _, e in ipairs(colours().list) do
        local idx = rawget(_G, e[1]);
        if (idx ~= nil) then imgui.PushStyleColor(idx, e[2]); nc = nc + 1; end
    end
    for _, e in ipairs(VARS) do
        local idx = rawget(_G, e[1]);
        if (idx ~= nil) then imgui.PushStyleVar(idx, e[2]); nv = nv + 1; end
    end
    -- Look > Panels > Apply to > Settings windows: the panels' own colour, border and rounding on these windows too
    -- (the colour nearly solid, as ImGui's own window: text stays readable)
    if (theme.panel_fx.gui) then
        local bg, bd = theme.panel_bg_f, theme.panel_border_f;
        if (bg ~= nil) then
            WBG[1], WBG[2], WBG[3] = bg[1], bg[2], bg[3];
            imgui.PushStyleColor(ImGuiCol_WindowBg, WBG); imgui.PushStyleColor(ImGuiCol_PopupBg, WBG); nc = nc + 2;
        end
        if (bd ~= nil) then
            WBD[1], WBD[2], WBD[3] = bd[1], bd[2], bd[3];
            imgui.PushStyleColor(ImGuiCol_Border, WBD); nc = nc + 1;
            imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, theme.panel_border_w); nv = nv + 1;
        end
        imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, theme.panel_round); nv = nv + 1;
    end
    return nc, nv;
end

function W.style_pop(nc, nv)
    if (nv > 0) then imgui.PopStyleVar(nv); end
    if (nc > 0) then imgui.PopStyleColor(nc); end
end

function W.accent() return colours().accent; end
function W.nav_bg() return colours().nav_bg; end

-- Section title: accent text (optional hover tip); on a settings page a card, elsewhere over a separator.
-- settings search: the section to scroll to on its page (once) and to light up for 1.5 s
local jump = { title = nil, till = 0 };
function W.jump(title) jump.title, jump.till = title, os.clock() + 1.5; end

-- Settings pages: each W.section is a card, a plate as Home's tiles have (its height is last frame's, by page and title).
-- gui.lua turns it on for the page's body only (W.cards(key) .. W.cards_end()); other windows keep the plain titles.
local CARD = { FRAME[1], FRAME[2], FRAME[3], 0.6 };
local CARD_BOX = { 0.20, 0.22, 0.26, 1.0 };
local card = { on = false, page = '', h = { }, seen = { }, depth = 0 };
local function card_close()
    local id = card.id;
    if (id == nil) then return; end
    local fs = imgui.GetFontSize();
    imgui.Dummy({ 0, fs * 0.25 });
    local _, y = imgui.GetCursorScreenPos();
    card.h[id], card.id = y - card.y, nil;
end
function W.cards(page)
    card.on, card.page, card.id, card.depth = true, page, nil, 0;
    for k in pairs(card.seen) do card.seen[k] = nil; end
    -- boxes a step lighter than the plate, so an unticked one shows (Home's tiles are drawn in that colour: not there)
    if (page ~= 'home') then imgui.PushStyleColor(ImGuiCol_FrameBg, CARD_BOX); card.pushed = true; end
end
function W.cards_end()
    if (card.on) then card_close(); end
    if (card.pushed) then imgui.PopStyleColor(1); card.pushed = false; end
    card.on = false;
end
local function card_open(title)
    card_close();
    local fs = imgui.GetFontSize();
    imgui.Dummy({ 0, fs * 0.1 });
    local n = (card.seen[title] or 0) + 1;   -- (two of one title on a page: one each)
    card.seen[title] = n;
    local x, y = imgui.GetCursorScreenPos();
    card.id, card.y = ('%s/%s/%d'):format(card.page, title, n), y;
    local h, dl = card.h[card.id], imgui.GetWindowDrawList();
    if (h ~= nil and dl ~= nil and theme.DL.PushClipRect and theme.DL.PopClipRect) then
        -- the body's edge is the text's edge: the plate goes a little past it, into the room gui.lua leaves
        local pad = fs * 0.5;
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        local right = x + (imgui.GetContentRegionAvail() or 0);
        local x1 = right + ((wx + ww - right > 4) and 1 or pad);   -- (a scroll bar takes the room on the right)
        theme.DL.PushClipRect(dl, { wx - pad, wy }, { x1, wy + wh }, false);
        theme.DL.AddRectFilled(dl, { wx - pad, y }, { x1, y + h }, imgui.GetColorU32(CARD), fs * 0.3);
        theme.DL.PopClipRect(dl);
    end
    imgui.Dummy({ 0, fs * 0.05 });
end

function W.section(title, tip)
    local plate = card.on and card.depth == 0;
    if (plate) then card_open(title); else imgui.Dummy({ 0, imgui.GetFontSize() * 0.6 }); end
    local lit = (jump.title == title) and (os.clock() < jump.till);
    imgui.TextColored(lit and colours().accent or colours().head, title);
    if (lit and jump.till - os.clock() > 1.4) then imgui.SetScrollHereY(0.1); end
    if (tip ~= nil) then W.hover(tip); end
    if (not plate) then imgui.Separator(); end
    imgui.Dummy({ 0, imgui.GetFontSize() * 0.15 });
end

-- The column a row's box or buttons start at, on every settings page (W.number's own)
function W.col() return imgui.GetFontSize() * 12; end

-- A closed fold with its own label: if (W.fold(label, id)) then ... W.fold_end(); end. It opens on its own while a
-- search jump is live (the option looked for may be inside).
function W.fold(label, id)
    if (os.clock() < jump.till and imgui.SetNextItemOpen ~= nil) then imgui.SetNextItemOpen(true); end
    local open = imgui.TreeNode(label .. '##fold_' .. id);
    if (open) then card.depth = card.depth + 1; end
    return open;
end
function W.fold_end() card.depth = math.max(0, card.depth - 1); imgui.TreePop(); end
-- The same, 'More', for the options of a section that are rarely changed
function W.advanced(id) return W.fold('More', 'adv_' .. id); end
W.advanced_end = W.fold_end;

-- 'More' across the page, closed: the sections after it are the page's rarely changed ones. if (W.more(id)) then ... end
function W.more(id)
    if (card.on) then card_close(); end
    local fs, a = imgui.GetFontSize(), colours().accent;
    imgui.Dummy({ 0, fs * 0.1 });
    if (os.clock() < jump.till and imgui.SetNextItemOpen ~= nil) then imgui.SetNextItemOpen(true); end
    imgui.PushStyleColor(ImGuiCol_Header, { a[1], a[2], a[3], 0.18 });
    imgui.PushStyleColor(ImGuiCol_HeaderHovered, { a[1], a[2], a[3], 0.28 });
    imgui.PushStyleColor(ImGuiCol_HeaderActive, { a[1], a[2], a[3], 0.35 });
    local open = imgui.CollapsingHeader('More##more_' .. id);
    imgui.PopStyleColor(3);
    return open;
end

-- A window kept inside the game screen: W.keep_on(st) before its Begin moves it back (and narrows it when wider than
-- the screen) while the mouse is up; W.keep_note(st) inside it records where it is. st: the window's own table.
function W.keep_on(st)
    if (st.x == nil or imgui.IsMouseDown(0)) then return; end
    local d = imgui.GetIO().DisplaySize;
    local dw, dh = d.x, d.y;
    if (dw == nil or dw <= 0 or dh <= 0) then return; end
    local w, h = math.min(st.w, dw), math.min(st.h, dh);
    local x, y = math.max(0, math.min(st.x, dw - w)), math.max(0, math.min(st.y, dh - h));
    if (x ~= st.x or y ~= st.y) then imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always); end
    if (w ~= st.w or h ~= st.h) then imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always); end
end
function W.keep_note(st)
    st.x, st.y = imgui.GetWindowPos();
    st.w, st.h = imgui.GetWindowSize();
end

-- A warning on its own line, wrapped at the window's edge (dim: grey, else the accent colour).
function W.warn(text, dim)
    imgui.PushTextWrapPos(0);
    if (dim) then imgui.TextDisabled(text); else imgui.TextColored(W.accent(), text); end
    imgui.PopTextWrapPos();
end

-- A list of names (Vanish, Autojoin): 'Title (n)', then a bordered box about 5 rows tall that scrolls past that,
-- each name with Remove on its right. Returns the name whose Remove was pressed, or nil. names: as saved (lower case).
local BORDER = ((ashita.interface_version or 0) >= 4.3) and ImGuiChildFlags_Borders or true;
function W.name_list(id, title, names, tip)
    local fs = imgui.GetFontSize();
    imgui.Text(('%s (%d)'):fmt(title, #names));
    if (tip ~= nil) then W.hover(tip); end
    if (#names == 0) then imgui.SameLine(); imgui.TextDisabled('nobody yet'); return nil; end
    local row = fs * 1.45;
    local w = math.min(imgui.GetContentRegionAvail() or fs * 20, fs * 20);
    local gone = nil;
    imgui.BeginChild('##nl_' .. id, { w, math.min(#names, 5) * row + fs * 0.6 }, BORDER);
    local rx = (imgui.GetContentRegionAvail() or w) - (imgui.CalcTextSize('Remove') or 0) - fs * 0.6;
    for _, n in ipairs(names) do
        imgui.AlignTextToFramePadding();
        imgui.Text((n:gsub('^%l', string.upper)));
        imgui.SameLine(math.max(rx, fs * 8));
        if (imgui.SmallButton('Remove##nl_' .. id .. n)) then gone = n; end
    end
    imgui.EndChild();
    return gone;
end

-- Wrapped tooltip while the last item is hovered (after a short delay where the build has one). Skipped while a
-- number box is hovered: its own tip (range, default) shows instead.
local box_hot = false;
-- A window's own Lock position box while Lock all (Settings > Home) is on: shown ticked and greyed, since the window
-- is locked whatever its own box says, and Lock all itself beside it, to untick right there. Returns true when it drew
-- that (the caller skips its own box).
function W.lock_all_box(label)
    if (not require('modules/snap').held()) then return false; end
    imgui.BeginDisabled();
    imgui.Checkbox(label, { true });
    imgui.EndDisabled();
    if (imgui.IsItemHovered(ImGuiHoveredFlags_AllowWhenDisabled or 128)) then
        imgui.SetTooltip('Lock all is on: every window stays put. Untick it to move this one again.');
    end
    local S = require('modules/snap');
    imgui.SameLine();
    local v = { true };
    if (imgui.Checkbox('Lock all##' .. label, v)) then S.lock_all(v[1]); end
    return true;
end

-- What is inside an open list or small window: closed again whatever goes wrong in it, then the error goes on to the caller.
-- close: imgui.EndCombo, imgui.EndPopup
function W.within(close, fn)
    local ok, err = xpcall(fn, function (e) return debug.traceback(tostring(e), 1); end);
    close();
    if (not ok) then error(err, 0); end
end

function W.hover(text)
    if (box_hot) then box_hot = false; return; end
    if (not imgui.IsItemHovered(ImGuiHoveredFlags_DelayShort or 0)) then return; end
    imgui.BeginTooltip();
    W.within(imgui.EndTooltip, function ()
    imgui.PushTextWrapPos(imgui.GetFontSize() * 28);
    imgui.Text(text);
    imgui.PopTextWrapPos();
    end);
end

-- Commit an edit on release where the binding has IsItemDeactivatedAfterEdit, else on every change.
function W.released(changed)
    if (imgui.IsItemDeactivatedAfterEdit ~= nil) then return imgui.IsItemDeactivatedAfterEdit(); end
    return changed;
end

local function num_s(n, is_int)
    if (is_int) then return tostring(math.floor(n + 0.5)); end
    return (('%.2f'):format(n):gsub('0+$', ''):gsub('%.$', ''));
end

-- Number row: label on the left (column at fs*12, or right after a longer label), then [-] box [+].
-- Type a value (Enter or click away), or step with -/+. Right-click the box for the default.
-- o: int, fmt (shown in the box, e.g. '%.0f px'), def, step, show(n) (box text instead of fmt).
-- Returns the new value, clamped (whole when int), once it is set; else nil.
local NB = {};
local NICE = { 0.01, 0.05, 0.1, 0.25, 0.5, 1, 5, 10 };
local function step_of(lo, hi, o)
    if (o.step ~= nil) then return o.step; end
    if (o.int) then return 1; end
    local d = tonumber((o.fmt or '%.2f'):match('%%%.(%d)f')) or 2;
    local min = math.max(10 ^ -d, (hi - lo) / 100);
    for _, s in ipairs(NICE) do if (s >= min - 1e-9) then return s; end end
    return NICE[#NICE];
end
function W.number(label, cur, lo, hi, o)
    o = o or {};
    local id = label;
    local text = label:match('^(.-)##') or label;
    local fs, fh = imgui.GetFontSize(), imgui.GetFrameHeight();
    imgui.BeginGroup();   -- so a W.hover after the row covers all of it
    if (text ~= '') then
        imgui.AlignTextToFramePadding();
        imgui.Text(text);
        local col = fs * 12;
        if ((imgui.CalcTextSize(text) or 0) + fs * 0.5 > col) then imgui.SameLine(); else imgui.SameLine(col); end
    end
    cur = tonumber(cur) or o.def or lo;
    local function fix(n)
        n = o.int and math.floor(n + 0.5) or math.floor(n * 10000 + 0.5) / 10000;   -- no 1.0500000001 from steps
        return (n < lo) and lo or ((n > hi) and hi or n);
    end
    local function shown(n)
        if (o.show ~= nil) then return o.show(n); end
        if (o.fmt ~= nil) then return o.fmt:format(n); end
        return num_s(n, o.int);
    end
    local b = NB[id];
    if (b == nil) then b = { buf = { '' }, editing = false }; NB[id] = b; end
    if (not b.editing) then b.buf[1] = shown(cur); end
    local out = nil;
    local st = step_of(lo, hi, o);
    -- greyed out at the ends (lo / hi), so a click that can't change anything looks it
    local dn_off, up_off = cur <= lo, cur >= hi;
    if (dn_off) then imgui.BeginDisabled(); end
    if (imgui.Button('-##nb_dn_' .. id, { fh, fh })) then out = fix(cur - st); end
    if (dn_off) then imgui.EndDisabled(); end
    imgui.SameLine(0, 2);
    imgui.PushItemWidth(fs * 4.5);
    local by_enter = (imgui.IsItemDeactivatedAfterEdit == nil);
    local flags = bit.bor(ImGuiInputTextFlags_AutoSelectAll or 0, by_enter and (ImGuiInputTextFlags_EnterReturnsTrue or 0) or 0);
    local changed = imgui.InputText('##nb_v_' .. id, b.buf, 24, flags);
    imgui.PopItemWidth();
    b.editing = (imgui.IsItemActive ~= nil) and imgui.IsItemActive() or false;
    if (by_enter and changed) or ((not by_enter) and imgui.IsItemDeactivatedAfterEdit()) then
        local n = tonumber((b.buf[1]:match('[-+]?%d*%.?%d+')));
        if (n ~= nil) then out = fix(n); end
        b.editing = false;
    end
    box_hot = imgui.IsItemHovered();
    if (box_hot) then
        if (o.def ~= nil and imgui.IsMouseClicked(1)) then out = fix(o.def); end
        imgui.SetTooltip(('%s to %s'):format(num_s(lo, o.int), num_s(hi, o.int))
            .. ((o.def ~= nil) and ('. Right-click: default (' .. shown(o.def) .. ')') or ''));
    end
    imgui.SameLine(0, 2);
    if (up_off) then imgui.BeginDisabled(); end
    if (imgui.Button('+##nb_up_' .. id, { fh, fh })) then out = fix(cur + st); end
    if (up_off) then imgui.EndDisabled(); end
    -- o.lo_note: words beside it at the low end (a limit set by other settings, so the grey - is not a mystery)
    if (o.lo_note ~= nil and dn_off) then imgui.SameLine(); imgui.TextDisabled(o.lo_note); end
    imgui.EndGroup();
    if (out ~= nil and out == cur) then out = nil; end
    if (out ~= nil and not b.editing) then b.buf[1] = shown(out); end
    return out;
end

function W.button_w(text)
    return (imgui.CalcTextSize(text) or 0) + imgui.GetFontSize();
end

-- Button that shows whether it is the current choice (filled with the accent colour). size optional.
function W.choice(label, on, id, size)
    if (on) then
        local c = colours();
        imgui.PushStyleColor(ImGuiCol_Button, c.choice);
        imgui.PushStyleColor(ImGuiCol_ButtonHovered, c.choice_hov);
    end
    local hit = imgui.Button(label .. '##' .. id, size or { W.button_w(label), 0 });
    if (on) then imgui.PopStyleColor(2); end
    return hit;
end

-- Row label at the frame's text height, then the cursor moves to column x (window-local) on the same line.
function W.row_label(text, x)
    imgui.AlignTextToFramePadding();
    imgui.Text(text);
    imgui.SameLine(x);
end

-- A button that asks twice (resets): the first click arms it for 3 s ('Click again to ...'), the second returns true.
local armed = {};
function W.confirm(label, id)
    local live = armed[id] ~= nil and os.clock() < armed[id];
    if (live) then
        local c = colours();
        imgui.PushStyleColor(ImGuiCol_Button, c.choice);
        imgui.PushStyleColor(ImGuiCol_ButtonHovered, c.choice_hov);
    end
    local hit = imgui.Button((live and ('Click again to ' .. label:lower()) or label) .. '##' .. id);
    if (live) then imgui.PopStyleColor(2); end
    if (not hit) then return false; end
    if (live) then armed[id] = nil; return true; end
    armed[id] = os.clock() + 3;
    return false;
end

-- "Label  [a] [b] [c]": one choice per item ({ key, text }); wraps under the first button when the row is full.
-- Returns the picked key or nil.
function W.choice_row(label, items, cur, id, x)
    W.row_label(label, x);
    local avail = imgui.GetContentRegionAvail();
    local sp = imgui.GetFontSize() * 0.35;
    local used, picked = 0, nil;
    for i, it in ipairs(items) do
        local w = W.button_w(it[2]);
        if (i > 1) then
            if (used + sp + w > avail) then
                imgui.SetCursorPosX(x);
                used = 0;
            else
                imgui.SameLine(0, sp);
                used = used + sp;
            end
        end
        if (W.choice(it[2], it[1] == cur, id .. '_' .. it[1], { w, 0 })) then picked = it[1]; end
        used = used + w;
    end
    return picked;
end

-- A colour option (theme.opt_rgb): [Theme] [Own] and beside it, Theme: a list of the option's own colour (def_name,
-- def_rgb() -> r, g, b) and the colour preset's swatch (the Look page's strip), so it follows the preset; Own: any
-- colour. c: the settings table; key: the base key (key_on, key { r, g, b } 0 - 1, key_sw); save(): after a change.
local CO_ITEMS = { { 'theme', 'Theme' }, { 'own', 'Own' } };
local CO_SW = { 12, 12 };
local function co_rgb(k, def_rgb)
    local p = (k ~= nil) and theme.P[k] or nil;
    if (p == nil) then return def_rgb(); end
    return p[1], p[2], p[3];
end
local function co_label(k, def_name)
    local p = (k ~= nil) and theme.P[k] or nil;
    if (p == nil) then return def_name; end
    return ('%s (%s)'):format(theme.colour_name(p[1], p[2], p[3]), theme.SWATCH_ROLE[k] or k);
end
function W.colour_opt(c, label, key, id, x, def_name, def_rgb, save)
    local on_k, sw_k = key .. '_on', key .. '_sw';
    local own = c[on_k] == true;
    local pick = W.choice_row(label, CO_ITEMS, own and 'own' or 'theme', id, x);
    if (pick ~= nil and (pick == 'own') ~= own) then
        if (pick == 'own' and type(c[key]) ~= 'table') then  -- Own starts from the colour it shows now
            local r, g, b = theme.opt_rgb(c, key);
            if (r == nil) then r, g, b = def_rgb(); end
            c[key] = T{ r / 255, g / 255, b / 255 };
        end
        own = (pick == 'own');
        c[on_k] = own;
        save();
    end
    imgui.SameLine();
    if (own and type(c[key]) == 'table') then
        local t = c[key];
        local v = { t[1] or 1, t[2] or 1, t[3] or 1, 1.0 };
        local changed = imgui.ColorEdit4('##' .. id .. '_col', v, bit.bor(ImGuiColorEditFlags_NoAlpha, ImGuiColorEditFlags_NoInputs));
        if (changed) then c[key] = T{ v[1], v[2], v[3] }; end
        if (W.released(changed)) then save(); end
        return;
    end
    local cur = c[sw_k];
    if (cur ~= nil and theme.P[cur] == nil) then cur = nil; end
    imgui.ColorButton('##' .. id .. '_now', theme.f4(co_rgb(cur, def_rgb)), ImGuiColorEditFlags_NoTooltip, CO_SW);
    imgui.SameLine();
    imgui.PushItemWidth(imgui.GetFontSize() * 10);
    if (imgui.BeginCombo('##' .. id .. '_sw', co_label(cur, def_name))) then
        for i = 0, #theme.SWATCH_KEYS do
            local k = (i > 0) and theme.SWATCH_KEYS[i] or nil;
            imgui.ColorButton('##' .. id .. '_b' .. i, theme.f4(co_rgb(k, def_rgb)), ImGuiColorEditFlags_NoTooltip, CO_SW);
            imgui.SameLine();
            if (imgui.Selectable(co_label(k, def_name) .. '##' .. id .. '_s' .. i, k == cur)) then
                c[sw_k] = k;
                save();
            end
        end
        imgui.EndCombo();
    end
    imgui.PopItemWidth();
end

return W;
