--[[
* meebChat's alerts (dev 12-28: "diff alerts for diff words", "words from native game stuff", "easy to add custom"): one list,
* Settings > meebChat > Alerts. Each alert has what it listens for, its own sound and light, an on/off tick and where it listens.
*
*   cfg.alerts ... { { kind, word, on, snd (modules/chatsnd.lua key, '' none), light, col { r, g, b, a }, where } }, top one first:
*                  where one line fits several, the first with a light lights it and the first with a sound sounds.
*   kind ......... 'word' (a word or phrase), 'name' (this character's own), 'tell', 'invite', 'down' (a party member
*                  defeated), 'buff' (an effect of your own wears off)
*   where ........ 'all', 'people' (what people say), 'game' (the game's own messages) or a list of channels
*   matching ..... whole words, capitals don't matter, a plural s or 's counts ("earring" finds earrings, not "ring"). The braces
*                  round an auto-translate phrase are left out on both sides (meebChat has the phrase as text by then:
*                  IChatManager:ParseAutoTranslate). In what people say the speaker's name doesn't count.
*   cost ......... the list is sorted by channel once, when it changes (A.compile). A line goes through its own channel's alerts
*                  only, with plain finds; sounds are read and decoded ahead (A.tick), never as a line comes.
*   sounds ....... only for lines the game just gave this character: not your own (cfg.alert_mine: also those), not another
*                  addon's, not Hivemind's. One alert at most every GAP s; two different ones at once play one after the other.
*   invites ...... (atom0s XiPackets) in 0x00DC GP_SERV_GROUP_SOLICIT_REQ: AnonFlag at 0x0A (0x02: the game says nothing), sName at
*                  0x0C. By the packet, since meeb party invite and Autojoin can take it before the game writes its line.
--]]

local bit      = require('bit');
local imgui    = require('imgui');
local W        = require('modules/widgets');
local theme    = require('modules/theme');
local snd      = require('modules/chatsnd');

local A = { };
local GAP = 3;          -- one alert's sound at most this often, seconds
local cfg = nil;
local H = { };          -- goomchat.lua's side: lines(), save(), channels, on()
local by = { };         -- channel -> its alerts, compiled, in the list's order
local inv = nil;        -- the compiled invite alerts
local COLS = { { 255, 200, 60 }, { 240, 90, 80 }, { 110, 210, 110 }, { 70, 190, 220 }, { 190, 120, 255 }, { 255, 140, 60 },
    { 240, 138, 208 }, { 110, 150, 255 } };
local ALPHA = 60;       -- the light's opacity (0-255)

A.PEOPLE = { 'say', 'shout', 'tell', 'party', 'ls1', 'ls2', 'unity', 'emote' };
A.GAME = { 'system', 'npc', 'combat' };
A.SAID = { };
for _, c in ipairs(A.PEOPLE) do A.SAID[c] = true; end
-- the ticks of "Listen to": name, channels
local GROUPS = { { 'Say', { 'say' } }, { 'Shout / Yell', { 'shout' } }, { 'Tell', { 'tell' } }, { 'Party', { 'party' } },
    { 'Linkshells', { 'ls1', 'ls2' } }, { 'Unity', { 'unity' } }, { 'Emotes', { 'emote' } }, { 'Battle', { 'combat' } },
    { 'Other game messages', { 'system', 'npc' } } };
local WHERE = { { 'all', 'All chat' }, { 'people', 'What people say' }, { 'game', 'Game messages' } };
-- an event's name, what it is, its first sound, what the Listens to column says
local KINDS = {
    name   = { 'My name', 'Someone says this character\'s name. Another character that gets these settings listens for its own.', 'word', 'What people say' },
    tell   = { 'Tells', 'Someone sends you a tell.', 'tell', 'Any tell' },
    invite = { 'Party invites', 'Someone invites you to a party or an alliance. An invite Autojoin declines for you doesn\'t count.', 'triple', 'Any invite' },
    down   = { 'Party member down', 'Someone in your party or alliance is defeated.', 'bell', 'Your alliance' },
    buff   = { 'My buff wears off', 'An effect on you wears off.', 'drop', 'Your buffs' },
};
local READY = { 'name', 'tell', 'invite', 'down', 'buff' };

----------------------------------------------------------------------------------------------------
-- a line's words
----------------------------------------------------------------------------------------------------
local function trim(t) return (tostring(t or ''):gsub('^%s+', ''):gsub('%s+$', '')); end
local function no_stamp(t) return (t:gsub('^%s*%[%d%d?:%d%d:?%d?%d?%]%s*', '')); end
local function no_braces(t) return t:find('[{}]') and (t:gsub('[{}]', '')) or t; end
-- who says it (nil: can't tell) and what: '<Name> ..', '(Name) ..', 'Name>> ..', 'Name[Area]: ..', 'Name : ..', '[1]<Name> ..',
-- Hivemind's '[Char][LS1] Name: ..'; an emote is 'Name waves ..'
local SAYS = { '^<(%a+)>%s*(.*)$', '^%((%a+)%)%s*(.*)$', '^(%a+)%s*>>%s*(.*)$', '^(%a+)%s*%[[^%]]*%]%s*:%s*(.*)$', '^(%a+)%s*:%s*(.*)$' };
function A.who_what(ch, plain)
    local t = no_stamp(plain);
    while (t:find('^%[[^%]]*%]%s*%S')) do t = t:gsub('^%[[^%]]*%]%s*', ''); end
    for _, pat in ipairs(SAYS) do
        local who, what = t:match(pat);
        if (who ~= nil) then return who, what; end
    end
    if (ch == 'emote') then
        local who, what = t:match('^(%a+)(.*)$');
        if (who ~= nil) then return who, what; end
    end
    return nil, t;
end
-- word in t (both in small letters) as whole words
function A.has(t, word)
    local a, b = t:find(word, 1, true);
    while (a ~= nil) do
        if (a == 1 or not t:find('^%w', a - 1) or not word:find('^%w')) then
            if (not word:find('%w$') or not t:find('^%w', b + 1) or t:find('^s%f[%W]', b + 1)) then return true; end
        end
        a, b = t:find(word, a + 1, true);
    end
    return false;
end

local function short(t, n)
    t = trim(t);
    if (#t <= n) then return t; end
    local s = t:sub(1, n + 1):gsub('%s+%S*$', '');
    return (s ~= '' and #s <= n) and s or t:sub(1, n);
end
-- this character's name in small letters, looked up every 5 s
local me, me_at = nil, -9;
local function my_name()
    local now = os.clock();
    if (now - me_at >= 5 or now < me_at) then
        me_at = now;
        local ok, n = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0); end);
        me = (ok and type(n) == 'string' and n ~= '') and n:lower() or nil;
    end
    return me;
end
-- a line about someone defeated (kind 'defeat', small letters): is it someone else in the party or alliance?
local function party_down(t)
    local ok, r = pcall(function ()
        local p = AshitaCore:GetMemoryManager():GetParty();
        for i = 1, 17 do
            if (p:GetMemberIsActive(i) ~= 0) then
                local n = (p:GetMemberName(i) or ''):lower();
                if (n ~= '' and (A.has(t, n .. ' was defeated') or A.has(t, n .. ' falls to the ground') or A.has(t, n .. ' fall to the ground')
                    or A.has(t, 'defeats ' .. n) or A.has(t, 'defeat ' .. n) or A.has(t, 'defeated ' .. n))) then return true; end
            end
        end
        return false;
    end);
    return ok and r;
end

----------------------------------------------------------------------------------------------------
-- the list, sorted by channel
----------------------------------------------------------------------------------------------------
local prep = { };       -- sounds to get ready, one a frame
local function vol() return cfg.snd_vol; end
local function channels(a)
    if (a.kind == 'name') then return A.PEOPLE; end
    if (a.kind == 'tell') then return { 'tell' }; end
    if (a.kind == 'down' or a.kind == 'buff') then return { 'combat' }; end
    if (a.kind == 'invite') then return { }; end
    if (a.where == 'people') then return A.PEOPLE; end
    if (a.where == 'game') then return A.GAME; end
    if (type(a.where) == 'table') then return a.where; end
    return nil;   -- all
end
function A.compile()
    by, inv = { }, nil;
    for _, c in ipairs(H.channels) do by[c[1]] = false; end
    for i = #prep, 1, -1 do prep[i] = nil; end
    for _, a in ipairs(cfg.alerts) do
        if (a.on ~= false) then
            local col = (type(a.col) == 'table') and a.col or COLS[1];
            local c = { a = a, kind = a.kind, word = (a.kind == 'word') and no_braces(a.word):lower():gsub('%s+', ' ') or nil,
                snd = (type(a.snd) == 'string' and a.snd ~= '') and a.snd or nil,
                light = (a.light ~= false) and { col[1] or 255, col[2] or 200, col[3] or 60, col[4] or ALPHA } or nil };
            if (c.snd ~= nil) then prep[#prep + 1] = c.snd; end
            if (c.light ~= nil or c.snd ~= nil) then
                if (a.kind == 'invite') then inv = inv or { }; inv[#inv + 1] = c; end
                local list = channels(a);
                if (list == nil) then
                    list = { };
                    for ch in pairs(by) do list[#list + 1] = ch; end
                end
                for _, ch in ipairs(list) do
                    if (by[ch] ~= nil) then
                        by[ch] = by[ch] or { };
                        by[ch][#by[ch] + 1] = c;
                    end
                end
            end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- sounds: one at a time
----------------------------------------------------------------------------------------------------
local rung = setmetatable({ }, { __mode = 'k' });   -- alert -> when it last sounded
local wait, busy = { }, 0;                          -- { alert, since }: waiting for the one that plays
A.why = { };                                        -- sound key -> why it can't play, for the settings
local function sound(c)
    local now = os.clock();
    local len, why = snd.play(c.snd, vol());
    A.why[c.snd] = (not len) and why or nil;
    if (not len) then len = snd.play('word', vol()) or 0; end   -- (its file is gone: heard all the same)
    busy = now + math.min(len, 1.2) + 0.1;
end
local function ring(c)
    local now, at = os.clock(), rung[c.a];
    if (at ~= nil and now >= at and now - at < GAP) then return; end
    rung[c.a] = now;
    if (now < busy and busy - now < 5) then
        if (#wait < 4) then wait[#wait + 1] = { c, now }; end
        return;
    end
    sound(c);
end
-- each frame: the next one waiting; sounds got ready ahead
function A.tick()
    if (wait[1] ~= nil and os.clock() >= busy) then
        local w = table.remove(wait, 1);
        if (os.clock() - w[2] < 5) then sound(w[1]); end
    end
    if (prep[1] ~= nil and cfg ~= nil) then
        local k = table.remove(prep);
        local len, why = snd.ready(k, vol());
        A.why[k] = (not len) and why or nil;
    end
end
-- picked or pressed in the settings: plays at once, and says why when it can't
function A.try(key)
    if (key == nil or key == '') then return true; end
    local len, why = snd.play(key, vol(), true);
    A.why[key] = (not len) and why or nil;
    return len ~= false;
end

----------------------------------------------------------------------------------------------------
-- a line
----------------------------------------------------------------------------------------------------
local asked = nil;      -- { name, at }: the last invite
local echo = nil;       -- { text, at }: your last /echo
-- l: goomchat.lua's line (ch, plain, mine, kd). Sets l.lit, the light behind it { r, g, b, a }. new: it just came from the game
function A.line(l, new)
    l.lit = nil;
    if (cfg == nil) then return; end
    if (l.inv and inv ~= nil) then for _, c in ipairs(inv) do l.lit = l.lit or c.light; end return; end
    if (asked ~= nil and new) then
        if (os.clock() - asked.at > 3) then asked = nil;
        elseif (inv ~= nil and not A.SAID[l.ch] and A.has(l.plain:lower(), asked.name)) then
            for _, c in ipairs(inv) do l.lit = l.lit or c.light; end
            asked, l.inv = nil, true;
            return;
        end
    end
    local list = by[l.ch];
    if (not list) then return; end
    local own = cfg.alert_mine ~= true;
    if (own and l.mine) then return; end
    local t;
    if (A.SAID[l.ch]) then
        local who, what = A.who_what(l.ch, l.plain);
        if (own and who ~= nil and who:lower() == my_name()) then return; end
        t = what:lower();
    else
        t = no_stamp(l.plain):lower();
        if (own and echo ~= nil) then
            if (os.clock() - echo.at > 1) then echo = nil;
            elseif (t:find(echo.text, 1, true)) then l.mine = true; return; end
        end
    end
    t = no_braces(t);
    if (t:find('  ', 1, true)) then t = t:gsub('%s+', ' '); end
    local rang = not new;
    for i = 1, #list do
        local c = list[i];
        if ((c.light ~= nil and l.lit == nil) or (c.snd ~= nil and not rang)) then
            local k, hit = c.kind, false;
            if (k == 'word') then hit = t:find(c.word, 1, true) ~= nil and A.has(t, c.word);
            elseif (k == 'name') then local n = my_name(); hit = n ~= nil and A.has(t, n);
            elseif (k == 'tell') then hit = true;
            elseif (k == 'down') then hit = l.kd == 'defeat' and party_down(t);
            elseif (k == 'buff') then hit = l.kd == 'wear_self' and not t:find('about to', 1, true); end
            if (hit) then
                l.lit = l.lit or c.light;
                if (c.snd ~= nil and not rang) then rang = true; ring(c); end
                if (rang and l.lit ~= nil) then return; end
            end
        end
    end
end
-- every line in the chat again (the list changed)
function A.again() for _, l in pairs(H.lines()) do A.line(l); end end
local function changed()
    A.compile();
    A.again();
    H.save();
end
-- 0x00DC in
function A.invite(e)
    if (inv == nil or cfg == nil or e.injected or (e.size or 0) < 0x1C) then return; end
    if (bit.band(e.data:byte(0x0A + 1), 0x02) ~= 0) then return; end
    local name = e.data:sub(0x0C + 1, 0x0C + 16):match('^%a+');
    if (name == nil) then return; end
    local J = package.loaded['modules/autojoin'];
    if (type(J) == 'table' and J.running ~= nil and J.action_for ~= nil) then
        local ok, no = pcall(function () return J.running() and J.action_for(name:lower()) == 'decline'; end);
        if (ok and no) then return; end
    end
    asked = { name = name:lower(), at = os.clock() };
    for _, c in ipairs(inv) do if (c.snd ~= nil) then ring(c); return; end end
end
-- what you typed: an /echo of your own is not the game's message
function A.command(text)
    if (type(text) ~= 'string') then return; end
    local t = text:match('^%s*/[Ee][Cc][Hh][Oo]%s+(.-)%s*$');
    if (t ~= nil and t ~= '') then echo = { text = t:lower(), at = os.clock() }; end
end

----------------------------------------------------------------------------------------------------
-- settings: one alert made, the ones from before
----------------------------------------------------------------------------------------------------
local function find(kind, word)
    for i, a in ipairs(cfg.alerts) do
        if (a.kind == kind and (kind ~= 'word' or (a.word or ''):lower() == (word or ''):lower())) then return a, i; end
    end
end
-- a sound and a colour no other alert has yet
local function new_snd()
    for _, k in ipairs({ 'word', 'bell', 'drop', 'wood', 'harp', 'triple', 'tell' }) do
        local used = false;
        for _, a in ipairs(cfg.alerts) do if (a.snd == k) then used = true; end end
        if (not used) then return k; end
    end
    return 'word';
end
local function new_col()
    for _, c in ipairs(COLS) do
        local used = false;
        for _, a in ipairs(cfg.alerts) do
            if (a.light ~= false and type(a.col) == 'table' and a.col[1] == c[1] and a.col[2] == c[2] and a.col[3] == c[3]) then used = true; end
        end
        if (not used) then return T{ c[1], c[2], c[3], ALPHA }; end
    end
    return T{ COLS[1][1], COLS[1][2], COLS[1][3], ALPHA };
end
function A.make(kind, word)
    return T{ kind = kind, word = word, on = true, snd = (KINDS[kind] ~= nil) and KINDS[kind][3] or new_snd(), light = kind ~= 'tell',
        col = new_col(), where = 'all' };
end
-- Before 12-28: one light and one sound for every word (alert_name, alert_words, alert_col, alert_snd, alert_wav) and one for
-- tells (tell_snd, tell_wav). They become alerts that do the same, and the old settings go; also from a file or a pasted
-- text of that time.
local OLD = { 'alert_name', 'alert_words', 'alert_col', 'alert_snd', 'alert_wav', 'tell_snd', 'tell_wav' };
local function carry()
    local key = (cfg.alert_snd == true) and (type(cfg.alert_wav) == 'string' and cfg.alert_wav or 'word') or '';
    local c = (type(cfg.alert_col) == 'table') and cfg.alert_col or { };
    local function put(kind, word, k, light)
        if (find(kind, word) ~= nil) then return; end
        cfg.alerts[#cfg.alerts + 1] = T{ kind = kind, word = word, on = true, snd = k, light = light,
            col = T{ tonumber(c[1]) or 255, tonumber(c[2]) or 200, tonumber(c[3]) or 60, tonumber(c[4]) or ALPHA }, where = 'people' };
    end
    if (cfg.tell_snd == true) then put('tell', nil, type(cfg.tell_wav) == 'string' and cfg.tell_wav or 'tell', false); end
    if (cfg.alert_name == true) then put('name', nil, key, true); end
    for _, w in ipairs(type(cfg.alert_words) == 'table' and cfg.alert_words or { }) do
        if (type(w) == 'string' and w:find('%S')) then put('word', trim(w), key, true); end
    end
    for _, k in ipairs(OLD) do cfg[k] = nil; end
end
function A.set_cfg(s)
    cfg = s;
    me_at, wait, asked, A.gone, A.note = -9, { }, nil, nil, nil;
    if (type(cfg.alerts) ~= 'table') then cfg.alerts = T{ }; end
    for i = #cfg.alerts, 1, -1 do   -- (a file changed by hand)
        local a = cfg.alerts[i];
        if (type(a) ~= 'table' or (a.kind ~= 'word' and KINDS[a.kind] == nil) or (a.kind == 'word' and (type(a.word) ~= 'string' or not a.word:find('%S')))) then
            table.remove(cfg.alerts, i);
        end
    end
    carry();
    A.compile();
end
function A.setup(h) H = h; end
function A.add(kind, word, a)
    a = a or A.make(kind, word);
    table.insert(cfg.alerts, 1, a);
    changed();
    A.try(a.snd);
    A.gone = nil;
    return a;
end
-- a word typed on the page or after /mchat alert; what to say, and whether it was added
function A.add_word(text)
    local w = short(no_braces(text or ''), 60);
    if (#w < 2) then return 'That\'s too short: type at least two letters.', false; end
    if (find('word', w) ~= nil) then return ('"%s" is on your list already.'):format(w), false; end
    A.add('word', w);
    return ('"%s" added: you hear and see it when it shows up in the chat.'):format(w), true;
end
function A.has_kind(kind) return find(kind) ~= nil; end

-- the phrase to listen for, from a line: the part that stays the same next time
local GAMES = { '[Yy]ou find an? (.-) on ', '[Yy]ou find (.-) on ', '[Oo]btained: (.-)%.', ' obtains? an? (.-) from ', ' obtains? an? (.-)%.', ' obtains? (.-)%.',
    '\'s? (.- effect wears off)', ' (is no longer .-)%.', '(was defeated by) ', '(falls to the ground)', ' readies (.-) on ', ' readies (.-)%.', ' starts casting (.-) on ',
    ' starts casting (.-)%.', ' casts (.-) on ', ' casts (.-)%.', ' uses an? (.-)%.', ' uses (.-) on ', ' uses (.-)%.' };
function A.suggest(l)
    local plain = l.plain or '';
    local _, t = A.who_what(l.ch, plain);
    local out = nil;
    if (A.SAID[l.ch]) then
        out = t:match('{([^}]+)}') or t;
    else
        t = no_stamp(plain);
        for _, pat in ipairs(GAMES) do
            out = t:match(pat);
            if (out ~= nil) then break; end
        end
        if (out == nil) then   -- the longest part with no name of the party's and no number in it
            local ok, names = pcall(function ()
                local p, n = AshitaCore:GetMemoryManager():GetParty(), { };
                for i = 0, 17 do if (i == 0 or p:GetMemberIsActive(i) ~= 0) then n[(p:GetMemberName(i) or ''):lower()] = true; end end
                return n;
            end);
            local best, run = '', '';
            for w in (t .. ' 0'):gmatch('%S+') do
                local bare = w:lower():gsub('[^%w]', '');
                if (bare == '' or bare:find('%d') or (ok and (names[bare] or names[bare:gsub('s$', '')]))) then
                    if (#run > #best) then best = run; end
                    run = '';
                else
                    run = (run == '') and w or (run .. ' ' .. w);
                    if (w:find('[%.!:;]$')) then if (#run > #best) then best = run; end run = ''; end
                end
            end
            out = (best ~= '') and best or t;
        end
        out = out:gsub('^[%d,]+%s+', ''):gsub('^[Tt]he%s+', '');
    end
    out = short(no_braces(out):gsub('^[^%w\128-\255]+', ''):gsub('[%s%.!%?,:;]+$', ''), 40);
    return out;
end

----------------------------------------------------------------------------------------------------
-- drawing: the parts of a row, shared by the page and the small window
----------------------------------------------------------------------------------------------------
local bufs = setmetatable({ }, { __mode = 'k' });
-- After "Add your own": the first new file in the folder is picked for that alert by itself. { a, known, done, no (what to say of files that can't play), bad (first failed try) }
local want = nil;
function A.add_own(a, done)
    want = { a = a, known = { }, done = done, no = { } };
    for _, it in ipairs(snd.list(true)) do want.known[it[1]] = true; end
    for _, f in ipairs(snd.odd()) do want.known[f] = true; end
    want.open = snd.open_dir();
end
local function own_tick()
    if (want == nil) then return; end
    for _, f in ipairs(snd.odd()) do
        if (not want.known[f]) then want.known[f], want.no[#want.no + 1] = true, ('%s can\'t play here: use an .mp3 or a .wav.'):format(f); end
    end
    if (os.clock() < (want.again or 0)) then return; end
    for _, it in ipairs(snd.list()) do
        if (not want.known[it[1]]) then
            if (A.try(it[1])) then
                local w = want;
                w.a.snd, want = it[1], nil;
                w.done(w.a);
                return;
            end
            want.bad = want.bad or os.clock();   -- (still being copied: tried again for a while)
            want.again = os.clock() + 0.5;
            if (os.clock() - want.bad > 3) then
                want.known[it[1]], want.bad = true, nil;
                want.no[#want.no + 1] = ('%s: %s'):format(it[2], snd.WHY[A.why[it[1]]] or snd.WHY.bad);
            end
            return;
        end
    end
end
-- under the alert that waits for a file
local function own_note(a)
    if (want == nil or want.a ~= a) then return; end
    W.warn(want.open and 'Put an .mp3 or .wav in the folder that just opened. It\'s picked here by itself.'
        or ('Put an .mp3 or .wav in this folder. It\'s picked here by itself: ' .. snd.dir()));
    for i = math.max(1, #want.no - 2), #want.no do W.warn(want.no[i]); end
    if (imgui.SmallButton('Open the folder again##al_again')) then want.open = snd.open_dir(); end
    imgui.SameLine();
    if (imgui.SmallButton('Never mind##al_never')) then want = nil; end
end
local function snd_combo(a, id, w, done)
    local none = a.snd == nil or a.snd == '';
    imgui.SetNextItemWidth(w);
    local open = imgui.BeginCombo('##al_snd' .. id, none and 'No sound' or snd.name(a.snd), ImGuiComboFlags_HeightLarge or 8);
    if (open) then
        if (imgui.Selectable('No sound##al_s0', none)) then a.snd = ''; done(a); end
        for i, it in ipairs(snd.list()) do
            if (i == #snd.BUILT + 1) then imgui.Separator(); end
            if (imgui.Selectable(('%s##al_s%d'):format(it[2], i), a.snd == it[1])) then a.snd = it[1]; A.try(a.snd); done(a); end
        end
        imgui.Separator();
        if (imgui.Selectable('Add your own...##al_own')) then A.add_own(a, done); end
        imgui.EndCombo();
    else W.hover('Its sound: picking one plays it. Add your own is the last in the list: any .mp3 or .wav.'); end
end
local function play_btn(a, id, size)
    local x, y = imgui.GetCursorScreenPos();
    local hit = imgui.Button('##al_play' .. id, { size, size });
    W.hover('Play it.');
    local off = a.snd == nil or a.snd == '';
    local r = size * 0.24;
    theme.DL.AddTriangleFilled(imgui.GetWindowDrawList(), { x + size / 2 - r * 0.8, y + size / 2 - r * 1.1 }, { x + size / 2 - r * 0.8, y + size / 2 + r * 1.1 },
        { x + size / 2 + r * 1.2, y + size / 2 }, off and theme.u32(110, 118, 126) or theme.u32(225, 230, 235));
    if (hit) then A.try(a.snd); end
end
local function where_text(a)
    if (type(a.where) ~= 'table') then
        for _, w in ipairs(WHERE) do if (w[1] == a.where) then return w[2]; end end
        return 'All chat';
    end
    local on, out = { }, { };
    for _, c in ipairs(a.where) do on[c] = true; end
    for _, g in ipairs(GROUPS) do if (on[g[2][1]] or (g[2][2] ~= nil and on[g[2][2]])) then out[#out + 1] = g[1]; end end
    return table.concat(out, ', ');
end
local function where_combo(a, id, w, done)
    if (a.kind ~= 'word') then
        imgui.AlignTextToFramePadding();
        imgui.TextDisabled(KINDS[a.kind][4]);
        W.hover(KINDS[a.kind][2]);
        return;
    end
    imgui.SetNextItemWidth(w);
    if (not imgui.BeginCombo('##al_wh' .. id, where_text(a), ImGuiComboFlags_HeightLarge or 8)) then
        W.hover('Where it listens. Game messages: drops, buffs wearing off, someone defeated, NPCs, everything the game writes.');
        return;
    end
    for _, it in ipairs(WHERE) do
        if (imgui.Selectable(it[2] .. '##al_w' .. it[1], a.where == it[1])) then a.where = it[1]; done(a); end
    end
    imgui.Separator();
    imgui.TextDisabled('Or only:');
    for gi, g in ipairs(GROUPS) do
        local at = { };
        if (type(a.where) == 'table') then for k, c in ipairs(a.where) do at[c] = k; end end
        local v = { at[g[2][1]] ~= nil };
        if (imgui.Checkbox(g[1] .. '##al_g' .. gi, v)) then
            local new = T{ };
            if (type(a.where) == 'table') then
                for _, c in ipairs(a.where) do if (c ~= g[2][1] and c ~= g[2][2]) then new[#new + 1] = c; end end
            end
            if (v[1]) then for _, c in ipairs(g[2]) do new[#new + 1] = c; end end
            a.where = (#new > 0) and new or 'all';
            done(a);
        end
    end
    imgui.EndCombo();
end
local function col_btn(a, id, size, done)
    local x, y = imgui.GetCursorScreenPos();
    local dl = imgui.GetWindowDrawList();
    local c, lit = (type(a.col) == 'table') and a.col or COLS[1], a.light ~= false;
    local hit = imgui.InvisibleButton('##al_col' .. id, { size, size });
    local hot = imgui.IsItemHovered();
    W.hover(lit and 'The light behind the line. Click to change it or turn it off.' or 'No light. Click to pick a color.');
    local p, q = { x + 1, y + 1 }, { x + size - 1, y + size - 1 };
    if (lit) then theme.DL.AddRectFilled(dl, p, q, theme.u32(c[1], c[2], c[3], 255), 3);
    else theme.DL.AddLine(dl, { x + 4, y + size - 4 }, { x + size - 4, y + 4 }, theme.u32(110, 118, 126), 1.5); end
    theme.DL.AddRect(dl, p, q, hot and theme.u32(255, 255, 255) or theme.u32(110, 118, 126), 3, 0, 1);
    if (hit) then imgui.OpenPopup('##al_pal' .. id); end
    if (not imgui.BeginPopup('##al_pal' .. id)) then return; end
    for i, k in ipairs(COLS) do
        if ((i - 1) % 4 ~= 0) then imgui.SameLine(); end
        if (imgui.ColorButton('##al_c' .. i, { k[1] / 255, k[2] / 255, k[3] / 255, 1 }, ImGuiColorEditFlags_NoTooltip or 64, { size * 1.3, size * 1.3 })) then
            a.col, a.light = T{ k[1], k[2], k[3], c[4] or ALPHA }, true;
            done(a);
            imgui.CloseCurrentPopup();
        end
    end
    local v = { (c[1] or 0) / 255, (c[2] or 0) / 255, (c[3] or 0) / 255, (c[4] or ALPHA) / 255 };
    local ch = imgui.ColorEdit4('##al_any' .. id, v, bit.bor(ImGuiColorEditFlags_NoInputs, ImGuiColorEditFlags_AlphaBar));
    if (ch) then
        a.col, a.light = T{ math.floor(v[1] * 255 + 0.5), math.floor(v[2] * 255 + 0.5), math.floor(v[3] * 255 + 0.5), math.floor(v[4] * 255 + 0.5) }, true;
    end
    if (W.released(ch)) then done(a); end
    imgui.SameLine();
    imgui.Text('Any color');
    if (imgui.Selectable('No light##al_dark' .. id, not lit)) then a.light = false; done(a); end
    imgui.EndPopup();
end
local function word_box(a, id, w, done)
    local b = bufs[a];
    if (b == nil) then b = { a.word }; bufs[a] = b; end
    imgui.SetNextItemWidth(w);
    local ch = imgui.InputText('##al_word' .. id, b, 64);
    if (W.released(ch)) then
        local t = trim(b[1]);
        if (t ~= '' and t ~= a.word) then a.word = t; done(a); end
        b[1] = a.word;
    end
    W.hover('What it listens for. Whole words; capitals don\'t matter.');
end

----------------------------------------------------------------------------------------------------
-- Settings > meebChat > Alerts
----------------------------------------------------------------------------------------------------
local new_buf = { '' };
local function edited() changed(); end
function A.page()
    if (cfg == nil) then return; end
    own_tick();
    local fs, fh = imgui.GetFontSize(), imgui.GetFrameHeight();
    local gap = fs * 0.4;
    W.section('Add an alert', 'A sound and a light when a word shows up in the chat: something someone says, an auto-translate phrase, or '
        .. 'any message of the game\'s own.');
    if (not H.on()) then W.warn('Alerts come from meebChat, and it\'s off. Turn it on: Window tab > Use meebChat.'); end
    local bw = W.button_w('Add alert');
    imgui.SetNextItemWidth(math.max(fs * 8, math.min(fs * 24, (imgui.GetContentRegionAvail() or fs * 30) - bw - gap)));
    local go = imgui.InputTextWithHint('##al_new', 'type a word, like an item or a mob', new_buf, 64, ImGuiInputTextFlags_EnterReturnsTrue);
    W.hover('Whole words; capitals don\'t matter. For the game\'s own words, right-click a line in meebChat > Make an alert from this line.');
    imgui.SameLine(0, gap);
    if (imgui.Button('Add alert##al_add') or go) then
        A.note = nil;
        if (trim(new_buf[1]) ~= '') then
            local note, ok = A.add_word(new_buf[1]);
            if (ok) then new_buf[1] = ''; else A.note = note; end
        end
    end
    if (A.note ~= nil) then W.warn(A.note); end
    W.warn('The game\'s own messages count too. Right-click a line in meebChat to make an alert from it.', true);
    local first = true;
    for _, k in ipairs(READY) do
        if (not A.has_kind(k)) then
            local text = '+ ' .. KINDS[k][1];
            if (not first) then
                imgui.SameLine(0, gap);
                if ((imgui.GetContentRegionAvail() or 0) < W.button_w(text)) then imgui.NewLine(); end
            end
            first = false;
            if (imgui.Button(text .. '##al_k_' .. k)) then A.add(k); end
            W.hover(KINDS[k][2] .. ' Click to add it.');
        end
    end

    W.section('Your alerts', 'A line that fits two of them takes the light and the sound of the upper one.');
    if (#cfg.alerts == 0 and A.gone == nil) then imgui.TextDisabled('None yet. Type a word above, or click a ready-made one.'); end
    local avail = imgui.GetContentRegionAvail() or fs * 34;
    local cw = math.min(fs * 9, math.max(fs * 6.5, avail * 0.21));
    local ww = math.max(fs * 6, avail - fh * 4 - cw * 2 - gap * 6);
    local gone = nil;
    if (#cfg.alerts > 0) then   -- the columns' names
        local x0 = imgui.GetCursorPosX() + fh * 2 + gap * 2;
        imgui.SetCursorPosX(x0);
        imgui.TextDisabled('Alert');
        imgui.SameLine(x0 + ww + gap);
        imgui.TextDisabled('Sound');
        imgui.SameLine(x0 + ww + cw + fh + gap * 3);
        imgui.TextDisabled('Listens to');
    end
    for i, a in ipairs(cfg.alerts) do
        local id = tostring(a):match('%w+$') .. i;
        local v = { a.on ~= false };
        if (imgui.Checkbox('##al_on' .. id, v)) then a.on = v[1]; edited(); end
        W.hover('On / off.');
        imgui.SameLine(0, gap);
        col_btn(a, id, fh, edited);
        imgui.SameLine(0, gap);
        local x = imgui.GetCursorPosX();
        if (a.kind == 'word') then word_box(a, id, ww, edited);
        else
            imgui.AlignTextToFramePadding();
            imgui.Text(KINDS[a.kind][1]);
            W.hover(KINDS[a.kind][2]);
        end
        imgui.SameLine(x + ww + gap);
        snd_combo(a, id, cw, edited);
        imgui.SameLine(0, gap);
        play_btn(a, id, fh);
        imgui.SameLine(0, gap);
        x = imgui.GetCursorPosX();
        where_combo(a, id, cw, edited);
        imgui.SameLine(x + cw + gap);
        if (imgui.Button('x##al_x' .. id, { fh, fh })) then gone = i; end
        W.hover('Remove it.');
        own_note(a);
        local why = a.snd ~= nil and A.why[a.snd] or nil;
        if (why ~= nil) then W.warn(snd.WHY[why] or snd.WHY.bad); end
    end
    if (gone ~= nil) then
        A.gone = { table.remove(cfg.alerts, gone), gone };
        if (want ~= nil and want.a == A.gone[1]) then want = nil; end
        edited();
    end
    if (A.gone ~= nil) then
        local a = A.gone[1];
        imgui.AlignTextToFramePadding();
        imgui.TextDisabled(('Removed: %s'):format((a.kind == 'word') and a.word or KINDS[a.kind][1]));
        imgui.SameLine(0, gap);
        if (imgui.Button('Put it back##al_undo')) then
            table.insert(cfg.alerts, math.min(A.gone[2], #cfg.alerts + 1), a);
            A.gone = nil;
            edited();
        end
    end

    W.section('Sounds', 'Every alert plays at the same volume. The first 10 seconds of a file play.');
    local got = W.choice_row('Volume', snd.VOLUMES, cfg.snd_vol, 'al_vol', W.col());
    if (got ~= nil) then
        cfg.snd_vol = got;
        edited();
        A.try((cfg.alerts[1] ~= nil and cfg.alerts[1].snd ~= '') and cfg.alerts[1].snd or 'word');
    end
    if (imgui.Button('Add your own sounds##al_dir')) then snd.open_dir(); end
    W.hover('Opens your sounds folder. Any .mp3 or .wav you put in it shows up in every alert\'s sound list. Updates never touch it.');
    imgui.SameLine(0, gap);
    imgui.AlignTextToFramePadding();
    imgui.TextDisabled('.mp3 and .wav');
    for i, f in ipairs(snd.odd()) do
        if (i <= 3) then W.warn(('%s can\'t play here: use an .mp3 or a .wav.'):format(f)); end
    end
    local m = { cfg.alert_mine == true };
    if (imgui.Checkbox('My own lines set off alerts too##al_mine', m)) then cfg.alert_mine = m[1]; edited(); end
    W.hover('Off: what you say or /echo yourself never does.');
end

----------------------------------------------------------------------------------------------------
-- meebChat's right-click menu > Make an alert from this line: a small window with the line's phrase filled in
----------------------------------------------------------------------------------------------------
local draft = nil;      -- { a, l, wn, open }
function A.from_line(l, wn)
    local a = A.make('word', A.suggest(l));
    a.where = A.SAID[l.ch] and 'all' or 'game';
    draft = { a = a, plain = no_stamp(l.plain or ''), wn = wn, open = true };
end
local function keep(a) if (draft == nil or draft.a ~= a) then changed(); end end   -- (a draft isn't on the list yet)
function A.popup(wn)
    if (draft == nil or draft.wn ~= wn) then return; end
    if (draft.open) then imgui.OpenPopup('##al_draft'); draft.open = nil; end
    if (not imgui.BeginPopup('##al_draft')) then
        if (want ~= nil and want.a == draft.a) then want = nil; end
        draft = nil;
        return;
    end
    own_tick();
    local fs, fh = imgui.GetFontSize(), imgui.GetFrameHeight();
    local gap, w = fs * 0.4, fs * 24;
    local a = draft.a;
    imgui.TextColored(W.accent(), 'New alert');
    imgui.PushTextWrapPos(imgui.GetCursorPosX() + w);
    imgui.TextDisabled((#draft.plain > 160) and (draft.plain:sub(1, 157) .. '...') or draft.plain);
    imgui.PopTextWrapPos();
    imgui.Text('Listen for');
    word_box(a, 'd', w, keep);
    col_btn(a, 'd', fh, keep);
    imgui.SameLine(0, gap);
    local cw = (w - fh * 2 - gap * 3) / 2;
    snd_combo(a, 'd', cw, keep);
    imgui.SameLine(0, gap);
    play_btn(a, 'd', fh);
    imgui.SameLine(0, gap);
    where_combo(a, 'd', cw, keep);
    own_note(a);
    if (a.snd ~= nil and A.why[a.snd] ~= nil) then W.warn(snd.WHY[A.why[a.snd]] or snd.WHY.bad); end
    local have = find('word', a.word) ~= nil;
    if (have) then W.warn('That one is on your list already.'); end
    if (imgui.Button('Add alert##al_dadd') and not have) then
        local t = trim((bufs[a] or { a.word })[1]);
        if (t ~= '') then a.word = t; end
        A.add(nil, nil, a);
        imgui.CloseCurrentPopup();
    end
    imgui.SameLine(0, gap);
    if (imgui.Button('Cancel##al_dno')) then imgui.CloseCurrentPopup(); end
    imgui.EndPopup();
end

return A;
