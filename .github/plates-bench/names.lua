
dofile('fight.lua');
local ffi = require('ffi'); local pn = require('modules/platename');
local function p(sid, ls, bag, stars, r, g, b) local d = ffi.new('uint8_t[96]'); d[4], d[5] = sid % 256, math.floor(sid / 256); d[0x0A] = 4; d[0x22] = ls and 2 or 0; d[0x23] = bag and 128 or 0; d[0x24], d[0x25], d[0x26] = r or 0, g or 0, b or 0; d[0x33] = stars and 0x40 or 0; plates.packet_in({ id = 0x00D, size = 96, data = ffi.string(d, 96), data_modified_raw = d }); end
for i in pairs(E) do E[i] = nil; end TARGET = 0; DEB = {}; acts.list = {}; NOW = NOW + 30; PARTY = {}; SCENES.loose(); 
p(E[1024].sid, true, false, true, 90, 200, 120); p(E[1025].sid, false, true, true); p(E[1026].sid, true, true, false, 1, 1, 1); p(E[1029].sid, true, false, true, 230, 90, 200);
DEB[E[1029].sid] = { { 4, 13 } };
step(120); shot('marks'); cfg.stars = true; step(60); shot('stars'); cfg.stars = false;
E[300] = { name = 'Apollyon Slime', kind = 'mob', x = -0.2, z = 3, hp = 70, sid = 0x1000000 + 300, type = 2, tall = 2.3, wide = 1.6, claim = 2024 }; DEB[E[300].sid] = { { 2, 13 }, { 57, 70 } }; TARGET = 300;
cfg.name = false; step(120); shot('gamename');
