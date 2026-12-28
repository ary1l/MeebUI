-- How Lua frees MeebUI's memory. This addon's own Lua state only: nothing here reaches other addons.
-- Lua frees memory in small steps, but one step of each round (finding what the game's own objects left behind, every GetEntity() and the like)
-- can't be split and grows with how much was thrown away since the last round. As it comes, Lua starts a round only once memory has doubled, and the
-- map pictures alone are 16 MB and more: the dev's recording (12-28) went from 18 to 84 MB, with that one step at 10 to 13 ms a round and 34 to 50 at
-- the worst. So a round starts as soon as the last one is done, and goes at twice the speed: about a tenth of the leftovers each time.
local ffi = require('ffi');
local M = { };

-- once MeebUI has loaded: what loading left behind goes now, and from here on in small rounds
function M.settle()
    collectgarbage('setpause', 100);
    collectgarbage('setstepmul', 400);
    collectgarbage();
end

-- a big buffer (ffi.new): Lua counts it as leftovers to work off, thousands of steps in the next few frames. Not this way.
function M.buffer(ct, n)
    collectgarbage('stop');
    local ok, b = pcall(ffi.new, ct, n);
    collectgarbage('restart');
    if (not ok) then error(b, 0); end
    return b;
end

return M;
