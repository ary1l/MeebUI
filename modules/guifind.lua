--[[
* Settings search (the box above every page in /meebui): every option's label, where it is (page, section).
* Read once, on the first search, from MeebUI's own source files: no list to keep in step by hand.
* A label is the first text of a known widget call (check, slider, Button, W.section ...), '##id' cut off; in
* gui.lua's check(c, 'alias', 'Label' ...) / slider(...) forms, the text after the alias. A function's labels
* belong to the page SRC maps it to; other functions' labels are left out.
]]--

local F = {};

-- file -> { function name -> { page, aaev sub-page } }
local SRC = {
    { 'gui.lua', {
        page_bar = { 'bar' }, page_content = { 'content' }, page_ring = { 'ring' }, page_cursor = { 'cursor' },
        page_geo = { 'geo' }, page_look = { 'gameui', 1 }, page_party = { 'party' }, gu_hide = { 'gameui', 2 }, gu_clock = { 'gameui', 3 }, gu_menus = { 'gameui', 4 }, page_map = { 'map' },
        page_aaev = { 'aaev' }, page_timers = { 'timers' }, page_chat = { 'chat' },
        tab_tm_buffs = { 'timers', 1 }, tab_tm_debuffs = { 'timers', 2 }, tab_tm_recasts = { 'timers', 3 },
        rc_spells = { 'timers', 3 }, tab_tb_panels = { 'bar', 1 }, tab_tb_target = { 'bar', 2 },
        tab_tb_debuffs = { 'bar', 3 }, tab_tb_mobinfo = { 'bar', 2 }, tab_tb_position = { 'bar', 1 }, tab_tb_you = { 'bar', 4 }, you_detach = { 'bar', 4 }, you_where = { 'bar', 4 } } },
    { 'party.lua', { draw_options = { 'party' }, filter_picker = { 'party' } } },
    { 'hbpage.lua', { page = { 'hotbar' }, page_bars = { 'hotbar' }, page_bar = { 'hotbar' }, page_look = { 'hotbar' }, page_all_chars = { 'hotbar' } } },
    { 'aaev.lua', { tab_display = { 'aaev', 1 }, tab_layout = { 'aaev', 2 }, tab_stats = { 'aaev', 3 },
        tab_weaponskills = { 'aaev', 3 }, tab_effects = { 'aaev', 3 }, tab_pet = { 'aaev', 4 } } },
    { 'chatpage.lua', { tab_messages = { 'chat', 1 }, tab_filters = { 'chat', 2 }, tab_colours = { 'chat', 3 }, schemes = { 'chat', 3 } } },
    { 'roe.lua', { page = { 'roe' } } },
    { 'vanish.lua', { page = { 'vanish' } } },
    { 'autojoin.lua', { page = { 'autojoin' } } },
    { 'tourist.lua', { page = { 'tourist' } } },
    { 'hivemind.lua', { page = { 'hivemind' } } },
    { 'zonelines.lua', { page = { 'zonelines' } } },
    { 'jobchange.lua', { page = { 'jobchange' } } },
    { 'shorthand.lua', { page = { 'shorthand' } } },
};

-- calls whose first text is a label (section: a heading, the jump target)
local CALLS = { 'W%.section', 'W%.row_label', 'W%.choice_row', 'W%.choice', 'imgui%.Checkbox', 'imgui%.SliderFloat',
    'imgui%.SliderInt', 'imgui%.Button', 'imgui%.RadioButton', 'imgui%.BeginCombo', 'imgui%.Combo', 'imgui%.InputInt',
    'imgui%.ColorEdit4', 'imgui%.ColorEdit3', 'check', 'slider', 'int_slider', 'float_slider', 'cursor_colour', 'edit_int', 'cfg_check_pair', 'cfg_check',
    'cfg_float', 'cfg_int', 'cfg_slider', 'sliderI', 'sliderF', 'W%.number' };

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
    t = t:gsub('##.*$', ''):gsub('^%s+', ''):gsub('%s+$', '');
    if (select(2, t:gsub('%a', '')) < 3 or t:find('%', 1, true)) then return nil; end
    return t;
end

local function scan(path, map)
    local f = io.open(path, 'r');
    if (f == nil) then return; end
    local at, section, tip = nil, nil, nil;   -- tip: the last entry, while its hover text runs on (.. lines)
    for line in f:lines() do
        local fn = line:match('^local function ([%w_]+)') or line:match('^function [%w_]+[%.:]([%w_]+)');
        if (fn ~= nil) then at, section, tip = map[fn], nil, nil;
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
                local s, e = line:find('%f[%w_.]' .. c .. '%(');
                if (s ~= nil) then
                    local lit = literals(line, e + 1);
                    -- check(c, 'alias', 'Label' ...): the label is the second text
                    local skip = (c == 'check' or c == 'slider') and line:find('^%s*[%w_]+, \'', e + 1) ~= nil;
                    local t = clean(lit[skip and 2 or 1]);
                    if (t ~= nil) then
                        if (c == 'W%.section') then section = t; end
                        -- the rest of the line's texts (an alias like 'compass') are searched too
                        local more = {};
                        for k = (skip and 3 or 2), #lit do more[#more + 1] = lit[k]; end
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

-- up to max matches for q (every word in the label, page name or section): { label, page, sub, section }
function F.find(q, max, page_name)
    if (idx == nil) then build(); end
    local words = {};
    for w in q:lower():gmatch('%S+') do words[#words + 1] = w; end
    local out, seen = {}, {};
    if (#words == 0) then return out; end
    for _, r in ipairs(idx) do
        local hay = r[2] .. ' ' .. (page_name(r[3], r[4]) or ''):lower() .. ' ' .. (r[5] or ''):lower()
            .. ' ' .. (r[6] or '');
        local ok = true;
        for _, w in ipairs(words) do
            if (not hay:find(w, 1, true)) then ok = false; break; end
        end
        local key = r[3] .. (r[4] or '') .. r[1];
        if (ok and not seen[key]) then
            seen[key] = true;
            out[#out + 1] = r;
            if (#out >= max) then break; end
        end
    end
    return out;
end

return F;
