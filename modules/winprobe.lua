--[[
* MeebUI: the deep part of /mui listprobe for menus still to build (dev 12-25: one probe run for all of them). Read only.
* For each open game window below it adds to listprobe.txt: the window, its buttons and their texts, its list object, and
* the memory their pointers lead to, two steps out, as hex. Every read is checked readable first (VirtualQuery), and the
* client's own code and constants (image pages) are left out. Also your Inventory as slot:item, to match slots by.
* Window layout: win +0x0C list object, +0x14 button nodes (mirrorwin.lua read()).
--]]
local ffi = require('ffi');
local bit = require('bit');
local U   = require('modules/ui');
local M   = {};

M.IDS = { 'auclist ', 'auchisto', 'auc1    ', 'auc2    ', 'auc3    ', 'auc4    ', 'aucitem ', 'tskill1 ', 'tskill2 ', 'trddummy',
    'cmbhlst ', 'delivery', 'post1   ', 'post2   ', 'rmpost  ', 'friend  ', 'flistmai', 'emote   ',
    -- dev 12-25: macros and equipment sets, layout, Monstrosity
    'mcrselec', 'mcr1edit', 'macro   ', 'mcres20 ', 'mcresed ', 'rmlo2   ', 'rmlo4   ', 'plnt2   ', 'mp_cstm ', 'mp_invnt', 'mp_kncst',
    'inventor', 'bank    ', 'shop    ',   -- (whose rows itemwin.lua read_order reads: unseen so far)
    'roomlist', 'blklist ', 'msglist ', 'blkmain ', 'rmlo1   ', 'myroom  ',
    -- dev 12-25: the last ones the game still draws
    'mogdoor ', 'guide00 ', 'guide01 ', 'fe_main ', 'fp_cat  ', 'fp_cat2 ', 'link5   ', 'link11  ', 'scresult', 'scname  ', 'scchar  ', 'scmlev  ',
    'msgline ', 'faqsub  ', 'chocobor', 'racecard' };
M.MAX = 90;   -- blocks a window

pcall(ffi.cdef, [[
typedef struct { uint32_t BaseAddress, AllocationBase, AllocationProtect, RegionSize, State, Protect, Type; } MEEB_MBI;
size_t __stdcall VirtualQuery(uint32_t lpAddress, MEEB_MBI* lpBuffer, size_t dwLength);
]]);
local mbi = nil;
-- how many of the len bytes at p can be read (0: none, or the client's own image)
function M.readable(p, len, image)   -- image: the client's own data counts too
    if (p == nil or p < 0x10000 or p >= 0xFFFF0000 or p % 4 ~= 0) then return 0; end
    local ok, n = pcall(function ()
        mbi = mbi or ffi.new('MEEB_MBI');
        if (ffi.C.VirtualQuery(p, mbi, ffi.sizeof('MEEB_MBI')) == 0) then return 0; end
        if (mbi.State ~= 0x1000 or mbi.Protect == 0x01 or bit.band(mbi.Protect, 0x100) ~= 0 or (mbi.Type == 0x1000000 and not image)) then return 0; end
        return math.min(len, mbi.BaseAddress + mbi.RegionSize - p);
    end);
    n = (ok and tonumber(n)) or 0;
    return n - n % 4;
end

-- lines for one window
function M.window(id, win, L)
    local rd32, rd8 = ashita.memory.read_uint32, ashita.memory.read_uint8;
    local seen, left = {}, M.MAX;
    local function block(p, len, tag)   -- returns its dwords
        if (seen[p] or left <= 0) then return nil; end
        local n = M.readable(p, len);
        if (n == 0) then return nil; end
        seen[p] = true;
        left = left - 1;
        local v, t = {}, {};
        for o = 0, n - 4, 4 do v[#v + 1] = rd32(p + o); t[#t + 1] = ('%X'):format(v[#v]); end
        L[#L + 1] = ('@%s %08X %s'):format(tag, p, table.concat(t, ' '));
        return v;
    end
    L[#L + 1] = ('== deep %q'):format(id);
    local a, cls = block(win, 0x100, 'win'), nil;
    if (a == nil) then return; end
    -- buttons
    local node, k = a[6], 0;
    while (M.readable(node, 0x18) == 0x18 and k < 40) do
        k = k + 1;
        local ob = rd32(node + 0x10);
        if (rd8(node + 0x14) == 0 and M.readable(ob, 0x60) == 0x60) then
            local t = {};
            for o = 0, 0x5C, 4 do t[#t + 1] = ('%X'):format(rd32(ob + o)); end
            L[#L + 1] = ('@btn %08X %s'):format(ob, table.concat(t, ' '));
            for _, o in ipairs({ 0x40, 0x44 }) do block(rd32(ob + o), 0x40, ('btn.%X'):format(o)); end
        end
        local nxt = rd32(node);
        if (nxt == node) then break; end
        node = nxt;
    end
    left = M.MAX;
    cls = block(a[4], 0x400, 'list');
    if (cls == nil) then return; end
    local next1 = {};
    for i, p in ipairs(cls) do
        local tag = ('list[%X]'):format((i - 1) * 4);
        local v = block(p, 0x200, tag);
        if (v ~= nil) then next1[#next1 + 1] = { tag, v }; end
    end
    for _, b in ipairs(next1) do
        for i, p in ipairs(b[2]) do block(p, 0x100, ('%s[%X]'):format(b[1], (i - 1) * 4)); end
    end
end

function M.run(label, only)
    local L, n = {}, 0;
    for _, id in ipairs(only or M.IDS) do
        local ok, win = pcall(U.game_window_addr, id);
        if (ok and win ~= nil) then
            n = n + 1;
            local okw, err = pcall(M.window, id, win, L);
            if (not okw) then L[#L + 1] = 'stopped: ' .. tostring(err); end
        end
    end
    if (n == 0) then return 0; end
    pcall(function ()
        local inv, t = AshitaCore:GetMemoryManager():GetInventory(), {};
        for i = 1, 80 do
            local it = inv:GetContainerItem(0, i);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then t[#t + 1] = ('%d:%d'):format(i, it.Id); end
        end
        L[#L + 1] = '@bag ' .. table.concat(t, ' ');
    end);
    local fh = io.open(addon.path .. '\\listprobe.txt', 'a');
    if (fh == nil) then return 0; end
    fh:write(('=== %s (deep)\n'):format(tostring(label)), table.concat(L, '\n'), '\n');
    fh:close();
    return n;
end

-- /mui listprobe auto: until switched off, each window above is written once, half a second after it opens, so the menus
-- only have to be opened (dev 12-25: fewer steps)
local auto, next_at, again = nil, 0, 0;   -- auto[id] = the time it was first seen open, or true once written
function M.set_auto()
    auto, again = (auto == nil) and {} or nil, 0;
    if (auto ~= nil) then return 'listprobe auto: on. Open the menus; each is written once to listprobe.txt. The same command ends it.'; end
    return 'listprobe auto: off.';
end
function M.update(say)
    if (auto == nil or os.clock() < next_at) then return; end
    next_at = os.clock() + 0.25;
    for _, id in ipairs(M.IDS) do
        if (auto[id] ~= true) then
            local ok, win = pcall(U.game_window_addr, id);
            if (not ok or win == nil) then auto[id] = nil;
            elseif (auto[id] == nil) then auto[id] = os.clock();
            elseif (os.clock() - auto[id] >= 0.5) then
                auto[id] = true;
                -- (the Mog House door's menu shows its next lists in the same window: written again every 3 s, 8 times at most)
                if (id == 'mogdoor ') then again = again + 1; auto[id] = (again < 8) and os.clock() + 2.5 or true; end
                if (M.run('auto ' .. id, { id }) > 0) then say('listprobe: ' .. id:gsub(' ', '') .. ' written.'); end
            end
        end
    end
end

return M;
