--[[
* MeebUI hotbars: the undo steps on disk (hotbar_undo.lua beside hotbar.lua), so Undo works after a reload, a relog or a
* restart (dev 12-24). A step is a whole older state of the slots and macros as text (hotbar.lua content_text); the file
* holds only what differs from the state after it, so a step is as big as its change.
*
* The steps belong to one state of hotbar.lua: its length and check number are in the file, and each step's own. Anything
* else on disk now (the app or a text editor changed the slots since) and the steps are dropped: Undo never puts an older
* state over a change it doesn't know. A missing or damaged file is no steps, nothing more; hotbar.lua is never touched
* from here. Deleted palettes are another file (modules/hbpalops.lua).
--]]

local textload = require('modules/textload');
local bit = require('bit');

local U = {};
U.FILE = 'hotbar_undo.lua';
U.MAX = 30;
local HEAD = '-- MeebUI: hotbar undo steps (written by MeebUI; safe to delete)\nreturn ';

-- a text's check number
local function check(s)
    local h, band = 5381, bit.band;
    for i = 1, #s do h = band(h * 65599 + s:byte(i), 0x7FFFFFFF); end
    return h;
end
U.check = check;

-- old, told from new: { p = letters the same at the start, s = at the end, mid = old's own between them }
local function differ(new, old)
    local top = math.min(#new, #old);
    local p = 0;
    while (p < top and new:byte(p + 1) == old:byte(p + 1)) do p = p + 1; end
    local s = 0;
    while (s < top - p and new:byte(#new - s) == old:byte(#old - s)) do s = s + 1; end
    return { p = p, s = s, mid = old:sub(p + 1, #old - s) };
end

-- The file's text: now = the slots and macros as hotbar.lua has them, list = older states, oldest first.
-- keep: the last call's work, reused for the steps that didn't change (a table of the caller's).
function U.write(now, list, keep)
    local out = { HEAD, ('{ v = 1, len = %d, check = %d, steps = {\n'):format(#now, check(now)) };
    local seen = {};
    for i = #list, 1, -1 do   -- newest first
        local old, new = list[i], list[i + 1] or now;
        local d = keep[old];
        if (d == nil or d.new ~= new) then d = differ(new, old); d.new, d.len, d.check = new, #old, check(old); end
        seen[old] = d;
        out[#out + 1] = ('{ p = %d, s = %d, len = %d, check = %d, mid = %q },\n'):format(d.p, d.s, d.len, d.check, d.mid);
    end
    for k in pairs(keep) do if (seen[k] == nil) then keep[k] = nil; end end
    for k, d in pairs(seen) do keep[k] = d; end
    out[#out + 1] = '} };\n';
    return table.concat(out);
end

local function whole(n) return type(n) == 'number' and n >= 0 and n == math.floor(n); end

-- The steps in text (the file's) that lead to now, oldest first; {} when they are another state's or do not read.
-- A step that is wrong ends it there: the newer ones before it are good.
function U.read(text, now)
    local list = {};
    if (type(text) ~= 'string' or type(now) ~= 'string') then return list; end
    local fn = textload.string(text, '=' .. U.FILE);
    if (fn == nil) then return list; end
    local ok, t = pcall(fn);
    if (not ok or type(t) ~= 'table' or t.v ~= 1 or type(t.steps) ~= 'table') then return list; end
    if (t.len ~= #now or t.check ~= check(now)) then return list; end
    local new = now;
    for i = 1, U.MAX do
        local d = t.steps[i];
        if (type(d) ~= 'table' or not whole(d.p) or not whole(d.s) or type(d.mid) ~= 'string' or d.p + d.s > #new) then break; end
        local old = new:sub(1, d.p) .. d.mid .. new:sub(#new - d.s + 1);
        if (#old ~= d.len or check(old) ~= d.check) then break; end
        table.insert(list, 1, old);
        new = old;
    end
    return list;
end

return U;
