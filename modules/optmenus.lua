--[[
* MeebUI: the game's small option menus as meeb lists, drawn by mainwin.lua (SOLO) with the meeb main menu on (dev
* 12-25: 1.0 should have a meeb version of everything but the Config pages).
*
* Source: the client's own menu file (ROM/119/51.DAT): each menu's button numbers, their places, and the picture that is
* each button's label, read off the client's font (handoff tools/menu-labels). The same reading gives the labels the dev
* already confirmed in game (Macros, Abilities' kinds, Distribution, Items' sort, Communication), so these are read, not
* guessed. ord: button numbers top to bottom where that isn't 1, 2, 3; alt: the count with the menu's title.
* chk: drawn only while the open window's own buttons have these numbers in this order, else the game's own shows.
* one: a click picks at once, except the rows in M.CARE (they throw something away: a first click only lights them).
* Not here: pages with lists of your own names (books, sets, friends), handled elsewhere.
--]]
local M = {};

M.CARE = { ['Delete'] = true, ['Delete Line'] = true, ['Remove All'] = true, ['Empty Pot'] = true, ['Dry Flowers'] = true,
    ['Paste'] = true, ['Paste Line'] = true, ['Dissolve'] = true, ['Disband'] = true, ['Remove'] = true };

local FAMILY = { 'Aquans', 'Amorphs', 'Arcana', 'Undead', 'Vermin', 'Demons', 'Dragons', 'Birds', 'Beasts', 'Plantoids',
    'Lizards', 'Luminians', 'Luminions', 'Beastmen', 'Empty', 'Vorageans', 'Archaics', 'Elementals' };

M.LIST = {
    -- sorting and filters
    ['abisortw'] = { 'Sort', { 'Manual' } },
    ['emosortw'] = { 'Sort', { 'Manual' } },
    ['mgcsortw'] = { 'Sort', { 'Auto', 'Manual' } },
    ['blusortw'] = { 'Sort', { 'Auto', 'Manual', 'Set Spells' } },
    ['bluesibo'] = { 'Magic Spells', FAMILY, alt = 19 },
    ['pupsibor'] = { 'Attachments', { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' } },
    ['cmbhwin '] = { 'Options', { 'Favorite', 'Unfavorite' } },
    ['mapscan '] = { 'Map', { 'Track', 'Remote Scan' }, alt = 3 },
    ['searchle'] = { 'Search', { 'Rank 1', 'Rank 2', 'Rank 3', 'Rank 4', 'Rank 5', 'Rank 6', 'Rank 7', 'Rank 8', 'Rank 9',
        'Rank 10' }, alt = 11 },
    ['itmstora'] = { 'Move to', { 'Inventory', 'Mog Safe', 'Mog Safe 2', 'Storage', 'Mog Locker', 'Mog Satchel', 'Mog Sack',
        'Mog Case', 'Mog Wardrobe', 'Mog Wardrobe 2', 'Mog Wardrobe 3', 'Mog Wardrobe 4', 'Mog Wardrobe 5',
        'Mog Wardrobe 6', 'Mog Wardrobe 7', 'Mog Wardrobe 8' } },
    -- friends
    ['flistmai'] = { 'Friend List', { 'To List', 'Messages', 'Online Stat.' }, alt = 4 },
    ['olstat  '] = { 'Online Stat.', { 'Online', 'Away', 'Invisible' } },
    ['blkmain '] = { 'Options', { 'Delete' }, alt = 2 },
    -- party
    ['prty4   '] = { 'Party', { 'Form', 'Dissolve' }, alt = 3 },
    ['prty5us '] = { 'Languages', { 'English', 'French', 'German', 'Japanese', 'Other' }, alt = 6 },
    ['alarm   '] = { 'Alarm Type', { 'Off', '1', '2', '3', '4', '5', '6', '7' } },
    -- macros and equipment sets
    ['mcrselop'] = { 'Options', { 'Confirm', 'Change Name', 'Copy', 'Paste', 'Delete' }, alt = 6 },
    ['mcrbedit'] = { 'Macro', { 'Copy', 'Paste', 'Delete' } },
    ['mcrledit'] = { 'Macro line', { 'Copy Line', 'Paste Line', 'Delete Line' } },
    ['mcresmn '] = { 'Options', { 'Edit', 'Change Name', 'Copy', 'Paste', 'Delete', 'Use Current', 'Equip', 'Style Lock' }, alt = 9 },
    -- gardening and furniture
    ['plnt1   '] = { 'Gardening', { 'Examine', 'Plant Seeds', 'Exit' } },
    ['plnt2   '] = { 'Gardening', { 'Examine', 'Dry Flowers', 'Empty Pot', 'Exit' } },
    ['plnt3   '] = { 'Gardening', { 'Examine', 'Feed Crystal', 'Dry Flowers', 'Empty Pot', 'Exit' } },
    ['plnt4   '] = { 'Gardening', { 'Examine', 'Harvest', 'Dry Flowers', 'Empty Pot', 'Exit' } },
    ['plnt5   '] = { 'Gardening', { 'Examine', 'Harvest', 'Exit' } },
    ['plnt6   '] = { 'Gardening', { 'Examine', 'Empty Pot', 'Exit' } },
    ['rmlo1   '] = { 'Layout', { 'Layout', 'Remove All', 'Back' } },
    ['rmlo2   '] = { 'Layout', { 'Rearrange', 'Remove', 'Layout', 'Remove All' } },
    ['rmlo3   '] = { 'Layout', { 'Remove All', 'Exit' } },
    ['rmlo4   '] = { 'Layout', { 'Equip', 'Rearrange', 'Remove', 'Layout', 'Remove All' } },
    -- Monstrosity
    ['mp_pmode'] = { 'Commands', { 'Chat', 'Attack', 'Switch Target', 'Magic', 'Abilities', 'Disengage', 'Treasure', 'Check' },
        ord = { 1, 2, 3, 4, 5, 6, 8, 7 } },
    ['mp_mnabi'] = { 'Monstrosity', { 'Monster Traits', 'Monster Skills', 'Monster Abilities' } },
    ['mp_mncst'] = { 'Monstrosity', { 'Species', 'Faculties', 'Naming' } },
    ['mp_abisc'] = { 'Abilities', { 'Monster Skills', 'Monster Abilities' }, alt = 3 },
    ['mp_mnnm '] = { 'Naming', { 'Descriptor 1', 'Descriptor 2' } },
    ['mp_mntp2'] = { 'Species', { 'Aquans', 'Amorphs', 'Arcana', 'Archaia', 'Undead', 'Vermin', 'Vorageans', 'Elementals',
        'Empty', 'Demons', 'Dragons', 'Birds', 'Beasts', 'Plantoids', 'Lizards', 'Luminians', 'Luminions', 'Beastmen',
        'Other', 'Unsort' } },
    ['mp_dead '] = { 'Monstrosity', { 'Retry', 'Cancel' } },
};
for _, v in pairs(M.LIST) do v.chk, v.one = true, true; end
-- Nobody here can open these to look (dev 12-25: Mog House > Layout, Monstrosity, the Blacklist), so the game's own window
-- shows for them; /mui main nest draws them, for whoever can check one.
M.UNSEEN = { 'rmlo1   ', 'rmlo2   ', 'rmlo3   ', 'rmlo4   ', 'blkmain ', 'mp_pmode', 'mp_mnabi', 'mp_mncst', 'mp_abisc', 'mp_mnnm ',
    'mp_mntp2', 'mp_dead ' };
for _, id in ipairs(M.UNSEEN) do M.LIST[id].test = true; end

-- does the open window have these buttons in this order (top to bottom, then left to right)?
local BT, NO = {}, {};
function M.matches(U, id, sub)
    local ok, n = pcall(U.game_window_buttons, id, BT);
    if (not ok or n == nil) then return false; end
    local want, k = {}, 0;
    for r = 1, #sub[2] do want[sub.ord and sub.ord[r] or r] = true; end
    for i = #NO, 1, -1 do NO[i] = nil; end
    for i = 1, n do
        local no = BT[i][1];
        if (want[no]) then want[no] = nil; k = k + 1; NO[k] = { no, BT[i][2], BT[i][3] }; end
    end
    if (k ~= #sub[2]) then return false; end
    table.sort(NO, function (a, b) if (a[3] ~= b[3]) then return a[3] < b[3]; end return a[2] < b[2]; end);
    for r = 1, k do if (NO[r][1] ~= (sub.ord and sub.ord[r] or r)) then return false; end end
    return true;
end

return M;
