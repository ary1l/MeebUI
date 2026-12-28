-- Panels nearly see-through in the Look settings: the boxes still hold names and numbers
require('modules/theme').set_panel('tinted', 0.25); dofile('folds.lua'); local n, low = 0, 255; REC, CMDS = true, {}; step(1); REC = false; for _, c in ipairs(CMDS) do if (c[1] == 'RF' and c[5] - c[3] > 18 and c[4] - c[2] > 30) then n = n + 1; print(math.floor(c[6] / 0x1000000), c[4] - c[2]); end end
