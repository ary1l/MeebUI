-- the dev's last shot: party of six round a target, Elvaan and a Tarutaru (you); before / after
PIC = true; dofile('races.lua'); for i in pairs(E) do E[i] = nil; end DEB, MW, GW = {}, {}, {}; ZONE = 289; NOW = NOW + 60; TARGET = 0; cfg.party = PMODE or 'always'; cfg.dist = true; CAM.z, CAM.y, CAM.yaw, CAM.pitch = -7, 2.6, 0, 0.08; local T = RACES;
person(1024, -0.3, 0, T[5], 1); person(1025, -3.6, 5, T[3], 1.08); person(1026, 3.6, 6, T[3], 1.08); person(1027, 1.0, 1.2, T[1], 1); person(1028, 0.35, 5.2, T[4], 1); person(1029, 6.4, 9, T[7], 1);
local NM = { 'Aldine', 'Bertrand', 'Coriel', 'Dovane', 'Esmeline', 'Farrow' }; for k = 1, 6 do E[1023 + k].name = NM[k]; DEB[E[1023 + k].sid] = { { 13 }, { 60 } }; end group({ 1024, 1025, 1026, 1027, 1028, 1029 }); if (PHURT) then E[1026].hp = 48; end
E[401] = { name = 'Gatekeeper', kind = 'mob', x = 0.3, z = 2.8, hp = 74, sid = 0x1000191, type = 2, tall = 3.2, wide = 2.4, claim = 101, status = 1 }; TARGET = 401; step(500); shot('p');
