--[[
* Fonts for MeebUI's own text: Ashita's, or one of this PC's fonts, picked per part (a "slot"):
*   chat ... meebChat                                         (Settings > meebChat > Window > Font)
*   bar .... the target bar, its panels, the focus target, the self bar and the meeb action bar
*                                                             (Settings > Target bar > Target > Font)
*
*   when ......... only while MeebUI loads. ImGui's fonts share one atlas, and adding one while a frame is being drawn
*                  can crash the game (XIUI libs/imtext.lua: EXCEPTION_ACCESS_VIOLATION; it adds fonts in its load
*                  event only). So a pick is saved, and the page has a button that reloads MeebUI.
*   once ......... F.add keeps one ImFont per file: two parts with the same font, and meebChat's Japanese one, share it.
*   what ......... config/addons/meebui/<slot>font.lua, for this PC (every character): { name, file, state, pid }. The
*                  file is there only after a pick; without it nothing here runs and the part looks as it always did.
*   state ........ 'new' (picked) -> 'trying' (written just before the font is added, with this game's process id) ->
*                  'ok' (drawn). A font found at 'trying' took that game or MeebUI down with it: left out, said once,
*                  kept as picked. Another game that is still running (boxes reloaded together) doesn't count.
*   list ......... the fonts Windows lists in its registry (Fonts key, this user's too); .ttf .ttc .otf only.
*   check() ...... reads the file's own tables before ImGui gets it, by the rules of its loader (stb_truetype,
*                  stbtt_InitFont): the tables it needs, a Unicode map, every plain letter, digit and sign there.
*   drawing ...... F.push(slot, m) / F.pop in place of theme.font_push: theme.face is the slot's font meanwhile, so
*                  theme.font_push inside it keeps that font. meebChat: a word with a character the font lacks draws in
*                  Ashita's font, else the Japanese one (goomchat.lua jp()), moved onto the same base line (F.drop).
*   preview ...... a picture of a sample line by the text library the party list uses (libs/gdifonts), which can draw
*                  any installed font at any time without touching ImGui's atlas.
* A new part: a row in SLOTS, F.push / F.pop round its draw (meebui.lua), F.setting('Font', slot, px, tip) on its page.
]]--

require('common');
local ffi   = require('ffi');
local imgui = require('imgui');
local chat  = require('chat');
local W     = require('modules/widgets');
local theme = require('modules/theme');
local textload = require('modules/textload');
local DL = theme.DL;

local F = { base = nil };   -- base: Ashita's own font, this frame's
local SLOTS = {
    chat = { who = 'meebChat', where = 'Settings > meebChat > Font', sample = '10:42  Hello, Vana\'diel!  188 hit, Fire V 24,310' },
    bar  = { who = 'the target bar', where = 'Settings > Target bar > Target > Font', sample = '18.6  74%  Apex Crab  Lv2  MB 3.6s  1m 45s' },
};

local BASE_ASC = 0.75;   -- Agave (Ashita's font): ascent / (ascent - descent) in its own hhea table (1536, -512)
local MAX_MB = 40;       -- the whole file goes into the game's memory: none bigger than this

local function say(s) print(chat.header('MeebUI'):append(chat.message(s))); end
local function path(id) return ('%sconfig\\addons\\meebui\\%sfont.lua'):format(AshitaCore:GetInstallPath(), id); end
local function windir() return (os.getenv('WINDIR') or 'C:\\Windows') .. '\\Fonts\\'; end

----------------------------------------------------------------------------------------------------
-- the saved pick
----------------------------------------------------------------------------------------------------
-- z.saved: { name, file, state, pid } or nil (Ashita's own); z: the slot
local function read(id)
    local fn = textload.file(path(id));
    if (fn == nil) then return nil; end
    local ok, t = pcall(fn);
    if (not ok or type(t) ~= 'table' or type(t.file) ~= 'string' or t.file == '') then return nil; end
    return { name = (type(t.name) == 'string' and t.name ~= '') and t.name or t.file, file = t.file, state = t.state or 'new',
        pid = tonumber(t.pid) };
end
local function write(z)
    local v = z.saved;
    if (v == nil) then os.remove(path(z.id)); return true; end
    pcall(ashita.fs.create_directory, ('%sconfig\\addons\\meebui\\'):format(AshitaCore:GetInstallPath()));
    local f = io.open(path(z.id), 'wb');
    if (f == nil) then return false; end
    f:write(('return { name = %q, file = %q, state = %q, pid = %d };\n'):format(v.name, v.file, v.state, v.pid or 0));
    f:close();
    return true;
end
-- the state alone; another box may have picked another font meanwhile, and its pick stays
local function set_state(z, st)
    z.saved.state = st;
    local now = read(z.id);
    if (now ~= nil and now.file == z.saved.file) then write(z); end
end
for _, d in ipairs({ 'uint32_t __stdcall GetCurrentProcessId();', 'void* __stdcall OpenProcess(uint32_t access, int inherit, uint32_t pid);',
    'uint32_t __stdcall WaitForSingleObject(void* h, uint32_t ms);', 'int __stdcall CloseHandle(void* h);' }) do pcall(ffi.cdef, d); end
local function my_pid() local ok, n = pcall(function () return tonumber(ffi.C.GetCurrentProcessId()); end); return ok and n or 0; end
-- another game with this process id, still running
local function running(pid)
    if (pid == nil or pid == 0 or pid == my_pid()) then return false; end
    local ok, r = pcall(function ()
        local h = ffi.C.OpenProcess(0x100000, 0, pid);   -- SYNCHRONIZE
        if (h == nil) then return false; end
        local w = ffi.C.WaitForSingleObject(h, 0);
        ffi.C.CloseHandle(h);
        return w == 258;   -- WAIT_TIMEOUT: not ended
    end);
    return ok and r == true;
end

----------------------------------------------------------------------------------------------------
-- a font file's own tables
----------------------------------------------------------------------------------------------------
local function u16(s, o) local a, b = s:byte(o + 1, o + 2); return (b ~= nil) and a * 256 + b or 0; end
local function u32(s, o) return u16(s, o) * 65536 + u16(s, o + 2); end

-- the glyph of code point c in the map at o of a cmap table (formats 0, 4, 6, 12, 13), 0: none
local function glyph(d, o, c)
    local fmt = u16(d, o);
    if (fmt == 0) then return (c < u16(d, o + 2) - 6) and (d:byte(o + 7 + c) or 0) or 0; end
    if (fmt == 6) then
        local first, n = u16(d, o + 6), u16(d, o + 8);
        return (c >= first and c < first + n) and u16(d, o + 10 + (c - first) * 2) or 0;
    end
    if (fmt == 4) then
        local segx2 = u16(d, o + 6);
        for i = 0, segx2 / 2 - 1 do
            if (c <= u16(d, o + 14 + i * 2)) then
                local start = u16(d, o + 16 + segx2 + i * 2);
                if (c < start) then return 0; end
                local ro_at = o + 16 + segx2 * 3 + i * 2;
                local ro, delta = u16(d, ro_at), u16(d, o + 16 + segx2 * 2 + i * 2);
                local g = (ro == 0) and c or u16(d, ro_at + ro + (c - start) * 2);
                if (g == 0) then return 0; end
                return (g + delta) % 65536;
            end
        end
        return 0;
    end
    if (fmt == 12 or fmt == 13) then
        for i = 0, u32(d, o + 12) - 1 do
            local g = o + 16 + i * 12;
            local a, b = u32(d, g), u32(d, g + 4);
            if (c < a) then return 0; end
            if (c <= b) then return u32(d, g + 8) + ((fmt == 12) and (c - a) or 0); end
        end
    end
    return 0;
end

-- { asc = share of the line above the base line, em = em size / line height, family, bold, italic } of a font file (the
-- first font of a .ttc, the one ImGui loads); nil and why when ImGui can't draw the chat with it
local function check_file(file)
    local f = io.open(file, 'rb');
    if (f == nil) then return nil, 'its file is not there any more'; end
    local function at(o, n) f:seek('set', o); return f:read(n) or ''; end
    local size = f:seek('end') or 0;
    if (size > MAX_MB * 1048576) then f:close(); return nil, 'its file is too big'; end
    local base, head = 0, at(0, 16);
    if (head:sub(1, 4) == 'ttcf') then base = u32(head, 12); head = at(base, 12); end
    local tag = head:sub(1, 4);
    if (tag ~= '\0\1\0\0' and tag ~= 'OTTO' and tag ~= 'true') then f:close(); return nil, 'not a kind of font it can load'; end
    local tab, dir = { }, at(base + 12, u16(head, 4) * 16);
    for i = 0, u16(head, 4) - 1 do tab[dir:sub(i * 16 + 1, i * 16 + 4)] = { u32(dir, i * 16 + 8), u32(dir, i * 16 + 12) }; end
    local function tb(t) return (tab[t] ~= nil) and at(tab[t][1], math.min(tab[t][2], 4 * 1048576)) or ''; end
    local whole = tab['head'] and tab['hhea'] and tab['hmtx'] and tab['cmap'] and ((tab['glyf'] and tab['loca']) or tab['CFF ']);
    if (not whole) then f:close(); return nil, 'not a kind of font it can load'; end
    local hh, hd, cm, nm = tb('hhea'), tb('head'), tb('cmap'), tb('name');
    f:close();
    -- the Unicode map ImGui takes: the last one of platform 0, or 3 with encoding 1 or 10
    local map = nil;
    for i = 0, u16(cm, 2) - 1 do
        local pid, enc = u16(cm, 4 + i * 8), u16(cm, 6 + i * 8);
        if (pid == 0 or (pid == 3 and (enc == 1 or enc == 10))) then map = u32(cm, 8 + i * 8); end
    end
    if (map == nil) then return nil, 'it has symbols, not letters'; end
    for c = 0x21, 0x7E do if (glyph(cm, map, c) == 0) then return nil, 'it has no plain English letters'; end end
    local function s16(s, o) local v = u16(s, o); return (v >= 32768) and v - 65536 or v; end
    local asc, desc, em = s16(hh, 4), s16(hh, 6), u16(hd, 18);
    if (asc - desc <= 0 or em == 0) then return nil, 'its sizes are missing'; end
    local r = { asc = asc / (asc - desc), em = em / (asc - desc) };
    -- the family and style names Windows knows it by (name table: 1 and 2; English first)
    local got, best = { }, { };
    for i = 0, u16(nm, 2) - 1 do
        local o = 6 + i * 12;
        local id, lang = u16(nm, o + 6), u16(nm, o + 4);
        if (u16(nm, o) == 3 and (id == 1 or id == 2) and (got[id] == nil or (lang == 0x409 and best[id] ~= 0x409))) then
            local p = u16(nm, 4) + u16(nm, o + 10);
            got[id], best[id] = nm:sub(p + 1, p + u16(nm, o + 8)):gsub('(.)(.)', function (a, b) return (a == '\0') and b or '?'; end), lang;
        end
    end
    r.family = (got[1] ~= nil and not got[1]:find('?', 1, true)) and got[1] or nil;
    local st = (got[2] or ''):lower();
    r.bold, r.italic = st:find('bold', 1, true) ~= nil, st:find('italic', 1, true) ~= nil or st:find('oblique', 1, true) ~= nil;
    return r;
end
local known = { };   -- file -> { info or false, why }
local function check(file)
    local k = known[file];
    if (k == nil) then
        local ok, r, why = pcall(check_file, file);
        if (not ok) then r, why = nil, 'its file could not be read'; end
        k = { r or false, why };
        known[file] = k;
    end
    return k[1] or nil, k[2];
end
F.check = check;

----------------------------------------------------------------------------------------------------
-- loading (once, when this file runs: MeebUI's own load)
----------------------------------------------------------------------------------------------------
-- Ashita 4.3+ only: there PushFont takes a size; before that a font keeps the size it was loaded at
F.can = false;
do
    local ok, st = pcall(imgui.GetStyle);
    F.can = ok and st ~= nil and type(st.FontSizeBase) == 'number';
end
-- the font of a file, added once however many parts use it; nil when it can't be. While MeebUI loads only.
local added = { };   -- path, lower case -> ImFont
function F.add(file)
    local k = file:lower();
    if (added[k] == nil) then
        local ok, r = pcall(imgui.AddFontFromFileTTF, file, 20);
        added[k] = (ok and r ~= nil) and r or false;
    end
    return added[k] or nil;
end
-- z.face: its loaded ImFont; z.loaded: that file; z.m: check()'s numbers; z.failed: the file left out, z.note: why
for id, z in pairs(SLOTS) do
    z.id, z.drawn, z.said = id, 0, false;
    z.saved = read(id);
    local v = z.saved;
    if (v ~= nil and F.can) then
        local tail = ', so ' .. z.who .. ' uses the default font.';
        if (v.state == 'trying' and not running(v.pid)) then
            z.note = v.name .. ' didn\'t load properly last time' .. tail;
        else
            local m, why = check(v.file);
            if (m == nil) then
                z.note = ('%s can\'t be used (%s)%s'):format(v.name, why, tail);
            else
                if (v.state ~= 'ok') then v.state, v.pid = 'trying', my_pid(); write(z); end
                local r = F.add(v.file);
                if (r ~= nil) then z.face, z.loaded, z.m = r, v.file, m;
                else z.note = v.name .. ' couldn\'t be loaded' .. tail; end
            end
        end
        if (z.note ~= nil) then z.failed = v.file; end
    end
end
function F.face(id) return SLOTS[id].face; end

-- m times the current text size, in the slot's font; returns true when pushed (F.pop). No font picked: theme.font_push.
function F.push(id, m)
    local z = SLOTS[id];
    if (z.note ~= nil and not z.said) then z.said = true; say(z.note .. ' ' .. z.where .. ' has the others.'); end
    if (z.face == nil) then return theme.font_push(m); end
    F.base = imgui.GetFont();
    imgui.PushFont(z.face, math.max(6, math.floor(imgui.GetFontSize() * (m or 1) + 0.5)));
    theme.face = z.face;
    if (z.saved ~= nil and z.saved.state == 'trying' and z.saved.file == z.loaded) then
        z.drawn = z.drawn + 1;
        if (z.drawn > 10) then set_state(z, 'ok'); end
    end
    return true;
end
function F.pop(pushed) theme.face = nil; theme.font_pop(pushed); end

-- how far down (px) a word in another font goes at size fs, so it sits on the slot's font's base line
-- (ImGui: base line = ceil(ascent share x size) below the top); asc: that font's share, nil: Ashita's own
function F.drop(id, fs, asc)
    local m = SLOTS[id].m;
    if (m == nil) then return 0; end
    return math.ceil(m.asc * fs) - math.ceil((asc or BASE_ASC) * fs);
end

----------------------------------------------------------------------------------------------------
-- this PC's fonts
----------------------------------------------------------------------------------------------------
-- UTF-16 (n units at p) -> UTF-8
local function utf8(p, n)
    local out, i = { }, 0;
    while (i < n) do
        local c = p[i];
        if (c == 0) then break; end
        if (c >= 0xD800 and c < 0xDC00 and i + 1 < n) then c = 0x10000 + (c - 0xD800) * 1024 + (p[i + 1] - 0xDC00); i = i + 1; end
        if (c < 0x80) then out[#out + 1] = string.char(c);
        elseif (c < 0x800) then out[#out + 1] = string.char(0xC0 + math.floor(c / 64), 0x80 + c % 64);
        elseif (c < 0x10000) then out[#out + 1] = string.char(0xE0 + math.floor(c / 4096), 0x80 + math.floor(c / 64) % 64, 0x80 + c % 64);
        else out[#out + 1] = string.char(0xF0 + math.floor(c / 262144), 0x80 + math.floor(c / 4096) % 64, 0x80 + math.floor(c / 64) % 64, 0x80 + c % 64); end
        i = i + 1;
    end
    return table.concat(out);
end
-- name -> file from one registry key (its value names are 'Arial Bold (TrueType)', its values a file name in
-- Windows' Fonts folder or a whole path); put(name, file) each
local function reg_fonts(root, put)
    for _, d in ipairs({
        'int32_t __stdcall RegOpenKeyExA(void* key, const char* sub, uint32_t opt, uint32_t sam, void** out);',
        'int32_t __stdcall RegEnumValueW(void* key, uint32_t i, uint16_t* name, uint32_t* cch, uint32_t* res, uint32_t* type, uint8_t* data, uint32_t* cb);',
        'int32_t __stdcall RegCloseKey(void* key);',
    }) do pcall(ffi.cdef, d); end
    local A = ffi.load('advapi32');
    local out = ffi.new('void*[1]');
    -- 0x101: KEY_QUERY_VALUE, KEY_WOW64_64KEY (the game is 32-bit)
    if (A.RegOpenKeyExA(ffi.cast('void*', ffi.cast('intptr_t', root)), 'SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Fonts', 0, 0x101, out) ~= 0) then return; end
    local name, data = ffi.new('uint16_t[512]'), ffi.new('uint16_t[1024]');
    local cch, cb, ty = ffi.new('uint32_t[1]'), ffi.new('uint32_t[1]'), ffi.new('uint32_t[1]');
    for i = 0, 4999 do
        cch[0], cb[0] = 512, 2048;
        local r = A.RegEnumValueW(out[0], i, name, cch, nil, ty, ffi.cast('uint8_t*', data), cb);
        if (r == 259) then break; end   -- ERROR_NO_MORE_ITEMS
        if (r == 0 and ty[0] == 1) then put(utf8(name, cch[0]), utf8(data, math.floor(cb[0] / 2))); end
    end
    A.RegCloseKey(out[0]);
end
local list = nil;   -- { { name, file, low } }, sorted; read on the first look at the list
local function fonts()
    if (list ~= nil) then return list; end
    list = { };
    local seen = { };
    local function put(name, file)
        local ext = file:lower():match('%.(%w+)$');
        if (ext ~= 'ttf' and ext ~= 'ttc' and ext ~= 'otf') then return; end
        -- (io.open and ImGui read a path in different code pages: plain ones only)
        if (file:find('[\128-\255]')) then return; end
        if (not file:find('[\\/]')) then file = windir() .. file; end
        name = name:gsub('%s*%([^%(%)]*%)%s*$', '');
        if (ext == 'ttc') then name = name:gsub('%s+&%s.*$', ''); end   -- 'MS Gothic & MS UI Gothic': the first, the one ImGui loads
        if (name == '' or seen[name:lower()]) then return; end
        seen[name:lower()] = true;
        list[#list + 1] = { name = name, file = file, low = name:lower() };
    end
    pcall(reg_fonts, -2147483646, put);   -- HKEY_LOCAL_MACHINE (0x80000002)
    pcall(reg_fonts, -2147483647, put);   -- HKEY_CURRENT_USER (0x80000001): fonts installed for this user only
    if (#list == 0) then   -- the registry said nothing: the usual ones that are there
        for _, e in ipairs({ { 'Arial', 'arial.ttf' }, { 'Arial Bold', 'arialbd.ttf' }, { 'Calibri', 'calibri.ttf' }, { 'Consolas', 'consola.ttf' },
            { 'Courier New', 'cour.ttf' }, { 'Georgia', 'georgia.ttf' }, { 'Segoe UI', 'segoeui.ttf' }, { 'Tahoma', 'tahoma.ttf' },
            { 'Times New Roman', 'times.ttf' }, { 'Trebuchet MS', 'trebuc.ttf' }, { 'Verdana', 'verdana.ttf' } }) do
            local f = io.open(windir() .. e[2], 'rb');
            if (f ~= nil) then f:close(); put(e[1], e[2]); end
        end
    end
    table.sort(list, function (a, b) return a.low < b.low; end);
    return list;
end
F.fonts = fonts;

----------------------------------------------------------------------------------------------------
-- the preview picture
----------------------------------------------------------------------------------------------------
local gdi = nil;       -- libs/gdifonts, false: it didn't load
local pic = { };       -- slot .. 'sel' / 'hov' -> { key, g, tex, w, h, u, v }
local P1, P2, UV0, UV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };
local function picture(z, which, file, px)
    local m = check(file);
    if (m == nil or m.family == nil) then return nil; end
    if (gdi == nil) then
        local ok, lib = pcall(require, 'libs/gdifonts/include');
        gdi = (ok and type(lib) == 'table') and lib or false;
    end
    if (not gdi) then return nil; end
    px = math.max(6, math.floor(px * m.em + 0.5));
    local key = file .. '|' .. px;
    local slot = z.id .. which;
    local p = pic[slot];
    if (p ~= nil and p.key == key) then return p.tex and p or nil; end
    p = { key = key };   -- (the old picture was last drawn in a frame that is over: the garbage collector frees it)
    pic[slot] = p;
    local ok = pcall(function ()
        if (not gdi:get_font_available(m.family)) then return; end
        p.g = gdi:create_object({ font_family = m.family, font_flags = (m.bold and 1 or 0) + (m.italic and 2 or 0), font_height = px,
            font_color = 0xFFFFFFFF, outline_width = 0, outline_color = 0, text = z.sample }, true);
        local tex, r = p.g:get_texture();
        if (tex == nil or r == nil) then return; end
        local res, desc = tex:GetLevelDesc(0);
        if (res ~= 0 or desc == nil) then return; end
        p.w, p.h = r.right, r.bottom;
        p.u, p.v = p.w / tonumber(desc.Width), p.h / tonumber(desc.Height);
        p.id, p.tex = tonumber(ffi.cast('uint32_t', tex)), tex;
    end);
    if (not ok) then p.tex = nil; end
    return p.tex and p or nil;
end
local function draw_picture(p)
    local x, y = imgui.GetCursorScreenPos();
    P1[1], P1[2], P2[1], P2[2] = x, y, x + p.w, y + p.h;
    UV1[1], UV1[2] = p.u, p.v;
    DL.AddImage(imgui.GetWindowDrawList(), p.id, P1, P2, UV0, UV1, 0xFFFFFFFF);
    imgui.Dummy({ p.w, p.h });
end

----------------------------------------------------------------------------------------------------
-- the settings row
----------------------------------------------------------------------------------------------------
local q = { '' };   -- the filter box
local function pick(z, name, file)
    if (file ~= nil) then
        local m, why = check(file);
        if (m == nil) then z.bad = ('%s can\'t be used: %s.'):format(name, why); return; end
    end
    z.bad = nil;   -- why the last click could not be used
    if (file ~= nil) then z.saved = { name = name, file = file, state = (file == z.loaded) and 'ok' or 'new' }; else z.saved = nil; end
    if (not write(z)) then z.bad = ('Not saved: config\\addons\\meebui\\%sfont.lua could not be written.'):format(z.id); end
end
-- label first, and the tip in the call: the settings search reads both. text_px: the part's own text size now, so the
-- preview is as big as the part's text
function F.setting(label, id, text_px, tip)
    local z, fs = SLOTS[id], imgui.GetFontSize();
    W.row_label(label, fs * 12);
    if (not F.can) then
        imgui.TextDisabled('Default (another font needs Ashita 4.3 or newer)');
        return;
    end
    if (os.clock() - (z.read_at or -9) > 2) then   -- (another box's pick shows here too)
        z.read_at = os.clock();
        if (z.saved == nil or z.saved.state ~= 'trying') then z.saved = read(id); end
    end
    imgui.SetNextItemWidth(fs * 16);
    if (imgui.BeginCombo('##font_' .. id, (z.saved ~= nil) and z.saved.name or 'Default')) then
        if (imgui.IsWindowAppearing()) then q[1] = ''; imgui.SetKeyboardFocusHere(); end
        imgui.SetNextItemWidth(-1);
        imgui.InputTextWithHint('##font_q', 'type to find a font', q, 64);
        local s = q[1]:lower();
        if (s == '' or ('default'):find(s, 1, true)) then
            if (imgui.Selectable('Default##font_f_', z.saved == nil)) then pick(z, nil, nil); end
        end
        for _, e in ipairs(fonts()) do
            if (s == '' or e.low:find(s, 1, true)) then
                if (imgui.Selectable(e.name .. '##font_f_' .. e.name, z.saved ~= nil and z.saved.file == e.file)) then pick(z, e.name, e.file); end
                if (imgui.IsItemHovered()) then
                    local m, why = check(e.file);
                    local p = (m ~= nil) and picture(z, 'hov', e.file, text_px) or nil;
                    if (m == nil or p ~= nil) then
                        imgui.BeginTooltip();
                        if (p ~= nil) then draw_picture(p); else imgui.Text('Can\'t be used: ' .. why .. '.'); end
                        imgui.EndTooltip();
                    end
                end
            end
        end
        imgui.EndCombo();
    end
    W.hover(tip);
    local v = z.saved;
    if (v ~= nil) then
        imgui.SameLine();
        if (imgui.Button('Back to default##font_def_' .. id)) then pick(z, nil, nil); v = nil; end
    end
    if (z.bad ~= nil) then W.warn(z.bad); end
    local p = (v ~= nil) and picture(z, 'sel', v.file, text_px) or nil;
    if (p ~= nil) then
        imgui.Dummy({ 0, 0 });
        imgui.SameLine(fs * 12);
        draw_picture(p);
    end
    if (v ~= nil and v.file == z.failed and v.state ~= 'new') then
        W.warn(z.note .. ' Pick it again to retry, or another one.');
    elseif (((v ~= nil) and v.file or nil) ~= z.loaded) then
        W.warn('Saved. MeebUI has to reload to show it; other game windows show it after their own reload.');
        if (imgui.Button('Reload MeebUI now##font_rl_' .. id)) then
            AshitaCore:GetChatManager():QueueCommand(-1, '/addon reload meebui');
        end
    end
end

-- MeebUI unloads: a pick loaded but never drawn (that part off) was not tried yet
function F.unload()
    for _, z in pairs(SLOTS) do
        if (z.saved ~= nil and z.saved.state == 'trying' and z.saved.file == z.loaded and z.drawn == 0) then set_state(z, 'new'); end
    end
    pic = { };
    if (gdi) then pcall(gdi.destroy_interface, gdi); gdi = false; end   -- (once only: the party list does it too)
end

return F;
