-- the real mobdebuff.lua and action.lua on made-up 0x028 / 0x029 packets (layout: XiPackets 0x0028, 0x0029), with real plates on top.
-- luajit sleep.lua <repo>
local repo = arg[1]; arg[2], arg[3] = 'sleep_scene.lua', 'out/s'; REPO = repo;
local ffi = require('ffi');
ashita = { bits = { unpack_be = function (raw, _, pos, n) local v = 0; for i = 0, n - 1 do local p = pos + i; if (bit.band(raw[math.floor(p / 8)], bit.lshift(1, p % 8)) ~= 0) then v = v + 2 ^ i; end end return v; end } };
struct = { unpack = function (f, d, o) local n = ({ I4 = 4, H = 2, B = 1 })[f]; local v = 0; for i = 0, n - 1 do v = v + d:byte(o + i) * 256 ^ i; end return v; end };
dofile('sim.lua');
