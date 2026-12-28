--[[
* MeebUI: combat sounds (dev 12-28): a sound when something happens in a fight. Every moment is off until it is ticked on
* Settings > Combat sounds, and has its own sound and whose moments count.
*
* Read from the packets only, never from the chat, so chat filters don't matter:
*   0x028 (modules/action.lua; atom0s XiPackets world/server/0x0028): the actor, cmd_no, cmd_arg, and per target the results
*         (value, message, `bit`: 0x04 = "Magic Burst!" put before another message, Lunge and Swipe)
*   0x029 (XiPackets world/server/0x0029): who was defeated: 6 '<actor> defeats <target>', 97 '<target> was defeated by <actor>',
*         20 '<target> falls to the ground'
* Message ids: the game's own texts (ROM/27/72.DAT), read in Windower's action_messages and LandSandBoat's msg_basic, which agree.
*
* One sound at a time (Windows' PlaySound cuts the one before): a packet plays one sound at most, the rarest thing in it; the
* same or a commoner moment waits cfg.gap seconds, and a commoner one doesn't cut a rarer one short (HOLD). A KO is heard at once.
* A chat alert (tells, words) is never cut off: nothing here plays until it is over. An alert may cut off a combat sound.
* The files are read ahead (M.prep), not as a hit lands. With nothing ticked no packet is looked at (M.on).
--]]

local bit   = require('bit');
local imgui = require('imgui');
local settings = require('settings');
local W     = require('modules/widgets');
local theme = require('modules/theme');
local snd   = require('modules/chatsnd');
local copypath = require('modules/copypath');
local parse_action = require('modules/action');
local dupes = require('modules/dupes');
local acts  = require('modules/acts');

local M = { };
local ME, PARTY, ALLIANCE = 1, 2, 3;
local HOLD = 1.0;            -- a commoner moment leaves a rarer one this long, seconds
local cfg = nil;

-- each moment: how rare (the higher is heard when two come at once), its first sound, whose (nil: always yours)
local KINDS = {
    ko      = { 9, 'bell',   PARTY },
    sp      = { 8, 'tell',   PARTY },
    bust    = { 8, 'drop',   ME },
    warp    = { 7, 'harp' },
    kill    = { 6, 'triple', PARTY },
    burst   = { 5, 'harp',   ME },
    ws_miss = { 5, 'drop',   ME },
    ws      = { 4, 'triple', ME },
    hurt    = { 4, 'bell',   ME },
    drain   = { 3, 'word',   ME },
    heal    = { 3, 'word',   ME },
    ninja   = { 2, 'tell',   ME },
    crit    = { 2, 'wood',   ME },
    ranged  = { 2, 'wood',   ME },
    zero    = { 1, 'drop',   ME },
    miss    = { 1, 'word',   ME },
};
M.KINDS = KINDS;
M.defaults = T{ vol = 75, gap = 0.5, ws_min = 0 };
for k, d in pairs(KINDS) do
    M.defaults[k .. '_on'], M.defaults[k .. '_snd'] = false, d[2];
    if (d[3] ~= nil) then M.defaults[k .. '_who'] = d[3]; end
end

----------------------------------------------------------------------------------------------------
-- which messages
----------------------------------------------------------------------------------------------------
local function set(...) local t = { }; for _, v in ipairs({ ... }) do t[v] = true; end return t; end
local BURST = set(252, 265, 268, 269, 271, 272, 274, 275, 379, 650, 747, 748, 749, 750, 751, 752, 753, 754, 755, 803, 804);
local WS_HIT = set(185, 187, 197, 264);          -- takes damage, HP drained, resists but takes damage; 264: the others of an AoE
local WS_NOTHING = set(0, 188, 282);             -- 188 misses, 282 evades (the others of an AoE)
local HEAL = set(7, 24, 102, 103, 238, 263, 306, 318, 367);
local DRAIN = set(227, 228, 274, 275, 454);      -- HP, MP, TP: an amount
local ABSORB = set(329, 330, 331, 332, 333, 334, 335, 430, 533, 534);   -- a stat, an effect: no amount
local DOWN = set(6, 20, 97, 113, 406, 646);      -- 605 too, as an added effect
local MISS = set(15, 32, 63);                    -- misses, dodges (Perfect Dodge); 354: a ranged attack misses
local NINJUTSU = 0x6A6E6163;                     -- cmd_arg 'canj': a ninjutsu cast begins ('spnj': interrupted)
-- every job's two SP abilities (Windower's job_abilities: recast 0 and 254; 130 Widened Compass, 131 Odyllic Subterfuge)
local SP = set(93, 96, 135, 181, 210, 356, 377, 378);
for i = 16, 30 do SP[i] = true; end
for i = 323, 343 do SP[i] = true; end

-- which cmd_no each moment comes in: a packet with none of them isn't read any further
local ENDS = { 1, 2, 3, 4, 5, 6, 11, 13, 14, 15 };
local COMES_IN = { ko = ENDS, kill = ENDS, sp = { 3, 6, 14, 15 }, bust = { 6 }, warp = { 4 }, burst = { 3, 4, 6, 11, 13, 14, 15 }, ws = { 3 },
    ws_miss = { 3 }, hurt = { 1, 2 }, drain = { 4 }, heal = { 3, 4, 5, 6, 11, 13, 14, 15 }, ninja = { 8 }, crit = { 1 }, ranged = { 2 }, zero = { 1 }, miss = { 1, 2 } };
local any, want, who, prep = false, { }, { }, { };   -- who: moment -> up to whom it counts, nil when off; prep: files to read ahead

-- After any change. ahead: also reads the sounds' files now (loading), else the page does, one a frame
function M.compile(ahead)
    any, want, who, prep = false, { }, { }, { };
    for k, d in pairs(KINDS) do
        if (cfg[k .. '_on'] == true) then
            any, who[k] = true, (d[3] ~= nil) and (tonumber(cfg[k .. '_who']) or d[3]) or ME;
            for _, c in ipairs(COMES_IN[k]) do want[c] = true; end
            prep[#prep + 1] = cfg[k .. '_snd'];
        end
    end
    while (ahead and prep[1] ~= nil) do M.prep(); end
end
function M.on() return any; end
function M.prep()
    if (prep[1] ~= nil) then snd.ready(table.remove(prep), cfg.vol); end
end

----------------------------------------------------------------------------------------------------
-- playing
----------------------------------------------------------------------------------------------------
local last, last_p = -9, 0;
local mine = 0;   -- the last sound of ours (chatsnd.lua's M.n)
M.why = { };   -- sound -> why it can't play, for the page
local function play(k)
    local now, p = os.clock(), KINDS[k][1];
    if (snd.n ~= mine and now >= snd.at and now < snd.till) then return false; end   -- a chat alert is playing: never cut off
    local since = now - last;
    if (since >= 0 and p <= last_p and since < ((p < last_p) and math.max(HOLD, cfg.gap) or cfg.gap)) then return false; end
    last, last_p = now, p;
    local key = cfg[k .. '_snd'];
    local ok, why = snd.play(key, cfg.vol);
    M.why[key] = (not ok) and why or nil;
    if (not ok) then snd.play(KINDS[k][2], cfg.vol); end   -- (its file is gone: heard all the same)
    mine = snd.n;
    return true;
end
function M.try(key)
    local ok, why = snd.play(key, cfg.vol, true);
    M.why[key] = (not ok) and why or nil;
    mine = snd.n;
end

----------------------------------------------------------------------------------------------------
-- who: you 1, party 2 (trusts too), alliance 3; pets by their owner. Looked up once a second at most, when a packet needs it
----------------------------------------------------------------------------------------------------
local group, pets, group_at = { }, { }, -9;
local function look()
    local now = os.clock();
    if (now - group_at < 1 and now >= group_at) then return; end
    group_at = now;
    for k in pairs(group) do group[k] = nil; end
    for k in pairs(pets) do pets[k] = nil; end
    local mm = AshitaCore:GetMemoryManager();
    local pt, ent = mm:GetParty(), mm:GetEntity();
    for i = 0, 17 do
        if (i == 0 or pt:GetMemberIsActive(i) ~= 0) then
            local id, lv = pt:GetMemberServerId(i) or 0, (i == 0) and ME or ((i < 6) and PARTY or ALLIANCE);
            if (id ~= 0) then
                group[id] = lv;
                local at = pt:GetMemberTargetIndex(i) or 0;
                if (at ~= 0 and ent:GetServerId(at) == id) then
                    local pet = ent:GetPetTargetIndex(at) or 0;
                    local pid = (pet ~= 0) and ent:GetServerId(pet) or 0;
                    if (pid ~= 0) then pets[pid] = lv; end
                end
            end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- packets
----------------------------------------------------------------------------------------------------
local best, best_p = nil, 0;
local function heard(k) local p = KINDS[k][1]; if (p > best_p) then best, best_p = k, p; end end
local function within(lv, k) return lv ~= nil and who[k] ~= nil and lv <= who[k]; end

-- Defeated. The same one can be told twice (0x028 and 0x029): once in 5 s. hits: enemies your group acted on, for one that
-- falls to a poison or the like, where the message names no killer
local fell, hits, nhits = { }, { }, 0;
local function down(actor, target, msg)
    local lv = group[target];
    local by = group[actor] or pets[actor];
    if (by == nil and msg == 20) then by = hits[target]; end
    local k = (lv ~= nil) and 'ko' or ((pets[target] == nil and target >= 0x01000000) and 'kill' or nil);
    if (k == nil or not within(lv or by, k)) then return; end
    local now = os.clock();
    for id, t in pairs(fell) do if (now - t > 5 or now < t) then fell[id] = nil; end end
    if (fell[target] ~= nil) then return; end
    fell[target] = now;
    heard(k);
end

local function action(a)
    local c, by, pet_by = a.category, group[a.actor], pets[a.actor];
    local ours = by or pet_by;
    if (c == 8) then if (a.param == NINJUTSU and within(by, 'ninja')) then heard('ninja'); end return; end
    if (SP[a.param] and within(by, 'sp') and (c == 6 or c == 14 or c == 15 or (c == 3 and acts.cat3_ja(a)))) then heard('sp'); end
    local hit, missed = 0, nil;   -- a weapon skill: its best hit; missed: true when nothing else came of it
    for _, t in ipairs(a.targets) do
        local lv = group[t.id];
        local foe = lv == nil and pets[t.id] == nil;
        if (foe and ours ~= nil and who.kill ~= nil and (hits[t.id] or 9) > ours) then
            if (hits[t.id] == nil) then
                if (nhits >= 200) then hits, nhits = { }, 0; end
                nhits = nhits + 1;
            end
            hits[t.id] = ours;
        end
        for _, x in ipairs(t.results) do
            local m, v = x.message, x.value;
            if (c == 1 or c == 2) then
                if (by ~= nil and foe) then
                    if (c == 1 and m == 67 and within(by, 'crit')) then heard('crit'); end
                    if (c == 2 and m == 353 and within(by, 'ranged')) then heard('ranged'); end
                    if (c == 1 and v == 0 and (m == 1 or m == 67) and within(by, 'zero')) then heard('zero'); end
                elseif (ours == nil and lv ~= nil) then
                    if (((c == 1 and m == 67) or (c == 2 and m == 353)) and within(lv, 'hurt')) then heard('hurt'); end
                    if (((c == 1 and MISS[m]) or (c == 2 and m == 354)) and within(lv, 'miss')) then heard('miss'); end
                end
            else
                if (c == 3 and by ~= nil and foe) then
                    if (WS_HIT[m]) then hit = math.max(hit, v); end
                    if (m == 188 and missed == nil) then missed = true; elseif (not WS_NOTHING[m]) then missed = false; end
                elseif (c == 4) then
                    if (by ~= nil and foe and ((DRAIN[m] and v > 0) or ABSORB[m]) and within(by, 'drain')) then heard('drain'); end
                    if ((m == 93 or m == 273) and (by == ME or lv == ME) and who.warp ~= nil) then heard('warp'); end
                elseif (c == 6 and m == 426 and within(by, 'bust')) then heard('bust');
                end
                if (HEAL[m] and v > 0 and within(lv, 'heal')) then heard('heal'); end
                if (foe and (BURST[m] or (x.bit ~= nil and bit.band(x.bit, 0x04) ~= 0)) and within(ours, 'burst')) then heard('burst'); end
            end
            if (DOWN[m]) then down(a.actor, t.id, m); end
            if (x.proc ~= nil and x.proc.message == 605) then down(a.actor, t.id, 605); end
        end
    end
    if (hit > 0 and hit >= (tonumber(cfg.ws_min) or 0) and within(by, 'ws')) then heard('ws'); end
    if (missed == true and within(by, 'ws_miss')) then heard('ws_miss'); end
end

-- meebui.lua hands over 0x028, 0x029 and 0x00A while M.on()
function M.packet_in(e)
    local id = e.id;
    if (id == 0x00A) then
        fell, hits, nhits, group_at = { }, { }, 0, -9;
        return;
    end
    best, best_p = nil, 0;
    if (id == 0x028) then
        if (not want[ashita.bits.unpack_be(e.data_raw, 0, 82, 4)] or dupes.repeated(e)) then return; end   -- (cmd_no: modules/action.lua)
        local a = parse_action(e);
        if (a == nil) then return; end
        look();
        action(a);
    elseif (id == 0x029) then
        if ((who.ko == nil and who.kill == nil) or (e.size or 0) < 0x1A) then return; end
        local d = e.data;
        local m = struct.unpack('H', d, 0x18 + 1) % 0x8000;
        if (not DOWN[m]) then return; end
        look();
        down(struct.unpack('I4', d, 0x04 + 1), struct.unpack('I4', d, 0x08 + 1), m);
    end
    if (best ~= nil) then play(best); end
end

----------------------------------------------------------------------------------------------------
-- settings
----------------------------------------------------------------------------------------------------
function M.set_cfg(s)
    cfg = s;
    for k, d in pairs(KINDS) do   -- (a file changed by hand)
        if (type(cfg[k .. '_snd']) ~= 'string' or snd.other(cfg[k .. '_snd'])) then cfg[k .. '_snd'] = d[2]; end
    end
    cfg.vol, cfg.gap = tonumber(cfg.vol) or 75, tonumber(cfg.gap) or 0.5;
    group_at = -9;
    M.compile(true);
end
local function changed()
    M.compile();
    settings.save('combatsnd');
end

local WHO = { [ME] = 'Me', [PARTY] = 'My party', [ALLIANCE] = 'My alliance' };
local GAPS = { { 0, 'None' }, { 0.5, '0.5 s' }, { 1, '1 s' }, { 2, '2 s' }, { 4, '4 s' } };
local L = { dim = { 0.56, 0.59, 0.65, 1 } };   -- the columns, worked out once a frame; the grey of what is off (W's own)

-- a list to pick from; grey while its moment is off (the colour goes on before the list opens and off after it closed)
local function combo(id, text, off, tip, fn)
    if (off) then imgui.PushStyleColor(ImGuiCol_Text, L.dim); end
    imgui.SetNextItemWidth(L.w);
    local open = imgui.BeginCombo(id, text, ImGuiComboFlags_HeightLarge or 8);
    if (open) then W.within(imgui.EndCombo, fn); end
    if (off) then imgui.PopStyleColor(1); end
    if (not open) then W.hover(tip); end
end
local function row(label, k, tip)
    local on, who_of = { cfg[k .. '_on'] == true }, KINDS[k][3];
    if (imgui.Checkbox(label .. '##cs_on_' .. k, on)) then
        cfg[k .. '_on'] = on[1];
        changed();
        if (on[1]) then M.try(cfg[k .. '_snd']); end
    end
    W.hover(tip);
    imgui.SameLine(L.snd);
    local key = cfg[k .. '_snd'];
    combo('##cs_snd_' .. k, snd.name(key), not on[1], 'Its sound: picking one plays it. Your own .wav files are in the list too (see Sounds below).', function ()
        for i, it in ipairs(snd.list()) do
            if (i == #snd.BUILT + 1) then imgui.Separator(); end
            if (imgui.Selectable(('%s##cs_s%d'):format(it[2], i), key == it[1])) then
                cfg[k .. '_snd'] = it[1];
                changed();
                M.try(it[1]);
            end
        end
    end);
    imgui.SameLine(0, L.gap);
    local x, y = imgui.GetCursorScreenPos();
    local s, r = L.fh, L.fh * 0.24;
    local hit = imgui.Button('##cs_play_' .. k, { s, s });
    W.hover('Play it.');
    theme.DL.AddTriangleFilled(imgui.GetWindowDrawList(), { x + s / 2 - r * 0.8, y + s / 2 - r * 1.1 }, { x + s / 2 - r * 0.8, y + s / 2 + r * 1.1 },
        { x + s / 2 + r * 1.2, y + s / 2 }, theme.u32(225, 230, 235));
    if (hit) then M.try(key); end
    imgui.SameLine(0, L.gap);
    if (who_of == nil) then
        imgui.AlignTextToFramePadding();
        imgui.TextDisabled(WHO[ME]);
    else
        local cur = tonumber(cfg[k .. '_who']) or who_of;
        combo('##cs_who_' .. k, WHO[cur] or WHO[ME], not on[1], 'Whose moments you hear. My party and My alliance include you and trusts.', function ()
            for i = ME, ALLIANCE do
                if (imgui.Selectable(WHO[i] .. '##cs_w' .. i, cur == i)) then cfg[k .. '_who'] = i; changed(); end
            end
        end);
    end
    if (M.why[key] ~= nil) then W.warn(snd.WHY[M.why[key]] or snd.WHY.bad); end
end

function M.page()
    if (cfg == nil) then return; end
    M.prep();
    local fs = imgui.GetFontSize();
    L.fh, L.gap = imgui.GetFrameHeight(), fs * 0.4;
    local avail = imgui.GetContentRegionAvail() or fs * 40;
    L.w = math.max(fs * 6, math.min(fs * 9, avail * 0.2));
    L.snd = imgui.GetCursorPosX() + math.max(fs * 11, math.min(fs * 17, avail - L.w * 2 - L.fh - L.gap * 3));
    W.warn('Tick a moment to hear a sound when it happens. They are all off until you do.', true);

    W.section('Your hits');
    row('Weapon skill lands', 'ws', 'A weapon skill does damage. One sound for each, however many it hits.');
    if (cfg.ws_on == true) then
        local n = W.number('Only from this much damage##cs_min', cfg.ws_min, 0, 99999, { int = true, step = 5000, def = 0 });
        if (n ~= nil) then cfg.ws_min = n; changed(); end
        W.hover('0: every weapon skill that lands.');
    end
    row('Magic burst', 'burst', 'A spell bursts. An avatar\'s counts as its owner\'s.');
    row('Critical hit', 'crit', 'A melee critical hit. One sound a round.');
    row('Ranged critical hit', 'ranged', 'A ranged attack scores a critical hit.');
    row('Drain or Absorb lands', 'drain', 'Drain, Aspir or an Absorb spell takes something.');
    row('Enemy defeated', 'kill', 'An enemy falls. Whose: who beat it, pets too.');
    W.section('Trouble');
    row('Someone is KO\'d', 'ko', 'You, someone in your party or in your alliance is defeated. It\'s heard over any other combat sound.');
    row('Critical hit taken', 'hurt', 'An enemy lands a critical hit on you (or on your party, your alliance).');
    row('Weapon skill misses', 'ws_miss', 'A weapon skill misses everything it was aimed at.');
    row('Hit for 0', 'zero', 'A melee hit does no damage at all.');
    row('Corsair bust', 'bust', 'A Double-Up goes over 11.');
    W.section('More');
    row('SP ability', 'sp', 'Someone uses one of their job\'s two SP abilities (the old two-hour).');
    row('Healed', 'heal', 'You (or your party, your alliance) get HP back from a spell, an ability or an item. Not Regen.');
    row('Enemy misses', 'miss', 'An enemy\'s attack misses. This one comes often.');
    row('Ninjutsu', 'ninja', 'A ninjutsu cast begins.');
    row('Warp or teleport', 'warp', 'You go, with your own spell or someone else\'s. Not warp items.');

    W.section('Sounds', 'For all of them.');
    local v = W.choice_row('Volume', snd.VOLUMES, cfg.vol, 'cs_vol', W.col());
    if (v ~= nil) then
        cfg.vol = v;
        changed();
        M.try('triple');
    end
    local g = W.choice_row('Quiet after a sound', GAPS, cfg.gap, 'cs_gap', W.col());
    if (g ~= nil) then cfg.gap = g; changed(); end
    W.hover('How long it stays quiet after a sound, so a big fight doesn\'t play them all. A rarer moment, like a KO, is heard at once. Chat alerts always play to the end first.');
    W.warn('Your own sounds: put a short .wav in this folder, and it\'s in every sound list.', true);
    copypath.row(snd.dir(), 'cs_dir', snd.make_dir);
    if (any) then
        if (imgui.Button('Turn all of them off##cs_off')) then
            for k in pairs(KINDS) do cfg[k .. '_on'] = false; end
            changed();
        end
        W.hover('Your sounds and whose stay picked.');
    end
end

return M;
