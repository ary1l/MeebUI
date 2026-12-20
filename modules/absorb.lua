--[[
* MeebUI: Absorb-TP row on the target bar. Thorny's AbsorbMonitor, per mob, read from 0x028 (modules/action.lua,
* XiPackets GP_SERV_COMMAND_BATTLE2); resends skipped (modules/dupes.lua).
*   absorb ... cmd_no 4 (magic finish), cmd_arg 275 (Absorb-TP), the first target's first result message 454
*              ('<actor> casts <spell>. <n> TP drained from <target>.', Windower resources action_messages): cast by
*              someone in your party or alliance (dev 12-20: "only PLAYERS (the party) absorbs on a monster"), on a monster.
*              Keeps the TP drained (result value) and the time for that mob; its weapon skill count restarts at 0.
*   ws ....... cmd_no 3 (weapon skill finish) with a tracked mob among its targets: + 1 per action.
* A mob is forgotten when it dies or despawns (0x00E HP 0 / status 2 or 3, as mobmarks reads it) or its entity reads
* 0 HP (as AbsorbMonitor checks); all on zone (0x00A).
--]]

local parse_action = require('modules/action');
local dupes = require('modules/dupes');

local M = {};

local ABSORB_TP, MSG_DRAINED, CMD_MAGIC, CMD_WS = 275, 454, 4, 3;
local CAP = 64; -- mobs kept; the oldest absorb goes first

local mobs, n = {}, 0; -- mob server id -> { amount = TP drained, at = os.clock(), ws = count }

function M.clear() mobs, n = {}, 0; end

local function forget(id)
    if (mobs[id] ~= nil) then mobs[id] = nil; n = n - 1; end
end

local function evict_oldest()
    local old, at = nil, math.huge;
    for id, m in pairs(mobs) do
        if (m.at < at) then old, at = id, m.at; end
    end
    if (old ~= nil) then forget(old); end
end

-- the caster is you or a party / alliance member (0x028's actor = their server id; party slots 0-17)
local function in_party(sid)
    if (sid == nil or sid == 0) then return false; end
    local ok, hit = pcall(function ()
        local pt = AshitaCore:GetMemoryManager():GetParty();
        for i = 0, 17 do
            if (pt:GetMemberIsActive(i) ~= 0 and pt:GetMemberServerId(i) == sid) then return true; end
        end
        return false;
    end);
    return ok and hit == true;
end

-- want: the Target bar page's switch; off = nothing kept.
function M.packet_in(e, want)
    local id = e.id;
    if (id == 0x00A or not want) then
        if (n > 0) then M.clear(); end
        return;
    end
    if (id == 0x00E) then -- HP / status only when the update mask has 0x04
        if (n == 0) then return; end
        local d = e.data;
        if (bit.band(d:byte(11) or 0, 0x04) ~= 0) then
            local hpp, st = d:byte(31) or 0, d:byte(32) or 0;
            if (hpp == 0 or st == 2 or st == 3) then forget(struct.unpack('I4', d, 0x04 + 1)); end
        end
        return;
    end
    if (id ~= 0x028 or dupes.repeated(e)) then return; end
    local ok, a = pcall(parse_action, e);
    if (not ok or a == nil) then return; end
    if (a.category == CMD_MAGIC and a.param == ABSORB_TP) then
        local tg = a.targets[1];
        local r = tg and tg.results[1];
        -- only on a monster: a mob's Absorb-TP on you showed on your own target bar (dev 12-19). Entity index (low 12
        -- bits of the server id) under 0x400: NPCs and monsters; 0x400 and up: players, pets, trusts
        if (r ~= nil and r.message == MSG_DRAINED and bit.band(tg.id or 0, 0xFFF) < 0x400 and in_party(a.actor)) then
            if (mobs[tg.id] == nil) then
                if (n >= CAP) then evict_oldest(); end
                n = n + 1;
            end
            mobs[tg.id] = { amount = r.value, at = os.clock(), ws = 0 };
        end
    elseif (a.category == CMD_WS and n > 0) then
        for t = 1, #a.targets do
            local m = mobs[a.targets[t].id];
            if (m ~= nil) then m.ws = m.ws + 1; end
        end
    end
end

-- The last absorb on the mob with server id sid: TP drained, seconds since, weapon skills on it since; nil if none.
function M.get(sid)
    local m = sid and mobs[sid];
    if (m == nil) then return nil; end
    local idx = bit.band(sid, 0xFFF);
    if (idx < 0x900) then
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        if (ent:GetServerId(idx) == sid and ent:GetHPPercent(idx) == 0) then forget(sid); return nil; end
    end
    return m.amount, os.clock() - m.at, m.ws;
end

return M;
