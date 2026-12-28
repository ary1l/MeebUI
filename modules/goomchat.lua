--[[
* meebChat: MeebUI's own chat window in place of the game's chat log. Off until turned on (Settings > meebChat;
* key meebchat_on in bar.lua). /mchat opens its settings page, /mchat help lists the rest.
*
*   settings ..... config/addons/meebui/<Name>_<id>/meebchat.lua (alias 'meebchat'): tabs, look, window place.
*   lines in ..... Ashita's text_in event: e.mode (low byte = the chat mode), e.message, e.blocked. A line another
*                  addon already blocked is left alone. With "Send chat to meebChat only" on, every line meebChat
*                  keeps is blocked so the game's log gets none, except NPC talk (modes 150 / 151), which the
*                  game's dialog needs. Turning meebChat off (or unloading MeebUI) lets lines through again at once.
*   modes ........ say 1/9, shout and yell 2/3/10/11, tell 4/12, party 5/13, linkshell 6/14/205, emote 7/15,
*                  linkshell 2 213/214/217, unity 211/212, NPC 150-152, combat 20-80, 100-122 (not 121), 129, 191. 131 (experience, limit, capacity
*                  and job points, chains, level, tabs, sparks) goes to System with the merit point line, so they stay together.
*                  The table FancyChat's source keeps (utils.lua modesDA), matching Windower's chat modes.
*   text ......... the game's bytes: 0x1E n / 0x1F n change colour (0x1E 1 = back to the line's colour; colours
*                  from the client, modules/chatpal.lua), 0x7F n [m] are timed-message markers (dropped), the rest
*                  is Shift-JIS (code page 932), turned into UTF-8 for ImGui with Windows' MultiByteToWideChar /
*                  WideCharToMultiByte. Auto-translate phrases: IChatManager:ParseAutoTranslate(msg, true) first;
*                  its braces EF 27 / EF 28 (and EF 1F-26 element icons) are drawn by meebChat, not code page 932.
*   others ....... M.add(channel, text, via) puts a line straight in (Hivemind's relayed lines, with the character
*                  they came from). Battle log lines (modules/chatlog.lua) arrive through text_in like the game's.
*   game's log ... "Hide the game's chat log": the log windows (logwindo, logwin2) hidden each frame by their
*                  primitive's visibility bytes (modules/ui.lua game_windows_vis, hideparty's method); shown once
*                  when switched off or meebChat stops.
*   drawing ...... ImGui draw list in one MeebUI window (plate, Move windows / snapping, Lock all). Lines are laid
*                  out once per width and font size and kept; only the lines in view are drawn.
*
* Written for MeebUI; no code from other chat addons. Not done yet: combat glyph rows (phase 2), clickable names,
* the game's input line styled, keeping the game's log window shut by a memory write.
]]--

require('common');
local ffi      = require('ffi');
local bit      = require('bit');
local imgui    = require('imgui');
local settings = require('settings');
local chat     = require('chat');
local W        = require('modules/widgets');
local theme    = require('modules/theme');
local snap     = require('modules/snap');
local chatpal  = require('modules/chatpal');
local report   = require('modules/report');
local hilite   = require('modules/hilite');
local CF       = require('modules/fontpick');   -- the font ('chat'): Ashita's own or one picked on the Window tab
local DL = theme.DL;

local M = { };

----------------------------------------------------------------------------------------------------
-- channels and tabs
----------------------------------------------------------------------------------------------------
-- key, name, chip letter, chip colour (rgb), text colour (rgb)
-- text colours (col 5): dev's picks from in-game testing (Dec 14), the defaults from here on
M.CHANNELS = {
    { 'say',    'Say',          'S', { 217, 221, 225 }, { 255, 255, 255 } },
    { 'shout',  'Shout / Yell', 'Y', { 240, 163,  90 }, { 255, 205,  75 } },
    { 'tell',   'Tell',         'T', { 240, 138, 208 }, { 230,  15, 175 } },
    { 'party',  'Party',        'P', { 111, 211, 240 }, {   0, 238, 255 } },
    { 'ls1',    'Linkshell',    '1', { 143, 224, 138 }, {   5, 185,   5 } },
    { 'ls2',    'Linkshell 2',  '2', { 199, 224, 122 }, { 190, 238,   5 } },
    { 'unity',  'Unity',        'U', { 180, 156, 255 }, { 255, 246, 100 } },
    { 'emote',  'Emote',        'E', { 199, 151, 255 }, {   5, 133, 227 } },
    { 'npc',    'NPC',          'N', { 160, 170, 180 }, { 237, 242, 181 } },
    { 'system', 'System',       '!', { 232, 211, 106 }, { 225, 205,  42 } },
    { 'combat', 'Combat',       'C', {  90, 100, 112 }, { 201, 209, 216 } },
};
local CH = { };
for i, c in ipairs(M.CHANNELS) do CH[c[1]] = { i = i, name = c[2], letter = c[3], chip = c[4], text = c[5], def = c[5] }; end

local MODE = { };
local function modes(ch, list) for _, m in ipairs(list) do MODE[m] = ch; end end
modes('say',   { 1, 9 });
modes('shout', { 2, 3, 10, 11 });
modes('tell',  { 4, 12 });
modes('party', { 5, 13 });
modes('ls1',   { 6, 14, 205 });
modes('emote', { 7, 15 });
modes('ls2',   { 213, 214, 217 });
modes('unity', { 211, 212 });
modes('npc',   { 150, 151, 152 });
for m = 20, 80 do MODE[m] = 'combat'; end
for m = 100, 122 do if (m ~= 121) then MODE[m] = 'combat'; end end
modes('combat', { 129, 191 });
local function channel_of(mode) return MODE[mode] or 'system'; end
M.channel_of = channel_of;
-- lines you said yourself (FancyChat's utils.lua modesDA: tell_out, linkshell1out, linkshell2out ...; 1-7 are the
-- modes of your own lines, 9-15 others')
M.MINE = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [211] = true, [213] = true };
local NEVER_BLOCK = { [150] = true, [151] = true };   -- NPC talk: the game's dialog box needs it

-- The battle log (modules/chatlog.lua, on with chatlog_on) blocks the game's own lines in these modes that end in
-- 0x7F 0x31 (modules/chatlog/lib/texthandlers.lua, constants.lua block_modes) and adds its own in their place.
-- Ashita doesn't promise which text_in handler runs first, so meebChat leaves those lines out itself and takes the
-- battle log's line instead (no doubles, whatever the order).
local LOG_BLOCKS = { };
for _, m in ipairs({ 20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,40,41,42,43,56,57,59,60,61,63,104,109,114,
    162,163,164,165,181,185,186,187,188 }) do LOG_BLOCKS[m] = true; end
local ENDLINE = string.char(0x7F, 0x31);
local function log_takes(mode, msg)
    if (not LOG_BLOCKS[mode] or msg:sub(-2) ~= ENDLINE) then return false; end
    local ok, cl = pcall(require, 'modules/chatlog');
    if (not ok or cl == nil or cl.running == nil or not cl.running()) then return false; end
    local marked = msg:find('\30', 1, true) or msg:find('\31', 1, true);
    return (not marked) or (msg:find('\30', 1, true) ~= nil);
end

M.defaults = T{
    hide_game = true,      -- block the lines meebChat shows, so the game's own log gets no new lines
    hide_window = false,   -- hide the game's chat log windows themselves (logwindo, logwin2, fulllog)
    time      = 'long',    -- 'off' | 'short' (HH:MM) | 'long' (HH:MM:SS)
    keep      = 1000,      -- lines kept (all tabs share them)
    fs        = 100,       -- text size, % of MeebUI's
    alpha     = 100,       -- plate opacity, %
    fade      = 0,         -- old setting: seconds before fading (moved to idle / idle_mode)
    idle_mode = 'stay',    -- with no new line for `idle` s: 'stay' | 'shrink' (to min_lines) | 'hide' (fade out)
    idle      = 20,        -- seconds without a new line (mouse off the window) before it counts as idle
    min_lines = 3,         -- lines shown while shrunk
    max_lines = 0,         -- window height in lines (0 = as dragged)
    log_keep = 30,         -- Save this tab's log: days of log files kept (0: all)
    log_on = false, log_combat = false,   -- every line to a text file a day (modules/chatfile.lua); battle lines too
    log_old = 'keep', log_days = 30,      -- those files once older than log_days: 'keep' | 'zip' | 'delete'
    expand_lines = 40,     -- expanded (the button at the tabs' right, /mchat expand): this many lines, bottom edge kept
    chips     = true,      -- a coloured channel mark at the start of each line
    marks_off = T{ combat = true },   -- channels that get no mark
    colors    = T{ },      -- channel -> { r, g, b } text colour (0-255), in place of the built-in one
    glyph_col = T{ },      -- glyph kind -> { r, g, b }
    line_col  = T{ },      -- line kind (M.kind_of) -> { r, g, b }: its plain words' colour; none: as the line's channel
    glyph_size = 100,      -- action glyphs, % of the text size
    look_own = false,      -- own background / frame below in place of the theme's panel
    bg = T{ 32, 34, 36, 220 },          -- background colour and opacity (0-255)
    fade = false, top = T{ 32, 34, 36, 0 },   -- fade: the background goes toward this colour/opacity at the top
    frame = T{ 77, 191, 204, 0 }, frame_w = 1, round = 4,   -- frame colour/opacity, thickness, corner rounding
    tabs_fold = true,      -- tabs and the expand button only while the mouse is over a window, drawn over its top lines
    mascot = false, mascot_a = 25,      -- the theme's mascot, faint, in each window's bottom right corner (dev 12-17: all windows)
    dock_aaev = true,      -- AAEV's strip sits inside the bottom of meebChat's lowest window (room kept for it)
    input_bar = true,      -- while typing: meebChat's own bar shows what you type (the game still does the typing)
    input_win = 'auto',    -- the window the typing bar sits in: 'auto' = the lowest one, '1'-'4' = that window
    text_edge = 'off',     -- 'off' | 'shadow' (dark copy 1 px down-right) | 'outline' (dark copies round it); dev 12-19
    glyphs    = true,      -- battle log lines: an action glyph in place of the mark (needs Send chat to meebChat only)
    alert_name = false,    -- word alerts: a line someone says with your character's name in it lights up
    alert_words = T{ },    -- and with any of these words
    tell_snd = false,      -- a sound when someone sends you a tell
    alert_snd = false,     -- and for a word alert
    tell_wav = 'tell', alert_wav = 'word', snd_vol = 100,   -- which (modules/chatsnd.lua: built in, or 'my:<file>'), and how loud (%)
    alert_col = T{ 255, 200, 60, 60 },   -- the light behind it: colour and opacity
    x = 20, y = 520, w = 620, h = 300,
    x2 = 660, y2 = 520, w2 = 460, h2 = 300,   -- window 2 (shown while a tab is in it)
    x3 = 20, y3 = 380, w3 = 460, h3 = 120,    -- windows 3 and 4 the same
    x4 = 660, y4 = 380, w4 = 460, h4 = 120,
    lines1 = 0, lines2 = 0, lines3 = 0, lines4 = 0,   -- a window's own height in lines (0: Max lines)
    tab = 1, tab2 = 0, tab3 = 0, tab4 = 0,
    tabs = T{
        T{ name = 'All',    ch = T{ 'say', 'shout', 'tell', 'party', 'ls1', 'ls2', 'unity', 'emote', 'npc', 'system' } },
        T{ name = 'Party',  ch = T{ 'party' } },
        T{ name = 'LS',     ch = T{ 'ls1', 'ls2' } },
        T{ name = 'Tell',   ch = T{ 'tell' } },
        T{ name = 'Combat', ch = T{ 'combat' }, win = 1 },
    },
};

local cfg, bar_cfg = nil, nil;
local on = false;

----------------------------------------------------------------------------------------------------
-- text: the game's bytes -> coloured UTF-8 pieces
----------------------------------------------------------------------------------------------------
pcall(ffi.cdef, [[
int MultiByteToWideChar(unsigned int cp, unsigned long flags, const char* src, int n, wchar_t* dst, int m);
int WideCharToMultiByte(unsigned int cp, unsigned long flags, const wchar_t* src, int n, char* dst, int m,
    const char* defc, int* used);
]]);
local K32 = ffi.C;
local wbuf, wcap = nil, 0;
local ubuf, ucap = nil, 0;
-- Shift-JIS (cp 932) bytes -> UTF-8; nil when Windows can't convert them
local function sjis_utf8(s)
    local n = #s;
    if (n * 2 + 2 > wcap) then wcap = n * 2 + 64; wbuf = ffi.new('wchar_t[?]', wcap); end
    local wn = K32.MultiByteToWideChar(932, 0, s, n, wbuf, wcap);
    if (wn <= 0) then return nil; end
    if (wn * 4 + 4 > ucap) then ucap = wn * 4 + 64; ubuf = ffi.new('char[?]', ucap); end
    local un = K32.WideCharToMultiByte(65001, 0, wbuf, wn, ubuf, ucap, nil, nil);
    if (un <= 0) then return nil; end
    return ffi.string(ubuf, un);
end
M.sjis_utf8 = sjis_utf8;

-- Japanese text: Ashita's ImGui font (Agave, in Ashita.dll) has no kana, kanji or curly quotes, so ImGui drew '?'.
-- A Windows Japanese font is loaded once, at load (imgui.AddFontFromFileTTF, as XIUI's libs/imtext.lua and
-- xitools' chatty do), and draws only the words that hold a character the default font lacks and it has.
local jp_font = nil;
do
    local dir = (os.getenv('WINDIR') or 'C:\\Windows') .. '\\Fonts\\';
    for _, f in ipairs({ 'YuGothM.ttc', 'meiryo.ttc', 'msgothic.ttc' }) do
        local h = io.open(dir .. f, 'rb');
        if (h ~= nil) then
            h:close();
            local r = CF.add(dir .. f);
            if (r ~= nil) then
                jp_font = r;
                local m = (CF.face('chat') or theme.all) and CF.check(dir .. f);
                M.jp_asc = m and m.asc or nil;
                CF.jp, CF.jp_asc = r, M.jp_asc;   -- (for the other windows' text)
                break;
            end
        end
    end
end
local jp_cp = { };   -- code point -> 'jp' when the Japanese font draws it instead, 'base' when Ashita's own does (the
                     -- picked font lacks it), false: the current font
-- the font s draws in: false (the current one), 'jp' or 'base'
local function jp(s)
    if ((jp_font == nil and CF.face('chat') == nil) or not s:find('[\128-\255]')) then return false; end
    local f, out = nil, false;
    for chr in s:gmatch('[\194-\244][\128-\191]+') do
        local b1, cp = chr:byte(1), 0;
        if (b1 < 0xE0) then cp = (b1 % 0x20) * 64 + chr:byte(2) % 64;
        elseif (b1 < 0xF0) then cp = ((b1 % 0x10) * 64 + chr:byte(2) % 64) * 64 + (chr:byte(3) or 0) % 64;
        else cp = 0xFFFD; end
        local v = jp_cp[cp];
        if (v == nil) then
            f = f or imgui.GetFont();
            local ok1, has = pcall(f.IsGlyphInFont, f, cp);
            v = false;
            if (ok1 and not has) then
                if (CF.face('chat') ~= nil and CF.base ~= nil) then
                    local ok3, bhas = pcall(CF.base.IsGlyphInFont, CF.base, cp);
                    if (ok3 and bhas == true) then v = 'base'; end
                end
                if (not v and jp_font ~= nil) then
                    local ok2, jhas = pcall(jp_font.IsGlyphInFont, jp_font, cp);
                    if (ok2 and jhas == true) then v = 'jp'; end
                end
            end
            jp_cp[cp] = v;
        end
        if (v == 'jp') then return v; end
        out = v or out;
    end
    return out;
end
-- the font behind jp()'s answer, and how far down its words go to sit on the picked font's base line
local function alt_font(v) if (v == 'base') then return CF.base; end return jp_font; end
local function alt_drop(v, fs) return CF.drop('chat', fs, (v == 'jp') and M.jp_asc or nil); end
-- width of s in that font at size fs (pushed at its own size, then scaled, as imtext's Measure)
local function jw(s, fs, v)
    local ok;
    if (CF.can) then ok = pcall(imgui.PushFont, alt_font(v), fs);   -- Ashita 4.3+: PushFont takes the size (as theme.font_push)
    else ok = pcall(imgui.PushFont, alt_font(v)); end
    if (not ok) then return imgui.CalcTextSize(s) or 0; end
    local lh, w = imgui.GetTextLineHeight(), imgui.CalcTextSize(s) or 0;
    imgui.PopFont();
    return (lh > 0) and w * fs / lh or w;
end
M.jp, M.jw = jp, jw;

local function u32(rgb, a) return theme.u32(rgb[1], rgb[2], rgb[3], a or 255); end
local function pal(n)    -- a game colour number (modules/chatpal.lua numbering) as U32, nil when unknown
    local c = chatpal.rgb(n);
    return c and theme.u32(c[1], c[2], c[3], 255) or nil;
end

-- one line of game text -> { text1, col1, text2, col2, ... }, plain text; base: the line's own colour
-- EF xx: auto-translate braces and element icons (FFXI font); colours as the game draws the braces
local EF_TXT = { [0x27] = '{', [0x28] = '}', [0x1F] = '[Fire]', [0x20] = '[Ice]', [0x21] = '[Wind]',
    [0x22] = '[Earth]', [0x23] = '[Lightning]', [0x24] = '[Water]', [0x25] = '[Light]', [0x26] = '[Dark]' };
local AT_OPEN, AT_CLOSE = nil, nil;
local pieces_mode = nil;   -- text_in: the line's mode while its pieces are made
local function pieces(s, base)
    if (AT_OPEN == nil) then AT_OPEN, AT_CLOSE = u32({ 90, 215, 90 }), u32({ 240, 90, 90 }); end
    local out, plain, n = { }, { }, 0;
    local buf, col = { }, base;
    local function flush()
        if (#buf == 0) then return; end
        local t = table.concat(buf);
        buf = { };
        n = n + 2;
        out[n - 1], out[n] = t, col;
        plain[#plain + 1] = t;
    end
    local i, len = 1, #s;
    while (i <= len) do
        local b = s:byte(i);
        if (b == 0x1E or b == 0x1F) then
            flush();
            local k = s:byte(i + 1) or 0;
            -- 1F with the line's own mode (Super Kupower lines: mode 161 starting 1F A1, dev's linelog 12-20) is the
            -- game's colour for that mode: the channel's colour here, as the lines after its 07 break are
            if ((b == 0x1E and k == 1) or (b == 0x1F and k == pieces_mode)) then col = base;
            else col = pal((b == 0x1F) and k or (k + 254)) or base; end
            i = i + 2;
        elseif (b == 0x7F) then
            local b2, b3 = s:byte(i + 1) or 0, s:byte(i + 2) or 0;
            i = i + ((b2 >= 0x31 and b2 <= 0x37 and b3 >= 1 and b3 <= 6) and 3 or 2);
        elseif (b == 0x07 or b == 0x09) then
            buf[#buf + 1] = ' ';
            i = i + 1;
        elseif (b < 0x20) then
            i = i + 1;
        elseif (b < 0x80) then
            local j = i;
            while (j <= len) do
                local c = s:byte(j);
                if (c < 0x20 or c >= 0x7F) then break; end
                j = j + 1;
            end
            buf[#buf + 1] = s:sub(i, j - 1);
            i = j;
        elseif (b == 0x81 and (s:byte(i + 1) == 0x3F or s:byte(i + 1) == 0x7C)) then
            -- the battle log writes a space in a name as 81 3F and a hyphen as 81 7C (so the game's log won't split
            -- the line there); the game shows them as a space and a dash
            buf[#buf + 1] = (s:byte(i + 1) == 0x3F) and ' ' or '-';
            i = i + 2;
        elseif (b == 0xEF and EF_TXT[s:byte(i + 1) or 0] ~= nil) then
            -- the game's own glyphs: EF 27 / EF 28 the auto-translate braces (green open, red close),
            -- EF 1F-26 the element icons. Code page 932 has none of them (they came out as '?').
            local k = s:byte(i + 1);
            flush();
            local keep = col;
            col = (k == 0x27) and AT_OPEN or ((k == 0x28) and AT_CLOSE or col);
            buf[1] = EF_TXT[k];
            flush();
            col = keep;
            i = i + 2;
        else
            -- a run of Shift-JIS: lead bytes 0x81-0x9F / 0xE0-0xFC take two bytes, 0xA1-0xDF one
            local j = i;
            while (j <= len) do
                local c = s:byte(j);
                if (c < 0x80 or c == 0x7F) then break; end
                if (c == 0x81 and (s:byte(j + 1) == 0x3F or s:byte(j + 1) == 0x7C)) then break; end
                if (c == 0xEF and EF_TXT[s:byte(j + 1) or 0] ~= nil) then break; end
                if ((c >= 0x81 and c <= 0x9F) or (c >= 0xE0 and c <= 0xFC)) then j = j + 2; else j = j + 1; end
            end
            if (j > len + 1) then j = len + 1; end
            local u = sjis_utf8(s:sub(i, j - 1));
            if (u ~= nil) then buf[#buf + 1] = u; end
            i = j;
        end
    end
    flush();
    return out, table.concat(plain);
end
M.pieces = pieces;

----------------------------------------------------------------------------------------------------
-- the lines
----------------------------------------------------------------------------------------------------
local lines = { };          -- { t, ch, p (pieces), plain, via, lay (layout cache) }
local first, last = 1, 0;   -- lines[first .. last]
-- An NPC line (modes 150/151) that ends in 0x7F 0x31..0x37 waits for Enter or a click before the event goes on; with a
-- third byte 0x01..0x06 it goes on by itself after that many seconds (onimitch/ffxi-balloon-ashitav4 defines.lua
-- PROMPT_CHARS / auto_prompt_chars_pattern). The game marks the wait in its own log, which meebChat hides, so meebChat
-- shows "Enter to continue" instead. npc_wait: the line's channel while it waits; cleared by Enter, a click, the
-- event's reply (0x05B out), its end (0x052 in) or a zone change (0x00B in), as Balloon closes its balloon.
-- And never without an event (the dev, 12-28: it stayed after the talk was over, an Enter pressed at once was not counted): only an
-- event's own lines wait, atom0s XiEvents OpCodes 0x001D, 0x002B, 0x0048 and 0x0049 print them (mode 662 / 919: 150 / 151 here), 0x0023
-- waits for the key. So it goes once the game has had no event for a moment, whichever way it ended (STEP.tick, each frame).
local npc_wait, npc_wait_at = nil, 0;
-- (an end, reply or click from the talk before comes just after the new line when NPCs are clicked quickly, dev
-- 12-15: those are ignored for a moment after the line; 0x052 only of type 0 (Balloon: leave_conversation))
-- Step the game's NPC text on, as Enter does, without a key: TkEventMsg2::OnKeyDown(this, 5, 0xFFFF). atom0s's
-- stepdialog, as onimitch/ffxi-balloon-ashitav4 helpers.lua carries it (MIT): both signatures from there. Found once,
-- on the first click; false when either is missing (the click then only clears the prompt, as before).
local STEP = { };
function STEP.run()
    if (STEP.func == nil) then
        STEP.func = ashita.memory.find('FFXiMain.dll', 0, '538B5C240856578B7C24148BF15753E8????????8B0D????????3BF174', 0, 0) or 0;
        STEP.this = ashita.memory.find('FFXiMain.dll', 0, '8B0D????????85C90F??????????8B410885C00F', 2, 0) or 0;
        pcall(ffi.cdef, 'typedef void (__thiscall* meeb_TkEventMsg2_OnKeyDown_f)(int32_t, int16_t, int16_t);');
    end
    if (STEP.func == 0 or STEP.this == 0) then return false; end
    local p = ashita.memory.read_uint32(STEP.this);
    if (p == nil or p == 0) then return false; end
    p = ashita.memory.read_uint32(p);
    if (p == nil or p == 0) then return false; end
    ffi.cast('meeb_TkEventMsg2_OnKeyDown_f', STEP.func)(p, 5, 0xFFFF);
    return true;
end
-- is an event running? true / false, nil when the game's flag wasn't found (then only the key, the click and the packets count)
function STEP.event()
    if (M.ASK.event()) then return true; end   -- (your own status: in an event)
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.event == nil or U.knows == nil or not U.knows('event')) then return nil; end
    local ok, ev = pcall(U.event);
    if (not ok) then return nil; end
    return ev == true;
end
function STEP.tick()
    if (npc_wait == nil) then STEP.live, STEP.off = nil, nil; return; end
    STEP.live = STEP.event();
    if (STEP.live ~= false) then STEP.off = nil; return; end
    local now = os.clock();
    STEP.off = STEP.off or now;
    if (now - STEP.off >= 0.25 and now - (npc_wait_at or 0) >= 0.25) then npc_wait, STEP.off = nil, nil; end   -- (two looks at least)
end
local function npc_go(e)
    if (npc_wait == nil or os.clock() - (npc_wait_at or 0) < 0.35) then return; end
    if (e ~= nil and e.id == 0x0052 and (e.size or 0) > 4 and e.data:byte(0x04 + 1) ~= 0) then return; end
    -- (the end of the talk before can come late, and another addon can send a reply of its own: not while the game is in an event)
    if (e ~= nil and STEP.live == true and (e.id == 0x0052 or e.injected)) then return; end
    npc_wait = nil;
end
M.file = require('modules/chatfile');   -- the log files
local seen = { };           -- tab index -> last line number seen (unread counts)
local last_add = 0;         -- os.clock() of the newest line (fade)
-- numpad + then Enter, as with the game's log (dev 12-20): + puts the keys on meebChat's log (a frame round the window
-- the typing bar sits in), + again steps to the next window on screen, Enter expands it or puts it back, Escape lets
-- go. Only while the game's log is hidden.
local log_focus, log_focus_wn, want_expand, want_back, want_next = false, nil, false, false, false;
-- while the log has the keys (dev 12-20): up / down one line, left a page up, right a page down. The arrow keys only:
-- the numpad stays the game's, for moving (dev 12-20). DIK: UP 0xC8, DOWN 0xD0, LEFT 0xCB, RIGHT 0xCD.
local LOG_KEYS = { [0xC8] = 1, [0xD0] = -1, [0xCB] = 'up', [0xCD] = 'down' };
local want_scroll = nil;
local any_big = false;   -- a chat window is expanded (M.render): Escape puts it back, frame or not (dev 12-21)


-- A line that already starts with its own time ([13:05:23], from the battle log or Ashita's timestamp addon): the
-- same pieces without it (bare). meebChat always shows bare, so its Time setting alone decides (Off: no time).
local function strip_stamp(p, plain)
    local stamp = plain:match('^%s*%[%d%d?:%d%d:?%d?%d?%]%s*');
    if (stamp == nil) then return nil; end
    local cut, out = #stamp, { };
    for k = 1, #p, 2 do
        local t = p[k];
        if (cut > 0) then
            local n = math.min(cut, #t);
            t, cut = t:sub(n + 1), cut - n;
        end
        if (t ~= '') then out[#out + 1] = t; out[#out + 1] = p[k + 1]; end
    end
    return out;
end
M.strip_stamp = strip_stamp;

-- Kinds of battle line with a colour of their own for the plain words (Colours tab; dev 12-25). None picked: the
-- channel's colour, as before. Names, statuses and spells with a colour keep theirs. Told by the words, so the game's
-- own line, the battle log's and an action's all count. Wording and modes: the action message table
-- (chatlog/lib/res/action_messages.lua, Windower's), ids by kind:
--   defeat ... 6, 20, 97, 113, 406, 605, 646, 756
--   wear ..... (then by whose it is, WEAR below) 206, 321, 322, 251 and the "is no longer" lines 64, 204, 350, 531 (mode 191, as 206)
--   range .... 4, 78, 154, 198, 313, 328 and the "can't do that" lines of the same modes (121-123, 56, 141): Unable to
--              ..., You cannot ..., You must ..., is unable to ...
local KIND_OF = { modes = { [56] = true, [121] = true, [122] = true, [123] = true, [141] = true } };
KIND_OF.defeat = { ' defeats ', ' defeat ', ' defeated by ', ' falls to the ground', ' fall to the ground' };
KIND_OF.range = { ' out of range', ' too far away', 'nable to ', 'annot ', ' can\'t ', 'You must ' };
function KIND_OF.any(plain, list)
    for _, t in ipairs(list) do if (plain:find(t, 1, true)) then return true; end end
    return false;
end
function M.kind_of(mode, plain)
    local ch = channel_of(mode);
    if (ch == 'combat' and KIND_OF.any(plain, KIND_OF.defeat)) then return 'defeat'; end
    if ((ch == 'combat' or mode == 123) and (plain:find(' wears? off') or (mode == 191 and plain:find(' no longer ', 1, true)))) then
        return 'wear';
    end
    if (KIND_OF.modes[mode] and KIND_OF.any(plain, KIND_OF.range)) then return 'range'; end
    return nil;
end
-- Whose effect wore off (dev 12-25): 'self', 'party' (party, alliance, other players, and players' pets and trusts) or
-- 'enemy'; nil when it can't be told. By the target's server id, not its name or name colour: players' ids are under
-- 0x1000000 (as modules/einherjar.lua), party trusts are in the party list, a pet, trust or charmed monster is some
-- player's (GetPet / GetFellow / GetTrustOwnerTargetIndex), and what is left with spawn flag 0x10 is a monster.
local WEAR = { notes = { }, msgs = { [64] = true, [204] = true, [206] = true, [251] = true, [350] = true, [531] = true } };
function WEAR.side(id, idx)
    if (id == nil or id == 0) then return nil; end
    local mm = AshitaCore:GetMemoryManager();
    local ent, party = mm:GetEntity(), mm:GetParty();
    if (party:GetMemberServerId(0) == id) then return 'self'; end
    if (id < 0x1000000) then return 'party'; end
    for i = 1, 17 do
        if (party:GetMemberIsActive(i) ~= 0 and party:GetMemberServerId(i) == id) then return 'party'; end
    end
    idx = idx or bit.band(id, 0xFFF);
    if (idx >= 0x900) then idx = idx - 0x100; end
    if (idx <= 0 or idx >= 0x900 or ent:GetServerId(idx) ~= id) then return nil; end
    if (idx >= 0x700 and (ent:GetTrustOwnerTargetIndex(idx) or 0) ~= 0) then return 'party'; end
    for i = 0x400, 0x6FF do
        if (ent:GetServerId(i) ~= 0 and (ent:GetPetTargetIndex(i) == idx or ent:GetFellowTargetIndex(i) == idx)) then return 'party'; end
    end
    return (bit.band(ent:GetSpawnFlags(idx) or 0, 0x10) ~= 0) and 'enemy' or nil;
end
-- two targets on one line: you and others are a party line; with an enemy among them, or one that can't be told: none
function WEAR.join(a, b)
    if (a == b) then return a; end
    if (a == nil or b == nil or a == 'enemy' or b == 'enemy') then return nil; end
    return 'party';
end
-- 0x0029 (battle message) as it comes, before the battle log or the game writes its line (modules/chatlog.lua calls
-- this): target id at 0x08, target index at 0x16, message at 0x18
function M.wear_note(e)
    if (not on or e.id ~= 0x0029 or (e.size or 0) < 0x1A) then return; end
    local d = e.data;
    local msg = (d:byte(0x18 + 1) + d:byte(0x19 + 1) * 256) % 0x8000;
    if (not WEAR.msgs[msg]) then return; end
    local id = d:byte(9) + d:byte(10) * 0x100 + d:byte(11) * 0x10000 + d:byte(12) * 0x1000000;
    local idx = d:byte(0x16 + 1) + d:byte(0x17 + 1) * 256;
    local now, n = os.clock(), WEAR.notes;
    while (n[1] ~= nil and now - n[1].at > 2) do table.remove(n, 1); end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    n[#n + 1] = { at = now, msg = msg, side = WEAR.side(id, idx),
        name = (idx > 0 and idx < 0x900 and ent:GetServerId(idx) == id) and ent:GetName(idx) or nil };
end
-- name in the line as a whole name
function WEAR.names(plain, name)
    local a, b = plain:find(name, 1, true);
    while (a ~= nil) do
        if (not plain:sub(a - 1, a - 1):find('%w') and not plain:sub(b + 1, b + 1):find('%w')) then return true; end
        a, b = plain:find(name, a + 1, true);
    end
    return false;
end
-- the side of a wear-off line. to: its targets, from the battle log's action lines. Else the messages of the last 2 s
-- that name it (the battle log gathers one effect's targets for half a second); else, a line of the game's own with no
-- such message, whoever here has that name. Same name on both sides: nil.
function WEAR.of(plain, to)
    local got, side = false, nil;
    local function add(s) if (got) then side = WEAR.join(side, s); else got, side = true, s; end end
    if (to ~= nil) then
        for _, t in ipairs(to) do add(WEAR.side(t.id)); end
        return side;
    end
    local soon, now = plain:find('about to wear off', 1, true) ~= nil, os.clock();
    for _, n in ipairs(WEAR.notes) do
        if (now - n.at <= 2 and (n.msg == 251) == soon and (soon or (n.name ~= nil and n.name ~= '' and WEAR.names(plain, n.name)))) then
            add(n.side);
        end
    end
    if (got or soon) then return side; end
    local s = plain:gsub('^%s*%[%d%d?:%d%d:?%d?%d?%]%s*', ''):gsub('^.*%. ', ''):gsub('^[Tt]he ', '');
    local ent, long = AshitaCore:GetMemoryManager():GetEntity(), 0;
    for i = 1, 0x8FF do
        local id = ent:GetServerId(i) or 0;
        local nm = (id ~= 0) and ent:GetName(i) or nil;
        if (nm ~= nil and #nm >= math.max(long, 1) and s:sub(1, #nm) == nm and s:sub(#nm + 1):find('^[\' ]')) then
            if (#nm > long) then got, side, long = false, nil, #nm; end   -- the longest name that fits the line's start
            add(WEAR.side(id, i));
        end
    end
    return side;
end
-- a kind's own colour, nil when none is picked. 'wear' (whose can't be told): only when all three are the same
function M.line_rgb(kd)
    local c = cfg ~= nil and cfg.line_col or { };
    if (kd ~= 'wear') then return (type(c[kd]) == 'table') and c[kd] or nil; end
    local a, b, d = c.wear_self, c.wear_party, c.wear_enemy;
    if (type(a) ~= 'table' or type(b) ~= 'table' or type(d) ~= 'table') then return nil; end
    for i = 1, 3 do if (a[i] ~= b[i] or a[i] ~= d[i]) then return nil; end end
    return a;
end
-- the plain words of such a line (l.p and l.bare: the pieces listed in l.at) in the colour set now
function M.paint(l)
    local col = u32(M.line_rgb(l.kd) or CH[l.bch].text);
    for _, a in ipairs(l.at) do
        for i = 2, #a do a[1][a[i]] = col; end
    end
    l.key = nil;
end

-- Word alerts (dev 12-27): a line someone says with your name or a word you picked in it gets a light behind it (l.lit,
-- draw_body). Told once, as the line comes, and again for every line when the setting changes. Only what people say, not
-- battle, system or NPC lines, never your own lines, and not the sender's name. Whole words, capitals don't matter, a
-- plural s or 's counts too ("earring" finds earrings, not "ring").
M.SAID = { say = true, shout = true, tell = true, party = true, ls1 = true, ls2 = true, unity = true, emote = true };
-- who says it (nil: can't tell) and what, both in small letters: '<Name> ..', '(Name) ..', 'Name>> ..', 'Name[Area]: ..',
-- 'Name : ..', '[1]<Name> ..', Hivemind's '[Char][LS1] Name: ..'; an emote is 'Name waves ..'
function M.who_what(ch, plain)
    local t = plain:gsub('^%s*%[%d%d?:%d%d:?%d?%d?%]%s*', ''):lower();
    while (t:find('^%[[^%]]*%]%s*%S')) do t = t:gsub('^%[[^%]]*%]%s*', ''); end
    for _, pat in ipairs({ '^<(%a+)>%s*(.*)$', '^%((%a+)%)%s*(.*)$', '^(%a+)%s*>>%s*(.*)$', '^(%a+)%s*%[[^%]]*%]%s*:%s*(.*)$', '^(%a+)%s*:%s*(.*)$' }) do
        local who, what = t:match(pat);
        if (who ~= nil) then return who, what; end
    end
    if (ch == 'emote') then
        local who, what = t:match('^(%a+)(.*)$');
        if (who ~= nil) then return who, what; end
    end
    return nil, t;
end
function M.has_word(t, word)
    local a, b = t:find(word, 1, true);
    while (a ~= nil) do
        if (not t:sub(a - 1, a - 1):find('%w') or a == 1) then
            local after = t:sub(b + 1);
            if (not after:find('^%w') or after:find('^s%f[%W]')) then return true; end
        end
        a, b = t:find(word, a + 1, true);
    end
    return false;
end
function M.alert_line(l)
    l.lit = nil;
    if (cfg == nil or l.mine or not M.SAID[l.ch] or (cfg.alert_name ~= true and #cfg.alert_words == 0)) then return; end
    local okn, me = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0); end);
    me = (okn and type(me) == 'string' and me ~= '') and me:lower() or nil;
    local who, what = M.who_what(l.ch, l.plain or '');
    if (who ~= nil and who == me) then return; end
    if (cfg.alert_name == true and me ~= nil and M.has_word(what, me)) then l.lit = true; return; end
    for _, w in ipairs(cfg.alert_words) do if (M.has_word(what, w:lower())) then l.lit = true; return; end end
end
-- Sounds (dev 12-27, off until ticked): one for tells, one for word alerts, each its own pick (modules/chatsnd.lua). Only for a line the game itself just gave this
-- character: not one Hivemind relays (that box plays its own), not your own. One per SND_GAP s, but a word alert's never holds back a tell's.
local SND_GAP = 2;
M.snd = require('modules/chatsnd');
-- key: 'tell_wav' or 'alert_wav'. fresh: just picked or tried in the settings, so say why when it can't be played
function M.play(key, fresh)
    local ok, why = M.snd.play(cfg[key] or M.defaults[key], cfg.snd_vol, fresh);
    if (fresh) then M.snd_why = (not ok) and { key, M.snd.WHY[why] or M.snd.WHY.bad } or nil; end
end
function M.sound_line(l, mode)
    if (cfg == nil or mode == nil or M.by_addon or l.mine or l.ch == nil) then return; end
    local s = (l.ch == 'tell' and cfg.tell_snd == true) and 'tell_wav' or ((l.lit == true and cfg.alert_snd == true) and 'alert_wav' or nil);
    if (s == nil) then return; end
    -- a tell only waits out another tell's sound; a word alert waits out both
    local now, tell = os.clock(), s == 'tell_wav';
    if (now - ((tell and M.tell_at or (not tell) and M.snd_at) or -SND_GAP) < SND_GAP) then return; end
    M.snd_at = now;
    if (tell) then M.tell_at = now; end
    M.play(s);
end
function M.alert_all() for _, l in pairs(lines) do M.alert_line(l); end end

local function norm(t) return (t or ''):gsub('%s+', ''); end
local function push(ch, p, plain, via, g, mode, raw, to)
    -- NPC talk reaches the log twice: as NPC (mode 150 / 151) and again in another mode; the second copy (any
    -- channel but NPC, same words within 5 s of an NPC line) is dropped
    if (ch ~= 'npc') then
        local np = nil;
        for i = last, math.max(first, last - 8), -1 do
            local l = lines[i];
            if (l ~= nil and l.ch == 'npc' and os.time() - l.t <= 5) then
                np = np or norm(plain);
                if (np ~= '' and norm(l.plain0) == np) then return; end
            end
        end
    end
    -- Repeated lines are no longer merged into one with [x2]: [xN] is the battle log's count of attack rounds
    -- (double / triple attack), and a merged '[x2]' read as that (dev 12-18). Each repeat is its own line, as the game.
    last = last + 1;
    lines[last] = { t = os.time(), ch = ch, p = p, plain = plain, via = via, bare = strip_stamp(p, plain), g = g,
        p0 = p, plain0 = plain, mine = mode ~= nil and M.MINE[mode] or nil };
    local kd = mode ~= nil and M.kind_of(mode, plain);
    if (kd == 'wear') then
        local okw, side = pcall(WEAR.of, plain, to);
        if (okw and side ~= nil) then kd = 'wear_' .. side; end
    end
    if (kd == 'defeat' and g == nil) then lines[last].g = 'defeat'; end   -- the skull, as on the battle log's own kills
    if (kd) then
        -- read again with 0 as the plain words' colour, so a name in the very same colour isn't taken for them
        local l = lines[last];
        l.kd, l.bch, l.at = kd, channel_of(mode), { };
        l.p = pieces(raw, 0);
        l.p0, l.bare = l.p, strip_stamp(l.p, plain);
        for _, t in ipairs({ l.p, l.bare }) do
            local a = { t };
            for k = 2, #t, 2 do if (t[k] == 0) then a[#a + 1] = k; end end
            l.at[#l.at + 1] = a;
        end
        M.paint(l);
    end
    if (M.SAID[ch]) then M.alert_line(lines[last]); M.sound_line(lines[last], mode); end
    if (cfg ~= nil and cfg.log_on == true and not M.testing and (ch ~= 'combat' or cfg.log_combat == true)) then
        pcall(M.file.add, lines[last].t, CH[ch].name, (via ~= nil and ('[' .. via .. '] ') or '') .. (plain or ''));
    end
    local keep = (cfg and cfg.keep) or 1000;
    while (last - first + 1 > keep) do lines[first] = nil; first = first + 1; end
    last_add = os.clock();
end

-- a line from another MeebUI module: channel key, plain text (UTF-8 or ASCII), who it came through
function M.add(ch, text, via)
    if (not on) then return false; end
    ch = CH[ch] and ch or 'system';
    -- game bytes (Shift-JIS, auto-translate braces EF 27 / 28: Hivemind's relayed lines) -> UTF-8 pieces
    local p, plain = pieces(tostring(text or ''), u32(CH[ch].text));
    push(ch, p, plain, via);
    return true;
end
function M.running() return on; end

-- The last tell's sender: XiPackets GP_SERV_COMMAND_CHAT_STD (0x0017): Kind u8 at 0x04 (0x03 = Tell), sName char[15]
-- at 0x08 (zero-padded). The line itself comes a moment later through text_in.
local tell_from = nil;
local function chat_in(e)
    if (e.id == 0x000B) then npc_wait = nil; pcall(M.file.flush); return; end
    if (e.id == 0x0052) then npc_go(e); return; end
    if (e.id ~= 0x0017 or e.size < 0x17) then return; end
    if (e.data:byte(0x04 + 1) ~= 0x03) then return; end
    local nm = e.data:sub(0x08 + 1, 0x08 + 15):match('^[^%z]*') or '';
    if (nm:match('^%a+$')) then tell_from = { name = nm, at = os.clock() }; end
end

-- /mchat linelog: for 3 min, every line Ashita hands meebChat (blocked ones too) goes to
-- config\addons\meebui\chatlines.txt with its full mode, injected / blocked flags and channel, bytes under 0x20 as
-- \xx (tester 12-18: NPC lines shown twice in System; tells which modes the copies come in)
local linelog_till = 0;
local function linelog(e)
    if (os.clock() > linelog_till) then return; end
    local raw = e.message or '';
    local esc = raw:gsub('[%z\1-\31\127]', function (c) return ('\\%02X'):format(c:byte()); end);
    local mode = bit.band(e.mode or 0, 0xFF);
    local f = io.open(AshitaCore:GetInstallPath() .. 'config\\addons\\meebui\\chatlines.txt', 'a');
    if (f == nil) then return; end
    f:write(('%s %.2f mode %d (%08X) inj %s blk %s ch %s | %s\n'):format(os.date('%H:%M:%S'), os.clock(), mode,
        bit.band(e.mode or 0, 0xFFFFFFFF), tostring(e.injected == true), tostring(e.blocked == true), channel_of(mode), esc));
    f:close();
end

local function text_in(e)
    pcall(linelog, e);
    if (e.blocked) then return; end
    local mode = bit.band(e.mode or 0, 0xFF);
    local msg = e.message_modified;
    if (msg == nil or msg == '') then msg = e.message or ''; end
    if (#msg == 0) then return; end
    if (#msg > 4096) then msg = msg:sub(1, 4096); end
    if (log_takes(mode, e.message or msg)) then return; end
    -- a line that waits for Enter: NPC talk, or any other line in an event that ends the same (Balloon reads mode 144 too)
    -- (an addon that takes the wait out of the line, Enternity: the game goes on by itself)
    local waits = (e.message or msg):match('\127[\49-\55]$') ~= nil and msg:find('\127[\49-\55]') ~= nil and (mode == 150 or mode == 151 or M.ASK.event());
    if (mode == 150 or mode == 151 or waits) then
        npc_wait = waits and channel_of(mode) or nil;
        npc_wait_at = os.clock();
    end
    if (mode < 20 or mode > 212) then
        local ok, at = pcall(function () return AshitaCore:GetChatManager():ParseAutoTranslate(msg, true); end);
        if (ok and type(at) == 'string') then msg = at; end
    end
    local ch = channel_of(mode);
    -- an addon's own line (print, chat.header) comes in say's mode 1 with e.injected set: System, not Say
    if (e.injected and ch == 'say') then ch = 'system'; end
    M.by_addon = e.injected == true;   -- (M.sound_line: silent)
    if (ch == 'say' and (msg:find('earns a merit point', 1, true) or msg:find('earns a job point', 1, true))) then ch = 'system'; end
    local base = u32(CH[ch].text);
    -- two warnings the game sends in mode 123 (System) go to Combat, where "wears off" and "is out of range" are (dev
    -- 12-26), in the colour they had
    if (mode == 123 and (msg:find('about to wear off', 1, true)
        or (msg:find('is out of range', 1, true) and msg:find('Unable to cast', 1, true)))) then ch = 'combat'; end
    local was = last;
    pieces_mode = mode;
    for part in (msg .. '\n'):gmatch('([^\r\n]*)\r?\n') do
        local p, plain = pieces(part, base);
        if (plain:find('%S')) then push(ch, p, plain, nil, nil, mode, part); end
    end
    pieces_mode = nil;
    -- a tell from someone: the sender the server named in its chat packet just before (tell_from), kept on the line
    -- for the right-click menu's Reply. Only when the line names them, so a tell you sent is never tagged.
    if (ch == 'tell' and tell_from ~= nil and os.clock() - tell_from.at < 2) then
        for i = was + 1, last do
            local l = lines[i];
            if (l ~= nil and (l.plain or ''):find(tell_from.name, 1, true)) then l.from = tell_from.name; end
        end
        if (last > was) then tell_from = nil; end
    end
    if (cfg.hide_game and not NEVER_BLOCK[mode] and not waits and M.showing()) then e.blocked = true; end
end

-- A battle log line handed over straight (modules/chatlog.lua gEmit), with its action glyph kind. Only while the
-- game's log is not getting meebChat's lines anyway; false: the battle log adds it to the game's chat as usual.
function M.take_combat(mode, msg, g, to)
    if (not on or cfg == nil or not cfg.hide_game or type(msg) ~= 'string' or msg == '' or not M.showing()) then return false; end
    mode = bit.band(mode or 0, 0xFF);
    if (mode < 20 or mode > 212) then
        local ok, at = pcall(function () return AshitaCore:GetChatManager():ParseAutoTranslate(msg, true); end);
        if (ok and type(at) == 'string') then msg = at; end
    end
    local ch = (mode == 131) and 'system' or 'combat';   -- battle log lines go to Combat, points and chains to System
    local base = u32(CH[channel_of(mode)].text);
    for part in (msg .. '\n'):gmatch('([^\r\n]*)\r?\n') do
        local p, plain = pieces(part, base);
        if (plain:find('%S')) then push(ch, p, plain, nil, g, mode, part, to); end
    end
    return true;
end

----------------------------------------------------------------------------------------------------
-- on / off
----------------------------------------------------------------------------------------------------
-- a line that fails on the way in still shows, as its plain letters; the error is said once (report.wrap)
local wrapped = report.wrap('meebChat lines', function (e)
    local was = last;
    local ok, err = xpcall(text_in, function (x) return debug.traceback(tostring(x), 1); end, e);
    if (ok) then return; end
    pieces_mode = nil;
    if (last == was) then
        local ch = channel_of(bit.band(e.mode or 0, 0xFF));
        local t = tostring(e.message or ''):gsub('[\30\31\127].', ''):gsub('[^\32-\126]', '');
        if (t:find('%S')) then pcall(push, ch, { t, u32(CH[ch].text) }, t); end
    end
    error(err, 0);
end);
-- The chat mode a plain line (no /command) goes to: learnt from the game's own chat packet (0x00B5, Kind at
-- 0x04: XiPackets GP_CLI_COMMAND_CHAT_STD) for a line sent with no slash command just before it. nil until then.
local KIND = { [0x00] = { 'say', 'Say' }, [0x01] = { 'shout', 'Shout' }, [0x04] = { 'party', 'Party' },
    [0x05] = { 'ls1', 'Linkshell' }, [0x08] = { 'emote', 'Emote' }, [0x18] = { 'ls1', 'Linkshell' },
    [0x1A] = { 'shout', 'Yell' }, [0x1B] = { 'ls2', 'Linkshell 2' }, [0x21] = { 'unity', 'Unity' },
    [0x22] = { 'system', 'Assist (J)' }, [0x23] = { 'system', 'Assist (E)' } };
KIND[-1] = { 'tell', 'Tell' };   -- (Tell picked in the game's Chat menu; a tell line is its own packet, not 0x00B5)
local def_kind, last_slash = nil, 0;
-- The game's Chat menu (Commands > Chat, window 'chatctrl', dev's dump 12-19: 7 rows, cursor 1 = the top) sets the
-- default mode: Say, Tell, Party, Linkshell, Linkshell 2, Unity, Shout, top to bottom (dev's shot 12-19). Read on Enter.
local CHAT_ROW = { 0x00, -1, 0x04, 0x05, 0x1B, 0x21, 0x01 };
local function chat_menu_pick()
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.focus_id == nil) then return; end
    local okf, f = pcall(U.focus_id);
    if (not okf or f ~= 'chatctrl') then return; end
    local okc, row = pcall(U.game_window_cursor, 'chatctrl');
    local k = okc and CHAT_ROW[tonumber(row) or 0] or nil;
    if (k ~= nil) then def_kind = k; end
end
local function chat_out(e)
    if (e.id == 0x005B) then npc_go(e); return; end
    if (e.id ~= 0x00B5 or e.injected or e.size < 0x06) then return; end
    if (os.clock() - last_slash < 0.5) then return; end   -- a /p, /l ... line: says nothing about the mode
    local k = e.data:byte(0x04 + 1);
    if (KIND[k] ~= nil) then
        def_kind = k;
        -- kept for the next login (a tester 12-17 saw no channel on the typing bar: nothing showed until the first
        -- plain line was sent). Shown with a "?" until a line this session confirms it.
        if (cfg ~= nil and cfg.last_kind ~= k) then cfg.last_kind = k; pcall(settings.save, 'goomchat'); end
    end
end

-- Every handler is registered once, here at MeebUI's load, and does nothing while meebChat is off. start / stop only
-- flip `on`: they can run inside a packet_in callback (the settings library's character switch at login), and an
-- event registered or removed while Ashita is calling that event's handlers can make it call a nil handler and
-- unload MeebUI ("packet_in: attempt to call a nil value" at login). Registered after the battle log (meebui.lua
-- requires chatlog first), so its text_in still runs before meebChat's.
ashita.events.register('text_in', 'goomui_goomchat_text', function (e) if (on and cfg ~= nil) then wrapped(e); end end);
-- numpad + is kept from the game only while no game menu has the keys: in a menu it moves between the menu's lists
-- (Items' sort Options, a moogle's bag and Inventory; dev 12-18: "using + to get to other nested menus doesn't work").
-- Focus none, the chat line or the log: kept (it would open the log meebChat hides).
local PLUS_FREE = { [''] = true, ['inline  '] = true, ['logwindo'] = true, ['logwin2 '] = true, ['fulllog '] = true };
local function plus_kept()
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.focus_id == nil) then return true; end
    local okf, f = pcall(U.focus_id);
    if (not okf or f == nil) then return true; end
    return PLUS_FREE[f] == true;
end
local function chat_open()
    local ok, open = pcall(function () return AshitaCore:GetChatManager():IsInputOpen(); end);
    return ok and open ~= nil and open ~= 0;
end
-- numpad + / - (the game's keys for growing and shrinking its log) wake meebChat too.
-- key_state: DirectInput's key array, one byte per DIK scan code (DIK_ADD 0x4E, DIK_SUBTRACT 0x4A)
ashita.events.register('key_state', 'goomui_goomchat_keys', function (e)
    if (not on or cfg == nil or e.data_raw == nil) then return; end
    local k = ffi.cast('uint8_t*', e.data_raw);
    if (k[0x4E] ~= 0 or k[0x4A] ~= 0) then last_add = os.clock(); end
    if (cfg.hide_window == true and k[0x4E] ~= 0 and plus_kept()) then k[0x4E] = 0; end   -- held numpad + (repeat) kept from the game
    if (log_focus or M.big_keys()) then for c in pairs(LOG_KEYS) do k[c] = 0; end end   -- the log's scroll keys, held, kept too
end);
-- numpad + opens the game's log (and its arrow) while meebChat hides it: the press is kept from the game.
-- key_data = DirectInput GetDeviceData, the initial press; key_state only covers the held repeat
-- (AshitaXI/example, atom0s: e.key, e.down, e.blocked writable).
-- Ctrl+V while typing (dev 12-16: no paste): the clipboard's text (Win32 CF_TEXT, one line, plain ASCII) put in the
-- game's input line at its caret with SetInputText (as FancyChat). Not into a line holding an auto-translate phrase
-- (its raw bytes don't go back through SetInputText). DIK_V 0x2F; Ctrl from GetKeyState (VK_CONTROL 0x11).
pcall(ffi.cdef, [[
    short GetKeyState(int vk);
    int OpenClipboard(void* w);
    int CloseClipboard(void);
    void* GetClipboardData(unsigned int fmt);
    void* GlobalLock(void* h);
    int GlobalUnlock(void* h);
]]);
local function clipboard_text()
    local u, k = ffi.load('user32'), ffi.load('kernel32');
    if (u.OpenClipboard(nil) == 0) then return nil; end
    local out = nil;
    local ok = pcall(function ()
        local h = u.GetClipboardData(1);   -- CF_TEXT
        if (h == nil) then return; end
        local p = k.GlobalLock(h);
        if (p ~= nil) then out = ffi.string(ffi.cast('const char*', p)); k.GlobalUnlock(h); end
    end);
    u.CloseClipboard();
    return ok and out or nil;
end
local function paste()
    local cm = AshitaCore:GetChatManager();
    local ok, open = pcall(cm.IsInputOpen, cm);
    if (not ok or open == nil or open == 0) then return false; end
    local text = clipboard_text();
    if (text == nil or text == '') then return true; end
    text = text:gsub('[\r\n\t]+', ' '):gsub('[^\32-\126]', '?');
    local okr, raw = pcall(cm.GetInputTextRaw, cm);
    raw = (okr and type(raw) == 'string') and raw or '';
    if (raw:find('[^\32-\126]')) then
        print(chat.header('meebChat'):append(chat.message('Paste: not into a line with an auto-translate phrase.')));
        return true;
    end
    local okc, caret = pcall(cm.GetInputTextRawCaretPosition, cm);
    caret = (okc and tonumber(caret)) or #raw;
    caret = math.max(0, math.min(#raw, caret));
    pcall(cm.SetInputText, cm, (raw:sub(1, caret) .. text .. raw:sub(caret + 1)):sub(1, 150));
    return true;
end
ashita.events.register('key_data', 'goomui_goomchat_keydata', function (e)
    -- Find (M.find_*): Escape closes it and shows every line again, before it does anything else here; the keys that mean
    -- something to the log or the game are the box's while you type in it
    if (e.down and on and M.find_on ~= nil and M.find_on()) then
        local box = M.find_on(true);
        if (e.key == 0x01 and (box or (not chat_open() and plus_kept()))) then
            M.find_x, e.blocked = true, true;
            return;
        elseif (box and (e.key == 0x1C or e.key == 0x9C or e.key == 0x4E or LOG_KEYS[e.key] ~= nil)) then
            e.blocked = true;
            return;
        end
    end
    if (e.key == 0x4E and on and cfg ~= nil and cfg.hide_window == true) then
        last_add = os.clock();
        if (plus_kept()) then
            e.blocked = true;
            if (e.down and not chat_open()) then
                if (log_focus) then want_next = true; else log_focus = true; end
            end
        end
    end
    -- the log has the keys: Enter expands / puts back, Escape lets go (a game menu or the chat line opened: let go)
    if (log_focus and e.down) then
        if (not on or cfg == nil or cfg.hide_window ~= true or chat_open() or not plus_kept()) then
            log_focus = false;
        elseif (e.key == 0x1C or e.key == 0x9C) then
            want_expand, e.blocked = true, true;
            return;
        elseif (e.key == 0x01) then
            log_focus, want_back, e.blocked = false, true, true;
            return;
        elseif (LOG_KEYS[e.key] ~= nil) then
            want_scroll, e.blocked = LOG_KEYS[e.key], true;
            return;
        end
    end
    if (log_focus and not e.down and LOG_KEYS[e.key] ~= nil) then e.blocked = true; return; end
    if (LOG_KEYS[e.key] ~= nil and M.big_keys() ~= nil) then   -- expanded some other way: the arrows scroll it too
        if (e.down) then want_scroll = LOG_KEYS[e.key]; end
        e.blocked = true;
        return;
    end
    -- Escape with a chat window expanded and nothing else open (no game menu, no chat line): it goes back
    if (e.key == 0x01 and e.down and any_big and on and not chat_open() and plus_kept()) then
        want_back, e.blocked = true, true;
        return;
    end
    -- a log scrolled up any other way (the wheel, dev 12-27; the arrows, their keys gone since): Escape with no game menu
    -- and no chat line open brings it to the newest line too. The game gets this Escape as well (a target let go).
    if (e.key == 0x01 and e.down and M.scrolled and on and not chat_open() and plus_kept()) then want_back = true; end
    if ((e.key == 0x1C or e.key == 0x9C) and e.down) then
        npc_go();   -- Enter / numpad Enter: the game goes on
        pcall(chat_menu_pick);   -- a mode picked in the game's Chat menu
    end
    if (e.key == 0x2F and e.down and on) then
        local okk, ctl = pcall(function () return bit.band(ffi.load('user32').GetKeyState(0x11), 0x8000) ~= 0; end);
        if (okk and ctl) then
            local okp, done = pcall(paste);
            if (okp and done) then e.blocked = true; end
        end
    end
end);
ashita.events.register('packet_out', 'goomui_goomchat_pout', function (e) if (on) then chat_out(e); end end);
ashita.events.register('packet_in', 'goomui_goomchat_pin', function (e) if (on) then chat_in(e); end end);
function M.start()
    if (on or cfg == nil or M.dead) then return; end
    on = true;
end
local LOG_WINS = { ['logwindo'] = true, ['logwin2 '] = true, ['fulllog '] = true };   -- fulllog: numpad + then Enter
local log_hidden = false;
local function log_window(hide)
    if (hide == log_hidden and not hide) then return; end
    local ok, U = pcall(require, 'modules/ui');
    if (not ok or U.game_windows_vis == nil) then return; end
    pcall(U.game_windows_vis, LOG_WINS, hide and 0 or 1);
    log_hidden = hide;
end
M.log_window = log_window;
-- the game's input line (window 'inline  ', found with /mchat probe and hidewin): hidden while the typing bar is on
local INLINE = { ['inline  '] = true };
local inline_hidden = false;
-- An NPC asking for typed text or a number (atom0s XiEvents OpCode 0x0071: the password box and the number box, both
-- YkWndPasswd; 'passinpu', Password Entry, in the menu DAT). It isn't the chat line, so meebChat must never leave it
-- unseen (dev 12-21 and 12-24, Apollyon Furnace: "Able to change up to 5. Enter 0 to cancel." and nothing to type in).
-- In an event (own status 4) the game's input line is never hidden; chat windows stop above the box, and what
-- is typed shows on the typing bar too, unless meeb's own box (modules/askwin.lua) is showing it.
M.ASK = { id = 'passinpu', want = { ['passinpu'] = true }, box = {} };
function M.ASK.event()
    local ok, st = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        return mm:GetEntity():GetStatus(mm:GetParty():GetMemberTargetIndex(0));
    end);
    return ok and st == 4;
end
-- the box's place on screen in pixels (l, t, r, b) while it is open; nil when it isn't
function M.ASK.rect()
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.game_windows == nil) then return nil; end
    local ok, n = pcall(U.game_windows, M.ASK.want, M.ASK.box, nil, true);
    if (not ok or type(n) ~= 'number' or n < 1) then return nil; end
    local d, b = imgui.GetIO().DisplaySize, M.ASK.box;
    local top = b[3] * d.y;
    local aw = package.loaded['modules/askwin'];   -- meeb's box above the game's: the chat stops above both
    if (aw ~= nil and aw.top ~= nil and os.clock() - aw.at < 0.25) then top = math.min(top, aw.top); end
    return b[2] * d.x, top, b[4] * d.x, b[5] * d.y;
end
local function inline_window(hide)
    if (hide == inline_hidden and not hide) then return; end
    local ok, U = pcall(require, 'modules/ui');
    if (not ok or U.game_windows_vis == nil) then return; end
    pcall(U.game_windows_vis, INLINE, hide and 0 or 1);
    inline_hidden = hide;
end

function M.stop()
    if (not on) then return; end
    log_window(false);
    inline_window(false);
    pcall(M.file.flush);
    on = false;
end
-- after another module adds its own text_in handler (battle log), meebChat's goes after it again
function M.restack() end   -- (order is fixed at load now; kept for callers)
function M.unload() M.stop(); end

function M.set_cfg(s)
    cfg = s;
    pcall(M.file.flush);   -- (another character: what is waiting goes to the one before)
    M.file.set_cfg(s);
    M.file.look_again(20);
    if (type(cfg.tabs) ~= 'table' or #cfg.tabs == 0) then cfg.tabs = M.defaults.tabs:copy(true); end
    if (type(cfg.marks_off) ~= 'table') then cfg.marks_off = T{ combat = true }; end
    if (type(cfg.colors) ~= 'table') then cfg.colors = T{ }; end
    if (type(cfg.glyph_col) ~= 'table') then cfg.glyph_col = T{ }; end
    if (type(cfg.line_col) ~= 'table') then cfg.line_col = T{ }; end
    if (type(cfg.alert_words) ~= 'table') then cfg.alert_words = T{ }; end
    for k = #cfg.alert_words, 1, -1 do
        if (type(cfg.alert_words[k]) ~= 'string' or not cfg.alert_words[k]:find('%S')) then table.remove(cfg.alert_words, k); end
    end
    if (type(cfg.line_col.wear) == 'table') then   -- (Dev 1970 had one colour for every wear-off line: now all three)
        local w = cfg.line_col.wear;
        for _, k in ipairs({ 'wear_self', 'wear_party', 'wear_enemy' }) do
            if (type(cfg.line_col[k]) ~= 'table') then cfg.line_col[k] = T{ w[1], w[2], w[3] }; end
        end
        cfg.line_col.wear = nil;
    end
    for k, c in pairs(CH) do
        local o = cfg.colors[k];
        c.text = (type(o) == 'table' and tonumber(o[1]) and tonumber(o[2]) and tonumber(o[3])) and { o[1], o[2], o[3] } or c.def;
    end
    for _, k in ipairs({ 'x3', 'y3', 'w3', 'h3', 'x4', 'y4', 'w4', 'h4', 'lines1', 'lines2', 'lines3', 'lines4', 'tab3', 'tab4' }) do
        if (type(cfg[k]) ~= 'number') then cfg[k] = M.defaults[k]; end
    end
    -- the old Fade (s) setting becomes Hide when idle
    if ((tonumber(cfg.fade) or 0) > 0) then cfg.idle_mode, cfg.idle, cfg.fade = 'hide', cfg.fade, 0; end
    seen = { };
    -- new settings (a character switch, a pasted layout): each window goes to its saved place again, so the old
    -- window's rect isn't written over the new one (dev 12-20: Shay's layout pasted on Muunch kept Muunch's chat spots)
    if (M.unplace ~= nil) then M.unplace(); end
end
function M.set_bar(b)
    bar_cfg = b;
    -- (only after this character said yes to it being experimental: modules/expgate.lua)
    if (b ~= nil and b.goomchat_on and b.exp_ok_chat == true) then M.start(); else M.stop(); end
end

----------------------------------------------------------------------------------------------------
-- layout: one line -> draw ops at a width, kept until the width or text size changes
----------------------------------------------------------------------------------------------------
local function time_text(t)
    if (cfg.time == 'long') then return os.date('%H:%M:%S', t); end
    if (cfg.time == 'short') then return os.date('%H:%M', t); end
    return nil;
end

local function tw(s) return imgui.CalcTextSize(s) or 0; end

-- ops: { x, y, text, col } flat; returns ops, height
local function gscale() return math.min(1.4, math.max(0.6, (tonumber(cfg.glyph_size) or 100) / 100)); end
-- a line's time takes the same room whatever its digits (a picked font's may differ in width), so the lines start level
local TS_W = { };
local function ts_w(ts)
    if (CF.face('chat') == nil) then return tw(ts); end
    local key = #ts * 1000 + imgui.GetFontSize();
    if (TS_W[key] == nil) then
        local w = 0;
        for d = 0, 9 do w = math.max(w, tw((ts:gsub('%d', tostring(d))))); end
        TS_W[key] = w;
    end
    return TS_W[key];
end
local function layout(l, width, fs)
    local ops, n = { }, 0;
    local lh = fs + theme.px(2);
    local x0 = 0;
    local ts = time_text(l.t);
    if (ts ~= nil) then x0 = x0 + ts_w(ts) + fs * 0.5; end
    -- a battle log line's glyph stands in for its target arrow; with no arrow it goes in front
    local ARROW = '\226\134\146';
    local inline = cfg.glyphs and l.g ~= nil and (l.plain or ''):find(ARROW, 1, true) ~= nil;
    -- a kill has no arrow: the skull stands before who fell ("defeats the ..."), or after them ("... falls to the ground")
    local kill = cfg.glyphs and l.g == 'defeat' and not inline and (l.plain or ''):match('%f[%a]defeats? ') ~= nil and 1 or nil;
    if (cfg.glyphs and l.g == 'defeat' and not inline and kill == nil and (l.plain or ''):find('%f[%a]falls? to the ground')) then kill = 0; end
    l.inline = inline or kill ~= nil;
    local gs = fs * gscale();
    if (cfg.glyphs and l.g ~= nil and not l.inline) then x0 = x0 + math.max(fs, gs) + fs * 0.4;
    elseif (cfg.chips and not cfg.marks_off[l.ch]) then x0 = x0 + fs + fs * 0.4; end
    local x, y = x0, 0;
    local space = tw(' ');
    local function wd(t) local v = jp(t); if (v) then return jw(t, fs, v); end return tw(t); end
    local p = l.bare or l.p;   -- a line's own time is always dropped: meebChat's Time setting decides
    if (l.via ~= nil) then
        n = n + 4; ops[n - 3], ops[n - 2], ops[n - 1], ops[n] = x, y, '[' .. l.via .. ']', theme.u32(125, 135, 144);
        x = x + tw('[' .. l.via .. ']') + space;
    end
    for k = 1, #p, 2 do
        local s, col = p[k], p[k + 1];
        -- split into words, keeping the spaces with the word before them
        for word in s:gmatch('%S*%s*') do
            if (word ~= '') then
                if ((kill == 0 and word:find('^falls?%s')) or (kill == 2 and not word:find('^the%s') and word:find('%S')) or kill == 3) then
                    kill = nil;
                    if (x + gs > width and x > x0) then x, y = x0, y + lh; end
                    n = n + 4; ops[n - 3], ops[n - 2], ops[n - 1], ops[n] = x + fs * 0.1, y, false, l.g;
                    x = x + gs + fs * 0.2 + space;
                elseif (kill == 2 and word:find('^the%s')) then kill = 3;
                elseif (kill == 1 and word:find('^defeats?%s')) then kill = 2; end
                local w = wd(word);
                if (x + w > width and x > x0) then
                    x, y = x0, y + lh;
                    word = word:gsub('^%s+', '');
                    w = wd(word);
                end
                if (w > width - x0 and #word > 1) then
                    -- one word wider than the line: cut it by characters (UTF-8 aware)
                    local cut = '';
                    for chr in word:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
                        local cw = wd(cut .. chr);
                        if (x + cw > width and cut ~= '') then
                            n = n + 4; ops[n - 3], ops[n - 2], ops[n - 1], ops[n] = x, y, cut, col;
                            do local v = jp(cut); if (v) then ops.jp = ops.jp or { }; ops.jp[n - 3] = v; end end
                            x, y, cut = x0, y + lh, chr;
                        else
                            cut = cut .. chr;
                        end
                    end
                    word, w = cut, wd(cut);
                end
                local after = inline and word:match('^' .. ARROW .. '(%s*)$');
                if (after) then   -- a string ('' or spaces) only for the arrow itself
                    -- the glyph in the arrow's place: op text false, colour slot = glyph kind
                    n = n + 4; ops[n - 3], ops[n - 2], ops[n - 1], ops[n] = x + fs * 0.1, y, false, l.g;
                    x = x + gs + fs * 0.2 + tw(after);
                    inline = false;   -- the first arrow only
                else
                    n = n + 4; ops[n - 3], ops[n - 2], ops[n - 1], ops[n] = x, y, word, col;
                    do local v = jp(word); if (v) then ops.jp = ops.jp or { }; ops.jp[n - 3] = v; end end
                    x = x + w;
                end
            end
        end
    end
    return ops, y + lh, ts;
end

----------------------------------------------------------------------------------------------------
-- the window
----------------------------------------------------------------------------------------------------
local FLAGS = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse,
    ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBringToFrontOnFocus);   -- a click keeps it under AAEV's docked strip
local hidden = false;     -- /mchat: window hidden (lines still kept and blocked)
local V1, V2 = { 0, 0 }, { 0, 0 };
local SMIN, SMAX = { 0, 0 }, { 4000, 3000 };   -- (each frame, so no new tables)
local ACC = theme.u32(77, 191, 204);
local DIM = theme.u32(125, 135, 144);
local TAB_BG = theme.u32(255, 255, 255, 16);
local ACC_TXT = theme.u32(16, 32, 36);

local GA = 1;   -- this frame's window opacity: draw-list colours ignore ImGui's style alpha, so it is applied here
local function A(c) return (GA < 0.999) and theme.scale_alpha(c, GA) or c; end

local function in_tab(tab, ch)
    for _, c in ipairs(tab.ch) do if (c == ch) then return true; end end
    return false;
end
local function unread(ti)
    local tab, from, n = cfg.tabs[ti], seen[ti] or last, 0;
    for i = math.max(from + 1, first), last do if (in_tab(tab, lines[i].ch)) then n = n + 1; end end
    return n;
end

-- Up to four windows: each tab shows in the window its 1-4 picks (tab.win; none = 1). A window is drawn only while
-- a tab is in it. Each keeps its own current tab (cfg.tab, tab2..), place, scroll and height in lines (linesN).
local WIN = {
    { id = 'goomchat',  name = '##meebui_meebchat',  tab = 'tab',  x = 'x',  y = 'y',  w = 'w',  h = 'h',  scroll = 0, placed = false },
};
-- An expanded window has the arrow keys however it was expanded (dev 12-25: Left did nothing after the expand button;
-- only numpad + gave the log its keys). Not with the chat line, a text box, a game menu, the game's own log or a target
-- pick (ITarget:GetIsSubTargetActive) open, nor while windows are moved. Returns the window: the last one expanded.
function M.big_win()
    local now, best = os.clock(), nil;
    for _, w in ipairs(WIN) do
        if (w.big and w.drawn_t ~= nil and now - w.drawn_t < 0.5 and (best == nil or (w.big_t or 0) > (best.big_t or 0))) then best = w; end
    end
    return best;
end
function M.big_keys()
    if (not any_big or not on or cfg == nil or snap.all or chat_open() or not plus_kept()) then return nil; end
    if (cfg.hide_window ~= true) then
        local okU, U = pcall(require, 'modules/ui');
        local okf, f = pcall(function () return okU and U.focus_id() or nil; end);
        if (okf and (f == 'logwindo' or f == 'logwin2 ' or f == 'fulllog ')) then return nil; end
    end
    if (imgui.GetIO().WantTextInput == true) then return nil; end
    local oka, a = pcall(function () return AshitaCore:GetMemoryManager():GetTarget():GetIsSubTargetActive(); end);
    if (oka and a ~= nil and a ~= 0 and a ~= false) then return nil; end
    return M.big_win();
end
for wn = 2, 4 do
    WIN[wn] = { id = 'goomchat' .. wn, name = '##meebui_meebchat' .. wn, tab = 'tab' .. wn, x = 'x' .. wn, y = 'y' .. wn,
        w = 'w' .. wn, h = 'h' .. wn, scroll = 0, placed = false };
end
for wn = 1, #WIN do WIN[wn].ml = 'lines' .. wn; end
function M.unplace() for wn = 1, #WIN do WIN[wn].placed = false; end end
-- every window as wide as window wn (Same width)
function M.same_width(wn)
    if (cfg == nil) then return; end
    local w = cfg[WIN[wn].w] or M.defaults[WIN[wn].w];
    if (w == nil) then return; end
    for i = 1, #WIN do
        if (i ~= wn and cfg[WIN[i].w] ~= w) then cfg[WIN[i].w] = w; WIN[i].placed = false; end
    end
end
local function win_of(tab)
    local n = tonumber(tab.win) or 1;
    return (n >= 1 and n <= #WIN) and math.floor(n) or 1;
end
local function cur_tab(wn)
    local k = cfg[WIN[wn].tab];
    if (cfg.tabs[k] ~= nil and win_of(cfg.tabs[k]) == wn) then return k; end
    for ti, tab in ipairs(cfg.tabs) do if (win_of(tab) == wn) then cfg[WIN[wn].tab] = ti; return ti; end end
    return nil;
end

local function draw_tabs(dl, x, y, fs, wn)
    local h = fs + theme.px(8);
    local cx = x;
    local cur = cur_tab(wn);
    local ws = WIN[wn];
    for ti, tab in ipairs(cfg.tabs) do
        if (win_of(tab) == wn) then
            local name = tab.name or ('Tab ' .. ti);
            local nu = (ti == cur) and 0 or unread(ti);
            local label = (nu > 0) and ('%s %d'):fmt(name, math.min(nu, 99)) or name;
            local w = tw(label) + fs;
            imgui.SetCursorScreenPos({ cx, y });
            local hit = imgui.InvisibleButton('##gc_tab' .. ti, { w, h });
            local hot = imgui.IsItemHovered();
            V1[1], V1[2], V2[1], V2[2] = cx, y, cx + w, y + h;
            local sel = (ti == cur);
            local tell = (not sel and nu > 0 and in_tab(tab, 'tell') and #tab.ch == 1);
            DL.AddRectFilled(dl, V1, V2, A(sel and ACC or (tell and u32(CH.tell.chip, 70) or (hot and theme.u32(255, 255, 255, 30) or TAB_BG))), 4);
            V1[1], V1[2] = cx + fs * 0.5, y + theme.px(4);
            DL.AddText(dl, V1, A(sel and ACC_TXT or theme.u32(201, 209, 216)), label);
            if (hit) then
                cfg[ws.tab], ws.scroll = ti, 0;
                pcall(settings.save, 'goomchat');
            end
            cx = cx + w + theme.px(4);
        end
    end
    ws.tabs_r = cx;   -- where the tabs end (M.top_row)
    return h;
end

-- Action glyphs: our own shapes on a 16 x 16 grid (2 to 14 used), drawn with the draw list (no font needed). One line
-- weight for all. Per kind: r, g, b, then
--   line  { x1, y1, x2, y2, ... } a run of points, round ends and corners     ring { x, y, r }     dot { x, y, r }
--   tri   { x1, y1, x2, y2, x3, y3 } filled     box { x1, y1, x2, y2 } filled     dark: dots over the shape, in black
--   curve { cubic: 4 points }     sweep { cubic, width } a curve thin at both ends
local GLYPH = {
    melee  = { 230, 230, 230, line = { { 13.8, 2.2, 2.2, 13.8 }, { 2.4, 7.4, 8.6, 13.6 } } },
    crit   = { 240, 200, 80, sweep = { 4, 14, 1.4, 7, 7, 1.4, 14, 4, 4.4 } },
    miss   = { 140, 140, 140, w = 1.15, line = { { 2, 9.4, 9.4, 2 }, { 6.6, 14, 14, 6.6 } } },
    ranged = { 230, 230, 230, line = { { 1.6, 8, 14.2, 8 }, { 11.8, 5.6, 14.2, 8, 11.8, 10.4 } },
        thin = { { 3.8, 1.4, 3.8, 14.6 } }, curve = { { 3.8, 1.4, 12.2, 4.4, 12.2, 11.6, 3.8, 14.6 } } },
    ws     = { 80, 210, 200, line = { { 2.2, 2.2, 12.2, 12.2 }, { 13.8, 2.2, 3.8, 12.2 }, { 1.6, 10, 6, 14.4 }, { 14.4, 10, 10, 14.4 } } },
    nuke   = { 255, 130, 80, dot = { { 10.2, 5.8, 4.2 } }, tri = { { 7.2, 2.8, 13.2, 8.8, 1.6, 14.4 }, { 6, 5, 9, 8, 2, 9 }, { 11, 10, 8, 7, 7, 14 } } },
    spell  = { 140, 190, 255, tri = { { 8, 1, 10.2, 8, 5.8, 8 }, { 8, 15, 10.2, 8, 5.8, 8 }, { 1, 8, 8, 5.8, 8, 10.2 }, { 15, 8, 8, 5.8, 8, 10.2 } } },
    heal   = { 110, 220, 110, box = { { 6, 2, 10, 14 }, { 2, 6, 14, 10 } } },
    ja     = { 240, 170, 60, w = 1.3, line = { { 2.6, 3.2, 7.2, 8, 2.6, 12.8 }, { 8.6, 3.2, 13.2, 8, 8.6, 12.8 } } },
    buff   = { 110, 220, 110, tri = { { 8, 1.5, 14, 8.5, 2, 8.5 } }, box = { { 6.4, 8, 9.6, 14 } } },
    debuff = { 230, 90, 90, tri = { { 8, 14.5, 14, 7.5, 2, 7.5 } }, box = { { 6.4, 2, 9.6, 8 } } },
    resist = { 140, 140, 140, line = { { 3, 3, 13, 3, 13, 8, 11.5, 11, 8, 13.8, 4.5, 11, 3, 8, 3, 3 } } },
    sc     = { 120, 220, 255, ring = { { 5, 8, 3.6 }, { 11, 8, 3.6 } } },
    mb     = { 255, 230, 90, dot = { { 8, 8, 4.6 } }, tri = { { 8.0, 0.6, 6.2, 3.8, 9.8, 3.8 }, { 13.2, 2.8, 9.8, 3.8, 12.2, 6.2 }, { 15.4, 8.0, 12.2, 6.2, 12.2, 9.8 }, { 13.2, 13.2, 12.2, 9.8, 9.8, 12.2 },
        { 8.0, 15.4, 9.8, 12.2, 6.2, 12.2 }, { 2.8, 13.2, 6.2, 12.2, 3.8, 9.8 }, { 0.6, 8.0, 3.8, 9.8, 3.8, 6.2 }, { 2.8, 2.8, 3.8, 6.2, 6.2, 3.8 } } },
    defeat = { 230, 90, 90, dot = { { 8, 7, 5.6 } }, box = { { 5, 10, 11, 14.5 } }, dark = { { 5.8, 7.4, 1.6 }, { 10.2, 7.4, 1.6 } } },
    cast   = { 140, 190, 255, line = { { 3.5, 2.2, 12.5, 2.2 }, { 3.5, 13.8, 12.5, 13.8 } }, tri = { { 4, 3, 12, 3, 8, 8.6 }, { 4, 13, 12, 13, 8, 7.4 } } },
    ready  = { 240, 170, 60, tri = { { 5, 1.6, 11, 1.6, 8, 12 } }, dot = { { 8, 13, 1.7 } } },
    drain  = { 200, 120, 230, tri = { { 8, 1, 12, 8, 4, 8 } }, dot = { { 8, 10, 4.5 } } },
};
M.GLYPH = GLYPH;
for _, g in pairs(GLYPH) do   -- clockwise on screen: ImGui smooths a shape's edges outward only that way round
    for _, r in ipairs(g.tri or { }) do
        if ((r[3] - r[1]) * (r[6] - r[2]) - (r[4] - r[2]) * (r[5] - r[1]) < 0) then r[3], r[4], r[5], r[6] = r[5], r[6], r[3], r[4]; end
    end
end
local GV1, GV2, GV3 = { 0, 0 }, { 0, 0 }, { 0, 0 };
local NONE = { };
local G = { };   -- the glyph being drawn: list, place, pixels per unit, line weight, colour, s: size, e: grown by e px (the edge)
local function bez(c, u)
    local a, b, d, e = (1 - u) ^ 3, 3 * (1 - u) ^ 2 * u, 3 * (1 - u) * u * u, u ^ 3;
    return a * c[1] + b * c[3] + d * c[5] + e * c[7], a * c[2] + b * c[4] + d * c[6] + e * c[8];
end
function G.dot(px, py, r)
    GV1[1], GV1[2] = G.x + px * G.k, G.y + py * G.k;
    DL.AddCircleFilled(G.dl, GV1, r + G.e, G.col, 12);
end
function G.seg(ax, ay, bx, by, w)
    local x, y, k = G.x - 0.5, G.y - 0.5, G.k;
    GV1[1], GV1[2], GV2[1], GV2[2] = x + ax * k, y + ay * k, x + bx * k, y + by * k;
    DL.AddLine(G.dl, GV1, GV2, G.col, w + G.e * 2);
    if (G.s >= 22 or G.e > 0) then G.dot(ax, ay, w / 2); G.dot(bx, by, w / 2); end   -- round ends: not seen at chat size
end
function G.shape(g)
    local x, y, k, s, t, e, dl, col = G.x, G.y, G.k, G.s, G.t, G.e, G.dl, G.col;
    for _, p in ipairs(g.line or NONE) do
        for i = 1, #p - 3, 2 do G.seg(p[i], p[i + 1], p[i + 2], p[i + 3], t); end
    end
    for _, p in ipairs(g.thin or NONE) do G.seg(p[1], p[2], p[3], p[4], math.max(1, s * 0.06)); end
    for _, c in ipairs(g.curve or NONE) do
        local px, py = c[1], c[2];
        for i = 1, 8 do
            local qx, qy = bez(c, i / 8);
            G.seg(px, py, qx, qy, t);
            px, py = qx, qy;
        end
    end
    if (g.sweep ~= nil) then   -- a curve thin at both ends and g.sweep[9] wide in the middle
        local c, n = g.sweep, (s >= 22) and 14 or 8;
        local px, py = c[1], c[2];
        for i = 1, n do
            local qx, qy = bez(c, i / n);
            local w = math.max(t * 0.8, c[9] * k * math.sin(math.pi * (i - 0.5) / n));
            GV1[1], GV1[2], GV2[1], GV2[2] = x + px * k - 0.5, y + py * k - 0.5, x + qx * k - 0.5, y + qy * k - 0.5;
            DL.AddLine(dl, GV1, GV2, col, w + e * 2);
            if (i < n) then G.dot(qx, qy, w / 2); end
            px, py = qx, qy;
        end
    end
    for _, r in ipairs(g.tri or NONE) do
        local ax, ay, bx, by, cx, cy = r[1] * k, r[2] * k, r[3] * k, r[4] * k, r[5] * k, r[6] * k;
        if (e > 0) then   -- each corner out from the middle
            local mx, my, o = (ax + bx + cx) / 3, (ay + by + cy) / 3, e * 1.6;
            local da, db, dc = math.sqrt((ax - mx) ^ 2 + (ay - my) ^ 2), math.sqrt((bx - mx) ^ 2 + (by - my) ^ 2), math.sqrt((cx - mx) ^ 2 + (cy - my) ^ 2);
            ax, ay = ax + (ax - mx) / da * o, ay + (ay - my) / da * o;
            bx, by = bx + (bx - mx) / db * o, by + (by - my) / db * o;
            cx, cy = cx + (cx - mx) / dc * o, cy + (cy - my) / dc * o;
        end
        GV1[1], GV1[2], GV2[1], GV2[2], GV3[1], GV3[2] = x + ax, y + ay, x + bx, y + by, x + cx, y + cy;
        DL.AddTriangleFilled(dl, GV1, GV2, GV3, col);
    end
    for _, r in ipairs(g.box or NONE) do
        GV1[1], GV1[2] = x + math.floor(r[1] * k + 0.5) - e, y + math.floor(r[2] * k + 0.5) - e;
        GV2[1], GV2[2] = x + math.floor(r[3] * k + 0.5) + e, y + math.floor(r[4] * k + 0.5) + e;
        DL.AddRectFilled(dl, GV1, GV2, col);
    end
    for _, r in ipairs(g.ring or NONE) do
        GV1[1], GV1[2] = x + r[1] * k, y + r[2] * k;
        DL.AddCircle(dl, GV1, r[3] * k, col, 20, t + e * 2);
    end
    for _, r in ipairs(g.dot or NONE) do G.dot(r[1], r[2], r[3] * k); end
end
-- a kind's own colour; the skull's: its own, else the Defeats line colour, else red
local function glyph_rgb(kind)
    local g = GLYPH[kind];
    local o = cfg and cfg.glyph_col and cfg.glyph_col[kind];
    if (type(o) ~= 'table' and kind == 'defeat') then o = cfg and cfg.line_col and cfg.line_col.defeat; end
    return (type(o) == 'table') and o or g;
end
-- edge: with the Text edge setting (a line in the chat): one dark copy first, moved 1 px (shadow) or 1 px bigger (outline)
local function draw_glyph(dl, kind, x, y, s, edge)
    local g, c = GLYPH[kind], glyph_rgb(kind);
    G.dl, G.x, G.y, G.k, G.s = dl, math.floor(x + 0.5), math.floor(y + 0.5), s / 16, s;   -- whole pixels: the same edges on every line
    G.t, G.e = math.max(1.5, s * 0.125) * (g.w or 1), 0;
    local m = edge and cfg.text_edge or nil;
    if (m == 'shadow' or m == 'outline') then
        local px = math.max(1, math.floor(theme.ui_scale + 0.5));
        G.col = A(theme.u32(0, 0, 0, 217));
        if (m == 'outline') then G.e = px; else G.x, G.y = G.x + px, G.y + px; end
        G.shape(g);
        if (m == 'outline') then G.e = 0; else G.x, G.y = G.x - px, G.y - px; end
    end
    G.col = A(theme.u32(c[1], c[2], c[3]));
    G.shape(g);
    if (g.dark ~= nil) then
        G.col = A(theme.u32(12, 12, 14));
        for _, r in ipairs(g.dark) do G.dot(r[1], r[2], r[3] * G.k); end
    end
end

-- Text edge (Window tab > Text edge, off by default; dev 12-19: easier to read over the game): a dark copy under each
-- piece of line text, 1 px down-right (shadow) or on four sides (outline), at the line's own opacity.
local EDGE_O = { { 1, 1 } };
local EDGE_4 = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } };
local EV = { 0, 0 };
local function edge_text(dl, font, fs, x, y, col, txt)
    local m = cfg.text_edge;
    if (m ~= 'shadow' and m ~= 'outline') then return; end
    local a = bit.rshift(col, 24);
    if (a < 8) then return; end
    local c = math.floor(a * 0.85) * 0x1000000;
    local px = math.max(1, math.floor(theme.ui_scale + 0.5));
    for _, o in ipairs((m == 'outline') and EDGE_4 or EDGE_O) do
        EV[1], EV[2] = x + o[1] * px, y + o[2] * px;
        if (font ~= nil) then DL.AddText(dl, font, fs, EV, c, txt); else DL.AddText(dl, EV, c, txt); end
    end
end
-- Find (dev 12-27): the magnifier by the expand button, right-click > Find, or /mchat find: a box at the bottom of that
-- window; its tab shows only the lines that hold what is typed (capitals don't matter; the sender's name counts). One
-- window at a time (ws.find). The matching lines' numbers are kept in f.list: every line is read again only when the
-- words or the tab change, after that just the new ones, so nothing is searched per frame.
function M.find_open(wn, text)
    for i, w in ipairs(WIN) do if (i ~= wn) then M.find_close(w); end end
    local ws = WIN[wn];
    -- (a new id each time: ImGui puts what was typed in a box closed mid-typing into the next box with its id)
    if (ws.find == nil) then M.find_n = (M.find_n or 0) + 1; ws.find = { box = { '' }, id = '##gc_find' .. M.find_n }; end
    if (text ~= nil and text ~= '') then ws.find.box[1] = text; else ws.find.focus = os.clock(); end
    ws.scroll, ws.kscroll = 0, nil;
end
function M.find_close(ws)
    if (ws.find == nil) then return; end
    ws.find, ws.scroll, ws.kscroll = nil, 0, nil;
end
-- a window with Find open is on screen; box: and its box has the keys
function M.find_on(box)
    for _, w in ipairs(WIN) do
        local f = w.find;
        if (f ~= nil and f.at_t ~= nil and os.clock() - f.at_t < 0.25 and (not box or f.active)) then return true; end
    end
    return false;
end
local function found(l, q)
    if (l.low == nil) then
        l.low = ((l.via ~= nil and ('[' .. l.via .. '] ') or '') .. (l.plain or ''):gsub('^%s*%[%d%d?:%d%d:?%d?%d?%]%s*', '')):lower();
    end
    return l.low:find(q, 1, true) ~= nil;
end
-- the lines of this tab that hold the words, as { line numbers }, oldest first, from f.lo; nil: nothing typed
function M.find_hits(f, tab)
    local q = f.box[1]:lower():gsub('^%s+', ''):gsub('%s+$', '');
    f.q = q;
    if (q == '') then f.sig = nil; return nil; end
    local sig = q .. '\n' .. table.concat(tab.ch, ',');
    if (sig ~= f.sig or f.upto > last) then f.sig, f.list, f.lo, f.upto = sig, { }, 1, first - 1; end
    for j = math.max(first, f.upto + 1), last do
        local l = lines[j];
        if (l ~= nil and in_tab(tab, l.ch) and found(l, q)) then f.list[#f.list + 1] = j; end
    end
    f.upto = last;
    while (f.list[f.lo] ~= nil and f.list[f.lo] < first) do f.lo = f.lo + 1; end   -- (gone: Lines kept)
    return f.list;
end
-- the box, how many lines it found, and x
function M.find_bar(ws, tab, x, y, w, h)
    local f, fs = ws.find, imgui.GetFontSize();
    local n = (f.sig ~= nil) and (#f.list - f.lo + 1) or nil;
    local label = (n ~= nil) and ((n == 1) and '1 line' or ('%d lines'):fmt(n)) or '';
    local lw = math.max(tw('0000 lines'), tw(label));
    local bw = math.max(theme.px(60), w - lw - h - theme.px(12));
    if (f.focus ~= nil) then
        if (f.active or os.clock() - f.focus > 1) then f.focus = nil;
        else pcall(imgui.SetWindowFocus); imgui.SetCursorScreenPos({ x, y }); imgui.SetKeyboardFocusHere(); end
    end
    imgui.SetCursorScreenPos({ x, y });
    imgui.SetNextItemWidth(bw);
    if (imgui.InputTextWithHint(f.id, ('Find in %s: a name, an item...'):fmt(tostring(tab.name or 'this tab')), f.box, 64)) then ws.scroll = 0; end
    f.active, f.at_t = imgui.IsItemActive() == true, os.clock();
    local dl = imgui.GetWindowDrawList();
    V1[1], V1[2] = x + bw + theme.px(6), y + (h - fs) / 2;
    DL.AddText(dl, V1, A((n == 0) and theme.u32(240, 163, 90) or DIM), label);
    local bx = x + w - h;
    imgui.SetCursorScreenPos({ bx, y });
    if (imgui.InvisibleButton('##gc_findx', { h, h })) then M.find_x = true; end
    local hot = imgui.IsItemHovered();
    if (hot) then imgui.SetTooltip('Show every line again (Escape)'); end
    V1[1], V1[2], V2[1], V2[2] = bx, y, bx + h, y + h;
    DL.AddRectFilled(dl, V1, V2, A(hot and theme.u32(255, 255, 255, 60) or TAB_BG), 4);
    V1[1], V1[2] = bx + (h - tw('x')) / 2, y + (h - fs) / 2;
    DL.AddText(dl, V1, A(theme.u32(201, 209, 216)), 'x');
end
-- a line that can't be laid out shows as its plain letters: one odd line must not take the whole chat down (dev 12-27)
function M.lay(l, width, fs, layout)
    local ok, a, b, c = pcall(layout, l, width, fs);
    if (not ok) then
        l.p, l.bare, l.g, l.inline = { tostring(l.plain or ''):gsub('[^\32-\126]', ''), theme.u32(201, 209, 216) }, nil, nil, nil;
        ok, a, b, c = pcall(layout, l, width, fs);
        if (not ok) then a, b, c = { }, fs, nil; end
    end
    l.ops, l.h, l.ts = a, b, c;
end
local function draw_body(dl, x, y, w, h, fs, wn)
    local ws = WIN[wn];
    local ti = cur_tab(wn);
    if (ti == nil) then return; end
    local tab = cfg.tabs[ti];
    local hits = nil;
    if (ws.find ~= nil) then hits = M.find_hits(ws.find, tab); end
    if (hits == nil) then seen[ti] = last; end
    ws.vis, ws.menu_hit = { }, nil;   -- the lines drawn this frame (newest first); the one right-clicked
    -- no item over the lines: a left drag there moves the window (snap), as in MeebUI's other windows
    local hmx, hmy = imgui.GetMousePos();
    local over = imgui.IsWindowHovered() and hmx >= x and hmx < x + w and hmy >= y and hmy < y + h;
    local width = w;
    local key = width * 1000 + fs + gscale() * 0.01 + (cfg.chips and 0.5 or 0) + (cfg.time == 'long' and 0.25 or (cfg.time == 'short' and 0.125 or 0));
    -- scrolled up: new lines in this tab push the count up, so the view holds still (dev 12-20)
    -- ws.new: how many of them wait below, ws.new_tell: the newest tell from someone among them (the pill, dev 12-27)
    if (ws.scroll == 0 or ws.at_ti ~= ti) then ws.new, ws.new_tell, ws.at_ti = 0, nil, ti; end
    if (ws.scroll > 0 and ws.at_last ~= nil and ws.at_last < last) then
        for j = math.max(first, ws.at_last + 1), last do
            local l = lines[j];
            if (l ~= nil and in_tab(tab, l.ch) and (hits == nil or found(l, ws.find.q))) then
                ws.scroll, ws.new = ws.scroll + 1, ws.new + 1;
                if (l.ch == 'tell' and not l.mine) then ws.new_tell = j; end
            end
        end
    end
    ws.at_last = last;
    local kd = ws.kscroll or 0;   -- numpad + then the arrows (M.render)
    ws.kscroll = nil;
    if (kd ~= 0) then ws.scroll = math.max(0, ws.scroll + kd); end
    -- walk up from the newest line in this tab, skipping `scroll` of them, until the space is full
    local by = y + h;
    local skipped = 0;
    local i, lo = last, first;
    if (hits ~= nil) then i, lo = #hits, ws.find.lo; end   -- Find: i goes through the lines found
    local more_below = false;
    imgui.PushClipRect({ x, y }, { x + w, y + h }, true);
    while (i >= lo and by > y) do
        local li = (hits ~= nil) and hits[i] or i;
        local l = lines[li];
        if (l ~= nil and (hits ~= nil or in_tab(tab, l.ch))) then   -- (nil: dropped by a line that came in meanwhile)
            if (skipped < ws.scroll) then
                skipped = skipped + 1;
                more_below = true;
            else
                if (l.key ~= key) then M.lay(l, width, fs, layout); l.key = key; end
                local top = by - l.h;
                local ops = l.ops;
                local ox = x;
                if (l.lit) then   -- word alert: a light behind the line
                    local ac = (type(cfg.alert_col) == 'table') and cfg.alert_col or M.defaults.alert_col;
                    V1[1], V1[2], V2[1], V2[2] = x, top - theme.px(1), x + w, by - theme.px(1);
                    DL.AddRectFilled(dl, V1, V2, A(theme.u32(ac[1], ac[2], ac[3], ac[4])), 0);
                end
                if (l.ts ~= nil) then
                    V1[1], V1[2] = ox, top;
                    edge_text(dl, nil, fs, ox, top, A(DIM), l.ts);
                    DL.AddText(dl, V1, A(DIM), l.ts);
                    ox = ox + ts_w(l.ts) + fs * 0.5;
                end
                if (cfg.glyphs and l.g ~= nil and GLYPH[l.g] ~= nil and not l.inline) then
                    local gs = fs * gscale();
                    draw_glyph(dl, l.g, ox, top + (fs - gs) / 2, gs, true);
                elseif (cfg.chips and not cfg.marks_off[l.ch]) then
                    local c = CH[l.ch];
                    local cs = fs;
                    V1[1], V1[2], V2[1], V2[2] = ox, top + theme.px(1), ox + cs, top + theme.px(1) + cs;
                    DL.AddRectFilled(dl, V1, V2, A(u32(c.chip)), 3);
                    V1[1], V1[2] = ox + (cs - tw(c.letter)) / 2, top + theme.px(1);
                    DL.AddText(dl, V1, A(theme.u32(16, 20, 24)), c.letter);
                end
                for k = 1, #ops, 4 do
                    if (ops[k + 2] == false) then
                        local gs = fs * gscale();
                        if (GLYPH[ops[k + 3]] ~= nil) then draw_glyph(dl, ops[k + 3], x + ops[k], top + ops[k + 1] + (fs - gs) / 2, gs, true); end
                    else
                        local v = ops.jp ~= nil and ops.jp[k];
                        local af = v and alt_font(v) or nil;   -- another font than the current one draws this word
                        V1[1], V1[2] = x + ops[k], top + ops[k + 1] + (v and alt_drop(v, fs) or 0);
                        edge_text(dl, af, fs, V1[1], V1[2], A(ops[k + 3]), ops[k + 2]);
                        if (af ~= nil) then DL.AddText(dl, af, fs, V1, A(ops[k + 3]), ops[k + 2]);
                        else DL.AddText(dl, V1, A(ops[k + 3]), ops[k + 2]); end
                    end
                end
                -- right-click on a line: the menu's Copy line takes this one
                if (over and imgui.IsMouseClicked(1) and hmy >= top and hmy < by) then ws.menu_hit = l; end
                if (ws.new_tell ~= nil and li >= ws.new_tell) then ws.new_tell = nil; end   -- on screen now
                ws.vis[#ws.vis + 1] = l;
                by = top - theme.px(2);
            end
        end
        i = i - 1;
    end
    imgui.PopClipRect();
    if (kd > 0 and i < lo and by > y) then   -- past the oldest line: back to where the top shows
        local room = math.floor((by - y) / (fs + theme.px(4)));
        ws.scroll = math.max(0, ws.scroll - math.min(kd, math.max(1, room)));
    end
    -- wheel: scroll by lines (3 a notch), within what this tab holds
    if (over) then
        local wheel = imgui.GetIO().MouseWheel or 0;
        if (wheel ~= 0) then
            ws.scroll = math.max(0, ws.scroll + (wheel > 0 and 3 or -3));
            if (i < lo and by > y and wheel > 0) then ws.scroll = math.max(0, ws.scroll - 3); end  -- top reached
        end
    end
    if (hits ~= nil and #hits < lo) then
        V1[1], V1[2] = x, y + h - fs - theme.px(4);
        DL.AddText(dl, V1, A(DIM), ('No line in %s has that.'):fmt(tostring(tab.name or 'this tab')));
    end
    if (npc_wait ~= nil and STEP.live ~= false and not more_below and in_tab(tab, npc_wait)) then   -- the NPC waits: say so, softly pulsing
        local label = 'Enter to continue';
        local pw = tw(label) + fs;
        local px, py = x + w - pw - theme.px(4), y + h - fs - theme.px(8);
        local a = 0.65 + 0.35 * math.sin(os.clock() * 4);
        V1[1], V1[2], V2[1], V2[2] = px, py, px + pw, py + fs + theme.px(6);
        DL.AddRectFilled(dl, V1, V2, theme.scale_alpha(A(ACC), a), fs);
        V1[1], V1[2] = px + fs / 2, py + theme.px(3);
        DL.AddText(dl, V1, A(ACC_TXT), label);
        -- a click on it steps the NPC's text on, as Enter (dev 12-16: balloon's stepdialog); M.render reads the spot
        STEP.x0, STEP.y0, STEP.x1, STEP.y1, STEP.at = px, py, px + pw, py + fs + theme.px(6), os.clock();
    end
    if (#ws.vis == 0 and skipped > 0 and by >= y + h) then   -- the lines it stood on are gone (Lines kept): the oldest page
        ws.scroll = math.max(0, skipped - math.max(1, math.floor(h / (fs + theme.px(4)))));
    end
    if (ws.new > skipped) then ws.new = skipped; end   -- scrolled down to some of them: those are read
    if (more_below) then
        local tell = ws.new > 0 and ws.new_tell ~= nil;
        local label = (ws.new > 0) and ('%d new%s'):fmt(ws.new, tell and ', with a tell' or '') or 'newer lines below';
        local pw = tw(label) + fs;
        local px, py = x + (w - pw) / 2, y + h - fs - theme.px(8);
        V1[1], V1[2], V2[1], V2[2] = px, py, px + pw, py + fs + theme.px(6);
        DL.AddRectFilled(dl, V1, V2, A(tell and u32(CH.tell.chip) or ACC), fs);
        V1[1], V1[2] = px + fs / 2, py + theme.px(3);
        DL.AddText(dl, V1, A(ACC_TXT), label);
        imgui.SetCursorScreenPos({ px, py });
        if (imgui.InvisibleButton('##gc_newer', { pw, fs + theme.px(6) })) then ws.scroll = 0; end
    end
end

-- The lowest window's box (bottom edge nearest the screen bottom), for AAEV's strip (nil when off). Picked again
-- each frame (M.render), except while the left mouse button is down (a drag), so a swap or move takes the new lowest one.
local rect_wn = nil;
local function pick_anchor()
    local best = nil;
    for wn = 1, #WIN do
        local ws, b = WIN[wn], WIN[best or wn];
        if (ws.placed and (best == nil or cfg[ws.y] + cfg[ws.h] > cfg[b.y] + cfg[b.h])) then best = wn; end
    end
    rect_wn = best;
end
-- the window the typing bar sits in: the one picked in settings while it has a tab, else the lowest
local function input_wn()
    local n = tonumber(cfg.input_win);
    if (n ~= nil and WIN[n] ~= nil and cur_tab(n) ~= nil) then return n; end
    return rect_wn;
end
-- every meebChat window on screen this frame, as { x, y, w, h } (for meeb menus to keep clear of them, dev 12-16)
local RECTS = {};
function M.rects()
    for i = #RECTS, 1, -1 do RECTS[i] = nil; end
    if (not on or hidden or cfg == nil) then return RECTS; end
    for _, ws in ipairs(WIN) do
        if (ws.placed and cfg[ws.x] ~= nil and cfg[ws.w] ~= nil) then
            RECTS[#RECTS + 1] = { cfg[ws.x], cfg[ws.y], cfg[ws.w], cfg[ws.h] };
        end
    end
    return RECTS;
end
function M.rect()
    if (not on or hidden or cfg == nil) then return nil; end
    if (rect_wn == nil or WIN[rect_wn] == nil or not WIN[rect_wn].placed) then pick_anchor(); end
    local best = rect_wn;
    if (best == nil) then return nil; end
    local ws = WIN[best];
    return cfg[ws.x], cfg[ws.y], cfg[ws.w], cfg[ws.h], best;
end

local typing = false;              -- the game's input line is open and the typing bar is on (M.render)
local bar_box = { 0, 0, 0, 0, at = 0 };   -- where render_win left room for the typing bar this frame
-- AAEV's strip docked inside the lowest window: AAEV asks each frame with its height (M.strip), meebChat keeps
-- that much room at the window's bottom and hands back the box it left (the frame before).
local strip_req = { h = 0, at = -1 };
local strip_box = { 0, 0, 0, at = -1 };
function M.strip(h)
    if (not on or hidden or cfg == nil or cfg.dock_aaev == false) then return nil; end
    strip_req.h, strip_req.at = tonumber(h) or 0, os.clock();
    if (os.clock() - strip_box.at > 0.25) then return nil; end
    return strip_box[1], strip_box[2], strip_box[3];
end
-- the window's background: own colour, opacity, fade toward the top, frame, rounding (Window tab > Look)
local function c4(t, d) t = (type(t) == 'table') and t or d; return t[1] or 0, t[2] or 0, t[3] or 0, t[4] or 255; end
local function plate(dl, x1, y1, x2, y2, mul)
    local r = math.max(0, math.min(20, tonumber(cfg.round) or 4)) * theme.ui_scale;
    local br, bg, bb, ba = c4(cfg.bg, M.defaults.bg);
    local bot = theme.u32(br, bg, bb, math.floor(ba * mul + 0.5));
    if (cfg.fade and (y2 - y1) > r * 2 + 2) then
        local tr, tg, tb, ta = c4(cfg.top, M.defaults.top);
        local top = theme.u32(tr, tg, tb, math.floor(ta * mul + 0.5));
        -- flat rounded caps r tall (the gradient call takes no rounding), the gradient between them
        V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y1 + r;
        if (r > 0) then DL.AddRectFilled(dl, V1, V2, top, r, ImDrawFlags_RoundCornersTop); end
        V1[1], V1[2], V2[1], V2[2] = x1, y1 + r, x2, y2 - r;
        DL.AddRectFilledMultiColor(dl, V1, V2, top, top, bot, bot);
        V1[1], V1[2], V2[1], V2[2] = x1, y2 - r, x2, y2;
        if (r > 0) then DL.AddRectFilled(dl, V1, V2, bot, r, ImDrawFlags_RoundCornersBottom); end
    else
        V1[1], V1[2], V2[1], V2[2] = x1, y1, x2, y2;
        DL.AddRectFilled(dl, V1, V2, bot, r);
    end
    local fr, fg, fb, fa = c4(cfg.frame, M.defaults.frame);
    local fw = math.max(0, math.min(6, tonumber(cfg.frame_w) or 1)) * theme.ui_scale;
    if (fa > 0 and fw > 0) then
        local h = fw / 2;
        V1[1], V1[2], V2[1], V2[2] = x1 + h, y1 + h, x2 - h, y2 - h;
        DL.AddRect(dl, V1, V2, theme.u32(fr, fg, fb, math.floor(fa * mul + 0.5)), r, 0, fw);
    end
end
-- the theme's mascot, faint, in the bottom right corner (gui.lua's picture), at most a third of the window tall
local function mascot(dl, x1, y1, x2, y2, mul)
    local G = package.loaded['modules/gui'];
    if (type(G) ~= 'table' or G.mascot_tex == nil) then return; end
    local ok, id, mw, mh = pcall(G.mascot_tex);
    if (not ok or id == nil) then return; end
    local h = math.min((y2 - y1) / 3, theme.px(110));
    local w = h * mw / mh;
    local pad = theme.px(6);
    V1[1], V1[2], V2[1], V2[2] = x2 - pad - w, y2 - pad - h, x2 - pad, y2 - pad;
    local a = math.floor(math.max(5, math.min(100, tonumber(cfg.mascot_a) or 25)) * 2.55 * mul + 0.5);
    DL.AddImage(dl, id, V1, V2, { 0, 0 }, { 1, 1 }, theme.u32(255, 255, 255, a));
end

-- The right-click menu on a meebChat window (dev 12-15; FancyChat has click-to-copy a line, a big history mode and
-- saving tabs to disk: github.com/ariel-logos/FancyChat README). Expand / back, Copy line, Copy what's shown, Jump to
-- newest, Reply to <sender> (tells), Open <link> (http/https/www. in the line), Save this tab's log, meebChat settings.
-- Saving a tab's log (dev 12-15: big history as a way to keep logs, tidy lines and tidy files). One folder,
-- config\\addons\\meebui\\<Name>_<id>\\logs\\ (beside, not in, the battle log's chatlog\\ settings), one file per tab per
-- day, "<YYYY-MM-DD> <Tab>.txt". A save adds only the lines not saved yet this session, each "[HH:MM:SS] [Channel] text"
-- (plain text, no colour codes, meebChat's own stamp taken off). Files older than Keep logs (days, Settings >
-- meebChat, default 30; 0 keeps all) are removed from that folder on each save; only files named that way.
local saved_upto = { };   -- tab index -> the last line index saved this session
local function log_dir()
    local party = AshitaCore:GetMemoryManager():GetParty();
    local nm = party and party:GetMemberName(0) or '';
    local id = party and party:GetMemberServerId(0) or 0;
    if (nm == '') then return nil; end
    return ('%sconfig\\addons\\%s\\%s_%u\\logs\\'):fmt(AshitaCore:GetInstallPath(), addon.name, nm, id);
end
local function prune(dir)
    local keep = math.floor(tonumber(cfg.log_keep) or 30);
    if (keep <= 0) then return; end
    local cut = os.date('%Y-%m-%d', os.time() - keep * 86400);
    local ok, files = pcall(ashita.fs.get_directory, dir, '.*\\.txt');
    if (not ok or type(files) ~= 'table') then return; end
    for _, f in ipairs(files) do
        local d = f:match('^(%d%d%d%d%-%d%d%-%d%d) .+%.txt$');
        if (d ~= nil and d < cut) then os.remove(dir .. f); end
    end
end
local function save_tab(wn)
    local function tell(m) print(chat.header('meebChat'):append(chat.message(m))); end
    local ti = cur_tab(wn);
    if (ti == nil) then return; end
    local tab = cfg.tabs[ti];
    local dir = log_dir();
    if (dir == nil) then tell('Not logged in: nothing saved.'); return; end
    pcall(ashita.fs.create_directory, dir);
    local tname = (tostring(tab.name or ('Tab ' .. ti)):gsub('[^%w%- ]+', ''):gsub('^%s+', ''):gsub('%s+$', ''));
    if (tname == '') then tname = 'Tab ' .. ti; end
    local from = math.max(first, (saved_upto[ti] or 0) + 1);
    local out, day = { }, nil;
    local files, n = { }, 0;
    for i = from, last do
        local l = lines[i];
        if (l ~= nil and in_tab(tab, l.ch)) then
            local d = os.date('%Y-%m-%d', l.t or os.time());
            if (files[d] == nil) then files[d] = { }; end
            local txt = tostring(l.plain or ''):gsub('^%s*%[%d%d?:%d%d:?%d?%d?%]%s*', ''):gsub('[%c]', ' ');
            local chn = CH[l.ch] and CH[l.ch].name or l.ch or '';
            local f = files[d];
            f[#f + 1] = ('[%s] [%s] %s'):fmt(os.date('%H:%M:%S', l.t or os.time()), chn, txt);
            n = n + 1;
        end
    end
    saved_upto[ti] = last;
    if (n == 0) then tell(('Nothing new in %s since the last save.'):fmt(tname)); return; end
    local where = nil;
    for d, f in pairs(files) do
        local path = ('%s%s %s.txt'):fmt(dir, d, tname);
        local h = io.open(path, 'a');
        if (h == nil) then tell('Could not write ' .. path); return; end
        h:write(table.concat(f, '\n'), '\n');
        h:close();
        where = path;
    end
    pcall(prune, dir);
    tell(('%d line(s) of %s saved: %s'):fmt(n, tname, where));
end
-- Reply: puts "/tell <name> " in the game's input line. Ashita has no call that opens the line, so: open now
-- (IsInputOpen 0x11, ChatInputOpenStatus.OpenedChat in Ashita.h) -> filled at once; else the sendkey plugin, when
-- loaded, presses Space (the trick FancyChat uses: /sendkey space down/up); either way the next time the line opens
-- within 10 s it is filled (SetInputText, as FancyChat and frenslist do), and "/tell <name> " is on the clipboard.
local reply_to = nil;   -- { name, til }
local function reply_tick()
    if (reply_to == nil) then return; end
    local cm = AshitaCore:GetChatManager();
    local ok, inp = pcall(cm.IsInputOpen, cm);
    if (ok and inp == 0x11) then
        pcall(cm.SetInputText, cm, '/tell ' .. reply_to.name .. ' ');
        reply_to = nil;
    elseif (os.clock() > reply_to.til) then
        reply_to = nil;
    end
end
local function reply(name)
    local cm = AshitaCore:GetChatManager();
    pcall(imgui.SetClipboardText, '/tell ' .. name .. ' ');
    reply_to = { name = name, til = os.clock() + 10 };
    local ok, inp = pcall(cm.IsInputOpen, cm);
    if (ok and inp == 0x11) then reply_tick(); return; end
    local okp, has = pcall(function () return AshitaCore:GetPluginManager():IsLoaded('sendkey'); end);
    if (okp and has) then
        cm:QueueCommand(-1, '/sendkey space down');
        cm:QueueCommand(-1, '/sendkey space up');
    else
        print(chat.header('meebChat'):append(chat.message(('Open the chat line: /tell %s goes in (also copied).'):fmt(name))));
    end
end
M.reply_tick = reply_tick;
-- Links in a line: http:// or https:// (www. gets https://), trailing punctuation left off. Opened only from the
-- menu, with Ashita's ashita.misc.open_url (ShellExecute 'open': the default browser; Ashita annotations misc.lua).
local function links_in(text)
    local out, seen = { }, { };
    text = tostring(text or '');
    local function add(u)
        u = u:gsub('[%.,;:!%?%)%]\'"]+$', '');
        if (not u:lower():match('^https?://')) then u = 'https://' .. u; end
        if (#u > 10 and not seen[u] and #out < 3) then seen[u] = true; out[#out + 1] = u; end
    end
    for u in text:gmatch('[Hh][Tt][Tt][Pp][Ss]?://[%w%-%._~:/%?#@!%$&\'%(%)%*%+,;=%%]+') do add(u); end
    for pre, u in text:gmatch('(%S?)([Ww][Ww][Ww]%.[%w%-]+%.[%w%-%._~:/%?#@!%$&\'%(%)%*%+,;=%%]+)') do
        if (pre ~= '/') then add(u); end
    end
    return out;
end
M.links_in = links_in;

local function chat_menu(wn, big)
    local ws = WIN[wn];
    local pid = '##gc_menu' .. wn;
    if (not snap.all and imgui.IsMouseClicked(1) and imgui.IsWindowHovered()) then
        ws.menu_line, ws.menu_vis = ws.menu_hit, ws.vis;
        imgui.OpenPopup(pid);
    end
    if (not imgui.BeginPopup(pid)) then return; end
    if (imgui.MenuItem(big and 'Back to its size' or 'Expand log')) then ws.big = not big; end
    if (ws.menu_line ~= nil and imgui.MenuItem('Copy line')) then pcall(imgui.SetClipboardText, ws.menu_line.plain or ''); end
    if (ws.menu_line ~= nil and ws.menu_line.from ~= nil and imgui.MenuItem('Reply to ' .. ws.menu_line.from)) then
        reply(ws.menu_line.from);
    end
    if (ws.menu_line ~= nil) then
        ws.menu_links = ws.menu_links or { };
        if (ws.menu_links.l ~= ws.menu_line) then ws.menu_links = { l = ws.menu_line, u = links_in(ws.menu_line.plain) }; end
        for _, u in ipairs(ws.menu_links.u) do
            local shown = (#u > 48) and (u:sub(1, 45) .. '...') or u;
            if (imgui.MenuItem('Open ' .. shown .. '##' .. u)) then pcall(ashita.misc.open_url, u); end
        end
    end
    if (imgui.MenuItem('Copy what\'s shown')) then
        local t, v = { }, ws.menu_vis or { };
        for k = #v, 1, -1 do t[#t + 1] = v[k].plain or ''; end   -- oldest first, as on screen
        pcall(imgui.SetClipboardText, table.concat(t, '\n'));
    end
    if (ws.find == nil) then if (imgui.MenuItem('Find in this log')) then M.find_open(wn); end
    elseif (imgui.MenuItem('Stop finding')) then M.find_x = true; end
    if (ws.scroll > 0 and imgui.MenuItem('Jump to newest')) then ws.scroll = 0; end
    if (imgui.MenuItem('Save this tab\'s log')) then save_tab(wn); end
    if (cfg.log_on == true and imgui.MenuItem('Open my chat logs')) then M.file.open_dir(); end
    imgui.Separator();
    if (imgui.MenuItem((cfg.alert_name == true) and 'Stop lighting up my name' or 'Light up lines with my name')) then
        cfg.alert_name = cfg.alert_name ~= true;
        M.alert_all();
        pcall(settings.save, 'goomchat');
    end
    if (imgui.MenuItem('Light up other words...') and M.on_open) then
        local g = package.loaded['modules/gui'];
        if (type(g) == 'table') then g.gc_page, g.page = 2, nil; end   -- Settings > meebChat > Tabs, Word alerts
        M.on_open();
    end
    M.snd_menu('Sound for tells', 'tell_snd', 'tell_wav');
    M.snd_menu('Sound for word alerts', 'alert_snd', 'alert_wav');
    if (imgui.MenuItem('meebChat settings') and M.on_open) then M.on_open(); end
    imgui.EndPopup();
end

-- The game's auto-translate list ('fep     ', the dev's probe 12-15: opens over the chat's bottom left while typing).
-- ImGui draws over the game, so while it is open the window's panel and lines stop above it (the newest lines move
-- up) and the list shows clear. fep_r = { l, t, r, b } in screen pixels, or nil.
local FEP = { ['fep     '] = true };
local fep_box, fep_r = {}, nil;
-- fep_want: where M.fep_move put the list's left edge last frame; fep_nomove: the game put it back (dev 12-18 on Dev
-- 1680 in Limbus: the list stayed under meebChat with no frame: each frame it was moved, fep_r dropped, and the game
-- set it back). Then it stays where the game puts it, framed, and meebChat's lines stop above it. Reset when it closes.
local fep_want, fep_nomove = nil, false;
local function read_fep(open)
    fep_r = nil;
    -- read whether or not the input line reads open: with the list up, focus is on the list and IsInputOpen can read
    -- 0 (dev 12-18 probe: [fep] open at 0.01,0.84 to 0.06,0.96 under meebChat, no frame, not moved). The window
    -- only exists while it is up, so reading it always costs one walk of the game's window list.
    local _ = open;
    local ok, U = pcall(require, 'modules/ui');
    if (not ok or U.game_windows == nil) then return; end
    local okn, n = pcall(U.game_windows, FEP, fep_box);
    if (not okn or n == nil or n < 1) then fep_want, fep_nomove = nil, false; return; end
    local d = imgui.GetIO().DisplaySize;
    fep_r = { fep_box[2] * d.x, fep_box[3] * d.y, fep_box[4] * d.x, fep_box[5] * d.y };
    if (fep_want ~= nil) then
        if (math.abs(fep_r[1] - fep_want) > theme.px(8)) then fep_nomove = true; end
        fep_want = nil;
    end
end
-- a frame round the list while it is open (dev 12-15). On the foreground list (12-16: the background one didn't show),
-- light and 1.5 px so it reads over any chat panel; the margin keeps it off the list's own text
local function fep_frame()
    local f = fep_r;
    if (f == nil) then return; end
    local dl = imgui.GetForegroundDrawList();
    if (dl == nil) then return; end
    local col = theme.u32(201, 209, 216, 230);
    local bw = theme.px(1.5);
    local m = theme.px(3);
    V1[1], V1[2], V2[1], V2[2] = f[1] - m, f[2] - m, f[3] + m, f[4] + m;
    DL.AddRect(dl, V1, V2, col, 4, 0, bw);
end
-- where this window's panel and lines end while the list covers part of it (nil: not covered)
local function fep_cut(wx, wy, ww, wh)
    local f = fep_r or M.ASK.r;   -- (or an NPC's number / password box)
    if (f == nil or f[3] <= wx or f[1] >= wx + ww or f[4] <= wy or f[2] >= wy + wh) then return nil; end
    return math.max(wy, f[2] - theme.px(4));
end

-- The list over a meebChat window goes beside it instead (dev 12-17: meebChat "shouldnt part like the red sea around
-- it"): moved right of the chat windows it covers with the game's own move (U.game_window_move), level with where it
-- was. Uses last frame's window rects (WIN[wn].r). If it can't move (or would leave the screen) the cut stays.
function M.fep_move()
    local f = fep_r;
    if (f == nil or fep_nomove) then return; end
    local right = nil;
    for wn = 1, #WIN do
        local r = WIN[wn].r;
        if (r ~= nil and f[3] > r[1] and f[1] < r[3] and f[4] > r[2] and f[2] < r[4]) then right = math.max(right or 0, r[3]); end
    end
    if (right == nil) then return; end
    local d = imgui.GetIO().DisplaySize;
    local to = right + theme.px(10);
    if (to + (f[3] - f[1]) > d.x) then return; end
    local ok, U = pcall(require, 'modules/ui');
    if (not ok or U.game_window_move == nil) then return; end
    local okw, win = pcall(U.game_window_addr, 'fep     ');
    if (not okw or win == nil) then return; end
    local okp, x, y = pcall(U.game_window_pos, win);
    local okr, rw = pcall(U.game_ref);
    if (not okp or x == nil or not okr or rw == nil) then return; end
    local dx = math.floor((to - f[1]) / d.x * rw + 0.5);
    if (dx <= 0) then return; end
    local okm, did = pcall(U.game_window_move, win, x + dx, y);
    if (okm and did) then fep_r, fep_want = nil, to; end   -- read again next frame, where it is now
end

-- The tab row and the expand button at its right; returns the row's height. With Tabs on mouse-over (cfg.tabs_fold,
-- dev 12-17: "fold into the log ... to conserve space") it is drawn over the top lines, only while the mouse is
-- over the window, so the lines keep the whole height and don't move.
function M.top_row(dl, wx, wy, ww, pad, fs, wn, ws, big)
    local th = draw_tabs(dl, wx + pad, wy + pad, fs, wn);
    do   -- expand / back: a button at the tabs' right (an arrow up to expand, down to go back)
        local bs = fs + theme.px(8);
        local bx, by = wx + ww - pad - bs, wy + pad;
        imgui.SetCursorScreenPos({ bx, by });
        if (imgui.InvisibleButton('##gc_big' .. wn, { bs, bs }) and not snap.all) then ws.big = not ws.big; end
        local hot = imgui.IsItemHovered();
        if (hot) then imgui.SetTooltip(big and 'Back to its size (/mchat expand)' or 'Expand: see more of the log (/mchat expand). The arrow keys scroll it, Escape puts it back, at the newest line.'); end
        V1[1], V1[2], V2[1], V2[2] = bx, by, bx + bs, by + bs;
        -- (a light button with a dark arrow: easy to find on any background, dev 12-15)
        DL.AddRectFilled(dl, V1, V2, A(hot and theme.u32(255, 255, 255, 255) or theme.u32(201, 209, 216, 230)), 4);
        DL.AddRect(dl, V1, V2, A(theme.u32(16, 20, 24, 200)), 4, 0, theme.px(1));
        local cx, cy, r = bx + bs / 2, by + bs / 2, bs * 0.34;
        local col = A(theme.u32(16, 20, 24));
        if (big) then DL.AddTriangleFilled(dl, { cx - r, cy - r * 0.5 }, { cx + r, cy - r * 0.5 }, { cx, cy + r * 0.6 }, col);
        else DL.AddTriangleFilled(dl, { cx, cy - r * 0.6 }, { cx + r, cy + r * 0.5 }, { cx - r, cy + r * 0.5 }, col); end
        -- Find: a magnifier, left of it
        bx = bx - bs - theme.px(4);
        imgui.SetCursorScreenPos({ bx, by });
        if (imgui.InvisibleButton('##gc_mag' .. wn, { bs, bs }) and not snap.all) then
            if (ws.find ~= nil) then M.find_x = true; else M.find_open(wn); end
        end
        hot = imgui.IsItemHovered();
        if (hot) then imgui.SetTooltip((ws.find ~= nil) and 'Show every line again (Escape)' or 'Find: type a name or an item and see only the lines with it (/mchat find)'); end
        V1[1], V1[2], V2[1], V2[2] = bx, by, bx + bs, by + bs;
        DL.AddRectFilled(dl, V1, V2, A((ws.find ~= nil) and ACC or (hot and theme.u32(255, 255, 255, 255) or theme.u32(201, 209, 216, 230))), 4);
        DL.AddRect(dl, V1, V2, A(theme.u32(16, 20, 24, 200)), 4, 0, theme.px(1));
        V1[1], V1[2] = bx + bs * 0.43, by + bs * 0.43;
        DL.AddCircle(dl, V1, bs * 0.2, col, 16, math.max(1.5, bs * 0.08));
        V1[1], V1[2], V2[1], V2[2] = bx + bs * 0.57, by + bs * 0.57, bx + bs * 0.76, by + bs * 0.76;
        DL.AddLine(dl, V1, V2, col, math.max(2, bs * 0.12));
        -- Settings: a gear, left of that (dev 12-28); not over the tabs in a narrow window (right-click has it too)
        bx = bx - bs - theme.px(4);
        if (bx >= (ws.tabs_r or 0)) then
            imgui.SetCursorScreenPos({ bx, by });
            if (imgui.InvisibleButton('##gc_set' .. wn, { bs, bs }) and not snap.all) then M.open_settings(wn); end
            hot = imgui.IsItemHovered();
            if (hot) then imgui.SetTooltip('meebChat\'s settings (/mchat)'); end
            local bg = A(hot and theme.u32(255, 255, 255, 255) or theme.u32(201, 209, 216, 230));
            V1[1], V1[2], V2[1], V2[2] = bx, by, bx + bs, by + bs;
            DL.AddRectFilled(dl, V1, V2, bg, 4);
            DL.AddRect(dl, V1, V2, A(theme.u32(16, 20, 24, 200)), 4, 0, theme.px(1));
            cx, cy = bx + bs / 2, by + bs / 2;
            for i = 0, 3 do   -- four bars through the middle: eight teeth
                local a = i * math.pi / 4;
                local tx, ty = math.cos(a) * bs * 0.33, math.sin(a) * bs * 0.33;
                V1[1], V1[2], V2[1], V2[2] = cx - tx, cy - ty, cx + tx, cy + ty;
                DL.AddLine(dl, V1, V2, col, math.max(2, bs * 0.13));
            end
            V1[1], V1[2] = cx, cy;
            DL.AddCircleFilled(dl, V1, bs * 0.23, col, 16);
            DL.AddCircleFilled(dl, V1, bs * 0.1, bg, 12);
        end
    end
    return th;
end
-- the gear: settings on meebChat's page, Battle log for a tab with nothing but combat in it, else Window; open there
-- already: closed
function M.open_settings(wn)
    if (M.on_open == nil) then return; end
    local g = package.loaded['modules/gui'];
    if (type(g) == 'table' and not (g.open[1] and g.page == 'goomchat')) then
        local tab = cfg.tabs[cur_tab(wn) or 0];
        g.gc_page = (tab ~= nil and type(tab.ch) == 'table' and #tab.ch == 1 and tab.ch[1] == 'combat') and 3 or 1;
    end
    M.on_open();
end
function M.fold_show(wx, wy, ww, wh, wn)
    if (snap.all) then return true; end
    local mx, my = imgui.GetMousePos();
    if (mx >= wx and mx < wx + ww and my >= wy and my < wy + wh) then return true; end
    local cur = cur_tab(wn);
    for ti, tab in ipairs(cfg.tabs) do   -- an unread tell in a Tell tab of this window: the row shows it
        if (ti ~= cur and win_of(tab) == wn and in_tab(tab, 'tell') and #tab.ch == 1 and unread(ti) > 0) then return true; end
    end
    return false;
end

local function render_win(wn)
    local ws = WIN[wn];
    if (cur_tab(wn) == nil) then ws.placed = false; return; end
    local X, Y, Wd, Ht = ws.x, ws.y, ws.w, ws.h;
    -- another window expanded over this one's place: this one hides meanwhile (dev 12-15: it was pushed to the top)
    if (not ws.big) then
        for o = 1, #WIN do
            local ob = WIN[o].big_r;
            if (o ~= wn and WIN[o].big and ob ~= nil and cfg[X] < ob[3] and cfg[X] + cfg[Wd] > ob[1]
                and cfg[Y] < ob[4] and cfg[Y] + cfg[Ht] > ob[2]) then
                ws.placed = false;
                return;
            end
        end
    end
    local full_a = (tonumber(cfg.alpha) or 100) / 100;
    local alpha = full_a;
    -- idle: no new line for cfg.idle s, not scrolled back, mouse off the window's full box
    local idle = false;
    local mode = cfg.idle_mode or 'stay';
    local idle_s = tonumber(cfg.idle) or 20;
    local spent = os.clock() - last_add;
    -- (not while /meebui move is on: every window shows full size to place it, dev 12-14)
    if (mode ~= 'stay' and not snap.all and not ws.big and ws.scroll == 0 and ws.find == nil and spent > idle_s) then
        local mx, my = imgui.GetMousePos();
        idle = not (mx >= cfg[X] and mx < cfg[X] + cfg[Wd] and my >= cfg[Y] and my < cfg[Y] + cfg[Ht]);
    end
    if (idle and mode == 'hide') then
        alpha = alpha * math.max(0, 1 - (spent - idle_s) / 2);
        if (alpha <= 0.01) then
            -- hidden: AAEV docked in it keeps its spot at the window's bottom (dev 12-19: it jumped up)
            if (wn == rect_wn and cfg.dock_aaev ~= false and strip_req.h > 0 and os.clock() - strip_req.at < 0.25) then
                local pad = theme.px(8);
                strip_box[1], strip_box[2], strip_box[3], strip_box.at = cfg[X] + pad, cfg[Y] + cfg[Ht] - pad - strip_req.h,
                    cfg[Wd] - pad * 2, os.clock();
            end
            return;
        end
    end
    local pushed = CF.push('chat', (tonumber(cfg.fs) or 100) / 100);
    -- heights from a line count: chrome (padding, tabs) + rows (see layout / draw_body)
    local fs = imgui.GetFontSize();
    local chrome = theme.px(8) * 2 + fs + theme.px(8) + theme.px(6);
    local row = fs + theme.px(4);
    local maxl = math.floor(tonumber(cfg[ws.ml]) or 0);
    if (maxl <= 0) then maxl = math.floor(tonumber(cfg.max_lines) or 0); end
    if (maxl > 0) then
        local want = math.floor(chrome + row * maxl + 0.5);
        if (want ~= cfg[Ht]) then cfg[Ht] = want; ws.placed = false; pcall(settings.save, 'goomchat'); end
    end
    local small = idle and mode == 'shrink';
    if (small ~= (ws.small == true)) then ws.small = small; ws.placed = false; end
    -- expanded (as the game's log can be, dev 12-15): expand_lines tall, its bottom edge where it is; not saved
    local big = ws.big == true;
    -- (its own size while the game asks for a number or text under it: gil was once bid blind, dev 12-27)
    local big_h = math.floor(chrome + row * math.max(5, math.floor(tonumber(cfg.expand_lines) or 40)) + 0.5);
    if (big and snap.over_game(cfg[X], math.max(0, cfg[Y] + cfg[Ht] - big_h), cfg[Wd], big_h)) then big = false; end
    if (big ~= (ws.was_big == true)) then ws.was_big = big; ws.placed = false; ws.big_t = os.clock(); end
    if (not ws.placed) then
        if (big) then
            local bottom = cfg[Y] + cfg[Ht];
            local top = math.max(0, bottom - big_h);
            imgui.SetNextWindowPos({ cfg[X], top }, ImGuiCond_Always);
            imgui.SetNextWindowSize({ cfg[Wd], bottom - top }, ImGuiCond_Always);
        elseif (small) then
            -- bottom edge stays put, as the game's log does
            local hs = math.min(cfg[Ht], math.floor(chrome + row * math.max(1, math.floor(tonumber(cfg.min_lines) or 3)) + 0.5));
            imgui.SetNextWindowPos({ cfg[X], cfg[Y] + cfg[Ht] - hs }, ImGuiCond_Always);
            imgui.SetNextWindowSize({ cfg[Wd], hs }, ImGuiCond_Always);
        else
            imgui.SetNextWindowPos({ cfg[X], cfg[Y] }, ImGuiCond_Always);
            imgui.SetNextWindowSize({ cfg[Wd], cfg[Ht] }, ImGuiCond_Always);
        end
        ws.placed = true;
    end
    SMIN[1], SMIN[2] = theme.px(220), theme.px(40);
    imgui.SetNextWindowSizeConstraints(SMIN, SMAX);
    snap.RANGE[ws.id] = 28;   -- chat panels snap to each other from twice as far as other windows (dev 12-15)
    snap.pre(ws.id, true);
    local flags = FLAGS;
    if (snap.held() or small or big) then flags = bit.bor(flags, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoResize); end
    -- (SetKeyboardFocusHere goes through ImGui's nav, off with NoNav: modules/cmdmenu.lua's Find)
    if (ws.find ~= nil and ws.find.focus ~= nil) then flags = bit.band(flags, bit.bnot(ImGuiWindowFlags_NoNav)); end
    GA = alpha;
    if (imgui.Begin(ws.name, { true }, flags)) then
        if (hilite.want('goomchat')) then hilite.add_window(); end
        snap.post(ws.id, true);
        local wx, wy = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        ws.big_r = big and { wx, wy, wx + ww, wy + wh } or nil;
        ws.rt = ws.rt or {};
        ws.rt[1], ws.rt[2], ws.rt[3], ws.rt[4] = wx, wy, wx + ww, wy + wh;
        ws.r, ws.drawn_t = ws.rt, os.clock();   -- (M.fep_move, M.big_win)
        -- Move windows on: a drag from anywhere in it (tabs and lines too) moves it with snapping, but not from its
        -- edges, which still resize it (dev 12-15: hard to snap chat panels together)
        if (imgui.IsMouseClicked(0)) then ws.press_w, ws.press_h = cfg[Wd], cfg[Ht]; end   -- (resized: size changed since)
        if (snap.all) then
            local mx, my = imgui.GetMousePos();
            local e = theme.px(10);
            if (mx > wx + e and mx < wx + ww - e and my > wy + e and my < wy + wh - e) then snap.grab(ws.id); end
        end
        local dl = imgui.GetWindowDrawList();
        if (log_focus and wn == log_focus_wn) then   -- numpad +: the log has the keys
            V1[1], V1[2], V2[1], V2[2] = wx + 1, wy + 1, wx + ww - 1, wy + wh - 1;
            DL.AddRect(dl, V1, V2, theme.u32(240, 210, 120, 230), 4, 0, theme.px(1.5));
        end
        local cut = fep_cut(wx, wy, ww, wh);   -- the auto-translate list open over it: stop above the list
        local pb = cut or (wy + wh);
        if (pb - wy > theme.px(12)) then
            if (cfg.look_own) then plate(dl, wx, wy, wx + ww, pb, alpha);
            else theme.plate(dl, wx, wy, wx + ww, pb, theme.u32(32, 34, 36, 220), 'goomchat', alpha); end
        end
        if (cfg.mascot) then mascot(dl, wx, wy, wx + ww, wy + wh, alpha); end
        local pad = theme.px(8);
        local fold = (cfg.tabs_fold ~= false);
        local th = fold and -theme.px(6) or M.top_row(dl, wx, wy, ww, pad, fs, wn, ws, big);
        -- typing: the bar sits inside this window's bottom (as the game's input line sits in its log), the lines above it
        local bar_h = 0;
        if (wn == rect_wn and cfg.dock_aaev ~= false and strip_req.h > 0 and os.clock() - strip_req.at < 0.25) then
            -- AAEV's strip at the very bottom, inside the frame
            bar_h = strip_req.h;
            strip_box[1], strip_box[2], strip_box[3], strip_box.at = wx + pad, wy + wh - pad - bar_h, ww - pad * 2, os.clock();
            bar_h = bar_h + theme.px(4);
        end
        if (typing and wn == input_wn()) then
            local bh = fs + theme.px(6) * 2;
            local by = wy + wh - pad - bar_h - bh;
            -- an NPC's box over this window: the bar goes above it, and the lines above the bar
            if (cut ~= nil and M.ASK.on) then
                by = math.min(by, cut - theme.px(4) - bh);
                cut = math.max(wy, by);
            end
            bar_box[1], bar_box[2], bar_box[3], bar_box[4] = wx + pad, by, ww - pad * 2, bh;
            bar_box.at = os.clock();
            bar_h = bar_h + bh + theme.px(4);
        end
        local find_h, find_y = imgui.GetFrameHeight(), nil;
        if (ws.find ~= nil) then   -- the Find box under the lines, above the typing bar
            find_y = wy + wh - pad - bar_h - find_h;
            if (cut ~= nil) then find_y = math.min(find_y, cut - theme.px(4) - find_h); cut = math.max(wy, find_y); end
            bar_h = bar_h + find_h + theme.px(4);
        end
        local body_y = wy + pad + th + theme.px(6);
        local body_h = wh - pad * 2 - th - theme.px(6) - bar_h;
        if (cut ~= nil) then body_h = math.min(body_h, cut - theme.px(4) - body_y); end
        local ok, err = true, nil;
        if (body_h > 0) then ok, err = pcall(draw_body, dl, wx + pad, body_y, ww - pad * 2, body_h, fs, wn); end
        if (ok and find_y ~= nil and ws.find ~= nil) then
            ok, err = pcall(M.find_bar, ws, cfg.tabs[cur_tab(wn)], wx + pad, find_y, ww - pad * 2, find_h);
        end
        if (not ok) then imgui.End(); CF.pop(pushed); error(err, 0); end
        if (fold and M.fold_show(wx, wy, ww, wh, wn)) then   -- the tab row over the top lines
            local sh = fs + theme.px(8);
            V1[1], V1[2], V2[1], V2[2] = wx + pad - theme.px(3), wy + pad - theme.px(3), wx + ww - pad + theme.px(3), wy + pad + sh + theme.px(3);
            -- solid, not scaled by the window's see-through (dev 12-18: lines showed through the tab row)
            DL.AddRectFilled(dl, V1, V2, theme.u32(16, 18, 20, 255), 4);
            M.top_row(dl, wx, wy, ww, pad, fs, wn, ws, big);
        end
        pcall(chat_menu, wn, big);
        local nx, ny, nw, nh = math.floor(wx + 0.5), math.floor(wy + 0.5), math.floor(ww + 0.5), math.floor(wh + 0.5);
        if (maxl > 0) then   -- height comes from the line count: a dragged height snaps back
            if (not small and not big and math.abs(nh - cfg[Ht]) > 1) then ws.placed = false; end
            nh = cfg[Ht];
        end
        if (not small and not big and not snap.lowered(ws.id) and (nx ~= cfg[X] or ny ~= cfg[Y] or nw ~= cfg[Wd] or nh ~= cfg[Ht])) then
            cfg[X], cfg[Y], cfg[Wd], cfg[Ht] = nx, ny, nw, nh;
            M.dirty = true;
        end
        if (M.dirty and imgui.IsMouseReleased(0)) then
            M.dirty = false;
            -- let go after a resize: right / bottom edge onto a nearby edge, flush (not while dragged: snap does that)
            if (not snap.dragging(ws.id) and not small and (ws.press_w ~= cfg[Wd] or ws.press_h ~= cfg[Ht])) then
                local sw, sh = snap.snap_size(ws.id, cfg[X], cfg[Y], cfg[Wd], cfg[Ht]);
                sw, sh = math.floor(sw + 0.5), (maxl > 0) and cfg[Ht] or math.floor(sh + 0.5);
                if (sw ~= cfg[Wd] or sh ~= cfg[Ht]) then cfg[Wd], cfg[Ht], ws.placed = sw, sh, false; end
                -- Same width (dev 12-17: "cant figure out how to make these windows same size"): the others follow
                if (cfg.same_w ~= false and ws.press_w ~= cfg[Wd]) then M.same_width(wn); end
            end
            pcall(settings.save, 'goomchat');
        end
    end
    imgui.End();
    CF.pop(pushed);
end

----------------------------------------------------------------------------------------------------
-- the typing bar: a mirror of the game's input line, under (or over) the lowest window. The game still takes
-- the keys and sends the line; this only shows it. Shown while IsInputOpen is not 0 (typing reads 0x11).
-- The display buffer (what the game draws) marks an auto-translate phrase 7F 66 .. 7F 66 while previewing and
-- 7F 69 .. 7F 64 once in; a region holding 81 79 (the category browser's bracket) is menu, not text. The raw buffer
-- holds the typed bytes (phrases as FD tokens) and the caret is a raw byte index, so the caret's x is the width
-- of the raw prefix drawn the same way.
----------------------------------------------------------------------------------------------------
local function say(s) print(chat.header('meebChat'):append(chat.message(s))); end
local CMD_CH = {
    ['/p'] = 'party', ['/party'] = 'party', ['/l'] = 'ls1', ['/linkshell'] = 'ls1', ['/l2'] = 'ls2',
    ['/linkshell2'] = 'ls2', ['/t'] = 'tell', ['/tell'] = 'tell', ['/r'] = 'tell', ['/s'] = 'say', ['/say'] = 'say',
    ['/sh'] = 'shout', ['/shout'] = 'shout', ['/y'] = 'shout', ['/yell'] = 'shout', ['/u'] = 'unity',
    ['/unity'] = 'unity', ['/em'] = 'emote', ['/emote'] = 'emote',
};
local function at_region(inner) return inner:find('\129\121', 1, true) and '' or ('\239\39' .. inner .. '\239\40'); end
-- Each phrase (FD .. FD, 6 bytes as the game writes them) parsed on its own and the typed text around it kept as is:
-- parsed whole, the line came back cut after the phrase, so letters typed after one never showed on the bar (dev 12-18;
-- the game's own line had them)
local function at_parse(cm, s)
    if (not s:find('\253', 1, true)) then return s; end
    local out, i = { }, 1;
    while (i <= #s) do
        local a = s:find('\253', i, true);
        if (a == nil) then out[#out + 1] = s:sub(i); break; end
        out[#out + 1] = s:sub(i, a - 1);
        local b = (s:byte(a + 5) == 253) and (a + 5) or s:find('\253', a + 1, true);
        if (b == nil) then break; end   -- a phrase still being written: nothing to show for it yet
        local ok, r = pcall(cm.ParseAutoTranslate, cm, s:sub(a, b), true);
        out[#out + 1] = (ok and type(r) == 'string' and r ~= '') and r or '{?}';
        i = b + 1;
    end
    return table.concat(out);
end
local function pieces_w(p)
    local w = 0;
    local fs = imgui.GetFontSize();
    for k = 1, #p, 2 do local v = jp(p[k]); w = w + (v and jw(p[k], fs, v) or tw(p[k])); end
    return w;
end
local in_dbg, in_last = false, nil;
local in_raw, in_raw_at, in_disp, in_disp_at = nil, 0, nil, 0;   -- input_bar: when each buffer last changed   -- /mchat indebug: print the input buffers as bytes when they change
local function hex(b) return ((b or ''):sub(1, 40):gsub('.', function (c) return ('%02X '):format(c:byte()); end)); end
local function input_bar(cm, fs)
    local ok, open = pcall(cm.IsInputOpen, cm);
    if (not ok or open == nil or open == 0) then return; end   -- any open state: the game's own line is hidden meanwhile
    if (not typing) then return; end   -- a game menu's text box (the macro editor): not chat (render's typing)
    local okr, raw = pcall(cm.GetInputTextRaw, cm);
    raw = (okr and type(raw) == 'string') and raw or '';
    local okd, disp = pcall(cm.GetInputTextDisplay, cm);
    local s;
    -- the raw buffer is what was typed; the display one only while an auto-translate phrase is being picked (7F 66),
    -- which the raw buffer doesn't hold yet
    -- The display buffer keeps its 7F 66 phrase markers after the phrase is picked, and then holds only the phrase,
    -- not the letters typed after it (dev's /mchat indebug 12-18: raw FD 02 02 02 05 FD + 'dsdasd...', display
    -- 7F FF 7F 66 'Do you have it?' 7F 66 7F 66 7F 64 7F FF). So once the raw buffer holds a phrase (FD), it wins.
    -- Backspace on a picked phrase turns it back into letters in the raw buffer (FD 02 02 14 19 FD -> 'Balga's Dai')
    -- while the display buffer keeps the old phrase (dev's indebug 12-20), so the display buffer counts only while it
    -- changed at or after the raw one did (picking a phrase changes it; typing and deleting don't)
    if (disp ~= in_disp) then in_disp, in_disp_at = disp, os.clock(); end
    if (raw ~= in_raw) then in_raw, in_raw_at = raw, os.clock(); end
    local preview = okd and type(disp) == 'string' and disp:find('\127f', 1, true) and not raw:find('\253', 1, true)
        and in_disp_at >= in_raw_at;
    if (preview) then
        s = disp:gsub('\127f(.-)\127f', at_region):gsub('\127i(.-)\127d', at_region);
    else
        s = at_parse(cm, raw);
    end
    local okc0, caret0 = pcall(cm.GetInputTextRawCaretPosition, cm);
    if (in_dbg) then
        local key = raw .. '|' .. tostring(okd and disp or 'ERR') .. '|' .. tostring(caret0) .. '|' .. tostring(open);
        if (key ~= in_last) then
            in_last = key;
            say(('raw[%d]: %s'):format(#raw, hex(raw)));
            say(('display[%s]: %s'):format(okd and type(disp) == 'string' and tostring(#disp) or ('err ' .. tostring(disp)),
                (okd and type(disp) == 'string') and hex(disp) or ''));
            say(('caret: %s %s  open: 0x%02X'):format(tostring(okc0), tostring(caret0), tonumber(open) or 0));
        end
    end
    local cmd = raw:match('^%s*(/%a+%d?)');
    local ch = (cmd ~= nil) and CMD_CH[cmd:lower()] or nil;
    local label = (ch ~= nil) and CH[ch].name or nil;
    local guess = false;
    if (cmd == nil and def_kind ~= nil) then ch, label = KIND[def_kind][1], KIND[def_kind][2]; end
    -- nothing picked or sent yet this session: Say, the game's mode at every login (dev 12-19: "logout and back in
    -- would give you /s back"); the Chat menu's pick or a plain line sent changes it
    if (cmd == nil and def_kind == nil) then ch, label = 'say', 'Say'; end
    if (M.ASK.on) then ch, label, guess = 'npc', 'Answer', false; end   -- an NPC's number or password, not chat
    local base = u32(CH[ch or 'say'].text);
    local p, plain = pieces(s, base);
    if (plain == '' and raw ~= '') then p = pieces(at_parse(cm, raw), base); end   -- display buffer gave no text
    -- inside the anchor window's bottom, where render_win left room this frame
    if (os.clock() - (bar_box.at or 0) > 0.25) then return; end
    local pad = theme.px(6);
    local x0, by, w0, bh = bar_box[1], bar_box[2], bar_box[3], bar_box[4];
    local dl = imgui.GetForegroundDrawList();
    if (not snap.behind(dl, x0 - 2, by - 2, x0 + w0 + 2, by + bh + 2)) then return; end   -- (not over the settings)
    theme.plate(dl, x0, by, x0 + w0, by + bh, theme.u32(32, 34, 36, 235), 'goomchat', (tonumber(cfg.alpha) or 100) / 100);
    local tx, inner = x0 + pad, w0 - pad * 2;
    -- the channel the line goes to, as the game's input line shows it: the typed /command's, else the chat mode
    if (label ~= nil and CH[ch] ~= nil) then
        local c = CH[ch];
        local mw = tw(label) + theme.px(10);
        local chip = (guess and label == 'Chat ?') and theme.u32(150, 152, 156, 210) or u32(c.chip, guess and 140 or 210);
        DL.AddRectFilled(dl, { tx, by + pad - theme.px(1) }, { tx + mw, by + pad + fs + theme.px(1) }, chip, theme.px(3));
        DL.AddText(dl, { tx + theme.px(5), by + pad }, theme.u32(20, 22, 24, 255), label);
        tx, inner = tx + mw + theme.px(6), inner - mw - theme.px(6);
    end
    -- caret: the raw prefix's width; at the end while a phrase is being previewed
    local cx = pieces_w(p);
    local okc, caret = pcall(cm.GetInputTextRawCaretPosition, cm);
    if (okc and type(caret) == 'number' and not preview) then
        cx = pieces_w((pieces(at_parse(cm, raw:sub(1, caret)), base)));
    end
    local shift = math.max(0, cx - inner + theme.px(4));   -- long lines scroll so the caret stays in view
    local clip = (DL.PushClipRect and DL.PopClipRect) and true or false;
    if (clip) then DL.PushClipRect(dl, { tx, by }, { tx + inner, by + bh }, true); end
    local x = tx - shift;
    for k = 1, #p, 2 do
        local v = jp(p[k]);
        if (v) then
            DL.AddText(dl, alt_font(v), fs, { x, by + pad + alt_drop(v, fs) }, p[k + 1], p[k]);
            x = x + jw(p[k], fs, v);
        else
            DL.AddText(dl, { x, by + pad }, p[k + 1], p[k]);
            x = x + tw(p[k]);
        end
    end
    if (os.clock() % 1 < 0.55) then
        DL.AddRectFilled(dl, { tx - shift + cx, by + pad }, { tx - shift + cx + theme.px(2), by + pad + fs }, base, 0);
    end
    if (clip) then DL.PopClipRect(dl); end
    snap.behind_end(dl);
end

-- /mchat probe: for 60 s, print each game window that opens, once per id, with its box (fractions of the screen),
-- to find the
-- names of the game's input line, full log, menus.
local probe_until, probe_seen = 0, nil;
local probe_box = { };
local function probe_tick()
    if (probe_seen == nil) then return; end
    local okU, U = pcall(require, 'modules/ui');
    if (not okU or U.game_window_ids == nil) then probe_seen = nil; return; end
    -- what is typed in, and which window has the keys (an NPC's number box: dev 12-24)
    local cm = AshitaCore:GetChatManager();
    local oki, inp = pcall(cm.IsInputOpen, cm);
    local okt, raw = pcall(cm.GetInputTextRaw, cm);
    local okf, foc = pcall(U.focus_id);
    local st = ('probe: input 0x%02X, keys on [%s], event %s, typed [%s]'):format(oki and tonumber(inp) or 0,
        okf and tostring(foc) or '?', M.ASK.event() and 'yes' or 'no', (oki and inp ~= 0 and inp ~= 0x11 and okt) and tostring(raw) or '');
    if (st ~= M.ASK.said) then M.ASK.said = st; say(st); end
    local now = { };
    pcall(U.game_window_ids, now);
    for id in pairs(now) do
        if (not probe_seen[id]) then
            probe_seen[id] = true;
            local n = select(2, pcall(U.game_windows, { [id] = true }, probe_box)) or 0;
            if (type(n) == 'number' and n > 0) then
                say(('probe: opened [%s] at %.2f,%.2f to %.2f,%.2f'):format(id, probe_box[2], probe_box[3], probe_box[4], probe_box[5]));
            else
                say(('probe: opened [%s]'):format(id));
            end
        end
    end
    if (os.clock() > probe_until) then probe_seen = nil; say('probe: done.'); end
end

-- /mchat modeprobe: for 2 min, each time the game's input line has been open 0.3 s, its window ('inline  ') is read:
-- every element's kind and texts (as modules/mirrorwin.lua's dump: list item text at +0x40, else +0x44,
-- genoxd/ffxi_hide_ui hideui.cpp read_elements), and the bytes of the window object (0x000-0x1FF) that changed since
-- the last open. The game shows the chosen chat mode on its input line (dev 12-17); this finds where it keeps it.
local mp = { till = 0, open_at = nil, done = false, last = nil, texts = nil };
local function mp_ptr(p) return p ~= nil and p >= 0x10000 and p < 0x7FFF0000; end
local function mp_text(p)
    if (not mp_ptr(p)) then return nil; end
    local t, i = {}, 0;
    while (i < 64) do
        local c = ashita.memory.read_uint8(p + i);
        if (c == nil or c == 0) then break; end
        if (c == 0x1E or c == 0x1F or c == 0x7F) then t[#t + 1] = ('{%02X%02X}'):format(c, ashita.memory.read_uint8(p + i + 1) or 0); i = i + 2;
        elseif (c >= 0x20 and c < 0x7F) then t[#t + 1] = string.char(c); i = i + 1;
        else t[#t + 1] = ('{%02X}'):format(c); i = i + 1; end
    end
    return table.concat(t);
end
local function mp_read()
    local U = require('modules/ui');
    local win = U.game_window_addr('inline  ');
    if (win == nil) then say('modeprobe: the input line\'s window (inline) is not in the game\'s list'); return; end
    local rd8, rd16, rd32 = ashita.memory.read_uint8, ashita.memory.read_int16, ashita.memory.read_uint32;
    local snap = {};
    for o = 0, 0x1FF do snap[o] = rd8(win + o) or 0; end
    local parts, node, seen = {}, rd32(win + 0x14), 0;
    while (mp_ptr(node) and seen < 64) do
        seen = seen + 1;
        local ob = rd32(node + 0x10);
        if (rd8(node + 0x14) == 0 and mp_ptr(ob)) then
            local t1, t2 = mp_text(rd32(ob + 0x40)), mp_text(rd32(ob + 0x44));
            parts[#parts + 1] = ('k%d st%08X "%s" "%s"'):format(rd16(ob), rd32(ob + 0x10), tostring(t1), tostring(t2));
        end
        local nxt = rd32(node);
        if (nxt == node) then break; end
        node = nxt;
    end
    local texts = table.concat(parts, ' | ');
    if (texts ~= mp.texts) then say('modeprobe: elements: ' .. ((texts ~= '') and texts or '(none)')); mp.texts = texts; end
    if (mp.last ~= nil) then
        local ch = {};
        for o = 0, 0x1FF do
            if (snap[o] ~= mp.last[o] and #ch < 24) then ch[#ch + 1] = ('+%03X %02X>%02X'):format(o, mp.last[o], snap[o]); end
        end
        say('modeprobe: window bytes changed since last open: ' .. ((#ch > 0) and table.concat(ch, ' ') or 'none'));
    else
        local h = {};
        for o = 0x60, 0x7F do h[#h + 1] = ('%02X'):format(snap[o]); end
        say(('modeprobe: window %08X read (+60: %s). Close, change the chat mode, open again.'):format(win, table.concat(h, ' ')));
    end
    mp.last = snap;
end
local function mp_tick()
    if (os.clock() > mp.till) then
        if (mp.till > 0) then mp.till = 0; say('modeprobe: done.'); end
        return;
    end
    local cm = AshitaCore:GetChatManager();
    local okc, isopen = pcall(cm.IsInputOpen, cm);
    local open = okc and isopen == 0x11;   -- the chat line (Ashita.h ChatInputOpenStatus.OpenedChat)
    if (not open) then mp.open_at, mp.done = nil, false; return; end
    if (mp.open_at == nil) then mp.open_at = os.clock(); end
    if (not mp.done and os.clock() - mp.open_at > 0.3) then
        mp.done = true;
        local ok, e = pcall(mp_read);
        if (not ok) then say('modeprobe: ' .. tostring(e)); end
    end
end

-- /mchat hidewin <id>: hide (again: show) one game window by id, to test what an id is. Not saved.
local test_hide = { };
local function test_hide_tick()
    if (next(test_hide) == nil) then return; end
    local okU, U = pcall(require, 'modules/ui');
    if (okU and U.game_windows_vis ~= nil) then pcall(U.game_windows_vis, test_hide, 0); end
end

-- The game's log only goes without a line, and stays hidden, while meebChat's own window is really being drawn (dev
-- 12-27: it must never get stuck). A frame that fails gives the game its log back at once; meebChat tries again 3 s later,
-- and after the third failure it stops until MeebUI is reloaded (meebui.lua's guard says so), the game's log staying.
-- Nothing drawn for 10 s for any other reason: lines go to the game's log too.
function M.showing() return M.down_till == nil and M.drawn_at ~= nil and os.clock() - M.drawn_at < 10; end
function M.render()
    pcall(M.file.tick);
    if (M.file.notice ~= nil) then local n = M.file.notice; M.file.notice = nil; print(chat.header('meebChat'):append(chat.error(n))); end
    local now = os.clock();
    if (M.down_till ~= nil) then
        if (now < M.down_till) then return; end
        M.down_till = nil;
        for _, l in pairs(lines) do l.key = nil; end   -- (laid out again)
    end
    local ok, err = xpcall(M.render_all, function (x) return debug.traceback(tostring(x), 1); end);
    if (ok) then M.drawn_at = now; return; end
    if (now - (M.fail_at or now) > 600) then M.fails = 0; end
    M.fails, M.fail_at = (M.fails or 0) + 1, now;
    log_window(false);
    inline_window(false);
    if (M.fails >= 3) then M.dead = true; M.stop(); error(err, 0); end
    M.down_till = now + 3;
    report.error('meebChat', err);
    if (M.fails == 1) then print(chat.header('meebChat'):append(chat.error('A draw error: the game\'s chat log is back while meebChat restarts.'))); end
end
function M.render_all()
    probe_tick();
    mp_tick();
    test_hide_tick();
    if (not on or cfg == nil) then return; end
    reply_tick();
    if (M.find_x) then   -- Escape, x, the magnifier again
        M.find_x = nil;
        for _, w in ipairs(WIN) do M.find_close(w); end
    end
    do
        local b, k = false, false;
        for _, w in ipairs(WIN) do
            if (w.big) then b = true; end
            if (w.scroll > 0 or w.kscroll ~= nil) then k = true; end
        end
        any_big, M.scrolled = b, k;
    end
    if (log_focus or want_expand or want_back or want_scroll ~= nil) then   -- numpad + then Enter / Escape (key_data above)
        if (log_focus_wn == nil or WIN[log_focus_wn] == nil) then   -- (the expanded window first, else the typing bar's)
            log_focus_wn = input_wn();
            local bw = M.big_win();
            for n, w in ipairs(WIN) do if (w == bw) then log_focus_wn = n; end end
        end
        if (want_next and log_focus_wn ~= nil) then   -- + again: the next window drawn last frame (ws.r), round
            for k = 1, #WIN - 1 do
                local n = (log_focus_wn - 1 + k) % #WIN + 1;
                if (WIN[n].r ~= nil) then log_focus_wn = n; break; end
            end
            last_add = os.clock();
        end
        local ws = log_focus_wn and WIN[log_focus_wn] or nil;
        if (ws ~= nil and want_expand) then ws.big = not ws.big; ws.kbig = ws.big or nil; last_add = os.clock(); end
        if (want_back) then   -- Escape: every expanded window back, every log at its newest line (dev 12-27)
            for _, w in ipairs(WIN) do w.big, w.scroll, w.kscroll = false, 0, nil; end
            want_scroll = nil;   -- (an arrow pressed in the same frame)
        end
        if (want_scroll ~= nil and ws ~= nil and ws.r == nil) then ws = M.big_win() or ws; end   -- (another one expanded over it)
        if (ws ~= nil and want_scroll ~= nil) then   -- (applied in the line walk, where the top is known)
            local pg = math.max(1, #(ws.vis or {}) - 1);
            ws.kscroll = (want_scroll == 'up') and pg or ((want_scroll == 'down') and -pg or want_scroll);
            last_add = os.clock();
        end
        want_expand, want_back, want_next, want_scroll = false, false, false, nil;
        if (not log_focus) then log_focus_wn = nil; end
    end
    if (not log_focus) then
        log_focus_wn, want_next = nil, false;
        -- the keys left the log any other way (a game menu, the chat line, the setting): what Enter expanded goes back
        -- too (dev 12-20: "sometimes leaves it expanded still")
        for _, w in ipairs(WIN) do if (w.kbig) then w.big, w.kbig = false, nil; end end
    end
    log_window(cfg.hide_window == true);   -- each frame while on: the game shows them again on its own
    -- the game's input line hidden for the typing bar, but not while a game menu has the keys with the line open (an
    -- NPC's number box: "Able to change up to 5. Enter 0 to cancel.", dev 12-21: nothing showed to type the amount in;
    -- the typing bar stays off then, render's typing)
    do
        local okI, inpI = pcall(function () return AshitaCore:GetChatManager():IsInputOpen(); end);
        local menu_line = okI and inpI ~= nil and inpI ~= 0 and not plus_kept();
        -- 0x20: an input that isn't the chat line (Ashita.h ChatInputOpenStatus.OpenedOther 0x21)
        local other = okI and type(inpI) == 'number' and bit.band(inpI, 0x20) ~= 0;
        M.ASK.on = M.ASK.event();
        inline_window(cfg.input_bar ~= false and not hidden and not menu_line and not other and not M.ASK.on);
    end
    STEP.tick();
    if (npc_wait ~= nil and imgui.IsMouseClicked(0)) then   -- a click goes on too
        -- on the 'Enter to continue' pill (drawn last frame): the game's text steps on as with Enter
        local mx, my = imgui.GetMousePos();
        if (STEP.at ~= nil and os.clock() - STEP.at < 0.2 and mx >= STEP.x0 and mx <= STEP.x1 and my >= STEP.y0
            and my <= STEP.y1 and os.clock() - (npc_wait_at or 0) >= 0.35) then
            pcall(STEP.run);
        end
        npc_go();
    end
    if (hidden) then return; end
    -- typing in the game's input line shows meebChat again when it has gone idle
    local cm = AshitaCore:GetChatManager();
    local ok, inp = pcall(cm.IsInputOpen, cm);   -- 0 closed (ChatInputOpenStatus)
    if (ok and inp ~= nil and inp ~= 0) then last_add = os.clock(); end
    -- (a game menu's text box takes the same input line: the macro editor's lines showed on the typing bar, a tester
    -- 12-19. The bar only while no game menu has the keys: focus none, the chat line or the log, as numpad +.)
    typing = cfg.input_bar ~= false and ok and inp ~= nil and inp ~= 0 and (plus_kept() or M.ASK.on);
    -- an NPC's box is up: chat windows over it stop above it, as for the auto-translate list (fep_cut)
    M.ASK.r = nil;
    if (M.ASK.on) then
        local al, at, ar, ab = M.ASK.rect();
        if (al ~= nil) then M.ASK.r = { al, at, ar, ab }; end
        local aw = package.loaded['modules/askwin'];
        if (aw ~= nil and aw.reads and os.clock() - aw.at < 0.25) then typing = false; end
    end
    if (rect_wn == nil or not imgui.IsMouseDown(0)) then pick_anchor(); end   -- kept while a window is dragged
    read_fep(ok and inp ~= nil and inp ~= 0);
    pcall(M.fep_move);
    pcall(fep_frame);
    for wn = 1, #WIN do WIN[wn].r = nil; render_win(wn); end
    if (cfg.input_bar ~= false) then
        local pushed = CF.push('chat', (tonumber(cfg.fs) or 100) / 100);
        local okb, err = pcall(input_bar, cm, imgui.GetFontSize());
        CF.pop(pushed);
        if (not okb) then error(err, 0); end
    end
end

----------------------------------------------------------------------------------------------------
-- /mchat
----------------------------------------------------------------------------------------------------
local SAMPLES = {
    { 'system', 'Sample: weather is now Gales.' },
    { 'ls1',    '<Pashh> anyone up for Sortie?' },
    { 'say',    'Mirelle : is this the line for Ambuscade?' },
    { 'party',  '(Kirika) pulling next, hold TP' },
    { 'tell',   'Lunasol>> can you craft me a pair of earrings later?' },
    { 'shout',  'Thrandor : LFM Omen, need BRD + COR' },
    { 'ls2',    '<Baelin> gz on the drop!' },
    { 'combat', 'Goomy uses Savage Blade. Tonberry Stalker takes 2814 points of damage.' },
};
local function command(e)
    if (e.command:sub(1, 1) == '/') then last_slash = os.clock(); end
    local args = e.command:args();
    if (#args == 0 or (args[1] ~= '/mchat' and args[1] ~= '/meebchat')) then return; end
    e.blocked = true;
    local a = (args[2] or ''):lower();
    if (a == '' or a == 'settings') then
        if (M.on_open) then M.on_open(); end
    elseif (a == 'help') then
        say('/mchat: its settings page.  on | off: meebChat itself.  show | hide: its window.  game: hide or show the game\'s log.');
        say('expand [window]: see more of the log, again: back (bind a key: /bind <key> /mchat expand).');
        say('find [words]: only the lines with those words, in the lowest window; again (or Escape): every line.');
        say('test: sample lines.  clear: empty the window.  probe: list game windows as they open.  hidewin <name>: hide one to test.  linelog: 3 min of lines with their modes to chatlines.txt.');
    elseif (a == 'indebug') then
        in_dbg, in_last = not in_dbg, nil;
        say(in_dbg and 'Input debug on: type a few letters, the buffers print as bytes. /mchat indebug again stops it.' or 'Input debug off.');
    elseif (a == 'hidewin') then
        local id = (e.command:match('^%S+%s+%S+%s+(.-)%s*$') or ''):lower();
        if (id == '') then say('/mchat hidewin <name>: hides that game window until you do it again (not saved).'); return; end
        id = (id .. '        '):sub(1, 8);
        local okU, U = pcall(require, 'modules/ui');
        if (test_hide[id]) then
            test_hide[id] = nil;
            if (okU and U.game_windows_vis ~= nil) then pcall(U.game_windows_vis, { [id] = true }, 1); end
            say(('[%s] shown again.'):format(id));
        else
            test_hide[id] = true;
            say(('[%s] hidden while it is open (/mchat hidewin %s again shows it).'):format(id, id:gsub('%s+$', '')));
        end
    elseif (a == 'linelog') then
        linelog_till = os.clock() + 180;
        say('linelog: for 3 min every chat line goes to config\\addons\\meebui\\chatlines.txt with its mode. Do what shows the doubles, then send that file.');
    elseif (a == 'modeprobe') then
        mp.till, mp.last, mp.texts, mp.open_at, mp.done = os.clock() + 120, nil, nil, nil, false;
        say('modeprobe: for 2 min. Open the input line in one chat mode, close it, change the mode the game\'s way, '
            .. 'open it again; do 2-3 modes. Each open prints what changed.');
    elseif (a == 'probe') then
        local okU, U = pcall(require, 'modules/ui');
        probe_seen = { };
        if (okU and U.game_window_ids ~= nil) then pcall(U.game_window_ids, probe_seen); end
        local ids = { };
        for id in pairs(probe_seen) do ids[#ids + 1] = '[' .. id .. ']'; end
        table.sort(ids);
        say('probe: open now ' .. table.concat(ids, ' '));
        say('probe: for 60 s each window that opens is listed once, with where it sits. Press Enter, then numpad + / Enter, then open menus.');
        probe_until = os.clock() + 60;
    elseif (a == 'on' or a == 'off') then
        if (bar_cfg ~= nil) then bar_cfg.goomchat_on = (a == 'on'); M.set_bar(bar_cfg); pcall(settings.save, 'bar'); end
        say(on and 'On.' or 'Off: the game\'s chat log has every line again.');
    elseif (not on) then
        say('meebChat is off: /mchat on (or Settings > meebChat).');
    elseif (a == 'game') then
        cfg.hide_game = not cfg.hide_game;
        pcall(settings.save, 'goomchat');
        say(cfg.hide_game and 'The game\'s chat log is kept empty.' or 'The game\'s chat log shows lines too.');
    elseif (a == 'test') then
        M.testing = true;   -- (not in the log files)
        for _, s in ipairs(SAMPLES) do pcall(M.add, s[1], s[2]); end
        M.testing = nil;
    elseif (a == 'clear') then
        lines, first, last, seen = { }, 1, 0, { };
        for _, w in ipairs(WIN) do w.scroll = 0; if (w.find ~= nil) then w.find.sig = nil; end end
    elseif (a == 'find' or a == 'search') then   -- (bindable too: again closes it)
        local n = input_wn() or 1;
        local _, text = pieces(e.command:match('^%S+%s+%S+%s+(.-)%s*$') or '', 0);
        if (WIN[n].find ~= nil and text == '') then M.find_x = true;
        else hidden = false; M.find_open(n, text); end
    elseif (a == 'expand') then   -- (bindable: /bind <key> /mchat expand)
        local n = tonumber(args[3]) or ((type(input_wn) == 'function') and input_wn()) or 1;
        local ws = WIN[n] or WIN[1];
        ws.big = not ws.big;
    elseif (a == 'show' or a == 'hide') then
        hidden = (a == 'hide');
        say(hidden and 'Window hidden (/mchat show brings it back).' or 'Window shown.');
    else
        say('Unknown: /mchat ' .. a .. '  (/mchat help lists them)');
    end
end
report.hook('command', 'goomui_goomchat_cmd', 'meebChat command', command, function () return true; end);

----------------------------------------------------------------------------------------------------
-- Settings > meebChat
----------------------------------------------------------------------------------------------------
local function save() pcall(settings.save, 'goomchat'); end
local function check(label, key, tip)
    local v = { cfg[key] == true };
    if (imgui.Checkbox(label, v)) then cfg[key] = v[1]; save(); for _, l in pairs(lines) do l.key = nil; end end
    W.hover(tip);
end
local function num(label, key, lo, hi, def, tip)
    local n = W.number(label, cfg[key], lo, hi, { int = true, def = def });
    W.hover(tip);
    if (n ~= nil) then cfg[key] = n; save(); end
end
-- a colour with its opacity (0-255 stored), one swatch: click for the picker with an opacity bar
local function rgba_pick(label, key, tip)
    local d = M.defaults[key];
    local t = (type(cfg[key]) == 'table') and cfg[key] or d;
    local v = { (t[1] or 0) / 255, (t[2] or 0) / 255, (t[3] or 0) / 255, (t[4] or 255) / 255 };
    local changed = imgui.ColorEdit4('##gc_rgba_' .. key, v, bit.bor(ImGuiColorEditFlags_NoInputs,
        ImGuiColorEditFlags_AlphaBar, ImGuiColorEditFlags_AlphaPreviewHalf));
    if (changed) then
        cfg[key] = T{ math.floor(v[1] * 255 + 0.5), math.floor(v[2] * 255 + 0.5), math.floor(v[3] * 255 + 0.5), math.floor(v[4] * 255 + 0.5) };
    end
    if (W.released(changed)) then save(); end
    imgui.SameLine();
    imgui.Text((label:gsub('##.*$', '')));
    W.hover(tip);
end
local function look_section()
    W.section('Look', 'meebChat\'s own background and frame in place of the theme\'s panel.');
    check('Own background and frame##gc_lookown', 'look_own', 'Off: the same panel as the '
        .. 'other MeebUI windows.');
    if (cfg.look_own) then
        rgba_pick('Background##gc_bg', 'bg', 'Colour and opacity (the bar under the colours in the picker).');
        imgui.SameLine(0, imgui.GetFontSize() * 2);
        local v = { cfg.fade == true };
        if (imgui.Checkbox('Fade toward the top##gc_fade', v)) then cfg.fade = v[1]; save(); end
        W.hover('The background changes to the top colour as it goes up: the same colour at 0 opacity fades it out, '
            .. 'another colour blends into it.');
        if (cfg.fade) then
            imgui.SameLine(0, imgui.GetFontSize());
            rgba_pick('Top colour##gc_top', 'top', 'Colour and opacity at the top edge.');
        end
        rgba_pick('Frame##gc_frame', 'frame', 'Colour and opacity of the frame (opacity 0: no frame).');
        num('Frame thickness##gc_fw', 'frame_w', 0, 6, 1, 'Pixels.');
        num('Corner rounding##gc_round', 'round', 0, 20, 4, 'Pixels. 0: square corners.');
    end
    check('Tabs only on mouse-over##gc_tfold', 'tabs_fold', 'Tabs and the expand button show over the top lines while the mouse is over a window (or a Tell tab has a new tell), so the lines get the whole height.');
    check('Mascot in the corner##gc_mascot', 'mascot', 'The theme\'s mascot, faint, in each window\'s bottom right corner.');
    if (cfg.mascot) then num('Mascot opacity %##gc_masa', 'mascot_a', 5, 100, 25, 'How faint it is.'); end
end
local place_buf = { };   -- Place and size: each box's text while typed
local tab_name = { };
-- one row of the 11 channel marks, each a button; has(ch) lit or not, flip(ch) on a click
local function chip_row(id, has, flip)
    local fs = imgui.GetFontSize();
    local cs = math.floor(fs * 1.35);
    local dl = imgui.GetWindowDrawList();
    for ci, c in ipairs(M.CHANNELS) do
        imgui.SameLine(0, (ci == 1) and fs or theme.px(3));
        local px, py = imgui.GetCursorScreenPos();
        local hit = imgui.InvisibleButton('##' .. id .. ci, { cs, cs });
        local hot = imgui.IsItemHovered();
        W.hover(c[2]);
        local on_ = has(c[1]);
        V1[1], V1[2], V2[1], V2[2] = px, py, px + cs, py + cs;
        if (on_) then DL.AddRectFilled(dl, V1, V2, u32(c[4]), 4);
        else DL.AddRectFilled(dl, V1, V2, theme.u32(255, 255, 255, hot and 40 or 14), 4); end
        V1[1], V1[2] = px + (cs - tw(c[3])) / 2, py + (cs - fs) / 2;
        DL.AddText(dl, V1, on_ and theme.u32(16, 20, 24) or theme.u32(110, 118, 126), c[3]);
        if (hit) then flip(c[1]); end
    end
end
M.TABS = { 'Window', 'Tabs', 'Battle log', 'Filters', 'Colours' };

-- (each tab its own function: the settings search, modules/guifind.lua, tells tabs apart by function)
-- the Window tab's rarely changed options, under More
local function page_window_more()
    W.section('Lines and windows');
    local vb = { false };
    vb[1] = cfg.dock_aaev ~= false;
    if (imgui.Checkbox('Dock AAEV at the bottom of the chat log##gc_dockaaev', vb)) then cfg.dock_aaev = vb[1]; save(); end
    W.hover('AAEV\'s chat strip sits inside the bottom of meebChat\'s lowest window, and the lines stop above it, so it '
        .. 'never covers a line or jumps between windows. Off: it sits just under that window.');
    local g = package.loaded['modules/gui'];
    if (g ~= nil and g.SH ~= nil and g.alpha == true) then   -- (also under meeb menus > More)
        g.SH.tick('bar', 'gc', 'lift_menus', 'Lift game menus above meebChat', 'A game menu or prompt in the lower half of the screen '
            .. 'that meebChat covers (NPC choices, shop prompts, spell lists...) moves up to just above meebChat, and goes back when it closes. /mui lift');
        g.SH.tick('bar', 'gc', 'menu_room', 'meeb menus make room for meebChat', 'A meeb menu that would open over meebChat, another menu, '
            .. 'your bars or the game\'s gil box is drawn at the nearest clear place instead. Where you put it stays saved. /mui room');
    end
    check('Action glyphs##gc_glyphs', 'glyphs', 'Battle log lines start with a small picture of the action: blade '
        .. 'swing, crit, miss, bow, weapon skill, nuke, spell, heal, ability, buff, debuff, resist, skillchain, burst, '
        .. 'defeat, start of a cast or enemy move, drain. Needs "Send chat to meebChat only".');
    imgui.AlignTextToFramePadding();
    imgui.Text('Channel marks');
    W.hover('Click a mark to show or hide it at the start of that channel\'s lines.');
    chip_row('gc_mk', function (ch) return cfg.chips ~= false and not cfg.marks_off[ch]; end, function (ch)
        if (cfg.chips == false) then cfg.chips = true; for _, c in ipairs(M.CHANNELS) do cfg.marks_off[c[1]] = true; end end
        cfg.marks_off[ch] = (not cfg.marks_off[ch]) or nil;
        save();
        for _, l in pairs(lines) do l.key = nil; end
    end);
    num('Max lines##gc_maxl', 'max_lines', 0, 60, 0, 'Window height in lines. 0: the height you drag it to.');
    num('Expanded lines##gc_expl', 'expand_lines', 5, 120, 40, 'Lines shown while expanded (the arrow at the tabs\' right, or /mchat expand). Its bottom edge stays put.');
    num('Opacity %##gc_alpha', 'alpha', 20, 100, 100, 'The whole window.');
    num('Lines kept##gc_keep', 'keep', 200, 5000, 1000, 'All tabs share them; the oldest go first.');
    -- typed place and size, for a window dragged somewhere it can't be grabbed back from: one row per window
    local vs = { cfg.same_w ~= false };
    if (imgui.Checkbox('Same width for every window##gc_samew', vs)) then
        cfg.same_w = vs[1];
        if (vs[1]) then M.same_width(1); end
        save();
    end
    W.hover('Drag the side of any meebChat window and the others take the same width. Ticking it makes them all as '
        .. 'wide as window 1. Each window keeps its own place and height.');
    if (imgui.TreeNode('Place and size##gc_place')) then
        local fs = imgui.GetFontSize();
        local F = { { 'X', 'x', 0, 8000 }, { 'Y', 'y', 0, 8000 }, { 'Width', 'w', 220, 4000 }, { 'Height', 'h', 40, 3000 },
            { 'Lines', 'ml', 0, 60 } };
        if (imgui.BeginTable('##gc_place_t', 7, ImGuiTableFlags_SizingFixedFit)) then
            imgui.TableNextRow();
            for _, hd in ipairs({ 'Window', 'Its tabs', 'X', 'Y', 'Width', 'Height', 'Lines' }) do
                imgui.TableNextColumn();
                imgui.TextDisabled(hd);
            end
            for wn = 1, #WIN do
                local ws = WIN[wn];
                local names = { };
                for _, tab in ipairs(cfg.tabs) do if (win_of(tab) == wn) then names[#names + 1] = tab.name; end end
                imgui.TableNextRow();
                imgui.TableNextColumn();
                imgui.AlignTextToFramePadding();
                if (#names == 0) then imgui.TextDisabled(tostring(wn)); else imgui.Text(tostring(wn)); end
                imgui.TableNextColumn();
                imgui.AlignTextToFramePadding();
                if (#names == 0) then imgui.TextDisabled('none (hidden)'); else imgui.Text(table.concat(names, ', ')); end
                for _, f in ipairs(F) do
                    imgui.TableNextColumn();
                    local key = ws[f[2]];
                    local b = place_buf[wn .. f[2]];
                    if (b == nil) then b = { '' }; place_buf[wn .. f[2]] = b; end
                    if (not b.ed) then b[1] = tostring(cfg[key] or M.defaults[key] or 0); end
                    imgui.PushItemWidth(fs * 3.6);
                    imgui.InputText('##gc_pl' .. wn .. f[2], b, 8, ImGuiInputTextFlags_AutoSelectAll or 0);
                    imgui.PopItemWidth();
                    b.ed = imgui.IsItemActive();
                    if (imgui.IsItemDeactivatedAfterEdit ~= nil and imgui.IsItemDeactivatedAfterEdit()) then
                        local n = tonumber((b[1]:match('%d+')));
                        if (n ~= nil) then
                            cfg[key] = math.max(f[3], math.min(f[4], math.floor(n)));
                            ws.placed = false;
                            save();
                        end
                    end
                    if (imgui.IsItemHovered()) then
                        imgui.SetTooltip(('%s: %d to %d. Right-click: default (%s)'):format(f[1], f[3], f[4], tostring(M.defaults[key])));
                        if (imgui.IsMouseClicked(1)) then cfg[key] = M.defaults[key]; ws.placed = false; save(); end
                    end
                end
            end
            imgui.EndTable();
        end
        if (imgui.SmallButton('Swap the places of windows 1 and 2##gc_swap')) then
            cfg.x, cfg.x2, cfg.y, cfg.y2, cfg.w, cfg.w2, cfg.h, cfg.h2 = cfg.x2, cfg.x, cfg.y2, cfg.y, cfg.w2, cfg.w, cfg.h2, cfg.h;
            WIN[1].placed, WIN[2].placed = false, false;
            save();
        end
        W.hover('Moves window 1 to where window 2 is and the other way round. Each keeps its own tabs, so the table above '
            .. 'shows which is where.');
        imgui.TextDisabled('Lines: that window\'s height in lines (0: Max lines above). Dragging the windows does the same.');
        imgui.TreePop();
    end
end
function M.page_window()
    W.section('meebChat', 'MeebUI\'s own chat window in place of the game\'s chat log. /mchat opens this page; /mchat on, off, show, '
        .. 'hide; /mchat help lists the rest.');
    W.warn('EXPERIMENTAL: off by default. Turning it on asks you to confirm once; /mchat off gives you the game\'s chat back.');
    local v = { bar_cfg ~= nil and bar_cfg.goomchat_on == true };
    if (imgui.Checkbox('Use meebChat##gc_on', v) and bar_cfg ~= nil) then
        bar_cfg.goomchat_on = v[1];
        M.set_bar(bar_cfg);
        pcall(settings.save, 'bar');
    end
    W.hover('This character. Off: every line goes back to the game\'s chat log at once.');
    if (cfg == nil) then return; end
    if (on) then
        imgui.SameLine();
        if (imgui.SmallButton('Sample lines##gc_test')) then for _, s in ipairs(SAMPLES) do M.add(s[1], s[2]); end end
    end

    W.section('Window');
    check('Send chat to meebChat only##gc_hide', 'hide_game', 'New lines go to meebChat and not to the game\'s log. '
        .. 'NPC talk still reaches the game, which needs it for its dialog box.');
    check('Hide the game\'s chat log##gc_hidewin', 'hide_window', 'Hides the game\'s chat log windows themselves, '
        .. 'old lines included, and keeps numpad + (which opens the full log) from the game. Off, or meebChat off: they show again.');
    local vb = { cfg.input_bar ~= false };
    if (imgui.Checkbox('Typing bar##gc_inbar', vb)) then cfg.input_bar = vb[1]; save(); end
    W.hover('While you type, a bar under meebChat shows the line in meebChat\'s look: the channel it goes to, '
        .. 'auto-translate braces, the cursor. The game\'s own input line is hidden meanwhile. The game still does the '
        .. 'typing and sending.');
    if (cfg.input_bar ~= false) then
        local items = { { 'auto', 'Lowest' } };
        for wn = 1, #WIN do
            local first = nil;
            for _, tab in ipairs(cfg.tabs) do if (first == nil and win_of(tab) == wn) then first = tab.name; end end
            if (first ~= nil) then items[#items + 1] = { tostring(wn), ('%d: %s'):format(wn, tostring(first)) }; end
        end
        local cur = tostring(cfg.input_win or 'auto');
        local found = false;
        for _, it in ipairs(items) do if (it[1] == cur) then found = true; end end
        local pick = W.choice_row('Typing bar in', items, found and cur or 'auto', 'gc_inwin', W.col());
        W.hover('The window the typing bar sits in (by its number and first tab; More > Place and size lists them). Lowest: the '
            .. 'one nearest the screen bottom. A window with no tab left falls back to the lowest.');
        if (pick ~= nil) then cfg.input_win = pick; save(); end
    end
    local times = { { 'off', 'Off' }, { 'short', '10:42' }, { 'long', '10:42:31' } };
    W.row_label('Time', W.col());
    for _, t in ipairs(times) do
        if (W.choice(t[2], cfg.time == t[1], 'gc_t_' .. t[1])) then
            cfg.time = t[1]; save();
            for _, l in pairs(lines) do l.key = nil; end
        end
        imgui.SameLine();
    end
    imgui.NewLine();
    local edges = { { 'off', 'Off' }, { 'shadow', 'Shadow' }, { 'outline', 'Outline' } };
    local ep = W.choice_row('Text edge', edges, cfg.text_edge or 'off', 'gc_edge', W.col());
    W.hover('A dark shadow or outline round the lines\' text, easier to read over bright places.');
    if (ep ~= nil) then cfg.text_edge = ep; save(); end
    CF.setting('Font', 'chat', imgui.GetFontSize() * (tonumber(cfg.fs) or 100) / 100, 'The font of meebChat\'s lines, tabs and typing bar (its text size is below), for every character on this PC: '
        .. 'any font installed in Windows. Point at one in the list to see it. Characters it doesn\'t have (Japanese, symbols) keep showing in the default one.');
    num('Text size %##gc_fs', 'fs', 60, 200, 100, 'meebChat\'s font size, of MeebUI\'s text size.');
    local modes = { { 'stay', 'Stay' }, { 'shrink', 'Shrink' }, { 'hide', 'Hide' } };
    local pick = W.choice_row('When idle', modes, cfg.idle_mode or 'stay', 'gc_idle', W.col());
    W.hover('No new line for a while and the mouse off it. Shrink: down to Min lines, bottom edge kept, like the '
        .. 'game\'s log. Hide: fades out. A new line or the mouse over it brings it back.');
    if (pick ~= nil) then cfg.idle_mode = pick; save(); end
    if ((cfg.idle_mode or 'stay') ~= 'stay') then
        num('Idle after (s)##gc_idle', 'idle', 3, 600, 20, 'Seconds without a new line.');
        if (cfg.idle_mode == 'shrink') then
            num('Min lines##gc_minl', 'min_lines', 1, 20, 3, 'Lines shown while shrunk.');
        end
    end
    look_section();
    M.log_rows(num);
    if (W.more('goomchat')) then page_window_more(); end
    W.section('Share', 'meebChat\'s settings (tabs, colours, look, places) as a text to paste on another character or '
        .. 'send to a friend. Home > Share settings does all of MeebUI.');
    require('modules/setshare').ui('gc_share', 'goomchat');
end
function M.page_colours()
        local fs = imgui.GetFontSize();
        local flags = bit.bor(ImGuiColorEditFlags_NoAlpha, ImGuiColorEditFlags_NoInputs);
        W.section('Chat colours', 'Each channel\'s text colour in meebChat. Battle lines take theirs from the battle '
            .. 'log colours below.');
        local col_w = fs * 9;
        local n = 0;
        for _, c in ipairs(M.CHANNELS) do
            do   -- combat too: the plain words of battle lines (hits, for, uses); names and numbers: Battle log tab
                if (n % 4 ~= 0) then imgui.SameLine(n % 4 * col_w); end
                n = n + 1;
                local ch = CH[c[1]];
                local v = { ch.text[1] / 255, ch.text[2] / 255, ch.text[3] / 255, 1 };
                local changed = imgui.ColorEdit4('##gc_col_' .. c[1], v, flags);
                if (changed) then
                    local old = u32(ch.text);
                    ch.text = { math.floor(v[1] * 255 + 0.5), math.floor(v[2] * 255 + 0.5), math.floor(v[3] * 255 + 0.5) };
                    cfg.colors[c[1]] = T{ ch.text[1], ch.text[2], ch.text[3] };
                    local new = u32(ch.text);
                    for _, l in pairs(lines) do   -- lines already shown take the new colour too
                        if (l.kd ~= nil) then
                            if (l.bch == c[1]) then M.paint(l); end
                        elseif (l.ch == c[1]) then
                            for _, p in ipairs({ l.p, l.p0, l.bare }) do
                                if (p ~= nil) then for k = 2, #p, 2 do if (p[k] == old) then p[k] = new; end end end
                            end
                            l.key = nil;
                        end
                    end
                end
                if (W.released(changed)) then save(); end
                imgui.SameLine();
                imgui.Text((c[1] == 'combat') and 'Battle text' or c[2]);
                if (c[1] == 'combat') then
                    W.hover('The plain words of battle lines: "hits you for", "uses", "casts". Names, numbers and action '
                        .. 'names take the Battle log tab\'s colours.');
                end
            end
        end
        if (W.confirm('Default channel colours', 'gc_col_reset')) then
            cfg.colors = T{ };
            for _, ch in pairs(CH) do ch.text = ch.def; end
            save();
        end
        W.hover('Back to meebChat\'s own colours (new lines).');

        W.section('Battle lines', 'These battle lines can have a text colour of their own. Names and effects keep '
            .. 'theirs. Click a colour to change it; lines already in the chat change too.');
        local rows = {
            { 'Defeats##defeat', 'The words of "defeats the Goblin", "was defeated by" and "falls to the ground": monsters and players.' },
            { 'Effect wears off you##wear_self', 'The words of "Haste effect wears off", "is about to wear off" and "is no longer asleep" when it is yours.' },
            { 'Effect wears off party##wear_party', 'The same lines for your party and alliance, other players, and players\' pets and trusts (yours too). A line with you and others on it is this one.' },
            { 'Effect wears off enemies##wear_enemy', 'The same lines for monsters. A line where it can\'t be told whose it is (a monster and a player with one name) keeps the Battle text colour.' },
            { 'Out of range, unable to##range', 'The words of "is out of range", "is too far away" and the other lines that say why not: "Unable to use job ability", "Unable to see", "You cannot ...", "You must wait longer ...".' },
        };
        for _, row in ipairs(rows) do
            local name, k = row[1]:match('^(.-)##(.+)$');
            local own = cfg.line_col[k];
            local rgb = (type(own) == 'table') and own or CH.combat.text;
            local v = { rgb[1] / 255, rgb[2] / 255, rgb[3] / 255, 1 };
            local function set(c)
                cfg.line_col[k] = c;
                for _, l in pairs(lines) do if (l.kd == k or l.kd == 'wear') then M.paint(l); end end
            end
            local changed = imgui.ColorEdit4('##gc_lcol_' .. k, v, flags);
            if (changed) then
                set(T{ math.floor(v[1] * 255 + 0.5), math.floor(v[2] * 255 + 0.5), math.floor(v[3] * 255 + 0.5) });
            end
            if (W.released(changed)) then save(); end
            imgui.SameLine();
            imgui.Text(name);
            W.hover(row[2]);
            imgui.SameLine();
            if (type(own) ~= 'table') then imgui.TextDisabled('default');
            else
                if (imgui.SmallButton('Default##gc_lcol_x_' .. k)) then set(nil); save(); end
                W.hover('No colour of its own again: the Battle text colour (System\'s for the few lines that come as System).');
            end
        end

        W.section('Action glyphs', 'The small pictures on battle lines (Window tab > Action glyphs). Click a colour '
            .. 'to change it.');
        num('Glyph size %##gc_gsz', 'glyph_size', 60, 140, 100, 'Of the text size.');
        local kinds = { { 'melee', 'Melee' }, { 'crit', 'Critical' }, { 'miss', 'Miss' }, { 'ranged', 'Ranged' },
            { 'ws', 'Weapon skill' }, { 'nuke', 'Offensive magic' }, { 'spell', 'Other magic' }, { 'heal', 'Healing' },
            { 'ja', 'Ability' }, { 'buff', 'Buff' }, { 'debuff', 'Debuff' }, { 'resist', 'Resist' },
            { 'sc', 'Skillchain' }, { 'mb', 'Magic burst' }, { 'defeat', 'Defeat' },
            { 'cast', 'Starts casting' }, { 'ready', 'Readies a move' }, { 'drain', 'Drain' } };
        local dl = imgui.GetWindowDrawList();
        -- columns as wide as the longest name (swatch, glyph, name, gap), as many as fit (2 - 4): names never overlap
        local gw = 0;
        for _, kd in ipairs(kinds) do gw = math.max(gw, tw(kd[2])); end
        gw = gw + imgui.GetFrameHeight() + fs * 2 + theme.px(24);
        local gcols = math.max(2, math.min(4, math.floor((imgui.GetContentRegionAvail() or 600) / gw)));
        n = 0;
        for _, kd in ipairs(kinds) do
            local g = GLYPH[kd[1]];
            if (g ~= nil) then
                if (n % gcols ~= 0) then imgui.SameLine(n % gcols * gw); end
                n = n + 1;
                local rgb = glyph_rgb(kd[1]);
                local v = { rgb[1] / 255, rgb[2] / 255, rgb[3] / 255, 1 };
                local changed = imgui.ColorEdit4('##gc_gcol_' .. kd[1], v, flags);
                if (changed) then
                    cfg.glyph_col[kd[1]] = T{ math.floor(v[1] * 255 + 0.5), math.floor(v[2] * 255 + 0.5), math.floor(v[3] * 255 + 0.5) };
                end
                if (W.released(changed)) then save(); end
                imgui.SameLine();
                local gx, gy = imgui.GetCursorScreenPos();
                GA = 1;
                draw_glyph(dl, kd[1], gx, gy + theme.px(2), fs);
                imgui.Dummy({ fs, fs });
                W.hover(kd[2]);
                imgui.SameLine();
                imgui.Text(kd[2]);
            end
        end
        if (W.confirm('Default glyph colours', 'gc_gcol_reset')) then cfg.glyph_col = T{ }; save(); end
end
function M.page_tabs()
    W.section('Tabs', 'One row per tab. Click a channel mark to put that channel in the tab or take it out; '
        .. '1-4 picks the window the tab shows in (windows 2-4 appear only while a tab is in them).');
    local fs = imgui.GetFontSize();
    local cs = math.floor(fs * 1.35);
    local dl = imgui.GetWindowDrawList();
    -- legend: what each mark means
    imgui.TextDisabled('S say  Y shout/yell  T tell  P party  1 2 linkshells  U unity  E emote  N NPC  ! system  C combat');
    local remove = nil;
    for ti, tab in ipairs(cfg.tabs) do
        imgui.PushID('gc_tab' .. ti);
        tab_name[ti] = tab_name[ti] or { tab.name or '' };
        imgui.AlignTextToFramePadding();
        imgui.SetNextItemWidth(fs * 6);
        if (imgui.InputText('##name', tab_name[ti], 24)) then tab.name = tab_name[ti][1]; save(); end
        for ci, c in ipairs(M.CHANNELS) do
            imgui.SameLine(0, (ci == 1) and fs or theme.px(3));
            local px, py = imgui.GetCursorScreenPos();
            local hit = imgui.InvisibleButton('##c' .. ci, { cs, cs });
            local hot = imgui.IsItemHovered();
            W.hover(c[2]);
            local has = in_tab(tab, c[1]);
            V1[1], V1[2], V2[1], V2[2] = px, py, px + cs, py + cs;
            if (has) then
                DL.AddRectFilled(dl, V1, V2, u32(c[4]), 4);
            else
                DL.AddRectFilled(dl, V1, V2, theme.u32(255, 255, 255, hot and 40 or 14), 4);
            end
            V1[1], V1[2] = px + (cs - tw(c[3])) / 2, py + (cs - fs) / 2;
            DL.AddText(dl, V1, has and theme.u32(16, 20, 24) or theme.u32(110, 118, 126), c[3]);
            if (hit) then
                if (has) then for k = #tab.ch, 1, -1 do if (tab.ch[k] == c[1]) then table.remove(tab.ch, k); end end
                else tab.ch[#tab.ch + 1] = c[1]; end
                save();
            end
        end
        imgui.SameLine(0, fs);
        for wn = 1, #WIN do
            if (W.choice(tostring(wn), win_of(tab) == wn, 'gc_w' .. wn)) then
                tab.win = wn;
                for _, w in ipairs(WIN) do w.scroll = 0; end
                save();
            end
            W.hover('Show this tab in window ' .. wn .. '.');
            imgui.SameLine(0, theme.px(3));
        end
        imgui.SameLine(0, fs * 0.5);
        if (#cfg.tabs > 1 and W.confirm('Remove', 'gc_rm' .. ti)) then remove = ti; end
        imgui.PopID();
    end
    if (remove ~= nil) then
        table.remove(cfg.tabs, remove);
        tab_name, seen = { }, { };
        if (cfg.tab > #cfg.tabs) then cfg.tab = #cfg.tabs; end
        save();
    end
    imgui.Dummy({ 0, fs * 0.3 });
    if (#cfg.tabs < 8 and imgui.Button('Add a tab##gc_add')) then
        cfg.tabs[#cfg.tabs + 1] = T{ name = 'New', ch = T{ 'say' }, win = 1 };
        save();
    end
    imgui.SameLine();
    if (W.confirm('Reset tabs', 'gc_reset')) then
        cfg.tabs, cfg.tab, cfg.tab2, cfg.tab3, cfg.tab4, tab_name, seen = M.defaults.tabs:copy(true), 1, 0, 0, 0, { }, { };
        save();
    end

    W.section('Word alerts and sounds', 'A line lights up in every tab when someone says your name or a word you pick, in say, shout, '
        .. 'yell, tell, party, linkshells, Unity or an emote. Your own lines don\'t. Lines already in the chat change too.');
    local v = { cfg.alert_name == true };
    if (imgui.Checkbox('Light up lines with my character\'s name##gc_alname', v)) then cfg.alert_name = v[1]; M.alert_all(); save(); end
    W.hover('A line where someone else says this character\'s name. Also: right-click a chat window.');
    M.word_buf = M.word_buf or { '' };
    imgui.SetNextItemWidth(fs * 14);
    local go = imgui.InputTextWithHint('##gc_alword', 'another word, like an item', M.word_buf, 64, ImGuiInputTextFlags_EnterReturnsTrue);
    W.hover('Whole words; capitals don\'t matter. Several at once: put commas between them.');
    imgui.SameLine();
    if (imgui.Button('Add word##gc_aladd') or go) then
        for word in M.word_buf[1]:gmatch('[^,]+') do
            word = word:gsub('^%s+', ''):gsub('%s+$', '');
            local have = word == '';
            for _, w in ipairs(cfg.alert_words) do if (w:lower() == word:lower()) then have = true; end end
            if (not have) then cfg.alert_words[#cfg.alert_words + 1] = word; end
        end
        M.word_buf[1] = '';
        M.alert_all();
        save();
    end
    local drop, used, room = nil, 0, imgui.GetContentRegionAvail() or 600;
    for k, w in ipairs(cfg.alert_words) do
        local bw = tw(w .. '  x') + theme.px(16);
        if (used > 0 and used + bw < room) then imgui.SameLine(); else used = 0; end
        used = used + bw + theme.px(8);
        if (imgui.SmallButton(w .. '  x##gc_alw' .. k)) then drop = k; end
        W.hover('Click to take it off the list.');
    end
    if (drop ~= nil) then table.remove(cfg.alert_words, drop); M.alert_all(); save(); end
    M.snd_rows('Play a sound for tells', 'tell_snd', 'tell_wav', 'When someone sends you a tell. Ticking it plays it.');
    M.snd_rows('Play a sound for word alerts', 'alert_snd', 'alert_wav', 'When a line lights up: your name or a word above. Ticking it plays it.');
    if (cfg.tell_snd == true or cfg.alert_snd == true) then
        local vol = W.choice_row('Volume', M.snd.VOLUMES, cfg.snd_vol, 'gc_sndv', W.col());
        if (vol ~= nil) then
            cfg.snd_vol = vol;
            save();
            M.play((cfg.tell_snd == true) and 'tell_wav' or 'alert_wav', true);
        end
        if (imgui.Button('Add your own sounds##gc_sndo')) then M.snd.open_dir(); end
        W.hover('Opens your sounds folder. Put short .wav files in it (under 2 MB) and they show up above. Updates never touch it.');
    end
    if (cfg.alert_name == true or #cfg.alert_words > 0) then
        rgba_pick('Colour of the light##gc_alcol', 'alert_col', 'The light behind the line: colour and opacity.');
    end
end
-- Window tab > Chat logs
function M.log_rows(num)
    W.section('Chat logs', 'Your chat as plain text files that open in Notepad, one a day for each character. They stay on this PC.');
    local x = imgui.GetFontSize() * 7;
    local function done() pcall(settings.save, 'goomchat'); M.file.look_again(); end
    local v = { cfg.log_on == true };
    if (imgui.Checkbox('Save my chat to text files##gc_logon', v)) then
        if (not v[1]) then pcall(M.file.flush); end
        cfg.log_on = v[1];
        done();
    end
    W.hover('Every line meebChat shows, with its time and channel, from now on.');
    if (cfg.log_on == true) then
        local c = { cfg.log_combat == true };
        if (imgui.Checkbox('Battle lines too##gc_logbat', c)) then cfg.log_combat = c[1]; done(); end
        W.hover('Every hit, spell and ability. The files get much bigger.');
        local got = W.choice_row('Old files', { { 'keep', 'Keep' }, { 'zip', 'Zip' }, { 'delete', 'Delete' } }, cfg.log_old, 'gc_logold', x);
        W.hover('Keep: never touched. Zip: packed into a .zip you can still open. Delete: gone for good.');
        if (got ~= nil) then cfg.log_old = got; done(); end
        if (cfg.log_old == 'zip' or cfg.log_old == 'delete') then
            local d = W.choice_row('After', { { 7, '7 days' }, { 30, '30 days' }, { 90, '90 days' }, { 365, '1 year' } }, cfg.log_days, 'gc_logdays', x);
            if (d ~= nil) then cfg.log_days = d; done(); end
        end
        if (imgui.Button('Open my chat logs##gc_logopen')) then M.file.open_dir(); end
    end
    num('Saved tabs kept (days)##gc_logk', 'log_keep', 0, 365, 30, 'For right-click > Save this tab\'s log, a file of its own in config\\addons\\meebui\\<Name>_<id>\\logs. Older ones there are removed when you save. 0: keep them all.');
end
-- a sound's tick and, while on, its picks (one click picks and plays it)
function M.snd_rows(label, on, key, tip)
    local v = { cfg[on] == true };
    if (imgui.Checkbox(label .. '##gc_' .. on, v)) then
        cfg[on] = v[1];
        pcall(settings.save, 'goomchat');
        if (v[1]) then M.play(key, true); end
    end
    W.hover(tip);
    if (cfg[on] ~= true) then return; end
    local got = W.choice_row('Sound', M.snd.list(), cfg[key], 'gc_' .. key, W.col());
    if (got ~= nil) then
        cfg[key] = got;
        pcall(settings.save, 'goomchat');
        M.play(key, true);
    end
    if (M.snd_why ~= nil and M.snd_why[1] == key) then W.warn(M.snd_why[2]); end
end
-- the same on a chat window's right-click menu: Off, or a sound (picking one turns it on and plays it)
function M.snd_menu(label, on, key)
    if (not imgui.BeginMenu(label .. '##gc_m' .. key)) then return; end
    if (imgui.MenuItem('Off##gc_m0' .. key, nil, cfg[on] ~= true)) then cfg[on] = false; pcall(settings.save, 'goomchat'); end
    for i, it in ipairs(M.snd.list()) do
        if (imgui.MenuItem(('%s##gc_m%s%d'):format(it[2], key, i), nil, cfg[on] == true and cfg[key] == it[1])) then
            cfg[on], cfg[key] = true, it[1];
            pcall(settings.save, 'goomchat');
            M.play(key, true);
        end
    end
    imgui.EndMenu();
end
-- pg: 1 Window, 2 Tabs, 3 the Colours tab's top (gui.lua draws the battle log tabs 3-5)
function M.page(pg)
    if ((pg or 1) == 1) then M.page_window();
    elseif (cfg ~= nil and pg == 3) then M.page_colours();
    elseif (cfg ~= nil and pg == 2) then M.page_tabs(); end
end

return M;
