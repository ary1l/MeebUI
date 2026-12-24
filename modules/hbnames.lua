--[[
* MeebUI hotbars: a slot's name when the whole name is wider than the slot (dev 12-24: 'Savag', 'Leade' said nothing).
* In order, the first that fits and that no other slot of the bar shows:
*   the whole name; the names players use (KNOWN); one built by the rule below; the name cut, as the last step.
* A name the player typed never comes here (hotbar.lua get_info: own). The slot's hover has the whole name.
*
* KNOWN: only short names read on these pages, longest first:
*   COR: ffxiah.com node/326, topic/52018 p89 (Leaden, Savage, SB, LS, WF, QD, PR, RD, CC, WC, TS, Crooked, SAM, Chaos)
*   RNG: node/365 (TF, WF, LS, FA, HS). THF: bg-wiki Community_Thief_Guide (SA, TA, Rudra's, Mandalic)
*   DNC: node/373 (RF, BF, CF, NFR, SD, PK, Rudra). WAR: topic/45318, 35200 (UF, Ukko, KJ, Justice, Metatron, Steel, MS, WC)
*   DRK: topic/35174 p160 (Reso, Torc, Cata, Tact, SAM). RUN: topic/37086 p180 (Reso, Dimi, OFA)
*   MNK: topic/36705 p309 (VS, Smite, HF, RF, TK, FW, Shijin). WHM: topic/47489 p4 (BH, MB, Hexa, Misery)
*   BLU: bg-wiki Azure_Tomes (CDC, Chant, CA, P.Embrace). SAM: bg-wiki Samurai_Guide_by_Bippin, topic/46135 (Fudo, Yuki,
*   the word after 'Tachi:'). RDM: topic/49688 p71 (Sabo, Spont, ES). GEO: topic/41358 p20 (BoG, Lasting, Ecliptic)
*   DRG: bg-wiki Community_Dragoon_Guide (Camlann, Drakes). BRD: topic/35597 p63, bg-wiki Obamiwannabuffya (HM, SV, the
*   song's kind alone). WHM / all: horizonffxi.wiki terms (Voke, RR, SS)
*
* The rule:
*   'Tachi: ' and 'Blade: ' go, and what the icon says: Roll, the element Quick Draw's Shot, Maneuver.
*   One word: vowels go from the right (never the first letter), then a silent last e, doubled letters, the first vowel:
*     Berserk -> Brsrk, Leaden -> Leadn (as the game's own 'Ltng.', 'Fd.'). Still too wide: its start, as players say
*     Reso, Dimi, Tact; a spell's -ga / -ja / -ra / -na stays on the end.
*   Two words: the first whole and the start of the second (HighJ, DarkA); a long first one: 3 letters + 2 (DivSl).
*   Three or more: their initials (of, the, du small).
*   'Absorb-TP', 'Utsusemi: Ni': the end stays whole (AbsTP); Ichi / Ni / San as 1 / 2 / 3.
*   A tier (Haste II) is the slot's badge; where the badge isn't up it is a number on the end, as players write Haste2.
--]]

local N = {};

local KNOWN = {
    -- weapon skills
    ['Savage Blade'] = { 'Savage', 'SB' }, ['Leaden Salute'] = { 'Leaden' }, ['Last Stand'] = { 'LS' },
    ['Wildfire'] = { 'WF' }, ['Trueflight'] = { 'TF' }, ['Flaming Arrow'] = { 'FA' }, ['Hot Shot'] = { 'HS' },
    ['Aeolian Edge'] = { 'Aeolian' }, ['Rudra\'s Storm'] = { 'Rudra' }, ['Mandalic Stab'] = { 'Mandalic' },
    ['Pyrrhic Kleos'] = { 'PK' }, ['Ukko\'s Fury'] = { 'Ukko', 'UF' }, ['King\'s Justice'] = { 'Justice', 'KJ' },
    ['Metatron Torment'] = { 'Metatron' }, ['Resolution'] = { 'Reso' }, ['Torcleaver'] = { 'Torc' },
    ['Catastrophe'] = { 'Cata' }, ['Dimidiation'] = { 'Dimi' }, ['Victory Smite'] = { 'Smite', 'VS' },
    ['Howling Fist'] = { 'HF' }, ['Raging Fists'] = { 'RF' }, ['Tornado Kick'] = { 'TK' }, ['Shijin Spiral'] = { 'Shijin' },
    ['Black Halo'] = { 'BH' }, ['Mystic Boon'] = { 'MB' }, ['Hexa Strike'] = { 'Hexa' },
    ['Chant du Cygne'] = { 'Chant', 'CDC' }, ['Tachi: Yukikaze'] = { 'Yukikaze', 'Yuki' },
    ['Camlann\'s Torment'] = { 'Camlann' }, ['Drakesbane'] = { 'Drakes' },
    -- job abilities
    ['Quick Draw'] = { 'QD' }, ['Phantom Roll'] = { 'PR' }, ['Random Deal'] = { 'RD' }, ['Cutting Cards'] = { 'CC' },
    ['Wild Card'] = { 'WC' }, ['Triple Shot'] = { 'TS' }, ['Crooked Cards'] = { 'Crooked' },
    ['Samurai Roll'] = { 'SAM' }, ['Tactician\'s Roll'] = { 'Tact' }, ['Chaos Roll'] = { 'Chaos' },
    ['Sneak Attack'] = { 'SA' }, ['Trick Attack'] = { 'TA' }, ['Provoke'] = { 'Voke' },
    ['Reverse Flourish'] = { 'RF' }, ['Building Flourish'] = { 'BF' }, ['Climactic Flourish'] = { 'CF' },
    ['No Foot Rise'] = { 'NFR' }, ['Saber Dance'] = { 'SD' }, ['Mighty Strikes'] = { 'MS' }, ['Warrior\'s Charge'] = { 'WC' },
    ['One for All'] = { 'OFA' }, ['Footwork'] = { 'FW' }, ['Afflatus Misery'] = { 'Misery' }, ['Chain Affinity'] = { 'CA' },
    ['Saboteur'] = { 'Sabo' }, ['Spontaneity'] = { 'Spont' }, ['Elemental Seal'] = { 'ES' }, ['Blaze of Glory'] = { 'BoG' },
    ['Lasting Emanation'] = { 'Lasting' }, ['Ecliptic Attrition'] = { 'Ecliptic' }, ['Soul Voice'] = { 'SV' },
    -- spells
    ['Honor March'] = { 'HM' }, ['Knight\'s Minne'] = { 'Minne' }, ['Valor Minuet'] = { 'Minuet' },
    ['Mage\'s Ballad'] = { 'Ballad' }, ['Adventurer\'s Dirge'] = { 'Dirge' }, ['Foe Sirvente'] = { 'Sirvente' },
    ['Sentinel\'s Scherzo'] = { 'Scherzo' }, ['Plenilune Embrace'] = { 'P.Embrace' }, ['Reraise'] = { 'RR' },
    ['Stoneskin'] = { 'SS' },
};

local ELEMENT = { Fire = true, Ice = true, Wind = true, Earth = true, Thunder = true, Water = true, Light = true, Dark = true };
local SMALL = { of = true, the = true, du = true, de = true, ['for'] = true };
local NUM = { Ichi = '1', Ni = '2', San = '3' };
local ROMAN = { I = '1', II = '2', III = '3', IV = '4', V = '5', VI = '6', VII = '7', VIII = '8', IX = '9', X = '10' };
local V = '[aeiouAEIOU]';

-- w's letters taken out one at a time until it is n long (nil: the first vowel's turn came and it is still longer)
local function squeeze(w, n)
    while (#w > n) do
        local first = w:find(V) or 1;
        local cut = nil;
        for i = #w - 1, math.max(first + 1, 2), -1 do if (w:sub(i, i):find(V)) then cut = i; break; end end
        if (cut == nil and w:find('[^aeiou]e$') and first < #w) then cut = #w; end
        if (cut == nil) then
            for i = #w, 2, -1 do if (w:sub(i, i) == w:sub(i - 1, i - 1):lower()) then cut = i; break; end end
        end
        if (cut == nil and first > 1 and first < #w and w:sub(first, first):find(V)) then cut = first; end
        if (cut == nil) then return nil, w; end
        w = w:sub(1, cut - 1) .. w:sub(cut + 1);
    end
    return w;
end
N.squeeze = squeeze;

-- one word in n letters
local function word(w, n)
    if (#w <= n) then return w; end
    local s, left = squeeze(w, n);
    if (s ~= nil) then return s; end
    local stem, tail = w:match('^(%a+)([gjrn]a)$');
    if (stem ~= nil and n >= 4 and w:sub(1, 3) ~= 'Bar') then   -- (Barblizzara: Barbl)
        local _, l = squeeze(stem, 0);
        return (l or stem):sub(1, n - 2) .. tail;
    end
    -- its start; one or two letters: from what is left of it (Blade -> Bl, Seal -> Sl)
    return ((n <= 2) and left or w):sub(1, n);
end
-- a first word in 3 letters: its start when that closes on a consonant (Sav, Div), else squeezed (Elm, Dbl)
local function three(w)
    if (#w <= 3) then return w; end
    if (not w:sub(3, 3):find(V)) then return w:sub(1, 3); end
    local s, left = squeeze(w, 3);
    return s or left:sub(1, 3);
end

-- The rule's names for name in at most n letters, best first. over: n is one more than should fit.
-- Returns a name's initials (nil for one word).
local function built(name, n, out, over)
    local function add(s) if (s ~= nil and s ~= '' and #s <= n) then out[#out + 1] = s; end end
    local base = name:gsub('%s*%b()%s*$', ''):gsub('\'s?%f[%A]', '');   -- 'Apururu (UC)', "Fighter's Roll"
    if (base == '') then base = name; end
    -- ninjutsu: the tier as a number
    local nin, t = base:match('^(%a+): (%a+)$');
    if (nin ~= nil and NUM[t]) then
        add(nin .. ' ' .. t);
        add(word(nin, n - 1) .. NUM[t]);
        return;
    end
    if (nin == 'Tachi' or nin == 'Blade') then base = t; end
    if (base == t) then nin = nil; end
    base = base:gsub('[:.]', '');
    local one = base:match('^(%S+) Roll$') or base:match('^(%S+) Maneuver$');
    local el = base:match('^(%a+) Shot$');
    if (el ~= nil and ELEMENT[el]) then one = el; end
    if (one ~= nil) then add(word(one, n)); end
    -- 'Absorb-TP', 'Teleport-Holla', 'Double-Up'
    local a, b = base:match('^(%a+)%-(%S+)$');
    if (a ~= nil) then
        if (#b + 3 <= n) then add(word(a, n - #b) .. b); end
        for k = 3, 1, -1 do add(((k == 3) and three(a) or a:sub(1, k)) .. b); end
        if (n >= 3) then add(a:sub(1, 1) .. word(b, n - 1)); end
        return;
    end
    local w = {};
    for x in base:gmatch('%S+') do w[#w + 1] = x; end
    if (#w == 1) then add(word(w[1], n)); return; end
    add(table.concat(w, ''));
    if (#w == 2) then
        local f, s = w[1], w[2];
        if (nin ~= nil and n >= 5) then add(three(f) .. word(s, n - #three(f))); end   -- 'Addendum: White'
        if (#f <= n) then add(f .. ((n > #f) and word(s, n - #f) or '')); end
        if (n >= 5) then
            local k = (n >= 7) and word(f, n - 3) or three(f);
            add(k .. word(s, n - #k));
        end
        if (n >= 4 and not over) then local h = math.floor(n / 2); add(f:sub(1, h) .. word(s, n - h)); end
    end
    local ini = '';
    for i, x in ipairs(w) do ini = ini .. ((i > 1 and SMALL[x:lower()] and x == x:lower()) and x:sub(1, 1) or x:sub(1, 1):upper()); end
    return ini;
end

-- name (without its tier) as short as the slot needs. fits(s): s is not wider than the slot. used: names on the bar
-- already, [text] = whose. key: whose this one is. tier: wanted in the name (the badge isn't up): 'II', or 'I' / 'G' for
-- Indi- / Geo-. nil: nothing fits.
function N.short(name, fits, used, key, tier)
    local geo = (tier == 'I' or tier == 'G');
    local num = (tier and not geo) and (ROMAN[tier] or tier) or '';
    local extra = geo and 2 or #num;
    local function dress(s) return geo and (tier .. '-' .. s) or (s .. num); end
    local function ok(s) return s ~= '' and fits(s) and (used == nil or used[s] == nil or used[s] == key); end
    local whole = (tier == nil) and name or geo and (((tier == 'I') and 'Indi-' or 'Geo-') .. name) or (name .. ' ' .. tier);
    if (ok(whole)) then return whole; end
    if (name:find('[\128-\255]')) then return nil; end   -- not plain letters: cut as it is
    -- how many letters fit (by the digit's width: letters differ a little, each name is measured before it is taken)
    local n = 0;
    while (n < #name + 4 and fits(('0'):rep(n + 1))) do n = n + 1; end
    local known, late = KNOWN[name] or {}, nil;
    for _, s in ipairs(known) do
        if (ok(dress(s))) then
            if (#s > 4 or n < 8) then return dress(s); end
            late = late or dress(s);   -- room for more than that
        end
    end
    local ini = nil;
    local function try(room, over)   -- room: letters beside the tier
        if (room < 1) then return nil; end
        local list = {};
        for _, s in ipairs(known) do if (#s > room and room >= 3) then list[#list + 1] = word(s, room); end end
        ini = built(name, room, list, over) or ini;
        for _, s in ipairs(list) do if (ok(dress(s))) then return dress(s); end end
        return nil;
    end
    local top = n - extra;
    local s = try(top + 1, true) or try(top);   -- (narrow letters may let one more in)
    if (s ~= nil) then return s; end
    if (late ~= nil) then return late; end
    if (ini ~= nil and ok(dress(ini))) then return dress(ini); end
    for m = top - 1, 1, -1 do
        s = try(m);
        if (s ~= nil) then return s; end
    end
    return nil;
end

------------------------------------------------------------
-- A BAR'S NAMES: worked out when a slot, the slot size or the text size changes, not every frame
------------------------------------------------------------
local B = {};   -- bar id -> { i = { [n] = info }, txt, alt, twin, solo, w, fs, f, dirty, max }

-- cut(s): s cut to the slot, fits(s) as above
local function work_out(st, fits, cut)
    local used, tiers, twin = {}, {}, {};
    for n = 1, st.max do
        local i = st.i[n];
        if (i ~= nil) then
            if (i.typed) then used[cut(i.label)] = i.label; end   -- typed names keep theirs: the others go round them
            local t = i.tier or '';
            if (tiers[i.label] ~= nil and tiers[i.label] ~= t) then twin[i.label] = true; end
            tiers[i.label] = t;
        end
    end
    for n = 1, st.max do
        local i = st.i[n];
        st.txt[n], st.alt[n], st.twin[n] = nil, nil, nil;
        if (i ~= nil and i.typed) then st.txt[n] = cut(i.label);
        elseif (i ~= nil) then
            local s = N.short(i.label, fits, used, i.label) or cut(i.label);
            used[s], st.txt[n] = i.label, s;
        end
    end
    for n = 1, st.max do
        local i = st.i[n];
        if (i ~= nil and not i.typed and i.tier ~= nil) then
            local key = i.label .. '\0' .. i.tier;
            local s = N.short(i.label, fits, used, key, i.tier);
            if (s ~= nil) then used[s], st.alt[n], st.twin[n] = key, s, twin[i.label]; end
        end
    end
end

-- Slot n's text on bar id. i: its info (label, tier, typed). tier_in: nil: the tier's badge is up; 'twin': it isn't
-- now (a recast runs), so the tier is in the name when another tier of the same action is on the bar; 'always': the slot
-- has no picture and never a badge. w, fs: the room and the text size; frame: the frame's number.
function N.slot(id, n, i, w, fs, frame, tier_in, fits, cut)
    local st = B[id];
    if (st == nil) then st = { i = {}, txt = {}, alt = {}, twin = {}, solo = {}, max = 0 }; B[id] = st; end
    if (st.w ~= w or st.fs ~= fs) then st.w, st.fs, st.solo, st.txt, st.alt, st.dirty, st.f = w, fs, {}, {}, {}, true, frame; end
    if (st.i[n] ~= i) then
        st.i[n], st.txt[n], st.alt[n], st.dirty, st.f = i, nil, nil, true, frame;
        if (n > st.max) then st.max = n; end
    elseif (st.dirty and st.f ~= frame) then   -- the frame after the change: every slot is in
        st.dirty = false;
        work_out(st, fits, cut);
    end
    if (tier_in ~= nil and st.alt[n] ~= nil and (tier_in == 'always' or st.twin[n])) then return st.alt[n]; end
    if (st.txt[n] ~= nil) then return st.txt[n]; end
    if (i.typed) then return cut(i.label); end
    local t = (tier_in == 'always') and i.tier or nil;
    local key = i.label .. (t or '');
    local s = st.solo[key];   -- the one frame before: as if alone on the bar
    if (s == nil) then s = N.short(i.label, fits, nil, nil, t) or cut(i.label); st.solo[key] = s; end
    return s;
end
-- slot n is empty now
function N.gone(id, n)
    local st = B[id];
    if (st ~= nil and st.i[n] ~= nil) then st.i[n], st.txt[n], st.alt[n], st.dirty = nil, nil, nil, true; end
end

return N;
