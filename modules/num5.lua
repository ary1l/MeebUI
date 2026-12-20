--[[
* MeebUI: numpad 5 kept from the game (Game UI > Keys, block_num5 in the bar settings, off by default; dev 12-20: hit
* by accident, it switches the camera to first person). Not while the chat line is open, so a typed 5 still types.
*
* Sources:
*   key_data .... Ashita's keyboard event (as modules/menukeys.lua): e.key a DirectInput key code, e.blocked = true
*                 keeps it from the game.
*   key_state ... e.data_raw, the writable 256-byte DirectInput array: the key cleared there too, so the game's own
*                 polling doesn't see it held.
*   key code .... DIK_NUMPAD5 0x4C (dinput.h).
--]]

local ffi = require('ffi');

local M = { cfg = nil };
local NUM5 = 0x4C;

local function on()
    if (M.cfg == nil or M.cfg.block_num5 ~= true) then return false; end
    local ok, open = pcall(function () local cm = AshitaCore:GetChatManager(); return cm:IsInputOpen(); end);
    return not (ok and open ~= nil and open ~= 0);   -- typing: the 5 is a 5
end

ashita.events.register('key_data', 'meebui_num5_data', function (e)
    if (e.key == NUM5 and on()) then e.blocked = true; end
end);
ashita.events.register('key_state', 'meebui_num5_state', function (e)
    if (e.data_raw == nil or not on()) then return; end
    local k = ffi.cast('uint8_t*', e.data_raw);
    if (k[NUM5] ~= 0) then k[NUM5] = 0; end
end);

function M.set_cfg(s) M.cfg = s; end

return M;
