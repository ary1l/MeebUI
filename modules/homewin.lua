--[[
* MeebUI: Gardening, Mog House furniture and Monstrosity as text lists, drawn by modules/boxwin.lua beside the game's
* menus for them (part of meeb lists: lists_replace; groups gardening, furniture, monstrosity). dev 12-25. Read only:
* planting, feeding, harvesting, placing and changing species stay the game's own menus.
*
* Sources:
*   flower pots ... each pot's own item data in the Mog Safes: Step +0, Installed bit 6 / Dried bit 7 at +1, Crystal1 +2,
*                   Crystal2 +3, Kind +4 (LandSandBoat src/map/items/exdata/flower_pot.h; steps, kinds and seeds
*                   item_flowerpot.h / .cpp). Times are in it too, but not shown: what they count isn't documented.
*   furniture ..... placed: bit 6 at +1, second floor: bit 0 at +1 (exdata/furniture.h). Item types 10 furnishing,
*                   12 flowerpot, 14 mannequin (Ashita sdk ffxi/enums.h ItemType).
*   Monstrosity ... S->C 0x0063 types 3 and 4 (atom0s XiPackets; LandSandBoat 0x063_miscdata_monstrosity.h): species +8,
*                   tier +0xC, infamy +0x12, prestige +0x14, instincts +0x1C (2 bits a family), levels +0x5C; type 4: levels
*                   of families 128 on at +8. Names: modules/mondata.lua.
* Untested in game.
--]]
local bit = require('bit');
local M = {};
local DATA = nil;

local function bag(fn)   -- fn(item, resource) for every item in Mog Safe and Mog Safe 2
    local inv, rm = AshitaCore:GetMemoryManager():GetInventory(), AshitaCore:GetResourceManager();
    for _, c in ipairs({ 1, 9 }) do
        for i = 1, inv:GetContainerCountMax(c) do
            local it = inv:GetContainerItem(c, i);
            if (it ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                local r = rm:GetItemById(it.Id);
                if (r ~= nil) then fn(it, r); end
            end
        end
    end
end
local function by(it, o) return (type(it.Extra) == 'string' and it.Extra:byte(o + 1)) or 0; end

-- { text, side text, mark } rows for boxwin; a head row has head = true
local SEED = { 'Fruit seeds', 'Herb seeds', 'Grain seeds', 'Vegetable seeds', 'Cactus stems', 'Tree cuttings', 'Tree saplings', 'Wildgrass seeds' };
local STEP = { 'just planted', 'first sprouts', 'first sprouts', 'first sprouts', 'second sprouts', 'second sprouts', 'second sprouts',
    'second sprouts', 'third sprouts', 'grown', 'wilted' };
local ELEM = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };
function M.gardening()
    local t = {};
    bag(function (it, r)
        if (r.Type ~= 12) then return; end
        local step, f = by(it, 0), by(it, 1);
        local kind, placed = SEED[by(it, 4)], bit.band(f, 0x40) ~= 0;
        local side, mark = placed and 'empty' or 'not placed', nil;
        if (step > 0) then
            local fed = {};
            for _, o in ipairs({ 2, 3 }) do local e = ELEM[by(it, o)]; if (e ~= nil) then fed[#fed + 1] = e; end end
            side = (kind or 'planted') .. ', ' .. (STEP[step] or '?') .. ((#fed > 0) and (', fed ' .. table.concat(fed, ' + ')) or '');
            mark = (step == 10) and 'harvest' or ((step == 11) and 'wilted') or ((step == 4 or step == 7) and 'takes a crystal') or nil;
            if (bit.band(f, 0x80) ~= 0) then mark = 'dried'; end
        end
        t[#t + 1] = { r.Name[1], side, mark, dim = step == 0, o = ((step > 0) and 0 or 2) + (placed and 0 or 1) };
    end);
    table.sort(t, function (a, b) if (a.o ~= b.o) then return a.o < b.o; end if (a[1] ~= b[1]) then return a[1] < b[1]; end return a[2] < b[2]; end);
    return 'Flower pots', t, 'No flower pots in your Mog Safes.';
end

function M.furniture()
    local n, seen, t = 0, {}, {};
    bag(function (it, r)
        if (r.Type ~= 10 and r.Type ~= 12 and r.Type ~= 14) then return; end
        local f = by(it, 1);
        local where = (bit.band(f, 0x40) == 0) and '' or ((bit.band(f, 1) ~= 0) and 'placed, 2nd floor' or 'placed');
        if (where ~= '') then n = n + 1; end
        local k = r.Name[1] .. '|' .. where;
        if (seen[k] == nil) then seen[k] = { r.Name[1], where, count = 0, dim = where == '' }; t[#t + 1] = seen[k]; end
        seen[k].count = seen[k].count + 1;
    end);
    for _, r in ipairs(t) do r.name = r[1]; if (r.count > 1) then r[1] = r[1] .. ' x' .. r.count; end end
    table.sort(t, function (a, b) if (a.dim ~= b.dim) then return not a.dim; end if (a.name ~= b.name) then return a.name < b.name; end return a[2] < b[2]; end);
    return ('Furniture (%d placed)'):format(n), t, 'No furniture in your Mog Safes.';
end

local mon = nil;   -- { species, tier, infamy, prestige, inst = {}, lv = {} }
local mon2 = {};
function M.packet_in(id, d, size)
    if (id ~= 0x0063 or size < 0x0C) then return; end
    local ty = d:byte(5);
    if (ty == 3 and size >= 0xDC) then
        local function u16(o) return d:byte(o + 1) + d:byte(o + 2) * 256; end
        mon = { species = bit.band(u16(8), 0x1FF), tier = bit.band(d:byte(0x0D), 3), infamy = u16(0x12), prestige = u16(0x14), inst = {}, lv = {} };
        for i = 0, 63 do mon.inst[i] = d:byte(0x1D + i); end
        for i = 0, 127 do mon.lv[i] = d:byte(0x5D + i); end
    elseif (ty == 4 and size >= 0x88) then
        for i = 0, 127 do mon2[128 + i] = d:byte(9 + i); end
    end
end
-- species, infamy (meeb Status as a monster)
function M.monster()
    if (mon == nil) then return nil; end
    DATA = DATA or require('modules/mondata');
    return DATA.species[mon.species], mon.infamy, mon.prestige;
end
-- a species code's name and level, and whether it's the one you are now
function M.species(code)
    DATA = DATA or require('modules/mondata');
    local f = (code >= 256) and DATA.base[code] or code;
    return DATA.species[code], (mon ~= nil) and (mon.lv[f] or mon2[f]) or nil, mon ~= nil and mon.species == code;
end
-- the species you have and their levels, best first: { name, level }
function M.levels()
    if (mon == nil) then return nil; end
    DATA = DATA or require('modules/mondata');
    local t = {};
    for f, name in pairs(DATA.family) do
        local lv = mon.lv[f] or mon2[f] or 0;
        if (lv > 0) then t[#t + 1] = { name, lv }; end
    end
    table.sort(t, function (a, b) if (a[2] ~= b[2]) then return a[2] > b[2]; end return a[1] < b[1]; end);
    return t;
end
local TIER = { [0] = 'Mon', [1] = 'NM', [2] = 'HNM' };
function M.monstrosity()
    if (mon == nil) then return nil; end
    DATA = DATA or require('modules/mondata');
    local t = {};
    for f, name in pairs(DATA.family) do
        local lv = mon.lv[f] or mon2[f] or 0;
        if (lv > 0) then
            local k = bit.band(bit.rshift(mon.inst[math.floor(f / 4)] or 0, (f % 4) * 2), 3);
            t[#t + 1] = { name, 'Lv ' .. lv, ('%d of 3 instincts'):format(k), lv = lv, big = true };
        end
    end
    if (#t == 0) then return nil; end
    table.sort(t, function (a, b) if (a.lv ~= b.lv) then return a.lv > b.lv; end return a[1] < b[1]; end);
    table.insert(t, 1, { ('Now: %s   %s   infamy %d   prestige %d'):format(DATA.species[mon.species] or ('#' .. mon.species),
        TIER[mon.tier] or '?', mon.infamy, mon.prestige), '', head = true });
    return 'Monstrosity', t, '';
end

-- the game's windows each shows beside
M.PANELS = {
    { group = 'gardening', wins = { ['plnt1   '] = true, ['plnt2   '] = true, ['plnt3   '] = true, ['plnt4   '] = true, ['plnt5   '] = true,
        ['plnt6   '] = true }, fn = M.gardening },
    { group = 'furniture', wins = { ['rmlo1   '] = true, ['rmlo2   '] = true, ['rmlo3   '] = true, ['rmlo4   '] = true }, fn = M.furniture },
    { group = 'monstrosity', wins = { ['mp_mncst'] = true, ['mp_cstm '] = true, ['mp_mntp2'] = true, ['mp_invnt'] = true, ['mp_stat '] = true,
        ['mp_kncst'] = true }, fn = M.monstrosity },
};
return M;
