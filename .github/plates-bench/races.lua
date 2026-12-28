-- the plate and the head, for every race and size, near and far: never on the head, never much over it. Numbers: the clients' skeletons (ring.lua M.person)
local ok, bad = 0, 0; local function is(v, w) if (v) then ok = ok + 1; else bad = bad + 1; print('FAIL ' .. w); end end
local c = require('modules/platecrowd'); local pl, HAS = c.place, {}; c.place = function (Q, n, ...) pl(Q, n, ...); HAS = {}; for k = 1, n do HAS[Q[k].i] = Q[k]; end end
RACES = { { 'Hume m', 2.0, 1.81, 1.90 }, { 'Hume f', 2.0, 1.68, 1.995 }, { 'Elvaan m', 2.4, 2.09, 2.26 }, { 'Elvaan f', 2.4, 1.97, 2.26 }, { 'Tarutaru', 1.3, 1.0, 1.045 }, { 'Mithra', 2.0, 1.68, 1.995 }, { 'Galka', 2.6, 2.3, 2.51 } };
function person(i, x, z, R, size, seat, kind) E[i] = { name = R[1]:gsub(' ', ''), kind = kind or 'pc', x = x, z = z, hp = 100, sid = i - 923, status = 1, tall = R[3] * size + (seat or 0) * size, name_h = R[2], head_h = (R[3] + R[4]) / 2, size = size, seat = (seat or 0) * size }; end
local worst, low, high = {}, 0, 0;
if (not PIC) then for _, R in ipairs(RACES) do for _, size in ipairs({ 0.92, 1, 1.08 }) do for _, seat in ipairs({ 0, 0.5, 1.3 }) do for _, d in ipairs({ 4, 9, 15, 25 }) do for _, plain in ipairs({ false, true }) do
    for i in pairs(E) do E[i] = nil; end DEB = {}; ZONE = 289; CAM.z, CAM.y, CAM.pitch = -6, 3, 0.1; NOW = NOW + 30; TARGET = 0; cfg.party = 'always'; HAS = {};
    person(1024, -6, 0, RACES[5], 1); person(1025, 1, d - 6, R, size, seat); group({ 1024, 1025 }); if (plain) then E[1024].status, E[1025].status = 0, 0; end step(plain and 800 or 120);
    local q, w = HAS[1025], ('%s x%.2f seat %.1f at %d%s'):format(R[1], size, seat, d, plain and ' calm' or ''); is(q, w .. ': a plate');
    if (q) then local _, top, _, ppy = PROJ(1, (R[3] + seat) * size, d - 6); local gap = top - (q.y - (q.lift or 0)); is(gap > 0, w .. (': on the head by %.1f px'):format(-gap)); is(gap < math.max(0.36 * size * ppy, 16) + 4, w .. (': %.1f px over it, %.2f yalms'):format(gap, gap / ppy)); low, high = math.min(low, gap), math.max(high, gap); end
end end end end end
print(('px over the head: %.1f to %.1f'):format(low, high)); print(ok .. ' checks passed, ' .. bad .. ' failed'); end
