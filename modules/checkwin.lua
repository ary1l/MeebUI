--[[
* MeebUI: meeb Check window, in place of the game's (alpha, with the meeb main menu: Game UI page).
*
* Sources:
*   window ....... the dev's /mui cmd probe 12-15: 'inspect ' (17 rows: 16 slots, then View Wares), 'comment '
*                  (the bazaar comment, left as the game's). Hidden with the visibility bytes, as meeb Equipment's.
*   data ......... XiPackets server 0x00C9 GP_SERV_COMMAND_EQUIP_INSPECT (packed): 0x04 UniqNo, 0x08 ActIndex,
*                  0x0A OptionFlag. 1: 0x10 linkshell name[16] (6 bits a letter), 0x20 its colour, 0x22 job[2], 0x24 lvl[2]
*                  (0 when they are /anon), 0x27 master level, 0x28 flags (0x01: master levels unlocked on this job).
*                  2: 0x0B ItemNo[8] (u16), 0x1B EquipKind[8].
*                  3: 0x0B EquipCount, 0x0C checkitem_t[] (28 bytes: ItemNo u16, EquipKind u8, pad, Data[24]).
*                  EquipKind is SAVE_EQUIP_KIND (0 main ... 15 back). Read only; nothing is sent.
*   look ......... meeb Equipment's (dev 12-25: "not meebified enough"): its slot size and labels, the piece's name, stats and
*                  text beside the grid (modules/npcitem.lua body), the menus' own lit row. A piece's augments aren't shown yet
*                  (0x0C9's Data[24] holds them; MeebUI has no decoder of its own, MeebSwap reads only your own bags).
--]]

require('common');
local imgui = require('imgui');
local settings = require('settings');
local bit   = require('bit');
local theme = require('modules/theme');
local ML    = require('modules/menulook');   -- the meeb menus' shared look: panel opacity, title, row icons
local U     = require('modules/ui');
local snap  = require('modules/snap');
local EW    = require('modules/equipwin');
local MW    = require('modules/mainwin');
local NI    = require('modules/npcitem');   -- an item's name, stats and text (body)
local DL = theme.DL;

local M = {};
local WANT = { ['inspect '] = true };
-- the visibility bytes don't hide these (dev 12-15 screenshot): moved off screen as the meeb main menu does. 'iteminfo'
-- is the item box the game shows for the slot its cursor is on (named in modules/equipwin.lua); its text is drawn here.
local MOVE = { ['inspect '] = true, ['iteminfo'] = true };
local mout = {};
local SHOPW, sout = { ['shop    '] = true }, {};
local cfg = nil;
local out = {};
local was_open = false;
local P_OPEN = { true };
local moved = false;
local chk = { uid = nil, idx = nil, job = { 0, 0 }, lvl = { 0, 0 }, ml = nil, ls = nil, eq = {} };
local seen = { slot = nil, h = 0, uid = nil };   -- the slot whose piece shows; the panel's tallest text for this player
local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG',
    'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
local SLOT_BG  = theme.u32(40, 40, 46, 200);
local SLOT_SEL = theme.u32(255, 210, 90, 255);
local SLOT_HOV = theme.u32(150, 200, 255, 255);
local GOLD = { 0.85, 0.75, 0.45, 1 };
local DIM      = theme.u32(150, 150, 160);
local V1, V2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };

function M.packet_in(e)
    if (e.id ~= 0x0C9) then return; end
    local d = e.data;
    if (d == nil or #d < 0x0C) then return; end
    local uid, idx, mode = struct.unpack('I', d, 0x04 + 1), struct.unpack('H', d, 0x08 + 1), struct.unpack('B', d, 0x0A + 1);
    if (uid ~= chk.uid) then chk.uid, chk.idx, chk.job, chk.lvl, chk.eq = uid, idx, { 0, 0 }, { 0, 0 }, {}; chk.ml, chk.ls = nil, nil; end
    if (mode == 1 and #d >= 0x26) then
        chk.job = { d:byte(0x22 + 1), d:byte(0x23 + 1) };
        chk.lvl = { d:byte(0x24 + 1), d:byte(0x25 + 1) };
        chk.ml = (#d >= 0x29 and bit.band(d:byte(0x28 + 1), 0x01) ~= 0) and d:byte(0x27 + 1) or nil;
        -- the shell's name and colour, read as meeb Linkshell reads a shell's own data (colour at 7, status 9, name from 10)
        chk.ls = nil;
        local mw = package.loaded['modules/mirrorwin'];
        if (struct.unpack('H', d, 0x0E + 1) ~= 0 and mw ~= nil and mw.ls_decode ~= nil) then
            local okl, nm, col = pcall(mw.ls_decode, ('\0'):rep(6) .. d:sub(0x20 + 1, 0x21 + 1) .. '\1' .. d:sub(0x10 + 1, 0x1F + 1));
            if (okl and nm ~= nil) then chk.ls = { nm, col }; end
        end
    elseif (mode == 2 and #d >= 0x23) then
        for i = 0, 7 do
            local item, kind = struct.unpack('H', d, 0x0B + i * 2 + 1), d:byte(0x1B + i + 1);
            if (kind < 16) then chk.eq[kind] = (item ~= 0 and item ~= 0xFFFF) and item or nil; end
        end
    elseif (mode == 3) then
        local n = d:byte(0x0B + 1);
        for i = 0, n - 1 do
            local o = 0x0C + i * 28;
            if (o + 3 > #d) then break; end
            local item, kind = struct.unpack('H', d, o + 1), d:byte(o + 2 + 1);
            if (kind < 16) then chk.eq[kind] = (item ~= 0 and item ~= 0xFFFF) and item or nil; end
        end
    end
end

local function res_of(id) return id and AshitaCore:GetResourceManager():GetItemById(id) or nil; end

local function draw(x, y)
    local sz, gap, pw = theme.px(40), theme.px(4), theme.px(290);   -- (slots as meeb Equipment's; pw: the item text's width)
    -- movable in Move windows (dev 12-19), saved as main_check_x / _y; else where the game's Check opens
    local sx, sy = tonumber(cfg.main_check_x), tonumber(cfg.main_check_y);
    if (sx ~= nil and sy ~= nil) then x, y = sx, sy; end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    snap.pre('check', true);
    local fp = theme.font_push((tonumber(cfg.main_fs) or 100) / 100);
    pcall(snap.raise, 'check');
    if (imgui.Begin('##meebui_check', P_OPEN, FLAGS)) then
        snap.post('check', snap.all);
        snap.grab('check');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('check')) then
            if (wx ~= cfg.main_check_x or wy ~= cfg.main_check_y) then cfg.main_check_x, cfg.main_check_y, moved = wx, wy, true; end
        elseif (moved) then
            moved = false;
            pcall(settings.save, 'bar');
        end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        local ok, nm = pcall(function () return AshitaCore:GetMemoryManager():GetEntity():GetName(chk.idx or 0); end);
        ML.title('Check' .. ((ok and nm and nm ~= '') and (': ' .. nm) or ''));
        if ((chk.job[1] or 0) > 0) then
            local t = ('%s%d'):format(JOBS[chk.job[1]] or '?', chk.lvl[1] or 0);
            if ((chk.job[2] or 0) > 0) then t = ('%s/%s%d'):format(t, JOBS[chk.job[2]] or '?', chk.lvl[2] or 0); end
            if (chk.ml ~= nil) then t = ('%s   Master level %d'):format(t, chk.ml); end
            imgui.TextColored(GOLD, t);
        elseif (next(chk.eq) ~= nil) then imgui.TextDisabled('Job hidden'); end
        if (chk.ls ~= nil) then
            if ((chk.job[1] or 0) > 0 or next(chk.eq) ~= nil) then imgui.SameLine(0, theme.px(14)); end
            imgui.TextColored(chk.ls[2], chk.ls[1]);
        end
        imgui.Dummy({ 0, theme.px(1) });
        local okr, cur = pcall(U.game_window_row, 'inspect ');
        cur = okr and cur or nil;
        local dl = imgui.GetWindowDrawList();
        local x0, y0 = imgui.GetCursorScreenPos();
        local okf, f = pcall(U.focus_id);
        local here = okf and f == 'inspect ';
        if (seen.uid ~= chk.uid) then seen.uid, seen.slot, seen.h = chk.uid, nil, 0; end
        imgui.BeginGroup();   -- the grid | the piece's name, stats and text
        imgui.BeginGroup();
        local hov, last = nil, seen.slot;
        for k = 1, 16 do
            local slot = EW.GRID[k];
            local cx, cy = x0 + ((k - 1) % 4) * (sz + gap), y0 + math.floor((k - 1) / 4) * (sz + gap);
            imgui.SetCursorScreenPos({ cx, cy });
            imgui.Dummy({ sz, sz });
            local over = imgui.IsItemHovered();
            local id = chk.eq[slot];
            V1[1], V1[2], V2[1], V2[2] = cx, cy, cx + sz, cy + sz;
            DL.AddRectFilled(dl, V1, V2, SLOT_BG, 3);
            local ic = id and EW.icon(id) or nil;
            if (ic ~= nil) then
                V1[1], V1[2], V2[1], V2[2] = cx + 2, cy + 2, cx + sz - 2, cy + sz - 2;
                DL.AddImage(dl, ic.ptr, V1, V2, UV0, UV1, 0xFFFFFFFF);
            else
                local t = EW.TAGS[slot + 1];
                local tw = imgui.CalcTextSize(t) or 0;
                theme.text_outlined(dl, cx + math.floor((sz - tw) / 2), cy + math.floor((sz - imgui.GetFontSize()) / 2), DIM, t);
            end
            if (over) then hov = slot; end
            local lit = (cur == k);   -- the game's cursor, taken as the same row-by-row order (dev to confirm)
            if (lit and cur ~= seen.cur) then seen.slot = slot; end   -- (moved here by the keys)
            if (lit or over or last == slot) then
                V1[1], V1[2], V2[1], V2[2] = cx, cy, cx + sz, cy + sz;
                if (lit) then ML.slot_lit(dl, cx, cy, sz, SLOT_SEL); else DL.AddRect(dl, V1, V2, SLOT_HOV, 3, 0, 2); end
            end
        end
        seen.cur = cur;
        if (hov ~= nil) then seen.slot = hov; end
        if (seen.slot == nil) then   -- nothing looked at yet: the first piece worn
            for k = 1, 16 do if (chk.eq[EW.GRID[k]] ~= nil) then seen.slot = EW.GRID[k]; break; end end
        end
        imgui.SetCursorScreenPos({ x0, y0 + 4 * (sz + gap) - gap });
        imgui.Dummy({ 4 * (sz + gap) - gap, 0 });   -- an item, so the group takes the grid's size
        imgui.EndGroup();
        imgui.SameLine(0, theme.px(12));
        imgui.BeginGroup();
        local py = imgui.GetCursorPosY();
        local res = (seen.slot ~= nil) and res_of(chk.eq[seen.slot]) or nil;
        if (res ~= nil) then NI.body(res, pw);
        elseif (seen.slot ~= nil) then imgui.TextDisabled(EW.NAMES[seen.slot + 1] .. ': nothing worn');
        else imgui.TextDisabled('No gear to show.'); end
        -- as wide and as tall as the tallest piece looked at, so the window doesn't jump from piece to piece
        seen.h = math.max(seen.h, imgui.GetCursorPosY() - py);
        imgui.SetCursorPosY(py + seen.h);
        imgui.Dummy({ pw, 0 });
        imgui.EndGroup();
        imgui.EndGroup();
        imgui.Dummy({ 0, theme.px(2) });
        ML.sel_push();
        ML.lit(cur == 17, not here, 4 * (sz + gap) - gap + theme.px(12) + pw);
        ML.icon('Bazaar');
        local wares = ML.selectable('View Wares##gcheck_wares', cur == 17);
        ML.sel_pop();
        if (wares and here and not snap.all) then
            pcall(U.game_pick, 'inspect ', 17, false);   -- one click (dev 12-22)
        end
        if (here) then ML.back('inspect '); end
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    if (cfg.main_replace ~= true) then M.restore(); return; end
    local ok, n = pcall(U.game_windows, WANT, out, false, true);
    if (not ok or n == 0) then M.restore(); return; end
    -- View Wares: the bazaar's list ('shop    ') opens over Check, and the item box is that list's: the game's own
    -- windows back while it is open (dev 12-19: meeb Check drew over a player's bazaar list)
    local oks, ns = pcall(U.game_windows, SHOPW, sout, false, true);
    if (oks and ns > 0) then M.restore(); return; end
    pcall(U.game_windows_vis, WANT, 0);   -- every frame while open, as meeb Equipment
    was_open = true;
    local fx, fy = out[2], out[3];
    local okm, m = pcall(U.game_windows, MOVE, mout, false, true);
    for k = 0, ((okm and m) or 0) - 1 do
        local id = mout[k * 5 + 1];
        pcall(MW.move_one, id, mout[k * 5 + 2], mout[k * 5 + 3]);
    end
    local ax, ay = MW.moved_at('inspect ');
    if (ax ~= nil) then fx, fy = ax, ay; end
    local d = imgui.GetIO().DisplaySize;
    draw(math.floor(fx * d.x), math.floor(fy * d.y));
end

function M.restore()
    if (was_open) then
        pcall(U.game_windows_vis, WANT, 1);
        for id in pairs(MOVE) do pcall(MW.unmove_id, id); end
        was_open = false;
    end
end

function M.set_cfg(t) cfg = t; end

return M;
