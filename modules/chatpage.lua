--[[
* MeebUI Settings > Battle log: the battle log's (SimpleLog's) options, filters and colours as MeebUI pages, in place of
* SimpleLog's own window. Each change is saved at once (modules/chatlog.lua M.save) for this character.
* Tabs (nav, under Battle log): 1 Messages, 2 Filters, 3 Colours.
]]--

require('common');
local imgui = require('imgui');
local W     = require('modules/widgets');
local boxpick = require('modules/boxpick');
local pal   = require('modules/chatpal');
local theme = require('modules/theme');
local DL    = theme.DL;

local P = { TABS = { 'Messages', 'Filters', 'Colours' } };

local cl = nil;            -- modules/chatlog (set by draw)
local who, at = 'me', 'me';   -- Filters: whose actions; for monsters, done to whom
local pick = { list = nil, more = { false } };   -- Colours picker: the numbers More colours lists; More open

-- checkbox on a SimpleLog table; saved at once (what: 'settings' | 'filters')
local function cfg_check(label, t, key, what, tip)
    local v = { t[key] == true };
    local hit = imgui.Checkbox(label, v);
    if (hit) then
        t[key] = v[1];
        cl.save(what);
    end
    if (tip ~= nil) then W.hover(tip); end
    return hit;
end

----------------------------------------------------------------------------------------------------
-- Messages (config.lua: mode / lang)
----------------------------------------------------------------------------------------------------
local LANGS = { { 'en', 'English' }, { 'jp', 'Japanese' } };

-- checkboxes side by side, n to a row (each { label, key, tip } on t)
local function grid(t, items, n, what)
    local fs = imgui.GetFontSize();
    local cx, w = imgui.GetCursorPosX(), fs * 13;
    for i, e in ipairs(items) do
        local col = (i - 1) % n;
        if (col > 0) then imgui.SameLine(cx + w * col); end
        if (e.fn ~= nil) then e.fn(); else cfg_check(e[1], t, e[2], what, e[3]); end
    end
end
local LIST_STYLE = { { 'and', 'A, B and C' }, { 'oxford', 'A, B, and C' }, { 'comma', 'A, B, C' } };

local function tab_messages(s)
    local m, fs = s.mode, imgui.GetFontSize();
    W.section('Shorter lines');
    grid(m, {
        { 'Short battle lines##cl_simplify', 'simplify', 'SimpleLog\'s own short line for each action. Off: the game\'s usual sentences.' },
        { fn = function ()
            local vs = { m.hidestarts ~= false };
            if (imgui.Checkbox('Hide ready lines##cl_starts', vs)) then m.hidestarts = vs[1]; cl.save('settings'); end
            W.hover('No line when you or another player readies a weapon skill or ability; only the line with what it did. Monsters\' readies still show. "Starts casting" lines always show, so a long cast or an interrupt can be followed.');
        end },
    }, 2, 'settings');

    imgui.Dummy({ 0, fs * 0.2 });
    cfg_check('One line for many targets##cl_ctarg', m, 'condensetargets', 'settings',
        'The same action on several targets (e.g. an area spell) on one line.');
    if (m.condensetargets) then
        imgui.Indent(fs);
        grid(m, {
            { 'Count the targets##cl_tnum', 'targetnumber', 'Starts the line with (3) when there is more than one target.' },
            { 'Same names once##cl_tname', 'condensetargetname', 'Five targets with one name: the name once, then (5).' },
            { fn = function ()
                local va = { m.condenseamounts ~= false };
                if (imgui.Checkbox('Different amounts too##cl_camt', va)) then m.condenseamounts = va[1]; cl.save('settings'); end
                W.hover('A Curaga or an area nuke that lands for different amounts: still one line, each amount after its '
                    .. 'target and the total in front. Short battle lines only.');
            end },
        }, 3, 'settings');
        local cur = m.commamode and 'comma' or (m.oxford and 'oxford' or 'and');
        local k = W.choice_row('Lists', LIST_STYLE, cur, 'cl_list', W.col());
        if (k ~= nil and k ~= cur) then m.oxford, m.commamode = (k == 'oxford'), (k == 'comma'); cl.save('settings'); end
        W.hover('How several target names are joined.');
        imgui.Unindent(fs);
    end

    imgui.Dummy({ 0, fs * 0.2 });
    cfg_check('One line for several hits##cl_cdmg', m, 'condensedamage', 'settings',
        'Several hits on one target in one action (a round of melee, a multi-hit weapon skill) on one line.');
    if (m.condensedamage) then
        imgui.Indent(fs);
        grid(m, {
            { 'Show each hit##cl_swing', 'swingnumber', 'Each hit after the total: 188 hit, then (100, 88) at the end of '
                .. 'the line. Lines with no damage to list, such as misses, end in [x2]: two in the same round.' },
            { 'Add the damage up##cl_sum', 'sumdamage', 'One total. Off: each hit, with commas.' },
            { 'Crits on the same line##cl_crits', 'condensecrits', 'Critical hits join the normal hits\' line, each marked with ! in the list.' },
        }, 3, 'settings');
        imgui.Unindent(fs);
    end

    W.section('Show');
    grid(m, {
        { 'Repeated messages once##cl_multi', 'cancelmultimsg', 'Shows "Equipment changed" and "can\'t do that now" lines once when they repeat within a second.' },
        { 'Pet owners\' names##cl_owner', 'showpetownernames', 'The owner\'s name after a pet\'s.' },
        { 'Crafting results early##cl_craft', 'crafting', 'The synthesis result in the log as soon as it is known.' },
        { 'Blocked!##cl_block', 'showblocks', 'Adds Blocked! to a blocked hit.' },
        { 'Guarded!##cl_guard', 'showguards', 'Adds Guarded! to a guarded hit.' },
        { 'Critical weapon skills##cl_critws', 'showcritws', 'Adds Critical Hit! to a weapon skill that crits.' },
        { 'Lucky / Unlucky rolls##cl_roll', 'showrollinfo', 'Adds (Lucky Roll!) or (Unlucky Roll!) to a Phantom Roll line.' },
    }, 2, 'settings');

    if (W.advanced('chatlog')) then
        local cur = s.lang.msg_text;
        local k = W.choice_row('Language', LANGS, cur, 'cl_lang', W.col());
        if (k ~= nil and k ~= cur) then
            s.lang.msg_text = k;
            s.lang.object = (k == 'jp') and 2 or 1;
            s.lang.internal = (k == 'jp') and 1 or 2;
            cl.save('settings');
        end
        W.hover('Japanese is SimpleLog\'s experimental option.');
        cfg_check('Debug messages##cl_debug', m, 'show_debug_messages', 'settings',
            'A line when a target cannot be found.');
        W.advanced_end();
    end
end

----------------------------------------------------------------------------------------------------
-- Filters (default_filters.lua or <JOB>.lua). true = hide.
----------------------------------------------------------------------------------------------------
local WHO = {
    { 'me', 'You' }, { 'party', 'Party' }, { 'alliance', 'Alliance' }, { 'others', 'Others' },
    { 'my_pet', 'Your pet' }, { 'my_fellow', 'Your fellow' }, { 'other_pets', 'Others\' pets' },
    { 'enemies', 'Claimed monsters' }, { 'monsters', 'Other monsters' },
};
local AT = WHO;   -- monsters acting on the same kinds of target
local KINDS = {
    { 'melee', 'Melee', 'Melee ("white") damage.' },
    { 'ranged', 'Ranged', 'Ranged attacks.' },
    { 'damage', 'Damage', 'Damage from spells, abilities and weapon skills.' },
    { 'healing', 'Healing', 'Healing.' },
    { 'misses', 'Misses', 'Misses.' },
    { 'items', 'Items', '"Name used an item. Name gains the effect of Reraise."' },
    { 'uses', 'Uses', '"Name uses an item."' },
    { 'readies', 'Readies', '"Name readies ..."' },
    { 'casting', 'Casting', '"Name begins casting ..."' },
};

local function tab_filters(fl, st)
    local fs = imgui.GetFontSize();
    local x = fs * 6.5;
    local job = cl.job_file();
    local mine = (job ~= nil and st.CurrentFilters == job);
    local k = W.choice_row('Filters for', { { 'all', 'All jobs' }, { 'job', (job or '?'):gsub('%.lua$', '') .. ' only' } },
        mine and 'job' or 'all', 'cl_fjob', x);
    if (k ~= nil and (k == 'job') ~= mine) then cl.set_job_filters(k == 'job'); return; end
    W.hover('This job only: its own filters (a copy of these to start), used while you are on it. All jobs again: '
        .. 'that copy is removed.');

    W.section('Whose actions');
    who = W.choice_row('Players', { WHO[1], WHO[2], WHO[3], WHO[4] }, who, 'cl_who_p', x) or who;
    who = W.choice_row('Pets', { WHO[5], WHO[6], WHO[7] }, who, 'cl_who_t', x) or who;
    who = W.choice_row('Monsters', { WHO[8], WHO[9] }, who, 'cl_who_m', x) or who;
    local t = fl[who];
    if (who == 'enemies' or who == 'monsters') then
        at = W.choice_row('Done to', AT, at, 'cl_at', x) or at;
        W.hover((who == 'enemies') and 'Monsters your party has claimed, acting on ...'
            or 'Monsters not claimed by your party, acting on ...');
        t = (t ~= nil) and t[at] or nil;
    end
    if (t == nil) then imgui.TextDisabled('Not in this filter file.'); return; end

    W.section('Hide');
    cfg_check('All of it##cl_fall', t, 'all', 'filters', 'Every message of this kind.');
    if (not t.all) then
        local cx = imgui.GetCursorPosX();
        for i, e in ipairs(KINDS) do
            local col = (i - 1) % 3;
            if (col > 0) then imgui.SameLine(cx + fs * 9 * col); end
            cfg_check(e[2] .. '##cl_f_' .. e[1], t, e[1], 'filters');
            if (imgui.IsItemHovered()) then imgui.SetTooltip(e[3]); end
        end
    end
    if (who == 'me') then
        imgui.Dummy({ 0, fs * 0.2 });
        cfg_check('Always show actions on you##cl_ftarget', t, 'target', 'filters',
            'Anything done to you shows, even when the actor\'s messages are hidden.');
    end
end

----------------------------------------------------------------------------------------------------
-- Colours (chat_colors.lua): numbers, as the game client draws them (only the chat log can show them)
----------------------------------------------------------------------------------------------------
local GROUPS = {
    { 'Your party', { { 'p0', 'You' }, { 'p1', 'Member 2' }, { 'p2', 'Member 3' }, { 'p3', 'Member 4' },
        { 'p4', 'Member 5' }, { 'p5', 'Member 6' } } },
    { 'Alliance: second party', { { 'al0', 'Member 1' }, { 'al1', 'Member 2' }, { 'al2', 'Member 3' },
        { 'al3', 'Member 4' }, { 'al4', 'Member 5' }, { 'al5', 'Member 6' } }, 'Alliance 2' },
    { 'Alliance: third party', { { 'a20', 'Member 1' }, { 'a21', 'Member 2' }, { 'a22', 'Member 3' },
        { 'a23', 'Member 4' }, { 'a24', 'Member 5' }, { 'a25', 'Member 6' } }, 'Alliance 3' },
    { 'Others', { { 'other', 'Other players' }, { 'mob', 'Monsters' } } },
    { 'Damage numbers', { { 'mydmg', 'Yours' }, { 'partydmg', 'Party' }, { 'allydmg', 'Alliance' }, { 'otherdmg', 'Others' },
        { 'mobdmg', 'Monsters' } } },
    { 'Heal numbers', { { 'myheal', 'Yours' }, { 'partyheal', 'Party' }, { 'allyheal', 'Alliance' },
        { 'otherheal', 'Others' }, { 'mobheal', 'Monsters' } }, nil, true },
    { 'Action names', { { 'spellcol', 'Spells' }, { 'mobspellcol', 'Monster spells' }, { 'abilcol', 'Abilities' },
        { 'wscol', 'Weapon skills' }, { 'mobwscol', 'Monster TP moves' }, { 'statuscol', 'Status effects' },
        { 'enfeebcol', 'Enfeebles' }, { 'itemcol', 'Items' } }, 'Spells, abilities' },
};

-- Colour numbers that are one of the game's own Font Colors settings (Windower's chat colour list, libs/chat/colors.lua:
-- 0x1F n, as SimpleLog writes 1-255), so they look like that setting does in the player's own game.
-- { number, 'same as' name, the setting in the game's Font Colors options }
local NAMED = {
    { 1, 'Say text', 'Chat > Immediate vicinity (Say)' }, { 2, 'Shout text', 'Chat > Wide area (Shout)' },
    { 3, 'Yell text', 'Chat > Extremely wide area (Yell)' }, { 4, 'Tell text', 'Chat > Tell target only (Tell)' },
    { 5, 'Party text', 'Chat > All party members (Party)' }, { 6, 'Linkshell text', 'Chat > Linkshell group' },
    { 7, 'Emote text', 'Chat > Emotes' }, { 17, 'Message text', 'Chat > Messages' },
    { 142, 'NPC text', 'Chat > NPC Conversations' },
    { 30, 'Your healing', 'For Self > HP/MP you recover' }, { 28, 'Your HP loss', 'For Self > HP/MP you lose' },
    { 56, 'Your buffs', 'For Self > Beneficial effects you are granted' },
    { 57, 'Your debuffs', 'For Self > Detrimental effects you receive' },
    { 59, 'Your resists', 'For Self > Effects you resist' }, { 29, 'Your evades', 'For Self > Actions you evade' },
    { 22, 'Others\' healing', 'For Others > HP/MP others recover' },
    { 20, 'Others\' HP loss', 'For Others > HP/MP others lose' },
    { 60, 'Others\' buffs', 'For Others > Beneficial effects others are granted' },
    { 61, 'Others\' debuffs', 'For Others > Detrimental effects others receive' },
    { 63, 'Others\' resists', 'For Others > Effects others resist' },
    { 21, 'Others\' evades', 'For Others > Actions others evade' },
    { 8, 'Calls for help', 'System > Calls for help' }, { 50, 'Battle text', 'System > Standard battle messages' },
    { 121, 'System text', 'System > Basic system messages' },
};
local NAME_OF = { };
for _, e in ipairs(NAMED) do NAME_OF[e[1]] = e; end

-- made-up names for the examples (dev 12-19: the real party's names showed there): party, alliance 2, alliance 3
local SAMPLE = { [0] = { 'Jimmy', 'Jane', 'Joss', 'Jade', 'Jules', 'Jinx' },
    [6] = { 'Bimmy', 'Bree', 'Bo', 'Bex', 'Blair', 'Byrd' }, [12] = { 'Timmy', 'Tess', 'Tam', 'Toby', 'Tali', 'Tuck' } };
local function member(i)
    local g = (i >= 12) and 12 or ((i >= 6) and 6 or 0);
    return SAMPLE[g][i - g + 1];
end

-- each row's short example: { text, colour key or nil } pieces (the row's own key is the part it colours)
local function example(key)
    local me = member(0);
    local slot = (key:match('^p%d$') and 0) or (key:match('^al%d$') and 6) or (key:match('^a2%d$') and 12) or nil;
    if (slot ~= nil) then
        local d = tonumber(key:sub(-1));
        local who = (key == 'p0') and me or member(slot + d) or ('Member ' .. (d + 1));
        return { { who, key }, { ' hits for 120' } };
    end
    local E = {
        other = { { 'Someone', 'other' }, { ' hits for 35' } },
        mob = { { 'Goblin', 'mob' }, { ' hits you for 30' } },
        mydmg = { { me, 'p0' }, { ' hits for ' }, { '120', 'mydmg' } },
        partydmg = { { member(1) or 'Member 2', 'p1' }, { ' hits for ' }, { '98', 'partydmg' } },
        allydmg = { { member(6) or 'Member 1', 'al0' }, { ' hits for ' }, { '87', 'allydmg' } },
        otherdmg = { { 'Someone', 'other' }, { ' hits for ' }, { '35', 'otherdmg' } },
        mobdmg = { { 'Goblin', 'mob' }, { ' hits you for ' }, { '30', 'mobdmg' } },
        myheal = { { me, 'p0' }, { ' heals for ' }, { '350', 'myheal' } },
        partyheal = { { member(1) or 'Member 2', 'p1' }, { ' heals for ' }, { '280', 'partyheal' } },
        allyheal = { { member(6) or 'Member 1', 'al0' }, { ' heals for ' }, { '240', 'allyheal' } },
        otherheal = { { 'Someone', 'other' }, { ' heals for ' }, { '150', 'otherheal' } },
        mobheal = { { 'Goblin', 'mob' }, { ' heals for ' }, { '90', 'mobheal' } },
        spellcol = { { me, 'p0' }, { ' casts ' }, { 'Fire IV', 'spellcol' } },
        mobspellcol = { { 'Goblin', 'mob' }, { ' casts ' }, { 'Blizzard', 'mobspellcol' } },
        abilcol = { { me, 'p0' }, { ' uses ' }, { 'Provoke', 'abilcol' } },
        wscol = { { me, 'p0' }, { ' uses ' }, { 'Savage Blade', 'wscol' } },
        mobwscol = { { 'Goblin', 'mob' }, { ' uses ' }, { 'Goblin Rush', 'mobwscol' } },
        statuscol = { { me, 'p0' }, { ' gains ' }, { 'Protect', 'statuscol' } },
        enfeebcol = { { 'Goblin', 'mob' }, { ' gets ' }, { 'Paralysis', 'enfeebcol' } },
        itemcol = { { me, 'p0' }, { ' uses ' }, { 'Hi-Potion', 'itemcol' } },
    };
    return E[key] or { { key, key } };
end

-- the example in this window: with the game's colours read (modules/chatpal), each coloured part in its real colour;
-- else the part the row colours plain and underlined, the rest dim (no made-up colour)
local UNDER = nil;
local function draw_example(keys, line, co)
    local fs, lh = imgui.GetFontSize(), imgui.GetFontSize();
    UNDER = UNDER or imgui.GetColorU32({ 0.85, 0.85, 0.85, 0.9 });
    local real = pal.ok();
    imgui.BeginGroup();
    for i, piece in ipairs(line) do
        if (i > 1) then imgui.SameLine(0, 0); end
        local k = piece[2];
        local c = (k ~= nil) and real and pal.rgb(tonumber(co[k]) or 0) or nil;
        if (c ~= nil) then
            imgui.TextColored({ c[1] / 255, c[2] / 255, c[3] / 255, 1.0 }, piece[1]);
        elseif (k ~= nil and (real or keys[k])) then
            local x, y = imgui.GetCursorScreenPos();
            imgui.Text(piece[1]);
            if (not real and keys[k]) then
                local yy = y + (lh + fs) / 2;
                imgui.GetWindowDrawList():AddLine({ x, yy }, { x + (imgui.CalcTextSize(piece[1]) or 0), yy }, UNDER, 1);
            end
        else
            imgui.TextDisabled(piece[1]);
        end
    end
    imgui.EndGroup();
end

-- the example in the chat log, every coloured part in its real colour
local function chat_example(co, line)
    local out = { };
    for _, piece in ipairs(line) do
        out[#out + 1] = (piece[2] ~= nil) and cl.colour_text(co[piece[2]], piece[1]) or piece[1];
    end
    -- as a battle line (mode 20, others' damage), so the plain words take the battle text colour, as real lines do
    AshitaCore:GetChatManager():AddChatMessage(20, false, table.concat(out));
end

-- a colour by name: 'Emote text', 'Colour 204', 'Game's own'; 'Mixed': a group's rows differ (n nil)
local function colour_name(n)
    if (n == nil) then return 'Mixed'; end
    if (n == 0) then return 'Game\'s own'; end
    local e = NAME_OF[n];
    return (e ~= nil) and e[2] or ('Colour %d'):fmt(n);
end
local function colour_tip(n)
    if (n == nil) then return 'Its rows have different colours. Click to give them all one.'; end
    if (n == 0) then return 'The game\'s own colour for the line. Click to pick one.'; end
    local e = NAME_OF[n];
    if (e ~= nil) then
        return ('Your game\'s %s colour (Font Colors > %s; colour %d). Click to pick another.'):fmt(e[2]:lower(), e[3], n);
    end
    return ('Colour %d. Click to pick another.'):fmt(n);
end

-- a small square in colour n's real colour, then the cursor after it. Room is kept when n has none (Game's own,
-- Mixed) so names line up; nothing at all when the game's colours could not be read.
local function swatch(n)
    if (not pal.ok()) then return; end
    local fs, lh = imgui.GetFontSize(), imgui.GetFontSize();
    local s = math.floor(fs * 0.8);
    local c = pal.rgb(n or 0);
    if (c ~= nil) then
        local x, y = imgui.GetCursorScreenPos();
        local y0 = y + math.floor((lh - s) / 2);
        local dl = imgui.GetWindowDrawList();
        DL.AddRectFilled(dl, { x, y0 }, { x + s, y0 + s }, theme.u32(c[1], c[2], c[3], 255), 2.0);
        DL.AddRect(dl, { x, y0 }, { x + s, y0 + s }, theme.u32(0, 0, 0, 140), 2.0, 0, 1);
    end
    imgui.Dummy({ s, lh });
    imgui.SameLine(0, fs * 0.4);
end

-- the row just picked: 'shown in chat' beside it for a few seconds
local shown = { id = nil, t = 0 };

-- rows: { key = true } being set; lines: their examples, printed in chat at once in the new colour
local function set_colour(co, rows, n, lines, id)
    for k in pairs(rows) do co[k] = n; end
    cl.save('colors');
    for _, l in ipairs(lines) do chat_example(co, l); end
    shown.id, shown.t = id, os.clock();
end

-- the picker, a popup by the row: the game's named text colours (in the Font Colors groups), Game's own, and
-- behind More colours every other one (a grid of squares when the game's colours were read, else numbers).
-- A click sets it, prints the example in chat in it, and closes.
local SECTIONS = { { 'Chat', 'Chat' }, { 'For Self', 'Yours' }, { 'For Others', 'Others\'' }, { 'System', 'System' } };
local NAMED_W = nil;
local function picker(cur, on_pick)
    local fs = imgui.GetFontSize();
    local function take(n) on_pick(n); imgui.CloseCurrentPopup(); end
    if (NAMED_W == nil) then
        NAMED_W = 0;
        for _, e in ipairs(NAMED) do NAMED_W = math.max(NAMED_W, imgui.CalcTextSize(e[2]) or 0); end
        NAMED_W = NAMED_W + fs;
    end
    for _, sec in ipairs(SECTIONS) do
        imgui.TextDisabled(sec[2]);
        local k = 0;
        for _, e in ipairs(NAMED) do
            if (e[3]:sub(1, #sec[1] + 2) == sec[1] .. ' >') then
                if (k % 3 ~= 0) then imgui.SameLine(0, fs * 0.6); end
                k = k + 1;
                swatch(e[1]);
                if (imgui.Selectable(e[2] .. '##cl_pn' .. e[1], e[1] == cur, 0, { NAMED_W, 0 })) then take(e[1]); end
                W.hover(('Your game\'s Font Colors > %s (colour %d).'):fmt(e[3], e[1]));
            end
        end
    end
    imgui.Separator();
    swatch(0);
    if (imgui.Selectable('Game\'s own##cl_pk0', cur == 0, 0, { NAMED_W, 0 })) then take(0); end
    W.hover('No colour of its own: the part keeps the colour the game gives the line.');
    if (pick.list == nil or #pick.list == 0) then pick.list = cl.colour_list(); end
    if (#pick.list == 0) then return; end   -- the list is the battle log's: none until it has run
    imgui.SameLine(0, fs);
    imgui.Checkbox('More colours##cl_pmore', pick.more);
    W.hover('Every other colour. They don\'t follow your game\'s options.');
    if (not pick.more[1]) then return; end
    if (pal.ok()) then
        local s, dl = math.floor(fs * 1.2), imgui.GetWindowDrawList();
        for i, n in ipairs(pick.list) do
            if ((i - 1) % 20 ~= 0) then imgui.SameLine(0, 2); end
            local x, y = imgui.GetCursorScreenPos();
            if (imgui.InvisibleButton('##cl_pk' .. n, { s, s })) then take(n); end
            local c = pal.rgb(n) or { 255, 255, 255 };
            DL.AddRectFilled(dl, { x, y }, { x + s, y + s }, theme.u32(c[1], c[2], c[3], 255), 2.0);
            if (n == cur or imgui.IsItemHovered()) then
                DL.AddRect(dl, { x - 1, y - 1 }, { x + s + 1, y + s + 1 }, theme.u32(255, 255, 255, 255), 2.0, 0, 2);
            end
            W.hover(NAME_OF[n] and ('Colour %d: same as your %s.'):fmt(n, NAME_OF[n][2]:lower()) or ('Colour %d'):fmt(n));
        end
    else
        if (imgui.Button('Show every number in chat##cl_pkt')) then cl.colour_test(); end
        W.hover('Every number below, each in its colour, in your chat log.');
        local bw = { fs * 2.4, 0 };
        for i, n in ipairs(pick.list) do
            if ((i - 1) % 14 ~= 0) then imgui.SameLine(0, fs * 0.2); end
            if (W.choice(tostring(n), n == cur, 'cl_pk' .. n, bw)) then take(n); end
            if (NAME_OF[n] ~= nil) then W.hover(('Same as your %s.'):fmt(NAME_OF[n][2]:lower())); end
        end
    end
end

-- Colour code: 'MEEBCOL1:' then each key of GROUPS, in order, as two base-36 digits (0-508); groups marked newer
-- (g[4]: Heal numbers) after all the others, so a code from before them (shorter) still reads, leaving theirs as they are
local CODE, B36 = 'MEEBCOL1:', '0123456789abcdefghijklmnopqrstuvwxyz';
local KEYS = { };
for _, g in ipairs(GROUPS) do if (not g[4]) then for _, r in ipairs(g[2]) do KEYS[#KEYS + 1] = r[1]; end end end
local OLD_KEYS = #KEYS;
for _, g in ipairs(GROUPS) do if (g[4]) then for _, r in ipairs(g[2]) do KEYS[#KEYS + 1] = r[1]; end end end

local function code_of(co)
    local out = { CODE };
    for _, k in ipairs(KEYS) do
        local n = math.floor(tonumber(co[k]) or 0);
        if (n < 0 or n > 508) then n = 0; end
        local hi, lo = math.floor(n / 36) + 1, n % 36 + 1;
        out[#out + 1] = B36:sub(hi, hi) .. B36:sub(lo, lo);
    end
    return table.concat(out);
end

-- key -> number, or nil when the text is not a whole colour code
local function code_read(text)
    local body = (text or ''):match('MEEBCOL1:(%w+)') or (text or ''):match('GOOMCOL1:(%w+)'); -- (goomui's codes too)
    if (body == nil or (#body ~= #KEYS * 2 and #body ~= OLD_KEYS * 2)) then return nil; end
    local t = { };
    for i, k in ipairs(KEYS) do
        if (i * 2 > #body) then break; end
        local n = tonumber(body:sub(i * 2 - 1, i * 2), 36);
        if (n == nil or n > 508) then return nil; end
        t[k] = n;
    end
    return t;
end

local share = { msg = nil };
local function sharing(co)
    if (imgui.Button('Copy code##cl_ccode')) then
        imgui.SetClipboardText(code_of(co));
        share.msg = 'Code copied: paste it to a friend or another character.';
    end
    W.hover('These colours as a short code, on your clipboard.');
    imgui.SameLine();
    if (imgui.Button('Paste code##cl_pcode')) then
        local t = code_read(imgui.GetClipboardText());
        if (t == nil) then share.msg = 'Your clipboard has no colour code (it starts MEEBCOL1:).';
        else cl.use_scheme(co, t, GROUPS); share.msg = 'Colours set from the code and shown in chat.'; end
    end
    W.hover('Sets this character\'s colours from a code on your clipboard (saved at once).');
    imgui.SameLine();
    if (imgui.Button('Copy to character...##cl_cto')) then share.open = true; end
    W.hover('These colours onto your other characters.');
    if (share.msg ~= nil) then imgui.TextDisabled(share.msg); end
end

local function copy_popup(co)
    if (share.open) then imgui.OpenPopup('##cl_copyto'); share.open = false; end
    if (not imgui.BeginPopup('##cl_copyto')) then return; end
    imgui.Text('Copy these colours to:');
    local n = boxpick.draw('cl_col');
    W.warn('Logged-in characters reload them (needs MultiSend); the rest use them when they log in.', true);
    if (n > 0 and imgui.Button(('Copy to %d##cl_cgo'):fmt(n))) then
        local root = boxpick.where();
        local dirs = boxpick.targets();
        local done = (root ~= nil) and cl.copy_colours(co, root, dirs) or 0;
        AshitaCore:GetChatManager():QueueCommand(-1, '/mso /meebui reloadcfg');
        share.msg = ('Colours copied to %d character(s).'):fmt(done);
        imgui.CloseCurrentPopup();
    end
    imgui.EndPopup();
end

-- Presets: built in first, then the player's own (saved for every character). One click puts it on.
local function preset_of(name, co)
    local from = cl.default_colours();
    if (name == 'party') then
        local t = { };
        for k, v in pairs(from) do t[k] = v; end
        for i = 0, 5 do t['p' .. i], t['al' .. i], t['a2' .. i] = 5, 6, 6; end
        return t;
    elseif (name == 'none') then
        local t = { };
        for _, k in ipairs(KEYS) do t[k] = 0; end
        return t;
    end
    return from;
end
local BUILT_IN = {
    { 'simplelog', 'SimpleLog\'s', 'Each party and alliance member a colour of their own (SimpleLog\'s colours).' },
    { 'party', 'One per party', 'Your party in your party text colour, both alliance parties in your linkshell text '
        .. 'colour; the rest as SimpleLog\'s.' },
    { 'none', 'Game\'s own', 'No colours: every line as the game colours it.' },
};
local sch = { name = { '' }, del = nil };
local function same(co, t)
    for _, k in ipairs(KEYS) do if ((tonumber(co[k]) or 0) ~= (tonumber(t[k]) or 0)) then return false; end end
    return true;
end
local function presets(co)
    local fs = imgui.GetFontSize();
    local own, names = cl.schemes();
    for i, b in ipairs(BUILT_IN) do
        if (i > 1) then imgui.SameLine(0, fs * 0.35); end
        local t = preset_of(b[1], co);
        if (W.choice(b[2], same(co, t), 'cl_pre_' .. b[1])) then cl.use_scheme(co, t, GROUPS); end
        W.hover(b[3] .. '\nSaved at once and shown in your chat log.');
    end
    if (#names > 0) then imgui.TextDisabled('Yours'); end
    local avail, used = imgui.GetContentRegionAvail(), 0;
    for _, n in ipairs(names) do
        local w = W.button_w(n);
        if (used + w <= avail - fs * 3) then imgui.SameLine(0, fs * 0.35); used = used + fs * 0.35;
        else used = 0; end
        used = used + w;
        if (W.choice(n, same(co, own[n] or { }), 'cl_pre_own_' .. n)) then cl.use_scheme(co, own[n] or { }, GROUPS); end
        W.hover('Yours (every character). Right-click to delete it.');
        if (imgui.IsItemHovered() and imgui.IsMouseClicked(1)) then sch.del = n; imgui.OpenPopup('##cl_predel'); end
    end
    if (imgui.BeginPopup('##cl_predel')) then
        if (sch.del ~= nil and imgui.Selectable('Delete ' .. sch.del .. '##cl_predel_go')) then
            cl.delete_scheme(sch.del); sch.del = nil;
        end
        imgui.EndPopup();
    end
    imgui.SetNextItemWidth(fs * 12);
    if (imgui.InputTextWithHint ~= nil) then imgui.InputTextWithHint('##cl_schname', 'name', sch.name, 32);
    else imgui.InputText('##cl_schname', sch.name, 32); end
    imgui.SameLine(0, fs * 0.35);
    local nm = (sch.name[1] or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if (imgui.Button('Save mine as a preset##cl_schsave') and nm ~= '') then
        if (cl.save_scheme(nm, co)) then sch.name[1] = ''; end
    end
    W.hover('These colours as a preset of your own (same name: replaced), for any character.');
end

-- the rows: one per group (its colour for every row in it); Each opens that group's own rows under it
local each = { };
local COLS = nil;   -- { who, each, colour, example } x positions and the colour column's width (from the font)
local function columns()
    local fs = imgui.GetFontSize();
    local who = 0;
    for _, g in ipairs(GROUPS) do
        who = math.max(who, imgui.CalcTextSize(g[3] or g[1]) or 0);
        for _, r in ipairs(g[2]) do who = math.max(who, (imgui.CalcTextSize(r[2]) or 0) + fs); end
    end
    local cw = 0;
    for _, e in ipairs(NAMED) do cw = math.max(cw, imgui.CalcTextSize(e[2]) or 0); end
    cw = cw + fs * 1.6;
    local ex = who + fs * 2.2 + math.max(imgui.CalcTextSize('Show each') or 0, imgui.CalcTextSize('One row') or 0);
    COLS = { each = who + fs * 0.8, colour = ex, w = cw, example = ex + cw + fs,
        right = imgui.GetCursorPosX() + (imgui.GetContentRegionAvail() or 600) };
end

-- an example's width, to put it under its colour when the window is too narrow for it beside
local function line_w(line)
    local w = 0;
    for _, piece in ipairs(line) do w = w + (imgui.CalcTextSize(piece[1]) or 0); end
    return w;
end

-- one row: who, colour (its picker pops up by it), example (click: shown in chat). id: the row; rows: keys it sets
local function colour_row(co, id, label, rows, line, lines, indent)
    local fs = imgui.GetFontSize();
    local n = nil;
    for k in pairs(rows) do
        local v = tonumber(co[k]) or 0;
        if (n == nil) then n = v; elseif (n ~= v) then n = false; break; end
    end
    if (n == false) then n = nil; end
    if (indent) then imgui.Indent(fs); end
    imgui.Text(label);
    if (indent) then imgui.Unindent(fs); end
    return n, function ()
        local pid = '##cl_pick_' .. id;
        imgui.SameLine(COLS.colour);
        swatch(n);
        if (imgui.Selectable(colour_name(n) .. '##cl_c_' .. id, false, 0, { COLS.w - (pal.ok() and fs * 1.2 or 0), 0 })) then
            imgui.OpenPopup(pid);
        end
        W.hover(colour_tip(n));
        local ends = COLS.example + line_w(line);
        if (ends <= COLS.right) then imgui.SameLine(COLS.example);
        else imgui.SetCursorPosX(COLS.colour); ends = COLS.colour + line_w(line); end
        draw_example(rows, line, co);
        if (imgui.IsItemHovered()) then imgui.SetTooltip('Click to see this in your chat log.'); end
        if (imgui.IsItemClicked ~= nil and imgui.IsItemClicked()) then
            for _, l in ipairs(lines) do chat_example(co, l); end
            shown.id, shown.t = id, os.clock();
        end
        if (shown.id == id and os.clock() - shown.t < 4) then
            if (ends + fs + (imgui.CalcTextSize('shown in your chat log') or 0) <= COLS.right) then imgui.SameLine(0, fs);
            else imgui.SetCursorPosX(COLS.colour); end
            imgui.TextDisabled('shown in your chat log');
        end
        if (imgui.BeginPopup(pid)) then
            picker(n, function (v) set_colour(co, rows, v, lines, id); end);
            imgui.EndPopup();
        end
    end;
end

local function tab_colours(co)
    local fs = imgui.GetFontSize();
    W.section('Presets', 'One click sets every colour below, saved at once, and shows them in your chat log.');
    presets(co);

    W.section('Who gets which colour', pal.ok()
        and 'The colours are your game\'s own, as it shows them. Click a colour to change it.'
        or 'Your game\'s colours could not be read here, so they are named, not shown: each one you pick prints the '
            .. 'example in your chat log in that colour.');
    W.warn('Abilities, weapon skills, spells (healing ones too) and items: the Spells, abilities row (Show each gives '
        .. 'each its own colour). Damage numbers and Heal numbers colour the amounts, by who dealt or healed; Game\'s own '
        .. 'leaves heal amounts in your game\'s healing colour. The rest of each line (hits, for, uses): meebChat\'s '
        .. 'Battle text colour (meebChat > Colours), or the game\'s own Font Colors in the game\'s log.', true);
    columns();
    imgui.TextDisabled('Who');
    imgui.SameLine(COLS.colour); imgui.TextDisabled('Colour');
    imgui.SameLine(COLS.example); imgui.TextDisabled('Example');
    for gi, g in ipairs(GROUPS) do
        local rows, lines = { }, { };
        for _, r in ipairs(g[2]) do rows[r[1]] = true; lines[#lines + 1] = example(r[1]); end
        local _, rest = colour_row(co, 'g' .. gi, g[3] or g[1], rows, lines[1], lines, false);
        imgui.SameLine(COLS.each);
        if (imgui.SmallButton((each[gi] and 'One row' or 'Show each') .. '##cl_ge' .. gi)) then each[gi] = not each[gi]; end
        W.hover(each[gi] and 'One colour for all of them again shown as one row (their colours stay).'
            or ('A colour for each of them: %s.'):fmt((function ()
                local t = { };
                for _, r in ipairs(g[2]) do t[#t + 1] = r[2]; end
                return table.concat(t, ', ');
            end)()));
        rest();
        if (each[gi]) then
            for i, r in ipairs(g[2]) do
                local _, f = colour_row(co, r[1], r[2], { [r[1]] = true }, lines[i], { lines[i] }, true);
                f();
            end
        end
    end

    W.section('Share');
    if (imgui.Button('Show all in chat##cl_cmine')) then
        for _, g in ipairs(GROUPS) do for _, r in ipairs(g[2]) do chat_example(co, example(r[1])); end end
    end
    W.hover('Every example above in your chat log, in its colours.');
    imgui.SameLine();
    sharing(co);
    copy_popup(co);
end

-- for other pages (Hivemind): swatch, colour name and its picker; on_pick(n) gets the number picked
-- (numbers as the battle log's: 0 the game's own; text in it: modules/chatlog.lua colour_text)
function P.colour_button(id, cur, width, on_pick)
    cl = cl or require('modules/chatlog');
    local pid = '##cl_xpick_' .. id;
    swatch(cur);
    if (imgui.Selectable(colour_name(cur) .. '##cl_x_' .. id, false, 0, { width, 0 })) then imgui.OpenPopup(pid); end
    W.hover(colour_tip(cur));
    if (imgui.BeginPopup(pid)) then
        picker(cur, on_pick);
        imgui.EndPopup();
    end
end

----------------------------------------------------------------------------------------------------
-- tab: 1-3 (P.TABS); chatlog: modules/chatlog (running)
function P.draw(tab, chatlog)
    cl = chatlog;
    local s, fl, co, st = cl.data();
    if (s == nil) then imgui.TextDisabled('The battle log is still loading.'); return; end
    if (cl.saving_off()) then
        imgui.TextColored({ 1.0, 0.45, 0.40, 1.0 }, 'A battle log file did not load (see chat): changes are not saved.');
    end
    if (tab == 2) then tab_filters(fl, st);
    elseif (tab == 3) then tab_colours(co);
    else tab_messages(s); end
end

return P;
