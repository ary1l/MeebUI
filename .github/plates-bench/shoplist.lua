dofile('shoppic.lua'); local ui = require('modules/ui'); imgui.IsAnyMouseDown = function () return false; end; imgui.GetIO = function () return { DisplaySize = { x = W, y = H }, WantCaptureMouse = false }; end
require("modules/clock").now = function () return NOW; end;
CAM.z = -14; REC, CMDS = true, {}; step(1); REC = false; local c; for _, m in ipairs(CMDS) do if (m[1] == 'T' and m[6]:match('^%+%d') and m[4] ~= 0xFF000000) then c = m; end end
ui.mouse_x, ui.mouse_y = c[2] + 4, c[3] + 4; step(2); step(20); shot('list');
