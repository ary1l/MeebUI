--[[
* Settings search (the box above every page in /meebui): every option's label, where it is (page, section).
* Read once, on the first search, from MeebUI's own source files: no list to keep in step by hand.
* A label is the first text of a known widget call (check, slider, Button, W.section ...), '##id' cut off; in
* gui.lua's check(c, 'alias', 'Label' ...) / slider(...) forms, the text after the alias. A function's labels
* belong to the page SRC maps it to; other functions' labels are left out.
]]--

local F = {};

-- file -> { function name -> { page, its tab, the section the function draws in (when it has no W.section itself) } }
local SRC = {
    { 'gui.lua', {
        page_bar = { 'bar' }, page_content = { 'content' }, page_ring = { 'ring' }, page_cursor = { 'cursor' },
        page_geo = { 'geo' }, page_look = { 'gameui', 1 }, page_party = { 'party' }, gu_hide = { 'gameui', 2 }, gu_clock = { 'gameui', 3 }, gu_menus = { 'gameui', 4 }, page_map = { 'map' },
        page_aaev = { 'aaev' }, page_timers = { 'timers' }, page_chat = { 'chat' },
        tab_you = { 'timers', 1 }, you_where = { 'timers', 1 }, tab_tm_buffs = { 'timers', 2 }, tab_tm_debuffs = { 'timers', 3 }, tab_tm_recasts = { 'timers', 4 },
        rc_spells = { 'timers', 4 }, tab_tb_panels = { 'bar', 1 }, tab_tb_target = { 'bar', 2 },
        tab_tb_debuffs = { 'bar', 3 }, tab_tb_mobinfo = { 'bar', 2 }, tab_tb_position = { 'bar', 1 }, tab_tb_focus = { 'bar', 4 }, you_detach = { 'timers', 1, 'Self bar' },
        -- controls two pages share (gui.lua SH): found on the page that always shows them
        row_icons = { 'bar', 3, 'Mob debuffs' }, hide_me = { 'bar', 1, 'Panels' }, lock = { 'bar', 1, 'Position and size' },
        sheol = { 'bar', 2, 'Mob info' }, your_rows = { 'timers', 1 }, frame_cols = { 'timers', 1, 'On the target bar' }, chatlog = { 'chat', 1, 'Battle log' },
        offplate = { 'plates', nil, 'Enemies' },
        page_chars = { 'chars' } } },
    { 'goomchat.lua', { page_window = { 'goomchat', 1 }, page_window_more = { 'goomchat', 1 }, look_section = { 'goomchat', 1 }, page_tabs = { 'goomchat', 2 }, log_rows = { 'goomchat', 1 }, page_colours = { 'goomchat', 5 } } },
    { 'chatalert.lua', { page = { 'goomchat', 6 } } },
    { 'party.lua', { draw_options = { 'party' }, draw_more = { 'party' }, filter_picker = { 'party' }, fontPicker = { 'party', nil, 'Size' } } },
    { 'hbpage.lua', { page = { 'hotbar' }, page_bars = { 'hotbar' }, page_bar = { 'hotbar' }, page_look = { 'hotbar' }, page_all_chars = { 'hotbar' } } },
    { 'aaev.lua', { tab_display = { 'aaev', 1 }, tab_layout = { 'aaev', 2 }, tab_stats = { 'aaev', 3 },
        tab_weaponskills = { 'aaev', 3 }, tab_effects = { 'aaev', 3 }, tab_pet = { 'aaev', 4 } } },
    { 'chatpage.lua', { tab_messages = { 'chat', 1 }, tab_filters = { 'chat', 2 }, tab_colours = { 'chat', 3 }, schemes = { 'chat', 3 } } },
    { 'plates.lua', { page = { 'plates' }, page_more = { 'plates' } } },
    { 'combatsnd.lua', { page = { 'sounds' } } },
    { 'roe.lua', { page = { 'roe' } } },
    { 'vanish.lua', { page = { 'vanish' } } },
    { 'autojoin.lua', { page = { 'autojoin' } } },
    { 'tourist.lua', { page = { 'tourist' } } },
    { 'hivemind.lua', { page = { 'hivemind' } } },
    { 'zonelines.lua', { page = { 'zonelines' } } },
    { 'zl\\ui.lua', { body_lshow = { 'zonelines', 2, 'Show' }, body_ltext = { 'zonelines', 2, 'Text' }, body_lplace = { 'zonelines', 2, 'Placement' } } },
    { 'jobchange.lua', { page = { 'jobchange' } } },
    { 'shorthand.lua', { page = { 'shorthand' } } },
};

-- calls whose first text is a label (section: a heading, the jump target)
local CALLS = { 'W%.section', 'W%.row_label', 'W%.choice_row', 'W%.choice', 'imgui%.Checkbox', 'imgui%.SliderFloat',
    'imgui%.SliderInt', 'imgui%.Button', 'imgui%.RadioButton', 'imgui%.BeginCombo', 'imgui%.Combo', 'imgui%.InputInt',
    'imgui%.ColorEdit4', 'imgui%.ColorEdit3', 'check', 'slider', 'int_slider', 'float_slider', 'cursor_colour', 'edit_int', 'cfg_check_pair', 'cfg_check',
    'cfg_float', 'cfg_int', 'cfg_slider', 'sliderI', 'sliderF', 'W%.number', 'num', 'rgba_pick', 'row', 'pick', 'CF%.setting', 'FP%.setting',
    'W%.colour_opt', 'frame_col', 'SH%.tick', 'SH%.hide' };
-- which text of the call is the label, where it isn't the first (SH.tick('bar', id, key, label ...))
local LABEL_AT = { ['SH%.tick'] = 4, ['SH%.hide'] = 3 };

-- a page's older name, still found
local ALSO = { timers = 'timers' };

local idx = nil; -- { { label, low, page, sub, section } }

-- the string literals of s from position i on, in order
local function literals(s, i)
    local out = {};
    while (true) do
        local a = s:find('[\'"]', i);
        if (a == nil) then break; end
        local q, j, buf = s:sub(a, a), a + 1, {};
        while (j <= #s) do
            local ch = s:sub(j, j);
            if (ch == '\\') then buf[#buf + 1] = s:sub(j + 1, j + 1); j = j + 2;
            elseif (ch == q) then break;
            else buf[#buf + 1] = ch; j = j + 1; end
        end
        out[#out + 1] = table.concat(buf);
        i = j + 1;
    end
    return out;
end

local function clean(t)
    if (t == nil) then return nil; end
    t = t:gsub('##.*$', ''):gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s+%%$', '');   -- 'Text size %' -> 'Text size'
    if (t:match('^%l+_[%w_]*$')) then return nil; end   -- a control's id, not words on screen
    if (select(2, t:gsub('%a', '')) < 3 or t:find('%', 1, true)) then return nil; end
    return t;
end

local function scan(path, map)
    local f = io.open(path, 'r');
    if (f == nil) then return; end
    local at, section, tip = nil, nil, nil;   -- tip: the last entry, while its hover text runs on (.. lines)
    for line in f:lines() do
        local fn = line:match('^local function ([%w_]+)') or line:match('^function [%w_]+[%.:]([%w_]+)');
        if (fn ~= nil) then at, section, tip = map[fn], map[fn] and map[fn][3], nil;
        elseif (at ~= nil and not line:match('^%s*%-%-')) then
            -- hover text (and its .. lines) is searched too, not shown: 'compass' finds N E S W letters
            local hv = line:find('W%.hover%(') or line:find('SetTooltip%(');
            if (hv ~= nil or (tip ~= nil and line:match('^%s*%.%.'))) then
                if (idx[#idx] ~= nil and (hv ~= nil or tip == idx[#idx])) then
                    tip = idx[#idx];
                    tip[6] = (tip[6] or '') .. ' ' .. table.concat(literals(line, hv or 1), ' '):lower();
                end
            else
                tip = nil;
            end
            -- a table row of labels a loop draws: { "Compass##gui_hide_compass", ...
            local row = line:match('^%s*{%s*"([^"]+##[^"]*)"') or line:match("^%s*{%s*'([^']+##[^']*)'");
            local rt = clean(row);
            if (rt ~= nil) then
                local more = literals(line, 1);
                table.remove(more, 1);
                idx[#idx + 1] = { rt, rt:lower(), at[1], at[2], section, table.concat(more, ' '):lower() };
                tip = idx[#idx];
            end
            for _, c in ipairs(CALLS) do
                local s, e = nil, nil;
                if (c ~= 'row' or at[1] == 'zonelines' or at[1] == 'sounds') then s, e = line:find('%f[%w_.]' .. c .. '%('); end   -- (row: zl/ui.lua's, combatsnd.lua's)
                if (s ~= nil) then
                    local lit = literals(line, e + 1);
                    -- check(c, 'alias', 'Label' ...): the label is the second text
                    local skip = (c == 'check' or c == 'slider') and line:find('^%s*[%w_]+, \'', e + 1) ~= nil;
                    local at_n = LABEL_AT[c] or (skip and 2 or 1);
                    if (c == 'SH%.tick' and line:find('^%s*\'[%w_]+\', [%a_]', e + 1) ~= nil) then at_n = 3; end   -- (its id is not a text there)
                    local t = clean(lit[at_n]);
                    if (t ~= nil) then
                        if (c == 'W%.section') then section = t; end
                        -- the rest of the line's texts (an alias like 'compass') are searched too
                        local more = {};
                        for k = at_n + 1, #lit do more[#more + 1] = lit[k]; end
                        idx[#idx + 1] = { t, t:lower(), at[1], at[2], section, table.concat(more, ' '):lower() };
                        tip = idx[#idx];
                    end
                    break;
                end
            end
        end
    end
    f:close();
end

local function build()
    idx = {};
    local dir = addon.path .. '\\modules\\';
    for _, s in ipairs(SRC) do scan(dir .. s[1], s[2]); end
end

-- up to max matches for q (every word in the label, page name, section or hover text): { label, page, sub, section };
-- the ones with every word in the label first, then page and section, then hover text
function F.find(q, max, page_name)
    if (idx == nil) then build(); end
    local words = {};
    for w in q:lower():gmatch('%S+') do words[#words + 1] = w; end
    local out, seen, by = {}, {}, { {}, {}, {} };
    if (#words == 0) then return out; end
    local function has(s)
        for _, w in ipairs(words) do   -- 'color' finds colour too
            if (not s:find(w, 1, true) and not (w:sub(1, 5) == 'color' and s:find('colour' .. w:sub(6), 1, true))) then return false; end
        end
        return true;
    end
    for _, r in ipairs(idx) do
        local place = r[2] .. ' ' .. (page_name(r[3], r[4]) or ''):lower() .. ' ' .. (ALSO[r[3]] or '') .. ' ' .. (r[5] or ''):lower();
        local n = has(r[2]) and 1 or (has(place) and 2 or (has(place .. ' ' .. (r[6] or '')) and 3 or nil));
        if (n ~= nil) then by[n][#by[n] + 1] = r; end
    end
    for n = 1, 3 do
        for _, r in ipairs(by[n]) do
            local key = r[3] .. (r[4] or '') .. r[1];
            if (not seen[key]) then
                seen[key] = true;
                out[#out + 1] = r;
                if (#out >= max) then return out; end
            end
        end
    end
    return out;
end

return F;
