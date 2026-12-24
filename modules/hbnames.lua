--[[
* MeebUI hotbars: a slot's name when the whole name is wider than the slot (dev 12-24: 'Savag', 'Leade' said nothing;
* names without vowels, 'Brsrk', were no better: "Whole words, smaller text"). The text may shrink to N.MIN of its size;
* the first of these that fits then and that no other slot of the bar shows:
*   the whole name; for a kind of thing (KIND: songs, dances, arts), its first letter and the kind, as the dev labels
*   their own bars (HSamba, HMarch, MBallad; dev's shots 12-24); the word players use (KNOWN: Savage, Reso); its first
*   word (Berserk, Fighter, Random); a short first word's letter with the second (LCycle); the initials players use; its
*   second word; its start up to a syllable (Troub, Invinc), as players clip Reso, Tact; its initials.
* Text the player typed never comes here (hotbar.lua get_info: typed): only smaller, then cut. The hover has the whole name.
*
* KNOWN: only short names read on these pages, longest first:
*   COR: ffxiah.com node/326, topic/52018 p89 (Leaden, Savage, SB, LS, WF, QD, PR, RD, CC, WC, TS, Crooked, SAM, Chaos)
*   RNG: node/365 (TF, WF, LS, FA, HS). THF: bg-wiki Community_Thief_Guide (SA, TA, Rudra's, Mandalic)
*   DNC: node/373 (RF, BF, CF, NFR, SD, PK, Rudra). WAR: topic/45318, 35200 (UF, Ukko, KJ, Justice, Metatron, Steel, MS, WC)
*   DRK: topic/35174 p160 (Reso, Torc, Cata, Tact, SAM). RUN: topic/37086 p180 (Reso, Dimi, OFA)
*   MNK: topic/36705 p309 (VS, Smite, HF, RF, TK, FW, Shijin). WHM: topic/47489 p4 (BH, MB, Hexa, Misery)
*   BLU: bg-wiki Azure_Tomes (CDC, Chant, CA, P.Embrace). SAM: bg-wiki Samurai_Guide_by_Bippin, topic/46135 (Fudo, Yuki,
*   the word after 'Tachi:'). RDM: topic/49688 p71 (Sabo, Spont, ES). GEO: topic/41358 p20 (BoG, Lasting, Ecliptic)
*   DRG: bg-wiki Community_Dragoon_Guide (Camlann, Drakes). BRD: topic/35597 p63, bg-wiki Obamiwannabuffya (HM, SV, Lullaby, the
*   song's kind alone). All: horizonffxi.wiki terms (Voke, RR)
*
* Words left out because the icon says them: 'Tachi: ', 'Blade: ', Roll, Maneuver, the Shot of an element's Quick Draw.
* 'Absorb-TP', 'Teleport-Holla': the end stays whole (Abs-TP, T-Holla). 'Utsusemi: Ni': Utsu2 (Ichi / Ni / San: 1 / 2 / 3).
* A tier (Haste II) is the slot's badge; where the badge isn't up it is a number on the end, as players write Haste2.
--]]

local N = {};
N.MIN = 0.57;   -- the smallest a name's text gets, of its own size (one long word)
N.MID = 0.7;    -- the smallest for a name of several words: under it the short form, larger, reads better

local KNOWN = {
    -- weapon skills
    ['Savage Blade'] = { 'Savage', 'SB' }, ['Leaden Salute'] = { 'Leaden' },
    ['Wildfire'] = { 'WF' }, ['Trueflight'] = { 'TF' }, ['Flaming Arrow'] = { 'FA' },
    ['Aeolian Edge'] = { 'Aeolian' }, ['Rudra\'s Storm'] = { 'Rudra' }, ['Mandalic Stab'] = { 'Mandalic' },
    ['Pyrrhic Kleos'] = { 'PK' }, ['Ukko\'s Fury'] = { 'Ukko', 'UF' }, ['King\'s Justice'] = { 'Justice', 'KJ' },
    ['Metatron Torment'] = { 'Metatron' }, ['Resolution'] = { 'Reso' }, ['Torcleaver'] = { 'Torc' },
    ['Catastrophe'] = { 'Cata' }, ['Dimidiation'] = { 'Dimi' }, ['Victory Smite'] = { 'Smite', 'VS' },
    ['Howling Fist'] = { 'HF' }, ['Raging Fists'] = { 'RF' }, ['Tornado Kick'] = { 'TK' }, ['Shijin Spiral'] = { 'Shijin' },
    ['Hexa Strike'] = { 'Hexa' },
    ['Chant du Cygne'] = { 'Chant', 'CDC' }, ['Tachi: Yukikaze'] = { 'Yukikaze', 'Yuki' },
    ['Camlann\'s Torment'] = { 'Camlann' }, ['Drakesbane'] = { 'Drakes' },
    -- job abilities
    ['Quick Draw'] = { 'QD' }, ['Phantom Roll'] = { 'PR' }, ['Random Deal'] = { 'RD' }, ['Cutting Cards'] = { 'CC' },
    ['Crooked Cards'] = { 'Crooked' },
    ['Samurai Roll'] = { 'SAM' }, ['Tactician\'s Roll'] = { 'Tact' }, ['Chaos Roll'] = { 'Chaos' },
    ['Sneak Attack'] = { 'SA' }, ['Trick Attack'] = { 'TA' }, ['Provoke'] = { 'Voke' },
    ['No Foot Rise'] = { 'NFR' }, ['Mighty Strikes'] = { 'MS' }, ['Warrior\'s Charge'] = { 'WC' },
    ['One for All'] = { 'OFA' }, ['Footwork'] = { 'FW' }, ['Afflatus Misery'] = { 'Misery' },
    ['Saboteur'] = { 'Sabo' }, ['Spontaneity'] = { 'Spont' }, ['Blaze of Glory'] = { 'BoG' },
    ['Lasting Emanation'] = { 'Lasting' }, ['Ecliptic Attrition'] = { 'Ecliptic' }, ['Soul Voice'] = { 'SV' },
    ['Plenilune Embrace'] = { 'P.Embrace' }, ['Reraise'] = { 'RR' },
    ['Double-Up'] = { 'Double' }, ['Naturalist\'s Roll'] = { 'Natural' },   -- (whole words, not abbreviations)
};

local ELEMENT = { Fire = true, Ice = true, Wind = true, Earth = true, Thunder = true, Water = true, Light = true, Dark = true };
-- the last word of these says what it is, the first which one: 'HLullaby', 'DArts'
local KIND = {};
for k in ('Lullaby March Minuet Minne Ballad Madrigal Prelude Etude Carol Threnody Requiem Elegy Mambo Mazurka Paeon Finale '
    .. 'Virelai Nocturne Gavotte Aubade Pastoral Fantasia Operetta Capriccio Round Sirvente Dirge Scherzo Hymnus Samba Waltz '
    .. 'Step Jig Flourish Dance Circle Arts Seal Jump Stand Shot Card Resort Affinity Halo Boon'):gmatch('%a+') do KIND[k] = true; end
local SMALL = { of = true, the = true, du = true, de = true, ['for'] = true };
local NUM = { Ichi = '1', Ni = '2', San = '3' };
local ROMAN = { I = '1', II = '2', III = '3', IV = '4', V = '5', VI = '6', VII = '7', VIII = '8', IX = '9', X = '10' };

-- name (without its tier) as short as the slot needs. fits(s): s fits at the smallest text. used: names on the bar
-- already, [text] = whose; key: whose this one is. big(s) / mid(s): s fits at the full text size / at N.MID. nil: nothing fits.
function N.short(name, fits, used, key, big, mid)
    local function ok(s) return s ~= nil and s ~= '' and fits(s) and (used == nil or used[s] == nil or used[s] == key); end
    -- 'Fire Shot', 'Ninja Roll': the icon says the rest, so the one word large rather than both small
    local plain = name:match('^(%S+) Roll$') or name:match('^(%S+) Maneuver$') or name:match('^Tachi: (.+)$') or name:match('^Blade: (.+)$');
    local e = name:match('^(%a+) Shot$');
    plain = (plain ~= nil) and plain or (e ~= nil and ELEMENT[e]) and e or nil;
    local room = big;
    if (plain == nil) then room = name:find('[ %-]') and mid or nil; end
    if (ok(name) and (room == nil or room(name))) then return name; end
    if (name:find('[\128-\255]')) then return nil; end   -- not plain letters: cut as it is
    local known = KNOWN[name] or {};
    local one, kind = name:match('^(%u)[%a\'.]* (%a+)$');
    if (one ~= nil and KIND[kind] and not (e ~= nil and ELEMENT[e]) and ok(one .. kind)) then return one .. kind; end
    for _, s in ipairs(known) do if (#s > 3 and ok(s)) then return s; end end

    local base = name:gsub('%s*%b()%s*$', ''):gsub('\'s?%f[%A]', '');   -- 'Apururu (UC)', "Fighter's Roll"
    if (base == '') then base = name; end
    local head, t = base:match('^(%a+): (%a+)$');
    if (head ~= nil and NUM[t]) then   -- ninjutsu
        if (ok(head .. NUM[t])) then return head .. NUM[t]; end
        for k = 4, 1, -1 do if (ok(head:sub(1, k) .. NUM[t])) then return head:sub(1, k) .. NUM[t]; end end
        return nil;
    end
    if (head ~= nil) then   -- 'Tachi: Fudo'; 'Addendum: White'
        if (ok(t)) then return t; end
        base = (head == 'Tachi' or head == 'Blade') and t or (head .. ' ' .. t);
    end
    local el = base:match('^(%a+) Shot$');
    base = base:match('^(%S+) Roll$') or base:match('^(%S+) Maneuver$') or (el ~= nil and ELEMENT[el] and el) or base;
    local a, b = base:match('^(%a+)%-(%S+)$');
    if (a ~= nil) then   -- 'Absorb-TP'
        if (mid == nil or mid(base)) then if (ok(base)) then return base; end end
        for _, s in ipairs({ a:sub(1, 3) .. '-' .. b, a:sub(1, 1) .. '-' .. b, a:sub(1, 1) .. b }) do if (ok(s)) then return s; end end
        for k = #b - 1, 1, -1 do local s = a:sub(1, 1) .. '-' .. b:sub(1, k); if (ok(s)) then return s; end end
    end

    local w = {};
    for x in base:gsub('[:.]', ''):gmatch('%S+') do w[#w + 1] = x; end
    local first, last = w[1] or base, w[#w];
    if ((#w == 1 or #first > 4) and ok(first)) then return first; end
    for _, s in ipairs(known) do if (ok(s)) then return s; end end
    local ini = '';
    if (#w > 1) then
        local two = first .. ' ' .. w[2]:sub(1, 1);
        if (#w == 2 and #first <= 4 and ok(first:sub(1, 1) .. last)) then return first:sub(1, 1) .. last; end
        if (#w == 2 and #first <= 4 and ok(two)) then return two; end
        if (ok(first)) then return first; end
        if (#last > 2 and ok(last)) then return last; end
        if (ok(two)) then return two; end
        for i, x in ipairs(w) do ini = ini .. ((i > 1 and SMALL[x]) and x:sub(1, 1) or x:sub(1, 1):upper()); end
    end
    -- its start: 5 or 6 letters to the end of a syllable (before a vowel), 7, 4; then any
    for _, k in ipairs({ 6, 5, 7, 4 }) do
        if (k < #first and first:sub(k, k):find('[^aeiouAEIOU]') and first:sub(k + 1, k + 1):find('[aeiou]') and ok(first:sub(1, k))) then
            return first:sub(1, k);
        end
    end
    for k = #first - 1, 3, -1 do if (ok(first:sub(1, k))) then return first:sub(1, k); end end
    if (#w > 1 and ok(ini)) then return ini; end
    for k = 2, 1, -1 do if (ok(first:sub(1, k))) then return first:sub(1, k); end end
    return nil;
end

-- s (a slot's name) with its tier in it, s cut to make room: 'II', or 'I' / 'G' for Indi- / Geo-
local function with_tier(s, name, tier, ok)
    local geo = (tier == 'I' or tier == 'G');
    local whole = geo and (((tier == 'I') and 'Indi-' or 'Geo-') .. name) or (name .. ' ' .. tier);
    if (ok(whole)) then return whole; end
    for k = #s, 1, -1 do
        local x = geo and (tier .. '-' .. s:sub(1, k)) or (s:sub(1, k):gsub('%s+$', '') .. (ROMAN[tier] or tier));
        if (ok(x)) then return x; end
    end
    return nil;
end
N.with_tier = with_tier;

------------------------------------------------------------
-- A BAR'S NAMES: worked out when a slot, the slot size or the text size changes, not every frame
------------------------------------------------------------
local B = {};   -- bar id -> { i = { [n] = info }, txt, alt, twin, solo, w, fs, f, dirty, max }

-- cut(s): s cut to the slot, fits(s) as above
local function work_out(st, fits, cut, big, mid)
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
            local s = N.short(i.label, fits, used, i.label, big, mid) or cut(i.label);
            used[s], st.txt[n] = i.label, s;
        end
    end
    for n = 1, st.max do
        local i = st.i[n];
        if (i ~= nil and not i.typed and i.tier ~= nil) then
            local key = i.label .. '\0' .. i.tier;
            local s = with_tier(st.txt[n], i.label, i.tier, function (x) return fits(x) and (used[x] == nil or used[x] == key); end);
            if (s ~= nil) then used[s], st.alt[n], st.twin[n] = key, s, twin[i.label]; end
        end
    end
end

-- Slot n's text on bar id. i: its info (label, tier, typed). tier_in: nil: the tier's badge is up; 'twin': it isn't
-- now (a recast runs), so the tier is in the name when another tier of the same action is on the bar; 'always': the slot
-- has no picture and never a badge. w, fs: the room and the text size; frame: the frame's number.
function N.slot(id, n, i, w, fs, frame, tier_in, fits, cut, big, mid)
    local st = B[id];
    if (st == nil) then st = { i = {}, txt = {}, alt = {}, twin = {}, solo = {}, max = 0 }; B[id] = st; end
    if (st.w ~= w or st.fs ~= fs) then st.w, st.fs, st.solo, st.txt, st.alt, st.dirty, st.f = w, fs, {}, {}, {}, true, frame; end
    if (st.i[n] ~= i) then
        st.i[n], st.txt[n], st.alt[n], st.dirty, st.f = i, nil, nil, true, frame;
        if (n > st.max) then st.max = n; end
    elseif (st.dirty and st.f ~= frame) then   -- the frame after the change: every slot is in
        st.dirty = false;
        work_out(st, fits, cut, big, mid);
    end
    if (tier_in ~= nil and st.alt[n] ~= nil and (tier_in == 'always' or st.twin[n])) then return st.alt[n]; end
    if (st.txt[n] ~= nil) then return st.txt[n]; end
    if (i.typed) then return cut(i.label); end
    local t = (tier_in == 'always') and i.tier or nil;
    local key = i.label .. (t or '');
    local s = st.solo[key];   -- the one frame before: as if alone on the bar
    if (s == nil) then s = N.short(i.label, fits, nil, nil, big, mid) or cut(i.label); s = t and with_tier(s, i.label, t, fits) or s; st.solo[key] = s; end
    return s;
end
-- slot n is empty now
function N.gone(id, n)
    local st = B[id];
    if (st ~= nil and st.i[n] ~= nil) then st.i[n], st.txt[n], st.alt[n], st.dirty = nil, nil, nil, true; end
end

return N;
