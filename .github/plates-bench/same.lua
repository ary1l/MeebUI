-- everything drawn, frame by frame, as one log: two builds draw the same when the logs are the same (LOG=file). Six kinds of fights, casts, chains, sleeps, targets
RN = 1; local f = io.open(os.getenv('LOG'), 'w'); local n = 0;
local src = io.open('parts.lua'):read('*a'); local cut = src:find("    local T, box, casts = {}, {}, {};", 1, true) or src:find("local T, box, casts", 1, true);
src = src:gsub("REC, CMDS = true, {}; step%(1%); REC = false; st%.frames = st%.frames %+ 1; local T, box, casts = {}, {}, {};", "REC, CMDS = true, {}; step(1); REC = false; WR(CMDS); do return 0; end local T, box, casts = {}, {}, {};", 1);
WR = function (C) n = n + 1; for _, c in ipairs(C) do for j = 1, #c do if (type(c[j]) == 'number') then f:write(('%.2f '):format(c[j])); else f:write(tostring(c[j]), ' '); end end f:write('\n'); end f:write('--\n'); end
assert(loadstring(src))(); f:close(); print(n .. ' frames written');
