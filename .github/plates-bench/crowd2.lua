dofile('crowd.lua');
-- casts: in a pile and apart
local function go(tag, f)
  for i in pairs(E) do E[i] = nil; end TARGET = 0; DEB = {}; NOW = NOW + 30; SCENES[f](); step(60);
  local function a(i, kind, name, st, ago, len) acts.list[E[i].sid] = { kind = kind, name = name, state = st, t0 = NOW - ago, len = len, t_end = (st ~= 'go') and NOW or nil }; end
  a(1024, 'ma', 'Own Spell', 'go', 1, 3); a(1025, 'ma', "Victory March", 'go', 1, 5); a(1026, 'ja', 'Curing Waltz V', 'ok', 0); a(1028, 'ma', 'Haste II', 'go', 1.5, 3); a(1029, 'ws', 'Savage Blade', 'ok', 0); a(1027, 'ma', 'Geo-Frailty', 'stop', 1, 3);
  step(12); shot(tag);
end
go('cspot', 'spot'); go('cloose', 'loose');
