-- the same pull, nobody asleep: enemies may be left out of the pile. Lua time a frame once it has settled
pcall(jit.opt.start, 'maxtrace=16000', 'maxmcode=16384');
dofile('pull.lua');
for _, k in ipairs({ 12, 18, 24 }) do cfg.max = k; pull(k); step(200); local t, s = {}, 0; for f = 1, 300 do for j = 1, k do E[400 + j].x = E[400 + j].x + math.sin(f / 20 + j) * 0.01; end local a = REAL(); step(1); t[f] = (REAL() - a) * 1000; s = s + t[f]; end table.sort(t); print(('%d awake: average %.2f ms, longest %.2f'):format(k, s / 300, t[300])); end
