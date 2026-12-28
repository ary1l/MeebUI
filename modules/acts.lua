--[[
* MeebUI: who is doing what. One entry per actor (server id) from the action packet 0x028 (modules/action.lua), for the
* meeb action bar (modules/actbar.lua) and the small action bars on the party list, target bar and focus panel.
* Idea from iLVL-Key's Bars (Windower, its Self / Target / Party Actions); no code from it.
*
* atom0s XiPackets world/server/0x0028:
*   cmd_no 7 Skill (start: weapon skills, monster skills), 8 Magic (start), 9 Item (start)
*          3 Skill (finish), 4 Magic (finish; also a weapon skill that failed for range), 5 Item (finish),
*          11 Monster skill (finish), 6 / 14 / 15 abilities (DNC, RUN Effusion / Ward)
*   cmd_arg on a start is a tag: low 16 bits 'ca' (0x6163) begins, 'sp' (0x7073) interrupted (same cmd_no again).
*   result value: cmd 8 = spell id, cmd 9 = item id (0 when interrupted); cmd 3 = damage; miss 0 = hit.
*   On a finish, cmd_arg = the weapon skill / spell / item / ability id.
* A cmd 7 start's id is the first result's value (as Bars and XIUI+ read it): below 256 a weapon skill (the ability
* resource of that id), from 256 a monster skill ('monsters.abilities' at id - 256). Bars marks message 78 (too far)
* as failed; that is the only message read here.
* Cast length: the spell's or item's base CastTime (quarter seconds, as modules/bar.lua and hbui.lua read it). Fast
* Cast and the like are not in the packet, so the first cast's bar can run slow; its finish packet ends it either way, and
* the time it took is the length of that player's next cast of that spell (took). A weapon
* skill or monster skill start has no length: its bar runs until its finish.
* Untested in game.
--]]

local parse_action = require('modules/action');
local dupes = require('modules/dupes');

local M = { list = {} };
M.hold = 3;         -- seconds a finished or stopped action stays (dev 12-18: flash, then fade over 3 s)
M.ja = true;        -- abilities (cmd 6 / 14 / 15) show as a finished action
local SP, CA = 0x7073, 0x6163;
local GO_TTL = 12;  -- a start whose finish never came (lag, out of range) goes after this
local NO_LEN = 3;   -- a start with no length: how long its bar takes to fill (it waits at full for the finish)

local function rm() return AshitaCore:GetResourceManager(); end
-- a resource's name; the client's placeholder names ('.', empty, '(None)') read as none (dev 12-18: the action bar
-- showed '.' on auto-attacks)
local function rname(r)
    local n = (r ~= nil and r.Name ~= nil) and r.Name[1] or nil;
    if (n == nil or n == '' or n == '.' or n == '(None)') then return nil; end
    if (not n:find('%a')) then return nil; end   -- ('..', '####': dev 12-22 saw both on auto-attacks)
    return n;
end

-- actor: a player's (server id below 0x01000000) skill is always a weapon skill of that id: newer weapon skills have
-- ids from 256 and read as a monster skill (dev 12-18: Origin showed as Avalanche Axe)
local function skill_name(id, actor)
    if (id == nil or id <= 0) then return nil; end
    if (id < 256 or (actor ~= nil and actor > 0 and actor < 0x01000000)) then return rname(rm():GetAbilityById(id)); end
    local s = rm():GetString('monsters.abilities', id - 256);
    if (type(s) ~= 'string') then return nil; end
    local nul = s:find('\0', 1, true);
    if (nul ~= nil) then s = s:sub(1, nul - 1); end
    if (s == '' or s:find('[\128-\255]') or not s:find('%a')) then return nil; end   -- (no letter: '.', '####')
    return s;
end

-- A weapon skill start (cmd 7) of a player: XiPackets leaves its result value undocumented, but its message is 43, 'readies <weapon skill>'
-- (675 the same; Windower's action_messages), whose blank that value fills: the weapon skill's id (LandSandBoat weaponskill_state.cpp sends it
-- so, Windower's battlemod reads it so). The name is taken from it with that message only, and no longer once finishes have named another one
-- twice (cmd 3: cmd_arg = the id). Your own comes from what your client just asked for (0x01A ActionID 7, ActionBuf[0] = the skill id, +8192
-- for ids from 256: XiPackets client/0x001A). Otherwise 'Weapon skill' until the finish names it. (12-25 a start's id was taken for wrong when
-- Ruthless Stroke showed as Avalanche Axe; that was High Jump, a finish: cat3_ja)
local READIES, wrong = { [43] = true, [675] = true }, 0;
local own_ws = nil;   -- { id, t }
function M.packet_out(e)
    if (e.id ~= 0x01A or e.data == nil or #e.data < 0x10) then return; end
    local d = e.data;
    local act = d:byte(0x0B) + d:byte(0x0C) * 256;   -- ActionID (+0x0A)
    if (act ~= 7) then return; end
    local v = d:byte(0x0D) + d:byte(0x0E) * 256 + d:byte(0x0F) * 65536 + d:byte(0x10) * 16777216;   -- ActionBuf[0] (+0x0C)
    if (v >= 8192 + 256) then v = v - 8192; end
    own_ws = { id = v, t = os.clock() };
end
local function me()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    return ok and id or 0;
end

local function first(a)
    local t = a.targets[1];
    return t, t and t.results[1] or nil;
end

-- how long a player's spell took the last time, start to finish: key actor * 1024 + spell id (ids are below 1024)
local took, ntook = {}, 0;
local function learn(actor, e, now)
    if (e.kind ~= 'ma' or e.base == nil or actor <= 0 or actor >= 0x01000000) then return; end
    local s, k = now - e.t0, actor * 1024 + e.id;
    if (s < 0.2 or s > e.base * 1.5 + 1) then return; end   -- (lost packets, a finish of something else)
    if (took[k] == nil) then
        if (ntook >= 300) then took, ntook = {}, 0; end
        ntook = ntook + 1;
    end
    took[k] = s;
end

local function start(a, now)
    local t, r = first(a);
    if (r == nil) then return; end
    local e = { kind = 'ws', id = r.value, tgt = t.id, t0 = now, state = 'go' };
    if (a.category == 8) then
        local s = rm():GetSpellById(r.value);
        e.kind, e.name = 'ma', rname(s);
        e.base = (s ~= nil and s.CastTime ~= nil and s.CastTime > 0) and s.CastTime / 4 or nil;
        e.len = e.base and (took[a.actor * 1024 + r.value] or e.base) or nil;
    elseif (a.category == 9) then
        local it = rm():GetItemById(r.value);
        e.kind, e.name = 'item', rname(it);
        e.len = (it ~= nil and it.CastTime ~= nil and it.CastTime > 0) and it.CastTime / 4 or nil;
    elseif (a.actor > 0 and a.actor < 0x01000000) then   -- a player's weapon skill (see own_ws)
        if (a.actor == me() and own_ws ~= nil and now - own_ws.t < 3) then
            e.id, e.name = own_ws.id, rname(rm():GetAbilityById(own_ws.id));
            own_ws = nil;
        end
        if (e.name == nil and READIES[r.message] and wrong < 2) then
            e.name = rname(rm():GetAbilityById(r.value));
            e.told = e.name and r.value or nil;
        end
        e.name = e.name or 'Weapon skill';
    else
        e.name = skill_name(r.value, a.actor);
    end
    if (e.name == nil) then return; end
    M.list[a.actor] = e;
end

-- Category 3 (skill finish) also carries some job abilities: Jump, High Jump, Super Jump, Spirit Jump, Soul Jump,
-- Angon, Shield Bash, Weapon Bash, Blade Bash, Steal, Mug, Despoil, Larceny, Intervene, Tomahawk, Eagle Eye Shot,
-- Shadowbind, Bounty Shot (LandSandBoat data/abilities.yaml, category skill_finish). Their cmd_arg is the job ability
-- id, so read as a weapon skill High Jump (67) named Avalanche Axe (weapon skill 67) (dev 12-25, DNC/DRG). They are
-- told apart by the message: these are the messages whose text names an ability, not a weapon skill (Windower
-- resources action_messages: '${ability}' and no '${weapon_skill}').
local JA_MSG = {};
for _, m in ipairs({ 100, 102, 108, 110, 115, 116, 117, 118, 119, 120, 121, 122, 123, 125, 126, 127, 129, 131, 133,
    134, 136, 137, 138, 139, 140, 141, 143, 144, 146, 148, 150, 153, 156, 158, 306, 317, 318, 319, 320, 321, 322, 323,
    324, 326, 364, 379, 414, 417, 420, 421, 422, 424, 425, 426, 427, 435, 437, 439, 441, 443, 444, 451, 452, 453, 519,
    520, 521, 522, 525, 526, 527, 528, 529, 532, 560, 585, 591, 593, 594, 595, 596, 597, 598, 599, 602, 608, 644, 645,
    646, 647, 657, 658, 663, 664, 667, 668, 670, 671, 672, 674, 730, 734, 736, 737, 738, 743, 746, 798, 799, 802, 803,
    804 }) do JA_MSG[m] = true; end
local function cat3_ja(a)   -- a player's category 3 that is a job ability
    if (a.category ~= 3 or a.actor <= 0 or a.actor >= 0x01000000) then return false; end
    for _, tg in ipairs(a.targets) do
        for _, x in ipairs(tg.results) do
            if (JA_MSG[x.message]) then return true; end
        end
    end
    return false;
end

M.cat3_ja = cat3_ja;   -- (combatsnd.lua)

local function stop(a, now, why)
    local e = M.list[a.actor];
    if (e == nil or e.state ~= 'go') then return; end
    e.state, e.t_end, e.why = 'stop', now, why;
end

local function finish(a, now)
    local e = M.list[a.actor];
    local c = a.category;
    local t, r = first(a);
    if (c == 4 and r ~= nil and r.message == 78) then return stop(a, now, 'too far'); end
    if (cat3_ja(a)) then
        -- a job ability: its own entry, never a weapon skill's name, and it doesn't end a weapon skill under way
        if (not M.ja or (e ~= nil and e.state == 'go')) then return; end
        local name = rname(rm():GetAbilityById(a.param + 0x200));
        if (name == nil) then return; end
        M.list[a.actor] = { kind = 'ja', id = a.param, name = name, tgt = t and t.id or nil, t0 = now, state = 'ok', t_end = now };
        return;
    end
    if (e == nil or e.state ~= 'go') then
        -- an action with no start (abilities, instant weapon skills): shown as finished
        local name, kind;
        if (c == 3 or c == 11) then name, kind = skill_name(a.param, (c == 3) and a.actor or nil), 'ws';
        elseif (c == 4) then name, kind = rname(rm():GetSpellById(a.param)), 'ma';
        elseif (c == 5) then name, kind = rname(rm():GetItemById(a.param)), 'item';
        elseif (M.ja) then
            -- a mob's auto-attack can come as an ability with a placeholder name ('.', '####'): shown as Attack
            -- (dev 12-22: show it, just not the garbled name)
            name, kind = rname(rm():GetAbilityById(a.param + 0x200)) or 'Attack', 'ja';
        end
        if (name == nil) then return; end
        e = { kind = kind, id = a.param, name = name, tgt = t and t.id or nil, t0 = now };
        M.list[a.actor] = e;
    end
    -- the finish names it for certain (XiPackets: on a finish cmd_arg is the weapon skill / spell / item id): a start's
    -- name (or 'Weapon skill') gives way to it
    if (c == 3 or c == 11) then
        local n = skill_name(a.param, (c == 3) and a.actor or nil);
        if (c == 3 and e.told ~= nil and e.told ~= a.param) then wrong = wrong + 1; end
        if (n ~= nil) then e.name, e.id = n, a.param; end
    elseif (c == 4 and e.kind == 'ma') then
        if (a.param == e.id) then learn(a.actor, e, now); end
        local n = rname(rm():GetSpellById(a.param));
        if (n ~= nil) then e.name, e.id = n, a.param; end
    end
    e.state, e.t_end = 'ok', now;
    if (c == 3) then   -- weapon skill damage: all targets' hits
        local dmg, hit = 0, false;
        for _, tg in ipairs(a.targets) do
            for _, x in ipairs(tg.results) do
                if (x.miss == 0) then dmg, hit = dmg + x.value, true; end
            end
        end
        e.dmg, e.miss = hit and dmg or nil, not hit;
        if (#a.targets > 1) then e.hits = #a.targets; end
    end
end

local FINISH = { [3] = true, [4] = true, [5] = true, [11] = true, [6] = true, [14] = true, [15] = true };

function M.packet_in(e)
    if (e.id ~= 0x028 or dupes.repeated(e)) then return; end
    local a = parse_action(e);
    if (a == nil or a.actor == 0) then return; end
    local now = os.clock();
    local c = a.category;
    if (c == 7 or c == 8 or c == 9) then
        local tag = a.param % 65536;
        if (tag == SP) then stop(a, now, 'interrupted');
        elseif (tag == CA) then start(a, now); end
    elseif (FINISH[c]) then
        finish(a, now);
    end
end

-- The actor's entry while it shows, else nil. Old entries go here.
function M.state(id, now)
    local e = M.list[id];
    if (e == nil) then return nil; end
    now = now or os.clock();
    if ((e.state == 'go' and now - e.t0 > math.max(GO_TTL, (e.len or 0) + 4))
        or (e.state ~= 'go' and now - e.t_end > M.hold)) then
        M.list[id] = nil;
        return nil;
    end
    return e;
end

-- How full the bar is, 0..1. A finished one is full; a stopped one stays where it stopped.
function M.frac(e, now, self_pct)
    if (e.state == 'ok') then return 1; end
    local t = ((e.state == 'stop') and e.t_end or now) - e.t0;
    if (self_pct ~= nil and self_pct > 0) then return math.min(1, self_pct); end
    return math.max(0, math.min(1, t / (e.len or NO_LEN)));
end

-- After it ends (done or stopped): flash, 1 during two short blinks in the first 0.45 s, else 0; alpha, 1 until the
-- blinks end, then down to 0 at M.hold. While it goes: 0, 1. (dev 12-18: flash and fade over 3 s after completion)
function M.tail(e, now)
    if (e == nil or e.state == 'go' or e.t_end == nil) then return 0, 1; end
    local k = (now or os.clock()) - e.t_end;
    local flash = ((k < 0.15) or (k >= 0.3 and k < 0.45)) and 1 or 0;
    local a = (k <= 0.45) and 1 or math.max(0, 1 - (k - 0.45) / math.max(0.1, M.hold - 0.45));
    return flash, a;
end

function M.clear() M.list = {}; end

-- Colours by kind and state (r, g, b in 0..255): spells blue, items purple, weapon / monster skills orange, abilities
-- green; finished green tint, stopped red.
M.COL = {
    ma = { 90, 150, 255 }, item = { 185, 120, 255 }, ws = { 255, 160, 60 }, ja = { 110, 220, 110 },
    ok = { 110, 220, 110 }, stop = { 235, 80, 80 },
};

-- A small bar for one actor in a given rect (party row, target bar, focus panel): a thin fill under its name.
-- Returns true when something was drawn. dl = an ImGui draw list; theme = modules/theme.
function M.draw_mini(dl, theme, x, y, w, h, id, now)
    local e = M.state(id, now);
    if (e == nil or dl == nil) then return false; end
    now = now or os.clock();
    local c = M.COL[e.kind] or M.COL.ws;
    local fill = (e.state == 'stop') and M.COL.stop or c;
    theme.bar(dl, x, y, w, h, M.frac(e, now), theme.u32(fill[1], fill[2], fill[3], 230));
    return true;
end

-- The line of text for an entry: name, then a short state.
function M.label(e)
    if (e.state == 'stop') then return e.name, e.why or 'interrupted'; end
    if (e.state == 'ok') then
        if (e.miss) then return e.name, 'missed'; end
        -- (no WS damage: dev 12-18, clutter; e.dmg is still kept)
        return e.name, 'done';
    end
    return e.name, nil;
end

return M;
