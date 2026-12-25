--[[
* MeebUI: meeb Macros (dev 12-25: a meeb version of the macro editor for 1.0). The set you're on: its 20 macros by name,
* Ctrl over Alt; point at one to read its six lines. Beside the game's Edit Macro windows, or any time with /meebui macros.
* < > change the set and the book with the game's own /macro set / book commands.
* Editing the text here writes into the game's memory, so it stays off until it is proven: /meebui macros edit (test).
* The game's own editor always works and is left as it is.
*
* Where the macros are: the client's macro store, one block of 0x2360 bytes: +4 the current set, 20 x 0x17C (Ctrl 1-0 then
* Alt 1-0; each u32, six 61 byte lines at +4, a 10 byte title at +0x172), +0x1DB8 u32 set x 2, +0x1DBC u32 book x 20 +
* set x 2, +0x1DC0 book, +0x1DC6 40 book names x 16 (lenonk/vana-client docs/modlog/menus.md; the 0x17C records as in
* the mcr*.dat files: squatched/macromog docs/DAT-FORMAT.md, and mcr.dat's 20 x 380 bytes). Found where the client makes
* it (push 0x2360, then the pointer it is kept in), and used only when all of it reads as that block: the set, the book
* and their sum agree, every text ends inside its field. Else nothing shows and the game's editor is the way.
* The file on disk is written by the game when you change set or zone.
--]]
require('common');
local bit      = require('bit');
local imgui    = require('imgui');
local chat     = require('chat');
local settings = require('settings');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local ML       = require('modules/menulook');
local U        = require('modules/ui');
local WP       = require('modules/winprobe');

local M = {};
local cfg = nil;
local rd8, rd32 = ashita.memory.read_uint8, ashita.memory.read_uint32;
local SIZE, REC = 0x2360, 0x17C;
local function say(s) print(chat.header(addon.name):append(chat.message(s))); end

-- a text field of n bytes: its bytes up to the 0, or nil when it doesn't end inside
local function field(p, n)
    local t = {};
    for i = 0, n - 1 do
        local c = rd8(p + i);
        if (c == 0) then return table.concat(t); end
        t[#t + 1] = string.char(c);
    end
    return nil;
end
local function rec(s, i) return s + 4 + i * REC; end
local function valid(s)
    if (WP.readable(s, SIZE) < SIZE) then return false; end
    local set2, sum, book = rd32(s + 0x1DB8), rd32(s + 0x1DBC), rd8(s + 0x1DC0);
    if (book > 39 or set2 > 18 or set2 % 2 ~= 0 or sum ~= book * 20 + set2) then return false; end
    for b = 0, 39 do if (field(s + 0x1DC6 + b * 16, 16) == nil) then return false; end end
    for i = 0, 19 do
        if (field(rec(s, i) + 0x172, 10) == nil) then return false; end
        for k = 0, 5 do if (field(rec(s, i) + 4 + k * 61, 61) == nil) then return false; end end
    end
    return true;
end
M.valid = valid;

local cell, tried = nil, -100;   -- where the client keeps the block's address
local function store()
    if (cell ~= nil) then
        local s = rd32(cell);
        if (valid(s)) then return s; end
        return nil;
    end
    if (os.clock() - tried < 5) then return nil; end   -- (not made yet at the character list)
    tried = os.clock();
    for n = 0, 7 do
        local ok, p = pcall(ashita.memory.find, 'FFXiMain.dll', 0, '6860230000', 0, n);
        if (not ok or p == nil or p == 0) then break; end
        for o = 5, 0x60 do
            if (rd8(p + o) == 0xA3) then   -- mov [cell], eax
                local a = rd32(p + o + 1);
                if (a >= 0x10000 and a < 0xFFFF0000 and a % 4 == 0) then
                    local okr, s = pcall(function () return (WP.readable(a, 4, true) == 4) and rd32(a) or 0; end);
                    if (okr and s ~= 0 and valid(s)) then cell = a; return s; end
                end
            end
        end
    end
    return nil;
end

-- the set in memory: { book, set, bname, [0-19] = { title, line x 6 } }
function M.read()
    local s = store();
    if (s == nil) then return nil; end
    local t = { at = s, book = rd8(s + 0x1DC0) + 1, set = rd32(s + 0x1DB8) / 2 + 1 };
    t.bname = field(s + 0x1DC6 + (t.book - 1) * 16, 16);
    if (t.bname == '') then t.bname = 'Book ' .. t.book; end
    for i = 0, 19 do
        local r = { title = field(rec(s, i) + 0x172, 10) };
        for k = 0, 5 do r[k + 1] = field(rec(s, i) + 4 + k * 61, 61); end
        t[i] = r;
    end
    return t;
end

-- the game's text as plain letters: auto-translate and other special bytes as {..}
local function plain(s)
    local out, i = {}, 1;
    while (i <= #s) do
        local c = s:byte(i);
        if (c == 0xFD) then out[#out + 1] = '{auto-translate}'; i = i + 6;
        elseif (c >= 0x20 and c < 0x7F) then out[#out + 1] = string.char(c); i = i + 1;
        else out[#out + 1] = '?'; i = i + ((c >= 0x80) and 2 or 1); end
    end
    return table.concat(out);
end
M.plain = plain;
local function ascii(s) return s:find('[^\32-\126]') == nil; end

------------------------------------------------------------
-- Editing (test only: /meebui macros edit)
------------------------------------------------------------
local edit_on = false;            -- this session only
local undo = nil;                 -- { book, set, i, old = { title, lines } }
local saved = {};                 -- sets written to macro_backup.txt this session
local function put(p, n, str)
    for i = 0, n - 1 do ashita.memory.write_uint8(p + i, (i < #str) and str:byte(i + 1) or 0); end
end
local function backup(t)
    local key = t.book .. '/' .. t.set;
    if (saved[key]) then return true; end
    local fh = io.open(AshitaCore:GetInstallPath() .. 'config\\addons\\meebui\\macro_backup.txt', 'a');
    if (fh == nil) then return false; end
    fh:write(('=== %s  book %d (%s) set %d\n'):format(os.date('%Y-%m-%d %H:%M'), t.book, plain(t.bname), t.set));
    for i = 0, 19 do
        fh:write(('[%s%d] %s\n'):format((i < 10) and 'Ctrl' or 'Alt', (i % 10 + 1) % 10, plain(t[i].title)));
        for k = 1, 6 do if (t[i][k] ~= '') then fh:write('    ', plain(t[i][k]), '\n'); end end
    end
    fh:close();
    saved[key] = true;
    return true;
end
-- why it can't be saved, or nil once written and read back
function M.write(t, i, new)
    if (#new.title > 8) then return 'a name is 8 letters at most.'; end
    for k = 1, 6 do if (#new[k] > 60) then return ('line %d is over 60 letters.'):format(k); end end
    local now = M.read();
    if (now == nil or now.at ~= t.at or now.book ~= t.book or now.set ~= t.set) then return 'the set changed. Click the macro again.'; end
    if (U.game_window_addr('macro   ') ~= nil) then return 'close the game\'s own macro editor first.'; end
    if (not backup(now)) then return 'no backup could be written, so nothing was changed.'; end
    local r, old = rec(now.at, i), { title = now[i].title };
    for k = 1, 6 do old[k] = now[i][k]; end
    if (new.title ~= old.title) then put(r + 0x172, 10, new.title); end
    for k = 1, 6 do if (new[k] ~= old[k]) then put(r + 4 + (k - 1) * 61, 61, new[k]); end end
    undo = { book = now.book, set = now.set, i = i, old = old };
    local back = M.read();
    if (back == nil or back[i].title ~= new.title) then return 'it did not read back right. The old text is in macro_backup.txt.'; end
    for k = 1, 6 do if (back[i][k] ~= new[k]) then return 'it did not read back right. The old text is in macro_backup.txt.'; end end
    return nil;
end

------------------------------------------------------------
-- The window
------------------------------------------------------------
local P_OPEN = { true };
local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoBackground);
local WANT = { ['mcrselec'] = true, ['mcr1edit'] = true, ['mcr2edit'] = true, ['macro   '] = true };
local out, moved, by_cmd = {}, false, false;
local pick, seen, cache = nil, nil, { at = -10 };   -- pick: the one clicked (editing); seen: the last one pointed at
local BUFS = nil;                  -- the fields being edited: { key, title = { '' }, [1-6] = { '' } }
local function cmd(s) AshitaCore:GetChatManager():QueueCommand(1, s); end

local function draw(t)
    local d = imgui.GetIO().DisplaySize;
    imgui.SetNextWindowPos({ tonumber(cfg.macrow_x) or math.floor(d.x * 0.3), tonumber(cfg.macrow_y) or math.floor(d.y * 0.15) }, ImGuiCond_Always);
    snap.pre('macrow', true);
    local fp = theme.font_push((tonumber(cfg.main_fs) or 100) / 100);
    if (imgui.Begin('##meebui_macros', P_OPEN, FLAGS)) then
        snap.post('macrow', snap.all);
        snap.grab('macrow');
        local wx, wy = imgui.GetWindowPos();
        if (snap.dragging('macrow')) then cfg.macrow_x, cfg.macrow_y, moved = wx, wy, true;
        elseif (moved) then moved = false; pcall(settings.save, 'bar'); end
        local ww, wh = imgui.GetWindowSize();
        theme.plate(imgui.GetWindowDrawList(), wx, wy, wx + ww, wy + wh, ML.bg(), 'cmd');
        ML.title('Macros');
        -- as wide as the longest name in this set, in the font in use (8-letter names were cut)
        local names, cw = {}, imgui.CalcTextSize('0 (no name)') or 0;
        for i = 0, 19 do
            local nm = plain(t[i].title);
            if (nm == '') then nm = (t[i][1] ~= '') and '(no name)' or '-'; end
            names[i] = ('%d %s'):format((i % 10 + 1) % 10, nm);
            cw = math.max(cw, imgui.CalcTextSize(names[i]) or 0);
        end
        cw = math.ceil(cw) + theme.px(12);
        local x0 = math.ceil(imgui.CalcTextSize('Ctrl') or 0) + theme.px(16);
        if (imgui.SmallButton('<##mmb')) then cmd('/macro book ' .. ((t.book - 2) % 40 + 1)); end
        imgui.SameLine(); if (imgui.SmallButton('>##mmb')) then cmd('/macro book ' .. (t.book % 40 + 1)); end
        imgui.SameLine(); imgui.TextColored(ML.accent(), ('%s (book %d)'):format(plain(t.bname), t.book));
        imgui.SameLine(x0 + cw * 5); if (imgui.SmallButton('<##mms')) then cmd('/macro set ' .. ((t.set - 2) % 10 + 1)); end
        imgui.SameLine(); if (imgui.SmallButton('>##mms')) then cmd('/macro set ' .. (t.set % 10 + 1)); end
        imgui.SameLine(); imgui.TextColored(ML.accent(), 'Set ' .. t.set);
        -- the one read below: the last pointed at, else the first that holds anything
        local at = seen;
        if (edit_on) then at = pick; end
        if (at == nil and not edit_on) then
            for i = 0, 19 do if (t[i].title ~= '' or t[i][1] ~= '') then at = i; break; end end
        end
        ML.sel_push();
        for row = 0, 1 do
            ML.soft((row == 0) and 'Ctrl' or 'Alt');
            for c = 0, 9 do
                local i = row * 10 + c;
                imgui.SameLine(x0 + c * cw);
                ML.lit(at == i, false, cw - theme.px(6));
                if (ML.selectable(('%s##mm%d'):format(names[i], i), at == i, 0, { cw - theme.px(6), 0 }) and not snap.all) then
                    pick, BUFS = i, nil;
                end
                if (imgui.IsItemHovered()) then seen = i; end
            end
        end
        ML.sel_pop();
        if (at ~= nil) then
            local m = t[at];
            imgui.Separator();
            imgui.TextColored(ML.accent(), ('%s %d'):format((at < 10) and 'Ctrl' or 'Alt', (at % 10 + 1) % 10));
            if (not edit_on) then
                imgui.SameLine(); imgui.Text(plain(m.title));
                -- (always six lines, so the window keeps its size while the mouse moves over the macros)
                local n = 0;
                for k = 1, 6 do if (m[k] ~= '') then n = n + 1; imgui.TextColored(ML.text(), plain(m[k])); end end
                if (n == 0) then n = 1; ML.soft('Empty.'); end
                for _ = n + 1, 6 do imgui.Text(' '); end
            else
                local key = t.book .. '/' .. t.set .. '/' .. pick;
                if (BUFS == nil or BUFS.key ~= key) then
                    BUFS = { key = key, title = { m.title } };
                    for k = 1, 6 do BUFS[k] = { m[k] }; end
                end
                imgui.SetNextItemWidth(theme.px(120));
                if (ascii(m.title)) then imgui.InputText('Name##mmt', BUFS.title, 9); else ML.soft(plain(m.title)); end
                for k = 1, 6 do
                    -- a line with auto-translate in it can't be typed here: the game's editor keeps it whole
                    if (ascii(m[k])) then imgui.SetNextItemWidth(theme.px(560)); imgui.InputText('##mml' .. k, BUFS[k], 61);
                    else ML.soft(plain(m[k]) .. '   (edit in the game\'s own editor)'); end
                end
                if (imgui.Button('Save##mm')) then
                    local new = { title = ascii(m.title) and BUFS.title[1] or m.title };
                    for k = 1, 6 do new[k] = ascii(m[k]) and BUFS[k][1] or m[k]; end
                    local why = M.write(t, pick, new);
                    cache.at = -10;
                    say('meeb Macros: ' .. (why or 'saved. The game keeps it when you change set or zone.'));
                end
                if (undo ~= nil and undo.book == t.book and undo.set == t.set) then
                    imgui.SameLine();
                    if (imgui.Button('Undo##mm')) then
                        local u = undo;
                        local why = M.write(t, u.i, u.old);
                        undo, BUFS, cache.at = nil, nil, -10;
                        say('meeb Macros: ' .. (why or 'put back.'));
                    end
                end
            end
        end
        if (by_cmd and ML.close('##meebui_macros_x')) then by_cmd = false; end
        local okf, f = pcall(U.focus_id);
        if (okf and WANT[f]) then ML.back(f); end   -- right click: back, as Escape
    end
    imgui.End();
    theme.font_pop(fp);
end

function M.render()
    if (cfg == nil) then return; end
    local show = by_cmd;
    if (not show and cfg.main_replace == true) then
        local ok, n = pcall(U.game_windows, WANT, out, false, true);
        show = ok and (n or 0) > 0;
    end
    if (not show) then pick, seen, BUFS = nil, nil, nil; return; end
    local now = os.clock();
    if (now - cache.at > 0.25) then cache.at, cache.t = now, M.read(); end
    if (cache.t ~= nil) then draw(cache.t); end
end

function M.set_cfg(t) cfg = t; end
function M.command(arg)
    if (cfg == nil) then return nil; end
    if (arg == 'reset') then
        cfg.macrow_x, cfg.macrow_y = nil, nil;
        pcall(snap.detach, 'macrow'); pcall(settings.save, 'bar');
        return 'meeb Macros: back where it opens.';
    elseif (arg == 'edit') then
        edit_on = not edit_on; BUFS = nil;
        return 'meeb Macros: editing ' .. (edit_on and 'on until you reload (test). A copy of each set you change goes to macro_backup.txt.' or 'off.');
    end
    by_cmd = not by_cmd;
    cache.at = -10;
    if (by_cmd and M.read() == nil) then by_cmd = false; return 'meeb Macros: the game\'s macros can\'t be read here. Use Menu > Macros.'; end
    return nil;
end
return M;
