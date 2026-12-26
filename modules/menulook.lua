--[[
* MeebUI: the meeb menus' shared look (alpha, Game UI page > meeb menus > Look; dev 12-16: "icons on row and see thru
* panel plus maybe meeble/daifuku").
*
*   panel .... every meeb menu's plate: the same dark plate as before, its opacity from menu_op (% , default 80, was 60
*              until 12-24: dev, a bright name behind a row competed with its text; the
*              menus were 78%, meeb equipment 67%, which the dev liked as see-through). theme.plate still applies the
*              Look page's Panels options (own colour, border, rounding) through the 'cmd' / 'equip' keys.
*   title .... the theme's mascot (Meeble, Daifuku: modules/gui.lua mascot_tex, the self bar's picture) a little taller
*              than the text, then the title in the theme's TP-ready colour (theme.P.tp_rdy). menu_mascot off: text only.
*   icons .... a row's picture before its name, one text line tall: the shipped custom icons (assets/icons/custom, by
*              @hulnivar) by the row's name where one fits, an item's own icon for item rows (hotbar action_icon), else a
*              small dot in the theme's MP colour so names stay lined up. menu_icons off: none.
--]]

require('common');
local imgui = require('imgui');
local bit   = require('bit');
local theme = require('modules/theme');

local M = {};
local cfg = nil;
function M.set_cfg(t) cfg = t; end

local function on(key) return cfg == nil or cfg[key] ~= false; end
function M.icons_on() return on('menu_icons'); end

-- the panel colour (r, g, b as the menus had it) at the menus' opacity
local bg_cache = {};
function M.bg(r, g, b)
    r, g, b = r or 14, g or 12, b or 6;
    local op = tonumber(cfg and cfg.menu_op) or 80;
    op = (op < 10) and 10 or ((op > 100) and 100 or op);
    local k = ('%d:%d:%d:%d'):format(r, g, b, op);
    local c = bg_cache[k];
    if (c == nil) then c = theme.u32(r, g, b, math.floor(op * 2.55 + 0.5)); bg_cache[k] = c; end
    return c;
end

local function f4(p, a) return { p[1] / 255, p[2] / 255, p[3] / 255, a or 1 }; end
function M.accent() return f4(theme.P.tp_rdy); end

-- The lit row (dev 12-17: the solid red bar and '> ' mark replaced): a soft rounded fill in the theme's accent with a
-- thin accent bar at its left, drawn under the row's text. M.sel_push() before a list's rows makes imgui's own
-- selected fill clear (hover and press stay faint); M.sel_pop() after. M.lit(on, dim, w) just before a row's
-- Selectable (and its icon): w its whole width; dim: the row whose list has the keys elsewhere, at half strength.
local LIT_A, LIT_B, LIT_C = { 0, 0 }, { 0, 0 }, { 0, 0, 0, 0 };
-- The row lit now is a solid bar in the accent with dark text (white on a dark accent), so it stands apart by brightness (dev
-- 12-26: "should still be more obvious"; tint, frame and bar at 0.30 / 0.42 weren't enough: the text and the scene kept the
-- same tone). M.ink(col): col, or the lit row's text colour while the row last given to M.lit is lit: for a row's other columns.
local INK_DARK, INK_WHITE, INK_OFF = { 0.04, 0.03, 0.07, 1 }, { 1, 1, 1, 1 }, { 0, 0, 0, 1 };
local ink_now = nil;
local function lin(v) return (v <= 0.03928) and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4; end
local function ink_of(a)
    return (0.2126 * lin(a[1]) + 0.7152 * lin(a[2]) + 0.0722 * lin(a[3]) > 0.18) and INK_DARK or INK_WHITE;
end
function M.ink(col) return ink_now or col; end
-- Row text (dev 12-18: "make text colored appropriate to theme ... configurable"): menu_text 'theme' (default, white
-- tinted toward the theme's accent), 'white' or 'accent'. Pushed by M.sel_push with the row colours, so a caller's
-- own grey goes after M.sel_push and comes off before M.sel_pop.
local TXT = { 1, 1, 1, 1 };
local TINT = { theme = 0.35, accent = 1, white = 0 };
function M.text()
    local t = TINT[cfg and cfg.menu_text or 'theme'] or TINT.theme;
    local a, w = M.accent(), theme.TXT;
    for i = 1, 3 do TXT[i] = w[i] + (a[i] - w[i]) * t; end
    return TXT;
end
-- A list's own box inside a menu (dev 12-18: it read as a solid block): the panel colour at menu_list_op % (default
-- 25) as the child's background, so the plate shows through. M.child_push() just before BeginChild, M.child_pop()
-- right after it (imgui reads the colour when the child begins).
local CBG = { 0, 0, 0, 0 };
function M.child_push()
    local op = tonumber(cfg and cfg.menu_list_op) or 25;
    op = (op < 0) and 0 or ((op > 100) and 100 or op);
    CBG[1], CBG[2], CBG[3], CBG[4] = 14 / 255, 12 / 255, 6 / 255, op / 100;
    imgui.PushStyleColor(ImGuiCol_ChildBg, CBG);
end
function M.child_pop() imgui.PopStyleColor(1); end
function M.sel_push()
    local a = M.accent();
    imgui.PushStyleColor(ImGuiCol_Text, M.text());
    imgui.PushStyleColor(ImGuiCol_Header, { 0, 0, 0, 0 });
    -- (dev 12-19: the row under the mouse should stand out more: 0.14 / 0.26 before)
    imgui.PushStyleColor(ImGuiCol_HeaderHovered, { a[1], a[2], a[3], 0.26 });
    imgui.PushStyleColor(ImGuiCol_HeaderActive, { a[1], a[2], a[3], 0.40 });
end
function M.sel_pop() imgui.PopStyleColor(4); end
-- imgui.Selectable with the meeb menus' text edge under its label (Game UI > meeb menus > Look > Row text edge, off
-- by default; dev 12-19: easier to read): a dark copy 1 px down-right (shadow) or on four sides (outline).
local SE_O, SE_4 = { { 1, 1 } }, { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } };
local SEV = { 0, 0 };
local function plain_sel(label, sel, flags, size)
    if (size ~= nil) then return imgui.Selectable(label, sel == true, flags or 0, size); end
    if (flags ~= nil) then return imgui.Selectable(label, sel == true, flags); end
    if (sel ~= nil) then return imgui.Selectable(label, sel == true); end
    return imgui.Selectable(label);
end
-- off: a row that can't be picked now (its lit text is fainter)
function M.selectable(label, sel, flags, size, off)
    if (sel == true and ink_now ~= nil) then
        local c = ink_now;
        if (off) then INK_OFF[1], INK_OFF[2], INK_OFF[3], INK_OFF[4] = c[1], c[2], c[3], 0.6; c = INK_OFF; end
        imgui.PushStyleColor(ImGuiCol_Text, c);
        local hit = plain_sel(label, sel, flags, size);
        imgui.PopStyleColor(1);
        return hit;
    end
    local m = cfg and cfg.menu_text_edge;
    if (m == 'shadow' or m == 'outline') then
        local txt = tostring(label):match('^(.-)##') or tostring(label);
        if (txt ~= '') then
            local x, y = imgui.GetCursorScreenPos();
            local px = math.max(1, math.floor(theme.ui_scale + 0.5));
            local c = theme.u32(0, 0, 0, 215);
            local dl = imgui.GetWindowDrawList();
            for _, o in ipairs((m == 'outline') and SE_4 or SE_O) do
                SEV[1], SEV[2] = x + o[1] * px, y + o[2] * px;
                theme.DL.AddText(dl, SEV, c, txt);
            end
        end
    end
    return plain_sel(label, sel, flags, size);
end
function M.lit(on, dim, w)
    ink_now = nil;
    if (not on) then return; end
    local x, y = imgui.GetCursorScreenPos();
    local h, hs = imgui.GetTextLineHeight(), imgui.GetTextLineHeightWithSpacing();
    local pad = (hs - h) / 2;
    local a = M.accent();
    local m = dim and 0.5 or 1;
    local dl = imgui.GetWindowDrawList();
    LIT_A[1], LIT_A[2], LIT_B[1], LIT_B[2] = x - 2, y - pad, x + w + 2, y + h + pad;
    -- dim (the keys are in the list it opened): a tint, a frame and a bar at its left; else solid
    LIT_C[1], LIT_C[2], LIT_C[3], LIT_C[4] = a[1], a[2], a[3], dim and 0.21 or 1;
    if (not dim) then ink_now = ink_of(a); end
    theme.DL.AddRectFilled(dl, LIT_A, LIT_B, imgui.GetColorU32(LIT_C), h * 0.3);
    -- (dev 12-24: clearer still) the frame 1.5 px, full strength
    LIT_C[4] = 1.0 * m;
    theme.DL.AddRect(dl, LIT_A, LIT_B, imgui.GetColorU32(LIT_C), h * 0.3, 0, 1.5);
    LIT_A[1], LIT_B[1] = x - 4, x;
    LIT_C[4] = 1.0 * m;
    theme.DL.AddRectFilled(dl, LIT_A, LIT_B, imgui.GetColorU32(LIT_C), 1);
end

-- The picture slot the cursor is on (Equipment, Check): a thick frame on a dark one, so it reads over any icon.
local FR_A, FR_B = { 0, 0 }, { 0, 0 };
function M.slot_lit(dl, x, y, sz, col)
    FR_A[1], FR_A[2], FR_B[1], FR_B[2] = x - 1, y - 1, x + sz + 1, y + sz + 1;
    theme.DL.AddRect(dl, FR_A, FR_B, theme.u32(0, 0, 0, 230), 4, 0, 6);
    theme.DL.AddRect(dl, FR_A, FR_B, col, 4, 0, 3.5);
end

-- The option that is set now, in a menu that picks one (dev 12-24: "more clear selected indicator on meeb menus w
-- options pickers"): gold text and a gold dot at the row's right end, so it reads apart from the lit row (fill, frame
-- and bar at its left) by place and shape, not colour alone, also when both are the same row. Only where the addon
-- reads the setting itself (Change Jobs: main / support job; Job Points: the job on now). M.cur(on, w, dim) just
-- before the row's Selectable, after M.lit (w: the row's width; dim: shown, not the one being changed: half strength);
-- M.cur_end(on) right after the Selectable.
M.NOW_GOLD = { 0.98, 0.82, 0.32, 1 };
M.NOW_DIM = { 0.70, 0.64, 0.45, 1 };
local CUR_C, CUR_K = { 0, 0 }, { 0, 0, 0, 0 };
function M.cur(on, w, dim)
    if (not on) then return; end
    local x, y = imgui.GetCursorScreenPos();
    local h = imgui.GetTextLineHeight();
    local r = math.max(2, math.floor(h * 0.24 + 0.5));
    local dl = imgui.GetWindowDrawList();
    local g = dim and M.NOW_DIM or M.NOW_GOLD;
    CUR_C[1], CUR_C[2] = x + w - r - 2, y + h / 2;
    theme.DL.AddCircleFilled(dl, CUR_C, r + 1, theme.u32(0, 0, 0, 200), 12);
    CUR_K[1], CUR_K[2], CUR_K[3], CUR_K[4] = g[1], g[2], g[3], dim and 0.6 or 1;
    theme.DL.AddCircleFilled(dl, CUR_C, r, imgui.GetColorU32(CUR_K), 12);
    imgui.PushStyleColor(ImGuiCol_Text, g);
end
function M.cur_end(on) if (on) then imgui.PopStyleColor(1); end end

-- the title line: mascot, then text (col: its own colour, else the theme's)
function M.title(text, col)
    if (on('menu_mascot')) then
        local G = package.loaded['modules/gui'];
        local id, pw, ph = nil, 0, 0;
        if (G ~= nil and G.mascot_tex ~= nil) then
            local ok, a, b, c = pcall(G.mascot_tex);
            if (ok) then id, pw, ph = a, b, c; end
        end
        if (id ~= nil and ph ~= nil and ph > 0) then
            local h = math.floor(imgui.GetFontSize() * 1.35 + 0.5);
            local w = math.floor(h * pw / ph + 0.5);
            local y = imgui.GetCursorPosY();
            imgui.Image(id, { w, h });
            imgui.SameLine(0, theme.px(4));
            imgui.SetCursorPosY(y + math.floor((h - imgui.GetFontSize()) / 2));
        end
    end
    imgui.TextColored(col or M.accent(), text);
end

-- row icons by the row's name (custom pack, shipped); nil: the dot
local BY_NAME = {
    ['Status'] = 'master_level', ['Equipment'] = 'gear_swap', ['Magic'] = 'magic_burst', ['Items'] = 'clean_bags',
    ['Abilities'] = 'skillchain', ['Party'] = 'invite_6', ['Trade'] = 'auto_trade', ['Linkshell'] = 'send_all',
    ['Missions'] = 'omen_mission', ['Bazaar'] = 'bazaar_shop', ['Macros'] = 'macro_mirror',
    ['Help Desk'] = 'survival_guide', ['Communication'] = 'accept_invite', ['Chat'] = 'accept_invite', ['Shut Down'] = 'stop_pause',
    ['Attack'] = 'engage_all', ['Disengage'] = 'disengage', ['Trust'] = 'trust_squad', ['Check'] = 'check_target',
    ['Switch Target'] = 'cycle_target', ['Mount'] = 'mount_all', ['Mog House'] = 'reload_ui', ['Treasure'] = 'auto_loot',
    -- the main menu's other rows (dev 12-16: "fill in missing icons"), nearest picture in the same pack
    ['Synthesis'] = 'teleport_hp', ['Search'] = 'check_target', ['Region Info'] = 'unity_warp', ['Map'] = 'autorun',
    ['Quests'] = 'ambuscade', ['Key Items'] = 'limbus_raid', ['View House'] = 'reload_ui', ['Config'] = 'sync_actions',
    ['Current Time'] = 'dynamis_entry', ['Log Out'] = 'escape_warp',
    -- meeb Commands' kinds of magic and abilities (dev 12-17: "could aid flair here", all showed one book)
    ['Job Abilities'] = 'buff_all', ['Weapon Skills'] = 'skillchain', ['Ranged Attack'] = 'ammo_restock',
    ['Pet Command'] = 'squad_lead', ['White Magic'] = 'heal_squad', ['Black Magic'] = 'magic_burst',
    ['Songs'] = 'brd_songs', ['Ninjutsu'] = 'sneak_invis', ['Summoning'] = 'sage_master', ['Blue Magic'] = 'sage_mirror',
    ['Geomancy'] = 'geo_bubble',
};
local DL = theme.DL;
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };

-- A meeb menu's close button (dev 12-17: "close buttons ... should be stylized"): a small x in the theme's accent at
-- the window's top right, on a soft round plate while hovered. Call inside the window, after its rows. Drawn and
-- clicked without an ImGui item (dev 12-17 shot: meeb Bags grew wider each frame and ImGui stopped on "SetCursorPos
-- ... to extend window/parent boundaries": an item at the top right of an auto-sized window pushed its edge out).
-- true when clicked.
function M.close(id)
    local wx, wy = imgui.GetWindowPos();
    local ww = imgui.GetWindowSize();
    if (type(ww) == 'table') then ww = ww.x or ww[1]; end
    local s = math.floor(imgui.GetFontSize() * 1.1 + 0.5);
    local pad = theme.px(5);
    local x, y = wx + ww - pad - s, wy + pad;
    local mx, my = imgui.GetMousePos();
    local hov = imgui.IsWindowHovered() and mx ~= nil and mx >= x and mx < x + s and my >= y and my < y + s;
    local hit = hov and imgui.IsMouseClicked(0);
    if (hov) then imgui.SetTooltip('Close'); end
    local dl = imgui.GetWindowDrawList();
    local p = theme.P.tp_rdy or { 230, 200, 120 };
    if (hov) then
        V1[1], V1[2] = x + s / 2, y + s / 2;
        DL.AddCircleFilled(dl, V1, s / 2, theme.u32(p[1], p[2], p[3], 60), 16);
    end
    local col = theme.u32(p[1], p[2], p[3], hov and 255 or 150);
    local q, th = math.floor(s * 0.3 + 0.5), math.max(1.5, s / 9);
    V1[1], V1[2], V2[1], V2[2] = x + q, y + q, x + s - q, y + s - q;
    DL.AddLine(dl, V1, V2, col, th);
    V1[1], V1[2], V2[1], V2[2] = x + s - q, y + q, x + q, y + s - q;
    DL.AddLine(dl, V1, V2, col, th);
    return hit;
end

local function hotbar() return package.loaded['modules/hotbar']; end
-- (drawn on the window's draw list, as the menus' other icons: theme.DL)
local function draw_tex(e, sz)
    if (e == nil or e.ptr == nil) then return false; end
    local x, y = imgui.GetCursorScreenPos();
    V1[1], V1[2], V2[1], V2[2] = x, y, x + sz, y + sz;
    UV1[2] = (e.pack and e.art ~= nil and e.art < 1) and e.art or 1;   -- 96 px pack icon: the art without its label strip
    DL.AddImage(imgui.GetWindowDrawList(), e.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
    imgui.Dummy({ sz, sz });
    return true;
end
local function dot(sz)
    local x, y = imgui.GetCursorScreenPos();
    V1[1], V1[2] = x + sz / 2, y + sz / 2;
    DL.AddCircleFilled(imgui.GetWindowDrawList(), V1, math.max(2, sz * 0.18), theme.U.MP, 12);
    imgui.Dummy({ sz, sz });
end
-- before a row: its icon (name: the row's label; item: an item resource), then SameLine. Returns the width used
-- (0 with icons off) so the row can take that much less.
function M.icon(name, item)
    if (not M.icons_on()) then return 0; end
    local sz = math.floor(imgui.GetFontSize() + 0.5);
    local gap = theme.px(4);
    local H = hotbar();
    local done = false;
    if (H ~= nil) then
        if (item ~= nil and H.action_icon ~= nil) then
            local ok, e = pcall(H.action_icon, 'item', item);
            if (ok) then done = draw_tex(e, sz); end
        elseif (name ~= nil and BY_NAME[name] ~= nil and H.tex_from_file ~= nil) then
            local ok, e = pcall(H.tex_from_file, 'custom/' .. BY_NAME[name] .. '.png');
            if (ok) then done = draw_tex(e, sz); end
        end
    end
    if (not done) then dot(sz); end
    imgui.SameLine(0, gap);
    return sz + gap;
end

-- a row name's icon texture (BY_NAME), or nil: for lists that draw their own icons (meeb Commands)
function M.name_tex(name)
    local H = hotbar();
    if (H == nil or H.tex_from_file == nil or BY_NAME[name] == nil) then return nil; end
    local ok, e = pcall(H.tex_from_file, 'custom/' .. BY_NAME[name] .. '.png');
    return (ok and e ~= nil and e.ptr ~= nil) and e or nil;
end

-- who the game's prompt comes from: the current target's name (NPC prompts come from the NPC you talk to), else nil
function M.npc()
    local ok, nm = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local tg = mm:GetTarget();
        local idx = tg:GetTargetIndex(tg:GetIsSubTargetActive());
        if ((idx or 0) == 0) then return nil; end
        -- only an NPC's name: the death prompt read the enemy's (dev 12-18: "Apollyon Shadow Dragon" over
        -- "Return to Home Point?"). Spawn flags 0x01 player, 0x02 NPC, 0x10 enemy (as bar.lua's target bar).
        local sf = mm:GetEntity():GetSpawnFlags(idx) or 0;
        if (bit.band(sf, 0x02) == 0 or bit.band(sf, 0x11) ~= 0) then return nil; end
        return mm:GetEntity():GetName(idx);
    end);
    return (ok and nm ~= nil and nm ~= '') and nm or nil;
end

-- a pop-up's header (dev 12-16: the Choices window "was base imgui looking"): the title line (mascot + name), the
-- prompt's text wrapped at w in the theme's text colour, then a thin accent line above the rows
local SOFT = { 0.92, 0.90, 0.84, 1 };
function M.prompt(head, text, w)
    M.title(head);
    if (text ~= nil and text ~= '') then
        imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
        imgui.TextColored(SOFT, text);
        imgui.PopTextWrapPos();
    end
    local x, y = imgui.GetCursorScreenPos();
    local a = theme.P.tp_rdy;
    V1[1], V1[2], V2[1], V2[2] = x, y + theme.px(2), x + w, y + theme.px(2);
    DL.AddLine(imgui.GetWindowDrawList(), V1, V2, theme.u32(a[1], a[2], a[3], 110), 1);
    imgui.Dummy({ w, theme.px(5) });
end

-- Easy use (dev 12-22: "very easy to use, for players who don't read"; fewer clicks):
-- hover_new(key, i): true once when the mouse comes onto row i of window key (not every frame), so a row under the
-- mouse can light the game's own cursor there and Enter or a click picks what is lit.
local hov_last = {};
function M.hover_new(key, i)
    if (not imgui.IsItemHovered()) then
        if (hov_last[key] == i) then hov_last[key] = nil; end
        return false;
    end
    if (hov_last[key] == i) then return false; end
    hov_last[key] = i;
    return true;
end
-- Small print and side notes a player has to read (dev 12-25: easy to read): lighter than ImGui's own grey, which is
-- hard to read over a bright scene through the see-through panel. M.OFF: a row that can't be picked now.
M.SOFT = { 0.80, 0.79, 0.74, 1 };
M.OFF = { 0.62, 0.62, 0.65, 1 };
function M.soft(t) imgui.TextColored(M.SOFT, t); end
-- sure(key): for a row that throws something away or can't be undone: false on the first click, true on the second within
-- 4 s. Its own memory, not the lit row: pointing at a row lights it. sure_tip(key): after the row, says so while it waits.
local arm = { at = -10 };
function M.sure(key)
    local now = os.clock();
    if (arm.key == key and now - arm.at < 4) then arm.key = nil; return true; end
    arm.key, arm.at = key, now;
    return false;
end
function M.sure_tip(key)
    if (arm.key == key and os.clock() - arm.at < 4 and imgui.IsItemHovered()) then imgui.SetTooltip('Click again'); end
end
-- fit(w, names, more): w, or wider where a name (plus more, its icon) needs it in the text size in use
function M.fit(w, names, more)
    for _, n in ipairs(names) do
        local tw = imgui.CalcTextSize(n) or 0;
        w = math.max(w, tw + (more or 0) + theme.px(8));
    end
    return math.ceil(w);
end
-- back(id): a right click anywhere on the meeb window goes back as Escape does: the game's Cancel key (6) to the game
-- window id, only while that window has the keys (ui.lua game_key checks it). Call inside the window, after its rows.
function M.back(id)
    if (id == nil) then return false; end
    if (not imgui.IsWindowHovered(ImGuiHoveredFlags_ChildWindows or 1) or not imgui.IsMouseReleased(1)) then return false; end
    local snap = package.loaded['modules/snap'];
    if (snap ~= nil and snap.all) then return false; end
    local U = package.loaded['modules/ui'];
    if (U == nil or U.game_key == nil) then return false; end
    local ok, did = pcall(U.game_key, id, 6);
    return ok and did == true;
end

return M;
