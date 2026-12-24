--[[
* MeebUI: numpad 5 kept from the game (Game UI > Keys, block_num5 in the bar settings, off by default; dev 12-20: hit
* by accident, it switches the camera to first person). Not while the chat line is open, so a typed 5 still types.
* Pressed twice within TWICE seconds, the second press is the game's: the way out of first person (dev 12-24: stuck in
* it with this on, since V and the controller's right stick press switch the view too, and numpad 5 couldn't undo it).
*
* Sources:
*   key_data .... Ashita's keyboard event (as modules/menukeys.lua): e.key a DirectInput key code, e.blocked = true
*                 keeps it from the game.
*   key_state ... e.data_raw, the writable 256-byte DirectInput array: the key cleared there too, so the game's own
*                 polling doesn't see it held.
*   key code .... DIK_NUMPAD5 0x4C (dinput.h).
*   view keys ... numpad 5 (compact keyboard), V (full keyboard), R3: horizonffxi.wiki/Controls and StrategyWiki's FFXI
*                 Controls page.
--]]

local ffi = require('ffi');

local M = { cfg = nil };
local NUM5 = 0x4C;
local TWICE = 0.5;
local last = nil;     -- os.clock() of the last press kept from the game
local kept = false;    -- this press was kept from the game: its release is too
local through = false; -- this press went to the game: its held state does too

local function on()
    if (M.cfg == nil or M.cfg.block_num5 ~= true) then return false; end
    -- talking to an NPC (own status 4: an event): a 5 typed in its number box is a 5 (dev 12-24)
    local oke, st = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        return mm:GetEntity():GetStatus(mm:GetParty():GetMemberTargetIndex(0));
    end);
    if (oke and st == 4) then return false; end
    local ok, open = pcall(function () local cm = AshitaCore:GetChatManager(); return cm:IsInputOpen(); end);
    return not (ok and open ~= nil and open ~= 0);   -- typing: the 5 is a 5
end

ashita.events.register('key_data', 'meebui_num5_data', function (e)
    if (e.key ~= NUM5) then return; end
    if (e.down) then
        local now = os.clock();
        through = not on() or (last ~= nil and now - last <= TWICE);
        last = (not through) and now or nil;
        kept = not through;
        if (kept) then e.blocked = true; end
    else
        if (kept) then e.blocked = true; end
        kept, through = false, false;
    end
end);
ashita.events.register('key_state', 'meebui_num5_state', function (e)
    if (e.data_raw == nil or through or not on()) then return; end
    local k = ffi.cast('uint8_t*', e.data_raw);
    if (k[NUM5] ~= 0) then k[NUM5] = 0; end
end);

function M.set_cfg(s) M.cfg = s; end

return M;
